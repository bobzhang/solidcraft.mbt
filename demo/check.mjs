// Rebuild every sample design at every setting SolidCraft was asked for its numbers at, and
// compare: node demo/check.mjs [name…]   (after demo/build.sh)
// Without a name, also: deleting curves of a sketch takes those curves and no others, and
// renaming the parameters of a design changes no body.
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
  // The same numbers in every run.
  let seed = 7;
  const random = n => (seed = (seed * 48271) % 2147483647) % n;
  const act = (what, asked) => engine.sketch_do(JSON.stringify({ do: what, ...asked }));
  const drawn = () => JSON.parse(engine.sketch_state());
  const same = (a, b) => JSON.stringify(a.map(c => c.path)) === JSON.stringify(b.map(c => c.path));
  let wrong = 0, tried = 0;
  for (let round = 0; round < 300; round++) {
    engine.reserve(empty.length);
    new Uint8Array(engine.memory.buffer, 0, empty.length).set(empty);
    const error = engine.open(empty.length, "sketch") || engine.sketch_begin('{"plane":"XY"}');
    if (error) { console.log(`sketch: ${error}`); wrong++; break; }
    for (let k = 1 + random(4); k > 0; k--) {
      // A chain of lines, or a spline, from a new place or from a point that is there.
      const points = Array.from({ length: 2 + random(4) }, () => ({ x: 1 + random(400) / 4, y: 1 + random(400) / 4 }));
      const there = drawn().points, p = random(2 * there.length);
      if (p > 0 && p < there.length) points[0] = { x: there[p].at[0], y: there[p].at[1], p };
      act(random(4) ? "line" : "spline", { points });
    }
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
}
console.log(failed ? `${failed} settings differ` : "all agree");
process.exitCode = failed ? 1 : 0;
