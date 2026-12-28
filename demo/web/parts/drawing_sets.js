// What a whole drawing is made with: templates, the drawing's own texts, pictures on the sheet and in the title block.
// The engine part is engine/drawing_sets.mbt; the panel around it is drawings.js, which gives `act` and what is open.

const TEXTS = [["part_number", "Part number"], ["organization", "Organisation"], ["project", "Project"], ["author", "Author"], ["revision", "Revision"], ["description", "Description"], ["material", "Material"], ["finish", "Finish"], ["license", "Licence"]];
const PICTURES = ".png,.jpg,.jpeg,image/png,image/jpeg", TEMPLATES = ".scdwgt", DRAWINGS = ".scdwg";

export default ({ page, act, row, pick, on, sheet, say, reason, redraw }) => {
  const { el } = page;
  let other = null; // a drawing's file that draws another design: its bytes
  let all = null, open = {}, typed = {}, of = null, cell = "", chosen = "", from = "";
  const put = { left: "20", bottom: "20", width: "40" };
  const number = (text, least) => { const n = +String(text).trim().replace(",", "."); return String(text).trim() !== "" && n >= least ? n : null; };

  /** The built-in templates, asked for once. */
  async function load() { if (all) return; all = []; try { all = await page.call("drawing_templates"); } catch { all = null; } redraw(); }
  const names = () => (all || []).map(t => [t.name, `${t.title}, ${t.assembly ? "assembly" : "part"}`]);
  /** A button that asks for a file and gives its bytes to `then`. */
  function file(text, accept, then) {
    return page.button(text, () => {
      const x = el("input", { type: "file", id: "drawings-file", accept, hidden: true, onchange: async () => { const f = x.files[0]; x.remove(); if (f) then(new Uint8Array(await f.arrayBuffer()), f.name); } });
      document.querySelector("#drawings-file")?.remove();
      document.body.append(x);
      x.click();
    });
  }
  /** Another program's sheet format, once it was read: what came of it, and what to do with it. */
  let format = null;
  const fromSvg = where => file("From another program's SVG…", ".svg,image/svg+xml", async (bytes, name) => {
    say(""); format = null;
    const called = name.replace(/\.svg$/i, "");
    try { const got = await page.bytes("drawing_import", [bytes], called); if (got.error) throw new Error(got.error); format = { ...got, bytes, name: called, where }; } catch (e) { return say(e.message); }
    redraw();
    document.querySelector("#drawings-format")?.scrollIntoView({ block: "nearest" });
  });
  function ofFormat(where, use) {
    if (format?.where !== where) return [];
    const f = format, own = f.fields.filter(x => !x.takes), n = (k, one, many = one + "s") => `${k} ${k === 1 ? one : many}`;
    return [el("div", { id: "drawings-format", role: "status" },
      el("p", {}, el("b", { textContent: f.name }), `: ${f.paper}, ${f.size.map(x => +x.toFixed(1)).join(" × ")} mm, ${n(f.curves, "line")} and ${n(f.texts, "text")}.`),
      ...(f.fields.length > own.length ? [dim(`Filled in from the drawing: ${f.fields.filter(x => x.takes).map(x => x.name).join(", ")}.`)] : []),
      ...(own.length ? [dim(`Keep the text they have: ${own.map(x => x.name).join(", ")}.`)] : []),
      ...(f.left_out.length ? [el("p", { className: "warn", textContent: `Left out: ${f.left_out.map(x => `${x.count} ${x.what}`).join(", ")}.` })] : []),
      row(use, page.button("Keep it as a template file", () => page.file("Writing the template", "scdwgt", "drawing_file", "imported", "{}").catch(e => say(e.message))), page.button("Without it", () => { format = null; redraw(); })))];
  }
  const fold = (key, title, ...inner) => el("details", { id: "drawings-fold-" + key, open: !!open[key], ontoggle: e => { open[key] = e.target.open; } }, el("summary", { textContent: title }), ...inner);
  const dim = textContent => el("p", { className: "dim", textContent });

  function texts() {
    const d = on().drawing, now = sheet().properties || {};
    if (of !== d) { of = d; typed = {}; }
    return fold("texts", "Texts of the drawing", dim("The usual title block shows the part number and the organisation; empty, it takes the design's. The others show only where a title block or a note asks for them."),
      ...TEXTS.map(([key, text]) => page.field(text, typed[key] ?? now[key] ?? "", v => { typed[key] = v; })),
      row(page.button("Set the texts", () => {
        const values = Object.fromEntries(Object.entries(typed).filter(([key, v]) => v !== (now[key] ?? "")));
        if (!Object.keys(values).length) return say("No text was changed.");
        act("Changing the texts", { do: "properties", drawing: d, values }).then(fine => { if (fine) typed = {}; redraw(); });
      })));
  }

  function pictures() {
    const { pictures: placed = [], cells = [] } = sheet(), here = on(), at = cells.find(c => c.name === cell) || cells.find(c => c.logo) || cells.find(c => c.name === "legal_owner") || cells[0];
    return fold("pictures", placed.length ? `Pictures (${placed.length})` : "Pictures",
      ...(placed.length ? [el("ul", { className: "list" }, ...placed.map((p, i) => el("li", {}, el("span", { textContent: `Picture ${i + 1}, ${+(p.box[2] - p.box[0]).toFixed(1)} × ${+(p.box[3] - p.box[1]).toFixed(1)} mm` }), row(page.button("Remove it", () => act("Removing the picture", { do: "remove_picture", drawing: here.drawing, picture: p.id }))))))] : []),
      page.field("From the left, in mm", put.left, v => { put.left = v; }), page.field("From the bottom, in mm", put.bottom, v => { put.bottom = v; }), page.field("Width of the picture, in mm", put.width, v => { put.width = v; }, "Its height follows"),
      row(file("Add a picture…", PICTURES, bytes => {
        const left = number(put.left, 0), bottom = number(put.bottom, 0), width = number(put.width, 1e-3);
        if (left == null || bottom == null || width == null) return say("The place and the width of a picture are numbers of millimetres.");
        act("Adding the picture", { do: "picture", ...here, at: [left, bottom], width }, bytes);
      })),
      ...(at ? [pick("Cell of the title block", at.name, cells.map(c => [c.name, c.label + (c.logo ? " (a picture)" : "")]), v => { cell = v; redraw(); }),
        row(file("Put a picture in it…", PICTURES, bytes => act("Adding the logo", { do: "logo", drawing: here.drawing, cell: at.name }, bytes)), ...(at.logo ? [page.button("Its text again", () => act("Removing the logo", { do: "logo", drawing: here.drawing, cell: at.name }))] : []))] : []),
      dim("PNG or JPEG, up to 4 MB each. On every sheet with that cell, for a title block."));
  }

  /** The name the design's file gets when it is saved. */
  async function designFile() { const { name, bytes } = (await page.kept()) || {}; return (name || page.state.name) + (bytes?.[0] === 0x50 && bytes[1] === 0x4b ? ".sc" : ".solidcraft"); }
  async function open_(bytes, anyway) {
    other = null;
    const made = await act("Opening the drawing", { do: "open_file", design: await designFile(), ...(anyway ? { anyway } : {}) }, bytes);
    if (!made?.drawing && /^The file is a drawing of /.test(reason())) other = { bytes };
    redraw();
  }
  const another = () => (other ? [dim("Its dimensions and views would look for the same names in this design."), row(page.button("Use it all the same", () => open_(other.bytes, true)), page.button("Leave it", () => { other = null; say(""); }))] : []);
  function ownFile(write) {
    return fold("own", "A file of its own", dim("The drawing as a .scdwg file. SolidCraft opens it together with the design: save that too, under the name it has, into the same folder. The design keeps the drawing too. Later saves don't write to the .scdwg file: after a change, save the drawing here again."),
      row(page.button("Save the drawing", async () => write("own", { drawing: on().drawing, design: await designFile() }, "scdwg")), file("Open a drawing file…", DRAWINGS, bytes => open_(bytes))), ...another());
  }

  function template(write) {
    load();
    const d = on().drawing, use = (more, bytes) => act("Applying the template", { do: "template", drawing: d, ...more }, bytes).then(made => {
      if (made?.lost?.length) say(`Gone with the old title block: ${made.lost.join(", ")}. Undo brings it back.`);
    });
    return fold("template", "Template", dim("Paper, border and title block of a template for the sheets there are. Views and dimensions stay where they are."),
      ...(names().length ? [pick("Template", chosen || names()[0][0], names(), v => { chosen = v; })] : []),
      row(...(names().length ? [page.button("Use the template", () => use({ template: chosen || names()[0][0] }))] : []), file("From a file…", TEMPLATES, bytes => use({}, bytes)), fromSvg("sheet"), page.button("Save as a template", () => write("template", { drawing: d }, "scdwgt"))),
      ...ofFormat("sheet", page.button("Use it for the drawing", () => { const { bytes, name } = format; use({ format: name }, bytes); }, true)));
  }

  return {
    ofSheet: write => (sheet() ? [texts(), pictures(), template(write), ownFile(write)] : []),
    /** What a new drawing starts from: "" for the paper chosen in the panel. */
    get from() { return from; },
    start: name => {
      load();
      return [...(names().length ? [pick("Start from", from, [["", "The paper chosen here"], ...names()], v => { from = v; redraw(); })] : []),
        row(file("From a template file…", TEMPLATES, bytes => act("Making the drawing", { do: "new", ...(name() ? { name: name() } : {}) }, bytes)), fromSvg("start")),
        row(file("Open a drawing file…", DRAWINGS, bytes => open_(bytes))), ...another(),
        ...ofFormat("start", page.button("Make a drawing with it", () => { const f = format; act("Making the drawing", { do: "new", format: f.name, ...(name() ? { name: name() } : {}) }, f.bytes); }, true))];
    },
  };
};
