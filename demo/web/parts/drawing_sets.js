// What a whole drawing is made with: templates, the drawing's own texts, pictures on the sheet and in the title block.
// The engine part is engine/drawing_sets.mbt; the panel around it is drawings.js, which gives `act` and what is open.

const TEXTS = [["part_number", "Part number"], ["organization", "Organisation"], ["project", "Project"], ["author", "Author"], ["revision", "Revision"], ["description", "Description"], ["material", "Material"], ["finish", "Finish"], ["license", "Licence"]];
const PICTURES = ".png,.jpg,.jpeg,image/png,image/jpeg", TEMPLATES = ".scdwgt";

export default ({ page, act, row, pick, on, sheet, say, redraw }) => {
  const { el } = page;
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

  function template(write) {
    load();
    const d = on().drawing, use = (more, bytes) => act("Applying the template", { do: "template", drawing: d, ...more }, bytes).then(made => {
      if (made?.lost?.length) say(`Gone with the old title block: ${made.lost.join(", ")}. Undo brings it back.`);
    });
    return fold("template", "Template", dim("Paper, border and title block of a template for the sheets there are. Views and dimensions stay where they are."),
      ...(names().length ? [pick("Template", chosen || names()[0][0], names(), v => { chosen = v; })] : []),
      row(...(names().length ? [page.button("Use the template", () => use({ template: chosen || names()[0][0] }))] : []), file("From a file…", TEMPLATES, bytes => use({}, bytes)), page.button("Save as a template", () => write("template", { drawing: d }, "scdwgt"))));
  }

  return {
    ofSheet: write => (sheet() ? [texts(), pictures(), template(write)] : []),
    /** What a new drawing starts from: "" for the paper chosen in the panel. */
    get from() { return from; },
    start: name => {
      load();
      return [...(names().length ? [pick("Start from", from, [["", "The paper chosen here"], ...names()], v => { from = v; redraw(); })] : []),
        row(file("From a template file…", TEMPLATES, bytes => act("Making the drawing", { do: "new", ...(name() ? { name: name() } : {}) }, bytes)))];
    },
  };
};
