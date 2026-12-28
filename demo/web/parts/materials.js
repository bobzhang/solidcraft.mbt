// What the bodies are made of, and materials of the design's own. Their weight follows it, and
// their colour where they were given none. The engine's side is demo/engine/materials.mbt.
const BLUE = [76, 127, 203];

export default page => {
  const { el } = page;
  const none = { library: [], own: [], bodies: [], weightless: [] };
  let now = none, on = false, chosen = [], name = "", why = "", told = "", waits = 0;
  // The material being written: `of` is the one it changes, null a new one.
  let form = null;
  const index = n => page.state.bodies.findIndex(b => b.name === n), all = () => [...now.library, ...now.own];
  const hex = c => "#" + c.map(v => v.toString(16).padStart(2, "0")).join(""), parts = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16));
  const p = (textContent, className = "dim") => el("p", { className, textContent });
  const swatch = m => el("span", { style: `display:inline-block;flex:none;width:14px;height:14px;border-radius:3px;border:1px solid var(--line);background:${m?.color ? hex(m.color) : "transparent"}` });

  async function read() {
    const mine = ++waits;
    try {
      const got = await page.call("materials");
      if (mine !== waits) return;
      if (got.error) { why = got.error; now = none; } else now = got;
    } catch (e) { if (mine === waits) why = e.message; }
    if (on) { show(); page.redraw(); }
  }
  const show = () => page.mark({ tints: chosen.map(index).filter(i => i >= 0 && page.view?.meshes.has(i)).map(body => ({ body, faces: new Set(page.view.meshes.get(body).faces), color: BLUE })) });
  async function change(what, asked, said) {
    why = told = "";
    try { await page.change(what, "material", JSON.stringify(asked)); told = said; page.redraw(); return true; } catch (e) { why = e.message; page.redraw(); return false; }
  }
  /** Whether the chosen bodies count in the weight; one there only to be seen doesn't. */
  async function count(counted) {
    why = told = "";
    const bodies = chosen.map(index).filter(i => i >= 0).map(i => ({ key: page.state.bodies[i].key })), one = bodies.length === 1 ? chosen[0] : `${bodies.length} bodies`;
    try { await page.change("Changing the weight", "component", JSON.stringify({ act: "count_mass", bodies, counted })); told = `${one} ${counted ? (bodies.length === 1 ? "counts" : "count") + " in the weight" : (bodies.length === 1 ? "is" : "are") + " left out of the weight"} now.`; page.redraw(); } catch (e) { why = e.message; page.redraw(); }
  }
  async function assign(material, bodies = chosen) {
    const places = bodies.map(index).filter(i => i >= 0);
    if (!places.length) { why = "Click the bodies first."; return page.redraw(); }
    if (await change("Giving the material", { do: "assign", bodies: places, material }, `${places.length === 1 ? bodies[0] + " is" : places.length + " bodies are"} made of ${material} now.`)) { chosen = []; show(); page.redraw(); }
  }
  function select(id, label, value, first = []) {
    const x = el("select", { id }, ...first, el("optgroup", { label: "Library" }, ...now.library.map(m => el("option", { value: m.name, textContent: `${m.name}, ${m.density} g/cm³` }))), ...(now.own.length ? [el("optgroup", { label: "This design" }, ...now.own.map(m => el("option", { value: m.name, textContent: `${m.name}, ${m.density} g/cm³` })))] : []));
    x.value = value;
    return [el("div", { className: "field" }, el("label", { htmlFor: id, textContent: label }), x), x];
  }

  /** What is made of what: each material once, with its bodies. */
  function used() {
    const of = Map.groupBy(page.state.bodies.map((b, i) => [b.name, now.bodies[i]]).filter(([, m]) => m), ([, m]) => m);
    return [...of].sort((a, b) => b[1].length - a[1].length).map(([m, list]) => {
      const b = el("button", { className: "link", textContent: m, title: "Choose its bodies", onclick: () => { chosen = list.map(([n]) => n); name = m; show(); page.redraw(); } });
      return el("li", { style: "display:flex;gap:8px;align-items:center;flex-wrap:wrap" }, swatch(all().find(x => x.name === m)), b, el("span", { className: "dim", textContent: list.length > 3 ? `${list.length} bodies` : list.map(([n]) => n).join(", ") }));
    });
  }
  function written() {
    const typed = page.field("Name", form.name, x => { form.name = x; }), dense = page.field("Density, in g/cm³", form.density, x => { form.density = x; }, "Steel has 7.85, water 1.");
    const color = el("input", { type: "color", id: "materials-color", value: form.color || "#b0bac6", oninput: () => { form.color = color.value; form.colored = true; tick.checked = true; } }), tick = el("input", { type: "checkbox", id: "materials-colored", checked: form.colored, onchange: () => { form.colored = tick.checked; form.color ||= color.value; } });
    return [
      el("h4", { textContent: form.of ? `Change ${form.of}` : "New material" }), typed, dense,
      el("label", { style: "display:flex;gap:8px;align-items:center;margin:8px 0" }, tick, "Its bodies have this colour", color),
      el("div", { className: "acts" }, page.button("Keep it", async () => {
        const density = Number(form.density.replace(",", "."));
        if (!form.density.trim() || !(density > 0 && density <= 1000)) { why = "The density is a number above 0 and at most 1000, in g/cm³."; return page.redraw(); }
        const look = { color: form.colored ? parts(form.color || "#b0bac6") : null }, to = form.name.trim();
        // A look that wasn't touched stays as it is, with what else the file says of it.
        const same = form.of && form.colored === form.was.colored && form.color === form.was.color;
        const done = form.of ? await change("Changing the material", { do: "edit", material: form.of, name: to, density, ...(same ? {} : look) }, `${to} is changed.`) : await change("Making the material", { do: "create", name: to, density, ...look }, `${to} can be given to bodies now.`);
        if (done) { name = to; form = null; page.redraw(); }
      }), page.button("Leave it", () => { form = null; why = ""; page.redraw(); })),
    ];
  }
  function own() {
    return now.own.map(m => {
      const inUse = now.bodies.includes(m.name);
      return el("li", {}, el("div", { style: "display:flex;gap:8px;align-items:center" }, swatch(m), el("b", { textContent: m.name }), el("span", { className: "dim", textContent: `${m.density} g/cm³` })), el("div", { className: "acts" },
        page.button("Change", () => { const c = m.color ? hex(m.color) : ""; form = { of: m.name, name: m.name, density: String(m.density), color: c, colored: !!c, was: { color: c, colored: !!c } }; why = told = ""; page.redraw(); }),
        Object.assign(page.button("Delete", () => change("Deleting the material", { do: "delete", material: m.name, ...(inUse ? { replace: "Default" } : {}) }, `${m.name} is deleted.${inUse ? " Its bodies are made of the default material now." : ""}`)), { title: inUse ? "Its bodies become the default material" : "" })));
    });
  }
  const me = {
    name: "materials",
    menu: { title: "Details", icon: "params", items: () => [["shade", "Materials", "What bodies are made of: their weight and their colour", () => me.show()]] },
    /** Open it, with these bodies chosen. */
    show(bodies = []) { chosen = [...bodies]; why = told = ""; form = null; on = true; page.open(me); read(); },
    changed: opened => { if (opened) { chosen = []; form = null; name = why = told = ""; } else chosen = chosen.filter(n => index(n) >= 0); if (on) read(); },
    closed: () => { on = false; waits++; chosen = []; form = null; },
    bodies: () => true,
    click: hit => { if (hit.body == null) return; const k = chosen.indexOf(hit.name); if (k >= 0) chosen.splice(k, 1); else chosen.push(hit.name); why = told = ""; show(); page.redraw(); },
    render: () => {
      const [field, x] = select("materials-to", "Material", name || "Steel");
      x.onchange = () => { name = x.value; };
      return [
        el("h3", { textContent: "Materials" }),
        p(chosen.length ? `${chosen.length === 1 ? chosen[0] : chosen.length + " bodies"} chosen.` : "Click the bodies to give a material to."),
        field, el("div", { className: "acts" }, page.button("Give it to them", () => assign(x.value)), ...(chosen.length ? [page.button("Choose others", () => { chosen = []; show(); page.redraw(); })] : [page.button("Choose all bodies", () => { chosen = page.state.bodies.map(b => b.name); show(); page.redraw(); })])),
        ...(chosen.length ? [el("div", { className: "acts" }, ...(chosen.some(n => !now.weightless.includes(n)) ? [Object.assign(page.button("Leave out of the weight", () => count(false)), { title: "They are only there to be seen" })] : []), ...(chosen.some(n => now.weightless.includes(n)) ? [page.button("Count in the weight", () => count(true))] : []))] : []),
        ...(now.weightless.length ? [p(`Not in the weight: ${now.weightless.slice(0, 8).join(", ")}${now.weightless.length > 8 ? ` and ${now.weightless.length - 8} more` : ""}.`)] : []),
        ...(now.bodies.length ? [el("h4", { textContent: "In this design" }), el("ul", { className: "list" }, ...used())] : []),
        el("h4", { textContent: "The design's own" }), ...(now.own.length ? [el("ul", { className: "list" }, ...own())] : [p("None yet.")]),
        ...(form ? written() : [el("div", { className: "acts" }, page.button("New material", () => { form = { of: null, name: "", density: "", color: "", colored: false }; why = told = ""; page.redraw(); }))]),
        ...(told ? [el("p", { role: "status", textContent: told })] : []), el("p", { className: "bad", id: "materials-why", role: "alert", textContent: why }),
        el("div", { className: "end" }, page.button("Close", () => page.close())),
      ];
    },
  };
  return me;
};
