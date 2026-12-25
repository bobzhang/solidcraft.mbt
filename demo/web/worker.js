// Runs the MoonBit port (engine.wasm, built for wasm-gc) beside the page, so the page never waits for it.
// Files and meshes cross through the engine's linear memory; everything else is text.
let engine = null, last = null, revisions = new Map();

async function start() {
  if (engine) return engine;
  const options = { builtins: ["js-string"], importedStringConstants: "_" };
  let answer;
  try {
    answer = await fetch("engine.wasm");
    if (!answer.ok) throw new Error(`the server answered ${answer.status} for engine.wasm`);
    const { instance } = await WebAssembly.instantiate(await answer.arrayBuffer(), {}, options);
    engine = instance.exports;
    for (const [call, files] of given) give(call, files);
  } catch (e) {
    if (answer?.ok) throw new Error("This browser cannot run WebAssembly with garbage collection and JavaScript strings. Chrome 130, Firefox 134 or Safari 26 and later can. (" + e.message + ")");
    throw e;
  }
  return engine;
}

const given = new Map(); // files such as fonts, which a new engine needs again
/** Put files in the memory one after the other and tell the engine their lengths; "" or why not. */
function give(call, files) {
  engine.reserve(files.reduce((n, f) => n + f.length, 0));
  let at = 0;
  for (const f of files) { new Uint8Array(engine.memory.buffer, at, f.length).set(f); at += f.length; }
  return refusal(engine[call](...files.map(f => f.length)));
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
/** The meshes of the bodies that `skip` doesn't let out. Another place of a body whose mesh the page has is sent as that. */
function collect(bodies, skip, drawn, each) {
  const out = [], keys = new Map(bodies.map(b => [b.key, b.revision]));
  const places = new Map();
  for (const b of bodies) if (b.at) places.set(b.own, (places.get(b.own) || 0) + 1);
  for (const [own, base] of drawn) if (keys.get(base.key) !== base.revision) drawn.delete(own);
  bodies.forEach((b, i) => {
    if (skip(b)) return;
    each?.();
    const base = b.at && drawn.get(b.own);
    if (base && base.key !== b.key) return out.push([b.key, { of: base.key, turn: between(b.at, base.at) }]);
    const m = mesh(i);
    if (!m) return;
    if (places.get(b.own) >= 100) m.rough = mesh(i, true); // for those far away
    out.push([b.key, m]);
    if (b.at) drawn.set(b.own, { key: b.key, revision: b.revision, at: b.at });
  });
  return out;
}
let drawn = new Map(); // body, wherever it is -> the place whose mesh the page has

const buffers = meshes => meshes.filter(([, m]) => m.positions).flatMap(([, m]) => [m, m.rough]).filter(m => m)
  .flatMap(m => [m.positions, m.normals, m.faces, m.triangles, m.edges, m.edgeOf].map(a => a.buffer));

/** Tell the page how the design stands, with the meshes of the bodies it has not seen. */
function publish(began, opened = false) {
  const state = JSON.parse(engine.state());
  let changed = 0;
  const meshes = collect(state.bodies, b => revisions.get(b.key) === b.revision, drawn, () => {
    if (++changed % 100 === 0) postMessage({ type: "progress", text: `Drawing ${changed} bodies` });
  });
  revisions = new Map(state.bodies.map(b => [b.key, b.revision]));
  if (opened) state.hiddenConstructions = JSON.parse(engine.hidden_constructions());
  state.times = { total: performance.now() - began, changed };
  postMessage({ type: "state", state, meshes, opened }, buffers(meshes));
  // Measuring comes last, so the design is on screen sooner.
  postMessage({ type: "measures", of: state.bodies.map(b => b.revision), value: JSON.parse(engine.measures()) });
}

async function handle(data) {
  await start();
  const began = performance.now();
  if (data.type === "open") {
    revisions = new Map();
    drawn = new Map();
    last = { name: data.name, bytes: data.bytes.slice(0) };
    const bytes = new Uint8Array(data.bytes);
    put(bytes);
    const error = engine.open(bytes.length, data.name);
    if (error) throw new Error(error);
    publish(began, true);
  } else if (data.type === "set") {
    const error = engine.set(data.name, data.expression);
    if (error) throw new Error(error);
    publish(began);
  } else if (data.type === "param") {
    const error = engine.param(JSON.stringify(data));
    if (error) throw new Error(error);
    publish(began);
  } else if (data.type === "users") {
    postMessage({ type: "users", name: data.name, value: JSON.parse(engine.param_users(data.name)) });
  } else if (data.type === "csv") {
    postMessage({ type: "file", bytes: new TextEncoder().encode(engine.params_csv()), name: last.name + " parameters.csv" });
  } else if (data.type === "sets") {
    const error = engine.set_all(JSON.stringify(data.sets));
    if (error) throw new Error(error);
    publish(began);
  } else if (data.type === "add") {
    const error = engine.add(JSON.stringify(data.feature));
    if (error) throw new Error(error);
    publish(began);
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
    let error = "";
    if (data.call === "begin") error = engine.sketch_begin(JSON.stringify(data.arg));
    if (data.call === "do") error = engine.sketch_do(JSON.stringify(data.arg));
    if (data.call === "drag") engine.sketch_drag(...data.arg);
    if (data.call === "label") engine.sketch_label(...data.arg);
    if (data.call === "step") engine.sketch_step(data.arg);
    if (data.call === "cancel") engine.sketch_end(false);
    if (data.px) engine.sketch_scale(data.px);
    if (data.call === "try") return postMessage({ type: "sketch", id: data.id, error, state: JSON.parse(engine.sketch_try(JSON.stringify(data.arg))) });
    postMessage({ type: "sketch", id: data.id, error, state: JSON.parse(data.call === "shape" ? engine.sketch_shape(data.arg) : engine.sketch_state()) });
  } else if (data.type === "sketched") {
    const error = engine.sketch_end(true);
    if (error) throw new Error(error);
    publish(began);
  } else if (data.type === "paint") {
    const error = engine.paint(data.body, ...(data.color || [-1, 0, 0]), data.opacity ?? 1);
    if (error) throw new Error(error);
    publish(began);
  } else if (data.type === "step") {
    const error = data.act === "delete" ? engine.delete_step(data.index) : data.act === "rename" ? engine.rename(data.index, data.name) : engine.suppress(data.index, data.act === "suppress");
    if (error) throw new Error(error);
    publish(began);
  } else if (data.type === "undo" || data.type === "redo") {
    engine[data.type]();
    publish(began);
  } else if (data.type === "marker") {
    engine.marker(data.index);
    publish(began);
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
      const error = give(data.call, data.files);
      if (error) throw new Error(error);
      given.set(data.call, data.files);
      return postMessage({ type: "part", id: data.id, value: {} });
    }
    if (data.as === "design") {
      const size = engine.save();
      if (size < 0) throw new Error("The design could not be read.");
      const bytes = get(size);
      return postMessage({ type: "part", id: data.id, value: bytes }, [bytes.buffer]);
    }
    const text = engine[data.call](...data.args), error = data.as === "question" ? "" : refusal(text);
    if (error) throw new Error(error);
    if (data.as === "file") {
      const bytes = get(engine.exported());
      postMessage({ type: "file", bytes, name: (data.name || last.name) + "." + data.ending }, [bytes.buffer]);
    }
    if (data.as === "change") publish(began);
    postMessage({ type: "part", id: data.id, value: text.startsWith("{") || data.as === "question" ? JSON.parse(text) : {} });
  } else if (data.type === "export") {
    const error = engine.export(data.kind === "step" ? "step " + new Date().toISOString().slice(0, 19) : data.kind, JSON.stringify(data.bodies));
    if (error) throw new Error(error);
    const bytes = get(engine.exported());
    postMessage({ type: "file", bytes, name: last.name + "." + data.kind, note: [data.note, engine.export_lacks()].filter(Boolean).join(" ") }, [bytes.buffer]);
  } else if (data.type === "save") {
    const note = engine.keep_view(JSON.stringify(data.view || { bodies: {}, constructions: [] }));
    const size = engine.save();
    if (size < 0) throw new Error("The design could not be saved.");
    const bytes = get(size);
    postMessage({ type: "file", bytes, name: last.name + ".solidcraft", note }, [bytes.buffer]);
  }
}

/** Why a change was refused, or "": it answers that itself, or an object with `error`. */
const refusal = text => (text.startsWith("{") ? JSON.parse(text).error || "" : text);

// One request after the other.
let queue = Promise.resolve();
onmessage = ({ data }) => {
  queue = queue.then(() => handle(data)).catch(e => {
    if (e instanceof WebAssembly.RuntimeError || e instanceof RangeError) {
      engine = null; // its memory may be half changed: start afresh with the design as it was opened
      revisions = new Map();
      drawn = new Map();
      postMessage({ type: "error", was: data.type, message: "The modelling engine stopped on this design (" + e.message + "). Open it again to go on." });
      if (data.type === "part") postMessage({ type: "part", id: data.id, error: "The modelling engine stopped." });
    } else if (data.type === "part") postMessage({ type: "part", id: data.id, as: data.as, error: String(e.message || e) });
    else postMessage({ type: "error", was: data.type, message: String(e.message || e) });
  });
};
