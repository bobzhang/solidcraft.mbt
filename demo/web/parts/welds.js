// Welds: laid where parts meet, listed with how they stand, with what the workshop has to know of them.
// The engine's side is demo/engine/welds.mbt. Their beads are drawn as long as the design has them.
import symbolsOn from "./weld_symbols.js";

const NEXT = [240, 170, 40];
const FACES = [["convex", "Rounded outwards"], ["flat", "Flat"], ["concave", "Hollow"]];
const POSITIONS = ["PA", "PB", "PC", "PD", "PE", "PF", "PG", "PH", "PJ", "PK"];
const PROCESSES = [["135", "MAG (135)"], ["131", "MIG (131)"], ["136", "Flux-cored wire (136)"], ["138", "Metal-cored wire (138)"], ["141", "TIG (141)"], ["111", "Stick electrode (111)"], ["121", "Submerged arc (121)"], ["15", "Plasma (15)"], ["52", "Laser (52)"], ["", "Not said"]];
const LEVELS = ["", "ISO 5817-B", "ISO 5817-C", "ISO 5817-D", "ISO 10042-B", "ISO 10042-C", "ISO 10042-D"];
const DATA = [["wps", "Procedure (WPS)"], ["filler", "Filler"], ["tail_text", "Words in the tail of its symbol"]];
const STANDS = { built: "", no_longer_fits: "doesn't fit any more", lost: "its place is gone", ambiguous: "its place is in pieces", failed: "can't be laid", suppressed: "suppressed", converted: "made a body", unknown: "can't be shown here" };

/** The notes with those that say the same of several joints told once. */
const folded = notes => { const all = new Map(); for (const t of notes) { const key = t.replace(/\bjoint \d+/i, "joint"), n = /\bjoint (\d+)/i.exec(t)?.[1]; if (!all.has(key)) all.set(key, { t, more: [] }); else if (n) all.get(key).more.push(n); } return [...all.values()].map(({ t, more }) => more.length ? `${t} (The same for joint${more.length > 1 ? "s" : ""} ${more.join(", ")}.)` : t); };
export default page => {
  const { el } = page;
  const fresh = () => ({ weld_type: "fillet", by: "z", sizes: { z: "", a: "" }, h: "", face: "convex", both_sides: false, side: "arrow", field_weld: false, all_around: false, corners: "", corners_at: [], passes_shown: false, passes: "", process: "135", position: "", quality: "", wps: "", filler: "", tail_text: "" });
  let on = false, list = { welds: [] }, mode = "list", picks = [], z = fresh(), at = null, kept = {}, why = "", told = [], asks = 0, timer = 0, ticked = new Set(), many = {}, shown = null, reads = 0, notes = [];
  let corners = [], reading = false, upTo = false, copy = null, marked = null; // a size being measured, a copy being made, the symbol being changed
  const symbols = symbolsOn(page);
  const unit = () => page.state?.unitSize || 1, units = () => page.state?.units || "mm";
  const p = (textContent, className = "dim", id = "") => el("p", { className, id, textContent });
  const draw = () => page.view?.setBeads([...list.welds.filter(w => w.places?.length && w.id !== at).map(w => ({ places: w.places, color: w.colour })), ...(shown ? [{ places: shown, color: NEXT }] : [])]);
  /** The welds as they stand now: they are laid again on the parts whenever the design changes. */
  async function read() {
    const mine = ++reads;
    reading = true;
    let got; try { got = page.state ? await page.call("weld_list") : { welds: [] }; } catch { if (mine === reads) reading = false; return; }
    if (mine !== reads) return;
    reading = false;
    symbols.read().then(() => on && mode === "symbol" && page.redraw());
    list = got; for (const id of [...ticked]) if (!list.welds.some(w => w.id === id)) ticked.delete(id);
    if ([at, copy?.id, marked].some(id => id != null && !list.welds.some(w => w.id === id))) back();
    draw(); if (on) page.redraw();
  }
  const least = text => { const t = String(text).trim(); return /^[\d.,]+$/.test(t) ? t.replace(",", ".") : t; };
  function asked() {
    const size = {}; for (const [key, text] of [[z.by, z.sizes[z.by]], ...(z.face === "flat" ? [] : [["h", z.h]])]) if (String(text).trim()) size[key] = least(text);
    if (!size[z.by]) throw new Error("Say how large it is.");
    // What was saved with it and has no field here stays with it.
    const { picks: _, size: had = {}, ...rest } = kept, own = Object.fromEntries(Object.entries(had).filter(([k]) => !["a", "z", "h"].includes(k)));
    const weld = { ...rest, weld_type: "fillet", size: { ...own, ...size }, size_by_leg: z.by === "z", face: z.face, both_sides: z.both_sides, side: z.side, field_weld: z.field_weld, all_around: z.all_around, passes_shown: z.passes_shown };
    for (const key of ["corners", "passes"]) delete weld[key];
    if (z.corners) weld.corners = z.corners;
    if (z.corners_at.length) weld.corners_at = z.corners_at; else delete weld.corners_at;
    if (z.passes_shown && z.passes.trim()) { weld.passes = z.passes.trim().split(/[\s,;+]+/).map(Number); if (!weld.passes.every(n => Number.isInteger(n) && n > 0)) throw new Error("The passes of each layer are whole numbers, like 1, 2, 3."); if (weld.passes.length === 1) weld.passes = Array(Math.min(20, weld.passes[0])).fill(1); }
    for (const key of ["process", "position", "quality", "wps", "filler", "tail_text"]) { delete weld[key]; if (z[key].trim()) weld[key] = z[key].trim(); }
    return JSON.stringify({ act: "lay", weld, picks: picks.map(({ saved, key, face, edge, point }) => (saved ? { saved } : { body: key, point, ...(edge != null ? { edge } : { face }) })), ...(at != null ? { replace: at } : {}) });
  }
  function look(now = false) {
    clearTimeout(timer); mark();
    timer = setTimeout(async () => {
      const mine = ++asks; let got = {};
      if (picks.length) try { got = await page.call("weld_preview", asked()); } catch (e) { got = { error: e.message }; }
      if (mine !== asks || mode !== "one") return;
      why = got.error || ""; notes = got.notes || []; const turns = got.corners || []; if (JSON.stringify(turns) !== JSON.stringify(corners)) { corners = turns; page.redraw(); number(); } shown = got.places?.length ? got.places : null; draw(); tell();
    }, now ? 0 : 250);
  }
  const mark = () => page.mark({ spots: (mode === "copy" ? copy.mirror ? [copy.mirror] : [] : picks).map((q, i) => ({ at: q.point, text: String(i + 1) })) });
  /** The corners' numbers, as their buttons have them, on the model. */
  const number = page.over((g, w, h, cam) => { if (!on || mode === "list") return; corners.filter(k => k.swaps).forEach((k, i) => { const [x, y] = cam.toScreen(k.at, w, h); if (!Number.isFinite(x + y)) return; g.save(); g.font = "600 11px system-ui,sans-serif"; g.textAlign = "center"; g.textBaseline = "middle"; g.beginPath(); g.arc(x, y, 9, 0, 7); g.fillStyle = "#1b1f27"; g.fill(); g.strokeStyle = "#f0aa28"; g.stroke(); g.fillStyle = "#fff"; g.fillText(String(i + 1), x, y); g.restore(); }); });
  const tell = () => { const a = document.querySelector("#welds-why"), b = document.querySelector("#welds-notes"); if (a) a.textContent = why; if (b) b.replaceChildren(...folded(notes).map(t => p(t))); };
  function back() { mode = "list"; upTo = false; corners = []; copy = marked = null; picks = []; at = null; kept = {}; shown = null; why = ""; notes = []; asks++; clearTimeout(timer); page.mark({}); }
  function start(weld = null) {
    back(); mode = "one"; z = fresh(); told = [];
    if (weld) {
      const s = weld.settings, now = (weld.followed || s).picks?.line || [], text = x => (x == null ? "" : String(+(x / unit()).toFixed(9)));
      at = weld.id; kept = s; picks = now.map(q => ({ saved: q, point: q.edge || q.face || q.point }));
      z = { ...z, ...Object.fromEntries(["process", "position", "quality", "wps", "filler", "tail_text"].map(k => [k, s[k] || ""])), by: s.size?.a != null && s.size?.z == null ? "a" : "z", sizes: { z: text(s.size?.z), a: text(s.size?.a) }, h: text(s.size?.h), face: FACES.some(([v]) => v === s.face) ? s.face : "convex", both_sides: !!s.both_sides, side: s.side || "arrow", field_weld: !!s.field_weld, all_around: !!s.all_around, corners: s.corners === "mitred" ? "mitred" : "", corners_at: s.corners_at || [], passes_shown: !!s.passes_shown, passes: (s.passes || []).join(", ") };
    }
    if (!z.sizes.z && !z.sizes.a) z.sizes = { z: String(+(4.2 / unit()).toPrecision(3)), a: String(+(3 / unit()).toPrecision(3)) };
    if (!z.h) z.h = String(+(1 / unit()).toPrecision(3));
    page.redraw(); look(true);
  }
  const foreign = w => w.settings.weld_type !== "fillet" || ["z1", "z2", "h2", "s"].some(k => w.settings.size?.[k] != null) || ["different_halves", "spans", "extent", "sections", "path", "other_side"].some(k => { const v = w.settings[k]; return v && !(Array.isArray(v) && !v.length); });
  async function change(text, what) { try { const got = await page.change(text, "weld", JSON.stringify(what)); why = ""; return got || {}; } catch (e) { why = e.message; tell(); return null; } }
  async function done() {
    let text; try { text = asked(); } catch (e) { why = e.message; return tell(); }
    clearTimeout(timer); asks++; const was = at;
    try { const got = await page.change(was != null ? "Changing the weld" : "Laying the weld", "weld", text); back(); told = [was != null ? "It is changed." : `Weld W${got.number} is laid.`, ...folded(got.notes || [])]; await read(); page.redraw(); } catch (e) { why = e.message; tell(); }
  }
  async function fit(w) {
    const { size, mm } = w.fits, s = structuredClone(w.settings), { picks: _, ...rest } = s;
    if (await change("Making the weld fit", { act: "lay", replace: w.id, weld: { ...rest, size: { ...sizes(s), [size]: `${mm} mm` } }, picks: ((w.followed || s).picks?.line || []).map(saved => ({ saved })) })) read();
  }
  const sizes = s => Object.fromEntries(Object.entries(s.size || {}).map(([k, v]) => [k, k === "n" ? v : `${v} mm`]));
  const choice = (id, text, value, all, given) => { const x = el("select", { id: "welds-" + id, onchange: () => given(x.value) }, ...all.map(([v, t]) => el("option", { value: v, textContent: t }))); if (!all.some(([v]) => v === value)) x.append(el("option", { value, textContent: value })); x.value = value; return el("div", { className: "field" }, el("label", { htmlFor: x.id, textContent: text }), x); };
  const typed = (id, text, value, given) => el("div", { className: "field" }, el("label", { htmlFor: "welds-" + id, textContent: text }), el("input", { type: "text", id: "welds-" + id, value, spellcheck: false, oninput: e => given(e.target.value) }));
  const tick = (id, text, checked, given) => el("div", { className: "field" }, el("label", { className: "tick", htmlFor: "welds-" + id }, el("input", { type: "checkbox", id: "welds-" + id, checked, onchange: e => given(e.target.checked) }), text));
  const data = (of, given, none) => [
    choice("process", "Process", of.process ?? none, [...(none ? [[none, "As it is"]] : []), ...PROCESSES], v => given("process", v)),
    choice("position", "Position", of.position ?? none, [...(none ? [[none, "As it is"]] : []), ["", "Not said"], ...POSITIONS.map(v => [v, v])], v => given("position", v)),
    choice("quality", "Quality", of.quality ?? none, [...(none ? [[none, "As it is"]] : []), ...LEVELS.map(v => [v, v || "Not said"])], v => given("quality", v)),
  ];
  function paneOne() {
    const set = (key, v) => { z[key] = v; page.redraw(); look(); };
    return [el("h3", { textContent: at == null ? "Fillet weld" : list.welds.find(w => w.id === at)?.name || "Weld" }),
      p(picks.length ? `${picks.length} ${picks.length === 1 ? "place is" : "places are"} picked. Click one again to leave it out.` : "Click the edge where two parts meet, or a face of each part."),
      choice("by", "Its size is", z.by, [["z", "The leg, z"], ["a", "The throat, a"]], v => set("by", v)),
      typed("size", `${z.by === "z" ? "Leg" : "Throat"}, in ${units()}`, z.sizes[z.by], v => { z.sizes[z.by] = v; look(); }),
      upTo ? p("Click the edge or the face that it should reach.", "dim", "welds-upto") : page.button("Up to…", () => { if (!picks.length) { why = "Click first where the parts meet."; return tell(); } upTo = true; why = ""; page.redraw(); }),
      choice("face", "Its face", z.face, FACES, v => set("face", v)),
      ...(z.face === "flat" ? [] : [typed("h", `${z.face === "convex" ? "Rises" : "Sinks"} by, in ${units()}`, z.h, v => { z.h = v; look(); })]),
      tick("both", "On both sides of the plate", z.both_sides, v => set("both_sides", v)),
      ...(z.both_sides ? [] : [choice("side", "On the", z.side, [["arrow", "Side picked"], ["other", "Other side"]], v => set("side", v))]),
      tick("around", "All around the standing part", z.all_around, v => set("all_around", v)), ...(z.all_around && at == null ? [p("Click the standing part first, then what it stands on: then one bead runs round it.")] : []),
      choice("corners", "Round an outside corner it is", z.corners, [["", "Wrapped"], ["mitred", "Mitred"]], v => { z.corners_at = []; set("corners", v); }),
      ...corners.filter(k => k.swaps).map((k, i) => { const now = k.corners === "mitred"; return page.button(`Corner ${i + 1}: ${now ? "mitred, wrap it" : "wrapped, mitre it"}`, () => { const same = c => c.at.every((x, j) => Math.abs(x - k.at[j]) < 1e-3); set("corners_at", [...z.corners_at.filter(c => !same(c)), { at: k.at, corners: now ? "wrapped" : "mitred" }]); }); }),
      tick("passes-shown", "Multiple passes", z.passes_shown, v => set("passes_shown", v)),
      ...(z.passes_shown ? [typed("passes", "Passes in each layer, like 1, 2, 3 (one number: so many layers of one; empty: as many as it needs)", z.passes, v => { z.passes = v; look(); })] : []),
      tick("field", "Made on site", z.field_weld, v => { z.field_weld = v; }),
      ...data(z, (key, v) => { z[key] = v; }), ...DATA.map(([key, text]) => typed(key, text, z[key], v => { z[key] = v; })),
      p(why, "bad", "welds-why"), el("div", { id: "welds-notes" }, ...folded(notes).map(t => p(t))),
      el("div", { className: "end" }, page.button("Back", () => { back(); draw(); page.redraw(); }), page.button("OK", done, true))];
  }
  function paneList() {
    const all = list.welds, some = all.filter(w => ticked.has(w.id)), ids = some.map(w => w.id);
    const line = w => {
      const word = STANDS[w.status] ?? w.status, own = foreign(w);
      return el("li", {}, el("label", { className: "tick" }, el("input", { type: "checkbox", id: "welds-w" + w.id, checked: ticked.has(w.id), onchange: e => { e.target.checked ? ticked.add(w.id) : ticked.delete(w.id); page.redraw(); } }), `${w.name}${w.symbol ? `: ${w.symbol}` : ""}${word ? ` (${word})` : ""}`), ...(w.passes ? [p(`In ${w.passes.reduce((a, b) => a + b, 0)} passes: ${w.passes.join(" + ")}`)] : []),
        ...(w.why ? [p(w.why, w.status === "suppressed" || w.status === "converted" ? "dim" : "warn")] : []), ...folded(w.notes || []).map(t => p(t)),
        el("div", { className: "acts" }, ...(w.status === "suppressed" ? [] : [own ? p("It has settings that this page can't change yet.") : page.button("Change", () => start(w))]), ...(w.status === "suppressed" ? [] : [page.button("Copy…", () => { back(); mode = "copy"; copy = { id: w.id, by: "offset", offset: ["0", "0", "0"], mirror: null, onto: {} }; page.redraw(); })]), page.button("Symbol…", () => { back(); mode = "symbol"; marked = w.id; page.redraw(); }), ...(w.fits ? [page.button(`Make it ${page.length(w.fits.mm)}`, () => fit(w))] : [])));
    };
    const act = (text, what) => page.button(text, async () => { if (await change("Changing the welds", { ids, ...what })) read(); });
    return [el("h3", { textContent: "Welds" }), ...told.map((t, i) => p(t, i ? "dim" : "")), ...(list.error ? [p(list.error, "bad")] : []),
      ...(all.length ? [el("ul", { className: "list" }, ...all.map(line))] : list.error ? [p("The welds of this design can't be shown here. They stay in the file.")] : [p(reading ? "Laying the welds on the parts…" : "This design has no welds.")]), p(why, "bad", "welds-why"),
      el("div", { className: "acts" }, page.button("Lay a weld", () => start(), true), ...(all.length > 1 ? [page.button(some.length === all.length ? "Tick none" : "Tick all", () => { ticked = new Set(some.length === all.length ? [] : all.map(w => w.id)); page.redraw(); })] : [])),
      ...(some.length ? [el("h4", { textContent: some.length === 1 ? some[0].name : `${some.length} welds` }), el("div", { className: "acts" }, act("Delete", { act: "delete" }), page.button("Make bodies of the beads", async () => { const got = await change("Making bodies", { act: "bodies", ids }); if (got) { told = [`${got.made} ${got.made === 1 ? "bead is a body" : "beads are bodies"} now.`, ...(got.left || [])]; read(); } }), some.every(w => w.status === "suppressed") ? act("Bring back", { act: "suppress", on: false }) : act("Suppress", { act: "suppress", on: true })),
        ...data(many, (key, v) => { if (v === "-") delete many[key]; else many[key] = v; page.redraw(); }, "-"), ...DATA.map(([key, text]) => typed("many-" + key, `${text}, if it changes`, many[key] || "", v => { if (v.trim()) many[key] = v.trim(); else delete many[key]; })),
        page.button("Write it to these welds", async () => { const set = Object.fromEntries(Object.entries(many).filter(([, v]) => v)), clear = Object.keys(many).filter(k => !many[k]); if (await change("Writing the data", { act: "edit", ids, set, clear })) { many = {}; told = ["It is written to them."]; read(); } })] : []),
      ...(all.length ? [el("h4", { textContent: "For the workshop" }), choice("class", "Execution class (EN 1090-2)", list.class || "", [["", "Not said"], ...[1, 2, 3, 4].map(n => ["EXC" + n, "EXC" + n])], async v => { if (await change("Setting the class", { act: "class", class: v })) read(); }),
        ...(all.length > 1 ? [p("The order they are made in:"), el("ol", { className: "list" }, ...(list.order || []).map((id, i, o) => { const w = all.find(w => w.id === id); return el("li", {}, `${i + 1}. ${w?.name || id} `, ...(i ? [page.button("Earlier", async () => { const next = [...o]; next.splice(i - 1, 2, id, o[i - 1]); if (await change("Changing the order", { act: "order", ids: next })) read(); })] : [])); })),
          el("div", { className: "acts" }, ...(list.order?.length === all.length ? [] : [page.button("Put all in the order", async () => { const had = list.order || []; if (await change("Setting the order", { act: "order", ids: [...had, ...all.map(w => w.id).filter(id => !had.includes(id))] })) read(); })]), ...(list.order?.length ? [page.button("No order", async () => { if (await change("Taking the order away", { act: "order", ids: [] })) read(); })] : []))] : []),
        el("div", { className: "acts" }, page.button("How all symbols look…", () => { back(); mode = "symbol"; page.redraw(); })),
        el("div", { className: "acts" }, ...["csv", "json"].map(f => page.button(`List as ${f.toUpperCase()}`, async () => { const got = await page.call("weld_file", f); if (got.error) { why = got.error; return tell(); } page.save(got.text, `${page.state.name || "design"} welds.${f}`); })))] : [])];
  }
  // ---- a size measured up to something
  async function measure(hit) {
    if (hit.body == null || (hit.face == null && hit.edge == null)) return;
    const mine = ++asks, key = z.by, target = { body: page.state.bodies[hit.body].key, point: hit.point, ...(hit.edge != null ? { edge: hit.edge } : { face: hit.face }) };
    let got; try { got = await page.call("weld_size", JSON.stringify({ ...JSON.parse(asked()), size: key, target })); } catch (e) { got = { error: e.message }; }
    if (mine !== asks || mode !== "one") return;
    upTo = false;
    if (got.error) { page.redraw(); why = got.error; return tell(); }
    z.sizes[key] = String(+(got.mm / unit()).toFixed(unit() > 1 ? 4 : 2)); page.redraw(); look(true);
  }
  // ---- laid again elsewhere
  function mirrorAt(hit) {
    if (copy.by !== "mirror" || hit.body == null || hit.face == null) return;
    const mine = copy, n = ++asks, key = page.state.bodies[hit.body].key;
    page.call("joint_side", JSON.stringify({ body: key, face: hit.face, point: hit.point })).then(got => {
      if (copy !== mine || n !== asks) return;
      why = got.error || (got.what === "a flat face" ? "" : "It is mirrored across a flat face.");
      if (!why) copy.mirror = { at: got.at, text: "Mirror", normal: got.out };
      mark(); page.redraw(); tell();
    });
  }
  function paneCopy() {
    const w = list.welds.find(w => w.id === copy.id), names = [...new Set(Object.values((w.followed || w.settings).picks || {}).flat().map(q => q.body).filter(Boolean))], bodies = page.state.bodies.map(b => b.name);
    return [el("h3", { textContent: `Copy ${w.name}` }), choice("copy-by", "The copy is", copy.by, [["offset", "Moved"], ["mirror", "Mirrored"], ["parts", "In place, on other parts"]], v => { copy.by = v; why = ""; mark(); page.redraw(); }),
      ...(copy.by === "offset" ? ["X", "Y", "Z"].map((n, i) => typed("copy-" + n.toLowerCase(), `Along ${n}, in ${units()}`, copy.offset[i], v => { copy.offset[i] = v; })) : copy.by === "mirror" ? [p(copy.mirror ? "The face is picked. Click another to change it." : "Click the flat face to mirror it across.")] : []),
      el("h4", { textContent: "On these parts" }), ...names.map((name, i) => choice("copy-part" + i, `Instead of ${name}`, copy.onto[name] || name, [...new Set([name, ...bodies])].map(b => [b, b]), v => { v === name ? delete copy.onto[name] : (copy.onto[name] = v); })),
      p(why, "bad", "welds-why"), el("div", { className: "end" }, page.button("Back", () => { back(); draw(); page.redraw(); }), page.button("Copy", async () => {
        const ask = { act: "copy", id: copy.id, onto: copy.onto };
        if (copy.by === "offset") { ask.offset = copy.offset.map(t => Number(String(t).trim().replace(",", ".") || 0) * unit()); if (!ask.offset.every(Number.isFinite)) { why = "How far is a number."; return tell(); } }
        if (copy.by === "mirror") { if (!copy.mirror) { why = "Click the flat face to mirror it across."; return tell(); } ask.mirror = { point: copy.mirror.at, normal: copy.mirror.normal }; }
        const got = await change("Copying the weld", ask);
        if (got) { back(); told = [`Weld W${got.number} is laid.`, ...folded(got.notes || [])]; await read(); page.redraw(); }
      }, true))];
  }
  // ---- how a symbol stands on the model
  function paneSymbol() {
    const s = marked == null ? null : symbols.of(marked), look = (s ? s.look : symbols.look) || {}, all = marked == null;
    if (!all && !s) return [p("Reading the symbol…")];
    const give = (key, v) => { const next = { ...look }; if (v == null) delete next[key]; else next[key] = v; change("Changing the symbol", { act: "look", ...(all ? {} : { id: marked }), look: next }); };
    const number = (key, text, unit) => typed("symbol-" + key, `${text}, in points (empty: ${all ? "as usual" : "as all are"})`, look[key] ?? "", () => {});
    const named = look.font?.named, hex = "#" + (look.colour || [0, 0, 0]).map(x => x.toString(16).padStart(2, "0")).join("");
    const size = number("font_size", "Letters high"), wide = number("line_width", "Lines wide");
    for (const [key, box] of [["font_size", size], ["line_width", wide]]) box.querySelector("input").onchange = e => { const t = e.target.value.trim().replace(",", "."); if (t && !Number.isFinite(+t)) { why = "That is not a number."; return tell(); } give(key, t ? +t : null); };
    const color = el("input", { type: "color", id: "welds-symbol-colour", value: hex, onchange: e => give("colour", [1, 3, 5].map(i => parseInt(e.target.value.slice(i, i + 2), 16))) });
    const name = typed("symbol-named", "The font's name on this computer", named || "", () => {}); name.querySelector("input").onchange = e => { const t = e.target.value.trim(); if (t) give("font", { named: t }); };
    const place = all ? [] : [p(s.ties?.length ? "Drag the symbol in the view, or its arrowhead along the joint." : s.why || "Its joint isn't found, so it can't be shown on the model."),
      el("div", { className: "acts" }, page.button(s.hidden ? "Show it" : "Hide it", () => change("Showing the symbol", { act: "show", ids: [marked], on: s.hidden })), page.button(s.deleted ? "Put it back" : "Delete it", () => change("Changing the symbol", { act: "symbols", ids: [marked], on: s.deleted })), ...(s.offset || s.along != null ? [page.button("Back to its usual place", () => change("Moving the symbol", { act: "place", id: marked, reset: true }))] : []))];
    const shownAll = symbols.list.some(w => !w.hidden), ids = symbols.list.filter(w => w.hidden !== shownAll).map(w => w.id);
    return [el("h3", { textContent: all ? "How all symbols look" : `Symbol of ${s.name}` }), ...(all && ids.length ? [el("div", { className: "acts" }, page.button(shownAll ? "Hide all" : "Show all", () => change("Showing the symbols", { act: "show", ids, on: !shownAll })))] : []), ...(s?.deleted ? [p("It is deleted from the model. The weld itself stays.")] : s?.hidden ? [p("It is hidden.")] : []), ...place,
      el("div", { className: "field" }, el("label", { htmlFor: color.id, textContent: look.colour ? "Its colour" : `Its colour (now ${all ? "the usual one" : "that of all"})` }), color), ...(look.colour ? [el("div", { className: "acts" }, page.button("No colour of its own", () => give("colour", null)))] : []),
      size, wide, choice("symbol-font", "Font", named ? "named" : look.font || "", [["", all ? "As usual" : "As all are"], ["proportional", "Proportional"], ["monospace", "Monospace"], ["named", "One of this computer"]], v => { if (v === "named") { why = ""; const box = document.querySelector("#welds-symbol-named"); box.closest(".field").hidden = false; return box.focus(); } give("font", v || null); }), Object.assign(name, { hidden: !named }),
      p(why, "bad", "welds-why"), el("div", { className: "end" }, page.button("Back", () => { back(); draw(); page.redraw(); }, true))];
  }
  const me = {
    name: "welds",
    menu: { title: "Assembly", icon: "components", items: () => (page.state ? [["edges", "Weld", "A fillet weld where two parts meet", () => { page.open(me); on = true; start(); }], ...(list.welds.length || list.error ? [["edges", "Welds", "All of them, how they stand, and what the workshop has to know", () => { page.open(me); on = true; back(); told = []; draw(); page.redraw(); }]] : [])] : []) },
    render: () => (mode === "one" ? paneOne() : mode === "copy" ? paneCopy() : mode === "symbol" ? paneSymbol() : paneList()),
    /** A symbol of a weld is dragged where it should stand. */
    hold: e => (mode === "one" || mode === "copy") ? null : symbols.hold(e, async ask => { if (!await change("Moving the symbol", ask)) symbols.read(); }),
    symbols: () => symbols.seen,
    mode: () => mode + (at ?? copy?.id ?? marked),
    click(hit) {
      if (mode === "copy") return mirrorAt(hit);
      if (upTo) return measure(hit);
      if (mode !== "one" || hit.body == null || (hit.face == null && hit.edge == null)) return;
      const key = page.state.bodies[hit.body].key, had = picks.findIndex(q => !q.saved && q.key === key && (hit.edge != null ? q.edge === hit.edge : q.edge == null && q.face === hit.face));
      if (had >= 0) picks.splice(had, 1); else picks.push({ key, face: hit.face, edge: hit.edge, point: hit.point });
      page.redraw(); look();
    },
    changed(opened) { if (opened) { list = { welds: [] }; ticked = new Set(); told = []; if (on) back(); } read(); },
    back: () => { if (upTo) { upTo = false; page.redraw(); return true; } if (mode === "list" || !list.welds.length) return false; back(); draw(); page.redraw(); return true; },
    closed: () => { on = false; back(); told = []; many = {}; draw(); },
  };
  return me;
};
