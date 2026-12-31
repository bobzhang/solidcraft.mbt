// The settings of a drawing, a sheet, a view, a dimension, a table and a balloon, as forms that send only what was changed.
// The engine part is engine/drawing_settings.mbt; the panel around it is drawings.js.

const GROUPS = ["0.25", "0.35", "0.5", "0.7", "1", "1.4", "2"], FRACTIONS = [["0", "As decimals"], ...[2, 4, 8, 16, 32, 64].map(n => [String(n), `As fractions, to 1/${n}`])];
const ENDS = [["filled_arrow", "Filled arrow"], ["closed_arrow", "Closed arrow"], ["open_arrow", "Open arrow"], ["oblique", "Slanted stroke"], ["dot", "Dot"], ["open_circle", "Open circle"], ["none", "Nothing"]];
const PROFILES = [["iso_decimal_point", "ISO, decimal point"], ["iso_129_1", "ISO 129-1, decimal comma"], ["asme_y14_5", "ASME Y14.5"]];
const DIRECTIONS = [["front", "Front"], ["back", "Back"], ["top", "Top"], ["bottom", "Bottom"], ["left", "Left"], ["right", "Right"], ["iso_front_right", "Isometric, front right"], ["iso_front_left", "Isometric, front left"], ["iso_back_right", "Isometric, back right"], ["iso_back_left", "Isometric, back left"]];
const UNITS = { mm: 1, cm: 10, m: 1000, um: 0.001, in: 25.4, ft: 304.8 };

export default ({ page, act, row, pick, tick, on, sheet, say, redraw, papers }) => {
  const { el } = page, open = {}, typed = {}; // `typed`: what was changed in a form and not sent yet
  let record = null, of = null, columns = null, cell = "";
  const dim = textContent => el("p", { className: "dim", textContent });
  const fold = (key, title, ...inner) => el("details", { id: "drawings-fold-" + key, open: !!open[key], ontoggle: e => { open[key] = e.target.open; } }, el("summary", { textContent: title }), ...inner);

  /** The drawing as it is saved, asked for once for each picture of a sheet. */
  function load() {
    const now = sheet();
    if (of === now) return !!record;
    of = now; columns = null;
    page.call("drawing_text").then(answer => { if (of !== now) return; record = answer.drawings?.find(d => d.id === on().drawing) || null; for (const key in typed) delete typed[key]; redraw(); }).catch(() => {});
    return !!record && record.id === on().drawing;
  }
  const find = (list, id) => (record?.[list] || []).find(x => x.id === id);

  // Fields: `now` is what holds, `to` makes of the text what the engine takes; empty takes a setting away where `none` says what then holds.
  const number = (name, least, most) => text => { const n = +String(text).trim().replace(",", "."); if (String(text).trim() === "" || !(n >= least && n <= most)) throw new Error(`${name} is a number from ${least} to ${most}.`); return n; };
  const num = (key, label, now, least, most, none) => ({ key, label, now: now == null ? "" : String(+(+now).toFixed(6)), hint: none ? `Empty: ${none}` : "", to: text => (none && !String(text).trim() ? null : number(label, least, most)(text)) });
  const text = (key, label, now, hint = "") => ({ key, label, now: now ?? "", hint, to: t => t });
  const choice = (key, label, now, choices, none) => ({ key, label, now: now == null ? "" : String(now), choices: none ? [["", none], ...choices] : choices, to: v => (none && v === "" ? null : v) });
  const flag = (key, label, now) => ({ key, label, now: !!now, flag: true, to: v => v });
  function form(name, what, request, fields, button) {
    const mine = (typed[name] ||= {}), value = f => (f.key in mine ? mine[f.key] : f.now);
    const send = () => {
      const to = {};
      try { for (const f of fields) if (f.key in mine && mine[f.key] !== f.now) f.put ? f.put(to, mine[f.key], key => value(fields.find(o => o.key === key))) : (to[f.key] = f.to(mine[f.key])); } catch (e) { return say(e.message); }
      if (!Object.keys(to).length) return say("Nothing was changed.");
      act(what, { ...request, to }).then(made => { if (made?.lost?.length) say(`Gone with the old title block: ${made.lost.join(", ")}. Undo brings it back.`); });
    };
    return [...fields.filter(f => !f.when || f.when(key => value(fields.find(o => o.key === key)))).map(f => (f.flag ? tick(f.label, value(f), v => { mine[f.key] = v; }) : f.choices ? pick(f.label, value(f), f.choices, v => { mine[f.key] = v; if (f.again) redraw(); }) : page.field(f.label, value(f), v => { mine[f.key] = v; }, f.hint || ""))), row(page.button(button, send))];
  }
  const groups = (key, now, none, whose = "") => choice(key, `Width of the lines${whose}`, now, GROUPS.map(g => [g, `${g} mm`]), none);

  function ofDrawing() {
    if (!load()) return [];
    const d = record, unit = d.units?.fixed?.unit || "follow_model";
    return [fold("settings", "Settings of the drawing", ...form("drawing", "Changing the drawing", { do: "tune_drawing", drawing: d.id }, [
      text("name", "Name of the drawing", d.name),
      choice("profile", "Numbers are written as in", d.drafting_profile?.id || "iso_decimal_point", PROFILES),
      choice("units", "Lengths are given in", unit, [["follow_model", "The design's unit"], ["mm", "mm"], ["cm", "cm"], ["m", "m"], ["in", "Inches"], ["ft", "Feet"], ...(unit in UNITS || unit === "follow_model" ? [] : [[unit, unit]])]),
      { ...choice("fraction", "Inches are written", d.length_format?.fractional_inch?.denominator || 0, FRACTIONS), to: v => +v },
      choice("projection", "Views stand by", d.projection || "third", [["third", "Third angle"], ["first", "First angle"]]),
      num("text_height", "Height of the dimensions' text, in mm", d.text_height ?? 3.5, 1, 50),
      groups("line_group", d.line_group || "0.5"),
      flag("tangent_edges", "Views show smooth edges", d.tangent_edges !== "hide"),
      { ...choice("revisions_from", "New revisions count from", d.revisions?.numbering?.start ?? 1, [["0", "0"], ["1", "1"]]), to: v => +v },
      flag("letters_again", "The letter of a deleted view is given again", d.view_letters?.reuse !== false),
      text("language", "Language of its texts", d.language, "Such as en or en-GB"),
      text("font", "Font of its texts", d.font, "Saved for SolidCraft; here the letters stay Liberation Sans"),
      flag("deferred", "SolidCraft waits with new views until asked", d.updates === "deferred"),
    ], "Change the drawing"))];
  }

  function ofSheet() {
    if (!load()) return [];
    const s = record.sheets.find(x => x.id === on().sheet);
    if (!s) return [];
    const size = s.sheet?.size?.standard || "custom", sides = s.sheet?.size?.custom?.sides_mm || [], m = s.border?.margins, cells = (s.title_block?.cells || []).filter(c => c.kind?.text), portrait = s.sheet?.orientation === "portrait";
    const paper = (to, value) => { const name = value("paper"); to.paper = name; to.portrait = value("way") === "portrait"; if (name === "custom") { to.width = number("The width of the paper", 1, 5000)(value("width")); to.height = number("The height of the paper", 1, 5000)(value("height")); } };
    const own = key => ({ put: (to, _, value) => paper(to, value), when: key ? value => value("paper") === "custom" : undefined });
    if (!cells.some(c => c.name === cell)) cell = cells[0]?.name || "";
    const over = s.title_block_overrides || {}, name = c => c.label?.text || c.name.replace(/_/g, " ");
    return [fold("sheet", "Settings of the sheet", ...form("sheet", "Changing the sheet", { do: "tune_sheet", ...on() }, [
      { ...choice("paper", "Paper of this sheet", size, [...papers, ...(papers.some(([p]) => p === size) || size === "custom" ? [] : [[size, size]]), ["custom", "Another size"]]), ...own(), again: true },
      { ...choice("way", "It lies", portrait ? "portrait" : "landscape", [["landscape", "Landscape"], ["portrait", "Portrait"]]), ...own() },
      { ...num("width", "One side of the paper, in mm", sides[0], 1, 5000), ...own(true) }, { ...num("height", "The other side, in mm", sides[1], 1, 5000), ...own(true) },
      choice("title_block", "Title block", "", [["built_in", "The full one"], ["compact", "The short one"], ["none", "None"]], "As it is"),
      { ...text("scale", "Scale for its views", s.scale, "Such as 1:2; empty: each view has its own"), to: t => (t.trim() ? t : null) },
      groups("line_group", s.line_group, "As the drawing's", " on this sheet"),
      choice("terminator", "Dimension lines end in", typeof s.terminator === "string" ? s.terminator : null, ENDS, "As usual"),
      num("dpi", "Dots per inch of shaded views", s.dpi ?? 300, 25, 2400),
      ...(m ? [["left", "Left"], ["right", "Right"], ["top", "Top"], ["bottom", "Bottom"]].map(([k, t]) => num(k, `${t} margin, in mm`, m[k + "_mm"], 0, 500)) : []),
      ...(s.border ? [flag("filing_margin", "Wider margin for filing", s.border.filing_margin)] : []),
      flag("uncounted", "Not counted among the sheets", s.excluded?.count), flag("unprinted", "Not printed by SolidCraft", s.excluded?.print),
    ], "Change the sheet"), dim("Views stay where they are. “Check the drawing” finds those that lie outside afterwards."),
    ...(cells.length ? [pick("Text of the title block", cell, cells.map(c => [c.name, name(c) + (c.name in over ? " (typed)" : "")]), v => { cell = v; redraw(); }),
      ...form("cell:" + cell, "Changing the title block", { do: "tune_sheet", ...on() }, [{ ...text("typed", "It says", over[cell] ?? "", "Its own value: empty"), put: (to, t) => { to.typed = { [cell]: t.trim() ? t : null }; } }], "Set this text")] : []))];
  }

  function ofView(v) {
    if (!load()) return [];
    const r = find("views", v.id);
    if (!r) return [];
    const s = r.settings || {}, kind = r.kind || {}, l = r.label, child = !!kind.projected;
    return [fold("view", "More of this view", ...form("view:" + v.id, "Changing the view", { do: "tune_view", drawing: record.id, view: v.id }, [
      text("name", "Name of the view", r.name, "Only in the lists"),
      ...(kind.base ? [choice("direction", "It shows the design from", kind.base.view, DIRECTIONS)] : []),
      num("rotation", "Turned on the paper, in degrees", r.rotation ?? 0, -360, 360),
      groups("line_group", s.line_group, child ? "As its parent's" : "As the sheet's", " in this view"),
      ...(child ? [{ ...choice("linked", "It is drawn", "", [["yes", "As its parent is"], ["no", "In its own way from now on"]], "As it is"), to: x => x === "yes" }] : []),
      ...(kind.detail ? [flag("border", "A line round the detail", kind.detail.border)] : []),
      ...(l ? [text("letter", "Letter of the view", l.letter), text("words", "Words before the letter", l.words), text("label_name", "Text below its letter", l.name), text("scale_words", "Words before its scale", l.scale_words),
        flag("label_shown", "Its label is shown", l.shown !== false), flag("show_letter", "With its letter", l.show_letter !== false), flag("show_scale", "With its scale", l.show_scale !== false)] : []),
    ], "Change this view"), dim("A turned view takes its notes along, and views lined up with it then stand alone."),
    ...(l?.offset ? [row(page.button("Its label at the usual place", () => act("Moving the label", { do: "tune_view", drawing: record.id, view: v.id, to: { label_offset: null } })))] : []))];
  }

  function ofDimension(x) {
    if (!load()) return [];
    const r = find("dimensions", x.id);
    if (!r) return [];
    const [what, k] = Object.entries(r.kind || {})[0] || [], set = /^(chain|baseline|ordinate)$/.test(what), angle = what === "angle", t = r.tolerance, unit = record.units?.fixed?.unit || page.state.units || "mm", mm = angle ? Math.PI / 180 : UNITS[unit] || 1;
    const back = n => (n == null ? "" : String(+(n / mm).toFixed(6))), shape = !t ? "" : t.fit != null ? "fit" : t.upper != null ? "limits" : "plus", said = angle ? "in degrees" : `in ${unit}`;
    const tolerance = { put: (to, _, value) => {
      const n = (key, name) => number(name, -1e6, 1e6)(value(key)), how = value("tolerance");
      if (how === "fit" && !value("fit").trim()) throw new Error("Type the fit, such as H7.");
      to.tolerance = !how ? null : how === "fit" ? { fit: value("fit").trim() } : how === "plus" ? { plus: n("plus", "The upper deviation"), minus: n("minus", "The lower deviation") } : { upper: n("upper", "The largest size"), lower: n("lower", "The smallest size") };
    } }, only = (which, f) => ({ ...f, ...tolerance, when: value => value("tolerance") === which });
    return [fold("dimension", "More of this dimension", ...form("dimension:" + x.id, "Changing the dimension", { do: "tune_dimension", drawing: record.id, dimension: x.id }, [
      ...(set ? [] : [{ ...choice("tolerance", "Tolerance", shape, [["plus", "Deviations"], ["limits", "Largest and smallest size"], ...(angle ? [] : [["fit", "A fit"]])], "None"), ...tolerance, again: true },
        only("plus", num("plus", `Upper deviation, ${said}`, t?.plus == null ? null : back(t.plus), -1e6, 1e6)), only("plus", num("minus", `Lower deviation, ${said}`, t?.minus == null ? null : back(t.minus), -1e6, 1e6)),
        only("limits", num("upper", `Largest size, ${said}`, t?.upper == null ? null : back(t.upper), -1e6, 1e6)), only("limits", num("lower", `Smallest size, ${said}`, t?.lower == null ? null : back(t.lower), -1e6, 1e6)), only("fit", text("fit", "Fit", t?.fit, "Such as H7 or H7/g6")),
        choice("role", "It is", r.role || "normal", [["normal", "A usual dimension"], ["auxiliary", "Only for information, in brackets"], ["exact", "Theoretically exact, in a frame"]])]),
      ...(k?.direction && typeof k.direction === "string" ? [choice("direction", "It measures", k.direction, [["horizontal", "Horizontally"], ["vertical", "Vertically"], ["aligned", "From point to point"]])] : []),
      ...(angle ? [flag("other_side", "The angle on the other side", k.other_side)] : []),
      ...(what === "radial" ? [{ ...choice("diameter", "It gives", k.diameter ? "yes" : "no", [["yes", "The diameter"], ["no", "The radius"]]), to: v => v === "yes" }] : []),
      ...(k?.reading ? [{ ...choice("as_model", "Its length is", k.reading === "true" ? "yes" : "no", [["no", "As the view shows it"], ["yes", "The true one of the part"]]), to: v => v === "yes" }] : []),
      { ...choice("first_end", "Its first end", typeof r.first_end === "string" ? r.first_end : null, ENDS, "As the sheet's") }, { ...choice("second_end", "Its second end", typeof r.second_end === "string" ? r.second_end : null, ENDS, "As the sheet's") },
      num("text_height", "Height of this text, in mm", r.text_height, 1, 50, "as the drawing's"),
      { ...choice("fraction", "Its inches are written", r.length_format === "decimal" ? 0 : r.length_format?.fractional_inch?.denominator ?? null, FRACTIONS, "As the drawing's"), to: v => (v === "" ? null : +v) },
    ], "Change this dimension"), ...(r.text?.at ? [row(page.button("Its text in the middle", () => act("Changing the dimension", { do: "tune_dimension", drawing: record.id, dimension: x.id, to: { text_at: null } })))] : []))];
  }

  function ofTable(x) {
    if (!load()) return [];
    const r = find("tables", x.id), t = r?.table;
    if (!t) return [];
    const list = x.kind === "parts_list", f = t.filter || {}, request = { do: "tune_table", drawing: record.id, table: x.id }, sheets = record.sheets;
    if (!columns || columns.table !== x.id) { const mine = columns = { table: x.id, list: null }; page.call("drawing_columns", JSON.stringify({ drawing: record.id, table: x.id })).then(a => { if (columns !== mine) return; mine.list = a.columns || []; mine.was = JSON.stringify(mine.list); redraw(); }).catch(() => {}); }
    const cols = columns.list || [], shift = (i, by) => { cols.splice(i + by, 0, ...cols.splice(i, 1)); redraw(); }, small = (t, title, onclick, disabled = false) => { const b = page.button(t, onclick); b.title = title; b.setAttribute("aria-label", title); b.disabled = disabled; return b; };
    return [fold("table", "Settings of the table", ...form("table:" + x.id, "Changing the table", request, [
      ...(sheets.length > 1 ? [choice("sheet", "It is on", r.sheet, sheets.map(s => [s.id, s.name]))] : []),
      choice("corner", "It keeps to", r.place?.anchor?.corner, [["top_left", "The upper left corner"], ["top_right", "The upper right corner"], ["bottom_left", "The lower left corner"], ["bottom_right", "The lower right corner"]], "Its place"),
      { ...choice("heading_below", "Its heading is", t.heading === "bottom" ? "yes" : "no", [["no", "At the top"], ["yes", "At the bottom, rows run up"]]), to: v => v === "yes" },
      num("row_height", "Height of a row, in mm", t.row_height_mm, 0.1, 1000), num("cap", "Height of the table's text, in mm", t.cap_mm, 0.1, 1000),
      ...(list ? [choice("rows", "Its rows", f.only || "all", [["all", "All"], ["parts", "Only parts"], ["assemblies", "Only assemblies"], ["purchased", "Only what is bought"]]), choice("ballooned", "Rows with a balloon", f.ballooned || "any", [["any", "All, with or without"], ["sheet", "Only those with one on this sheet"], ["drawing", "Only those with one in the drawing"]])] : []),
    ], "Change the table")),
    ...(cols.length ? [fold("columns", "Columns of the table", ...cols.map((c, i) => el("fieldset", {}, el("legend", { textContent: c.heading || c.name }),
      page.field(`Heading ${i + 1}`, c.heading, v => { c.heading = v; }), page.field(`Width ${i + 1}, in mm`, c.width == null ? "" : String(c.width), v => { c.typed = v; }, "Empty: as wide as its text"),
      pick(`Its text ${i + 1}`, c.align, [["left", "At the left"], ["centre", "In the middle"], ["right", "At the right"]], v => { c.align = v; }), tick(`Column ${i + 1} is on the sheet`, c.printed, v => { c.printed = v; }),
      row(small("←", "Further to the left", () => shift(i, -1), !i), small("→", "Further to the right", () => shift(i, 1), i === cols.length - 1), page.button("Take it out", () => { cols.splice(i, 1); redraw(); })))),
    row(page.button("Change the columns", () => {
      let out;
      try { out = cols.map(({ typed, ...c }) => ({ ...c, width: typed === undefined ? c.width : typed.trim() ? number("The width of a column", 1, 5000)(typed) : null })); } catch (e) { return say(e.message); }
      if (JSON.stringify(out) === columns.was) return say("Nothing was changed.");
      act("Changing the columns", { ...request, to: { columns: out } });
    }), page.button("As they were", () => { columns = null; redraw(); })))] : [])];
  }

  function ofBalloon(x) {
    if (!load()) return [];
    const r = find("balloons", x.id), lists = (sheet().tables || []).filter(t => t.kind === "parts_list");
    if (!r) return [];
    return form("balloon:" + x.id, "Changing the balloon", { do: "tune_balloon", drawing: record.id, balloon: x.id }, [
      { ...num("along", "Its arrow ends along the line at", r.along, 0, 1, "in the middle"), hint: "0 at one end of the line, 1 at the other" },
      ...(lists.length > 1 ? [choice("list", "It reads", r.parts_list ?? "", lists.map((t, i) => [t.id, `Parts list ${i + 1}`]), "The first parts list")] : []),
    ], "Change the balloon");
  }
  return { ofDrawing, ofSheet, ofView, ofDimension, ofTable, ofBalloon };
};
