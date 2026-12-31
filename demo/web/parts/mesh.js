// A mesh from an STL file: made a solid that can be worked on, or saved again with fewer triangles.
// The engine's side is demo/engine/facet.mbt, rebuild.mbt and reducing.mbt. The work is a second engine's, so it can be stopped.
const UNITS = [["1", "Millimetres"], ["10", "Centimetres"], ["1000", "Metres"], ["25.4", "Inches"], ["304.8", "Feet"]];

export default page => {
  const { el } = page;
  let on = false, mesh = null, first = null, about = null, unit = "1", want = "solid", method = "standard", tolerance = "0.05", repair = false, by = "percent", amount = "50", why = "", told = "", busy = "", run = null, opening = false;
  const p = (textContent, className = "dim", id = "") => el("p", { className, id, textContent });
  const plain = n => n.toLocaleString("en-US");
  const base = name => name.replace(/\.stl$/i, "");
  function stop() { const r = run; run = null; busy = ""; r?.end(); }
  /** Asks a second engine; null when it was stopped meanwhile. */
  async function work(text, call, ...more) {
    stop(); why = ""; busy = text;
    const mine = (run = page.helper()); page.redraw();
    try { return await mine.made(call, [mesh.bytes], ...more); }
    catch (e) { if (run === mine) why = e.message; return null; }
    finally { mine.end(); if (run === mine) { run = null; busy = ""; if (on) page.redraw(); } }
  }
  async function read(next) {
    mesh = next; about = null; told = "";
    const got = await work("Reading the mesh", "mesh_about");
    if (got && mesh === next) { about = got; page.redraw(); } else if (!got && !about && mesh === next && why) { mesh = null; page.redraw(); }
  }
  function open(what) { if (what) want = what; if (!on) { page.open(me); on = true; } page.redraw(); }
  async function given(bytes, name) { open(); first = null; unit = "1"; method = "standard"; repair = false; await read({ bytes, name }); }
  function choose() {
    const x = el("input", { type: "file", accept: ".stl", id: "mesh-file", hidden: true, onchange: async () => { const f = x.files[0]; x.remove(); if (f) given(new Uint8Array(await f.arrayBuffer()), f.name); } });
    document.body.append(x); x.click();
  }
  const number = text => { const n = Number(String(text).trim().replace(",", ".")); return String(text).trim() && Number.isFinite(n) ? n : NaN; };
  async function solid() {
    const off = number(tolerance) * (page.state?.unitSize || 1), from = mesh;
    if (!(off > 0)) { why = "How far the solid may be off is a number above 0."; return page.redraw(); }
    const got = method === "standard" ? await work("Making the solid", "facet", +unit, off, repair) : await work("Finding its faces", "rebuild", +unit, off, repair);
    if (!got || !on || mesh !== from) return;
    told = got.said; opening = true;
    page.openStep(got.step, from.name, base(from.name)); page.redraw();
  }
  /** The STEP file of the solid, without opening it. */
  async function step() {
    const off = number(tolerance) * (page.state?.unitSize || 1), from = mesh;
    if (!(off > 0)) { why = "How far the solid may be off is a number above 0."; return page.redraw(); }
    const got = await work("Writing the STEP file", "mesh_step", +unit, off, repair, from.name);
    if (!got || !on || mesh !== from) return;
    told = got.said; page.save(got.step, `${base(from.name)}.step`); page.redraw();
  }
  async function reduce() {
    const n = number(amount), from = mesh;
    if (!(n > 0) || (by === "percent" ? n >= 100 : !Number.isInteger(n))) { why = by === "percent" ? "The share that stays is a number between 0 and 100." : "The triangles that stay are a whole number."; return page.redraw(); }
    const got = await work("Taking triangles out", "reduce_mesh", +unit, n, by === "percent");
    if (!got || !on || mesh !== from) return;
    first ||= { mesh: from, about };
    mesh = { bytes: got.bytes, name: `${base(first.mesh.name)} reduced.stl` }; about = { ...about, triangles: got.triangles }; told = got.said;
    page.redraw();
  }
  const choice = (id, text, value, all, change) => { const x = el("select", { id: "mesh-" + id, onchange: () => { change(x.value); why = ""; page.redraw(); } }, ...all.map(([v, t]) => el("option", { value: v, textContent: t }))); x.value = value; return el("div", { className: "field" }, el("label", { htmlFor: x.id, textContent: text }), x); };
  const typed = (id, text, value, change) => el("div", { className: "field" }, el("label", { htmlFor: "mesh-" + id, textContent: text }), el("input", { type: "text", id: "mesh-" + id, value, spellcheck: false, oninput: e => change(e.target.value) }));
  const me = {
    name: "mesh", given,
    menu: { title: "Create", icon: "hole", items: () => [["import", "Convert Mesh", "A solid from the triangles of an STL file", () => open("solid")], ["import", "Convert STL to STEP", "The solid as a file, without opening it", () => open("step")], ["import", "Reduce Mesh", "The same mesh with fewer triangles, as an STL file", () => open("fewer")]] },
    mode: () => `${want} ${!!mesh} ${!!busy}`,
    changed: opened => { if (!on) return; if (opened && opening) { opening = false; mesh = first = about = null; page.redraw(); } else if (opened) page.close(); },
    closed: () => { on = false; stop(); mesh = first = about = null; why = told = ""; opening = false; },
    render: () => {
      const head = el("h3", { textContent: { solid: "Convert Mesh", step: "Convert STL to STEP", fewer: "Reduce Mesh" }[want] });
      if (busy) return [head, p(`${busy}. A large mesh can take a minute or more.`, "", "mesh-busy"), el("div", { className: "end" }, page.button("Close", () => page.close()), page.button("Stop", () => { stop(); if (!about) mesh = null; page.redraw(); }, true))];
      if (!mesh) return [head, ...(told ? [p(told, "", "mesh-told")] : [p(want === "solid" ? "The solid opens as a design of its own." : "The file itself stays as it is.")]), p(why, "bad", "mesh-why"), el("div", { className: "end" }, page.button("Close", () => page.close()), page.button("Choose an STL file…", choose, !told))];
      const size = about ? [0, 1, 2].map(i => page.length((about.high[i] - about.low[i]) * +unit)).join(" × ") : "";
      const foot = act => [p(why, "bad", "mesh-why"), el("div", { className: "acts" }, page.button("Another file…", choose)), el("div", { className: "end" }, page.button("Close", () => page.close()), act)];
      return [head, p(mesh.name, ""), ...(about ? [el("dl", { className: "facts" }, el("dt", { textContent: "Triangles" }), el("dd", { textContent: plain(about.triangles) }), el("dt", { textContent: "Size" }), el("dd", { textContent: size }))] : []),
        ...(told ? [p(told, "", "mesh-told")] : []),
        ...(first ? [el("div", { className: "acts" }, page.button("Save this file", () => page.save(mesh.bytes, mesh.name)), page.button("Take the first one again", () => { mesh = first.mesh; about = first.about; first = null; told = why = ""; page.redraw(); }))] : []),
        choice("want", "Do", want, [["solid", "Make it a solid"], ["step", "Write it as a STEP file"], ["fewer", "Take triangles out"]], v => { want = v; }),
        choice("unit", "The file is in", unit, UNITS, v => { unit = v; }),
        ...(want !== "fewer" ? [
          ...(want === "step" ? [] : [choice("method", "Its faces", method, [["standard", "Flat, or round where it is drawn straight"], ["reconstruct", "Found again: planes, cylinders, cones, balls, rings"]], v => { method = v; })]),
          typed("tolerance", `Off by no more than, in ${page.state?.units || "mm"}`, tolerance, v => { tolerance = v; }),
          el("div", { className: "field" }, el("label", { className: "tick", htmlFor: "mesh-repair" }, el("input", { type: "checkbox", id: "mesh-repair", checked: repair, onchange: e => { repair = e.target.checked; } }), "Repair mesh first")),
          p(want === "step" ? "Its faces are flat, or round where the mesh is drawn straight. The design that is open stays as it is." : "The solid opens as a design of its own."), ...foot(want === "step" ? page.button("Write the file", step, true) : page.button("Make the solid", solid, true)),
        ] : [
          choice("by", "Keep", by, [["percent", "A share of the triangles"], ["count", "A number of triangles"]], v => { by = v; amount = v === "percent" ? "50" : String(Math.max(1, Math.round((about?.triangles || 2) / 2))); }),
          typed("amount", by === "percent" ? "Per cent that stay" : "Triangles that stay", amount, v => { amount = v; }),
          ...foot(page.button("Take them out", reduce, true)),
        ])];
    },
  };
  return me;
};
