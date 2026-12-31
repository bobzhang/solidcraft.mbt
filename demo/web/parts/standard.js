// Standard parts: screws, nuts, washers, pins and bearings, each a component of its own, put into the holes that are clicked.
// The engine's side is demo/engine/standard_parts.mbt.
const DIMENSIONS = { across_flats: "Across the flats", barrel_diameter: "Barrel diameter", bore: "Bore", boundary: "Largest edge size", crown_radius: "Crown radius", d: "Diameter", dog_diameter: "Dog diameter", dog_length: "Dog length", flange_diameter: "Flange diameter", flange_thickness: "Flange thickness", free_height: "Height, not pressed", head_diameter: "Head diameter", head_height: "Head height", height: "Height", id_chamfer: "Chamfer inside", inner: "Inner diameter", max_round_length: "Longest round end", od_chamfer: "Chamfer outside", outer: "Outer diameter", pitch: "Pitch", point_flat_diameter: "Flat of the point", recess: "Recess", recess_depth: "Recess depth", shoulder: "Shoulder", socket: "Socket", socket_depth: "Socket depth", thickness: "Thickness", thread: "Thread", thread_length: "Thread length", width: "Width" };
const ASIDE = ["size", "default_length", "default_size", "in_standard", "lengths"];

export default page => {
  const { el } = page;
  let on = false, lib = null, there = [], system = "metric", words = "", family = null, size = 0, length = null, grade = 0, cut = false, flip = false, name = "", picks = [], sized = false, hole = "", why = "", asks = 0, timer = 0, part = null, notes = null, auto = false, through = false, washer = "0", place = ["0", "0", "0"], way = "0,0,1", slope = ["0", "0", "1"], got = "";
  const p = (textContent, className = "dim", id = "") => el("p", { className, id, textContent });
  const usual = f => Math.max(0, f.sizes.findIndex(s => s.default_size));
  const label = s => String(s.size ?? s.d);
  const lengths = () => { const own = family.sizes[size].lengths || family.lengths || null; return own && part && size === part.size && part.length && !own.includes(part.length) && !family.sizes[size].lengths ? [...own, part.length].sort((a, b) => a - b) : own; };
  const usualLength = () => { const all = lengths(), d = family.sizes[size].default_length; return !all ? null : all.some(l => Math.abs(l - d) < 1e-9) ? all.find(l => Math.abs(l - d) < 1e-9) : all[0]; };
  const long = mm => family.labels?.find(([l]) => Math.abs(l - mm) < 1e-9)?.[1] || page.length(mm);
  const threaded = () => !!family.threads?.includes("modeled");
  function take(f, at = null) { family = f; size = at ?? usual(f); sized = at != null; length = usualLength(); grade = 0; cut = cut && threaded(); hole = ""; }
  const asked = thread => JSON.stringify(part ? { component: part.component, size: label(family.sizes[size]), ...(length != null ? { length } : {}), ...(threaded() ? { thread } : {}) } : {
    family: family.family, size: label(family.sizes[size]), ...(chosen() ? { auto_length: true, ...(through ? { through_bolt: true } : {}), ...(number(washer) > 0 ? { washer_thickness_mm: number(washer) * unit() } : {}) } : length != null ? { length } : {}), ...(cut ? { thread } : {}), ...(family.materials?.length ? { grade: family.materials[grade] } : {}),
    ...(flip ? { flip: true } : {}), ...(name.trim() ? { name: name.trim() } : {}), ...(picks.length ? {} : { point: place.map(v => number(v) * unit()), direction: (way === "other" ? slope.map(number) : way.split(",").map(Number)) }), picks: picks.map(({ key, face, edge, point }) => ({ body: key, point, ...(edge != null ? { edge } : { face }) })),
  });
  const number = t => { const s = String(t).trim().replace(",", "."), n = Number(s); return s && Number.isFinite(n) ? n : NaN; }, unit = () => page.state.unitSize || 1;
  /** What the library says of a length that it chose, in the words of this panel. */
  const plainly = w => w.slice(13).replace("pick 1: ", picks.length > 1 ? "hole 1: " : "").replace(/^pick (\d+)/, "hole $1").replace(/: pass `through_bolt: true` to size the screw for a nut/, ". Tick “It goes through, into a nut” if one goes on its end").replaceAll("washer_thickness_mm", "the washer typed here");
  /** Whether its length is to suit the holes: only a screw's or a bolt's can. */
  const suits = () => !part && picks.length > 0 && !!lengths() && /screw|bolt/.test(family.family) && !/set_screw|grub/.test(family.family), chosen = () => auto && suits();
  /** What is typed that can't be used. */
  const wrong = () => chosen() && !(number(washer) >= 0) ? "The washer's thickness is a number, 0 without one." : part || picks.length ? "" : place.some(v => Number.isNaN(number(v))) ? "The place is three numbers." : way === "other" && (slope.some(v => Number.isNaN(number(v))) || slope.every(v => !number(v))) ? "The way it points is three numbers, not all 0." : "";
  const same = () => part && size === part.size && length === part.length && cut === part.cut;
  function look(now = false) {
    clearTimeout(timer);
    if (!family) return;
    timer = setTimeout(async () => {
      const mine = ++asks;
      page.mark({ spots: picks.map((q, i) => ({ at: q.point, text: String(i + 1) })) });
      got = "";
      if (same() || wrong()) { why = wrong(); page.preview(); return tell(); }
      // A thread that is cut takes seconds, so it is shown when it is made.
      const no = await page.preview("standard_part_try", asked("cosmetic"));
      if (mine !== asks || !on) return;
      why = no || "";
      if (!no && chosen()) { const made = await page.call("standard_part_tried"); if (mine !== asks || !on) return; got = [...(made?.length != null ? [`${long(made.length)} long`] : []), ...(made?.warnings || []).filter(w => w.startsWith("auto_length: ")).map(plainly)].map(t => t[0].toUpperCase() + t.slice(1) + ".").join(" "); }
      tell();
    }, now ? 0 : 200);
  }
  const tell = () => { const a = document.querySelector("#standard-why"); if (a) a.textContent = why; const b = document.querySelector("#standard-got"); if (b) b.textContent = got; };
  const again = () => { page.redraw(); look(); };
  async function open(what) {
    page.open(me); on = true; notes = null; why = "";
    try { lib ||= (await page.call("parts_library")).families; } catch (e) { why = e.message; }
    await read(); if (!on) return;
    leave(); if (what === "size") mode = "there"; page.redraw();
  }
  let mode = "all";
  function leave() { auto = through = false; washer = "0"; place = ["0", "0", "0"]; way = "0,0,1"; slope = ["0", "0", "1"]; got = ""; family = part = null; picks = []; name = ""; flip = cut = sized = false; hole = why = ""; mode = "all"; asks++; clearTimeout(timer); page.preview(); page.mark({}); }
  async function read() { const got = await page.call("standard_parts"); there = got.error ? [] : got; }
  function change(row) {
    const f = lib.find(f => f.family === row.family), i = f ? f.sizes.findIndex(s => [label(s), "d" + label(s), "Ø" + label(s)].some(t => t.toLowerCase() === String(row.size).toLowerCase())) : -1;
    if (i < 0) { why = `The library has no ${row.size} for this part any more.`; return tell(); }
    leave(); family = f; size = i; length = row.length ?? null; cut = row.thread === "modeled"; part = { ...row, size: i, length, cut }; page.redraw();
  }
  async function done() {
    if (same()) return page.close();
    if (wrong()) { why = wrong(); return tell(); }
    const text = asked(cut ? "modeled" : "cosmetic"), was = part, holes = picks.length;
    clearTimeout(timer); asks++;
    try {
      const got = await page.change(was ? "Changing the part" : "Putting the part in", "standard_part", text);
      const told = [...(got.dropped || []).map(t => `Left out: ${t}`), ...(got.warnings || []).map(w => (w.startsWith("auto_length: ") ? "Its length: " + plainly(w) + "." : w))];
      if (told.length) { const head = was ? `${got.name} is changed.` : `${got.name} is there.`; await read(); leave(); notes = [head, ...told]; mode = "told"; return page.redraw(); }
      page.close(); page.say(was ? `${got.name} is changed, everywhere it is used.` : holes ? `${got.name} is in ${got.places} ${got.places === 1 ? "hole" : "holes"}.` : `${got.name} is there.`);
    } catch (e) { why = e.message; tell(); }
  }
  async function click(hit) {
    if (!family || part || hit.body == null || (hit.face == null && hit.edge == null)) return;
    const key = page.state.bodies[hit.body].key, had = picks.findIndex(q => q.key === key && (hit.edge != null ? q.edge === hit.edge : q.edge == null && q.face === hit.face));
    if (had >= 0) picks.splice(had, 1); else picks.push({ key, face: hit.face, edge: hit.edge, point: hit.point });
    if (picks.length === 1 && had < 0 && !sized && size === usual(family)) {
      const got = await page.call("part_hole", JSON.stringify({ family: family.family, picks: [{ body: key, point: hit.point, ...(hit.edge != null ? { edge: hit.edge } : { face: hit.face }) }] }));
      if (!on || !family) return;
      if (!got.error) {
        const i = family.sizes.findIndex(s => label(s) === got.size), own = length === usualLength();
        hole = `The hole is ${page.length(got.diameter)} wide${got.thread ? `, tapped ${got.thread}` : ""}${i < 0 ? "; no size of this part is made for it" : ""}.`;
        if (i >= 0) { size = i; if (own || !lengths()?.includes(length)) length = usualLength(); }
      }
    }
    again();
  }
  const choice = (id, text, value, all, given) => { const x = el("select", { id: "standard-" + id, onchange: () => given(x.value) }, ...all.map(([v, t]) => el("option", { value: v, textContent: t }))); x.value = value; return el("div", { className: "field" }, el("label", { htmlFor: x.id, textContent: text }), x); };
  const tick = (id, text, checked, given) => el("div", { className: "field" }, el("label", { className: "tick", htmlFor: "standard-" + id }, el("input", { type: "checkbox", id: "standard-" + id, checked, onchange: e => given(e.target.checked) }), text));
  const typed = (id, text, value, given) => el("div", { className: "field" }, el("label", { htmlFor: "standard-" + id, textContent: text }), el("input", { type: "text", id: "standard-" + id, value, spellcheck: false, oninput: e => given(e.target.value) }));
  const three = (id, list) => el("div", { className: "acts" }, ...["x", "y", "z"].map((k, i) => el("input", { type: "text", id: id + k, value: list[i], ariaLabel: k.toUpperCase(), spellcheck: false, oninput: e => { list[i] = e.target.value; look(); } })));
  const row = (text, note, act) => el("li", {}, el("button", { className: "link", textContent: text, title: note, onclick: act }));
  /** The families that all the words typed are in: a word of a size opens the family at it. */
  function found() {
    const all = words.toLowerCase().split(/\s+/).filter(Boolean);
    return lib.filter(f => f.system === system).flatMap(f => {
      const about = `${f.name} ${f.standard} ${f.family}`.toLowerCase(), rest = all.filter(w => !about.includes(w)), at = rest.length === 1 ? f.sizes.findIndex(s => label(s).toLowerCase() === rest[0]) : -1;
      return !rest.length ? [[f, null]] : at >= 0 ? [[f, at]] : [];
    });
  }
  function listed() {
    const all = found();
    return all.length ? all.map(([f, at]) => row(`${f.name}${at == null ? "" : `, ${label(f.sizes[at])}`}${f.standard ? ` (${f.standard})` : ""}`, "Its sizes and lengths", () => { take(f, at); again(); })) : [el("li", { className: "dim", textContent: "None has this name." })];
  }
  const sizeText = r => `${r.name}${r.length ? `, ${lib.find(f => f.family === r.family)?.labels?.find(([l]) => Math.abs(l - r.length) < 1e-9)?.[1] || page.length(r.length)} long` : ""}`;
  function render() {
    if (!lib) return [el("h3", { textContent: "Standard parts" }), p(why || "Reading the library…", why ? "bad" : "dim")];
    if (mode === "told") return [el("h3", { textContent: notes[0] }), ...notes.slice(1).map(t => p(t, "warn")), el("div", { className: "end" }, page.button("Done", () => page.close(), true))];
    if (!family && mode === "there") return [el("h3", { textContent: "Change a part's size" }), there.length ? el("ul", { className: "list" }, ...there.map(r => row(sizeText(r), "Another size or length", () => change(r)))) : p("No standard part is in this design."), p(why, "bad", "standard-why"), el("div", { className: "acts" }, page.button("Put one in", () => { mode = "all"; page.redraw(); }))];
    if (!family) {
      const list = el("ul", { className: "list", id: "standard-list" }, ...listed());
      return [el("h3", { textContent: "Standard parts" }), el("div", { className: "field" }, el("label", { htmlFor: "standard-words", textContent: "Find" }), el("input", { type: "text", id: "standard-words", value: words, placeholder: "washer m6", spellcheck: false, oninput: e => { words = e.target.value; list.replaceChildren(...listed()); } })),
        choice("system", "Sizes in", system, [["metric", "Metric"], ["inch", "Inch"]], v => { system = v; page.redraw(); }), list,
        ...(there.length ? [el("div", { className: "acts" }, page.button("Change one that is there", () => { mode = "there"; page.redraw(); }))] : [])];
    }
    const s = family.sizes[size], all = lengths();
    const facts = Object.entries(s).filter(([k]) => !ASIDE.includes(k)).flatMap(([k, v]) => [el("dt", { textContent: DIMENSIONS[k] || k.replaceAll("_", " ") }), el("dd", { textContent: typeof v === "number" ? page.length(v) : String(v) })]);
    return [el("h3", { textContent: part ? part.name : family.name }), ...(family.standard ? [p(family.standard)] : []),
      ...(part ? [p("Every place of this part changes with it.")] : [p(picks.length ? `In ${picks.length} ${picks.length === 1 ? "hole" : "holes"}. Click one again to leave it out.` : "Click the wall or the rim of each hole it goes into. Without a hole it goes to the place below."), ...(hole ? [p(hole)] : [])]),
      choice("size", "Size", String(size), family.sizes.map((s, i) => [String(i), label(s)]), v => { const own = length === usualLength(), had = length; size = +v; sized = true; length = !own && lengths()?.includes(had) ? had : usualLength(); again(); }),
      ...(s.in_standard === false ? [p("The standard itself doesn't have this size.")] : []),
      ...(all ? [choice("length", "Length", chosen() ? "auto" : String(length), [...(suits() ? [["auto", "To suit the holes"]] : []), ...all.map(l => [String(l), long(l)])], v => { auto = v === "auto"; if (!auto) length = +v; again(); }), ...(chosen() ? [tick("through", "It goes through, into a nut", through, v => { through = v; look(); }), typed("washer", `Washer under its head, in ${page.state.units}`, washer, v => { washer = v; look(); }), p(got, "", "standard-got")] : [])] : []),
      ...(!part && family.materials?.length ? [choice("grade", "Material", String(grade), family.materials.map((m, i) => [String(i), m]), v => { grade = +v; look(); })] : []),
      ...(threaded() ? [tick("cut", "Cut its thread into the body, which is slow", cut, v => { cut = v; look(); })] : []),
      ...(part || picks.length ? [] : [el("div", { className: "field" }, el("label", { htmlFor: "standard-x", textContent: `Place, in ${page.state.units}` }), three("standard-", place)), choice("way", "It points", way, [["0,0,1", "Up, along Z"], ["0,0,-1", "Down, against Z"], ["1,0,0", "Along X"], ["-1,0,0", "Against X"], ["0,1,0", "Along Y"], ["0,-1,0", "Against Y"], ["other", "Another way…"]], v => { way = v; again(); }), ...(way === "other" ? [three("standard-to-", slope)] : [])]),
      ...(part ? [] : [tick("flip", "The other way round", flip, v => { flip = v; look(); }), el("div", { className: "field" }, el("label", { htmlFor: "standard-name", textContent: "Name, or empty" }), el("input", { type: "text", id: "standard-name", value: name, spellcheck: false, oninput: e => { name = e.target.value; } }))]),
      el("dl", { className: "facts" }, ...facts), p(why, "bad", "standard-why"),
      el("div", { className: "end" }, page.button("Back", () => { const m = part ? "there" : "all"; leave(); mode = m; page.redraw(); }), page.button("OK", done, true))];
  }
  const me = {
    name: "standard",
    menu: { title: "Assembly", icon: "components", items: () => (page.state ? [["hole", "Standard part", "A screw, nut, washer, pin or bearing, in the holes you click", () => open("new")], ["hole", "Change part size", "Another size, length or thread for a standard part that is there", () => open("size")]] : []) },
    render, click,
    mode: () => `${mode} ${family?.family || ""}`,
    back: () => { if (!family || part && mode === "all" && !there.length) return false; const m = part ? "there" : "all"; leave(); mode = m; page.redraw(); return true; },
    changed: async opened => { if (!on || mode === "told") return; if (opened) return page.close(); await read(); if (on) { leave(); page.redraw(); } },
    closed: () => { on = false; leave(); notes = null; },
  };
  return me;
};
