// The window round the 3D view: the design's bodies, history, parameters and measurements.
// All modelling happens in worker.js, which runs the MoonBit port.
import { View, V, another, placed, setFrame, sideOf } from "./view.js";
import { icon, kindIcon, addIcons } from "./icons.js";
import { beside } from "./beside.js";
import { Sketcher, SKETCH_TOOLS, CONSTRAINTS, keptAs } from "./sketch.js";
import { PARTS } from "./parts.js";
import { SECTIONS, FAMILIES, ANCHORS, standard, sizesOf, keepSize } from "./profiles.js";

const $ = s => document.querySelector(s), el = (tag, props = {}, ...kids) => {
  const e = Object.assign(document.createElement(tag), props);
  e.append(...kids);
  return e;
};
const ico = name => { const t = document.createElement("template"); t.innerHTML = icon(name); return t.content.firstChild; };
const num = (x, d = 3) => (x == null ? "–" : x.toLocaleString("en-GB", { minimumFractionDigits: 0, maximumFractionDigits: d }));
const store = { get: k => { try { return localStorage.getItem(k); } catch { return null; } }, set: (k, v) => { try { localStorage.setItem(k, v); } catch { /* private window */ } } };

let state = null, reference = null, sample = null, first = null;
const meshes = new Map(); // body key -> mesh
const hidden = new Map(); // body key -> shown or not, where the viewer changed it
let selected = null, selectedFeature = null, tab = "params", isolate = null, playing = null, fresh = true, opening = 0;

const view = (() => {
  try { return new View($("#view")); } catch (e) { fail(String(e.message || e)); return null; }
})();
/** How much of the 3D view the panels cover, so a design is framed in what is left. */
if (view) view.covered = () => {
  // Views beside each other stand between the panels: only the toolbar is over the lower ones.
  if (view.tiled) { const a = $("#view").getBoundingClientRect(), b = $("main").getBoundingClientRect(); return { left: 0, right: 0, bottom: b.bottom - a.bottom < 4 ? 60 : 0 }; }
  const all = $("#view").getBoundingClientRect(), of = id => { const e = $(id), r = e.getBoundingClientRect(); return e.hidden || !r.width || r.height < all.height * 0.3 ? null : r; };
  const l = of("#browser"), r = of("#side"), wide = all.width > 700;
  return { left: wide && l ? l.right - all.left : 0, right: wide && r ? all.right - r.left : 0, bottom: wide ? 60 : r ? all.bottom - r.top : 0 };
};
/** What takes long, in words while nothing else says it; it can be ended. */
let lasting = "";
const worker = beside(what => {
  const was = lasting;
  lasting = !what ? "" : what === "measures" ? "Measuring the bodies" : what === "try" ? "Working on the preview" : "Still working";
  $("#stop").hidden = !what;
  if (what ? !$("#busy").textContent : $("#busy").textContent === was) busy();
});
$("#stop").onclick = () => { busy("Stopping"); worker.stop(); };
worker.onerror = e => unloaded("The modelling engine did not start" + (e.message ? ` (${e.message}).` : "."));

/** The engine can't be had: the page can only be loaded again, and what was made be saved before. */
function unloaded(text) {
  const kept = worker.kept();
  fail(text + (kept ? " Save your design before you reload the page." : " The connection may have broken off."), "The modelling engine could not be loaded");
  $("#dialog .end").replaceChildren(...(kept ? [el("button", { className: "second", textContent: "Save the design", onclick: () => download(kept.bytes, kept.name + (new Uint8Array(kept.bytes)[0] === 0x50 ? ".sc" : ".solidcraft")) })] : []), el("button", { className: "primary", textContent: "Reload", onclick: () => location.reload() }));
}

function fail(message, title = "That did not work") {
  busy();
  const d = $("#dialog");
  d.replaceChildren(el("h2", { textContent: title }), el("p", { textContent: message }), el("div", { className: "end" }, el("button", { className: "primary", textContent: "OK", onclick: () => d.close() })));
  if (!d.open) d.showModal();
}
/** What is being done; without a text nothing is, and what was said last goes too, but for what stays its time. */
function busy(text) {
  if (!text && !lasting && Date.now() < stays.until) return tell(stays.text);
  told = false;
  $("#busy").textContent = text || lasting;
  $("#busy").classList.remove("told");
  $("#busy").classList.toggle("on", !!(text || lasting));
}

// ---------------------------------------------------------------- the engine
let asked = 0, waiting = null, serial = 0, told = false, stays = { text: "", until: 0 };
function ask(message, text, transfer = []) {
  if (message.type === "set" && asked) { waiting = [message, text]; return; } // the newest value wins
  asked++;
  busy(text);
  worker.postMessage(message, transfer);
}
worker.onmessage = ({ data }) => {
  if (data.type === "progress") return busy(data.text);
  if (data.type === "sketch") { const then = answers.get(data.id); answers.delete(data.id); return then?.(data.state, data.error); }
  if (data.type === "users") return showUsers(data);
  if (data.type === "part") {
    const [done, not] = answers.get(data.id);
    answers.delete(data.id);
    if (data.error && data.as === "change") { asked = Math.max(0, asked - 1); if (!asked) busy(); }
    return data.error ? not(new Error(data.error)) : done(data.value);
  }
  if (data.type === "measures") {
    if (state?.bodies.length === data.of.length && state.bodies.every((b, i) => b.revision === data.of[i])) {
      state.bodies.forEach((b, i) => Object.assign(b, data.value[i], { measured: true }));
      if (state.bodies.some(b => b.faulty)) renderTree();
      renderPane();
    }
    return;
  }
  if (data.type === "tried") return tried(data);
  if (data.type === "between") return measuredItems(data);
  if (data.type === "cells") return foundCells(data);
  if (data.type === "unloaded") return unloaded(data.text);
  if (data.type === "lost") return fail(data.text, "The modelling engine stopped");
  if (data.type === "again") return openedAgain(data);
  asked = Math.max(0, asked - 1);
  if (data.type === "error") { presses = []; busy(); endTrial(); if (data.was === "open") opening--; if (data.was === "open") fail(data.message, "The design could not be opened"); else if (sketcher?.ending) { sketcher.ending = false; sketcher.error = data.message; } else if (tool?.waiting) { tool.waiting = false; tool.error = data.message; } else note(data.message); if (state) renderPane(); }
  if (data.type === "info") {
    if (!told) busy();
    if (state && data.revision === state.serial) { data.own ? Object.assign(state.bodies[data.body], data.own) : data.body != null ? (state.bodies[data.body].faceInfo = data.value) : (state.features[data.feature].inputs = data.value); renderPane(); }
    return;
  }
  if (data.type === "file") { busy(); download(data.bytes, data.name); if (data.design) for (const p of parts) p.saved?.(); if (data.note) note(data.note); }
  if (data.type === "state") {
    // A design that another was opened after is not shown.
    if (data.opened) { if (--opening) return; fresh = true; }
    const empty = !data.opened && state && !state.bodies.length;
    endTrial(true);
    for (const [key, mesh] of data.meshes) meshes.set(key, mesh.of ? another(meshes.get(mesh.of), mesh.turn) : mesh);
    const live = new Set(data.state.bodies.filter(b => !b.undrawn).map(b => b.key)); // (not the picture of what a body was before)
    for (const key of [...meshes.keys()]) if (!live.has(key)) meshes.delete(key);
    const before = new Set(data.opened ? [] : state?.bodies.filter(b => b.undrawn).map(b => b.key)), unseen = data.state.bodies.filter(b => b.undrawn && !before.has(b.key));
    state = data.state;
    state.serial = ++serial;
    if (fresh) { designs++; bar.only = null; bar.unlisted = false; }
    if (fresh) first = { steps: state.features.length, params: valuesOf(state) };
    const own = tool?.own;
    if (tool?.waiting) { tool = null; view?.mark([]); tab = "about"; selectedFeature = own ? own.index : state.features.length - 1; } else if (tool) { tool = null; view?.mark([]); }
    if (sketcher?.on && (sketcher.ending || fresh)) {
      const made = sketcher.ending && !sketcher.editing && sketcher.state?.profiles.length;
      if (sketcher.ending && !sketcher.editing) keptAs(sketcher.home.sketch, String(state.features.find(f => f.type === "sketch" && !sketcher.before.has(f.id))?.id ?? ""));
      sketcher.ending = false;
      sketcher.end();
      if (made) { show(); busy(); view.look("home"); startTool("extrude"); return; }
    }
    if (!tool && sketcher?.shape) showShape();
    if (tool?.kind === "measure") { tool.items = []; measureItems(); } // the numbers of faces may be others now
    if (fresh) { hidden.clear(); selected = selectedFeature = isolate = null; tool = null; }
    show();
    if (cut) setCut(fresh ? null : cut);
    for (const p of parts) p.changed?.(!!data.opened, origin);
    if (part) renderPane();
    // Something else changed the design while a step's tool was open.
    if (own && !data.opened && state.marker === own.index) own.left();
    if (empty && !trialFitted && state.bodies.length) view?.fit(null, 300);
    busy();
    if (unseen.length) {
      const text = unseen.length === 1 ? `${unseen[0].name} is built, but this port can't draw it yet.` : `${unseen.length} bodies are built, but this port can't draw them yet.`, more = stays.until > Date.now();
      note(more ? `${text} ${stays.text}` : text, more);
    }
  }
  if (!asked) stepping = false;
  if (!asked && presses.length) step(presses.shift());
  if (!asked && waiting) { const [m, t] = waiting; waiting = null; ask(m, t); }
};

/** The engine stopped and has the design again as it was before that: what is open stays open. */
function openedAgain(data) {
  presses = [];
  view?.setTrial(null);
  meshes.clear();
  for (const [key, mesh] of data.meshes) meshes.set(key, mesh.of ? another(meshes.get(mesh.of), mesh.turn) : mesh);
  state = data.state;
  state.serial = ++serial;
  show();
  if (cut) setCut(cut);
  for (const p of parts) p.changed?.(false);
  if (part) renderPane();
  busy();
  if (data.title) fail(data.text, data.title);
  else if (data.note) note(data.note);
}

/** Ask the engine about the open sketch; the answer goes to `then`. */
const answers = new Map();
let calls = 0, designs = 0; // questions about the sketch, and designs opened
function callSketch(message, then) {
  answers.set(++calls, then);
  worker.postMessage({ type: "sketch", id: calls, px: view?.canvas.clientHeight ? sketcher.px() : 0.1, ...message });
}
const sketcher = view && new Sketcher(view, $("#ink"), callSketch, () => { sliceSketch(); openLines(); renderTools(); renderPane(); });
/** The lines of the design's own sketches are drawn again when one of them is opened or left. */
let opened = "";
function openLines() { const now = page.sketchOpen(); if (now === opened) return; opened = now; page.part("sketches").themed(); }
function startSketch(where) {
  if (!sketcher || !state) return;
  if (tool?.own) return endTool();
  stop(); page.close();
  callSketch({ call: "begin", arg: where }, (sketch, error) => {
    if (error) { if (tool) { tool.error = error; renderPane(); } else note(error); return; }
    tool = null; selected = selectedFeature = null; view.mark([]);
    view.setLooks(looks()); syncPicked(); renderTree(); markChips();
    sketcher.editing = where.sketch ?? null;
    sketcher.home = { design: designs, sketch: where.sketch ?? "new " + calls };
    sketcher.says = note;
    const m = where.face && meshes.get(where.face.body), around = [];
    if (m) for (let k = 0; k < m.faces.length; k++) if (m.faces[k] === where.face.face) around.push(placed(m, [...m.positions.subarray(k * 3, k * 3 + 3)]));
    sketcher.measuredIn(state.units, state.unitSize);
    sketcher.begin(sketch, around);
  });
}
function endSketch(keep) {
  if (!keep) return callSketch({ call: "cancel" }, () => sketcher.end());
  sketcher.finish(true);
  fresh = false;
  sketcher.ending = true;
  sketcher.before = new Set(state.features.map(f => f.id));
  ask({ type: "sketched" }, "Building");
}
/** The sketch a tool takes its regions or lines from, drawn over the view. */
const usedSketch = () => { const f = tool && TOOLS[tool.kind].fields.find(f => f.sketch && (!f.when || f.when(tool.values))); return (f && tool.values[f.key]) || ""; };
function showShape() {
  const id = usedSketch(), lines = tool && !TOOLS[tool.kind].regions;
  sketcher.regions = new Map(); sketcher.line = null; sketcher.lines = new Set(tool?.own?.lines(id));
  if (!id) { sketcher.shape = null; return sketcher.redraw(); }
  callSketch({ call: "shape", arg: id }, shape => { if (usedSketch() === id) { sketcher.shape = lines ? { ...shape, profiles: [] } : shape; tool.own?.shaped(sketcher.shape, id, sketcher); sketcher.redraw(); if (tool.own) renderPane(); } });
}

let noteTimer;
/** Say something for a few seconds; what is said only once can stay that long whatever else happens. */
function note(text, stay) {
  stays = { text, until: stay === true ? Date.now() + 15000 : 0 };
  busy();
  tell(text);
  clearTimeout(noteTimer);
  noteTimer = setTimeout(() => { if (!asked) busy(); }, stay === true ? 15100 : 9000);
}
function tell(text) {
  $("#busy").textContent = text;
  $("#busy").classList.remove("on");
  $("#busy").classList.add("told");
  told = true;
}

const SAMPLES = [
  { id: "new", name: "New design", about: "Empty. Start with a box or a cylinder." },
  { id: "SELENE-showcase", file: "designs/SELENE-showcase.solidcraft", name: "SELENE rover", about: "1,418 bodies in 3,378 steps. Change solar_tilt or wall.", around: /^(?!Track|Tread mark)/ },
  { id: "plate", file: "designs/plate.solidcraft", name: "Mounting plate", about: "A sketch, holes, a boss, a fillet and a chamfer. All of its 8 sizes can be changed." },
  { id: "enclosure", file: "designs/enclosure.solidcraft", name: "Enclosure", about: "A shelled case with screw posts and a lid. Change its size or its wall." },
  { id: "pulley", file: "designs/pulley.solidcraft", name: "Pulley", about: "One sketched section turned round an axis, with a keyway." },
  { id: "tumblers", file: "designs/tumblers.solidcraft", name: "Tumblers in a room", about: "69 bodies: two glasses, a table, a sofa and the room round them.", around: /^(?!Room floor|Rear|Left plaster|Window|Blind)/ },
  { id: "assembly", file: "designs/large-assembly.solidcraft", name: "Large assembly", about: "1,936 drilled plates, SolidCraft's own test of speed. One plate, drawn in every place." },
  { id: "coffee", file: "designs/coffee.solidcraft", name: "Espresso machine", about: "32 bodies, most of them hollowed, rounded or turned.", around: /^(?!Studio floor)/ },
];
async function openSample(s) {
  if (s.id === "new") { reference = null; sample = null; return openBytes(new TextEncoder().encode('{"format":"solidcraft/99","name":"Untitled","units":"mm","next_id":1,"params":[],"features":[]}').buffer, "Untitled"); }
  busy("Fetching " + s.name);
  try {
    const [a, b] = await Promise.all([fetch(s.file), fetch(s.file.replace(/\.solidcraft$/, ".reference.json"))]);
    if (!a.ok) throw new Error(`the server answered ${a.status} for ${s.file}`);
    reference = b.ok ? await b.json() : null;
    sample = s;
    openBytes(await a.arrayBuffer(), s.name);
  } catch (e) { fail(String(e.message || e)); }
}
/** What the design opened last came from, when it is work kept by the browser. */
let origin = null;
function openBytes(buffer, name, from = null) {
  stop();
  origin = from;
  opening++;
  ask({ type: "open", name, bytes: buffer }, "Rebuilding " + name, [buffer]);
}
/** A design with the bodies of a STEP file, as one step of its history. */
function stepDesign(text, file, name) {
  return {
    format: "solidcraft/99", name, units: "mm", next_id: 2, params: [],
    features: [{ type: "import", id: 1, name: "Import1", file, step: text, suppressed: false }],
  };
}
async function openFile(file) {
  if (!file) return;
  if (/\.stl$/i.test(file.name)) return parts.find(p => p.name === "mesh").given(new Uint8Array(await file.arrayBuffer()), file.name);
  reference = null; sample = null;
  const name = file.name.replace(/\.(solidcraft|sc|step|stp)$/i, "");
  let bytes = await file.arrayBuffer();
  if (/\.(step|stp)$/i.test(file.name)) {
    if (!new TextDecoder("latin1").decode(bytes.slice(0, 200)).trimStart().startsWith("ISO-10303-21")) return fail("This is not a STEP file: it doesn't start with ISO-10303-21.");
    // Older files hold accented letters in one byte each.
    let text; try { text = new TextDecoder("utf-8", { fatal: true }).decode(bytes); } catch { text = new TextDecoder("latin1").decode(bytes); }
    bytes = new TextEncoder().encode(JSON.stringify(stepDesign(text, file.name, name))).buffer;
  }
  openBytes(bytes, name);
}
function download(bytes, name) {
  const a = el("a", { href: URL.createObjectURL(new Blob([bytes])), download: name });
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 10000);
}
function setParam(name, expression) {
  const p = state.params.find(p => p.name === name);
  if (!p || p.expression === expression) return;
  fresh = false;
  ask({ type: "set", name, expression }, `Rebuilding with ${name} = ${expression}`);
}
/** A mesh file of the bodies that are shown; it says which had to stay out. */
function exportAs(kind) {
  const lacks = b => b.note && !((b.undrawn || b.partly) && kind === "step"); // (a STEP file needs no triangles)
  const all = state.bodies.map((b, i) => [b, i]).filter(([b]) => shown(b)), out = all.filter(([b]) => lacks(b)).map(([b]) => b.name);
  const bodies = all.filter(([b]) => !lacks(b)).map(([, i]) => i);
  const names = list => list.slice(0, 5).join(", ") + (list.length > 5 ? ` and ${list.length - 5} more` : "");
  if (!bodies.length) return note(`No body is shown that could be exported${out.length ? `, because they could not be built or drawn whole: ${names(out)}` : ""}.${kind !== "step" && all.some(([b]) => b.undrawn || b.partly) ? " A STEP file can have the ones that are built." : ""}`);
  const faulty = bodies.filter(i => state.bodies[i].faulty).map(i => state.bodies[i].name);
  ask({ type: "export", kind, bodies, note: [out.length && `Not in the file, because they could not be built or drawn whole: ${names(out)}.`, faulty.length && `Their shape is probably faulty in the file, as their volume can't be worked out: ${names(faulty)}.`].filter(Boolean).join(" ") }, "Exporting");
}
/** Undo and Redo pressed while one of them is at work: they follow it. */
let stepping = false, presses = [];
function step(type) {
  if (asked) { if (stepping && presses.length < 50) presses.push(type); return; }
  if (!state || !(type === "undo" ? state.canUndo : state.canRedo)) return;
  fresh = false;
  stepping = true;
  ask({ type }, "Rebuilding");
}
function goTo(marker) {
  fresh = false;
  ask({ type: "marker", index: marker }, "Rolling the history");
}

// ---------------------------------------------------------------- showing it
const shown = b => (isolate ? isolate.has(b.key) : hidden.has(b.key) ? hidden.get(b.key) : b.shown);
/** A colour for each body in place of its own, while they are told apart by it: b => [r, g, b]. */
let coloured = null;
const looks = () => state.bodies.map(b => ({ sheet: b.sheet, edgeless: b.edgeless, off: b.off, color: coloured?.(b) || b.color, opacity: b.off ? b.opacity * 0.35 : b.opacity, faces: coloured ? null : b.faceLooks, shown: shown(b), picked: tool?.bodies.includes(b.key) || (selected?.body === b.key && selected.face == null) }));
let framed = null; // the design's own front and top, as the cameras have them
const indexOf = key => state.bodies.findIndex(b => b.key === key);

function show() {
  $("#docname").textContent = state.name || "Untitled";
  document.title = (state.name ? state.name + " · " : "") + "SolidCraft in MoonBit";
  if (selected && indexOf(selected.body) < 0) selected = null;
  if (view) {
    const m = new Map();
    state.bodies.forEach((b, i) => { const x = meshes.get(b.key); if (x) m.set(i, x); });
    for (const [i, x] of m) x.sheet = state.bodies[i].sheet;
    if (JSON.stringify(state.frame) !== JSON.stringify(framed)) {
      // Every view goes on showing what it shows.
      const cams = [view.cam, view.anim?.to, ...parts.flatMap(p => p.cameras?.() || [])].filter(Boolean), kept = cams.map(c => c.kept());
      setFrame(framed = state.frame);
      cams.forEach((c, i) => c.take(kept[i]));
    }
    view.unit = state.unitSize;
    view.setScene(m, looks());
    syncPicked();
    if (fresh) { hiddenConstructed.clear(); for (const id of state.hiddenConstructions || []) hiddenConstructed.add(id); }
    showConstructed();
  }
  renderTools(); renderTree(); renderHistory(); renderPane();
  if (fresh && view) { view.cam.setView("home"); view.fit(sample?.around && new Set(state.bodies.flatMap((b, i) => sample.around.test(b.name) ? [i] : [])), 0); }
  fresh = false;
}
function relook() { view?.setLooks(looks()); part?.looked?.(); renderTree(); }
function syncPicked() { if (view) selected && selected.face != null ? view.setPicked(indexOf(selected.body), selected.face) : view.setPicked(null); }
function select(body, face = null, point = null, reveal = false) {
  selected = body == null ? null : { body, face, point };
  if (selectedFeature != null) { selectedFeature = null; showConstructed(); }
  if (body != null) tab = "about";
  view?.setLooks(looks());
  syncPicked();
  if (reveal && body != null) for (let id = state.bodies[indexOf(body)].component, n = 0; id && n < 99; n++) { open.add(id); id = state.components.find(c => c.id === id)?.parent; }
  renderTree(); renderPane(); markChips();
  if (reveal) $("#tree .on")?.scrollIntoView({ block: "nearest" });
}

// ---------------------------------------------------------------- toolbar
function renderTools() {
  const tool = (id, name, text, act, o = {}) => { const b = el("button", { className: "tool", id: "t-" + id, title: o.title || text, disabled: !!o.off, onclick: act }, ico(name), text); if (o.on != null) b.setAttribute("aria-pressed", o.on); return b; };
  const group = (...b) => el("div", { className: "group" }, ...b);
  if (sketcher?.on) {
    const s = sketcher.state, picked = sketcher.points.size + sketcher.curves.size, k = sketcher;
    return $("#tools").replaceChildren(
      group(tool("finish", "done", "Finish", () => endSketch(true), { title: "Keep the sketch" }), tool("cancel", "cancel", "Cancel", () => endSketch(false), { title: "Leave without keeping the changes" })),
      group(tool("undo", "undo", "Undo", () => k.step(true), { off: !s.canUndo, title: "Undo (Ctrl+Z)" }), tool("redo", "redo", "Redo", () => k.step(false), { off: !s.canRedo, title: "Redo (Ctrl+Shift+Z)" })),
      group(...Object.entries(SKETCH_TOOLS).filter(([, t]) => !t.menu).map(([id, t]) => tool("k-" + id, id, t.title, () => k.use(id), { on: k.tool === id, title: `${t.title} (${t.key.toUpperCase()}). ${t.hint}` })), ...[["Curves", "arc_tangent"], ["Shapes", "polygon"], ["Edit", "trim"], ["Change", "move"]].map(([name, picture]) => {
        const all = Object.entries(SKETCH_TOOLS).filter(([, t]) => t.menu === name), now = all.find(([id]) => id === k.tool), id = "k-menu-" + name.toLowerCase();
        const b = tool(id, now?.[0] || picture, name, () => menuOf(b, all.map(([id, t]) => [id, t.key ? `${t.title} (${t.key.toUpperCase()})` : t.chord ? `${t.title} (${/Mac|iP/.test(navigator.platform) ? "⌘" : "Ctrl+"}${t.chord})` : t.title, t.tip, () => { k.use(id); $("#ink").focus({ preventScroll: true }); }])), { on: !!now, title: all.map(([, t]) => t.title).join(", ") });
        b.setAttribute("aria-haspopup", "menu");
        b.append(el("span", { className: "more" }));
        return b;
      })),
      group(tool("k-x", "construction", "Construction", () => k.construction(), { off: !k.curves.size, title: "Make the selected curves helper lines, or real again (X)" }), tool("k-del", "remove", "Delete", () => k.remove(), { off: !picked && !k.marks.size, title: "Delete what is selected (Delete)" }), tool("k-face", "face", "Square on", () => k.face(), { title: "Look square onto the sketch" })));
  }
  const make = k => tool(k, k === "chamfer" ? "chamfer" : k, TOOLS[k].title, () => startTool(k), { off: !state, on: tool_()?.kind === k, title: TOOLS[k].tip });
  const menu = ([title, picture, kinds]) => {
    const id = "menu-" + title.toLowerCase(), b = tool(id, picture, title, () => menuList(b, kinds, title), { off: !state, on: kinds.includes(tool_()?.kind) || moreIn(title).some(m => m.part === part), title: kinds.map(k => TOOLS[k].title).join(", ") });
    b.setAttribute("aria-haspopup", "menu");
    b.append(el("span", { className: "more" }));
    return b;
  };
  const exportButton = () => {
    const b = tool("export", "export", "Export", () => menuOf(b, [["export", "STEP", "The exact shapes, for other CAD programs", () => exportAs("step")], ["export", "STL", "Triangles only, for 3D printing", () => exportAs("stl")], ...(state?.bodies.some(b => b.printFace != null) ? [["export", "STL, laid to print", "Each body on the face it is printed on", () => exportAs("stl laid")], ["export", "3MF, laid to print", "The same with names and colours", () => exportAs("3mf laid")]] : []), ["export", "3MF", "For 3D printing, with names and colours", () => exportAs("3mf")], ["export", "OBJ", "Triangles with the names of the bodies", () => exportAs("obj")], ...parts.flatMap(p => p.exports?.() || [])]), { off: !state?.bodies.length && !state?.features.some(f => f.type === "sketch"), title: "The bodies shown or a sketch, as a file for other programs" });
    b.setAttribute("aria-haspopup", "menu");
    b.append(el("span", { className: "more" }));
    return b;
  };
  const side = t => () => { const from = part || tool_(); if (tool_()) endTool(); page.close(); tab = !from && tab && !$("#side").hidden ? null : t; renderPane(); renderTools(); };
  let menus = partMenus().filter(([title]) => !TOOL_MENUS.includes(title)).map(([title, own]) => ({ title, icon: own[0].icon, items: () => own.flatMap(m => m.items()), on: own.some(m => m.part === part && (!m.on || m.on())) }));
  // One menu for all parts where there isn't room for each; Inspect and View stay by themselves as long as they can.
  if (menus.length > 1 && innerWidth < 1240 + 95 * menus.length) {
    const into = (title, all) => ({ title, icon: (all.find(m => m.title === title) || all[0]).icon, items: () => all.flatMap(m => [...(all.length > 1 ? [m.title] : []), ...m.items()]), on: all.some(m => m.on) });
    const [inspect, view] = [["Inspect"], ["View", "Details"]].map(names => names.flatMap(name => menus.filter(m => m.title === name))), rest = menus.filter(m => !inspect.includes(m) && !view.includes(m));
    menus = innerWidth >= 1280 ? [into("Design", rest), into("Inspect", inspect), into("View", view)] : [into("Design", menus)];
  }
  $("#tools").replaceChildren(
    group(tool("open", "open", "Open", () => $("#file").click(), { title: "Open a .solidcraft design, a STEP file or an STL mesh from this computer. It stays in this browser." }),
      tool("samples", "samples", "Designs", samples, { title: "Designs from the SolidCraft project" }),
      tool("save", "save", "Save copy", () => save(), { off: !state, title: "Save the design, with your changes, as a file SolidCraft opens" }),
      exportButton()),
    group(tool("undo", "undo", "Undo", () => step("undo"), { off: !state?.canUndo, title: "Undo (Ctrl+Z)" }), tool("redo", "redo", "Redo", () => step("redo"), { off: !state?.canRedo, title: "Redo (Ctrl+Shift+Z)" })),
    group(tool("params", "params", "Parameters", side("params"), { off: !state, on: !!tab && !tool_() && !part, title: "Parameters, details and the comparison with SolidCraft" }), make("measure")),
    group(...["sketch", "extrude", "revolve"].map(make), ...(innerWidth >= 1720 ? ALONG[2].map(make) : [menu(ALONG)])),
    group(...MENUS.map(menu)),
    ...(menus.length ? [group(...menus.map(({ title, icon, items, on }) => {
      const b = tool("menu-" + title.toLowerCase(), icon, title, () => menuOf(b, items()), { off: !state, on });
      b.setAttribute("aria-haspopup", "menu");
      b.append(el("span", { className: "more" }));
      return b;
    }))] : []),
  );
}
const ALONG = ["Sweeps", "sweep", ["sweep", "pipe", "loft", "solid_sweep"]];
const MENUS = [["Construct", "plane", ["construction_plane", "construction_axis", "construction_point"]], ["Solids", "box", ["box", "wedge", "cylinder", "cone", "sphere", "torus", "coil", "bounding_solid"]], ["Create", "hole", ["hole", "thread", "shaft_spline", "rib", "web", "emboss", "dome", "boss", "rest", "snap_fit", "lip", "cell_grid", "living_hinge", "boundary_fill", "frame_member", "frame_end_cap", "frame_end_plate", "frame_gusset", "frame_joint_plate", "frame_plate"]], ["Modify", "fillet", ["fillet", "chamfer", "vertex_chamfer", "shell", "tab_slot", "finger_joint", "offset_face", "replace_face", "split_face", "transform_face", "draft", "parting_draft", "delete_face", "dogbone", "frame_trim", "frame_corner", "frame_cope", "frame_member_turn", "frame_remove"]], ["Surface", "surface", ["surface_extrude", "surface_revolve", "surface_sweep", "surface_loft", "patch", "surface_boundary", "surface_blend", "surface_offset", "surface_trim", "surface_untrim", "surface_extend", "surface_ruled", "surface_midsurface", "surface_fillet", "surface_chamfer", "surface_match", "surface_fair", "surface_rebuild", "stitch", "unstitch", "reverse_normal", "thicken"]], ["Sheet", "sheet", ["sheet_base", "sheet_flange", "sheet_path", "sheet_tab", "sheet_hem", "sheet_fold", "sheet_jog", "sheet_corner_join", "sheet_bead", "sheet_perforate", "sheet_unfold", "sheet_convert", "sheet_recognize"]], ["Bodies", "move", ["move", "align", "mirror", "pattern", "combine", "split", "scale", "repair", "remove"]]];
/** The menus of the parts, in their order: [title, [{ part, icon, items }]]. */
const PART_MENUS = ["Assembly", "Drawings", "Variants", "Details", "Inspect", "View"];
const partMenus = () => [...Map.groupBy(parts.flatMap(p => [p.menu || []].flat().map(m => ({ part: p, ...m }))), m => m.title)].sort((a, b) => PART_MENUS.indexOf(a[0]) - PART_MENUS.indexOf(b[0]));
/** What parts put under a menu of tools. */
const TOOL_MENUS = MENUS.map(m => m[0]), moreIn = title => partMenus().find(m => m[0] === title)?.[1] || [];
/** The tools behind a button of the toolbar, under it. */
const menuList = (from, kinds, title) => menuOf(from, [...kinds.map(k => [k, TOOLS[k].title, TOOLS[k].tip, () => startTool(k)]), ...moreIn(title).flatMap(m => m.items())]);
/** A list to choose from under a button: picture, name, what it does, and doing it. */
function menuOf(from, items) {
  const m = $("#menu"), again = m.matches(":popover-open") && m.dataset.from === from.id;
  if (again) return m.hidePopover();
  m.replaceChildren(...items.map(item => { if (typeof item === "string") return el("h4", { textContent: item }); const [picture, title, tip, act] = item, b = el("button", { onclick: () => { m.hidePopover(); act(); } }, ico(picture), el("span", {}, el("b", { textContent: title }), el("span", { className: "dim", textContent: tip }))); b.setAttribute("role", "menuitem"); return b; }));
  m.dataset.from = from.id;
  m.classList.toggle("wide", items.length > 11);
  m.classList.remove("widest", "four");
  m.style.maxHeight = "none";
  m.showPopover();
  const at = from.getBoundingClientRect();
  // What two columns can't show at once gets a third where there is room for it, then a fourth.
  if (m.offsetHeight > innerHeight - at.bottom - 14) m.classList.add("widest");
  if (m.offsetHeight > innerHeight - at.bottom - 14) m.classList.add("four");
  m.style.left = "8px"; // it is as wide as it needs before it moves under its button
  m.style.left = Math.max(8, Math.min(at.left, innerWidth - m.offsetWidth - 8)) + "px";
  m.style.top = at.bottom + 6 + "px";
  m.style.maxHeight = innerHeight - at.bottom - 14 + "px";
  m.querySelector("button")?.focus();
}
function samples() {
  const d = $("#dialog"), cards = el("div", { className: "cards" });
  for (const s of SAMPLES) cards.append(el("button", { onclick: () => { d.close(); openSample(s); } }, el("b", { textContent: s.name }), el("span", { className: "dim", textContent: s.about })));
  d.replaceChildren(el("h2", { textContent: "Designs from SolidCraft" }), cards, el("div", { className: "end" }, el("button", { className: "second", textContent: "Close", onclick: () => d.close() })));
  d.showModal();
  for (const p of parts) p.designs?.(() => d.close()).then(more => cards.isConnected && cards.after(...more));
}

// ---------------------------------------------------------------- modelling
// Each tool gathers the fields of one feature, as SolidCraft saves it; the engine names it,
// adds it to the design and builds it. Lengths are expressions and may use parameters.
let tool = null;
/** The tool started last, to be started again by one key. */
let lastTool = null;
const tool_ = () => tool;
const point = (key, label) => ({ key, label, point: true, value: ["0", "0", "0"] });
const OPERATION = { key: "operation", label: "Result", options: [["new_body", "New body"], ["join", "Join"], ["cut", "Cut"], ["intersect", "Intersect"]], value: "new_body" };
// The result as SolidCraft's window has it: the engine tells what the material does until one is chosen by hand.
const CHOSEN = { ...OPERATION, auto: true };
/** The design's construction axes, to choose from beside its own three. */
const otherAxes = () => constructed("axis").map(c => ["c:" + c.id, c.name]);
/** The Shaft Spline: whether it cuts bodies there are, and whether its size comes from the shaft. */
const splineCuts = v => given(v.spline_shaft) || given(v.spline_bore), splineFits = v => v.fit === "yes" && given(v.spline_shaft);
/** A size with another start for each kind of teeth. */
const splineSize = (key, involute, straight, serration) => ({ key, value: involute, unit: key === "teeth" ? "stored" : "same", starts: v => ({ involute, straight, serration })[v.form] });
const splineChamfer = (end, label, on) => [{ key: end + "_chamfer", label: `${label} (0: none)`, value: "0 mm", unit: "same", half: true, when: on }, { key: end + "_chamfer_type", label: "It is set by", options: [["equal", "The same both ways"], ["two", "Two lengths"], ["angle", "A length and an angle"]], value: "equal", half: true, again: true, when: on },
  { key: end + "_chamfer_distance2", label: "Across the end", value: "0.5 mm", unit: "same", half: true, when: v => on(v) && v[end + "_chamfer_type"] === "two" }, { key: end + "_chamfer_angle", label: "Angle to the round face", value: "45 deg", half: true, when: v => on(v) && v[end + "_chamfer_type"] === "angle" }];
/** One row of a pattern; the keys of the second end in 2. */
const patternRow = (n, on) => [
  { key: "by" + n, label: "Set by", options: [["each", "The distance from one to the next"], ["whole", "The length they take up"], ["fill", "As many as fit in a length"], ["gaps", "Gaps of their own"]], value: "each", again: true, when: on },
  { key: "count" + n, label: "How many", value: n ? "1" : "3", ...(n ? {} : { starts: v => (v.shape === "circular" ? "6" : "3") }), half: true, when: v => (n ? on(v) : true) && !(v.shape === "rectangular" && v["by" + n] === "fill") },
  { key: "spacing" + n, label: "Apart", value: "20 mm", half: true, when: v => (on(v) || (!n && v.shape === "path")) && (v.shape === "path" || ["each", "fill"].includes(v["by" + n])) },
  { key: "extent" + n, label: "Length", value: "100 mm", half: true, when: v => on(v) && ["whole", "fill"].includes(v["by" + n]) },
  { key: "gaps" + n, label: "Gaps, in turn", value: "10 mm, 20 mm", unit: "stored", half: true, when: v => on(v) && v["by" + n] === "gaps" }];
const SIDES = { options: [["one", "One side"], ["other", "The other side"], ["both", "Both sides"]], value: "one" };
const AXIS = { key: "axis", label: "Along", options: [["Z", "Z"], ["X", "X"], ["Y", "Y"]], value: "Z" };
// What a construction can be built on: a click on one of these, or a name from the list.
const FLAT = ["plane", "face"], LINE = ["axis", "edge", "face"], SPOT = ["point", "corner"];
const ONTO = { key: "onto", label: "Onto", options: [["pick", "The place I click"], ["XY", "XY plane"], ["XZ", "XZ plane"], ["YZ", "YZ plane"]], value: "pick", again: true };
/** Have the standard sizes of frames, then go on. */
function askSizes(then) { if (!standard.families) askPart({ as: "question", call: "frame_sections", args: [] }).then(all => { standard.families = all; then(); }, () => {}); }
/** The metric sizes a hole can be made for: to go through, and threaded. */
const THROUGH = "1.6 2 2.5 3 3.5 4 4.5 5 6 8 10 12 14 16 18 20 22 24 27 30 33 36 39 42 45 48 52 56 60 64".split(" ").map(n => ["M" + n, "M" + n]), TAPPED = THROUGH.filter(([n]) => !["M4.5", "M52", "M56", "M60", "M64"].includes(n));
const noHead = v => v.made_for !== "screw" || !v.head;
const NO_YES = [["no", "No"], ["yes", "Yes"]];
const TOOLS = {
  box: { title: "Box", tip: "A box from its corner and sizes", fields: [{ key: "length", label: "Length (X)", value: "20 mm" }, { key: "width", label: "Width (Y)", value: "20 mm" }, { key: "height", label: "Height (Z)", value: "20 mm" }, point("corner", "Corner"), CHOSEN] },
  wedge: { title: "Wedge", tip: "A box whose side at the far Y is smaller", fields: [{ key: "length", label: "Length (X)", value: "20 mm" }, { key: "width", label: "Width (Y)", value: "20 mm" }, { key: "height", label: "Height (Z)", value: "20 mm" }, { key: "top_x_min", label: "Far side: X from", value: "5 mm", half: true }, { key: "top_x_max", label: "X to", value: "15 mm", half: true }, { key: "top_z_min", label: "Far side: Z from", value: "0 mm", half: true }, { key: "top_z_max", label: "Z to", value: "10 mm", half: true }, point("corner", "Corner"), CHOSEN] },
  bounding_solid: { title: "Bounding Solid", name: "BoundingSolid", tip: "A box round bodies, such as the stock they are cut from", pick: "bodies", least: 0, ask: "Click the bodies to box in, or none for all of them.", fields: [{ key: "component", label: "Around", options: () => [["", "The bodies clicked, or all"], ...state.components.map(c => [String(c.id), `All of ${c.name}: its envelope`])], value: "", again: true, when: () => state.components.length > 0 }, { key: "margin", label: "Larger on each side by", value: "2 mm" }] },
  cylinder: { title: "Cylinder", tip: "A cylinder from the middle of its base", fields: [{ key: "diameter", label: "Diameter", value: "20 mm" }, { key: "height", label: "Height", value: "20 mm" }, AXIS, point("base", "Base"), CHOSEN] },
  cone: { title: "Cone", tip: "A cone, or a part of one", fields: [{ key: "diameter", label: "Base diameter", value: "20 mm" }, { key: "top_diameter", label: "Top diameter", value: "0 mm" }, { key: "height", label: "Height", value: "20 mm" }, AXIS, point("base", "Base"), CHOSEN] },
  sphere: { title: "Sphere", tip: "A ball from its middle", fields: [{ key: "diameter", label: "Diameter", value: "20 mm" }, point("center", "Middle"), CHOSEN] },
  torus: { title: "Torus", tip: "A ring from its middle", fields: [{ key: "major", label: "Ring radius", value: "20 mm" }, { key: "minor", label: "Tube radius", value: "5 mm" }, point("center", "Middle"), CHOSEN] },
  sketch: { title: "Sketch", tip: "Draw lines, circles and arcs on a plane or a flat face", pick: "face", fields: [{ key: "offset", label: "Distance from it", value: "0 mm" }] },
  extrude: { title: "Extrude", tip: "Give the regions of a sketch a height", regions: true, both: true, get pick() { return tool?.values?.extent === "to" ? "refs" : undefined; }, fields: [{ key: "sketch", label: "Sketch", sketch: true }, { key: "extent", label: "How far", options: [["distance", "A distance"], ["to", "Up to a face"], ["through_all", "Through everything"]], value: "distance", again: true }, { key: "up_to", label: "The face", ref: ["face"], when: v => v.extent === "to" }, { key: "to_offset", label: "And past it by", value: "0 mm", half: true, when: v => v.extent === "to" }, { key: "beyond", label: "Beside the face", options: [["no", "It must cover all"], ["yes", "Carry it on"]], value: "no", half: true, when: v => v.extent === "to" }, { key: "distance", label: "Distance", value: "10 mm", unit: "round", half: true, when: v => v.extent === "distance" }, { key: "taper", label: "Taper", value: "0 deg", half: true, when: v => v.extent !== "through_all" }, { key: "direction", label: "Direction", options: [["positive", "One side"], ["negative", "The other side"], ["symmetric", "Both sides, half each"], ["two_sides", "Both sides, each its own"]], value: "positive", again: true, when: v => v.extent !== "to" },
    { key: "distance2", label: "Other distance", value: "10 mm", unit: "round", half: true, when: v => v.extent !== "through_all" && v.direction === "two_sides" }, { key: "taper2", label: "Other taper", value: "0 deg", half: true, when: v => v.extent !== "through_all" && v.direction === "two_sides" },
    { key: "wall", label: "Fill", options: [["solid", "Solid"], ["center", "A wall, lines in its middle"], ["inside", "A wall inside the lines"], ["outside", "A wall outside the lines"]], value: "solid", again: true }, { key: "thickness", label: "Wall thickness", value: "2 mm", when: v => v.wall !== "solid" }, CHOSEN] },
  revolve: { title: "Revolve", tip: "Turn the regions of a sketch about an axis", regions: true, fields: [{ key: "sketch", label: "Sketch", sketch: true }, { key: "axis", label: "About", options: () => [["X", "X axis"], ["Y", "Y axis"], ["Z", "Z axis"], ["line", "The line clicked in the sketch"], ["x", "The sketch's own X"], ["y", "The sketch's own Y"], ...otherAxes()], value: "Z" }, { key: "angle", label: "Angle", value: "360 deg" }, CHOSEN] },
  coil: { title: "Coil", tip: "A spring from the middle of its base", fields: [{ key: "diameter", label: "Diameter", value: "40 mm", half: true }, { key: "turns", label: "Turns", value: "4", half: true }, { key: "pitch", label: "Pitch", value: "8 mm", half: true }, { key: "section_size", label: "Thickness", value: "3 mm", half: true }, { key: "section", label: "Section", options: [["circular", "Round"], ["square", "Square"]], value: "circular" }, AXIS, point("base", "Base"), CHOSEN] },
  sweep: { title: "Sweep", tip: "Move the regions of a sketch along the lines of another", regions: true, fields: [{ key: "sketch", label: "Section", sketch: true }, { key: "path_sketch", label: "Along", sketch: true }, { key: "orientation", label: "The section", options: [["perpendicular", "Turns with the path"], ["parallel", "Keeps its direction"]], value: "perpendicular", again: true }, { key: "twist", label: "Twist", value: "0 deg", half: true, when: v => v.orientation !== "parallel" }, { key: "scale", label: "Size at the end", value: "1", half: true, when: v => v.orientation !== "parallel" }, CHOSEN] },
  pipe: { title: "Pipe", tip: "A round bar or tube along the lines of a sketch", fields: [{ key: "path_sketch", label: "Along", sketch: true, again: true }, { key: "diameter", label: "Diameter", value: "5 mm", half: true }, { key: "wall", label: "Wall (empty: solid)", value: "", half: true, free: true }, OPERATION] },
  solid_sweep: { title: "Solid Sweep", name: "SolidSweep", tip: "Move a body along or round, and keep all it passes through", pick: "bodies", ask: "Click the body to carry.", fields: [{ key: "motion", label: "It moves", options: [["slide", "Straight"], ["turn", "Round an axis"], ["path", "Along a line of a sketch (a ball or a turned body)"]], value: "slide", again: true }, { key: "path_sketch", label: "Along", sketch: true, when: v => v.motion === "path" }, { ...AXIS, when: v => v.motion !== "path" }, { key: "distance", label: "Distance", value: "20 mm", when: v => v.motion === "slide" }, { key: "angle", label: "Angle", value: "90 deg", when: v => v.motion === "turn" }, { ...point("origin", "A point of the axis"), when: v => v.motion === "turn" }, OPERATION] },
  loft: { title: "Loft", tip: "A body through the outlines of several sketches", fields: [{ key: "sections", label: "Through, in this order", sections: true, value: [] }, CHOSEN] },
  hole: { title: "Hole", tip: "A round hole at a point of a flat face", get pick() { return tool?.values?.where === "points" ? undefined : "face"; }, ask: "Click where the hole goes on a flat face.", fields: [{ key: "where", label: "Where", options: [["face", "At a click on a face"], ["points", "At the points of a sketch"]], value: "face", again: true }, { key: "path_sketch", label: "Points of", sketch: true, when: v => v.where === "points" }, { key: "which", label: "Which points", options: [["own", "Those it has"], ["all", "All of the sketch"]], value: "own", when: v => v.where === "points" && v.sites?.length > 0 }, { key: "way", label: "Direction", options: [["one", "Into the material"], ["other", "The other way"]], value: "one", when: v => v.where === "points" }, { key: "made_for", label: "Its size", options: [["own", "A diameter I type"], ["screw", "For a screw to go through"], ["thread", "With a thread for a screw"]], value: "own", again: true }, { key: "screw", label: "Screw", options: v => (v.made_for === "thread" ? TAPPED : THROUGH), value: "M6", half: true, when: v => v.made_for === "screw" || v.made_for === "thread" }, { key: "fit", label: "Fit", options: [["close", "Close"], ["normal", "Normal"], ["loose", "Loose"]], value: "normal", half: true, when: v => v.made_for === "screw" },
    { key: "head", label: "Room for its head", options: [["", "None"], ["ISO 4762", "Socket head (ISO 4762)"], ["ISO 7380-1", "Button head (ISO 7380-1)"], ["ISO 10642", "Countersunk head (ISO 10642)"]], value: "", free: true, again: true, when: v => v.made_for === "screw" }, { key: "thread_depth", label: "Thread this deep (empty: all)", value: "", free: true, half: true, when: v => v.made_for === "thread" },
    { key: "shape", label: "Shape", options: [["simple", "Plain"], ["drilled", "With a drill point"], ["counterbore", "Counterbored"], ["countersink", "Countersunk"]], value: "simple", again: true, when: noHead }, { key: "diameter", label: "Diameter", value: "5 mm", when: v => v.made_for !== "screw" && v.made_for !== "thread" }, { key: "depth", label: "Depth (empty: through)", value: "10 mm" }, { key: "tip_angle", label: "Point angle", value: "118 deg", when: v => noHead(v) && v.shape === "drilled" },
    { key: "cb_diameter", label: "Bore diameter", value: "9 mm", half: true, when: v => noHead(v) && v.shape === "counterbore" }, { key: "cb_depth", label: "Bore depth", value: "3 mm", half: true, when: v => noHead(v) && v.shape === "counterbore" }, { key: "cs_diameter", label: "Head diameter", value: "10 mm", half: true, when: v => noHead(v) && v.shape === "countersink" }, { key: "cs_angle", label: "Head angle", value: "90 deg", half: true, when: v => noHead(v) && v.shape === "countersink" }] },
  thread: { title: "Thread", tip: "A screw thread on a shaft or in a hole", pick: "face", ask: "Click the round wall of a shaft or a hole.", fields: [{ key: "designation", label: "Size, such as M8 or 1/2-13 UNC (empty: what fits)", value: "", free: true }, { key: "groove", label: "Make", options: [["cut", "The groove itself"], ["noted", "Only a note of it"]], value: "cut" }, { key: "hand", label: "Turns", options: [["right", "Right"], ["left", "Left"]], value: "right", half: true }, { key: "tip", label: "Chamfered", options: [["none", "No end"], ["start", "The start"], ["end", "The far end"], ["both", "Both ends"]], value: "none", half: true }] },
  fillet: { title: "Fillet", tip: "Round edges", pick: "edges", ask: "Click the edges to round.", fields: [{ key: "radius", label: "Radius", value: "2 mm", unit: "same" }] },
  chamfer: { title: "Chamfer", tip: "Cut edges off at an angle", pick: "edges", ask: "Click the edges to cut off.", fields: [{ key: "distance", label: "Distance", value: "1 mm" }] },
  vertex_chamfer: { title: "Vertex Chamfer", name: "VertexChamfer", tip: "Cut corners off", pick: "spots", takes: ["corner"], many: true, ask: "Click the corners to cut off, where three straight edges meet.", fields: [{ key: "distance", label: "Distance along the edges", value: "1 mm" }, { key: "distance2", label: "Second (or empty)", value: "", half: true, free: true }, { key: "distance3", label: "Third (or empty)", value: "", half: true, free: true }] },
  replace_face: { title: "Replace Face", name: "ReplaceFace", tip: "Bring a flat face onto the plane of another", pick: "spots", takes: ["face"], asks: ["Click the flat face to move.", "Now click the flat face to bring it to."], fields: [ONTO] },
  offset_face: { title: "Move Face", name: "OffsetFace", tip: "Push a face out or in, and its neighbours with it", pick: "face", ask: "Click the face to move.", fields: [{ key: "distance", label: "Out by", value: "2 mm" }] },
  draft: { title: "Draft", tip: "Slope a side, as moulds need", pick: "face", ask: "Click the side to slope.", fields: [{ key: "angle", label: "Slope", value: "5 deg" }, { key: "plane", label: "Unchanged at", planes: true, options: [["XY", "XY plane"], ["XZ", "XZ plane"], ["YZ", "YZ plane"]], value: "XY" }] },
  parting_draft: { title: "Parting Draft", name: "PartingDraft", tip: "Slope all the sides of a body away from the plane where the mould opens", pick: "refs", fields: [{ key: "whole", label: "The body", ref: ["face"] }, { key: "plane", label: "The mould opens at", planes: true, options: [["XY", "XY plane"], ["XZ", "XZ plane"], ["YZ", "YZ plane"]], value: "XY" }, { key: "angle", label: "Slope", value: "2 deg", half: true }, { key: "method", label: "The body gets", options: [["enlarge", "Wider at the plane"], ["shrink", "Narrower at the ends"]], value: "enlarge", half: true }, { key: "split", label: "Cut in two at the plane", options: [["no", "No"], ["yes", "Yes"]], value: "no" }, { key: "kept", label: "Faces left as they are (or none)", ref: ["face"], many: true, free: true }] },
  delete_face: { title: "Delete Face", name: "DeleteFace", tip: "Take a round, a hole or a boss away and close the gap", pick: "face", ask: "Click the face to take away.", fields: [] },
  frame_member: { title: "Frame Member", name: "Member", tip: "Tubes, angles and beams along the lines of a sketch", picksLines: true, fields: [{ key: "path_sketch", label: "Lines of", sketch: true }, { key: "section", label: "Section", options: [["size", "A standard size"], ...Object.entries(SECTIONS).map(([k, [title]]) => [k, title])], value: "rect_tube", again: true },
    { key: "family", label: "Kind", options: Object.entries(FAMILIES), value: "SHS", again: true, when: v => v.section === "size" }, { key: "size", label: "Size", options: sizesOf, value: "", when: v => v.section === "size" },
    ...Object.entries(SECTIONS).flatMap(([k, [, all]]) => Object.entries(all).map(([d, [label, first]]) => ({ key: k + " " + d, as: "s_" + d, label, value: first ? first + " mm" : "", half: true, free: !first, when: v => v.section === k }))),
    { key: "corner", label: "Where members meet", options: [["none", "Square ends"], ["mitre", "Mitred"], ["butt", "One runs through"], ["auto", "As fits each corner"]], value: "none", again: true }, { key: "flip", label: "The other one runs through", options: NO_YES, value: "no", when: v => v.corner === "butt" }, { key: "coped", label: "Cut to the shape of the other", options: NO_YES, value: "no", when: v => v.corner !== "none", half: true }, { key: "fit_ends", label: "Fit to earlier frames", options: NO_YES, value: "yes", when: v => v.corner !== "none", half: true }, { key: "gap", label: "Gap for the weld (or empty)", value: "", free: true, when: v => v.corner !== "none" },
    { key: "anchor", label: "The line runs through", options: ANCHORS, value: "origin" }, { key: "angle", label: "Turned by", value: "0 deg", half: true }, { key: "mirror", label: "Mirrored", options: NO_YES, value: "no", half: true }, { key: "up", label: "Its top looks to", options: ["Z", "Y", "X", "-Z", "-Y", "-X"].map(a => [a, a]), value: "Z", half: true }, { key: "body_name", label: "Name (or empty)", value: "", free: true, half: true }] },
  frame_end_cap: { title: "End Cap", name: "EndCap", tip: "Plates that close the open ends of frame members", pick: "refs", fields: [{ key: "cap_ends", ends: true, label: "Ends to close", ref: ["face"], many: true }, { key: "thickness", label: "Thickness", value: "3 mm", half: true }, { key: "offset", label: "In from the outside (or empty)", value: "", half: true, free: true }, { key: "chamfer", label: "Corners cut by (or empty)", value: "", half: true, free: true }, { key: "direction", label: "It goes", options: [["outward", "On the end"], ["inward", "Into it, cut back"]], value: "outward", half: true }] },
  shaft_spline: { title: "Shaft Spline", name: "Shaft Spline", tip: "Teeth on a shaft and in the hub that slides on it: new ones, or cut into bodies there are", pick: "refs", taken: splineTaken, tells: splineTells, slow: v => given(v.spline_shaft) || given(v.spline_bore), fields: [
    { key: "form", label: "Teeth", options: [["involute", "Involute"], ["straight", "Straight sides"], ["serration", "Serration"]], value: "involute", again: true },
    { key: "spline_shaft", label: "Cut into a shaft: its round outside", ref: ["face"], free: true }, { key: "spline_shaft_start", label: "Its teeth start from (or empty: the nearer end)", ref: ["face"], free: true, when: v => given(v.spline_shaft) },
    { key: "spline_bore", label: "Cut into a bore: its round inside", ref: ["face"], free: true }, { key: "spline_bore_start", label: "The hub's teeth start from (or empty: the nearer end)", ref: ["face"], free: true, when: v => given(v.spline_bore) },
    { key: "make", label: "Make", options: [["shaft", "A new shaft"], ["hub", "A new hub"], ["both", "A new shaft and hub"]], value: "shaft", again: true, when: v => !splineCuts(v) },
    { ...splineSize("teeth", "20", "6", "36"), label: "How many teeth", half: true, unit: "stored" }, { key: "length", label: "Length", value: "20 mm", unit: "same", half: true },
    { key: "fit", label: "Their size", options: [["no", "As typed"], ["yes", "The shaft keeps its diameter"]], value: "no", again: true, when: v => given(v.spline_shaft) },
    { key: "module", label: "Module", value: "1.5 mm", unit: "same", half: true, when: v => v.form === "involute" && !splineFits(v) }, { key: "pressure_angle", label: "Pressure angle", value: "30 deg", half: true, when: v => v.form === "involute" }, { key: "addendum", label: "Height over the pitch circle, in modules", value: "0.5", half: true, unit: "stored", when: v => v.form === "involute" }, { key: "dedendum", label: "Depth under it, in modules", value: "0.85", half: true, unit: "stored", when: v => v.form === "involute" }, { key: "root_fillet", label: "Round at the root, in modules", value: "0.4", half: true, unit: "stored", when: v => v.form === "involute" }, { key: "profile_shift", label: "Profile shift, in modules", value: "0", half: true, unit: "stored", when: v => v.form === "involute" }, { key: "thinning", label: "Teeth thinner by", value: "0 mm", unit: "same", half: true, when: v => v.form === "involute" },
    { ...splineSize("major_diameter", "", "28 mm", "20 mm"), label: "Diameter over the teeth", half: true, when: v => v.form !== "involute" && !splineFits(v) }, { ...splineSize("minor_diameter", "", "23 mm", "18.8 mm"), label: "Diameter at their roots", half: true, when: v => v.form !== "involute" }, { key: "tooth_width", label: "Width of a tooth", value: "6 mm", unit: "same", half: true, when: v => v.form === "straight" }, { key: "flank_angle", label: "Angle between its sides", value: "90 deg", half: true, when: v => v.form === "serration" }, { key: "root_round", label: "Round at the root", value: "0 mm", unit: "same", half: true, when: v => v.form !== "involute" },
    { key: "tip_corner", label: "Corners of the teeth", options: [["plain", "Sharp"], ["chamfered", "Chamfered"], ["rounded", "Rounded"]], value: "plain", half: true, again: true, when: v => v.form !== "involute" }, { ...splineSize("tip_size", "", "0.3 mm", "0.1 mm"), label: "Their size", half: true, when: v => v.form !== "involute" && v.tip_corner !== "plain" },
    { ...splineSize("side_clearance", "0.06 mm", "0.05 mm", "0.02 mm"), label: "Play at the sides", half: true }, { key: "hub_addendum", label: "The hub's teeth reach in, in modules", value: "0.5", half: true, unit: "stored", when: v => v.form === "involute" }, { key: "tip_clearance", label: "Gap over the shaft's teeth", value: "0.2 mm", unit: "same", half: true, when: v => v.form === "involute" }, { key: "form_clearance", label: "Least gap at the root rounds", value: "0 mm", unit: "same", half: true, when: v => v.form === "involute" },
    { ...splineSize("major_clearance", "", "0.3 mm", "0.05 mm"), label: "Gap over the shaft's teeth", half: true, when: v => v.form !== "involute" }, { ...splineSize("minor_clearance", "", "0.2 mm", "0.05 mm"), label: "Gap under the hub's teeth", half: true, when: v => v.form !== "involute" }, { key: "hub_tip_round", label: "Round on the hub's teeth", value: "0 mm", unit: "same", half: true, when: v => v.form !== "involute" }, { key: "hub_root_round", label: "Round at the hub's roots", value: "0 mm", unit: "same", half: true },
    { key: "master", label: "It goes on in one place only", options: [["none", "No, in every place"], ["tooth_out", "One tooth left out"], ["wide_tooth", "One space filled"]], value: "none", again: true }, { key: "master_angle", label: "That place at", value: "0 deg", half: true, when: v => v.master !== "none" },
    { ...splineSize("hub_diameter", "44 mm", "40 mm", "30 mm"), label: "The hub's outside diameter", half: true, when: v => !splineCuts(v) && v.make !== "shaft" }, { key: "cutter_diameter", label: "The cutter's diameter (or empty: spaces end square)", value: "40 mm", unit: "same", free: true, when: v => given(v.spline_shaft) },
    ...splineChamfer("end", "Chamfer on the shaft's teeth", v => (splineCuts(v) ? given(v.spline_shaft) : v.make !== "hub")), ...splineChamfer("entry", "Chamfer at the hub's bore", v => (splineCuts(v) ? given(v.spline_bore) : v.make !== "shaft"))] },
  frame_plate: { title: "Mounting Plate", name: "MountingPlate", tip: "A plate with bolt holes on a flat face of a frame member or a body", pick: "refs", fields: [{ key: "support", label: "The face it lies on", ref: ["face"] }, { key: "outline", label: "Shape", options: [["rectangle", "Rectangle"], ["round", "Round"]], value: "rectangle", again: true }, { key: "width", label: "Width", value: "100 mm", half: true, when: v => v.outline !== "round" }, { key: "height", label: "Height", value: "100 mm", half: true, when: v => v.outline !== "round" }, { key: "diameter", label: "Diameter", value: "100 mm", half: true, when: v => v.outline === "round" }, { key: "thickness", label: "Thickness", value: "8 mm", half: true }, { key: "offset", label: "Off the face by", value: "0 mm", half: true }, { key: "x_offset", label: "Moved along X", value: "0 mm", half: true }, { key: "y_offset", label: "Moved along Y", value: "0 mm", half: true }, { key: "angle", label: "Turned by", value: "0 deg", half: true }, { key: "holes", label: "Bolt holes", options: [["none", "None"], ["rectangle", "Four in a rectangle"], ["circle", "Round a circle"]], value: "none", again: true },
    { key: "bolt", label: "Hole diameter", value: "10 mm", half: true, when: v => v.holes !== "none" }, { key: "pitch_x", label: "Apart along X", value: "70 mm", half: true, when: v => v.holes === "rectangle" }, { key: "pitch_y", label: "Apart along Y", value: "70 mm", half: true, when: v => v.holes === "rectangle" }, { key: "bolt_circle", label: "Diameter of the circle", value: "70 mm", half: true, when: v => v.holes === "circle" }, { key: "bolts", label: "How many", value: "4", half: true, unit: "stored", when: v => v.holes === "circle" }, { key: "bolt_angle", label: "First hole at", value: "0 deg", half: true, when: v => v.holes === "circle" }] },
  frame_end_plate: { title: "Endplate Connector", name: "EndPlate", tip: "The same bolted plate on the ends of many frame members", pick: "refs", fields: [{ key: "plate_ends", ends: true, label: "Ends that get a plate", ref: ["face"], many: true },
    { key: "size", label: "Size", options: [["auto", "The section, and more all round"], ["typed", "Typed, from the member's middle"]], value: "auto", again: true }, { key: "beyond", label: "More all round", value: "20 mm", half: true, when: v => v.size !== "typed" },
    { key: "x0", label: "From X", value: "-50 mm", half: true, when: v => v.size === "typed" }, { key: "x1", label: "To X", value: "50 mm", half: true, when: v => v.size === "typed" }, { key: "y0", label: "From Y", value: "-50 mm", half: true, when: v => v.size === "typed" }, { key: "y1", label: "To Y", value: "50 mm", half: true, when: v => v.size === "typed" },
    { key: "thickness", label: "Thickness", value: "10 mm", half: true }, { key: "corner_cut", label: "Corners cut by (or empty)", value: "", half: true, free: true }, { key: "direction", label: "It goes", options: [["inward", "Into the member, cut back"], ["outward", "On the end"]], value: "inward", half: true },
    { key: "holes", label: "Bolt holes", options: [["none", "None"], ["rectangle", "Four in a rectangle"], ["typed", "Typed places"]], value: "none", again: true }, { key: "pitch_x", label: "Apart along X", value: "", half: true, when: v => v.holes === "rectangle" }, { key: "pitch_y", label: "Apart along Y", value: "", half: true, when: v => v.holes === "rectangle" }, { key: "spots", label: "Places: x, y; x, y; …", value: "", free: true, when: v => v.holes === "typed" },
    { key: "bolt", label: "Bolt", value: "16 mm", half: true }, { key: "hole", label: "Hole diameter (or empty: to suit the bolt)", value: "", half: true, free: true, when: v => v.holes !== "none" }, { key: "slot", label: "Slots as long as (or empty)", value: "", half: true, free: true, when: v => v.holes !== "none" }, { key: "slots_run", label: "They run along", options: [["x", "X"], ["y", "Y"]], value: "x", half: true, when: v => v.holes !== "none" && v.slot },
    { key: "mark", label: "Its mark (or empty: the next EP-)", value: "", free: true, half: true }, { key: "was", label: "", value: "", free: true, silent: true }] },
  frame_gusset: { title: "Gusset", tip: "A plate that braces the corner between two faces", pick: "refs", fields: [{ key: "support1", label: "First face", ref: ["face"] }, { key: "support2", label: "Second face", ref: ["face"] }, { key: "leg1", label: "Along the first", value: "75 mm", half: true }, { key: "leg2", label: "Along the second", value: "75 mm", half: true }, { key: "thickness", label: "Thickness", value: "6 mm", half: true }, { key: "clip", label: "Tips cut off by (0 mm: none)", value: "0 mm", half: true }, { key: "relief", label: "Room for the weld in the corner", value: "0 mm", half: true }, { key: "offset", label: "Moved along the corner", value: "0 mm", half: true }, { key: "placement", label: "Its thickness lies", options: [["center", "On both sides"], ["positive", "On one side"], ["negative", "On the other side"]], value: "center" }] },
  frame_joint_plate: { title: "Joint Plate", name: "JointPlate", tip: "A plate over the place where members of a frame meet", pick: "refs", fields: [{ key: "on_face", label: "Flat side the plate lies on", ref: ["face"] }, { key: "met", label: "The members that meet", ref: ["face"], many: true }, { key: "reach", label: "Along each member", value: "100 mm", half: true }, { key: "thickness", label: "Thickness", value: "8 mm", half: true }, { key: "edges", label: "Edges between them", options: [["straight", "Straight"], ["arc", "Round"]], value: "straight", half: true }, { key: "sides", label: "On", options: [["one", "This side"], ["both", "Both sides"]], value: "one", half: true }, { key: "cutback", label: "Corners cut back", value: "0 mm", half: true }, { key: "setback", label: "Edges set back", value: "0 mm", half: true }, { key: "lines", label: "Bolt holes", options: [["none", "None"], ["one", "One line on each member"], ["two", "Two lines on each member"]], value: "none", again: true }, { key: "hole_diameter", label: "Hole", value: "22 mm", half: true, when: v => v.lines !== "none" }, { key: "edge_distance", label: "From the edge", value: "30 mm", half: true, when: v => v.lines !== "none" }, { key: "pitch", label: "Apart along the member", value: "60 mm", half: true, when: v => v.lines !== "none" }, { key: "gauge", label: "Between the two lines", value: "55 mm", half: true, when: v => v.lines === "two" }, { key: "end_clearance", label: "From the member's end", value: "30 mm", half: true, when: v => v.lines !== "none" }, { key: "pattern", label: "The two lines", options: [["opposite", "Side by side"], ["staggered", "Staggered"]], value: "opposite", when: v => v.lines === "two" }] },
  frame_member_turn: { title: "Rotate Member", name: "Rotate", tip: "Turn a frame member about its own line", pick: "refs", fields: [{ key: "turned", label: "The member", ref: ["face"] }, { key: "angle", label: "Turned to", value: "90 deg" }] },
  frame_corner: { title: "Finish a Corner", name: "Corner", tip: "One corner or crossing of a frame, finished its own way", pick: "refs", fields: [{ key: "met", label: "Its members; the first runs through", ref: ["face"], many: true }, { key: "finish", label: "They meet", options: [["butt", "The first runs through"], ["mitre", "Mitred"], ["auto", "As fits the corner"], ["none", "Square ends"], ["frame", "As the frame has it"]], value: "butt", again: true }, { key: "gap", label: "Gap for the weld (or empty)", value: "", half: true, free: true, when: v => v.finish !== "frame" }, { key: "cut_to", label: "Cut to its shape", options: [["", "As the frame has it"], ["yes", "Yes"], ["no", "No"]], value: "", half: true, when: v => v.finish === "butt" || v.finish === "auto" }] },
  frame_remove: { title: "Take Out Members", name: "Remove", tip: "Take members out of a frame; their lines stay in the sketch", pick: "refs", fields: [{ key: "taken", label: "The members", ref: ["face"], many: true }] },
  frame_cope: { title: "Cope Tube", name: "Cope", tip: "Cut the end of a round tube to fit the tubes it meets", pick: "refs", fields: [{ key: "coped", label: "The tube, near the end to cut", ref: ["face"] }, { key: "mates", label: "The tubes it meets", ref: ["face"], many: true }, { key: "end", label: "End", options: [["near", "The one clicked"], ["start", "Where its line starts"], ["end", "Where its line ends"]], value: "near" }] },
  frame_trim: { title: "Trim Member", name: "MemberTrim", tip: "Shorten or lengthen frame members up to another one, a plane or a body", pick: "refs", fields: [{ key: "members", label: "Members to change", ref: ["face"], many: true }, { key: "by", label: "Up to", options: [["member", "Another member"], ["plane", "A plane or a flat face"], ["body", "A body, cut to its shape"]], value: "member", again: true }, { key: "others", label: "The member to go to", ref: ["face"], many: true, when: v => v.by === "member" }, { key: "cut_at", label: "Plane or face", ref: FLAT, when: v => v.by === "plane" }, { key: "until", label: "The body", ref: ["face"], when: v => v.by === "body" }, { key: "end", label: "End that moves", options: [["auto", "The nearer one"], ["start", "Where its line starts"], ["end", "Where its line ends"]], value: "auto", half: true }, { key: "gap", label: "Gap (or empty)", value: "", free: true, half: true, when: v => v.by !== "body" }] },
  measure: { title: "Measure", tip: "Lengths, areas, radii, and how far two faces or edges are apart", pick: "either", fields: [] },
  emboss: { title: "Emboss", tip: "Raise the regions of a sketch from a face, or sink them into it", regions: true, get pick() { return tool?.values?.onto === "face" ? "face" : undefined; }, ask: "Click the face to lay the sketch on; a round one takes it wrapped.", fields: [{ key: "sketch", label: "Sketch", sketch: true }, { key: "way", label: "Way", options: [["raised", "Raised"], ["sunk", "Sunk"]], value: "raised", half: true }, { key: "depth", label: "Depth", value: "1 mm", half: true }, { key: "onto", label: "Onto", options: [["plane", "What it is drawn on"], ["face", "A face I click"]], value: "plane", again: true }, { key: "angle", label: "Turn", value: "0 deg" }] },
  rib: { title: "Rib", tip: "A wall from sketch lines to the body beside them; without a depth it goes all the way", fields: [{ key: "path_sketch", label: "Lines of", sketch: true, again: true }, { key: "thickness", label: "Thickness", value: "2 mm", half: true }, { key: "depth", label: "Depth (or empty)", value: "", half: true, free: true }, { key: "stands", label: "The wall", options: [["plane", "Lies in the sketch's plane"], ["normal", "Stands on the sketch"]], value: "plane" }, { key: "way", label: "Grows", options: [["one", "One way"], ["other", "The other way"]], value: "one", half: true }, { key: "ends", label: "Open ends", options: [["stop", "Stop there"], ["extend", "Run on"]], value: "stop", half: true }] },
  web: { title: "Web", tip: "Walls that stand on sketch lines and go down to the body, as in a grid of ribs", fields: [{ key: "path_sketch", label: "Lines of", sketch: true, again: true }, { key: "thickness", label: "Thickness", value: "2 mm", half: true }, { key: "depth", label: "Depth (or empty)", value: "", half: true, free: true }, { key: "stands", label: "The wall", options: [["plane", "Lies in the sketch's plane"], ["normal", "Stands on the sketch"]], value: "normal" }, { key: "way", label: "Grows", options: [["one", "One way"], ["other", "The other way"]], value: "one", half: true }, { key: "ends", label: "Open ends", options: [["stop", "Stop there"], ["extend", "Run on"]], value: "stop", half: true }] },
  boss: { title: "Boss", tip: "A post for a screw on a flat face, with or without ribs", pick: "face", ask: "Click where the post goes on a flat face.", fields: [{ key: "diameter", label: "Diameter", value: "6 mm", half: true }, { key: "height", label: "Height", value: "10 mm", half: true }, { key: "hole_diameter", label: "Hole (or empty)", value: "3 mm", half: true, free: true }, { key: "hole_depth", label: "Its depth (or empty)", value: "", half: true, free: true }, { key: "draft", label: "Slope (or empty)", value: "", half: true, free: true }, { key: "fillet", label: "Round at the foot", value: "", half: true, free: true }, { key: "ribs", label: "Ribs round it", value: "0", again: true }, { key: "rib_thickness", label: "Rib thickness", value: "1 mm", half: true, when: v => !/^0*$/.test(v.ribs.trim()) }, { key: "rib_length", label: "Rib length", value: "3 mm", half: true, when: v => !/^0*$/.test(v.ribs.trim()) }, { key: "rib_offset", label: "Ribs end below the top by", value: "1 mm", when: v => !/^0*$/.test(v.ribs.trim()) }] },
  rest: { title: "Rest", tip: "A flat pad on a face for something to sit on", pick: "face", ask: "Click where the pad goes.", fields: [{ key: "shape", label: "Shape", options: [["round", "Round"], ["long", "Rectangular"]], value: "round", again: true }, { key: "diameter", label: "Diameter", value: "10 mm", when: v => v.shape === "round" }, { key: "width", label: "Width", value: "10 mm", half: true, when: v => v.shape !== "round" }, { key: "length", label: "Length", value: "15 mm", half: true, when: v => v.shape !== "round" }, { key: "height", label: "Height", value: "2 mm", half: true }, { key: "draft", label: "Slope (or empty)", value: "", half: true, free: true }, { key: "thickness", label: "Hollow with walls of (or empty)", value: "", free: true }] },
  snap_fit: { title: "Snap Fit", name: "SnapFit", tip: "A springy hook on a flat face that clicks into another part", pick: "face", ask: "Click where the hook stands on a flat face.", fields: [{ key: "hook", label: "The catch points", options: [["front", "One way"], ["back", "The opposite way"], ["left", "A quarter turn on"], ["right", "A quarter turn back"]], value: "front" }, { key: "length", label: "Length", value: "10 mm", half: true }, { key: "thickness", label: "Thickness", value: "1.5 mm", half: true }, { key: "width", label: "Width", value: "5 mm", half: true }, { key: "catch_depth", label: "Catch stands out", value: "1 mm", half: true }, { key: "catch_length", label: "Catch length", value: "2 mm", half: true }, { key: "base_height", label: "Foot (or empty)", value: "", half: true, free: true }, { key: "result", label: "Result", options: [["join", "Join"], ["new", "New body"]], value: "join" }] },
  split_face: { title: "Split Face", name: "SplitFace", tip: "Draw a line across faces, so that their parts can be picked apart", pick: "refs", fields: [{ key: "on_faces", label: "Faces", ref: ["face"], many: true }, { key: "by", label: "Split by", options: [["one", "A plane or a face"], ["lines", "The outlines of a sketch"]], value: "one", again: true }, { key: "tool", label: "Plane or face", ref: FLAT, when: v => v.by === "one" }, { key: "sketch", label: "Sketch", sketch: true, when: v => v.by === "lines" }] },
  transform_face: { title: "Transform Face", name: "TransformFace", tip: "Move or turn one face; the faces beside it follow", pick: "face", ask: "Click the face to move.", fields: [{ key: "by", label: "Move by", three: true, value: ["0 mm", "0 mm", "0 mm"] }, { ...AXIS, label: "Turn about" }, { key: "angle", label: "Angle", value: "0 deg" }] },
  dogbone: { title: "Dogbone", tip: "Room in inside corners for a round cutter", pick: "refs", fields: [{ key: "on_edges", label: "Inside corners", ref: ["edge"], many: true }, { key: "diameter", label: "Cutter", value: "3.175 mm", half: true }, { key: "max_angle", label: "Corners up to", value: "90 deg", half: true }, { key: "style", label: "Shape", options: [["normal", "Dogbone, on the diagonal"], ["minimal", "Dogbone, as small as can be"], ["t_bone", "T-bone, into one side"]], value: "normal", again: true }, { key: "gap", label: "Room left (or empty)", value: "", free: true, when: v => v.style === "minimal" }, { key: "side", label: "Into the", options: [["longer", "Longer side"], ["shorter", "Shorter side"]], value: "longer", when: v => v.style === "t_bone" }] },
  repair: { title: "Repair", name: "RepairPart", tip: "Close the flat holes that missing faces left in a body", pick: "bodies", ask: "Click the body to repair.", fields: [{ key: "gap", label: "Gaps up to", value: "0.2 mm" }, { key: "holes", label: "Close holes too", options: [["yes", "Yes, with flat faces"], ["no", "No"]], value: "yes" }] },
  sheet_path: { title: "Path Flange", name: "PathFlange", tip: "Carry the lines of a sketch along an edge of a sheet", pick: "refs", fields: [{ key: "edge", label: "Edge of the sheet", ref: ["edge"] }, { key: "path_sketch", label: "Outline of the wall", sketch: true }, { key: "radius", label: "Bend radius (or empty)", value: "", free: true }] },
  sheet_tab: { title: "Tab", tip: "Add the regions of a sketch to a sheet, as thick as it is", regions: true, fields: [{ key: "sketch", label: "Sketch", sketch: true }] },
  sheet_fold: { title: "Fold", tip: "Bend a flat sheet along a line of a sketch", fields: [{ key: "path_sketch", label: "Line of", sketch: true }, { key: "angle", label: "Angle", value: "90 deg", half: true }, { key: "radius", label: "Radius (or empty)", value: "", half: true, free: true }, { key: "position", label: "The line is", options: [["centerline", "The middle of the bend"], ["start", "Where the bend starts"], ["end", "Where the bend ends"], ["mould", "Where the outer faces meet"]], value: "centerline" }, { key: "way", label: "Bends", options: [["one", "One way"], ["other", "The other way"]], value: "one", half: true }, { key: "stays", label: "Side that stays", options: [["auto", "The larger"], ["left", "Left of the line"], ["right", "Right of the line"]], value: "auto", half: true }] },
  sheet_jog: { title: "Jog", tip: "Step a sheet up along a line of a sketch, with two bends", fields: [{ key: "path_sketch", label: "Line of", sketch: true }, { key: "offset", label: "Height of the step", value: "10 mm", half: true }, { key: "measure", label: "Measured", options: [["outside", "Over both outer faces"], ["inside", "Between the inner faces"], ["faces", "From a face to the same face"]], value: "outside", half: true }, { key: "angle", label: "Angle", value: "90 deg", half: true }, { key: "radius", label: "Radius (or empty)", value: "", half: true, free: true }, { key: "position", label: "The line is", options: [["start", "Where the step begins"], ["middle", "Its middle"], ["end", "Where it ends"]], value: "start" }, { key: "way", label: "Steps", options: [["one", "One way"], ["other", "The other way"]], value: "one", half: true }, { key: "stays", label: "Side that stays", options: [["auto", "The larger"], ["left", "Left of the line"], ["right", "Right of the line"]], value: "auto", half: true }] },
  sheet_corner_join: { title: "Corner Join", name: "CornerJoin", tip: "Let two walls of a sheet meet at their corner", pick: "refs", fields: [{ key: "over", label: "The wall that covers", ref: ["face"] }, { key: "under", label: "The wall that is covered", ref: ["face"] }, { key: "way", label: "Corner", options: [["butt", "Neither covers the other"], ["partial_overlap", "Covers partly"], ["full_overlap", "Covers it all"]], value: "butt", again: true }, { key: "overlap", label: "Covers by", value: "1 mm", half: true, when: v => v.way === "partial_overlap" }, { key: "gap", label: "Gap (or empty)", value: "", half: true, free: true }] },
  sheet_bead: { title: "Bead", tip: "Press a groove along the lines of a sketch, to stiffen a sheet", fields: [{ key: "path_sketch", label: "Lines of", sketch: true }, { key: "depth", label: "Depth", value: "2 mm", half: true }, { key: "width", label: "Width", value: "8 mm", half: true }, { key: "angle", label: "Slope (or empty)", value: "", half: true, free: true }, { key: "base_radius", label: "Round (or empty)", value: "", half: true, free: true }, { key: "end_length", label: "Runs out over (or empty)", value: "", free: true }, { key: "way", label: "Pressed", options: [["one", "One way"], ["other", "The other way"]], value: "one" }] },
  sheet_perforate: { title: "Perforate", tip: "Fill a sheet with round holes", pick: "bodies", ask: "Click the sheet.", fields: [{ key: "diameter", label: "Hole", value: "3 mm", half: true }, { key: "pitch", label: "Apart", value: "6 mm", half: true }, { key: "margin", label: "Free at the edge (or empty)", value: "", free: true }, { key: "pattern", label: "Rows", options: [["staggered", "Staggered"], ["square", "Square"]], value: "staggered", half: true }, { key: "cut", label: "Cut in", options: [["flat", "The flat pattern"], ["model", "The bent part too"]], value: "flat", half: true }] },
  sheet_recognize: { title: "Recognize", name: "RecognizeSheetMetal", tip: "Take a bent plate, such as an imported one, as a sheet that can be laid flat", pick: "bodies", ask: "Click the bent plate.", fields: [] },
  dome: { title: "Dome", tip: "Raise a flat face into a dome", pick: "face", ask: "Click the flat face to raise.", fields: [{ key: "height", label: "Height", value: "5 mm" }, { key: "shape", label: "Shape", options: [["elliptical", "Elliptical, for any face"], ["spherical", "Part of a ball, for a round face"]], value: "elliptical" }, { key: "way", label: "Way", options: [["out", "Out of the body"], ["in", "Into the body"]], value: "out" }] },
  lip: { title: "Lip", tip: "A step along the rim of an open box, or the groove it fits into", pick: "face", ask: "Click the flat rim of a hollow body.", fields: [{ key: "what", label: "Make", options: [["lip", "A lip"], ["groove", "The groove for one"]], value: "lip", again: true }, { key: "width", label: "Width", value: "1.5 mm", half: true }, { key: "height", label: "Height", value: "2 mm", half: true }, { key: "side", label: "Along the rim's", options: [["inside", "Inner edge"], ["outside", "Outer edge"]], value: "inside" }, { key: "gap", label: "Play (or empty)", value: "", free: true, when: v => v.what === "groove" }] },
  tab_slot: { title: "Tab and Slot", name: "TabSlot", tip: "Tabs on one plate and slots for them in others", pick: "bodies", ask: "Click the plate that gets the tabs, then the plates that get the slots.", fields: [{ key: "count", label: "Tabs (empty: what fits)", value: "", half: true, free: true }, { key: "tab_width", label: "Tab width (or empty)", value: "", half: true, free: true }, { key: "clearance", label: "Play", value: "0.1 mm", unit: "same" }] },
  finger_joint: { title: "Finger Joint", name: "FingerJoint", tip: "Fingers that lock crossing plates together", pick: "bodies", least: 2, ask: "Click the first plate, then the plates that cross it.", fields: [{ key: "count", label: "Fingers", value: "3", half: true }, { key: "clearance", label: "Play", value: "0 mm", half: true }, { key: "edge_offset", label: "Longer at the ends by", value: "0 mm", free: true }, { key: "starts", label: "Fingers at the ends", options: [["first", "Of the first plate"], ["second", "Of the others"]], value: "first" }] },
  living_hinge: { title: "Living Hinge", name: "LivingHinge", tip: "Rows of slots that let a flat plate bend", regions: true, fields: [{ key: "sketch", label: "Area", sketch: true }, { key: "plate", label: "Plate", options: [["", "The one under the area"]], bodies: true, value: "" },
    { key: "axis", label: "Slots run", options: [["", "Along the longer side"], ["x", "Along X"], ["y", "Along Y"], ["angle", "At an angle"]], value: "", again: true }, { key: "angle", label: "Angle", value: "0 deg", when: v => v.axis === "angle" },
    { key: "slot_length", label: "Slot length", value: "20 mm", unit: "same", inch: 0.75, half: true }, { key: "bridge", label: "Bridge between", value: "3 mm", unit: "same", inch: 0.125, half: true }, { key: "row_spacing", label: "Between rows", value: "1.5 mm", unit: "same", inch: 0.0625, half: true }, { key: "slot_width", label: "Slot width", value: "0.2 mm", unit: "same", inch: 0.008, half: true },
    { key: "clip", label: "At the edges", options: [["run_out", "Run out"], ["shorten", "Shorten"], ["whole", "Whole slots only"]], value: "run_out", half: true }, { key: "margin", label: "Margin", value: "0 mm", half: true }] },
  cell_grid: { title: "Cell Grid", name: "CellGrid", tip: "Fill the regions of a sketch with holes, or with raised cells", regions: true, fields: [{ key: "sketch", label: "Sketch", sketch: true }, { key: "mode", label: "Cells", options: [["cut", "Cut out"], ["raised", "Raised"]], value: "cut", half: true, again: true }, { key: "shape", label: "Shape", options: [["hexagon", "Hexagons"], ["square", "Squares"], ["triangle", "Triangles"], ["circle", "Circles"], ["polygon", "Polygons"], ["voronoi", "Irregular"]], value: "hexagon", half: true, again: true },
    { key: "sides", label: "Sides", value: "8", half: true, when: v => v.shape === "polygon" }, { key: "dot_grid", label: "In", options: [["hexagonal", "Staggered rows"], ["square", "Straight rows"]], value: "hexagonal", half: true, when: v => v.shape === "polygon" || v.shape === "circle" },
    { key: "seed", label: "Pattern number", value: "0", half: true, when: v => v.shape === "voronoi" }, { key: "irregularity", label: "Disorder, 0 to 1", value: "0.7", half: true, when: v => v.shape === "voronoi" }, { key: "corner_radius", label: "Rounded corners", value: "0 mm", when: v => v.shape === "voronoi" },
    { key: "size", label: "Cell size", value: "6 mm", half: true }, { key: "web", label: "Wall between", value: "1.5 mm", half: true },
    { key: "extent", label: "How far", options: [["distance", "A depth"], ["through_all", "Through everything"]], value: "distance", again: true, when: v => v.mode !== "raised" }, { key: "depth", label: "Depth", value: "2 mm", half: true, when: v => v.mode === "raised" || v.extent !== "through_all" }, { key: "angle", label: "Turn", value: "0 deg", half: true },
    { key: "direction", label: "Direction", options: [["positive", "Along the sketch's normal"], ["negative", "The other way"], ["symmetric", "Both ways, half each"]], value: "positive" }, { key: "clip", label: "At the edge", options: [["whole", "Only whole cells"], ["snap", "Cells cut along the grid"], ["free", "Cells cut off at the edge"]], value: "snap", again: true }, { key: "margin", label: "Free edge", value: "0 mm", when: v => v.clip === "whole" }] },
  surface_extrude: { title: "Surface Extrude", name: "SurfaceExtrude", tip: "A skin along the lines of a sketch, open ones too", regions: true, lines: true, fields: [{ key: "sketch", label: "Sketch", sketch: true }, { key: "distance", label: "Distance", value: "10 mm" }, { key: "direction", label: "Direction", options: [["positive", "One side"], ["negative", "The other side"], ["symmetric", "Both sides, half each"]], value: "positive" }] },
  surface_revolve: { title: "Surface Revolve", name: "SurfaceRevolve", tip: "A skin from lines turned about an axis", regions: true, lines: true, fields: [{ key: "sketch", label: "Sketch", sketch: true }, { key: "axis", label: "About", options: [["X", "X axis"], ["Y", "Y axis"], ["Z", "Z axis"]], value: "Z" }, { key: "angle", label: "Angle", value: "360 deg" }] },
  patch: { title: "Patch", tip: "Close a hole in a surface, or fill the outline of a sketch", regions: true, get pick() { return tool?.values?.way === "sketch" ? undefined : "refs"; }, fields: [{ key: "way", label: "Fill", options: [["edges", "A loop of open edges"], ["sketch", "The outline in a sketch"]], value: "edges", again: true }, { key: "sketch", label: "Sketch", sketch: true, when: v => v.way === "sketch" }, { key: "on_edges", label: "Edges round the hole", ref: ["edge"], many: true, when: v => v.way !== "sketch" }, { key: "continuity", label: "Meets the faces beside it", options: [["g0", "At the edge only"], ["g1", "Smoothly (tangent)"], ["g2", "Smoothly, curvature too"]], value: "g0", when: v => v.way !== "sketch" }] },
  surface_loft: { title: "Surface Loft", name: "SurfaceLoft", tip: "A skin through the lines of several sketches", lines: true, fields: [{ key: "sections", label: "Through, in this order", sections: true, value: [] }] },
  surface_sweep: { title: "Surface Sweep", name: "SurfaceSweep", tip: "A skin from lines moved along the lines of another sketch", regions: true, lines: true, fields: [{ key: "sketch", label: "Section", sketch: true }, { key: "path_sketch", label: "Along", sketch: true }, { key: "orientation", label: "The section", options: [["perpendicular", "Turns with the path"], ["parallel", "Keeps its direction"]], value: "perpendicular", again: true }, { key: "twist", label: "Twist", value: "0 deg", half: true, when: v => v.orientation !== "parallel" }, { key: "scale", label: "Size at the end", value: "1", half: true, when: v => v.orientation !== "parallel" }] },
  surface_boundary: { title: "Boundary Surface", name: "SurfaceBoundary", tip: "A smooth skin between the two to four lines of a sketch", regions: true, lines: true, fields: [{ key: "sketch", label: "Lines of", sketch: true }] },
  surface_extend: { title: "Extend Surface", name: "SurfaceExtend", tip: "Let a surface go on past its open edges", pick: "refs", fields: [{ key: "on_edges", label: "Open edges", ref: ["edge"], many: true }, { key: "distance", label: "Distance", value: "10 mm" }, { key: "mode", label: "It goes on", options: [["natural", "As its own shape does"], ["tangent", "Straight on"], ["curvature", "With the same bend"]], value: "natural" }] },
  surface_trim: { title: "Trim Surface", name: "SurfaceTrim", tip: "Cut a surface and keep the part you click", pick: "refs", fields: [{ key: "keep", label: "The part to keep", ref: ["face"] }, { key: "by", label: "Cut by", options: [["one", "A plane or a face"], ["lines", "The lines of a sketch"], ["sheet", "Another surface, as far as it goes"], ["other", "Another surface, and that by this one"]], value: "one", again: true }, { key: "tool", label: "Plane or face", ref: FLAT, when: v => v.by === "one" }, { key: "sketch", label: "Sketch", sketch: true, when: v => v.by === "lines" }, { key: "cutter", label: "The surface to cut with", ref: ["face"], when: v => v.by === "sheet" }, { key: "keep_with", label: "The part of the other to keep", ref: ["face"], when: v => v.by === "other" }, { key: "join", label: "Join the two", options: [["no", "No"], ["yes", "Yes, into one"]], value: "no", when: v => v.by === "other" }] },
  surface_ruled: { title: "Ruled Surface", name: "RuledSurface", tip: "A strip that stands on edges of a body", pick: "refs", fields: [{ key: "on_edges", label: "Edges, one chain", ref: ["edge"], many: true }, { key: "distance", label: "Width", value: "10 mm" }, { key: "mode", label: "It stands", options: [["normal", "Square to the face"], ["tangent", "Straight on from the face"], ["angle", "At an angle to the face"], ["direction", "Along a direction"]], value: "normal", again: true }, { key: "angle", label: "Angle", value: "5 deg", when: v => v.mode === "angle" }, { key: "along", label: "Direction", ref: LINE, when: v => v.mode === "direction" }, { key: "beside", label: "The face it goes by (or none)", ref: ["face"], free: true }, { key: "side", label: "Towards", options: [["one", "One side"], ["other", "The other side"]], value: "one", half: true }, { key: "corners", label: "Corners", options: [["mitre", "Sharp"], ["round", "Round"]], value: "mitre", half: true }] },
  surface_midsurface: { title: "Midsurface", tip: "The surface in the middle of thin walls", pick: "refs", fields: [{ key: "walls", label: "A face of each wall", ref: ["face"], many: true }, { key: "max_thickness", label: "Walls no thicker than (or empty)", value: "", free: true }, { key: "holes", label: "Holes", options: [["keep", "Stay holes"], ["fill", "Filled"]], value: "keep", again: true, half: true }, { key: "suppress_holes_below", label: "Filled up to (or empty)", value: "", free: true, half: true, when: v => v.holes === "keep" }, { key: "original", label: "The body", options: [["keep", "Stays"], ["take", "Goes"]], value: "keep" }] },
  surface_untrim: { title: "Untrim", tip: "Fill the holes of a face, or give it back its outline", pick: "refs", fields: [{ key: "face", label: "Face", ref: ["face"] }, { key: "holes", label: "Holes", options: [["all", "Fill them all"], ["some", "Fill those picked"], ["none", "Leave them"]], value: "all", again: true }, { key: "on_edges", label: "An edge of each hole", ref: ["edge"], many: true, when: v => v.holes === "some" }, { key: "outer", label: "Outline", options: [["kept", "As it is"], ["span", "A full rectangle"], ["full", "All the way round"]], value: "kept" }, { key: "in_place", label: "Make it", options: [["no", "A new surface"], ["yes", "In the surface itself"]], value: "no" }] },
  surface_blend: { title: "Blend Surface", name: "SurfaceBlend", tip: "A smooth bridge between edges of two surfaces", pick: "refs", fields: [{ key: "from", label: "Edges of the first", ref: ["edge"], many: true }, { key: "to", label: "Edges of the other", ref: ["edge"], many: true }, { key: "start", label: "At the first", options: [["g0", "Only meets"], ["g1", "Tangent"], ["g2", "Curvature"]], value: "g1", half: true }, { key: "end", label: "At the other", options: [["g0", "Only meets"], ["g1", "Tangent"], ["g2", "Curvature"]], value: "g1", half: true }] },
  surface_fillet: { title: "Surface Fillet", name: "SurfaceFillet", tip: "A round between two surfaces that cross", pick: "refs", fields: [{ key: "a", label: "First surface, on the side that stays", ref: ["face"] }, { key: "b", label: "Other surface, on the side that stays", ref: ["face"] }, { key: "radius", label: "Radius", value: "5 mm" }, { key: "trim", label: "Cut back and join", options: [["both", "Both surfaces"], ["first", "Only the first"], ["none", "Neither: just the round"]], value: "both" }] },
  surface_chamfer: { title: "Surface Chamfer", name: "SurfaceChamfer", tip: "A flat strip between two surfaces that cross", pick: "refs", fields: [{ key: "a", label: "First surface, on the side that stays", ref: ["face"] }, { key: "b", label: "Other surface, on the side that stays", ref: ["face"] }, { key: "distance", label: "Distance", value: "5 mm", half: true }, { key: "distance2", label: "On the other (or empty)", value: "", half: true, free: true }, { key: "trim", label: "Cut back and join", options: [["both", "Both surfaces"], ["first", "Only the first"], ["none", "Neither: just the strip"]], value: "both" }] },
  surface_match: { title: "Match Surface", name: "SurfaceMatch", tip: "Bend a surface so that it meets another smoothly", pick: "refs", fields: [{ key: "surface", label: "Surface to bend", ref: ["face"] }, { key: "on_edges", label: "Edges of the other it should meet", ref: ["edge"], many: true }, { key: "order", label: "Meets it", options: [["g0", "At the edge only"], ["g1", "Smoothly (tangent)"], ["g2", "Smoothly, curvature too"]], value: "g2" }] },
  unstitch: { title: "Unstitch", tip: "Take faces of a surface apart, to be surfaces of their own", pick: "refs", fields: [{ key: "on_faces", label: "Faces", ref: ["face"], many: true }, { key: "take", label: "Take apart", options: [["faces", "The faces picked"], ["all", "All faces of the body"]], value: "faces" }] },
  surface_fair: { title: "Fair", name: "Fair", tip: "Smooth a freeform surface while its edges stay", pick: "refs", fields: [{ key: "on_faces", label: "Faces", ref: ["face"], many: true }, { key: "take", label: "Smooth", options: [["faces", "The faces picked"], ["all", "All faces of the body"]], value: "faces" }, { key: "strength", label: "Strength, above 0 to 1", value: "1" }, { key: "iterations", label: "Steps", value: "1" }, { key: "edges", label: "Its edges", options: [["keep", "Stay, and so does the way it meets others"], ["move", "May move"]], value: "keep" }, { key: "tolerance", label: "Moves by no more than (or empty)", value: "", free: true }] },
  surface_rebuild: { title: "Rebuild", name: "Rebuild", tip: "Give a freeform surface other degrees and spans, within a tolerance", pick: "refs", fields: [{ key: "on_faces", label: "Faces", ref: ["face"], many: true }, { key: "degree_u", label: "Degree along U", value: "3" }, { key: "degree_v", label: "Degree along V", value: "3" }, { key: "spans_u", label: "Spans along U", value: "4" }, { key: "spans_v", label: "Spans along V", value: "4" }, { key: "tolerance", label: "Off by no more than", value: "0.05" }, { key: "continuity", label: "Where it met others smoothly", options: [["keep", "It still does"], ["g0", "Only the edge stays"]], value: "keep" }] },
  reverse_normal: { title: "Reverse Normal", name: "ReverseNormal", tip: "Turn a surface inside out", pick: "refs", fields: [{ key: "on_faces", label: "Faces", ref: ["face"], many: true }, { key: "take", label: "Turn over", options: [["faces", "The faces picked"], ["all", "All faces of the body"]], value: "all" }] },
  surface_offset: { title: "Offset Surface", name: "OffsetSurface", tip: "A skin at a distance from a face", pick: "face", ask: "Click the face to follow.", fields: [{ key: "distance", label: "Distance", value: "2 mm" }] },
  thicken: { title: "Thicken", tip: "Make a solid of a surface", pick: "bodies", ask: "Click the surfaces to thicken.", fields: [{ key: "thickness", label: "Thickness", value: "2 mm", half: true }, { key: "sides", label: "To", options: [["one", "One side"], ["both", "Both sides, half each"]], value: "one", half: true }] },
  stitch: { title: "Stitch", tip: "Join surfaces along their edges; a closed skin becomes a solid", pick: "bodies", ask: "Click the surfaces to join.", fields: [{ key: "tolerance", label: "Gap allowed (empty: the smallest)", value: "", free: true }] },
  sheet_base: { title: "Base Plate", name: "BaseFlange", tip: "A flat sheet from the regions of a sketch", regions: true, fields: [{ key: "sketch", label: "Sketch", sketch: true }, { key: "thickness", label: "Thickness", value: "2 mm", unit: "stored", half: true }, { key: "bend_radius", label: "Bend radius", value: "Thickness", half: true }] },
  sheet_flange: { title: "Flange", name: "EdgeFlange", tip: "Bend a wall up along edges of a sheet", pick: "edges", ask: "Click the edges of the sheet to bend walls from.", fields: [{ key: "height", label: "Height", value: "10 mm", half: true }, { key: "angle", label: "Angle", value: "90 deg", half: true }, { key: "position", label: "At the edge", options: [["inside", "The wall's outer face"], ["material_outside", "The wall's inner face"], ["outside", "The start of the bend"]], value: "inside" }, { key: "side", label: "Towards", options: [["one", "The side clicked"], ["other", "The other side"]], value: "one" }] },
  sheet_hem: { title: "Hem", tip: "Fold edges of a sheet back on themselves", pick: "edges", ask: "Click the edges of the sheet to fold back.", fields: [{ key: "length", label: "Length", value: "5 mm" }, { key: "side", label: "Towards", options: [["one", "The side clicked"], ["other", "The other side"]], value: "one" }] },
  sheet_unfold: { title: "Unfold", tip: "Lay a sheet flat, or fold it up again", pick: "bodies", ask: "Click the sheet.", fields: [{ key: "way", label: "Do", options: [["flat", "Lay it flat"], ["fold", "Fold it up again"]], value: "flat" }] },
  sheet_convert: { title: "Convert", name: "ConvertToSheetMetal", tip: "Make a sheet of a plate-like body", pick: "face", ask: "Click the flat face the sheet starts from.", fields: [{ key: "thickness", label: "Thickness", value: "2 mm", unit: "stored", half: true }, { key: "bend_radius", label: "Bend radius", value: "Thickness", half: true }] },
  construction_plane: { title: "Plane", name: "ConstructionPlane", tip: "A plane to draw on, mirror about or cut along", pick: "refs", fields: [
    { key: "way", label: "Made", options: [["offset", "At a distance from a plane"], ["angle", "At an angle, about a line"], ["midplane", "Halfway between two planes"], ["points", "Through three points"], ["tangent", "Along a round face"], ["square", "Square to a line, at a point"], ["through", "Like another plane, through a point"], ["axispoint", "Through a line and a point"], ["edges", "Through two lines"], ["upright", "Through a line, upright on a plane"]], value: "offset", again: true },
    { key: "axis", label: "Line", ref: LINE, when: v => ["angle", "square", "axispoint", "upright"].includes(v.way) }, { key: "base", label: "Plane or flat face", ref: FLAT, when: v => ["offset", "angle", "through", "upright"].includes(v.way) },
    { key: "a", label: "First plane", ref: FLAT, when: v => v.way === "midplane" }, { key: "b", label: "Second plane", ref: FLAT, when: v => v.way === "midplane" },
    { key: "p1", label: "First point", ref: SPOT, when: v => v.way === "points" }, { key: "p2", label: "Second point", ref: SPOT, when: v => v.way === "points" }, { key: "p3", label: "Third point", ref: SPOT, when: v => v.way === "points" },
    { key: "face", label: "Round face", ref: ["face"], when: v => v.way === "tangent" }, { key: "point", label: "Point", ref: SPOT, when: v => ["square", "through", "axispoint"].includes(v.way) },
    { key: "e1", label: "First line", ref: ["axis", "edge"], when: v => v.way === "edges" }, { key: "e2", label: "Second line", ref: ["axis", "edge"], when: v => v.way === "edges" },
    { key: "offset", label: "Distance", value: "10 mm", when: v => v.way === "offset" }, { key: "angle", label: "Angle", value: "45 deg", when: v => v.way === "angle" }] },
  construction_axis: { title: "Axis", name: "ConstructionAxis", tip: "A line to turn or measure about", pick: "refs", fields: [
    { key: "way", label: "Made", options: [["round", "In the middle of a round face"], ["points", "Through two points"], ["planes", "Where two planes meet"], ["edge", "Along a straight edge"], ["square", "Square to a face, at a point"]], value: "round", again: true },
    { key: "face", label: "Face", ref: ["face"], when: v => v.way === "round" || v.way === "square" }, { key: "point", label: "Point", ref: SPOT, when: v => v.way === "square" },
    { key: "p1", label: "First point", ref: SPOT, when: v => v.way === "points" }, { key: "p2", label: "Second point", ref: SPOT, when: v => v.way === "points" },
    { key: "a", label: "First plane", ref: FLAT, when: v => v.way === "planes" }, { key: "b", label: "Second plane", ref: FLAT, when: v => v.way === "planes" }, { key: "edge", label: "Edge", ref: ["edge"], when: v => v.way === "edge" }] },
  construction_point: { title: "Point", name: "ConstructionPoint", tip: "A point to measure or build from", pick: "refs", fields: [
    { key: "way", label: "Made", options: [["corner", "At a corner"], ["centre", "In the middle of a round edge or a ball"], ["lines", "Where two edges meet or come closest"], ["crossing", "Where a line meets a plane"], ["planes", "Where three planes meet"], ["along", "Part of the way along an edge"], ["average", "In the middle of two or three points"]], value: "corner", again: true },
    { key: "point", label: "Corner", ref: SPOT, when: v => v.way === "corner" }, { key: "p1", label: "First point", ref: SPOT, when: v => v.way === "average" }, { key: "p2", label: "Second point", ref: SPOT, when: v => v.way === "average" }, { key: "p3", label: "Third point, if any", ref: SPOT, free: true, when: v => v.way === "average" }, { key: "round", label: "Round edge or ball", ref: ["edge", "face"], when: v => v.way === "centre" },
    { key: "e1", label: "Line", ref: ["axis", "edge"], when: v => v.way === "lines" || v.way === "crossing" }, { key: "e2", label: "Other line", ref: ["axis", "edge"], when: v => v.way === "lines" },
    { key: "a", label: "Plane", ref: FLAT, when: v => v.way === "crossing" || v.way === "planes" }, { key: "b", label: "Second plane", ref: FLAT, when: v => v.way === "planes" }, { key: "c", label: "Third plane", ref: FLAT, when: v => v.way === "planes" },
    { key: "edge", label: "Edge", ref: ["edge"], when: v => v.way === "along" }, { key: "t", label: "How far, 0 to 1", value: "0.5", when: v => v.way === "along" }] },
  move: { title: "Move", tip: "Move or turn bodies, or copy them there", pick: "bodies", ask: "Click the bodies to move.", fields: [{ key: "by", label: "Move by", three: true, value: ["0 mm", "0 mm", "0 mm"] }, { ...AXIS, label: "Turn about" }, { key: "angle", label: "Angle", value: "0 deg" }, { key: "copy", label: "Keep the original", options: [["no", "No, move it"], ["yes", "Yes, make a copy"]], value: "no" }] },
  align: { title: "Align", tip: "Bring a face, edge or corner of a body to one of another", pick: "spots", takes: ["corner", "edge", "face"], asks: ["Click the place on the body that moves: a flat face, an edge, a corner or a hole.", "Now click the place on another body to bring it to."], fields: [{ ...ONTO }, { key: "way", label: "The two", options: [["meet", "Face each other"], ["same", "Face the same way"]], value: "meet", half: true }, { key: "angle", label: "Turn", value: "0 deg", half: true }] },
  mirror: { title: "Mirror", tip: "A mirror image of bodies or of steps", get pick() { return tool?.values?.what === "steps" ? undefined : "bodies"; }, ask: "Click the bodies to mirror.", fields: [{ key: "what", label: "Copies of", options: [["bodies", "Bodies"], ["steps", "Steps of the history"]], value: "bodies", again: true }, { key: "steps", label: "Steps", steps: true, value: [], when: v => v.what === "steps" }, { key: "plane", label: "Across", planes: true, options: [["YZ", "YZ plane"], ["XZ", "XZ plane"], ["XY", "XY plane"]], value: "YZ" }] },
  pattern: { title: "Pattern", tip: "Copies of bodies or steps in rows, round an axis or along lines", get pick() { return tool?.values?.what === "steps" ? undefined : "bodies"; }, ask: "Click the bodies to repeat.", fields: [
    { key: "what", label: "Copies of", options: [["bodies", "Bodies"], ["steps", "Steps of the history"]], value: "bodies", again: true }, { key: "steps", label: "Steps", steps: true, value: [], when: v => v.what === "steps" }, 
    { key: "shape", label: "Copies", options: [["rectangular", "In rows"], ["circular", "Round an axis"], ["path", "Along lines of a sketch"]], value: "rectangular", again: true },
    { key: "path_sketch", label: "Lines of", sketch: true, when: v => v.shape === "path" }, { ...AXIS, options: v => [...AXIS.options, ...(v.shape === "circular" ? otherAxes() : [])], value: "X", when: v => v.shape !== "path" }, ...patternRow("", v => v.shape === "rectangular"), { key: "over", label: "That is", options: [["each", "From one to the next"], ["whole", "From the first to the last"]], value: "each", when: v => v.shape === "path" }, { key: "turning", label: "The copies", options: [["same", "Keep their direction"], ["path", "Turn with the lines"]], value: "same", half: true, when: v => v.shape === "path" }, { key: "way", label: "From", options: [["one", "This end"], ["other", "The other end"]], value: "one", half: true, when: v => v.shape === "path" }, { key: "side", label: "To", ...SIDES, when: v => v.shape !== "path" }, { ...AXIS, key: "axis2", label: "Then along", value: "Y", when: v => v.shape === "rectangular" }, ...patternRow("2", v => v.shape === "rectangular"), { key: "side2", label: "To", ...SIDES, when: v => v.shape === "rectangular" && (v.by2 === "fill" || !["", "1"].includes(v.count2.trim())) },
    { key: "angle", label: "Over", value: "360 deg", half: true, when: v => v.shape === "circular" }, { key: "without", label: "Leave out copies (numbers; the original is 1)", value: "", free: true, when: v => v.shape !== "path" }] },
  boundary_fill: { title: "Boundary Fill", name: "BoundaryFill", tip: "Make solids of the spaces that bodies and planes close off", pick: "bodies", ask: "Click the bodies that close off the space.", fields: [{ key: "planes", label: "Closed off by planes too", ticks: ["XY", "XZ", "YZ"], value: [], free: true }, { key: "cells", label: "Cells to fill", cells: true, value: [], free: true }, OPERATION, { key: "tools", label: "Bodies picked", options: [["keep", "Keep them"], ["remove", "Take them away"]], value: "keep" }] },
  combine: { title: "Combine", tip: "Join, cut or intersect bodies", pick: "bodies", ask: "Click the body to keep, then the bodies to combine with it.", fields: [{ key: "operation", label: "Result", options: [["join", "Join"], ["cut", "Cut"], ["intersect", "Intersect"]], value: "join" }, { key: "keep", label: "Keep the others", options: [["no", "No"], ["yes", "Yes"]], value: "no" }] },
  split: { title: "Split", tip: "Cut a body in two along a plane, a flat face or a line", get pick() { return tool?.values?.along === "face" ? "refs" : "bodies"; }, ask: "Click the body to split.", fields: [{ key: "along", label: "Along", options: [["plane", "A plane"], ["face", "A flat face, carried on"], ["line", "A line of a sketch"]], value: "plane", again: true }, { key: "tool", label: "The face", ref: ["face"], when: v => v.along === "face" }, { key: "path_sketch", label: "Line of", sketch: true, when: v => v.along === "line" }, { key: "plane", label: "The plane", planes: true, options: [["YZ", "YZ plane"], ["XZ", "XZ plane"], ["XY", "XY plane"]], value: "YZ", when: v => v.along === "plane" }, { key: "offset", label: "Distance from it", value: "0 mm", when: v => v.along === "plane" }] },
  scale: { title: "Scale", tip: "Make bodies larger or smaller", pick: "bodies", ask: "Click the bodies to scale.", fields: [{ key: "factor", label: "Factor", value: "2" }, { key: "about", label: "About", options: [["centre", "The middle of the bodies"], ["origin", "The origin"]], value: "centre" }] },
  remove: { title: "Remove", tip: "Take bodies out of the design from here on", pick: "bodies", ask: "Click the bodies to remove.", fields: [] },
  shell: { title: "Shell", tip: "Hollow a body out, open at a face", pick: "face", ask: "Click the face to leave open.", fields: [{ key: "thickness", label: "Wall", value: "2 mm" }] },
};
// Fields start with what SolidCraft's windows start with. In a design that is not in millimetres
// that is as a rule the same number of the design's units; `unit` says how the length is kept instead: "round" as a round
// number near it, "same" as it is, "stored" as written; `inch` is a size of its own for inches.
const COUNTS = new Set(["count", "count2", "without", "turns", "sides", "seed", "irregularity", "factor", "scale"]);
const inUnits = mm => `${+(mm / state.unitSize).toFixed(6)} ${state.units}`;
function startsWith(f) {
  const n = typeof f.value === "string" && !f.options && !COUNTS.has(f.key) && /^([\d.]+)( mm)?$/.exec(f.value);
  if (f.three && state.units !== "mm") return f.value.map(v => v.replace(" mm", " " + state.units));
  if (state.units === "mm" || !n || f.unit === "stored") return Array.isArray(f.value) ? [...f.value] : f.value;
  if (f.inch && /^(in|ft)$/.test(state.units)) return inUnits(f.inch * 25.4);
  if (f.unit === "same") return inUnits(n[1]);
  if (f.unit === "round") { const v = n[1] / state.unitSize, ten = 10 ** Math.floor(Math.log10(v)); return inUnits([1, 2, 5, 10].map(k => k * ten).reduce((a, b) => (Math.abs(b - v) < Math.abs(a - v) ? b : a)) * state.unitSize); }
  return `${n[1]} ${state.units}`;
}
/** Open a tool; with `own` (parts/history.js) for a step that is there, filled with what it has. */
function startTool(kind, own) {
  if (!state) return;
  if (tool?.own && !own) { tool.own.then(kind); return endTool(); }
  if (!own && state.marker < state.features.length && kind !== "measure") return note("Roll the history to its end first: new features go there.");
  stop(); page.close();
  if (!own) lastTool = kind;
  const t = TOOLS[kind];
  tool = { kind, values: Object.fromEntries(t.fields.map(f => [f.key, f.ref ? (f.many ? [] : null) : startsWith(f)])), edges: [], bodies: [], spots: [], face: null, items: [], found: null, error: "", chooses: t.fields.includes(CHOSEN) };
  if (t.regions) { const all = state.features.filter(f => f.type === "sketch"); tool.values.sketch = String(all.at(-1)?.id ?? ""); if (kind === "sweep") tool.values.path_sketch = String(all.at(-2)?.id ?? ""); }
  const drawn = state.features.filter(f => f.type === "sketch").map(f => String(f.id));
  if (kind === "mirror" || kind === "pattern") tool.values.steps = stepsToCopy().slice(-1);
  if (kind === "frame_member") askSizes(() => { if (tool?.kind === kind) renderPane(); });
  if (kind === "split_face") tool.values.sketch = drawn.at(-1) ?? "";
  if (["pipe", "rib", "web", "frame_member", "pattern", "hole", "split", "sheet_bead", "sheet_path", "sheet_fold", "sheet_jog", "solid_sweep"].includes(kind)) tool.values.path_sketch = drawn.at(-1) ?? "";
  if (kind.startsWith("surface_") || kind === "patch") for (const f of t.fields) if (f.sketch) tool.values[f.key] = drawn.at(f.key === "path_sketch" ? -2 : -1) ?? "";
  if (kind === "loft" || kind === "surface_loft") tool.values.sections = drawn.slice(-2);
  if (t.pick === "face" && selected?.face != null) tool.face = { body: selected.body, face: selected.face, point: selected.point };
  if (t.pick === "bodies" && selected) tool.bodies = [selected.body];
  if (kind === "sketch" && tool.face) return startSketch({ face: tool.face });
  if (kind === "measure" && selected?.face != null) tool.items = [{ body: selected.body, face: selected.face }];
  if (t.pick === "spots" && t.takes.includes("face") && selected?.face != null) tool.spots = [{ body: selected.body, face: selected.face, point: selected.point }];
  if (t.pick === "bodies" && t.least !== 0 && !tool.bodies.length && state.bodies.length === 1) tool.bodies = [state.bodies[0].key];
  if (t.pick === "refs" && selected?.face != null) giveRef({ body: selected.body, face: selected.face, point: selected.point });
  if (own) {
    tool.own = own;
    own.fill(tool);
    // A field of one choice is saved under the name it shares with others.
    for (const f of t.fields) if (f.as && f.as in tool.values && f.when(tool.values)) tool.values[f.key] = tool.values[f.as];
    for (const f of t.fields) if (f.as) delete tool.values[f.as];
  }
  trialFitted = false;
  endTrial();
  selected = null; selectedFeature = null;
  view?.setLooks(looks()); showPicks(); showShape(); renderTree(); renderTools(); renderPane();
  if (kind === "measure") measureItems();
  if (matchMedia("(pointer: fine)").matches) $("#pane input")?.focus();
}
function endTool() { const own = tool?.own; tool = null; own?.left(); if (sketcher) { sketcher.measured = null; sketcher.spots = []; } endTrial(); showConstructed(); showShape(); view?.setLooks(looks()); view?.mark([]); syncPicked(); tab ||= "about"; renderTools(); renderPane(); }
function showPicks() {
  if (!view || !tool) return;
  if (tool.kind === "measure") {
    const last = tool.items.at(-1);
    view.mark((tool.found?.items || []).flatMap((it, i) => (tool.items[i] ? it.edges.map(e => [indexOf(tool.items[i].body), e]) : [])));
    last?.face != null ? view.setPicked(indexOf(last.body), last.face) : view.setPicked(null);
    return;
  }
  if (TOOLS[tool.kind].pick === "spots") {
    const many = TOOLS[tool.kind].many, last = tool.spots.findLast(s => s.face != null);
    sketcher.spots = tool.spots.map((s, i) => ({ at: s.corner || s.point, text: many ? "" : String(i + 1) }));
    sketcher.redraw();
    view.mark(tool.spots.filter(s => s.edge != null).map(s => [indexOf(s.body), s.edge]));
    return last ? view.setPicked(indexOf(last.body), last.face) : view.setPicked(null);
  }
  if (TOOLS[tool.kind].pick === "refs") {
    const taken = refFields().flatMap(f => tool.values[f.key] || []), last = taken.findLast(s => s.face != null);
    sketcher.spots = taken.filter(s => s.corner).map(s => ({ at: s.corner, text: "" }));
    showConstructed();
    view.mark(taken.filter(s => s.edge != null).map(s => [indexOf(s.body), s.edge]));
    return last ? view.setPicked(indexOf(last.body), last.face) : view.setPicked(null);
  }
  view.mark(tool.edges.map(e => [indexOf(e.body), e.edge]));
  tool.face ? view.setPicked(indexOf(tool.face.body), tool.face.face) : view.setPicked(null);
  if (tool.own) { sketcher.spots = tool.own.picks(tool); sketcher.redraw(); }
}
/** Measure what is picked: one face or edge, or two and what is between them. */
let measureId = 0;
function measureItems() {
  tool.found = null; sketcher.measured = null; sketcher.redraw();
  if (tool.items.length) worker.postMessage({ type: "between", id: ++measureId, items: tool.items });
  showPicks(); renderPane();
}
function measuredItems({ id, value }) {
  if (tool?.kind !== "measure" || id !== measureId) return;
  tool.found = value; tool.error = value.error || "";
  sketcher.measured = value.from && value.distance > 0 ? { from: value.from, to: value.to, text: (value.exact ? "" : "about ") + long(value.distance) } : null;
  sketcher.redraw(); showPicks(); renderPane();
}
function pickToMeasure(x, y) {
  const e = view.pickEdge(x, y, 6, true), p = !e && view.pick(x, y);
  if (!e && !p) return;
  const one = { body: state.bodies[(e || p).body].key, ...(e ? { edge: e.edge } : { face: p.face }) };
  const i = tool.items.findIndex(o => o.body === one.body && o.edge === one.edge && o.face === one.face);
  if (i >= 0) tool.items.splice(i, 1); else if (tool.items.length > 1) tool.items = [one]; else tool.items.push(one);
  measureItems();
}
function paneMeasure() {
  const f = tool.found, n = tool.items.length, at = p => p && p.map(x => inUnit(x)).join(", ");
  const out = [el("h3", { textContent: "Measure" }), el("p", { className: "dim", textContent: n === 0 ? "Click a face or an edge." : n === 1 ? "Click another to measure between them." : "Click again to start with another." })];
  if (f?.distance != null) {
    // Two flat faces that look away from each other are 180° apart: said as parallel.
    const flat = f.angle != null && (f.angle < 1e-6 || f.angle > 180 - 1e-6) ? "parallel" : f.angle != null ? num(f.angle, 3) + "°" : null;
    out.push(facts([["Nearest", (f.exact ? "" : "about ") + long(f.distance)], ["Along X, Y, Z", f.distance > 0 ? at(f.to.map((v, i) => v - f.from[i])) + " " + units() : null], ["Angle", flat], ["Between centres", long(f.centres)]]));
  }
  (f?.items || []).forEach((it, i) => {
    const body = tool.items[i] && state.bodies[indexOf(tool.items[i].body)]?.name, face = it.area != null || tool.items[i]?.face != null;
    out.push(el("h4", { textContent: `${it.kind} ${face ? "face" : "edge"}` }),
      facts([["Body", body], ["Length", long(it.length)], ["Area", it.area != null ? wide(it.area) : null], ["Radius", long(it.radius)], ["Diameter", it.radius != null ? long(2 * it.radius) : null], ["Ring radius", long(it.ring)], ["Goes round", it.sweep != null ? num(it.sweep, 3) + "°" : null], [it.kind === "Cylinder" || it.kind === "Cone" ? "Axis through" : "Centre", at(it.centre)]]));
  });
  if (tool.error) out.push(el("p", { className: "bad", role: "alert", textContent: tool.error }));
  out.push(el("div", { className: "end" }, el("button", { className: "second", textContent: "Close", onclick: endTool })));
  return out;
}
/** Whether the tool in use asks for bodies: then the list of them can be clicked too. */
const wantsBodies = () => !!tool && TOOLS[tool.kind].pick === "bodies";
function takeBody(key) {
  const i = tool.bodies.indexOf(key);
  i >= 0 ? tool.bodies.splice(i, 1) : tool.bodies.push(key);
  view.setLooks(looks()); renderTree();
}
// Construction planes, axes and points: drawn over the view, and picked there or by name.
const constructed = kind => (state?.constructions || []).filter(c => !kind || c.kind === kind).map(c => ({ ...c, name: state.features.find(f => f.id === c.id)?.name || kind }));
const NAMED = { plane: ["XY", "XZ", "YZ"], axis: ["X", "Y", "Z"], point: ["O"] };
const hiddenConstructed = new Set();
/** Save the design with what is hidden now. Showing one body alone is only a way to look. */
function save() { ask({ type: "save", view: { bodies: Object.fromEntries(hidden), constructions: [...hiddenConstructed] } }, "Saving"); }
/** Draw them, or those of a trial; what the tool has taken stands out. */
function showConstructed(list = state?.constructions || []) {
  if (!sketcher) return;
  const taken = tool ? new Set(refFields().map(f => tool.values[f.key]?.construct).filter(x => x != null)) : new Set();
  if (selectedFeature != null) taken.add(state?.features[selectedFeature]?.id);
  const had = new Set((state?.constructions || []).map(c => c.id));
  page.part("sketches")?.chosen(selectedFeature == null ? null : state?.features[selectedFeature]);
  sketcher.constructs = list.filter(c => !hiddenConstructed.has(c.id) || taken.has(c.id)).map(c => ({ ...c, on: taken.has(c.id), made: !had.has(c.id) }));
  sketcher.redraw();
}
const given = v => (Array.isArray(v) ? v.length > 0 : !!v); // whether a place has something
const refFields = () => (tool ? TOOLS[tool.kind].fields.filter(f => f.ref && (!f.when || f.when(tool.values))) : []);
/** The place a click goes to: the one chosen, or the first that is empty. */
const refAt = () => { const all = refFields(); return all.find(f => f.key === tool.slot) || all.find(f => !given(tool.values[f.key])) || all.at(-1); };
/** Whether two clicks on a long body mean the same end of it: the one nearer to them. */
function sameEnd(a, b) {
  const m = meshes.get(a.body);
  if (!m?.edges.length || !a.point || !b.point) return a.face === b.face;
  // Its axis runs about between the two points of it that are farthest apart.
  const farthest = from => { let best = from, most = -1; for (let i = 0; i < m.edges.length; i += 3) { const p = placed(m, [m.edges[i], m.edges[i + 1], m.edges[i + 2]]), d = V.sub(p, from), l = V.dot(d, d); if (l > most) { most = l; best = p; } } return best; };
  const p = farthest(a.point), q = farthest(p), middle = V.mul(V.add(p, q), 0.5), along = V.sub(q, p), beyond = x => V.dot(V.sub(x.point, middle), along) > 0;
  return beyond(a) === beyond(b);
}
function giveRef(ref, f = refAt()) {
  if (!f) return;
  if (f.many) {
    // One more, or one less; the next clicks go here too, until another place is touched.
    const all = tool.values[f.key], i = all.findIndex(o => o.body === ref.body && (f.ends ? sameEnd(o, ref) : o.edge === ref.edge && o.face === ref.face));
    tool.values[f.key] = i >= 0 ? all.toSpliced(i, 1) : [...all, ref];
    tool.slot = f.key;
    return;
  }
  tool.values[f.key] = ref;
  tool.slot = null;
  TOOLS[tool.kind].taken?.(f, ref);
}
/** How long the round face of a pick is along its axis, in mm; Infinity where its picture doesn't say. */
function roundLength(ref) {
  const m = meshes.get(ref.body), own = [];
  m?.faces.forEach((f, i) => { if (f === ref.face) own.push(i); });
  const at = (list, i) => [...list.subarray(3 * i, 3 * i + 3)], n = own.length && at(m.normals, own[0]);
  const axis = own.map(i => V.cross(n, at(m.normals, i))).reduce((a, b) => (V.dot(b, b) > V.dot(a, a) ? b : a), [0, 0, 0]), l = Math.sqrt(V.dot(axis, axis));
  if (l < 0.1) return Infinity;
  const along = own.map(i => V.dot(at(m.positions, i), axis) / l);
  return along.reduce((a, b) => Math.max(a, b)) - along.reduce((a, b) => Math.min(a, b));
}
/** The module that gives involute teeth the diameter over them, null while their numbers are no numbers. */
function splineModule(v, diameter) { const m = diameter / (+v.teeth + 2 * (+v.addendum + +v.profile_shift)); return m > 0 && Number.isFinite(m) ? m : null; }
/** What was not typed follows the shaft or bore picked, as in the original. */
async function splineTaken(f, ref) {
  if (f.key !== "spline_shaft" && f.key !== "spline_bore") return;
  const own = tool, v = own.values, shaft = f.key === "spline_shaft", { radius, error } = await page.call("spline_radius", JSON.stringify(ref), !shaft);
  if (tool !== own || v[f.key] !== ref) return;
  if (error) { v[f.key] = null; renderPane(); own.unfit = true; return note(error, true); }
  if (own.unfit) { own.unfit = false; note(""); }
  const t = TOOLS.shaft_spline.fields, start = key => { const f = t.find(f => f.key === key); return startsWith(f.starts ? { ...f, value: f.starts(v) ?? "" } : f); }, set = (key, mm) => { own.auto ||= {}; if (v[key] === (own.auto[key] ?? start(key)) && Number.isFinite(mm)) own.auto[key] = v[key] = inUnits(mm); };
  if (shaft) own.radius = [ref, radius];
  if (!own.own) {
    set("length", Math.min(own.radius && given(v.spline_shaft) ? 2 * own.radius[1] : 20, ...["spline_shaft", "spline_bore"].filter(k => given(v[k])).map(k => roundLength(v[k]))));
    if (shaft) { set("cutter_diameter", 4 * radius); if (v.form === "involute") set("module", splineModule(v, 2 * radius) ?? NaN); else set("major_diameter", 2 * radius); }
  }
  renderPane();
}
let splineAsked = 0;
/** What teeth the numbers make, under the form. */
async function splineTells(fields) {
  const mine = ++splineAsked, own = tool, v = own.values, asked = { ...fields };
  if (splineFits(v)) {
    if (own.radius?.[0] !== v.spline_shaft) own.radius = [v.spline_shaft, (await page.call("spline_radius", JSON.stringify(v.spline_shaft), false)).radius ?? 0];
    asked[v.form === "involute" ? "module" : "major_diameter"] = `${v.form === "involute" ? splineModule(v, 2 * own.radius[1]) : 2 * own.radius[1]} mm`;
  }
  const got = await page.call("spline_teeth", JSON.stringify(asked)), p = $("#tells");
  if (mine !== splineAsked || tool !== own || !p) return;
  if (got.error) { p.textContent = ""; return says(got.error); }
  const long = mm => inUnits(+mm.toFixed(3));
  p.textContent = `The shaft's teeth: ${long(got.major)} over them, ${long(got.minor)} at their roots. The hub's: ${long(got.hub_minor)} inside them, ${long(got.hub_major)} at their roots.${got.pitch ? ` Pitch circle ${long(got.pitch)}.` : ""} The hub turns by ${+got.play.toFixed(3)}° on the shaft and goes on in ${got.positions === 1 ? "one place" : `${got.positions} places`}.${got.undercut ? " The roots are undercut." : ""}${TOOLS.shaft_spline.slow(v) ? " Cutting them can take a minute or more, so they are shown only after OK." : ""}`;
}
function takeRef(x, y) {
  const f = refAt(), c = sketcher.constructAt(x, y, f.ref), s = c?.sure ? null : spotAt(x, y, f.ref);
  if (!c && !s) return;
  giveRef(s || { construct: c.id }, f);
  showPicks(); renderPane();
}
/** The choices for a place: names, constructions, and what was clicked. */
function refSelect(f, id) {
  const v = tool.values[f.key], list = [["", refAt() === f ? "Click it, or choose" : "Choose"]];
  for (const kind of f.ref) if (NAMED[kind]) list.push(...NAMED[kind].map(n => ["n:" + n, n === "O" ? "The origin" : `${n} ${kind}`]), ...constructed(kind).map(c => ["c:" + c.id, c.name]));
  if (f.many) { if (v.length) list.push(["picked", `${v.length} ${v[0].edge != null ? "edge" : "face"}${v.length === 1 ? "" : "s"}`]), (list[0][1] = "None: start again"); }
  else if (v?.body) list.push(["picked", `${v.corner ? "A corner" : v.edge != null ? "An edge" : "A face"} of ${state.bodies[indexOf(v.body)]?.name || "a body"}`]);
  const x = el("select", { id, className: refAt() === f ? "next" : "", onchange: () => {
    const [kind, name] = [x.value[0], x.value.slice(2)];
    if (x.value !== "picked") tool.values[f.key] = !x.value ? (f.many ? [] : null) : kind === "n" ? { name } : { construct: +name };
    tool.slot = null;
    showPicks(); renderPane();
  } }, ...list.map(([value, textContent]) => el("option", { value, textContent })));
  x.value = !given(v) ? "" : v.body || f.many ? "picked" : v.name ? "n:" + v.name : "c:" + v.construct;
  // A click in the view goes to the place that was touched last.
  x.addEventListener("pointerdown", () => { tool.slot = f.key; });
  return x;
}
/** What is clicked for a tool that takes places: a corner before an edge before the face behind. */
function spotAt(x, y, takes) {
  const box = $("#view").getBoundingClientRect(), from = p => { const [a, b] = view.cam.toScreen(p, box.width, box.height); return Math.hypot(a - x + box.left, b - y + box.top); };
  if (takes.includes("corner")) {
    let best = null;
    // Round the pointer too: just beside a corner there may be another body, or none.
    for (let k = 0; k < 9; k++) {
      const [px, py] = k ? [x + 6 * Math.cos((k * Math.PI) / 4), y + 6 * Math.sin((k * Math.PI) / 4)] : [x, y], e = view.pickEdge(px, py, 9, true);
      if (!e) continue;
      const body = state.bodies[e.body].key, m = meshes.get(body), ks = [];
      m.edgeOf.forEach((n, i) => { if (n === e.edge) ks.push(i * 6); });
      const [a, b] = [ks[0], ks.at(-1) + 3].map(i => placed(m, [...m.edges.subarray(i, i + 3)]));
      if (Math.hypot(...V.sub(a, b)) < 1e-6) continue; // a whole circle has no corner
      for (const corner of [a, b]) { const far = from(corner); if (far < 12 && (!best || far < best.far - 0.01)) best = { far, body, corner }; }
    }
    if (best) return { body: best.body, corner: best.corner };
  }
  const e = takes.includes("edge") && view.pickEdge(x, y, 8, true);
  if (e) { const body = state.bodies[e.body].key; return { body, edge: e.edge, point: onEdge({ body, edge: e.edge }) }; }
  const p = takes.includes("face") && view.pick(x, y);
  return p && p.face != null ? { body: state.bodies[p.body].key, face: p.face, point: view.hit(x, y, p.body) } : null;
}
function takeSpot(x, y) {
  const t = TOOLS[tool.kind], s = spotAt(x, y, t.takes), full = tool.values.onto === "pick" ? 2 : 1;
  if (!s) return;
  if (!t.many) tool.spots = tool.spots.length >= full ? [s] : [...tool.spots, s];
  else {
    const i = tool.spots.findIndex(o => o.body === s.body && String(o.corner) === String(s.corner));
    if (i >= 0) tool.spots.splice(i, 1); else tool.spots = [...tool.spots.filter(o => o.body === s.body), s];
  }
  showPicks(); renderPane();
}
function pickForTool(x, y) {
  if (TOOLS[tool.kind].pick === "spots") return takeSpot(x, y);
  if (TOOLS[tool.kind].pick === "refs") return takeRef(x, y);
  if (tool.kind === "measure") return pickToMeasure(x, y);
  if (TOOLS[tool.kind].regions && !TOOLS[tool.kind].pick) return pickRegion(x, y);
  if (TOOLS[tool.kind].picksLines) return pickLine(x, y);
  if (tool.kind === "sketch") { const c = sketcher.constructAt(x, y, ["plane"]); if (c && (c.sure || !view.pick(x, y))) return startSketch({ construct: c.id, offset: tool.values.offset }); }
  const want = TOOLS[tool.kind].pick, p = view.pick(x, y), b = p && state.bodies[p.body];
  if (want === "bodies") {
    if (!b) return;
    takeBody(b.key);
  } else if (want === "edges") {
    const e = view.pickEdge(x, y, 9, true), body = e && state.bodies[e.body].key;
    if (!e) return;
    const i = tool.edges.findIndex(o => o.body === body && o.edge === e.edge);
    tool.said = "";
    i >= 0 ? tool.edges.splice(i, 1) : (tool.edges.length && tool.edges[0].body !== body && (tool.edges = []), tool.edges.push({ body, edge: e.edge }));
  } else if (b && want === "face") {
    if (p.face == null) return; // the cut of a section is no face
    const face = { body: b.key, face: p.face, point: view.hit(x, y, p.body) };
    tool.own ? tool.own.face(tool, face) : (tool.face = face);
    if (tool.kind === "sketch") return startSketch({ face: tool.face, offset: tool.values.offset });
  }
  else if (b) {
    const f = TOOLS[tool.kind].fields.find(f => f.point), at = view.hit(x, y, p.body);
    if (f && at) tool.values[f.key] = at.map(v => String(state.units === "mm" ? +v.toFixed(3) : +(v / state.unitSize).toFixed(5)));
  }
  showPicks(); renderPane();
}
/** The body that edges are chosen on: that of those picked, or the only one shown. */
function edgesOf() {
  if (tool.edges.length) return tool.edges.at(-1).body;
  const seen = state.bodies.filter(shown);
  return seen.length === 1 ? seen[0].key : null;
}
/** Take many edges at once: `how` is "loop", "parallel" or "sharp"; those picked stay, the last one last. */
async function takeEdges(how, more = {}) {
  const t = tool, body = edgesOf(), last = t.edges.at(-1), again = how === "loop" && t.loop?.edge === last?.edge && t.loop?.body === body ? t.loop : null;
  const before = again ? again.before : t.edges, face = again && again.faces[(again.faces.indexOf(again.face) + 1) % again.faces.length];
  let got;
  try { got = await page.call("choose_edges", JSON.stringify({ how, body: indexOf(body), ...(last ? { edge: last.edge } : {}), ...(face != null ? { face } : {}), ...more })); } catch (e) { got = { error: e.message }; }
  if (tool !== t || (t.edges.length && t.edges.at(-1) !== last)) return;
  t.said = got.error || (!got.edges.length ? "The body has no such edges." : got.unsure ? `${got.unsure} ${got.unsure === 1 ? "corner" : "corners"} left out: whether outward or inward can't be told.` : "");
  if (!got.error) {
    const had = new Set(before.map(e => e.edge));
    t.edges = [...got.edges.filter(e => !had.has(e)).map(edge => ({ body, edge })), ...before];
    t.loop = how === "loop" ? { body, edge: last.edge, before, face: got.face, faces: got.faces } : null;
  }
  showPicks(); renderPane();
}
/** The buttons for it. */
function manyEdges() {
  const on = edgesOf(), some = tool.edges.length, corners = ["fillet", "chamfer"].includes(tool.kind), b = (text, title, act) => el("button", { type: "button", className: "second", textContent: text, title, onclick: act });
  const looped = tool.loop && tool.loop.edge === tool.edges.at(-1)?.edge && tool.loop.faces.length > 1;
  const all = [
    ...(some ? [b(looped ? "Its other loop" : "Its whole loop", "The edges round the face, with the last one picked", () => takeEdges("loop")), b("All parallel", "Every straight edge that runs as the last one picked", () => takeEdges("parallel"))] : []),
    ...(corners && on ? [b("Outward corners", "Every sharp edge that stands out", () => takeEdges("sharp", { side: "outward" })), b("Inward corners", "Every sharp edge that lies in a corner", () => takeEdges("sharp", { side: "inward" }))] : []),
    ...(some > 1 ? [b("None", "Start over", () => { tool.edges = []; tool.loop = null; tool.said = ""; showPicks(); renderPane(); })] : []),
  ];
  return [...(all.length ? [el("div", { className: "acts", id: "many-edges" }, ...all)] : []), ...(tool.said ? [el("p", { className: "dim", id: "many-said", role: "status", textContent: tool.said })] : [])];
}
/** Every body shown, or those shown hidden and the hidden ones shown. */
function showBodies(on) { const next = new Map(state.bodies.map(b => [b.key, on ?? !shown(b)])); isolate = null; for (const [k, v] of next) hidden.set(k, v); relook(); renderTree(); renderPane(); }
/** The buttons that choose many bodies at once. */
function manyBodies() {
  const seen = state.bodies.filter(b => shown(b)).map(b => b.key), b = (text, title, to) => el("button", { type: "button", className: "second", textContent: text, title, onclick: () => { tool.bodies = to; showPicks(); syncPicked(); renderTree(); renderPane(); } });
  if (seen.length < 3) return [];
  const rest = seen.filter(k => !tool.bodies.includes(k));
  const look = k => { const x = state.bodies[indexOf(k)]; return x && JSON.stringify([x.color, x.opacity]); }, last = tool.bodies.at(-1), alike = last ? rest.filter(k => look(k) === look(last)) : [];
  return [el("div", { className: "acts", id: "many-bodies" }, ...(rest.length ? [b("All shown", "Every body in the picture", [...tool.bodies, ...rest])] : []), ...(tool.bodies.length && rest.length ? [b("The others", "The shown bodies that are not picked, in place of those picked", rest)] : []), ...(alike.length ? [b("Same look", "The shown bodies with the colour of the last one picked", [...tool.bodies, ...alike])] : []), ...(tool.bodies.length > 1 ? [b("None", "Start over", [])] : []))];
}
/** What the open tool has picked, as things to keep under a name. */
const chosenNow = () => !tool ? [] : TOOLS[tool.kind].pick === "edges" ? tool.edges.map(e => ({ type: "edge", body: indexOf(e.body), edge: e.edge })) : wantsBodies() ? tool.bodies.map(k => ({ type: "body", body: indexOf(k) })) : [];
/** Give a tool what was kept: that which it takes, in place of what it has. */
function giveChosen(items, from) {
  const edges = TOOLS[tool.kind].pick === "edges", got = items.filter(i => i.type === (edges ? "edge" : "body"));
  // A tool takes edges of one body.
  const body = got.at(-1)?.body, own = edges ? got.filter(i => i.body === body) : got;
  if (edges) { tool.edges = own.map(i => ({ body: state.bodies[i.body].key, edge: i.edge })); tool.loop = null; tool.said = own.length < got.length ? "Only the edges of one body: a step takes no more." : ""; } else tool.bodies = own.map(i => state.bodies[i.body].key);
  tool.kept = from && { name: from, had: JSON.stringify(chosenNow()), rest: items.filter(i => !own.includes(i)) };
  showPicks(); syncPicked(); renderTree(); renderPane();
}
/** Keep the picks of the open tool under a name, new or that of the set they were taken from; the tool goes on as it was. */
async function keepChosen(into) {
  const { kind, values, edges, bodies } = tool, had = state, items = chosenNow();
  try { await page.change("Keeping the selection", "chosen_set", JSON.stringify(into ? { do: "update", set: into.name, items: [...into.rest, ...items] } : { do: "save", items })); } catch (e) { if (tool) { tool.said = e.message; renderPane(); } return; }
  for (let i = 0; i < 100 && state === had; i++) await new Promise(r => setTimeout(r, 20));
  if (tool || state === had || sketcher?.on) return;
  startTool(kind);
  if (tool?.kind !== kind) return;
  Object.assign(tool, { values, edges, bodies }); tool.said = into ? "Changed: it holds these now." : "Kept. Inspect, Kept selections has it.";
  showPicks(); syncPicked(); renderTree(); renderPane();
}
/** The row to keep what is picked, and to take what was kept before. */
function keptRow() {
  const type = TOOLS[tool.kind].pick === "edges" ? "edge" : "body", now = chosenNow(), sets = (page.part("chosen")?.sets || []).filter(s => s.items.some(i => i.type === type));
  const from = el("select", { id: "kept-from", ariaLabel: "Take a kept selection", onchange: () => { const s = sets[+from.value]; if (s) giveChosen(s.items, s.name); } }, el("option", { value: "", textContent: "Take a kept selection…" }), ...sets.map((s, i) => el("option", { value: i, textContent: s.name })));
  const keep = now.length > 1 && !tool.own ? [el("button", { type: "button", className: "second", textContent: "Keep these", title: "Keep them under a name in the design, to choose them again", onclick: () => keepChosen() })] : [];
  const into = tool.kept, put = into && !tool.own && now.length && JSON.stringify(now) !== into.had && sets.some(s => s.name === into.name) ? [el("button", { type: "button", className: "second", textContent: "Change " + into.name, title: "Keep these in it, in place of those it had", onclick: () => keepChosen(into) })] : [];
  return [...(keep.length || sets.length ? [el("div", { className: "acts", id: "kept-row" }, ...keep, ...put, ...(sets.length ? [from] : []))] : []), ...(type === "body" && tool.said ? [el("p", { className: "dim", id: "many-said", role: "status", textContent: tool.said })] : [])];
}
/** The curve of the sketch a tool uses that is under the pointer, of those that `fits`. */
function curveUnder(x, y, fits) {
  const s = sketcher.shape, uv = s && sketcher.plane(x, y);
  if (!uv) return null;
  const far = c => Math.min(...c.path.slice(1).map((b, k) => { const a = c.path[k], d = [b[0] - a[0], b[1] - a[1]], l = d[0] ** 2 + d[1] ** 2 || 1, t = Math.min(Math.max(((uv[0] - a[0]) * d[0] + (uv[1] - a[1]) * d[1]) / l, 0), 1); return Math.hypot(uv[0] - a[0] - t * d[0], uv[1] - a[1] - t * d[1]); }));
  const near = s.curves.filter(fits).map(c => [far(c), c]).sort((a, b) => a[0] - b[0])[0];
  return near && near[0] < 9 * sketcher.px() ? near[1] : null;
}
/** One of the lines a tool takes, or takes no more. Without any it takes all. */
function pickLine(x, y) {
  const c = curveUnder(x, y, c => !c.construction);
  if (!c) return;
  sketcher.lines.has(c.id) ? sketcher.lines.delete(c.id) : sketcher.lines.add(c.id);
  sketcher.redraw(); renderPane();
}
/** A click in the sketch a tool uses: one of its lines as the axis, or a region to take or leave. */
function pickRegion(x, y) {
  const s = sketcher.shape, uv = s && sketcher.plane(x, y);
  if (!uv) return;
  if (tool.kind === "revolve") {
    const c = curveUnder(x, y, c => c.kind === "line");
    if (c) { sketcher.line = c.id; tool.values.axis = "line"; sketcher.redraw(); return renderPane(); }
  }
  const inside = loop => { let r = false; for (let i = 0, j = loop.length - 1; i < loop.length; j = i++) { const [a, b] = [loop[i], loop[j]]; if (a[1] > uv[1] !== b[1] > uv[1] && uv[0] < ((b[0] - a[0]) * (uv[1] - a[1])) / (b[1] - a[1]) + a[0]) r = !r; } return r; };
  const i = s.profiles.findIndex(p => p.loops.reduce((r, l) => r !== inside(l), false));
  if (i < 0) return;
  sketcher.regions.has(i) ? sketcher.regions.delete(i) : sketcher.regions.set(i, uv.map(v => +v.toFixed(6)));
  sketcher.redraw(); renderPane();
}
/** The feature the open tool describes, or what is still missing as `bad`. */
/** The steps a mirror or pattern can repeat, by their ids: those before it that shape bodies. */
function stepsToCopy() {
  const end = tool.own ? tool.own.index : state.features.length;
  return state.features.slice(0, end).filter(f => f.status !== "off" && !/^(sketch|construction_|component|joint|as_built|rigid|import|move|remove|capture|body_transfer|sheet_)/.test(f.type)).map(f => String(f.id));
}
function toolFeature() {
  const { kind, values } = tool, t = TOOLS[kind], fields = {}, bad = m => ({ bad: m });
  for (const f of t.fields) {
    const v = values[f.key];
    if (f.when && !f.when(values)) continue;
    if (f.ref) { if (!given(v) && f.free) continue; if (!given(v)) return bad(`${f.label}: click it, or choose it from the list.`); fields[f.key] = v; }
    else if (f.sections) { if (v.length < 2) return bad(`A loft needs the ${t.lines ? "lines" : "outlines"} of at least two sketches, on planes apart.`); fields[f.key] = v; }
    else if (f.steps) { if (!v.length) return bad("Tick the steps to repeat."); fields[f.key] = v; }
    else if (f.ticks || f.cells) fields[f.key] = f.cells ? v.filter(c => c.on).map(c => c.at) : v;
    else if (f.three) { fields[f.key] = v.map(x => x.trim() || startsWith(f)[0]); }
    else if (f.point) { fields[f.key] = v.map(Number); if (!fields[f.key].every(Number.isFinite)) { if (tool.own) { fields[f.key] = v.map(x => String(x).trim()); continue; } return bad(`${f.label}: three numbers, please.`); } if (state.units !== "mm") fields[f.key] = fields[f.key].map(x => `${x} ${state.units}`); }
    else if (!f.options && !f.sketch && !v.trim() && f.key !== "depth" && !f.free) return bad(`${f.label} is empty.`);
    else fields[f.as || f.key] = f.auto && tool.chooses ? "auto" : typeof v === "string" ? v.trim() : v;
  }
  if (t.pick === "edges" && !tool.edges.length) return bad(t.ask);
  if (t.pick === "face" && !tool.face) return bad(t.ask);
  if (t.pick === "bodies" && tool.bodies.length < (kind === "combine" || kind === "tab_slot" ? 2 : t.least ?? 1)) return bad(t.ask);
  if (kind === "boundary_fill" && !fields.cells.length) return bad(tool.cellsFor === cellsKey() ? tool.noCells || "Tick the cells to fill." : "Looking for the cells…");
  if (t.pick === "spots" && !tool.spots.length) return bad(t.ask || t.asks[0]);
  if (t.asks && tool.spots.length < 2 && fields.onto === "pick") return bad(t.asks[1]);
  if (t.regions && (!t.pick || t.both) && !fields.sketch) return bad("This design has no sketch yet. Draw one first.");
  if (t.fields.some(f => f.sketch && (!f.when || f.when(values)) && !fields[f.key])) return bad(kind === "surface_sweep" ? "Draw the path in a sketch of its own, then the section in another." : "This design has no sketch yet. Draw one first.");
  if (kind === "sweep" && !fields.path_sketch) return bad("Draw the path in a sketch of its own, then the section in another.");
  if ((kind === "pipe" || kind === "rib") && !fields.path_sketch) return bad("This design has no sketch yet. Draw the path first.");
  if (t.regions && (!t.pick || t.both) && sketcher?.regions.size) fields.points = [...sketcher.regions.values()];
  if (t.picksLines && !fields.path_sketch) return bad("This design has no sketch yet. Draw the lines first.");
  if (t.picksLines && sketcher?.lines.size) fields.only = [...sketcher.lines];
  if (kind === "hole" && fields.where === "points" && values.sites?.length && fields.which !== "all") fields.sites = values.sites;
  if (kind === "revolve" && fields.axis === "line") { if (!sketcher?.line) return bad("Click the line to turn about."); fields.line = sketcher.line; }
  return { feature: { kind, title: kind !== "pattern" ? t.name || t.title : { circular: "CircularPattern", path: "PathPattern" }[fields.shape] || "RectangularPattern", fields, edges: tool.edges.map(e => ({ ...e, point: e.point ?? onEdge(e) })), bodies: tool.bodies, spots: tool.spots, face: tool.face } };
}
function applyTool() {
  const { feature, bad } = toolFeature();
  if (bad) { tool.error = bad; return renderPane(); }
  if (tool.own?.same(feature)) return endTool();
  fresh = false;
  endTrial(true);
  tool.waiting = true;
  if (tool.own) return tool.own.apply(feature).catch(e => { if (tool) { tool.waiting = false; tool.error = e.message; renderPane(); } });
  ask({ type: "add", feature }, "Building " + TOOLS[tool.kind].title.toLowerCase());
}

// While a tool is open, or a parameter's slider moves, the view shows what would come of it: the
// engine builds the design with the change, sends the bodies that differ, and takes it out again.
let trialTimer, trialId = 0, trialOut = 0, trialNext = null, trialFitted = false;
function trial(message, says = () => {}) {
  trialNext = [message, says];
  if (trialOut) return;
  [message, says] = trialNext;
  trialNext = null;
  trialOut = ++trialId;
  answers.set("trial", says);
  worker.postMessage({ type: "try", id: trialId, ...message });
}
/** Show the design as it is again; with `keep` the trial stays until the real change comes. */
function endTrial(keep) {
  if (!keep) showConstructed();
  clearTimeout(trialTimer);
  trialNext = null;
  trialId++;
  if (!keep && view?.base) view.setTrial(null);
}
function tried(data) {
  const live = data.id === trialId, says = answers.get("trial");
  trialOut = 0;
  if (live) showConstructed(data.error ? undefined : data.constructions);
  if (live && data.error) { view.base && view.setTrial(null); says(data.error); }
  if (live && !data.error) {
    says(data.note || "", true);
    // What the engine chose shows in the form, where another choice can be made.
    if (data.chosen && tool?.chooses) { tool.held = tool.values.operation = data.chosen; const x = $("#f-operation"); if (x) x.value = data.chosen; }
    const made = new Map(), m = new Map();
    for (const [key, mesh] of data.meshes) made.set(key, mesh.of ? another(made.get(mesh.of) || meshes.get(mesh.of), mesh.turn) : mesh);
    data.bodies.forEach((b, i) => { const x = made.get(b.key) || meshes.get(b.key); if (x && !b.undrawn) m.set(i, x); });
    view.setTrial(m, data.bodies.map(b => ({ color: b.color, opacity: b.opacity, shown: shown(b), picked: false })));
    if (!state.bodies.length && !trialFitted) { trialFitted = true; view.fit(null, 300); }
  }
  if (trialNext) trial(...trialNext);
}
// Boundary Fill: the engine finds the cells of the bodies and planes picked. A cell that is still
// there keeps its tick; a new one is ticked until a tick is changed by hand, and after that while
// none is.
const cellsKey = () => JSON.stringify([tool.bodies, tool.values.planes]);
function askCells() {
  if (!tool.bodies.length || tool.asking === cellsKey()) { if (!tool.bodies.length) { tool.values.cells = []; tool.cellsFor = tool.asking = ""; } return; }
  tool.asking = cellsKey();
  worker.postMessage({ type: "cells", key: tool.asking, feature: { fields: { planes: tool.values.planes }, bodies: tool.bodies } });
}
function foundCells({ key, value }) {
  if (tool?.kind !== "boundary_fill" || key !== cellsKey()) return;
  const was = tool.values.cells, fresh = !tool.ticked || !was.some(c => c.on);
  tool.values.cells = (value.cells || []).map(c => ({ ...c, on: was.find(o => o.label === c.label)?.on ?? fresh }));
  tool.cellsFor = key; tool.noCells = value.error || "";
  renderPane();
}
function tryTool() {
  clearTimeout(trialTimer);
  if (!view || !tool || tool.kind === "sketch" || tool.waiting) return;
  trialTimer = setTimeout(() => {
    if (!tool || tool.waiting) return;
    const { feature, bad } = toolFeature();
    if (bad) { endTrial(); return says(tool.error || (tool.noCells && !tool.values.cells.length ? tool.noCells : "")); }
    tool.error = "";
    if (tool.only != null && tool.values.cells?.[tool.only]) Object.assign(feature.fields, { cells: [tool.values.cells[tool.only].at], operation: "new_body", tools: "remove" });
    // The last choice of the engine is shown at once, and made again when the fields stand still.
    const open = feature.fields.operation === "auto";
    if (open && tool.held) {
      trial({ feature: { ...feature, fields: { ...feature.fields, operation: tool.held } } }, says);
      trialTimer = setTimeout(() => trial({ feature }, says), 300);
    } else if (TOOLS[tool.kind].slow?.(tool.values)) { endTrial(); says(""); } else trial(tool.own ? tool.own.try(feature) : { feature }, says);
    TOOLS[tool.kind].tells?.(feature.fields);
  }, 90);
}
/** Why the tool cannot make what it is set to, or what is to be known of it, under its fields, without disturbing them. */
function says(text, made) { const p = $("#says"), t = tool && TOOLS[tool.kind]; if (p) { p.textContent = t?.tells ? text.replace(/`(\w+)`/g, (all, key) => { const f = t.fields.find(f => f.key === key); return f ? `"${f.label}"` : all; }) : text; p.hidden = !text; p.className = made ? "warn" : "bad"; } }
/** A point on a picked edge: a corner of its polyline near the middle, or the middle of its only piece. */
function onEdge({ body, edge }) {
  const m = meshes.get(body), at = [];
  m.edgeOf.forEach((e, k) => { if (e === edge) at.push(k); });
  const k = at[at.length >> 1] * 6, a = placed(m, [...m.edges.subarray(k, k + 3)]), b = placed(m, [...m.edges.subarray(k + 3, k + 6)]);
  return at.length > 1 ? a : V.mul(V.add(a, b), 0.5);
}
function paneSketch() {
  const k = sketcher, s = k.state, t = SKETCH_TOOLS[k.tool], drawn = s.curves.length > 0;
  const out = [el("h3", { textContent: s.new ? "New sketch" : state.features.find(f => String(f.id) === k.editing)?.name || "Sketch" }), el("p", { className: "dim" }, ...(t.menu ? [el("b", { textContent: t.title }), ". "] : []), k.relinks ? "Click the edge or face these lines are to follow instead. They keep what is constrained to them." : typeof t.hint === "function" ? t.hint(k.sizes) : t.hint)];
  if (k.tool === "drawing") out.push(...drawingFile());
  if (k.tool === "airfoil") out.push(...wingFile());
  for (const [key, label, choices, when] of t.ask || []) {
    if (when && !when(k.sizes)) continue;
    const as = typeof choices === "function" ? choices(k.sizes) : choices, says = typeof label === "function" ? label(k.sizes) : label;
    const id = "k-" + key, v = k.sizes[key], yes = typeof v === "boolean", set = () => { k.sizes[key] = yes ? x.checked : x.value.trim(); if (key === "family") keepSize(k.sizes); if (["way", "given", "as", "fit", "section", "family"].includes(key)) { k.placed = []; k.redraw(); k.changed(); } k.preview(); };
    const x = Array.isArray(as) ? el("select", { id, onchange: set }, ...as.map(([value, text]) => el("option", { value, textContent: text, selected: value === v }))) : as === "lines" || as === "long" ? el("textarea", { id, rows: as === "long" ? 6 : 2, maxLength: as === "long" ? 5e5 : 1000, value: v, oninput: set }) : el("input", { type: yes ? "checkbox" : "text", id, spellcheck: false, ...(yes ? { checked: v } : { value: v }), oninput: set });
    if (!as && !yes) x.dataset.sum = "";
    x.addEventListener("keydown", e => { if (e.key === "Enter" && (!["lines", "long"].includes(as) || e.ctrlKey || e.metaKey)) { e.preventDefault(); $("#ink").focus({ preventScroll: true }); k.enter(); } if (e.key === "Escape") $("#ink").focus({ preventScroll: true }); });
    out.push(yes ? el("label", { className: "tick", htmlFor: id }, x, says) : el("div", { className: "field" }, el("label", { htmlFor: id, textContent: says }), x));
  }
  if (t.types) out.push(el("button", { className: "second", textContent: k.rewrites ? "Change it" : "Draw it", onclick: () => k.enter() }));
  else if (k.rewrites) out.push(el("p", { textContent: "Click its new place, or leave it where it is:" }), el("button", { className: "second", textContent: "Change it there", onclick: () => k.enter() }));
  if (t.picks) {
    const n = k.points.size + k.curves.size, go = (text, off) => el("button", { className: "second", textContent: text, disabled: off, onclick: () => { k.enter(); $("#ink").focus({ preventScroll: true }); } });
    if (!k.ready) out.push(go(n ? `Go on with ${n} ${n === 1 ? "curve" : "curves"}` : "Click the curves", !n));
    else out.push(el("p", { textContent: t.now }), ...(k.tool === "move" ? [go("Move by these")] : k.tool === "rows" ? [go("Make the rows")] : []));
  }
  const why = el("p", { className: "bad", hidden: true });
  k.told = text => { why.textContent = text; why.hidden = !text || !!k.error; };
  k.told(k.seen?.why || "");
  out.push(why);
  if (drawn) out.push(el("p", { className: s.free ? "" : "good", textContent: s.free ? `${s.free} ${s.free === 1 ? "measure is" : "measures are"} still free. What is blue can move.` : "Fully defined." }));
  if (drawn) out.push(el("p", { className: "dim", textContent: s.profiles.length ? `${s.profiles.length} closed ${s.profiles.length === 1 ? "region" : "regions"}.` : "No closed region yet: an extrude needs one." }));
  if (k.tool === "select" && s.open?.length) out.push(el("p", { className: "dim", textContent: `${s.open.length} open ${s.open.length === 1 ? "end is" : "ends are"} ringed: no region closes there.` }));
  if (k.tool === "select" && s.untied?.length) out.push(el("p", { className: "dim", textContent: `${s.untied.length} ${s.untied.length === 1 ? "end touches" : "ends touch"} another curve without being joined to it.` }), el("button", { className: "second", textContent: "Join them", onclick: () => k.do({ do: "tie" }) }));
  const picked = k.points.size + k.curves.size, says = { equal: "the same size", fix: "stay where it is", midpoint: "meet in the middle", curvature: "go over into each other without a change of bend", symmetric: "mirror about a line" };
  if (drawn) out.push(el("h4", { textContent: picked ? `${picked} selected: make ${picked === 1 ? "it" : "them"}` : "Constraints" }), el("div", { className: "signs" }, ...CONSTRAINTS.map(c => { const b = el("button", { className: "quiet", title: says[c] ? `${c[0].toUpperCase() + c.slice(1)}: ${says[c]}` : c[0].toUpperCase() + c.slice(1), disabled: !picked, onclick: () => k.constrain(c) }, ico(c)); b.setAttribute("aria-label", c); return b; })));
  if (drawn) {
    const all = sizes => k.do({ do: "constrain_all", sizes, ...(from != null ? { from } : {}) }, ok => { if (ok) { k.clear(); k.redraw(); k.changed(); } }), [from] = k.points.size === 1 && !k.curves.size ? k.points : [];
    const extra = [];
    if (picked === 1 && k.curves.size || picked === 2) extra.push(["What fits best", "The constraint they come nearest to", () => k.constrain("nearest")]);
    if (k.curves.size > 2 && !k.points.size && [...k.curves].every(i => s.curves[i].kind === "line")) extra.push(["Regular polygon", "Equal sides, with the corners on a circle", () => k.constrain("polygon")]);
    if (s.free && (!picked || from != null)) extra.push(["Constrain all", from != null ? "Hold what lies straight, touches or runs on, then add sizes and places measured from this point" : "Hold what lies straight, touches or runs on, then add sizes and places from the origin", () => all(true)], ["Without sizes", "Hold only what lies straight, touches or runs on", () => all(false)]);
    if (extra.length) out.push(el("div", { className: "keyrow" }, ...extra.map(([textContent, title, onclick]) => el("button", { className: "second", textContent, title, onclick }))));
  }
  if (k.error) out.push(el("p", { className: "bad", role: "alert", textContent: k.error }));
  if (s.note) out.push(el("p", { className: "dim", role: "status", textContent: s.note }));
  const one = k.marks.size === 1 && s.constraints.find(c => k.marks.has(c.id));
  if (one) out.push(facts([[one.value != null ? "Size" : "Constraint", one.written ?? one.value ?? one.label]]));
  if (one?.driven) {
    const x = el("input", { type: "text", id: "k-called", value: "", placeholder: "span", spellcheck: false, onchange: () => { if (x.value.trim()) k.do({ do: "name", id: one.id, name: x.value.trim() }, () => { k.redraw(); k.changed(); }); }, onkeydown: e => { if (e.key === "Enter") x.blur(); } });
    out.push(one.name ? facts([["In formulas", one.name]]) : el("div", { className: "field" }, el("label", { htmlFor: "k-called", textContent: "Name for use in formulas" }), x));
  }
  if (one?.noted) out.push(...paneTolerance(one));
  const lines = [...k.curves].length && [...k.curves].every(i => s.curves[i].kind === "line"), does = [];
  if (one?.value != null) does.push([one.driven ? "Let it give the size" : "Only measure", () => k.do({ do: "driven", id: one.id })]);
  if (one?.round) does.push([one.round === "diameter" ? "Show the radius" : "Show the diameter", () => k.do({ do: "diameter", id: one.id })]);
  if (lines) does.push([[...k.curves].every(i => s.curves[i].centreline) ? "No centreline" : "Centreline", () => k.do({ do: "centreline", curves: [...k.curves] })]);
  if (lines) does.push([[...k.curves].every(i => s.curves[i].endless) ? "With ends" : "Endless", () => k.do({ do: "endless", curves: [...k.curves] })]);
  if (lines && k.curves.size > 1) does.push(["Merge into one", () => k.do({ do: "merge", curves: [...k.curves] }, ok => { if (ok) { k.clear(); k.redraw(); k.changed(); } })]);
  const words = [...k.curves].find(i => s.texts?.[s.curves[i].linked]);
  if (words != null) does.push(["Change the text", () => k.rewrite(words)]);
  if (k.curves.size === 1 && !k.points.size && s.formulas?.[[...k.curves][0]]) does.push(["Change the formulas", () => k.reformulate([...k.curves][0])]);
  const [end] = k.points, [held] = k.curves;
  if (k.points.size === 1 && k.curves.size === 1 && s.curves[held].points.includes(end)) does.push(["Take it off this point", () => k.do({ do: "detach", c: held, p: end }, ok => { if (ok) { k.clear(); k.redraw(); k.changed(); } })]);
  const follows = new Set([...k.curves].map(i => s.curves[i].linked).filter(Boolean));
  if (follows.size && words == null) does.push(["Delete the whole outline", () => k.do({ do: "delete", points: [], constraints: [], curves: s.curves.flatMap((x, i) => (follows.has(x.linked) ? [i] : [])) }, ok => { if (ok) { k.clear(); k.redraw(); k.changed(); } })]);
  if ([...k.curves].some(i => s.curves[i].linked)) does.push([words != null ? "Make it plain lines" : "Break the link", () => k.do({ do: "unlink", curves: [...k.curves] })]);
  if (follows.size && words == null) {
    const frozen = [...follows].every(id => s.links?.[id]?.frozen), link = more => k.do({ do: "link", curves: [...k.curves], ...more }, ok => { if (ok) { if (more.hidden) k.clear(); k.redraw(); k.changed(); } });
    does.push([frozen ? "Follow the body again" : "Freeze the link", () => link({ frozen: !frozen })], ["Hide these lines", () => link({ hidden: true })]);
    if (follows.size === 1) does.push(["Follow another edge…", () => k.relink([...follows][0])]);
    if (frozen) out.push(el("p", { className: "dim", textContent: "Frozen: these lines stay as they are when the body changes." }));
  }
  const bent = k.curves.size === 1 && s.curves[[...k.curves][0]].spline, spline = (text, what) => does.push([text, () => k.do({ do: what, curves: [...k.curves] })]);
  if (bent === "through" || bent === "handles") spline(bent === "through" ? "Tangent handles" : "Without handles", "handles");
  if (bent === "control") spline("Control polygon", "hull");
  if (bent) spline("Other direction", "reverse");
  if (k.curves.size === 1 && s.offsets?.includes([...k.curves][0])) does.push(["Make the offset plain curves", () => k.do({ do: "offset_off", c: [...k.curves][0] })]);
  if (does.length) out.push(el("div", { className: "keyrow" }, ...does.map(([text, act]) => el("button", { className: "second", textContent: text, onclick: act }))));
  if (k.tool === "select") out.push(...paneGroups(), ...paneFollows(), paneSeen());
  const others = k.tool === "select" && !picked && !k.marks.size ? state.features.filter(f => f.type === "sketch" && f.status === "ok" && String(f.id) !== k.editing) : [];
  if (others.length) out.push(el("div", { className: "field" }, el("label", { htmlFor: "k-from", textContent: "Replace all of it with a copy of" }), el("select", { id: "k-from", onchange: e => e.target.value && k.do({ do: "replace", sketch: e.target.value }, ok => { if (ok) { k.clear(); k.redraw(); k.changed(); } }) }, el("option", { value: "", textContent: "Another sketch…" }), ...others.map(f => el("option", { value: String(f.id), textContent: f.name })))));
  out.push(el("div", { className: "end" }, el("button", { className: "second", textContent: "Cancel", onclick: () => endSketch(false) }), el("button", { className: "primary", textContent: "Finish", disabled: !drawn && !((s.points?.length || 0) > 1), onclick: () => endSketch(true) })));
  return out;
}
/** What is written with a dimension beside its value. */
function paneTolerance({ id, noted }) {
  const k = sketcher, now = { upper: "", lower: "", fit: "", ...noted, id }, unit = k.unit;
  const write = () => k.do({ do: "annotate", ...now }, () => { k.redraw(); k.changed(); });
  const pick = (key, label, choices, then) => el("div", { className: "field" }, el("label", { htmlFor: "t-" + key, textContent: label }), el("select", { id: "t-" + key, onchange: e => { now[key] = e.target.value; then(); } }, ...choices.map(([value, textContent]) => el("option", { value, textContent, selected: now[key] === value }))));
  const type = (key, label, placeholder, then = write) => el("div", { className: "field" }, el("label", { htmlFor: "t-" + key, textContent: label }), el("input", { type: "text", id: "t-" + key, value: now[key], placeholder, spellcheck: false, onchange: e => { now[key] = e.target.value; then(); }, onkeydown: e => { if (e.key === "Enter") e.target.blur(); } }));
  const rest = el("div"), ready = () => (now.tolerance === "fit" ? now.fit.trim() : now.upper.trim() && now.lower.trim()) && write();
  const fields = () => rest.replaceChildren(...(now.tolerance === "plus_minus" ? [type("upper", "Above", "+0.1 " + unit, ready), type("lower", "Below", "-0.1 " + unit, ready)] : now.tolerance === "limits" ? [type("upper", "Largest", "", ready), type("lower", "Smallest", "", ready)] : now.tolerance === "fit" ? [type("fit", "Fit", "H7", ready)] : []));
  fields();
  const plain = now.role === "normal";
  return [...(plain ? [pick("tolerance", "Tolerance", [["none", "None"], ["plus_minus", "Above and below"], ["limits", "Largest and smallest"], ["fit", "A fit, such as H7"]], () => { if (now.tolerance !== noted.tolerance) now.upper = now.lower = now.fit = ""; fields(); if (now.tolerance === "none") write(); else rest.querySelector("input").focus(); }), rest] : []),
    pick("role", "It is", [["normal", "A size to keep to"], ["auxiliary", "Only told, in brackets"], ["exact", "Theoretically exact, in a box"]], () => { if (now.role !== "normal") now.tolerance = "none"; write(); }),
    type("count", "Stands for so many", "1"),
    ...(noted.moved ? [el("div", { className: "keyrow" }, el("button", { className: "second", textContent: "Text back to its place", onclick: () => k.do({ do: "annotate", id, reset: true }, () => { k.redraw(); k.changed(); }) }))] : [])];
}
/** What the lines of the sketch follow, asked of the engine while the section is open. */
let followsOpen = false, follows = { of: null, list: [] };
const SOURCES = { edge: "An edge of", view_edge: "An edge of", face: "A face of", body: "All of", vertex: "A corner of", sketch_curve: "A curve of", sketch_point: "A point of", construction_axis: "Axis", construction_plane: "Plane", construction_point: "Point", origin: "The origin", axis: "Axis", sketch_axis: "Axis", plane: "Plane" };
function paneFollows() {
  const k = sketcher, s = k.state;
  if (!s.follows) return [];
  if (followsOpen && follows.of !== s) k.call({ call: "follows" }, list => { if (k.state !== s) return; follows = { of: s, list: list || [] }; renderPane(); });
  const pick = f => { k.clear(); for (const i of f.curves) k.curves.add(i); if (!f.curves.length) for (const i of f.points) k.points.add(i); k.redraw(); k.changed(); };
  const chosen = f => f.curves.length ? f.curves.every(i => k.curves.has(i)) : f.points.some(i => k.points.has(i));
  const says = f => [f.kind === "intersect" && "cut by the sketch", f.frozen && "frozen", f.hidden && "hidden", f.gone && "not there any more"].filter(Boolean).join(", ");
  const frozen = follows.list.filter(f => f.frozen && !f.gone).map(f => f.id);
  return [el("details", { id: "k-follows", open: followsOpen, ontoggle: e => { if (followsOpen === e.target.open) return; followsOpen = e.target.open; if (followsOpen) renderPane(); } }, el("summary", { textContent: "What it follows" }),
    ...(followsOpen ? follows.list.map(f => el("div", { className: "keyrow" }, el("button", { className: "second", ariaPressed: String(chosen(f)), title: "Select its lines", onclick: () => pick(f), textContent: `${SOURCES[f.of] || "Something of"} ${f.name}`.trim() + (says(f) ? ` (${says(f)})` : "") }))) : []),
    ...(followsOpen && frozen.length && !s.new ? [el("button", { className: "second", textContent: "Read the frozen ones again", title: "Put them where the bodies are now, once; they stay frozen", onclick: () => k.do({ do: "link", links: frozen, again: true }, () => { k.redraw(); k.changed(); }) })] : []))];
}
/** What of the sketch is drawn while it is open. */
let seenOpen = false;
function paneSeen() {
  const k = sketcher, s = k.state, v = s.view || {}, off = Object.entries(s.links || {}).filter(([, l]) => l.hidden).map(([id]) => id);
  const set = ask => k.do(ask, () => { k.redraw(); k.changed(); });
  const tick = (name, text, title, inverse) => { const id = "seen-" + name, x = el("input", { type: "checkbox", id, checked: inverse ? !!v[name] : !v[name], onchange: () => set({ do: "view", name, on: inverse ? x.checked : !x.checked }) }); return el("label", { className: "tick", htmlFor: id, title }, x, text); };
  return el("details", { open: seenOpen, ontoggle: e => { seenOpen = e.target.open; } }, el("summary", { textContent: "What is shown" }),
    tick("hide_profile", "Closed regions"), tick("hide_points", "Points"), tick("hide_dimensions", "Sizes"), tick("hide_constraints", "Signs of constraints"), tick("hide_projected", "Lines that follow bodies"), tick("hide_construction", "Construction lines"), tick("hide_control_polygons", "Control polygons"),
    tick("no_snap", "Snap to the grid", "A click goes to the nearest round place"), tick("slice", "Cut away the model in front", "Leave out of the picture what lies before the sketch", true),
    ...(off.length ? [el("button", { className: "second", textContent: off.length === 1 ? "Show the hidden outline" : `Show ${off.length} hidden outlines`, onclick: () => set({ do: "link", links: off, hidden: false }) })] : []));
}
/** Groups of curves that keep their shape: making one of what is selected, and the sketch's own. */
function paneGroups() {
  const k = sketcher, s = k.state, all = s.groups || [], picked = [...k.curves], inside = b => picked.filter(i => b.curves.includes(i));
  const button = (textContent, onclick, title = "", more = {}) => el("button", { className: "second", textContent, title, onclick, ...more });
  const does = (ask, then) => k.do(ask, ok => { if (ok) then?.(); k.redraw(); k.changed(); });
  const take = list => { k.clear(); for (const i of list) k.curves.add(i); k.redraw(); k.changed(); };
  const b = all.find(b => b.open) || all.find(b => picked.length && picked.every(i => b.curves.includes(i) || i === b.axis)) || all.find(b => inside(b).length), rest = picked.filter(i => !all.some(b => b.curves.includes(i) || b.axis === i));
  if (!all.length && !picked.length) return [];
  const out = [];
  if (!all.some(b => b.open) && picked.length && rest.length === picked.length) out.push(el("div", { className: "keyrow" }, button("Make a group", () => does({ do: "group", curves: picked, points: [...k.points] }, () => take(sketcher.state.groups.at(-1).curves)), k.points.size === 1 ? "These curves keep their shape and move as one, about the selected point" : "These curves keep their shape and move as one")));
  if (!all.length) return out;
  out.push(el("h4", { textContent: "Groups" }), el("div", { className: "keyrow", id: "k-groups" }, ...all.map(x => button(x.name + (x.open ? " (open)" : ""), () => take(x.curves), "Select its curves", { ariaPressed: String(x === b) }))));
  if (!b) return out;
  const own = { do: "group_set", group: b.id }, tick = (id, text, checked, act) => el("label", { className: "tick", htmlFor: id }, el("input", { type: "checkbox", id, checked, onchange: e => act(e.target.checked) }), text);
  if (b.open) return [...out, el("p", { className: "dim", textContent: `${b.name} is open: its curves can be changed one by one, and what you draw joins it. Finish closes it.` }), button("Close the group", () => does({ do: "group_close" }))];
  const name = el("input", { type: "text", id: "k-group-name", value: b.name, spellcheck: false, maxLength: 200, onchange: () => does({ ...own, name: name.value.trim() }) });
  out.push(el("div", { className: "field" }, el("label", { htmlFor: name.id, textContent: "Name" }), name),
    tick("k-group-free", "Its size may change, its proportions stay", b.free, free => does({ ...own, free })),
    ...(b.held.length ? [tick("k-group-show", `Show the ${b.held.length === 1 ? "constraint" : `${b.held.length} constraints`} inside`, b.show, show => does({ ...own, show }))] : []),
    el("p", { className: "dim", textContent: "Its helper line starts at its origin: place the group with constraints on that line and its ends." }));
  const some = inside(b), acts = [button("Edit its curves", () => does({ do: "group_open", group: b.id }), "Open the group to change its shape; the rest stays where it is"), button("Ungroup", () => does({ do: "ungroup", group: b.id }), "Plain curves again, where they are now")];
  if (rest.length) acts.push(button(`Take ${rest.length === 1 ? "the other curve" : `${rest.length} curves`} in`, () => does({ ...own, add: rest })));
  if (some.length && some.length < b.curves.length) acts.push(button(`Take ${some.length === 1 ? "this curve" : `these ${some.length} curves`} out`, () => does({ ...own, remove: some })));
  return [...out, el("div", { className: "keyrow" }, ...acts)];
}
/** The file to insert into the sketch: choosing it, and what it is. */
function drawingFile() {
  const k = sketcher, f = k.file, mm = x => num(x / k.unitSize, 2);
  const read = async (name, bytes, dpi) => {
    try {
      const got = await page.bytes("drawing_open", [bytes], name, dpi);
      const of = k.file = { ...got, name, bytes, dpi, svg: /\.svgz?$/i.test(name), nth: (k.file?.nth || 0) + 1 };
      Object.assign(k.sizes, { simple: String(of.simplify || 0), ...(k.sizes.held === "sheet" && !of.sheet && { held: "middle" }) });
      k.error = "";
    } catch (e) { k.file = null; k.error = e.message; }
    k.want = "";
    if (part || !k.on) return;
    renderPane();
    k.preview();
  };
  const x = el("input", { type: "file", accept: ".dxf,.svg,.svgz,image/svg+xml", id: "k-file", hidden: true, onchange: async () => { const f = x.files[0]; if (f) read(f.name, new Uint8Array(await f.arrayBuffer()), 96); } });
  const out = [x, el("button", { className: "second", id: "k-choose", textContent: f ? "Another file…" : "Choose a file…", onclick: () => x.click() })];
  if (!f) return out;
  out.push(el("p", {}, el("b", { textContent: f.name }), `: ${num(f.edges, 0)} ${f.edges === 1 ? "curve" : "curves"}, ${mm(f.max[0] - f.min[0])} × ${mm(f.max[1] - f.min[1])} ${state.units}.`));
  if (f.svg) {
    const dpi = el("input", { type: "text", id: "k-dpi", value: f.dpi, onchange: () => { const n = Number(dpi.value); if (n > 0) read(f.name, f.bytes, n); } });
    out.push(el("div", { className: "field" }, el("label", { htmlFor: "k-dpi", textContent: "Pixels in an inch" }), dpi));
  }
  if (f.simplify) out.push(el("p", { className: "dim", textContent: "It has more curves than a sketch takes, so it comes in simplified." }));
  else if (f.simplify === null) out.push(el("p", { className: "bad", textContent: "It has more curves than a sketch takes, even simplified." }));
  if (f.edges > 2000) out.push(el("p", { className: "dim", textContent: "So many curves are only shown after the click." }));
  return [...out, ...f.notes.map(textContent => el("p", { className: "dim", textContent }))];
}
/** The file of a wing section: choosing it, what it is, and its shape. */
function wingFile() {
  const k = sketcher, w = k.wing;
  const read = async (name, text) => {
    try {
      if (text.length > 4e6) throw new Error("This file is too large for a wing section.");
      const got = await page.call("airfoil_read", JSON.stringify({ text }));
      if (got.error) throw new Error(got.error);
      k.wing = { ...got, file: name, text };
      k.error = "";
    } catch (e) { k.wing = null; k.error = e.message; }
    k.want = "";
    if (part || !k.on) return;
    renderPane();
    k.preview();
  };
  const x = el("input", { type: "file", accept: ".dat,.txt,.csv,text/plain", id: "k-wing", hidden: true, onchange: async () => { const f = x.files[0]; if (f) read(f.name, await f.text()); } });
  const out = [x, el("button", { className: "second", id: "k-choose-wing", textContent: w ? "Another file…" : "Choose a file…", onclick: () => x.click() })];
  if (!w) return [...out, el("p", { className: "dim", textContent: "A list of points from nose to tail, as in the files of the UIUC collection, in the order of Selig or of Lednicer." })];
  const ys = w.points.map(p => p[1]), top = Math.max(...ys), low = Math.min(...ys), svg = document.createElementNS("http://www.w3.org/2000/svg", "svg"), line = document.createElementNS(svg.namespaceURI, "polyline");
  svg.setAttribute("viewBox", `-0.03 ${-top - 0.03} 1.06 ${top - low + 0.06}`);
  svg.setAttribute("role", "img");
  svg.setAttribute("aria-label", "The section");
  line.setAttribute("points", w.points.map(([a, b]) => `${a},${-b}`).join(" "));
  line.setAttribute("style", "fill:none;stroke:currentColor;stroke-width:1.5;vector-effect:non-scaling-stroke");
  svg.append(line);
  return [...out, el("p", {}, el("b", { textContent: w.name || w.file }), `: ${w.points.length} points, in the order of ${w.format === "selig" ? "Selig" : "Lednicer"}.`), svg];
}
/** The sketches a tool can use: those before the step that it is open for. */
const sketchesHere = () => state.features.filter((x, i) => x.type === "sketch" && !(i >= tool.own?.index));
function paneTool() {
  if (tool.kind === "measure") return paneMeasure();
  const t = TOOLS[tool.kind], out = [el("h3", { textContent: tool.own?.name || t.title }), ...(tool.own?.says(tool) || [])];
  if (tool.kind === "sketch") {
    out.push(el("p", { className: "dim", textContent: "Pick a plane, or click a flat face of a body." }), el("div", { className: "keyrow" }, ...["XY", "XZ", "YZ"].map(p => el("button", { textContent: p, onclick: () => startSketch({ plane: p, offset: tool.values.offset }) })), ...constructed("plane").map(c => el("button", { textContent: c.name, onclick: () => startSketch({ construct: c.id, offset: tool.values.offset }) }))));
    const x = el("input", { type: "text", id: "f-offset", value: tool.values.offset, spellcheck: false, oninput: () => { tool.values.offset = x.value; } }); x.dataset.sum = "";
    out.push(el("div", { className: "field" }, el("label", { htmlFor: "f-offset", textContent: "Distance from it" }), x));
    if (tool.error) out.push(el("p", { className: "bad", role: "alert", textContent: tool.error }));
    out.push(el("div", { className: "end" }, el("button", { className: "second", textContent: "Cancel", onclick: endTool })));
    return out;
  }
  if (t.regions && (!t.pick || t.both)) { const n = sketcher?.regions.size; out.push(el("p", { className: "dim", textContent: n ? `${n} ${n === 1 ? "region" : "regions"} picked. Click one again to leave it out.` : t.lines ? "Follows every line drawn. Click regions to follow only their outline." : "Takes everything drawn, with holes left open. Click regions to take only those." })); }
  if (t.picksLines) { const n = sketcher?.lines.size; out.push(el("p", { className: "dim", textContent: n ? `${n} ${n === 1 ? "line" : "lines"} picked. Click one again to leave it out.` : "One member on every straight line. Click lines to take only those." })); }
  if (t.pick === "spots") {
    const n = tool.spots.length, what = s => `${s.corner ? "A corner" : s.edge != null ? "An edge" : "A face"} of ${state.bodies[indexOf(s.body)]?.name || "a body"}`;
    out.push(el("p", { className: "dim", textContent: t.many ? (n ? `${n} ${n === 1 ? "corner" : "corners"} picked. Click one again to leave it out.` : t.ask) : t.asks[n] && (!n || tool.values.onto === "pick") ? t.asks[n] : "Click again to start over." }));
    if (n && !t.many) out.push(facts(tool.spots.slice(0, tool.values.onto === "pick" ? 2 : 1).map((s, i) => [i ? "2. To" : "1. Bring", what(s)])));
  } else if (t.pick === "refs") out.push(el("p", { className: "dim", textContent: refFields().some(f => !given(tool.values[f.key]) && !f.free) || refAt()?.many ? `Click in the view: ${refAt().label.toLowerCase()}.` : "A click goes to the last place, or to the one you touch here." }));
  else if (t.pick) {
    out.push(el("p", { className: "dim", textContent: t.pick === "edges" && tool.edges.length ? `${tool.edges.length} ${tool.edges.length === 1 ? "edge" : "edges"} picked. Click one again to leave it out.` : t.pick === "face" && tool.face ? `On ${state.bodies[indexOf(tool.face.body)]?.name || "a face"}.` : t.ask }));
    if (t.pick === "edges") out.push(...manyEdges(), ...keptRow());
    else if (t.pick === "bodies") out.push(...manyBodies(), ...keptRow());
  }
  if (tool.bodies.length) { const names = tool.bodies.map(k => state.bodies[indexOf(k)]?.name); out.push(facts(tool.kind === "combine" ? [["Keep", names[0]], ...names.slice(1).map(n => ["With", n])] : tool.kind === "finger_joint" ? names.map((n, i) => [i ? "Joined to it" : "First plate", n]) : names.length > 6 ? [["Bodies", String(names.length)]] : names.map(n => ["Body", n]))); }
  else if (state.bodies.length && t.fields.some(f => f.point)) out.push(el("p", { className: "dim", textContent: "Click a body to take a point from it." }));
  const form = el("form", { onsubmit: e => { e.preventDefault(); applyTool(); } });
  for (const f of t.fields) {
    if (f.silent || (f.when && !f.when(tool.values))) continue;
    const id = "f-" + f.key, box = el("div", { className: "field" }, el("label", { htmlFor: f.point || f.three ? id + "0" : id, textContent: f.label }));
    if (f.steps) {
      // The steps before this one that make or change something; the last is ticked to begin with.
      const all = stepsToCopy(), now = tool.values[f.key], list = el("div", { className: "list" });
      box.firstChild.htmlFor = "";
      for (const s of all) list.append(el("label", { className: "tick", htmlFor: `f-step-${s}` }, el("input", { type: "checkbox", id: `f-step-${s}`, checked: now.includes(s), onchange: e => { tool.values[f.key] = all.filter(q => (q === s ? e.target.checked : now.includes(q))); renderPane(); } }), state.features.find(x => String(x.id) === s).name));
      if (!all.length) list.append(el("p", { className: "dim", textContent: "None yet." }));
      box.append(list);
    } else if (f.ticks || f.cells) {
      const now = tool.values[f.key], list = el("div", { className: f.ticks ? "keyrow" : "list" });
      box.firstChild.htmlFor = "";
      const tick = (label, id, checked, set) => { const x = el("input", { type: "checkbox", id, checked, onchange: () => set(x.checked) }); return el("label", { className: "tick", htmlFor: id }, x, label); };
      if (f.ticks) for (const p of f.ticks) list.append(tick(p, `f-${f.key}-${p}`, now.includes(p), on => { tool.values[f.key] = f.ticks.filter(q => (q === p ? on : now.includes(q))); renderPane(); }));
      else {
        now.forEach((c, i) => {
          const row = tick(`${i + 1}. ${c.label}`, `f-cell${i}`, c.on, on => { c.on = on; tool.ticked = true; });
          // Under the pointer, a cell is shown alone.
          row.addEventListener("pointerenter", e => { if (e.pointerType !== "touch") { tool.only = i; tryTool(); } });
          row.addEventListener("pointerleave", () => { if (tool?.only === i) { tool.only = null; tryTool(); } });
          list.append(row);
        });
        if (!now.length) list.append(el("p", { className: "dim", textContent: !tool.bodies.length ? "None yet." : tool.cellsFor === cellsKey() ? tool.noCells || "None found." : "Looking for them…" }));
      }
      box.append(list);
    } else if (f.ref) box.append(refSelect(f, id));
    else if (f.sections) {
      const all = sketchesHere(), now = tool.values[f.key], rest = all.filter(x => !now.includes(String(x.id)));
      const list = el("ul", { className: "list" });
      for (const s of now) list.append(el("li", { className: "keyrow" }, el("span", { textContent: all.find(x => String(x.id) === s)?.name || s }), el("button", { type: "button", className: "quiet", title: "Leave it out", ariaLabel: "Leave it out", onclick: () => { tool.values[f.key] = now.filter(x => x !== s); renderPane(); } }, ico("cancel"))));
      const more = el("select", { id, onchange: () => { tool.values[f.key] = [...now, more.value]; renderPane(); } }, el("option", { value: "", textContent: all.length ? "Add a sketch…" : "No sketch yet" }), ...rest.map(x => el("option", { value: String(x.id), textContent: x.name })));
      more.disabled = !rest.length;
      box.append(list, more);
    } else if (f.point || f.three) {
      const r = el("div", { className: "three" });
      for (let i = 0; i < 3; i++) { const x = el("input", { type: "text", id: id + i, value: tool.values[f.key][i], oninput: () => { tool.values[f.key][i] = x.value; } }); x.dataset.sum = ""; x.setAttribute("aria-label", `${f.label} ${"XYZ"[i]}`); r.append(x); }
      box.append(r);
    } else if (f.options || f.sketch) {
      let list = f.sketch ? sketchesHere().map(x => [String(x.id), x.name]) : f.bodies ? [...f.options, ...state.bodies.map(b => [b.key, b.name])] : f.planes ? [...f.options, ...constructed("plane").map(c => ["c:" + c.id, c.name])] : typeof f.options === "function" ? f.options(tool.values) : f.options;
      if (tool.own && !list.some(([value]) => value === tool.values[f.key])) list = [[tool.values[f.key], "As it is"], ...list];
      const x = el("select", { id, onchange: () => { if (f.again) { const start = (g, v) => startsWith({ ...g, value: g.starts(v) ?? "" }), next = { ...tool.values, [f.key]: x.value }; for (const g of t.fields) if (g.starts && tool.values[g.key] === start(g, tool.values)) tool.values[g.key] = start(g, next); } tool.values[f.key] = x.value; if (f.auto) tool.chooses = false; if (f.sketch) { delete tool.values.sites; showShape(); } if (f.sketch || f.again) renderPane(); } }, ...list.map(([value, textContent]) => el("option", { value, textContent })));
      if (typeof f.options === "function" && !list.some(([value]) => value === tool.values[f.key])) tool.values[f.key] = list[0]?.[0] || "";
      x.value = tool.values[f.key];
      box.append(x);
    } else { const x = el("input", { type: "text", id, value: tool.values[f.key], spellcheck: false, oninput: () => { tool.values[f.key] = x.value; } }); if (!f.free) x.dataset.sum = ""; box.append(x); }
    if (f.half) { const last = form.lastElementChild; last?.classList.contains("two") && last.children.length < 2 ? last.append(box) : form.append(el("div", { className: "two" }, box)); } else form.append(box);
  }
  form.addEventListener("input", tryTool);
  if (tool.kind === "boundary_fill") askCells();
  form.append(el("p", { className: "bad", id: "says", role: "alert", textContent: tool.error, hidden: !tool.error }));
  if (t.tells) form.append(el("p", { className: "dim", id: "tells" }));
  tryTool();
  form.append(el("div", { className: "end" }, el("button", { type: "button", className: "second", textContent: "Cancel", onclick: endTool }), el("button", { className: "primary", textContent: "OK" })));
  out.push(form);
  return out;
}

// ---------------------------------------------------------------- browser tree
const open = new Set(["root", "construct"]);
function renderTree() {
  const tree = $("#tree"), top = tree.scrollTop;
  tree.replaceChildren();
  if (!state) return;
  const find = $("#find").value.trim().toLowerCase(), byComp = new Map();
  for (const b of state.bodies) { if (!byComp.has(b.component)) byComp.set(b.component, []); byComp.get(b.component).push(b); }
  const kids = new Map();
  for (const c of state.components) { if (!kids.has(c.parent)) kids.set(c.parent, []); kids.get(c.parent).push(c); }
  const frag = document.createDocumentFragment();
  const under = (id, seen = new Set()) => { if (seen.has(id)) return []; seen.add(id); return [...(byComp.get(id) || []), ...(kids.get(id) || []).flatMap(c => under(c.id, seen))]; };
  const eye = (list, label) => { const on = list.some(shown); return el("button", { title: (on ? "Hide " : "Show ") + label, onclick: e => { e.stopPropagation(); isolate = null; for (const b of list) hidden.set(b.key, !on); relook(); if (!tool && !part) renderPane(); } }, ico(on ? "eye" : "eyeoff")); };
  const bodyRow = (b, depth) => {
    const r = el("div", { className: "row" + (shown(b) ? "" : " off") + ((wantsBodies() ? tool.bodies.includes(b.key) : selected?.body === b.key) ? " on" : ""), title: b.name, onclick: () => { if (part?.bodies?.()) return part.click({ body: indexOf(b.key), name: b.name }); if (!wantsBodies()) return select(b.key); takeBody(b.key); showPicks(); renderPane(); }, ondblclick: () => view?.fit(new Set([indexOf(b.key)])) });
    r.setAttribute("role", "treeitem");
    r.style.paddingLeft = 8 + depth * 14 + "px";
    const sw = el("span", { className: "sw" });
    sw.style.background = `rgb(${b.color})`;
    r.append(sw, el("span", { className: "name", textContent: b.name }));
    if (b.note || b.faulty) r.append(el("span", { className: "flag", textContent: "!", title: [b.note, b.faulty].filter(Boolean).join(" ") }));
    r.append(eye([b], b.name));
    return r;
  };
  const compRow = (id, name, depth, list) => {
    const isOpen = open.has(id), r = el("div", { className: "row" + (isOpen ? " open" : "") + (list.some(shown) ? "" : " off"), title: name, onclick: () => { isOpen ? open.delete(id) : open.add(id); renderTree(); } });
    r.setAttribute("role", "treeitem"); r.setAttribute("aria-expanded", isOpen);
    r.style.paddingLeft = 2 + depth * 14 + "px";
    r.append(el("button", { className: "twist", tabIndex: -1 }, ico("chevron")), ico("component"), el("span", { className: "name", textContent: name }), el("span", { className: "n", textContent: list.length }), eye(list, name));
    return r;
  };
  if (find) {
    const hits = state.bodies.filter(b => b.name.toLowerCase().includes(find) || state.components.find(c => c.id === b.component)?.name.toLowerCase().includes(find));
    hits.slice(0, 300).forEach(b => frag.append(bodyRow(b, 0)));
    if (!hits.length) frag.append(el("p", { className: "dim", textContent: "Nothing with that name." }));
    if (hits.length > 300) frag.append(el("p", { className: "dim", textContent: `and ${hits.length - 300} more` }));
  } else {
    const walk = (id, name, depth, seen) => {
      if (seen.has(id)) return;
      seen.add(id);
      const list = under(id), key = id || "root";
      if (!list.length && id) return;
      frag.append(compRow(key, name, depth, list));
      if (!open.has(key)) return;
      for (const c of kids.get(id) || []) walk(c.id, c.name, depth + 1, seen);
      const tops = state.folders?.tops[id];
      if (!tops) { for (const b of byComp.get(id) || []) frag.append(bodyRow(b, depth + 1)); return; }
      // In the groups and the order the design keeps; what those don't name comes after.
      const left = new Map((byComp.get(id) || []).map(b => [b.key, b])), named = key => [...left.values()].filter(b => b.key === key || (b.path && b.key === `${key}@${b.path.join("/")}`));
      const take = entries => entries.flatMap(e => {
        if (typeof e !== "number") return named(e).map(b => (left.delete(b.key), b));
        const g = state.folders.groups.find(g => g.id === e);
        return g ? [{ group: g, rows: take(g.entries) }] : [];
      });
      const rows = [...take(tops)], inIt = r => (r.group ? r.rows.flatMap(inIt) : [r]);
      const put = (r, depth) => {
        if (!r.group) return frag.append(bodyRow(r, depth));
        const row = compRow("group" + r.group.id, r.group.name, depth, inIt(r));
        row.querySelector("svg:not(.twist svg)")?.replaceWith(ico("folder"));
        row.lastChild.before(el("button", { title: "Change the group " + r.group.name, onclick: e => { e.stopPropagation(); page.part("folders").show(r.group.id); } }, ico("rename")));
        frag.append(row);
        if (open.has("group" + r.group.id)) for (const x of r.rows) put(x, depth + 1);
      };
      for (const r of [...rows, ...left.values()]) put(r, depth + 1);
    };
    walk(0, state.name || "Design", 0, new Set());
    const all = constructed();
    if (all.length) {
      const hide = (list, label) => { const on = list.some(c => !hiddenConstructed.has(c.id)); return el("button", { title: (on ? "Hide " : "Show ") + label, onclick: e => { e.stopPropagation(); for (const c of list) on ? hiddenConstructed.add(c.id) : hiddenConstructed.delete(c.id); showConstructed(); renderTree(); } }, ico(on ? "eye" : "eyeoff")); };
      const isOpen = open.has("construct"), r = el("div", { className: "row" + (isOpen ? " open" : ""), title: "Construction", onclick: () => { isOpen ? open.delete("construct") : open.add("construct"); renderTree(); } });
      r.setAttribute("role", "treeitem"); r.setAttribute("aria-expanded", isOpen);
      r.style.paddingLeft = "2px";
      r.append(el("button", { className: "twist", tabIndex: -1 }, ico("chevron")), ico("construction_plane"), el("span", { className: "name", textContent: "Construction" }), el("span", { className: "n", textContent: all.length }), hide(all, "construction"));
      frag.append(r);
      if (isOpen) for (const c of all.slice(0, 300)) {
        const i = state.features.findIndex(f => f.id === c.id), row = el("div", { className: "row" + (hiddenConstructed.has(c.id) ? " off" : "") + (selectedFeature === i ? " on" : ""), title: c.name, onclick: () => { const f = tool && refAt(); if (f?.ref.includes(c.kind)) { giveRef({ construct: c.id }); showPicks(); renderPane(); } else if (!tool) pickFeature(i); } });
        row.setAttribute("role", "treeitem");
        row.style.paddingLeft = "22px";
        row.append(ico("construction_" + c.kind), el("span", { className: "name", textContent: c.name }), hide([c], c.name));
        frag.append(row);
      }
    }
  }
  if (!find) for (const p of parts) frag.append(...(p.tree?.() || []));
  tree.append(frag);
  tree.scrollTop = top;
}

// ---------------------------------------------------------------- history
const STEP = 36;
/** Which steps the bar shows: those of one component and what is in it (`only`), and of components the design leaves out of the bar only when asked (`unlisted`). `row` has their places in the history, null when it is all of them. */
const bar = { only: null, unlisted: false, row: null, left: 0 };
function fillBar() {
  const all = state?.components || [], of = new Map(all.map(c => [c.id, c]));
  const up = (id, test) => { for (let n = 0; id && n < 1000; n++) { const c = of.get(id); if (!c) return false; if (test(c)) return true; id = c.parent; } return false; };
  if (bar.only != null && !of.has(bar.only)) bar.only = null;
  const out = new Set(all.filter(c => up(c.id, x => x.unlisted)).map(c => c.id)), mine = bar.only == null ? null : new Set(all.filter(c => up(c.id, x => x.id === bar.only)).map(c => c.id));
  // Steps from elsewhere that changed a body of the component belong to its history too.
  const also = new Set(mine ? state.bodies.filter(b => mine.has(b.component)).flatMap(b => b.by || []) : []);
  const here = (state?.features || []).flatMap((f, i) => (!mine || mine.has(f.component) || also.has(i) ? [i] : [])), seen = bar.unlisted ? here : here.filter(i => !out.has(state.features[i].component));
  bar.left = here.filter(i => out.has(state.features[i].component)).length;
  bar.row = seen.length === (state?.features.length || 0) ? null : seen;
}
/** How many steps of the bar come before place `at` of the history, and the place just before the bar's step `k`. */
const slot = at => { if (!bar.row) return at; let k = 0; while (k < bar.row.length && bar.row[k] < at) k++; return k; };
const placeOf = k => (bar.row ? bar.row[k] ?? (bar.row.length ? bar.row.at(-1) + 1 : state.features.length) : Math.min(k, state.features.length));
function renderHistory() {
  fillBar();
  const n = state ? state.features.length : 0, at = state ? state.marker : 0, many = bar.row ? bar.row.length : n, here = slot(at);
  $("#chips").style.width = many * STEP + 40 + "px";
  $("#of").replaceChildren(...(bar.only != null ? [el("button", { className: "second", textContent: `Only ${state.components.find(c => c.id === bar.only).name} ×`, title: "Show the steps of the whole design again", onclick: () => { bar.only = null; renderHistory(); } })] : []),
    ...(bar.left ? [el("button", { className: "second", textContent: bar.unlisted ? "Leave them out" : `${bar.left} left out`, title: bar.unlisted ? "Show no steps of components that are left out of the history" : "Steps of components that are left out of the history: show them", onclick: () => { bar.unlisted = !bar.unlisted; renderHistory(); } })] : []));
  $("#where").textContent = n ? `${at.toLocaleString("en-GB")} of ${n.toLocaleString("en-GB")}` : "";
  const b = (name, title, act, off) => el("button", { className: "quiet", title, disabled: off, onclick: act }, ico(name));
  $("#play").replaceChildren(
    b("first", "To the start", () => { stop(); goTo(0); }, !n || !at), b("prev", "One step back", () => { stop(); goTo(bar.row ? (here ? placeOf(here - 1) : 0) : at - 1); }, !n || !at),
    b(playing ? "pause" : "play", playing ? "Pause" : "Play the history", () => (playing ? stop(true) : play()), !n),
    b("next", "One step on", () => { stop(); goTo(bar.row ? (here < many ? bar.row[here] + 1 : n) : at + 1); }, at >= n), b("last", "To the end", () => { stop(); goTo(n); }, at >= n));
  if (playing || document.activeElement?.id !== "strip") $("#strip").scrollLeft = Math.max(0, here * STEP - $("#strip").clientWidth * 0.7);
  drawChips();
}
function drawChips() {
  const strip = $("#strip"), chips = $("#chips");
  chips.replaceChildren();
  if (!state) return;
  const a = Math.max(0, Math.floor(strip.scrollLeft / STEP) - 4), z = Math.min(bar.row ? bar.row.length : state.features.length, a + Math.ceil(strip.clientWidth / STEP) + 9);
  for (let k = a; k < z; k++) {
    const i = bar.row ? bar.row[k] : k, f = state.features[i], c = el("button", { className: "chip" + (i >= state.marker ? " later" : "") + (f.status === "error" ? " err" : f.status === "off" ? " off" : f.status !== "ok" ? " not" : ""), title: `${f.name}${f.note ? ": " + f.note : ""}`, onclick: () => pickFeature(i), ondblclick: () => { stop(); goTo(i + 1); } });
    c.innerHTML = kindIcon(f.type, f.op);
    c.dataset.i = i;
    c.style.left = k * STEP + 6 + "px";
    chips.append(c);
  }
  const m = el("span", { className: "mk", title: "What is built" });
  m.style.left = slot(state.marker) * STEP + 1 + "px";
  chips.append(m);
  markChips();
  for (const p of parts) p.chips?.(chips, STEP);
}
function markChips() { for (const c of document.querySelectorAll(".chip")) c.classList.toggle("on", +c.dataset.i === selectedFeature); }
function pickFeature(i) { selected = null; selectedFeature = i; tab = "about"; showConstructed(); view?.setLooks(looks()); syncPicked(); renderTree(); renderPane(); markChips(); }
function play() {
  if (!state) return;
  playing = { at: state.marker >= state.features.length ? 0 : state.marker };
  playing.by = Math.max(1, Math.round((state.features.length - playing.at) / 240));
  tick();
}
function tick() {
  if (!playing) return;
  if (!asked) {
    if (playing.at >= state.features.length) return stop(true);
    playing.at = Math.min(playing.at + playing.by, state.features.length);
    goTo(playing.at);
  }
  playing.timer = setTimeout(tick, 60);
}
function stop(draw) { if (playing) clearTimeout(playing.timer); playing = null; if (draw) renderHistory(); }
$("#strip").addEventListener("scroll", () => requestAnimationFrame(drawChips), { passive: true });
$("#strip").addEventListener("wheel", e => { if (Math.abs(e.deltaY) > Math.abs(e.deltaX)) { $("#strip").scrollLeft += e.deltaY; e.preventDefault(); } }, { passive: false });

// ---------------------------------------------------------------- side panel
let paneOf = "";
function renderPane() {
  const side = $("#side"), focus = document.activeElement?.id;
  side.hidden = !state || !(tab || tool || sketcher?.on || (part && part.render));
  side.style.display = side.hidden ? "none" : "";
  if (side.hidden) return;
  $("#tabs").replaceChildren(...[["params", "Parameters"], ["about", "Details"], ["check", "Compare"]].map(([id, text]) => {
    const b = el("button", { textContent: text, id: "tab-" + id, onclick: () => { tab = id; renderPane(); renderTools(); } });
    b.setAttribute("role", "tab"); b.setAttribute("aria-selected", tab === id);
    return b;
  }));
  $("#tabs").style.display = tool || part || sketcher?.on ? "none" : "";
  $("#pane").replaceChildren(...(sketcher?.on ? { [tab]: paneSketch } : part?.render ? { [tab]: part.render } : tool ? { [tab]: paneTool } : { params: paneParams, about: paneAbout, check: paneCheck })[tab]());
  // What is asked for next stands at the top.
  const about = [sketcher?.on && "sketch", part?.name, part?.mode?.(), tool?.kind, tab].join("|");
  if (about !== paneOf) { paneOf = about; $("#pane").scrollTop = 0; }
  if (focus) document.getElementById(focus)?.focus({ preventScroll: true });
}

const ranges = new Map(); // a slider keeps the range it had when the design was opened
/** Do something with a parameter of the user; what it says when that fails shows where it was asked. */
function param(act, more, text) { fresh = false; ask({ type: "param", act, ...more }, text); }
/** The groups of the parameters, each after the one it is in, with its whole name. */
function paramGroups() {
  const all = state.paramGroups?.groups || [], out = [], walk = (parent, path, deep) => { for (const g of all) if ((g.parent || 0) === parent && deep < 9) { const name = path ? path + (g.namespace ? "." : " / ") + g.name : g.name; out.push({ ...g, path: name }); walk(g.id, name, deep + 1); } };
  walk(0, "", 0);
  return out;
}
const groupOf = p => paramGroups().find(g => g.id === state.paramGroups.members[p.name]);
/** The parameters of the user in a group, 0 for those in none, favourites first. */
const listed = id => state.params.filter(p => p.user && (groupOf(p)?.id || 0) === id).sort((a, b) => b.favorite - a.favorite);
/** A window to rename or delete a group. */
function editGroup(g) {
  const d = $("#dialog"), name = el("input", { type: "text", id: "g-name", value: g.name, spellcheck: false, autocomplete: "off" });
  const form = el("form", { onsubmit: e => { e.preventDefault(); d.close(); if (name.value.trim() && name.value.trim() !== g.name) param("group", { do: "rename", group: g.id, label: name.value.trim() }, "Renaming " + g.name); } },
    el("div", { className: "field" }, el("label", { htmlFor: "g-name", textContent: "Name" }), name),
    el("div", { className: "end" }, el("button", { type: "button", className: "second", textContent: "Delete the group", title: "Its parameters stay", onclick: () => { d.close(); param("group", { do: "delete", group: g.id }, "Deleting " + g.name); } }), el("button", { type: "button", className: "second", textContent: "Cancel", onclick: () => d.close() }), el("button", { className: "primary", textContent: "OK" })));
  d.replaceChildren(el("h2", { textContent: "Group " + g.path }), form);
  d.showModal();
  name.focus();
}
/** A window to add a parameter, or to rename one, comment on it, see its uses or delete it. */
function editParam(p) {
  const d = $("#dialog"), field = (id, label, x) => el("div", { className: "field" }, el("label", { htmlFor: id, textContent: label }), Object.assign(x, { id }));
  const text = value => el("input", { type: "text", value, spellcheck: false, autocomplete: "off" });
  const name = text(p?.name || ""), value = text(""), comment = text(p?.comment || ""), all = [state.units, ...["mm", "cm", "in"].filter(u => u !== state.units), "deg", ""];
  const unit = el("select", {}, ...all.map(u => el("option", { value: u, textContent: u === "deg" ? "deg, an angle" : u || "none, a plain number" })));
  const bad = el("p", { className: "bad", role: "alert", hidden: true }), uses = el("div", { id: "users" });
  // Where it stands in the list: its group, and its place among those it is listed with.
  const own = p && groupOf(p), mates = p ? listed(own?.id || 0) : [], here = mates.findIndex(q => q.name === p?.name), beside = p && mates[here - 1] && mates[here - 1].favorite === p.favorite, under = p && mates[here + 1] && mates[here + 1].favorite === p.favorite;
  const go = (to, after) => { d.close(); param("move", { name: p.name, target: mates[to].name, after }, "Moving " + p.name); };
  const group = el("select", {}, el("option", { value: "0", textContent: "None" }), ...paramGroups().map(g => el("option", { value: g.id, textContent: g.path, disabled: !!g.namespace, selected: g.id === own?.id })), el("option", { value: "new", textContent: "A new group…" }));
  const label = text(""), fresh = field("v-new-group", "Name of the group", label); fresh.hidden = true;
  group.disabled = !!own?.namespace; group.onchange = () => { fresh.hidden = group.value !== "new"; if (!fresh.hidden) label.focus(); };
  const place = [field("v-group", "Group", group), fresh, el("div", { className: "acts" }, el("button", { type: "button", className: "second", textContent: "Earlier in the list", disabled: !beside || p.unit === "text", onclick: () => go(here - 1, false) }), el("button", { type: "button", className: "second", textContent: "Later in the list", disabled: !under || p.unit === "text", onclick: () => go(here + 1, true) }))];
  const form = el("form", { onsubmit: e => {
    e.preventDefault();
    const to = name.value.trim(), why = !/^[\p{L}_][\p{L}\p{N}_]*$/u.test(to) ? "A name is letters, digits and _, and starts with a letter." : state.params.some(q => q.name === to && q !== p) ? `There is a parameter ${to} already.` : !p && !value.value.trim() ? "Give it a value." : "";
    if (why) { bad.textContent = why; bad.hidden = false; return; }
    d.close();
    if (!p) return param("add", { name: to, expression: value.value.trim(), unit: unit.value, comment: comment.value.trim() }, "Adding " + to);
    if (to !== p.name || comment.value.trim() !== p.comment) param("edit", { name: p.name, to, comment: comment.value.trim() }, "Changing " + p.name);
    if (group.value === "new") { if (label.value.trim()) param("group", { do: "create", label: label.value.trim(), name: to }, "Making the group " + label.value.trim()); }
    else if (+group.value !== (own?.id || 0)) param("group", { do: "assign", name: to, group: +group.value }, "Moving " + to);
  } }, field("v-name", "Name", name), ...(p ? [] : [el("div", { className: "two" }, field("v-value", "Value", value), field("v-unit", "Unit", unit))]), field("v-comment", "Comment", comment), ...(p ? place : []), uses, bad,
  el("div", { className: "end" }, ...(p ? [el("button", { type: "button", className: "second", textContent: "Delete", disabled: !!p.uses, title: p.uses ? "Something uses it" : "", onclick: () => { d.close(); param("delete", { name: p.name }, "Deleting " + p.name); } })] : []), el("button", { type: "button", className: "second", textContent: "Cancel", onclick: () => d.close() }), el("button", { className: "primary", textContent: p ? "Keep" : "Add" })));
  if (p) worker.postMessage({ type: "users", name: p.name });
  value.dataset.sum = "";
  d.replaceChildren(el("h2", { textContent: p ? "Parameter " + p.name : "New parameter" }), form);
  d.showModal();
  name.focus();
}
function showUsers({ value }) {
  const box = $("#users");
  box?.replaceChildren(el("h4", { textContent: value.length ? "Used by" : "Nothing uses it yet." }), ...(value.length ? [el("ul", { className: "list" }, ...value.slice(0, 60).map(u => el("li", { textContent: u })), ...(value.length > 60 ? [el("li", { className: "dim", textContent: `and ${value.length - 60} more` })] : []))] : []));
}
function importParams() {
  const x = el("input", { type: "file", accept: ".csv,.json,text/csv,application/json", id: "paramfile", hidden: true, onchange: async () => { const f = x.files[0]; x.remove(); if (f) param("import", { text: await f.text() }, "Taking the parameters of " + f.name); } });
  document.body.append(x);
  x.click();
}
function paneParams() {
  const groups = paramGroups(), user = [0, ...groups.map(g => g.id)].flatMap(listed);
  const does = el("div", { className: "keyrow" }, el("button", { textContent: "Add…", onclick: () => editParam() }), el("button", { textContent: "Import…", title: "Take parameters from a CSV or JSON list", onclick: importParams }), ...(user.length ? [el("button", { textContent: "Export", title: "The parameters as a CSV list", onclick: () => ask({ type: "csv" }, "Exporting") })] : []));
  if (!user.length) return [el("p", { className: "dim", textContent: "This design has no parameters of its own." }), does, workOut(), ...others()];
  const rows = user.map(p => {
    const plain = p.expression.match(/^\s*(-?\d+(?:\.\d+)?)\s*(mm|cm|in|deg|°)?\s*$/), id = "p-" + p.name, box = el("div", { className: "param" });
    const star = el("button", { className: "quiet star" + (p.favorite ? " on" : ""), title: p.favorite ? "No longer a favourite" : "Make it a favourite: it comes first", onclick: () => param("favorite", { name: p.name, on: !p.favorite }, "Marking " + p.name) }, ico("star")), more = el("button", { className: "quiet more-of", title: `Rename ${p.name}, comment on it, see its uses or delete it`, onclick: () => editParam(p) }, ico("edit"));
    star.setAttribute("aria-pressed", p.favorite);
    const label = el("label", { htmlFor: id }, p.name, el("span", { textContent: p.uses != null ? p.uses ? `${num(p.uses, 0)} ${p.uses === 1 ? "use" : "uses"}` : "not used" : "" }));
    const text = el("input", { type: "text", id, value: p.expression, className: plain && !plain[2] ? "" : plain ? "mid" : "wide", spellcheck: false, onchange: () => setParam(p.name, text.value.trim()) }); text.dataset.sum = "";
    const row = el("div", { className: "r" });
    if (plain) {
      const v = +plain[1], whole = p.unit === "" && Number.isInteger(v), as = x => plain[2] ? `${x} ${plain[2]}` : x;
      const key = state.name + "/" + p.name;
      if (!ranges.has(key)) ranges.set(key, p.unit === "deg" ? [-90, 90] : v > 0 ? [0, v * 2] : [v - 10, v + 10]);
      let [lo, hi] = ranges.get(key);
      lo = Math.min(lo, v); hi = Math.max(hi, v);
      const by = p.unit === "deg" || whole ? 1 : hi - lo > 40 ? 0.5 : 0.1;
      const slide = el("input", { type: "range", id: "s-" + p.name, min: lo, max: hi, step: by, value: v, title: p.name });
      slide.setAttribute("aria-label", p.name);
      slide.oninput = () => { text.value = as(slide.value); if (view && !asked) trial({ set: [p.name, text.value] }, why => { bad.textContent = why; }); };
      slide.onchange = () => { endTrial(+slide.value !== v); +slide.value !== v && setParam(p.name, as(slide.value)); };
      row.append(slide);
    }
    row.append(text, ...(plain?.[2] ? [] : [el("span", { className: "dim", textContent: p.unit })]));
    box.append(el("div", { className: "head" }, label, star, more), row);
    if (!plain && p.value != null) box.append(el("div", { className: "dim", textContent: `= ${num(p.value, 6)} ${p.unit}` }));
    const bad = el("div", { className: "bad", textContent: p.error || "" });
    box.append(bad);
    if (p.comment) box.append(el("div", { className: "dim", textContent: p.comment }));
    return box;
  });
  const heads = new Map(groups.map(g => [g.id, el("div", { className: "head pgroup" }, el("h3", { textContent: g.path }), ...(g.namespace ? [] : [el("button", { className: "quiet more-of", title: "Rename or delete the group " + g.path, onclick: () => editGroup(g) }, ico("edit"))]))]));
  const list = user.flatMap((p, i) => { const g = groupOf(p)?.id || 0; return [...(g && g !== (user[i - 1] && groupOf(user[i - 1])?.id || 0) ? [heads.get(g)] : []), rows[i]]; });
  const empty = groups.filter(g => !listed(g.id).length && !groups.some(o => o.parent === g.id)).map(g => heads.get(g.id));
  return [...list, ...empty, does, workOut(), ...built(), ...others()];
}
/** A field that works out what is typed with the design's parameters, and changes nothing. */
let sum = "", came = "";
function workOut() {
  const said = el("div", { id: "p-sum-is", className: "dim", role: "status", textContent: came });
  const x = el("input", { type: "text", id: "p-sum", value: sum, spellcheck: false, placeholder: "width / 2 + 3 mm", onchange: async () => {
    sum = x.value.trim();
    const mine = sum, got = sum ? await page.call("work_out", sum).catch(e => ({ error: e.message })) : {};
    if (mine !== sum) return;
    came = got.error || (got.text != null ? `“${got.text}”` : got.value != null ? `= ${num(got.value, 6)} ${got.unit}` : "");
    const at = $("#p-sum-is"); if (at) at.textContent = came;
  } });
  x.dataset.sum = "";
  return el("div", { className: "field" }, el("label", { htmlFor: "p-sum", textContent: "Work out" }), x, said);
}
function built() {
  const t = state.times;
  return t ? [el("p", { className: "dim", style: "margin:12px 0 0", textContent: `Last rebuild: ${num(t.total, 0)} ms. ${num(t.changed, 0)} of ${num(state.bodies.length, 0)} bodies were built again.` })] : [];
}
function others() {
  const rest = state.params.filter(p => !p.user);
  if (!rest.length) return [];
  const list = el("ul", { className: "list" });
  for (const p of rest.slice(0, 200)) {
    const x = el("input", { type: "text", id: "p-" + p.name, value: p.expression, spellcheck: false, className: "wide", onchange: () => setParam(p.name, x.value.trim()) }); x.dataset.sum = "";
    list.append(el("li", { className: "param" }, el("label", { htmlFor: x.id }, p.name, el("span", { textContent: p.error || (p.value != null ? `${num(p.value, 6)} ${p.unit}` : "") })), x));
  }
  return [el("h4", { textContent: `${rest.length} from dimensions and features` }), list];
}
const facts = pairs => { const d = el("dl", { className: "facts" }); for (const [k, v] of pairs) if (v != null && v !== "") d.append(el("dt", { textContent: k }), el("dd", { textContent: v })); return d; };
// Sizes are told in the design's unit, as exactly as in millimetres.
const units = () => state?.units || "mm", unitSize = () => state?.unitSize || 1;
const inUnit = (v, power = 1, d = 3) => num(v / unitSize() ** power, Math.min(12, Math.max(0, d + Math.floor(Math.log10(unitSize())) * power)));
const long = v => (v != null ? `${inUnit(v)} ${units()}` : null), wide = (v, d) => `${inUnit(v, 2, d)} ${units()}²`;
const unit3 = v => units() !== "mm" ? `${inUnit(v, 3)} ${units()}³` : (Math.abs(v) >= 1e6 ? num(v / 1000, 3) + " cm³" : num(v, 3) + " mm³");

function paneAbout() {
  if (selectedFeature != null && state.features[selectedFeature]) return aboutFeature(selectedFeature);
  const b = selected && state.bodies[indexOf(selected.body)];
  if (!b) {
    const seen = state.bodies.filter(shown), vol = state.bodies.reduce((s, b) => s + (b.volume || 0), 0);
    return [el("h3", { textContent: state.name || "Design" }), facts([["Bodies", `${num(state.bodies.length, 0)}, ${num(seen.length, 0)} shown`], ["Components", num(state.components.length, 0)], ["Features", num(state.features.length, 0)], ["Total volume", unit3(vol)], ["Triangles drawn", num(view?.counts?.triangles || 0, 0)]]), ...(seen.length < state.bodies.length ? [el("div", { className: "acts", id: "all-bodies" }, el("button", { className: "second", textContent: "Show all bodies", onclick: () => showBodies(true) }), el("button", { className: "second", textContent: "Swap shown and hidden", onclick: () => showBodies() }))] : []), ...notCovered(), ...built()];
  }
  const comp = state.components.find(c => c.id === b.component), size = b.max && V.sub(b.max, b.min);
  if (b.measured && b.area != null && !b.max && !b.sizing) { b.sizing = true; ask({ type: "measure", body: indexOf(b.key), revision: state.serial }); }
  const called = b.called ?? b.name;
  const title = el("input", { type: "text", className: "title", id: "body-name", value: called, spellcheck: false, ariaLabel: "Name of this body", title: "Click to rename", onkeydown: e => { if (e.key === "Enter") title.blur(); if (e.key === "Escape") { title.value = called; title.blur(); } }, onblur: () => { const name = title.value.trim(); if (!name) title.value = called; else if (name !== called) renameBody(b, name).then(() => { unnamed = null; }, e => { unnamed = { body: b.key, name, why: e.message }; renderPane(); }); } });
  const told = unnamed?.body === b.key && unnamed; unnamed = null;
  if (told) title.value = told.name;
  const out = [title, ...(told ? [el("p", { className: "bad", role: "alert", textContent: told.why.replace(/`([^`]*)`/g, "“$1”") })] : []), ...(called !== b.name ? [el("p", { className: "dim", textContent: `Listed as ${b.name}. The name is for all its places.` })] : [])];
  if (b.note) out.push(el("p", { className: "warn", textContent: b.note }));
  else if (b.nameNote) out.push(el("p", { className: "warn", textContent: b.nameNote }));
  if (b.looksNote) out.push(el("p", { className: "warn", textContent: b.looksNote }));
  if (b.remark) out.push(el("p", { className: "dim", textContent: b.remark.replace(/^`[^`]*`: /, "") }));
  if (b.faulty || b.unmeasured) out.push(el("p", { className: "warn", id: "body-faulty", textContent: b.faulty || "This body can't be measured: " + b.unmeasured }));
  out.push(facts([["Component", comp?.name], ["Volume", b.volume != null ? unit3(b.volume) : b.faulty ? "not known" : b.area != null && "none: an open sheet"], ["Area", b.area != null && wide(b.area)], ["Size", size && size.map(x => inUnit(x)).join(" × ") + " " + units()], ["Faces, edges, corners", b.faces != null && `${b.faces}, ${b.edges}, ${b.vertices}`]]));
  out.push(paintRow(b), ...(selected.face != null ? [paintRow(b, selected.face)] : []));
  if (selected.face != null) {
    const f = b.faceInfo?.[selected.face];
    if (!b.faceInfo) { b.faceInfo = []; ask({ type: "faces", body: indexOf(b.key), revision: state.serial }); }
    out.push(el("h4", { textContent: "Selected face" }), facts([["Name", f?.name], ["Shape", f?.kind], ["Point", selected.point?.map(x => inUnit(x)).join(", ")]]));
  }
  const by = (b.by || []).filter(i => state.features[i]);
  if (by.length) {
    const list = el("ul", { className: "list" });
    for (const i of by) list.append(el("li", {}, el("button", { className: "link", textContent: state.features[i].name, onclick: () => { pickFeature(i); $("#strip").scrollLeft = slot(i) * STEP - 200; } })));
    out.push(el("h4", { textContent: "Made by" }), list);
  }
  const act = el("div", { className: "end", style: "display:flex;gap:8px;margin-top:12px" }, el("button", { className: "second", textContent: isolate ? "Show all" : "Show alone", onclick: () => { isolate = isolate ? null : new Set([b.key]); relook(); view?.fit(); renderPane(); } }), el("button", { className: "second", textContent: "Zoom to it", onclick: () => view?.fit(new Set([indexOf(b.key)])) }), ...(selected.face != null && view?.flat(indexOf(b.key), selected.face) ? [el("button", { className: "second", textContent: "Look straight at it", title: "N", onclick: straight })] : []));
  out.push(act);
  // How it is drawn, kept in the design. A part is turned off with all that is in it, in this one place.
  const so = (what, asked) => async () => { try { await page.change(what, "show_so", JSON.stringify(asked)); } catch (e) { note(e.message, true); } };
  out.push(el("div", { className: "acts" }, el("button", { className: "second", textContent: b.edgeless ? "Draw its edge lines" : "Leave out its edge lines", onclick: so("Changing how it is drawn", { act: "edges", bodies: [b.name], show: !!b.edgeless }) }),
    ...(selected.face != null && view?.flat(indexOf(b.key), selected.face) && b.printFace !== selected.face ? [el("button", { className: "second", textContent: "Print it on this face", title: "For the files that lay each body on the plate: Export, laid to print", onclick: async () => { try { await page.change("Marking the print face", "print_face", JSON.stringify({ body: b.key, face: selected.face, point: selected.point })); } catch (e) { note(e.message, true); } } })] : []),
    ...(b.printFace != null ? [el("button", { className: "second", textContent: b.printFace < 0 ? "Forget its lost print face" : "Forget its print face", title: b.printFace < 0 ? "The face it was to be printed on is not there any more" : `It is printed on ${b.faceInfo?.[b.printFace]?.name || "the marked face"}`, onclick: async () => { try { await page.change("Forgetting the print face", "print_face", JSON.stringify({ body: b.key })); } catch (e) { note(e.message, true); } } })] : []),
    ...(b.path ? [el("button", { className: "second", textContent: b.off ? "Turn the part on" : "Turn the part off", title: "See-through, and clicks on it go to what is behind it. It still counts.", onclick: so("Turning the part " + (b.off ? "on" : "off"), { act: "enable", paths: b.off ? state.bodies.filter(o => o.key === b.key).flatMap(o => o.path.map((_, i) => o.path.slice(0, i + 1))).filter((q, i, all) => all.length) : [b.path], on: !!b.off }) })] : [])));
  return out;
}
/** Another name for a body. What is hidden, shown alone or chosen here goes by names, and follows. */
let unnamed = null; // the name that was refused last, { body, name, why }
async function renameBody(b, name) {
  const before = state.bodies.map(b => b.key), chosen = selected;
  await page.change("Renaming", "rename_body", indexOf(b.key), name);
  if (state.bodies.length !== before.length) return;
  const now = new Map(before.map((key, i) => [key, state.bodies[i].key])), seen = [...hidden];
  hidden.clear();
  for (const [key, on] of seen) hidden.set(now.get(key) ?? key, on);
  if (isolate) isolate = new Set([...isolate].map(key => now.get(key) ?? key));
  if (chosen) selected = { body: now.get(chosen.body), face: null, point: null };
  relook(); renderTree(); renderPane();
}
/** A body's colour and how clear it is; saved in the design. */
/** The colour of a body, or of the face of it that is chosen. */
function paintRow(b, face = null) {
  const own = face != null && b.faceLooks?.findLast(f => f[0] === face), has = own ? { color: own[1], opacity: own[2] } : b;
  const hex = "#" + has.color.map(v => v.toString(16).padStart(2, "0")).join("");
  const color = el("input", { type: "color", value: hex, title: "Colour" }), clear = el("input", { type: "range", min: 0.1, max: 1, step: 0.05, value: has.opacity, title: "Opacity" });
  color.setAttribute("aria-label", face == null ? "Colour" : "Colour of this face"); clear.setAttribute("aria-label", face == null ? "Opacity" : "Opacity of this face");
  const now = () => ({ color: [1, 3, 5].map(i => parseInt(color.value.slice(i, i + 2), 16)), opacity: +clear.value });
  // While it is chosen the view shows it; the design takes the last one.
  const look = () => view?.setLooks(looks().map((l, i) => (state.bodies[i].name !== b.name ? l : face == null ? { ...l, ...now(), picked: false } : { ...l, faces: [...(l.faces || []), [face, now().color, now().opacity]], picked: false })));
  const give = held => (face == null ? ask({ type: "paint", body: b.name, ...held }, "Colouring") : page.change("Colouring the face", "paint_face", JSON.stringify({ body: indexOf(b.key), face, point: selected.point, ...held })).catch(e => note(e.message)));
  const keep = () => give(now());
  color.oninput = clear.oninput = look; color.onchange = clear.onchange = keep;
  return el("div", { className: "paint" }, el("span", { className: "dim", textContent: face == null ? "Colour" : "This face" }), color, el("span", { className: "dim", textContent: "Opacity" }), clear, el("button", { className: "second", textContent: "Reset", title: face == null ? "Give the body its first colour again" : "The face looks as its body again", onclick: () => give({}) }), ...(face != null ? [] : [el("button", { className: "second", textContent: "Copy look", title: "Take this colour for another body (Ctrl+Alt+C)", onclick: copyLook }), el("button", { className: "second", textContent: "Material…", title: "What the body is made of: its weight, and its colour while it has none of its own", onclick: () => page.part("materials").show([b.name]) }), ...(heldLook ? [el("button", { className: "second", textContent: "Paste look", title: "Give this body the colour taken before (Ctrl+Alt+V)", onclick: pasteLook })] : [])]));
}
function aboutFeature(i) {
  const f = state.features[i];
  if (!f.inputs) { f.inputs = []; ask({ type: "inputs", feature: i, revision: state.serial }); }
  const title = el("input", { type: "text", className: "title", value: f.name, spellcheck: false, ariaLabel: "Name of this feature", title: "Click to rename", onkeydown: e => { if (e.key === "Enter") title.blur(); if (e.key === "Escape") { title.value = f.name; title.blur(); } }, onblur: () => { const name = title.value.trim(); if (!name) title.value = f.name; else if (name !== f.name) ask({ type: "step", act: "rename", index: i, name }, "Renaming"); } });
  const out = [title, el("p", { className: "dim", textContent: f.what || f.type })];
  if (f.note) out.push(el("p", { className: f.status === "error" ? "bad" : "warn", textContent: f.note }));
  // What a feature was given can be changed here: each input has a parameter of its own.
  const fixed = [];
  for (const [label, value, name] of f.inputs || []) {
    const p = name && state.params.find(p => p.name === name);
    if (!p) { fixed.push([label, value]); continue; }
    const id = "i-" + name, x = el("input", { type: "text", id, value: p.expression, spellcheck: false, onchange: () => setParam(name, x.value.trim()) }); x.dataset.sum = "";
    out.push(el("div", { className: "field" }, el("label", { htmlFor: id, textContent: `${label} (${name})` }), x));
    if (!/^\s*-?[\d.]+\s*(mm|deg|°)?\s*$/.test(p.expression)) out.push(el("p", { className: "dim", textContent: "= " + value }));
  }
  if (fixed.length) out.push(facts(fixed));
  const bodies = (f.bodies || []).map(k => state.bodies[indexOf(k)]).filter(Boolean);
  if (bodies.length) {
    const list = el("ul", { className: "list" });
    for (const b of bodies.slice(0, 40)) list.append(el("li", {}, el("button", { className: "link", textContent: b.name, onclick: () => select(b.key) })));
    if (bodies.length > 40) list.append(el("li", { className: "dim", textContent: `and ${bodies.length - 40} more` }));
    out.push(el("h4", { textContent: bodies.length === 1 ? "Body" : `${bodies.length} bodies` }), list);
  }
  const plane = f.status === "ok" && (state.constructions || []).find(c => c.id === f.id && c.kind === "plane");
  if (plane) {
    // Only how large it is drawn; it reaches everywhere all the same.
    const unit = state.unitSize || 1, was = plane.extent && [plane.extent[2] - plane.extent[0], plane.extent[3] - plane.extent[1]].map(x => +(x / unit).toPrecision(9)), size = (extent, what) => page.change(what, "keepsake", JSON.stringify({ do: "plane_size", id: plane.id, extent })).catch(e => note(e.message, true));
    const x = ["width", "height"].map((k, i) => el("input", { type: "text", id: "plane-" + k, value: was?.[i] ?? "", spellcheck: false, placeholder: "to suit", ariaLabel: `Drawn ${k}` }));
    out.push(el("div", { className: "field" }, el("label", { htmlFor: "plane-width", textContent: `Drawn width and height, in ${state.units}` }), el("div", { className: "acts" }, ...x,
      el("button", { className: "second", textContent: "Draw it so", onclick: () => { const [w, h] = x.map(q => Number(q.value.trim().replace(",", ".")) * unit); if (!(w > 0 && h > 0)) return note("Type a width and a height above 0.", true); const e = plane.extent, m = e ? [(e[0] + e[2]) / 2, (e[1] + e[3]) / 2] : [0, 0]; size([m[0] - w / 2, m[1] - h / 2, m[0] + w / 2, m[1] + h / 2], "Sizing the plane"); } }),
      ...(plane.extent ? [el("button", { className: "second", textContent: "To suit the design", onclick: () => size(null, "Sizing the plane") })] : []))));
  }
  if (f.type === "sketch" && f.status === "ok") out.push(el("div", { style: "margin-top:12px" }, el("button", { className: "primary", textContent: "Change the sketch", onclick: () => startSketch({ sketch: String(f.id) }) }), " ", el("button", { className: "second", textContent: "Another plane…", title: "Put it on another plane or face, with what is made from it", onclick: () => page.part("replane").show(f.id) })));
  const off = f.status === "off", button = (textContent, title, onclick) => el("button", { className: "second", textContent, title, onclick });
  out.push(el("div", { className: "acts" }, button("Roll the history here", "Show the model as it was after this feature", () => { stop(); goTo(i + 1); }),
    button(off ? "Unsuppress" : "Suppress", off ? "Take it back into the model" : "Leave it out of the model, but keep it", () => ask({ type: "step", act: off ? "unsuppress" : "suppress", index: i }, "Rebuilding")),
    button("Delete", f.type === "sketch" ? "Delete it, and what is made from it (Delete)" : "Delete it (Delete)", () => deleteStep(i))));
  for (const p of parts) out.push(...(p.about?.(f, i) || []));
  return out;
}
function deleteStep(i) { stop(); selectedFeature = null; ask({ type: "step", act: "delete", index: i }, "Deleting"); }
function notCovered() {
  const bad = state.features.map((f, i) => [f, i]).filter(([f]) => f.status !== "ok" && f.status !== "off");
  const off = state.features.filter(f => f.status === "off").length, left = [...(state.unsettled ? [el("p", { className: "warn", id: "unsettled", textContent: `The joints did not put the parts in place: ${state.unsettled}` })] : []), ...(off ? [el("p", { className: "dim", textContent: `${off} ${off === 1 ? "feature is" : "features are"} suppressed.` })] : [])];
  const faulty = state.bodies.filter(b => b.faulty);
  if (faulty.length) left.unshift(el("p", { className: "warn", id: "faulty", textContent: `The volume can't be worked out for ${faulty.slice(0, 5).map(b => b.name).join(", ")}${faulty.length > 5 ? ` and ${faulty.length - 5} more` : ""}; the shape is probably faulty.` }));
  if (!bad.length) return [el("p", { className: "good", style: "margin:12px 0 0", textContent: `Every ${off ? "other " : ""}feature of this design was built.` }), ...left];
  // What this port can't do is told apart from what fails in the design itself.
  const part = (all, cls, title) => {
    if (!all.length) return [];
    const list = el("ul", { className: "list" });
    for (const [f, i] of all.slice(0, 60)) list.append(el("li", {}, el("button", { className: "link", textContent: f.name, onclick: () => pickFeature(i) }), el("div", { className: "dim", textContent: f.note || f.status })));
    if (all.length > 60) list.append(el("li", { className: "dim", textContent: `and ${all.length - 60} more` }));
    return [el("h4", { className: cls, textContent: `${all.length} ${all.length === 1 ? "feature " + title[0] : "features " + title[1]}` }), list];
  };
  const failed = bad.filter(([f]) => f.status === "error"), not = bad.filter(([f]) => f.status !== "error");
  return [...part(failed, "bad", ["fails", "fail"]), ...part(not, "warn", ["is not built by this port", "are not built by this port"]), ...left];
}

/** The parameters a person can set, with their values and what was typed for them. */
const valuesOf = s => new Map(s.params.filter(p => p.user).map(p => [p.name, { value: p.value, typed: p.expression }]));
/** The numbers SolidCraft gave with the parameters as they are now, if it was asked. */
function recorded() {
  if (state.features.length !== first.steps || state.marker < first.steps) return null;
  const now = valuesOf(state), same = (a, b) => Math.abs(a - b) < 1e-9;
  const sets = [{ set: {}, bodies: reference.bodies }, ...(reference.settings || [])];
  return sets.find(x => [...now].every(([n, { value }]) => same(value, n in x.set ? parseFloat(x.set[n]) : first.params.get(n)?.value))) || null;
}
const close = (a, b, rel) => Math.abs(a - b) <= rel * Math.max(Math.abs(a), Math.abs(b), 1e-9);
function paneCheck() {
  if (!reference) return [el("p", { textContent: "There are no numbers from the original SolidCraft for this design. The designs under Designs come with them." })];
  const numbers = recorded();
  if (!numbers) {
    const list = el("ul", { className: "list" });
    for (const s of reference.settings || []) list.append(el("li", {}, el("button", { className: "link", textContent: Object.entries(s.set).map(([k, v]) => `${k} = ${v}`).join(", "), onclick: () => applySet(s.set) })));
    const more = list.children.length ? [el("h4", { textContent: "Recorded settings" }), list] : [];
    return [el("p", { textContent: `SolidCraft ${reference.version} was not asked for its numbers at these settings.` }), el("p", { className: "dim", textContent: "Undo your changes, or roll the history to its end, to compare again." }), ...more];
  }
  const mine = new Map(state.bodies.map(b => [b.name, b])), rows = [];
  let same = 0, worst = 0;
  for (const [name, [volume, area, faces, edges, vertices]] of Object.entries(numbers.bodies)) {
    const b = mine.get(name);
    if (!b) { rows.push([null, name, "missing here"]); continue; }
    if (!b.measured) return [el("p", { className: "dim", textContent: "Measuring…" })];
    if (b.faces == null) { rows.push([b, name, b.note || "not built by this port"]); continue; }
    const why = [];
    if (b.volume == null) why.push("not measured"); else {
      const d = Math.abs(b.volume - volume) / Math.max(Math.abs(volume), 1e-9);
      worst = Math.max(worst, d);
      if (d > 1e-6) why.push(`volume ${num(b.volume, 4)}, SolidCraft ${num(volume, 4)}`);
      if (!close(b.area, area, 1e-6)) why.push(`area ${num(b.area, 4)}, SolidCraft ${num(area, 4)}`);
    }
    if (b.faces !== faces || b.edges !== edges || b.vertices !== vertices) why.push(`${b.faces}/${b.edges}/${b.vertices} faces/edges/corners, SolidCraft ${faces}/${edges}/${vertices}`);
    why.length ? rows.push([b, name, why.join("; ")]) : same++;
  }
  const extra = state.bodies.filter(b => !(b.name in numbers.bodies));
  for (const b of extra) rows.push([b, b.name, "not in SolidCraft's result"]);
  const total = Object.keys(numbers.bodies).length, mv = state.bodies.reduce((s, b) => s + (b.volume || 0), 0), rv = Object.values(numbers.bodies).reduce((s, x) => s + x[0], 0);
  const out = [el("div", { className: "big " + (same === total && !extra.length ? "good" : ""), textContent: `${num(same, 0)} of ${num(total, 0)}` }), el("p", { textContent: `bodies agree with SolidCraft ${reference.version}: the same faces, edges and corners, and volume and area within one part in a million.` }), facts([["Volume here", unit3(mv)], ["Volume in SolidCraft", unit3(rv)], ["Largest difference", worst ? worst.toExponential(1) + " of a body's volume" : "none"]])];
  if (rows.length) {
    const list = el("ul", { className: "list" });
    for (const [b, name, why] of rows.slice(0, 80)) list.append(el("li", {}, b ? el("button", { className: "link", textContent: name, onclick: () => { select(b.key); view?.fit(new Set([indexOf(b.key)])); } }) : el("b", { textContent: name }), el("div", { className: "dim", textContent: why })));
    out.push(el("h4", { textContent: `${rows.length} that differ` }), list);
  }
  if (reference.settings) {
    const list = el("ul", { className: "list" });
    for (const s of [{ set: {} }, ...reference.settings]) list.append(el("li", {}, el("button", { className: "link", textContent: Object.entries(s.set).map(([k, v]) => `${k} = ${v}`).join(", ") || "As saved", onclick: () => applySet(s.set) })));
    out.push(el("h4", { textContent: "Try another recorded setting" }), list);
  }
  return out;
}

/** Give the parameters the values of a recorded setting, and the others those they were saved with. */
function applySet(set) {
  const now = valuesOf(state), sets = {};
  for (const [name, { typed }] of first.params) if (now.get(name)?.typed !== (set[name] ?? typed)) sets[name] = set[name] ?? typed;
  if (Object.keys(sets).length) ask({ type: "sets", sets }, "Rebuilding");
}

// ---------------------------------------------------------------- 3D view controls
function renderNav() {
  const b = (id, name, title, act, on) => { const x = el("button", { className: "quiet", id: "n-" + id, title, onclick: act }, ico(name)); if (on != null) x.setAttribute("aria-pressed", on); return x; };
  const flip = k => () => { view.style[k] = !view.style[k]; view.redraw(); renderNav(); };
  $("#navbar").replaceChildren(
    b("fit", "fit", "Fit (F)", () => view.fit()), b("home", "home", "Home view (H)", goHome), el("i"),
    b("persp", "persp", "Perspective (P)", () => { view.cam.setFov(view.cam.fov ? 0 : 0.7); view.redraw(true); renderNav(); }, view.cam.fov > 0),
    b("wire", "wire", "Wireframe (W)", () => { view.style.faces = !view.style.faces; if (!view.style.faces) view.style.edges = true; view.redraw(); renderNav(); }, !view.style.faces),
    b("edges", "edges", "Edges (E)", flip("edges"), view.style.edges), b("grid", "grid", "Grid (G)", flip("grid"), view.style.grid),
    b("ao", "shade", "Soft shading and ground shadow", () => { view.style.ao = view.style.shadow = !view.style.ao; view.redraw(); renderNav(); }, view.style.ao), el("i"),
    b("cut", "section", "Section: look inside (X)", () => { setCut(cut || planes ? null : { axis: 1, flip: view.cam.back()[1] > 0 }); if (part) renderPane(); }, !!(cut || planes)));
  renderCut();
}
/** The section: what is past a plane square to an axis is left out of the picture. The design stays as it is. */
let cut = null;
/** The planes of the section that a part has made, in place of the one square to an axis: { normal, at, stripes }. */
let planes = null;
const cutRange = () => { const b = view.bounds(); return b ? [b.min[cut.axis], b.max[cut.axis]] : [-50, 50]; };
function setCut(to) {
  cut = to;
  planes = null;
  if (cut) { const [lo, hi] = cutRange(); if (!(cut.at >= lo && cut.at <= hi)) cut.at = (lo + hi) / 2; }
  showCut();
  renderNav();
}
function showCut() {
  const n = [0, 0, 0];
  if (cut) n[cut.axis] = cut.flip ? 1 : -1;
  view.setCut(sliced || planes || (cut && { normal: n, at: cut.flip ? cut.at : -cut.at }));
}
/** The plane of the open sketch, when the model in front of it is cut away. */
let sliced = null;
function sliceSketch() {
  const s = sketcher?.on && sketcher.state;
  if (!!s?.view?.slice === !!sliced) return;
  sliced = null;
  if (s?.view?.slice) { const n = V.cross(s.plane.x, s.plane.y), normal = V.mul(n, V.dot(n, view.cam.back()) < 0 ? -1 : 1); sliced = { normal, at: V.dot(normal, s.plane.origin) }; }
  showCut();
}
function renderCut() {
  const box = $("#cut");
  box.hidden = !cut;
  if (!cut) return box.replaceChildren();
  const [lo, hi] = cutRange();
  const slide = el("input", { type: "range", min: lo, max: hi, step: (hi - lo) / 400 || 1, value: cut.at, title: "Where the section is" });
  const typed = el("input", { type: "text", value: inUnit(cut.at), title: `Where the section is (${units()})` });
  slide.setAttribute("aria-label", "Where the section is"); typed.setAttribute("aria-label", `Where the section is (${units()})`);
  slide.oninput = () => { cut.at = +slide.value; typed.value = inUnit(cut.at); showCut(); };
  typed.onchange = () => { const v = parseFloat(typed.value.replace(/,/g, "")) * unitSize(); if (Number.isFinite(v)) { cut.at = Math.min(Math.max(v, lo), hi); slide.value = cut.at; showCut(); } typed.value = inUnit(cut.at); };
  const way = ["X", "Y", "Z"].map((t, axis) => { const x = el("button", { className: "quiet", textContent: t, title: "Cut square to " + t, onclick: () => setCut({ axis, flip: view.cam.back()[axis] > 0 }) }); x.setAttribute("aria-pressed", axis === cut.axis); return x; });
  box.replaceChildren(...way, el("button", { className: "quiet wide", textContent: "Flip", title: "Show the other side", onclick: () => setCut({ ...cut, flip: !cut.flip }) }), slide, typed);
}
/** Home: the design's own, else all of it from a corner. */
const goHome = () => { if (!parts.some(p => p.home?.())) view.look("home"); };
/** Turn the view square to the flat face that is selected. */
function straight() {
  const n = selected?.face != null && view.flat(indexOf(selected.body), selected.face);
  if (n) view.square(n, selected.point); else note("Click a flat face first, then press N.");
}
const AXES = [["right", [1, 0, 0], "X", "#dc3c3c"], ["back", [0, 1, 0], "Y", "#3caa3c"], ["top", [0, 0, 1], "Z", "#3c64e6"], ["left", [-1, 0, 0], "", "#dc3c3c"], ["front", [0, -1, 0], "", "#3caa3c"], ["bottom", [0, 0, -1], "", "#3c64e6"]];
function drawAxes(cam) {
  const [r, u, b] = cam.basis(), list = AXES.map(([, d, text, c]) => ({ name: sideOf(d), text, c, x: V.dot(d, r) * 34, y: -V.dot(d, u) * 34, z: V.dot(d, b) })).sort((p, q) => p.z - q.z);
  const back = getComputedStyle(document.documentElement).getPropertyValue("--view");
  $("#axes").innerHTML = `<circle class="h" r="50"/>` + list.map(a => `<g data-v="${a.name}"><title>${a.name[0].toUpperCase() + a.name.slice(1)}</title>${a.text ? `<line x2="${a.x}" y2="${a.y}" stroke="${a.c}" stroke-width="2.4"/>` : ""}<circle cx="${a.x}" cy="${a.y}" r="${a.text ? 9.5 : 7}" fill="${a.text ? a.c : back}" stroke="${a.c}" stroke-width="1.8"/>${a.text ? `<text x="${a.x}" y="${a.y}">${a.text}</text>` : ""}</g>`).join("");
}
$("#axes").addEventListener("click", e => { const g = e.target.closest("g"); if (g) view?.look(g.dataset.v); });

if (view) {
  let zoom = 0;
  view.onCamera = cam => {
    drawAxes(cam);
    for (const p of parts) p.camera?.(cam);
    sketcher.redraw();
    // The marks of a size keep their size on screen: they are laid out again after a zoom.
    if (sketcher.on && Math.abs(cam.halfHeight() / zoom - 1) > 0.02) { zoom = cam.halfHeight(); callSketch({ call: "look" }, s => sketcher.take(s)); }
  };
  const c = view.canvas, touches = new Map();
  let drag = null, pointer = null;
  const pivotAt = (x, y) => { const p = view.pick(x, y); return (p && view.hit(x, y, p.body)) || (view.box ? V.mul(V.add(view.box.min, view.box.max), 0.5) : view.cam.target); };
  // The point a zoom keeps still: on the body under the pointer, else on the plane through the target.
  const anchorAt = (x, y) => {
    const p = view.pick(x, y), h = p && view.hit(x, y, p.body);
    if (h) return h;
    const r = c.getBoundingClientRect(), [o, d] = view.cam.ray(x - r.left, y - r.top, r.width, r.height), b = view.cam.back(), k = V.dot(d, b);
    return Math.abs(k) > 1e-9 ? V.add(o, V.mul(d, V.dot(V.sub(view.cam.target, o), b) / k)) : view.cam.target;
  };
  c.addEventListener("contextmenu", e => e.preventDefault());
  c.addEventListener("pointerdown", e => {
    c.classList.remove("keys");
    c.focus({ preventScroll: true });
    c.setPointerCapture(e.pointerId);
    view.anim = null;
    touches.set(e.pointerId, [e.clientX, e.clientY]);
    // A part that has a use for Shift and Ctrl gets a press with them first.
    const mine = part?.keyed && e.button === 0 && touches.size === 1 && (e.shiftKey || e.ctrlKey || e.metaKey) && part.hold?.(e);
    const pan = !mine && (e.button === 2 || (e.button === 0 && (e.shiftKey || e.ctrlKey || e.metaKey)) || (e.button === 1 && !e.shiftKey && false));
    drag = { x: e.clientX, y: e.clientY, sx: e.clientX, sy: e.clientY, moved: false, pan, button: e.button, pivot: pan ? null : pivotAt(e.clientX, e.clientY) };
    // A part of the page may take hold of what is under the pointer: then it moves, not the camera.
    if (touches.size > 1) letGo(false);
    else if (e.button === 0 && !pan && (drag.held = mine || part?.hold?.(e) || null)) { drag.at = drag.held.at; drag.own = true; }
    else if (part?.grab && e.button === 0 && !pan && !view.dragging) { const hit = hitAt(e.clientX, e.clientY); drag.held = hit.point ? part.grab(hit, e) : null; drag.at = hit.point; }
    if (touches.size === 2) drag.pinch = pinch();
    $("#tip").hidden = true;
  });
  const letGo = made => { const held = drag?.held; if (!held) return; drag.held = null; made && drag.moved ? held.drop() : held.leave(made); };
  // The pointer's place on the plane through what is held, square to the look.
  const across = (x, y, at) => { const r = c.getBoundingClientRect(), [o, d] = view.cam.ray(x - r.left, y - r.top, r.width, r.height), b = view.cam.back(); return V.add(o, V.mul(d, V.dot(V.sub(at, o), b) / V.dot(d, b))); };
  const pinch = () => { const [a, b] = [...touches.values()]; return { x: (a[0] + b[0]) / 2, y: (a[1] + b[1]) / 2, d: Math.hypot(a[0] - b[0], a[1] - b[1]) }; };
  c.addEventListener("pointermove", e => {
    if (!drag || !touches.has(e.pointerId)) { pointer = [e.clientX, e.clientY]; requestAnimationFrame(hover); return; }
    touches.set(e.pointerId, [e.clientX, e.clientY]);
    const h = c.clientHeight;
    if (touches.size >= 2) {
      const p = pinch(), q = drag.pinch || p;
      view.cam.pan(p.x - q.x, p.y - q.y, h);
      if (p.d > 0 && q.d > 0) view.cam.zoomAt(q.d / p.d, anchorAt(p.x, p.y));
      drag.pinch = p; drag.moved = true;
      return view.redraw(true);
    }
    const dx = e.clientX - drag.x, dy = e.clientY - drag.y;
    if (!drag.moved && Math.hypot(e.clientX - drag.sx, e.clientY - drag.sy) < 4) return;
    drag.moved = true; drag.x = e.clientX; drag.y = e.clientY;
    if (drag.held) { drag.held.move(across(e.clientX, e.clientY, drag.at), e); return view.setHover(null); }
    const does = drag.pan || drag.button !== 0 ? "" : view.dragging;
    drag.pan || does === "pan" ? view.cam.pan(dx, dy, h) : does === "zoom" ? view.cam.zoomAt(Math.exp(dy * 0.006), drag.pivot || view.cam.target) : view.cam.orbitAbout(dx, dy, drag.pivot);
    view.setHover(null);
    view.redraw(true);
  });
  const up = e => {
    touches.delete(e.pointerId);
    letGo(e.type === "pointerup");
    if (drag && !drag.moved && !drag.own && drag.button === 0 && state && e.type === "pointerup") {
      const p = view.pick(e.clientX, e.clientY), b = p && state.bodies[p.body];
      let line;
      if (part?.through && p) page.close();
      if (part) part.click?.(hitAt(e.clientX, e.clientY));
      else if (tool) pickForTool(e.clientX, e.clientY);
      else if ((line = page.part("sketches").at(e.clientX, e.clientY, b && view.hit(e.clientX, e.clientY, p.body))) != null) page.pick(state.features.findIndex(f => f.id === line));
      else b ? select(b.key, p.face, view.hit(e.clientX, e.clientY, p.body), true) : select(null);
    }
    if (!touches.size) drag = null; else if (drag) { const [a] = touches.values(); drag.x = a[0]; drag.y = a[1]; drag.pinch = null; }
  };
  c.addEventListener("pointerup", up);
  c.addEventListener("pointercancel", up);
  c.addEventListener("pointerleave", () => { pointer = null; view.setHover(null); $("#tip").hidden = true; });
  function hover() {
    const tip = $("#tip");
    if (!pointer || drag || view.moving || !state) return;
    if (part?.hover) { tip.hidden = true; return part.hover(...pointer); }
    const p = view.pick(...pointer), b = p && state.bodies[p.body];
    view.setHover(b ? p : null);
    tip.hidden = !b;
    if (b) {
      tip.textContent = b.name;
      const r = $("main").getBoundingClientRect();
      tip.style.left = Math.min(pointer[0] - r.left + 14, r.width - tip.offsetWidth - 8) + "px";
      tip.style.top = pointer[1] - r.top + 18 + "px";
    }
  }
  c.addEventListener("dblclick", e => { if (part?.twice?.(e)) return; const p = view.pick(e.clientX, e.clientY); view.fit(p ? new Set([p.body]) : undefined); });
  c.addEventListener("wheel", e => {
    e.preventDefault();
    view.anim = null;
    const px = e.deltaMode === 1 ? e.deltaY * 16 : e.deltaY;
    view.cam.zoomAt(Math.exp(Math.min(Math.max(px, -120), 120) * (e.ctrlKey ? 0.01 : 0.0022)), anchorAt(e.clientX, e.clientY));
    $("#tip").hidden = true;
    view.redraw(true);
  }, { passive: false });
  c.addEventListener("keydown", e => {
    const k = { ArrowLeft: [-20, 0], ArrowRight: [20, 0], ArrowUp: [0, -20], ArrowDown: [0, 20] }[e.key];
    c.classList.add("keys");
    if (!k) return;
    e.preventDefault();
    e.shiftKey ? view.cam.pan(...k, c.clientHeight) : view.cam.orbitAbout(...k, view.box ? V.mul(V.add(view.box.min, view.box.max), 0.5) : view.cam.target);
    view.redraw(true);
  });
  renderNav();
}

// ---------------------------------------------------------------- parts with a file of their own
// What parts.js says of them.
let part = null;
let bare = false; // on a phone, no panel was open before a part was: none is after it either
const page = {
  /** Small choices that this browser keeps: get(name), set(name, text). */
  store,
  /** Whether a body is shown now; the sketch being changed, by its id; the browser again. */
  sketchState: () => (sketcher?.on ? sketcher.state : null), shown: b => shown(b), showBody(key) { const alone = isolate; isolate = null; if (alone) for (const b of state.bodies) hidden.set(b.key, alone.has(b.key)); hidden.set(key, true); relook(); renderPane(); }, sketchOpen: () => (sketcher?.on ? String(sketcher.editing ?? "") : ""), browser: () => renderTree(),
  /** Whether any construction is shown; with `on` they are all shown or hidden. */
  constructs(on) { const all = constructed(); if (on != null) { for (const c of all) on ? hiddenConstructed.delete(c.id) : hiddenConstructed.add(c.id); showConstructed(); renderTree(); } return all.some(c => !hiddenConstructed.has(c.id)); },
  /** The steps the History bar shows: `only` a component's, how many stand before a place, the place of one. */
  history: { get only() { return bar.only; }, show(only) { bar.only = only; fillBar(); if (only != null && bar.left && !bar.row?.length) bar.unlisted = true; renderHistory(); }, slot, place: placeOf, shows: i => !bar.row || bar.row.includes(i) },
  get state() { return state; }, view, el, icon: ico, say: note, fail,
  /** Draw every body in a colour of its own kind, b => [r, g, b]; null: as they are. */
  colour(to) { coloured = to; relook(); },
  /** How the bodies are drawn now, one for each. */
  looks,
  length: x => long(x), area: x => wide(x), volume: x => unit3(x),
  /** Lets a part draw over the view, also while it is closed: (g, w, h, camera). */
  over(draw) { if (sketcher) (sketcher.over ||= []).push(draw); return () => sketcher?.redraw(); },
  button: (textContent, onclick, main) => el("button", { className: main ? "primary" : "second", textContent, onclick }),
  field: (text, value, given, dim) => {
    const id = "p-" + text.toLowerCase().replace(/\W+/g, "-"), x = el("input", { type: "text", id, value, spellcheck: false, oninput: () => given(x.value.trim()) });
    if (/^-?[\d.]/.test(value)) x.dataset.sum = "";
    return el("div", { className: "field" }, el("label", { htmlFor: id, textContent: text }), x, ...(dim ? [el("p", { className: "dim", textContent: dim })] : []));
  },
  call: (call, ...args) => askPart({ as: "question", call, args }),
  numbers: (call, ...args) => askPart({ as: "numbers", call, args }),
  change(text, call, ...args) { fresh = false; endTrial(true); asked++; busy(text); return askPart({ as: "change", call, args }); },
  bytes: (call, files, ...more) => askPart({ as: "bytes", call, files, more }),
  /** The same for a call that takes files. */
  changeWith(text, call, files, ...args) { fresh = false; endTrial(true); asked++; busy(text); return askPart({ as: "change", call, files, args }); },
  /** The design as it was after the last change, { name, bytes }, or null. */
  kept: () => worker.kept(),
  openBytes(bytes, name, from) { reference = null; sample = null; openBytes(bytes, name, from); },
  /** Opens the bodies of a STEP file's text as a design of their own; `file` is what they came from. */
  openStep(text, file, name) { page.openBytes(new TextEncoder().encode(JSON.stringify(stepDesign(text, file, name))).buffer, name); },
  /** A text of the engine as a file. */
  save: (text, name) => download(typeof text === "string" ? new TextEncoder().encode(text) : text, name),
  /** The bytes of a file that the export puts in the memory. */
  taken: (call, ...args) => askPart({ as: "taken", call, args }),
  get picked() { return selected; }, get step() { return selectedFeature; },
  file(text, ending, call, ...args) { asked++; busy(text); return askPart({ as: "file", ending, call, args }).catch(e => { asked = Math.max(0, asked - 1); busy(); throw e; }); },
  helper,
  preview: (call, ...args) => new Promise(done => { if (call) return trial({ call, args }, (text, made) => done(made ? "" : text)); endTrial(); done(""); }),
  open(p) { if (tool) endTool(); if (!part) bare = !tab && innerWidth < 560; if (part && part !== p) page.close(); part = p; selected = selectedFeature = null; tab ||= "about"; view?.setLooks(looks()); syncPicked(); renderTools(); renderPane(); },
  close() { if (!part) return; const p = part; part = null; page.cover(); page.mark({}); endTrial(); p.closed?.(); tab = bare ? null : tab || "about"; renderTools(); renderPane(); },
  redraw() { renderTools(); if (parts.some(p => p.tree)) renderTree(); if (part) renderPane(); },
  tool: startTool, give: items => giveChosen(items), roll: goTo, part: name => parts.find(p => p.name === name),
  pick(i = selectedFeature) { if (i != null) pickFeature(i); drawChips(); },
  cover(node) { $("#cover").replaceChildren(...(node ? [node] : [])); $("#cover").hidden = !node; },
  get section() { return planes || (cut ? view.cuts : []); },
  set section(to) { cut = null; planes = to?.length ? to : null; showCut(); renderNav(); },
  mark({ edges = [], spots = [], lines = [], tints = [] }) { view?.mark(edges); if (lines.length || tints.length || view?.drawn) view.draw({ lines, tints }); if (sketcher) { sketcher.spots = spots; sketcher.redraw(); } },
};
let partCalls = 0;
function askPart(message) {
  return new Promise((done, not) => { const id = "part" + ++partCalls; answers.set(id, [done, not]); worker.postMessage({ type: "part", id, ...message }); });
}
/** Another engine beside the first, for work that takes long: the page stays free meanwhile, and it can be ended. */
function helper() {
  let w = new Worker("worker.js", { type: "module" }), n = 0;
  const waits = new Map();
  const end = (why = "It was stopped.") => { w?.terminate(); w = null; for (const [, not] of waits.values()) not(new Error(why)); waits.clear(); };
  const send = (message, transfer = []) => new Promise((done, not) => { if (!w) return not(new Error("It was stopped.")); waits.set(++n, [done, not]); w.postMessage({ type: "part", id: n, ...message }, transfer); });
  w.onerror = e => end("The second engine did not start: " + (e.message || "the browser gave no reason"));
  w.onmessage = ({ data }) => {
    if (data.type === "file") return download(data.bytes, data.name);
    const wait = data.type === "part" && waits.get(data.id);
    if (!wait) return;
    waits.delete(data.id);
    data.error ? wait[1](new Error(data.error)) : wait[0](data.value);
  };
  return {
    get ended() { return !w; }, end: () => end(),
    call: (call, ...args) => send({ as: "question", call, args }),
    bytes: (call, files, ...more) => send({ as: "bytes", call, files, more }),
    made: (call, files, ...more) => send({ as: "made", call, files, more }),
    file: (ending, name, call, ...args) => send({ as: "file", ending, name, call, args }),
    /** Bring the design as it is now to the export `call`, which gets the length of its file. */
    design: async call => { const bytes = await askPart({ as: "design" }); return send({ as: "bytes", call, files: [bytes] }); },
  };
}
const parts = PARTS.map(make => { const p = make(page); addIcons(p.icons || {}); return p; });
/** What a click of the view was on, for a part. */
let lettered = null;
/** The font for text, loaded when it is first wanted. */
if (sketcher) sketcher.needs = kind => {
  if (kind === "profile") return askSizes(() => { keepSize(sketcher.sizes); renderPane(); }), keepSize(sketcher.sizes);
  if (kind !== "text" && kind !== "drawing" || lettered) return;
  lettered = fetch("fonts/liberation-sans/LiberationSans-Regular.ttf").then(r => { if (!r.ok) throw new Error(`the server answered ${r.status}`); return r.arrayBuffer(); })
    .then(file => page.bytes("sketch_font", [new Uint8Array(file)])).then(() => { sketcher.want = ""; sketcher.preview(); })
    .catch(e => { lettered = null; sketcher.error = `The letters could not be loaded: ${e.message || e}`; renderPane(); });
};
if (sketcher) sketcher.bodyAt = (x, y) => {
  const h = hitAt(x, y), key = h.body != null && state.bodies[h.body].key;
  return h.edge != null ? { body: key, edge: h.edge } : h.face != null && h.point ? { body: key, face: h.face, point: h.point } : null;
};
function hitAt(x, y) {
  const e = view.pickEdge(x, y, 6, true), p = view.pick(x, y), body = p?.body ?? e?.body;
  return body == null ? { x, y } : { x, y, body, name: state.bodies[body].name, face: p?.face, edge: e && e.body === body ? e.edge : undefined, point: view.hit(x, y, body) };
}

// ---------------------------------------------------------------- finding a command by its name
/** All that can be done now, as [icon, name, what it does, doing it]. */
function commands() {
  const tools = ["sketch", "extrude", "revolve", ...ALONG[2], "measure", ...MENUS.flatMap(m => m[2])].map(k => [k, TOOLS[k].title, TOOLS[k].tip, () => startTool(k)]);
  const seen = [["Show all bodies", "Those that are hidden too", () => showBodies(true)], ["Swap shown and hidden", "Hide what is shown, and show what is hidden", () => showBodies()], ["Fit the view", "All of the design, or what is selected (F)", () => view.fit(selected ? new Set([indexOf(selected.body)]) : undefined)], ["Home view", "From a corner, or where the design says (H)", goHome], ...AXES.map(([name]) => [name[0].toUpperCase() + name.slice(1) + " view", "Look at the design from this side", () => view.look(name)]), ["Look straight at the face", "Square to the flat face that is selected (N)", straight], ...[["persp", "Perspective"], ["wire", "Wireframe"], ["edges", "Edges"], ["grid", "Grid"], ["cut", "Section"]].map(([id, name]) => [name, "On or off in the view", () => $("#n-" + id).click()])];
  const file = [["open", "Open", "A design, a STEP file or an STL mesh of this computer (Ctrl+O)", () => $("#file").click()], ["samples", "Designs", "Designs from the SolidCraft project", samples]];
  if (!state) return file;
  const out = [["export", "STEP", "The exact shapes, for other CAD programs", () => exportAs("step")], ["export", "STL", "Triangles only, for 3D printing", () => exportAs("stl")], ...(state?.bodies.some(b => b.printFace != null) ? [["export", "STL, laid to print", "Each body on the face it is printed on", () => exportAs("stl laid")], ["export", "3MF, laid to print", "The same with names and colours", () => exportAs("3mf laid")]] : []), ["export", "3MF", "For 3D printing, with names and colours", () => exportAs("3mf")], ["export", "OBJ", "Triangles with the names of the bodies", () => exportAs("obj")], ...parts.flatMap(p => p.exports?.() || [])].map(([i, name, tip, act]) => [i, "Export " + name, tip, act]);
  return [...tools, ...partMenus().flatMap(([, own]) => own.flatMap(m => m.items())), ...file, ["save", "Save copy", "The design as a file SolidCraft opens (Ctrl+S)", () => save()], ...(state.canUndo ? [["undo", "Undo", "Take the last change back (Ctrl+Z)", () => step("undo")]] : []), ...(state.canRedo ? [["redo", "Redo", "Make it again (Ctrl+Shift+Z)", () => step("redo")]] : []), ["fold", "Collapse the browser", "Only the design's own row", () => { open.clear(); renderTree(); }], ["fold", "Expand the browser", "All components with their bodies", () => { open.add("root"); for (const c of state.components) open.add(c.id); renderTree(); }], ["fold", "Expand what is shown", "The components of which something is shown; the others are folded", () => { open.clear(); open.add("root"); for (const b of state.bodies) if (shown(b)) for (let id = b.component, n = 0; id && n < 99; n++) { open.add(id); id = state.components.find(c => c.id === id)?.parent; } renderTree(); }], ["params", "Parameters", "The design's numbers by their names", () => { page.close(); tab = "params"; renderPane(); renderTools(); }], ...out, ...(view ? seen.map(([name, tip, act]) => ["home", name, tip, act]) : [])];
}
/** A window to type a part of a command's name in. */
function palette() {
  const d = $("#dialog"), all = commands(), list = el("ul", { id: "found", role: "listbox", style: "list-style:none;margin:8px 0 0;padding:0;max-height:50vh;overflow:auto" });
  let now = [], on = 0;
  const run = i => { const c = now[i]; if (c) { d.close(); c[3](); } };
  const show = () => {
    const words = x.value.toLowerCase().split(/\s+/).filter(Boolean), rank = ([, name, tip]) => { const n = name.toLowerCase(); return !words.length ? 1 : words.every(w => n.split(/\s+/).some(m => m.startsWith(w))) ? 3 : words.every(w => n.includes(w)) ? 2 : words.every(w => (n + " " + tip.toLowerCase()).includes(w)) ? 1 : 0; };
    now = all.map(c => [c, rank(c)]).filter(([, r]) => r).sort((a, b) => b[1] - a[1]).map(([c]) => c);
    list.replaceChildren(...now.map(([, name, tip], i) => { const r = el("li", { role: "option", id: "found-" + i, onclick: () => run(i) }, el("b", { textContent: name }), el("span", { className: "dim", textContent: "  " + tip })); r.style.cssText = `padding:5px 8px;border-radius:5px;cursor:pointer;${i === on ? "background:var(--accent);color:#fff" : ""}`; if (i === on) r.lastChild.style.color = "inherit"; r.setAttribute("aria-selected", i === on); return r; }), ...(now.length ? [] : [el("li", { className: "dim", textContent: "No command is called that." })]));
    x.setAttribute("aria-activedescendant", now.length ? "found-" + on : "");
    list.children[on]?.scrollIntoView({ block: "nearest" });
  };
  const x = el("input", { type: "search", id: "palette", placeholder: "What to do", autocomplete: "off", spellcheck: false, oninput: () => { on = 0; show(); }, onkeydown: e => { const go = { ArrowDown: 1, ArrowUp: -1 }[e.key]; if (go && now.length) { e.preventDefault(); on = (on + go + now.length) % now.length; show(); } if (e.key === "Enter") { e.preventDefault(); run(on); } } });
  x.setAttribute("aria-label", "Search commands"); x.setAttribute("role", "combobox"); x.setAttribute("aria-controls", "found"); x.setAttribute("aria-expanded", "true"); x.style.width = "min(520px, 80vw)";
  d.replaceChildren(el("h2", { textContent: "Search commands" }), x, list);
  show();
  if (!d.open) d.showModal();
  x.focus();
}
/** Show or hide the body that is selected. */
function toggleSelected() {
  const b = selected && state.bodies[indexOf(selected.body)];
  if (!b) return note("Click a body first, then press V to hide or show it.");
  isolate = null; hidden.set(b.key, !shown(b)); relook(); renderPane();
}
// The look of one body, taken for others: its name, colour, opacity and shine.
let heldLook = null;
function copyLook() {
  const b = selected && state.bodies[indexOf(selected.body)];
  if (!b) return note("Click a body first, to take its colour.");
  page.call("look_of", b.name).then(got => {
    if (got.error) return note(got.error);
    heldLook = got.look;
    note(`The look of ${b.name} is held for others.`);
    renderPane();
  }, e => note(e.message));
}
function pasteLook() {
  const b = selected && state.bodies[indexOf(selected.body)];
  if (!heldLook || !b) return note(heldLook ? "Click a body first, to give it the colour." : "Take the colour of a body first.");
  page.change("Colouring", "give_look", JSON.stringify({ body: b.name, look: heldLook })).catch(e => note(e.message));
}

// ---------------------------------------------------------------- the rest
// The toolbar is laid out anew when another number of its menus finds room.
const room = () => [1280, 1240 + 95 * partMenus().filter(([title]) => !TOOL_MENUS.includes(title)).length, 1720].filter(w => innerWidth >= w).length;
let roomy = 0;
addEventListener("resize", () => { if (roomy !== room()) { roomy = room(); renderTools(); } });
$("#menu").addEventListener("keydown", e => {
  const go = { ArrowDown: "nextSibling", ArrowUp: "previousSibling" }[e.key];
  if (go) { document.activeElement[go]?.focus(); e.preventDefault(); }
  e.stopPropagation();
});
addEventListener("keydown", e => {
  if (e.target.matches("input,textarea,select") || $("#dialog").open) return;
  const mod = e.ctrlKey || e.metaKey, k = e.key.toLowerCase();
  if (sketcher?.on) {
    const does = mod ? (k === "z" ? () => sketcher.step(!e.shiftKey) : k === "s" ? () => {} : k === "c" && !getSelection().toString() ? () => sketcher.copy() : k === "x" ? () => sketcher.cut() : k === "a" ? () => sketcher.all() : k === "v" ? () => sketcher.paste(true) : null) : k === "escape" ? () => sketcher.escape() : k === "delete" || k === "backspace" ? () => sketcher.remove() : k === "x" ? () => sketcher.construction() : k === "f" ? () => sketcher.face() : k === "enter" ? () => sketcher.enter() : e.altKey ? null : /^[\d.]$/.test(k) ? (x => x && (() => { x.value = k; x.dispatchEvent(new Event("input")); x.focus(); }))(document.querySelector("#pane .field input[id^=k-]")) : ((t => t && (() => sketcher.use(t[0])))(Object.entries(SKETCH_TOOLS).find(([, t]) => t.key === k)));
    if (does && !(k === "enter" && e.target.matches("button"))) { e.preventDefault(); does(); }
    return;
  }
  if (part?.key?.(k, mod, e)) return e.preventDefault();
  if (mod && k === "z") { e.preventDefault(); return step(e.shiftKey ? "redo" : "undo"); }
  if (mod && k === "o") { e.preventDefault(); return $("#file").click(); }
  if (mod && k === "s") { e.preventDefault(); return state && save(); }
  if (mod && e.altKey && state && !tool && (e.code === "KeyC" || e.code === "KeyV")) { e.preventDefault(); return e.code === "KeyC" ? copyLook() : pasteLook(); }
  if (!mod && !e.altKey && k === "s") { e.preventDefault(); return palette(); }
  if (!mod && !e.altKey && e.shiftKey && k === "r") { e.preventDefault(); return state && (lastTool ? startTool(lastTool) : note("There is no command to repeat yet.")); }
  if (mod || e.altKey || !view) return;
  if ((k === "delete" || k === "backspace") && !tool && selectedFeature != null && state?.features[selectedFeature]) { e.preventDefault(); return deleteStep(selectedFeature); }
  const act = { f: () => view.fit(selected ? new Set([indexOf(selected.body)]) : undefined), h: goHome, escape: () => { if (view.dragging) return page.part("shown")?.free(); if (part) return part.back?.() || page.close(); if (tool) return endTool(); isolate = null; select(null); relook(); }, p: () => $("#n-persp").click(), w: () => $("#n-wire").click(), e: () => $("#n-edges").click(), g: () => $("#n-grid").click(), x: () => $("#n-cut").click(), n: () => view && straight(), v: () => state && toggleSelected(), m: () => state && (tool?.kind === "measure" ? endTool() : startTool("measure")), " ": () => state && (playing ? stop(true) : play()) }[k];
  if (act) { e.preventDefault(); act(); }
});
$("#file").onchange = e => { openFile(e.target.files[0]); e.target.value = ""; };
$("#find").oninput = renderTree;
$("#fold").append(ico("fold"));
$("#fold").onclick = () => $("#browser").classList.toggle("folded");
function setTheme(t) { document.documentElement.dataset.theme = t; store.set("theme", t); if (view) { view.theme = t; view.redraw(); for (const p of parts) p.themed?.(); } }
$("#theme").append(ico("sun"));
$("#theme").onclick = () => setTheme(document.documentElement.dataset.theme === "dark" ? "light" : "dark");
$("#about").append(ico("info"));
$("#about").onclick = () => {
  const d = $("#dialog"), link = (href, textContent) => el("a", { href, textContent, target: "_blank", rel: "noopener", style: "color:var(--accent)" });
  d.replaceChildren(el("h2", { textContent: "SolidCraft in MoonBit" }),
    el("p", {}, "A port of the modelling side of ", link("https://github.com/tangency-labs/solidcraft", "SolidCraft"), ", an open source CAD program in Rust, to MoonBit. It opens SolidCraft's own design files, works out their sketches and parameters, and builds the bodies in this browser. It is a separate project, not made by SolidCraft's authors."),
    el("p", { textContent: "What it cannot build it marks with “!” in the browser and lists under Details, and never draws a guess." }),
    el("p", {}, "The SELENE rover is by 0xlillith; its showcase version is by Mateusz Sych (SychPL). The other samples are by SolidCraft's contributors. All are under the MIT or Apache 2.0 licence."),
    el("p", { textContent: "Designs never leave this computer. Changes you haven't saved as a file are kept in this browser for 30 days." }),
    el("p", { className: "dim", textContent: "Drag to turn, right-drag or Shift-drag to move, scroll to zoom, click to select, double-click to zoom to a body." }),
    el("div", { className: "end" }, el("button", { className: "primary", textContent: "OK", onclick: () => d.close() })));
  d.showModal();
};
let over = 0;
addEventListener("dragenter", e => { e.preventDefault(); over++; $("#drop").hidden = false; });
addEventListener("dragleave", () => { if (--over <= 0) { over = 0; $("#drop").hidden = true; } });
addEventListener("dragover", e => e.preventDefault());
addEventListener("drop", e => { e.preventDefault(); over = 0; $("#drop").hidden = true; openFile(e.dataTransfer.files[0]); });
if (innerWidth < 820) { $("#browser").classList.add("folded"); if (innerWidth < 560) tab = null; }
setTheme(store.get("theme") === "light" ? "light" : "dark");
renderTools(); renderHistory(); renderPane();
openSample(SAMPLES[1]);
window.demo = { view, get state() { return state; } };
