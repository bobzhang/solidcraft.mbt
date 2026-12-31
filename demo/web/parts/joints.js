// Joints: two parts held together, with what may still move. The engine's side is demo/engine/joints.mbt.
const KINDS = [
  ["revolute", "Revolute", "turns about one axis"], ["rigid", "Rigid", "nothing moves"], ["slider", "Slider", "slides along one axis"], ["cylindrical", "Cylindrical", "turns about an axis and slides along it"],
  ["pin_slot", "Pin and slot", "turns, and slides across"], ["planar", "Planar", "slides on a plane and turns on it"], ["ball", "Ball", "turns every way about a point"],
];
const RULES = {
  mate: ["Mate", "the faces look at each other"], flush: ["Flush", "the faces look the same way"], distance: ["Distance", "at an offset"], concentric: ["Concentric", "on one axis"], insert: ["Insert", "on one axis, rim to rim"],
  parallel: ["Parallel", "in one direction"], perpendicular: ["Perpendicular", "square to each other"], angle: ["Angle", "tilted by an angle"], tangent: ["Tangent", "the round face rests on the flat one"], point_on_axis: ["Point on axis", ""], center: ["Center", ""],
};
const first = text => text.charAt(0).toUpperCase() + text.slice(1).replaceAll("_", " ");
const title = j => (j.rule ? RULES[j.rule]?.[0] : KINDS.find(k => k[0] === j.kind)?.[1]) || first(j.kind);

export default page => {
  const { el } = page;
  let mode = "list", list = null, chosen = null, notes = [], why = "", asked = 0, drag = false;
  let make = null; // the joint being made: { a, b, how, offset, angle, flip, still, rules }
  let pair = null; // two joints to move together: { what, a, b, ra, rb, ratio, offset, internal, reverse }; a size is a text or a hit
  let grabbed = 0; // the number of the drag
  const goals = {}; // how far a value is to go, as typed: by joint and value
  let places = null, fresh = null; // the places with a name, and the one clicked for a new one
  let held = []; // the bodies of the parts to hold together: { key, name }

  const load = () => {
    const mine = ++asked;
    return Promise.all([page.call("joint_list"), page.call("joint_origins")]).then(([answer, { all }]) => { if (mine !== asked) return; list = answer; places = all || []; if (mode === "places") markPlaces(); if (chosen != null && !list.joints?.some(j => j.id === chosen)) { chosen = null; if (mode === "one") mode = "list"; } page.redraw(); });
  };
  const change = (what, call, ...args) => page.change(what, call, ...args).then(answer => { why = ""; notes = answer.notes || []; page.redraw(); return answer; }, e => { why = e.message; notes = []; load(); return null; });
  const show = to => { mode = to; notes = []; why = ""; };

  // ---- a new joint
  const begin = () => { show("make"); make = { how: "kind revolute", offset: "", angle: "", flip: false, still: false, rules: [] }; page.open(me); page.mark({}); page.redraw(); if (!places) load(); };
  const text = () => { const [what, name] = make.how.split(" "); return JSON.stringify({ a: make.a.hit, b: make.b.hit, [what]: name, offset: make.offset, angle: make.angle, flip: make.flip, still: what === "kind" && make.still }); };
  // Not once both are chosen: then the preview has moved the parts.
  const mark = () => page.mark({ spots: make.a && make.b ? [] : [make.a, make.b].flatMap((s, i) => (s ? [{ at: s.at, text: String(i + 1) }] : [])) });
  const attempt = () => {
    if (!make.a || !make.b) return page.preview();
    const mine = make;
    page.preview("joint_try_make", text()).then(answer => { if (mine !== make || mode !== "make") return; why = answer; const at = document.querySelector("#joints-why"); if (at) at.textContent = why; });
  };
  const again = side => { page.preview(); make[side] = null; make.rules = []; if (make.how.startsWith("rule")) make.how = "kind revolute"; why = ""; mark(); page.redraw(); };
  async function click(hit) {
    if (hit.body == null) return;
    if (mode === "pair") return clickSize(hit);
    if (mode === "group") return clickPart(hit);
    if (mode === "places") return clickPlace(hit);
    if (mode !== "make") return;
    if (make.a && make.b) return page.say("Both parts are chosen. Press Change beside one to pick it again.");
    choose({ body: page.state.bodies[hit.body].key, face: hit.face, edge: hit.edge, point: hit.point });
  }
  /** Take a place, clicked or `{ named }`, for the side that is still open. */
  async function choose(sent) {
    const side = !make.a ? "a" : "b", mine = make;
    const found = await page.call("joint_side", JSON.stringify(sent));
    if (mine !== make || make[side]) return;
    why = found.error || (side === "b" && String(found.path) === String(make.a.path) ? "Click another part than the first one." : "");
    if (!why) {
      make[side] = { ...found, hit: sent };
      mark();
      if (make.a && make.b) {
        const { rules = [] } = await page.call("joint_rules", JSON.stringify(make.a.hit), JSON.stringify(make.b.hit));
        if (mine !== make) return;
        make.rules = rules;
        attempt();
      }
    }
    page.redraw();
  }

  // ---- places kept under a name
  const beginPlaces = () => { show("places"); fresh = null; page.open(me); load(); };
  async function clickPlace(hit) {
    const side = { body: page.state.bodies[hit.body].key, face: hit.face, edge: hit.edge, point: hit.point }, found = await page.call("joint_side", JSON.stringify(side));
    if (mode !== "places") return;
    why = found.error || "";
    if (!why) { fresh = { side, name: "", ...found }; markPlaces(); }
    page.redraw();
  }
  const markPlaces = () => page.mark({ spots: [...(places || []).filter(o => o.at).map(o => ({ at: o.at, text: o.name })), ...(fresh ? [{ at: fresh.at, text: "new" }] : [])] });
  const place = (what, asked) => change(what, "joint_origin", JSON.stringify(asked));
  const panePlaces = () => [
    el("h3", { textContent: "Joint origins" }), p("Places with a name, for joints made later. Click a face or an edge to add one."),
    ...(fresh ? [el("div", { className: "row" }, el("span", { className: "name", textContent: `${fresh.part}: ${fresh.what}` })), page.field("Name", fresh.name, v => { fresh.name = v; }, "without one it is numbered"), page.button("Keep it", async () => { const { side, name } = fresh; if (await place("Keeping the place", { act: "name", side, name })) fresh = null; page.redraw(); }, true), page.button("Leave it", () => { fresh = null; why = ""; markPlaces(); page.redraw(); })] : []),
    ...(places || []).flatMap((o, i) => [
      el("div", { className: "row", title: o.part }, el("span", { className: "name" + (o.problem ? " bad" : ""), textContent: `${o.name}, on ${o.part}` }), el("button", { className: "second", style: "width:auto;padding:0 6px", textContent: "×", ariaLabel: `Delete ${o.name}`, title: "Delete it. Joints made from it stay", onclick: () => place("Deleting the place", { act: "delete", name: o.name }) })),
      ...(o.problem ? [p(o.problem, "bad")] : []), tick("A frame of its own in robot files", `frame${i}`, o.frame, on => place("Changing the place", { act: "frame", name: o.name, on })),
    ]),
    ...said(), page.button("All joints", () => { show("list"); page.mark({}); load(); }),
  ];
  const done = () => page.change("Making the joint", "joint_make", text()).then(answer => { make = null; chosen = answer.joint; show("one"); notes = answer.notes || []; page.mark({}); return load(); }, e => { why = e.message; page.redraw(); });

  // ---- joints that move together, and parts that are held together
  const COUPLES = { gears: ["Gears", "two joints that turn", ["Radius of the first gear", "Radius of the second gear"]], rack: ["Rack and pinion", "one joint turns, the other slides", ["Radius of the pinion"]], screw: ["Screw", "a turn moves it along; one cylindrical joint can be both", ["Pitch"]], cam: ["Cam", "the first joint turns a cam, the second follows its outline", []], link: ["Follow", "one value follows another by a ratio", []] };
  const FOLLOWERS = [["knife", "A point"], ["roller", "A roller"], ["flat", "A flat face"]];
  const swings = () => list?.joints?.find(j => String(j.id) === pair.b.split(" ")[0])?.kind === "revolute";
  /** What the next click is for, and whether enough is given to try it. */
  const wanted = () => (pair.what !== "cam" ? COUPLES[pair.what][2].map((_, i) => (i ? "rb" : "ra")).find(k => !pair[k]) : !pair.outline ? "outline" : pair.follower === "roller" && !pair.ra ? "ra" : swings() && !pair.tip ? "tip" : null);
  const enough = () => pair.a && pair.b && (pair.what === "link" ? !!pair.ratio : pair.what === "cam" ? !["outline", "ra"].includes(wanted()) : !wanted());
  const spec = () => { const { a, b, ...rest } = pair, [ja, ia] = a.split(" ").map(Number), [jb, ib] = b.split(" ").map(Number); return JSON.stringify({ ...rest, a: ja, ia, b: jb, ib }); };
  const tryPair = () => { const mine = pair; if (!enough()) return page.preview(); page.preview("joint_try_couple", spec()).then(w => { if (mine !== pair || mode !== "pair") return; why = w; const at = document.querySelector("#joints-why"); if (at) at.textContent = w; }); };
  const beginPair = () => { show("pair"); pair = { what: "gears", a: "", b: "", ra: "", rb: "", ratio: "", offset: "", internal: false, reverse: false, outline: "", follower: "knife", tip: "" }; page.open(me); load(); };
  const beginGroup = () => { show("group"); held = []; page.open(me); load(); };
  async function clickSize(hit) {
    const at = wanted(), mine = pair;
    if (!at) return;
    const sent = { body: page.state.bodies[hit.body].key, face: hit.face, point: hit.point, ...(at === "outline" || at === "tip" ? { edge: hit.edge } : {}) };
    if (at === "outline") { why = hit.edge == null ? "Click an edge of the cam, or choose its sketch." : ""; if (!why) pair.outline = sent; page.redraw(); if (!why) tryPair(); return; }
    const found = await page.call("joint_side", JSON.stringify(sent));
    if (mine !== pair) return;
    why = found.error || (at === "tip" || found.what === "a round face" ? "" : "Click a round face.");
    if (!why) pair[at] = sent;
    page.redraw(); if (!why) tryPair();
  }
  function clickPart(hit) {
    const key = page.state.bodies[hit.body].key, was = held.findIndex(h => h.key === key), c = page.state.components?.find(c => c.id === page.state.bodies[hit.body].component);
    if (was >= 0) held.splice(was, 1); else held.push({ key, name: `${c ? c.name + ": " : ""}${hit.name}` });
    page.redraw();
  }

  // ---- what the panel is made of
  const p = (textContent, className = "dim") => el("p", { className, textContent });
  const tick = (label, id, checked, given) => { const x = el("input", { type: "checkbox", id: "joints-" + id, checked, onchange: () => given(x.checked) }); return el("div", { className: "field" }, el("label", { className: "tick", htmlFor: x.id }, x, label)); };
  /** A text that is sent when it is left or Enter is pressed. */
  const entry = (label, id, value, given) => { const x = el("input", { type: "text", id: "joints-" + id, value, spellcheck: false, onchange: () => given(x.value.trim()), onkeydown: e => { if (e.key === "Enter") x.blur(); } }); return el("div", { className: "field" }, el("label", { htmlFor: x.id, textContent: label }), x); };
  const choice = (label, id, groups, value, given) => {
    const x = el("select", { id: "joints-" + id, onchange: () => given(x.value) }, ...groups.filter(g => g[1].length).map(([name, all]) => el("optgroup", { label: name }, ...all.map(([v, t]) => el("option", { value: v, textContent: t })))));
    x.value = value;
    return el("div", { className: "field" }, el("label", { htmlFor: x.id, textContent: label }), x);
  };
  const said = () => [el("p", { className: "bad", id: "joints-why", textContent: why }), ...notes.map(n => p(n, "warn"))];
  const kinds = ["What may move", KINDS.map(([k, t, tip]) => ["kind " + k, `${t}: ${tip}`])];
  const rules = all => ["Rules that fit these places", all.map(r => ["rule " + r, RULES[r][1] ? RULES[r].join(": ") : RULES[r][0]])];

  function paneMake() {
    const side = (s, n, name) => el("div", { className: "row" }, el("span", { className: "n", textContent: n }), el("span", { className: "name", textContent: make[s] ? `${make[s].part}: ${make[s].what}` : name, title: make[s]?.part || "" }), ...(make[s] ? [el("button", { className: "second", style: "width:auto;padding:0 6px", textContent: "Change", onclick: () => again(s) })] : []));
    return [
      el("h3", { textContent: "New joint" }),
      p(!make.a ? "Click a face or an edge of the part that is to move." : !make.b ? "Now click where it goes, on another part." : "The first part goes to the second one. If it is held already, the second one comes."),
      side("a", "1", "the part that moves"), side("b", "2", "where it goes"),
      ...(places?.length && !(make.a && make.b) ? [choice("Or a named place", "named", [["", [["", "Choose one"], ...places.map(o => [o.name, `${o.name}, on ${o.part}`])]]], "", v => v && choose({ named: v }))] : []),
      choice("Joint", "how", [kinds, rules(make.rules)], make.how, v => { make.how = v; page.redraw(); attempt(); }),
      page.field("Offset", make.offset, v => { make.offset = v; attempt(); }, "in the direction the places look; empty for none"),
      page.field("Turned by", make.angle, v => { make.angle = v; attempt(); }),
      tick("Turn it over", "flip", make.flip, v => { make.flip = v; attempt(); }),
      ...(make.how.startsWith("kind") ? [tick("Leave both parts where they are", "still", make.still, v => { make.still = v; page.redraw(); attempt(); }), ...(make.still ? [p("The joint sits at the round place of the two, otherwise at the second.")] : [])] : []),
      ...said(),
      page.button("Make the joint", done, true), page.button("Cancel", () => { make = null; page.preview(); page.mark({}); show("list"); load(); }),
    ];
  }

  function panePair() {
    const names = COUPLES[pair.what][2], values = (list?.joints || []).filter(j => !j.suppressed).flatMap(j => j.values.map((v, i) => [`${j.id} ${i}`, `${j.name}: ${v.name}`])), blank = [["", "Choose a joint"]];
    const joint = (k, label) => choice(label, k, [["", [...blank, ...values]]], pair[k], v => { pair[k] = v; if (pair.what === "cam") page.redraw(); tryPair(); });
    const size = (k, label) => (typeof pair[k] === "string" ? page.field(label, pair[k], v => { pair[k] = v; tryPair(); }, "or click its round face") : el("div", { className: "row" }, el("span", { className: "name", textContent: `${label}: the face clicked` }), el("button", { className: "second", style: "width:auto;padding:0 6px", textContent: "Change", onclick: () => { page.preview(); pair[k] = ""; page.redraw(); } })));
    const chosenHere = (k, text) => el("div", { className: "row" }, el("span", { className: "name", textContent: text }), el("button", { className: "second", style: "width:auto;padding:0 6px", textContent: "Change", onclick: () => { page.preview(); pair[k] = ""; page.redraw(); } }));
    const sketches = () => page.state.features.filter(f => f.type === "sketch").map(f => [String(f.id), f.name]);
    return [
      el("h3", { textContent: "Joints that move together" }),
      choice("How", "couple", [["", Object.entries(COUPLES).map(([k, [t, tip]]) => [k, `${t}: ${tip}`])]], pair.what, v => { pair.what = v; page.redraw(); tryPair(); }),
      joint("a", "First joint"), joint("b", pair.what === "link" ? "The joint that follows" : "Second joint"),
      ...names.map((label, i) => size(i ? "rb" : "ra", label)),
      ...(pair.what === "cam" ? [
        typeof pair.outline === "object" ? chosenHere("outline", "Outline: the edge clicked") : choice("Outline", "outline", [["", [["", "Click an edge of the cam, or choose"]]], ["A sketch of the cam", sketches()]], String(pair.outline), v => { pair.outline = v ? +v : ""; page.redraw(); tryPair(); }),
        choice("What touches it", "follower", [["", FOLLOWERS]], pair.follower, v => { pair.follower = v; page.redraw(); tryPair(); }),
        ...(pair.follower === "roller" ? [size("ra", "Radius of the roller")] : []),
        ...(pair.tip ? [chosenHere("tip", "Where it touches: clicked")] : swings() ? [p(pair.follower === "roller" ? "Click the roller's rim, where its middle is." : "Click where it touches the cam.")] : []),
      ] : []),
      ...(pair.what === "link" ? [page.field("Ratio", pair.ratio, v => { pair.ratio = v; tryPair(); }, "in degrees and mm"), page.field("Plus", pair.offset, v => { pair.offset = v; tryPair(); })] : [tick(pair.what === "cam" ? "From the other side" : "The other way round", "reverse", pair.reverse, v => { pair.reverse = v; tryPair(); })]),
      ...(pair.what === "gears" ? [tick("One gear runs inside the other", "internal", pair.internal, v => { pair.internal = v; tryPair(); })] : []),
      ...said(),
      page.button("Make", () => change("Coupling the joints", "joint_couple", spec()).then(answer => { if (!answer) return; pair = null; mode = "list"; load(); }), true), page.button("Cancel", () => { pair = null; page.preview(); show("list"); load(); }),
    ];
  }

  const paneGroup = () => [
    el("h3", { textContent: "Hold parts together" }), p("Click the parts that are to move as one. Click a part again to leave it out."),
    ...held.map(h => el("div", { className: "row" }, el("span", { className: "name", textContent: h.name }))), ...said(),
    page.button("Hold them", () => change("Holding the parts", "joint_group", JSON.stringify(held.map(h => h.key))).then(answer => { if (!answer) return; held = []; mode = "list"; load(); }), true), page.button("Cancel", () => { held = []; show("list"); load(); }),
  ];

  const LINKED = { gears: "Gears", rack: "Rack and pinion", screw: "Screw", cam: "Cam", link: "Follows" };
  function paneList() {
    if (!list) return [p("Reading the joints…")];
    if (list.error) return [el("h3", { textContent: "Joints" }), p(list.error, "bad")];
    const free = (list.free || []).filter(f => f.free > 0);
    return [
      el("h3", { textContent: "Joints" }),
      ...(list.joints.length ? [] : [p(page.state.bodies.some(b => b.component) ? "This design has no joints yet." : "Joints hold components together, and this design has none.")]),
      ...(list.note ? [p(list.note, "warn")] : []),
      ...list.joints.map(j => el("div", { className: "row joints-row" + (j.suppressed ? " off" : ""), title: j.problem || `${j.a} and ${j.b}`, onclick: () => { chosen = j.id; show("one"); page.redraw(); } }, el("span", { className: "name" + (j.problem ? " bad" : ""), textContent: j.name }), el("span", { className: "n", textContent: j.suppressed ? "off" : title(j) }))),
      ...(list.links?.length ? [el("h3", { textContent: "Moving together" }), ...list.links.map((l, i) => el("div", { className: "row", title: l.what === "cam" ? `${l.b} rides on the outline that ${l.a} turns` : `${l.b}: ${l.to} is ${l.ratio} times ${l.a}: ${l.from}` }, el("span", { className: "name", textContent: l.a === l.b ? `${LINKED[l.what]}: ${l.a}` : `${LINKED[l.what]}: ${l.a}, ${l.b}` }), el("span", { className: "n", textContent: l.what === "cam" ? "" : String(+l.ratio.toFixed(3)) }), el("button", { title: "Let them move apart", textContent: "×", onclick: () => change("Taking the link away", "joint_uncouple", i) })))] : []),
      ...(list.groups?.length ? [el("h3", { textContent: "Held together" }), ...list.groups.map(g => el("div", { className: "row", title: g.parts.join(", ") }, el("span", { className: "name", textContent: g.name }), el("span", { className: "n", textContent: `${g.parts.length} parts` })))] : []),
      ...(list.joints.length ? [me.scoped()] : []), ...said(),
      page.button("New joint", begin, true),
      ...(free.length ? [el("h3", { textContent: "Parts that can still move" }), ...free.slice(0, 100).map(f => el("div", { className: "row" }, el("span", { className: "name", textContent: f.part }), el("span", { className: "n", textContent: f.free === 1 ? "1 way" : `${f.free} ways` })))] : []),
    ];
  }

  function value(j, v, i) {
    const unit = v.turn ? "deg" : "mm", reach = Math.max(100, Math.abs(v.value) * 2), low = v.low ?? (v.turn ? Math.min(-180, v.value) : -reach), high = v.high ?? (v.turn ? Math.max(180, v.value) : reach);
    const number = el("input", { type: "text", id: `joints-value${i}`, value: `${v.value} ${unit}`, spellcheck: false, onchange: () => change("Moving the parts", "joint_drive", j.id, i, number.value.trim()), onkeydown: e => { if (e.key === "Enter") number.blur(); } });
    const slide = el("input", { type: "range", id: `joints-slide${i}`, min: low, max: high, step: (high - low) / 720 || 1, value: v.value, style: "padding:0",
      oninput: () => { drag = true; number.value = `${+(+slide.value).toFixed(3)} ${unit}`; page.preview("joint_try_drive", j.id, i, number.value).then(w => { if (drag) { const at = document.querySelector("#joints-why"); if (at) at.textContent = w; } }); },
      onchange: () => { drag = false; change("Moving the parts", "joint_drive", j.id, i, number.value); } });
    const limit = (end, now) => el("input", { type: "text", id: `joints-${end}${i}`, placeholder: end, value: now == null ? "" : `${now} ${unit}`, spellcheck: false, style: "min-width:0;flex:1" });
    const from = limit("from", v.low), to = limit("to", v.high), keep = () => change("Setting the limits", "joint_limit", j.id, i, from.value.trim(), to.value.trim());
    const note = el("p", { className: "dim", id: `joints-found${i}`, style: "margin:0", hidden: true });
    const find = async () => {
      note.hidden = false; note.textContent = "Looking for what the parts meet…"; await new Promise(r => setTimeout(r, 30));
      const f = await page.call("joint_reach", j.id, i);
      if (f.error) { note.textContent = f.error; return; }
      if (f.low != null) from.value = `${f.low} ${unit}`;
      if (f.high != null) to.value = `${f.high} ${unit}`;
      note.textContent = f.low_by === f.high_by && /^nothing/.test(f.low_by) ? `It meets nothing${v.turn ? " within a turn" : ""}.` : `${f.low ?? "Down"}: ${f.low_by}. ${f.high ?? "Up"}: ${f.high_by}. ${f.low != null && f.high != null ? "Limit keeps these." : "A limit needs both ends: give the other one."}`;
      if (f.inside?.length) note.textContent += ` Already in each other here: ${f.inside.slice(0, 3).join("; ")}${f.inside.length > 3 ? ` and ${f.inside.length - 3} more` : ""}. They stop it only where they go deeper.`;
    };
    const goal = el("input", { type: "text", id: `joints-goal${i}`, placeholder: `as far as, in ${unit}`, value: goals[`${j.id} ${i}`] ?? "", oninput: () => { goals[`${j.id} ${i}`] = goal.value; }, title: "Where it is to go from where it is", spellcheck: false, style: "min-width:0;flex:1" });
    const met = el("p", { className: "dim", id: `joints-met${i}`, style: "margin:0", hidden: true });
    const tell = r => (r.by ? `It stops at ${r.stop} ${unit}: ${r.by}.` : "It gets there.") + (r.gap ? ` Least room on the way: ${r.gap.mm} mm between ${r.gap.a} and ${r.gap.b}, at ${r.gap.at} ${unit}.` : "");
    const check = async () => { met.hidden = false; met.textContent = "Trying the way…"; await new Promise(r => setTimeout(r, 30)); const r = await page.call("joint_try_sweep", j.id, i, goal.value.trim()); met.textContent = r.error || tell(r); };
    const go = () => change("Moving until parts meet", "joint_sweep", j.id, i, goal.value.trim()).then(r => { if (r) { notes = [tell(r)]; page.redraw(); } });
    return [
      el("div", { className: "field" }, el("label", { htmlFor: number.id, textContent: first(v.name) }), number, slide),
      el("div", { className: "field", style: "display:flex;gap:6px;align-items:center" }, from, to, el("button", { className: "second", textContent: "Find", title: "How far it goes before parts meet", onclick: find }), el("button", { className: "second", textContent: "Limit", onclick: keep }), ...(v.low == null ? [] : [el("button", { className: "second", textContent: "Free", onclick: () => { from.value = to.value = ""; keep(); } })])), note,
      el("div", { className: "field", style: "display:flex;gap:6px;align-items:center" }, goal, el("button", { className: "second", textContent: "Try", title: "What it would meet on the way, and how near parts come. Nothing moves", onclick: check }), el("button", { className: "second", textContent: "Move", title: "Moves it that far, or until parts meet", onclick: go })), met,
    ];
  }

  function paneOne() {
    const j = list?.joints?.find(j => j.id === chosen);
    if (!j) return [p("Reading the joint…")];
    const edit = what => change("Changing the joint", "joint_edit", j.id, JSON.stringify(what));
    const now = j.rule ? "rule " + j.rule : "kind " + j.kind, known = kinds[1].some(k => k[0] === now);
    return [
      el("h3", { textContent: j.name }), p(`${title(j)}, between ${j.a} and ${j.b}`),
      ...(j.problem ? [p(j.problem, "bad")] : []), ...said(),
      ...(j.suppressed ? [] : j.values.flatMap((v, i) => value(j, v, i))),
      entry("Name", "name", j.name, v => v && v !== j.name && edit({ name: v })),
      choice("Joint", "how", [...(known ? [] : [["Now", [[now, title(j)]]]]), kinds, ...(j.rule ? [["Rules", Object.keys(RULES).filter(r => "rule " + r !== now).map(r => ["rule " + r, RULES[r][0]])]] : [])], now, v => { const [what, name] = v.split(" "); edit({ [what]: name }); }),
      entry("Offset", "offset", j.offset, v => v !== j.offset && edit({ offset: v || "0" })), entry("Turned by", "angle", j.angle, v => v !== j.angle && edit({ angle: v || "0" })),
      tick("Turned over", "flip", j.flip, v => edit({ flip: v })), tick("Left out", "off", j.suppressed, v => edit({ suppressed: v })),
      page.button("Delete", () => change("Deleting the joint", "joint_delete", j.id).then(answer => { if (!answer) return; chosen = null; show("list"); page.redraw(); })), page.button("All joints", () => { show("list"); page.redraw(); }),
    ];
  }

  const me = {
    name: "joints",
    scope: "chain", // what goes along with a dragged part
    /** The choice of what a dragged part takes along. */
    scoped: () => { const x = el("select", { id: "joints-scope", onchange: () => { me.scope = x.value; } }, ...[["chain", "It, and all that is joined to it"], ["subassembly", "It, inside its subassembly"], ["own", "It alone, by its own joint"]].map(([v, t]) => el("option", { value: v, textContent: t }))); x.value = me.scope; return el("div", { className: "field" }, el("label", { htmlFor: x.id, textContent: "A drag moves" }), x); },
    menu: { title: "Assembly", icon: "joint", items: () => [["joint", "New joint", "Hold two parts together and choose what may still move", begin], ["joint", "Move together", "Gears, a rack and pinion, a screw, or one joint that follows another", beginPair], ["joint", "Hold together", "Parts that move as one", beginGroup], ["joint", "Joint origins", "Places with a name, for joints made later", beginPlaces], ["joint", "All joints", "Move the parts, set limits, change and delete joints", () => { show("list"); page.open(me); load(); }]] },
    icons: { joint: '<circle cx="12" cy="12" r="3"/><path d="M12 9V3H4v12h5.2M12 15v6h8V9h-5.2"/>' },
    render: () => ({ make: paneMake, list: paneList, one: paneOne, pair: panePair, group: paneGroup, places: panePlaces })[mode](),
    click,
    // In the list and at one joint a part follows the pointer, its joints with it.
    grab(hit) {
      if ((mode !== "list" && mode !== "one") || !list?.joints?.length || hit.body == null) return null;
      const id = ++grabbed, asks = to => JSON.stringify({ drag: id, body: page.state.bodies[hit.body].key, at: hit.point, to, scope: me.scope });
      let to = null, told = "";
      return {
        move(point) { if (id !== grabbed) return; to = point; page.preview("joint_try_reach", asks(to)).then(no => { if (id === grabbed && no !== told) { told = no; why = no; notes = []; page.redraw(); } }); },
        drop() { if (id !== grabbed) return; if (told) return void page.preview(); change("Moving the part", "joint_let_go", asks(to)).then(answer => { if (!answer) page.preview(); }); },
        leave() { if (to) page.preview(); },
      };
    },
    changed(opened) {
      asked++; list = places = fresh = null; notes = [];
      if (opened) { for (const k in goals) delete goals[k]; chosen = null; mode = "list"; why = ""; }
      if (pair) for (const k of ["ra", "rb", "outline", "tip"]) if (typeof pair[k] === "object") pair[k] = "";
      held = [];
      // The places clicked before the change may be elsewhere now.
      if (mode === "make" && make && (make.a || make.b)) { make.a = make.b = null; make.rules = []; why = ""; page.mark({}); }
      if (open()) load();
    },
    closed() { grabbed++; make = pair = fresh = null; held = []; drag = false; if (mode !== "one") mode = "list"; page.mark({}); },
  };
  let shown = false;
  const open = () => shown;
  const { render, closed } = me;
  me.render = () => { shown = true; return render(); };
  me.closed = () => { shown = false; closed(); };
  return me;
};
