// The bodies as they are seen, as a DXF of true size: demo/engine/view_dxf.mbt.
export default page => {
  const { el } = page;
  const z = { hidden: false, zero: "target" };
  let why = "", told = [], busy = false;
  async function save() {
    const cam = page.view.cam, [x, y] = cam.basis();
    why = ""; told = []; busy = true;
    page.redraw();
    try {
      const made = await page.file("Drawing the view", "dxf", "view_dxf", JSON.stringify({ x, y, target: cam.target, ...z }));
      const mm = v => page.length(v);
      told = [`Saved: ${made.lines} lines and curves${made.hidden_lines ? `, ${made.hidden_lines} of them behind` : ""}, ${mm(made.size[0])} by ${mm(made.size[1])}.`, ...made.notes];
    } catch (e) { why = e.message; }
    busy = false;
    page.redraw();
  }
  const me = {
    exports: () => (page.view && page.state?.bodies.length ? [["drawings", "The view", "The bodies as they are seen now, as DXF of true size", () => { why = ""; told = []; page.open(me); }]] : []),
    render: () => [
      el("h3", { textContent: "The view as a file" }),
      el("p", { className: "dim", textContent: "Turn the view as the drawing should be. It holds the bodies shown, in true size in millimetres, without sketches and sections." }),
      ...(page.view.cam.fov > 0 ? [el("p", { className: "warn", textContent: "You see it in perspective. The file is a parallel view from the same side." })] : []),
      el("label", { className: "tick", htmlFor: "viewfile-hidden" }, el("input", { type: "checkbox", id: "viewfile-hidden", checked: z.hidden, onchange: e => { z.hidden = e.target.checked; } }), "The lines behind too, dashed"),
      el("div", { className: "field" }, el("label", { htmlFor: "viewfile-zero", textContent: "At 0, 0 lies" }), el("select", { id: "viewfile-zero", onchange: e => { z.zero = e.target.value; } }, ...[["target", "The middle of the view"], ["origin", "The origin of the design"]].map(([value, textContent]) => el("option", { value, textContent, selected: value === z.zero })))),
      ...told.map((textContent, i) => el("p", { role: "status", className: i ? "warn" : "", textContent })), el("p", { className: "bad", id: "viewfile-why", role: "alert", textContent: why }),
      el("div", { className: "end" }, page.button("Close", () => page.close()), Object.assign(page.button("Save as DXF", save, true), { disabled: busy })),
    ],
  };
  return me;
};
