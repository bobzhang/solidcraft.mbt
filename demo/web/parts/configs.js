// The configurations of the design: variants with values of their own, and the rules that go with them.
// The engine's side is demo/engine/configs.mbt.
export default page => {
  const { el } = page;
  const none = () => ({ columns: [], rows: [], rules: [], materials: [], matches: false });
  let all = none(), places = [], folders = [], mode = "rows", why = "", told = "", fails = {}, vary = null, rule = null, on = false;
  const active = () => all.rows.find(r => r.name === all.active);
  const steps = () => page.state.features.filter(f => f.id != null);
  const step = id => steps().find(f => f.id === id)?.name || `step ${id}`;
  const list = (l, most = 6) => l.slice(0, most).join(", ") + (l.length > most ? "…" : "");

  async function read() {
    const of = page.state;
    let now = {}, parts = {}, bars = [];
    if (of) try { [now, parts, bars] = await Promise.all([page.call("configurations"), page.call("components"), page.call("folders")]); } catch (e) { why = e.message; }
    if (of !== page.state) return;
    all = { ...none(), ...now }; places = parts.occurrences || []; folders = Array.isArray(bars) ? bars : [];
    if (now.error) why = now.error;
    page.redraw();
  }
  async function change(what, change) {
    told = "";
    try { const made = (await page.change(what, "configure", JSON.stringify(change))) || {}; why = ""; return made; } catch (e) { why = e.message; page.redraw(); return null; }
  }
  /** After the design took a row's values: which steps fail now, and which rules did something. */
  function tell(done) {
    if (!done) return;
    told = [done.failing?.length ? `${done.failing.length === 1 ? "A step fails" : `${done.failing.length} steps fail`} in it: ${list(done.failing, 3)}` : "", done.rules?.length ? `Rules at work: ${list(done.rules)}.` : ""].filter(Boolean).join(" ");
    page.redraw();
  }
  const show = to => { mode = to; why = told = ""; page.open(me); if (!on) { on = true; read(); } page.redraw(); };
  const activate = async row => tell(await change(`Switching to ${row.name}`, { act: "activate", row: row.id }));
  const give = async (key, text) => { const row = active(); if (row) tell(await change("Changing the value", { act: "row", row: row.id, values: { [key]: text }, activate: true })); };

  const p = (textContent, className = "dim") => el("p", { className, textContent });
  const said = () => [...(told ? [p(told, "")] : []), el("p", { className: "bad", id: "configs-why", textContent: why })];
  const acts = (...nodes) => el("div", { className: "acts" }, ...nodes);
  const b = (text, title, act, off) => Object.assign(page.button(text, act), { title, disabled: !!off });
  const pick = (label, value, options, given) => {
    const x = el("select", { id: "configs-" + label.toLowerCase().replace(/\W+/g, "-"), onchange: () => given(x.value) }, ...options.map(([v, t]) => el("option", { value: v, textContent: t })));
    x.value = value;
    return el("div", { className: "field" }, el("label", { htmlFor: x.id, textContent: label }), x);
  };
  const hex = ([r, g, b]) => "#" + [r, g, b].map(x => Math.round(x).toString(16).padStart(2, "0")).join("");

  /** What a column is for, in the words of the page. */
  function title({ target: t, label }) {
    if (t.param != null) return t.param;
    if (t.suppress != null) return `${step(t.suppress)} suppressed`;
    if (t.suppress_folder != null) return `Folder ${folders.find(f => f.id === t.suppress_folder)?.name || t.suppress_folder} suppressed`;
    if (t.suppress_occurrence != null) return `${places.find(o => o.id === t.suppress_occurrence)?.name || t.suppress_occurrence} left out`;
    if (t.suppress_joint != null) return label.replace("Suppress Joint: ", "") + " suppressed";
    if (t.material != null) return `Material of ${t.material}`;
    if (t.appearance != null) return `Colour of ${t.appearance}`;
    if (t.component_appearance != null) return `Colour of ${label.replace("Component: ", "")}`;
    return label;
  }
  /** The value of a column in the row that is active, to be changed. */
  function cell(c, i) {
    const row = active(), text = row.cells[i] ?? "", id = `configs-v${i}`, t = c.target;
    let x;
    if (t.param != null) { x = el("input", { type: "text", id, value: text, spellcheck: false, onchange: () => give(c.key, x.value.trim()) }); }
    else if (t.material != null) { x = el("select", { id, onchange: () => give(c.key, x.value) }, ...all.materials.map(m => el("option", { value: m, textContent: m }))); x.value = text; }
    else if (t.appearance != null || t.component_appearance != null) {
      let look = null;
      try { look = JSON.parse(text); } catch { /* the usual look */ }
      const color = el("input", { type: "color", id, value: hex(look?.color || [152, 156, 162]), onchange: () => { const c2 = [1, 3, 5].map(k => parseInt(color.value.slice(k, k + 2), 16)); give(c.key, JSON.stringify({ ...look, name: "Custom", color: c2, opacity: look?.opacity ?? 1 })); } });
      x = el("div", { className: "keyrow" }, color, b("As usual", "The look it has without a colour of its own", () => give(c.key, ""), !look));
    } else if (t.face_appearance != null) x = p(text || "as usual");
    else {
      const on = ["true", "1", "yes"].includes(text.trim().toLowerCase()), tick = el("input", { type: "checkbox", id, checked: on, onchange: () => give(c.key, String(tick.checked)) });
      return el("div", { className: "tick" }, tick, el("label", { htmlFor: id, textContent: title(c), style: "flex:1" }), out(c));
    }
    return el("div", { className: "field" }, el("label", { htmlFor: id, style: "display:flex;align-items:center" }, el("span", { textContent: title(c), style: "flex:1" }), out(c)), x);
  }
  const out = c => el("button", { className: "quiet", textContent: "×", title: `No longer vary this: every configuration loses its own value`, onclick: e => { e.preventDefault(); change("Taking the column out", { act: "remove_column", key: c.key }); } });

  function paneRows() {
    const row = active(), at = all.rows.indexOf(row);
    if (!all.rows.length) return [el("h3", { textContent: "Configurations" }), p("Variants of the design, each with values of its own: sizes, steps that are left out, materials, colours. Choose first what varies."), ...said(), acts(Object.assign(b("Choose what varies", "", () => show("vary")), { className: "primary" }))];
    let name = row?.name || "";
    const add = async from => { let n = all.rows.length + 1; while (all.rows.some(r => r.name === `Configuration ${n}`)) n++; tell(await change("Adding a configuration", { act: "row", row: `Configuration ${n}`, ...(from ? { from: from.id } : {}), activate: true })); };
    return [el("h3", { textContent: "Configurations" }),
      el("ul", { className: "list" }, ...all.rows.slice(0, 500).map(r => el("li", {}, el("button", { className: "link", textContent: r.name, title: "Switch the design to it", onclick: () => activate(r) }), ...(r === row ? [el("span", { className: "dim", textContent: all.matches ? " · in use" : " · in use, changed" })] : []), ...(fails[r.id]?.length ? [el("div", { className: "bad", textContent: list(fails[r.id], 3) })] : fails[r.id] ? [el("span", { className: "dim", textContent: " · builds" })] : [])))),
      acts(b("New", "With the values that the design has now", () => add()), b("Check all", "Build every configuration and say what fails", async () => { try { page.say("Building every configuration…"); fails = await page.call("check_configurations"); if (fails.error) { why = fails.error; fails = {}; } } catch (e) { why = e.message; } page.redraw(); })),
      ...(row ? [
        ...(all.matches ? [] : [p("The design was changed since it was switched to this configuration."), acts(b("Keep the changes in it", "The configuration takes the values the design has now", async () => {
          const done = await change("Updating the configuration", { act: "update" });
          if (done) { told = [done.missing?.length ? `Not in the table, so the same for every configuration: ${list(done.missing.map(k => k.replace(/^(param|suppress):/, "")))}.` : "", done.kept?.length ? `A rule sets ${list(done.kept.map(k => k.replace(/^(param|suppress):/, "")))}.` : ""].join(" ").trim(); page.redraw(); }
        }), b("Back to it", "The design takes the values of the configuration again", () => activate(row)))]),
        el("h4", { textContent: `Values of ${row.name}` }), ...all.columns.map(cell),
        acts(b("Vary something else", "Another value that each configuration has of its own", () => show("vary"))),
        page.field("Name", row.name, x => { name = x; }),
        acts(b("Rename", "", () => change("Renaming the configuration", { act: "row", row: row.id, rename: name })), b("Duplicate", "One more with the same values", () => add(row)), b("Up", "Earlier in the list", () => change("Moving the configuration", { act: "move_row", row: row.id, index: at - 1 }), at === 0), b("Down", "Later in the list", () => change("Moving the configuration", { act: "move_row", row: row.id, index: at + 1 }), at === all.rows.length - 1), b("Delete", "The design keeps the values it has", () => change("Deleting the configuration", { act: "delete_row", row: row.id }))),
      ] : [p("The design follows none of them. Click one to switch to it.")]),
      ...said(), acts(b(all.rules.length ? `Rules (${all.rules.length})` : "Rules", "What follows from a value: a step that is left out, another size, a limit", () => show("rules")))];
  }

  // What can vary: the kind, then which.
  const KINDS = {
    params: ["A size or other parameter", () => page.state.params.map(q => [q.name, q.name])],
    features: ["A step, left out or not", () => steps().map(f => [f.id, f.name])],
    folders: ["A folder of steps, left out or not", () => folders.map(f => [f.id, f.name])],
    occurrences: ["A place of a component, left out or not", () => places.map(o => [o.id, o.name])],
    materials: ["What a body is made of", () => page.state.bodies.filter(b => !b.component || b.key === b.name).map(b => [b.name, b.name])],
    appearances: ["The colour of a body", () => page.state.bodies.filter(b => !b.component || b.key === b.name).map(b => [b.name, b.name])],
    component_appearances: ["The colour of a component", () => page.state.components.map(c => [c.id, c.name])],
  };
  function paneVary() {
    const kinds = Object.entries(KINDS).filter(([, [, of]]) => of().length);
    if (!vary || !kinds.some(([k]) => k === vary.kind)) vary = { kind: kinds[0]?.[0], which: null };
    if (!vary.kind) return [el("h3", { textContent: "What varies" }), p("The design has nothing yet that could vary."), acts(b("Back", "", () => show("rows")))];
    const options = KINDS[vary.kind][1]().map(([v, t]) => [String(v), t]);
    if (!options.some(([v]) => v === vary.which)) vary.which = options[0][0];
    return [el("h3", { textContent: "What varies" }), p("Each configuration gets a value of its own for it, at first the one the design has now."),
      pick("What", vary.kind, kinds.map(([k, [t]]) => [k, t]), v => { vary = { kind: v, which: null }; page.redraw(); }),
      pick("Which", vary.which, options, v => { vary.which = v; }),
      ...said(), acts(Object.assign(b("Vary it", "", async () => {
        const number = !["params", "materials", "appearances"].includes(vary.kind);
        if (await change("Adding it to the table", { act: "columns", [vary.kind]: [number ? +vary.which : vary.which] })) show("rows");
      }), { className: "primary" }), b("Back", "", () => show("rows")))];
  }

  const IS = { eq: "is", ne: "is not", lt: "is less than", le: "is at most", gt: "is more than", ge: "is at least" };
  const condition = c => c.type === "always" ? "always" : c.type === "parameter" ? `${c.parameter} ${IS[c.operator]} ${c.expression}` : c.type === "suppression" ? `${step(c.feature)} is ${c.value ? "" : "not "}suppressed` : c.type === "not" ? `not (${condition(c.condition)})` : c.conditions.map(condition).join(c.type === "all" ? " and " : " or ");
  const effect = e => e.type === "drive_suppression" ? `${e.value ? "leave out" : "keep"} ${step(e.feature)}` : e.type === "drive_parameter" ? `${e.parameter} becomes ${e.expression}` : e.type === "parameter_range" ? `${e.parameter} must be from ${e.minimum} to ${e.maximum}` : `${e.parameter} must be ${e.expressions.join(" or ")}`;
  function paneRules() {
    return [el("h3", { textContent: "Rules" }), p("They are followed in their order when the design switches to a configuration. Those that leave a step out are followed when a value is changed by hand, too."),
      el("ul", { className: "list" }, ...all.rules.map((r, i) => el("li", {}, el("div", { className: "name", textContent: r.name + (r.enabled === false ? " · off" : "") }), p(`${r.condition.type === "always" ? "Always" : "If " + condition(r.condition)}: ${effect(r.effect)}.`),
        acts(b(r.enabled === false ? "Turn on" : "Turn off", "", () => change("Changing the rule", { act: "rules", rules: [{ ...r, enabled: r.enabled === false }] })), b("Earlier", "", () => change("Moving the rule", { act: "move_rule", id: r.id, index: i - 1 }), i === 0), b("Delete", "", () => change("Deleting the rule", { act: "delete_rule", id: r.id })))))),
      ...said(), acts(b("New rule", "", () => { const q = page.state.params[0]?.name || ""; rule = { when: q, op: "gt", than: "", does: "drive_suppression", step: String(steps()[0]?.id ?? ""), what: q, to: "", most: "", held: false }; show("rule"); }, !all.rows.length || !steps().length), b("Back", "", () => show("rows")))];
  }
  function paneRule() {
    const names = page.state.params.map(q => [q.name, q.name]), driven = all.columns.filter(c => c.target.param != null).map(c => [c.target.param, c.target.param]), r = rule;
    const more = r.does === "drive_suppression" ? [pick("Step", r.step, steps().map(f => [String(f.id), f.name]), v => { r.step = v; })]
      : r.does === "drive_parameter" ? [pick("Parameter", r.what, driven, v => { r.what = v; }), page.field("Becomes", r.to, x => { r.to = x; })]
      : [pick("Parameter", r.what, names, v => { r.what = v; }), page.field("At least", r.to, x => { r.to = x; }), page.field("At most", r.most, x => { r.most = x; })];
    const held = el("input", { type: "checkbox", id: "configs-held", checked: r.held, onchange: () => { r.held = held.checked; } });
    if (r.does === "drive_parameter" && !driven.some(([v]) => v === r.what)) r.what = driven[0][0];
    return [el("h3", { textContent: "New rule" }),
      pick("If", r.when, [["", "always"], ...names], v => { r.when = v; page.redraw(); }),
      ...(r.when ? [pick("Comparison", r.op, Object.entries(IS), v => { r.op = v; }), page.field("Value", r.than, x => { r.than = x; })] : []),
      pick("Then", r.does, [["drive_suppression", "leave a step out"], ...(driven.length ? [["drive_parameter", "set a parameter"]] : []), ["parameter_range", "keep a parameter within limits"]], v => { r.does = v; page.redraw(); }), ...more,
      ...(r.does === "parameter_range" ? [el("div", { className: "tick" }, held, el("label", { htmlFor: held.id, textContent: "For changes by hand, too" }))] : []),
      ...said(), acts(Object.assign(b("Add the rule", "", async () => {
        const cond = r.when ? { type: "parameter", parameter: r.when, operator: r.op, expression: r.than } : { type: "always" };
        const does = r.does === "drive_suppression" ? { type: r.does, feature: +r.step, value: true } : r.does === "drive_parameter" ? { type: r.does, parameter: r.what, expression: r.to } : { type: r.does, parameter: r.what, minimum: r.to, maximum: r.most };
        let n = all.rules.length + 1; while (all.rules.some(q => q.id === `rule-${n}`)) n++;
        if (await change("Adding the rule", { act: "rules", rules: [{ id: `rule-${n}`, name: `Rule ${n}`, ...(r.held && r.does === "parameter_range" ? { enforce_on_edit: true } : {}), condition: cond, effect: does }] })) show("rules");
      }), { className: "primary" }), b("Back", "", () => show("rules")))];
  }

  const me = {
    icons: { configs: '<rect x="3.5" y="4.5" width="17" height="15" rx="1.5"/><path d="M3.5 9.5h17M9 4.5v15M3.5 14.5h17"/>' },
    menu: { title: "Variants", icon: "configs", items: () => [
      ["configs", "Configurations", "Switch between variants of the design, and change them", () => show("rows")],
      ["configs", "What varies", "A size, a step, a material or a colour that each has of its own", () => show("vary")],
      ["configs", "Rules", "What follows from a value", () => show("rules")],
    ] },
    render: () => (mode === "vary" ? paneVary() : mode === "rules" ? paneRules() : mode === "rule" && rule ? paneRule() : paneRows()),
    closed() { on = false; mode = "rows"; why = told = ""; },
    changed(opened) { if (opened) { mode = "rows"; vary = rule = null; } fails = {}; if (on) read(); },
  };
  return me;
};
