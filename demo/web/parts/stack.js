// How the tolerances of sizes in a row add up to a gap. The engine's side is demo/engine/fits.mbt.
const SPREADS = [["normal", "Most near the middle"], ["uniform", "Anywhere alike"], ["triangular", "In between"]];
export default page => {
  const { el } = page;
  const fresh = (name, size, sign) => ({ name, size, within: "0.1", sign, spread: "normal" });
  let sizes = [fresh("Hole", "", "1"), fresh("Part", "", "-1")], least = "0", found = null, why = "", turn = 0, on = false;
  let drawn = []; // the dimensions on the drawings: [key, words, source]
  const size = () => page.state.unitSize || 1, units = () => page.state.units || "mm", mm = x => page.length(x);
  const real = (text, what) => { const x = Number(text.replace(",", ".")); if (!text.trim() || !Number.isFinite(x)) throw new Error(`${what} is a number.`); return x * size(); };
  function one(s, i) {
    const name = s.name.trim() || `Size ${i + 1}`, parameter = (page.state.params || []).find(p => p.name === s.size.trim());
    const [plus, minus = plus] = s.within.split("/").map(t => t.trim().replace(/^[+\u2212-]/, ""));
    const more = real(plus, `The tolerance of ${name}`), less = real(minus, `The tolerance of ${name}`);
    if (more < 0 || less < 0) throw new Error(`The tolerance of ${name} is given as 0.1, or as 0.2/0.1 for more and less.`);
    if (s.from) {
      const source = drawn.find(d => d[0] === s.from)?.[2];
      if (!source) throw new Error(`${name}: its dimension is not on the drawing any more.`);
      return { name, drawing_dimension: source, plus: more, minus: -less, sign: +s.sign, distribution: s.spread };
    }
    return { name, ...(parameter ? { parameter: parameter.name } : { nominal: real(s.size, `${name}: its size, or the name of a parameter,`) }), plus: more, minus: -less, sign: +s.sign, distribution: s.spread };
  }
  async function work() {
    const mine = ++turn;
    found = null; why = "";
    try {
      const answer = await page.call("inspect", JSON.stringify({ command: "tolerance_stack", contributors: sizes.map(one), min_clearance: real(least, "The smallest gap") }));
      if (mine !== turn || !on) return;
      if (answer.error) why = answer.error; else found = answer;
    } catch (e) { if (mine !== turn) return; why = e.message; }
    page.redraw();
  }
  async function learn() {
    drawn = [];
    try {
      const { dimensions = [] } = await page.call("inspect", JSON.stringify({ command: "drawn_lengths" }));
      drawn = dimensions.filter(d => !d.error).flatMap(d => (d.members || [d.value]).map((value, i) => [[d.drawing, d.dimension, d.members ? i : ""].join("/"), `${d.drawing_name}: ${mm(value)}${d.members ? `, ${i + 1} of ${d.members.length}` : ""}`, { drawing: d.drawing, dimension: d.dimension, ...(d.members ? { member: i } : {}) }]));
    } catch { /* a design without drawings */ }
    if (on) page.redraw();
  }
  const stale = () => { turn++; if (found || why) { found = null; why = ""; page.redraw(); } };
  const box = (id, label, value, set) => el("div", { className: "field" }, el("label", { htmlFor: id, textContent: label }), el("input", { type: "text", id, value, spellcheck: false, onchange: e => { set(e.target.value); stale(); } }));
  const choose = (id, label, value, all, set) => { const x = el("select", { id, onchange: () => { set(x.value); stale(); } }, ...all.map(([v, t]) => el("option", { value: v, textContent: t }))); x.value = value; return el("div", { className: "field" }, el("label", { htmlFor: id, textContent: label }), x); };
  const p = (text, className = "dim") => el("p", { className, textContent: text.replace(/`([^`]*)`/g, "\u201c$1\u201d") });
  const facts = pairs => { const d = el("dl", { className: "facts" }); for (const [k, v] of pairs) d.append(el("dt", { textContent: k }), el("dd", { textContent: v })); return d; };
  const share = x => (x > 0 && x < 0.00005 ? "under 0.01 %" : `${+(x * 100).toFixed(2)} %`), span = r => `${mm(r.min)} to ${mm(r.max)}`;
  const me = {
    name: "stack",
    menu: { title: "Inspect", icon: "measure", items: () => [["measure", "Tolerance stack", "How the tolerances of sizes in a row add up to a gap", open]] },
    changed: opened => { if (opened) { sizes = [fresh("Hole", "", "1"), fresh("Part", "", "-1")]; least = "0"; } turn++; found = null; why = ""; if (on) learn(); },
    closed: () => { on = false; turn++; found = null; why = ""; },
    render: () => [
      el("h3", { textContent: "Tolerance stack" }), p("Sizes in a row, and the gap that is left. A size is a number or the name of a parameter."),
      ...sizes.flatMap((s, i) => [
        el("h4", { textContent: s.name || `Size ${i + 1}` }), box(`stack-name-${i}`, "Name", s.name, v => { s.name = v; }), ...(drawn.length ? [choose(`stack-from-${i}`, "Its size", s.from || "", [["", "As typed here"], ...drawn.map(([k, t]) => [k, t])], v => { s.from = v; page.redraw(); })] : []), ...(s.from ? [] : [box(`stack-size-${i}`, `Size, in ${units()}`, s.size, v => { s.size = v; })]), box(`stack-within-${i}`, "Tolerance: 0.1, or 0.2/0.1 for more and less", s.within, v => { s.within = v; }),
        choose(`stack-sign-${i}`, "In the row", s.sign, [["1", "Makes the gap larger"], ["-1", "Makes the gap smaller"]], v => { s.sign = v; }), choose(`stack-spread-${i}`, "How parts turn out", s.spread, SPREADS, v => { s.spread = v; }),
        ...(sizes.length > 1 ? [el("div", { className: "acts" }, page.button("Remove this size", () => { sizes.splice(i, 1); found = null; page.redraw(); }))] : []),
      ]),
      el("div", { className: "acts" }, page.button("Add a size", () => { sizes.push(fresh("", "", "-1")); found = null; page.redraw(); })),
      box("stack-least", `Smallest gap allowed, in ${units()}`, least, v => { least = v; }),
      ...(found ? [
        p(found.worst_case.binds ? (found.rss.binds ? "The gap can become too small." : "The gap is large enough for nearly all parts, but not at the worst.") : "The gap is large enough even at the worst.", found.rss.binds ? "bad" : found.worst_case.binds ? "warn" : "good"),
        facts([["The gap", mm(found.nominal)], ["At the worst", span(found.worst_case)], [`Nearly always (${found.rss.sigma_multiplier} sigma)`, span(found.rss)], ["Too small", share(found.rss.p_bind_analytical)], [`Tried ${found.monte_carlo.trials.toLocaleString("en")} times`, `${mm(found.monte_carlo.min)} to ${mm(found.monte_carlo.max)}, ${found.monte_carlo.bind_count.toLocaleString("en")} too small`]]),
      ] : []),
      el("p", { className: "bad", id: "stack-why", role: "alert", textContent: why }),
      el("div", { className: "end" }, page.button("Close", () => page.close()), page.button("Work it out", work, true)),
    ],
  };
  function open() { on = true; page.open(me); on = true; learn(); page.redraw(); }
  return me;
};
