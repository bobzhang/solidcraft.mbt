// Cuts through the picture with up to six planes, and those the design keeps by name.
// The engine's side is demo/engine/sections.mbt; the design's shape stays as it is.
import { V } from "../view.js";

const MOST = 6, THIN = 0.01, AXES = { X: [1, 0, 0], Y: [0, 1, 0], Z: [0, 0, 1] };
/** `v` turned about the unit vector `k` by `a` degrees. */
const turn = (v, k, a) => { const r = (a * Math.PI) / 180, c = Math.cos(r), s = Math.sin(r); return V.add(V.add(V.mul(v, c), V.mul(V.cross(k, v), s)), V.mul(k, V.dot(k, v) * (1 - c))); };
/** The two directions in a plane that it is tilted about, as SolidCraft lays them. */
function across(n) {
  const c = Math.abs(n[2]) > 0.9 ? [1, 0, 0] : V.cross([0, 0, 1], n), x = V.unit(V.sub(c, V.mul(n, V.dot(c, n))));
  return [x, V.cross(n, x)];
}

export default page => {
  const { el } = page;
  // Each plane: { id, origin, normal } where it was laid, then `by` moved along it, `rx` and `ry` turned; `hidden`, `slice`.
  let list = [], hatch = true, saved = [], name = "", why = "", told = "", on = false;
  const size = () => page.state.unitSize || 1, units = () => page.state.units || "mm";
  const number = text => { const x = Number(text.replace(/,/g, "").replace(new RegExp(` *(${units()}|deg|°)$`), "")); if (!text.trim() || !Number.isFinite(x)) throw new Error(`"${text}" is not a number.`); return x; };
  /** Where a plane is now. */
  function placed(p) {
    const [x, y] = across(p.normal), n = turn(turn(p.normal, y, p.ry), x, p.rx);
    return { origin: V.add(p.origin, V.mul(n, p.by)), normal: p.flip ? V.mul(n, -1) : n };
  }
  /** What the planes leave out, as the view takes it: a slice is cut from both sides. */
  const cuts = () => list.filter(p => !p.hidden).flatMap(p => {
    const { origin, normal } = placed(p), at = V.dot(normal, origin), half = Math.max(p.slice ?? 0, THIN) / 2;
    return p.slice == null ? [{ normal, at, stripes: hatch }] : [{ normal, at: at + half, stripes: hatch }, { normal: V.mul(normal, -1), at: half - at, stripes: hatch }];
  });
  const count = () => list.reduce((n, p) => n + (p.slice == null ? 1 : 2), 0);
  function show() { page.section = cuts(); if (on) page.redraw(); }
  function add(origin, normal) {
    if (count() >= MOST) { why = `A section has at most ${MOST} planes; a slice counts as two.`; return page.redraw(); }
    why = told = "";
    let id = 1;
    while (list.some(p => p.id === id)) id++;
    list.push({ id, origin, normal: V.unit(normal), by: 0, rx: 0, ry: 0, flip: false, hidden: false, slice: null });
    show();
  }
  /** Square to an axis, through the middle of what is shown, with the side towards the eye taken away. */
  function axis(n) {
    const b = page.view?.bounds(), mid = b ? V.mul(V.add(b.min, b.max), 0.5) : [0, 0, 0];
    add(mid, V.dot(n, page.view?.cam.back() || n) < 0 ? V.mul(n, -1) : n);
  }
  function face(hit) {
    const normal = hit.face != null && page.view.flat(hit.body, hit.face);
    if (normal) return add(hit.point, normal);
    why = hit.face == null ? "" : "That face isn't flat.";
    page.redraw();
  }
  async function read() {
    const of = page.state;
    let now = [];
    try { now = of ? await page.call("saved_sections") : []; if (now.error) { why = now.error; now = []; } } catch (e) { why = e.message; }
    if (of !== page.state) return;
    saved = now;
    page.redraw();
  }
  async function change(what, change, said) {
    why = told = "";
    try { await page.change(what, "section", JSON.stringify(change)); told = said; } catch (e) { why = e.message; }
    page.redraw();
  }
  function take(s) {
    if (s.fault) { why = `${s.name} can't be shown: ${s.fault}.`; return page.redraw(); }
    list = s.planes.map(p => ({ id: p.id, origin: p.origin, normal: V.unit(p.normal), by: 0, rx: 0, ry: 0, flip: false, hidden: p.hidden, slice: p.slice ?? null }));
    hatch = s.hatch; name = s.name; why = told = "";
    show();
  }
  const keep = () => change("Keeping the section", { act: "save", name, hatch, planes: list.map(p => ({ id: p.id, ...placed(p), hidden: p.hidden, ...(p.slice == null ? {} : { slice: p.slice }) })) }, `The design keeps it as ${name}.`);

  const b = (text, act, title = "", off = false) => Object.assign(page.button(text, act), { title, disabled: off });
  const tick = (id, label, checked, given) => el("label", { className: "tick", htmlFor: id }, el("input", { type: "checkbox", id, checked, onchange: e => given(e.target.checked) }), label);
  const box = (id, label, value, given) => el("div", { className: "field" }, el("label", { htmlFor: id, textContent: label }), el("input", { type: "text", id, value, spellcheck: false, onchange: e => { why = ""; try { given(number(e.target.value)); } catch (x) { why = x.message; return page.redraw(); } show(); } }));
  function plane(p) {
    const id = "sections-" + p.id + "-", here = V.dot(p.normal, p.origin), box3 = page.view?.bounds();
    // As far as the design reaches along the plane's normal.
    const ends = box3 ? [0, 1, 2, 3, 4, 5, 6, 7].map(k => V.dot(p.normal, [0, 1, 2].map(a => ((k >> a) & 1 ? box3.max : box3.min)[a])) - here) : [-50, 50];
    const lo = Math.min(...ends, p.by), hi = Math.max(...ends, p.by);
    const slide = el("input", { type: "range", id: id + "slide", min: lo, max: hi, step: (hi - lo) / 400 || 1, value: p.by, title: "Where the plane is", style: "width:100%", oninput: () => { p.by = +slide.value; page.section = cuts(); typed.value = +(p.by / size()).toFixed(4); } });
    slide.setAttribute("aria-label", `Where plane ${p.id} is`);
    const moved = box(id + "by", `Moved, in ${units()}`, +(p.by / size()).toFixed(4), x => { p.by = x * size(); }), typed = moved.querySelector("input");
    return el("section", { style: "border-top:1px solid var(--line);padding-top:8px;margin-top:8px" },
      el("h4", { textContent: `Plane ${p.id}` }), slide, moved,
      box(id + "rx", "Tilted about its X, in degrees", p.rx, x => { p.rx = x; }), box(id + "ry", "Tilted about its Y, in degrees", p.ry, x => { p.ry = x; }),
      tick(id + "slab", "Only a slice about the plane", p.slice != null, on => { if (on && count() >= MOST) { why = `A section has at most ${MOST} planes; a slice counts as two.`; return page.redraw(); } p.slice = on ? Math.max((hi - lo) / 20, THIN) : null; show(); }),
      ...(p.slice != null ? [box(id + "slice", `Thickness of the slice, in ${units()}`, +(p.slice / size()).toFixed(4), x => { if (x < 0) throw new Error("The thickness can't be below 0."); p.slice = x * size(); })] : []),
      el("div", { className: "acts" }, b("Flip", () => { p.flip = !p.flip; show(); }, "Show the other side"), b(p.hidden ? "Cut with it" : "Pause", () => { p.hidden = !p.hidden; show(); }, "Keep the plane without cutting"), b("Remove", () => { list.splice(list.indexOf(p), 1); show(); })));
  }
  const me = {
    name: "sections",
    menu: { title: "Inspect", icon: "measure", items: () => [["section", "Section analysis", "Look inside with several planes, and keep them", () => {
      why = told = "";
      // The one square to an axis goes on as the first plane.
      const now = page.section;
      if (!list.length && now.length) list = now.map((c, i) => ({ id: i + 1, origin: V.mul(c.normal, c.at), normal: c.normal, by: 0, rx: 0, ry: 0, flip: false, hidden: false, slice: null }));
      on = true;
      page.open(me);
      if (list.length) show();
      read();
    }]] },
    changed: opened => { if (opened) { list = []; name = ""; hatch = true; page.section = []; } if (on) read(); },
    closed: () => { on = false; },
    click: hit => { if (hit.body != null) face(hit); },
    render: () => {
      // It was turned off below the view.
      if (list.some(p => !p.hidden) && !page.section.length) list = [];
      const planes = page.state.constructions?.filter(c => c.kind === "plane") || [];
      const laid = el("select", { id: "sections-laid", onchange: () => { const c = planes.find(c => String(c.id) === laid.value); if (c) add(c.at, V.cross(c.x, c.y)); } }, el("option", { value: "", textContent: "A construction plane…" }), ...planes.map(c => el("option", { value: String(c.id), textContent: page.state.features.find(f => f.id === c.id)?.name || "Plane" })));
      laid.setAttribute("aria-label", "A construction plane");
      const typed = page.field("Name", name, x => { name = x; });
      return [
        el("h3", { textContent: "Section analysis" }),
        el("p", { className: "dim", textContent: "Click a flat face to cut along it, or cut square to an axis." }),
        el("div", { className: "acts" }, ...Object.entries(AXES).map(([t, n]) => b(t, () => axis(n), "Cut square to " + t))),
        ...(planes.length ? [laid] : []),
        ...list.map(plane),
        ...(list.length ? [tick("sections-hatch", "Stripes on the cut faces", hatch, x => { hatch = x; show(); }), el("h4", { textContent: "Keep it in the design" }), typed, el("div", { className: "acts" }, b("Keep it", () => (name ? keep() : ((why = "Give it a name first."), page.redraw())), "Under this name; one of the same name is replaced"))] : []),
        ...(saved.length ? [el("h4", { textContent: "Sections the design keeps" }), el("ul", { className: "list" }, ...saved.map(s => el("li", {}, el("button", { className: "link", textContent: s.name, title: "Show it", onclick: () => take(s) }), el("span", { className: "dim", textContent: ` · ${s.planes.length} plane${s.planes.length === 1 ? "" : "s"}` }),
          el("div", { className: "acts" }, b("Rename", () => { const to = name; if (!to || to === s.name) { why = `Type the new name of ${s.name} in the field above, then choose this again.`; return page.redraw(); } change("Renaming the section", { act: "rename", name: s.name, to }, `${s.name} is ${to} now.`); }, "To the name typed above"), b("Delete", () => change("Deleting the section", { act: "delete", name: s.name }, `${s.name} is no longer kept.`))))))] : []),
        ...(saved.length && !list.length ? [typed] : []),
        ...(told ? [el("p", { role: "status", textContent: told })] : []), el("p", { className: "bad", id: "sections-why", role: "alert", textContent: why }),
        el("div", { className: "end" }, ...(list.length ? [b("Show all", () => { list = []; show(); }, "Take the planes away")] : []), b("Close", () => page.close(), "The picture stays cut until it is turned off below the view")),
      ];
    },
  };
  return me;
};
