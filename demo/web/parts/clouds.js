// Scanned points in the design: SolidCraft's point clouds, and how far they are from a body.
// The engine's side is demo/engine/clouds.mbt; the view draws them (setClouds).
const FILES = ".ply,.pcd,.e57,.xyz,.pts,.asc", UNITS = [["mm", "mm"], ["cm", "cm"], ["m", "m"], ["in", "in"], ["ft", "ft"]], UP = [["Z", "Z, as here"], ["Y", "Y: it is turned to stand up"]];
const WITHIN = [70, 170, 95], OUT = [[235, 200, 60], [214, 48, 40]], IN = [[80, 190, 215], [40, 75, 210]];

/** The cloud as the view takes it, from what the engine puts in the memory. */
function read(bytes) {
  const b = bytes.buffer, at = bytes.byteOffset, counts = new Int32Array(b, at, 3), o = new Float32Array(b, at + 12, 6), sizes = [counts[0] * 3, counts[1] * 6, counts[2] * 9];
  let p = at + 36, c = p + 4 * (sizes[0] + sizes[1] + sizes[2]);
  const parts = sizes.map(n => { const r = { positions: new Float32Array(b, p, n), colors: new Uint8Array(b, c, n) }; p += 4 * n; c += n; return r; });
  return { origin: [0, 2, 4].map(k => o[k] + o[k + 1]), dots: parts[0], lines: parts[1], triangles: parts[2] };
}
const none = () => ({ positions: new Float32Array(0), colors: new Uint8Array(0) });
/** The points measured, each in the colour of its distance. */
function measured(d) {
  const all = d.points.filter(p => p[3] != null), origin = all[0]?.slice(0, 3) || [0, 0, 0], positions = new Float32Array(all.length * 3), colors = new Uint8Array(all.length * 3), most = Math.max(d.max_abs || 0, d.tolerance * 1.0001);
  all.forEach((p, i) => {
    const away = Math.abs(p[3]), t = Math.min(1, (away - d.tolerance) / (most - d.tolerance)), [a, b] = p[3] < 0 ? IN : OUT, ink = away <= d.tolerance ? WITHIN : a.map((x, k) => x + (b[k] - x) * t);
    for (let k = 0; k < 3; k++) { positions[3 * i + k] = p[k] - origin[k]; colors[3 * i + k] = ink[k]; }
  });
  return { origin, dots: { positions, colors }, lines: none(), triangles: none() };
}

export default page => {
  const { el } = page;
  let list = [], drawn = new Map(), chosen = null, open = false, asking = 0, before = null, why = "", told = [];
  // For the next file, and what a cloud is compared with.
  const next = { unit: "", up: "Z", center: false }, cmp = { on: false, body: "", faces: null, tolerance: "", found: null, drawn: null, busy: false };
  const size = () => page.state?.unitSize || 1, units = () => page.state?.units || "mm", one = () => list.find(c => c.id === chosen);
  const number = (text, least = -Infinity) => { const x = Number(String(text).trim().replace(",", ".").replace(new RegExp(` *${units()}$`), "")); if (String(text).trim() === "" || !Number.isFinite(x) || x < least) throw new Error(`"${text}" is not a number that fits here.`); return x; };
  const shown = x => +(x / size()).toFixed(4), many = n => n.toLocaleString("en-US");
  const look = c => JSON.stringify([c.stamp, c.matrix, c.by, c.color, c.range, c.filters]);

  function show() {
    const compared = c => cmp.found && cmp.drawn && c.id === chosen;
    page.view?.setClouds(list.filter(c => (c.visible || compared(c)) && c.bounds && (compared(c) || drawn.get(c.id)?.of)).map(c => ({ drawn: compared(c) ? cmp.drawn : drawn.get(c.id).of, size: compared(c) ? Math.max(4, c.size) : c.size, through: compared(c), min: c.bounds[0], max: c.bounds[1] })));
  }
  function forget() { cmp.found = cmp.drawn = null; }
  async function refresh() {
    const mine = ++asking;
    let now = [];
    try { now = page.state ? await page.call("clouds") : []; if (now.error) { why = now.error; now = []; } } catch (e) { why = e.message; }
    if (mine !== asking) return;
    list = now;
    const added = before && list.find(c => !before.has(c.id));
    if (added) { chosen = added.id; before = null; }
    if (chosen && !one()) { chosen = null; cmp.on = false; }
    for (const c of list) {
      const own = drawn.get(c.id), key = look(c);
      if (own?.key === key || (!c.visible && !own)) continue;
      const made = { key };
      try { const bytes = await page.taken("cloud_drawn", c.id); if (bytes.length < 36) throw new Error("Its filters cut it into too many parts to draw."); made.of = read(bytes); } catch (e) { made.why = e.message; }
      if (mine !== asking) return;
      drawn.set(c.id, made);
    }
    for (const id of drawn.keys()) if (!list.some(c => c.id === id)) drawn.delete(id);
    show();
    if (added) page.view?.fit();
    if (open) page.redraw();
  }
  async function act(what, change, file) {
    why = ""; told = [];
    try { await (file ? page.changeWith(what, "cloud_do", [file], JSON.stringify(change)) : page.change(what, "cloud_do", 0, JSON.stringify(change))); if (file) told = await page.call("clouds_told"); return true; } catch (e) { why = e.message; page.redraw(); return false; }
  }
  const edit = (what, change) => act(what, { do: "edit", cloud: chosen, ...change });

  function choose(change, what) {
    const x = el("input", { type: "file", id: "clouds-file", accept: FILES, hidden: true, onchange: async () => {
      const f = x.files[0];
      x.remove();
      if (!f) return;
      if (change.do === "insert") before = new Set(list.map(c => c.id));
      try { if (!await act(what, { ...change, file: f.name }, new Uint8Array(await f.arrayBuffer()))) before = null; } catch (e) { before = null; why = e.message; }
      page.redraw();
    } });
    document.querySelector("#clouds-file")?.remove();
    document.body.append(x);
    x.click();
  }
  async function compare() {
    why = ""; forget(); cmp.busy = true; page.redraw();
    try {
      const body = cmp.body || page.state.bodies[0]?.key;
      if (!body) throw new Error("There is no body to compare it with.");
      const d = await page.call("cloud_deviation", JSON.stringify({ cloud: chosen, body, ...(cmp.faces?.body === body && cmp.faces.list.length ? { faces: cmp.faces.list } : {}), ...(cmp.tolerance === "" ? {} : { tolerance: number(cmp.tolerance, 0) * size() }) }));
      if (d.error) throw new Error(d.error);
      cmp.found = d; cmp.drawn = measured(d);
    } catch (e) { why = e.message; }
    cmp.busy = false; show(); page.redraw();
  }

  const b = (text, act, title = "", off = false) => Object.assign(page.button(text, act), { title, disabled: off });
  const row = (...inner) => el("div", { className: "acts" }, ...inner), dim = textContent => el("p", { className: "dim", textContent });
  const tick = (id, label, checked, given) => el("label", { className: "tick", htmlFor: id }, el("input", { type: "checkbox", id, checked, onchange: e => given(e.target.checked) }), label);
  const guard = f => (...a) => { try { why = ""; return f(...a); } catch (e) { why = e.message; page.redraw(); } };
  const box = (id, label, value, given) => el("div", { className: "field" }, el("label", { htmlFor: id, textContent: label }), el("input", { type: "text", id, value, spellcheck: false, onchange: e => guard(given)(e.target.value.trim()) }));
  const oneOf = (id, label, value, from, given) => el("div", { className: "field" }, el("label", { htmlFor: id, textContent: label }), el("select", { id, onchange: e => guard(given)(e.target.value) }, ...from.map(([v, textContent]) => el("option", { value: v, textContent, selected: v === value }))));
  const two = (...inner) => el("div", { className: "two" }, ...inner);
  const facts = rows => el("dl", { className: "facts" }, ...rows.flatMap(([k, v]) => [el("dt", { textContent: k }), el("dd", { textContent: v })]));

  /** What of a property is kept: from one number to another, or the ticked labels. */
  function filter(c, f, i) {
    const p = c.properties.find(p => p.name === f.property), put = g => edit("Changing what is shown", { filters: c.filters.map((x, k) => (k === i ? g : x)).filter(Boolean) }), id = `clouds-filter${i}-`;
    // A coordinate is a length; other properties are numbers of the file.
    const scale = /^[xyz]$/.test(f.property) ? size() : 1, has = f.range || p?.span || [0, 1];
    const part = (k, label) => box(id + k, label, +(has[k] / scale).toPrecision(8), v => put({ property: f.property, range: has.map((x, n) => (n === k ? number(v) * scale : x)) }));
    return el("div", { className: "list" }, el("b", { textContent: `Only where ${f.property} is` }),
      ...(p?.labels && !f.range ? p.labels.map(([v, name]) => tick(`${id}v${v}`, name, f.values?.includes(v) ?? true, on => put({ property: f.property, values: p.labels.map(l => l[0]).filter(x => (x === v ? on : f.values.includes(x))) }))) : [two(part(0, "from"), part(1, "to"))]),
      row(b("Leave this out", () => put(null))));
  }
  function details(c) {
    const id = "clouds-of-", by = c.properties.find(p => p.name === c.by) || (c.by === "height" ? { span: c.shown_range } : null), sh = c.shown_range, hex = "#" + (c.color || [150, 160, 175]).map(x => x.toString(16).padStart(2, "0")).join("");
    const ramp = by && !by.labels, moved = ["", "", ""], len = /^([xyz]|height)$/.test(c.by) ? size() : 1;
    return [
      el("h4", { textContent: c.name }),
      ...(drawn.get(c.id)?.why ? [el("p", { className: "bad", textContent: drawn.get(c.id).why })] : []),
      facts([["File", c.file], ["Points", many(c.points) + (c.in_file > c.points ? ` of ${many(c.in_file)}` : "")], ...(c.lines ? [["Lines", many(c.lines)]] : []), ...(c.triangles ? [["Triangles", many(c.triangles)]] : []), ...(c.bounds ? [["Size", c.bounds[0].map((x, k) => shown(c.bounds[1][k] - x)).join(" × ") + " " + units()]] : [])]),
      box(id + "name", "Name", c.name, v => v && edit("Naming the point cloud", { name: v })),
      two(oneOf(id + "unit", "The file is in", c.units, UNITS, v => edit("Changing the unit", { unit: v })), oneOf(id + "up", "Its upward axis", c.up, UP, v => edit("Standing it up", { up: v }))),
      box(id + "size", "Size of a dot, 0.5 to 16", c.size, v => edit("Changing the dots", { size: number(v) })),
      oneOf(id + "by", "Colours", c.by, [["file", c.own ? "Its own, from the file" : "Plain: the file has none"], ["single", "One colour"], ["height", "By height"], ...c.properties.filter(p => p.name !== c.by || p.name !== "z").map(p => [p.name, `By ${p.name}`])], v => edit("Colouring the points", { by: v, range: null })),
      ...(c.by === "single" ? [el("div", { className: "field" }, el("label", { htmlFor: id + "color", textContent: "The colour" }), el("input", { type: "color", id: id + "color", value: hex, onchange: e => edit("Colouring the points", { color: [1, 3, 5].map(i => parseInt(e.target.value.slice(i, i + 2), 16)) }) }))] : []),
      ...(ramp && sh ? [two(...["Blue at", "Red at"].map((label, k) => box(id + "range" + k, label, +(sh[k] / len).toPrecision(8), v => edit("Colouring the points", { range: sh.map((x, n) => (n === k ? number(v) * len : x)) })))), ...(c.range ? [row(b("Fit the colours to the points", () => edit("Colouring the points", { range: null })))] : [])] : []),
      ...(by?.labels ? [el("div", { className: "list" }, ...by.labels.map(([, name, ink]) => el("span", {}, Object.assign(el("span", { className: "sw" }), { style: `background:rgb(${ink});display:inline-block;width:12px;height:12px;border-radius:3px;vertical-align:-1px` }), ` ${name}  `)))] : []),
      ...c.filters.map((f, i) => filter(c, f, i)),
      ...(c.filters.length < 8 ? [oneOf(id + "filter", "Show only some of it", "", [["", "Choose by what…"], ...c.properties.filter(p => p.span || p.labels).map(p => [p.name, p.name])], v => { if (!v) return; const p = c.properties.find(p => p.name === v); edit("Changing what is shown", { filters: [...c.filters, p.labels ? { property: v, values: p.labels.map(l => l[0]) } : { property: v, range: p.span }] }); })] : []),
      el("details", {}, el("summary", { textContent: "Move it" }), el("div", { className: "three" }, ...["X", "Y", "Z"].map((a, k) => { const x = el("input", { type: "text", id: id + "move" + k, value: "0", oninput: () => { moved[k] = x.value; } }); x.setAttribute("aria-label", "By " + a); return x; })),
        row(b("Move it by this", guard(() => { const by = moved.map(v => (v.trim() === "" ? 0 : number(v) * size())), m = [...c.matrix]; by.forEach((d, k) => { m[4 * k + 3] += d; }); return edit("Moving the point cloud", { matrix: m }); }), `Along X, Y and Z, in ${units()}`))),
      row(b("Compare with a body", () => { cmp.on = true; forget(); page.redraw(); }, "How far the points are from its faces", !page.state.bodies.length), b("Read the file again", () => choose({ do: "reload", cloud: c.id }, "Reading the points again"), "Another scan of the same: name, place, colours and filters stay"), b("Delete", () => act("Deleting the point cloud", { do: "delete", cloud: c.id }), "Undo brings it back")),
    ];
  }
  function comparing(c) {
    const bodies = page.state.bodies.map(x => [x.key, x.name]), d = cmp.found, len = x => page.length(x), faces = cmp.faces?.body === (cmp.body || bodies[0]?.[0]) ? cmp.faces.list.length : 0;
    return [
      el("h4", { textContent: `${c.name}, compared with a body` }),
      oneOf("clouds-body", "The body", cmp.body || bodies[0]?.[0], bodies, v => { cmp.body = v; cmp.faces = null; forget(); show(); page.redraw(); }),
      dim(faces ? `Only with ${faces} of its faces. Click one again to leave it out.` : "With the whole body. Click faces to compare only with these."),
      box("clouds-tolerance", `Good when nearer than, in ${units()}`, cmp.tolerance === "" ? shown(0.1) : cmp.tolerance, v => { number(v, 0); cmp.tolerance = v; }),
      ...(cmp.busy ? [el("p", { role: "status", textContent: "Measuring…" })] : []),
      ...(d ? [
        facts([["Points measured", many(d.measured) + (d.step > 1 ? `, one in every ${d.step}` : "")], ["Within the tolerance", `${many(d.within)} (${d.measured ? (100 * d.within / d.measured).toFixed(1) : 0} %)`], ...(d.max_abs != null ? [["Farthest", len(d.max_abs)], ["On average", len(d.mean_abs)], ["Root mean square", len(d.rms)]] : []), ...(d.signed && d.mean_signed != null ? [["Average, inside as minus", len(d.mean_signed)], ["Outside / inside / on it", [d.outside, d.inside, d.on_boundary].map(n => many(n ?? 0)).join(" / ")]] : []), ...(d.failed ? [["Not measured", many(d.failed)]] : [])]),
        dim(d.signed ? "Green: within the tolerance. Yellow to red: outside the body. Light to dark blue: inside it. Small dots are behind a face." : "Green: within the tolerance. Yellow to red: farther away."),
        ...(c.filters.length || !c.visible ? [dim("All points were measured, those too that are not shown now.")] : []),
        ...d.said.map(dim),
        ...(d.worst.length ? [el("details", {}, el("summary", { textContent: "The farthest points" }), el("ul", { className: "list" }, ...d.worst.map(w => el("li", {}, el("button", { className: "link", textContent: `${len(Math.abs(w.distance))} at ${w.point.map(shown).join(", ")}`, title: "Show where", onclick: () => page.mark({ lines: [{ points: [w.point, w.closest], color: [224, 49, 49], width: 4, over: true, through: true }], spots: [{ at: w.point, text: len(Math.abs(w.distance)) }] }) })))))] : []),
      ] : []),
      row(b("Measure", compare, "", cmp.busy), b("Back", () => { cmp.on = false; forget(); page.mark({}); show(); page.redraw(); })),
    ];
  }
  const me = {
    name: "clouds",
    icons: { cloud: '<g fill="currentColor" stroke="none">' + [[5, 14], [8, 10], [9, 16], [12, 7], [12, 12], [13, 18], [16, 10], [16, 15], [19, 13], [6, 18], [18, 18], [9, 6], [16, 6]].map(([x, y]) => `<circle cx="${x}" cy="${y}" r="1.3"/>`).join("") + "</g>" },
    menu: { title: "View", icon: "eye", items: () => [["cloud", "Point clouds", "Scanned points: to look at, to build over, and to compare a body with", () => page.open(me)]] },
    changed: opened => {
      if (opened) { page.view?.setClouds([]); drawn = new Map(); list = []; chosen = null; cmp.on = false; cmp.body = ""; cmp.faces = null; why = ""; told = []; }
      if (cmp.body && !page.state?.bodies.some(x => x.key === cmp.body)) { cmp.body = ""; cmp.faces = null; }
      forget(); refresh();
    },
    closed: () => { open = false; cmp.on = false; forget(); show(); },
    click: hit => {
      if (!cmp.on || hit.body == null || hit.face == null) return;
      const body = page.state.bodies[hit.body].key;
      if (cmp.faces?.body !== body) cmp.faces = { body, list: [] };
      cmp.body = body;
      cmp.faces.list = cmp.faces.list.includes(hit.face) ? cmp.faces.list.filter(f => f !== hit.face) : [...cmp.faces.list, hit.face];
      forget(); show();
      page.mark({ tints: cmp.faces.list.length ? [{ body: hit.body, faces: new Set(cmp.faces.list), color: [0, 127, 255] }] : [] });
      page.redraw();
    },
    back: () => { if (!cmp.on) return false; cmp.on = false; forget(); page.mark({}); show(); page.redraw(); return true; },
    render: () => {
      open = true;
      const c = one();
      return [
        el("h3", { textContent: "Point clouds" }),
        ...(list.length && !cmp.on ? [el("ul", { className: "list" }, ...list.map(p => el("li", { className: p.id === chosen ? "on" : "" },
          el("button", { className: "link", textContent: p.name, title: "Its look, place and unit", ariaPressed: String(p.id === chosen), onclick: () => { chosen = p.id === chosen ? null : p.id; why = ""; told = []; page.redraw(); } }),
          row(b(p.visible ? "Hide" : "Show", () => act(p.visible ? "Hiding the point cloud" : "Showing the point cloud", { do: "edit", cloud: p.id, visible: !p.visible }))))))] : []),
        ...(c ? (cmp.on ? comparing(c) : details(c)) : []),
        ...(cmp.on ? [] : [el("details", { id: "clouds-new", open: !c }, el("summary", { textContent: list.length ? "Another point cloud" : "A new point cloud" }),
          two(oneOf("clouds-unit", "The file is in", next.unit, [["", "The usual: E57 m, else mm"], ...UNITS], v => { next.unit = v; }), oneOf("clouds-up", "Its upward axis", next.up, UP, v => { next.up = v; })),
          tick("clouds-center", "Put the middle of its base at the origin", next.center, v => { next.center = v; }),
          row(b("Choose the file…", () => choose({ do: "insert", ...(next.unit ? { unit: next.unit } : {}), up: next.up, center: next.center }, "Reading the points"), "A file of scanned points of this computer")),
          dim("PLY, PCD, E57, XYZ, PTS or ASC. Over 5 million points are thinned out evenly. The points are saved inside the design and stay in this browser."))]),
        ...told.map(t => el("p", { role: "status", textContent: t })), el("p", { className: "bad", id: "clouds-why", role: "alert", textContent: why }),
        el("div", { className: "end" }, b("Close", () => page.close())),
      ];
    },
  };
  return me;
};
