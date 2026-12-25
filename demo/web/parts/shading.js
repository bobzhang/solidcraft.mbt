// The surfaces coloured by what they are looked at for: drafts for a mould, how evenly light runs over
// them, how sharply they bend, and what a tool reaches. The colours are SolidCraft's
// (crates/color/src/analysis.rs); view.js has the shader, demo/engine/inspecting_faces.mbt the numbers.

const GOOD = "rgb(51 191 77)", MIDDLE = "rgb(242 204 38)", BAD = "rgb(217 56 51)", WAYS = { "+Z": [0, 0, 1], "−Z": [0, 0, -1], "+X": [1, 0, 0], "−X": [-1, 0, 0], "+Y": [0, 1, 0], "−Y": [0, -1, 0] };
const KINDS = {
  draft: ["Draft", "Whether the faces lean enough to come out of a mould"],
  zebra: ["Zebra", "The reflections of straight bars of light: a kink in a stripe is one in the surface"],
  environment: ["Environment", "A studio seen in the design as in a mirror"],
  curvature: ["Curvature", "How sharply the surfaces bend"],
  overhang: ["Overhang", "What a 3D printer would have to build over nothing"],
  access: ["Accessibility", "What a straight tool reaches from one side"],
};
export default page => {
  const { el } = page;
  const z = { kind: "draft", way: "+Z", pull: [0, 0, 1], angle: "1", most: "45", stripes: "12", radius: "", turn: "+Z", bars: [0, 0, 1] };
  let on = false, why = "", waits = 0, usual = 0, bends = null;
  const size = () => page.state.unitSize || 1, units = () => page.state.units || "mm";
  const number = (text, label, least, most) => { const x = Number(text.replace(/ *(mm|cm|m|in|ft|deg|°)$/, "")); if (!text.trim() || !(x >= least && x <= most)) throw new Error(`${label} is a number from ${least} to ${most}.`); return x; };

  /** The curvature at every vertex of what is shown; the places of one body have the same. */
  async function measured() {
    const known = new Map(), out = new Map();
    for (const [i, m] of page.view.meshes) {
      if (!known.has(m.positions)) known.set(m.positions, page.numbers("curvatures", i));
      out.set(i, await known.get(m.positions));
    }
    return out;
  }
  async function look() {
    const mine = ++waits, of = page.state;
    why = "";
    try {
      let to;
      if (z.kind === "draft") to = { kind: "draft", pull: z.pull, limit: number(z.angle, "The angle", 0, 90) };
      if (z.kind === "zebra") to = { kind: "zebra", pull: z.bars, limit: number(z.stripes, "The number of stripes", 1, 200) };
      if (z.kind === "environment") to = { kind: "environment" };
      if (z.kind === "curvature") {
        const typed = z.radius.trim() && number(z.radius, "The radius", 0.000001, 1e9) * size();
        bends ||= await measured();
        usual ||= await page.call("usual_radius");
        to = { kind: "curvature", limit: typed || usual, bends };
      }
      if (z.kind === "overhang") to = { kind: "overhang", pull: z.pull, limit: number(z.most, "The angle", 0, 90) };
      if (z.kind === "access") {
        const map = await page.numbers("height_map", ...z.pull);
        if (!map.length) throw new Error("There is nothing to see from there.");
        to = { kind: "access", map };
      }
      if (on && mine === waits && of === page.state) page.view.setShading(to);
    } catch (e) { if (mine === waits) { why = e.message; page.view?.setShading(null); } }
    if (on && mine === waits) page.redraw();
  }
  const row = (color, text) => el("div", { style: "display:flex;align-items:center;gap:8px;margin:4px 0" }, el("span", { style: `flex:none;width:18px;height:14px;border-radius:3px;background:${color}` }), text);
  const field = (id, label, key, dim) => el("div", { className: "field" }, el("label", { htmlFor: "shading-" + id, textContent: label }), el("input", { type: "text", id: "shading-" + id, value: z[key], spellcheck: false, onchange: e => { z[key] = e.target.value; look(); } }), ...(dim ? [el("p", { className: "dim", textContent: dim })] : []));
  const choose = (id, label, value, options, given) => { const x = el("select", { id: "shading-" + id, onchange: () => given(x.value) }, ...options.map(([v, t]) => el("option", { value: v, textContent: t }))); x.value = value; return el("div", { className: "field" }, el("label", { htmlFor: x.id, textContent: label }), x); };
  const way = (label, name, to) => choose("way", label, z[name], [...Object.keys(WAYS).map(k => [k, k]), ...(z[name] === "face" ? [["face", "Square to the face clicked"]] : [])], v => { z[name] = v; z[to] = WAYS[v]; look(); });
  function legend() {
    if (why) return [];
    const mm = x => page.length(x), r = page.view?.shading?.limit;
    if (z.kind === "draft") return [row(GOOD, `Leans ${z.angle}° or more the way it is pulled`), row(MIDDLE, `Leans less than ${z.angle}°`), row(BAD, `Leans ${z.angle}° or more the other way`)];
    if (z.kind === "curvature" && r) return [row("rgb(20 31 115)", "Flat"), row("rgb(135 130 108)", `A radius of ${mm(2 * r)}`), row("rgb(250 230 102)", `A radius of ${mm(r)} or less`)];
    if (z.kind === "overhang") return [row(BAD, `Leans outwards more than ${z.most}° from upright`), el("p", { className: "dim", textContent: "What lies on the plate, at the lowest point of what is shown, is left out." })];
    if (z.kind === "access") return [row(GOOD, "Reached"), row(BAD, "Not reached: something is above it, or it looks away")];
    return [];
  }
  const me = {
    name: "shading",
    menu: { title: "Inspect", icon: "measure", items: () => [["shade", "Surface shading", "Draft, zebra stripes, reflections, curvature, reach of a tool", () => { if (!page.view) return page.say("This needs the 3D view."); on = true; page.open(me); page.redraw(); look(); }]] },
    changed: () => { usual = 0; bends = null; if (on) look(); },
    closed: () => { on = false; waits++; bends = null; page.view?.setShading(null); },
    click: hit => {
      const n = hit.face != null && page.view.flat(hit.body, hit.face);
      if (!n || !["draft", "access", "zebra", "overhang"].includes(z.kind)) return;
      if (z.kind === "zebra") { z.turn = "face"; z.bars = n; } else { z.way = "face"; z.pull = n; }
      look();
    },
    render: () => [
      el("h3", { textContent: "Surface shading" }),
      choose("kind", "Look at", z.kind, Object.entries(KINDS).map(([k, [t]]) => [k, t]), v => { z.kind = v; look(); page.redraw(); }),
      el("p", { className: "dim", textContent: KINDS[z.kind][1] + "." }),
      ...(z.kind === "draft" ? [way("Pulled towards", "way", "pull"), field("angle", "Least angle, in degrees", "angle")] : []),
      ...(z.kind === "overhang" ? [way("Built towards", "way", "pull"), field("most", "Steepest allowed, in degrees from upright", "most")] : []),
      ...(z.kind === "access" ? [way("The tool comes from", "way", "pull")] : []),
      ...(z.kind === "zebra" ? [way("The bars stand along", "turn", "bars"), field("stripes", "Stripes", "stripes")] : []),
      ...(z.kind === "curvature" ? [field("radius", `Sharpest radius, in ${units()}`, "radius", usual ? `Left empty: ${page.length(usual)}, by the size of the design.` : "")] : []),
      ...(["draft", "access", "zebra", "overhang"].includes(z.kind) ? [el("p", { className: "dim", textContent: "Or click a flat face to go square to it." })] : []),
      ...legend(),
      el("p", { className: "bad", id: "shading-why", role: "alert", textContent: why }),
      el("div", { className: "end" }, page.button("Close", () => page.close())),
    ],
  };
  return me;
};
