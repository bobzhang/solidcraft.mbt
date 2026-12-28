// Edit Face: the control points of a freeform face are dragged, or moved by numbers, and the face follows.
// The engine's side is "edit_face" and edit_face_net in demo/engine/surfacing.mbt.
import { V } from "../camera.js";

const AMBER = [240, 170, 40];
const HOLDS = [["", "May move"], ["g0", "Stays"], ["g1", "Stays, and the slope across it"], ["g2", "Stays, with slope and curvature"]];
const SIDES = [["u_min", "The first edge along U"], ["u_max", "The last edge along U"], ["v_min", "The first edge along V"], ["v_max", "The last edge along V"]];

export default page => {
  const { el } = page;
  let on = false, face = null, net = null, freeform = false, could = false, moves = new Map(), chosen = new Set(), locks = {}, why = "", asks = 0, typed = ["0", "0", "0"], along = "";
  const unit = () => page.state?.unitSize || 1, units = () => page.state?.units || "mm";
  const p = (textContent, className = "dim", id = "") => el("p", { className, id, textContent });
  const key = (i, j) => `${i},${j}`, place = k => k.split(",").map(Number);
  /** The places that are one point with `k`. */
  const tied = k => { const [i, j] = place(k); return net.ties.find(g => g.some(([a, b]) => a === i && b === j))?.map(([a, b]) => key(a, b)) || [k]; };
  const where = k => { const [i, j] = place(k); return V.add(net.points[i][j], moves.get(k) || [0, 0, 0]); };
  function draw() {
    if (!on || !net) return page.mark({});
    const [nu, nv] = net.count, all = Array.from({ length: nu }, (_, i) => Array.from({ length: nv }, (_, j) => where(key(i, j)))), lines = [];
    for (const row of [...all, ...all[0].map((_, j) => all.map(r => r[j]))]) if (row.length > 1) lines.push({ points: row, color: AMBER, width: 1.4, over: true });
    // While the points can be told apart, all are ringed, and those chosen are full.
    const spots = nu * nv <= 1600 ? all.flatMap((row, i) => row.map((at, j) => ({ at, text: "", full: chosen.has(key(i, j)) }))) : [...chosen].map(k => ({ at: where(k), text: "", full: true }));
    page.mark({ lines, spots });
  }
  const text = () => {
    const seen = new Set(), list = [];
    for (const [k, by] of moves) { if (seen.has(k) || !by.some(x => x)) continue; for (const t of tied(k)) seen.add(t); list.push({ at: place(k), by }); }
    return JSON.stringify({ kind: "edit_face", title: "EditFace", fields: { face, moves: list, locks: Object.fromEntries(Object.entries(locks).filter(([, v]) => v)), freeform }, edges: [], bodies: [], spots: [], face: null });
  };
  const moved = () => [...moves.values()].some(by => by.some(x => x));
  /** Whether a side that stays holds the point `k`: its row, with the slope two rows, with the curvature three. */
  const held = k => { const [i, j] = place(k), [nu, nv] = net.count, rows = side => ({ g0: 1, g1: 2, g2: 3 })[locks[side]] || 0; return i < rows("u_min") || nu - 1 - i < rows("u_max") || j < rows("v_min") || nv - 1 - j < rows("v_max"); };
  function look() {
    draw();
    if ([...moves].some(([k, by]) => by.some(x => x) && held(k))) { asks++; page.preview(); why = "An edge that stays holds one of these points. Let the edge move, or put the points back."; return tell(); }
    if (!moved()) { asks++; why = ""; page.preview(); tell(); return; }
    const mine = ++asks;
    page.preview("try_step", text()).then(no => { if (mine !== asks || !on) return; why = no || ""; tell(); });
  }
  const tell = () => { const a = document.querySelector("#edit-face-why"); if (a) a.textContent = why; };
  async function take(next, free = false) {
    face = next; freeform = free; net = null; could = false; moves = new Map(); chosen = new Set(); why = ""; asks++;
    page.preview();
    const got = await page.call("edit_face_net", JSON.stringify({ face, freeform }));
    if (!on || face !== next) return;
    if (got.error) { why = got.error; could = got.freeform; } else net = got;
    draw(); page.redraw();
  }
  const near = e => {
    if (!net) return null;
    const c = page.view.canvas.getBoundingClientRect(), x = e.clientX - c.left, y = e.clientY - c.top, back = page.view.cam.back();
    let best = null;
    for (let i = 0; i < net.count[0]; i++) for (let j = 0; j < net.count[1]; j++) {
      const at = where(key(i, j)), [u, v] = page.view.cam.toScreen(at, c.width, c.height), far = Math.hypot(u - x, v - y), front = V.dot(at, back);
      // Of points on top of each other the one in front.
      if (far <= 12 && (!best || far < best.far - 1.5 || (Math.abs(far - best.far) <= 1.5 && front > best.front))) best = { k: key(i, j), far, at, front };
    }
    return best;
  };
  const reset = () => { typed = ["0", "0", "0"]; };
  const times = (v, k) => v.map(x => x * k);
  /** How far a drag by `d`, square to the look, goes along the axis chosen. */
  const kept = d => {
    if (along === "") return d;
    const a = [0, 1, 2].map(i => (i === +along ? 1 : 0)), back = page.view.cam.back(), flat = V.sub(a, times(back, V.dot(a, back))), l = V.dot(flat, flat);
    return l < 1e-4 ? [0, 0, 0] : times(a, V.dot(d, flat) / l);
  };
  const shift = (by, from) => { for (const c of chosen) for (const k of tied(c)) moves.set(k, V.add(from.get(k) || [0, 0, 0], by)); };
  function wide(way) {
    const [i, j] = place([...chosen].at(-1)), [nu, nv] = net.count;
    chosen = new Set(way === "u" ? Array.from({ length: nu }, (_, a) => key(a, j)) : Array.from({ length: nv }, (_, b) => key(i, b)));
    reset(); draw(); page.redraw();
  }
  function close() { page.close(); }
  const me = {
    name: "edit_face",
    menu: { title: "Surface", icon: "surface", items: () => (page.state?.bodies.length ? [["surface_fair", "Edit Face", "Drag the control points of a freeform face", start]] : []) },
    render: () => {
      const out = [el("h3", { textContent: "Edit Face" })], hold = (side, label) => { const x = el("select", { id: "edit-face-" + side, onchange: () => { locks[side] = x.value; look(); } }, ...HOLDS.map(([v, t]) => el("option", { value: v, textContent: t }))); x.value = locks[side] || ""; return el("div", { className: "field" }, el("label", { htmlFor: x.id, textContent: label }), x); };
      if (!face) out.push(p("Click the face to edit."));
      else if (!net) out.push(...(could ? [p("This face is a plain one, such as a plane or a cylinder. Made freeform it keeps its shape, and gets points to drag.")] : []));
      else {
        out.push(p(`${net.count[0]} by ${net.count[1]} points. Drag one, or click it and type how far it goes.`));
        const way = el("select", { id: "edit-face-along", onchange: () => { along = way.value; } }, ...[["", "With the pointer"], ["0", "Along X only"], ["1", "Along Y only"], ["2", "Along Z only"]].map(([v, t]) => el("option", { value: v, textContent: t })));
        way.value = along; out.push(el("div", { className: "field" }, el("label", { htmlFor: way.id, textContent: "A drag goes" }), way));
        if (chosen.size) {
          out.push(p(chosen.size === 1 ? "1 point is chosen." : `${chosen.size} points are chosen.`, ""));
          out.push(el("div", { className: "pair" }, ...["X", "Y", "Z"].map((a, i) => { const x = el("input", { type: "text", id: "edit-face-" + a.toLowerCase(), value: typed[i], spellcheck: false, onchange: () => { typed[i] = x.value; }, oninput: () => { typed[i] = x.value; }, onkeydown: e => { if (e.key === "Enter") go(); } }); return el("div", { className: "field" }, el("label", { htmlFor: x.id, textContent: `Along ${a}, in ${units()}` }), x); })));
          out.push(el("p", {}, page.button("Move by this", go), page.button("Its row along U", () => wide("u")), page.button("Its row along V", () => wide("v"))));
        }
        if (moved()) out.push(el("p", {}, page.button("Put all points back", () => { moves = new Map(); reset(); look(); page.redraw(); })));
        out.push(el("h4", { textContent: "Along its edges" }), ...SIDES.map(([side, label]) => hold(side, label)));
      }
      out.push(p(why, "bad", "edit-face-why"));
      out.push(el("div", { className: "end" }, page.button("Cancel", close), ...(could ? [page.button("Make it freeform", () => take(face, true), true)] : net ? [page.button("OK", done, true)] : [])));
      return out;
    },
    /** Takes hold of a point of the net under the pointer. */
    hold(e) {
      const hit = near(e);
      if (!hit) return null;
      const was = chosen, whole = chosen.has(hit.k), from = new Map(moves);
      if (!whole) chosen = new Set([hit.k]);
      reset(); draw();
      return {
        at: hit.at,
        move(point) { shift(kept(V.sub(point, hit.at)), from); look(); },
        drop() { page.redraw(); look(); },
        leave(clicked) { if (!clicked) { moves = from; chosen = was; } else chosen = new Set([hit.k]); draw(); page.redraw(); },
      };
    },
    click(hit) {
      if (net && moved()) return;
      if (hit.body == null || hit.face == null) return;
      take({ body: page.state.bodies[hit.body].key, face: hit.face, point: hit.point });
    },
    changed(opened) { if (on && (opened || face)) { asks++; opened ? close() : ((face = net = null), (moves = new Map()), (chosen = new Set()), draw(), page.redraw()); } },
    closed() { on = false; asks++; face = net = null; moves = new Map(); chosen = new Set(); locks = {}; why = ""; could = false; along = ""; },
  };
  function go() {
    const by = typed.map(t => Number(t.trim().replace(",", ".")) * unit());
    if (by.some(x => !Number.isFinite(x))) { why = "How far is a number."; return tell(); }
    shift(by, new Map(moves)); reset(); look(); page.redraw();
  }
  async function done() {
    if (!moved()) { why = "Drag a point, or type how far it goes."; return tell(); }
    if ([...moves].some(([k, by]) => by.some(x => x) && held(k))) return look();
    const step = text(); asks++; page.preview();
    try { on = false; await page.change("Editing the face", "add", step); close(); } catch (e) { on = true; why = e.message; look(); page.redraw(); }
  }
  function start() { page.open(me); on = true; face = net = null; page.redraw(); }
  return me;
};
