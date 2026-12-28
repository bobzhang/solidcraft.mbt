// What the parts of an assembly weigh, and a mass given by hand. The engine's side is
// demo/engine/weighing.mbt.

export default page => {
  const { el } = page;
  // `of`: null for the list of all parts, else the component looked at (0: the design itself).
  let on = false, of = null, found = null, why = "", told = "", waits = 0, mass = "", centre = "";
  const p = (textContent, className = "dim") => el("p", { className, textContent });
  const acts = (...nodes) => el("div", { className: "acts" }, ...nodes);
  const b = (text, title, act) => Object.assign(page.button(text, act), { title });
  const num = (x, digits) => (x ?? 0).toLocaleString("en-US", { maximumFractionDigits: digits });
  const weight = g => (Math.abs(g) >= 1000 ? `${+(g / 1000).toPrecision(6)} kg` : `${+g.toPrecision(6)} g`);
  const size = () => page.state.unitSize || 1, unit = () => page.state.units || "mm";
  const at = v => v.map(x => +(x / size()).toFixed(3)).join(", ") + " " + unit();
  const facts = rows => el("dl", { className: "facts" }, ...rows.flatMap(([k, v]) => [el("dt", { textContent: k }), el("dd", { textContent: v })]));
  const numbers = text => text.split(/[;\s]+/).filter(Boolean).map(t => Number(t.replace(/,$/, "").replace(",", ".")));

  async function read() {
    const mine = ++waits, state = page.state;
    found = null; why = "";
    page.redraw();
    let got;
    try { got = await page.call("inspect", JSON.stringify(of === null ? { command: "assembly_mass" } : { command: "part_properties", component: of })); } catch (e) { got = { error: e.message }; }
    if (mine !== waits || state !== page.state || !on) return;
    if (got.error) why = got.error; else found = got;
    mass = found?.override ? String(found.override.mass) : ""; centre = found?.override?.com ? found.override.com.join("  ") : "";
    page.redraw();
  }
  const open = id => { on = true; of = id; told = ""; found = null; page.open(me); read(); };
  async function give(text, said) {
    try { await page.change("Changing the mass", "component", JSON.stringify({ act: "override", component: of, ...text })); told = said; } catch (e) { why = e.message; page.redraw(); }
  }
  const left = f => (f.skipped?.length ? [el("div", { className: "warn", id: "weights-left" }, p("Left out:"), el("ul", {}, ...f.skipped.slice(0, 20).map(s => el("li", { textContent: typeof s === "string" ? s : `${s.name || s.body}: ${s.why}` }))))] : []);

  function paneAll() {
    const f = found, parts = f.parts.filter(x => x.mass), total = f.groups.reduce((sum, g) => sum + (g.mass?.mass || 0), 0), held = f.groups.filter(g => g.mass?.mass).length;
    return [
      facts([["Parts", num(parts.length, 0)], ...(f.groups.length ? [["Together", weight(total)], ...(held < parts.length ? [["Held together in", `${num(held, 0)} ${held === 1 ? "group" : "groups"}`]] : [])] : [])]),
      ...(f.ungrouped ? [p(f.ungrouped)] : []), ...left(f),
      el("ul", { className: "list" }, ...parts.slice(0, 300).map(x => el("li", {}, el("button", { className: "link", textContent: `${x.name}: ${weight(x.mass.mass)}`, title: "Its weight and size", onclick: () => open(x.component) }), ...(x.fixed ? [el("span", { className: "dim", textContent: " · fixed" })] : [])))),
      ...(parts.length > 300 ? [p(`And ${parts.length - 300} more.`)] : []),
    ];
  }
  function paneOne() {
    const f = found, m = f.principal_moments, box = f.min && f.max && f.max.map((x, i) => +((x - f.min[i]) / size()).toFixed(3));
    return [
      facts([["Mass", weight(f.mass)], ["Volume", page.volume(f.volume)], ["Area", page.area(f.area)], ...(f.center ? [["Centre", at(f.center)]] : []), ...(box ? [["Size", box.join(" × ") + " " + unit()]] : []),
        ["Bodies", num(f.bodies.length, 0)], ["Faces, edges, corners", [f.faces, f.edges, f.vertices].map(n => num(n, 0)).join(", ")], ...(m ? [["Main moments", m.map(x => num(x, 0)).join(", ") + " g·mm²"]] : [])]),
      ...(f.open ? [p(`${f.open} open ${f.open === 1 ? "body has" : "bodies have"} no mass.`)] : []), ...left(f),
      ...(of ? [
        el("h4", { textContent: "A mass given by hand" }), p("For exports to robot simulators, in place of what is worked out here."),
        page.field("Mass in kg", mass, x => { mass = x; }), page.field("Its centre, in mm", centre, x => { centre = x; }, "Three numbers with spaces between; empty: the one worked out."),
        acts(b("Keep this mass", "", () => { const [kg, ...more] = numbers(mass), com = numbers(centre); if (!Number.isFinite(kg) || more.length || (com.length && (com.length !== 3 || !com.every(Number.isFinite)))) { why = "Give the mass as a number, and the centre as three."; return page.redraw(); } give({ mass: kg, ...(com.length ? { com } : {}) }, "It is kept with the design."); }),
          ...(f.override ? [b("Take it away", "The mass is worked out again", () => give({}, "It is worked out again."))] : [])),
      ] : []),
    ];
  }

  const me = {
    name: "weights", of: open,
    menu: { title: "Inspect", icon: "measure", items: () => [["measure", "Assembly mass", "What each part weighs, and the parts that move as one", () => open(null)]] },
    changed: opened => { if (opened) of = null; if (on) read(); },
    closed: () => { on = false; waits++; },
    render: () => [
      el("h3", { textContent: of === null ? "Assembly mass" : page.part("components").called(of) }),
      ...(found ? (of === null ? paneAll() : paneOne()) : why ? [] : [p("Weighing…")]),
      ...(told ? [el("p", { role: "status", textContent: told })] : []), el("p", { className: "bad", id: "weights-why", role: "alert", textContent: why }),
      el("div", { className: "end" }, ...(of === null ? [] : [b("All parts", "What each part weighs", () => open(null))]), b("Close", "", () => page.close())),
    ],
  };
  return me;
};
