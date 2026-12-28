// The design at several sets of values of its parameters, side by side. The engine's side is demo/engine/sweeps.mbt.
const MOST = 12;
export default page => {
  const { el } = page;
  let names = [], variants = [], found = null, why = "", busy = false, turn = 0, on = false, second = null;
  const p = (text, className = "dim") => el("p", { className, textContent: text.replace(/`([^`]*)`/g, "\u201c$1\u201d") });
  const plural = (n, one, many = one + "s") => `${n} ${n === 1 ? one : many}`, weight = g => (Math.abs(g) >= 1000 ? `${+(g / 1000).toPrecision(5)} kg` : `${+g.toPrecision(5)} g`);
  const parameters = () => (page.state.params || []).filter(q => q.value != null && !q.error).sort((a, b) => b.user - a.user);
  const stale = () => { turn++; second?.end(); second = null; busy = false; found = null; why = ""; };
  const add = () => variants.push({ name: `Variant ${variants.length + 1}`, set: {} });
  /** What a variant changes: only the fields that say something. */
  const sets = v => Object.fromEntries(names.filter(n => v.set[n]?.trim()).map(n => [n, v.set[n].trim()]));
  async function compare() {
    stale();
    const mine = turn, list = variants.map((v, i) => ({ name: v.name.trim() || `Variant ${i + 1}`, set: sets(v) }));
    if (!list.some(v => Object.keys(v.set).length)) { why = "Give at least one variant a value of its own."; return page.redraw(); }
    busy = true; page.redraw();
    try {
      const h = (second = page.helper());
      let answer; try { await h.design("drawing_design"); answer = await h.call("inspect", JSON.stringify({ command: "parameter_variants", variants: list })); } finally { h.end(); if (second === h) second = null; }
      if (mine !== turn || !on) return;
      if (answer.error) why = answer.error; else found = answer;
    } catch (e) { if (mine !== turn) return; why = e.message; }
    busy = false; page.redraw();
  }
  const off = (x, base) => (base && Math.abs(x / base - 1) > 5e-5 ? ` (${x > base ? "+" : "\u2212"}${Math.abs((x / base - 1) * 100).toFixed(1)} %)` : "");
  const sizes = (s, base) => p(`${plural(s.bodies, "body", "bodies")}${s.sheets ? `, ${plural(s.sheets, "surface")}` : ""} · ${page.volume(s.volume)}${base ? off(s.volume, base.volume) : ""} · ${weight(s.mass)}${s.unmeasured.length ? `, without ${s.unmeasured.map(u => u.name).join(", ")}` : ""}`);
  const wrong = f => `${f.name}: ${f.why || (f.degrees != null ? `turned by ${+f.degrees.toPrecision(3)}°` : f.kind)}`;
  /** What came of a variant. */
  const told = r => r.error ? [p(r.error, "bad")] : [...(r.sizes ? [sizes(r.sizes, found.baseline)] : []), ...r.faults.slice(0, 6).map(f => p(wrong(f), "bad")), ...(r.faults.length > 6 ? [p(`and ${r.faults.length - 6} more`)] : []), ...(r.unsure.length ? [p(`This port can't tell everything: ${r.unsure.slice(0, 4).map(u => `${u.name}: ${u.why}`).join("; ")}`, "warn")] : []), ...(r.ok ? [p(r.unsure.length ? "Nothing goes wrong as far as can be told." : "The design holds.", r.unsure.length ? "warn" : "good")] : [])];
  const field = (id, label, value, set, hint = "") => el("div", { className: "field" }, el("label", { htmlFor: id, textContent: label }), el("input", { type: "text", id, value, placeholder: hint, spellcheck: false, onchange: e => { set(e.target.value); const had = found || busy || why; stale(); if (had) page.redraw(); } }));
  const me = {
    name: "variants",
    menu: { title: "Inspect", icon: "measure", items: () => (page.state?.params?.length ? [["measure", "Compare variants", "The design at several sets of values, side by side", open]] : []) },
    changed: opened => { stale(); if (opened) { names = []; variants = []; } else names = names.filter(n => parameters().some(q => q.name === n)); },
    closed: () => { stale(); on = false; },
    render: () => {
      const all = parameters(), rest = all.filter(q => !names.includes(q.name));
      if (!all.length) return [el("h3", { textContent: "Compare variants" }), p("This design has no parameters."), el("div", { className: "end" }, page.button("Close", () => page.close()))];
      if (!names.length) names = [all[0].name];
      if (!variants.length) { add(); add(); }
      const more = el("select", { id: "variants-more", onchange: () => { if (more.value) names.push(more.value); stale(); page.redraw(); } }, el("option", { value: "", textContent: "Choose…" }), ...rest.map(q => el("option", { value: q.name, textContent: q.name })));
      return [
        el("h3", { textContent: "Compare variants" }), p("The design that is open stays as it is. An empty field leaves a parameter as it is."),
        ...(found ? [el("h4", { textContent: "As it is" }), sizes(found.baseline)] : []),
        ...variants.flatMap((v, i) => [
          el("h4", { textContent: v.name.trim() || `Variant ${i + 1}` }), field(`variants-name-${i}`, "Name", v.name, x => { v.name = x; }),
          ...names.map((n, k) => field(`variants-${i}-${k}`, n, v.set[n] || "", x => { v.set[n] = x; }, `now ${all.find(q => q.name === n)?.expression ?? ""}`)),
          ...(found ? told(found.results[i]) : []),
          el("div", { className: "acts" }, ...(found?.results[i].ok && Object.keys(sets(v)).length ? [page.button("Take these values", () => page.change("Changing the parameters", "set_all", JSON.stringify(sets(v))).catch(e => { why = e.message; page.redraw(); }))] : []), ...(variants.length > 1 ? [page.button("Remove", () => { variants.splice(i, 1); stale(); page.redraw(); })] : [])),
        ]),
        ...(variants.length < MOST ? [el("div", { className: "acts" }, page.button("Add a variant", () => { add(); stale(); page.redraw(); }))] : []),
        ...(rest.length ? [el("div", { className: "field" }, el("label", { htmlFor: "variants-more", textContent: "One more parameter" }), more)] : []),
        ...(names.length > 1 ? [el("div", { className: "acts" }, page.button(`Without ${names.at(-1)}`, () => { names.pop(); stale(); page.redraw(); }))] : []),
        ...(busy ? [el("p", { role: "status", textContent: "Working it out…" }), page.button("Stop", () => { stale(); why = "Stopped."; page.redraw(); })] : []),
        el("p", { className: "bad", id: "variants-why", role: "alert", textContent: why.replace(/`([^`]*)`/g, "\u201c$1\u201d") }),
        el("div", { className: "end" }, page.button("Close", () => page.close()), ...(busy ? [] : [page.button("Compare", compare, true)])),
      ];
    },
  };
  function open() { page.open(me); on = true; page.redraw(); }
  return me;
};
