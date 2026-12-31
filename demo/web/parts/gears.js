// Spur gears, ring gears and timing pulleys as components of their own. The engine's side is demo/engine/gears.mbt.
const BELTS = { gt2: "GT2 (2 mm)", htd3m: "HTD 3M", htd5m: "HTD 5M" };
const SPUR = { internal: false, module: 2, teeth: 20, pressure_angle: 20, face_width: 20, profile_shift: 0, backlash: 0, backlash_direction: "thinner", clearance: 0.25, flank_points: 8, rim_thickness: 4, bore_diameter: 0, bore_offset: 0 };
const PULLEY = { profile: "gt2", teeth: 20, belt_width: 6, flanges: true, bore: true, bore_diameter: 5, bore_offset: 0 };
const TURNED = "Its teeth run at a slant, which can't be changed here yet.";

export default page => {
  const { el } = page;
  let on = false, kind = "gear", at = null, list = [], values = { ...SPUR }, typed = {}, sizes = null, widths = {}, own = false, why = "", asks = 0, timer = 0;
  const unit = () => page.state?.unitSize || 1, units = () => page.state?.units || "mm";
  // key, label, least, most, what kind of number, when it is asked for
  const inner = v => v.internal, outer = v => !v.internal;
  const FIELDS = {
    gear: [["module", "Module, in mm", 0.001, 1000, "mm"], ["teeth", "Teeth", 6, 1000, "count"], ["pressure_angle", "Pressure angle, in degrees", 0.1, 35, "angle"], ["face_width", "Width of the gear", 0, 1e6, "length"], ["profile_shift", "Profile shift", -2, 2, "", outer], ["backlash", "Play between the teeth, in mm", 0, 100, "mm"], ["clearance", "Clearance at the root", 0, 0.6, ""], ["flank_points", "Points on each flank", 2, 64, "count"], ["rim_thickness", "Thickness of the rim", 0, 1e6, "length", inner], ["bore_diameter", "Diameter of the axle hole", 0, 1e6, "length", outer], ["bore_offset", "Axle hole off the middle by", -1e6, 1e6, "length", v => !v.internal && +v.bore_diameter > 0]],
    pulley: [["teeth", "Grooves", 10, 200, "count"], ["belt_width", "Width of the belt", 1, 100, "length"], ["bore_diameter", "Diameter of the axle hole", 0, 1e6, "length", v => v.bore], ["bore_offset", "Axle hole off the middle by", -1e6, 1e6, "length", v => v.bore]],
  };
  const fields = () => FIELDS[kind].filter(([, , , , , when]) => !when || when(values));
  const p = (textContent, className = "dim", id = "") => el("p", { className, id, textContent });
  function read() {
    const out = {};
    for (const [key, label, least, most, sort] of fields()) {
      if (key === "rim_thickness" && !(key in typed) && at == null) continue; // the engine makes it twice the module
      if (!(key in typed)) { out[key] = values[key]; continue; }
      const n = typed[key].trim() ? Number(typed[key].trim().replace(",", ".")) : NaN, k = sort === "length" ? unit() : 1, name = label.replace(/, in .*/, "");
      if (!Number.isFinite(n) || (sort === "count" && !Number.isInteger(n))) throw new Error(`${name} is a ${sort === "count" ? "whole " : ""}number.`);
      if (n * k < least - 1e-9 || n * k > most + 1e-9) throw new Error(most >= 1e6 ? `${name} is a number from ${least < 0 ? "minus a million" : least} up.` : `${name}: from ${+(least / k).toPrecision(6)} to ${+(most / k).toPrecision(6)}.`);
      out[key] = n * k;
    }
    if (kind === "gear") { out.internal = values.internal; if (out.backlash > 0) out.backlash_direction = values.backlash_direction; } else Object.assign(out, { profile: values.profile, flanges: values.flanges });
    return out;
  }
  const act = () => (kind === "pulley" ? "pulley" : at != null ? "edit" : "insert");
  const asked = v => JSON.stringify({ act: act(), ...(at != null ? { component: at } : {}), values: v });
  function look(now = false) {
    clearTimeout(timer);
    timer = setTimeout(async () => {
      const mine = ++asks;
      try {
        const v = read();
        why = "";
        if (kind === "gear") { const got = await page.call("gear_sizes", JSON.stringify(v)); if (mine !== asks) return; sizes = got; }
        const no = await page.preview("gear_try", asked(v));
        if (mine !== asks || !on) return;
        why = no || "";
      } catch (e) { if (mine !== asks) return; why = e.message; sizes = null; page.preview(); }
      tell();
    }, now ? 0 : 250);
  }
  /** What changed without drawing the fields again, so that typing goes on. */
  function tell() {
    const a = document.querySelector("#gears-why"), b = document.querySelector("#gears-sizes");
    if (a) a.textContent = why;
    if (b) b.replaceChildren(...rows());
  }
  const rows = () => (sizes ? ["Pitch diameter", "Base diameter", "Tip diameter", "Root diameter"].flatMap((t, i) => [el("dt", { textContent: t }), el("dd", { textContent: `${(sizes[i] / unit()).toFixed(3)} ${units()}` })]) : []);
  function start(what, next = null) {
    kind = what; at = next?.component ?? null; typed = {}; sizes = null; own = false; why = "";
    values = what === "pulley" ? { ...PULLEY } : { ...SPUR, ...(next?.values || {}) };
    page.redraw(); look(true);
  }
  async function open(what) {
    page.open(me); on = true; list = [];
    if (what === "pulley" && !widths.gt2) widths = Object.fromEntries((await page.call("belts")).map(b => [b.id, b.width]));
    if (what === "gear") { const got = await page.call("gears"); if (!on) return; list = got.error ? [] : got; }
    start(what);
  }
  async function done() {
    let v; try { v = read(); } catch (e) { why = e.message; return tell(); }
    const text = asked(v), edit = at != null;
    clearTimeout(timer); asks++;
    try { const got = await page.change(edit ? "Changing the gear" : kind === "gear" ? "Making the gear" : "Making the pulley", "gear", text); page.close(); page.say(edit ? `${got.name} is changed.` : `${got.name} is there, as a part of its own.`); }
    catch (e) { why = e.message; tell(); }
  }
  const set = (key, value) => { values[key] = value; page.redraw(); look(); };
  const tick = (id, label, checked, change) => el("div", { className: "field" }, el("label", { className: "tick", htmlFor: "gears-" + id }, el("input", { type: "checkbox", id: "gears-" + id, checked, onchange: e => change(e.target.checked) }), label));
  const choice = (id, label, value, all, change) => { const x = el("select", { id: "gears-" + id, onchange: () => change(x.value) }, ...all.map(([v, t]) => el("option", { value: v, textContent: t }))); x.value = value; return el("div", { className: "field" }, el("label", { htmlFor: x.id, textContent: label }), x); };
  const shown = ([key, , , , sort]) => (key in typed ? typed[key] : String(+((values[key] ?? 0) / (sort === "length" ? unit() : 1)).toFixed(9)));
  const field = f => el("div", { className: "field" }, el("label", { htmlFor: "gears-" + f[0], textContent: f[4] === "length" ? `${f[1]}, in ${units()}` : f[1] }), el("input", { type: "text", id: "gears-" + f[0], value: shown(f), spellcheck: false, oninput: e => { typed[f[0]] = e.target.value; if (f[0] === "belt_width") own = true; look(); }, onchange: () => { if (["bore_diameter", "backlash", "module"].includes(f[0])) { try { values = { ...values, ...read() }; if (at == null && !("rim_thickness" in typed)) values.rim_thickness = 2 * values.module; } catch {} page.redraw(); } } }));
  const slanted = () => Math.abs(+values.helix_angle || 0) > 0;
  const me = {
    name: "gears",
    menu: { title: "Assembly", icon: "components", items: () => (page.state ? [["motion", "Gear", "A spur or ring gear as a part of its own, or another size for one that is there", () => open("gear")], ["motion", "Timing pulley", "A pulley for a GT2 or HTD belt", () => open("pulley")]] : []) },
    changed: opened => { if (!on) return; if (opened) return page.close(); page.call("gears").then(got => { if (!on || got.error) return; list = got; if (at != null && !list.some(g => g.component === at)) start("gear"); else page.redraw(); }).catch(() => {}); },
    closed: () => { on = false; asks++; clearTimeout(timer); page.preview(); },
    render: () => [
      el("h3", { textContent: kind === "pulley" ? "Timing pulley" : at == null ? "Gear" : "Change a gear" }),
      ...(kind === "pulley" ? [
        choice("profile", "Belt", values.profile, Object.entries(BELTS), v => { values.profile = v; if (!own && widths[v]) { values.belt_width = widths[v]; delete typed.belt_width; } page.redraw(); look(); }),
      ] : [
        ...(list.length ? [choice("which", "Gear", at == null ? "" : String(at), [["", "A new one"], ...list.map(g => [String(g.component), g.name])], v => start("gear", list.find(g => String(g.component) === v)))] : []),
        el("div", { className: "acts" }, page.button("Spur", () => { typed = {}; values = { ...SPUR, module: values.module, rim_thickness: 2 * values.module }; page.redraw(); look(true); }), page.button("Ring", () => { typed = {}; values = { ...SPUR, module: values.module, internal: true, teeth: 40, rim_thickness: 2 * values.module }; page.redraw(); look(true); })),
        tick("internal", "Teeth inside, as a ring", values.internal, v => { if (v && !("rim_thickness" in typed)) values.rim_thickness = 2 * values.module; set("internal", v); }),
      ]),
      ...fields().flatMap(f => [field(f), ...(f[0] === "backlash" && +values.backlash > 0 ? [choice("backlash_direction", "The play makes the teeth", values.backlash_direction, [["thinner", "Thinner"], ["thicker", "Thicker"]], v => set("backlash_direction", v))] : [])]),
      ...(kind === "pulley" ? [tick("flanges", "Rims that keep the belt on", values.flanges, v => set("flanges", v)), tick("bore", "An axle hole", values.bore, v => set("bore", v))] : [el("dl", { className: "facts", id: "gears-sizes" }, ...rows())]),
      ...(slanted() ? [p(TURNED, "warn")] : []),
      p(why, "bad", "gears-why"), el("div", { className: "end" }, page.button("Cancel", () => page.close()), page.button("OK", done, true)),
    ],
  };
  return me;
};
