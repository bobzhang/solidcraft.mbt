// Sketches in space: lines, arcs and curves through places given by three coordinates, typed or clicked at the
// corners of bodies, for pipes, sweeps and frames. The engine's side is demo/engine/spatial.mbt.
const KINDS = [["line", "Lines from point to point"], ["spline", "A smooth curve through the points"], ["arc", "An arc: start, a point on it, end"], ["control", "A curve pulled by the points"], ["point", "Points"]];
const NAMES = { line: "Line", spline: "Smooth curve", arc: "Arc", control: "Curve by control points", point: "Point" }, AXES = [["", "Nothing"], ["x", "X"], ["y", "Y"], ["z", "Z"]];
const BLUE = [64, 140, 255], ORANGE = [240, 150, 40], GREY = [120, 160, 220];

export default page => {
  const { el } = page;
  let on = false, facts = { sketches: [], curves: [] }, sketch = "", kind = "line", points = [["", "", ""], ["", "", ""]], next = 0, draft = null, why = "", told = "", turn = 0, chosen = null, edited = null, sure = false;
  const p = (text, className = "dim", id = "") => el("p", { className, id, textContent: text.replace(/`([^`]*)`/g, "“$1”") });
  const pick = (id, text, value, options, change) => { const s = el("select", { id: "space-" + id, onchange: () => change(s.value) }, ...options.map(([v, t]) => el("option", { value: v, textContent: t, selected: v === value }))); return el("div", { className: "field" }, el("label", { htmlFor: s.id, textContent: text }), s); };
  const full = row => row.every(t => t.trim()), curve = () => facts.curves?.find(c => c.id === chosen);
  const size = () => page.state.unitSize || 1;
  async function read() {
    const of = page.state;
    try {
      const got = await page.call("space_facts", sketch || "null");
      if (!on || of !== page.state) return;
      if (got.error) why = got.error; else facts = { curves: [], ...got };
      if (sketch && got.sketch == null) { sketch = ""; }
      if (!curve()) { chosen = null; edited = null; } else edited = curve().points.map(t => [...t]);
    } catch (e) { why = e.message; }
    show(); page.redraw(); look();
  }
  /** What the points typed so far would draw. */
  async function look() {
    const mine = ++turn, given = points.filter(full);
    if (!given.length) { draft = null; return show(); }
    try {
      const got = await page.call("space_try", JSON.stringify({ sketch: sketch ? +sketch : null, kind, points: given }));
      if (mine !== turn || !on) return;
      draft = got.error ? { lines: [], at: [], why: got.error } : got;
    } catch (e) { if (mine !== turn) return; draft = { lines: [], at: [], why: e.message }; }
    show(); hint();
  }
  const enough = () => { const n = points.filter(full).length; return kind === "arc" ? n === 3 : n >= { line: 2, spline: 2, control: 3, point: 1 }[kind]; };
  const hint = () => { const h = document.getElementById("space-why"); if (h) { h.textContent = (enough() || draft?.lines.length === 0 && !/needs/.test(draft.why || "") ? draft?.why || "" : "").replace(/^Expression: (.)/, (all, a) => a.toUpperCase()).replace(/`([^`]*)`/g, "“$1”"); h.hidden = !h.textContent; } };
  /** Whether the sketch lies in a component that isn't where it was made. */
  const moved = () => facts?.place?.some((r, i) => r.some((x, k) => Math.abs(x - (i === k ? 1 : 0)) > 1e-9));
  /** A place as a short cross, so that a point shows from every side. */
  const cross = (at, color) => { const r = Math.max(...page.state.bodies.flatMap(b => b.max ? b.max.map((x, i) => x - b.min[i]) : []), ...spread()) / 60 || 1; return [0, 1, 2].map(k => ({ points: [-1, 1].map(s => at.map((x, i) => x + (i === k ? s * r : 0))), color, width: 2, over: true })); };
  const spread = () => { const all = [...(facts.curves || []).flatMap(c => c.line), ...(draft?.at || [])]; return all.length > 1 ? [0, 1, 2].map(i => Math.max(...all.map(q => q[i])) - Math.min(...all.map(q => q[i]))) : [60]; };
  function show() {
    if (!on) return;
    const lines = [];
    for (const c of facts.curves || []) { const color = c.id === chosen ? ORANGE : GREY; if (c.line.length === 1) lines.push(...cross(c.line[0], color)); else lines.push({ points: c.line, color, width: c.id === chosen ? 4 : 2.5, over: true }); }
    for (const l of draft?.lines || []) if (l.length > 1) lines.push({ points: l, color: BLUE, width: 3, over: true });
    for (const at of draft?.at || []) lines.push(...cross(at, BLUE));
    page.mark({ lines });
  }
  async function change(what, asked, done) {
    why = told = ""; sure = false;
    try { await page.change(what, "space_do", JSON.stringify(asked)); told = done; return true; } catch (e) { why = e.message; page.redraw(); return false; }
  }
  async function draw() {
    const given = points.filter(full), was = new Set(facts.sketches.map(s => s.id)), own = !sketch;
    if (!await change("Drawing in space", { do: "draw", sketch: sketch ? +sketch : null, kind, points: given }, `${{ line: given.length === 2 ? "The line is" : "The lines are", spline: "The curve is", control: "The curve is", arc: "The arc is", point: given.length === 1 ? "The point is" : "The points are" }[kind]} drawn. Pipe, Sweep and Frame Member can follow ${kind === "point" ? "curves of this sketch" : "it"}.`)) return;
    // Going on from the end, as a pipe is mostly drawn piece by piece.
    points = kind === "point" ? [["", "", ""]] : [given.at(-1), ["", "", ""]]; next = kind === "point" ? 0 : 1; if (kind === "arc") points.push(["", "", ""]);
    draft = null;
    if (own) { const got = await page.call("space_facts", "null"); sketch = String((got.sketches || []).find(s => !was.has(s.id))?.id ?? ""); }
    read();
  }
  async function move() {
    const c = curve(), to = edited.map((row, i) => row.some((t, k) => t.trim() !== c.points[i][k]) ? row : null);
    if (to.every(t => !t)) { why = ""; told = "Nothing was changed."; return page.redraw(); }
    if (await change("Moving points", { do: "move", sketch: +sketch, curve: c.id, points: to }, "Moved, with all that is joined there.")) read();
  }
  const three = (row, i, name, given) => el("div", { className: "field", style: "display:flex;gap:4px;align-items:center" }, el("span", { className: "dim", style: "flex:none;width:18px", textContent: i + 1 }), ...["x", "y", "z"].map((a, k) => { const x = el("input", { type: "text", id: `space-${name}-${i}-${a}`, ariaLabel: `${a} of point ${i + 1}`, placeholder: a, value: row[k], spellcheck: false, style: "min-width:0;flex:1", onfocus: () => { if (name === "point") next = i; }, oninput: () => { row[k] = x.value; given(); } }); return x; }));
  function button() { const b = document.getElementById("space-draw"); if (b) b.disabled = !enough(); }
  function drawing() {
    const unit = page.state.units || "mm";
    return [pick("kind", "Draw", kind, KINDS, k => { kind = k; const least = { arc: 3, control: 3, point: 1 }[k] || 2; while (points.length < least) points.push(["", "", ""]); if (k === "arc") points.length = 3; next = Math.max(0, points.findIndex(r => !full(r))); page.redraw(); look(); }),
      p(`Coordinates in ${unit}${moved() ? ", counted from the component's own zero" : ""}; a formula with parameters works too. A click on a body takes the nearest corner for the next empty point.`),
      ...points.map((row, i) => three(row, i, "point", () => { button(); look(); for (const id of ["space-told", "space-error"]) document.getElementById(id)?.remove(); })),
      el("div", { className: "acts" }, ...(kind === "arc" ? [] : [page.button("One more point", () => { points.push(["", "", ""]); next = points.length - 1; page.redraw(); document.getElementById(`space-point-${next}-x`)?.focus(); })]), ...(points.length > 1 && kind !== "arc" ? [page.button("One less", () => { points.pop(); next = Math.min(next, points.length - 1); page.redraw(); look(); })] : [])),
      el("p", { id: "space-why", className: "bad", hidden: true }),
      el("div", { className: "acts" }, Object.assign(page.button(sketch ? "Draw it" : "Draw it in a new sketch", draw, true), { id: "space-draw", disabled: !enough() }))];
  }
  function list() {
    if (!facts.curves?.length) return [];
    const c = curve(), counts = {};
    const out = [el("h4", { textContent: "In this sketch" }), el("ul", { className: "list", id: "space-list" }, ...facts.curves.map(x => { const n = counts[x.kind] = (counts[x.kind] || 0) + 1; return el("li", { className: x.id === chosen ? "on" : "" }, el("button", { className: "link", textContent: `${NAMES[x.kind]} ${n}${x.axis ? `, along ${x.axis.toUpperCase()}` : ""}`, onclick: () => { chosen = chosen === x.id ? null : x.id; edited = curve()?.points.map(t => [...t]); why = told = ""; sure = false; show(); page.redraw(); } })); }))];
    if (c) out.push(...edited.map((row, i) => three(row, i, "move", () => {})),
      ...(c.kind === "line" ? [pick("axis", "Keep it along", c.axis || "", AXES, a => change("Keeping a line along an axis", { do: "axis", sketch: +sketch, curve: c.id, axis: a }, a ? `The line stays along ${a.toUpperCase()}.` : "The line is free.").then(read))] : []),
      el("div", { className: "acts" }, page.button("Move the points", move), page.button(sure ? "Yes, remove it" : "Remove", () => { if (!sure) { sure = true; return page.redraw(); } const id = c.id; chosen = null; change("Removing a curve", { do: "remove", sketch: +sketch, curves: [id] }, "It is removed. Undo brings it back.").then(read); })));
    return out;
  }
  /** The corner of a body nearest to a click, in the coordinates of the sketch. */
  async function corner(hit) {
    if (!hit.point) return;
    let at = hit.point;
    try { const got = await page.call("space_corner", hit.body, JSON.stringify(hit.point), hit.edge ?? -1); if (got.at) at = got.at; } catch { /* the place clicked will do */ }
    const m = facts.place, d = m ? at.map((x, i) => x - m[i][3]) : at, own = m ? [0, 1, 2].map(k => m[0][k] * d[0] + m[1][k] * d[1] + m[2][k] * d[2]) : d;
    if (next >= points.length) { if (kind === "arc") return; points.push(["", "", ""]); next = points.length - 1; }
    points[next] = own.map(x => String(+(x / size()).toFixed(6)));
    next = points.findIndex((r, i) => i > next && !full(r)); if (next < 0) next = points.length;
    why = told = ""; page.redraw(); look();
  }
  const me = {
    name: "spatial",
    icons: { spatial: '<path d="M4 18 10 7l5 8 5-10"/><circle cx="4" cy="18" r="1.6"/><circle cx="10" cy="7" r="1.6"/><circle cx="15" cy="15" r="1.6"/><circle cx="20" cy="5" r="1.6"/>' },
    menu: { title: "Create", icon: "hole", items: () => [["spatial", "3D Sketch", "Lines, arcs and curves in space, for pipes, sweeps and frames", () => { on = true; why = told = ""; chosen = null; page.open(me); read(); }]] },
    changed: opened => { if (opened) { sketch = ""; chosen = null; draft = null; told = ""; } if (on) read(); },
    closed: () => { on = false; draft = null; },
    bodies: () => true,
    click: hit => { if (hit.body != null) corner(hit); },
    render: () => [el("h3", { textContent: "3D Sketch" }),
      pick("sketch", "Sketch", sketch, [["", "A new one"], ...(facts.sketches || []).map(s => [String(s.id), s.name])], v => { sketch = v; chosen = null; why = told = ""; read(); }),
      ...drawing(), ...(told ? [p(told, "good", "space-told")] : []), ...(why ? [p(why, "bad", "space-error")] : []), ...list(),
      el("div", { className: "acts" }, page.button("Close", () => page.close()))],
  };
  return me;
};
