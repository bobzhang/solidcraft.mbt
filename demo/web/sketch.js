// Drawing sketches on the 3D view. The engine (demo/engine/sketching.mbt) holds the sketch and
// solves it after every change; this file turns the pointer into what it is asked, and draws
// what it answers over the view.
import { V } from "./camera.js";
import { ANCHORS, CHOICES, FIRST, profileOf } from "./profiles.js";

/** What was copied last, for as long as the page is open, and where. */
let copied = null;
/** The sketch `from` is the step `to` of the design now. */
export const keptAs = (from, to) => { if (!copied) return; if (copied.home?.sketch === from) copied.home = { ...copied.home, sketch: to }; if (copied.sketch === from) copied.sketch = to; };
const MOD = /Mac|iP/.test(navigator.platform) ? "⌘" : "Ctrl+";
const NEAR = 9; // px: what counts as on a point or a curve
export const SKETCH_TOOLS = {
  select: { title: "Select", key: "s", hint: "Drag a point to move it. Click points, curves or marks to select them, or drag a box round them: to the left it takes all it touches. Double-click a size to change it." },
  line: { title: "Line", key: "l", hint: "Click from point to point. Esc or a double click ends the chain." },
  rectangle: { title: "Rectangle", key: "r", hint: "Click two opposite corners." },
  middle: { title: "Centred", key: "m", hint: "Click the middle, then a corner." },
  circle: { title: "Circle", key: "c", hint: "Click the centre, then a point of the rim." },
  arc: { title: "Arc", key: "a", hint: "Click both ends, then a point between them." },
  spline: { title: "Spline", key: "p", hint: "Click the points it runs through. A double click or Enter ends it; the first point closes it." },
  dimension: { title: "Dimension", key: "d", hint: "Click a curve, two points or two lines, then where the size goes." },
  // Behind a menu each; `ask` are sizes and choices the panel has for the tool.
  // `clicks`: how many places the shape takes, which the engine turns into it.
  point: { menu: "Curves", title: "Point", clicks: 1, tip: "A place to measure from or to join to", hint: "Click where the point goes." },
  midline: { menu: "Curves", title: "Line from its middle", clicks: 2, tip: "Its middle stays where you put it", hint: "Click the middle of the line, then one end." },
  arc_centre: { menu: "Curves", title: "Arc about a centre", clicks: 3, turns: true, tip: "From its centre and both ends", hint: "Click the centre, then one end, then go round to the other end." },
  arc_tangent: { menu: "Curves", title: "Tangent arc", clicks: 2, tip: "Goes on smoothly from a line or an arc", hint: "Click the end of a line, an arc or a spline, then where the arc ends." },
  circle_two: { menu: "Curves", title: "Circle across two points", clicks: 2, tip: "From one side to the other", hint: "Click two opposite points of the rim." },
  circle_three: { menu: "Curves", title: "Circle through three points", clicks: 3, tip: "What you click on stays on it", hint: "Click three points of the rim." },
  control: { menu: "Curves", title: "Spline by control points", many: true, tip: "The points pull it, it doesn't go through them", hint: "Click its control points. A double click or Enter ends it; the first point closes it.", ask: [["degree", "Degree"], ["hull", "With its control polygon"]] },
  conic: { menu: "Curves", title: "Conic", clicks: 3, tip: "Between two points, drawn towards a third", hint: "Click both ends, then the point its ends aim at.", ask: [["rho", "Fullness, from 0 to 1"]] },
  equation: { menu: "Curves", title: "Curve from formulas", types: true, tip: "A wave, a spiral, a gear flank\u2026", hint: "Type the formulas; parameters can be in them. sin, cos and tan take degrees: write rad after a number for radians. Then press Enter.", ask: [["given", "Given as", [["plain", "y as a formula of x"], ["both", "x and y as formulas of t"]]], ["fyx", "y =", null, z => z.given === "plain"], ["fx", "x =", null, z => z.given === "both"], ["fy", "y =", null, z => z.given === "both"], ["start", z => `${z.given === "plain" ? "x" : "t"} from`], ["end", "to"], ["near", "Stays this close to them"], ["lengths", z => `${z.given === "plain" ? "x" : "t"} is a length, not a plain number`]] },
  listed: { menu: "Curves", title: "Spline from a list of points", types: true, tip: "Measured points, or knots and weights", hint: "Paste the points, one on a line: across, up. Then press Ctrl or \u2318 and Enter.", ask: [["list", "Points", "long"], ["as", "The curve goes", [["near", "through as few as it needs"], ["pull", "towards them, by control points"]]], ["off", "The others may be this far off", null, z => z.as === "near"], ["order", "Degree", null, z => z.as === "pull"], ["knots", "Knots (empty: even)", null, z => z.as === "pull"], ["weights", "Weights (empty: equal)", null, z => z.as === "pull"], ["loop", "Closed"]] },
  blend: { menu: "Curves", title: "Blend", ends: true, tip: "A smooth curve from one end to another", hint: "Click near the end of a curve, then near the end of another.", ask: [["bend", "Go over without a change of bend"]] },
  guide: { menu: "Curves", title: "Construction line", tip: "Level, at an angle, along a line, touching a curve\u2026", hint: z => GUIDES[z.way].hint, ask: [["way", "How it runs", () => Object.entries(GUIDES).map(([k, g]) => [k, g.title])], ["tilted", "Angle", null, z => z.way === "angle"], ["apart", "Distance (empty: through the click)", null, z => ["horizontal", "vertical", "parallel"].includes(z.way)], ["long", "Length (empty: endless)", null, z => ["horizontal", "vertical", "angle", "parallel", "perpendicular"].includes(z.way)]] },
  axes: { menu: "Curves", title: "Axes", acts: true, tip: "Two endless lines through the middle of the sketch", hint: "" },
  project: { menu: "Curves", title: "Project", key: "j", tip: "Outlines of a body that follow it", hint: "Click a face or an edge of a body. Its outline stays with it when the body changes." },
  intersect: { menu: "Curves", title: "Intersect", tip: "Where a body goes through the sketch", hint: z => z.cuts === "face" ? "Click a face or an edge that goes through this sketch." : "Click a body that goes through this sketch.", ask: [["cuts", "Outline of", () => [["body", "The whole body"], ["face", "One face or edge"]]]] },
  touch_two: { menu: "Curves", title: "Circle touching two curves", touch: 2, tip: "With a radius you type", hint: "Click two lines, arcs or circles for it to touch, near where it should go.", ask: [["radius", "Radius"]] },
  touch_three: { menu: "Curves", title: "Circle touching three curves", touch: 3, tip: "Its size comes from them", hint: "Click three lines, arcs or circles for it to touch." },
  rectangle_three: { menu: "Shapes", title: "Turned rectangle", clicks: 3, tip: "From one side at any angle", hint: "Click both ends of one side, then where the opposite side goes." },
  rectangle_edge: { menu: "Shapes", title: "Rectangle from the middle of a side", clicks: 3, tip: "That side stays centred there", hint: "Click the middle of a side, then its end, then where the opposite side goes." },
  rectangle_rounded: { menu: "Shapes", title: "Rounded rectangle", clicks: 2, tip: "One radius for its four corners", hint: "Click two opposite corners.", ask: [["corner", "Radius of the corners"]] },
  polygon: { menu: "Shapes", title: "Polygon", key: "n", tip: "Equal sides about a middle", hint: "Click the middle, then a corner.", ask: [["sides", "Sides"], ["outside", "Size it to its sides, not its corners"]] },
  slot: { menu: "Shapes", title: "Slot", key: "w", tip: "Two lines with round ends", hint: "Click the middle of each round end, then beside them for the width.", ask: [["whole", "Click the outer ends instead"]] },
  polygon_edge: { menu: "Shapes", title: "Polygon on a side", clicks: 2, tip: "Equal sides, from both ends of one", hint: "Click both ends of a side. The polygon goes on the left of it.", ask: [["sides", "Sides"]] },
  slot_middle: { menu: "Shapes", title: "Slot from its middle", clicks: 3, tip: "Its middle stays where you put it", hint: "Click the middle, then the middle of a round end, then beside them for the width." },
  slot_arc: { menu: "Shapes", title: "Arc slot through three points", clicks: 4, tip: "A slot that bends", hint: "Click the middle of each round end, then a point the slot runs through, then its edge for the width." },
  slot_arc_centre: { menu: "Shapes", title: "Arc slot about a centre", clicks: 4, turns: true, tip: "A slot that bends", hint: "Click the centre of the bend, then the middle of one round end, go round to the other, then click its edge for the width." },
  text: { menu: "Shapes", title: "Text", tip: "Letters to raise, sink or cut", hint: "Click where the first line begins.", ask: [["words", "Text", "lines"], ["height", "Height of the capitals"], ["tilt", "Turned by"], ["align", "The place clicked is", [["left", "Where it begins"], ["center", "Its middle"], ["right", "Where it ends"]]]] },
  drawing: { menu: "Shapes", title: "Insert a drawing", tip: "The curves of a DXF or an SVG file", hint: "Choose the file, then click where it goes.", ask: [["fit", "Its size", [["drawn", "As drawn"], ["factor", "Times a factor"], ["width", "By its width"], ["height", "By its height"]]], ["many", z => ({ factor: "Factor", width: "Width", height: "Height" })[z.fit], "", z => z.fit !== "drawn"], ["spin", "Turned by (degrees)"], ["held", "The place clicked is", [["middle", "Its middle"], ["corner", "Its lower left corner"], ["sheet", "The lower left corner of its page"]]], ["simple", "Simplified within (mm, 0 for not at all)"], ["joined", "Joins ends closer than (mm)"], ["group", "Its curves stay together"], ["fixed", "Its curves can't move"]] },
  airfoil: { menu: "Shapes", title: "Insert a wing section", tip: "The points of a .dat file as an outline, for wings and propellers", hint: "Choose the file, then click where it goes.", ask: [["chord", "Length from nose to tail"], ["pivot", "Held at this share of it (0 nose, 1 tail)"], ["spin", "Turned by (degrees)"], ["flipped", "Upside down"], ["merge", "Leaves out points closer than (mm)"]] },
  profile: { menu: "Shapes", title: "Insert Profile", tip: "The section of a tube, an angle or a beam", hint: "Choose the section, then click where it goes.", ask: [...CHOICES, ["anchor", "The place clicked is", ANCHORS], ["spun", "Turned by"], ["held_fast", "Fix it, so that it keeps its shape"]] },
  ellipse: { menu: "Shapes", title: "Ellipse", key: "v", tip: "From its middle and its two axes", hint: "Click the middle, the end of one axis, then a point the curve goes through." },
  trim: { menu: "Edit", title: "Trim", key: "t", tip: "Cut a piece away, up to the next crossings", hint: "Point at a piece: what would go is red. Click to cut it away, or drag a line across all that should go." },
  extend: { menu: "Edit", title: "Extend", key: "e", tip: "Let a line or arc run on to the next curve", hint: "Point near the end of a line or an arc: what would come is shown. Click to add it." },
  break: { menu: "Edit", title: "Break", key: "b", tip: "Cut a curve in pieces where others cross it", hint: "Click a curve to break it at the crossings on either side." },
  fillet: { menu: "Edit", title: "Fillet", key: "g", tip: "Round a corner", hint: "Click a corner, or two curves one after the other.", ask: [["radius", "Radius"]] },
  chamfer: { menu: "Edit", title: "Chamfer", key: "h", tip: "Cut a corner off", hint: "Click a corner, or two lines one after the other.", ask: [["cut", "Distance"], ["second", "Other distance (empty: the same)"], ["slant", "Or an angle to the first side"]] },
  offset: { menu: "Edit", title: "Offset", key: "o", tip: "The same curves, a distance away", hint: "Click a curve; those joined to it come along. Then click on the side where the new ones go.", ask: [["distance", "Distance"], ["both", "On both sides"], ["single", "Only the curve clicked"]] },
  // `picks`: they begin with curves, then take a place (or, with `at` false, none).
  move: { menu: "Change", picks: true, title: "Move", tip: "By two clicks, or by numbers", hint: "Click the curves and press Enter. Then click a point to move from and one to move to, or type how far and press Enter.", ask: [["dx", "To the right"], ["dy", "Up"], ["copy", "Leave a copy where it was"]], now: "Now click where to move from, then where to." },
  turn: { menu: "Change", picks: true, title: "Turn", tip: "About a point", hint: "Click the curves and press Enter. Then click the point to turn them about.", ask: [["angle", "Angle"], ["copy", "Leave a copy where it was"]], now: "Now click the point to turn about." },
  scale: { menu: "Change", picks: true, title: "Scale", tip: "Larger or smaller, with its sizes", hint: "Click the curves and press Enter. Then click the point that stays.", ask: [["factor", "Factor"]], now: "Now click the point that stays." },
  rows: { menu: "Change", picks: true, title: "Pattern in rows", tip: "Copies that follow the first", hint: "Click the curves and press Enter. Press Enter again for rows along the sketch, or click a line for rows along that.", ask: [["count", "Along"], ["spacing", "Distance along"], ["count2", "Across"], ["spacing2", "Distance across"]], now: "Press Enter for rows along the sketch, or click a line to go along." },
  round: { menu: "Change", picks: true, title: "Pattern round a point", tip: "Copies that follow the first", hint: "Click the curves and press Enter. Then click the middle.", ask: [["number", "How many"], ["over", "Over an angle of"]], now: "Now click the middle." },
  divide: { menu: "Edit", title: "Divide", tip: "Points that share a curve out evenly", hint: "Click a curve. The points stay at their share of its length.", ask: [["segments", "Pieces"]] },
  spline_point: { menu: "Edit", title: "Add a point to a spline", tip: "Where you click it", hint: "Click a spline where the new point goes. Then drag the point with Select." },
  spline_less: { menu: "Edit", title: "Take a point out of a spline", tip: "The others stay", hint: "Click a point of a spline." },
  copy: { menu: "Edit", acts: "copy", chord: "C", title: "Copy", tip: "What is selected, with its constraints and sizes", hint: "" },
  cut: { menu: "Edit", acts: "cut", chord: "X", title: "Cut", tip: "Copy it and take it away", hint: "" },
  paste: { menu: "Edit", acts: "paste", chord: "V", title: "Paste", tip: "Into this sketch, or into another one or another design", hint: "" },
  mirror: { menu: "Change", picks: true, now: "Now click the line to mirror about.", title: "Mirror", key: "i", tip: "Copy curves to the other side of a line", hint: "Click the curves and press Enter, then click the line to mirror about." },
};
/** The ways a construction line can run, and what each has to be clicked in turn. */
const GUIDES = {
  free: { title: "Through two points", takes: ["place", "place"], hint: "Click two points for it to run through." },
  horizontal: { title: "Level", takes: ["place"], hint: "Click a point for it to run through. With a distance, it stays that far from the middle of the sketch, on the side you click." },
  vertical: { title: "Upright", takes: ["place"], hint: "Click a point for it to run through. With a distance, it stays that far from the middle of the sketch, on the side you click." },
  angle: { title: "At an angle", takes: ["place"], hint: "Click a point for it to run through." },
  parallel: { title: "Along a line", takes: ["line", "place"], hint: "Click a line, then a point for the new one to run through. With a distance, it stays that far from the line, on the side you click." },
  perpendicular: { title: "Square to a line", takes: ["line", "place"], hint: "Click a line, then a point for the new one to run through." },
  tangent_at: { title: "Touching a curve where you click", takes: ["touch"], hint: "Click a circle or an arc, or the end of a spline or a conic." },
  tangent_external: { title: "From a point, touching a curve", takes: ["curve", "place"], hint: "Click a circle or an arc near where it should touch, then a point outside it." },
  tangent_two: { title: "Touching two curves", takes: ["curve", "curve", "near"], hint: "Click two circles or arcs. Then point at the line you want and click." },
  bisector: { title: "Halving a corner", takes: ["line", "line", "near"], hint: "Click two lines. Then point at the line you want and click." },
};
/** Tools that change what is drawn: they take curves, not places. */
const EDITS = new Set(["guide", "project", "intersect", "text", "trim", "extend", "break", "fillet", "chamfer", "offset", "mirror", "divide", "touch_two", "touch_three", "move", "turn", "scale", "rows", "round", "blend", "spline_point", "spline_less", "drawing", "airfoil", "profile"]);
/** How many places a click has to give before the shape is there. */
const CLICKS = { arc: 3, slot: 3, ellipse: 3, ...Object.fromEntries(Object.entries(SKETCH_TOOLS).flatMap(([k, t]) => (t.clicks ? [[k, t.clicks]] : []))) };
const NAMES = ["a", "b", "over", "width"];
export const CONSTRAINTS = ["coincident", "horizontal", "vertical", "parallel", "perpendicular", "tangent", "equal", "midpoint", "concentric", "collinear", "symmetric", "curvature", "fix"];
const MARK = { horizontal: "H", vertical: "V", parallel: "∥", perpendicular: "⊥", tangent: "T", equal: "=", midpoint: "△", concentric: "◎", collinear: "⋯", symmetric: "⋈", fixed: "⚓", "point on curve": "○", curvature: "S", "share of the length": "÷" };

/** A curve's path; that of an endless line goes on far past its two points. */
function whole(c) {
  if (!c.endless) return c.path;
  const [a, b] = [c.path[0], c.path.at(-1)], l = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1, d = [((b[0] - a[0]) / l) * 1e4, ((b[1] - a[1]) / l) * 1e4];
  return [[a[0] - d[0], a[1] - d[1]], [b[0] + d[0], b[1] + d[1]]];
}
/** The spline of a degree that its control points pull, as short lines. */
function pulled(p, degree) {
  const d = Math.min(degree, p.length - 1), n = p.length - d;
  if (d < 1) return p;
  const knot = i => Math.min(Math.max(i - d, 0), n), out = [];
  for (let i = 0; i <= 24 * n; i++) {
    const t = i / 24, k = Math.min(Math.floor(t), n - 1) + d, q = Array.from({ length: d + 1 }, (_, j) => p[j + k - d]);
    for (let r = 1; r <= d; r++) for (let j = d; j >= r; j--) {
      const lo = knot(j + k - d), w = (t - lo) / (knot(j + 1 + k - r) - lo);
      q[j] = [0, 1].map(x => (1 - w) * q[j - 1][x] + w * q[j][x]);
    }
    out.push(q[d]);
  }
  return out;
}
/** A natural cubic spline through the points, as short lines: close to what the engine will make. */
function natural(p) {
  const n = p.length;
  if (n < 3) return p;
  const t = [0];
  for (let i = 1; i < n; i++) t.push(t[i - 1] + Math.hypot(p[i][0] - p[i - 1][0], p[i][1] - p[i - 1][1]));
  const bend = [0, 1].map(k => {
    const c = [0], d = [0], m = Array(n).fill(0);
    for (let i = 1; i < n - 1; i++) {
      const h = t[i] - t[i - 1], g = t[i + 1] - t[i], w = 2 * (h + g) - h * c[i - 1];
      c.push(g / w);
      d.push((6 * ((p[i + 1][k] - p[i][k]) / g - (p[i][k] - p[i - 1][k]) / h) - h * d[i - 1]) / w);
    }
    for (let i = n - 2; i > 0; i--) m[i] = d[i] - c[i] * m[i + 1];
    return m;
  }), out = [p[0]];
  for (let i = 1; i < n; i++) for (let j = 1; j <= 16; j++) {
    const h = t[i] - t[i - 1], b = j / 16, a = 1 - b;
    out.push([0, 1].map(k => a * p[i - 1][k] + b * p[i][k] + (((a ** 3 - a) * bend[k][i - 1] + (b ** 3 - b) * bend[k][i]) * h * h) / 6));
  }
  return out;
}

export class Sketcher {
  /** The unit of the design, and how many millimetres it is: bare numbers are typed and shown in it. */
  measuredIn(unit, size) {
    if (unit === this.unit) return;
    Object.assign(this, { unit, unitSize: size });
    const two = unit === "mm" ? "2" : `${+(2 / size).toFixed(6)} ${unit}`;
    const ten = unit === "mm" ? "10" : `${+(10 / size).toFixed(6)} ${unit}`;
    Object.assign(this.sizes, { radius: two, cut: two, second: "", slant: "", distance: two, corner: two, height: ten, dx: ten, spacing: ten, spacing2: ten });
  }
  /** `call(message)` asks the engine; `changed()` is told when the toolbar or the panel should be drawn again. */
  constructor(view, canvas, call, changed) {
    Object.assign(this, { view, canvas, call, changed, state: null, on: false, shape: null });
    this.sizes = { ...FIRST, anchor: "origin", spun: "0 deg", cuts: "body", held_fast: true, fit: "drawn", many: "1", spin: "0", held: "middle", simple: "0", joined: "0", chord: "100", pivot: "0.25", flipped: false, merge: "0", group: false, fixed: false, way: "free", tilted: "45 deg", apart: "", long: "", list: "0, 0\n10, 4\n20, 5\n30, 2\n40, 0", as: "near", off: "0.01 mm", order: "3", knots: "", weights: "", loop: false, given: "plain", fyx: "5 * sin(x * 12)", fx: "t / 36 * cos(t)", fy: "t / 36 * sin(t)", start: "0", end: "60", near: "0.01 mm", lengths: false, words: "Text", height: "10", tilt: "0 deg", align: "left", degree: "3", hull: false, rho: "0.5", bend: false, slant: "", sides: "6", outside: false, whole: false, radius: "2", cut: "2", second: "", distance: "2", both: false, single: false, corner: "2", segments: "3", dx: "10", dy: "0", copy: false, angle: "90", factor: "2", count: "3", spacing: "10", count2: "1", spacing2: "10", number: "6", over: "360" };
    this.unit = "mm"; this.unitSize = 1;
    this.input = document.createElement("input");
    Object.assign(this.input, { type: "text", id: "size", spellcheck: false, hidden: true, ariaLabel: "Size" });
    this.input.dataset.sum = "";
    canvas.parentElement.append(this.input);
    this.#listen();
    this.reset();
  }
  reset() { Object.assign(this, { over: null, rewrites: null, tool: "select", placed: [], pointer: null, snap: null, points: new Set(), curves: new Set(), marks: new Set(), drag: null, error: "", typing: null, hits: [], ready: false, side: null, seen: null, want: "" }); this.input.hidden = true; }

  begin(state, around = []) {
    this.reset();
    this.around = around; // points of the face it was started on, to look at
    this.shape = null;
    this.on = true;
    this.state = state;
    this.canvas.classList.add("on");
    if (state.new) this.tool = "line";
    this.face();
    this.canvas.focus({ preventScroll: true });
    this.changed();
  }
  end() { this.on = false; this.state = null; this.reset(); this.canvas.classList.remove("on"); this.canvas.style.cursor = ""; this.redraw(); this.changed(); }
  /** Look square onto the plane; its upright side up where the camera can. */
  face(time) {
    const { plane } = this.state, n = V.cross(plane.x, plane.y), c = this.view.cam.copy();
    // From the side where X runs to the right, as in the named views.
    const side = Math.abs(n[1]) > 0.9 ? [0, -1, 0] : n;
    c.yaw = 0;
    c.aim(side);
    c.pitch = Math.max(-1, Math.min(1, c.pitch / (Math.PI / 2 - 1e-6))) * (Math.PI / 2 - 1e-6);
    c.setFov(0);
    const { origin, x, y } = plane, flat = p => { const d = V.sub(p, origin); return [V.dot(d, x), V.dot(d, y)]; };
    // Its sizes stand beside it, and are to be seen too.
    const sizes = this.state.view?.hide_dimensions ? [] : (this.state.constraints || []).filter(k => k.value != null && k.draw?.text).map(k => k.draw.text);
    const pts = [...this.state.curves.flatMap(k => k.path), ...this.around.map(flat), ...sizes];
    const at = pts.length ? pts : [[-40, -25], [40, 25]], xs = at.map(p => p[0]), ys = at.map(p => p[1]);
    const a = [Math.min(...xs), Math.min(...ys)], b = [Math.max(...xs), Math.max(...ys)];
    c.target = this.world([(a[0] + b[0]) / 2, (a[1] + b[1]) / 2]);
    const r = this.view.canvas.getBoundingClientRect(), cover = { left: 0, right: 0, ...this.view.covered?.(), ...(r.width > 700 && !this.view.tiled && { right: 322 }) }, wide = Math.max(r.width - cover.left - cover.right, 200) / Math.max(r.height, 1);
    c.distance = Math.max((b[1] - a[1]) / 2, (b[0] - a[0]) / 2 / wide, 5) * 1.35 / 0.4;
    const [right] = c.basis();
    c.target = V.add(c.target, V.mul(right, ((cover.right - cover.left) / 2 / Math.max(r.height, 1)) * 2 * c.halfHeight()));
    this.view.moveTo(c, time);
  }
  world([u, v], plane = (this.state || this.shape).plane) { return V.add(plane.origin, V.add(V.mul(plane.x, u), V.mul(plane.y, v))); }
  size() { const r = this.canvas.getBoundingClientRect(); return [r.width, r.height, r]; }
  screen(uv, plane) { const [w, h] = this.size(); return this.view.cam.toScreen(this.world(uv, plane), w, h); }
  /** Where the ray through a pixel of the page meets the plane. */
  plane(cx, cy) {
    const [w, h, r] = this.size(), { origin, x, y } = (this.state || this.shape).plane, n = V.cross(x, y);
    const [o, d] = this.view.cam.ray(cx - r.left, cy - r.top, w, h), k = V.dot(d, n);
    if (Math.abs(k) < 1e-6) return null;
    const q = V.sub(V.add(o, V.mul(d, V.dot(V.sub(origin, o), n) / k)), origin);
    return [V.dot(q, x), V.dot(q, y)];
  }
  /** The sketch length of a pixel. */
  px() { const [, h] = this.size(); return (2 * this.view.cam.halfHeight()) / Math.max(h, 1); }
  grid() { const p = this.px() * 11 / this.unitSize, d = 10 ** Math.floor(Math.log10(p)) * this.unitSize, q = this.px() * 11 / d; return q <= 1 ? d : q <= 2 ? 2 * d : q <= 5 ? 5 * d : 10 * d; }

  /** What the pointer is on: a point, a curve, a round place of the grid, or in line with `from`. */
  find(cx, cy, { from, exact, skip, lines } = {}) {
    const uv = this.plane(cx, cy);
    if (!uv) return null;
    const reach = NEAR * this.px(), s = this.state, off = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1]);
    let best = null, d = reach;
    if (!lines) s.points.forEach((p, i) => { if (p.gone) return; const e = off(p.at, uv); if (e < d && !skip?.has(i)) { d = e; best = i; } });
    if (best != null) return { x: s.points[best].at[0], y: s.points[best].at[1], p: best };
    d = reach * (lines ? 1.2 : 0.8);
    let on = null;
    s.curves.forEach((c, i) => {
      if (c.gone) return;
      const path = whole(c);
      for (let k = 1; k < path.length; k++) {
        const [a, b] = [path[k - 1], path[k]], l2 = off(a, b) ** 2;
        const t = l2 ? Math.min(Math.max(((uv[0] - a[0]) * (b[0] - a[0]) + (uv[1] - a[1]) * (b[1] - a[1])) / l2, 0), 1) : 0;
        const q = [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t], e = off(q, uv);
        if (e < d) { d = e; on = { x: q[0], y: q[1], c: i }; }
      }
    });
    if (on) return on;
    if (exact) return { x: uv[0], y: uv[1] };
    const g = this.grid(), round = v => +(s.view?.no_snap ? v : Math.round(v / g) * g).toFixed(9), at = { x: round(uv[0]), y: round(uv[1]) };
    if (from) {
      const [dx, dy] = [uv[0] - from.x, uv[1] - from.y];
      if (Math.abs(dy) < Math.max(Math.abs(dx) * 0.07, 0)) return { x: at.x, y: from.y, level: "h" };
      if (Math.abs(dx) < Math.max(Math.abs(dy) * 0.07, 0)) return { x: from.x, y: at.y, level: "v" };
    }
    return at;
  }

  use(tool) { this.finish(); const { acts } = SKETCH_TOOLS[tool]; if (acts) return acts === true ? this.do({ do: tool }) : this[acts](); this.tool = tool; this.rewrites = this.relinks = null; this.needs?.(tool); this.placed = []; this.error = ""; this.ready = false; this.want = ""; this.seen = null; const picks = SKETCH_TOOLS[tool].picks; if (tool !== "dimension" && !picks && tool !== "offset") this.clear(); if (tool === "mirror" || !picks) this.points.clear(); this.points.delete(0); this.marks.clear(); if (picks || tool === "offset") this.ready = this.curves.size + this.points.size > 0; this.redraw(); this.changed(); if (SKETCH_TOOLS[tool].types) this.preview(); }
  clear() { this.points.clear(); this.curves.clear(); this.marks.clear(); }
  /** The lines of the link follow what is clicked next instead. */
  relink(link) { const cuts = this.state.links?.[link]?.cuts; if (cuts) this.sizes.cuts = "face"; this.use(cuts ? "intersect" : "project"); this.relinks = link; this.changed(); }
  do(op, after) {
    if (this.relinks && ["project", "intersect"].includes(op.do)) { const link = this.relinks, then = after; op = { ...op, do: "relink", link }; after = ok => { if (ok) this.use("select"); then?.(ok); }; }
    this.error = ""; this.call({ call: "do", arg: op }, (state, error) => { if (error) this.error = error; this.take(state); after?.(!error); this.changed(); this.preview(); }); }
  take(state) { if (!state || !this.on) return; this.state = state; for (const set of [this.points, this.curves]) for (const i of set) if (i >= (set === this.points ? state.points : state.curves).length) set.delete(i); this.redraw(); }
  step(back) { this.placed = []; this.over = null; this.finish(); this.call({ call: "step", arg: back }, s => { this.clear(); this.ready = false; this.take(s); this.changed(); this.preview(); }); }
  constrain(kind) { this.do({ do: "constrain", kind, curves: [...this.curves], points: [...this.points] }, ok => ok && (this.clear(), this.redraw(), this.changed())); }
  construction() { if (this.curves.size) this.do({ do: "construction", curves: [...this.curves] }); }
  remove() { if (this.points.size + this.curves.size + this.marks.size) this.do({ do: "delete", points: [...this.points], curves: [...this.curves], constraints: [...this.marks] }, () => { this.clear(); this.redraw(); this.changed(); }); }
  // ------------------------------------------------------------ copy, cut and paste
  /** Keep what is selected for `paste`; then `after`. */
  copy(after) {
    const what = { curves: [...this.curves], points: [...this.points] }, tell = text => { this.error = text; this.changed(); };
    if (!what.curves.length && !what.points.length) return tell("Click what to copy first.");
    this.call({ call: "copy", arg: what }, clip => {
      if (!clip || clip.why) return tell(clip?.why || "No sketch is open.");
      copied = { clip, home: this.home, sketch: this.home?.sketch, steps: 0 };
      this.error = "";
      if (after) after(what); else { this.says(`Copied ${clip.curves + clip.points === 1 ? "1 piece" : clip.curves + clip.points + " pieces"}. Paste with ${MOD}V, here or in another sketch.`); this.changed(); }
    });
  }
  cut() { this.copy(what => { copied.sketch = null; this.do({ do: "delete", ...what, constraints: [] }, () => { this.clear(); this.redraw(); this.changed(); }); }); }
  /** With the pointer over the sketch the copy goes there, with its middle; otherwise a step beside the original, or where it was in another sketch. */
  paste(there) {
    if (!copied) { this.error = "Nothing was copied yet."; return this.changed(); }
    const { clip, home } = copied, same = home?.design === this.home?.design, own = same && home?.sketch === this.home?.sketch;
    const uv = there && this.pointer && this.plane(...this.pointer), had = [this.state.curves.length, this.state.points.length];
    const beside = !uv && same && copied.sketch === this.home?.sketch, steps = beside ? copied.steps + 1 : 0;
    this.finish(); this.placed = [];
    this.do({ do: "paste", clip, kin: own ? "sketch" : same ? "design" : "other", ...(uv ? { at: { x: uv[0], y: uv[1] } } : { steps }) }, ok => {
      if (!ok) return;
      if (beside) copied.steps = steps;
      this.tool = "select"; this.clear(); this.ready = false;
      const s = this.state, used = new Set(s.curves.slice(had[0]).flatMap(c => c.points));
      for (let i = had[0]; i < s.curves.length; i++) this.curves.add(i);
      for (let i = had[1]; i < s.points.length; i++) if (!used.has(i)) this.points.add(i);
      this.redraw();
    });
  }
  /** Select all curves, and the points that are on none. */
  all() {
    if (this.tool !== "select" && !SKETCH_TOOLS[this.tool].picks) this.use("select");
    const s = this.state, used = new Set(s.curves.flatMap(c => c.points));
    s.curves.forEach((c, i) => { if (!c.gone) this.curves.add(i); });
    s.points.forEach((p, i) => { if (i && !p.gone && !used.has(i)) this.points.add(i); });
    this.redraw(); this.changed(); this.preview();
  }
  escape() {
    if (this.box) { this.box = this.press = null; return this.redraw(); }
    if (!this.input.hidden) this.finish();
    else if (this.placed.length) this.placed = [];
    else if (this.ready) { this.ready = false; if (this.tool === "offset") this.clear(); }
    else if (this.tool !== "select") this.use("select");
    else { this.clear(); this.error = ""; }
    this.redraw(); this.changed(); this.preview();
  }
  /** Enter: what the tool has is enough. */
  enter() {
    if (this.many()) return this.endSpline();
    if (SKETCH_TOOLS[this.tool].picks) {
      if (!this.ready) { if (this.curves.size + this.points.size) { this.ready = true; this.changed(); this.preview(); } return; }
      const op = this.tool === "move" ? this.#shift({ dx: this.sizes.dx, dy: this.sizes.dy }) : this.tool === "rows" ? this.#rows() : null;
      if (op) { this.placed = []; this.#change(op); }
      return;
    }
    if (this.tool === "offset" && this.ready) return this.#offset();
    if (SKETCH_TOOLS[this.tool].types) return this.#change(this.#typed());
    if (this.rewrites) return this.#change(this.#words(this.rewrites.at));
    this.placed = [];
    this.redraw(); this.preview();
  }

  // ------------------------------------------------------------ tools that change curves
  /** The curve at a pixel, away from the points: `{c, x, y}`. */
  curveAt(cx, cy) { const at = this.find(cx, cy, { exact: true, lines: true }); return at?.c != null ? at : null; }
  /** The nearer end of the open curve at a pixel, or the end that is there. */
  endAt(cx, cy) {
    const at = this.find(cx, cy, { exact: true }), s = this.state, open = c => c.ends;
    if (!at) return null;
    if (at.p != null) return s.curves.some(c => open(c)?.includes(at.p)) ? { x: s.points[at.p].at[0], y: s.points[at.p].at[1], p: at.p } : null;
    const on = this.curveAt(cx, cy), ends = on && open(s.curves[on.c]);
    if (!ends) return null;
    const far = p => Math.hypot(s.points[p].at[0] - on.x, s.points[p].at[1] - on.y), p = far(ends[0]) <= far(ends[1]) ? ends[0] : ends[1];
    return { x: s.points[p].at[0], y: s.points[p].at[1], p };
  }
  /** The corner at a pixel: a point where two curves or more end. */
  cornerAt(cx, cy) {
    const at = this.find(cx, cy, { exact: true }), s = this.state, near = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1]) < 1e-6;
    if (at?.p == null) return null;
    const q = s.points[at.p].at, ends = s.curves.filter(c => c.path.length > 1 && !near(c.path[0], c.path.at(-1)) && (near(c.path[0], q) || near(c.path.at(-1), q)));
    if (ends.length < 2) return null;
    let best = null, most = 0;
    s.points.forEach((p, i) => { const n = near(p.at, q) ? ends.filter(c => c.points.includes(i)).length : 0; if (n > most) { most = n; best = i; } });
    return best == null ? null : { x: q[0], y: q[1], p: best };
  }
  /** What a click with the pointer here would ask of the engine, or null. */
  wanted() {
    if (this.on && SKETCH_TOOLS[this.tool].types) return this.#typed();
    if (!this.pointer || !this.on) return null;
    const [cx, cy] = this.pointer, t = this.tool, z = this.sizes, at = c => ({ x: c.x, y: c.y });
    if (this.stroke?.on) return this.stroke.length > 1 ? { do: "trim_path", points: this.stroke.map(([x, y]) => ({ x, y })) } : null;
    if (t === "trim" || t === "extend" || t === "break") { const c = this.curveAt(cx, cy); return c && { do: t, c: c.c, at: at(c) }; }
    if (t === "fillet" || t === "chamfer") {
      const size = t === "fillet" ? { radius: z.radius } : { distance: z.cut, second: z.second, slant: z.slant }, a = this.placed[0], p = !a && this.cornerAt(cx, cy);
      if (p) return { do: t, p: p.p, ...size };
      const b = a && this.curveAt(cx, cy);
      return b && b.c !== a.c ? { do: t, a: a.c, b: b.c, at_a: at(a), at_b: at(b), ...size } : null;
    }
    if (t === "spline_point") { const c = this.find(cx, cy, { exact: true })?.p == null && this.curveAt(cx, cy); return c && this.state.curves[c.c].spline ? { do: t, c: c.c, at: at(c) } : null; }
    if (t === "spline_less") { const p = this.find(cx, cy, { exact: true })?.p; return p > 0 && this.state.curves.some(c => c.spline && c.points.includes(p)) ? { do: t, p } : null; }
    if (t === "project" || t === "intersect") {
      const b = this.bodyAt?.(cx, cy), whole = t === "intersect" && z.cuts === "body", of = b && JSON.stringify([t, b.body, ...(whole ? [] : [b.edge, b.face])]);
      if (!b) return null;
      if (this.over?.of !== of) this.over = { of, op: { do: t, ...(whole ? { body: { body: b.body } } : b.edge != null ? { edge: { body: b.body, edge: b.edge } } : { face: b }) } };
      return this.over.op;
    }
    if (t === "guide") {
      const { takes } = GUIDES[z.way], next = this.#guided(cx, cy), all = next && [...this.placed, next];
      if (all?.length !== takes.length) return null;
      const of = kind => all.filter((_, i) => takes[i] === kind), curves = all.filter(p => p.on != null), place = p => p && { x: p.x, y: p.y, ...(p.p != null && { p: p.p }), ...(p.c != null && p.on == null && { c: p.c }) };
      const [a, b] = of("place");
      return { do: t, way: z.way, curves: curves.map(p => p.on), at: place(a || all[0]), to: place(b), near: place(of("near")[0] || curves[0]), angle: z.tilted, apart: z.apart, length: z.long };
    }
    if (t === "text") { const p = this.find(cx, cy); return p && this.#words({ x: p.x, y: p.y }); }
    if (t === "profile") { const p = this.find(cx, cy); return p && { do: t, at: { x: p.x, y: p.y }, ...profileOf(z), anchor: z.anchor, angle: z.spun, fixed: z.held_fast }; }
    if (t === "airfoil") { const p = this.wing && this.find(cx, cy); return p && this.#wing({ x: p.x, y: p.y }); }
    if (t === "drawing") { const p = this.file && this.find(cx, cy); return p && this.#inserts({ x: p.x, y: p.y }); }
    if (t === "blend") { const p = this.endAt(cx, cy), a = this.placed[0]; return a && p && p.p !== a.p ? { do: t, points: [a.p, p.p], bend: z.bend } : null; }
    if (t === "divide") { const c = this.curveAt(cx, cy); return c && { do: t, curves: [c.c], segments: Number(z.segments) }; }
    if (SKETCH_TOOLS[t].touch) {
      const c = this.curveAt(cx, cy), all = c && !this.placed.some(p => p.c === c.c) ? [...this.placed, c] : [], n = all.length;
      return n === SKETCH_TOOLS[t].touch ? { do: "circle_tangent", curves: all.map(p => p.c), near: { x: all.reduce((s, p) => s + p.x, 0) / n, y: all.reduce((s, p) => s + p.y, 0) / n }, ...(n === 2 && { radius: z.radius }) } : null;
    }
    if (t === "offset") { const uv = this.plane(cx, cy); return this.ready && uv ? { do: t, curves: [...this.curves], side: { x: uv[0], y: uv[1] }, distance: z.distance, both: z.both, chain: !z.single } : null; }
    if (!this.ready && SKETCH_TOOLS[t].picks) return null;
    if (t === "rows") return this.#rows(this.curveAt(cx, cy)?.c);
    if (t === "move" || t === "turn" || t === "scale" || t === "round") {
      const p = this.find(cx, cy), at = p && { x: p.x, y: p.y, ...(p.p != null && { p: p.p }), ...(p.c != null && { c: p.c }) }, a = this.placed[0];
      if (!p) return null;
      if (t === "move") return a ? (Math.hypot(p.x - a.x, p.y - a.y) > 1e-9 ? this.#shift({ by: { x: p.x - a.x, y: p.y - a.y } }) : null) : this.#shift({ dx: z.dx, dy: z.dy });
      return { ...this.#shift({ at }), ...(t === "turn" ? { do: "move", angle: z.angle } : t === "scale" ? { do: "scale", factor: z.factor } : { do: "round", count: Number(z.number), angle: z.over }) };
    }
    if (t === "mirror") { const c = this.ready && this.curveAt(cx, cy); return c && this.state.curves[c.c].kind === "line" && !this.curves.has(c.c) ? { do: t, curves: [...this.curves], line: c.c } : null; }
    return this.snap && this.placed.length === (CLICKS[t] || 2) - 1 ? this.#shape(t, [...this.placed, this.snap]) : null;
  }
  #shift(more) { return { do: "move", curves: [...this.curves], points: [...this.points], copy: this.sizes.copy, ...more }; }
  #rows(line) { const z = this.sizes; return this.#shift({ do: "rows", count: Number(z.count), spacing: z.spacing, count2: Number(z.count2), spacing2: z.spacing2, ...(line != null && this.state.curves[line].kind === "line" && !this.curves.has(line) && { line }) }); }
  #shape(tool, places) {
    const [a, b, over] = places;
    if (SKETCH_TOOLS[tool].clicks) return { do: tool, ...Object.fromEntries(places.map((p, i) => [NAMES[i], p])), sides: Number(this.sizes.sides), radius: this.sizes.corner, rho: this.sizes.rho, back: this.swept < 0 };
    if (tool === "polygon") return { do: tool, a, b, sides: Number(this.sizes.sides), outside: this.sizes.outside };
    if (tool === "slot") return { do: tool, a, b, over, whole: this.sizes.whole };
    return tool === "ellipse" ? { do: tool, a, b, over } : null;
  }
  /** Ask what the click would do, to show it; one question at a time, the newest wins. */
  preview() {
    // A drawing with very many curves only comes with the click.
    const op = this.tool === "drawing" && this.file?.edges > 2000 ? null : this.wanted(), want = op ? JSON.stringify(op) : "";
    if (op?.side) this.side = op.side;
    if (want === this.want) return;
    this.want = want;
    if (!op) { this.#saw(null); return; }
    if (!this.trying) this.#try(op, want);
  }
  #try(op, want) {
    this.trying = true;
    this.call({ call: "try", arg: op }, seen => {
      this.trying = false;
      if (!this.on || !this.want) return;
      if (this.want === want) this.#saw(seen); else this.#try(JSON.parse(this.want), this.want);
    });
  }
  #saw(seen) { this.seen = seen; this.told?.(seen?.why || ""); this.redraw(); }
  #edit(cx, cy) {
    this.pointer = [cx, cy];
    const t = this.tool;
    if (t === "offset") {
      if (this.ready) { this.side = this.wanted()?.side; return this.#offset(); }
      const c = this.curveAt(cx, cy);
      if (c) { this.curves.add(c.c); this.ready = true; }
    } else if (SKETCH_TOOLS[t].picks && !this.ready) {
      const c = this.curveAt(cx, cy)?.c, p = c == null && t !== "mirror" ? this.find(cx, cy, { exact: true })?.p : null;
      if (p > 0) this.points.has(p) ? this.points.delete(p) : this.points.add(p);
      else if (c == null) this.clear(); else this.curves.has(c) ? this.curves.delete(c) : this.curves.add(c);
    } else if (t === "blend" && !this.placed.length) {
      const p = this.endAt(cx, cy);
      if (p) this.placed = [p];
    } else if (t === "move" && !this.placed.length) {
      const at = this.find(cx, cy);
      if (at) this.placed = [at];
    } else if (t === "guide") {
      const op = this.wanted(), next = this.#guided(cx, cy);
      if (op) { this.placed = []; this.#change(op); } else if (next) this.placed.push(next);
    } else {
      const op = this.wanted(), touch = SKETCH_TOOLS[t].touch, a = !op && (touch || t === "fillet" || t === "chamfer") && this.curveAt(cx, cy);
      if (op) { this.placed = []; this.#change(op); }
      else if (touch) { if (a && !this.placed.some(p => p.c === a.c)) this.placed.push(a); }
      else if (a) { this.placed = [a]; }
      else this.placed = [];
    }
  }
  /** What a click here would give the construction line next: a place, or a curve as `on`. */
  #guided(cx, cy) {
    const takes = GUIDES[this.sizes.way].takes[this.placed.length], s = this.state;
    if (takes === "place") return this.find(cx, cy);
    if (takes === "near") { const uv = this.plane(cx, cy); return uv && { x: uv[0], y: uv[1] }; }
    const c = this.curveAt(cx, cy), kind = c && s.curves[c.c].kind;
    if (!c || this.placed.some(p => p.on === c.c)) return null;
    if (takes === "line" ? kind === "line" : kind === "circle" || kind === "arc") return { x: c.x, y: c.y, on: c.c };
    if (takes !== "touch" || kind === "line" || !s.curves[c.c].ends) return null;
    const e = this.endAt(cx, cy);
    return e && { ...e, on: c.c };
  }
  #words(at) { const z = this.sizes; return { do: "text", at, text: z.words, height: z.height, angle: z.tilt, align: z.align, curves: this.rewrites ? [this.rewrites.c] : [] }; }
  #inserts(at) {
    const z = this.sizes, size = z.fit === "drawn" ? {} : { [z.fit]: z.many === "" ? NaN : Number(z.many) * (z.fit === "factor" ? 1 : this.unitSize) };
    return { do: "drawing", of: this.file.nth, at, angle: Number(z.spin), ...size, centred: z.held === "middle", sheet: z.held === "sheet", simplify: Number(z.simple), tolerance: Number(z.joined), group: z.group, fixed: z.fixed };
  }
  #wing(at) { const z = this.sizes; return { do: "airfoil", text: this.wing.text, format: this.wing.format, at, chord: Number(z.chord) * this.unitSize, pivot: Number(z.pivot), angle: Number(z.spin), flip: z.flipped, tolerance: Number(z.merge) }; }
  #typed() { const z = this.sizes; return this.tool === "listed" ? { do: "listed", list: z.list, control: z.as === "pull", tolerance: z.off, degree: z.order, knots: z.knots, weights: z.weights, closed: z.loop } : this.#formulas(); }
  #formulas() { const z = this.sizes, plain = z.given === "plain"; return { do: "equation", plain, fx: z.fx, fy: plain ? z.fyx : z.fy, start: z.start, end: z.end, tolerance: z.near, lengths: z.lengths, curves: this.rewrites ? [this.rewrites.c] : [] }; }
  /** Change the formulas the curve `c` is drawn from. */
  reformulate(c) {
    const f = this.state.formulas[c];
    this.use("equation");
    this.rewrites = { c };
    Object.assign(this.sizes, { given: f.plain ? "plain" : "both", [f.plain ? "fyx" : "fy"]: f.fy, start: f.start, end: f.end, near: f.tolerance, lengths: f.lengths, ...(!f.plain && { fx: f.fx }) });
    this.changed(); this.preview();
  }
  /** Say something else in the text curve `c` belongs to, or put it elsewhere. */
  rewrite(c) {
    const t = this.state.texts[this.state.curves[c].linked];
    this.use("text");
    this.rewrites = { c, at: { x: t.at[0], y: t.at[1] } };
    Object.assign(this.sizes, { words: t.text, height: String(+(t.height / this.unitSize).toFixed(9)), tilt: `${+((t.angle * 180) / Math.PI).toFixed(9)} deg`, align: t.style?.align || "left" });
    this.changed();
  }
  #offset() {
    if (!this.side) return;
    const z = this.sizes;
    this.#change({ do: "offset", curves: [...this.curves], side: this.side, distance: z.distance, both: z.both, chain: !z.single });
  }
  #change(op) {
    this.want = ""; this.seen = this.snap = null;
    this.do(op, ok => { if (ok) { if (this.over) this.over.op = null; if (this.rewrites) return this.use("select"); this.clear(); this.ready = false; this.placed = []; this.points.clear(); } });
  }

  // ------------------------------------------------------------ the pointer
  #listen() {
    const c = this.canvas, fingers = new Map();
    let pan = null, pinch = null;
    const two = () => { const [a, b] = [...fingers.values()]; return { x: (a[0] + b[0]) / 2, y: (a[1] + b[1]) / 2, d: Math.hypot(a[0] - b[0], a[1] - b[1]) }; };
    c.addEventListener("contextmenu", e => e.preventDefault());
    c.addEventListener("wheel", e => {
      e.preventDefault();
      const uv = this.plane(e.clientX, e.clientY), px = e.deltaMode === 1 ? e.deltaY * 16 : e.deltaY;
      this.view.anim = null;
      this.view.cam.zoomAt(Math.exp(Math.min(Math.max(px, -120), 120) * (e.ctrlKey ? 0.01 : 0.0022)), uv && this.world(uv));
      this.view.redraw(true);
    }, { passive: false });
    c.addEventListener("pointerdown", e => {
      if (!this.on) return;
      e.preventDefault();
      c.focus({ preventScroll: true });
      c.setPointerCapture(e.pointerId);
      fingers.set(e.pointerId, [e.clientX, e.clientY]);
      if (fingers.size === 2) { pinch = two(); if (this.drag) this.#drop(3); this.press = this.box = null; return; }
      if (e.button || e.shiftKey) { pan = [e.clientX, e.clientY]; return; }
      this.finish();
      this.press = { x: e.clientX, y: e.clientY };
      this.stroke = this.tool === "trim" ? [this.plane(e.clientX, e.clientY)] : null;
      if (this.tool === "select") {
        const label = this.#label(e.clientX, e.clientY);
        if (label?.size) { this.drag = { label: label.id, began: false, busy: false, next: null }; return; }
        const at = this.find(e.clientX, e.clientY, { exact: true });
        if (at?.p > 0 && !label) this.drag = { p: at.p, began: false, busy: false, next: null };
        else if (!label && at?.c == null && at?.p == null) this.box = [e.clientX, e.clientY, e.clientX, e.clientY];
      }
    });
    c.addEventListener("pointermove", e => {
      if (!this.on) return;
      if (fingers.has(e.pointerId)) fingers.set(e.pointerId, [e.clientX, e.clientY]);
      const h = this.size()[1];
      if (pinch && fingers.size === 2) {
        const p = two(), uv = this.plane(p.x, p.y);
        this.view.cam.pan(p.x - pinch.x, p.y - pinch.y, h);
        if (p.d > 0 && pinch.d > 0) this.view.cam.zoomAt(pinch.d / p.d, uv && this.world(uv));
        pinch = p;
        return this.view.redraw(true);
      }
      if (pan) { this.view.anim = null; this.view.cam.pan(e.clientX - pan[0], e.clientY - pan[1], h); pan = [e.clientX, e.clientY]; return this.view.redraw(true); }
      this.pointer = [e.clientX, e.clientY];
      if (this.stroke && this.press && Math.hypot(e.clientX - this.press.x, e.clientY - this.press.y) > 4) this.stroke.on = true;
      if (this.stroke?.on) {
        const uv = this.plane(e.clientX, e.clientY), last = this.stroke.at(-1);
        if (uv && last && Math.hypot(uv[0] - last[0], uv[1] - last[1]) > 3 * this.px() && this.stroke.length < 1999) this.stroke.push(uv);
        this.snap = null; this.preview();
        return this.redraw();
      }
      if (this.box) { this.box.splice(2, 2, e.clientX, e.clientY); return this.redraw(); }
      if (this.drag && (this.drag.began || Math.hypot(e.clientX - this.press.x, e.clientY - this.press.y) > 3)) {
        const at = this.drag.label ? (([x, y]) => ({ x, y }))(this.plane(e.clientX, e.clientY) || []) : this.find(e.clientX, e.clientY, { skip: new Set([this.drag.p]) }) || {};
        this.drag.last = at;
        this.#pull(at.x, at.y, this.drag.began ? 1 : 0);
        this.drag.began = true;
      }
      this.snap = EDITS.has(this.tool) ? this.curveAt(e.clientX, e.clientY) : this.find(e.clientX, e.clientY, { from: this.tool === "line" ? this.placed.at(-1) : null, exact: this.tool === "select" || this.tool === "dimension" });
      if ((this.tool === "fillet" || this.tool === "chamfer") && !this.placed.length) this.snap = this.cornerAt(e.clientX, e.clientY) || this.snap;
      if (this.tool === "guide") this.snap = this.#guided(e.clientX, e.clientY);
      if (this.snap && this.placed.length === 2 && SKETCH_TOOLS[this.tool].turns) this.#round(this.snap);
      this.preview();
      this.redraw();
    });
    const up = e => {
      fingers.delete(e.pointerId);
      if (pinch) { if (!fingers.size) pinch = null; this.press = null; return; }
      if (pan) { pan = null; return; }
      if (!this.on || !this.press) return;
      const moved = Math.hypot(e.clientX - this.press.x, e.clientY - this.press.y) > 4, stroke = this.stroke;
      this.stroke = null;
      if (stroke?.on) { this.press = null; this.want = ""; this.seen = null; this.redraw(); if (e.type === "pointerup" && stroke.length > 1) this.do({ do: "trim_path", points: stroke.map(([x, y]) => ({ x, y })) }); return; }
      this.press = null;
      const box = this.box;
      this.box = null;
      if (box && moved) { if (e.type === "pointerup") this.#within(box); return this.redraw(); }
      if (this.drag?.began) return this.#drop(e.type === "pointerup" ? 2 : 3);
      this.drag = null;
      if (e.type !== "pointerup" || (moved && this.tool === "select")) return;
      this.click(e.clientX, e.clientY, e.shiftKey || e.ctrlKey || e.metaKey);
    };
    c.addEventListener("pointerup", up);
    c.addEventListener("pointercancel", up);
    c.addEventListener("pointerleave", () => { this.pointer = this.snap = null; this.preview(); this.redraw(); });
    c.addEventListener("dblclick", e => {
      if (!this.on) return;
      const hit = this.#label(e.clientX, e.clientY);
      if (hit?.size) return this.type(hit.id);
      if (this.tool === "line") { this.placed = []; this.redraw(); }
      if (this.many()) this.endSpline();
      // All that hangs together with the curve.
      const c = this.tool === "select" && !hit && this.find(e.clientX, e.clientY, { exact: true })?.c;
      if (Number.isInteger(c)) this.call({ call: "chain", arg: c }, list => { if (!this.on || !Array.isArray(list)) return; for (const i of list) if (!this.state.curves[i].gone) this.curves.add(i); this.redraw(); this.changed(); this.preview(); });
    });
    this.input.addEventListener("keydown", e => {
      e.stopPropagation();
      if (e.key === "Enter") { e.preventDefault(); this.finish(true); this.canvas.focus({ preventScroll: true }); }
      if (e.key === "Escape") { this.typing = null; this.input.hidden = true; this.canvas.focus({ preventScroll: true }); }
    });
    this.input.addEventListener("blur", () => this.finish(true));
  }
  /** Select what a box dragged from the left holds whole, or, dragged from the right, touches too. */
  #within([x0, y0, x1, y1]) {
    const [w, h, at] = this.size(), l = Math.min(x0, x1) - at.left, r = Math.max(x0, x1) - at.left, t = Math.min(y0, y1) - at.top, b = Math.max(y0, y1) - at.top, s = this.state;
    const to = uv => this.view.cam.toScreen(this.world(uv, s.plane), w, h), inside = ([x, y]) => x >= l && x <= r && y >= t && y <= b;
    // The part of the piece from p to q that lies between the sides, as in clipping a line.
    const meets = (p, q) => { let from = 0, till = 1; for (const [a, d, lo, hi] of [[p[0], q[0] - p[0], l, r], [p[1], q[1] - p[1], t, b]]) { if (!d) { if (a < lo || a > hi) return false; continue; } const u = (lo - a) / d, v = (hi - a) / d; from = Math.max(from, Math.min(u, v)); till = Math.min(till, Math.max(u, v)); } return from <= till; };
    const held = new Set();
    s.curves.forEach((c, i) => {
      if (c.gone) return;
      const line = whole(c).map(to);
      if (x1 < x0 ? line.some((q, k) => (k ? meets(line[k - 1], q) : inside(q))) : !c.endless && line.every(inside)) this.curves.add(i);
      if (this.curves.has(i)) for (const p of c.points) held.add(p);
    });
    s.points.forEach((p, i) => { if (i && !p.gone && !held.has(i) && inside(to(p.at))) this.points.add(i); });
    this.error = "";
    this.changed(); this.preview();
  }
  /** One request to the engine at a time; the newest place wins. */
  #pull(x, y, phase) {
    const d = this.drag;
    if (x == null) return;
    if (d.busy) { d.next = [x, y]; return; }
    d.busy = true;
    this.call(d.label ? { call: "label", arg: [d.label, x, y, phase] } : { call: "drag", arg: [d.p, x, y, phase] }, s => { d.busy = false; this.take(s); if (d.next && this.drag === d) { const [a, b] = d.next; d.next = null; this.#pull(a, b, 1); } });
  }
  #drop(phase) {
    const d = this.drag, at = d.last || {};
    this.drag = null;
    if (!d.began) return;
    if (d.label) return this.call({ call: "label", arg: [d.label, at.x ?? 0, at.y ?? 0, at.x == null ? 3 : phase] }, s => { this.take(s); this.changed(); });
    this.call({ call: "drag", arg: [d.p, at.x ?? 0, at.y ?? 0, phase] }, s => {
      this.take(s);
      // Let go on another point or on a curve, it stays there.
      if (phase === 2 && at.p != null) this.do({ do: "constrain", kind: "coincident", points: [d.p, at.p], curves: [] });
      else if (phase === 2 && at.c != null && !this.state.curves[at.c].points.includes(d.p)) this.do({ do: "constrain", kind: "coincident", points: [d.p], curves: [at.c] });
      else this.changed();
    });
  }
  #label(cx, cy) { const r = this.size()[2], x = cx - r.left, y = cy - r.top; return this.hits.findLast(h => Math.abs(h.x - x) <= h.w && Math.abs(h.y - y) <= h.h); }

  click(cx, cy, more) {
    if (SKETCH_TOOLS[this.tool].types) return;
    if (EDITS.has(this.tool)) { this.error = ""; this.#edit(cx, cy); this.redraw(); this.changed(); return this.preview(); }
    const at = this.find(cx, cy, { from: this.tool === "line" ? this.placed.at(-1) : null, exact: this.tool === "select" || this.tool === "dimension" });
    if (!at) return;
    const placed = this.placed, last = placed.at(-1);
    this.error = "";
    if (this.tool === "select") {
      const mark = this.#label(cx, cy), set = mark ? this.marks : at.p != null ? this.points : at.c != null ? this.curves : null, id = mark?.id ?? at.p ?? at.c;
      if (!set) this.clear(); else set.has(id) ? set.delete(id) : set.add(id);
    } else if (this.tool === "line") {
      if (!last) placed.push(at);
      else if (Math.hypot(at.x - last.x, at.y - last.y) > 1e-6) {
        const closes = at.p != null && at.p === placed[0].p;
        this.do({ do: "line", points: [last, at] }, ok => {
          if (!ok || this.tool !== "line") return;
          const c = this.state.curves.at(-1), [a, b] = c.points, on = p => ({ x: this.state.points[p].at[0], y: this.state.points[p].at[1], p });
          this.placed = closes || !this.placed.length ? [] : [this.placed.length === 1 ? on(a) : this.placed[0], on(b)];
          this.redraw();
        });
      }
    } else if (this.many()) {
      // The second click of a double click is on the last point.
      if (last && Math.hypot(at.x - last.x, at.y - last.y) < 1e-6) return;
      const q = last && this.toScreen(last), r = q && this.size()[2];
      if (q && Math.hypot(q[0] - (cx - r.left), q[1] - (cy - r.top)) < 4) return;
      const first = placed[0], s = first && this.toScreen(first), back = placed.length > 2 && Math.hypot(s[0] - (cx - this.size()[2].left), s[1] - (cy - this.size()[2].top)) < NEAR;
      if (back) this.endSpline(true); else placed.push(at);
    } else if (this.tool === "dimension") this.#dimension(at, cx, cy);
    else {
      placed.push(at);
      const [a, b, over] = placed;
      if (placed.length === 2) this.#round(null);
      if (placed.length === 3 && SKETCH_TOOLS[this.tool].turns) this.#round(at);
      if (placed.length === (CLICKS[this.tool] || 2)) {
        this.placed = [];
        this.do(this.#shape(this.tool, placed) || (this.tool === "arc" ? { do: "arc", a, b, over } : this.tool === "circle" ? { do: "circle", c: a, rim: b } : { do: "rectangle", a, b, from: this.tool === "middle" ? "middle" : "corner" }));
      }
    }
    this.redraw(); this.changed();
  }
  /** Which way, and how far, the pointer has gone round the first place since the second was put. */
  #round(at) {
    const [c, from] = this.placed;
    if (!at) { this.swept = 0; this.at = Math.atan2(from.y - c.y, from.x - c.x); return; }
    const t = Math.atan2(at.y - c.y, at.x - c.x), turn = Math.PI * 2;
    this.swept = (this.swept + ((((t - this.at) % turn) + turn * 1.5) % turn) - turn / 2) % turn;
    this.at = t;
  }
  toScreen(p) { const [w, h] = this.size(); return this.view.cam.toScreen(this.world([p.x, p.y]), w, h); }
  /** Whether the tool takes places until it is told to end. */
  many() { return this.tool === "spline" || !!SKETCH_TOOLS[this.tool].many; }
  endSpline(closed) {
    const points = this.placed;
    this.placed = [];
    if (points.length > 1) this.do({ do: this.tool, points, closed: !!closed, ...(this.tool === "control" && { degree: this.sizes.degree, hull: this.sizes.hull }) });
    this.redraw(); this.changed();
  }
  #dimension(at, cx, cy) {
    const hit = this.#label(cx, cy);
    if (hit?.size && !this.points.size && !this.curves.size) return this.type(hit.id);
    const n = this.points.size + this.curves.size, whole = at.p != null || at.c != null;
    if (whole && n < 2) { at.p != null ? this.points.add(at.p) : this.curves.add(at.c); return; }
    if (!n) return;
    const uv = this.plane(cx, cy), points = [...this.points], curves = [...this.curves];
    const known = new Set(this.state.constraints.map(c => c.id));
    this.do({ do: "dimension", points, curves, x: uv[0], y: uv[1] }, ok => {
      this.clear();
      const made = ok && this.state.constraints.find(c => !known.has(c.id));
      if (made && !made.driven) this.type(made.id, true);
    });
  }
  /** Type the value of a dimension over its label. */
  type(id, fresh) {
    const c = this.state.constraints.find(c => c.id === id);
    if (!c || c.driven) return;
    this.typing = { id, fresh };
    this.typing.was = this.input.value = c.typed || c.value.replace(/^.* = /, "").replace(/^[⌀R]/, "").replace("°", "");
    this.input.hidden = false;
    this.redraw();
    this.input.focus({ preventScroll: true });
    this.input.select();
  }
  finish(keep) {
    const t = this.typing;
    this.typing = null;
    this.input.hidden = true;
    if (t && keep && this.input.value.trim() && this.input.value !== t.was) this.do({ do: "value", id: t.id, value: this.input.value.trim() });
  }

  // ------------------------------------------------------------ drawing
  redraw() { if (!this.queued) this.queued = requestAnimationFrame(() => { this.queued = 0; this.draw(); }); }
  draw() {
    const c = this.canvas, [w, h] = this.size(), k = devicePixelRatio || 1, g = c.getContext("2d");
    if (c.width !== Math.round(w * k) || c.height !== Math.round(h * k)) { c.width = Math.round(w * k); c.height = Math.round(h * k); }
    g.setTransform(k, 0, 0, k, 0, 0);
    g.clearRect(0, 0, w, h);
    if (this.constructs?.length && !this.on) this.#constructs(g, w, h);
    if (!this.on) for (const over of this.over || []) over(g, w, h, this.view.cam);
    if (this.measured) this.#measured(g, w, h);
    if (this.spots?.length) this.#spots(g, w, h);
    const s = this.state || this.shape;
    if (!s) return;
    const css = getComputedStyle(document.documentElement), col = n => css.getPropertyValue(n).trim(), light = document.documentElement.dataset.theme === "light";
    const ink = { done: light ? "#1b1f27" : "#f2f4f8", free: light ? "#1f6fd0" : "#6cb0ff", soft: col("--dim"), linked: light ? "#7a3fb5" : "#c79bf2", pick: "#ff9d2e", dim: light ? "#4a5468" : "#b9c3d4", bad: col("--bad") };
    const to = uv => this.view.cam.toScreen(this.world(uv, s.plane), w, h);
    const path = (pts, close) => { g.beginPath(); pts.forEach((p, i) => (i ? g.lineTo(...to(p)) : g.moveTo(...to(p)))); if (close) g.closePath(); };
    // Closed regions.
    if (!(this.on && s.view?.hide_profile)) s.profiles.forEach((r, i) => {
      g.beginPath();
      for (const loop of r.loops) { loop.forEach((p, j) => (j ? g.lineTo(...to(p)) : g.moveTo(...to(p)))); g.closePath(); }
      const picked = this.shape && this.regions?.has(i);
      if (this.shape && !this.regions?.size && !r.drawn) return;
      g.fillStyle = picked ? "#ff9d2e66" : this.shape && this.regions?.size ? "#3a88ee14" : "#3a88ee2b";
      g.fill("evenodd");
    });
    if (this.on) this.#axes(g, to, w, h);
    s.curves.forEach((c, i) => {
      if (c.gone) return;
      path(whole(c));
      g.strokeStyle = this.curves.has(i) || this.line === c.id || (this.shape && this.lines?.has(c.id)) ? ink.pick : c.linked ? ink.linked : c.construction ? ink.soft : c.done || !this.on ? ink.done : ink.free;
      g.lineWidth = this.curves.has(i) || this.line === c.id || (this.shape && this.lines?.has(c.id)) ? 3 : 2;
      g.setLineDash(c.construction ? [7, 5] : []);
      g.stroke();
    });
    g.setLineDash([]);
    if (!this.on) return;
    this.hits = [];
    if (!s.view?.hide_dimensions) this.#dims(g, to, ink);
    if (!s.view?.hide_constraints) this.#marks(g, to, ink);
    s.points.forEach((p, i) => {
      if (p.gone) return;
      const [x, y] = to(p.at), on = this.points.has(i);
      g.beginPath(); g.arc(x, y, on ? 5 : i ? 3.2 : 4.5, 0, 7);
      g.fillStyle = on ? ink.pick : i ? (p.done ? ink.done : ink.free) : "#0000"; g.fill();
      if (!i) { g.strokeStyle = ink.done; g.lineWidth = 1.5; g.stroke(); }
    });
    if (this.tool === "select") for (const [list, color] of [[s.open, ink.pick], [s.untied, ink.bad]]) for (const i of list || []) { if (s.points[i].gone) continue; g.beginPath(); g.arc(...to(s.points[i].at), 8, 0, 7); g.strokeStyle = color; g.lineWidth = 1.5; g.stroke(); }
    this.#ghost(g, to, ink);
    if (this.stroke?.on) { path(this.stroke); g.strokeStyle = ink.bad; g.lineWidth = 1.5; g.setLineDash([5, 4]); g.stroke(); g.setLineDash([]); }
    if (this.box) {
      const [x0, y0, x1, y1] = this.box, r = this.size()[2];
      g.setLineDash(x1 < x0 ? [5, 4] : []); g.strokeStyle = ink.pick; g.lineWidth = 1; g.fillStyle = "#ff9d2e1c";
      g.beginPath(); g.rect(x0 - r.left, y0 - r.top, x1 - x0, y1 - y0); g.fill(); g.stroke(); g.setLineDash([]);
    }
    if (this.typing) {
      const hit = this.hits.find(h => h.id === this.typing.id);
      if (hit) Object.assign(this.input.style, { left: hit.x + "px", top: hit.y + "px" });
    }
    this.canvas.style.cursor = this.tool === "select" ? (this.snap?.p > 0 ? "grab" : this.snap?.c != null ? "pointer" : "default") : "crosshair";
  }
  /** How large construction planes and axes are drawn. */
  #reach() { const b = this.view.box; return b ? Math.max(Math.hypot(...b.max.map((v, i) => v - b.min[i])) * 0.35, 1e-3) : this.view.cam.halfHeight() * 0.4; }
  /** Where a plane or an axis is drawn: where it was picked, or at its origin, or beside the bodies when that is far from them. */
  #middle(c) {
    const b = this.view.box;
    if (!b || c.kind === "point") return c.at;
    const mid = c.near || b.max.map((v, i) => (v + b.min[i]) / 2), away = mid.map((v, i) => v - c.at[i]), on = d => away.reduce((r, v, i) => r + v * d[i], 0);
    if (c.kind === "plane" && !c.near && Math.hypot(...away) < this.#reach() * 1.5) return c.at;
    return c.at.map((o, i) => o + (c.kind === "axis" ? c.along[i] * on(c.along) : c.x[i] * on(c.x) + c.y[i] * on(c.y)));
  }
  /** What is drawn of a construction, on the screen. */
  #drawn(c, w, h) {
    if (c.extent) { const [a, b, d, e] = c.extent; return [[a, b], [d, b], [d, e], [a, e]].map(([u, v]) => this.view.cam.toScreen(c.at.map((o, i) => o + c.x[i] * u + c.y[i] * v), w, h)); }
    const r = this.#reach(), from = this.#middle(c), at = (u, v = 0) => this.view.cam.toScreen(from.map((o, i) => o + (c.kind === "axis" ? c.along[i] * u * 1.6 : c.x[i] * u + c.y[i] * v)), w, h);
    if (c.kind === "point") return [this.view.cam.toScreen(c.at, w, h)];
    return c.kind === "axis" ? [at(-r), at(r)] : [at(-r, -r), at(r, -r), at(r, r), at(-r, r)];
  }
  #constructs(g, w, h) {
    const light = document.documentElement.dataset.theme === "light";
    for (const c of this.constructs) {
      const p = this.#drawn(c, w, h), color = c.on || c.made ? "#ff9d2e" : light ? "#a8741a" : "#d9a441";
      g.strokeStyle = g.fillStyle = color; g.lineWidth = c.on ? 2.2 : 1.3;
      g.beginPath();
      if (c.kind === "point") { const [x, y] = p[0]; g.moveTo(x, y - 6); g.lineTo(x + 6, y); g.lineTo(x, y + 6); g.lineTo(x - 6, y); g.closePath(); g.fill(); continue; }
      p.forEach((q, i) => (i ? g.lineTo(...q) : g.moveTo(...q)));
      if (c.kind === "axis") g.setLineDash([10, 4, 2, 4]);
      else { g.closePath(); g.globalAlpha = c.on || c.made ? 0.2 : 0.1; g.fill(); g.globalAlpha = 1; }
      g.stroke(); g.setLineDash([]);
    }
  }
  /** The construction of one of the kinds under a point of the page; `sure` when its line or its
   *  point is, and not only the inside of a plane. */
  constructAt(x, y, kinds) {
    const box = this.canvas.getBoundingClientRect(), [w, h] = this.size(), q = [x - box.left, y - box.top];
    let best = null;
    for (const c of this.constructs || []) {
      if (!kinds.includes(c.kind)) continue;
      const p = this.#drawn(c, w, h);
      let far = p.length < 2 ? Math.hypot(p[0][0] - q[0], p[0][1] - q[1]) - 4 : Infinity, inside = false;
      for (let i = 0; i < (p.length === 2 ? 1 : p.length > 2 ? 4 : 0); i++) {
        const a = p[i], b = p[(i + 1) % p.length], d = [b[0] - a[0], b[1] - a[1]], l = d[0] ** 2 + d[1] ** 2, t = l ? Math.min(Math.max(((q[0] - a[0]) * d[0] + (q[1] - a[1]) * d[1]) / l, 0), 1) : 0;
        far = Math.min(far, Math.hypot(a[0] + t * d[0] - q[0], a[1] + t * d[1] - q[1]));
        if (a[1] > q[1] !== b[1] > q[1] && q[0] < (d[0] * (q[1] - a[1])) / d[1] + a[0]) inside = !inside;
      }
      const sure = far < 6;
      if (!sure && !(inside && p.length > 2)) continue;
      const rank = sure ? far : 100 + far;
      if (!best || rank < best.rank) best = { id: c.id, sure, rank };
    }
    return best;
  }
  /** The places a tool was clicked at, numbered when their order matters; words stand beside theirs. With `full` false only a ring. */
  #spots(g, w, h) {
    const color = document.documentElement.dataset.theme === "light" ? "#b25c00" : "#ffb45c";
    for (const { at, text, full } of this.spots) {
      const [x, y] = this.view.cam.toScreen(at, w, h);
      g.fillStyle = g.strokeStyle = color; g.beginPath(); g.arc(x, y, text && text.length < 3 ? 9 : full == null ? 3.5 : full ? 6 : 4, 0, 7);
      if (full === false) { g.lineWidth = 1.6; g.stroke(); } else g.fill();
      if (text?.length > 2) {
        g.font = "600 12px system-ui"; g.textAlign = "left"; g.textBaseline = "middle";
        const wide = g.measureText(text).width; g.beginPath(); g.roundRect(x + 8, y - 10, wide + 12, 20, 5); g.fill(); g.fillStyle = "#1b1f27"; g.fillText(text, x + 14, y + 0.5);
      } else if (text) { g.fillStyle = "#1b1f27"; g.font = "700 12px system-ui"; g.textAlign = "center"; g.textBaseline = "middle"; g.fillText(text, x, y + 0.5); }
    }
  }
  /** The line between the nearest points of what is measured, with its length. */
  #measured(g, w, h) {
    const { from, to, text } = this.measured, a = this.view.cam.toScreen(from, w, h), b = this.view.cam.toScreen(to, w, h);
    const light = document.documentElement.dataset.theme === "light", l = Math.hypot(b[0] - a[0], b[1] - a[1]), color = light ? "#b25c00" : "#ffb45c";
    g.strokeStyle = g.fillStyle = color; g.lineWidth = 1.8;
    g.beginPath(); g.moveTo(...a); g.lineTo(...b); g.stroke();
    for (const p of [a, b]) { g.beginPath(); g.arc(...p, 3.5, 0, 7); g.fill(); }
    g.font = "600 13px system-ui"; g.textAlign = "center"; g.textBaseline = "middle";
    // Beside the line, not over it.
    const x = l > 1 ? -(b[1] - a[1]) / l : 0, y = l > 1 ? (b[0] - a[0]) / l : -1, up = y > 0 ? -1 : 1;
    const off = 16 + (Math.abs(x) * g.measureText(text).width) / 2;
    this.hits ||= [];
    this.#text(g, [(a[0] + b[0]) / 2 + x * up * off, (a[1] + b[1]) / 2 + y * up * off], text, color, { id: "", ghost: true }); this.hits.pop();
  }
  #axes(g, to, w, h) {
    const o = to([0, 0]), far = (w + h) * this.px() * 2;
    for (const [d, c] of [[[far, 0], this.state.plane.x], [[0, far], this.state.plane.y]]) {
      const i = c.findIndex(v => Math.abs(v) > 0.999);
      g.strokeStyle = ["#dc3c3c88", "#3caa3c88", "#3c64e6aa"][i] || "#8888";
      g.lineWidth = 1;
      const a = to([-d[0], -d[1]]), b = to(d);
      g.beginPath(); g.moveTo(...a); g.lineTo(...b); g.stroke();
    }
    g.beginPath(); g.arc(...o, 2, 0, 7); g.fillStyle = "#8888"; g.fill();
  }
  #dims(g, to, ink) {
    g.font = "12px system-ui"; g.textAlign = "center"; g.textBaseline = "middle";
    // What a closed group holds is not drawn, or faintly.
    const held = this.held();
    for (const c of this.state.constraints) {
      if (c.value == null || !c.draw || held.get(c.id) === false) continue;
      const on = this.marks.has(c.id), color = on ? ink.pick : c.driven || held.has(c.id) ? ink.soft : ink.dim;
      g.strokeStyle = g.fillStyle = color; g.lineWidth = on ? 1.8 : 1;
      for (const l of c.draw.lines) { g.beginPath(); l.forEach((p, i) => (i ? g.lineTo(...to(p)) : g.moveTo(...to(p)))); g.stroke(); }
      for (const [tip, dir] of c.draw.arrows) {
        const a = to(tip), b = to([tip[0] + dir[0] * 100 * this.px(), tip[1] + dir[1] * 100 * this.px()]), l = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1, x = (b[0] - a[0]) / l, y = (b[1] - a[1]) / l;
        g.beginPath(); g.moveTo(...a); g.lineTo(a[0] - x * 9 - y * 3, a[1] - y * 9 + x * 3); g.lineTo(a[0] - x * 9 + y * 3, a[1] - y * 9 - x * 3); g.closePath(); g.fill();
      }
      this.#text(g, to(c.draw.text), c.written || c.value, color, { id: c.id, size: true });
      // A theoretically exact size stands in a box.
      if (c.noted?.role === "exact") { const b = this.hits.at(-1); g.strokeStyle = color; g.lineWidth = 1; g.strokeRect(b.x - b.w + 0.5, b.y - 9.5, b.w * 2 - 1, 19); }
    }
  }
  #text(g, [x, y], text, color, hit) {
    const half = g.measureText(text).width / 2 + 4, view = getComputedStyle(document.documentElement).getPropertyValue("--view");
    g.fillStyle = view; g.globalAlpha = 0.86; g.fillRect(x - half, y - 9, half * 2, 18); g.globalAlpha = 1;
    g.fillStyle = color; g.fillText(text, x, y + 0.5);
    this.hits.push({ ...hit, x, y, w: half + 2, h: 11 });
  }
  /** The constraints that closed groups hold, and whether each is shown. */
  held() { return new Map((this.state.groups || []).flatMap(b => (b.open ? [] : b.held.map(id => [id, b.show])))); }
  /** Constraints other than sizes: a letter or sign beside what they hold. */
  #marks(g, to, ink) {
    const used = new Map(), s = this.state, held = this.held();
    g.font = "11px system-ui"; g.textAlign = "center"; g.textBaseline = "middle";
    const put = (c, uv, key) => {
      const n = used.get(key) || 0, [x, y] = to(uv);
      used.set(key, n + 1);
      const X = x + 13 + n * 17, Y = y - 13, on = this.marks.has(c.id);
      g.fillStyle = on ? ink.pick : "#8893a644"; g.beginPath(); g.roundRect(X - 7.5, Y - 7.5, 15, 15, 3); g.fill();
      g.fillStyle = on ? "#1c1f26" : ink.dim; g.fillText(MARK[c.label] || "•", X, Y + 0.5);
      this.hits.push({ id: c.id, x: X, y: Y, w: 8, h: 8 });
    };
    for (const c of s.constraints) {
      if (c.value != null || c.label === "coincident" || c.label === "pattern" || held.get(c.id) === false || (c.curves.length && c.curves.every(i => s.curves[i].gone))) continue;
      if (c.curves.length && !(c.points.length && c.label !== "symmetric")) for (const i of c.curves) { const p = s.curves[i].path; put(c, s.curves[i].kind === "line" ? [(p[0][0] + p[1][0]) / 2, (p[0][1] + p[1][1]) / 2] : p[p.length >> 3], "c" + i); }
      else if (c.points.length) put(c, s.points[c.points[0]].at, "p" + c.points[0]);
    }
  }
  /** What the tool would draw with a click here. */
  #ghost(g, to, ink) {
    const at = this.snap, p = this.placed, last = p.at(-1), s = this.state, edits = EDITS.has(this.tool);
    if (edits) {
      // The curve under the pointer, and the first of two that were clicked.
      const on = this.tool === "offset" && this.ready ? null : at?.c;
      for (const [i, w] of [[on, 2], ...p.map(q => [q.c, 3])]) if (i != null && s.curves[i]) { g.strokeStyle = ink.pick; g.lineWidth = w; g.beginPath(); s.curves[i].path.forEach((q, j) => (j ? g.lineTo(...to(q)) : g.moveTo(...to(q)))); g.stroke(); }
    }
    for (const [list, color] of [[this.seen?.add, ink.pick], [this.seen?.gone, ink.bad]]) for (const path of list || []) { g.strokeStyle = color; g.lineWidth = color === ink.bad ? 4 : 2.4; g.beginPath(); path.forEach((q, j) => (j ? g.lineTo(...to(q)) : g.moveTo(...to(q)))); g.stroke(); }
    g.fillStyle = ink.pick;
    for (const q of this.seen?.dots?.[0] || []) { const [x, y] = to(q); g.beginPath(); g.arc(x, y, 2.6, 0, 7); g.fill(); }
    if (at && this.tool !== "select" && !(edits && at.p == null)) {
      const [x, y] = to([at.x, at.y]);
      g.strokeStyle = ink.pick; g.lineWidth = 1.6;
      g.beginPath();
      if (at.p != null) g.rect(x - 5, y - 5, 10, 10); else if (at.c != null) { g.moveTo(x - 5, y - 5); g.lineTo(x + 5, y + 5); g.moveTo(x + 5, y - 5); g.lineTo(x - 5, y + 5); } else { g.moveTo(x - 5, y); g.lineTo(x + 5, y); g.moveTo(x, y - 5); g.lineTo(x, y + 5); }
      g.stroke();
    }
    if (!last || !at || edits) return;
    g.strokeStyle = ink.pick; g.lineWidth = 1.6; g.beginPath();
    const a = [last.x, last.y], b = [at.x, at.y], poly = pts => pts.forEach((q, i) => (i ? g.lineTo(...to(q)) : g.moveTo(...to(q))));
    let size = "";
    const f = v => String(+(v / this.unitSize).toFixed(this.unit === "mm" ? 2 : 3));
    if (SKETCH_TOOLS[this.tool].clicks) {
      const q = p[0], e = p[1] || at;
      if (p.length === 1) { poly([a, b]); size = f(Math.hypot(b[0] - a[0], b[1] - a[1])); }
      else if (SKETCH_TOOLS[this.tool].turns) { poly([[e.x, e.y], [q.x, q.y], b]); size = "R" + f(Math.hypot(e.x - q.x, e.y - q.y)); }
      else if (!this.seen?.add?.length) poly([...p.map(q => [q.x, q.y]), b]);
    } else if (this.tool === "polygon") size = (this.sizes.outside ? "⌀" + f(2 * Math.hypot(b[0] - a[0], b[1] - a[1])) : "R" + f(Math.hypot(b[0] - a[0], b[1] - a[1])));
    else if (this.tool === "slot" || this.tool === "ellipse") {
      const q = [p[0].x, p[0].y], e = p[1] ? [p[1].x, p[1].y] : b, l = Math.hypot(e[0] - q[0], e[1] - q[1]) || 1;
      poly([q, e]);
      size = p[1] && this.tool === "slot" ? f((2 * Math.abs((e[0] - q[0]) * (b[1] - q[1]) - (e[1] - q[1]) * (b[0] - q[0]))) / l) : p[1] ? "" : f(l);
    } else if (this.tool === "line") { poly([a, b]); size = f(Math.hypot(b[0] - a[0], b[1] - a[1])); }
    else if (this.tool === "rectangle" || this.tool === "middle") {
      const o = this.tool === "middle" ? [2 * a[0] - b[0], 2 * a[1] - b[1]] : a;
      poly([o, [b[0], o[1]], b, [o[0], b[1]], o]);
      size = f(Math.abs(b[0] - o[0])) + " × " + f(Math.abs(b[1] - o[1]));
    } else if (this.tool === "circle") {
      const r = Math.hypot(b[0] - a[0], b[1] - a[1]);
      poly(Array.from({ length: 73 }, (_, i) => [a[0] + r * Math.cos((i * Math.PI) / 36), a[1] + r * Math.sin((i * Math.PI) / 36)]));
      size = "⌀" + f(2 * r);
    } else if (this.tool === "control") {
      const at = [...p.map(q => [q.x, q.y]), ...(Math.hypot(b[0] - a[0], b[1] - a[1]) > 1e-6 ? [b] : [])];
      poly(at);
      poly(pulled(at, Number(this.sizes.degree) || 3));
    } else if (this.tool === "spline") poly(natural([...p.map(q => [q.x, q.y]), ...(Math.hypot(b[0] - a[0], b[1] - a[1]) > 1e-6 ? [b] : [])]));
    else if (this.tool === "arc") {
      if (p.length === 1) poly([a, b]);
      else {
        const q = [p[0].x, p[0].y], u = [a[0] - q[0], a[1] - q[1]], v = [b[0] - q[0], b[1] - q[1]], t = 2 * (u[0] * v[1] - u[1] * v[0]);
        if (Math.abs(t) > 1e-9) {
          const uu = u[0] ** 2 + u[1] ** 2, vv = v[0] ** 2 + v[1] ** 2, m = [q[0] + (v[1] * uu - u[1] * vv) / t, q[1] + (u[0] * vv - v[0] * uu) / t], r = Math.hypot(q[0] - m[0], q[1] - m[1]);
          let from = Math.atan2(q[1] - m[1], q[0] - m[0]), to_ = Math.atan2(a[1] - m[1], a[0] - m[0]);
          if (t > 0) [from, to_] = [to_, from];
          while (to_ < from) to_ += Math.PI * 2;
          poly(Array.from({ length: 49 }, (_, i) => { const z = from + ((to_ - from) * i) / 48; return [m[0] + r * Math.cos(z), m[1] + r * Math.sin(z)]; }));
          size = "R" + f(r);
        }
      }
    }
    g.stroke();
    if (size) { const [x, y] = to(b); g.font = "12px system-ui"; this.#text(g, [x + 34, y + 20], size, ink.pick, { id: "", ghost: true }); this.hits.pop(); }
  }
}
