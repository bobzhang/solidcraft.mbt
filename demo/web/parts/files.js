// Sketches, flat faces and flat patterns as DXF and SVG files. The engine's side is
// demo/engine/sketchfiles.mbt, facefile.mbt and sheetfiles.mbt.
export default page => {
  const { el } = page;
  const z = { id: "", format: "dxf", units: "mm", layers: "single", join: false, curves: "exact" };
  /** The flat pattern of a sheet: what is in its file. */
  const flat = { on: false, body: "", what: "dxf", inch: "mm", lines: true, marks: true, notes: false, note_height: "3", etch: false, sheet_layers: "roles", sheet_curves: "exact" };
  let why = "", told = "";
  /** What a flat pattern's file will lack, known before it is saved: for what it was asked, and the answer. */
  const ahead = { of: null, asked: "", lacks: "" };
  const sketches = () => page.state.features.filter(f => f.type === "sketch");
  const pick = (label, key, options, of = z) => {
    const id = "files-" + key, x = el("select", { id, onchange: () => { of[key] = x.value; why = told = ""; page.redraw(); } }, ...options.map(([value, textContent]) => el("option", { value, textContent, selected: value === of[key] })));
    return el("div", { className: "field" }, el("label", { htmlFor: id, textContent: label }), x);
  };
  /** Write what the engine answers to a file, and say what is not in it. */
  function write(made, name) {
    if (made.error) throw new Error(made.error);
    page.save(made.text, name);
    return `${name} has ${made.curves} ${made.curves === 1 ? "curve" : "curves"}.${made.warning ? " " + made.warning : ""}`;
  }
  async function save() {
    const { id, format, ...rest } = z, name = sketches().find(f => String(f.id) === id).name;
    why = told = "";
    try { told = write(await page.call("sketch_file", id, JSON.stringify(format === "svg" ? { format, units: z.units } : { format, ...rest })), `${name}.${format}`); } catch (e) { why = e.message; }
    page.redraw();
  }
  async function face() {
    const at = page.picked;
    if (at?.face == null) return page.say("Click a flat face first, then choose this again.");
    try { page.say(write(await page.call("face_file", JSON.stringify({ face: { body: at.body, face: at.face, point: at.point } })), "face.dxf")); } catch (e) { page.fail(e.message, "The face could not be saved"); }
  }
  const asked = (body, height) => JSON.stringify({ body: body.name, format: flat.what, ...(flat.what === "dxf" ? { units: flat.inch, curves: flat.sheet_curves, layers: flat.sheet_layers, bend_lines: flat.lines, markings: flat.marks, bend_notes: flat.notes, text: flat.etch ? "etch" : "cut", ...(flat.notes ? { note_height: height } : {}) } : {}) });
  /** Ask what the file will lack, to say it beside the button. */
  async function look() {
    const body = page.state.bodies.find(b => b.key === flat.body), text = asked(body, 3), of = page.state;
    if (ahead.of === of && ahead.asked === text) return;
    Object.assign(ahead, { of, asked: text, lacks: "" });
    let lacks;
    try { const made = await page.call("sheet_file", text); lacks = made.error || made.warning || ""; } catch (e) { lacks = e.message; }
    if (ahead.of !== of || ahead.asked !== text || !lacks) return;
    ahead.lacks = lacks;
    if (flat.on) page.redraw();
  }
  const solids = () => page.state.bodies.filter(b => !b.sheet);
  async function pattern() {
    const body = page.state.bodies.find(b => b.key === flat.body), dxf = flat.what === "dxf", height = +flat.note_height.replace(/ *mm$/, "");
    why = told = "";
    if (dxf && flat.notes && !(height >= 0.1 && height <= 100)) { why = "The height of the text is a number of millimetres from 0.1 to 100."; return page.redraw(); }
    try {
      const made = await page.call("sheet_file", asked(body, height));
      if (made.error) throw new Error(made.error);
      const name = `${body.name} flat.${flat.what}`;
      page.save(made.text, name);
      told = `${name} has ${made.bends || "no"} ${made.bends === 1 ? "bend" : "bends"}.`;
    } catch (e) { why = e.message; }
    page.redraw();
  }
  const tick = (label, key) => el("label", { className: "tick", htmlFor: "files-" + key }, el("input", { type: "checkbox", id: "files-" + key, checked: flat[key], onchange: e => { flat[key] = e.target.checked; page.redraw(); } }), label);
  const end = (act, lacks = "") => [...(lacks ? [el("p", { className: "warn", role: "status", id: "files-lacks", textContent: lacks })] : []), ...(told ? [el("p", { role: "status", textContent: told })] : []), el("p", { className: "bad", role: "alert", textContent: why }), el("div", { className: "end" }, page.button("Close", () => page.close()), page.button("Save", act, true))];
  const flatPane = () => {
    const all = solids();
    if (!all.length) return [el("p", { className: "dim", textContent: "This design has no body." })];
    if (!all.some(b => b.key === flat.body)) flat.body = all[0].key;
    look();
    return [
      el("h3", { textContent: "Flat pattern as a file" }),
      pick("Sheet", "body", all.map(b => [b.key, b.name]), flat),
      pick("File", "what", [["dxf", "DXF, for cutting"], ["csv", "CSV, a table of the bends"]], flat),
      ...(flat.what === "dxf" ? [
        pick("Units", "inch", [["mm", "Millimetres"], ["inches", "Inches"]], flat),
        pick("Splines and ellipses", "sheet_curves", [["exact", "As they are"], ["arcs", "As arcs and lines"]], flat),
        pick("Layers", "sheet_layers", [["roles", "Cuts, bends and marks apart"], ["single", "All on one"]], flat),
        tick("The lines of the bends", "lines"), tick("Marks on the sheet", "marks"), tick("Text on the sheet is engraved, not cut", "etch"), tick("A note at every bend", "notes"),
        ...(flat.notes ? [el("div", { className: "field" }, el("label", { htmlFor: "files-note_height", textContent: "Height of the notes, in mm" }), el("input", { type: "text", id: "files-note_height", value: flat.note_height, oninput: e => { flat.note_height = e.target.value.trim(); } }))] : []),
      ] : []),
      ...end(pattern, why === ahead.lacks ? "" : ahead.lacks),
    ];
  };
  const me = {
    exports: () => [
      ...(page.state?.features.some(f => /^sheet_/.test(f.type)) && solids().length ? [["sheet", "Flat pattern", "A sheet laid flat as DXF, or its bends as a table", () => {
        flat.body = page.picked?.body ?? flat.body;
        flat.on = true;
        why = told = "";
        page.open(me);
        page.redraw();
      }]] : []),
      ...(page.state?.features.some(f => f.type === "sketch") ? [["sketch", "Sketch", "Its curves as DXF or SVG, for cutting and drawing", () => {
        const all = sketches(), chosen = page.state.features[page.step];
        z.id = String((chosen?.type === "sketch" ? chosen : all.at(-1)).id);
        why = told = "";
        flat.on = false;
        page.open(me);
        page.redraw();
      }]] : []),
      ...(page.state?.bodies.length ? [["sheet", "Face as DXF", "The outline of the flat face that is selected", face]] : []),
    ],
    render: () => {
      if (flat.on) return flatPane();
      const all = sketches();
      if (!all.length) return [el("p", { className: "dim", textContent: "This design has no sketch." })];
      if (!all.some(f => String(f.id) === z.id)) z.id = String(all.at(-1).id);
      return [
        el("h3", { textContent: "Sketch as a file" }),
        pick("Sketch", "id", all.map(f => [String(f.id), f.name])),
        pick("Format", "format", [["dxf", "DXF, for CAD and cutting machines"], ["svg", "SVG, for drawing programs"]]),
        pick("Units", "units", [["mm", "Millimetres"], ["cm", "Centimetres"], ["m", "Metres"], ["in", "Inches"], ["ft", "Feet"]]),
        ...(z.format === "dxf" ? [
          pick("Splines and ellipses", "curves", [["exact", "As they are"], ["arcs", "As arcs and lines, within 0.001 mm"]]),
          pick("Layers", "layers", [["single", "All on one"], ["roles", "Outlines, holes and the rest apart"]]),
          el("label", { className: "tick", htmlFor: "files-join" }, el("input", { type: "checkbox", id: "files-join", checked: z.join, onchange: e => { z.join = e.target.checked; } }), "Curves that meet become one line"),
        ] : []),
        ...end(save),
      ];
    },
  };
  return me;
};
