// Checks demo/parity.json against the page and the engine, and writes PARITY.md from it.
//   node demo/parity.mjs [--check] [SOLIDCRAFT]
// `SOLIDCRAFT` is a checkout of the original: the commands its source registers have to be the same.
// --check writes nothing, and fails when PARITY.md is not what it would write.
import fs from "node:fs";
const at = p => new URL(p, import.meta.url), read = p => fs.readFileSync(at(p), "utf8");
const table = JSON.parse(read("parity.json")), args = process.argv.slice(2), check = args.includes("--check"), original = args.find(a => a !== "--check");
const HAVE = { page: "can be done in the page", partly: "partly", engine: "opens and rebuilds, without a tool in the page", no: "not there", outside: "makes no sense in a web page", planned: "only planned in SolidCraft: it says there that it is not supported yet" };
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
  // `pen:TEXT`: words in web/sketch.js.
  pen: x => sketch.includes(x),
  text: x => app.includes(x), call: x => app.includes(x), fn: x => app.includes(`function ${x}(`), camera: () => app.includes("cam."),
  // A command of the engine's own `inspect` that has no panel.
  ask: x => read("engine/inspecting.mbt").includes(`"${x}" =>`),
  // `part:NAME:text`: words in a file of web/parts that parts.js lists or that another part takes in.
  part: x => { const cut = x.indexOf(":"), name = x.slice(0, cut); return cut > 0 && (read("web/parts.js").includes(`from "./parts/${name}.js"`) || fs.readdirSync(at("web/parts")).some(f => read(`web/parts/${f}`).includes(`from "./${name}.js"`))) && read(`web/parts/${name}.js`).includes(x.slice(cut + 1)); },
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
const told = new Set([...all.map(c => c.by), ...all.map(c => /^part:(\w+):/.exec(c.by || "")).filter(Boolean).map(m => "kind:" + m[1]), ...table.beyond.flatMap(x => ["tool:" + x, "kind:" + x])]);
for (const t of tools) if (!told.has("tool:" + t)) wrong.push(`the page's tool ${t} is in no row, nor in "beyond"`);
for (const k of kinds) if (!told.has("kind:" + k) && !told.has("tool:" + k) && !["import", "surface_network", "solid_sweep"].includes(k)) wrong.push(`the engine's feature ${k} is in no row, nor in "beyond"`);
if (original) {
  const { found, odd } = registry(original);
  wrong.push(...odd);
  for (const [id, c] of found) {
    const mine = all.find(o => o.id === id);
    if (!mine) wrong.push(`${id} is missing`);
    else if (c.planned !== (mine.have === "planned")) wrong.push(`${id}: ${c.planned ? "it is only planned there" : "it is there, not only planned"}`);
  }
  for (const c of all) if (!found.has(c.id)) wrong.push(`${c.id}: the original has no such command`);
}

/** The commands of a checkout of SolidCraft as its source registers them: id -> { name, planned, params }. */
function registry(root) {
  const cmd = root + "/crates/engine/src/cmd/", dirs = [cmd, root + "/crates/engine-cam/src/"], files = dirs.flatMap(d => fs.readdirSync(d, { recursive: true }).filter(f => f.endsWith(".rs") && !/(^|\/)tests?(\/|\.rs$)|_tests\.rs$/.test(f)).map(f => d + f));
  const engine = fs.readdirSync(root + "/crates/engine/src", { recursive: true }).map(f => root + "/crates/engine/src/" + f);
  // A name that `use crate::FILE::{…}` brings in.
  const taken = (text, name) => { const u = [...text.matchAll(/use (?:\w+::)*(\w+)::(?:\{([^}]*)\}|(\w+));/g)].find(m => (m[2] || m[3]).split(/[\s,]+/).includes(name)), f = u && engine.find(e => e.endsWith(`/${u[1]}.rs`) && !e.includes("/cmd/")); return f && constants(fs.readFileSync(f, "utf8")).get(name); };
  const texts = files.map(f => [f, fs.readFileSync(f, "utf8")]), found = new Map(), odd = [], lists = [];
  const constants = text => new Map([...text.matchAll(/const (\w+): &(?:'static )?str\s*=\s*"([^"]+)"/g)].map(m => [m[1], m[2]]));
  for (const [f, text] of texts) {
    const own = constants(text), at = [...text.matchAll(/static COMMANDS:\s*&\[CommandSpec\]\s*=\s*&\[/g)];
    for (const m of at) {
      // To the bracket that closes the list, past strings and comments.
      let i = m.index + m[0].length, deep = 1; const from = i;
      const token = /"(?:[^"\\]|\\.)*"|\/\/[^\n]*|r#"[\s\S]*?"#|'(?:[^'\\]|\\.)'|[[\]]/g; token.lastIndex = i;
      for (let t; deep && (t = token.exec(text));) { if (t[0] === "[") deep++; else if (t[0] === "]") deep--; i = t.index; }
      const list = text.slice(from, i); let n = 0;
      for (const c of list.matchAll(/(CommandSpec::new|planned!|variant!|command!)\(\s*(?:"([^"]+)"|((?:\w+::)*\w+))\s*,\s*((?:"(?:[^"\\]|\\.)*"\s*,\s*)?)"((?:[^"\\]|\\.)*)"/g)) {
        const path = c[3]?.split("::"), there = path?.length > 1 && engine.find(e => e.endsWith(`/${path.at(-2)}.rs`) && constants(fs.readFileSync(e, "utf8")).has(path.at(-1)));
        const id = c[2] || (there ? constants(fs.readFileSync(there, "utf8")).get(path.at(-1)) : path.length === 1 && (own.get(path[0]) || taken(text, path[0]))); n++;
        if (!id) { odd.push(`${f}: ${c[3]}`); continue; }
        if (found.has(id)) odd.push(`${id} twice`); else found.set(id, { name: c[1] === "variant!" || c[1] === "planned!" || c[1] === "CommandSpec::new" ? (c[4] ? c[4].replace(/^"|"\s*,\s*$/g, "") : c[5]) : c[5], planned: c[1] === "planned!" || /\.planned\(/.test(list.slice(c.index, c.index + 400).split(/CommandSpec::new|planned!\(|variant!|command!/)[1] || ""), file: f.slice(root.length + 1) });
      }
      const all = (list.match(/CommandSpec::new\(|planned!\(|variant!\(|command!\(/g) || []).length; if (all !== n) odd.push(`${f}: ${all} in the list, ${n} read`);
      lists.push(f.slice(root.length + 1) + " " + n);
    }
  }
  return { found, odd, lists };
}

const count = list => Object.keys(HAVE).map(h => list.filter(c => c.have === h).length), row = cells => `| ${cells.join(" | ")} |`;
const sum = count(all), built = all.length - sum[5], inside = built - sum[4], out = [
  "# Parity with SolidCraft", "",
  `What this port has of the ${built} commands of SolidCraft at ${table.commit}. Written by \`node demo/parity.mjs\` from \`demo/parity.json\`; change that file, not this one.`, "",
  `Of ${inside} commands that make sense in a web page, ${sum[0]} can be done in it and ${sum[1]} partly; designs made with ${sum[2]} more open and rebuild. ${sum[3]} are not there.`, "",
  "\"Partly\" is also said where the page has the tool but SolidCraft's own window for the command offers more, such as a chamfer by two distances. What only a command's text can ask for in SolidCraft isn't counted. Compared window by window: solids, surfaces, construction geometry, sheet metal, plastic parts, frames, sketches and joints. The other rows, such as drawings, the rest of the assemblies, files and views, were gone through by what their commands take and what the page offers, not with every window beside it, so a few that say \"page\" may still offer less than SolidCraft does.", "",
  `Not counted are ${sum[5]} more that SolidCraft itself only plans.`, "",
  `Earlier versions of this list were too short: they followed SolidCraft's own docs/features.md, which is older than its source. ${table.listed_late} commands came in when the list was taken from the source.`, "",
  "- **Page**: a person can do it in the demo; known limits are named.", "- **Partly**: some of it; the reason is given.", "- **Engine**: a design that uses it opens and rebuilds; the page has no tool for it.", "- **Outside**: makes no sense in a web page.", "",
  row(["Area", "Commands", "Page", "Partly", "Engine", "No", "Outside"]), row(["---", ...Array(6).fill("---:")]),
  ...Object.entries(table.areas).map(([a, l]) => row([a, Object.values(l).filter(c => c.have !== "planned").length, ...count(Object.values(l)).slice(0, 5)])), row(["**All**", built, ...sum.slice(0, 5)]),
];
for (const area of Object.keys(table.areas)) {
  const list = all.filter(c => c.area === area);
  out.push("", `## ${area}`);
  const some = list.filter(c => !["no", "outside", "planned"].includes(c.have)), none = h => list.filter(c => c.have === h).map(c => `\`${c.id}\``).join(", ");
  if (some.length) out.push("", row(["Command", "Id", "Have", ""]), row(["---", "---", "---", "---"]), ...some.map(c => row([c.name, `\`${c.id}\``, c.have, c.why || ""])));
  if (none("no")) out.push("", "Not there: " + none("no") + ".");
  if (none("planned")) out.push("", "Only planned in SolidCraft: " + none("planned") + ".");
  if (none("outside")) out.push("", `Outside: ${none("outside")}. ${[...new Set(list.filter(c => c.have === "outside").map(c => c.why))].join(" ")}`);
}
const text = out.join("\n") + "\n", file = at("../PARITY.md");
if (check) { if (!fs.existsSync(file) || fs.readFileSync(file, "utf8") !== text) wrong.push("PARITY.md is not up to date: run node demo/parity.mjs"); } else fs.writeFileSync(file, text);
console.log(Object.keys(HAVE).map((h, i) => `${h} ${sum[i]}`).join(", "));
if (wrong.length) { console.error(wrong.join("\n")); process.exit(1); }
