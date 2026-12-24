// The components of the design: made, filled with bodies, placed, moved, named, and which one is worked on.
// The engine's side is demo/engine/components.mbt.
export default page => {
  const { el } = page;
  const FILL = { from_bodies: "Each into a new component", move_bodies: "Move them into", copy_bodies: "Copy them into" };
  let all = { components: [], occurrences: [], active: { component: 0, path: [] } }, mode = "list", chosen = 0, why = "";
  let fill = null; // { act, component, bodies: [keys] }
  let move = null; // { act: "move" | "place", occurrence, by: [3 texts], axis, angle }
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
  const show = (to, id = chosen) => { mode = to; chosen = id; why = ""; fill = move = null; page.preview(); page.mark({}); page.open(me); page.redraw(); };

  const begin = act => { show("fill"); fill = { act, component: act === "from_bodies" ? 0 : chosen, bodies: [] }; page.redraw(); };
  const moved = () => ({ act: move.act, occurrence: move.occurrence, by: move.by.map(number), axis: { X: [1, 0, 0], Y: [0, 1, 0], Z: [0, 0, 1] }[move.axis], angle: number(move.angle), world: true });
  const bad = () => ![...move.by, move.angle].every(x => Number.isFinite(number(x)));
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
      el("ul", { className: "list" }, row(0, page.state.name || "Design", 0, "Work on the design itself"), ...order().slice(0, 400).map(([c, depth]) => row(c.id, places(c.id).length > 1 ? `${c.name} (${places(c.id).length} places)` : c.name, depth + 1, "Its name, places and bodies"))),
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
      acts(b("Move bodies into it", "They stay where they are", () => begin("move_bodies")), b("Copy bodies into it", "The bodies themselves stay", () => begin("copy_bodies")), color),
      el("h4", { textContent: own.length === 1 ? "Its place" : `Its ${own.length} places` }),
      ...own.slice(0, 100).map(o => el("div", {}, el("div", { className: "name", textContent: o.name + (o.grounded ? " · fixed" : "") + (o.parent ? ` in ${name(o.parent)}` : "") }), acts(b("Move", "Move and turn it", () => start("move", o), o.grounded), b("Place again", "One more of the same", () => start("place", o)), b(o.grounded ? "Free it" : "Fix it", "A fixed part does not move, by hand or by joints", () => change(o.grounded ? "Freeing it" : "Fixing it", { act: "ground", occurrence: o.id, on: !o.grounded }))))),
      said(), acts(b("Delete", "The component, all its places and the steps in it", async () => { if (await change("Deleting the component", { act: "delete", component: c.id })) show("list", 0); }), b("Back", "To the list of components", () => show("list", 0)))];
  }

  function paneFill() {
    const n = fill.bodies.length, into = fill.act !== "from_bodies";
    return [el("h3", { textContent: "Bodies into components" }),
      pick("What to do", fill.act, Object.entries(FILL), v => { fill.act = v; page.redraw(); }),
      ...(into ? [pick("Component", String(fill.component), [["0", page.state.name || "Design"], ...order().map(([c, depth]) => [String(c.id), "\u00a0".repeat(depth * 2) + c.name])], v => { fill.component = +v; })] : []),
      p(n ? `${n} ${n === 1 ? "body" : "bodies"}: ${fill.bodies.slice(0, 6).map(k => page.state.bodies.find(b => b.key === k)?.name).join(", ")}${n > 6 ? "…" : ""}. Click one again to leave it out.` : "Click the bodies in the view. They stay where they are."),
      said(), acts(Object.assign(b("Do it", "", async () => {
        const made = await change("Filling the components", { act: fill.act, ...(into ? { component: fill.component } : {}), bodies: fill.bodies.map(key => ({ key })) });
        if (made) show(into && fill.component ? "one" : "list", into ? fill.component : 0);
      }, !n), { className: "primary" }), back())];
  }

  function paneMove() {
    const { act } = move, again = f => x => { f(x); attempt(); };
    return [el("h3", { textContent: act === "move" ? `Move ${move.name}` : `Place ${move.name} again` }),
      ...["X", "Y", "Z"].map((a, i) => page.field(`By ${a}`, move.by[i], again(x => { move.by[i] = x; }), i === 2 ? "In mm." : undefined)),
      ...(act === "move" ? [pick("Turn about", move.axis, [["X", "X"], ["Y", "Y"], ["Z", "Z"]], again(v => { move.axis = v; })), page.field("Angle", move.angle, again(x => { move.angle = x; }), "In degrees, about the axis through the origin.")] : []),
      said(), acts(b(act === "move" ? "Move" : "Place", "", async () => {
        if (bad()) { why = "Give how far as numbers."; return page.redraw(); }
        const text = moved();
        page.preview();
        if (await change(act === "move" ? "Moving it" : "Placing it", text)) show("one");
      }), back())];
  }

  const me = {
    icons: { components: '<rect x="3.5" y="3.5" width="7" height="7" rx="1"/><rect x="13.5" y="3.5" width="7" height="7" rx="1"/><rect x="8.5" y="13.5" width="7" height="7" rx="1"/>' },
    menu: { title: "Assembly", icon: "components", items: () => [
      ["components", "Components", "Their names, places and bodies", () => show("list", 0)],
      ["components", "New component", "Empty, in the one that is worked on", () => create(all.active.component)],
      ["components", "Components from bodies", "Each body gets one of its own", () => { chosen = 0; begin("from_bodies"); }],
    ] },
    render: () => (mode === "one" && comp(chosen) ? paneOne() : mode === "fill" && fill ? paneFill() : mode === "move" && move ? paneMove() : paneList()),
    click(hit) {
      if (mode !== "fill" || hit.body == null) return;
      const key = page.state.bodies[hit.body].key, at = fill.bodies.indexOf(key);
      at < 0 ? fill.bodies.push(key) : fill.bodies.splice(at, 1);
      page.redraw();
    },
    closed() { mode = "list"; fill = move = null; why = ""; },
    changed(opened) { if (opened) { chosen = 0; mode = "list"; } if (page.state?.components.length || all.components.length) read(); },
    /** What is worked on, where it is not the design itself. */
    tree: () => (all.active.component ? [el("div", { className: "row on", style: "padding-left:8px", title: "New steps and sketches go into it. Click for its panel.", onclick: () => show("one", all.active.component) }, el("span", { className: "name", textContent: `Working on ${name(all.active.component)}` }), el("button", { title: "Work on the design itself", textContent: "×", onclick: e => { e.stopPropagation(); work(0); } }))] : []),
  };
  return me;
};
