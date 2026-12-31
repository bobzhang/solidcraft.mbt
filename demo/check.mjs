// Rebuild every sample design at every setting SolidCraft was asked for its numbers at, and
// compare: node demo/check.mjs [name…]   (after demo/build.sh)
// Without a name, also: deleting curves of a sketch takes those curves and no others, moving
// and repeating them puts every one where it belongs, and renaming the parameters of a design changes no body.
import fs from "node:fs";

const web = new URL("web/", import.meta.url), designs = new URL("designs/", web), names = process.argv.slice(2);
const module = await WebAssembly.compile(fs.readFileSync(new URL("engine.wasm", web)), { builtins: ["js-string"], importedStringConstants: "_" });
const near = (a, b) => Math.abs(a - b) <= 1e-6 * Math.max(Math.abs(b), 1e-9);
let failed = 0;
for (const file of fs.readdirSync(designs).filter(f => f.endsWith(".reference.json") && (!names.length || names.some(n => f.includes(n))))) {
  const name = file.slice(0, -".reference.json".length), bytes = fs.readFileSync(new URL(name + ".solidcraft", designs));
  const reference = JSON.parse(fs.readFileSync(new URL(file, designs)));
  const engine = (await WebAssembly.instantiate(module, {})).exports;
  engine.reserve(bytes.length);
  new Uint8Array(engine.memory.buffer, 0, bytes.length).set(bytes);
  const error = engine.open(bytes.length, name);
  if (error) { console.log(`${name}: ${error}`); failed++; continue; }
  const typed = Object.fromEntries(JSON.parse(engine.state()).params.filter(p => p.user).map(p => [p.name, p.expression]));
  for (const { set, bodies } of [{ set: {}, bodies: reference.bodies }, ...(reference.settings || [])]) {
    const changed = Object.keys(set), refused = changed.length ? engine.set_all(JSON.stringify(set)) : "";
    const state = JSON.parse(engine.state()), measures = JSON.parse(engine.measures()), wrong = [];
    for (const [body, [volume, area, ...counts]] of Object.entries(bodies)) {
      const i = state.bodies.findIndex(b => b.name === body), m = measures[i] || {};
      if (!(m.volume != null && near(m.volume, volume) && near(m.area, area) && [m.faces, m.edges, m.vertices].join() === counts.join()))
        wrong.push(`  ${body}: ${state.bodies[i]?.note || `volume ${m.volume}, not ${volume}; area ${m.area}, not ${area}; ${m.faces}/${m.edges}/${m.vertices}, not ${counts.join("/")}`}`);
    }
    const total = Object.keys(bodies).length, extra = state.bodies.length - total;
    console.log(`${name} ${changed.map(k => `${k}=${set[k]}`).join(" ") || "as saved"}: ${total - wrong.length} of ${total} bodies as in SolidCraft${extra > 0 ? `, ${extra} too many` : ""}${refused ? `; refused: ${refused}` : ""}`);
    if (wrong.length || extra || refused) failed++;
    for (const w of wrong.slice(0, 5)) console.log(w);
    if (changed.length) engine.set_all(JSON.stringify(Object.fromEntries(changed.map(k => [k, typed[k]]))));
  }
}
if (!names.length) {
  let designsTried = 0, renamed = 0, lost = 0;
  for (const file of fs.readdirSync(designs).filter(f => f.endsWith(".solidcraft"))) {
    const bytes = fs.readFileSync(new URL(file, designs)), engine = (await WebAssembly.instantiate(module, {})).exports;
    engine.reserve(bytes.length);
    new Uint8Array(engine.memory.buffer, 0, bytes.length).set(bytes);
    if (engine.open(bytes.length, file)) continue;
    const now = () => { const s = JSON.parse(engine.state()); return { user: s.params.filter(p => p.user), bodies: engine.measures(), list: engine.params_csv() }; };
    const before = now();
    if (!before.user.length) continue;
    designsTried++;
    const act = asked => engine.param(JSON.stringify(asked)), users = p => JSON.parse(engine.param_users(p.name)).length;
    for (const [i, p] of before.user.slice(0, 5).entries()) {
      renamed++;
      const used = users(p), why = act({ act: "edit", name: p.name, to: `other_${i}`, comment: p.comment }), after = now(), there = after.user.find(q => q.name === `other_${i}`);
      const gone = used && !act({ act: "delete", name: `other_${i}` });
      if (why || gone || after.bodies !== before.bodies || after.user.length !== before.user.length || there?.value !== p.value || users(there) !== used) { if (!lost++) console.log(`${file}: renaming ${p.name} ${why || (gone ? "let it be deleted though it is used" : "changed the design")}`); break; }
      engine.undo();
    }
    // The list it gives out, taken in again, changes nothing.
    const why = act({ act: "import", text: before.list }), after = now();
    if (why || after.bodies !== before.bodies || after.list !== before.list) { lost++; console.log(`${file}: importing its own parameters ${why || "changed it"}`); }
  }
  console.log(`parameters: ${renamed} renamed in ${designsTried} designs, ${lost} losses`);
  if (lost || renamed < 5) failed++;
  const engine = (await WebAssembly.instantiate(module, {})).exports, empty = Buffer.from('{"features":[]}');
  // The files of a perforated sheet lack its holes: that is said with every one of them, and only then.
  const corners = [[0, 0], [60, 0], [60, 40], [0, 40]].map((pos, i) => ({ id: `p${i}`, pos, fixed: false })), sides = corners.map((_, i) => ({ id: `l${i}`, type: "line", a: i, b: (i + 1) % 4, construction: false }));
  const sheet = Buffer.from(JSON.stringify({ format: "solidcraft/95", name: "sheet", next_id: 10, params: [], units: "mm", sheet: { active: "M", rules: [{ name: "M", thickness: "2 mm", bend_radius: "2 mm", k_factor: "0.44", gap: "2 mm", relief_width: "Thickness", relief_depth: "Thickness * 0.5", corner_relief: "Thickness * 4.0", corner_relief_shape: "notch", hem_gap: "0.01 mm" }] }, features: [
    { id: 1, name: "S1", type: "sketch", plane: { type: "origin", name: "XY" }, sketch: { constraints: [], counters: {}, points: corners, curves: sides } },
    { id: 2, name: "S2", type: "sheet_base", sketch: 1, profiles: { type: "all" }, body_names: ["Grille"], flip: true },
    { id: 3, name: "S3", type: "sheet_perforate", diameter: "3", pitch: "9" }, { id: 4, name: "S4", type: "box", corner: [100, 0, 0], length: "5", width: "5", height: "5", operation: "new_body", body_names: ["Block"] }] }));
  engine.reserve(sheet.length);
  new Uint8Array(engine.memory.buffer, 0, sheet.length).set(sheet);
  const unread = engine.open(sheet.length, "sheet"), both = unread ? [] : JSON.parse(engine.state()).bodies.map(b => b.name), says = [];
  for (const kind of ["step", "stl", "3mf", "obj"]) for (const name of both) says.push([engine.export(kind, JSON.stringify([both.indexOf(name)])), engine.exported() > 0, engine.export_lacks() === (name === "Grille" ? "The holes of the perforation of Grille are not in the file." : "")]);
  const right = says.length === 8 && says.every(([why, made, said]) => !why && made && said);
  console.log(`perforated sheet: ${right ? "every file says that it lacks the holes" : `${unread} ${both} ${JSON.stringify(says)}`}`);
  if (!right) failed++;
  // So does a sheet of a drawing, once it has a view.
  const blank = JSON.parse(engine.drawing_do('{"do":"new","seed":5}')), on = { drawing: blank.drawing, sheet: blank.sheet }, lacking = () => JSON.parse(engine.drawing_show(JSON.stringify(on))).missing;
  const without = lacking(), based = JSON.parse(engine.drawing_do(JSON.stringify({ do: "base", ...on, direction: "top", at: [200, 150], scale: "1:1", seed: 6 }))), full = lacking();
  const told = !based.error && without?.length === 0 && full?.join() === "the holes of the perforation of Grille";
  console.log(`perforated sheet: ${told ? "its drawing says so too" : `its drawing: ${JSON.stringify([blank, without, based, full])}`}`);
  if (!told) failed++;
  // The same numbers in every run.
  let seed = 7;
  const random = n => (seed = (seed * 48271) % 2147483647) % n;
  const act = (what, asked) => engine.sketch_do(JSON.stringify({ do: what, ...asked }));
  const drawn = () => JSON.parse(engine.sketch_state());
  const same = (a, b) => JSON.stringify(a.map(c => c.path)) === JSON.stringify(b.map(c => c.path));
  // A sketch of its own with a few chains of lines and splines; why not, or "".
  const sketched = () => {
    engine.reserve(empty.length);
    new Uint8Array(engine.memory.buffer, 0, empty.length).set(empty);
    const error = engine.open(empty.length, "sketch") || engine.sketch_begin('{"plane":"XY"}');
    if (error) return error;
    for (let k = 1 + random(4); k > 0; k--) {
      // From a new place or from a point that is there.
      const points = Array.from({ length: 2 + random(4) }, () => ({ x: 1 + random(400) / 4, y: 1 + random(400) / 4 }));
      const there = drawn().points, p = random(2 * there.length);
      if (p > 0 && p < there.length) points[0] = { x: there[p].at[0], y: there[p].at[1], p };
      act(random(4) ? "line" : "spline", { points });
    }
    return "";
  };
  let wrong = 0, tried = 0;
  for (let round = 0; round < 300; round++) {
    const error = sketched();
    if (error) { console.log(`sketch: ${error}`); wrong++; break; }
    const before = drawn(), curves = before.curves.map((_, i) => i).filter(() => !random(3));
    if (!curves.length || curves.length === before.curves.length) continue;
    tried++;
    const refused = act("delete", { curves, points: [], constraints: [] }), after = drawn();
    const left = before.curves.filter((_, i) => !curves.includes(i));
    engine.sketch_step(true);
    const back = drawn();
    if (refused || !same(after.curves, left) || !same(back.curves, before.curves)) {
      if (!wrong++) console.log(`sketch: of ${before.curves.length} curves ${curves.length} were deleted and ${after.curves.length} are left ${refused}`);
    }
  }
  console.log(`sketches: ${tried - wrong} of ${tried} times only the deleted curves went`);
  if (wrong || tried < 100) failed++;
  // Moving, copying, turning, scaling and patterns: every chosen curve is where it belongs, no
  // curve is lost, the size typed is kept, and undo brings everything back.
  let shifted = 0, off = 0;
  const flat = c => c.path.flat(), close = (a, b) => a.length === b.length && a.every((x, i) => Math.abs(x - b[i]) < 1e-5);
  const put = (c, by, turn = 0, at = [0, 0], factor = 1) => flat({ path: c.path.map(([x, y]) => {
    const [u, v] = [x - at[0], y - at[1]];
    return [at[0] + factor * (u * Math.cos(turn) - v * Math.sin(turn)) + by[0], at[1] + factor * (u * Math.sin(turn) + v * Math.cos(turn)) + by[1]];
  }) });
  for (let round = 0; round < 300; round++) {
    const error = sketched();
    if (error) { console.log(`sketch: ${error}`); off++; break; }
    const before = drawn(), curves = before.curves.map((_, i) => i).filter(() => !random(2));
    if (!curves.length) continue;
    const kind = ["move", "copy", "turn", "scale", "rows", "round"][round % 6], chosen = curves.map(i => before.curves[i]);
    const by = [1 + random(90), random(60) - 30], at = [random(50), random(50)], n = 2 + random(4), turn = (10 + random(300)) * Math.PI / 180;
    const ask = { curves, points: [], at: { x: at[0], y: at[1] } };
    const [what, more, wanted] = {
      move: ["move", { by: { x: by[0], y: by[1] } }, () => chosen.map(c => put(c, by))],
      copy: ["move", { by: { x: by[0], y: by[1] }, copy: true }, () => chosen.map(c => put(c, by))],
      turn: ["move", { angle: `${turn * 180 / Math.PI} deg` }, () => chosen.map(c => put(c, [0, 0], turn, at))],
      scale: ["scale", { factor: "1.5" }, () => chosen.map(c => put(c, [0, 0], 0, at, 1.5))],
      rows: ["rows", { count: n, spacing: "130", count2: 2, spacing2: "140" }, () => Array.from({ length: 2 * n - 1 }, (_, i) => chosen.map(c => put(c, [130 * ((i + 1) % n), 140 * Math.floor((i + 1) / n)]))).flat()],
      round: ["round", { count: n, angle: "360 deg" }, () => Array.from({ length: n - 1 }, (_, i) => chosen.map(c => put(c, [0, 0], 2 * Math.PI * (i + 1) / n, at))).flat()],
    }[kind];
    shifted++;
    const refused = act(what, { ...ask, ...more }), after = drawn(), adds = !["move", "turn", "scale"].includes(kind), all = refused ? [] : wanted();
    const count = before.curves.length + (adds ? all.length : 0), paths = after.curves.map(flat);
    const lost = all.filter(w => !paths.some(p => close(p, w))).length, stay = !adds || before.curves.every((c, i) => close(flat(c), paths[i]));
    if (!refused) engine.sketch_step(true);
    const back = same(drawn().curves, before.curves);
    if (refused || after.curves.length !== count || lost || !stay || !back) {
      if (off++ < 3) console.log(`sketch, ${kind} of ${curves.length} from ${before.curves.length} curves: ${refused || `${after.curves.length} curves for ${count}, ${lost} not where they belong${stay ? "" : ", others changed"}${back ? "" : ", undo differs"}`}`);
    }
  }
  console.log(`sketches: ${shifted - off} of ${shifted} times moving, scaling and repeating did what was asked`);
  if (off || shifted < 100) failed++;
  // What is done to a spline or a line and taken back again leaves the sketch as it was; lines
  // merged into one cover what they covered.
  let there = 0, strays = 0;
  for (let round = 0; round < 200; round++) {
    const error = sketched();
    if (error) { console.log(`sketch: ${error}`); strays++; break; }
    const before = drawn(), said = (what, ok, why) => { there++; if (!ok && strays++ < 3) console.log(`sketch: ${what}: ${why || "changed something else"}`); };
    const spline = before.curves.findIndex(c => c.spline), line = before.curves.findIndex(c => c.kind === "line");
    for (const [what, i] of [["handles", spline], ["reverse", spline], ["endless", line]]) if (i >= 0) {
      const why = act(what, { curves: [i] }) || act(what, { curves: [i] }), after = drawn();
      said(what, !why && after.points.length === before.points.length && after.curves.length === before.curves.length && after.curves.every((c, k) => close(flat(c), flat(before.curves[k]))), why);
    }
    // Two pieces of one line beside the drawing, and a third that turns off.
    const x = 200 + random(50), y = random(50), dx = 5 + random(20), dy = random(20) - 10, n = before.curves.length;
    act("line", { points: [{ x, y }, { x: x + dx, y: y + dy }, { x: x + 3 * dx, y: y + 3 * dy }, { x: x + 3 * dx, y: y + 50 }] });
    const why = act("merge", { curves: [n, n + 1] }), after = drawn(), refused = act("merge", { curves: [n, n + 1] });
    said("merge", !why && refused && after.curves.length === n + 2 && same(after.curves.slice(0, n), before.curves) && close(flat(after.curves[n]), [x, y, x + 3 * dx, y + 3 * dy]), why);
  }
  console.log(`sketches: ${there - strays} of ${there} times splines and lines came back or merged as they should`);
  if (strays || there < 200) failed++;
  // The outline of a plate with a hole, drawn into a sketch on it or below it: it stays with the
  // plate when its sizes change, and opening the sketch again and writing it back changes nothing.
  let plates = 0, astray = 0;
  for (let round = 0; round < 40; round++) {
    const sizes = () => ({ w: 20 + random(40), h: 20 + random(30), d: 3 + random(7), t: 4 + random(16), k: 3 + random(6) }), first = sizes(), then = sizes();
    const e = (await WebAssembly.instantiate(module, {})).exports, plain = Buffer.from('{"format":"solidcraft/99","name":"plate","units":"mm","next_id":1,"params":[],"features":[]}');
    const must = why => { if (why) throw new Error(why); }, act = (what, o) => must(e.sketch_do(JSON.stringify({ do: what, ...o }))), state = () => JSON.parse(e.state());
    const extrude = (step, distance) => must(e.add(JSON.stringify({ kind: "extrude", title: "Extrude", edges: [], bodies: [], spots: [], face: null, regions: null, fields: { sketch: String(state().features[step].id), extent: "distance", distance, operation: "new_body", direction: "positive", wall: "solid", taper: "0 deg" } })));
    const set = v => must(e.set_all(JSON.stringify(Object.fromEntries(Object.entries(v).map(([k, x]) => [k, `${x} mm`])))));
    const holds = (v, when) => {
      state();
      const area = v.w * v.h - Math.PI * v.d * v.d / 4, is = JSON.parse(e.measures()).map(m => m.volume), wanted = [area * v.t, area * v.k];
      if (is.length !== 2 || is.some((x, i) => !near(x, wanted[i]))) throw new Error(`${when}: ${is}, not ${wanted}`);
    };
    plates++;
    try {
      e.reserve(plain.length);
      new Uint8Array(e.memory.buffer, 0, plain.length).set(plain);
      must(e.open(plain.length, "plate"));
      for (const [name, x] of Object.entries(first)) must(e.param(JSON.stringify({ act: "add", name, expression: `${x} mm`, unit: "mm", comment: "" })));
      must(e.sketch_begin('{"plane":"XY"}'));
      act("rectangle", { a: { x: 0, y: 0, p: 0 }, b: { x: first.w, y: first.h } });
      const lines = JSON.parse(e.sketch_state()).curves, along = i => lines.findIndex(c => Math.abs(c.path[0][i] - c.path[1][i]) > 1e-6);
      act("dimension", { curves: [along(0)], points: [], x: 5, y: -5, value: "w" });
      act("dimension", { curves: [along(1)], points: [], x: -5, y: 5, value: "h" });
      act("circle", { c: { x: 8, y: 8 }, rim: { x: 8 + first.d / 2, y: 8 } });
      act("dimension", { curves: [4], points: [], x: 12, y: 12, value: "d" });
      act("constrain", { kind: "fix", curves: [], points: [JSON.parse(e.sketch_state()).curves[4].points[0]] });
      must(e.sketch_end(true));
      extrude(0, "t");
      const face = { body: state().bodies[0].key, face: JSON.parse(e.faces(0)).findIndex(f => f.name.endsWith(":top")), point: [first.w - 1, first.h - 1, first.t] };
      must(e.sketch_begin(JSON.stringify(round % 2 ? { face } : { plane: "XY" })));
      act("project", { face });
      must(e.sketch_end(true));
      extrude(2, "k");
      holds(first, "made");
      set(then);
      holds(then, "changed");
      must(e.sketch_begin(JSON.stringify({ sketch: String(state().features[2].id) })));
      must(e.sketch_end(true));
      holds(then, "written back");
      set(first);
      holds(first, "changed back");
    } catch (why) { if (astray++ < 3) console.log(`outline: ${why.message}`); }
  }
  console.log(`outlines: ${plates - astray} of ${plates} plates took their outline along`);
  if (astray) failed++;
  // A curve from formulas: it keeps them, with what is joined to its end, when the design is
  // saved, opened again and changed; a formula that can't be worked out changes nothing.
  try {
    const e = (await WebAssembly.instantiate(module, {})).exports, must = why => { if (why) throw new Error(why); };
    const open = bytes => { e.reserve(bytes.length); new Uint8Array(e.memory.buffer, 0, bytes.length).set(bytes); must(e.open(bytes.length, "curve")); };
    const curve = (fy, end, curves = []) => e.sketch_do(JSON.stringify({ do: "equation", plain: true, fy, start: "0", end, tolerance: "0.01 mm", curves })), now = () => JSON.parse(e.sketch_state());
    open(Buffer.from('{"format":"solidcraft/99","name":"curve","units":"mm","next_id":1,"params":[],"features":[]}'));
    must(e.sketch_begin('{"plane":"XY"}'));
    must(curve("a * sin(x * 12)", "30").includes("a") ? "" : "an unknown name was taken");
    must(curve("5 * sin(x * 12)", "30"));
    must(e.sketch_do(JSON.stringify({ do: "line", points: [{ x: 30, y: 0, p: now().curves[0].ends[1] }, { x: 30, y: 20 }] })));
    must(e.sketch_end(true));
    const n = e.save();
    open(new Uint8Array(e.memory.buffer, 0, n).slice());
    must(e.sketch_begin(JSON.stringify({ sketch: String(JSON.parse(e.state()).features[0].id) })));
    if (now().formulas[0]?.fy !== "5 * sin(x * 12)") throw new Error("the formulas are gone");
    const before = JSON.stringify(now().curves);
    if (!curve("1 / 0", "30", [0]) || JSON.stringify(now().curves) !== before) throw new Error("a bad formula changed the curve");
    must(curve("5 * sin(x * 12)", "45", [0]));
    if (Math.abs(now().curves[1].path[0][0] - 45) > 1e-6) throw new Error("the line did not stay on its end");
    must(e.sketch_end(true));
    console.log("formulas: a curve keeps them, and what is joined to it");
  } catch (why) { console.log(`formulas: ${why.message}`); failed++; }
  // The history: steps moved, grouped and copied. What is refused leaves the design as it was,
  // and undo brings everything back.
  let histories = 0, refusals = 0, broken = 0;
  for (const file of fs.readdirSync(designs).filter(f => f.endsWith(".solidcraft"))) {
    const bytes = fs.readFileSync(new URL(file, designs)), engine = (await WebAssembly.instantiate(module, {})).exports;
    if (bytes.length > 3e5) continue;
    engine.reserve(bytes.length);
    new Uint8Array(engine.memory.buffer, 0, bytes.length).set(bytes);
    if (engine.open(bytes.length, file)) continue;
    const saved = () => { const n = engine.save(); return Buffer.from(new Uint8Array(engine.memory.buffer, 0, n).slice()).toString(); };
    const steps = () => JSON.parse(engine.state()).features, n = steps().length, before = saved(), bodies = engine.measures();
    if (n < 2) continue;
    for (let k = 0; k < 8; k++) {
      const i = random(n), more = i + 1 < n ? [i, i + 1] : [i], ask = [{ act: "move", steps: [i], before: random(n + 1) }, { act: "group", steps: more }, { act: "paste", steps: more, by: [0, 0, 500] }, { act: "move", steps: more, before: random(n + 1) }][k % 4];
      const why = engine.history(JSON.stringify(ask)), after = saved(), count = steps().length;
      if (why ? after !== before : ask.act === "group" ? engine.measures() !== bodies : count !== n + (ask.act === "paste" ? more.length : 0)) { if (broken++ < 3) console.log(`${file}: ${JSON.stringify(ask)} ${why || "went wrong"}`); }
      if (why) refusals++; else { histories++; if (after !== before) engine.undo(); }
      steps();
      if (saved() !== before || engine.measures() !== bodies) { if (broken++ < 3) console.log(`${file}: undo of ${JSON.stringify(ask)} differs`); break; }
    }
  }
  console.log(`history: ${histories} changes, ${refusals} refused, ${broken} wrong`);
  if (broken || histories < 5) failed++;
}
// A letter as SolidCraft itself wrote it, and two lines of text turned and set about their middle.
{
  const e = (await WebAssembly.instantiate(module, {})).exports, given = JSON.parse(fs.readFileSync(new URL("letter.json", import.meta.url)));
  const put = (bytes, take) => { e.reserve(bytes.length); new Uint8Array(e.memory.buffer, 0, bytes.length).set(bytes); const why = take(bytes.length); if (why) throw new Error(why); };
  const wrong = [], check = (what, ok) => { if (!ok) wrong.push(what); };
  try {
    put(Buffer.from('{"format":"solidcraft/99","name":"text","units":"mm","next_id":1,"params":[],"features":[]}'), n => e.open(n, "text"));
    put(fs.readFileSync(new URL("web/fonts/liberation-sans/LiberationSans-Regular.ttf", import.meta.url)), n => e.sketch_font(n));
    const lay = (text, x, y, height, angle, align) => {
      const why = e.sketch_begin('{"plane":"XY"}') || e.sketch_do(JSON.stringify({ do: "text", text, at: { x, y }, height: `${height} mm`, angle: `${angle} deg`, align }));
      if (why) throw new Error(why);
      const state = JSON.parse(e.sketch_state());
      e.sketch_end(false);
      return state;
    };
    const near = (a, b) => a.length === b.length && a.every((v, i) => Math.hypot(v[0] - b[i][0], v[1] - b[i][1]) < 1e-9);
    const { source: s, points, curves } = given, own = lay(s.text, s.at[0], s.at[1], s.height, 0, "left");
    check("the points of the letter", near(own.points.slice(1).map(p => p.at), points));
    check("the curves of the letter", own.curves.length === curves.length && own.curves.every((c, i) => (c.kind === "line") === (curves[i].length === 2)));
    const plain = lay("Hi\nMoon", 0, 0, 10, 0, "left").points.slice(1).map(p => p.at), turned = lay("Hi\nMoon", 3, 4, 10, 90, "left").points.slice(1).map(p => p.at);
    check("text turned by a right angle", near(turned, plain.map(([x, y]) => [3 - y, 4 + x])));
    const middle = lay("Moon", 0, 0, 10, 0, "center").points.slice(1).map(p => p.at), right = lay("Moon", 0, 0, 10, 0, "right").points.slice(1).map(p => p.at), left = lay("Moon", 0, 0, 10, 0, "left").points.slice(1).map(p => p.at);
    check("text about its middle", near(middle, left.map((p, i) => [(p[0] + right[i][0]) / 2, p[1]])) && right.every(p => p[0] < 0));
  } catch (why) { wrong.push(why.message); }
  console.log(wrong.length ? `text differs: ${wrong.join("; ")}` : "text: the letters stand as SolidCraft sets them");
  if (wrong.length) failed++;
}
// What is hidden in the page is hidden in the file it saves, and nothing else in it changes.
{
  let tries = 0, wrong = 0;
  for (const name of ["enclosure", "stage1", "tumblers"]) for (let round = 0; round < 2; round++) {
    const e = (await WebAssembly.instantiate(module, {})).exports, load = bytes => { e.reserve(bytes.length); new Uint8Array(e.memory.buffer, 0, bytes.length).set(bytes); return e.open(bytes.length, name) ? null : JSON.parse(e.state()); };
    const file = () => { const n = e.save(); return Buffer.from(new Uint8Array(e.memory.buffer, 0, n)); }, others = state => JSON.stringify({ ...state, bodies: state.bodies.map(b => ({ ...b, shown: 0, revision: 0, own: 0 })) }) + e.measures();
    const path = new URL(name + ".solidcraft", designs);
    if (!fs.existsSync(path)) continue;
    const before = load(fs.readFileSync(path)), as = others(before), shown = Object.fromEntries(before.bodies.map((b, i) => [b.key, (i + round) % 2 === 0]));
    const told = e.keep_view(JSON.stringify({ bodies: shown, constructions: [] })), after = load(file());
    tries++;
    if (told || !after || others(after) !== as || after.bodies.some(b => b.shown !== shown[b.key])) { wrong++; console.log(`hidden: ${name}: ${told || "it came back otherwise"}`); }
  }
  console.log(`hidden: ${tries - wrong} of ${tries} designs came back with the same bodies hidden`);
  if (wrong || !tries) failed++;
}
// Views made beside the page's engine come into the design as one step to undo, and never over a newer change.
{
  const wrong = [], check = (what, good) => { if (!good) wrong.push(what); }, path = new URL("enclosure.solidcraft", designs);
  const start = async () => (await WebAssembly.instantiate(module, {})).exports, give = (e, b) => { e.reserve(b.length); new Uint8Array(e.memory.buffer, 0, b.length).set(b); return b.length; };
  const file = e => { const n = e.save(); return Buffer.from(new Uint8Array(e.memory.buffer, 0, n)); }, kept = e => JSON.parse(e.drawing_text()).drawings;
  const page = await start(), beside = await start();
  page.open(give(page, fs.readFileSync(path)), "enclosure"); page.state();
  const same = (a, b) => a.equals(b), plain = file(page), from = kept(page);
  check("the design is taken over", beside.drawing_design(give(beside, plain)) === "");
  const added = beside.drawing_do(JSON.stringify({ seed: 7, do: "new", name: "Beside", paper: "a4", projection: "first" })), to = kept(beside);
  check(`a drawing beside it: ${added}`, to.length === from.length + 1);
  check("the page's design is as before", same(file(page), plain));
  check("it comes into the page", page.drawing_keep(JSON.stringify({ from, to })) === "" && JSON.stringify(kept(page)) === JSON.stringify(to));
  const now = file(page);
  check("a late answer is refused", page.drawing_keep(JSON.stringify({ from, to: [] })) !== "" && same(file(page), now));
  page.undo(); check("one undo takes it out", same(file(page), plain));
  console.log(wrong.length ? `drawings differ: ${wrong.join("; ")}` : "drawings: made beside the page's engine, they come in as one step and never over a newer change");
  if (wrong.length) failed++;
}
// The page's two fonts are there, a sheet shows its dimensions with them, reads the same once saved and opened again, and names a dimension whose hole is gone.
{
  const wrong = [], check = (what, good) => { if (!good) wrong.push(what); }, J = JSON.stringify;
  const [letters, signs] = ["liberation-sans/LiberationSans-Regular.ttf", "drawing-symbols/SolidCraftDrawingSymbols.ttf"].map(f => fs.readFileSync(new URL("web/fonts/" + f, import.meta.url)));
  const start = async bytes => { const e = (await WebAssembly.instantiate(module, {})).exports, give = b => { e.reserve(b.length); new Uint8Array(e.memory.buffer, 0, b.length).set(b); }; give(Buffer.concat([letters, signs])); check("the fonts can be read", e.drawing_fonts(letters.length, signs.length) === ""); give(bytes); check("it opens", e.open(bytes.length, "plate") === ""); e.state(); return e; };
  const e = await start(fs.readFileSync(new URL("plate.solidcraft", designs))), act = o => JSON.parse(e.drawing_do(J({ seed: 11 + o.n, ...o })));
  const made = act({ n: 0, do: "new", paper: "a3", projection: "third" }), on = { drawing: made.drawing, sheet: made.sheet }, based = act({ n: 1, do: "base", ...on, direction: "top", at: [200, 150], scale: "1:1" });
  const show = e => JSON.parse(e.drawing_show(J(on))), view = show(e).views[0], [l, b, r, t] = view.box, at = (x, y) => [l + x * (r - l) / 90, b + y * (t - b) / 60];
  const put = act({ n: 2, do: "dimension", drawing: on.drawing, view: view.id, picks: [at(12.75, 10), at(82.75, 10)], at: at(45, -10), direction: "horizontal", other_side: false, decimals: 2 }), before = show(e);
  check(`a dimension from hole to hole: ${J([based, put, before.missing])}`, before.dimensions.length === 1 && !before.missing.length);
  const again = await start(Buffer.from(new Uint8Array(e.memory.buffer, 0, e.save())));
  check("it reads the same once opened again", J(show(again)) === J(before));
  // What is drawn on the sheet: shapes, a fill, a pattern that SolidCraft 0.70 may refuse, a symbol. It is there once saved and opened again, and one undo takes one step.
  const draws = (n, what, more) => act({ n, do: what, ...on, ...more }), of = s => J([s.shapes, s.fills, s.symbols, s.placed, s.at_risk]), step = e => (e.undo(), e.state(), show(e));
  const plate = draws(20, "shape", { shape: "rectangle", points: [[20, 230], [60, 260]] }), round = draws(21, "shape", { shape: "circle", points: [[40, 245], [45, 245]] }), filled = draws(22, "fill", { at: [25, 235], look: "lines" });
  const own = draws(23, "symbol", { name: "Mark", text: true }), placed = draws(24, "place_symbol", { symbol: own.symbol, at: [100, 245], scale: 0.5, angle: 30, answers: { text: "A" } }), now = show(e), reread = show(await start(Buffer.from(new Uint8Array(e.memory.buffer, 0, e.save()))));
  check(`drawn on a sheet: ${J([plate, round, filled, own, placed])}`, now.shapes.length === 5 && now.fills.length === 1 && now.fills[0].box && now.placed.length === 1 && now.placed[0].answers.text === "A" && !now.at_risk.length && !now.left_out.length);
  check("it is there once opened again", of(reread) === of(now));
  const bricks = new TextEncoder().encode("*UP,Upright\n90, 0,0, 0,5\n\n"); e.reserve(bricks.length); new Uint8Array(e.memory.buffer, 0, bricks.length).set(bricks);
  const taken = JSON.parse(e.drawing_give(bricks.length, J({ seed: 40, do: "patterns", drawing: on.drawing }))), risky = act({ n: 25, do: "set_fill", drawing: on.drawing, fill: filled.fill, look: taken.patterns?.[0] });
  check(`a fill that may be refused is named: ${J([taken, risky])}`, J(show(e).at_risk) === J([filled.fill]));
  step(e); step(e); check("undone, all is as before", of(show(e)) === of(now));
  for (let i = 0; i < 5; i++) step(e);
  check("and the sheet is as it was", J(show(e)) === J(before));
  // The drawing as a file of its own (.scdwg): opened in the same design without that drawing, it is the same again; a drawing of another design is refused.
  { const why = e.drawing_file("own", J({ drawing: on.drawing, design: "plate.solidcraft" })), own = Buffer.from(new Uint8Array(e.memory.buffer, 0, e.exported())), bare = await start(fs.readFileSync(new URL("plate.solidcraft", designs)));
    const take = (design, bytes) => { bare.reserve(bytes.length); new Uint8Array(bare.memory.buffer, 0, bytes.length).set(bytes); return JSON.parse(bare.drawing_give(bytes.length, J({ seed: 60, do: "open_file", design }))); };
    const other = take("lid.solidcraft", own), kept = JSON.parse(bare.drawings()).drawings.length, back = take("plate.sc", own);
    check(`a drawing in a file of its own: ${J([why, own.length, other, kept, back])}`, why === "" && /drawing of plate, not of lid/.test(other.error) && !kept && back.drawing === on.drawing && J(show(bare)) === J(before)); }
  // Settings of the drawing, the sheet and the dimension: on the sheet, the same once opened again, and gone with three undos; a size that is none changes nothing.
  { const before = show(e), asIs = J(before), id = before.dimensions[0].id, told = () => { const o = JSON.parse(e.drawing_inspect(J({ ...on, id }))); return o.text || o.error; }, was = told(), set = (n, what, to, more = {}) => act({ n, do: "tune_" + what, drawing: on.drawing, ...more, to });
    const made = [set(70, "drawing", { units: "in", text_height: 5 }), set(71, "sheet", { paper: "a2", portrait: true }, { sheet: on.sheet }), set(72, "dimension", { tolerance: { plus: 0.01, minus: 0.02 }, decimals: 3 }, { dimension: id })], after = show(e), seen = told();
    const no = set(73, "sheet", { paper: "a99" }, { sheet: on.sheet }), again = show(await start(Buffer.from(new Uint8Array(e.memory.buffer, 0, e.save()))));
    check(`settings: ${J([was, seen, made, no, after.size, after.dimensions])}`, !made.some(m => m.error) && J(after.size) === "[420,594]" && seen !== was && /2\.756/.test(seen) && !!no.error && J(show(e)) === J(after) && J(again) === J(after));
    e.undo(); e.state(); e.undo(); e.state(); e.undo(); e.state(); check("settings undone, all is as before", J(show(e)) === asIs); }
  e.suppress(JSON.parse(e.state()).features.findIndex(f => f.name === "Hole3"), true); e.state();
  const without = show(e);
  const named = [...without.missing, ...without.left_out];
  check(`a dimension without its hole is named: ${J(named)}`, !without.dimensions.length && named.length === 1 && /dimension/.test(named[0]));
  // The flat pattern of a bent sheet as a view: from its edge to its bend, saved and opened again, and with the history rolled back.
  const bent = await start(Buffer.from('{"format":"solidcraft/99","name":"flange","units":"mm","next_id":91,"params":[],"features":[{"id":6,"name":"Sketch6","type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"points":[{"id":"p0","pos":[0,0]},{"id":"p1","pos":[100,0]},{"id":"p2","pos":[100,60]},{"id":"p3","pos":[0,60]}],"curves":[{"id":"s0","type":"line","a":0,"b":1,"construction":false},{"id":"s1","type":"line","a":1,"b":2,"construction":false},{"id":"s2","type":"line","a":2,"b":3,"construction":false},{"id":"s3","type":"line","a":3,"b":0,"construction":false}],"constraints":[]}},{"sketch":6,"profiles":{"type":"all"},"rule":"Sheet1","type":"sheet_base","id":80,"name":"sheet_base1","suppressed":false,"body_names":["Body1"]},{"edges":[[100,30,2]],"edge_names":["F80:top|F80:side:s1"],"height":"25 mm","angle":"90 deg","position":"inside","type":"sheet_flange","id":90,"name":"sheet_flange1","suppressed":false}],"sheet":{"rules":[{"name":"Sheet1","thickness":"2 mm","k_factor":"0.44","bend_radius":"2 mm"}],"active":"Sheet1"}}')), flat = o => JSON.parse(bent.drawing_do(J({ seed: 41 + o.n, ...o })));
  const sheet = flat({ n: 0, do: "new", paper: "a3", projection: "third" }), page = { drawing: sheet.drawing, sheet: sheet.sheet }, look = e => JSON.parse(e.drawing_show(J(page))), offered = look(bent).flats;
  const added = flat({ n: 1, do: "flat", ...page, body: "Body1", lie: "0", scale: "1:1" }), [fl, fb, fr, ft] = look(bent).views[0].box, across = flat({ n: 2, do: "dimension", drawing: page.drawing, view: added.view, picks: [[fl, (fb + ft) / 2], [fr, (fb + ft) / 2]], at: [(fl + fr) / 2, fb - 10], direction: "horizontal", other_side: false, decimals: 2 }), whole = look(bent);
  check(`the flat pattern of a sheet with a flange: ${J([offered, added, across, whole.missing, whole.dimensions])}`, J(offered) === '["Body1"]' && whole.dimensions.length === 1 && !whole.missing.length && Math.abs(whole.dimensions[0].box[2] - whole.dimensions[0].box[0] - 121.5239) < 0.001);
  check("its flat pattern reads the same once opened again", J(look(await start(Buffer.from(new Uint8Array(bent.memory.buffer, 0, bent.save()))))) === J(whole));
  bent.marker(1); check("its flat pattern stays with the history rolled back", J(look(bent)) === J(whole));
  console.log(wrong.length ? `a sheet's dimensions: ${wrong.join("; ")}` : "a sheet shows its dimensions with the page's fonts, the same once opened again, and names one whose hole is gone; the flat pattern of a bent sheet too");
  if (wrong.length) failed++;
}
// An arm turning on a plate follows it, undo puts both back, and trying the joint changes nothing. Where the joints can't be solved, it is said.
{
  const wrong = [], check = (what, good) => { if (!good) wrong.push(what); };
  const box = (id, component, size, body, d) => ({ type: "box", id, name: `Box${id}`, suppressed: false, component, corner: [0, 0, 0], length: size[0], width: size[1], height: size[2], operation: "new_body", body_names: [body], param_names: [0, 1, 2].map(i => `d${d + i}`) });
  const hole = (id, component, x, y, d) => ({ type: "cylinder", id, name: `Cylinder${id}`, suppressed: false, component, base: [x, y, -1], axis: [0, 0, 1], radius: "5", height: "20", operation: "cut", name_kept_by: [], param_names: [`d${d}`, `d${d + 1}`] });
  const design = { format: "solidcraft/98", name: "arm", units: "mm", next_id: 101, params: [], features: [box(1, 1, ["60", "40", "10"], "Plate", 1), hole(2, 1, 20, 20, 4), box(3, 2, ["50", "20", "8"], "Arm", 6), hole(4, 2, 10, 10, 9)],
    components: [{ id: 1, name: "Plate" }, { id: 2, name: "Arm" }],
    occurrences: [{"id": 51, "component": 1, "parent": 0, "name": "Plate:1", "transform": [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]], "grounded": true}, {"id": 52, "component": 2, "parent": 0, "name": "Arm:1", "transform": [[-1, 0, 0, 0], [0, 1, 0, 0], [0, 0, -1, 0], [30, 10, 18, 1]]}],
    assembly: { joints: [{"id": 100, "name": "Revolute Joint1", "kind": "revolute", "a": {"occurrence": 52, "snap": {"type": "circle_center", "pick": [10, 10, 8], "face": "F4:side", "end": "F3:+z", "x": [0, 1, 0]}}, "b": {"occurrence": 51, "snap": {"type": "circle_center", "pick": [20, 20, 10], "face": "F2:side", "end": "F1:+z", "x": [0, 1, 0]}}, "values": [0], "limits": [null], "offset": 0, "offset_xy": [0, 0], "angle": 0}] } };
  const start = async design => {
    const e = (await WebAssembly.instantiate(module, {})).exports, b = Buffer.from(JSON.stringify(design)); e.reserve(b.length); new Uint8Array(e.memory.buffer, 0, b.length).set(b);
    check("the arm opens", e.open(b.length, "arm") === ""); e.state();
    const file = () => { const n = e.save(); return Buffer.from(new Uint8Array(e.memory.buffer, 0, n)).toString(); };
    return { e, file, up: () => JSON.parse(file()).occurrences[1].transform[3][2], why: () => JSON.parse(e.state()).unsettled };
  };
  const { e, file, up, why } = await start(design), was = file(), at = up();
  check("trying to turn it", e.joint_try_drive(100, 0, "40") === ""); e.untry(); check("a try leaves nothing", file() === was);
  check("the plate gets thicker", e.set("d3", "15") === ""); check("the arm goes along", near(up(), at + 5) && why() === ""); e.undo(); check("undo puts it back", file() === was);
  const captured = { ...design, features: [...design.features, { type: "capture_position", id: 60, name: "Capture1", suppressed: false, moves: [] }] };
  const posed = await start(captured);
  posed.e.set("d3", "15"); check("the arm goes along after a captured position", near(posed.up(), at + 5) && posed.why() === ""); posed.e.undo(); check("and back", posed.up() === at);
  const held = await start({ ...captured, assembly: { ...design.assembly, joints: design.assembly.joints.map(j => ({ ...j, starts_at: 60 })) } });
  held.e.set("d3", "15"); check("why the arm stays is said", held.up() === at && held.why() !== ""); held.e.undo(); check("and no longer after undo", held.why() === "");
  console.log(wrong.length ? `joints differ: ${wrong.join("; ")}` : "joints: a part follows what it is joined to, and undo puts it back");
  if (wrong.length) failed++;
}
// A screw of the library goes into both holes of a plate and gets longer there; each is one undo, and what is tried leaves nothing.
// The plate's triangles are made the same plate again, by both ways, and with fewer of them it is still a mesh.
{
  const wrong = [], check = (what, good) => { if (!good) wrong.push(what); }, J = JSON.stringify;
  const plate = { format: "solidcraft/99", name: "plate", units: "mm", next_id: 9, params: [], features: [{ type: "box", id: 1, name: "Box1", suppressed: false, corner: [0, 0, 0], length: "80", width: "40", height: "12", operation: "new_body", body_names: ["Plate"], param_names: ["d1", "d2", "d3"] },
    ...[20, 60].map((x, i) => ({ type: "cylinder", id: 2 + i, name: `Cylinder${i + 1}`, suppressed: false, radius: "3.3", height: "30", base: [x, 20, -5], axis: [0, 0, 1], operation: "cut" }))] };
  const begin = async bytes => { const e = (await WebAssembly.instantiate(module, {})).exports; if (bytes) { give(e, bytes); check("it opens", e.open(bytes.length, "plate") === ""); e.state(); } return e; };
  const give = (e, b) => { e.reserve(b.length); new Uint8Array(e.memory.buffer, 0, b.length).set(b); }, file = e => { const n = e.save(); return Buffer.from(new Uint8Array(e.memory.buffer, 0, n)).toString(); };
  const e = await begin(Buffer.from(J(plate))), was = file(e), key = JSON.parse(e.state()).bodies[0].key, sizes = e => (e.state(), JSON.parse(e.measures())), whole = sizes(e)[0].volume;
  const walls = JSON.parse(e.faces(0)).flatMap((f, i) => (/cylind/i.test(J(f)) ? [i] : [])), picks = walls.map((face, i) => ({ body: key, face, point: [23.3 + 40 * i, 20, 11] })), screw = J({ family: "socket_head_cap_screw", size: "M6", length: 20, grade: "8.8", picks });
  check(`two walls: ${J(walls)}`, walls.length === 2);
  check("the hole tells the size", JSON.parse(e.part_hole(J({ family: "socket_head_cap_screw", picks }))).size === "M6");
  check("trying a screw", e.standard_part_try(screw) === ""); e.untry(); check("a try leaves nothing", file(e) === was);
  const made = JSON.parse(e.standard_part(screw)), after = file(e), all = sizes(e); check(`two screws: ${J(made)}`, made.places === 2 && all.length === 3 && near(all[1].volume, 966.1423709569966) && JSON.parse(after).occurrences.map(o => Math.round(o.transform[3][0] * 1e6) / 1e6).join() === "20,60");
  check("in the file", file(await begin(Buffer.from(after))) === after && JSON.parse(e.standard_parts())[0].size === "M6");
  const longer = e.standard_part(J({ component: made.component, size: "M6", length: 30, thread: "cosmetic" })); check(`a longer one: ${longer}`, longer.startsWith("{") && near(sizes(e)[1].volume, 1248.8857097800783));
  e.undo(); check("undo makes it short again", file(e) === after); e.undo(); check("and takes it out", file(e) === was);
  check("a mesh of it", e.export("stl", "[0]") === ""); const stl = Buffer.from(new Uint8Array(e.memory.buffer, 0, e.exported()));
  for (const call of ["facet", "rebuild"]) {
    const m = await begin(); give(m, stl); const got = m[call](stl.length, 1, 0.05, false); if (!got.startsWith("{")) { check(`${call}: ${got}`, false); continue; }
    const again = await begin(Buffer.from(J({ format: "solidcraft/99", name: "mesh", units: "mm", next_id: 2, params: [], features: [{ type: "import", id: 1, name: "Import1", file: "plate.stl", step: JSON.parse(got).step, suppressed: false }] }))), now = sizes(again);
    check(`${call} makes the plate: ${J(now)}`, now.length === 1 && now[0].faces === 8 && Math.abs(now[0].volume - whole) < 1);
  }
  { const m = await begin(); give(m, stl); const got = m.mesh_step(stl.length, 1, 0.05, false, "plate.stl"), step = got.startsWith("{") ? JSON.parse(got).step : ""; check(`a STEP file of it: ${got.slice(0, 80)}`, /^ISO-10303-21/.test(step)); const again = await begin(Buffer.from(J({ format: "solidcraft/99", name: "mesh", units: "mm", next_id: 2, params: [], features: [{ type: "import", id: 1, name: "Import1", file: "plate.step", step, suppressed: false }] }))), now = sizes(again); check("the STEP file has the plate", now.length === 1 && Math.abs(now[0].volume - whole) < 1); }
  { const set = J({ family: "socket_head_cap_screw", size: "M6", length: 20, grade: "8.8", picks: [], point: [100, 5, 30], direction: [1, 0, 0] }), got = e.standard_part(set); check(`a screw at a typed place: ${got}`, got.startsWith("{") && JSON.parse(file(e)).occurrences.some(o => o.transform[3].slice(0, 3).join() === "100,5,30")); e.undo(); check("and gone", file(e) === was);
    const suited = e.standard_part(J({ family: "socket_head_cap_screw", size: "M6", grade: "8.8", picks, auto_length: true, through_bolt: true })); check(`a length to suit: ${suited}`, suited.startsWith("{")); }
  { const m = await begin(); give(m, stl); const got = m.reduce_mesh(stl.length, 1, 50, true), n = got.startsWith("{") ? JSON.parse(got).triangles : 0, less = Buffer.from(new Uint8Array(m.memory.buffer, 0, m.exported())); check(`fewer triangles: ${got}`, n > 0 && n < stl.readUInt32LE(80) && less.readUInt32LE(80) === n && less.length === 84 + 50 * n); }
  console.log(wrong.length ? `standard parts and meshes differ: ${wrong.join("; ")}` : "a screw sits in each hole it is given, takes another length there and goes with undo; a mesh becomes the solid it was made from");
  if (wrong.length) failed++;
}
// A weld where two plates meet is in the file and comes back from it, stands with its bead, and each change is one undo;
// what is only shown leaves nothing, and a kind that can't be laid is refused and changes nothing.
{
  const wrong = [], check = (what, good) => { if (!good) wrong.push(what); }, J = JSON.stringify;
  const slab = (id, name, corner, [l, w, h]) => ({ type: "box", id, name: `Box${id}`, suppressed: false, corner, length: l, width: w, height: h, operation: "new_body", body_names: [name], param_names: [0, 1, 2].map(k => `d${id * 3 + k}`) });
  const tee = { format: "solidcraft/99", name: "tee", units: "mm", next_id: 9, params: [], features: [slab(1, "Base", [0, 0, 0], ["100", "60", "10"]), slab(2, "Web", [0, 26, 10], ["100", "8", "40"])] };
  const begin = async bytes => { const e = (await WebAssembly.instantiate(module, {})).exports; e.reserve(bytes.length); new Uint8Array(e.memory.buffer, 0, bytes.length).set(bytes); check("it opens", e.open(bytes.length, "tee") === ""); e.state(); return e; };
  const file = e => { const n = e.save(); return Buffer.from(new Uint8Array(e.memory.buffer, 0, n)).toString(); }, list = e => JSON.parse(e.weld_list());
  const e = await begin(Buffer.from(J(tee))), was = file(e), key = JSON.parse(e.state()).bodies[0].key, face = JSON.parse(e.faces(0)).findIndex(f => f.name === "F1:+z");
  const lay = (weld, more = {}) => J({ act: "lay", weld: { weld_type: "fillet", size: { z: "5" }, size_by_leg: true, face: "flat", process: "135", ...weld }, picks: [{ body: key, face, point: [60, 26, 10] }], ...more });
  const tried = JSON.parse(e.weld_preview(lay({}))); check(`shown first: ${tried.error}`, tried.places?.length > 0 && file(e) === was);
  const made = e.weld(lay({})), after = file(e), one = list(e).welds; check(`laid: ${made}`, made.startsWith("{") && one.length === 1 && one[0].status === "built" && one[0].places.length > 0 && JSON.parse(after).welds?.[0].settings.size.z === 5);
  const again = await begin(Buffer.from(after)); check("in the file", file(again) === after && list(again).welds[0]?.status === "built");
  const id = one[0]?.id, step = (what, text, good) => { const before = file(e), got = e.weld(J(text)); check(`${what}: ${got}`, (got === "" || got.startsWith("{")) && good(JSON.parse(file(e)))); e.undo(); check(`undo of: ${what}`, file(e) === before); };
  step("suppress", { act: "suppress", ids: [id], on: true }, () => list(e).welds[0].status === "suppressed");
  step("data", { act: "edit", ids: [id], set: { wps: "WPS-017" }, clear: ["process"] }, d => d.welds[0].settings.wps === "WPS-017" && !d.welds[0].settings.process);
  step("class", { act: "class", class: "EXC2" }, d => d.weld_execution_class === "EXC2"); step("order", { act: "order", ids: [id] }, () => list(e).order.length === 1); step("delete", { act: "delete", ids: [id] }, d => !d.welds?.length);
  const no = e.weld(lay({ weld_type: "butt", size: {} })); check(`a butt weld is refused: ${no}`, no !== "" && !no.startsWith("{") && file(e) === after);
  { const twice = e.weld(J({ act: "copy", id, offset: [0, 0, 0] })); check(`a copy in place: ${twice}`, /twice/.test(twice) && file(e) === after); }
  step("its bead a body", { act: "bodies", ids: [id] }, d => d.features.length === 3 && list(e).welds[0].status === "converted");
  step("a look", { act: "look", id, look: { colour: [200, 30, 30], font_size: 20 } }, d => d.welds[0].settings.symbol_look?.font_size === 20); step("all looks", { act: "look", look: { line_width: 2 } }, d => d.weld_symbol_look?.line_width === 2);
  step("a place", { act: "place", id, offset: [2, 30, -4], along: 0.25 }, d => J(d.welds[0].symbol_place) === J({ offset: [2, 30, -4], along: 0.25 })); step("hidden", { act: "show", ids: [id], on: false }, d => J(d.visibility?.hidden_weld_symbols) === J([id])); step("its symbol deleted", { act: "symbols", ids: [id], on: false }, d => d.welds[0].symbol_deleted === true);
  check("the list as a file", /"W1"|"1"/.test(JSON.parse(e.weld_file("csv")).text ?? "")); e.undo(); check("undo takes it out", file(e) === was);
  console.log(wrong.length ? `welds differ: ${wrong.join("; ")}` : "a weld is in the file, stands with its bead when it is opened again, and goes with undo");
  if (wrong.length) failed++;
}
// Named views, notes and properties are in the file, come back from it, and one undo takes each out.
{
  const wrong = [], check = (what, good) => { if (!good) wrong.push(what); }, path = new URL("enclosure.solidcraft", designs);
  const start = async bytes => { const e = (await WebAssembly.instantiate(module, {})).exports; e.reserve(bytes.length); new Uint8Array(e.memory.buffer, 0, bytes.length).set(bytes); check("it opens", e.open(bytes.length, "enclosure") === ""); e.state(); return e; };
  const file = e => { const n = e.save(); return Buffer.from(new Uint8Array(e.memory.buffer, 0, n)); }, e = await start(fs.readFileSync(path));
  const camera = { target: [1, 2, 3], yaw: 0.5, pitch: 0.25, distance: 150, fov: 0 };
  for (const [what, asked] of Object.entries({ "a view": { do: "view", name: "Mine", camera }, home: { do: "home", camera }, "a note": { do: "note", anchor: [1, 2, 3], text: "Mine" }, "a property": { do: "properties", values: { author: "Mine" } } })) {
    const was = file(e), before = e.keepsakes();
    check(what, e.keepsake(JSON.stringify(asked)) === "" && e.keepsakes() !== before);
    const now = file(e);
    check(`${what} comes back`, (await start(now)).keepsakes() === e.keepsakes());
    e.undo(); check(`undo of ${what}`, file(e).equals(was));
    e.redo(); check(`redo of ${what}`, file(e).equals(now));
  }
  console.log(wrong.length ? `kept beside the shape: not so: ${wrong.join("; ")}` : "named views, notes and properties come back from the file, and undo takes them out");
  if (wrong.length) failed++;
}
// Materials, colours of faces, groups of bodies and exploded views are in the file, come back from it, change no shape, and one undo takes each out.
{
  const wrong = [], check = (what, good) => { if (!good) wrong.push(what); };
  const box = (id, component, body, y) => ({ type: "box", id, name: `Box${id}`, suppressed: false, component, corner: [0, y, 0], length: "20", width: "10", height: "5", operation: "new_body", body_names: [body], param_names: [0, 1, 2].map(i => `d${id * 3 + i}`) });
  const place = (id, component, x) => ({ id, component, parent: 0, name: `P${component}:1`, transform: [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [x, 0, 0, 1]] });
  const design = { format: "solidcraft/99", name: "looks", units: "mm", next_id: 60, params: [], features: [box(1, 0, "A", 0), box(2, 0, "B", 30), box(3, 1, "C", 60), box(4, 2, "D", 90)], components: [{ id: 1, name: "P1" }, { id: 2, name: "P2" }], occurrences: [place(51, 1, 0), place(52, 2, 40)] };
  const start = async bytes => { const e = (await WebAssembly.instantiate(module, {})).exports; e.reserve(bytes.length); new Uint8Array(e.memory.buffer, 0, bytes.length).set(bytes); check("it opens", e.open(bytes.length, "looks") === ""); e.state(); return e; };
  const file = e => { const n = e.save(); return Buffer.from(new Uint8Array(e.memory.buffer, 0, n)); }, e = await start(Buffer.from(JSON.stringify(design)));
  const seen = e => { const s = JSON.parse(e.state()); return JSON.stringify([s.bodies.map(b => [b.name, b.color, b.faceLooks]), s.folders, JSON.parse(e.materials()), JSON.parse(e.exploded_views())]); }, shapes = e.measures();
  for (const [what, call, asked] of [["a material", "material", { do: "assign", bodies: [0], material: "Brass" }], ["a material of its own", "material", { do: "create", name: "Wax", density: 0.9, color: [1, 200, 30] }], ["the colour of a face", "paint_face", { body: 1, face: 0, point: [10, 35, 0], color: [255, 0, 0], opacity: 1 }], ["a group", "body_folder", { do: "create", bodies: [0, 1], name: "Mine" }], ["an exploded view", "explode", { do: "create", name: "Mine" }]]) {
    const was = file(e), before = seen(e), why = e[call](JSON.stringify(asked)), after = seen(e), now = file(e);
    check(`${what} ${why}`, why === "" && after !== before && !now.equals(was));
    const again = await start(now);
    check(`${what} comes back`, seen(again) === after && file(again).equals(now)); check(`${what} changes no shape`, e.measures() === shapes && again.measures() === shapes);
    e.undo(); check(`undo of ${what}`, file(e).equals(was) && seen(e) === before);
    e.redo(); check(`redo of ${what}`, file(e).equals(now) && seen(e) === after);
  }
  console.log(wrong.length ? `looks and groups: not so: ${wrong.join("; ")}` : "materials, colours of faces, groups and exploded views come back from the file, and undo takes them out");
  if (wrong.length) failed++;
}
// What is cut and pasted keeps its sizes, and a component made a file of its own is whole in that file.
{
  const wrong = [], check = (what, good) => { if (!good) wrong.push(what); };
  const start = async bytes => { const e = (await WebAssembly.instantiate(module, {})).exports; e.reserve(bytes.length); new Uint8Array(e.memory.buffer, 0, bytes.length).set(bytes); check("it opens", e.open(bytes.length, "parts") === ""); e.state(); return e; };
  const got = (e, n) => Buffer.from(new Uint8Array(e.memory.buffer, 0, n)), file = e => got(e, e.save()), volumes = e => JSON.parse(e.measures()).map(m => +m.volume.toFixed(6)).join();
  const box = (id, component) => ({ type: "box", id, name: `Box${id}`, suppressed: false, component, corner: [0, 0, 0], length: "20", width: "10", height: "5", operation: "new_body", body_names: [`B${id}`], param_names: [0, 1, 2].map(i => `d${id * 3 + i}`) });
  const place = (id, component, x) => ({ id, component, parent: 0, name: `P${component}:1`, transform: [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [x, 0, 0, 1]] });
  const e = await start(Buffer.from(JSON.stringify({ format: "solidcraft/99", name: "parts", units: "mm", next_id: 90, params: [{ name: "w", expr: "24", unit: "mm" }], features: [box(1, 50), box(2, 51)], components: [{ id: 50, name: "Bolt", parent: 0 }, { id: 51, name: "Twin", parent: 0 }], occurrences: [place(52, 50, 0), place(53, 51, 40)] })));
  const act = o => e.sketch_do(JSON.stringify(o)), sketch = () => JSON.parse(e.sketch_state()), all = { curves: [0, 1, 2, 3], points: [] };
  check("a sketch", [e.sketch_begin('{"plane":"XY"}'), act({ do: "rectangle", a: { x: 5, y: 5 }, b: { x: 30, y: 15 } }), act({ do: "dimension", curves: [0], points: [], x: 10, y: 0, value: "w" }), act({ do: "dimension", curves: [1], points: [], x: 40, y: 10, value: "8" })].every(x => x === ""));
  const drawn = sketch(), clip = JSON.parse(e.sketch_copy(JSON.stringify(all)));
  check("cut", act({ do: "delete", ...all, constraints: [] }) === "" && sketch().curves.length === 0);
  check("pasted", act({ do: "paste", clip, kin: "sketch", steps: 0 }) === ""); const back = sketch();
  check("the same places", JSON.stringify(back.curves.map(c => c.path)) === JSON.stringify(drawn.curves.map(c => c.path)));
  check("the same sizes", JSON.stringify(back.constraints.map(c => c.label)) === JSON.stringify(drawn.constraints.map(c => c.label)));
  check("kept", e.sketch_end(true) === ""); e.state();
  const again = await start(file(e)), d = JSON.parse(file(again)); check("w is still in it", d.params.some(p => p.model && p.expr === "w") && d.features.at(-1).sketch.curves.length === 4);
  const was = file(e), whole = volumes(e), change = o => e.component(JSON.stringify(o)), made = JSON.parse(change({ act: "extract", component: 50, path: "Bolt.sc" }));
  check("the same bodies", volumes(e) === whole); e.used_file("Bolt.sc"); const own = await start(got(e, e.exported()));
  check("whole in its file", volumes(own) === "1000" && JSON.parse(own.state()).features.length === 1);
  check("its equal is found", made.copies.join() === "51" && JSON.parse(change({ act: "replace_with_link", component: 50, components: [51] })).notes.length === 0 && volumes(e) === whole);
  e.undo(); e.undo(); check("undone", file(e).equals(was));
  console.log(wrong.length ? `cut, paste and parts of their own: not so: ${wrong.join("; ")}` : "what is cut and pasted keeps its sizes, and a component made a file is whole in it");
  if (wrong.length) failed++;
}
// Another name for a body and other units change no size, and undo takes them back.
{
  const wrong = [], check = (what, good) => { if (!good) wrong.push(what); }, e = (await WebAssembly.instantiate(module, {})).exports;
  const text = Buffer.from(JSON.stringify({ format: "solidcraft/99", name: "named", units: "mm", next_id: 9, params: [{ name: "w", expr: "25.4", unit: "" }], features: [{ type: "box", id: 1, name: "Box1", suppressed: false, corner: [0, 0, 0], length: "w", width: "10", height: "5/2", operation: "new_body", body_names: ["A"], param_names: ["d1", "d2", "d3"] }, { type: "fillet", id: 2, name: "Fillet2", suppressed: false, edges: [{ body: "A", point: [0, 0, 1.25] }], radius: "1", param_names: ["d4"] }] }));
  e.reserve(text.length); new Uint8Array(e.memory.buffer, 0, text.length).set(text); check("it opens", e.open(text.length, "named") === "");
  const file = () => Buffer.from(new Uint8Array(e.memory.buffer, 0, e.save())).toString(), state = () => JSON.parse(e.state()), volume = () => JSON.parse(e.measures())[0].volume;
  state(); const was = file(), size = volume();
  check("a name", e.rename_body(0, "Lid") === "" && state().bodies[0].name === "Lid" && Math.abs(volume() - size) < 1e-9 && !file().includes('"A"'));
  check("inches", e.change_units("in") === "" && state().units === "in" && Math.abs(volume() - size) < 1e-6);
  check("no such unit", e.change_units("px") !== "" && state().units === "in");
  e.undo(); e.undo(); check("undone", file() === was);
  console.log(wrong.length ? `names and units: not so: ${wrong.join("; ")}` : "another name for a body and other units change no size, and undo takes them back");
  if (wrong.length) failed++;
}
// Going back to an earlier state is a change that undo takes back, and what can't be gone back to
// leaves the design alone; kept selections and groups of parameters are in the file.
{
  const wrong = [], check = (what, good) => { if (!good) wrong.push(what); }, e = (await WebAssembly.instantiate(module, {})).exports;
  const put = bytes => { e.reserve(bytes.length); new Uint8Array(e.memory.buffer, 0, bytes.length).set(bytes); return bytes.length; };
  const text = Buffer.from(JSON.stringify({ format: "solidcraft/99", name: "back", units: "mm", next_id: 9, params: [{ name: "w", expr: "20", unit: "mm" }, { name: "h", expr: "5", unit: "mm" }], features: [{ type: "box", id: 1, name: "Box1", suppressed: false, corner: [0, 0, 0], length: "w", width: "10", height: "h", operation: "new_body", body_names: ["A"], param_names: ["d1", "d2", "d3"] }] }));
  check("it opens", e.open(put(text), "back") === ""); e.state();
  const file = () => Buffer.from(new Uint8Array(e.memory.buffer, 0, e.save())), volume = () => (e.state(), JSON.parse(e.measures())[0].volume), all = () => file().toString();
  const first = file(); check("a change", e.set("w", "40") === "" && Math.abs(volume() - 2000) < 1e-6); const second = file();
  check("back", e.go_back_to(put(first)) === "" && file().equals(first) && Math.abs(volume() - 1000) < 1e-6);
  e.undo(); check("undone", file().equals(second) && Math.abs(volume() - 2000) < 1e-6);
  check("no design", e.go_back_to(put(Buffer.from("not a design"))) !== "" && file().equals(second) && Math.abs(volume() - 2000) < 1e-6);
  const group = o => e.param(JSON.stringify({ act: "group", name: "", label: "", group: 0, ...o }));
  check("a group", group({ do: "create", label: "Size", name: "w" }) === "" && JSON.parse(all()).user_parameter_groups.members.w === 9);
  check("moved", e.param(JSON.stringify({ act: "move", name: "h", target: "w", after: false })) === "" && JSON.parse(all()).params.filter(p => !p.model).map(p => p.name).join() === "h,w");
  check("kept", e.chosen_set(JSON.stringify({ do: "save", items: [0, 1].map(edge => ({ type: "edge", body: 0, edge })) })) === "" && JSON.parse(e.chosen_sets()).sets[0].items.length === 2);
  check("found after a change", e.set("w", "30") === "" && (e.state(), JSON.parse(e.chosen_sets()).sets[0].lost === 0));
  for (let i = 0; i < 4; i++) e.undo(); check("all undone", file().equals(second));
  console.log(wrong.length ? `going back and what is kept: not so: ${wrong.join("; ")}` : "going back to an earlier state can be undone, and kept selections and groups are in the file");
  if (wrong.length) failed++;
}
// Pictures on planes and on faces: they are in the saved file with every byte, and an undo takes them out again.
{
  const wrong = [], check = (what, good) => { if (!good) wrong.push(what); }, fresh = async () => (await WebAssembly.instantiate(module, {})).exports;
  let e = await fresh(); const put = bytes => { e.reserve(bytes.length); new Uint8Array(e.memory.buffer, 0, bytes.length).set(bytes); return bytes.length; }, bytes = n => Buffer.from(new Uint8Array(e.memory.buffer, 0, n));
  const png = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAHgAAAA8CAIAAAAiz+n/AAAAsElEQVR4nO3YsQ2AMBAEQcpxEVRCxVRCHaSEjiy8Guni1WvCP8Z1z+85x/yUvzt2PHrHMmjQrTJo0K0yaNCtMmjQrTJo0K0yaNCtMuhV0D+5I18GDbpVBg26VQYNulUGDbpVBg26VQYNulUGDbpV9o9eVAYNulUGDbpVBg26VQYNulUGDbpVBg26VQYNulX2j15UBg26VQYNulUGDbpVBg26VQYNulUGDbpVBg26VX4BP6BDXWt7p9oAAAAASUVORK5CYII=", "base64"), act = (x, file) => e.canvas_do(file ? put(file) : 0, JSON.stringify(x)), all = () => JSON.parse(e.canvases()), kept = c => e.canvas_picture(c.id) === "" && bytes(e.exported()).equals(png);
  const text = Buffer.from(JSON.stringify({ format: "solidcraft/99", name: "seen", units: "mm", next_id: 2, params: [], features: [{ type: "box", id: 1, name: "Box1", suppressed: false, corner: [0, 0, 0], length: "20", width: "10", height: "5", operation: "new_body", body_names: ["Plate"] }] }));
  check("it opens", e.open(put(text), "seen") === ""); const plain = (e.state(), bytes(e.save()));
  check("a picture", act({ do: "insert", plane: "XZ", offset: "3", width: 30, center: [4, 5] }, png) === ""); check("its look", act({ do: "edit", canvas: all()[0].id, name: "Plan", angle: 15, opacity: 0.4, flip: true }) === "");
  const body = JSON.parse(e.state()).bodies[0].key, face = JSON.parse(e.faces(0)).findIndex(f => f.name.endsWith("+z")); check("a label", act({ do: "insert", decal: true, face: { body, face, point: [10, 5, 5] }, width: 6 }, png) === "");
  const before = all(), file = bytes(e.save()); check("no picture", act({ do: "insert", plane: "XY" }, Buffer.from("no picture")) !== "" && all().length === 2);
  e = await fresh(); check("it opens again", e.open(put(file), "seen.sc") === ""); e.state(); check("as they were", JSON.stringify(all()) === JSON.stringify(before) && all().length === 2 && all().every(kept)); check("the same file", bytes(e.save()).equals(file));
  check("after a change of the design", e.suppress(0, true) === "" && all().length === 2 && all().every(kept)); e.undo();
  check("deleted", act({ do: "delete", canvas: all()[0].id }) === "" && all().length === 1); e.undo(); check("there again", JSON.stringify(all()) === JSON.stringify(before) && all().every(kept));
  e = await fresh(); e.open(put(text), "seen"); e.state(); act({ do: "insert", plane: "XY" }, png); e.undo(); check("undone", bytes(e.save()).equals(plain));
  console.log(wrong.length ? `pictures on planes: not so: ${wrong.join("; ")}` : "pictures on planes and faces are in the file with every byte, and can be undone");
  if (wrong.length) failed++;
}
// A further copy of a part, by the name it is listed by, stands for the part: its colour is the part's.
{
  const wrong = [], check = (what, good) => { if (!good) wrong.push(what); }, e = (await WebAssembly.instantiate(module, {})).exports, at = x => [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [x, 0, 0, 1]];
  const text = Buffer.from(JSON.stringify({ format: "solidcraft/99", name: "copies", units: "mm", next_id: 9, params: [], components: [{ id: 5, name: "K", parent: 0 }], occurrences: [6, 7].map(id => ({ id, component: 5, parent: 0, name: `K:${id - 5}`, transform: at((id - 6) * 30), grounded: false })), features: [{ type: "box", id: 1, name: "Box1", suppressed: false, component: 5, corner: [0, 0, 0], length: "20", width: "10", height: "5", operation: "new_body", body_names: ["KB"] }] }));
  e.reserve(text.length); new Uint8Array(e.memory.buffer, 0, text.length).set(text); check("it opens", e.open(text.length, "copies") === "");
  const bodies = () => JSON.parse(e.state()).bodies, file = () => JSON.parse(Buffer.from(new Uint8Array(e.memory.buffer, 0, e.save())).toString()), [one, two] = bodies().map(b => b.name);
  check("listed apart", one === "KB" && two === "KB (K:2)"); check("painted", e.paint(two, 200, 10, 20, 0.5) === "" && bodies().every(b => b.color.join() === "200,10,20" && b.opacity === 0.5) && Object.keys(file().appearances.bodies).join() === "KB");
  e.undo(); check("undone", !file().appearances?.bodies); check("no such body", e.paint("KB (K:3)", 1, 2, 3, 1) !== "" && !file().appearances?.bodies);
  check("touches as a box", e.robot_say(JSON.stringify({ bodies: [two], shape: "box" })) === "" && JSON.stringify(file().collision_shapes) === '{"KB":"box"}');
  const gold = { name: "Gold", color: [220, 180, 40], opacity: 1, pbr: { metallic: 1, roughness: 0.3, dielectric_ior: 1.5 } }; check("a whole look", e.give_look(JSON.stringify({ body: two, look: { ...gold, origin: {} } })) === "" && JSON.stringify(file().appearances.bodies) === JSON.stringify({ KB: gold }) && JSON.stringify(JSON.parse(e.look_of(two)).look) === JSON.stringify(gold));
  console.log(wrong.length ? `a further copy of a part: not so: ${wrong.join("; ")}` : "a further copy of a part is painted as the part, and so is what it touches others with");
  if (wrong.length) failed++;
}
// Assemble Mode: what is moved in it is one step for undo once it is finished, is gone when it is cancelled and can be brought back, and what makes shapes waits. Contacts that are meant are in the file.
{
  const wrong = [], check = (what, good) => { if (!good) wrong.push(what); }, e = (await WebAssembly.instantiate(module, {})).exports, at = x => [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [x, 0, 0, 1]];
  const box = (id, component, body, d) => ({ type: "box", id, name: `Box${id}`, suppressed: false, component, corner: [0, 0, 0], length: "20", width: "10", height: "5", operation: "new_body", body_names: [body], param_names: [0, 1, 2].map(i => `d${d + i}`) });
  const text = Buffer.from(JSON.stringify({ format: "solidcraft/99", name: "loose", units: "mm", next_id: 9, params: [], components: [{ id: 5, name: "K", parent: 0 }, { id: 6, name: "L", parent: 0 }], occurrences: [5, 6].map(id => ({ id: id + 2, component: id, parent: 0, name: `${id === 5 ? "K" : "L"}:1`, transform: at((id - 5) * 30), grounded: false })), features: [box(1, 5, "KB", 1), box(2, 6, "LB", 4)] }));
  e.reserve(text.length); new Uint8Array(e.memory.buffer, 0, text.length).set(text); check("it opens", e.open(text.length, "loose") === ""); e.state();
  const file = () => { e.state(); return Buffer.from(new Uint8Array(e.memory.buffer, 0, e.save())).toString(); }, mode = act => JSON.parse(e.assemble(act)), move = (part, by) => e.assemble_drop(JSON.stringify({ path: [part], at: [0, 0, 0], to: by })), was = file();
  check("begun", mode("begin").on && file() === was);
  check("a try leaves nothing", e.assemble_try(JSON.stringify({ path: [8], at: [0, 0, 0], to: [0, 9, 0] })) === "" && (e.untry(), file() === was));
  check("moved twice", move(7, [0, 0, 40]) === "" && move(8, [5, 0, 0]) === "" && mode("state").changes === 2); const moved = file();
  check("what makes shapes waits", /Finish Assemble first/.test(e.suppress(0, true)) && /Finish Assemble first/.test(e.delete_step(1)) && file() === moved);
  check("a size may change", e.set("d3", "8") === ""); e.undo(); check("and back", file() === moved && mode("state").changes === 2);
  check("finished", !mode("finish").on && file() === moved); e.undo(); check("one undo takes it all back", file() === was); e.redo(); check("redo brings it again", file() === moved); e.undo();
  mode("begin"); move(7, [1, 2, 3]); const other = file(); check("cancelled", other !== was && !mode("cancel").on && file() === was); e.undo(); check("what was cancelled comes back", file() === other); e.undo();
  mode("begin"); for (let i = 0; i < 105; i++) move(8, [1, 0, 0]); const no = mode("cancel"); check(`too long ago to cancel: ${JSON.stringify(no)}`, !!no.error && mode("state").on && !mode("finish").on); e.open(((e.reserve(text.length), new Uint8Array(e.memory.buffer, 0, text.length).set(text)), text.length), "loose"); check("another design ends the mode", !mode("state").on); const fresh = file();
  const meant = o => JSON.parse(e.meant(JSON.stringify(o))), one = meant({ act: "add", a: "KB", b: "LB", reason: "Glued" }); check(`meant: ${JSON.stringify(one)}`, one.pairs?.length === 1 && one.pairs[0].reason === "Glued" && file() !== fresh);
  const kept = Buffer.from(file()); e.reserve(kept.length); new Uint8Array(e.memory.buffer, 0, kept.length).set(kept); e.open(kept.length, "loose"); check("meant once opened again", JSON.stringify(meant({ act: "list" })) === JSON.stringify(one)); check("no longer meant", meant({ act: "remove", a: one.pairs[0].a_side, b: one.pairs[0].b_side }).pairs.length === 0); e.undo(); check("meant again with undo", meant({ act: "list" }).pairs.length === 1);
  console.log(wrong.length ? `Assemble Mode: not so: ${wrong.join("; ")}` : "Assemble Mode: one undo for all that was done in it, or all put back; shapes wait; contacts that are meant are kept");
  if (wrong.length) failed++;
}
// The everyday changes of how things are shown and where a sketch lies: each is in the file, is there when that is opened again, and one undo takes it back. What only tells something changes nothing.
{
  const wrong = [], check = (what, good) => { if (!good) wrong.push(what); }, fresh = async bytes => { const e = (await WebAssembly.instantiate(module, {})).exports; e.reserve(bytes.length); new Uint8Array(e.memory.buffer, 0, bytes.length).set(bytes); check("it opens", e.open(bytes.length, "all") === ""); e.state(); return e; };
  const line = (id, a, b) => ({ id, type: "line", a, b, construction: false }), points = [[0, 0], [5, 5], [15, 5], [15, 9], [5, 9]].map((pos, i) => ({ id: i ? `p${i}` : "origin", pos, fixed: !i })), look = { name: "Custom", color: [200, 30, 30], opacity: 1 };
  const text = Buffer.from(JSON.stringify({ format: "solidcraft/99", name: "all", units: "mm", next_id: 20, params: [], appearances: { bodies: { Plate: look, Post: look } }, components: [{ id: 10, name: "K", parent: 0 }], occurrences: [{ id: 11, component: 10, parent: 0, name: "K:1", transform: [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [60, 0, 0, 1]], grounded: false }], features: [
    { type: "box", id: 1, name: "Box1", suppressed: false, corner: [0, 0, 0], length: "20", width: "10", height: "5", operation: "new_body", body_names: ["Plate"], param_names: ["d1", "d2", "d3"] }, { type: "box", id: 2, name: "Box2", suppressed: false, component: 10, corner: [0, 0, 0], length: "20", width: "10", height: "5", operation: "new_body", body_names: ["Part"], param_names: ["d4", "d5", "d6"] },
    { type: "sketch", id: 3, name: "Sketch1", suppressed: false, plane: { type: "origin", name: "XY" }, sketch: { points, curves: [line("l1", 1, 2), line("l2", 2, 3), line("l3", 3, 4), line("l4", 4, 1)], constraints: [] } }, { type: "extrude", id: 4, name: "Extrude1", suppressed: false, sketch: 3, profiles: { type: "all" }, extent: { distance: "9", convention: "total_distance", direction: "positive" }, operation: "new_body", body_names: ["Post"], param_names: ["d7"] },
    { type: "construction_plane", id: 5, name: "Plane1", suppressed: false, plane: { type: "offset", base: { type: "origin", name: "XY" }, distance: "30" }, param_names: ["d8"] }] }));
  let e = await fresh(text); const file = (of = e) => Buffer.from(new Uint8Array(of.memory.buffer, 0, of.save())).toString(), was = file(), bodies = JSON.parse(e.state()).bodies, plate = bodies.find(b => b.name === "Plate"), top = JSON.parse(e.faces(bodies.indexOf(plate))).findIndex(f => f.name.endsWith("+z"));
  const all = [["a sketch on another plane", "replane", { sketch: "3", plane: "XZ" }, f => f.features[2].plane.name === "XZ"], ["on a plane of its own", "replane", { sketch: "3", construct: 5 }, f => f.features[2].plane.feature === 5, false], ["without its edge lines", "show_so", { act: "edges", bodies: ["Plate"], show: false }, f => f.edgeless_bodies.join() === "Plate"], ["a part turned off", "show_so", { act: "enable", paths: [[11]], on: false }, f => JSON.stringify(f.visibility.disabled_occurrences) === "[[11]]"],
    ["a print face", "print_face", { body: plate.key, face: top, point: [10, 5, 5] }, f => f.print_faces.Plate.name === "F1:+z"], ["one look for another", "replace_look", { from: look, to: { name: "Custom", color: [0, 90, 200], opacity: 0.5 } }, f => ["Plate", "Post"].every(b => f.appearances.bodies[b].color.join() === "0,90,200")], ["a sketch that is used is shown", "sketch_look", { ids: [3], show: true }, f => f.visibility.shown_sketches.join() === "3"], ["and one is hidden", "sketch_look", { ids: [3], show: false }, f => f.visibility.hidden_sketches.join() === "3"], ["the colour of a sketch", "sketch_look", { id: 3, color: [255, 0, 0] }, f => f.features[2].sketch.view.color.join() === "255,0,0"], ["how large a plane is drawn", "keepsake", { do: "plane_size", id: 5, extent: [-20, -10, 20, 10] }, f => JSON.stringify(f.plane_extents).includes("-20")]];
  for (const [what, call, asked, good, sure = true] of all) {
    const why = e[call](JSON.stringify(asked)); if (why && !sure) continue; if (why) { wrong.push(`${what}: ${why}`); continue; }
    e.state(); const now = file(); let fine = false; try { fine = good(JSON.parse(now)); } catch {} check(`${what} is in the file`, fine); const again = await fresh(Buffer.from(now)); check(`${what} is there again`, file(again) === now && JSON.stringify(JSON.parse(again.state()).bodies.map(b => b.name)) === JSON.stringify(JSON.parse(e.state()).bodies.map(b => b.name))); e.undo(); e.state(); check(`${what}, undone`, file() === was);
  }
  const lines = JSON.parse(e.sketch_lines("3")).sketches[0]; check("the lines of a sketch that is used", !lines.shown && lines.lines.length === 4); check("what an expression comes to", JSON.parse(e.work_out("d1 / 2 + 3 mm")).value === 13 && !!JSON.parse(e.work_out("nothing")).error); check("the looks there are", JSON.parse(e.looks_used()).looks[0].bodies.length === 2); check("telling changes nothing", file() === was);
  check("what isn't there is refused", e.replane(JSON.stringify({ sketch: "77", plane: "XZ" })) !== "" && e.sketch_look(JSON.stringify({ id: 77, color: [1, 2, 3] })) !== "" && e.replace_look(JSON.stringify({ from: { ...look, color: [1, 1, 1] }, to: look })) !== "" && file() === was);
  console.log(wrong.length ? `how things are shown: not so: ${wrong.join("; ")}` : "a sketch's plane, colours, edge lines, print faces and what is turned off are in the file, and each has its undo");
  if (wrong.length) failed++;
}
// A sketch's own view, its outlines of bodies and what is written with its sizes: each is in the file and there again, and each has its undo in the sketch.
{
  const wrong = [], check = (what, good) => { if (!good) wrong.push(what); }, fresh = async bytes => { const e = (await WebAssembly.instantiate(module, {})).exports; e.reserve(bytes.length); new Uint8Array(e.memory.buffer, 0, bytes.length).set(bytes); check("it opens", e.open(bytes.length, "sk") === ""); e.state(); return e; };
  const e = await fresh(Buffer.from(JSON.stringify({ format: "solidcraft/99", name: "sk", units: "mm", next_id: 20, params: [], features: [{ type: "box", id: 1, name: "Box1", suppressed: false, corner: [0, 0, 0], length: "20", width: "10", height: "5", operation: "new_body", body_names: ["Plate"], param_names: ["d1", "d2", "d3"] }] })));
  const file = of => Buffer.from(new Uint8Array(of.memory.buffer, 0, of.save())), key = JSON.parse(e.state()).bodies[0].key, face = JSON.parse(e.faces(0)).findIndex(f => f.name.endsWith("+z")), on = { body: key, face, point: [10, 5, 5] }, act = x => e.sketch_do(JSON.stringify(x)), st = () => JSON.parse(e.sketch_state());
  check("begun", e.sketch_begin(JSON.stringify({ face: on })) === "" && act({ do: "project", face: on }) === ""); for (const x of [30, 40, 50]) check("a line", act({ do: "line", points: [{ x, y: 0 }, { x, y: 20 }] }) === ""); for (const y of [5, 15]) check("a line across", act({ do: "line", points: [{ x: 25, y }, { x: 55, y }] }) === ""); check("a size", act({ do: "dimension", points: [], curves: [4], x: 27, y: 10 }) === "");
  const id = st().constraints.find(c => c.value != null).id, link = st().curves[0].linked;
  check("what hangs together", e.sketch_chain(0) === "[0,1,2,3]" && e.sketch_chain(4) === "[4]");
  for (const [what, asked, good] of [["frozen", { do: "link", links: [link], frozen: true }, s => s.links[link]?.frozen], ["hidden", { do: "link", links: [link], hidden: true }, s => s.curves.filter(c => c.gone).length === 4], ["without its points", { do: "view", name: "hide_points", on: true }, s => s.view.hide_points && s.points.slice(1).every(p => p.gone)], ["a tolerance", { do: "annotate", id, tolerance: "plus_minus", upper: "0.1", lower: "-0.05", count: "4" }, s => s.constraints.find(c => c.id === id).written === "4× 20 +0.1/-0.05"], ["a line drawn across", { do: "trim_path", points: [{ x: 27, y: 10 }, { x: 53, y: 10 }] }, s => s.curves.length === 12]]) {
    const was = JSON.stringify(st()); check(`${what} is done`, act(asked) === "" && good(st())); e.sketch_step(true); check(`${what}, undone`, JSON.stringify({ ...st(), canRedo: false }) === JSON.stringify({ ...JSON.parse(was), canRedo: false })); e.sketch_step(false); check(`${what}, again`, good(st()));
  }
  check("a wrong tolerance is refused", act({ do: "annotate", id, tolerance: "fit", fit: "Hh7" }) !== "" && st().constraints.find(c => c.id === id).written === "4× 20 +0.1/-0.05"); check("kept", e.sketch_end(true) === ""); e.state();
  const kept = file(e), again = await fresh(kept), sk = JSON.parse(kept.toString()).features[1].sketch; check("in the file", sk.links[0].frozen && sk.links[0].hidden && sk.view.hide_points && sk.constraints.some(c => c.count === 4 && c.tolerance.plus === 0.1)); check("there again", file(again).equals(kept));
  { const n = await fresh(kept); n.sketch_begin(JSON.stringify({ sketch: "20" })); const c = JSON.parse(n.sketch_state()).constraints.find(c => c.value != null).id, go = x => n.sketch_do(JSON.stringify(x)); check("a size that measures has a name", go({ do: "driven", id: c }) === "" && go({ do: "name", id: c, name: "d1" }) !== "" && go({ do: "name", id: c, name: "span" }) === "" && n.sketch_end(true) === ""); n.state(); check("a formula reads it", n.set("d2", "span / 2") !== "" && n.param(JSON.stringify({ act: "add", name: "half", expression: "span / 2", unit: "mm", comment: "" })) === "" && JSON.parse(n.state()).params.find(p => p.name === "half").value === 10);
    n.sketch_begin(JSON.stringify({ sketch: "20" })); check("it gives the size under its name", go({ do: "driven", id: c }) === "" && n.sketch_end(true) === "" && (n.state(), n.set("span", "30")) === "" && JSON.parse(n.state()).params.find(p => p.name === "half").value === 15); }
  again.set("d1", "30"); again.state(); const right = () => Math.max(...JSON.parse(again.sketch_shape("20")).curves.filter(c => c.linked).flatMap(c => c.path.map(p => p[0]))); check("frozen lines stay", right() === 20); again.sketch_begin(JSON.stringify({ sketch: "20" })); check("followed again", again.sketch_do(JSON.stringify({ do: "link", links: [link], frozen: false })) === "" && again.sketch_end(true) === ""); again.state(); check("they are where the body is", right() === 30);
  console.log(wrong.length ? `what is shown of a sketch: not so: ${wrong.join("; ")}` : "a sketch's view, frozen and hidden outlines, tolerances and a trim along a line are kept, and each can be undone");
  if (wrong.length) failed++;
}
// Lines that follow another edge from now on keep what is constrained to them; what leaves other lines is refused.
{
  const wrong = [], check = (what, good) => { if (!good) wrong.push(what); }, box = (id, name, corner) => ({ type: "box", id, name: `Box${id}`, suppressed: false, corner, length: "20", width: "10", height: "5", operation: "new_body", body_names: [name] });
  const start = async bytes => { const e = (await WebAssembly.instantiate(module, {})).exports; e.reserve(bytes.length); new Uint8Array(e.memory.buffer, 0, bytes.length).set(bytes); check("it opens", e.open(bytes.length, "links") === ""); e.state(); return e; };
  const e = await start(Buffer.from(JSON.stringify({ format: "solidcraft/99", name: "links", units: "mm", next_id: 9, params: [], features: [box(1, "A", [0, 0, 0]), box(2, "B", [50, 7, 0])] })));
  const act = o => e.sketch_do(JSON.stringify(o)), sketch = () => JSON.parse(e.sketch_state()), follows = () => JSON.parse(e.sketch_follows()), top = i => { const { key } = JSON.parse(e.state()).bodies[i]; return { face: { body: key, face: JSON.parse(e.faces(i)).findIndex(f => /\+z/.test(f.name)), point: i ? [55, 12, 5] : [5, 5, 5] } }; }, right = () => Math.max(...sketch().curves.filter(c => c.linked).flatMap(c => c.path.map(p => p[0])));
  const a = top(0), b = top(1); check("an outline", [e.sketch_begin('{"plane":"XY"}'), act({ do: "project", ...a }), act({ do: "line", points: [{ x: 3, y: 30 }, { x: 9, y: 34 }] }), act({ do: "constrain", kind: "parallel", curves: [0, 4], points: [] })].every(x => x === ""));
  check("told", follows().length === 1 && follows()[0].name === "A" && follows()[0].curves.length === 4 && right() === 20);
  const link = follows()[0].id; check("another face", act({ do: "relink", link, ...b }) === "" && right() === 70 && follows()[0].name === "B" && sketch().constraints.length === 1 && sketch().curves.length === 5);
  const kept = sketch(); check("one edge for four is refused", act({ do: "relink", link, edge: { body: b.face.body, edge: 0 } }) !== "" && JSON.stringify(sketch()) === JSON.stringify(kept)); check("kept", e.sketch_end(true) === ""); e.state();
  const again = await start(Buffer.from(new Uint8Array(e.memory.buffer, 0, e.save()))); again.sketch_begin(JSON.stringify({ sketch: String(JSON.parse(again.state()).features.at(-1).id) })); check("in the file", JSON.parse(again.sketch_follows())[0].name === "B");
  console.log(wrong.length ? `lines that follow another edge: not so: ${wrong.join("; ")}` : "lines that follow another edge keep what is constrained to them");
  if (wrong.length) failed++;
}
// A step saved with the number another edge or face has now goes by the place: its tool marks that one, and OK gives the step its present name.
{
  const wrong = [], check = (what, good) => { if (!good) wrong.push(what); }, J = JSON.stringify;
  const design = {"format":"solidcraft/99","name":"like","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":3,"c":99,"l":99,"a":99},"curves":[{"type":"line","a":1,"b":2,"id":"c1","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[14.94,0.0]},{"fixed":false,"id":"p2","pos":[11.95,15.71]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_revolve","sketch":1,"curves":["c1"],"whole_curves":true,"faced":true,"stays_surface":true,"axis":{"type":"sketch_axis","axis":"y"},"angle":"200","body_names":["Sheet"],"id":2,"suppressed":false,"name":"S2"},{"type":"reverse_normal","body":"Sheet","id":3,"suppressed":false,"name":"S3"},{"type":"thicken","bodies":["Sheet"],"thickness":"1.5","operation":"new_body","body_names":["Slab"],"id":4,"suppressed":false,"name":"S4"}]};
  const rim = [-1.8192166449125102, -10.317290284238247, 15.429547348206588], [old, now] = [2, 3].map(k => `F4:blend(F2:side:c1~${k})`), edge = name => `${name}|F4:inner(F2:side:c1)`;
  const round = (...names) => ({ type: "fillet", edges: names.map(() => rim), edge_names: names, radius: "0.3" }), offset = name => ({ type: "offset_face", body: "Slab", faces: [[-1.947, -11.043, 15.57]], face_names: [name], distance: "0.5" });
  const look = async last => {
    const e = (await WebAssembly.instantiate(module, {})).exports, text = Buffer.from(J({ ...design, next_id: 9, features: [...design.features, { id: 7, name: "Last", suppressed: false, ...last }] }));
    e.reserve(text.length); new Uint8Array(e.memory.buffer, 0, text.length).set(text); check("it opens", e.open(text.length, "like") === "");
    const state = () => { const s = JSON.parse(e.state()); return { note: s.features.at(-1).note || "", body: J(JSON.parse(e.measures()).at(-1)) }; }, first = state(), form = JSON.parse(e.step_form(4));
    const ok = change => { const why = e.redefine(4, J({ kind: form.kind, fields: { ...form.fields, ...change }, edges: form.edges, face: form.face, more: form.more, untouched: {} }), 5), f = JSON.parse(Buffer.from(new Uint8Array(e.memory.buffer, 0, e.save())).toString()).features.at(-1); return { why, names: f.edge_names || f.face_names, places: (f.edges || f.faces).length, ...state() }; };
    return { first, form, ok };
  };
  for (const [what, was, is, pick, change] of [["edge", round(edge(old)), round(edge(now)), "edges", "radius"], ["edge twice", round(edge(old), edge(now)), round(edge(now)), "edges", "radius"], ["face", offset(old), offset(now), "face", "distance"]]) {
    const a = await look(was), b = await look(is), names = J(is.edge_names || is.face_names);
    check(`${what}: the step says so`, /found by geometry/.test(a.first.note) && !b.first.note && a.first.body === b.first.body);
    check(`${what}: marked in the tool: ${J(a.form[pick])}`, a.form.renames && !b.form.renames && J([a.form[pick]].flat().map(x => [x.body, x.edge ?? x.face])) === J([b.form[pick]].flat().map(x => [x.body, x.edge ?? x.face])));
    const plain = a.ok({}); check(`${what}: OK: ${J([plain.why, plain.names, plain.note])}`, plain.why === "" && J(plain.names) === names && plain.places === 1 && !plain.note && plain.body === b.first.body);
    const other = (await look(was)).ok({ [change]: "0.2" }), same = b.ok({ [change]: "0.2" }); check(`${what}: another size: ${J([other.why, other.names, other.note])}`, other.why === "" && J(other.names) === names && other.places === 1 && !other.note && other.body === same.body);
  }
  // Its place is as near to two like edges: it is found as SolidCraft finds it, with a word, and the tool marks that one.
  design.features[0].sketch.points[2].pos = [14.94, 0.03];
  const tie = await look({ type: "fillet", edges: [[-2.333831507843543, -13.235816200484075, 0.015]], edge_names: [edge("F4:blend(F2:side:c1~4)")], radius: "0.005" });
  const kept = tie.ok({}); check(`between two: ${J([tie.first.note, tie.first.body, tie.form.edges, kept])}`, /found by geometry/.test(tie.first.note) && tie.form.edges.length === 1 && kept.why === "" && kept.body === tie.first.body);
  console.log(wrong.length ? `a step that goes by the place: not so: ${wrong.join("; ")}` : "a step that goes by the place picked is shown there, and gets the present name with OK");
  if (wrong.length) failed++;
}
// A cable route stays in the file with all it has, a cable's installation too, and each change is one undo.
if (!names.length) {
  const wrong = [], check = (what, right) => { if (!right) wrong.push(what); }, J = JSON.stringify, grid = at => [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [...at, 1]];
  const box = (id, component, size) => ({ id, name: `Box${id}`, type: "box", corner: [0, 0, 0], length: size[0], width: size[1], height: size[2], operation: "new_body", body_names: [`Part${component}`], component });
  const design = { format: "solidcraft/99", name: "cable", units: "mm", next_id: 30, params: [], features: [box(10, 1, ["60", "40", "10"]), box(11, 2, ["20", "20", "20"])], components: [1, 2].map(id => ({ id, name: `C${id}`, parent: 0 })), occurrences: [1, 2].map(id => ({ id: 20 + id, component: id, parent: 0, name: `C${id}:1`, grounded: true, transform: grid([id === 2 ? 100 : 0, 0, 0]) })) };
  const begin = async bytes => { const e = (await WebAssembly.instantiate(module, {})).exports; e.reserve(bytes.length); new Uint8Array(e.memory.buffer, 0, bytes.length).set(bytes); check("it opens", e.open(bytes.length, "cable") === ""); e.state(); return e; };
  const file = e => { const n = e.save(); return Buffer.from(new Uint8Array(e.memory.buffer, 0, n)).toString(); }, list = e => JSON.parse(e.cable_routes()), e = await begin(Buffer.from(J(design))), was = file(e);
  const step = (what, change, right) => { const before = file(e), got = e.route_do(J(change)); check(`${what}: ${got}`, got === "" && right(list(e)[0])); const now = file(e); e.undo(); check(`undo of: ${what}`, file(e) === before); e.redo(); check(`redo of: ${what}`, file(e) === now); };
  step("made", { do: "create", anchors: [{ path: [21], at: [30, 20, 10], direction: [0, 0, 1] }, { path: [22], at: [110, 10, 20], direction: [0, 0, -1] }], od: 5, cut: 160 }, r => r?.anchors.length === 2 && Math.abs(r.lengths[0] - 160) < 1e-9);
  const route = list(e)[0]?.id, said = JSON.parse(e.route_check(J({ route, against: [[22]], body: true }))); check(`checked: ${said.error}`, said.cable?.tightest?.mm > 0 && ["apart", "overlaps"].includes(said.overlaps?.[0].verdict));
  step("installed", { do: "accept", route }, r => r?.accepted); step("named", { do: "rename", route, name: "Harness" }, r => r?.name === "Harness" && r.accepted); const all = file(e), again = await begin(Buffer.from(all)); check("in the file", file(again) === all && J(list(again)) === J(list(e)));
  step("deleted", { do: "delete", route }, r => !r); check("a design without routes has none", !/rout/.test(was));
  console.log(wrong.length ? `cable routes: not so: ${wrong.join("; ")}` : "a cable route stays in the file with its installation, and each change is one undo");
  if (wrong.length) failed++;
}
// An edge of a chamfer that a notch cut in pieces: a step keeps its name, so that it is refused rather than on another piece after a change.
if (!names.length) {
  const J = JSON.stringify, box = (id, corner, [length, width, height], operation) => ({ type: "box", corner, length, width, height, operation, id, name: `S${id}`, suppressed: false, ...(operation === "cut" ? {} : { body_names: ["A"] }) });
  const design = { format: "solidcraft/98", name: "band", units: "mm", params: [], features: [box(1, ["0", "0", "0"], ["40", "30", "10"], "new_body"), box(2, ["15", "-1", "6"], ["8", "12", "10"], "cut"), { type: "chamfer", edges: [[5, 0, 10], [30, 0, 10]], distance: "0.8", id: 3, name: "S3", suppressed: false }], next_id: 5 };
  // The edge by SolidCraft's name for it, though the pick saved with it is on the other piece now.
  const old = { type: "chamfer", id: 9, name: "C", suppressed: false, edges: [[7.5, 0.8, 10]], edge_names: ["F1:+z|F3:blend(F1:+z|F1:-y~2)#[F1:+x,F2:+x]"], distance: "0.1", tangent_chain: false };
  const begin = async d => { const e = (await WebAssembly.instantiate(module, {})).exports, text = Buffer.from(J(d)); e.reserve(text.length); new Uint8Array(e.memory.buffer, 0, text.length).set(text); const why = e.open(text.length, "band"); return [e, why, JSON.parse(e.state()).bodies[0].key]; };
  const [two] = await begin({ ...design, features: [...design.features, old], next_id: 12 }), form = JSON.parse(two.step_form(3)), [e, why, body] = await begin(design);
  const said = e.add(J({ kind: "chamfer", title: "Chamfer", fields: { distance: "0.1" }, edges: [{ body, edge: form.edges[0]?.edge, point: [31.5, 0.8, 10] }], bodies: [], spots: [] })), made = JSON.parse(Buffer.from(new Uint8Array(e.memory.buffer, 0, e.save())).toString()).features.at(-1);
  const good = why === "" && said === "" && made.type === "chamfer" && Math.abs(made.edges[0][0] - 31.5) < 1e-9 && made.edge_names?.[0].includes(":blend(");
  console.log(good ? "an edge of a chamfer in pieces is found by its name, and saved with one" : `an edge of a chamfer in pieces: not so: ${J([why, said, made, form.edges])}`); if (!good) failed++;
}
// Shaft Splines from the tool: SolidCraft's shaft_spline.insert writes these steps for the same numbers.
if (!names.length) {
  const wrong = [], check = (what, right) => { if (!right) wrong.push(what); }, J = JSON.stringify, sorted = f => J(Object.fromEntries(Object.entries(f).filter(([k]) => !["id", "suppressed", "param_names"].includes(k)).sort(([a], [b]) => (a < b ? -1 : 1))));
  const cut = {"name": "Shaft Spline1", "face_names": ["F1:side", "F1:bottom"], "type": "shaft_spline", "shaft": [0, 16.5, 8], "shaft_start": [8.25, 0, 0], "form": "straight", "make": "shaft", "teeth": "6", "length": "20 mm", "major_diameter": "33 mm", "minor_diameter": "28 mm", "tooth_width": "6 mm", "root_round": "0 mm", "tip_corner": "plain", "major_clearance": "0.3 mm", "minor_clearance": "0.2 mm", "hub_tip_round": "0 mm", "side_clearance": "0.05 mm", "hub_root_round": "0 mm", "master": "none"}, two = {"name": "Shaft Spline1", "body_names": ["Spline Shaft", "Spline Hub"], "type": "shaft_spline", "form": "straight", "make": "both", "teeth": "6", "length": "20 mm", "major_diameter": "28 mm", "minor_diameter": "23 mm", "tooth_width": "6 mm", "root_round": "0 mm", "tip_corner": "plain", "major_clearance": "0.3 mm", "minor_clearance": "0.2 mm", "hub_tip_round": "0 mm", "side_clearance": "0.05 mm", "hub_root_round": "0 mm", "hub_diameter": "40 mm", "master": "tooth_out", "master_angle": "30 deg"};
  const design = { format: "solidcraft/99", name: "spline", units: "mm", next_id: 9, params: [], features: [{ id: 1, name: "Shaft", type: "cylinder", base: [0, 0, 0], axis: [0, 0, 1], radius: "16.5", height: "60", operation: "new_body", body_names: ["Shaft"], suppressed: false }] };
  for (const [what, want] of [["cut", cut], ["two new", two]]) {
    const e = (await WebAssembly.instantiate(module, {})).exports, text = Buffer.from(J(design)), last = () => JSON.parse(Buffer.from(new Uint8Array(e.memory.buffer, 0, e.save())).toString()).features.at(-1);
    e.reserve(text.length); new Uint8Array(e.memory.buffer, 0, text.length).set(text); check("it opens", e.open(text.length, "spline") === "");
    const body = JSON.parse(e.state()).bodies[0].key, face = JSON.parse(e.faces(0)).findIndex(f => f.name.endsWith(":side"));
    const { type, name, form, make, tip_corner, master, shaft, shaft_start, face_names, body_names, ...sizes } = want, picks = shaft ? { spline_shaft: { body, face, point: shaft } } : {};
    check(`${what}: made`, e.add(J({ kind: type, title: "Shaft Spline", fields: { form, make, tip_corner, master, ...sizes, ...picks }, edges: [], bodies: [], spots: [] })) === "");
    e.state(); const made = last(), again = JSON.parse(e.step_form(1)); check(`${what}: ${sorted(made)}`, sorted(made) === sorted(want));
    check(`${what}: with OK the same: ${J(again).slice(0, 300)}`, !again.error && !again.lost.length && e.redefine(1, J({ ...again, title: name }), 2) === "" && J(last()) === J(made));
  }
  console.log(wrong.length ? `shaft splines: not so: ${wrong.join("; ")}` : "shaft splines from the tool are saved as SolidCraft writes them");
  if (wrong.length) failed++;
}
// A Form beside the design: no change of the design touches it, and what is kept of it brings it back.
if (!names.length) {
  const wrong = [], check = (what, right) => { if (!right) wrong.push(what); }, J = JSON.stringify, e = (await WebAssembly.instantiate(module, {})).exports, ask = o => JSON.parse(e.form(J(o)));
  const open = () => { const text = Buffer.from('{"format":"solidcraft/99","name":"form","units":"mm","next_id":1,"params":[],"features":[]}'); e.reserve(text.length); new Uint8Array(e.memory.buffer, 0, text.length).set(text); return e.open(text.length, "form"); };
  const drawn = part => { const n = e.form_drawn(part); return Buffer.from(new Uint8Array(e.memory.buffer, 0, n)).toString("base64"); };
  check("it opens", open() === ""); check("a Form is made", ask({ do: "new", kind: "box" }).faces?.length === 24);
  check("an untouched one is no work", ask({ do: "look" }).worked === false);
  ask({ do: "hold", faces: [3] }); ask({ do: "pull", move: [0, 0, 12] }); check("one pull is one step", ask({ do: "drop" }).undo === 1);
  ask({ do: "freeze", vertices: [0], on: true }); ask({ do: "tool", tool: "crease", edges: [[0, 1]], sharpness: "4" });
  const own = ask({ do: "look" }), picture = drawn(-1), kept = ask({ do: "kept" });
  check("a step of the design", e.add(J({ kind: "box", title: "Box", fields: { length: "5", width: "5", height: "5", corner: ["0", "0", "0"], operation: "new_body" }, edges: [], bodies: [], spots: [] })) === ""); e.state();
  check("leaves the Form", J(ask({ do: "look" })) === J(own) && drawn(-1) === picture); e.undo(); e.state(); check("and so does Undo", J(ask({ do: "look" })) === J(own));
  check("opening a design ends it", open() === "" && ask({ do: "look" }).active === false);
  const back = ask({ do: "restore", kept }); check(`it comes back: ${back.error || ""}`, back.active && back.worked && J(back.faces) === J(own.faces) && J(back.frozen) === "[0]" && J(back.creases) === J(own.creases) && drawn(-1) === picture);
  check("a new one doesn't take its place", /has been changed/.test(ask({ do: "new", kind: "box" }).error || "") && drawn(-1) === picture);
  // With another Form beside it.
  ask({ do: "close" }); const first = ask({ do: "new", kind: "box", segments: ["3", "3", "3"] }), rim = f => f.flatMap((q, i) => q.map((a, k) => [a, q[(k + 1) % 4]])), top = first.faces.map((q, i) => i).filter(i => first.faces[i].every(v => first.faces[0].includes(v)));
  check("one face", top.length === 1); const cut = ask({ do: "unweld", edges: rim([first.faces[0]]) }), two = cut.error ? null : ask({ do: "kept" }), beside = two && drawn(cut.parts[0].id);
  check(`taken apart: ${cut.error || ""}`, cut.parts?.length === 1); open(); const both = two && ask({ do: "restore", kept: two }); check(`both come back: ${both?.error || ""}`, both?.parts?.length === 1 && drawn(both.parts[0].id) === beside);
  console.log(wrong.length ? `Forms: not so: ${wrong.join("; ")}` : "a Form stays as it is whatever happens to the design, and comes back from what is kept of it");
  if (wrong.length) failed++;
}
if (!names.length) {
  const wrong = await (await import("./check-stops.mjs")).stopping();
  console.log(wrong.length ? `when the engine stops: not so: ${wrong.join("; ")}` : "when the engine stops, the design and the open sketch are there again as they were");
  if (wrong.length) failed++;
  const left = await (await import("./check-stops.mjs")).ending();
  console.log(left.length ? `when a person ends it: not so: ${left.join("; ")}` : "when a person ends what takes long, the design is there again as it was after the last change");
  if (left.length) failed++;
}
console.log(failed ? `${failed} settings differ` : "all agree");
process.exitCode = failed ? 1 : 0;
