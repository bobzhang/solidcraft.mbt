// Checks demo/parity.json against the page and the engine, and writes PARITY.md from it.
//   node demo/parity.mjs [--check] [SOLIDCRAFT]
// `SOLIDCRAFT` is a checkout of the original: its docs/features.md has to have the same commands.
// --check writes nothing, and fails when PARITY.md is not what it would write.
import fs from "node:fs";
const at = p => new URL(p, import.meta.url), read = p => fs.readFileSync(at(p), "utf8");
const table = JSON.parse(read("parity.json")), args = process.argv.slice(2), check = args.includes("--check"), original = args.find(a => a !== "--check");
const HAVE = { page: "can be done in the page", partly: "partly", engine: "opens and rebuilds, without a tool in the page", no: "not there", outside: "makes no sense in a web page" };
const wrong = [], all = Object.entries(table.areas).flatMap(([area, list]) => Object.entries(list).map(([id, c]) => ({ area, id, ...c })));

// What the page and the engine have, by their sources.
const app = read("web/app.js"), page = read("web/index.html"), sketch = read("web/sketch.js"), steps = read("../build/steps.mbt");
const between = (text, from, to) => text.slice(text.indexOf(from), text.indexOf(to, text.indexOf(from)));
const names = text => [...text.matchAll(/"(\w+)"/g)].map(m => m[1]);
const menus = new Set([...names(between(app, "const ALONG", "\n/**")), "sketch", "extrude", "revolve", "measure"]);
const tools = new Set([...between(app, "\nconst TOOLS", "\n};").matchAll(/\n  (\w+): \{ title/g)].map(m => m[1]).filter(t => menus.has(t)));
const drawing = new Set([...between(sketch, "SKETCH_TOOLS = {", "\n};").matchAll(/\n  (\w+): \{/g)].map(m => m[1]));
const constraints = new Set(names(between(sketch, "CONSTRAINTS = [", "];")));
const kinds = new Set([...between(steps, '"sketch" => return', "the feature type").matchAll(/\n    ((?:"\w+"(?: \| )?)+) =>/g)].flatMap(m => names(m[1]))).add("sketch");
const has = {
  tool: x => tools.has(x), sketch: x => drawing.has(x), constraint: x => constraints.has(x), kind: x => kinds.has(x),
  id: x => x.startsWith("t-") ? app.includes(`tool("${x.slice(2)}"`) : x.startsWith("n-") ? app.includes(`b("${x.slice(2)}"`) : page.includes(`id="${x}"`),
  text: x => app.includes(x), call: x => app.includes(x), fn: x => app.includes(`function ${x}(`), camera: () => app.includes("cam."),
  // `part:NAME:text`: words in a file of web/parts that parts.js lists.
  part: x => { const cut = x.indexOf(":"), name = x.slice(0, cut); return cut > 0 && read("web/parts.js").includes(`from "./parts/${name}.js"`) && read(`web/parts/${name}.js`).includes(x.slice(cut + 1)); },
};
for (const c of all) {
  if (!HAVE[c.have]) wrong.push(`${c.id}: "${c.have}" is no answer`);
  if ((c.have === "partly" || c.have === "outside") && !c.why) wrong.push(`${c.id}: a reason is missing`);
  if ((c.have === "page" || c.have === "engine") && !c.by) wrong.push(`${c.id}: "by" is missing`);
  if (!c.by) continue;
  const cut = c.by.indexOf(":"), way = c.by.slice(0, cut), what = c.by.slice(cut + 1);
  if (!has[way]?.(what)) wrong.push(`${c.id}: ${c.by} is not there`);
  if (c.have === "engine" && way === "kind" && what !== "sketch" && tools.has(what) && !all.some(o => o.by === "tool:" + what)) wrong.push(`${c.id}: the page has a tool for ${what} now`);
}
// What we have and no command speaks of.
const told = new Set([...all.map(c => c.by), ...table.beyond.flatMap(x => ["tool:" + x, "kind:" + x])]);
for (const t of tools) if (!told.has("tool:" + t)) wrong.push(`the page's tool ${t} is in no row, nor in "beyond"`);
for (const k of kinds) if (!told.has("kind:" + k) && !told.has("tool:" + k) && !["import", "surface_network", "solid_sweep"].includes(k)) wrong.push(`the engine's feature ${k} is in no row, nor in "beyond"`);
if (original) {
  const theirs = new Map([...fs.readFileSync(original + "/docs/features.md", "utf8").matchAll(/^\| (.*?) \| `([^`]+)` \|/gm)].map(m => [m[2], m[1]]));
  for (const id of theirs.keys()) if (!all.some(c => c.id === id)) wrong.push(`${id} is missing`);
  for (const c of all) if (!theirs.has(c.id)) wrong.push(`${c.id}: the original has no such command`);
}

const count = list => Object.keys(HAVE).map(h => list.filter(c => c.have === h).length), row = cells => `| ${cells.join(" | ")} |`;
const sum = count(all), inside = all.length - sum[4], out = [
  "# Parity with SolidCraft", "",
  `What this port has of the ${all.length} commands of SolidCraft at ${table.commit}. Written by \`node demo/parity.mjs\` from \`demo/parity.json\`; change that file, not this one.`, "",
  `Of ${inside} commands that make sense in a web page, ${sum[0]} can be done in it and ${sum[1]} partly; designs made with ${sum[2]} more open and rebuild. ${sum[3]} are not there.`, "",
  "- **Page**: a person can do it in the demo; known limits are named.", "- **Partly**: some of it; the reason is given.", "- **Engine**: a design that uses it opens and rebuilds; the page has no tool for it.", "- **Outside**: makes no sense in a web page.", "",
  row(["Area", "Commands", "Page", "Partly", "Engine", "No", "Outside"]), row(["---", ...Array(6).fill("---:")]),
  ...Object.entries(table.areas).map(([a, l]) => row([a, Object.keys(l).length, ...count(Object.values(l))])), row(["**All**", all.length, ...sum]),
];
for (const area of Object.keys(table.areas)) {
  const list = all.filter(c => c.area === area);
  out.push("", `## ${area}`);
  const some = list.filter(c => c.have !== "no" && c.have !== "outside"), none = h => list.filter(c => c.have === h).map(c => `\`${c.id}\``).join(", ");
  if (some.length) out.push("", row(["Command", "Id", "Have", ""]), row(["---", "---", "---", "---"]), ...some.map(c => row([c.name, `\`${c.id}\``, c.have, c.why || ""])));
  if (none("no")) out.push("", "Not there: " + none("no") + ".");
  if (none("outside")) out.push("", `Outside: ${none("outside")}. ${[...new Set(list.filter(c => c.have === "outside").map(c => c.why))].join(" ")}`);
}
const text = out.join("\n") + "\n", file = at("../PARITY.md");
if (check) { if (!fs.existsSync(file) || fs.readFileSync(file, "utf8") !== text) wrong.push("PARITY.md is not up to date: run node demo/parity.mjs"); } else fs.writeFileSync(file, text);
console.log(Object.keys(HAVE).map((h, i) => `${h} ${sum[i]}`).join(", "));
if (wrong.length) { console.error(wrong.join("\n")); process.exit(1); }
