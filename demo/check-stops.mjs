// The page's worker (web/worker.js) with an engine that stops when told: nothing drawn or built before
// the call that stopped it is lost. check.mjs runs this.
import fs from "node:fs";
import { Worker as Thread } from "node:worker_threads";

const web = new URL("web/", import.meta.url), got = [];
let stops = null; // the export that stops next
globalThis.fetch = async file => ({ ok: true, arrayBuffer: async () => fs.readFileSync(new URL(file, web)) });
globalThis.postMessage = message => got.push(message);
globalThis.onmessage = null;
const instantiate = WebAssembly.instantiate;
WebAssembly.instantiate = async (...given) => {
  const own = (await instantiate(...given)).exports, exports = { memory: own.memory };
  for (const [name, call] of Object.entries(own)) {
    if (typeof call !== "function") continue;
    exports[name] = (...args) => {
      if (name !== stops) return call(...args);
      stops = null;
      new Uint8Array(own.memory.buffer).fill(255);
      throw new WebAssembly.RuntimeError("stopped on purpose");
    };
  }
  return { exports };
};

/** What the worker answers to `message`, up to the first answer of one of these types. */
async function send(message, ...types) {
  const from = got.length;
  onmessage({ data: message });
  for (let i = 0; i < 6000 && !got.slice(from).some(m => types.includes(m.type)); i++) await new Promise(done => setTimeout(done, 5));
  await new Promise(done => setTimeout(done, 20));
  return Object.fromEntries(got.slice(from).map(m => [m.type, m]));
}

/** What went wrong, in words. */
export async function stopping() {
  await import(new URL("worker.js", web));
  const wrong = [], check = (what, yes) => { if (!yes) wrong.push(what); };
  const file = fs.readFileSync(new URL("designs/plate.solidcraft", web));
  const open = () => send({ type: "open", name: "plate", bytes: new Uint8Array(file).slice().buffer }, "measures", "error");
  const same = (a, b) => JSON.stringify(a?.value) === JSON.stringify(b?.value);
  const first = await open(), p = first.state.state.params.find(p => p.user), set = by => ({ type: "set", name: p.name, expression: String(p.value * by) });
  const changed = await send(set(1.01), "measures", "error");
  check("a change changes the bodies", changed.measures && !same(changed.measures, first.measures));
  for (const call of ["set", "state"]) {
    stops = call;
    const after = await send(set(1.02), "error");
    check(`a change that stops in ${call} is left out and the one before is kept`, after.again?.title && same(after.measures, changed.measures) && after.error?.was === "set");
  }
  const undone = await send({ type: "undo" }, "measures", "error");
  check("a change from before the stop can be undone", same(undone.measures, first.measures) && !undone.state.state.canUndo);
  check("and done again", same((await send({ type: "redo" }, "measures", "error")).measures, changed.measures));
  stops = "try_set";
  const tried = await send({ type: "try", id: 7, set: [p.name, "1"] }, "tried");
  check("a preview that stops is answered", tried.tried?.id === 7 && tried.tried.error && same(tried.measures, changed.measures));
  const again = await send({ type: "try", id: 8, set: [p.name, "1"] }, "tried");
  check("and does not stop it a second time", again.tried?.id === 8 && again.tried.error && !again.again);
  await send({ type: "marker", index: 3 }, "measures");
  stops = "faces";
  check("the history stays where it was rolled to", (await send({ type: "faces", body: 0, revision: 1 }, "error")).again?.state.marker === 3);
  await send({ type: "marker", index: first.state.state.features.length }, "measures");
  stops = "open";
  const other = await send({ type: "open", name: "other", bytes: new Uint8Array(file).slice().buffer }, "error");
  check("a file that stops it leaves the design that was open", other.error?.was === "open" && same(other.measures, changed.measures));

  let id = 0;
  const sketch = async (call, arg) => (await send({ type: "sketch", id: ++id, call, arg, px: 0.1 }, "sketch")).sketch;
  const line = (...points) => ({ do: "line", points: points.map(([x, y]) => ({ x, y })) });
  await sketch("begin", { plane: "XY" });
  await sketch("do", line([0, 0], [20, 0]));
  await sketch("drag", [2, 22, 3, 0]);
  const drawn = await sketch("drag", [2, 24, 4, 2]);
  check("a line is drawn", !drawn.error && drawn.state?.curves.length === 1);
  stops = "sketch_do";
  const kept = await sketch("do", line([0, 9], [20, 9]));
  check("a sketch keeps what was drawn before", kept.error && JSON.stringify(kept.state) === JSON.stringify(drawn.state));
  stops = "sketch_end";
  check("finishing a sketch can be tried again", (await send({ type: "sketched" }, "error")).again && (await send({ type: "sketched" }, "measures", "error")).state?.state.features.length === first.state.state.features.length + 1);

  stops = "measures";
  const unmeasured = await send(set(1.03), "again");
  check("a change that can't be measured stays", unmeasured.again?.state.params.find(q => q.name === p.name).expression === set(1.03).expression);
  check("a file opens after all that", same((await open()).measures, first.measures));
  return wrong;
}

/** The page's side (web/beside.js) with a worker in which one call never ends: what went wrong, in words. */
export async function ending() {
  let thread; // the newest
  globalThis.Worker = class {
    constructor(file) {
      this.thread = thread = new Thread(`
        const { parentPort, workerData } = require("node:worker_threads"), fs = require("node:fs"), web = new URL(workerData);
        let hangs = null;
        globalThis.postMessage = message => parentPort.postMessage(message);
        globalThis.fetch = async file => ({ ok: true, arrayBuffer: async () => fs.readFileSync(new URL(file, web)) });
        const instantiate = WebAssembly.instantiate;
        WebAssembly.instantiate = async (...given) => {
          const own = (await instantiate(...given)).exports, exports = { memory: own.memory };
          for (const [name, call] of Object.entries(own)) if (typeof call === "function") exports[name] = (...args) => { while (name === hangs); return call(...args); };
          return { exports };
        };
        const there = import(new URL("${file}", web));
        parentPort.on("message", async data => { await there; if (data.hangs) hangs = data.hangs; else onmessage({ data }); });`, { eval: true, workerData: web.href });
      this.thread.on("message", data => this.onmessage?.({ data }));
      this.thread.on("error", e => this.onerror?.(e));
    }
    postMessage(message, transfer) { this.thread.postMessage(message, transfer); }
    terminate() { this.thread.terminate(); }
  };
  const { beside } = await import(new URL("beside.js", web)), wrong = [], check = (what, yes) => { if (!yes) wrong.push(what); };
  const had = [];
  let slow = null;
  const side = beside(what => { slow = what; }, 700);
  side.onmessage = ({ data }) => had.push(data);
  side.onerror = e => wrong.push(String(e.message || e));
  const until = async yes => { for (let i = 0; i < 6000 && !yes(); i++) await new Promise(done => setTimeout(done, 5)); return yes(); };
  /** The answers to some messages, up to one of these types; `hangs` is the call in which the engine then stays until it is ended. */
  const send = async (messages, type, hangs) => {
    had.length = 0;
    if (hangs) thread.postMessage({ hangs });
    for (const m of messages) side.postMessage(m, m.bytes ? [m.bytes] : []);
    if (hangs) { check(`it is noticed that ${hangs} takes long`, await until(() => slow)); side.stop(); }
    check(`an answer ${type} comes`, await until(() => had.some(m => m.type === type)));
    await until(() => had.some(m => m.type === "measures" || m.type === "tried"));
    return Object.fromEntries(had.map(m => [m.type, m]));
  };
  const file = fs.readFileSync(new URL("designs/plate.solidcraft", web)), open = () => ({ type: "open", name: "plate", bytes: new Uint8Array(file).slice().buffer });
  const first = await send([open()], "measures"), p = first.state.state.params.find(p => p.user), set = by => ({ type: "set", name: p.name, expression: String(p.value * by) });
  const now = m => m.state.params.find(q => q.name === p.name).expression;
  await send([set(1.01)], "measures");
  const ended = await send([set(1.02), { type: "undo" }], "error", "set");
  check("a change that was ended is left out, and the one that waited", now(ended.again) === set(1.01).expression && had.filter(m => m.type === "error").length === 2 && !slow);
  check("the change before it can be undone", now((await send([{ type: "undo" }], "measures")).state) === now(first.state));
  const tried = await send([{ type: "try", id: 5, set: [p.name, "1"] }], "tried", "try_set");
  check("a preview that was ended is answered", tried.tried.id === 5 && tried.tried.error && tried.again);
  const unmeasured = await send([set(1.03)], "again", "measures");
  check("a change stays when the measuring is ended", now(unmeasured.again) === set(1.03).expression && !unmeasured.error);
  const other = await send([{ ...open(), name: "other" }], "error", "open");
  check("a file that was ended leaves the design before it", other.error.was === "open" && now(other.again) === set(1.03).expression);
  check("a file opens after all that", JSON.stringify((await send([open()], "measures")).measures.value) === JSON.stringify(first.measures.value));
  thread.terminate();
  return wrong;
}
