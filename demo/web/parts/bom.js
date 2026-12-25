// The bill of materials: what the design is made of, how often, and the number each part has in
// its lists. The engine's side is demo/engine/drawing_marks.mbt.
const LEVELS = [["flat", "The parts, all together"], ["top", "What the design is made of at first"], ["all", "Every level, one inside the other"]];

export default page => {
  const { el } = page;
  let on = false, levels = "flat", fold = false, group = "part_number", mass = false; // what is listed
  let list = null, busy = false, turn = 0, chosen = "", item = "", start = "1", step = "1", byItem = false, why = "", told = "";

  const b = (text, title, act, off) => Object.assign(page.button(text, act), { title, disabled: !!off });
  const acts = (...nodes) => el("div", { className: "acts" }, ...nodes);
  const pick = (id, text, value, choices, given) => el("div", { className: "field" }, el("label", { htmlFor: "bom-" + id, textContent: text }), el("select", { id: "bom-" + id, onchange: e => given(e.target.value) }, ...choices.map(([v, name]) => el("option", { value: v, textContent: name, selected: v === value }))));
  const tick = (id, text, checked, given) => el("div", { className: "tick" }, el("input", { type: "checkbox", id: "bom-" + id, checked, onchange: e => given(e.target.checked) }), el("label", { htmlFor: "bom-" + id, textContent: text }));
  const asked = () => ({ levels, group, ...(fold && levels !== "all" ? { fold } : {}), ...(mass ? { mass } : {}) });
  const rows = () => (list?.rows || []).flatMap(r => [r, ...(r.children || [])]);
  const row = () => rows().find(r => String(r.item) === chosen);

  async function read() {
    const mine = ++turn;
    busy = true; page.redraw();
    let got;
    try { got = await page.call("bom_list", JSON.stringify(asked())); } catch (e) { got = { error: e.message }; }
    if (mine !== turn) return;
    busy = false; list = got.error ? null : got;
    if (got.error) why = got.error;
    if (!row()) chosen = "";
    page.redraw();
  }
  const other = set => { set(); chosen = ""; why = told = ""; read(); };
  async function number(what, how, done) {
    why = told = "";
    try { await page.change(what, "bom_number", JSON.stringify({ ...asked(), ...how })); told = done; } catch (e) { why = e.message; page.redraw(); }
  }
  /** A whole number above 0, or why it isn't one. */
  const whole = (text, name) => { const n = Number(String(text).trim()); if (!Number.isInteger(n) || n < 1 || n > 999999) throw new Error(`${name} is a whole number from 1 to 999999.`); return n; };
  const tries = act => () => { try { act(); } catch (e) { why = e.message; told = ""; page.redraw(); } };
  const grams = g => (g == null ? "?" : g >= 1000 ? `${+(g / 1000).toPrecision(4)} kg` : `${+g.toPrecision(4)} g`);
  const amount = r => (r.quantity_unknown ? "?" : r.quantity == null ? String(r.count) : r.quantity_unit === "mm" ? `${+r.quantity.toFixed(2)} mm` : `${r.quantity}`);
  const choose = r => { const key = String(r.item); chosen = chosen === key ? "" : key; item = key.split(".").at(-1); why = told = ""; page.redraw(); };

  function ofRow(r) {
    const own = chosen.split(".").map(Number), ids = r.components || [];
    const facts = [["Part number", r.part_number], ["Description", r.description], ["Material", r.material], ["Finish", r.finish], ["Revision", r.revision]].filter(([, v]) => v);
    const change = () => { const n = whole(item, "The number"); number("Changing the number", { row: own, item: n }, "The number is changed."); chosen = [...own.slice(0, -1), n].join("."); };
    return [el("h4", { textContent: `${r.item} · ${r.definition}` }), ...facts.map(([k, v]) => el("p", { className: "dim", textContent: `${k}: ${v}` })),
      page.field("Its number", item, x => { item = x; }, r.duplicate ? "Another part has this number too." : undefined),
      acts(b("Change the number", "The other parts keep theirs", tries(change)),
        b(r.locked ? "Unlock the number" : "Lock the number", "A locked number stays when the parts are numbered again", () => number("Locking the number", { row: own, locked: !r.locked }, r.locked ? "The number can change again." : "The number stays when the parts are numbered again.")),
        ...(ids.length ? [b("Its component", "Its texts for this list, its places and bodies", () => page.part("components").one(ids[0]))] : []))];
  }
  function table() {
    const head = ["No.", "Count", "Part", "Part number", ...(mass ? ["Each weighs"] : [])];
    const line = r => el("tr", { className: String(r.item) === chosen ? "on" : "", onclick: () => choose(r) },
      el("td", {}, el("button", { className: "link", textContent: r.item + (r.locked ? " (locked)" : "") + (r.duplicate ? " (twice)" : ""), ariaExpanded: String(String(r.item) === chosen), onclick: e => { e.stopPropagation(); choose(r); } })),
      el("td", { textContent: amount(r) }), el("td", { textContent: r.definition }), el("td", { textContent: r.part_number || "" }), ...(mass ? [el("td", { textContent: grams(r.mass_g) })] : []));
    return el("table", { id: "bom-table" }, el("thead", {}, el("tr", {}, ...head.map(textContent => el("th", { textContent })))), el("tbody", {}, ...rows().slice(0, 1000).map(line)));
  }
  const me = {
    name: "bom",
    menu: { title: "Assembly", icon: "components", items: () => [["components", "Bill of Materials", "The parts of the design, how many, and their numbers", () => { on = true; why = told = ""; page.open(me); read(); }]] },
    changed: opened => { if (opened) { list = null; chosen = ""; why = told = ""; } if (on) read(); },
    closed: () => { on = false; turn++; busy = false; },
    render: () => {
      const n = rows().length;
      return [el("h3", { textContent: "Bill of materials" }),
        pick("levels", "It lists", levels, LEVELS, v => other(() => { levels = v; })),
        pick("group", "One line for", group, [["part_number", "Each part number"], ["definition", "Each component"]], v => other(() => { group = v; })),
        ...(levels === "all" ? [] : [tick("fold", "What is in a part is listed under it", fold, v => other(() => { fold = v; }))]), tick("mass", "With what each weighs", mass, v => other(() => { mass = v; })),
        ...(busy ? [el("p", { className: "dim", role: "status", textContent: "The parts are being counted." })] : []),
        ...(list && !n ? [el("p", { className: "dim", textContent: "Nothing to list: the design has no parts." })] : []),
        ...(n ? [table(), ...(n > 1000 ? [el("p", { className: "dim", textContent: `The first 1,000 of ${n.toLocaleString("en-GB")} are shown; the file has them all.` })] : []),
          el("p", { className: "dim", textContent: `${list.total.toLocaleString("en-GB")} ${list.total === 1 ? "part" : "parts"} in all${mass ? `, ${grams(list.total_mass)}` : ""}. ${list.numbered ? "The numbers are saved with the design." : "The numbers follow the order until they are kept."}` })] : []),
        ...(row() ? ofRow(row()) : []),
        el("p", { className: "bad", id: "bom-why", role: "alert", textContent: why }), ...(told ? [el("p", { id: "bom-told", role: "status", textContent: told })] : []),
        ...(n ? [el("h4", { textContent: "Number them" }), page.field("From", start, x => { start = x; }), page.field("Step", step, x => { step = x; }),
          pick("order", "In the order of", byItem ? "item" : "part", [["part", "Their part numbers"], ["item", "The numbers they have"]], v => { byItem = v === "item"; }),
          acts(b(list.numbered ? "Number them again" : "Keep these numbers", "Parts added later get the next one; locked numbers stay", tries(() => number("Numbering the parts", { renumber: { start: whole(start, "The first number"), step: whole(step, "The step"), by_item: byItem } }, "The parts are numbered."))),
            b("Save as CSV", "For a spreadsheet", () => page.file("Listing the parts", "csv", "bom_file", JSON.stringify(asked())).catch(e => { why = e.message; page.redraw(); })))] : []),
        el("div", { className: "end" }, b("Close", "", () => page.close()))];
    },
  };
  return me;
};
