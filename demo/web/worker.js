// Runs the MoonBit port (engine.wasm, built for wasm-gc) beside the page, so the page never waits for it.
// Files and meshes cross through the engine's linear memory; everything else is text.
let engine = null, last = null, revisions = new Map();
let program = null; // engine.wasm, compiled: an engine that is needed later doesn't wait for the net

/** The file of the engine; it is asked for a second time when it doesn't come. */
async function fetched(again = true) {
  try {
    const answer = await fetch("engine.wasm");
    if (!answer.ok) throw new Error(`the server answered ${answer.status} for engine.wasm`);
    return await answer.arrayBuffer();
  } catch (e) {
    if (!again) throw Object.assign(new Error(`The file of the modelling engine did not come (${e.message}).`), { unloaded: true });
    await new Promise(done => setTimeout(done, 1000));
    return fetched(false);
  }
}

async function start() {
  if (engine) return engine;
  const options = { builtins: ["js-string"], importedStringConstants: "_" };
  const file = program ? null : await fetched();
  try {
    if (file) { program = await WebAssembly.compile(file, options); postMessage({ type: "program", program }); }
    const instance = await WebAssembly.instantiate(program, {});
    engine = instance.exports;
    for (const [call, [files, more]] of given) give(call, files, more);
  } catch (e) {
    throw new Error("This browser cannot run WebAssembly with garbage collection and JavaScript strings. Chrome 130, Firefox 134 or Safari 26 and later can. (" + e.message + ")");
  }
  return engine;
}

const given = new Map(); // files such as fonts, which a new engine needs again
/** Put files in the memory one after the other and tell the engine their lengths, and `more`; what it answers. */
function give(call, files, more = []) {
  engine.reserve(files.reduce((n, f) => n + f.length, 0));
  let at = 0;
  for (const f of files) { new Uint8Array(engine.memory.buffer, at, f.length).set(f); at += f.length; }
  return engine[call](...files.map(f => f.length), ...more);
}

function put(bytes) {
  engine.reserve(bytes.length);
  new Uint8Array(engine.memory.buffer, 0, bytes.length).set(bytes);
}
function get(length) { return new Uint8Array(engine.memory.buffer, 0, length).slice(); }

/** The mesh of body `i`, with fewer triangles when it is `rough`: a header of three counts, then positions, normals, faces, triangles, edge segments and whose they are. */
function mesh(i, rough) {
  const size = rough ? engine.rough_mesh(i) : engine.mesh(i);
  if (size <= 0) return null;
  const m = engine.memory.buffer, [nv, nt, ns] = new Int32Array(m, 0, 3);
  let at = 12;
  const take = (Kind, n) => { const a = new Kind(m, at, n).slice(); at += n * 4; return a; };
  const r = { positions: take(Float32Array, nv * 3), normals: take(Float32Array, nv * 3), faces: take(Uint32Array, nv), triangles: take(Uint32Array, nt * 3), edges: take(Float32Array, ns * 6), edgeOf: take(Uint32Array, ns), min: [Infinity, Infinity, Infinity], max: [-Infinity, -Infinity, -Infinity] };
  for (let k = 0; k < r.positions.length; k++) { const a = k % 3, x = r.positions[k]; if (x < r.min[a]) r.min[a] = x; if (x > r.max[a]) r.max[a] = x; }
  return r;
}

/** `a` after `b` undone: from one place of a body to another. Rows of a rotation and a shift. */
function between(a, b) {
  const t = [];
  for (let r = 0; r < 3; r++) {
    const row = [0, 1, 2].map(c => a[r * 4] * b[c * 4] + a[r * 4 + 1] * b[c * 4 + 1] + a[r * 4 + 2] * b[c * 4 + 2]);
    t.push(...row, a[r * 4 + 3] - row[0] * b[3] - row[1] * b[7] - row[2] * b[11]);
  }
  return t;
}
const undrawn = new Set(); // the bodies, each with its revision, that are built but have no mesh
const partly = new Map(); // the bodies, each with its revision, whose picture is without some faces -> how many, or rough -> -1
const nameOf = b => b.key + "@" + b.revision;
/** The meshes of the bodies that `skip` doesn't let out. Another place of a body whose mesh the page has is sent as that. A body that is right but can't be drawn says so. */
function collect(bodies, skip, drawn, each) {
  const out = [], keys = new Map(bodies.map(b => [b.key, b.revision]));
  const places = new Map();
  for (const b of bodies) if (b.at) places.set(b.own, (places.get(b.own) || 0) + 1);
  for (const [own, base] of drawn) if (keys.get(base.key) !== base.revision) drawn.delete(own);
  bodies.forEach((b, i) => {
    if (skip(b)) return;
    each?.();
    const base = b.at && drawn.get(b.own);
    if (base && base.key !== b.key) partly.delete(nameOf(b));
    if (base && base.key !== b.key && partly.has(nameOf(base))) partly.set(nameOf(b), partly.get(nameOf(base)));
    if (base && base.key !== b.key) return out.push([b.key, { of: base.key, turn: between(b.at, base.at) }]);
    const m = mesh(i);
    undrawn.delete(nameOf(b)); partly.delete(nameOf(b));
    const missing = m ? engine.mesh_left_out() || (engine.mesh_rough() ? -1 : 0) : 0; // (-1: all there, but rough)
    if (missing) partly.set(nameOf(b), missing);
    if (!m) return void undrawn.add(nameOf(b));
    if (places.get(b.own) >= 100) m.rough = mesh(i, true); // for those far away
    out.push([b.key, m]);
    if (b.at) drawn.set(b.own, { key: b.key, revision: b.revision, at: b.at });
  });
  // Said beside what else is remarked on the body, which then decides alone about the files.
  const say = (b, mark, text) => { if (!b.note) { b[mark] = true; b.note = text; } else if (!b.note.includes(text)) b.note += " " + text; };
  for (const b of bodies) if (undrawn.has(nameOf(b))) say(b, "undrawn", "This body is built, but this port can't draw it yet.");
  for (const b of bodies) if (partly.has(nameOf(b))) { const n = partly.get(nameOf(b)); say(b, "partly", n < 0 ? "This body is built, but this port can only draw it roughly yet." : `This body is built, but this port can't draw ${n === 1 ? "one of its faces" : `${n} of its faces`} yet.`); }
  return out;
}
let drawn = new Map(); // body, wherever it is -> the place whose mesh the page has

const buffers = meshes => meshes.filter(([, m]) => m.positions).flatMap(([, m]) => [m, m.rough]).filter(m => m)
  .flatMap(m => [m.positions, m.normals, m.faces, m.triangles, m.edges, m.edgeOf].map(a => a.buffer));

// The design as it stood after the last change that worked, for when the engine stops: its file, and
// what the file doesn't say. The one before is there in case that can't be opened either.
// `past` has the files that undo brings back, the oldest first.
let kept = null, measuring = true, files = 0;
const PAST = 10, ROOM = 2 ** 28; // how many files at most, and how many bytes they may take together
const pasts = new Map(); // the engine's number of a design that undo brings back -> its file
let drawing = []; // the calls that made the open sketch what it is
const deadly = new Map(); // the questions that stopped the engine since the last change, and what came of them
/** `data` as a question that leaves everything as it is, whenever and for whatever part it is asked; "" for a change. */
function question(data) {
  const asked = data.type === "part" ? data.as !== "change" && data.as !== "bytes" && !/^form(_|$)/.test(data.call) : data.type === "sketch" ? data.call === "try" || data.call === "shape" : asks.has(data.type);
  return asked ? JSON.stringify({ ...data, id: 0, revision: 0, px: 0 }) : "";
}
function keep(state) {
  const size = engine.save();
  if (size < 0) return;
  const file = { id: ++files, bytes: get(size) }, active = state.active ? JSON.parse(engine.components()).active : null, most = Math.max(2, Math.min(PAST, Math.floor(ROOM / Math.max(size, 1)))), past = JSON.parse(engine.undo_list(most + 1));
  for (const [number] of past) if (!pasts.has(number)) { const n = engine.undo_file(number); if (n >= 0) pasts.set(number, { id: ++files, bytes: get(n) }); }
  for (const number of [...pasts.keys()]) if (!past.some(p => p[0] === number)) pasts.delete(number);
  kept = { name: last.name, file, marker: state.marker, active, more: past.length > most && most, redo: state.canRedo, past: past.slice(-most).filter(([n]) => pasts.has(n)).map(([n, unsettled]) => ({ file: pasts.get(n), unsettled })), before: kept && { ...kept, before: null } };
  // The page keeps it too, for when it ends this worker. A file it has already isn't sent again.
  const fresh = [];
  const of = k => k && { ...k, file: send(k.file), past: k.past.map(p => ({ ...p, file: send(p.file) })), before: of(k.before) };
  const send = f => { if (!there.has(f.id)) { there.add(f.id); fresh.push(f); } return f.id; };
  postMessage({ type: "kept", kept: of(kept), fresh, drawn: drawing.length });
}
const there = new Set(); // the files the page has

/** Tell the page how the design stands, with the meshes of the bodies it has not seen. `again` is what to say when it had to be opened again. */
function publish(began, opened = false, again, then) {
  const state = JSON.parse(engine.state());
  let changed = 0;
  const meshes = collect(state.bodies, b => revisions.get(b.key) === b.revision, drawn, () => {
    if (++changed % 100 === 0) postMessage({ type: "progress", text: `Drawing ${changed} bodies` });
  });
  revisions = new Map(state.bodies.map(b => [b.key, b.revision]));
  if (opened) state.hiddenConstructions = JSON.parse(engine.hidden_constructions());
  state.times = { total: performance.now() - began, changed };
  keep(state);
  if (!again) deadly.clear();
  if (opened) measuring = true;
  postMessage({ type: again ? "again" : "state", state, meshes, opened, ...again }, buffers(meshes));
  then?.();
  // Measuring comes last, so the design is on screen sooner.
  if (!measuring) return;
  let value;
  try { value = JSON.parse(engine.measures()); } catch (e) {
    if (!stopped(e)) throw e;
    measuring = false;
    return reopen({ note: "The modelling engine stopped while it measured the bodies (" + e.message + "). The design is as it was, but its volumes and areas can't be told until it is opened anew." });
  }
  postMessage({ type: "measures", of: state.bodies.map(b => b.revision), value });
}

/** Whether the engine itself gave up, so its memory may be half changed. */
const stopped = e => e instanceof WebAssembly.RuntimeError || e instanceof RangeError || (typeof WebAssembly.Exception === "function" && e instanceof WebAssembly.Exception);

/** A new engine with the design as it was kept, and the open sketch as far as it was drawn. False when there is none, or none that opens. */
async function reopen(say, then) {
  const tries = [];
  for (let from = kept; from; from = from.before) tries.push(...(drawing.length ? [[from, drawing]] : []), [from, []]);
  for (const [from, calls] of tries) {
    engine = null;
    revisions = new Map();
    drawn = new Map(); undrawn.clear(); partly.clear();
    drawing = [];
    pasts.clear();
    try {
      postMessage({ type: "progress", text: "Opening the design again" });
      const began = performance.now();
      await start();
      put(from.file.bytes);
      if (engine.open(from.file.bytes.length, from.name)) continue;
      for (const { file, unsettled } of from.past) { put(file.bytes); engine.undo_add(file.bytes.length, unsettled); }
      last = { name: from.name };
      if (from.active) engine.activate(String(from.active.component), JSON.stringify(from.active.path));
      if (JSON.parse(engine.state()).marker !== from.marker) engine.marker(from.marker);
      for (const c of calls) sketch(c);
      kept = from;
      await publish(began, false, say, then);
      return true;
    } catch (e) { if (!stopped(e)) throw e; }
  }
  engine = kept = null;
  drawing = [];
  return false;
}

const CHANGES = new Set(["begin", "do", "drag", "label", "step"]);
/** A call of the open sketch: why it was refused, or "". Those that change it are remembered. */
function sketch(data) {
  let error = "";
  if (data.px) engine.sketch_scale(data.px);
  // A drawing goes in from the file opened last, which may be another when this is done again.
  if (data.call === "do" && data.arg.do === "drawing") { if (data.from) give("drawing_open", ...data.from); else data.from = given.get("drawing_open"); }
  if (data.call === "begin") error = engine.sketch_begin(JSON.stringify(data.arg));
  if (data.call === "do") error = engine.sketch_do(JSON.stringify(data.arg));
  if (data.call === "drag") engine.sketch_drag(...data.arg);
  if (data.call === "label") engine.sketch_label(...data.arg);
  if (data.call === "step") engine.sketch_step(data.arg);
  if (data.call === "cancel") engine.sketch_end(false);
  if (data.call === "cancel" || (data.call === "begin" && !error)) drawing = [];
  if (!error && CHANGES.has(data.call)) drawing.push(data);
  return error;
}

async function handle(data) {
  const before = deadly.get(question(data));
  if (before) return answerStopped(data, before);
  await start();
  postMessage({ type: "began" });
  const began = performance.now();
  if (data.type === "open") {
    revisions = new Map();
    drawn = new Map(); undrawn.clear(); partly.clear();
    const bytes = new Uint8Array(data.bytes);
    put(bytes);
    const error = engine.open(bytes.length, data.name);
    if (error) throw new Error(error);
    last = { name: data.name };
    drawing = [];
    await publish(began, true);
  } else if (data.type === "set") {
    const error = engine.set(data.name, data.expression);
    if (error) throw new Error(error);
    await publish(began);
  } else if (data.type === "param") {
    const error = engine.param(JSON.stringify(data));
    if (error) throw new Error(error);
    await publish(began);
  } else if (data.type === "users") {
    postMessage({ type: "users", name: data.name, value: JSON.parse(engine.param_users(data.name)) });
  } else if (data.type === "csv") {
    postMessage({ type: "file", bytes: new TextEncoder().encode(engine.params_csv()), name: last.name + " parameters.csv" });
  } else if (data.type === "sets") {
    const error = engine.set_all(JSON.stringify(data.sets));
    if (error) throw new Error(error);
    await publish(began);
  } else if (data.type === "add") {
    const error = engine.add(JSON.stringify(data.feature));
    if (error) throw new Error(error);
    await publish(began);
  } else if (data.type === "try") {
    // Build the design with the change, send what that changes, and take it out again.
    const error = data.call ? refusal(engine[data.call](...data.args)) : data.set ? engine.try_set(...data.set) : engine.try_step(JSON.stringify(data.feature));
    if (error) return postMessage({ type: "tried", id: data.id, error });
    try {
      const { bodies, features, constructions } = JSON.parse(engine.state());
      const changed = collect(bodies, b => revisions.get(b.key) === b.revision, new Map(drawn));
      postMessage({ type: "tried", id: data.id, bodies, constructions, meshes: changed, note: data.feature ? features.at(-1)?.note : "", chosen: data.feature ? engine.chosen() : "" }, buffers(changed));
    } finally { engine.untry(); }
  } else if (data.type === "sketch") {
    const error = sketch(data);
    if (CHANGES.has(data.call)) deadly.clear();
    if (data.call === "try") return postMessage({ type: "sketch", id: data.id, error, state: JSON.parse(engine.sketch_try(JSON.stringify(data.arg))) });
    if (data.call === "chain") return postMessage({ type: "sketch", id: data.id, error, state: JSON.parse(engine.sketch_chain(data.arg)) });
    if (data.call === "follows") return postMessage({ type: "sketch", id: data.id, error: "", state: JSON.parse(engine.sketch_follows()) });
    if (data.call === "copy") return postMessage({ type: "sketch", id: data.id, error, state: JSON.parse(engine.sketch_copy(JSON.stringify(data.arg))) });
    postMessage({ type: "sketch", id: data.id, error, state: JSON.parse(data.call === "shape" ? engine.sketch_shape(data.arg) : engine.sketch_state()) });
  } else if (data.type === "sketched") {
    const error = engine.sketch_end(true);
    if (error) throw new Error(error);
    const calls = drawing;
    drawing = [];
    try { await publish(began); } catch (e) { drawing = calls; throw e; }
  } else if (data.type === "paint") {
    const error = engine.paint(data.body, ...(data.color || [-1, 0, 0]), data.opacity ?? 1);
    if (error) throw new Error(error);
    await publish(began);
  } else if (data.type === "step") {
    const error = data.act === "delete" ? engine.delete_step(data.index) : data.act === "rename" ? engine.rename(data.index, data.name) : engine.suppress(data.index, data.act === "suppress");
    if (error) throw new Error(error);
    await publish(began);
  } else if (data.type === "undo" || data.type === "redo") {
    engine[data.type]();
    await publish(began);
  } else if (data.type === "marker") {
    engine.marker(data.index);
    await publish(began);
  } else if (data.type === "faces") {
    postMessage({ type: "info", body: data.body, revision: data.revision, value: JSON.parse(engine.faces(data.body)) });
  } else if (data.type === "between") {
    postMessage({ type: "between", id: data.id, value: JSON.parse(engine.between(JSON.stringify(data.items))) });
  } else if (data.type === "cells") {
    postMessage({ type: "cells", key: data.key, value: JSON.parse(engine.cells(JSON.stringify(data.feature))) });
  } else if (data.type === "measure") {
    postMessage({ type: "info", body: data.body, revision: data.revision, own: JSON.parse(engine.measure(data.body)) });
  } else if (data.type === "inputs") {
    postMessage({ type: "info", feature: data.feature, revision: data.revision, value: JSON.parse(engine.inputs(data.feature)) });
  } else if (data.type === "part") {
    // What a part of the page asks (parts.js): a question, a change, a file, or to take files.
    if (data.as === "bytes") {
      const text = give(data.call, data.files, data.more), error = refusal(text);
      if (error) throw new Error(error);
      given.set(data.call, [data.files, data.more]);
      return postMessage({ type: "part", id: data.id, value: text.startsWith("{") ? JSON.parse(text) : {} });
    }
    if (data.as === "made") {
      // An answer and the file that goes with it.
      const text = give(data.call, data.files, data.more), error = refusal(text);
      if (error) throw new Error(error);
      const bytes = get(engine.exported());
      return postMessage({ type: "part", id: data.id, value: { ...JSON.parse(text), bytes } }, [bytes.buffer]);
    }
    if (data.as === "design") {
      const size = engine.save();
      if (size < 0) throw new Error("The design could not be read.");
      const bytes = get(size);
      return postMessage({ type: "part", id: data.id, value: bytes }, [bytes.buffer]);
    }
    if (data.as === "numbers") {
      // The export puts them in the memory and says how many bytes they take.
      const value = new Float32Array(get(engine[data.call](...data.args)).buffer);
      return postMessage({ type: "part", id: data.id, value }, [value.buffer]);
    }
    const text = String(data.files ? give(data.call, data.files, data.args) : engine[data.call](...data.args)), error = data.as === "question" ? "" : refusal(text);
    if (error) throw new Error(error);
    if (data.as === "taken") {
      const value = get(engine.exported());
      return postMessage({ type: "part", id: data.id, value }, [value.buffer]);
    }
    if (data.as === "file") {
      const bytes = get(engine.exported());
      postMessage({ type: "file", bytes, name: (data.name || last.name) + "." + data.ending }, [bytes.buffer]);
    }
    const answer = () => postMessage({ type: "part", id: data.id, value: text.startsWith("{") || data.as === "question" ? JSON.parse(text) : {} });
    if (data.as === "change") await publish(began, false, undefined, answer);
    else answer();
  } else if (data.type === "export") {
    const error = engine.export(data.kind === "step" ? "step " + new Date().toISOString().slice(0, 19) : data.kind, JSON.stringify(data.bodies));
    if (error) throw new Error(error);
    const bytes = get(engine.exported());
    postMessage({ type: "file", bytes, name: last.name + (data.kind.endsWith(" laid") ? " to print." : ".") + data.kind.replace(" laid", ""), note: [data.note, engine.export_lacks()].filter(Boolean).join(" ") }, [bytes.buffer]);
  } else if (data.type === "save") {
    const note = engine.keep_view(JSON.stringify(data.view || { bodies: {}, constructions: [] }));
    const size = engine.save();
    if (size < 0) throw new Error("The design could not be saved.");
    const bytes = get(size);
    postMessage({ type: "file", bytes, name: last.name + (bytes[0] === 0x50 && bytes[1] === 0x4b ? ".sc" : ".solidcraft"), note, design: true }, [bytes.buffer]);
  }
}

/** Why a change was refused, or "": it answers that itself, or an object with `error`. */
const refusal = text => (text.startsWith("{") ? JSON.parse(text).error || "" : text);

// What is only asked for or shown; anything else would have changed the design.
const asks = new Set(["try", "sketch", "users", "csv", "faces", "between", "cells", "measure", "inputs", "export", "save"]);

const isChange = data => (data.type === "part" ? data.as === "change" : !asks.has(data.type));
/** The answer to what stopped the engine: the page counts on one to each thing it asked. */
function answerStopped(data, why, ended = why === ENDED) {
  const text = data.type === "open" ? why + (ended ? "" : " This port can't build that design.") : isChange(data) ? why + " That change was left out." : why;
  if (data.type === "part") postMessage({ type: "part", id: data.id, as: data.as, error: text });
  else if (data.type === "try") postMessage({ type: "tried", id: data.id, error: why + (ended ? " Change something for another preview, or click OK to go without." : " This can't be made here.") });
  else if (data.type === "sketch") postMessage({ type: "sketch", id: data.id, error: why + " That was left out.", state: engine && !question(data) ? JSON.parse(engine.sketch_state()) : null });
  else if (data.type !== "between" && data.type !== "cells") postMessage({ type: "error", was: data.type, message: text });
}

const ENDED = "You stopped it.";
/** The engine stopped at `data`, or was ended there: go on with the design as it was, and say so. */
async function recover(data, why, others = []) {
  const had = kept, asked = question(data);
  if (asked) deadly.set(asked, why);
  const lost = [had?.more ? `Only the last ${had.more} changes can still be undone.` : "", had?.redo ? "What you had undone can't be brought back any more." : ""].filter(Boolean).map(s => " " + s).join("");
  const answer = there => { answerStopped(data, data.type === "open" && there ? why + " The design from before is open again." : why, why === ENDED); for (const d of others) answerStopped(d, why); };
  const there = await reopen(data.type === "open" ? {} : isChange(data)
    ? { title: "The last change was left out", text: `${why} Your design is open again as it was before that change.${lost}` }
    : { note: `${why} Your design is open again as it was.${lost}` }, () => answer(true));
  if (!there) answer(false);
  if (!there && had && data.type !== "open") postMessage({ type: "lost", text: `${why} The design could not be opened again. Open it from its file.` });
}

/** Go on where the page ended the worker before this one: `left` is what it was at, and the changes that were still to come. */
async function resume(data) {
  ({ kept, drawing, program } = data);
  const all = k => (k ? [k.file, ...k.past.map(p => p.file), ...all(k.before)] : []);
  for (const f of all(kept)) { there.add(f.id); files = Math.max(files, f.id); }
  for (const [call, list] of data.given) given.set(call, list);
  if (data.done) {
    measuring = false;
    await reopen({ note: ENDED + " The design is as it was, but its volumes and areas can't be told until it is opened anew." }, () => { for (const d of data.left) answerStopped(d, ENDED); });
  } else if (data.left.length) await recover(data.left[0], ENDED, data.left.slice(1));
}

// One request after the other.
let queue = Promise.resolve(), told = null;
onmessage = ({ data }) => {
  queue = queue.then(() => (data.type === "resume" ? resume(data) : handle(data))).catch(async e => {
    if (stopped(e)) await recover(data, `The modelling engine stopped (${e.message}).`);
    else if (data.type === "part") postMessage({ type: "part", id: data.id, as: data.as, error: String(e.message || e) });
    else postMessage({ type: "error", was: data.type, message: String(e.message || e) });
    if (e.unloaded) postMessage({ type: "unloaded", text: e.message });
  }).catch(e => postMessage({ type: "lost", text: String(e.message || e) }))
    .then(() => { const call = drawing.at(-1); postMessage({ type: "ended", drawn: drawing.length, ...(call !== told && { call }) }); told = call; });
};
postMessage({ type: "loaded" });
