// Bodies, faces and edges kept under a name in the design. The engine's side is
// demo/engine/chosen_sets.mbt; tools keep what they have picked and take it from here (app.js).

export default page => {
  const { el } = page;
  let open = false, one = null, name = "", why = "", told = "";

  async function read() {
    const of = page.state;
    let now = [];
    if (of) try { const got = await page.call("chosen_sets"); if (got.error) why = got.error; else now = got.sets; } catch (e) { why = e.message; }
    if (of !== page.state) return;
    me.sets = now;
    if (!now.some(s => s.name === one)) one = null;
    if (open) { light(); page.redraw(); }
  }
  async function change(what, asked, said) {
    why = told = "";
    try { await page.change(what, "chosen_set", JSON.stringify(asked)); told = said; page.redraw(); return true; } catch (e) { why = e.message; page.redraw(); return false; }
  }
  const set = () => me.sets.find(s => s.name === one);
  /** Show in the picture what the chosen set holds. */
  function light() {
    const items = set()?.items || [], bodies = new Set(items.filter(i => i.type === "body").map(i => i.body)), faces = items.filter(i => i.type === "face");
    page.mark({ edges: items.filter(i => i.type === "edge").map(i => [i.body, i.edge]) });
    page.colour(bodies.size ? b => bodies.has(page.state.bodies.indexOf(b)) ? [232, 163, 61] : [190, 194, 200] : null);
    page.view?.setPicked(faces.at(-1)?.body ?? null, faces.at(-1)?.face);
  }
  const b = (text, act, title = "", off = false) => Object.assign(page.button(text, act), { title, disabled: off });
  const acts = (...nodes) => el("div", { className: "acts" }, ...nodes);
  const count = s => ["body", "face", "edge"].map(t => [s.items.filter(i => i.type === t).length, t]).filter(([n]) => n).map(([n, t]) => `${n} ${n === 1 ? t : t === "body" ? "bodies" : t + "s"}`).join(", ") || "nothing";
  const use = kind => { const items = set().items; page.tool(kind); page.give(items); };
  function about(s) {
    const edges = s.items.some(i => i.type === "edge"), bodies = s.items.some(i => i.type === "body");
    return [
      el("h4", { textContent: s.name }), el("p", { textContent: `It holds ${count(s)}.` }),
      ...(s.lost ? [el("p", { className: "dim", id: "chosen-lost", textContent: `${s.lost} more ${s.lost === 1 ? "is" : "are"} not found any more, or can't be shown here.` })] : []),
      ...(edges ? [acts(b("Fillet them", () => use("fillet")), b("Chamfer them", () => use("chamfer")))] : []),
      ...(bodies ? [acts(b("Move them", () => use("move")), b("Combine them", () => use("combine")))] : []),
      page.field("New name", name, x => { name = x; }),
      acts(b("Rename", async () => { const to = name; if (await change("Renaming the selection", { do: "rename", set: s.name, name: to }, `It is ${to} now.`)) { one = to; name = ""; } }), b("Delete", () => change("Deleting the selection", { do: "delete", set: s.name }, "Deleted. What it held stays."), "What it holds stays in the design")),
    ];
  }

  const me = {
    name: "chosen", sets: [],
    menu: { title: "Details", icon: "params", items: () => [["select", "Kept selections", "Bodies and edges kept under a name, to choose them again", () => { open = true; one = null; name = why = told = ""; page.open(me); read(); }]] },
    changed: opened => { if (opened) { one = null; name = ""; } read(); },
    closed: () => { open = false; one = null; page.colour(null); page.view?.setPicked(null); },
    render: () => [
      el("h3", { textContent: "Kept selections" }),
      ...(me.sets.length ? [el("ul", { className: "list" }, ...me.sets.map(s => el("li", {}, Object.assign(el("button", { className: "link", textContent: s.name, title: "Show what it holds", onclick: () => { one = s.name; name = why = told = ""; light(); page.redraw(); } }), { ariaPressed: String(s.name === one) }))))]
        : [el("p", { className: "dim", textContent: "None yet. Pick several edges for a fillet, or several bodies for a tool that takes them, and choose Keep these." })]),
      ...(set() ? about(set()) : []),
      ...(told ? [el("p", { role: "status", textContent: told })] : []), el("p", { className: "bad", id: "chosen-why", role: "alert", textContent: why }),
      el("div", { className: "end" }, b("Close", () => page.close())),
    ],
  };
  return me;
};
