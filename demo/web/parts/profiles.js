// The sections there are for frames, with their dimensions and figures. The engine's side is `profile_figures` of demo/engine/frames.mbt.
import { CHOICES, FIRST, SECTIONS, keepSize, profileOf, standard } from "../profiles.js";

export default page => {
  const { el } = page;
  const chosen = { ...FIRST };
  let on = false, figures = null, why = "", density = "7.85", waits = 0;
  const power = (x, n) => { const v = x / (page.state.unitSize || 1) ** n, e = v ? Math.floor(Math.log10(Math.abs(v))) : 0; return `${v ? +v.toFixed(Math.max(0, Math.min(12, 5 - e))) : 0} ${page.state.units}${["", "", "²", "³", "⁴"][n]}`; };
  async function read() {
    const mine = ++waits, heavy = Number(density.replace(",", "."));
    let got = null, says = "";
    try {
      if (density && !(heavy > 0 && heavy <= 1000)) throw new Error("The density is a number above 0 and at most 1000, in g/cm³.");
      got = await page.call("profile_figures", JSON.stringify({ ...profileOf(chosen), ...(density && { density: heavy * 1000 }) }));
      if (got.error) { says = got.error; got = null; }
    } catch (e) { got = null; says = e.message; }
    if (mine !== waits || !on) return;
    figures = got; why = says; tell();
  }
  /** The figures alone are drawn again while someone types. */
  const table = el("div", { id: "profile-figures" }), said = el("p", { className: "bad", role: "alert" });
  function tell() {
    said.textContent = why;
    const f = figures;
    if (!f) return table.replaceChildren();
    const names = Object.assign({}, ...Object.values(SECTIONS).map(([, all]) => all));
    const rows = [
      ...Object.entries(f.dimensions).map(([k, v]) => [(names[k]?.[0] || k).replace(" (or empty)", ""), k === "flange_slope" ? `${+v.toFixed(4)}°` : page.length(v)]),
      ["Overall", `${page.length(f.width)} × ${page.length(f.height)}`], ["Area", page.area(f.area)],
      ["Centre of gravity", f.centroid.map(x => page.length(Math.abs(x) < 1e-9 ? 0 : x)).join(", ")],
      ["Second moment Ixx", power(f.ixx, 4)], ["Second moment Iyy", power(f.iyy, 4)], ["Product Ixy", power(Math.abs(f.ixy) < 1e-6 ? 0 : f.ixy, 4)],
      ...(f.mass != null ? [["Mass", `${+f.mass.toFixed(4)} kg/m`]] : []),
    ];
    table.replaceChildren(el("h4", { textContent: f.name }), el("dl", { className: "facts" }, ...rows.flatMap(([k, v]) => [el("dt", { textContent: k }), el("dd", { textContent: v })])), el("p", { className: "dim", textContent: "The moments are about its centre of gravity." }));
  }
  function choice([key, label, options, when]) {
    if (when && !when(chosen)) return [];
    if (!options) return [page.field(label, chosen[key], x => { chosen[key] = x; read(); })];
    const id = "profile-" + key, x = el("select", { id, onchange: () => { chosen[key] = x.value; keepSize(chosen); page.redraw(); read(); } }, ...options(chosen).map(([value, textContent]) => el("option", { value, textContent, selected: value === chosen[key] })));
    return [el("div", { className: "field" }, el("label", { htmlFor: id, textContent: label }), x)];
  }
  const me = {
    name: "profiles",
    menu: { title: "Inspect", icon: "measure", items: () => [["frame_member", "Profile Library", "The sections for frames: their dimensions, area, moments and mass", async () => {
      on = true; figures = null; why = ""; page.open(me);
      try { standard.families ||= await page.call("frame_sections"); keepSize(chosen); } catch (e) { why = e.message; }
      if (on) { page.redraw(); read(); }
    }]] },
    changed: () => { if (on) read(); },
    closed: () => { on = false; waits++; },
    render: () => { tell(); return [
      el("h3", { textContent: "Profile Library" }), el("p", { className: "dim", textContent: "To draw one in a sketch, choose Insert Profile under Shapes there." }),
      ...CHOICES.flatMap(choice), page.field("Density, in g/cm³", density, x => { density = x; read(); }, "For the mass. Steel has 7.85."),
      table, said, el("div", { className: "end" }, page.button("Close", () => page.close())),
    ]; },
  };
  return me;
};
