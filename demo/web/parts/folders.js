// Groups of bodies in the browser: made, named, filled and taken apart here; app.js lists them in the
// tree. The engine's side is demo/engine/folders.mbt.
const BLUE = [76, 127, 203];

export default page => {
  const { el } = page;
  // `at` is the group looked at; null while bodies are chosen for one.
  let on = false, at = null, chosen = [], name = "", why = "", told = "";
  const all = () => page.state?.folders?.groups || [], group = id => all().find(g => g.id === id);
  const own = b => (b.path && b.key.endsWith("@" + b.path.join("/")) ? b.key.slice(0, -b.path.join("/").length - 1) : b.key);
  const index = key => page.state.bodies.findIndex(b => own(b) === key), title = key => page.state.bodies[index(key)]?.name || key;
  const inside = id => (group(id)?.entries || []).flatMap(e => (typeof e === "number" ? inside(e) : [e]));
  const p = (textContent, className = "dim") => el("p", { className, textContent });
  function show() {
    const keys = new Set(at == null ? chosen : inside(at));
    page.mark({ tints: page.state.bodies.map((b, i) => [b, i]).filter(([b, i]) => keys.has(own(b)) && page.view?.meshes.has(i)).map(([, body]) => ({ body, faces: new Set(page.view.meshes.get(body).faces), color: BLUE })) });
  }
  async function change(what, asked, said) {
    why = told = "";
    try { await page.change(what, "body_folder", JSON.stringify(asked)); told = said; return true; } catch (e) { why = e.message; return false; } finally { if (on) { show(); page.redraw(); } }
  }
  /** One place up or down in the list of the browser, a body or a group. */
  const order = e => [["Up", -1], ["Down", 1]].map(([text, by]) => Object.assign(page.button(text, () => change("Changing the order", { do: "order", by, ...(typeof e === "number" ? { groups: [e] } : { bodies: [index(e)] }) }, "")), { title: "In the browser's list" }));
  const look = id => { at = id; name = group(id)?.name || ""; chosen = []; why = told = ""; show(); page.redraw(); };
  const path = g => (g.parent && group(g.parent) ? path(group(g.parent)) + " / " : "") + g.name;
  const of = g => (g.component ? page.state.components.find(c => c.id === g.component)?.name : "");
  function into(label, take, except) {
    const list = all().filter(g => g.id !== except), x = el("select", { id: "folders-into" }, ...list.map(g => el("option", { value: g.id, textContent: path(g) + (of(g) ? `, in ${of(g)}` : "") })), el("option", { value: 0, textContent: "No group" }));
    return el("div", { className: "field" }, el("label", { htmlFor: "folders-into", textContent: label }), x, page.button("Move", () => take(+x.value)));
  }
  const me = {
    name: "folders",
    menu: { title: "Assembly", icon: "components", items: () => [["folder", "Body groups", "Folders for the bodies in the browser", () => me.show()]] },
    /** Open it, at a group. */
    show(id = null) { on = true; page.open(me); look(id); },
    changed: opened => { if (opened) { at = null; chosen = []; name = ""; } if (at != null && !group(at)) at = null; chosen = chosen.filter(k => index(k) >= 0); if (on) { show(); page.redraw(); } },
    closed: () => { on = false; at = null; chosen = []; },
    back: () => { if (at != null) look(null); else page.close(); },
    bodies: () => true,
    click: hit => {
      const b = page.state.bodies[hit.body];
      if (!b) return;
      const key = own(b);
      if (at != null) { const g = group(at), out = g.entries.includes(key); return void change(out ? "Taking the body out" : "Putting the body in", { do: "move", bodies: [hit.body], group: out ? g.parent : g.id }, out ? `${b.name} is out.` : `${b.name} is in.`); }
      const k = chosen.indexOf(key);
      if (k >= 0) chosen.splice(k, 1); else chosen.push(key);
      why = told = ""; show(); page.redraw();
    },
    render: () => {
      const g = at != null && group(at), said = [...(told ? [el("p", { role: "status", textContent: told })] : []), el("p", { className: "bad", id: "folders-why", role: "alert", textContent: why })];
      if (g) {
        const list = g.entries.map(e => (typeof e === "number" ? el("li", {}, page.button(group(e).name, () => look(e)), ...order(e)) : el("li", {}, title(e) + " ", ...order(e))));
        return [
          el("h3", { textContent: g.name }), p("Click a body to put it in or take it out."),
          page.field("Name", name, x => { name = x; }), el("div", { className: "acts" }, page.button("Rename", () => change("Renaming the group", { do: "rename", group: g.id, name }, "Renamed.")), page.button("Ungroup", async () => { if (await change("Taking the group apart", { do: "ungroup", group: g.id }, `${g.name} is taken apart; its bodies stay.`)) { at = null; show(); page.redraw(); } })),
          list.length ? el("ul", { className: "list" }, ...list) : p("Nothing in it yet."),
          el("div", { className: "acts" }, p("The group in the list:"), ...order(g.id)), into("Move the group into", to => change("Moving the group", { do: "move", groups: [g.id], group: to }, "Moved."), g.id),
          ...said, el("div", { className: "end" }, page.button("All groups", () => look(null)), page.button("Close", () => page.close())),
        ];
      }
      return [
        el("h3", { textContent: "Body groups" }), p(chosen.length ? `Chosen: ${chosen.map(title).join(", ")}.` : "Click the bodies that belong together."), ...(chosen.length === 1 ? [el("div", { className: "acts" }, p("In the list:"), ...order(chosen[0]))] : []),
        page.field("Name", name, x => { name = x; }, "Left empty: Group and a number."),
        el("div", { className: "acts" }, page.button("Make a group", async () => { if (await change("Making the group", { do: "create", bodies: chosen.map(index), name }, "The group is made.")) { chosen = []; name = ""; show(); page.redraw(); } })),
        ...(chosen.length && all().length ? [into("Or move them into", to => change("Moving the bodies", { do: "move", bodies: chosen.map(index), group: to }, "Moved.").then(y => { if (y) { chosen = []; show(); page.redraw(); } }))] : []),
        ...(all().length ? [el("ul", { className: "list" }, ...all().map(x => el("li", {}, el("button", { className: "link", textContent: path(x), onclick: () => look(x.id) }), el("span", { className: "dim", textContent: ` ${inside(x.id).length} ${inside(x.id).length === 1 ? "body" : "bodies"}${of(x) ? ", in " + of(x) : ""}` }))))] : []),
        ...said, el("div", { className: "end" }, page.button("Close", () => page.close())),
      ];
    },
  };
  return me;
};
