// Whether the assembly stands: the places it stands on, its centre of mass, and how far it can lean.
// The engine's side is demo/engine/standing.mbt; SolidCraft has it as a command for agents only.
const GREEN = [70, 170, 90], RED = [214, 69, 69], BLUE = [58, 136, 238], MOST = 16;

export default page => {
  const { el } = page;
  let on = false, feet = [], load = null, mass = "", taking = "foot", studies = [], study = "", found = null, why = "", turn = 0;
  const p = (textContent, className = "dim", id = "") => el("p", { className, id, textContent });
  const facts = pairs => el("dl", { className: "facts" }, ...pairs.flatMap(([k, v]) => [el("dt", { textContent: k }), el("dd", { textContent: v })]));
  const size = () => page.state?.unitSize || 1, at = x => x.map(v => +(v / size()).toFixed(2)).join(", ") + ` ${page.state.units}`, near = x => page.length(+x.toPrecision(5)), kg = x => (x < 1 ? `${+(x * 1000).toPrecision(4)} g` : `${+x.toPrecision(5)} kg`);
  const part = b => b?.path?.at(-1);

  async function ask() {
    const mine = ++turn;
    found = null; why = "";
    if (feet.length < 2) { show(); return page.redraw(); }
    try {
      const ask = { contacts: feet.map(({ at, occurrence }) => ({ at, ...(occurrence ? { occurrence } : {}) })) };
      if (load || mass.trim()) {
        const kg = Number(mass.trim().replace(",", "."));
        if (!(kg > 0)) throw new Error("The load is a number of kg above 0.");
        if (!load) throw new Error("Click where the load is.");
        ask.payload = { mass_kg: kg, at: load.at, ...(load.occurrence ? { occurrence: load.occurrence } : {}) };
      }
      if (study) ask.study = +study;
      const got = await page.call("stability", JSON.stringify(ask));
      if (mine !== turn || !on) return;
      if (got.error) why = got.error; else found = got;
    } catch (e) { if (mine !== turn) return; why = e.message; }
    show(); page.redraw();
  }
  function show() {
    const lines = [], spots = [...feet.map((f, i) => ({ at: f.at, text: String(i + 1) })), ...(load ? [{ at: load.at, text: "Load" }] : [])];
    const line = (points, color) => lines.push({ body: 0, points, color, width: 2.5, over: true });
    if (found) {
      const low = Math.min(...feet.map(f => f.at[2])), on = ([x, y]) => [x, y, low], c = found.centre, corners = found.polygon.map(on), color = found.stable ? GREEN : RED;
      corners.forEach((a, i) => { if (corners.length > 2 || i) line([a, corners[(i + 1) % corners.length]], color); });
      line([c, [c[0], c[1], low]], color);
      if (found.tip) line([on(found.tip.from), on(found.tip.to)], BLUE);
      spots.push({ at: c, text: "Centre of mass" });
    }
    page.mark({ lines, spots });
  }
  /** The margin along the steps of the study: below the line it tips. */
  function chart(all) {
    const svg = "http://www.w3.org/2000/svg", g = document.createElementNS(svg, "svg"), least = Math.min(0, ...all.map(x => x[1])), most = Math.max(0, ...all.map(x => x[1])), span = most - least || 1, first = all[0][0], wide = all.at(-1)[0] - first || 1;
    const x = v => 5 + ((v - first) / wide) * 230, y = v => 95 - ((v - least) / span) * 85;
    g.setAttribute("viewBox", "0 0 240 100"); g.setAttribute("role", "img"); g.setAttribute("aria-label", "The margin along the study"); g.style.cssText = "width:100%;height:auto";
    for (const [d, css] of [[`M5 ${y(0)}H235`, "stroke:var(--dim);stroke-dasharray:3 3"], ["M" + all.map(v => `${x(v[0]).toFixed(1)} ${y(v[1]).toFixed(1)}`).join("L"), "stroke:var(--accent);stroke-width:2"]]) { const one = document.createElementNS(svg, "path"); one.setAttribute("d", d); one.style.cssText = "fill:none;" + css; g.append(one); }
    return g;
  }
  function said(f) {
    const falls = f.samples.filter(x => !x[2]), worst = f.samples.length ? f.samples.reduce((a, b) => (b[1] < a[1] ? b : a)) : null;
    return [
      p(f.stable ? "It stands." : "It tips over.", f.stable ? "good" : "bad", "stands-said"),
      facts([["Weighs", kg(f.mass)], ["Centre of mass", at(f.centre)], [f.margin < 0 ? "Outside by" : "From the nearest edge", near(Math.abs(f.margin))], ...(f.tip ? [["Can be tilted by", `${+f.tip.angle.toFixed(1)}°`]] : [])]),
      ...(f.tip ? [p("Then it falls over the blue edge.")] : []),
      ...(worst ? [el("h4", { textContent: "Along the study" }), p(falls.length ? `It tips over at ${falls.length} of ${f.samples.length} places looked at, first at step ${+falls[0][0].toFixed(1)}.` : `It stands at all ${f.samples.length} places looked at. Nearest to the edge: ${near(worst[1])}, at step ${+worst[0].toFixed(1)}.`, falls.length ? "bad" : "good"), chart(f.samples)] : []),
      ...f.warnings.map(t => p(t, "warn")),
      ...(f.skipped.length ? [p(`Not weighed: ${f.skipped.slice(0, 6).map(x => `${x.body} (${x.why})`).join(", ")}${f.skipped.length > 6 ? ` and ${f.skipped.length - 6} more` : ""}.`, "warn")] : []),
    ];
  }
  const me = {
    name: "stands",
    menu: { title: "Assembly", icon: "components", items: () => (page.state?.bodies.some(b => b.path?.length) ? [["motion", "Stability", "Whether it stands on its feet, and how far it can lean", async () => { page.open(me); on = true; feet = []; load = null; mass = ""; study = ""; taking = "foot"; found = null; why = ""; page.mark({}); page.redraw(); const got = await page.call("studies").catch(() => []); if (!on) return; studies = Array.isArray(got) ? got : []; page.redraw(); }]] : []) },
    changed: opened => { if (!on) return; if (opened) return page.close(); page.call("studies").then(got => { studies = Array.isArray(got) ? got : []; if (!studies.some(s => String(s.id) === study)) study = ""; }, () => {}); feet = []; load = null; found = null; why = ""; page.mark({}); page.redraw(); },
    closed: () => { on = false; turn++; found = null; page.mark({}); },
    click: hit => {
      if (hit.body == null || !hit.point) return;
      const one = { at: hit.point, occurrence: part(page.state.bodies[hit.body]), name: hit.name };
      if (taking === "load") { load = one; taking = "foot"; } else if (feet.length < MOST) feet.push(one); else { why = `It can stand on ${MOST} places at most.`; return page.redraw(); }
      ask();
    },
    render: () => [
      el("h3", { textContent: "Stability" }), p(taking === "load" ? "Click where the load is." : "Turn it over and click the places it stands on, two or more. The ground is level, with Z up."),
      ...feet.map((f, i) => el("div", { className: "row", title: f.name }, el("span", { className: "name", textContent: `${i + 1}: ${at(f.at)}` }), el("button", { className: "second", style: "width:auto;padding:0 8px", textContent: "×", title: `Leave place ${i + 1} out`, ariaLabel: `Leave place ${i + 1} out`, onclick: () => { feet.splice(i, 1); ask(); } }))),
      el("div", { className: "field" }, el("label", { htmlFor: "stands-mass", textContent: "A load besides, in kg" }), el("input", { type: "text", id: "stands-mass", value: mass, spellcheck: false, onchange: e => { mass = e.target.value; if (!mass.trim()) load = null; else if (!load) taking = "load"; ask(); } })),
      ...(load ? [p(`The load is at ${at(load.at)}.`), page.button("Put the load elsewhere", () => { taking = "load"; page.redraw(); })] : []),
      ...(studies.length ? [el("div", { className: "field" }, el("label", { htmlFor: "stands-study", textContent: "Along a motion study" }), el("select", { id: "stands-study", onchange: e => { study = e.target.value; ask(); } }, ...[["", "As it stands now"], ...studies.map(s => [String(s.id), s.name])].map(([v, t]) => el("option", { value: v, textContent: t, selected: v === study }))))] : []),
      ...(found ? said(found) : []), p(why, "bad", "stands-why"),
      el("div", { className: "end" }, ...(feet.length ? [page.button("Start again", () => { feet = []; load = null; mass = ""; found = null; why = ""; page.mark({}); page.redraw(); })] : []), page.button("Close", () => page.close())),
    ],
  };
  return me;
};
