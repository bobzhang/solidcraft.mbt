// Rebuild every sample design at every setting SolidCraft was asked for its numbers at, and
// compare: node demo/check.mjs [name…]   (after demo/build.sh)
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
console.log(failed ? `${failed} settings differ` : "all agree");
process.exitCode = failed ? 1 : 0;
