// What a person draws on a sheet: lines, rectangles, circles and arcs, fills of their outlines, and symbols of the
// drawing's own. The engine part is engine/drawing_drawn.mbt; the panel around it is drawings.js.

const LOOKS = [["solid", "All black"], ["lines", "Lines at 45°"], ["cross", "Crossed lines"]];
const NAMES = { Line: "Line", Circle: "Circle", Arc: "Arc", Ellipse: "Ellipse", Spline: "Spline", Conic: "Conic" };

export default ({ page, act, row, pick, tick, on, sheet, say, redraw, begin }) => {
  const { el } = page;
  const fill = { look: "solid", pen: "0.18" }, grid = { step: "1" }, make = { name: "", text: false }, put = { symbol: null, scale: "1", angle: "0", answers: {} }, open = {};
  let refill = null; // the fill that goes to another outline
  let inches = false, naming = null, edit = null; // the placed symbol whose fields are open: { id, scale, angle, answers }
  const number = text => { const t = String(text).trim().replace(",", "."); return t === "" ? NaN : +t; };
  const dim = textContent => el("p", { className: "dim", textContent });
  const fold = (key, title, ...inner) => el("details", { id: "drawings-fold-" + key, open: !!open[key], ontoggle: e => { open[key] = e.target.open; } }, el("summary", { textContent: title }), ...inner);
  const looks = () => [...LOOKS, ...(sheet().patterns || []).filter(p => !["LINES_45", "CROSS_HATCH"].includes(p.name)).map(p => [p.id, p.about ? `${p.name}: ${p.about}` : p.name])];
  /** How a new or a changed fill looks, as the engine takes it. */
  const asLook = f => { const pen = number(f.pen); if (f.look !== "solid" && !(pen > 0 && pen <= 5)) throw new Error("The width of the lines is a number of millimetres up to 5."); return f.look === "solid" ? { look: "solid" } : { look: f.look, pen }; };
  const lookFields = (f, changed = () => redraw()) => [
    pick("Filled", f.look, looks(), v => { f.look = v; changed(); }),
    ...(f.look === "solid" ? [] : [page.field("Width of its lines, in mm", f.pen, v => { f.pen = v; })]),
  ];
  const asPlace = p => { const scale = number(p.scale), angle = number(p.angle); if (!(scale > 0)) throw new Error("The scale of a symbol is a number above 0."); if (!Number.isFinite(angle)) throw new Error("The angle is a number of degrees."); return { scale, angle, answers: { ...p.answers } }; };
  const placeFields = (p, prompts) => [
    ...prompts.map(key => page.field(prompts.length > 1 || key !== "text" ? `Its text "${key}"` : "Its text", p.answers[key] || "", v => { p.answers[key] = v; })),
    page.field("Scale of the symbol", p.scale, v => { p.scale = v; }), page.field("Turned by, in degrees", p.angle, v => { p.angle = v; }),
  ];
  const symbol = id => (sheet().symbols || []).find(s => s.id === id);

  const onGrid = p => { const step = number(grid.step); return step > 0 ? p.map(x => +(Math.round(x / step) * step).toFixed(6)) : p; };
  /** The place a click means: an end of a line that is near, or the next point of the grid. */
  function snapped(p, near) {
    let best = null, far = near;
    for (const s of sheet().shapes || []) for (const q of s.kind === "Circle" ? [] : [s.line[0], s.line.at(-1)]) { const d = Math.hypot(q[0] - p[0], q[1] - p[1]); if (d <= far) { far = d; best = q; } }
    if (best) return best;
    return onGrid(p);
  }
  const gridField = () => page.field("Points lie on a grid of, in mm", grid.step, v => { grid.step = v; }, "Empty: where you click");

  // Clicks on the paper itself, for `hands` of drawings.js: `points` of them end it, or `done` does.
  const shape = (kind, title, points, asks) => ({ title, paper: true, points, ask: n => asks[Math.min(n, asks.length - 1)], what: "Drawing on the sheet", do: "shape", fields: () => [gridField()], more: () => ({ shape: kind }) });
  const hands = {
    lines: { ...shape("line", "New lines", Infinity, ["Click where the line begins.", "Click where it ends, or goes on.", "Click on, or draw the lines. A click on the first point closes the outline."]), done: "Draw the lines", least: 2 },
    rectangle: shape("rectangle", "New rectangle", 2, ["Click one corner.", "Click the other corner."]),
    circle: shape("circle", "New circle", 2, ["Click its middle.", "Click a point of the circle."]),
    arc: shape("arc", "New arc", 3, ["Click where the arc begins.", "Click a point it goes through.", "Click where it ends."]),
    fill: { title: "Fill an outline", paper: true, free: true, points: 1, ask: () => "Click inside a closed shape on the sheet.", what: "Filling the outline", do: "fill", fields: () => lookFields(fill), more: () => asLook(fill) },
    move_fill: { title: "Fill another outline instead", paper: true, free: true, points: 1, ask: () => "Click inside the shape on the sheet that is to be filled.", what: "Changing the fill", do: "move_fill", more: () => ({ fill: refill }) },
    point_symbol: { title: "Put the symbol on a part", picks: 1, place: true, ask: n => (n ? "Click where the symbol goes." : "Click the line or the corner of a view that it belongs to. It moves with it."), what: "Placing the symbol", fields: () => placeFields(put, symbol(put.symbol)?.prompts || []), more: () => ({ symbol: put.symbol, ...asPlace(put) }) },
    place_symbol: { title: "Put the symbol on the sheet", paper: true, points: 1, ask: () => "Click where its middle goes.", what: "Placing the symbol", do: "place_symbol", fields: () => [...placeFields(put, symbol(put.symbol)?.prompts || []), gridField()], more: () => ({ symbol: put.symbol, ...asPlace(put) }) },
  };

  /** The corners of what is being drawn, up to the pointer: for the line over the paper. */
  function outline(kind, points) {
    if (points.length < 2) return points;
    const [p, q] = points;
    if (kind === "rectangle") return [p, [q[0], p[1]], q, [p[0], q[1]], p];
    const ring = (c, r, from, sweep) => Array.from({ length: 65 }, (_, i) => [c[0] + r * Math.cos(from + (sweep * i) / 64), c[1] + r * Math.sin(from + (sweep * i) / 64)]);
    if (kind === "circle") return ring(p, Math.hypot(q[0] - p[0], q[1] - p[1]), 0, 2 * Math.PI);
    if (kind === "arc" && points.length > 2) {
      const to = points[2], [ux, uy, vx, vy] = [q[0] - p[0], q[1] - p[1], to[0] - p[0], to[1] - p[1]], area = ux * vy - uy * vx;
      if (Math.abs(area) < 1e-9) return points;
      const a = ux * ux + uy * uy, b = vx * vx + vy * vy, c = [p[0] + (vy * a - uy * b) / (2 * area), p[1] + (ux * b - vx * a) / (2 * area)];
      const way = x => Math.atan2(x[1] - c[1], x[0] - c[0]), from = way(p), turn = (way(to) - from + 4 * Math.PI) % (2 * Math.PI);
      return ring(c, Math.hypot(p[0] - c[0], p[1] - c[1]), from, area > 0 ? turn : turn - 2 * Math.PI);
    }
    return points;
  }

  /** The things drawn on the sheet, for choosing and dragging. */
  const box = line => [0, 1].map(k => Math.min(...line.map(p => p[k]))).concat([0, 1].map(k => Math.max(...line.map(p => p[k]))));
  const things = now => [...(now.shapes || []).map(s => ({ ...s, what: "shape", box: box(s.line) })), ...(now.fills || []).map(f => ({ ...f, what: "fill" })), ...(now.placed || []).map(s => ({ ...s, what: "placed" }))];
  /** Whether `p` is on a shape's own line, `near` as far as counts. */
  function touches(x, p, near) {
    return x.line.some((q, i) => {
      const o = x.line[i - 1];
      if (!o) return false;
      const [dx, dy] = [q[0] - o[0], q[1] - o[1]], t = Math.min(1, Math.max(0, ((p[0] - o[0]) * dx + (p[1] - o[1]) * dy) / (dx * dx + dy * dy || 1)));
      return Math.hypot(o[0] + t * dx - p[0], o[1] + t * dy - p[1]) <= near;
    });
  }

  /** Put what was dragged `by` from where it was; false for what is not of here. */
  function shift(x, by) {
    if (x.what === "shape") return act("Moving the shape", { do: "move_shape", drawing: on().drawing, sketch: x.sketch, curve: x.curve, at: onGrid(by) });
    if (x.what === "fill") return say("A fill stays with its outline: move the lines round it.");
    if (x.what === "placed") {
      const from = x.view ? sheet().views.find(v => v.id === x.view)?.at : [0, 0];
      return from ? act("Moving the symbol", { do: "set_symbol_place", drawing: on().drawing, placed: x.id, at: onGrid(x.at.map((c, i) => c + from[i] + by[i])) }) : undefined;
    }
    return false;
  }

  /** The panel of what is chosen, or null for what is not of here. */
  function ofThing(x) {
    const here = { drawing: on().drawing };
    if (x.what === "shape") return [
      el("h4", { textContent: NAMES[x.kind] || "Shape" }),
      row(page.button("Remove it", () => act("Removing the shape", { do: "remove_shape", ...here, sketch: x.sketch, curve: x.curve }))),
      dim("Drag it to put it elsewhere. What ends at the same points goes along."),
    ];
    if (x.what === "fill") {
      const f = { look: LOOKS.find(([k]) => k === { LINES_45: "lines", CROSS_HATCH: "cross" }[sheet().patterns?.find(p => p.id === x.look)?.name])?.[0] || x.look, pen: String(x.pen ?? 0.18) }, set = () => { try { act("Changing the fill", { do: "set_fill", ...here, fill: x.id, ...asLook(f) }); } catch (e) { say(e.message); } };
      return [el("h4", { textContent: "Fill" }), ...lookFields(f, set), row(...(f.look === "solid" ? [] : [page.button("Set the width", set)]), page.button("Fill another outline instead", () => { refill = x.id; begin("move_fill"); }), page.button("Remove the fill", () => act("Removing the fill", { do: "remove_fill", ...here, fill: x.id })))];
    }
    if (x.what === "placed") {
      const s = symbol(x.symbol);
      if (edit?.id !== x.id || edit.of !== x) edit = { id: x.id, of: x, scale: String(+x.scale.toFixed(6)), angle: String(+x.angle.toFixed(4)), answers: { ...x.answers } };
      return [
        el("h4", { textContent: s ? `Symbol ${s.name}` : "Symbol" }), ...placeFields(edit, s?.prompts || []),
        row(page.button("Change the symbol", () => { try { act("Changing the symbol", { do: "set_symbol_place", ...here, placed: x.id, ...asPlace(edit) }); } catch (e) { say(e.message); } }), page.button("Remove the symbol", () => act("Removing the symbol", { do: "remove_symbol_place", ...here, placed: x.id }))),
        dim("Drag it to put it elsewhere."),
      ];
    }
    return null;
  }

  function patternFile() {
    const x = el("input", { type: "file", id: "drawings-file", accept: ".pat,text/plain", hidden: true, onchange: async () => { const f = x.files[0]; x.remove(); if (f) act("Taking the patterns", { do: "patterns", drawing: on().drawing, inches }, new Uint8Array(await f.arrayBuffer())); } });
    document.querySelector("#drawings-file")?.remove();
    document.body.append(x);
    x.click();
  }

  /** Beside the views: draw, fill, and the drawing's own symbols. */
  function ofSheet() {
    const now = sheet();
    if (!now) return [];
    const here = on(), drawn = now.shapes?.length || 0, symbols = now.symbols || [], patterns = now.patterns || [], b = (kind, text) => page.button(text, () => begin(kind));
    return [
      fold("draw", drawn ? `Drawn on the sheet (${drawn})` : "Draw on the sheet",
        row(b("lines", "Lines"), b("rectangle", "Rectangle"), b("circle", "Circle"), b("arc", "Arc")),
        ...(drawn ? [row(b("fill", "Fill an outline"), page.button("Remove all that is drawn", () => act("Removing what is drawn", { do: "remove_drawn", ...here })))] : []),
        ...(patterns.length ? [el("ul", { className: "list" }, ...patterns.map(p => el("li", {}, el("span", { textContent: p.name }), row(page.button("Remove the pattern", () => act("Removing the pattern", { do: "remove_pattern", drawing: here.drawing, pattern: p.id }))))))] : []),
        tick("The pattern file is in inches", inches, v => { inches = v; }), row(page.button("Patterns from a .pat file…", patternFile))),
      fold("symbols", symbols.length ? `Symbols of your own (${symbols.length})` : "Symbols of your own",
        ...(symbols.length ? [el("ul", { className: "list" }, ...symbols.map(s => el("li", {}, el("span", { textContent: s.name }), row(
          page.button("Put it on the sheet", () => { put.symbol = s.id; put.answers = {}; begin("place_symbol"); }),
          ...(now.views?.length ? [page.button("Put it on a part", () => { put.symbol = s.id; put.answers = {}; begin("point_symbol"); })] : []),
          page.button("Rename", () => { naming = naming?.id === s.id ? null : { id: s.id, name: s.name }; redraw(); }),
          page.button("Remove it everywhere", () => act("Removing the symbol", { do: "remove_symbol", drawing: here.drawing, symbol: s.id, placed: true }))), ...(naming?.id === s.id ? [page.field("Its new name", naming.name, v => { naming.name = v; }), row(page.button("Give it the name", () => { if (!naming.name.trim()) return say("Give the symbol a name."); act("Renaming the symbol", { do: "rename_symbol", drawing: here.drawing, symbol: s.id, name: naming.name }).then(fine => { if (fine) naming = null; redraw(); }); }))] : []))))] : []),
        ...(drawn ? [page.field("Name of a new symbol", make.name, v => { make.name = v; }), tick("With a text that each place has of its own", make.text, v => { make.text = v; }),
          row(page.button("Make a symbol of all that is drawn", () => { if (!make.name.trim()) return say("Give the symbol a name."); act("Making the symbol", { do: "symbol", ...here, name: make.name, text: make.text }).then(fine => { if (fine) make.name = ""; redraw(); }); }))]
          : [dim("Draw the symbol on the sheet first, with lines, circles and arcs.")])),
    ];
  }

  /** On the sheet: fills that SolidCraft may refuse. */
  function warning() {
    const n = sheet()?.at_risk?.length || 0;
    return n ? [el("div", { id: "drawings-at-risk", className: "warn" }, el("p", { textContent: `SolidCraft 0.70 may refuse to export this sheet: lines of the pattern run exactly through a corner or along a side of ${n === 1 ? "a filled outline" : `${n} filled outlines`}, or a dash ends exactly on it. The design still opens there. To be safe, move the shape a little or fill it another way.` }))] : [];
  }

  return { warning, hands, snapped, outline, things, touches, shift, ofThing, ofSheet };
};
