// Welds: laid where parts meet, listed with how they stand, with what the workshop has to know of them.
// The engine's side is demo/engine/welds.mbt. Their beads are drawn as long as the design has them.
const BEAD = [196, 164, 120], NEXT = [240, 170, 40];
const FACES = [["convex", "Rounded outwards"], ["flat", "Flat"], ["concave", "Hollow"]];
const POSITIONS = ["PA", "PB", "PC", "PD", "PE", "PF", "PG", "PH", "PJ", "PK"];
const PROCESSES = [["135", "MAG (135)"], ["131", "MIG (131)"], ["136", "Flux-cored wire (136)"], ["138", "Metal-cored wire (138)"], ["141", "TIG (141)"], ["111", "Stick electrode (111)"], ["121", "Submerged arc (121)"], ["15", "Plasma (15)"], ["52", "Laser (52)"], ["", "Not said"]];
const LEVELS = ["", "ISO 5817-B", "ISO 5817-C", "ISO 5817-D", "ISO 10042-B", "ISO 10042-C", "ISO 10042-D"];
const DATA = [["wps", "Procedure (WPS)"], ["filler", "Filler"], ["tail_text", "Words in the tail of its symbol"]];
const STANDS = { built: "", no_longer_fits: "doesn't fit any more", lost: "its place is gone", ambiguous: "its place is in pieces", failed: "can't be laid", suppressed: "suppressed", converted: "made a body", unknown: "can't be shown here" };

export default page => {
  const { el } = page;
  const fresh = () => ({ weld_type: "fillet", by: "z", sizes: { z: "", a: "" }, h: "", face: "convex", both_sides: false, side: "arrow", field_weld: false, all_around: false, process: "135", position: "", quality: "", wps: "", filler: "", tail_text: "" });
  let on = false, list = { welds: [] }, mode = "list", picks = [], z = fresh(), at = null, kept = {}, why = "", told = [], asks = 0, timer = 0, ticked = new Set(), many = {}, shown = null, reads = 0, notes = [];
  const unit = () => page.state?.unitSize || 1, units = () => page.state?.units || "mm";
  const p = (textContent, className = "dim", id = "") => el("p", { className, id, textContent });
  const draw = () => page.view?.setBeads([...list.welds.filter(w => w.places?.length && w.id !== at).map(w => ({ places: w.places, color: BEAD })), ...(shown ? [{ places: shown, color: NEXT }] : [])]);
  /** The welds as they stand now: they are laid again on the parts whenever the design changes. */
  async function read() {
    const mine = ++reads;
    let got; try { got = page.state ? await page.call("weld_list") : { welds: [] }; } catch { return; }
    if (mine !== reads) return;
    list = got; for (const id of [...ticked]) if (!list.welds.some(w => w.id === id)) ticked.delete(id);
    if (at != null && !list.welds.some(w => w.id === at)) back();
    draw(); if (on) page.redraw();
  }
  const least = text => { const t = String(text).trim(); return /^[\d.,]+$/.test(t) ? t.replace(",", ".") : t; };
  function asked() {
    const size = {}; for (const [key, text] of [[z.by, z.sizes[z.by]], ...(z.face === "flat" ? [] : [["h", z.h]])]) if (String(text).trim()) size[key] = least(text);
    if (!size[z.by]) throw new Error("Say how large it is.");
    // What was saved with it and has no field here stays with it.
    const { picks: _, size: had = {}, ...rest } = kept, own = Object.fromEntries(Object.entries(had).filter(([k]) => !["a", "z", "h"].includes(k)));
    const weld = { ...rest, weld_type: "fillet", size: { ...own, ...size }, size_by_leg: z.by === "z", face: z.face, both_sides: z.both_sides, side: z.side, field_weld: z.field_weld, all_around: z.all_around };
    for (const key of ["process", "position", "quality", "wps", "filler", "tail_text"]) { delete weld[key]; if (z[key].trim()) weld[key] = z[key].trim(); }
    return JSON.stringify({ act: "lay", weld, picks: picks.map(({ saved, key, face, edge, point }) => (saved ? { saved } : { body: key, point, ...(edge != null ? { edge } : { face }) })), ...(at != null ? { replace: at } : {}) });
  }
  function look(now = false) {
    clearTimeout(timer); mark();
    timer = setTimeout(async () => {
      const mine = ++asks; let got = {};
      if (picks.length) try { got = await page.call("weld_preview", asked()); } catch (e) { got = { error: e.message }; }
      if (mine !== asks || mode !== "one") return;
      why = got.error || ""; notes = got.notes || []; shown = got.places?.length ? got.places : null; draw(); tell();
    }, now ? 0 : 250);
  }
  const mark = () => page.mark({ spots: picks.map((q, i) => ({ at: q.point, text: String(i + 1) })) });
  const tell = () => { const a = document.querySelector("#welds-why"), b = document.querySelector("#welds-notes"); if (a) a.textContent = why; if (b) b.replaceChildren(...notes.map(t => p(t))); };
  function back() { mode = "list"; picks = []; at = null; kept = {}; shown = null; why = ""; notes = []; asks++; clearTimeout(timer); page.mark({}); }
  function start(weld = null) {
    back(); mode = "one"; z = fresh(); told = [];
    if (weld) {
      const s = weld.settings, now = (weld.followed || s).picks?.line || [], text = x => (x == null ? "" : String(+(x / unit()).toFixed(9)));
      at = weld.id; kept = s; picks = now.map(q => ({ saved: q, point: q.edge || q.face || q.point }));
      z = { ...z, ...Object.fromEntries(["process", "position", "quality", "wps", "filler", "tail_text"].map(k => [k, s[k] || ""])), by: s.size?.a != null && s.size?.z == null ? "a" : "z", sizes: { z: text(s.size?.z), a: text(s.size?.a) }, h: text(s.size?.h), face: FACES.some(([v]) => v === s.face) ? s.face : "convex", both_sides: !!s.both_sides, side: s.side || "arrow", field_weld: !!s.field_weld, all_around: !!s.all_around };
    }
    if (!z.sizes.z && !z.sizes.a) z.sizes = { z: String(+(4.2 / unit()).toPrecision(3)), a: String(+(3 / unit()).toPrecision(3)) };
    if (!z.h) z.h = String(+(1 / unit()).toPrecision(3));
    page.redraw(); look(true);
  }
  const foreign = w => w.settings.weld_type !== "fillet" || ["z1", "z2", "h2", "s"].some(k => w.settings.size?.[k] != null) || ["passes_shown", "different_halves", "spans", "extent", "sections", "path", "other_side"].some(k => { const v = w.settings[k]; return v && !(Array.isArray(v) && !v.length); });
  async function change(text, what) { try { const got = await page.change(text, "weld", JSON.stringify(what)); why = ""; return got || {}; } catch (e) { why = e.message; tell(); return null; } }
  async function done() {
    let text; try { text = asked(); } catch (e) { why = e.message; return tell(); }
    clearTimeout(timer); asks++; const was = at;
    try { const got = await page.change(was != null ? "Changing the weld" : "Laying the weld", "weld", text); back(); told = [was != null ? "It is changed." : `Weld W${got.number} is laid.`, ...(got.notes || [])]; await read(); page.redraw(); } catch (e) { why = e.message; tell(); }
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
      choice("face", "Its face", z.face, FACES, v => set("face", v)),
      ...(z.face === "flat" ? [] : [typed("h", `${z.face === "convex" ? "Rises" : "Sinks"} by, in ${units()}`, z.h, v => { z.h = v; look(); })]),
      tick("both", "On both sides of the plate", z.both_sides, v => set("both_sides", v)),
      ...(z.both_sides ? [] : [choice("side", "On the", z.side, [["arrow", "Side picked"], ["other", "Other side"]], v => set("side", v))]),
      tick("field", "Made on site", z.field_weld, v => { z.field_weld = v; }),
      ...data(z, (key, v) => { z[key] = v; }), ...DATA.map(([key, text]) => typed(key, text, z[key], v => { z[key] = v; })),
      p(why, "bad", "welds-why"), el("div", { id: "welds-notes" }, ...notes.map(t => p(t))),
      el("div", { className: "end" }, page.button("Back", () => { back(); draw(); page.redraw(); }), page.button("OK", done, true))];
  }
  function paneList() {
    const all = list.welds, some = all.filter(w => ticked.has(w.id)), ids = some.map(w => w.id);
    const line = w => {
      const word = STANDS[w.status] ?? w.status, own = foreign(w);
      return el("li", {}, el("label", { className: "tick" }, el("input", { type: "checkbox", id: "welds-w" + w.id, checked: ticked.has(w.id), onchange: e => { e.target.checked ? ticked.add(w.id) : ticked.delete(w.id); page.redraw(); } }), `${w.name}${w.symbol ? `: ${w.symbol}` : ""}${word ? ` (${word})` : ""}`),
        ...(w.why ? [p(w.why, w.status === "suppressed" || w.status === "converted" ? "dim" : "warn")] : []), ...(w.notes || []).map(t => p(t)),
        el("div", { className: "acts" }, ...(w.status === "suppressed" ? [] : [own ? p("It has settings that this page can't change yet.") : page.button("Change", () => start(w))]), ...(w.fits ? [page.button(`Make it ${page.length(w.fits.mm)}`, () => fit(w))] : [])));
    };
    const act = (text, what) => page.button(text, async () => { if (await change("Changing the welds", { ids, ...what })) read(); });
    return [el("h3", { textContent: "Welds" }), ...told.map((t, i) => p(t, i ? "dim" : "")), ...(list.error ? [p(list.error, "bad")] : []),
      ...(all.length ? [el("ul", { className: "list" }, ...all.map(line))] : list.error ? [p("The welds of this design can't be shown here. They stay in the file.")] : [p("This design has no welds.")]), p(why, "bad", "welds-why"),
      el("div", { className: "acts" }, page.button("Lay a weld", () => start(), true), ...(all.length > 1 ? [page.button(some.length === all.length ? "Tick none" : "Tick all", () => { ticked = new Set(some.length === all.length ? [] : all.map(w => w.id)); page.redraw(); })] : [])),
      ...(some.length ? [el("h4", { textContent: some.length === 1 ? some[0].name : `${some.length} welds` }), el("div", { className: "acts" }, act("Delete", { act: "delete" }), some.every(w => w.status === "suppressed") ? act("Bring back", { act: "suppress", on: false }) : act("Suppress", { act: "suppress", on: true })),
        ...data(many, (key, v) => { if (v === "-") delete many[key]; else many[key] = v; page.redraw(); }, "-"), ...DATA.map(([key, text]) => typed("many-" + key, `${text}, if it changes`, many[key] || "", v => { if (v.trim()) many[key] = v.trim(); else delete many[key]; })),
        page.button("Write it to these welds", async () => { const set = Object.fromEntries(Object.entries(many).filter(([, v]) => v)), clear = Object.keys(many).filter(k => !many[k]); if (await change("Writing the data", { act: "edit", ids, set, clear })) { many = {}; told = ["It is written to them."]; read(); } })] : []),
      ...(all.length ? [el("h4", { textContent: "For the workshop" }), choice("class", "Execution class (EN 1090-2)", list.class || "", [["", "Not said"], ...[1, 2, 3, 4].map(n => ["EXC" + n, "EXC" + n])], async v => { if (await change("Setting the class", { act: "class", class: v })) read(); }),
        ...(all.length > 1 ? [p("The order they are made in:"), el("ol", { className: "list" }, ...(list.order || []).map((id, i, o) => { const w = all.find(w => w.id === id); return el("li", {}, `${i + 1}. ${w?.name || id} `, ...(i ? [page.button("Earlier", async () => { const next = [...o]; next.splice(i - 1, 2, id, o[i - 1]); if (await change("Changing the order", { act: "order", ids: next })) read(); })] : [])); })),
          el("div", { className: "acts" }, ...(list.order?.length === all.length ? [] : [page.button("Put all in the order", async () => { const had = list.order || []; if (await change("Setting the order", { act: "order", ids: [...had, ...all.map(w => w.id).filter(id => !had.includes(id))] })) read(); })]), ...(list.order?.length ? [page.button("No order", async () => { if (await change("Taking the order away", { act: "order", ids: [] })) read(); })] : []))] : []),
        el("div", { className: "acts" }, ...["csv", "json"].map(f => page.button(`List as ${f.toUpperCase()}`, async () => { const got = await page.call("weld_file", f); if (got.error) { why = got.error; return tell(); } page.save(got.text, `${page.state.name || "design"} welds.${f}`); })))] : [])];
  }
  const me = {
    name: "welds",
    menu: { title: "Assembly", icon: "components", items: () => (page.state ? [["edges", "Weld", "A fillet weld where two parts meet", () => { page.open(me); on = true; start(); }], ...(list.welds.length || list.error ? [["edges", "Welds", "All of them, how they stand, and what the workshop has to know", () => { page.open(me); on = true; back(); told = []; draw(); page.redraw(); }]] : [])] : []) },
    render: () => (mode === "one" ? paneOne() : paneList()),
    mode: () => mode + at,
    click(hit) {
      if (mode !== "one" || hit.body == null || (hit.face == null && hit.edge == null)) return;
      const key = page.state.bodies[hit.body].key, had = picks.findIndex(q => !q.saved && q.key === key && (hit.edge != null ? q.edge === hit.edge : q.edge == null && q.face === hit.face));
      if (had >= 0) picks.splice(had, 1); else picks.push({ key, face: hit.face, edge: hit.edge, point: hit.point });
      page.redraw(); look();
    },
    changed(opened) { if (opened) { list = { welds: [] }; ticked = new Set(); told = []; if (on) back(); } read(); },
    back: () => { if (mode !== "one" || !list.welds.length) return false; back(); draw(); page.redraw(); return true; },
    closed: () => { on = false; back(); told = []; many = {}; draw(); },
  };
  return me;
};
