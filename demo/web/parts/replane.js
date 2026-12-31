// A sketch put on another plane, with what is made from it. The engine's side is demo/engine/replane.mbt.
export default page => {
  const { el } = page;
  let id = null, on = "", offset = "", flip = "", face = null, why = "", asked = 0;
  const step = () => page.state?.features.find(f => String(f.id) === id);
  const planes = () => (page.state?.constructions || []).filter(c => c.kind === "plane").map(c => ["c" + c.id, page.state.features.find(f => String(f.id) === String(c.id))?.name || "Plane"]);
  const text = () => JSON.stringify({ sketch: id, ...(on === "face" ? { face } : on[0] === "c" ? { construct: +on.slice(1) } : { plane: on }), offset, ...(flip ? { flip } : {}) });
  const ready = () => on && (on !== "face" || face);
  function attempt() {
    const mine = ++asked;
    if (!ready()) { page.preview(); return page.redraw(); }
    page.preview("try_replane", text()).then(answer => { if (mine !== asked || id == null) return; why = answer; page.redraw(); });
  }
  const oneOf = (key, label, value, from, given) => el("div", { className: "field" }, el("label", { htmlFor: key, textContent: label }), el("select", { id: key, onchange: e => given(e.target.value) }, ...from.map(([v, textContent]) => el("option", { value: v, textContent, selected: v === value }))));
  const me = {
    name: "replane",
    show(sketch) { page.open(me); id = String(sketch); on = offset = flip = why = ""; face = null; page.redraw(); },
    changed: opened => { if (id != null && (opened || !step())) { id = null; page.close(); } },
    closed: () => { id = null; asked++; },
    back: () => page.close(),
    bodies: () => on === "face" && !face,
    click: hit => {
      if (on !== "face" || face) return;
      const b = page.state.bodies[hit.body];
      if (!b) return;
      face = { body: b.key, face: hit.face, point: hit.point }; why = "";
      attempt();
    },
    render: () => [
      el("h3", { textContent: `${step()?.name || "The sketch"} on another plane` }),
      el("p", { className: "dim", textContent: "What is drawn stays as it is, and what is made from it goes along." }),
      oneOf("replane-on", "Onto", on, [["", "Choose…"], ["XY", "XY"], ["XZ", "XZ"], ["YZ", "YZ"], ...planes(), ["face", "A flat face"]], v => { on = v; face = null; why = ""; attempt(); }),
      ...(on === "face" ? [face ? el("div", { className: "acts" }, page.button("Another face", () => { face = null; why = ""; attempt(); })) : el("p", { className: "dim", id: "replane-click", textContent: "Click a flat face of a body that is there before the sketch." })] : []),
      el("div", { className: "field" }, el("label", { htmlFor: "replane-offset", textContent: `At this distance from it, in ${page.state.units}` }), el("input", { type: "text", id: "replane-offset", value: offset, spellcheck: false, onchange: e => { offset = e.target.value.trim(); attempt(); } })),
      oneOf("replane-flip", "It looks", flip, [["", on === "face" ? "Out of the face" : "The way it does now, turned over if need be"], ["no", "The way the plane does"], ["x", "The other way, turned about x"], ["y", "The other way, turned about y"]], v => { flip = v; attempt(); }),
      el("p", { className: "bad", id: "replane-why", role: "alert", textContent: why }),
      el("div", { className: "end" }, page.button("Cancel", () => page.close()), Object.assign(page.button("OK", async () => {
        try { await page.change("Moving the sketch", "replane", text()); page.close(); } catch (e) { why = e.message; page.redraw(); }
      }, true), { disabled: !ready() || !!why })),
    ],
  };
  return me;
};
