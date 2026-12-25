// The assembly as a robot for simulators: demo/engine/robot.mbt.
const KINDS = [["urdf", "URDF, for ROS and most simulators"], ["mjcf", "MJCF, for MuJoCo"], ["sdf", "SDF, for Gazebo"]];
const SHAPES = [["auto", "Its own, or a simple one that fits it"], ["mesh", "Its own"], ["box", "A box round it"], ["cylinder", "A cylinder round it"], ["sphere", "A ball round it"], ["none", "Nothing: it touches nothing"]];
const WAYS = [["effort", "Greatest effort", ["N", "N·m"]], ["velocity", "Greatest speed", ["m/s", "rad/s"]], ["damping", "Damping", ["N·s/m", "N·m·s/rad"]], ["friction", "Friction", ["N", "N·m"]]];
const FINE = [["0.5", "Coarse"], ["", "Standard"], ["0.02", "Fine"]];

export default page => {
  const { el } = page;
  const z = { kind: "urdf", name: "", chord: "", mimic: false, prefix: "", effort: "", velocity: "", fixed: false };
  let on = false, why = "", told = "", notes = [], busy = false;
  // What the design says for simulators, the joint's value and the bodies looked at.
  let facts = { joints: [], shapes: {} }, way = "", typed = {}, chosen = [], shape = "auto", unfolded = { joints: false, shapes: false };
  const index = n => page.state.bodies.findIndex(b => b.name === n);
  const values = () => facts.joints.flatMap(j => j.values.map((v, i) => ({ ...v, key: `${j.id} ${i}`, joint: j.id, index: i, title: j.values.length > 1 ? `${j.name}: ${v.name}` : j.name })));
  const value = () => values().find(v => v.key === way);
  const fill = () => { const v = value(); typed = Object.fromEntries(WAYS.map(([k]) => [k, v?.[k] == null ? "" : String(v[k])])); };
  async function read() {
    const of = page.state;
    try { facts = { joints: [], shapes: {}, ...(await page.call("robot_facts")) }; } catch (e) { why = e.message; }
    if (!on || of !== page.state) return;
    if (!value()) way = values()[0]?.key || "";
    fill(); page.redraw();
  }
  const show = () => page.mark({ tints: chosen.map(index).filter(i => i >= 0 && page.view?.meshes.has(i)).map(body => ({ body, faces: new Set(page.view.meshes.get(body).faces), color: [76, 127, 203] })) });
  async function say(what, asked, done) {
    why = told = ""; notes = [];
    try { await page.change(what, "robot_say", JSON.stringify(asked)); told = done; return true; } catch (e) { why = e.message; page.redraw(); return false; }
  }
  function keepWay() {
    const v = value(), asked = { joint: v.joint, index: v.index };
    for (const [key, name] of WAYS) {
      const text = typed[key].trim().replace(",", ".");
      if (!text) continue;
      const n = Number(text), least = key === "effort" || key === "velocity";
      if (!(least ? n > 0 : n >= 0)) { why = `${name} is a number ${least ? "above 0" : "not below 0"}.`; told = ""; return page.redraw(); }
      asked[key] = n;
    }
    say("Changing the joint", asked, `${v.title} is changed.`);
  }
  async function keepShape() {
    const n = chosen.length;
    if (await say("Changing what touches", { bodies: chosen, shape }, `${n === 1 ? chosen[0] : n + " bodies"}: ${SHAPES.find(([k]) => k === shape)[1].toLowerCase()}.`)) { chosen = []; show(); page.redraw(); }
  }
  /** More that a simulator is told; it is kept in the design. */
  function ofJoints() {
    const all = values(), v = value();
    if (!all.length) return [];
    return [el("details", { id: "robot-joints", open: unfolded.joints, ontoggle: e => { unfolded.joints = e.target.open; } }, el("summary", { textContent: "Strength and speed of the joints" }),
      pick("way", "Joint", way, all.map(a => [a.key, a.title]), k => { way = k; fill(); page.redraw(); }),
      ...WAYS.map(([key, name, units]) => page.field(`${name}, in ${units[v?.turns ? 1 : 0]}`, typed[key] || "", x => { typed[key] = x; })),
      el("div", { className: "acts" }, page.button("Keep it in the design", keepWay)))];
  }
  function ofShapes() {
    const given = Object.entries(facts.shapes);
    return [el("details", { id: "robot-shapes", open: unfolded.shapes, ontoggle: e => { unfolded.shapes = e.target.open; } }, el("summary", { textContent: "What bodies touch others with" }),
      el("p", { className: "dim", textContent: chosen.length ? `${chosen.length === 1 ? chosen[0] : chosen.length + " bodies"} chosen.` : "Click the bodies. Simple shapes make a simulator faster." }),
      pick("shape", "They touch with", shape, SHAPES, k => { shape = k; }),
      el("div", { className: "acts" }, Object.assign(page.button("Give it to them", keepShape), { disabled: !chosen.length })),
      ...(given.length ? [el("ul", { className: "list" }, ...given.slice(0, 200).map(([n, k]) => el("li", { textContent: `${n}: ${(SHAPES.find(([s]) => s === k)?.[1] || k).toLowerCase()}` })))] : []))];
  }
  const pick = (id, text, value, choices, given) => el("div", { className: "field" }, el("label", { htmlFor: "robot-" + id, textContent: text }), el("select", { id: "robot-" + id, onchange: e => given(e.target.value) }, ...choices.map(([v, name]) => el("option", { value: v, textContent: name, selected: v === value }))));
  const tick = (id, text, key) => el("div", { className: "tick" }, el("input", { type: "checkbox", id: "robot-" + id, checked: z[key], onchange: e => { z[key] = e.target.checked; } }), el("label", { htmlFor: "robot-" + id, textContent: text }));

  /** A number above 0 that may be left out, or why it isn't one. */
  function above(key, name) {
    const text = z[key].trim().replace(",", ".");
    if (!text) return {};
    if (!(Number(text) > 0)) throw new Error(`${name} is a number above 0.`);
    return { [key]: Number(text) };
  }
  async function save() {
    why = told = ""; notes = [];
    try {
      const asked = { kind: z.kind, name: z.name.trim() || page.state.name || "robot", ...(z.chord ? { chord: +z.chord } : {}), ...(z.kind === "urdf" ? { mimic: z.mimic, mesh_prefix: z.prefix.trim(), ...above("effort", "The effort"), ...above("velocity", "The speed") } : {}), ...(z.kind === "sdf" ? { fixed: z.fixed } : {}) };
      busy = true; page.redraw();
      const made = await page.file("Making the robot", "zip", "robot_file", JSON.stringify(asked));
      told = `Saved: ${made.links} ${made.links === 1 ? "link" : "links"}, ${made.joints} ${made.joints === 1 ? "joint that moves" : "joints that move"}, and their meshes, together in a ZIP file.`; notes = made.notes || [];
    } catch (e) { why = e.message; }
    busy = false;
    if (on) page.redraw();
  }
  const me = {
    exports: () => (page.state?.bodies.length ? [["components", "As a robot", "The parts and joints for a simulator: URDF, MJCF or SDF", () => { on = true; why = told = ""; notes = []; chosen = []; page.open(me); read(); }]] : []),
    changed: opened => { notes = []; if (opened) { told = ""; chosen = []; } else chosen = chosen.filter(n => index(n) >= 0); if (on) read(); },
    closed: () => { on = false; chosen = []; },
    bodies: () => true,
    click: hit => { if (hit.body == null) return; const i = chosen.indexOf(hit.name); if (i >= 0) chosen.splice(i, 1); else chosen.push(hit.name); unfolded.shapes = true; why = told = ""; show(); page.redraw(); },
    render: () => [
      el("h3", { textContent: "As a robot" }),
      el("p", { className: "dim", textContent: "Each component is a part, and each joint a joint of the robot, with its limits. The parts have the weight worked out here, or the one given by hand." }),
      pick("kind", "For", z.kind, KINDS, v => { z.kind = v; page.redraw(); }),
      page.field("Its name", z.name, v => { z.name = v; }, `Empty: ${page.state.name || "robot"}`),
      pick("chord", "Its meshes", z.chord, FINE, v => { z.chord = v; }),
      ...(z.kind === "urdf" ? [tick("mimic", "Joints that follow another one do so in the file", "mimic"), page.field("Before the names of the meshes", z.prefix, v => { z.prefix = v; }, "Such as package://my_robot/. Empty: they lie beside the file."),
        page.field("Greatest effort", z.effort, v => { z.effort = v; }, "In N or N·m, for joints without their own. Empty: 1000."), page.field("Greatest speed", z.velocity, v => { z.velocity = v; }, "In m/s or rad/s, for joints without their own. Empty: 10.")] : []),
      ...(z.kind === "sdf" ? [tick("fixed", "Scenery that never moves", "fixed")] : []),
      el("p", { className: "dim", textContent: "A linked design is one part, pictures are not in the file, and of parts placed more than once only the first has its joints." }),
      ...ofJoints(), ...ofShapes(),
      ...(told ? [el("p", { id: "robot-told", role: "status", textContent: told })] : []), ...(notes.length ? [el("div", { id: "robot-notes", className: "warn" }, el("ul", {}, ...notes.slice(0, 50).map(textContent => el("li", { textContent }))))] : []),
      el("p", { className: "bad", id: "robot-why", role: "alert", textContent: why }),
      el("div", { className: "end" }, page.button("Close", () => page.close()), Object.assign(page.button("Save the robot", save, true), { disabled: busy })),
    ],
  };
  return me;
};
