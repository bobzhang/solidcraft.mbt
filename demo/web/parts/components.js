// The components of the design: made, filled with bodies, placed, moved, named, and which one is worked on.
// The engine's side is demo/engine/components.mbt.
export default page => {
  const { el } = page;
  const FILL = { from_bodies: "Each into a new component", move_bodies: "Move them into", copy_bodies: "Copy them into" };
  let all = { components: [], occurrences: [], active: { component: 0, path: [] } }, mode = "list", chosen = 0, why = "";
  let fill = null; // { act, component, bodies: [keys] }
  let steps = null; // the ids of steps to take into the chosen one
  let texts = null; // what is typed for the part list: { key: text }
  let line = null; // { occurrence, name, spots: [two clicked places], same } a part brought to another
  let mirror = null; // { bodies: [keys], plane, face: { body, face }, opposite, along, follow }
  let gone = null; // what the last delete took with it
  let move = null; // { act: "move" | "place", occurrence, by: [3 texts], axis, angle }
  const KEYS = [["part_number", "Part number"], ["description", "Description"], ["revision", "Revision"], ["material", "Material"], ["finish", "Finish"], ["bom_quantity", "Quantity"]];
  const COUNTS = [["normal", "A part of its own"], ["phantom", "Only what is in it"], ["reference", "Not at all"], ["purchased", "A bought part"], ["inseparable", "One welded part"]];
  const comp = id => all.components.find(c => c.id === id);
  const name = id => comp(id)?.name || page.state.name || "Design";
  const places = id => all.occurrences.filter(o => o.component === id);
  const number = text => Number(text.trim().replace(",", ".") || "0");

  async function read() {
    const of = page.state;
    let list;
    try { list = of ? await page.call("components") : {}; } catch { list = {}; }
    if (of !== page.state) return;
    all = { components: [], occurrences: [], active: { component: 0, path: [] }, ...list };
    if (chosen && !comp(chosen)) { chosen = 0; mode = "list"; }
    page.redraw();
  }
  async function change(what, change) {
    try { const made = await page.change(what, "component", JSON.stringify(change)); why = ""; return made || {}; } catch (e) { why = e.message; page.redraw(); return null; }
  }
  /** Which component is worked on is no change of the design, so it is no step to undo. */
  async function work(id, path) {
    try { await page.call("activate", String(id), path ? JSON.stringify(path) : ""); why = ""; } catch (e) { why = e.message; }
    await read();
    page.say(why || (all.active.component ? `New steps and sketches go into ${name(id)}.` : "New steps and sketches go into the design itself."));
  }
  const show = (to, id = chosen) => { mode = to; chosen = id; why = ""; fill = move = steps = texts = line = mirror = gone = null; page.preview(); page.mark({}); page.open(me); page.redraw(); };

  const begin = act => { show("fill"); fill = { act, component: act === "from_bodies" ? 0 : chosen, bodies: [] }; page.redraw(); };
  // A step of the timeline keeps the texts, which may name parameters.
  const degrees = text => Number.isFinite(number(text)) ? `${number(text)} deg` : text;
  const captured = () => ({ act: "capture", moves: [{ occurrence: move.occurrence, by: move.by, axis: { X: [1, 0, 0], Y: [0, 1, 0], Z: [0, 0, 1] }[move.axis], angle: degrees(move.angle), world: true }] });
  const moved = () => move.step ? captured() : ({ act: move.act, occurrence: move.occurrence, by: move.by.map(number), axis: { X: [1, 0, 0], Y: [0, 1, 0], Z: [0, 0, 1] }[move.axis], angle: number(move.angle), world: true });
  const bad = () => !move.step && ![...move.by, move.angle].every(x => Number.isFinite(number(x)));
  const attempt = () => { if (bad()) return; const mine = move; page.preview("try_component", JSON.stringify(moved())).then(answer => { if (mine !== move) return; why = answer || ""; const at = document.querySelector("#components-why"); if (at) at.textContent = why; }); };
  const start = (act, o) => { show("move"); move = { act, occurrence: o.id, name: o.name, by: ["0", "0", "0"], axis: "Z", angle: "0" }; page.redraw(); };

  const p = (textContent, className = "dim") => el("p", { className, textContent });
  const said = () => el("p", { className: "bad", id: "components-why", textContent: why });
  const acts = (...nodes) => el("div", { className: "acts" }, ...nodes);
  const b = (text, title, act, off) => Object.assign(page.button(text, act), { title, disabled: !!off });
  const back = () => b("Back", "To the list of components", () => show(chosen ? "one" : "list"));
  const pick = (label, value, options, given) => {
    const x = el("select", { id: "components-" + label.toLowerCase().replace(/\W+/g, "-"), onchange: () => given(x.value) }, ...options.map(([v, t]) => el("option", { value: v, textContent: t })));
    x.value = value;
    return el("div", { className: "field" }, el("label", { htmlFor: x.id, textContent: label }), x);
  };
  /** Every component under the one it was made in, with how deep it is. */
  const order = (parent = 0, depth = 0) => (depth > 60 ? [] : all.components.filter(c => c.parent === parent).flatMap(c => [[c, depth], ...order(c.id, depth + 1)]));

  function paneList() {
    const on = all.active.component;
    const row = (id, text, depth, note) => el("li", { style: `padding-left:${depth * 14}px` }, el("button", { className: "link", textContent: text, title: note, onclick: () => (id ? show("one", id) : work(0)) }), ...(on === id ? [el("span", { className: "dim", textContent: " · worked on" })] : []));
    return [el("h3", { textContent: "Components" }),
      p("Parts with bodies of their own, which can be placed more than once. New steps go into the one that is worked on."),
      el("ul", { className: "list" }, row(0, page.state.name || "Design", 0, "Work on the design itself"), ...order().slice(0, 400).map(([c, depth]) => row(c.id, places(c.id).length > 1 ? `${c.name} (${places(c.id).length} places)` : c.name, depth + 1, "Its name, places and bodies"))), ...lost(),
      acts(b("New component", `Empty, in ${name(on)}`, () => create(on)), b("From bodies", "Each body gets a component of its own", () => begin("from_bodies"))), said()];
  }
  async function create(parent) { const made = await change("Making the component", { act: "create", parent }); if (made?.component) show("one", made.component); }

  function paneOne() {
    const c = comp(chosen), on = all.active.component === c.id, own = places(c.id);
    let to = c.name;
    const color = el("input", { type: "color", ariaLabel: "Colour", value: "#" + c.color.map(x => x.toString(16).padStart(2, "0")).join(""), onchange: () => change("Colouring the component", { act: "color", component: c.id, color: [1, 3, 5].map(i => parseInt(color.value.slice(i, i + 2), 16)) }) });
    return [el("h3", { textContent: c.name }), ...(c.kept ? [p("It belongs to a linked design, which keeps it as it is.")] : []),
      page.field("Name", c.name, x => { to = x; }),
      acts(b("Rename", "Its places follow", () => change("Renaming the component", { act: "rename", component: c.id, name: to })), on ? b("Work on the design", "New steps go into the design itself again", () => work(0)) : b("Work on it", "New steps and sketches go into it", () => work(c.id), c.virtual), b("New one in it", "A component inside this one", () => create(c.id))),
      acts(b("Move bodies into it", "They stay where they are", () => begin("move_bodies")), b("Copy bodies into it", "The bodies themselves stay", () => begin("copy_bodies")), b("Take steps into it", "Sketches and steps, with the bodies they make", () => { show("steps"); steps = []; page.redraw(); }), b("For the part list", "Its part number, material and how it counts", () => { show("texts"); texts = {}; page.redraw(); }), color, b("Next colour", "The one after its own", () => change("Colouring the component", { act: "next_color", component: c.id }))),
      acts(page.history.only === c.id ? b("Show all steps", "The history of the whole design", () => { page.history.show(null); page.redraw(); }) : b("Only its steps", "The history shows what made this component and what is in it", () => { page.history.show(c.id); page.redraw(); }, !c.steps && !all.components.some(o => o.parent === c.id)),
        c.hidden ? b("List its steps again", "They come back into the history", () => change("Listing its steps", { act: "history", component: c.id, hidden: false })) : b("Leave its steps out", "They stay in the design, but the history doesn't show them", () => change("Leaving its steps out", { act: "history", component: c.id, hidden: true }))),
      acts(b("Weight and size", "Mass, centre, area and box; or a mass of its own", () => page.part("weights").of(c.id))),
      ...(all.occurrences.some(o => o.parent === c.id) ? [acts(b("Unlock what is in it", "Its parts can move on their own again", () => change("Unlocking it", { act: "unlock", component: c.id })))] : []),
      ...(c.linked !== null ? [p(`Linked to ${c.linked || "a design without a file"}, and as that file was when it was last read.`), acts(b("Its link", "Update it, link another design, or break the link", () => page.part("links").list()))] : []),
      ...(c.linked === null && !c.virtual && !c.kept ? [acts(b("Make it a file…", "A design of its own, linked here in its place", () => page.part("links").extract(c.id)))] : []),
      el("h4", { textContent: own.length === 1 ? "Its place" : `Its ${own.length} places` }),
      ...own.slice(0, 100).map(o => el("div", {}, el("div", { className: "name", textContent: o.name + (o.grounded ? " · fixed; free it to move it" : "") + (o.parent ? ` in ${name(o.parent)}` : "") }), acts(b("Move", "Move and turn it", () => start("move", o), o.grounded), b("Bring to", "Click a place on it and one on another part: they meet", () => { show("align"); line = { occurrence: o.id, name: o.name, spots: [], same: false }; page.redraw(); }, o.grounded), b("Place again", "One more of the same", () => start("place", o)), b("Copy as its own", "A new component with everything in it; changing one leaves the other", async () => { const made = await change("Copying the component", { act: "paste_new", occurrence: o.id, in_place: true, parent: o.parent }); if (made?.component) { show("one", made.component); page.say([`${made.name} stands in the same place.`, ...made.notices].join(" ")); } }), b(o.grounded ? "Free it" : "Fix it", "A fixed part does not move, by hand or by joints", () => change(o.grounded ? "Freeing it" : "Fixing it", { act: "ground", occurrence: o.id, on: !o.grounded })), ...(own.length > 1 ? [b("Delete this one", "Only this place; the others stay", () => remove({ occurrences: [o.id] }))] : [])), inside(o))),
      said(), acts(b("Delete", "The component, all its places and the steps in it", () => remove({ component: c.id })), b("Back", "To the list of components", () => show("list", 0)))];
  }

  /** What a placement sits in; it stays where it is when that changes. */
  const inside = o => {
    const x = pick("Sits in", String(o.parent), [["0", page.state.name || "Design"], ...order().filter(([c]) => c.id !== o.component).map(([c, depth]) => [String(c.id), "\u00a0".repeat(depth * 2) + c.name])], async v => { if (!await change(`Moving ${o.name}`, { act: "reparent", occurrence: o.id, parent: +v })) page.redraw(); });
    x.lastChild.id = x.firstChild.htmlFor = `components-sits-${o.id}`;
    const counts = pick("Counts as", o.bom_type || "", [["", "Its component does"], ...COUNTS], async v => { if (!await change(`Changing ${o.name}`, { act: "bom_type", occurrence: o.id, bom_type: v || null })) page.redraw(); });
    counts.lastChild.id = counts.firstChild.htmlFor = `components-counts-${o.id}`;
    return el("div", {}, x, counts);
  };

  function paneSteps() {
    return [el("h3", { textContent: `Steps into ${name(chosen)}` }), p("The bodies they make go along, and all stays where it is."),
      el("ul", { className: "list" }, ...page.state.features.slice(0, 1000).map(f => el("li", {}, el("label", {}, el("input", { type: "checkbox", checked: steps.includes(f.id), onchange: e => { steps = e.target.checked ? [...steps, f.id] : steps.filter(id => id !== f.id); page.redraw(); } }), " " + f.name)))),
      said(), acts(Object.assign(b("Do it", "", async () => { if (await change("Moving the steps", { act: "move_features", component: chosen, features: steps })) show("one"); }, !steps.length), { className: "primary" }), back())];
  }

  function paneTexts() {
    const kept = comp(chosen).metadata || {}, built = kept.part_number_expression;
    const field = ([key, label], i) => page.field(label, texts[key] ?? (typeof kept[key] === "string" ? kept[key] : ""), x => { texts[key] = x; }, key === "bom_quantity" ? "What one place counts as, such as 4 or 2.5 m. One piece when empty." : key === "part_number" && built ? `Made of ${built}. Typing another ends that.` : undefined);
    return [el("h3", { textContent: `${name(chosen)} in the part list` }), ...KEYS.map(field),
      pick("Counts as", texts.bom_type ?? (COUNTS.some(([k]) => k === kept.bom_type) ? kept.bom_type : "normal"), COUNTS, v => { texts.bom_type = v === "normal" ? "" : v; }),
      said(), acts(Object.assign(b("Keep it", "", async () => {
        if (!Object.keys(texts).length) return show("one");
        if (await change("Changing the part list", { act: "properties", component: chosen, set: texts })) show("one");
      }), { className: "primary" }), back())];
  }

  function paneFill() {
    const n = fill.bodies.length, into = fill.act !== "from_bodies";
    return [el("h3", { textContent: "Bodies into components" }),
      pick("What to do", fill.act, Object.entries(FILL), v => { fill.act = v; page.redraw(); }),
      ...(into ? [pick("Component", String(fill.component), [["0", page.state.name || "Design"], ...order().map(([c, depth]) => [String(c.id), "\u00a0".repeat(depth * 2) + c.name])], v => { fill.component = +v; })] : []),
      p(n ? `${n} ${n === 1 ? "body" : "bodies"}: ${fill.bodies.slice(0, 6).map(k => page.state.bodies.find(b => b.key === k)?.name).join(", ")}${n > 6 ? "…" : ""}. Click one again to leave it out.` : "Click the bodies, in the view or in the browser. They stay where they are."),
      said(), acts(Object.assign(b("Do it", "", async () => {
        const made = await change("Filling the components", { act: fill.act, ...(into ? { component: fill.component } : {}), bodies: fill.bodies.map(key => ({ key })) });
        if (made) show(into && fill.component ? "one" : "list", into ? fill.component : 0);
      }, !n), { className: "primary" }), back())];
  }

  function stepTick(again) {
    const tick = el("input", { type: "checkbox", id: "components-step", checked: !!move.step, onchange: () => again(on => { move.step = on; })(tick.checked) });
    return el("div", { className: "tick" }, tick, el("label", { htmlFor: tick.id, textContent: "As a step of the timeline" }));
  }

  function paneMove() {
    const { act } = move, again = f => x => { f(x); attempt(); };
    return [el("h3", { textContent: act === "move" ? `Move ${move.name}` : `Place ${move.name} again` }),
      ...["X", "Y", "Z"].map((a, i) => page.field(`By ${a}`, move.by[i], again(x => { move.by[i] = x; }), i === 2 ? "In mm." : undefined)),
      ...(act === "move" ? [pick("Turn about", move.axis, [["X", "X"], ["Y", "Y"], ["Z", "Z"]], again(v => { move.axis = v; })), page.field("Angle", move.angle, again(x => { move.angle = x; }), "In degrees, about the axis through the origin."), stepTick(again)] : []),
      said(), acts(b(act === "move" ? "Move" : "Place", "", async () => {
        if (bad()) { why = "Give how far as numbers."; return page.redraw(); }
        const text = moved();
        page.preview();
        if (await change(act === "move" ? "Moving it" : "Placing it", text)) show("one");
      }), back())];
  }

  const meet = () => JSON.stringify({ act: "align", occurrence: line.occurrence, spots: line.spots, same: line.same });
  const tryLine = () => { const mine = line; page.preview("try_component", meet()).then(answer => { if (mine !== line) return; why = answer || ""; const at = document.querySelector("#components-why"); if (at) at.textContent = why; }); };
  function paneLine() {
    const n = line.spots.length, same = el("input", { type: "checkbox", id: "components-same", checked: line.same, onchange: () => { line.same = same.checked; if (n === 2) tryLine(); } });
    return [el("h3", { textContent: `Bring ${line.name} to` }),
      p(["Click a face or an edge of it.", "Click the place on another part to bring it to.", "They meet there. Two round places line up."][n]),
      el("div", { className: "tick" }, same, el("label", { htmlFor: same.id, textContent: "Facing the same way" })),
      said(), acts(Object.assign(b("Bring it there", "", async () => { const text = JSON.parse(meet()); page.preview(); if (await change("Moving it", text)) show("one"); }, n < 2), { className: "primary" }),
        b("Pick again", "", () => { page.preview(); line.spots = []; why = ""; page.redraw(); }, !n), back())];
  }

  // ---------------------------------------------------------------- mirrored parts
  const planes = () => [["XY", "XY"], ["XZ", "XZ"], ["YZ", "YZ"], ...(page.state.constructions || []).filter(c => c.kind === "plane").map(c => ["c:" + c.id, page.state.features.find(f => f.id === c.id)?.name || "Plane"]), ["face", "A flat face, clicked"]];
  const partOf = key => { const b = page.state.bodies.find(b => b.key === key); return b?.path?.length ? all.occurrences.find(o => o.id === b.path.at(-1)) : null; };
  const mirrored = () => ({ act: "mirror", bodies: mirror.bodies.map(key => ({ key })), ...(mirror.plane === "face" ? { face: mirror.face } : { plane: mirror.plane }), opposite: mirror.opposite, ...(mirror.along ? { along: mirror.along } : {}), follow: mirror.follow });
  const whole = () => mirror.bodies.length && (mirror.plane !== "face" || mirror.face);
  /** The parts to be mirrored in blue, the face they are mirrored across in amber. */
  const showParts = () => {
    const tints = [], meshes = page.view?.meshes, ids = new Set(mirror.bodies.map(k => partOf(k)?.id));
    page.state.bodies.forEach((b, i) => {
      if (!meshes?.has(i)) return;
      if (b.path?.some(id => ids.has(id))) tints.push({ body: i, faces: new Set(meshes.get(i).faces), color: [74, 144, 240] });
      if (mirror.face?.body === b.key) tints.push({ body: i, faces: new Set([mirror.face.face]), color: [240, 170, 60] });
    });
    page.mark({ tints });
  };
  const tryMirror = () => {
    showParts();
    if (!whole()) { page.preview(); why = ""; return page.redraw(); }
    const mine = mirror;
    page.preview("try_component", JSON.stringify(mirrored())).then(answer => { if (mine !== mirror) return; why = answer || ""; showParts(); page.redraw(); });
  };
  function paneMirror() {
    const parts = [...new Set(mirror.bodies.map(k => partOf(k)?.name))], tick = el("input", { type: "checkbox", id: "components-follow", checked: mirror.follow, onchange: () => { mirror.follow = tick.checked; tryMirror(); } });
    const from = mirror.face && page.state.bodies.find(b => b.key === mirror.face.body)?.name;
    return [el("h3", { textContent: "Mirror Components" }),
      p(parts.length ? `${parts.slice(0, 6).join(", ")}${parts.length > 6 ? "…" : ""}. Click a part again to leave it out.` : "Click the parts, in the view or in the browser."),
      pick("Mirror plane", mirror.plane, planes(), v => { mirror.plane = v; mirror.face = null; tryMirror(); }),
      ...(mirror.plane === "face" ? [p(from ? `A face of ${from}.` : "Now click the flat face.")] : []),
      ...(mirror.face ? [acts(b("Another face", "", () => { mirror.face = null; tryMirror(); }))] : []),
      pick("Copy as", mirror.opposite ? "opposite" : "same", [["same", "The same part, turned over"], ["opposite", "A new part of the opposite hand"]], v => { mirror.opposite = v === "opposite"; tryMirror(); }),
      ...(mirror.opposite ? [] : [pick("Turned over along", mirror.along, [["", "The axis it is symmetric about"], ["X", "Its X axis"], ["Y", "Its Y axis"], ["Z", "Its Z axis"]], v => { mirror.along = v; tryMirror(); })]),
      el("div", { className: "tick" }, tick, el("label", { htmlFor: tick.id, textContent: "Keep it mirrored when the part or the plane moves" })),
      said(), acts(Object.assign(b("Mirror", "", async () => {
        const text = mirrored(); page.preview();
        const made = await change("Mirroring the parts", text);
        if (made) { page.say(`${made.mirrored.map(m => m.name).join(", ")} ${made.mirrored.length === 1 ? "is" : "are"} there.`); show("list", 0); }
      }, !whole()), { className: "primary" }), back())];
  }
  /** Take away parts by their placements; the last one of a component takes that along. */
  async function remove(text) {
    const made = await change("Deleting", { act: "delete", ...text });
    if (made) { show("list", 0); gone = made; page.redraw(); }
    return made;
  }
  const lost = () => !gone ? [] : [el("div", { id: "components-gone" }, p(`Deleted: ${gone.occurrences.map(o => o.name).join(", ") || "nothing"}${gone.joints.length ? `, with ${gone.joints.length} ${gone.joints.length === 1 ? "joint" : "joints"}` : ""}. Undo brings it back.`),
    ...(gone.failing.length ? [el("p", { className: "bad", textContent: "These steps don't work without it:" }), el("ul", {}, ...gone.failing.slice(0, 20).map(f => el("li", { textContent: `${f.name}: ${f.why}` })))] : []))];

  const me = {
    name: "components", places, remove,
    /** Which component a list or a panel names. */
    called: name,
    /** Its details; also right after it was made. */
    one: id => show("one", id),
    icons: { components: '<rect x="3.5" y="3.5" width="7" height="7" rx="1"/><rect x="13.5" y="3.5" width="7" height="7" rx="1"/><rect x="8.5" y="13.5" width="7" height="7" rx="1"/>' },
    menu: { title: "Assembly", icon: "components", items: () => [
      ["components", "Components", "Their names, places and bodies", () => show("list", 0)],
      ["components", "New component", "Empty, in the one that is worked on", () => create(all.active.component)],
      ["components", "Components from bodies", "Each body gets one of its own", () => { chosen = 0; begin("from_bodies"); }],
      ["components", "Mirror Components", "Parts placed again on the other side of a plane", () => { show("mirror", 0); mirror = { bodies: [], plane: "YZ", face: null, opposite: false, along: "", follow: true }; page.redraw(); }],
      ["components", "Sketches to their parts", "Those drawn on a part's face go into that part", async () => {
        const done = await change("Moving the sketches", { act: "sketches_to_parts" });
        page.say(done ? `${done.moved.length} ${done.moved.length === 1 ? "sketch" : "sketches"} moved, ${done.stayed.length} stayed.` : why);
      }],
    ] },
    render: () => (mode === "one" && comp(chosen) ? paneOne() : mode === "fill" && fill ? paneFill() : mode === "steps" && steps ? paneSteps() : mode === "texts" && texts && comp(chosen) ? paneTexts() : mode === "move" && move ? paneMove() : mode === "align" && line ? paneLine() : mode === "mirror" && mirror ? paneMirror() : paneList()),
    bodies: () => mode === "fill" && !!fill || mode === "mirror" && !!mirror && !(mirror.plane === "face" && !mirror.face && mirror.bodies.length),
    click(hit) {
      if (mode === "align" && line && hit.body != null && line.spots.length < 2) {
        const { key: body, path } = page.state.bodies[hit.body], { point } = hit;
        if (!line.spots.length && !path?.includes(line.occurrence)) { why = `That is not on ${line.name}.`; return page.redraw(); }
        why = "";
        line.spots.push(hit.edge != null && hit.edge >= 0 ? { body, edge: hit.edge, point } : { body, face: hit.face, point });
        if (line.spots.length === 2) tryLine();
        return page.redraw();
      }
      if (mode === "mirror" && mirror && hit.body != null) {
        const { key } = page.state.bodies[hit.body], part = partOf(key);
        if (mirror.plane === "face" && !mirror.face && mirror.bodies.length) { if (hit.face == null) return; mirror.face = { body: key, face: hit.face }; return tryMirror(); }
        if (!part) { why = `${hit.name} is in no component. Mirror, under Bodies, does it.`; return page.redraw(); }
        const same = mirror.bodies.filter(k => partOf(k)?.id === part.id);
        mirror.bodies = same.length ? mirror.bodies.filter(k => !same.includes(k)) : [...mirror.bodies, key];
        return tryMirror();
      }
      if (mode !== "fill" || hit.body == null) return;
      const key = page.state.bodies[hit.body].key, at = fill.bodies.indexOf(key);
      at < 0 ? fill.bodies.push(key) : fill.bodies.splice(at, 1);
      page.redraw();
    },
    closed() { if (mirror) page.mark({}); mode = "list"; fill = move = steps = texts = line = mirror = gone = null; why = ""; },
    changed(opened) { if (opened) { chosen = 0; mode = "list"; } if (page.state?.components.length || all.components.length) read(); },
    /** What is worked on, where it is not the design itself. */
    tree: () => (all.active.component ? [el("div", { className: "row on", style: "padding-left:8px", title: "New steps and sketches go into it. Click for its panel.", onclick: () => show("one", all.active.component) }, el("span", { className: "name", textContent: `Working on ${name(all.active.component)}` }), el("button", { title: "Work on the design itself", textContent: "×", onclick: e => { e.stopPropagation(); work(0); } }))] : []),
  };
  return me;
};
