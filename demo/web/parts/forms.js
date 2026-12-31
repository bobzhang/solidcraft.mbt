// Forms: a freeform body is shaped by pulling the points, edges and faces of a coarse net, beside the design
// and with a history of its own. The engine's side is "form" and "form_drawn" in demo/engine/forms.mbt.
import { V } from "../camera.js";
import { netOf, connected, between, loop, pointsOf, rimOf, exists, readDrawn, under, numbers } from "./form_net.js";

const AMBER = [240, 160, 40], ICE = [120, 180, 255], GREY = [150, 155, 165];
const KINDS = [["box", "Box"], ["cylinder", "Cylinder"], ["quadball", "Quadball"], ["sphere", "Sphere"], ["pipe", "Pipe"], ["face", "Plane"], ["torus", "Torus"], ["tube", "Tube"]];
const PICKS = [["all", "All", "vef"], ["v", "Points", "v"], ["e", "Edges", "e"], ["f", "Faces", "f"]];
const WAYS = [["view", "With the pointer"], ["0", "Along X"], ["1", "Along Y"], ["2", "Along Z"]];
const WORLD = [[1, 0, 0], [0, 1, 0], [0, 0, 1]], INK = ["#e05050", "#3fae4c", "#4a78f0"];
// Which of its numbers a kind has: its dimensions, segments and radii, by their places.
const HAS = {
  box: [[[0, "X"], [1, "Y"], [2, "Z"]], [[0, "X"], [1, "Y"], [2, "Z"]], []], face: [[[0, "X"], [1, "Y"]], [[0, "X"], [1, "Y"]], []],
  quadball: [[[0, "Diameter"]], [[0, "Subdivisions"]], []], sphere: [[[0, "Diameter"]], [[0, "Longitude"], [1, "Latitude"]], []],
  cylinder: [[[0, "Diameter"], [2, "Height"]], [[0, "Around"], [1, "Height"]], []],
  torus: [[], [[0, "Around the ring"], [1, "Around the tube"]], [[0, "Major radius"], [1, "Minor radius"]]],
  tube: [[[2, "Height"]], [[0, "Around"], [1, "Height"]], [[0, "Outer radius"], [1, "Inner radius"]]],
};
HAS.pipe = HAS.cylinder; HAS.plane = HAS.face;

export default page => {
  const { el } = page;
  let on = false, form = null, drawn = null, net = null, picked = new Set(), anchor = null, hover = null, kinds = "all", kind = "box", why = "", said = "";
  let mode = "move", way = "view", frame = "world", cage = false, dots = true, alone = false, soft = false, radius = "20 mm", falloff = 0, step = "", pivot = null, setting = false, boxing = false, box = null;
  let card = null, checked = null, leaving = false, beside = new Map(), sizes = null, typed = { move: ["0", "0", "0"], turn: ["0", "0", "0"], scale: ["1", "1", "1"] };
  const open = new Set(["tools"]);
  const p = (textContent, className = "dim", id = "") => el("p", { className, id, textContent });
  const ask = o => page.call("form", JSON.stringify(o)).catch(e => ({ error: e.message }));
  /** What a tool works on: while its card is open, all as it was before the preview. */
  const now = () => card?.from || { form, drawn, net, picked };
  const listed = () => { const out = { vertices: [], edges: [], faces: [] }; for (const k of now().picked) k[0] === "v" ? out.vertices.push(...numbers(k)) : k[0] === "e" ? out.edges.push(numbers(k)) : out.faces.push(...numbers(k)); return out; };
  const softly = () => (soft ? { soft: { radius, falloff } } : {});
  const unit = () => page.state?.unitSize || 1;

  // ------------------------------------------------------------ what is shown
  async function fetch() {
    try { await draw(); return true; } catch (e) { why = e.message; return false; }
  }
  async function draw() {
    const all = await page.numbers("form_drawn", -1);
    drawn = form?.active ? readDrawn(all) : null;
    for (const id of beside.keys()) if (!form?.parts?.some(q => q.id === id)) beside.delete(id);
    for (const q of form?.parts || []) if (!beside.has(q.id)) { const one = readDrawn(await page.numbers("form_drawn", q.id)); if (one) beside.set(q.id, one.mesh); }
  }
  function show() {
    const { view } = page;
    if (!view) return;
    if (!on || !form || !drawn) { if (view.base) view.setTrial(null); return page.mark({}); }
    const own = view.base?.meshes || view.meshes, meshes = new Map(own), looks = page.looks().map(l => (alone ? { ...l, shown: false } : { ...l, picked: false })), first = looks.length;
    meshes.set(first, drawn.mesh); looks.push({ color: [176, 186, 204], opacity: 1, shown: true, picked: false, sheet: true });
    [...beside.values()].forEach((m, i) => { meshes.set(first + 1 + i, m); looks.push({ color: GREY, opacity: 1, shown: true, picked: false, sheet: true }); });
    view.setTrial(meshes, looks);
    marks();
  }
  /** What is picked, on top of it. */
  function marks() {
    if (!on || !form || !drawn) return page.mark({});
    const lines = [], places = [], glow = [], { positions: P, triangles: T, faces: F } = drawn.mesh, faces = new Set([...picked].filter(k => k[0] === "f").map(k => numbers(k)[0])), warm = hover?.[0] === "f" && !picked.has(hover) ? numbers(hover)[0] : -1;
    if (faces.size || warm >= 0) for (let k = 0; k < T.length; k++) { const to = faces.has(F[T[k]]) ? places : F[T[k]] === warm ? glow : null; to?.push([P[T[k] * 3], P[T[k] * 3 + 1], P[T[k] * 3 + 2]]); }
    for (const k of picked) if (k[0] === "e") { const points = drawn.curves.get(k); if (points?.length) lines.push({ points, color: AMBER, width: 4, over: true }); }
    if (hover?.[0] === "e" && !picked.has(hover)) { const points = now().drawn.curves.get(hover); if (points?.length) lines.push({ points, color: ICE, width: 3, over: true }); }
    if (cage) for (const k of net.beside.keys()) { const [a, b] = numbers(k); lines.push({ points: [drawn.net[a], drawn.net[b]], color: AMBER, width: 1.2, over: true }); }
    page.mark({ lines, tints: [...(places.length ? [{ places, color: AMBER }] : []), ...(glow.length ? [{ places: glow, color: ICE }] : [])] });
    again();
  }
  /** The points where they are drawn: on the surface, or those of the net while that is shown. */
  const places = () => (cage ? drawn.net : drawn.on);
  let seen = null;
  /** Which points nothing hides, for the camera as it is. */
  function visible(cam, w, h) {
    const key = [form.revision, form.levels, cage, w, h, ...cam.target, ...cam.back(), cam.halfHeight()].join();
    if (seen?.key === key) return seen.set;
    const set = new Set(net.points);
    if (!cage && net.at.size * drawn.mesh.triangles.length < 6e6 && page.view.canvas) {
      const r = page.view.canvas.getBoundingClientRect(), back = cam.back(), hair = 0.01 * V.len(V.sub(drawn.mesh.max, drawn.mesh.min)) + 1e-6;
      for (const i of [...set]) { const at = drawn.on[i], [x, y] = cam.toScreen(at, r.width, r.height), hit = page.view.through(x + r.left, y + r.top, drawn.mesh); if (hit && V.dot(at, back) < V.dot(hit.point, back) - hair) set.delete(i); }
    }
    seen = { key, set };
    return set;
  }
  let follow = null;
  const again = page.over((g, w, h, cam) => {
    if (!on || !form || !drawn || !net) return;
    const at = places(), chosen = new Set(pointsOf(net, picked)), frozen = new Set(form.frozen), can = PICKS.find(k => k[0] === kinds)[2].includes("v"), show = visible(cam, w, h), dark = "#1b1f27";
    for (const i of net.points) {
      const full = picked.has("v" + i), part = full || chosen.has(i), warm = hover === "v" + i;
      if (!(full || warm || frozen.has(i) || (dots && can && show.has(i)) || (part && show.has(i)))) continue;
      const [x, y] = cam.toScreen(at[i], w, h), weight = follow?.get(i);
      g.beginPath();
      if (frozen.has(i)) g.rect(x - 4, y - 4, 8, 8); else g.arc(x, y, full || warm ? 5.5 : 3.6, 0, 7);
      g.fillStyle = frozen.has(i) ? "#6fb0ff" : full || part ? "#ffa53a" : warm ? "#bfe0ff" : "#f4f6fa"; g.fill();
      g.strokeStyle = dark; g.lineWidth = 1; g.stroke();
      if (weight > 0 && weight < 1) { g.beginPath(); g.arc(x, y, 4 + 5 * weight, 0, 7); g.strokeStyle = "#ffa53a"; g.lineWidth = 1.6; g.stroke(); }
    }
    if (form.symmetry) mirror(g, w, h, cam);
    // The places of a chain of edges, in their order.
    (card?.values.places || []).forEach((q, i) => { const [x, y] = cam.toScreen(q.at, w, h); g.beginPath(); g.arc(x, y, 5, 0, 7); g.fillStyle = "#ffa53a"; g.fill(); g.strokeStyle = dark; g.lineWidth = 1; g.stroke(); g.fillStyle = "#ffd9a0"; g.font = "11px sans-serif"; g.fillText(String(i + 1), x + 8, y - 6); });
    const hands = handles(cam, w, h);
    if (hands) for (const n of hands.list) {
      g.strokeStyle = g.fillStyle = n.ink; g.lineWidth = hot === n.name ? 4 : 2.6;
      if (n.ring) { g.beginPath(); n.ring.forEach(([x, y], i) => (i ? g.lineTo(x, y) : g.moveTo(x, y))); g.closePath(); g.stroke(); continue; }
      const [x0, y0] = hands.at, [x, y] = n.end, l = Math.hypot(x - x0, y - y0) || 1, u = (x - x0) / l, v = (y - y0) / l;
      if (n.name !== "all") { g.beginPath(); g.moveTo(x0 + u * 9, y0 + v * 9); g.lineTo(x, y); g.stroke(); }
      g.beginPath();
      if (mode === "scale") g.rect(x - 5, y - 5, 10, 10); else { g.moveTo(x + u * 11, y + v * 11); g.lineTo(x - v * 5.5, y + u * 5.5); g.lineTo(x + v * 5.5, y - u * 5.5); g.closePath(); }
      g.fill();
    }
    if (box) { g.setLineDash(box[2] < box[0] ? [5, 4] : []); g.strokeStyle = "#ff9d2e"; g.fillStyle = "#ff9d2e1c"; g.lineWidth = 1; g.beginPath(); g.rect(box[0], box[1], box[2] - box[0], box[3] - box[1]); g.fill(); g.stroke(); g.setLineDash([]); }
  });
  /** The plane or the axis of the symmetry. */
  function mirror(g, w, h, cam) {
    const { plane, axis } = form.symmetry, { min, max } = drawn.mesh, size = V.len(V.sub(max, min)) * 0.6, to = q => cam.toScreen(q, w, h);
    g.strokeStyle = "#b48cff"; g.lineWidth = 1.4; g.setLineDash([7, 5]); g.beginPath();
    if (axis) { const [at, d] = axis; g.moveTo(...to(V.sub(at, V.mul(d, size)))); g.lineTo(...to(V.add(at, V.mul(d, size)))); }
    else if (plane) { const [at, n] = plane, u = V.unit(V.cross(n, Math.abs(n[2]) < 0.9 ? [0, 0, 1] : [1, 0, 0])), v = V.cross(n, u); [[1, 1], [-1, 1], [-1, -1], [1, -1]].forEach(([a, b], i) => g[i ? "lineTo" : "moveTo"](...to(V.add(at, V.add(V.mul(u, a * size), V.mul(v, b * size)))))); g.closePath(); }
    g.stroke(); g.setLineDash([]);
  }

  // ------------------------------------------------------------ the handles
  const chosenPoints = () => pointsOf(net, picked).filter(i => !net.fixed.has(i));
  const centre = () => { if (pivot) return pivot; const ids = chosenPoints(), at = places(); return ids.length ? V.mul(ids.reduce((s, i) => V.add(s, at[i]), [0, 0, 0]), 1 / ids.length) : null; };
  /** Three directions square to each other: the world's, the view's, or those of what is picked. */
  function axes() {
    if (frame === "view") return page.view.cam.basis();
    const { drawn, net, picked } = now();
    if (frame !== "own" || !picked.size) return WORLD;
    const at = drawn.on, faces = new Set();
    for (const k of picked) if (k[0] === "f") faces.add(numbers(k)[0]);
    if (!faces.size) for (const k of picked) for (const f of k[0] === "e" ? net.beside.get(k) || [] : net.faces.keys()) if (k[0] === "e" || net.faces[f].includes(numbers(k)[0])) faces.add(f);
    let n = [0, 0, 0];
    for (const f of faces) { const c = net.faces[f]; c.forEach((a, i) => { n = V.add(n, V.cross(at[a], at[c[(i + 1) % c.length]])); }); }
    const l = V.len(n); if (l < 1e-9) return WORLD;
    n = V.mul(n, 1 / l);
    const edge = [...picked].find(k => k[0] === "e"), [a, b] = edge ? numbers(edge) : net.faces[[...faces][0]], x = V.sub(at[b], at[a]), flat = V.sub(x, V.mul(n, V.dot(x, n)));
    if (V.len(flat) < 1e-9) return WORLD;
    const u = V.unit(flat); return [u, V.cross(n, u), n];
  }
  let hot = "";
  function handles(cam, w, h) {
    if (card || !drawn || !picked.size) return null;
    const c = centre(); if (!c) return null;
    const at = cam.toScreen(c, w, h), [r] = cam.basis(), one = cam.toScreen(V.add(c, r), w, h), scale = Math.hypot(one[0] - at[0], one[1] - at[1]) || 1, long = 74 / scale, back = cam.back(), dirs = axes(), list = [];
    dirs.forEach((d, i) => {
      if (mode === "turn") { const u = dirs[(i + 1) % 3], v = dirs[(i + 2) % 3]; if (Math.abs(V.dot(d, back)) < 0.12) return; list.push({ name: String(i), d, ink: INK[i], ring: Array.from({ length: 48 }, (_, k) => cam.toScreen(V.add(c, V.add(V.mul(u, long * Math.cos((k * Math.PI) / 24)), V.mul(v, long * Math.sin((k * Math.PI) / 24)))), w, h)) }); return; }
      const end = cam.toScreen(V.add(c, V.mul(d, long)), w, h); if (Math.hypot(end[0] - at[0], end[1] - at[1]) < 14) return;
      list.push({ name: String(i), d, ink: INK[i], end });
    });
    if (mode === "scale") list.push({ name: "all", ink: "#e8ecf4", end: at });
    return { c, at, long, dirs, list };
  }
  function handleAt(x, y) {
    const r = page.view.canvas.getBoundingClientRect(), hands = handles(page.view.cam, r.width, r.height), px = x - r.left, py = y - r.top;
    if (!hands) return null;
    let best = null;
    const near = (a, b) => { const dx = b[0] - a[0], dy = b[1] - a[1], l = dx * dx + dy * dy, t = l ? Math.min(Math.max(((px - a[0]) * dx + (py - a[1]) * dy) / l, 0), 1) : 0; return Math.hypot(a[0] + dx * t - px, a[1] + dy * t - py); };
    for (const n of hands.list) {
      const far = n.ring ? Math.min(...n.ring.map((q, i) => near(q, n.ring[(i + 1) % n.ring.length]))) : n.name === "all" ? near(n.end, n.end) - 2 : (() => { const [x0, y0] = hands.at, l = Math.hypot(n.end[0] - x0, n.end[1] - y0), u = (n.end[0] - x0) / l, v = (n.end[1] - y0) / l; return near([x0 + u * 16, y0 + v * 16], [n.end[0] + u * 11, n.end[1] + v * 11]); })();
      if (far <= 7 && (!best || far < best.far)) best = { ...n, far, c: hands.c, long: hands.long, dirs: hands.dirs, at: hands.at };
    }
    return best;
  }

  // ------------------------------------------------------------ a drag
  let sending = null, wanted = null, held = false, taken = false;
  /** The newest place wins: while the engine works on one, those between are left out. */
  function send(what) {
    wanted = what;
    sending ||= (async () => {
      while (wanted) {
        const now = wanted; wanted = null;
        if (!held) { const r = await ask({ do: "hold", ...listed(), ...now.hold }); if (r.error) { why = r.error; wanted = null; break; } held = true; }
        const r = await ask({ do: "pull", ...now.by });
        why = r.error || ""; if (r.error) continue;
        taken = true;
        if (r.active) take(r);
        await fetch(); show(); tell();
      }
      sending = null; tell();
    })();
  }
  async function done(keep) {
    await sending;
    if (held) { const r = await ask({ do: keep ? "drop" : "leave" }); if (!r.error) take(r); }
    const edges = held && taken && keep === "extruded" && form.extruded.length ? form.extruded.map(([a, b]) => (a < b ? `e${a}-${b}` : `e${b}-${a}`)) : null;
    if (edges) picked = new Set(edges);
    const worked = held && taken;
    held = taken = false; moved = "";
    if (await fetch() && worked) remember(); weigh(); show(); page.redraw();
  }
  let moved = "";
  const snapped = (d, dirs) => { const s = Number(step.trim().replace(",", ".")) * unit(); return s > 0 ? dirs.reduce((sum, a) => V.add(sum, V.mul(a, Math.round(V.dot(d, a) / s) * s)), [0, 0, 0]) : d; };
  const far = d => page.length(V.len(d));
  function dragOf(start, extrude, handle) {
    const cam = page.view.cam, back = cam.back(), basis = cam.basis();
    return point => {
      let d = V.sub(point, start);
      const hold = extrude ? { extrude: true } : { net: cage, ...softly() };
      if (handle && mode === "turn") {
        // Where the pointer is on the plane of the ring.
        const r = page.view.canvas.getBoundingClientRect(), u = handle.dirs[(+handle.name + 1) % 3], v = handle.dirs[(+handle.name + 2) % 3];
        const angle = q => { const [x, y] = cam.toScreen(q, r.width, r.height), [o, way] = cam.ray(x, y, r.width, r.height), k = V.dot(V.sub(handle.c, o), handle.d) / V.dot(way, handle.d), on = V.sub(V.add(o, V.mul(way, k)), handle.c); return Math.atan2(V.dot(on, v), V.dot(on, u)); };
        let turn = angle(point) - angle(start); if (turn > Math.PI) turn -= 2 * Math.PI; if (turn < -Math.PI) turn += 2 * Math.PI;
        const by = [0, 0, 0]; by[+handle.name] = turn; moved = `Turned by ${((turn * 180) / Math.PI).toFixed(1)}°`;
        return send({ hold, by: { axes: handle.dirs, turn: by, pivot: handle.c } });
      }
      if (handle && mode === "scale") {
        const one = handle.name === "all", along = one ? V.dot(d, V.add(basis[0], basis[1])) : V.dot(d, handle.d) / Math.max(1e-3, 1 - V.dot(handle.d, back) ** 2), k = Math.max(0.001, 1 + along / handle.long);
        moved = `Scaled to ${k.toFixed(3)}`;
        return send({ hold, by: { axes: handle.dirs, scale: one ? [k, k, k] : [0, 1, 2].map(i => (i === +handle.name ? k : 1)), pivot: handle.c } });
      }
      const line = handle ? handle.d : way === "view" ? null : axes()[+way];
      if (line) { const flat = V.sub(line, V.mul(back, V.dot(line, back))), l = V.dot(flat, flat); d = l < 1e-4 ? [0, 0, 0] : V.mul(line, V.dot(d, flat) / l); d = snapped(d, [line]); } else d = snapped(d, basis.slice(0, 2));
      if (!taken && V.len(d) < 1e-9) return;
      moved = `${extrude ? "Extruded" : "Moved"} by ${far(d)}`;
      send({ hold, by: { move: d } });
    };
  }

  // ------------------------------------------------------------ picking
  const which = (x, y, only = PICKS.find(k => k[0] === kinds)[2]) => {
    if (!drawn || !net) return null;
    // A card that takes edges takes them of the net as it was before its preview.
    const from = now(), hit = under(page.view, from.drawn, from.net, x, y, only, cage ? from.drawn.net : from.drawn.on); if (!hit) return null;
    const b = page.view.pick(x, y), at = b && page.view.hit(x, y, b.body), back = page.view.cam.back();
    return at && !alone && V.dot(at, back) > V.dot(hit.at, back) + 1e-3 ? null : hit;
  };
  function choose(keys) { picked = new Set([...keys].filter(k => exists(net, k))); pivot = null; weigh(); marks(); page.redraw(); }
  /** How much the points about follow, for the picture. */
  let asks = 0;
  async function weigh() {
    const mine = ++asks;
    if (!soft || !picked.size) { follow = null; said = ""; return again(); }
    const r = await ask({ do: "soft", ...listed(), ...softly() });
    if (mine !== asks) return;
    follow = r.error ? null : new Map(r.ids.map((i, k) => [i, r.weights[k]])); said = r.error || ""; tell(); again();
  }
  const tell = () => { const a = document.querySelector("#forms-why"), b = document.querySelector("#forms-moved"); if (a) a.textContent = why || said; if (b) b.textContent = moved; };

  // ------------------------------------------------------------ not to be lost
  // The Form as it was after the last change, and one that was worked on beside the design before.
  let last = "", before_ = "", turn = 0, tries = 0;
  async function remember() {
    const mine = ++turn, r = form?.worked ? await ask({ do: "kept" }) : null;
    if (mine !== turn || r?.error) return;
    last = r ? JSON.stringify(r) : ""; tries = 0; page.beside?.(last);
  }
  /** Bring back a Form that was kept; `text` says why it had gone. */
  async function restore(kept, text) {
    const r = await ask({ do: "restore", kept: JSON.parse(kept) });
    if (r.error) { page.say("The Form can't be brought back: " + r.error); return false; }
    sizes = null; beside = new Map(); picked = new Set(); take(r); last = kept; page.beside?.(kept);
    if (on) { await fetch(); show(); page.redraw(); }
    page.say(text + (r.report ? " " + r.report : ""));
    return true;
  }

  // ------------------------------------------------------------ the engine's answers
  function take(r) {
    const shape = f => JSON.stringify([f.faces, f.bound]), before = form && shape(form);
    form = r.active ? r : null;
    if (!form) { net = drawn = checked = sizes = null; picked = new Set(); beside.clear(); return; }
    if (before !== shape(form) || !net) { net = netOf(form.faces, form.bound); picked = new Set([...picked].filter(k => exists(net, k))); anchor = null; }
    if (!sizes || sizes.at !== form.kind + form.dimensions + form.segments + form.radii) sizes = { at: form.kind + form.dimensions + form.segments + form.radii, dimensions: form.dimensions.map(x => plain(x)), segments: form.segments.map(String), radii: form.radii.map(x => plain(x)) };
    if (checked && checked.revision !== form.revision) checked = null;
  }
  const plain = x => String(+(x / unit()).toFixed(6));
  async function run(o, after) {
    why = "";
    const r = await ask(o);
    if (r.error) { why = r.error; tell(); return null; }
    take(r); after?.(r); if (await fetch() && !card) remember(); weigh(); show(); page.redraw();
    return r;
  }

  // ------------------------------------------------------------ tools with something to choose, seen before OK
  const select = (id, label, value, list, on) => { const x = el("select", { id, onchange: () => on(x.value) }, ...list.map(([v, t]) => el("option", { value: v, textContent: t }))); x.value = value; return el("div", { className: "field" }, el("label", { htmlFor: id, textContent: label }), x); };
  const text = (id, label, value, on) => el("div", { className: "field" }, el("label", { htmlFor: id, textContent: label }), el("input", { type: "text", id, value, spellcheck: false, oninput: e => on(e.target.value) }));
  const tick = (id, label, value, on) => el("label", { className: "tick", htmlFor: id }, el("input", { type: "checkbox", id, checked: value, onchange: e => on(e.target.checked) }), label);
  const AIM = [["", "Best fit"], ["0", "X"], ["1", "Y"], ["2", "Z"]], OWN = [["0", "Its YZ plane"], ["1", "Its XZ plane"], ["2", "Its XY plane"], ["face", "A flat face of a body"]], ROUND = [["0", "Its X axis"], ["1", "Its Y axis"], ["2", "Its Z axis"]];
  const CARDS = {
    extrude: { title: "Extrude", now: () => ({ distance: "5", way: listed().faces.length ? "" : "2" }), fields: v => [text("forms-distance", "Distance", v.distance, x => set({ distance: x })), select("forms-way", "Direction", v.way, [...(listed().faces.length ? [["", "Outwards"]] : []), ["0", "X"], ["1", "Y"], ["2", "Z"]], x => set({ way: x }))], ask: v => ({ tool: listed().faces.length ? "extrude_faces" : "extrude_edges", ...listed(), distance: v.distance, ...(v.way ? { way: axes()[+v.way] } : {}) }) },
    thicken: { title: "Thicken", now: () => ({ distance: "3", sharp: false }), fields: v => [text("forms-distance", "Thickness", v.distance, x => set({ distance: x })), tick("forms-sharp", "Sharp rims", v.sharp, x => set({ sharp: x }))], ask: v => ({ tool: "thicken", ...v }) },
    fill: { title: "Fill hole", now: () => ({ fill: "automatic" }), help: "Every opening that a picked edge or point is on.", fields: v => [select("forms-fill", "How", v.fill, form.refined ? [["automatic", "Automatic"], ["single", "One face"], ["new_cap", "A new face over it"]] : [["automatic", "Automatic"], ["single", "One face"], ["minimal", "Few faces"], ["star", "A star of faces"]], x => set({ fill: x }))], ask: v => ({ tool: "fill_hole", ...openEdges(), ...v }) },
    crease: { title: "Crease", now: () => ({ sharpness: "10" }), fields: v => [text("forms-sharpness", "Sharpness, 0 to 10", v.sharpness, x => set({ sharpness: x }))], ask: v => ({ tool: "crease", ...creased(), ...v }) },
    loop: { title: "Edge loop", base: true, now: () => ({ share: "0.5", edge: [...picked].find(k => k[0] === "e") || "" }), help: "Click an edge where the new loop is to go across it.", fields: v => [text("forms-share", "Place along the edge, 0 to 1", v.share, x => set({ share: x }))], ask: v => ({ tool: "loop", edges: v.edge ? [numbers(v.edge)] : [], share: v.share }), click: hit => { const h = which(hit.x, hit.y, "e"); if (h) { card.values.edge = h.key; set({ share: String(+h.share.toFixed(2)) }, true); } } },
    refine: { title: "Divide faces", now: () => ({ u: "2", v: "2" }), help: "Finer faces only where they are needed: the shape stays, and the new points pull on a smaller part of it.", fields: v => [...[["u", "Along one side"], ["v", "Along the other"]].map(([k, label]) => select("forms-divide-" + k, label, v[k], ["1", "2", "4", "8", "16"].map(n => [n, n]), x => set({ [k]: x })))], ask: v => ({ tool: "refine", faces: listed().faces, ...v }) },
    path: { title: "Insert edges", base: true, now: () => ({ places: [] }), help: "Click a place on an edge, then one on the next edge across the face, and so on. New edges join them.", fields: v => [p(count(v.places.length, "place") + (v.places.length === 1 ? ": one more is needed." : ".")), icon("forms-back", "Take the last one back", () => set({ places: v.places.slice(0, -1) }, true), v.places.length ? "" : "There is none")], ask: v => ({ tool: "path", places: v.places.map(q => ({ edge: numbers(q.key), share: q.share })) }), click: hit => { const h = which(hit.x, hit.y, "e"); if (h) set({ places: [...card.values.places, h] }, true); } },
    flatten: { title: "Flatten", now: () => ({ way: "", net: false }), fields: v => aim(v), ask: v => ({ tool: "flatten", ...aimed(v) }) },
    straighten: { title: "Straighten", now: () => ({ way: "", net: false }), fields: v => aim(v), ask: v => ({ tool: "straighten", ...aimed(v) }) },
    smooth: { title: "Smooth", now: () => ({ mode: "smooth", strength: "0.5", times: "1", net: true }), help: "What is picked, or the whole Form.", fields: v => [select("forms-smooth", "How", v.mode, [["smooth", "Smooth"], ["even_out", "Even out the net, keeping the shape"]], x => set({ mode: x })), text("forms-strength", "Strength, up to 1", v.strength, x => set({ strength: x })), text("forms-times", "Times", v.times, x => set({ times: x })), tick("forms-net", "Move the points of the net, not those on the surface", v.net, x => set({ net: x }))], ask: v => ({ tool: "smooth", ...listed(), ...softly(), mode: v.mode, strength: v.strength, times: v.times, surface: !v.net }) },
    mirror: { title: "Make symmetric", now: () => ({ axis: "0", keep: "positive" }), help: "One side is copied to the other, and every edit is mirrored from then on.", fields: v => [select("forms-plane", "About", v.axis, OWN, x => set({ axis: x })), ...(v.axis === "face" ? [p(v.normal ? "The face is chosen." : "Click a flat face of a body.")] : []), select("forms-keep", "Keep", v.keep, [["positive", v.axis === "face" ? "The side the face looks to" : "The positive side"], ["negative", "The other side"], ["average", "The mean of both"]], x => set({ keep: x }))], ask: v => ({ tool: "mirror", keep: v.keep, ...(v.axis === "face" ? { normal: v.normal || null, point: v.point || null, axis: -1 } : { axis: +v.axis }) }), click: hit => { if (card.values.axis !== "face" || hit.body == null) return; const n = page.view.flat(hit.body, hit.face); if (!n) { why = "That face isn't flat."; return tell(); } Object.assign(card.values, { normal: n, point: hit.point }); set({}, true); } },
    circular: { title: "Make circular", now: () => ({ axis: "2", sectors: "4", keep: "average" }), help: "The Form repeats round the axis, and so does every edit from then on.", fields: v => [select("forms-axis", "Round", v.axis, ROUND, x => set({ axis: x })), text("forms-sectors", "Sectors, 2 to 64", v.sectors, x => set({ sectors: x })), select("forms-keep", "Keep", v.keep, [["average", "The mean of all sectors"], ["sector", "The sector of the picked point"]], x => set({ keep: x }))], ask: v => ({ tool: "circular", ...listed(), axis: +v.axis, sectors: v.sectors, keep: v.keep }) },
  };
  const aim = v => [select("forms-aim", "Direction", v.way, AIM, x => set({ way: x })), tick("forms-net", "Move the points of the net, not those on the surface", v.net, x => set({ net: x }))];
  const aimed = v => ({ ...listed(), surface: !v.net, ...(v.way ? { way: axes()[+v.way] } : {}), ...(pivot ? { pivot } : {}) });
  /** The edges picked that are on a rim; of picked points, the rims they are on. */
  function openEdges() { const l = listed(), rims = now().form.openings, on = new Set(l.vertices), edges = l.edges.slice(); for (const r of rims) if (r.some(v => on.has(v))) edges.push([r[0], r[1]]); if (!edges.length && rims.length === 1) edges.push([rims[0][0], rims[0][1]]); return { edges, vertices: [], faces: [] }; }
  const creased = () => { const l = listed(); return l.edges.length ? { edges: l.edges } : l.faces.length && !l.vertices.length ? { edges: rimOf(now().net, l.faces).map(numbers) } : { vertices: l.vertices }; };
  let previewing = null, again_ = false;
  function set(more, redraw) { Object.assign(card.values, more); if (redraw || "axis" in more) page.redraw(); look(); }
  function look() {
    again_ = true;
    previewing ||= (async () => {
      while (again_ && card) { again_ = false; const r = await ask({ do: "preview", ...CARDS[card.name].ask(card.values) }); if (!card) break; why = r.error || ""; card.good = !r.error; if (!r.error) { take(r); card.report = r.report; await fetch(); show(); } tell(); const ok = document.querySelector("#forms-ok"); if (ok) ok.disabled = !card.good; const n = document.querySelector("#forms-report"); if (n) n.textContent = reported(); }
      previewing = null;
    })();
    return previewing;
  }
  const reported = () => { const r = card?.report; return !r || r.moved == null ? "" : r.moved ? `${r.moved} ${r.moved === 1 ? "point moves" : "points move"}, by up to ${page.length(r.largest)}.` : "It is so already: no point moves."; };
  async function begin(name) {
    const r = await ask({ do: "begin" });
    if (r.error) { why = r.error; return tell(); }
    why = ""; card = { name, values: CARDS[name].now(), good: false, from: { form, drawn, net, picked: new Set(picked) } }; hover = null; page.redraw(); look();
  }
  async function end(keep) {
    if (!card) return;
    const was = card; if (keep && !was.good) return;
    card = null; await previewing;
    if (await run({ do: keep ? "apply" : "cancel" }) && !keep) choose(was.from.picked);
  }
  const use = (tool, more = {}) => run({ do: "tool", tool, ...listed(), ...more }, () => { picked = new Set(); });

  // ------------------------------------------------------------ the panel
  const icon = (id, label, act, off = "") => { const b = el("button", { id, className: "second", textContent: label, title: off, onclick: act }); b.disabled = !!off; return b; };
  const fold = (key, title, ...inner) => el("details", { id: "forms-fold-" + key, open: open.has(key), ontoggle: e => { e.target.open ? open.add(key) : open.delete(key); } }, el("summary", { textContent: title }), ...inner);
  const three = (id, list, on) => el("div", { className: "three" }, ...["X", "Y", "Z"].map((a, i) => { const x = el("input", { type: "text", id: `${id}-${a.toLowerCase()}`, value: list[i], spellcheck: false, oninput: () => on(i, x.value) }); x.setAttribute("aria-label", a); return x; }));
  const count = (n, one) => `${n} ${one}${n === 1 ? "" : "s"}`;
  function summary() { const l = listed(), out = [[l.vertices.length, "point"], [l.edges.length, "edge"], [l.faces.length, "face"]].filter(([n]) => n).map(([n, t]) => count(n, t)); const cold = chosenPoints().filter(i => form.frozen.includes(i)).length; if (cold) out.push(`${cold} frozen`); return out.length ? "Picked: " + out.join(", ") + "." : "Nothing is picked."; }
  function start() {
    return [
      p("Starts from a simple shape with a coarse net. Pull its points, edges and faces, and a smooth surface follows."),
      select("forms-kind", "Shape", kind, KINDS, v => { kind = v; }),
      ...(before_ ? [el("div", { className: "card" }, p("A Form was worked on beside the design you had open before."), page.button("Go on with it here", () => { const kept = before_; restore(kept, "The Form is here now, without its earlier undo steps.").then(done => { if (done) before_ = ""; page.redraw(); }); }))] : []),
      el("div", { className: "end" }, page.button("Cancel", () => page.close()), page.button("Create", () => create(), true)),
    ];
  }
  const create = () => { sizes = null; return run({ do: "new", kind, result: form?.result }, () => { picked = new Set(); }).then(r => { if (r) page.view.fit(); }); };
  function tools() {
    const l = listed(), none = !picked.size, faces = l.faces.length, edges = l.edges.length, points = l.vertices.length, ends = chosenPoints().length, solid = form.closed;
    const rim = edges > 0 && l.edges.every(([a, b]) => net.beside.get(a < b ? `e${a}-${b}` : `e${b}-${a}`)?.length === 1);
    return el("div", { className: "keyrow" },
      icon("forms-extrude", "Extrude", () => begin("extrude"), faces || rim ? "" : "Pick faces, or edges of an opening"),
      icon("forms-delete", "Delete", () => remove(), none ? "Pick faces, edges or points" : ""),
      icon("forms-loop", "Edge loop", () => begin("loop")),
      icon("forms-refine", "Divide faces", () => begin("refine"), faces ? "" : "Pick faces"),
      icon("forms-path", "Insert edges", () => begin("path"), form.symmetry ? "Not while edits are mirrored" : ""),
      icon("forms-dissolve", "Dissolve", () => use("dissolve", { faces: [] }), edges || points ? "" : "Pick edges or points"),
      icon("forms-fill", "Fill hole", () => begin("fill"), form.openings.length ? (none && form.openings.length > 1 ? "Pick an edge or a point of the opening" : "") : "The Form has no opening"),
      icon("forms-erase", "Erase and fill", () => use("erase_and_fill"), faces ? "" : "Pick faces"),
      icon("forms-bridge", "Bridge", () => use("bridge", openEdges()), form.openings.length > 1 && (rim || points) ? "" : "Pick an edge of each of two openings"),
      icon("forms-collapse", "Collapse points", () => use("collapse"), ends === 2 ? "" : "Pick two points or one edge"),
      icon("forms-thicken", "Thicken", () => begin("thicken"), solid ? "Only an open Form can be thickened" : ""),
      icon("forms-crease", "Crease", () => begin("crease"), none ? "Pick edges, points or faces" : ""),
      icon("forms-uncrease", "Uncrease", () => use("uncrease", creased()), none ? "Pick edges, points or faces" : ""),
      icon("forms-unweld", "Unweld", () => { const cut = edges ? l.edges : rimOf(net, l.faces).map(numbers); run({ do: "unweld", edges: cut }, () => { picked = new Set(); }); }, !solid ? "Only a closed Form can be taken apart" : edges || faces ? "" : "Pick a loop of edges, or the faces of one part"),
    );
  }
  function remove() { const l = listed(); return l.faces.length ? use("delete_faces", { edges: [], vertices: [] }) : use("delete_edges", { faces: [] }); }
  function besides() {
    if (!form.parts.length) return [];
    return [el("h4", { textContent: "Beside it" }), p("Finish makes a body of each."), ...form.parts.map(q => {
      const mine = form.openings.map((r, i) => [String(i), `Opening ${i + 1} (${count(r.length, "edge")})`]), its = q.openings.map((r, i) => [String(i), `Opening ${i + 1} (${count(r.length, "edge")})`]);
      const sew = { a: "0", b: "0" };
      return el("div", { className: "card" }, el("b", { textContent: q.name }), ...(mine.length && its.length ? [select("forms-first", "This Form's", "0", mine, v => { sew.a = v; }), select("forms-second", "Its", "0", its, v => { sew.b = v; }), page.button("Weld", () => run({ do: "sew", part: q.id, first: [form.openings[+sew.a].slice(0, 2)], second: [q.openings[+sew.b].slice(0, 2)] }, () => { picked = new Set(); beside.delete(q.id); }))] : [p("Welding takes an opening of each.")]));
    })];
  }
  function dimensions() {
    const [dims, segs, radii] = HAS[form.kind] || HAS.box, list = (which, rows, what) => rows.map(([i, label]) => text(`forms-${what}-${i}`, label, sizes[which][i], v => { sizes[which][i] = v; }));
    return [
      ...(form.worked ? [] : [select("forms-kind", "Shape", form.kind === "plane" ? "face" : form.kind, KINDS, v => { kind = v; create(); })]),
      ...(dims.length ? [el("h4", { textContent: "Dimensions" })] : []), ...list("dimensions", dims, "size"), ...list("radii", radii, "radius"),
      el("h4", { textContent: "Segments" }), ...(form.sculpted ? [p("The net was changed: its segments stay as they are.")] : list("segments", segs, "segments")),
      page.button("Apply", () => run({ do: "parameters", dimensions: sizes.dimensions, segments: sizes.segments, radii: sizes.radii })),
    ];
  }
  function result() {
    const out = [select("forms-result", "Finish makes", form.result, [["either", form.closed ? "A solid, as the Form is closed" : "A surface, as the Form is open"], ["solid", "A solid"], ["surface", "A surface"]], v => run({ do: "result", result: v })), icon("forms-check", "Check the body", check)];
    if (checked?.busy) out.push(p("Fitting smooth faces to the Form…", "", "forms-checked"));
    else if (checked) for (const b of checked.bodies) out.push(p(`${b.name ? b.name + ": " : ""}${b.solid ? "A solid" : "A surface"} of ${count(b.faces, "face")}, within ${page.length(b.deviation)} of the Form at the points measured. ${b.volume != null ? `Volume ${page.volume(b.volume)}, area` : "Area"} ${page.area(b.area)}.`, "", "forms-checked"), ...(b.note ? [p(b.note, "bad")] : []));
    if (checked && !checked.busy) out.push(page.button("Save as a STEP file", () => page.file("Writing the file", "step", "form_step")));
    return out;
  }
  async function check() {
    why = ""; checked = { busy: true, revision: form.revision }; page.redraw();
    const r = await ask({ do: "check", tolerance: "0.05 mm" });
    checked = r.error ? null : { ...r, revision: form.revision }; why = r.error || ""; page.redraw();
  }
  function working() {
    const sym = form.symmetry, l = picked.size;
    return [
      el("div", { className: "keyrow four", id: "forms-picks" }, ...PICKS.map(([k, t]) => { const b = el("button", { className: "second", textContent: t, onclick: () => { kinds = k; hover = null; marks(); page.redraw(); } }); b.setAttribute("aria-pressed", kinds === k); return b; })),
      p(summary(), "", "forms-summary"),
      p(picked.size ? "Drag it or an arrow to pull. Shift-drag a face, or an edge of an opening, extrudes it." : "Click a point, an edge or a face. Shift-click adds all up to it, Ctrl-click one more; a double click on an edge takes its loop."),
      p(moved, "", "forms-moved"),
      el("div", { className: "keyrow", id: "forms-modes" }, ...[["move", "Move"], ["turn", "Turn"], ["scale", "Scale"]].map(([k, t]) => { const b = el("button", { id: "forms-mode-" + k, className: "second", textContent: t, onclick: () => { mode = k; again(); page.redraw(); } }); b.setAttribute("aria-pressed", mode === k); return b; })),
      el("div", { className: "keyrow two" }, icon("forms-undo", "Undo", () => run({ do: "undo" }), form.undo ? "" : "Nothing to undo"), icon("forms-redo", "Redo", () => run({ do: "redo" }), form.redo ? "" : "Nothing to redo")),
      fold("tools", "Change the net", tools(), ...besides()),
      fold("select", "Selection", el("div", { className: "keyrow" },
        icon("forms-all", "All", () => choose(all())), icon("forms-ring", "Edge loop of it", () => { const out = new Set(picked); for (const k of picked) if (k[0] === "e") for (const e of loop(net, k)) out.add(e); choose(out); }, listed().edges.length ? "" : "Pick an edge"),
        icon("forms-connected", "All connected", () => choose(connected(net, picked)), l ? "" : "Pick something"), icon("forms-box", boxing ? "Draw the box…" : "By a box", () => { boxing = !boxing; page.redraw(); }),
        icon("forms-freeze", "Freeze", () => run({ do: "freeze", ...listed(), on: true }), l ? "" : "Pick something"), icon("forms-unfreeze", "Unfreeze", () => run({ do: "freeze", ...listed(), on: false }), chosenPoints().some(i => form.frozen.includes(i)) ? "" : "Nothing picked is frozen"), icon("forms-thaw", "Unfreeze all", () => run({ do: "freeze", all: true, on: false }), form.frozen.length ? "" : "Nothing is frozen")),
        tick("forms-soft", "Points about follow, less with the way", soft, v => { soft = v; weigh(); page.redraw(); }),
        ...(soft ? [text("forms-soft-radius", "As far as", radius, v => { radius = v; weigh(); }), select("forms-falloff", "Falling off", String(falloff), [["0", "Smooth"], ["1", "Linear"], ["2", "Sharp"]], v => { falloff = +v; weigh(); })] : [])),
      fold("numbers", "Move by numbers", el("h4", { textContent: "Move" }), three("forms-move", typed.move, (i, v) => { typed.move[i] = v; }), el("h4", { textContent: "Turn, in degrees" }), three("forms-turn", typed.turn, (i, v) => { typed.turn[i] = v; }), el("h4", { textContent: "Scale" }), three("forms-scale", typed.scale, (i, v) => { typed.scale[i] = v; }), icon("forms-go", "Move it", byNumbers, l ? "" : "Pick something")),
      fold("ways", "How a drag goes", select("forms-along", "A drag goes", way, WAYS, v => { way = v; }), select("forms-frame", "Directions", frame, [["world", "Of the design"], ["view", "Of the view"], ["own", "Of what is picked"]], v => { frame = v; again(); }), text("forms-step", `In steps of (${page.state?.units || "mm"}), empty for any`, step, v => { step = v; }), el("div", { className: "keyrow" }, icon("forms-pivot", setting ? "Click the pivot…" : "Set the pivot", () => { setting = !setting; page.redraw(); }), icon("forms-pivot-off", "Reset the pivot", () => { pivot = null; again(); page.redraw(); }, pivot ? "" : "It is the middle of what is picked"))),
      fold("align", "Align and smooth", el("div", { className: "keyrow" }, icon("forms-flatten", "Flatten", () => begin("flatten"), chosenPoints().length > 2 ? "" : "Pick three points or more"), icon("forms-straighten", "Straighten", () => begin("straighten"), chosenPoints().length > 2 ? "" : "Pick three points or more"), icon("forms-smoothing", "Smooth", () => begin("smooth")))),
      fold("symmetry", "Symmetry", select("forms-symmetry", "Edits are mirrored", sym ? (sym.own != null ? String(sym.own) : "other") : "", [["", "No"], ["0", "About its YZ plane"], ["1", "About its XZ plane"], ["2", "About its XY plane"], ...(sym && sym.own == null ? [["other", sym.sectors ? `Round an axis, ${sym.sectors} sectors` : "About another plane"]] : [])], v => { if (v !== "other") run({ do: "symmetry", axis: v === "" ? null : +v }).then(r => r || page.redraw()); }), el("div", { className: "keyrow" }, icon("forms-mirror", "Make symmetric", () => begin("mirror")), icon("forms-circular", "Make circular", () => begin("circular")))),
      fold("size", "Shape and dimensions", ...dimensions()),
      fold("shown", "What is shown", select("forms-levels", "Detail", String(form.levels), [0, 1, 2, 3, 4].map(n => [String(n), n === 0 ? "0, coarse" : n === 4 ? "4, fine" : String(n)]), v => run({ do: "levels", levels: +v })), tick("forms-cage", "The net itself, and pull that", cage, v => { cage = v; seen = null; marks(); page.redraw(); }), tick("forms-dots", "Its points", dots, v => { dots = v; again(); }), ...(page.state?.bodies.length ? [tick("forms-alone", "Only the Form", alone, v => { alone = v; show(); })] : [])),
      fold("result", "The finished body", ...result()),
    ];
  }
  const all = () => { const k = PICKS.find(k => k[0] === kinds)[2]; return k.includes("f") ? net.faces.flatMap((f, i) => (f.length ? ["f" + i] : [])) : k === "e" ? net.beside.keys() : net.points.map(i => "v" + i); };
  async function byNumbers() {
    why = "";
    const r = await ask({ do: "hold", ...listed(), net: cage, ...softly() });
    if (r.error) { why = r.error; return tell(); }
    const did = await ask({ do: "pull", axes: axes(), ...typed, ...(centre() ? { pivot: centre() } : {}) });
    await run({ do: "drop" }); why = did.error || ""; tell();
    if (!did.error) { typed = { move: ["0", "0", "0"], turn: ["0", "0", "0"], scale: ["1", "1", "1"] }; page.redraw(); }
  }
  function inBox([x0, y0, x1, y1]) {
    const r = page.view.canvas.getBoundingClientRect(), to = q => page.view.cam.toScreen(q, r.width, r.height), [a, b, c, d] = [Math.min(x0, x1), Math.min(y0, y1), Math.max(x0, x1), Math.max(y0, y1)], some = x1 < x0;
    const inside = q => { const [x, y] = to(q); return x >= a && x <= c && y >= b && y <= d; }, out = [], show = visible(page.view.cam, r.width, r.height), what = PICKS.find(k => k[0] === kinds)[2], at = places();
    const free = i => show.has(i) && inside(at[i]);
    if (what.includes("v")) for (const i of net.points) if (free(i)) out.push("v" + i);
    if (what === "e") for (const [k, line] of drawn.curves) { const [i, j] = numbers(k); if (net.beside.has(k) && (show.has(i) || show.has(j)) && (some ? line.some(inside) : line.every(inside))) out.push(k); }
    if (what === "f") net.faces.forEach((f, i) => { if (f.length && f.some(v => show.has(v)) && (some ? f.some(v => inside(at[v])) : f.every(v => inside(at[v])))) out.push("f" + i); });
    return out;
  }
  const leave = () => run({ do: "close" }).then(() => { leaving = false; page.close(); });

  const me = {
    name: "forms",
    keyed: true,
    icons: { form: '<path d="M4 8c3-4 13-4 16 0v8c-3 4-13 4-16 0z"/><path d="M4 12c5 3 11 3 16 0M12 5v14" stroke-dasharray="2.500 2"/><path d="M12 5h.1M4 8h.1M20 8h.1M12 10.300h.1" stroke-width="3.200" stroke-linecap="round"/>' },
    menu: { title: "Surface", icon: "surface", items: () => [["form", "Form", form ? "Go on with the Form" : "Shape a freeform body by pulling a coarse net", go]] },
    mode: () => (card ? card.name : form ? "work" : "start"),
    render: () => {
      const c = card && CARDS[card.name], out = [el("h3", { textContent: c ? c.title : "Form" })];
      if (!form) return [...out, ...start(), p(why, "bad", "forms-why")];
      if (c) return [...out, ...(c.help ? [p(c.help)] : []), ...c.fields(card.values), p(reported(), "", "forms-report"), p(why, "bad", "forms-why"), el("div", { className: "end" }, page.button("Cancel", () => end(false)), Object.assign(page.button("OK", () => end(true), true), { id: "forms-ok", disabled: !card.good }))];
      out.push(...working(), p(why || said, "bad", "forms-why"));
      out.push(p("This version can't keep a Form in the design yet: check its body and save that as a STEP file."));
      out.push(leaving ? el("div", { className: "end" }, p("Throw the Form away?", ""), page.button("Keep it", () => { leaving = false; page.redraw(); }), page.button("Throw it away", leave, true)) : el("div", { className: "end" }, page.button("Throw it away", () => { if (!form.worked) return leave(); leaving = true; page.redraw(); }), page.button("Close", () => page.close(), true)));
      return out;
    },
    hover(x, y) {
      if (!form || !drawn) return;
      const old = hover, was = hot, only = card ? (CARDS[card.name].base ? "e" : "") : undefined;
      hot = card ? "" : handleAt(x, y)?.name || "";
      hover = hot || only === "" ? null : which(x, y, only)?.key || null;
      if (old !== hover) marks(); else if (was !== hot) again();
      page.view.canvas.style.cursor = hot || hover ? "pointer" : "";
    },
    /** Takes hold of a handle or of what is under the pointer. */
    hold(e) {
      if (!form || !drawn || card || sending || held) return null;
      const more = e.shiftKey || e.ctrlKey || e.metaKey, x = e.clientX, y = e.clientY;
      if (boxing) {
        const r = page.view.canvas.getBoundingClientRect(), from = [x - r.left, y - r.top];
        return { at: page.view.cam.target, move: (_, m) => { box = [...from, m.clientX - r.left, m.clientY - r.top]; again(); }, drop: () => { const got = inBox(box); box = null; boxing = false; choose(more ? [...picked, ...got] : got); }, leave: () => { box = null; boxing = false; again(); page.redraw(); } };
      }
      const hand = !more && !setting && handleAt(x, y);
      if (hand) { const r = page.view.canvas.getBoundingClientRect(), at = across(x - r.left, y - r.top, hand.c, r), go = dragOf(at, false, hand); return { at: hand.c, move: q => go(q), drop: () => done("drop"), leave: clicked => { if (sending || held) return done(); if (clicked) only(which(x, y), false); } }; }
      const hit = which(x, y);
      if (!hit) return null;
      if (setting) return { at: hit.at, move() {}, drop: () => place(hit), leave: () => place(hit) };
      const before = picked, toggles = more && picked.has(hit.key);
      if (!picked.has(hit.key)) { picked = more ? new Set([...picked, hit.key]) : new Set([hit.key]); pivot = null; }
      hover = null; weigh(); marks();
      const extrude = e.shiftKey && hit.key[0] !== "v", go = dragOf(hit.at, extrude);
      return {
        at: hit.at, move: q => go(q), drop: () => done(extrude ? "extruded" : "drop"),
        leave(clicked) {
          if (sending || held) return done();
          if (!clicked) return choose(before);
          const run = e.shiftKey && anchor && anchor !== hit.key && between(net, anchor, hit.key);
          if (run) return choose([...before, ...run]);
          anchor = hit.key;
          choose(toggles ? [...picked].filter(k => k !== hit.key) : picked);
        },
      };
    },
    click(hit) { if (card) return CARDS[card.name].click?.(hit); if (drawn && picked.size) choose([]); },
    twice(e) { if (!drawn || card) return true; const hit = which(e.clientX, e.clientY, "e"); if (hit) choose([...picked, ...loop(net, hit.key)]); return !!hit || !!which(e.clientX, e.clientY); },
    key(k, mod, e) {
      if (!form) return false;
      if (card) { if (k === "enter" && !mod) { end(true); return true; } return mod && ["z", "y", "a"].includes(k); }
      if (mod && (k === "z" || k === "y")) { const redo = k === "y" || e.shiftKey; if (redo ? form.redo : form.undo) run({ do: redo ? "redo" : "undo" }); return true; }
      if (mod && k === "a") { choose(all()); return true; }
      if (!mod && (k === "delete" || k === "backspace")) { if (picked.size) remove(); return true; }
      return false;
    },
    back() { if (card) { end(false); return true; } if (boxing || setting) { boxing = setting = false; page.redraw(); return true; } if (picked.size) { choose([]); return true; } return false; },
    looked() { if (on && drawn) show(); },
    changed(opened, from) {
      if (opened) {
        const had = form?.worked ? last : "";
        form = net = drawn = card = checked = sizes = null; picked = new Set(); beside = new Map(); last = ""; turn++;
        if (on) page.close();
        if (had) { before_ = had; page.say("The Form you were working on is kept: Surface, Form brings it here, and Designs has it with its own design."); }
        if (from?.form) restore(from.form, "The Form is there again, without its earlier undo steps: Surface, Form.");
        return;
      }
      if (!form) return;
      // After the engine stopped it has no Form.
      ask({ do: "look" }).then(r => {
        if (!r.error && !r.active && last) { card = null; held = taken = false; form = null; if (++tries > 2) { before_ = last; last = ""; if (on) page.redraw(); return; } return restore(last, "The Form is as it was after its last change, without its undo steps."); }
        if (on && drawn) show();
      });
    },
    closed() { on = false; if (card) { card = null; ask({ do: "cancel" }); } boxing = setting = leaving = false; hover = null; page.view.canvas.style.cursor = ""; if (page.view?.base) page.view.setTrial(null); },
  };
  /** A click on a handle is one on what lies under it. */
  const only = hit => { if (!hit) return choose([]); anchor = hit.key; choose([hit.key]); };
  const place = hit => { const ids = pointsOf(net, [hit.key]), at = places(); pivot = V.mul(ids.reduce((s, i) => V.add(s, at[i]), [0, 0, 0]), 1 / ids.length); setting = false; again(); page.redraw(); };
  /** Where a pixel is on the plane through `at`, square to the look. */
  const across = (x, y, at, r) => { const [o, d] = page.view.cam.ray(x, y, r.width, r.height), b = page.view.cam.back(); return V.add(o, V.mul(d, V.dot(V.sub(at, o), b) / V.dot(d, b))); };
  async function go() {
    page.open(me); on = true; why = said = ""; hover = null;
    const r = await ask({ do: "look" });
    if (!on) return;
    take(r);
    if (form) { await fetch(); show(); }
    page.redraw();
  }
  return me;
};
