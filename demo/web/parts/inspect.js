// What bodies weigh, where they touch, and how their faces and edges run on.
// The engine's side is demo/engine/inspecting.mbt, inspecting_faces.mbt, holes.mbt and comparing.mbt.
const RED = [224, 49, 49], GREEN = [47, 158, 68], AMBER = [240, 170, 40], PURPLE = [190, 90, 220], BLUE = [0, 127, 255];
const MANY = 30, ROWS = 200;
// `pick`: what a click takes; `most` at a time; `auto` asks without a button, whatever the size.
const KINDS = {
  mass: ["Mass properties", "Weight, centre and moments of inertia", { pick: "body", auto: true }],
  interference: ["Interference", "Where bodies run into each other", { pick: "body" }],
  clearance: ["Clearance", "Which bodies are closer than they should be", { pick: "body" }],
  overhang: ["Overhangs, measured", "How much leans out too far for a 3D printer, face by face", { pick: "body", most: 1, auto: true }],
  thickness: ["Wall thickness", "Where walls are thinner than they should be", { pick: "body" }],
  machinability: ["Can it be milled?", "Corners, pockets and walls that a milling cutter can't make, or hardly", { pick: "body" }],
  socket_reach: ["Room for a tool", "Whether a socket or a screwdriver gets to a round edge", { pick: "edge", most: 1, auto: true }],
  threads: ["Threads", "Which threads the bodies have, and which way they turn", { pick: "body", auto: true }],
  free_occurrences: ["Loose parts", "Parts that no joint holds, and what they are next to", { pick: "none" }],
  fastener_rationalize: ["Rare screws", "Screws of a size used once or twice, that a more common one could replace", { pick: "none" }],
  sweep_clearance: ["Clearance along a way", "How close a part comes to the others as it moves", { pick: "part", most: 1 }],
  parameter_sweep: ["Try other values", "Whether the design still holds as a parameter changes", { pick: "none" }],
  compare: ["Compare bodies", "What is in one body and not in another", { pick: "body", most: 2, auto: true }],
  hole_stacks: ["Hole stacks", "Holes in a line through several bodies, and how far a bolt grips", { pick: "body" }],
  holes: ["Hole table", "Every hole with its size, depth and thread, and how many are alike", { pick: "body", most: 1 }],
  minimum_radius: ["Minimum radius", "How sharply faces and edges bend at most, for a ball cutter", { pick: "face edge" }],
  continuity: ["Continuity", "How faces run on over their common edges", { pick: "edge" }],
  isocurve: ["Isocurves", "The lines of a face's own directions", { pick: "face", auto: true }],
  control_net: ["Control nets", "The points that pull a free-form face into its shape", { pick: "face", auto: true }],
  control_net_check: ["Check a control net", "Points on top of each other, uneven creases and lines that could go", { pick: "face", most: 1 }],
  face_kernel_info: ["About a face", "What kind of surface it is, where it is from and how it is bounded", { pick: "face", most: 1, auto: true }],
  surface_types: ["Kinds of faces", "Every face in the colour of its kind", { pick: "none", auto: true }],
  curvature_comb: ["Curvature combs", "Teeth as long as an edge or a face bends", { pick: "face edge", auto: true }],
};
const UP = { "up": [0, 0, 1], "down": [0, 0, -1], "along x": [1, 0, 0], "against x": [-1, 0, 0], "along y": [0, 1, 0], "against y": [0, -1, 0] };
// What takes long, and is asked of another engine: it can be stopped.
const LONG = new Set(["thickness", "machinability", "interference", "clearance", "parameter_sweep", "fastener_rationalize", "free_occurrences", "sweep_clearance"]);
const MACHINES = [["3axis", "From above"], ["3plus2", "From all six sides"], ["5axis", "In five axes"]];
const SURFACES = { plane: "Flat", plane_through: "Flat, through three points", cylinder: "Cylinder", cone: "Cone", sphere: "Ball", ball_patch: "Patch of a ball", torus: "Ring", spline: "Free-form", nurbs: "Free-form, with weights", revolution: "Turned", blend: "Rounding", sweep: "Drawn along a way" };
const WAYS = [["x", "Along x"], ["y", "Along y"], ["z", "Along z"], ["-x", "Against x"], ["-y", "Against y"], ["-z", "Against z"]];
const FAULTS = { sharp_internal_corner: "Sharp inner corner", small_internal_radius: "Small inner radius", high_ld_ratio: "Deep for its radius", undercut: "Out of the cutter's reach", thin_wall: "Thin wall", narrow_gap: "Narrow gap", no_matching_tool: "No cutter fits" };
const VERDICTS = { gap: ["Gap", PURPLE], sharp: ["Sharp", RED], curvature_jump: ["Smooth, but the bend jumps", AMBER], smooth: ["Smooth", GREEN] };

export default page => {
  const { el } = page;
  const z = { gap: "0", tolerance: "0.01", count: "8", across: "4", density: "40", scale: "", angle: "45", up: "up", thin: "1", method: "ray",
    machine: "3axis", radius: "", ratio: "", wall: "", cutters: "", socket: "13", reach: "50", flip: false, threads: true, parameter: "", from: "", to: "", steps: "10",
    along: "x", joint: "", start: "0", end: "20", step: "1", room: "0", net: "0.2",
    boxed: false, slots: true, near: "", aside: "", across_from: "", across_to: "" };
  let slow = ""; // that threads will make it take long
  let second = null; // the engine beside the first that measures walls
  let kind = "mass", bodies = [], picks = [], found = null, why = "", busy = false, waits = 0, on = false, row = -1;
  const size = () => page.state.unitSize || 1, units = () => page.state.units || "mm", mm = x => page.length(x);
  const how = () => KINDS[kind][2], index = name => page.state.bodies.findIndex(b => b.name === name);
  const number = (key, label, least, most) => { const x = Number(z[key].replace(/ *(mm|cm|m|in|ft)$/, "")); if (!z[key].trim() || !(x >= least && x <= most)) throw new Error(`${label} is a number from ${least} to ${most}.`); return x; };
  const plural = (n, one, many = one + "s") => `${n} ${n === 1 ? one : many}`;
  const weight = g => (Math.abs(g) >= 1000 ? `${+(g / 1000).toPrecision(6)} kg` : `${+g.toPrecision(6)} g`);

  function question() {
    const q = { command: kind };
    if (kind === "overhang") return { ...q, ...(bodies.length ? { body: bodies[0] } : {}), direction: UP[z.up], angle: number("angle", "The angle", 0, 90) };
    if (kind === "thickness") return { ...q, method: z.method, min: number("thin", "The thickness", 1e-3, 1e5) * size(), places: 40, mesh: true };
    if (kind === "compare") return bodies.length === 2 ? { ...q, a: index(bodies[0]), b: index(bodies[1]), tolerance: number("tolerance", "The tolerance", 1e-6, 1e6) * size() } : null;
    if (kind === "socket_reach") { const e = picks[0]; return e ? { ...q, body: page.state.bodies[e.body].name, edge: e.edge, diameter: number("socket", "The diameter", 1e-6, 1e6) * size(), length: number("reach", "The length", 1e-6, 1e6) * size(), flip: z.flip } : null; }
    if (kind === "holes") return { ...q, ...(bodies.length ? { body: bodies[0] } : {}) };
    if (kind === "surface_types") return q;
    if (kind === "face_kernel_info" || kind === "control_net_check") { const f = picks[0]; return f ? { ...q, body: page.state.bodies[f.body].name, face: f.face, ...(kind === "control_net_check" ? { tolerance_mm: number("net", "The tolerance", 1e-6, 100 / size()) * size() } : {}) } : null; }
    if (kind === "sweep_clearance") {
      const c = moved();
      if (!c) return null;
      const by = z.joint ? 1 : size(), k = "xyz".indexOf(z.along.at(-1)), way = [0, 0, 0];
      way[k] = z.along.length > 1 ? -1 : 1;
      const from = number("start", "The start", -1e6, 1e6), to = number("end", "The end", -1e6, 1e6), step = number("step", "The step", 1e-6, 1e6);
      if (Math.abs(to - from) / step > 2000) throw new Error("That is more than 2000 places: take a larger step.");
      return { ...q, occurrence: c, ...(z.joint ? { joint: Number(z.joint) } : { direction: way }), from: from * by, to: to * by, step: step * by, clearance: number("room", "The clearance", 0, 1e6) * size() };
    }
    if (kind === "parameter_sweep") {
      const name = z.parameter || parameters()[0]?.name;
      if (!name) return null;
      return { ...q, parameter: name, from: number("from", "The first value", -1e9, 1e9), to: number("to", "The last value", -1e9, 1e9), steps: number("steps", "The number of values", 2, 50) };
    }
    if (kind === "machinability") {
      const more = (key, name, label, least, by) => (z[key].trim() ? { [name]: number(key, label, least, 1e6) * by } : {});
      const cutters = z.cutters.split(/[\s;,]+/).filter(Boolean).map(Number);
      if (cutters.some(d => !(d > 0))) throw new Error("The cutters are their diameters, with a space between.");
      Object.assign(q, { machine: z.machine, ...more("radius", "min_internal_radius_mm", "The radius", 0, size()), ...more("ratio", "max_ld_ratio", "The depth", 0, 1), ...more("wall", "min_wall_mm", "The wall", 0, size()), ...(cutters.length ? { tool_diameters_mm: cutters.map(d => d * size()) } : {}) });
    }
    if ((kind === "interference" || kind === "clearance") && z.threads) q.ignore_threads = true;
    if ((kind === "interference" || kind === "clearance") && z.boxed) q.envelopes = true;
    if (kind === "hole_stacks") {
      const across = z.across_from.trim() || z.across_to.trim() ? [z.across_from.trim() ? number("across_from", "The smallest hole", 0, 1e6) * size() : 0, z.across_to.trim() ? number("across_to", "The largest hole", 0, 1e6) * size() : 1e9] : null;
      if (across && across[0] > across[1]) throw new Error("The smallest hole is larger than the largest.");
      Object.assign(q, { slots: z.slots, ...(z.near.trim() ? { touching: number("near", "The gap between the parts", 0, 10 / size()) * size() } : {}), ...(z.aside.trim() ? { axis_tolerance: number("aside", "The offset of the holes", 0, 10 / size()) * size() } : {}), ...(across ? { diameters: [across] } : {}) });
    }
    if (how().pick === "body") {
      if (bodies.length) q.bodies = bodies; else if (page.state.bodies.length > 1) q.bodies = page.state.bodies.filter((b, i) => page.view ? page.view.looks[i]?.shown : b.shown).map(b => b.name), q.unchosen = true;
      if (kind === "clearance") q.clearance = number("gap", "The clearance", 0, 1e6) * size();
      if (q.bodies && !q.bodies.length) throw new Error("No body is shown.");
      return q;
    }
    const of = k => picks.filter(p => p[k] != null).map(p => ({ body: p.body, [k]: p[k] }));
    if (kind === "isocurve") return picks.length ? { ...q, faces: of("face"), count: number("count", "The number of curves", 1, 100) } : null;
    if (kind === "control_net") return picks.length ? { ...q, faces: of("face") } : null;
    if (kind === "curvature_comb") return picks.length ? { ...q, faces: of("face"), edges: of("edge"), count: number("across", "The number of curves", 1, 100), density: number("density", "The number of teeth", 2, 1000), ...(z.scale.trim() ? { scale: number("scale", "The scale", 1e-9, 1e9) } : {}) } : null;
    if (kind === "minimum_radius") return { ...q, faces: of("face"), edges: of("edge") };
    return { ...q, edges: of("edge") };
  }
  async function ask() {
    const mine = ++waits, of = page.state;
    found = null; why = ""; slow = ""; row = -1; busy = false;
    try {
      const q = question();
      if (q) {
        busy = true;
        page.redraw();
        if (kind === "interference" || kind === "clearance") {
          const told = await page.call("inspect", JSON.stringify({ command: "threads", ...(q.bodies ? { bodies: q.bodies } : {}) }));
          if (mine !== waits || of !== page.state || !on) return;
          if (told.slow) { slow = told.slow; page.redraw(); }
          if (kind === "clearance") {
            const much = await page.call("inspect", JSON.stringify({ ...q, estimate: true }));
            if (mine !== waits || of !== page.state || !on) return;
            if (much.slow) { slow = [slow, much.slow].filter(Boolean).join(" "); page.redraw(); }
          }
        }
        const answer = LONG.has(kind) ? await beside(q) : await page.call("inspect", JSON.stringify(q));
        if (mine !== waits || of !== page.state || !on) return;
        if (answer.error) why = answer.error + (answer.not_built?.length ? ` These steps aren't built: ${answer.not_built.slice(0, 6).map(n => `${n.step} (${n.why})`).join(", ")}.` : ""); else { found = answer; if (kind === "thickness") found.least = q.min; if (kind === "socket_reach") found.length = q.length; if (kind === "sweep_clearance") found.angle = joints.find(j => String(j.id) === z.joint)?.turns; }
      }
    } catch (e) { if (mine !== waits) return; why = e.message; }
    busy = false;
    show();
    page.redraw();
  }
  /** What takes long is asked of another engine, so that the page stays free. */
  async function beside(q) {
    second?.end();
    const h = (second = page.helper());
    try { await h.design("drawing_design"); return await h.call("inspect", JSON.stringify(q)); } finally { h.end(); if (second === h) second = null; }
  }
  function halt() { waits++; second?.end(); second = null; busy = false; why = "Stopped."; page.redraw(); }
  /** The placed component that the chosen body stands in. */
  const moved = () => page.state.bodies[picks[0]?.body]?.path?.at(-1);
  const parameters = () => (page.state.params || []).filter(p => p.value != null && !p.error).sort((a, b) => b.user - a.user);
  /** The walls by their thickness: which colour a triangle of the answer gets. */
  const bands = () => { const least = found.least; return [[least, RED, `Thinner than ${mm(least)}`], [least * 2, AMBER, `Up to ${mm(least * 2)}`], [least * 4, GREEN, `Up to ${mm(least * 4)}`], [Infinity, BLUE, "Thicker"]]; };
  const measured = () => found.bodies.filter(b => !bodies.length || bodies.includes(b.body));
  /** Ask at once where that is quick; a large design waits for the button. */
  function again() {
    // Bodies chosen after the walls were measured only choose what is shown of them.
    if (kind === "thickness" && found) { row = -1; show(); return page.redraw(); }
    waits++;
    found = null; why = ""; row = -1; busy = false;
    if (kind !== "parameter_sweep" && kind !== "sweep_clearance" && (how().auto || page.state.bodies.length <= MANY || bodies.length || picks.length)) return ask();
    show();
    page.redraw();
  }

  const frame = (lo, hi) => { const p = k => [0, 1, 2].map(a => ((k >> a) & 1 ? hi : lo)[a]); return [[0, 1], [2, 3], [4, 5], [6, 7], [0, 2], [1, 3], [4, 6], [5, 7], [0, 4], [1, 5], [2, 6], [3, 7]].map(([a, b]) => [p(a), p(b)]); };
  /** What the answer draws in the view: `lines`, `spots`, `tints` and marked `edges`. */
  function drawing() {
    const out = { lines: [], spots: [], tints: [], edges: picks.filter(p => p.edge != null).map(p => [p.body, p.edge]) };
    const line = (points, color, more) => out.lines.push({ body: 0, points, color, width: 2, ...more });
    const faces = (body, list, color) => out.tints.push({ body, faces: new Set(list), color });
    for (const p of picks) if (p.face != null && kind !== "isocurve") faces(p.body, [p.face], [76, 127, 203]);
    if (!found) return out;
    const now = rows()[row]?.of;
    if (kind === "mass") out.spots.push({ at: found.center, text: "Centre" });
    if (kind === "interference" || kind === "clearance") for (const o of now ? [now] : (found.overlaps || []).slice(0, ROWS)) if (o.min) { for (const l of frame(o.min, o.max)) line(l, RED, { body: index(o.a), over: true }); out.spots.push({ at: o.center, text: "" }); }
    if (kind === "clearance") for (const n of now ? [now] : found.near.slice(0, ROWS)) if (n.from) { line([n.from, n.to], AMBER, { over: true, width: 4 }); out.spots.push({ at: n.from, text: now ? mm(n.distance) : "" }); }
    if (now?.places) for (const [i, b] of page.state.bodies.entries()) if (b.path?.some(id => now.places.includes(id))) out.tints.push({ body: i, faces: { has: () => true }, color: AMBER });
    if (kind === "machinability") for (const x of now ? [now] : found.issues.slice(0, ROWS)) {
      const color = x.severity === "error" ? RED : AMBER;
      if (x.faces.length) faces(index(x.body), x.faces, color);
      if (now && x.edge != null) out.edges.push([index(x.body), x.edge]);
      if (now) out.spots.push({ at: x.location, text: x.measured_mm != null ? mm(x.measured_mm) : "" });
    }
    if (kind === "socket_reach") {
      const end = found.origin.map((x, a) => x + found.direction[a] * found.length);
      line([found.origin, end], found.clear ? GREEN : RED, { over: true, width: 4 });
      for (const b of found.blocked) for (const l of frame(b.min, b.max)) line(l, RED, { body: index(b.body), over: true });
    }
    if (kind === "hole_stacks") for (const s of now ? [now] : found.stacks.slice(0, ROWS)) if (s.start) line([s.start, s.end], BLUE, { width: 4, over: true });
    if (kind === "threads") for (const t of now ? [now] : found.threads.slice(0, ROWS)) line([t.start, t.end].map(k => t.origin.map((x, a) => x + t.axis[a] * k)), t.internal ? BLUE : PURPLE, { body: index(t.body), over: true, width: 4 });
    if (kind === "overhang") for (const x of now ? [now] : found.faces) { faces(index(x.body), [x.face], RED); if (now) out.spots.push({ at: x.steepest_at, text: `${+x.steepest_angle.toFixed(1)}°` }); }
    if (kind === "thickness") {
      for (const b of measured()) if (b.shades) for (const [k, [most, color]] of bands().entries()) {
        const least = k ? bands()[k - 1][0] : -1, places = [];
        for (const t of b.triangles) { const of = t.map(v => b.shades[v]).filter(x => x != null), mean = of.reduce((a, x) => a + x, 0) / of.length; if (of.length && mean >= least && mean < most) places.push(...t.map(v => b.positions[v])); }
        if (places.length) out.tints.push({ body: index(b.body), places, color });
      }
      if (now) out.spots.push({ at: now.at, text: mm(now.thickness) });
    }
    if (kind === "continuity") for (const s of now ? [now] : found.seams) line(s.points, VERDICTS[s.verdict][1], { body: index(s.body), width: 4 });
    if (kind === "isocurve") for (const f of found.faces) for (const points of f.curves) line(points, BLUE, { body: index(f.body), width: 1.6 });
    if (kind === "control_net") for (const n of now ? [now] : found.nets) {
      const net = n.control_points, body = index(n.body);
      for (const l of [...net, ...net[0].map((_, j) => net.map(row => row[j]))]) if (l.length > 1) line(l, AMBER, { body, width: 1.6, over: true });
      if (now || found.nets.length === 1) if (net.length * net[0].length <= 400) for (const at of net.flat()) out.spots.push({ at, text: "" });
    }
    if (kind === "surface_types") found.bodies.forEach((faces_, body) => found.kinds.forEach((k, i) => { const list = faces_.flatMap((x, face) => (x === i ? [face] : [])); if (list.length && k.color) faces(body, list, k.color); }));
    if (kind === "holes") for (const h of now ? now.holes.map(i => found.holes[i]) : found.holes.slice(0, ROWS)) line([h.center, h.center.map((x, a) => x + h.axis[a] * h.depth)], h.off_normal ? RED : BLUE, { body: index(h.body), over: true, width: 4 });
    if (kind === "sweep_clearance") for (const x of now ? [now] : found.pairs.slice(0, ROWS)) if (x.from && x.min_clearance > 0) { line([x.from, x.to], AMBER, { over: true, width: 4 }); if (now) out.spots.push({ at: x.from, text: mm(x.min_clearance) }); }
    if (kind === "control_net_check") for (const x of now ? [now] : found.findings) if (x.at) out.spots.push({ at: x.at, text: "" });
    if (kind === "curvature_comb") for (const c of found.combs) { const body = index(c.body); for (const t of c.teeth) line(t, PURPLE, { body, width: 1.2 }); line(c.teeth.map(t => t[1]), PURPLE, { body, width: 2 }); }
    if (kind === "minimum_radius") { if (now) { now.edge != null ? out.edges.push([index(now.body), now.edge]) : faces(index(now.body), [now.face], AMBER); } const at = now?.at || (!now && found.at); if (at) out.spots.push({ at, text: mm(now?.min_radius ?? found.min_radius) }); }
    if (kind === "compare") for (const r of now ? [now] : found.regions) { const color = r.side === "only_in_a" ? RED : GREEN; if (r.show_a.length) faces(index(bodies[0]), r.show_a, color); if (r.show_b.length) faces(index(bodies[1]), r.show_b, color); if (now) out.spots.push({ at: r.at, text: mm(r.max_deviation_mm) }); }
    return out;
  }
  const show = () => page.mark(drawing());
  const cell = t => (/[",\n]/.test(t) ? `"${t.replaceAll('"', '""')}"` : t);
  /** The control points of the nets, a line for each. */
  const csv = nets => ["body,face,i,j,x_mm,y_mm,z_mm,weight", ...nets.flatMap(n => n.control_points.flatMap((row, i) => row.map((q, j) => [cell(n.body), n.face, i, j, ...q, n.weights?.[i][j] ?? 1].join(","))))].join("\n") + "\n";

  const holesCsv = f => ["body,x_mm,y_mm,z_mm,axis_x,axis_y,axis_z,diameter_mm,depth_mm,through,thread,counterbore_mm,countersink_mm,made_by", ...f.holes.map(h => [cell(h.body), ...h.center, ...h.axis, h.diameter, h.depth, h.through ? "yes" : "no", cell(h.thread?.designation || ""), h.counterbore?.diameter ?? "", h.countersink?.diameter ?? "", cell(h.source_feature?.name || "")].join(","))].join("\n") + "\n";

  /** The lines of the answer that can be clicked: { text, dim, of, at }. */
  function rows() {
    if (!found) return [];
    const hole = (h, more) => ({ text: `Ø ${mm(h.d_mm)}${h.slot ? `, a slot ${mm(h.slot.length_mm)} long` : ""}`, ...more });
    if (kind === "interference") return found.overlaps.map(o => ({ text: `${o.a} and ${o.b}`, dim: `${page.volume(o.volume)}${o.intended ? ` · meant so: ${o.intended.replace(/^declared \((.*)\)$/s, "$1")}` : ""}`, of: o, at: o.center }));
    if (kind === "clearance") return [...found.overlaps.map(o => ({ text: `${o.a} and ${o.b}`, dim: `run into each other: ${page.volume(o.volume)}`, of: o, at: o.center })), ...found.near.map(n => ({ text: `${n.a} and ${n.b}`, dim: `${n.exact ? "" : "about "}${mm(n.distance)} apart`, of: n, at: n.from }))];
    if (kind === "machinability") return [...found.issues].sort((a, b) => (b.severity === "error") - (a.severity === "error")).map(x => ({ text: FAULTS[x.kind] || x.kind, dim: `${x.body} · ${x.message}`, of: x, at: x.location }));
    if (kind === "socket_reach") return found.blocked.map(b => ({ text: b.body, dim: `in the way ${mm(b.from)} from the edge on`, of: b, at: b.min.map((x, a) => (x + b.max[a]) / 2) }));
    if (kind === "hole_stacks") return found.stacks.map(s => ({ ...hole(s.layers.reduce((a, b) => (b.d_mm < a.d_mm ? b : a))), dim: `${s.layers.map(l => l.body).join(", ")} · grips ${mm(s.grip_mm)}`, of: s, at: s.start }));
    if (kind === "holes") return found.groups.map(g => ({ text: `${g.quantity} × Ø ${mm(g.diameter)}${g.thread ? `, ${g.thread}` : ""}`, dim: [g.through ? "through" : `${mm(g.depth)} deep`, g.counterbore ? `counterbore Ø ${mm(g.counterbore.diameter)}, ${mm(g.counterbore.depth)} deep` : "", g.countersink ? `countersink Ø ${mm(g.countersink.diameter)}, ${+g.countersink.angle_deg.toFixed(2)}°` : "", [...new Set(g.holes.map(i => found.holes[i].body))].slice(0, 3).join(", ")].filter(Boolean).join(" · "), of: g, at: found.holes[g.holes[0]].center }));
    if (kind === "sweep_clearance") { const way = found.angle ? x => `${+x.toFixed(3)}°` : mm; return [...found.pairs].sort((a, b) => (b.overlap_intervals.length > 0) - (a.overlap_intervals.length > 0) || (a.min_clearance ?? Infinity) - (b.min_clearance ?? Infinity)).map(x => ({ text: `${x.a} and ${x.b}`, dim: [x.overlap_intervals.length ? `run into each other ${x.overlap_intervals.map(([a, b]) => (a === b ? `at ${way(a)}` : `from ${way(a)} to ${way(b)}`)).join(", ")}` : x.min_clearance == null ? "not known" : x.min_clearance === 0 ? `touch at ${way(x.at)}` : `${mm(x.min_clearance)} apart at ${way(x.at)}`, x.unchecked_steps ? `${plural(x.unchecked_steps, "place")} not measured` : ""].filter(Boolean).join(" · "), of: x, at: x.from })); }
    if (kind === "control_net_check") return found.findings.map(x => (x.kind === "near_coincident" ? { text: "Two points nearly on top of each other", dim: `${mm(x.distance_mm)} apart${x.join_moves_at_most_mm != null ? ` · as one, the face moves by at most ${mm(x.join_moves_at_most_mm)}` : ""}`, of: x, at: x.at } : x.kind === "uneven_crease" ? { text: "An uneven crease", dim: `lines ${x.lines[0] + 1} and ${x.lines[1] + 1}, ${x.direction} · ${x.outliers.length ? `${plural(x.outliers.length, "point")} off the run of the others` : `the gap turns ${plural(x.turns, "time")}`}`, of: x, at: x.at } : { text: "It would do with fewer points", dim: `${x.points_after} for ${x.points_before}; the face moves by at most ${mm(x.bound_mm)}`, of: x }));
    if (kind === "threads") return found.threads.map(t => ({ text: `${t.thread}${t.hand === "left" ? ", left-handed" : ""}`, dim: `${t.body} · ${t.internal ? "in a hole" : "on a shaft"}, ${t.modeled ? "cut" : "only noted"}, ${mm(Math.abs(t.end - t.start))} long`, of: t, at: t.origin }));
    if (kind === "free_occurrences") return found.occurrences.map(x => ({ text: x.name, dim: [x.unseated_fastener ? "nothing fastens it" : x.joints ? `${plural(x.joints, "joint")}, and it can still move in ${plural(x.dof, "way")}` : "no joint holds it", x.nearest_neighbor ? (x.nearest_neighbor.touching ? `touches ${x.nearest_neighbor.name}` : `${mm(x.nearest_neighbor.distance_mm)} from ${x.nearest_neighbor.name}`) : ""].filter(Boolean).join(" · "), of: { places: [x.occurrence] } }));
    if (kind === "fastener_rationalize") return found.consolidation_candidates.map(x => ({ text: `${screw(x.from_sku)} by ${screw(x.to_sku)}`, dim: `${x.safe_verified ? "Fits" : "Not sure that it fits"}: ${x.reason.replace(/^[^;]*; /, "")}`, of: { places: x.affected_occurrences } }));
    if (kind === "control_net" && found.nets.length > 1) return found.nets.map(n => ({ text: `${n.body}: ${n.count.u} by ${n.count.v} points`, dim: `degree ${n.degree.u} and ${n.degree.v}`, of: n, at: n.control_points[n.count.u >> 1][n.count.v >> 1] }));
    if (kind === "overhang") return [...found.faces].sort((a, b) => b.area - a.area).map(x => ({ text: page.area(x.area), dim: `${x.body} · up to ${+x.steepest_angle.toFixed(1)}° from upright`, of: x, at: x.steepest_at }));
    if (kind === "thickness") return measured().flatMap(b => (b.thin_places || []).map(x => ({ text: mm(x.thickness), dim: `${b.body} · ${plural(x.points, "place")} of this face`, of: x, at: x.at }))).sort((a, b) => a.of.thickness - b.of.thickness);
    if (kind === "continuity") return [...found.seams].filter(s => s.verdict !== "smooth").sort((a, b) => Object.keys(VERDICTS).indexOf(a.verdict) - Object.keys(VERDICTS).indexOf(b.verdict) || (b.normal_angle_deg?.value ?? 0) - (a.normal_angle_deg?.value ?? 0)).map(s => ({ text: VERDICTS[s.verdict][0], dim: `${s.body}, ${mm(s.length_mm)} long · ${s.verdict === "gap" ? mm(s.gap_mm.value) + " apart" : s.verdict === "sharp" ? `${+s.normal_angle_deg.value.toFixed(2)}°` : ""}`.replace(/ · $/, ""), of: s, at: s.points[s.points.length >> 1] }));
    if (kind === "minimum_radius") return found.items.filter(i => i.min_radius != null).sort((a, b) => a.min_radius - b.min_radius).map(i => ({ text: mm(i.min_radius), dim: `${i.edge != null ? "An edge" : "A face"} of ${i.body}`, of: i, at: i.at }));
    if (kind === "compare") return found.regions.map(r => ({ text: `Only in ${r.side === "only_in_a" ? bodies[0] : bodies[1]}`, dim: `${r.volume_mm3 != null ? `${r.measured_by === "sampled" ? "about " : ""}${page.volume(r.volume_mm3)} · ` : ""}up to ${mm(r.max_deviation_mm)} off${r.not_measured ? ` · not measured: ${r.not_measured}` : ""}`, of: r, at: r.at }));
    return [];
  }
  const screw = text => text.replace(/^[a-z_0-9]+/, t => { const u = t.replace(/_/g, " "); return u[0].toUpperCase() + u.slice(1); });
  const plain = text => text.replace(/`([^`]*)`/g, "“$1”"), p = (text, className = "dim") => el("p", { className, textContent: plain(text) });
  const facts = pairs => { const d = el("dl", { className: "facts" }); for (const [k, v] of pairs) if (v != null) d.append(el("dt", { textContent: k }), el("dd", { textContent: v })); return d; };
  const at = q => q.map(x => +(x / size()).toFixed(3)).join(", ") + " " + units();
  /** What the answer says beside its rows. */
  function said() {
    if (!found) return [];
    const f = found, out = [], left = (list, what) => (list?.length ? [el("details", {}, el("summary", { textContent: what(list.length) }), el("ul", { className: "list" }, ...list.slice(0, ROWS).map(u => el("li", { textContent: `${u.body ?? [u.a, u.b].filter(Boolean).join(" and ")}: ${u.why}` }))))] : []);
    if (kind === "holes") {
      const off = f.holes.filter(h => h.off_normal).length, open_ = f.broken.length + f.closed.length;
      out.push(p(f.holes.length ? `${plural(f.holes.length, "hole")} of ${plural(f.groups.length, "kind")}.` : "No holes found.", ""), ...(off ? [p(`${plural(off, "hole")} ${off === 1 ? "leans" : "lean"} against the face ${off === 1 ? "it starts" : "they start"} on, shown in red.`, "warn")] : []),
        ...(open_ ? [p(`In no line of the table: ${[...f.broken.map(h => `${h.source_feature?.name || "a hole"} on ${h.body}, open at the side`), ...f.closed.map(h => `${h.source_feature?.name || "a hole"} in ${h.body}, closed at both ends`)].slice(0, 12).join("; ")}${open_ > 12 ? ` and ${open_ - 12} more` : ""}.`, "warn")] : []),
        ...left(f.unchecked, n => `${plural(n, "body", "bodies")} could not be looked at`), ...left(f.unsure, n => `${plural(n, "body", "bodies")} may have threads that can't be told`), ...(f.holes.length ? [page.button("The holes as CSV", () => page.save(holesCsv(f), `${page.state.name || "design"} holes.csv`))] : []));
    }
    if (kind === "surface_types") out.push(...f.kinds.map((k, i) => { const n = f.bodies.reduce((a, b) => a + b.filter(x => x === i).length, 0); return el("div", { style: "display:flex;align-items:center;gap:8px;margin:4px 0" }, el("span", { style: `flex:none;width:18px;height:10px;border-radius:2px;${k.color ? `background:rgb(${k.color})` : "border:1px solid currentColor"}` }), `${SURFACES[k.kind] || k.kind}: ${plural(n, "face")}${k.color ? "" : ", in the body's colour"}`); }), ...left(f.bodies.flatMap((b, i) => (b.length ? [] : [{ body: page.state.bodies[i]?.name, why: "its shape isn't known" }])), n => `${plural(n, "body", "bodies")} left out`));
    if (kind === "face_kernel_info") {
      const way = q => q.map(x => +x.toFixed(4)).join(", "), c = f.cylinder, k = f.cone, b = f.sphere, r = f.torus;
      out.push(facts([["Kind", SURFACES[f.kind] || f.kind], ["Radius", c || b ? mm((c || b).radius) : r ? `${mm(r.major)}, and ${mm(r.minor)} across` : null], ["Half its angle", k ? `${+k.half_angle_deg.toFixed(4)}°` : null], ["Middle", b || r ? at((b || r).center) : c ? at(c.origin) : null], ["Tip", k ? at(k.apex) : null], ["Axis", c || k || r ? way((c || k || r).axis) : null],
        ["Area", f.area != null ? page.area(f.area) : "not known"], ["Made by", f.made_by?.name], ["Its name", f.name && `${f.name}${f.exact ? "" : " (not sure)"}`],
        ["Outlines", `${f.loops}, of ${plural(f.edges, "edge")}`], ["Its edges", f.edge_curves.map(e => `${e.count} ${{ line: "straight", arc: "round", circle: "round", ellipse: "elliptic" }[e.curve] || e.curve}`).join(", ")], ["Corners", String(f.vertices)],
        ["Points", f.net ? `${f.net.points[0]} by ${f.net.points[1]}, degree ${f.net.degree.join(" and ")}` : null], ["Off by at most", f.tolerance != null ? `${+(f.tolerance / size()).toPrecision(3)} ${units()}` : null]]));
    }
    if (kind === "control_net_check") out.push(p(f.findings.length ? `${plural(f.findings.length, "thing")} to look at.` : f.skipped.length ? "Nothing found where it could be looked at." : "Nothing to find fault with.", ""), p(`${f.net.count.u} by ${f.net.count.v} points, degree ${f.net.degree.u} and ${f.net.degree.v}.`), ...left(f.skipped.map(x => ({ body: "Whether lines could go", why: x.reason })), () => "Not looked at"), ...(f.near_truncated ? [p("There are more points on top of each other than are listed.")] : []));
    if (kind === "sweep_clearance") {
      const hit = f.pairs.filter(x => x.overlap_intervals.length).length, unsure = f.unread.length || f.not_checked?.length || f.pairs.some(x => x.unchecked_steps);
      out.push(p(hit ? `${plural(hit, "pair")} ${hit === 1 ? "runs" : "run"} into each other on the way.` : unsure ? "Nothing in the way where it could be measured." : "Nothing in the way.", hit ? "bad" : unsure ? "warn" : "good"), p(f.sampling), ...(f.pairs_culled ? [p(`${plural(f.pairs_culled, "pair")} too far apart to matter.`)] : []), ...(f.surfaces_note ? [p(f.surfaces_note, "warn")] : []), ...(f.refinement_truncated ? [p("Not every near place was looked at more closely.", "warn")] : []),
        ...left(f.intended.map(x => ({ body: `${x.a} and ${x.b}`, why: x.reason })), n => `${plural(n, "pair")} meant to touch`), ...left(f.unread, n => `${plural(n, "body", "bodies")} could not be looked at`), ...left((f.not_checked || []).map(body => ({ body, why: "not looked at" })), n => `${plural(n, "body", "bodies")} not looked at`));
    }
    if (kind === "mass") {
      const most = Math.max(...(f.inertia || []).flat().map(Math.abs), 0), g = x => (Math.abs(x) < most * 1e-9 ? "0" : `${+x.toPrecision(5)}`);
      out.push(facts([["Volume", page.volume(f.volume)], ["Mass", weight(f.mass)], ["Centre", at(f.center)]]));
      if (f.principal_moments) out.push(el("h4", { textContent: "Moments of inertia, in g·mm²" }), facts([["About the main axes", f.principal_moments.map(g).join(", ")], ["Along x, y, z", [0, 1, 2].map(k => g(f.inertia[k][k])).join(", ")], ["xy, xz, yz", [f.inertia[0][1], f.inertia[0][2], f.inertia[1][2]].map(g).join(", ")]]), p("About the centre."));
      if (f.bodies.length > 1) out.push(el("h4", { textContent: plural(f.bodies.length, "body", "bodies") }), facts(f.bodies.slice(0, ROWS).map(b => [b.body, `${weight(b.mass)} · ${b.material}`])));
      else if (f.bodies[0]) out.push(p(`${f.bodies[0].material}, ${f.bodies[0].density} g/cm³.`));
      out.push(...left(f.skipped, n => `${plural(n, "body is", "bodies are")} left out`), ...left(f.no_inertia, n => `The moments of ${plural(n, "body", "bodies")} aren't known`));
    }
    if (kind === "hole_stacks") out.push(p(f.stacks.length ? `${plural(f.stacks.length, "line")} of holes through more than one body.` : "No holes in a line through more than one body.", ""), ...(f.lone.length ? [p(`${plural(f.lone.length, "hole")} in one body only.`)] : []), ...left(f.unchecked, n => `${plural(n, "body", "bodies")} could not be looked at`));
    if (kind === "hole_stacks" && f.broken?.length) out.push(p(`Open to the side, not counted: ${f.broken.slice(0, 12).map(h => `${h.name} on ${h.body}, ${mm(h.d_mm)}`).join("; ")}${f.broken.length > 12 ? ` and ${f.broken.length - 12} more` : ""}.`, "warn"));
    if (kind === "interference") out.push(p(f.overlaps.length ? `${plural(f.overlaps.length, "place", "places")} where bodies run into each other${f.overlaps.some(o => o.intended) ? `, ${f.overlaps.every(o => o.intended) ? "all" : f.overlaps.filter(o => o.intended).length} meant so` : ""}.` : f.unchecked.length ? "No overlap found where it could be looked at." : "No bodies run into each other.", ""), p(`${plural(f.bodies, "body", "bodies")} looked at.${f.below ? ` ${plural(f.below, "overlap")} too small to count.` : ""}${f.left_out ? ` ${plural(f.left_out, "pair")} left out.` : ""}`));
    if (kind === "clearance") out.push(p(f.overlaps.length || f.near.length ? `${plural(f.overlaps.length + f.near.length, "pair")} too close.` : f.unchecked.length ? "None is too close where it could be looked at." : "None is too close.", ""), p(`${plural(f.bodies, "body", "bodies")} looked at.${f.intended.length ? ` ${plural(f.intended.length, "pair")} ${f.intended.length === 1 ? "touches as it is" : "touch as they are"} meant to.` : ""}`));
    if (kind === "interference" || kind === "clearance") out.push(...left(f.unchecked, n => `${plural(n, "pair")} could not be looked at`));
    if (kind === "overhang") out.push(p(f.faces.length ? `${page.area(f.area)} on ${plural(f.faces.length, "face")} ${f.faces.length === 1 ? "leans" : "lean"} out further than that.` : f.unchecked.length ? "Nothing leans out further where it could be looked at." : "Nothing leans out further.", ""), ...(f.plate != null ? [p("What lies on the plate, at the lowest point, is left out.")] : []), ...left(f.unchecked, n => `${plural(n, "face or body", "faces or bodies")} could not be looked at`));
    if (kind === "thickness") {
      const all = measured(), some = all.filter(b => b.thinnest), thin = all.reduce((n, b) => n + (b.thin_faces || 0), 0), not = all.filter(b => b.why || b.not_measured);
      out.push(p(thin ? `${plural(thin, "face")} with walls thinner than ${mm(f.least)} behind.` : not.length || f.left_out.length || !some.length ? "No wall is thinner where it could be measured." : `No wall is thinner than ${mm(f.least)}.`, ""),
        ...bands().map(([, c, text]) => el("div", { style: "display:flex;align-items:center;gap:8px;margin:4px 0" }, el("span", { style: `flex:none;width:18px;height:10px;border-radius:2px;background:rgb(${c})` }), text)),
        ...(some.length ? [facts([["Thinnest", mm(Math.min(...some.map(b => b.thinnest.thickness)))], ["Thickest", mm(Math.max(...some.map(b => b.thickest.thickness)))]])] : []),
        ...left(not.map(b => ({ body: b.body, why: b.why || b.not_measured })), n => `${plural(n, "body", "bodies")} not or only partly measured`), ...left(f.left_out.map(body => ({ body, why: "there are too many for one look" })), n => `${plural(n, "body", "bodies")} left out`));
    }
    if (kind === "machinability") {
      const not = ["shadows", "thin_walls", "narrow_gaps"].filter(k => !f[k + "_checked"]).map(k => ({ shadows: "whether other parts of the body stand in the way", thin_walls: "thin walls", narrow_gaps: "narrow gaps" })[k]);
      out.push(p(f.issues.length ? `${plural(f.issues.length, "thing")} to look at.` : not.length || f.unjudged_faces.length ? "Nothing found where it could be looked at." : "Nothing speaks against milling it.", ""), ...(not.length ? [p(`Not looked at: ${not.join(", ")}.`, "warn")] : []),
        ...left(f.unjudged_faces.map(u => ({ body: u.body, why: `face ${u.face + 1}, ${u.surface}` })), n => `${plural(n, "face")} could not be judged`),
        ...(f.internal_radii.length ? [el("h4", { textContent: "Inner radii" }), facts(f.internal_radii.map(r => [mm(r.radius_mm), `${plural(r.count, "place")}, up to ${mm(r.max_depth_mm)} deep${r.tool_mm != null ? `: cutter Ø ${mm(r.tool_mm)}` : ""}`]))] : []),
        ...f.orphan_radii.map(o => p(`Radius ${mm(o.radius_mm)} alone needs the cutter of Ø ${mm(o.tool_mm)}. With ${mm(o.suggested_radius_mm)} the one of Ø ${mm(o.next_tool_mm)} would do.`)));
    }
    if (kind === "socket_reach") out.push(p(f.clear && !f.unchecked.length ? "There is room for it." : f.clear ? "Nothing in the way where it could be looked at." : "It doesn't get there.", f.clear ? (f.unchecked.length ? "warn" : "good") : "bad"), ...left(f.unchecked, n => `${plural(n, "body", "bodies")} could not be looked at`));
    if (kind === "threads") out.push(p(f.threads.length ? `${plural(f.threads.length, "thread")}.` : f.unsure.length ? "No thread found where it can be told." : "No threads."), ...left(f.unsure, n => `${plural(n, "body", "bodies")} may have others`));
    if ((kind === "interference" || kind === "clearance") && f.threads) {
      const t = f.threads, pair = x => ({ a: x.a ?? x.screw, b: x.b ?? x.hole, why: x.why ?? x.thread });
      out.push(...(t.engaged?.length ? [p(`${plural(t.engaged.length, "pair")} screwed into each other${z.threads ? ", not counted" : ""}.`)] : []), ...(t.wrong_hand || []).slice(0, 8).map(x => p(`${x.screw} can't be screwed into ${x.hole}: one of the ${x.thread} threads is left-handed.`, "bad")), ...left((t.assumed || []).map(pair), n => `${plural(n, "thread")} taken from the size of the hole`), ...left((t.unsure || []).map(pair), n => `${plural(n, "pair")} whose threads can't be told`));
    }
    if (kind === "free_occurrences") {
      const n = f.occurrences.length, led = f.driven || [];
      out.push(p(n ? `${plural(n, "part")} can still move.` : f.unchecked.length ? "No loose part found where it can be told." : page.state.bodies.some(b => b.path?.length) ? "Every part is held." : "This design has no parts placed in it.", ""), ...(led.length ? [p(`${plural(led.length, "part")} ${led.length === 1 ? "goes" : "go"} with a pattern or a mirror.`)] : []), ...left(f.unchecked, n => `${plural(n, "part")} could not be looked at`));
    }
    if (kind === "fastener_rationalize") out.push(p(!f.total_fasteners ? "This design has no screws, nuts or washers from the library." : f.consolidation_candidates.length ? `${plural(f.consolidation_candidates.length, "rare size")} could go.` : "No rare size that a more common one could replace.", ""),
      ...(f.skus.length ? [el("h4", { textContent: `${plural(f.total_fasteners, "fastener")} of ${plural(f.unique_skus, "kind")}` }), facts(f.skus.slice(0, ROWS).map(k => [`${screw(k.family)} ${k.size}, ${mm(k.length)}`, `${k.count}`]))] : []));
    if (kind === "parameter_sweep") {
      const bad = f.results.filter(r => !r.ok).length, unsure = f.results.filter(r => r.ok && r.unsure?.length).length;
      out.push(p(bad ? `The design doesn't hold at ${bad} of ${f.results.length} values.` : unsure ? `Nothing goes wrong, but at ${unsure} of ${f.results.length} values this port can't tell everything.` : `The design holds at all ${f.results.length} values.`, bad ? "bad" : unsure ? "warn" : "good"),
        el("ul", { className: "list" }, ...f.results.map(r => el("li", {}, el("b", { textContent: `${+(+r.value).toPrecision(8)}: ` }), r.error || (r.faults.length ? r.faults.slice(0, 5).map(x => `${x.name}: ${x.why || (x.degrees != null ? `turned by ${+x.degrees.toFixed(1)}°` : x.kind)}`).join("; ") + (r.faults.length > 5 ? "…" : "") : "holds"), ...(r.sizes ? [el("span", { className: "dim", textContent: ` · ${page.volume(r.sizes.volume)}` })] : []), ...(r.unsure?.length ? [p(`Can't be told: ${r.unsure.slice(0, 3).map(u => `${u.name} (${u.why})`).join(", ")}${r.unsure.length > 3 ? "…" : ""}`, "warn")] : [])))));
    }
    if (kind === "continuity") out.push(...Object.entries(VERDICTS).filter(([k]) => f[k]).map(([k, [text, c]]) => el("div", { style: "display:flex;align-items:center;gap:8px;margin:4px 0" }, el("span", { style: `flex:none;width:18px;height:4px;border-radius:2px;background:rgb(${c})` }), `${text}: ${plural(f[k], "edge")}`)), ...(f.unmeasured ? [p(`${plural(f.unmeasured, "edge")} could not be measured.`)] : []), ...(f.skipped ? [p(`${plural(f.skipped, "edge")} without two faces left out.`)] : []));
    if (kind === "minimum_radius") { const notes = f.items.filter(i => i.note); out.push(p(f.min_radius != null ? `The smallest radius is ${mm(f.min_radius)}.` : "Nothing here bends.", ""), ...left(notes.map(i => ({ body: `${i.edge != null ? "An edge" : "A face"} of ${i.body}`, why: i.note })), n => `${plural(n, "face or edge", "faces or edges")} without a radius`)); }
    if (kind === "isocurve") out.push(p(f.faces.map(x => `${x.u_curves} pieces of curve one way and ${x.v_curves} the other`).join("; ") + "."));
    if (kind === "control_net") {
      if (f.nets.length === 1) { const n = f.nets[0]; out.push(facts([["Points", `${n.count.u} by ${n.count.v}`], ["Degree", `${n.degree.u} and ${n.degree.v}`], ["Weights", n.weights ? "yes" : "none"], ["The face", n.trimmed ? "is a part of this surface" : "is the whole surface"]])); }
      out.push(page.button("The points as CSV", () => page.save(csv(f.nets), `${page.state.name || "design"} control points.csv`)));
    }
    if (kind === "curvature_comb") { const r = Math.min(...f.combs.map(c => c.min_radius ?? Infinity)); out.push(p(Number.isFinite(r) ? `The smallest radius is ${mm(r)}.` : "Nothing here bends.", ""), ...(Number.isFinite(r) ? [p(`The teeth are drawn ${+f.scale.toPrecision(4)} times as long as the curvature.`)] : [])); }
    if (kind === "compare") out.push(p(f.verdict, ""), facts([[`Off from ${bodies[0]}`, `at most ${mm(f.deviation.a_to_b.max_mm)}`], [`Off from ${bodies[1]}`, `at most ${mm(f.deviation.b_to_a.max_mm)}`]]), ...(f.unlisted_regions ? [p(`${plural(f.unlisted_regions, "place")} more aren't listed.`)] : []), ...f.warnings.map(w => p(w, "warn")));
    if (f.note) out.push(p(f.note));
    if (f.not_final?.length) out.push(p(`Not as they should be, as this port left out a step: ${f.not_final.slice(0, 6).map(n => `${n.body} (${n.why})`).join(", ")}${f.not_final.length > 6 ? "…" : ""}`, "warn"));
    out.push(...unbuilt(f));
    return out;
  }
  /** The steps of the design that aren't built: what they would make is missing from the numbers. */
  const unbuilt = f => (f?.not_built?.length ? [p(`Without what these steps would make, as they aren't built: ${f.not_built.slice(0, 6).map(n => `${n.step} (${n.why})`).join(", ")}${f.not_built.length > 6 ? "…" : ""}`, "warn")] : []);
  function list() {
    const all = rows();
    if (!all.length) return [];
    return [el("ul", { className: "list" }, ...all.slice(0, ROWS).map((r, i) => { const b = el("button", { className: "link", textContent: r.text, title: "Show it", onclick: () => { row = row === i ? -1 : i; show(); if (row >= 0 && r.at) aim(r.at); page.redraw(); } }); b.setAttribute("aria-pressed", row === i); return el("li", {}, b, el("div", { className: "dim", textContent: r.dim })); })), ...(all.length > ROWS ? [p(`And ${all.length - ROWS} more.`)] : [])];
  }
  // ---- pairs that touch or overlap by design, kept in the design with the reason
  let meant = null, because = ""; // [{ a, b, a_side, b_side, gone, reason }]
  const PAIRS = kind => kind === "interference" || kind === "clearance";
  const learnMeant = () => page.call("meant", JSON.stringify({ act: "list" })).then(got => { meant = got.pairs || []; if (on) page.redraw(); }, () => {});
  const setMeant = (what, ask) => page.change(what, "meant", JSON.stringify(ask)).then(got => { meant = got.pairs; because = ""; }, e => { why = e.message; page.redraw(); });
  function meantSo() {
    if (!PAIRS(kind)) return [];
    const now = rows()[row]?.of, out = [];
    if (now?.a && !now.intended) out.push(el("h4", { textContent: `${now.a} and ${now.b}` }), el("div", { className: "field" }, el("label", { htmlFor: "inspect-because", textContent: "They are meant to, because" }), el("input", { type: "text", id: "inspect-because", value: because, maxLength: 500, oninput: e => { because = e.target.value; } })), el("div", { className: "acts" }, page.button("They are meant to", () => { if (!because.trim()) { why = "Say why they are meant to."; return page.redraw(); } setMeant("Marking the pair", { act: "add", a: now.a, b: now.b, reason: because.trim() }); })));
    if (meant?.length) out.push(el("h4", { textContent: "Meant so" }), ...meant.slice(0, ROWS).map(m => el("div", { className: "row" + (m.gone ? " off" : ""), title: m.reason }, el("span", { className: "name", textContent: `${m.a} and ${m.b}` }), Object.assign(page.button("Not any more", () => setMeant("Unmarking the pair", { act: "remove", a: m.a_side, b: m.b_side })), { title: `${m.reason}. Look at ${m.a} and ${m.b} again` }))), ...(meant.some(m => m.gone) ? [p("What is grey is no longer in the design.")] : []));
    return out;
  }
  /** Turn to a place without coming closer. */
  function aim(point) { if (!page.view) return; const c = page.view.cam.copy(); c.target = [...point]; page.view.moveTo(c); }
  const field = (id, label, key, dim) => el("div", { className: "field" }, el("label", { htmlFor: "inspect-" + id, textContent: label }), el("input", { type: "text", id: "inspect-" + id, value: z[key], spellcheck: false, onchange: e => { z[key] = e.target.value; ask(); } }), ...(dim ? [p(dim)] : []));
  const select = (id, label, key, all) => { const x = el("select", { id: "inspect-" + id, onchange: () => { z[key] = x.value; ask(); } }, ...all.map(([v, t]) => el("option", { value: v, textContent: t }))); x.value = z[key]; return el("div", { className: "field" }, el("label", { htmlFor: x.id, textContent: label }), x); };
  /** The parameter to change; its values start around the one it has. */
  function choice() {
    const all = parameters(), start = p => { z.parameter = p.name; const v = p.value; z.from = String(+(v * 0.8).toPrecision(6)); z.to = String(+(v * 1.2).toPrecision(6)); };
    if (!all.some(p => p.name === z.parameter)) start(all[0]);
    const x = el("select", { id: "inspect-parameter", onchange: () => { start(all.find(p => p.name === x.value)); found = null; why = ""; page.redraw(); } }, ...all.map(p => el("option", { value: p.name, textContent: p.name })));
    x.value = z.parameter;
    return el("div", { className: "field" }, el("label", { htmlFor: x.id, textContent: "Parameter" }), x);
  }
  const CLICK = { body: ["Click bodies to look at only those.", "body", "bodies"], edge: ["Click edges to look at only those.", "edge", "edges"], "face edge": ["Click faces and edges to look at only those.", "face or edge", "faces and edges"], face: ["Click a face.", "face", "faces"], part: ["Click the part that moves.", "part", "parts"], none: ["The design that is open stays as it is.", "", ""] };
  const tick = (label, key) => el("label", { className: "tick", htmlFor: "inspect-" + key }, el("input", { type: "checkbox", id: "inspect-" + key, checked: z[key], onchange: e => { z[key] = e.target.checked; found ? ask() : page.redraw(); } }), label);
  const me = {
    name: "inspect",
    menu: { title: "Inspect", icon: "measure", items: () => Object.entries(KINDS).map(([k, [title, tip]]) => ["measure", title, tip, () => open(k)]) },
    changed: opened => {
      // The numbers of faces and edges may be others now.
      picks = [];
      bodies = opened ? [] : bodies.filter(n => index(n) >= 0);
      if (on) { page.mark({}); if (PAIRS(kind)) learnMeant(); again(); }
    },
    closed: () => { on = false; second?.end(); second = null; waits++; found = null; bodies = []; picks = []; },
    bodies: () => how().pick === "body",
    click: hit => {
      if (hit.body == null) return;
      const { pick, most = 100 } = how();
      if (pick === "body") {
        const k = bodies.indexOf(hit.name);
        if (k >= 0) bodies.splice(k, 1); else bodies = [...bodies, hit.name].slice(-most);
      } else if (pick === "part") { picks = [{ body: hit.body }]; if (!moved()) { picks = []; why = "This body stands in no component: only components can be moved here."; found = null; return page.redraw(); }
      } else {
        const one = hit.edge != null && pick.includes("edge") ? { body: hit.body, edge: hit.edge } : hit.face != null && pick.includes("face") ? { body: hit.body, face: hit.face } : null;
        if (!one) return;
        const k = picks.findIndex(o => o.body === one.body && o.edge === one.edge && o.face === one.face);
        if (k >= 0) picks.splice(k, 1); else picks = [...picks, one].slice(-most);
      }
      again();
    },
    render: () => {
      const { pick } = how(), n = pick === "body" ? bodies.length : picks.length, hint = kind === "compare" ? "Click two bodies." : kind === "curvature_comb" ? "Click edges or faces." : kind === "socket_reach" ? "Click the round edge that the tool is to reach." : kind === "free_occurrences" ? "Click a part in the list to see it." : kind === "fastener_rationalize" ? "Screws, nuts and washers from the library." : kind === "surface_types" ? "" : kind === "holes" ? "Click a body to look at only that one." : CLICK[pick][0];
      return [
        el("h3", { textContent: KINDS[kind][0] }), p(n && kind !== "compare" ? `${n} ${CLICK[pick][n === 1 ? 1 : 2]} chosen.` : pick === "body" && n ? bodies.join(" and ") + (n < 2 ? ": click another." : "") : hint),
        ...(n ? [el("div", { className: "acts" }, page.button(["compare", "isocurve", "control_net", "control_net_check", "face_kernel_info", "sweep_clearance", "curvature_comb"].includes(kind) ? "Choose others" : "Look at all", () => { bodies = []; picks = []; again(); }))] : []),
        ...(kind === "free_occurrences" && !found && page.state.bodies.length > MANY ? [p(`This design has ${page.state.bodies.length} bodies: it can take minutes. You can stop it.`, "warn")] : []),
        ...(kind === "hole_stacks" ? [p("Holes cut open at the side are listed apart. A round cut that isn't a hole step isn't named.", "warn"), tick("Slots too", "slots"), field("near", `Parts lie together up to a gap of, in ${units()}`, "near", `Left empty: ${mm(0.05)}.`), field("aside", `Holes lie in line up to, in ${units()}`, "aside", `Left empty: ${mm(0.1)}.`), field("across_from", `Only holes from this diameter, in ${units()}`, "across_from"), field("across_to", `Only holes up to this diameter, in ${units()}`, "across_to")] : []),
        ...(kind === "clearance" ? [field("gap", `Closer than, in ${units()}`, "gap", "0 finds only what runs into each other; a small number also finds what touches.")] : []),
        ...(kind === "overhang" ? [select("up", "Built towards", "up", Object.keys(UP).map(k => [k, k[0].toUpperCase() + k.slice(1)])), field("angle", "Steepest allowed, in degrees from upright", "angle")] : []),
        ...(kind === "thickness" ? [field("thin", `Too thin below, in ${units()}`, "thin"), select("method", "Measured", "method", [["ray", "Straight in, to where the material ends"], ["ball", "By the largest ball that fits"]])] : []),
        ...(kind === "interference" || kind === "clearance" ? [tick("Leave out what is screwed together", "threads"), ...(page.state.features.some(f => f.type === "bounding_solid") ? [tick("Take the envelope of a component for its parts", "boxed")] : [])] : []),
        ...(kind === "socket_reach" ? [field("socket", `Diameter of the tool, in ${units()}`, "socket"), field("reach", `Its length, in ${units()}`, "reach"), tick("From the other side", "flip")] : []),
        ...(kind === "machinability" ? [select("machine", "The cutter comes", "machine", MACHINES), field("radius", `Smallest inner radius, in ${units()}`, "radius"), field("ratio", "Deepest, in diameters of the cutter", "ratio"), field("wall", `Thinnest wall, in ${units()}`, "wall"), field("cutters", `The cutters there are, their diameters in ${units()}`, "cutters", "Left empty: the usual values, and any cutter.")] : []),
        ...(kind === "control_net_check" ? [field("net", `The face may move by, in ${units()}`, "net")] : []),
        ...(kind === "sweep_clearance" ? [select("joint", "It moves", "joint", [["", "Straight on"], ...joints.map(j => [String(j.id), `As the joint ${j.name} lets it`])]), ...(z.joint ? [] : [select("along", "Which way", "along", WAYS)]), ...(() => { const u = joints.find(j => String(j.id) === z.joint)?.turns ? "degrees" : z.joint ? "mm" : units(); return [field("start", `From, in ${u}`, "start"), field("end", `To, in ${u}`, "end"), field("step", `In steps of, in ${u}`, "step", "It is only measured at these places.")]; })(), field("room", `Closer than this counts as touching, in ${units()}`, "room")] : []),
        ...(kind === "parameter_sweep" ? (parameters().length ? [choice(), field("from", "From", "from"), field("to", "To", "to"), field("steps", "In how many steps", "steps")] : [p("This design has no parameters.")]) : []),
        ...(kind === "compare" ? [field("tolerance", `Overlook differences up to, in ${units()}`, "tolerance")] : []),
        ...(kind === "isocurve" ? [field("count", "Curves each way", "count")] : []),
        ...(kind === "curvature_comb" ? [field("across", "Curves each way on a face", "across"), field("density", "Teeth to a curve", "density"), field("scale", "Length of the teeth", "scale", "Left empty: as fits the design.")] : []),
        ...(busy ? [el("p", { role: "status", textContent: "Looking…" }), ...(slow ? [p(slow, "warn")] : []), ...(LONG.has(kind) ? [page.button("Stop", halt)] : [])] : []), ...said(), ...list(), ...meantSo(),
        el("p", { className: "bad", id: "inspect-why", role: "alert", textContent: plain(why) }),
        el("div", { className: "end" }, page.button("Close", () => page.close()), ...(!found && !busy && !how().auto ? [page.button("Look", ask, true)] : [])),
      ];
    },
  };
  let joints = []; // those a part can move by
  const learn = async () => { try { const { joints: all = [] } = await page.call("joint_list"); joints = all.filter(j => j.values.length && !j.suppressed).map(j => ({ id: j.id, name: j.name, turns: j.values[0].turn })); } catch { joints = []; } if (!joints.some(j => String(j.id) === z.joint)) z.joint = ""; if (on) page.redraw(); };
  function open(k) { kind = k; because = ""; if (k === "sweep_clearance") learn(); if (PAIRS(k)) learnMeant(); found = null; bodies = []; picks = []; on = true; page.open(me); on = true; again(); }
  return me;
};
