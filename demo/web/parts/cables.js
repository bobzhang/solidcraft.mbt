// Cable routes: a line through anchors on the parts, how long the cable has to be as the parts move, the shape
// that a cable of set length takes, and what it runs into. The engine's side is demo/engine/cableroutes.mbt.
import { V } from "../view.js";

const CABLE = [240, 140, 40], SHAPE = [255, 200, 70], BAD = [224, 49, 49];

export default page => {
  const { el } = page;
  let list = [], chosen = null, open = false, edit = null, asking = 0, before = null, why = "", at = -1, clicks = 0;
  let test = null, moves = []; // the check of the chosen route, and what can move
  const size = () => page.state?.unitSize || 1, units = () => page.state?.units || "mm", one = () => list.find(r => r.id === chosen);
  const shown = x => String(+(x / size()).toFixed(4)), len = x => page.length(x), text = (n, p) => `${n} ${p}${n === 1 ? "" : "s"}`;
  /** A length typed in the design's unit, in mm; null for none. */
  const mm = (v, what, least = 0) => { const s = String(v).trim().replace(",", ".").replace(new RegExp(` *${units()}$`), ""), x = Number(s); if (s === "") return null; if (!Number.isFinite(x) || x < least || (least === 0 && x === 0)) throw new Error(`${what}: "${v}" is not a length that fits here.`); return x * size(); };

  async function refresh() {
    const mine = ++asking;
    let now = [];
    try { now = page.state ? await page.call("cable_routes") : []; if (now.error) { why = now.error; now = []; } } catch (e) { why = e.message; }
    if (mine !== asking) return;
    list = now;
    const added = before && list.find(r => !before.has(r.id));
    if (added) { chosen = added.id; before = null; }
    if (chosen && !one()) { chosen = null; test = null; }
    if (test) test.found = null;
    draw(); if (open) page.redraw();
  }
  const place = a => V.add(a.base, V.mul(a.out || [0, 0, 1], a.away));
  function draw() {
    const shape = test?.found?.cable?.line;
    page.view?.setWires(list.filter(r => r.line && r.id !== edit?.id && !(shape && r.id === chosen)).map(r => ({ points: r.line, color: r.id === chosen && open ? SHAPE : CABLE, width: 2.5, over: true })));
    if (!open) return;
    const lines = [], spots = [];
    if (edit) {
      const pts = edit.anchors.map(place);
      if (pts.length > 1) lines.push({ points: pts, color: SHAPE, width: 2.5, over: true, through: true });
      edit.anchors.forEach((a, i) => { spots.push({ at: pts[i], text: String(i + 1), full: i === at }); if (a.away) lines.push({ points: [a.base, pts[i]], color: [150, 150, 150], width: 1, over: true }); });
    } else if (one()) {
      if (shape) for (const points of shape) lines.push({ points, color: SHAPE, width: 3, over: true, through: true });
      one().anchors.forEach((a, i) => { if (a.at) spots.push({ at: a.at, text: String(i + 1) }); });
      const f = test?.found, mark = (p, words) => p && spots.push({ at: p, text: words, full: true });
      if (f?.clearance?.nearest) mark(f.clearance.nearest.place, len(f.clearance.nearest.mm));
      if (f?.cable?.self_contact) mark(f.cable.self_contact.place, "meets itself");
    }
    page.mark({ lines, spots });
  }
  async function act(what, change) {
    why = "";
    try { await page.change(what, "route_do", JSON.stringify(change)); return true; } catch (e) { why = e.message; page.redraw(); return false; }
  }

  // ---- drawing one
  const fresh = () => ({ id: null, name: "", kind: "round", od: shown(5), wide: shown(10), thick: shown(1), long: "none", cut: "", anchors: [] });
  function change(r) {
    const flat = r.flat || [];
    edit = { ...fresh(), id: r.id, name: r.name, kind: r.flat ? "flat" : "round", od: r.od == null ? "" : shown(r.od), ...(r.flat ? { wide: shown(flat[0]), thick: shown(flat[1]) } : {}), long: r.lengths ? "cut" : "none", cut: r.lengths ? shown(r.lengths.reduce((a, b) => a + b, 0)) : "",
      anchors: r.anchors.map((a, i) => ({ path: a.path, part: a.part, base: a.at || [0, 0, 0], out: a.direction ? (i === r.anchors.length - 1 ? V.mul(a.direction, -1) : a.direction) : a.normal || null, away: 0, radius: a.radius == null ? "" : shown(a.radius), round: a.round, slides: a.slides, held: !!a.direction, normal: a.normal, broken: a.broken })) };
    edit.was = JSON.stringify([edit.anchors, edit.long, edit.cut]); at = -1; test = null; why = "";
    draw(); page.redraw();
  }
  async function click(hit) {
    if (hit.body == null) return;
    const body = page.state.bodies[hit.body];
    if (test && !edit) {
      const path = body.path || [], key = JSON.stringify(path);
      if (!path.length) { why = "Only a part can be checked against: this body is in the design itself, in no component."; return page.redraw(); }
      test.against.has(key) ? test.against.delete(key) : test.against.set(key, partName(body));
      test.found = null; why = ""; draw(); return page.redraw();
    }
    if (!edit) return;
    const mine = edit, n = ++clicks, found = await page.call("joint_side", JSON.stringify({ body: body.key, face: hit.face, point: hit.point, ...(hit.edge != null ? { edge: hit.edge } : {}) }));
    if (edit !== mine || n !== clicks) return;
    why = found.error || "";
    if (why) return page.redraw();
    // On a flat face it is where the click was, on a round one or an edge what a joint would take.
    const o = V.sub(hit.point, found.at), base = found.what === "a flat face" ? V.add(found.at, V.sub(o, V.mul(found.out, V.dot(o, found.out)))) : found.at;
    const a = { path: found.path, part: found.part, base, out: found.out, away: 0, radius: "", round: false, slides: false, held: false, normal: edit.kind === "flat" ? found.out : null };
    if (at >= 0) { Object.assign(edit.anchors[at], a, { radius: edit.anchors[at].radius, round: edit.anchors[at].round, slides: edit.anchors[at].slides, held: edit.anchors[at].held, broken: undefined }); at = -1; } else edit.anchors.push(a);
    draw(); page.redraw();
  }
  const partName = b => { const c = page.state.components?.find(c => c.id === b.component); return c ? c.name : b.name; };
  const anchors = () => edit.anchors.map((a, i) => { const inner = i > 0 && i < edit.anchors.length - 1; return { path: a.path, at: place(a), radius: mm(a.radius, `Bend at ${i + 1}`), round: inner && a.round, slides: inner && a.slides, direction: a.held && a.out ? (i === edit.anchors.length - 1 ? V.mul(a.out, -1) : a.out) : null, normal: edit.kind === "flat" ? a.normal : null }; });
  async function save() {
    try {
      if (edit.anchors.length < 2) throw new Error("Click at least two places for the cable to go through.");
      const cut = edit.long === "cut" ? mm(edit.cut, "Length") : null;
      if (edit.long === "cut" && cut == null) throw new Error("Type how long the cable is, or choose that it is as long as it has to be.");
      const all = { name: edit.name.trim(), od: edit.kind === "round" ? mm(edit.od, "Diameter") : null, flat: edit.kind === "flat" ? [mm(edit.wide, "Width"), mm(edit.thick, "Thickness")] : null, cut };
      if (!all.name) delete all.name;
      // What stays as it was isn't sent, so that what else SolidCraft keeps of it stays too.
      const [a, l, c] = JSON.parse(edit.was || "[null]"), same = edit.id && JSON.stringify(a) === JSON.stringify(edit.anchors), keep = edit.id && l === edit.long && c === edit.cut;
      if (!edit.id) before = new Set(list.map(r => r.id));
      const mine = edit;
      if (await act(edit.id ? "Changing the cable route" : "Making the cable route", { do: edit.id ? "edit" : "create", ...(edit.id ? { route: edit.id, keep_lengths: !!keep } : {}), ...all, ...(same ? {} : { anchors: anchors() }) })) { if (edit === mine) edit = null; chosen = mine.id || chosen; at = -1; await refresh(); } else before = null;
    } catch (e) { why = e.message; }
    draw(); page.redraw();
  }

  // ---- checking one
  async function begin() {
    test = { against: new Map(), body: false, motion: "", from: "0", to: "", radius: "", found: null, busy: false }; why = "";
    draw(); page.redraw();
    try { const [studies, { joints = [] }] = await Promise.all([page.call("studies"), page.call("joint_list")]); moves = [...(Array.isArray(studies) ? studies : []).map(s => ["s" + s.id, `Along the study ${s.name}`]), ...joints.filter(j => !j.suppressed && j.values?.length).map(j => ["j" + j.id, `Along ${j.name}`])]; } catch { moves = []; }
    if (open) page.redraw();
  }
  async function check() {
    const mine = test, r = one();
    why = ""; mine.busy = true; mine.found = null; draw(); page.redraw();
    try {
      const m = mine.motion, id = +m.slice(1);
      if (m[0] === "j" && (!mine.from.trim() || !mine.to.trim())) throw new Error("From where to where should the joint move?");
      const got = await page.call("route_check", JSON.stringify({ route: r.id, radius: mm(mine.radius, "Bend"), body: !!r.lengths && mine.body, against: [...mine.against.keys()].map(k => JSON.parse(k)), ...(m ? { motion: m[0] === "s" ? { study: id } : { joint: id, from: mine.from, to: mine.to, samples: 31 } } : {}) }));
      if (got.error) throw new Error(got.error);
      if (test === mine) mine.found = got;
    } catch (e) { why = e.message; }
    mine.busy = false; draw(); page.redraw();
  }

  const b = (t, act, title = "", off = false) => Object.assign(page.button(t, act), { title, disabled: off });
  const row = (...inner) => el("div", { className: "acts" }, ...inner), dim = textContent => el("p", { className: "dim", textContent }), bad = textContent => el("p", { className: "bad", textContent });
  const tick = (id, label, checked, given) => el("label", { className: "tick", htmlFor: id }, el("input", { type: "checkbox", id, checked, onchange: e => { given(e.target.checked); draw(); page.redraw(); } }), label);
  const box = (id, label, value, given) => el("div", { className: "field" }, el("label", { htmlFor: id, textContent: label }), el("input", { type: "text", id, value, spellcheck: false, oninput: e => given(e.target.value), onchange: () => draw() }));
  const oneOf = (id, label, value, from, given) => el("div", { className: "field" }, el("label", { htmlFor: id, textContent: label }), el("select", { id, onchange: e => { given(e.target.value); draw(); page.redraw(); } }, ...from.map(([v, textContent]) => el("option", { value: v, textContent, selected: v === value }))));
  const two = (...inner) => el("div", { className: "two" }, ...inner);
  const facts = rows => el("dl", { className: "facts" }, ...rows.flatMap(([k, v]) => [el("dt", { textContent: k }), el("dd", { textContent: v })]));

  function form() {
    const last = edit.anchors.length - 1;
    return [
      el("h3", { textContent: edit.id ? "Change the cable route" : "New cable route" }),
      dim(at >= 0 ? `Click the new place of anchor ${at + 1}.` : edit.anchors.length ? "Click the next place, or change those there are." : "Click the places on the parts that the cable goes through, one after the other. A round face or hole is taken at its middle."),
      box("cables-name", "Name", edit.name, v => { edit.name = v; }),
      oneOf("cables-kind", "The cable is", edit.kind, [["round", "Round"], ["flat", "Flat, a ribbon"]], v => { edit.kind = v; if (v === "flat") { edit.long = "none"; for (const a of edit.anchors) a.normal ??= a.out; } }),
      ...(edit.kind === "round" ? [box("cables-od", `Diameter, in ${units()} (or empty)`, edit.od, v => { edit.od = v; })] : [two(box("cables-wide", `Width, in ${units()}`, edit.wide, v => { edit.wide = v; }), box("cables-thick", `Thickness, in ${units()}`, edit.thick, v => { edit.thick = v; }))]),
      ...(edit.kind === "round" ? [oneOf("cables-long", "Its length", edit.long, [["none", "As long as it has to be"], ["cut", "It is cut to a length, and hangs by its stiffness"]], v => { edit.long = v; for (const x of edit.anchors) v === "cut" ? (x.round = false) : (x.slides = x.held = false); }), ...(edit.long === "cut" ? [box("cables-cut", `Length in all, in ${units()}`, edit.cut, v => { edit.cut = v; })] : [])] : []),
      el("ol", { className: "list", id: "cables-anchors" }, ...edit.anchors.map((a, i) => el("li", {}, el("b", { textContent: `${i + 1}. On ${a.part}` }), ...(a.broken ? [bad(a.broken)] : []),
        two(box(`cables-away${i}`, `Out from there, in ${units()}`, shown(a.away), v => { const x = Number(String(v).replace(",", ".")); if (Number.isFinite(x)) a.away = x * size(); }), box(`cables-radius${i}`, "Bend radius there", a.radius, v => { a.radius = v; })),
        ...(i && i < last && edit.long === "none" ? [tick(`cables-round${i}`, "Round this corner", a.round, on => { a.round = on; })] : []),
        ...(i && i < last && edit.long === "cut" ? [tick(`cables-slides${i}`, "The cable slides through here", a.slides, on => { a.slides = on; })] : []),
        ...(edit.long === "cut" && a.out && (!i || i === last) ? [tick(`cables-held${i}`, "It leaves straight out of the face", a.held, on => { a.held = on; })] : []),
        row(b("Another place", () => { at = at === i ? -1 : i; draw(); page.redraw(); }), b("Earlier", () => { [edit.anchors[i - 1], edit.anchors[i]] = [a, edit.anchors[i - 1]]; at = -1; draw(); page.redraw(); }, "", !i), b("Leave out", () => { edit.anchors.splice(i, 1); at = -1; draw(); page.redraw(); }))))),
      row(Object.assign(b(edit.id ? "Change it" : "Make it", save), { className: "primary" }), b("Never mind", () => { edit = null; at = -1; why = ""; draw(); page.redraw(); })),
    ];
  }
  function result(f, r) {
    const where = k => (f.poses > 1 ? `, at position ${k + 1} of ${f.poses}` : ""), c = f.cable, out = [];
    out.push(facts([[f.poses > 1 ? "Shortest, straight between the anchors" : "Straight between the anchors", len(f.shortest) + where(f.shortest_at)], ...(f.poses > 1 ? [["Longest", len(f.longest) + where(f.longest_at)]] : []), ...(f.rounded ? [["With its rounded corners", f.poses > 1 ? `${len(f.rounded[0])} to ${len(f.rounded[1])}` : len(f.rounded[0])]] : []), ...(f.spare ? [["To spare", f.poses > 1 ? `${len(f.spare[0])} to ${len(f.spare[1])}` : len(f.spare[0])]] : []),
      ...f.turns.map(t => [`Turns at ${t.anchor + 1} by up to`, `${+t.degrees.toFixed(1)}°`]), ...(c?.tightest ? [["Tightest bend", len(c.tightest.mm) + where(c.tightest.at)]] : [])]));
    if (f.unrounded) out.push(bad(f.unrounded.why + (f.poses > 1 ? ` This is at position ${f.unrounded.at + 1} of ${f.poses}.` : "")));
    if (f.folding.length) out.push(bad(`The cable folds at ${f.folding.map(i => i + 1).join(", ")}: it is bent there more tightly than half its diameter.`));
    if (c?.failed.length) out.push(bad(`${f.poses > 1 ? `At ${c.failed.length} of ${f.poses} positions the cable has no shape. ` : ""}${c.failed[0][1]}`));
    if (c?.below_radius) out.push(bad(`It is bent more tightly than allowed${f.poses > 1 ? ` at ${c.below_radius} of ${f.poses} positions` : ""}.`));
    if (c?.self_contact) out.push(bad(`The cable meets itself${where(c.self_contact.at)}.`));
    if (c?.followed_accepted === false) out.push(dim("It doesn't start from the installation that was accepted."));
    for (const b of f.flat?.bends || []) if (b.edgewise || b.folds) out.push(bad(b.folds ? `The flat cable folds at ${b.anchor + 1}.` : `At ${b.anchor + 1} the flat cable is bent in its own plane, by ${+b.degrees.toFixed(1)}° out of a flat bend: it can't do that by flexing.`));
    for (const t of f.flat?.twists || []) out.push(dim(`From ${t.from + 1} to ${t.to + 1} it is twisted by ${+t.degrees.toFixed(1)}° over ${len(t.length)}.`));
    for (const [k, w] of (f.flat?.unlaid || []).slice(0, 1)) out.push(bad(`${w}${f.poses > 1 ? ` This is at position ${k + 1} of ${f.poses}.` : ""}`));
    const n = f.clearance?.nearest;
    if (f.clearance) out.push(n ? (n.mm > 0 ? dim(`Nearest: ${len(n.mm)} from ${n.body}${where(n.at)}, measured along the straight lines.`) : bad(`The straight line of the cable runs into ${n.body}${where(n.at)}.`)) : dim("No body of these parts is there to be near to."));
    if (f.clearance?.stopped_at != null) out.push(bad(`Only the first ${f.clearance.stopped_at} positions were measured: that is as much as one check looks at.`));
    for (const o of f.overlaps || []) out.push(o.verdict === "apart" ? dim(`The cable is clear of ${o.body}.`) : bad(o.verdict === "overlaps" ? `The cable runs into ${o.body}${where(o.at)}: they share ${page.volume(o.volume)}.` : `Whether the cable is clear of ${o.body} can't be told. ${o.why || ""}`));
    if (f.stopped_by_loop) out.push(bad(`The parts stop on the way: the loop at ${f.stopped_by_loop.joint} can't close further. What is beyond wasn't checked.`));
    if (f.stopped_by_contact) out.push(bad(`The parts stop where ${f.stopped_by_contact.a} and ${f.stopped_by_contact.b} touch. What is beyond wasn't checked.`));
    for (const t of f.notes || []) out.push(dim(t));
    if (c && !c.failed.length && !r.accepted) out.push(row(b("Keep this as its installation", () => act("Keeping the installation", { do: "accept", route: r.id }), "A cable that could lie to either side stays on this one")));
    return out;
  }
  function checking(r) {
    return [
      el("h3", { textContent: `Check ${r.name}` }),
      oneOf("cables-motion", "While the parts", test.motion, [["", "Stay as they are now"], ...moves], v => { test.motion = v; test.found = null; }),
      ...(test.motion[0] === "j" ? [two(box("cables-from", "From, in ° or " + units(), test.from, v => { test.from = v; }), box("cables-to", "To", test.to, v => { test.to = v; }))] : []),
      box("cables-bend", `Not bent more tightly than, in ${units()} (or empty)`, test.radius, v => { test.radius = v; }),
      ...(r.flat ? [dim("A flat cable can't be checked against parts yet.")] : [dim(test.against.size ? `Against ${[...test.against.values()].join(", ")}. Click a part again to leave it out.` : "Click the parts that it should stay clear of."), ...(r.lengths && test.against.size ? [tick("cables-body", "By the shape that it takes (slower), not by straight lines", test.body, on => { test.body = on; test.found = null; })] : [])]),
      row(Object.assign(b("Check", check, "", test.busy), { className: "primary" }), b("Back", () => { test = null; why = ""; draw(); page.redraw(); })),
      ...(test.busy ? [el("p", { role: "status", textContent: "Checking…" })] : []), ...(test.found ? result(test.found, r) : []),
    ];
  }
  function details(r) {
    const broken = r.anchors.findIndex(a => a.broken);
    return [
      facts([["Cable", r.flat ? `flat, ${len(r.flat[0])} × ${len(r.flat[1])}` : r.od == null ? "no diameter" : `${len(r.od)} thick`], ["Goes through", text(r.anchors.length, "place")], ...(r.lengths ? [["Length", len(r.lengths.reduce((a, b) => a + b, 0))], ["Installation", r.accepted ? "kept" : "not kept"]] : [])]),
      ...(broken >= 0 ? [bad(`Anchor ${broken + 1}: ${r.anchors[broken].broken}`)] : []),
      row(b("Check", begin, "Its length, its bends and what it runs into"), b("Change", () => change(r)), b("Delete", () => act("Deleting the cable route", { do: "delete", route: r.id }), "Undo brings it back")),
    ];
  }
  const me = {
    name: "cables",
    icons: { cable: '<path d="M4 18v-3a3 3 0 0 1 3-3h0a3 3 0 0 0 3-3V8a3 3 0 0 1 6 0v8a2 2 0 0 0 4 0v-4"/><circle cx="4" cy="19.500" r="1.500"/><circle cx="20" cy="10.500" r="1.500"/>' },
    menu: { title: "Assembly", icon: "components", items: () => [["cable", "Cable routes", "How long a cable has to be as the parts move, how it bends, and what it runs into", () => page.open(me)]] },
    changed: opened => { if (opened) { page.view?.setWires([]); list = []; chosen = null; edit = null; test = null; why = ""; at = -1; } refresh(); },
    closed: () => { open = false; edit = null; test = null; at = -1; why = ""; draw(); },
    click,
    back: () => { if (at >= 0) at = -1; else if (edit) edit = null; else if (test) test = null; else return false; why = ""; draw(); page.redraw(); return true; },
    render: () => {
      if (!open) { open = true; draw(); }
      const r = one(), wrong = el("p", { className: "bad", id: "cables-why", role: "alert", textContent: why });
      if (edit) return [...form(), wrong];
      if (test && r) return [...checking(r), wrong];
      return [
        el("h3", { textContent: "Cable routes" }),
        ...(list.length ? [el("ul", { className: "list" }, ...list.map(p => el("li", { className: p.id === chosen ? "on" : "" }, el("button", { className: "link", textContent: p.name, ariaPressed: String(p.id === chosen), onclick: () => { chosen = p.id === chosen ? null : p.id; why = ""; draw(); page.redraw(); } }), ...(p.id === chosen ? details(p) : []))))] : [dim("A cable goes through places on the parts and follows them when they move.")]),
        row(b("New cable route…", () => { edit = fresh(); at = -1; why = ""; chosen = null; draw(); page.redraw(); })), wrong,
        el("div", { className: "end" }, b("Close", () => page.close())),
      ];
    },
  };
  return me;
};
