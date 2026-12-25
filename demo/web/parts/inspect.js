// What bodies weigh, where they touch, and how their faces and edges run on.
// The engine's side is demo/engine/inspecting.mbt, inspecting_faces.mbt, holes.mbt and comparing.mbt.
const RED = [224, 49, 49], GREEN = [47, 158, 68], AMBER = [240, 170, 40], PURPLE = [190, 90, 220], BLUE = [0, 127, 255];
const MANY = 30, ROWS = 200;
// `pick`: what a click takes; `most` at a time; `auto` asks without a button, whatever the size.
const KINDS = {
  mass: ["Mass properties", "Weight, centre and moments of inertia", { pick: "body", auto: true }],
  interference: ["Interference", "Where bodies run into each other", { pick: "body" }],
  clearance: ["Clearance", "Which bodies are closer than they should be", { pick: "body" }],
  hole_stacks: ["Hole stacks", "Holes in a line through several bodies, and how far a bolt grips", { pick: "body" }],
  compare: ["Compare bodies", "What is in one body and not in another", { pick: "body", most: 2, auto: true }],
  minimum_radius: ["Minimum radius", "How sharply faces and edges bend at most, for a ball cutter", { pick: "face edge" }],
  continuity: ["Continuity", "How faces run on over their common edges", { pick: "edge" }],
  isocurve: ["Isocurves", "The lines of a face's own directions", { pick: "face", auto: true }],
  curvature_comb: ["Curvature combs", "Teeth as long as an edge or a face bends", { pick: "face edge", auto: true }],
};
const VERDICTS = { gap: ["Gap", PURPLE], sharp: ["Sharp", RED], curvature_jump: ["Smooth, but the bend jumps", AMBER], smooth: ["Smooth", GREEN] };

export default page => {
  const { el } = page;
  const z = { gap: "0", tolerance: "0.01", count: "8", across: "4", density: "40", scale: "" };
  let kind = "mass", bodies = [], picks = [], found = null, why = "", busy = false, waits = 0, on = false, row = -1;
  const size = () => page.state.unitSize || 1, units = () => page.state.units || "mm", mm = x => page.length(x);
  const how = () => KINDS[kind][2], index = name => page.state.bodies.findIndex(b => b.name === name);
  const number = (key, label, least, most) => { const x = Number(z[key].replace(/ *(mm|cm|m|in|ft)$/, "")); if (!z[key].trim() || !(x >= least && x <= most)) throw new Error(`${label} is a number from ${least} to ${most}.`); return x; };
  const plural = (n, one, many = one + "s") => `${n} ${n === 1 ? one : many}`;
  const weight = g => (Math.abs(g) >= 1000 ? `${+(g / 1000).toPrecision(6)} kg` : `${+g.toPrecision(6)} g`);

  function question() {
    const q = { command: kind };
    if (kind === "compare") return bodies.length === 2 ? { ...q, a: index(bodies[0]), b: index(bodies[1]), tolerance: number("tolerance", "The tolerance", 1e-6, 1e6) * size() } : null;
    if (how().pick === "body") {
      if (bodies.length) q.bodies = bodies; else if (page.state.bodies.length > 1) q.bodies = page.state.bodies.filter((b, i) => page.view ? page.view.looks[i]?.shown : b.shown).map(b => b.name);
      if (kind === "clearance") q.clearance = number("gap", "The clearance", 0, 1e6) * size();
      if (q.bodies && !q.bodies.length) throw new Error("No body is shown.");
      return q;
    }
    const of = k => picks.filter(p => p[k] != null).map(p => ({ body: p.body, [k]: p[k] }));
    if (kind === "isocurve") return picks.length ? { ...q, faces: of("face"), count: number("count", "The number of curves", 1, 100) } : null;
    if (kind === "curvature_comb") return picks.length ? { ...q, faces: of("face"), edges: of("edge"), count: number("across", "The number of curves", 1, 100), density: number("density", "The number of teeth", 2, 1000), ...(z.scale.trim() ? { scale: number("scale", "The scale", 1e-9, 1e9) } : {}) } : null;
    if (kind === "minimum_radius") return { ...q, faces: of("face"), edges: of("edge") };
    return { ...q, edges: of("edge") };
  }
  async function ask() {
    const mine = ++waits, of = page.state;
    found = null; why = ""; row = -1; busy = false;
    try {
      const q = question();
      if (q) {
        busy = true;
        page.redraw();
        const answer = await page.call("inspect", JSON.stringify(q));
        if (mine !== waits || of !== page.state || !on) return;
        if (answer.error) why = answer.error + (answer.not_built?.length ? ` These steps aren't built: ${answer.not_built.slice(0, 6).map(n => `${n.step} (${n.why})`).join(", ")}.` : ""); else found = answer;
      }
    } catch (e) { if (mine !== waits) return; why = e.message; }
    busy = false;
    show();
    page.redraw();
  }
  /** Ask at once where that is quick; a large design waits for the button. */
  function again() {
    waits++;
    found = null; why = ""; row = -1; busy = false;
    if (how().auto || page.state.bodies.length <= MANY || bodies.length || picks.length) return ask();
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
    if (kind === "hole_stacks") for (const s of now ? [now] : found.stacks.slice(0, ROWS)) if (s.start) line([s.start, s.end], BLUE, { width: 4, over: true });
    if (kind === "continuity") for (const s of now ? [now] : found.seams) line(s.points, VERDICTS[s.verdict][1], { body: index(s.body), width: 4 });
    if (kind === "isocurve") for (const f of found.faces) for (const points of f.curves) line(points, BLUE, { body: index(f.body), width: 1.6 });
    if (kind === "curvature_comb") for (const c of found.combs) { const body = index(c.body); for (const t of c.teeth) line(t, PURPLE, { body, width: 1.2 }); line(c.teeth.map(t => t[1]), PURPLE, { body, width: 2 }); }
    if (kind === "minimum_radius") { if (now) { now.edge != null ? out.edges.push([index(now.body), now.edge]) : faces(index(now.body), [now.face], AMBER); } const at = now?.at || (!now && found.at); if (at) out.spots.push({ at, text: mm(now?.min_radius ?? found.min_radius) }); }
    if (kind === "compare") for (const r of now ? [now] : found.regions) { const color = r.side === "only_in_a" ? RED : GREEN; if (r.show_a.length) faces(index(bodies[0]), r.show_a, color); if (r.show_b.length) faces(index(bodies[1]), r.show_b, color); if (now) out.spots.push({ at: r.at, text: mm(r.max_deviation_mm) }); }
    return out;
  }
  const show = () => page.mark(drawing());

  /** The lines of the answer that can be clicked: { text, dim, of, at }. */
  function rows() {
    if (!found) return [];
    const hole = (h, more) => ({ text: `Ø ${mm(h.d_mm)}${h.slot ? `, a slot ${mm(h.slot.length_mm)} long` : ""}`, ...more });
    if (kind === "interference") return found.overlaps.map(o => ({ text: `${o.a} and ${o.b}`, dim: `${page.volume(o.volume)}${o.intended ? ` · meant so: ${o.intended}` : ""}`, of: o, at: o.center }));
    if (kind === "clearance") return [...found.overlaps.map(o => ({ text: `${o.a} and ${o.b}`, dim: `run into each other: ${page.volume(o.volume)}`, of: o, at: o.center })), ...found.near.map(n => ({ text: `${n.a} and ${n.b}`, dim: `${n.exact ? "" : "about "}${mm(n.distance)} apart`, of: n, at: n.from }))];
    if (kind === "hole_stacks") return found.stacks.map(s => ({ ...hole(s.layers.reduce((a, b) => (b.d_mm < a.d_mm ? b : a))), dim: `${s.layers.map(l => l.body).join(", ")} · grips ${mm(s.grip_mm)}`, of: s, at: s.start }));
    if (kind === "continuity") return [...found.seams].filter(s => s.verdict !== "smooth").sort((a, b) => Object.keys(VERDICTS).indexOf(a.verdict) - Object.keys(VERDICTS).indexOf(b.verdict) || (b.normal_angle_deg?.value ?? 0) - (a.normal_angle_deg?.value ?? 0)).map(s => ({ text: VERDICTS[s.verdict][0], dim: `${s.body}, ${mm(s.length_mm)} long · ${s.verdict === "gap" ? mm(s.gap_mm.value) + " apart" : s.verdict === "sharp" ? `${+s.normal_angle_deg.value.toFixed(2)}°` : ""}`.replace(/ · $/, ""), of: s, at: s.points[s.points.length >> 1] }));
    if (kind === "minimum_radius") return found.items.filter(i => i.min_radius != null).sort((a, b) => a.min_radius - b.min_radius).map(i => ({ text: mm(i.min_radius), dim: `${i.edge != null ? "An edge" : "A face"} of ${i.body}`, of: i, at: i.at }));
    if (kind === "compare") return found.regions.map(r => ({ text: `Only in ${r.side === "only_in_a" ? bodies[0] : bodies[1]}`, dim: `${r.volume_mm3 != null ? `${r.measured_by === "sampled" ? "about " : ""}${page.volume(r.volume_mm3)} · ` : ""}up to ${mm(r.max_deviation_mm)} off${r.not_measured ? ` · not measured: ${r.not_measured}` : ""}`, of: r, at: r.at }));
    return [];
  }
  const plain = text => text.replace(/`([^`]*)`/g, "“$1”"), p = (text, className = "dim") => el("p", { className, textContent: plain(text) });
  const facts = pairs => { const d = el("dl", { className: "facts" }); for (const [k, v] of pairs) if (v != null) d.append(el("dt", { textContent: k }), el("dd", { textContent: v })); return d; };
  const at = q => q.map(x => +(x / size()).toFixed(3)).join(", ") + " " + units();
  /** What the answer says beside its rows. */
  function said() {
    if (!found) return [];
    const f = found, out = [], left = (list, what) => (list?.length ? [el("details", {}, el("summary", { textContent: what(list.length) }), el("ul", { className: "list" }, ...list.slice(0, ROWS).map(u => el("li", { textContent: `${u.body ?? [u.a, u.b].filter(Boolean).join(" and ")}: ${u.why}` }))))] : []);
    if (kind === "mass") {
      const most = Math.max(...(f.inertia || []).flat().map(Math.abs), 0), g = x => (Math.abs(x) < most * 1e-9 ? "0" : `${+x.toPrecision(5)}`);
      out.push(facts([["Volume", page.volume(f.volume)], ["Mass", weight(f.mass)], ["Centre", at(f.center)]]));
      if (f.principal_moments) out.push(el("h4", { textContent: "Moments of inertia, in g·mm²" }), facts([["About the main axes", f.principal_moments.map(g).join(", ")], ["Along x, y, z", [0, 1, 2].map(k => g(f.inertia[k][k])).join(", ")], ["xy, xz, yz", [f.inertia[0][1], f.inertia[0][2], f.inertia[1][2]].map(g).join(", ")]]), p("About the centre."));
      if (f.bodies.length > 1) out.push(el("h4", { textContent: plural(f.bodies.length, "body", "bodies") }), facts(f.bodies.slice(0, ROWS).map(b => [b.body, `${weight(b.mass)} · ${b.material}`])));
      else if (f.bodies[0]) out.push(p(`${f.bodies[0].material}, ${f.bodies[0].density} g/cm³.`));
      out.push(...left(f.skipped, n => `${plural(n, "body is", "bodies are")} left out`), ...left(f.no_inertia, n => `The moments of ${plural(n, "body", "bodies")} aren't known`));
    }
    if (kind === "interference") out.push(p(f.overlaps.length ? `${plural(f.overlaps.length, "place", "places")} where bodies run into each other.` : f.unchecked.length ? "No overlap found where it could be looked at." : "No bodies run into each other.", ""), p(`${plural(f.bodies, "body", "bodies")} looked at.${f.below ? ` ${plural(f.below, "overlap")} too small to count.` : ""}${f.left_out ? ` ${plural(f.left_out, "pair")} left out.` : ""}`));
    if (kind === "clearance") out.push(p(f.overlaps.length || f.near.length ? `${plural(f.overlaps.length + f.near.length, "pair")} too close.` : f.unchecked.length ? "None is too close where it could be looked at." : "None is too close.", ""), p(`${plural(f.bodies, "body", "bodies")} looked at.${f.intended.length ? ` ${plural(f.intended.length, "pair")} touch as they are meant to.` : ""}`));
    if (kind === "interference" || kind === "clearance") out.push(...left(f.unchecked, n => `${plural(n, "pair")} could not be looked at`));
    if (kind === "hole_stacks") out.push(p(f.stacks.length ? `${plural(f.stacks.length, "line")} of holes through more than one body.` : "No holes in a line through more than one body.", ""), ...(f.lone.length ? [p(`${plural(f.lone.length, "hole")} in one body only.`)] : []), ...left(f.unchecked, n => `${plural(n, "body", "bodies")} could not be looked at`));
    if (kind === "continuity") out.push(...Object.entries(VERDICTS).filter(([k]) => f[k]).map(([k, [text, c]]) => el("div", { style: "display:flex;align-items:center;gap:8px;margin:4px 0" }, el("span", { style: `flex:none;width:18px;height:4px;border-radius:2px;background:rgb(${c})` }), `${text}: ${plural(f[k], "edge")}`)), ...(f.unmeasured ? [p(`${plural(f.unmeasured, "edge")} could not be measured.`)] : []), ...(f.skipped ? [p(`${plural(f.skipped, "edge")} without two faces left out.`)] : []));
    if (kind === "minimum_radius") { const notes = f.items.filter(i => i.note); out.push(p(f.min_radius != null ? `The smallest radius is ${mm(f.min_radius)}.` : "Nothing here bends.", ""), ...left(notes.map(i => ({ body: `${i.edge != null ? "An edge" : "A face"} of ${i.body}`, why: i.note })), n => `${plural(n, "face or edge", "faces or edges")} without a radius`)); }
    if (kind === "isocurve") out.push(p(f.faces.map(x => `${x.u_curves} pieces of curve one way and ${x.v_curves} the other`).join("; ") + "."));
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
  /** Turn to a place without coming closer. */
  function aim(point) { if (!page.view) return; const c = page.view.cam.copy(); c.target = [...point]; page.view.moveTo(c); }
  const field = (id, label, key, dim) => el("div", { className: "field" }, el("label", { htmlFor: "inspect-" + id, textContent: label }), el("input", { type: "text", id: "inspect-" + id, value: z[key], spellcheck: false, onchange: e => { z[key] = e.target.value; ask(); } }), ...(dim ? [p(dim)] : []));
  const CLICK = { body: ["Click bodies to look at only those.", "body", "bodies"], edge: ["Click edges to look at only those.", "edge", "edges"], "face edge": ["Click faces and edges to look at only those.", "face or edge", "faces and edges"], face: ["Click a face.", "face", "faces"] };
  const me = {
    name: "inspect",
    menu: { title: "Inspect", icon: "measure", items: () => Object.entries(KINDS).map(([k, [title, tip]]) => ["measure", title, tip, () => open(k)]) },
    changed: opened => {
      // The numbers of faces and edges may be others now.
      picks = [];
      bodies = opened ? [] : bodies.filter(n => index(n) >= 0);
      if (on) { page.mark({}); again(); }
    },
    closed: () => { on = false; waits++; found = null; bodies = []; picks = []; },
    bodies: () => how().pick === "body",
    click: hit => {
      if (hit.body == null) return;
      const { pick, most = 100 } = how();
      if (pick === "body") {
        const k = bodies.indexOf(hit.name);
        if (k >= 0) bodies.splice(k, 1); else bodies = [...bodies, hit.name].slice(-most);
      } else {
        const one = hit.edge != null && pick.includes("edge") ? { body: hit.body, edge: hit.edge } : hit.face != null && pick.includes("face") ? { body: hit.body, face: hit.face } : null;
        if (!one) return;
        const k = picks.findIndex(o => o.body === one.body && o.edge === one.edge && o.face === one.face);
        if (k >= 0) picks.splice(k, 1); else picks = [...picks, one].slice(-most);
      }
      again();
    },
    render: () => {
      const { pick } = how(), n = pick === "body" ? bodies.length : picks.length, hint = kind === "compare" ? "Click two bodies." : kind === "curvature_comb" ? "Click edges or faces." : CLICK[pick][0];
      return [
        el("h3", { textContent: KINDS[kind][0] }), p(n && kind !== "compare" ? `${n} ${CLICK[pick][n === 1 ? 1 : 2]} chosen.` : pick === "body" && n ? bodies.join(" and ") + (n < 2 ? ": click another." : "") : hint),
        ...(n ? [el("div", { className: "acts" }, page.button(kind === "compare" || kind === "isocurve" || kind === "curvature_comb" ? "Choose others" : "Look at all", () => { bodies = []; picks = []; again(); }))] : []),
        ...(kind === "clearance" ? [field("gap", `Closer than, in ${units()}`, "gap", "0 finds only what runs into each other; a small number also finds what touches.")] : []),
        ...(kind === "compare" ? [field("tolerance", `Overlook differences up to, in ${units()}`, "tolerance")] : []),
        ...(kind === "isocurve" ? [field("count", "Curves each way", "count")] : []),
        ...(kind === "curvature_comb" ? [field("across", "Curves each way on a face", "across"), field("density", "Teeth to a curve", "density"), field("scale", "Length of the teeth", "scale", "Left empty: as fits the design.")] : []),
        ...(busy ? [el("p", { role: "status", textContent: "Looking…" })] : []), ...said(), ...list(),
        el("p", { className: "bad", id: "inspect-why", role: "alert", textContent: plain(why) }),
        el("div", { className: "end" }, page.button("Close", () => page.close()), ...(!found && !busy && !how().auto ? [page.button("Look", ask, true)] : [])),
      ];
    },
  };
  function open(k) { kind = k; found = null; bodies = []; picks = []; on = true; page.open(me); on = true; again(); }
  return me;
};
