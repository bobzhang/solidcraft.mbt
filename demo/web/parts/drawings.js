// Technical drawings: the sheets of a design, shown on white paper over the 3D view, with their
// views placed and moved there, and written as SVG, DXF and PDF. The engine draws every sheet
// (engine/drawings.mbt, engine/drawing_marks.mbt); places are millimetres on the paper from its lower left corner, y up.

import makeSets from "./drawing_sets.js";
import makeSettings from "./drawing_settings.js";
import makeTell from "./drawing_tell.js";
import makeShapes from "./drawing_shapes.js";

const FONTS = ["liberation-sans/LiberationSans-Regular", "drawing-symbols/SolidCraftDrawingSymbols"];
const DIRECTIONS = [["front", "Front"], ["back", "Back"], ["top", "Top"], ["bottom", "Bottom"], ["left", "Left"], ["right", "Right"], ["iso_front_right", "Isometric, front right"], ["iso_front_left", "Isometric, front left"], ["iso_back_right", "Isometric, back right"], ["iso_back_left", "Isometric, back left"]];
const PAPERS = [["a4", "A4"], ["a3", "A3"], ["a2", "A2"], ["a1", "A1"], ["a0", "A0"], ["letter", "Letter"], ["legal", "Legal"], ["ansi_b", "ANSI B"], ["ansi_c", "ANSI C"], ["ansi_d", "ANSI D"]];
const SIDES = [["left", "Left of it"], ["right", "Right of it"], ["above", "Above it"], ["below", "Below it"]];

// What needs the shapes of the bodies: work for the second engine.
const LONG = new Set(["base", "standard", "flat", "projected", "detail", "section", "auxiliary", "dimension", "dimension_set", "model_dimensions", "move_dimension", "centres", "centre_line", "leave_out_mark", "note", "balloon", "parts_list", "set_parts_list", "datum", "frame", "break", "mend", "attach", "attach_balloon", "point_symbol", "tune_view", "tune_dimension", "move_objects", "drag_dimension"]);
const LEVELS = [["flat", "The parts, all together"], ["top", "What the design is made of at first"], ["all", "Every level, one inside the other"]];

const CHARACTERISTICS = { straightness: "Straightness", flatness: "Flatness", roundness: "Roundness", cylindricity: "Cylindricity", line_profile: "Profile of a line", surface_profile: "Profile of a surface", parallelism: "Parallelism", perpendicularity: "Perpendicularity", angularity: "Angularity", position: "Position", concentricity: "Concentricity", symmetry: "Symmetry", circular_runout: "Circular run-out", total_runout: "Total run-out" };
const MATERIALS = [["none", "At any size"], ["maximum", "At maximum material Ⓜ"], ["least", "At least material Ⓛ"]], WAYS = { M: "maximum", L: "least" };

export default page => {
  const { el } = page;
  let list = [], at = null, sheet = null, view = null, why = "", lacks = null, letters = null, noLetters = "", turn = 0, open = false, slow = 0;
  let second = null, busy = false, told = "", stopped = false, acting = false, shown = null; // the engine that draws, and what goes on
  let asking = null; // the pointer's question to that engine
  let picture = null, place = null, frames = null, drag = null; let finger = false; // whether the last click was a tap
  const fresh = { name: "", paper: "a3", way: "landscape", projection: "third", frame: true };
  let picked = null, cell = null; // the chosen dimension, note, mark, balloon or table, and the cell of a table
  let hand = null; // what is being put on the sheet by clicks: { kind of HANDS, view, picks, line: [[x, y], …] }
  const row_ = { kind: "chain", direction: "horizontal" }, hole = { id: "", found: null, chosen: null };
  const note = { text: "", cap: "", wrap: "", align: "left", leader: false }, bill = { levels: "flat" }, change = { number: "", description: "", designer: "", checker: "", date: "" };
  let dim = null; // the one being made: { view, picks: [{ at, kind, line }] }
  const frameNew = { characteristic: "position", tolerance: "0.1", diameter: false, material: "none", projected: "", datums: "" }, shorten = { gap: "5" }, over_ = { sheet: "", linked: false };
  let ends = null, lost = [], loose = [], aim = null; // the ends of the chosen dimension, the dimensions and the balloons on the sheet that find nothing, and the one that is put elsewhere: { dimension, slot, takes }
  let letter = ""; // of a new datum; empty: the next free one
  let check = null, came = null, brought = ""; // what Check Drawing found; what the model's dimensions came to, and the step they are asked of
  let framed = null; // the frame being changed: { id, ...the fields of frameNew }
  let part = null; // the detail or, with `cut`, the section being made: { view, from, to, cut }, from and to in millimetres on the sheet
  const enlarge = { shape: "circle", scale: "" };
  const slice = { left: true }; // the side of its cutting line a new section looks to
  const measure = { direction: "aligned", round: "", other: false, decimals: "2" };
  const next = { direction: "front", scale: "", hidden: true, tangent: true, flat: "", lie: "0" };

  const drawing = () => list.find(d => d.id === at?.drawing);
  const chosen = () => sheet?.views?.find(v => v.id === view);
  /** What can be chosen on the sheet beside its views, each with `what` it is. */
  const things = () => (sheet ? [["dimension", sheet.dimensions], ["centre", sheet.centres], ["note", sheet.notes], ["balloon", sheet.balloons], ["table", sheet.tables], ["tag", sheet.tags], ["gdt", sheet.gdt]].flatMap(([what, all]) => (all || []).map(x => ({ ...x, what }))).concat(shapes.things(sheet)) : []);
  const thing = () => things().find(x => x.id === picked);
  const seed = () => { const [a, b] = crypto.getRandomValues(new Uint32Array(2)); return (a & 0x1fffff) * 4294967296 + b || 1; };

  /** The two fonts, fetched when a sheet is first shown. Without them a sheet says which texts are missing. */
  const lettered = () => (letters ||= Promise.all(FONTS.map(async f => {
    const r = await fetch(`fonts/${f}.ttf`);
    if (!r.ok) throw new Error(`the server answered ${r.status}`);
    return new Uint8Array(await r.arrayBuffer());
  })).then(files => { noLetters = ""; return files; }).catch(e => { letters = null; noLetters = `The letters of the drawing could not be loaded: ${e.message || e}`; }));

  /** What of the view `v` is at `p`, and where: a finger is not as sure as a mouse, so around it is looked too. */
  const pickAt = (v, p, around = [6, 12], fits = f => f.kind) => long(async d => {
    const since = Date.now(), ask = async at_ => ({ at: at_, ...(await d.call("drawing_pick", JSON.stringify({ drawing: at.drawing, view: v.id, at: at_ }))) }), good = f => ["corner", "centre", "circle", "edge", "outline", "curve", f.kind].indexOf(f.kind);
    const first = await ask(p);
    if (first.error || fits(first) || !finger) return first;
    for (const far of around) {
      const ring = [];
      for (let i = 0; i < 8 && Date.now() - since < 1500; i++) ring.push(await ask([p[0] + (far * Math.cos(i * Math.PI / 4)) / place.k, p[1] + (far * Math.sin(i * Math.PI / 4)) / place.k]));
      const best = ring.filter(fits).sort((a, b) => good(a) - good(b))[0];
      if (best) return best;
    }
    return first;
  });
  /** Work for the second engine, on the design as it is now. What it still did for an older one is ended. The panel says how long it takes. */
  async function long(work) {
    if (asking) await asking.catch(() => {});
    return longer(work);
  }
  /** A short question for the pointer: never in the way of other work, which waits for its answer. */
  function soft(work) {
    if (busy) return Promise.reject(new Error("busy"));
    const mine = asking = longer(work).finally(() => { if (asking === mine) asking = null; });
    return mine;
  }
  async function longer(work) {
    if (busy) release();
    const d = (second ||= begin()), since = Date.now(), serial = page.state.serial;
    busy = true;
    const clock = setInterval(() => {
      const line = document.querySelector("#drawings-slow");
      if (!slow || !line) { slow = since; page.redraw(); } else line.textContent = working();
    }, 1000);
    try {
      await d.fonts;
      if (d.of !== serial) await d.design("drawing_design");
      d.of = serial;
      return await work(d);
    } finally {
      clearInterval(clock);
      if (second === d) { busy = false; slow = 0; }
    }
  }
  function begin() {
    const d = page.helper();
    d.fonts = lettered().then(files => files && d.bytes("drawing_fonts", files).catch(e => { if (!d.ended) noLetters = `The letters of the drawing could not be loaded: ${e.message}`; }));
    return d;
  }
  function release() { second?.end(); second = null; busy = false; slow = 0; told = ""; }
  /** Let the engine draw in short steps, so that the panel can tell how far it is: all that `on`, a sheet, needs, or without one what placing a view needs. */
  async function ahead(d, on = {}) {
    for (let steps = 1, was = ""; ;) {
      const from = performance.now(), { text } = await d.call("drawing_ahead", JSON.stringify({ ...on, steps }));
      if (second !== d) return;
      told = text;
      if (!text) return;
      const kind = text.split(" body ")[0], took = performance.now() - from;
      steps = kind !== was || took > 200 ? 1 : took < 50 ? Math.min(16, steps * 2) : steps;
      was = kind;
    }
  }
  const working = () => `Drawing the views of ${page.state.bodies.length} bodies, for ${Math.round((Date.now() - slow) / 1000)} s now${told && ` (${told[0].toLowerCase()}${told.slice(1)})`}. You can go on working meanwhile; a change of the design starts it again.`;
  function stop() {
    turn++;
    release();
    stopped = true;
    page.redraw();
  }

  /** Ask again what the design holds, and draw the open sheet. Only the newest answer counts. */
  async function refresh() {
    const mine = ++turn, late = () => mine !== turn || !open;
    try {
      const all = await page.call("drawings");
      if (late()) return;
      if (all.error) throw new Error(all.error);
      list = all.drawings;
      const d = drawing();
      if (!d) { at = sheet = view = null; show(); return page.redraw(); }
      if (!d.sheets.some(s => s.id === at.sheet)) at = { drawing: d.id, sheet: d.sheets[0].id };
      if (stopped) return page.redraw();
      shown = long(async d => { await ahead(d, at); return d.call("drawing_show", JSON.stringify(at)); });
      const drawn = await shown;
      if (late()) return;
      if (drawn.error) throw new Error(drawn.error);
      sheet = drawn; ends = null; lost = []; loose = []; tell.changed();
      // Where something isn't drawn it may be a dimension that lost what it measures.
      if (sheet.left_out?.length || sheet.to_check?.length) {
        const found = await long(d => d.call("drawing_ends", JSON.stringify(at)));
        if (late()) return;
        if (found.error) throw new Error(found.error);
        lost = found.dimensions || []; loose = found.balloons || [];
      }
      if (!chosen()) view = null;
      if (!thing()) picked = cell = null;
      if (hand && !sheet.views.some(v => v.id === hand.view)) hand.picks = [], hand.view = null;
      if (part && !sheet.views.some(v => v.id === part.view)) part = null;
    } catch (e) {
      if (late()) return;
      sheet = null;
      why = e.message || String(e);
    }
    show();
    page.redraw();
  }

  /** ", it was 20.00, here it is 30.00" from the end of a sentence that has it. */
  const measured = why => { const at = why.lastIndexOf("(it was "); return at < 0 ? "" : ", " + why.slice(at + 1).replace(/\)\.?$/, ""); };
  /** What an earlier version drew on walls that had other names there. */
  function toConfirm(d) {
    const there = id => things().some(x => x.id === id), sure = d.confirm.filter(x => x.can), other = d.confirm.filter(x => x.changed).length, say = (ids, what) => act(what, { do: "confirm", drawing: d.id, ids });
    return el("div", { id: "drawings-confirm", className: "warn" },
      el("p", { textContent: "An earlier version of this page named or counted some walls and edges of sheet metal differently. Look at these once: are they on the wall or edge you mean?" + (other ? ` ${other === 1 ? "One dimension measures" : `${other} dimensions measure`} something else than when it was saved.` : "") }),
      ...(sure.length > 1 ? [page.button(`All ${sure.length} are right`, () => say(sure.map(x => x.id), "Confirming them"))] : []),
      ...d.confirm.slice(0, 30).map(x => { const of = sheet?.views.find(v => v.id === x.view); return el("div", {}, el(there(x.id) ? "button" : "p", { className: there(x.id) ? "link" : "dim", title: x.why, onclick: () => { if (!there(x.id)) return; picked = x.id; view = cell = null; marks(); page.redraw(); }, textContent: x.what[0].toUpperCase() + x.what.slice(1) + (of ? ", " + called(of) : "") + measured(x.why) }), ...(picked === x.id || !x.can ? [el("p", { className: "dim", textContent: `${x.why[0].toUpperCase()}${x.why.slice(1)}.`.replace(/\.\.$/, ".") })] : []), ...(x.can ? [row(page.button("It is right", () => say([x.id], "Confirming it")))] : [])); }),
      ...(d.confirm.length > 30 ? [el("p", { className: "dim", textContent: `And ${d.confirm.length - 30} more.` })] : []));
  }
  /** A change of the drawings: one step for undo. */
  /** Make a change of the drawing; false when it was refused, and `why` says so. */
  /** `file`: the bytes of a picture or a template that goes with it. */
  async function act(what, change, file) {
    let fine = true, made_ = {};
    why = "";
    stopped = false;
    acting = true;
    check = came = null;
    turn++;
    try {
      const text = JSON.stringify({ seed: seed(), ...change });
      // A new view is sized by the bodies: that is work for the second engine, and the first takes the result.
      let made;
      if (file) {
        // Tried and drawn in the second engine first: a damaged picture shows itself only then.
        await long(async d => {
          d.of = null;
          const tried = await d.bytes("drawing_give", [file], text), { error } = await d.call("drawing_show", JSON.stringify({ drawing: tried.drawing || at.drawing, sheet: tried.sheet || at.sheet }));
          if (error) throw new Error(error.replace(/^Image \w+: a/, "This is a").replace(/^Image \w+: /, ""));
        });
        made = await page.changeWith(what, "drawing_give", [file], text);
      } else if (LONG.has(change.do)) {
        const [from, to] = await long(async d => {
          d.of = null; // what it tries is taken over below, or it gets the design again
          await ahead(d);
          const from = await d.call("drawing_text");
          made = await d.call("drawing_do", text);
          if (made.error) throw new Error(made.error);
          return [from, await d.call("drawing_text")];
        });
        // Nothing came in: no step to undo.
        if (made.added !== 0) await page.change(what, "drawing_keep", JSON.stringify({ from: from.drawings, to: to.drawings }));
      } else made = await page.change(what, "drawing_do", text);
      made_ = made;
      if ((made.drawing || made.sheet) && change.do !== "delete") at = { drawing: made.drawing || at.drawing, sheet: made.sheet || at?.sheet };
      const put = made.fill || made.placed || made.gdt || made.dimension || made.note || made.balloon || made.tag || made.table || made.centre || made.centres?.at(-1);
      if (made.view) { view = made.view; picked = null; }
      if (put) { picked = put; cell = null; view = null; }
    } catch (e) {
      if (stopped || !open) return;
      why = e.message || String(e); fine = false;
      if (/^Balloon \S+: .*points at a part placed as a component/.test(why)) why = "A balloon tells the number of a component. Make a component of the part first (Assembly).";
    } finally { acting = false; }
    await refresh();
    return fine && made_;
  }

  // ---- dimensions

  /** A click while a dimension is made: what it measures, one or two things, then the place of its line. */
  async function dimClick(p) {
    if (busy) { why = "The sheet is still being drawn. Click again when it is done."; return page.redraw(); }
    const mine = dim, v = dim.picks.length ? sheet.views.find(v => v.id === dim.view) : over(p, true);
    if (dim.picks.length === 2 || (dim.picks.length && !v)) return dimDone(p);
    if (!v || v.error) return;
    why = "";
    let found;
    try { ({ at: p, ...found } = await pickAt(v, p, dim.picks.length ? [6] : undefined)); } catch (e) { found = { error: e.message || String(e) }; }
    if (dim !== mine || !open) return;
    if (found.error) why = found.error;
    else if (found.kind) { dim.view = v.id; dim.picks.push({ at: p, ...found }); }
    else if (dim.picks.length) return dimDone(p);
    marks();
    page.redraw();
  }
  function dimDone(p) {
    const { view, picks } = dim;
    if (picks.length === 1 && ["corner", "centre", "curve"].includes(picks[0].kind)) { why = "There is nothing to measure to. Click a second corner, centre or line."; return page.redraw(); }
    dim = null;
    act("Adding the dimension", { do: "dimension", drawing: at.drawing, view, picks: picks.map(q => q.at), at: p, direction: measure.direction, ...(measure.round ? { diameter: measure.round === "diameter" } : {}), other_side: measure.other, decimals: +measure.decimals });
  }
  function dimOff() { if (!dim) return false; dim = null; why = ""; marks(); page.redraw(); return true; }

  // ---- what is put on the sheet by clicks

  // `picks`: how many lines or circles are clicked first; `many`: as many as wanted, then `done`;
  // `place`: a click on the paper ends it; `line`: the corners of a line instead.
  const TAKES = { corner: "a corner, or the edge of a hole for its middle,", edge: "a line", face: "the line that shows the face from its side", axis: "the edge of a round face" };
  /** What an end of a dimension is called: `slot` of `n`. */
  const endName = (slot, n) => ({ a: "First end", b: "Second end", edge: "Its line", face: "Its face", origin: "The first point" }[slot] || `Point ${+slot + (n.some(e => e.slot === "origin") ? 2 : 1)}`);
  const aims = (dimension, all) => all.map(e => page.button(endName(e.slot, all), () => { aim = { dimension, ...e }; begin_("attach"); facesFor(); }));
  /** The faces that the end can go to, for those that no line of the view shows. */
  async function facesFor() {
    const mine = aim, asked = JSON.stringify({ drawing: at.drawing, dimension: mine.dimension, slot: mine.slot });
    if (mine.takes !== "face" && mine.takes !== "axis") return;
    let found; try { found = (await long(d => d.call("drawing_faces", asked))).faces; } catch { return; }
    if (aim !== mine || hand?.kind !== "attach") return;
    mine.faces = found || []; page.redraw();
  }
  const light = f => { aim.lit = f; marks(); };
  function faceList() {
    if (hand.kind !== "attach" || !aim.faces?.length) return [];
    const view = aim.faces.length > 60 ? aim.faces.slice(0, 60) : aim.faces;
    return [el("p", { className: "dim", textContent: "Or choose a face, also one that this view doesn't show, by what the dimension would then read:" }),
      el("ul", { id: "drawings-faces", className: "list" }, ...view.map((f, n) => el("li", {}, el("button", { className: "link", textContent: `${+f.value.toFixed(3)}: ${f.name} of ${f.body}`, onpointerenter: () => light(f), onpointerleave: () => light(null), onfocus: () => light(f), onblur: () => light(null),
        onclick: () => { const { dimension, slot } = aim; hand = null; act("Attaching the dimension", { do: "attach", drawing: at.drawing, dimension, slot, body: f.body, face: f.name, nth: n }); } })))),
      ...(view.length < aim.faces.length ? [el("p", { className: "dim", textContent: `And ${aim.faces.length - view.length} more, not listed.` })] : [])];
  }
  /** The whole width or height of a body as a dimension. */
  let whole = "";
  function ofWhole(v) {
    const all = page.state.bodies; if (!all.length || v.kind === "flat") return [];
    const now = () => all.find(b => b.key === whole) || all[0], go = height => act("Adding the dimension", { do: "overall", drawing: at.drawing, view: v.id, body: now().key, height, decimals: +measure.decimals });
    return [el("p", { className: "dim", textContent: all.length > 1 ? "The size of a whole body:" : "The size of the whole body:" }), ...(all.length > 1 ? [pick("Its body", now().key, all.map(b => [b.key, b.name]), v => { whole = v; })] : []), row(page.button("Its width", () => go(false)), page.button("Its height", () => go(true)))];
  }
  let dimetric = false; // a view from a corner is drawn so
  const HANDS = {
    centres: { title: "New centre marks", many: true, done: "Make the marks", ask: n => (n ? "Click more circles, or make the marks." : "Click a circle. Two get a line between them, three or more a circle through their middles."), what: "Adding the centre marks" },
    dimension_set: { title: "New row of dimensions", many: true, get least() { return row_.kind === "ordinate" ? 2 : 3; }, done: "Put them on the sheet", ask: n => [`Click the corners to measure ${row_.kind === "chain" ? "from each to the next" : "from the first"}. For the middle of a hole, click its edge.`, "Click the next corner, or the edge of a hole."][n > 1 && n < HANDS.dimension_set.least ? 1 : n] || "Click more, or put them on the sheet. Drag them where they should go afterwards.", what: "Adding the dimensions", more: () => ({ kind: row_.kind, direction: row_.direction, decimals: +measure.decimals, ...beside() }) },
    centre_line: { title: "New centre line", picks: 2, ask: n => (n ? "Click the second corner, or the edge of a circle." : "Click a corner. For the middle of a circle, click its edge."), what: "Adding the centre line" },
    leave_out_mark: { title: "A mark that isn't wanted", picks: 1, ask: () => "Click the circle that should have no centre mark.", what: "Leaving out the mark" },
    auxiliary: { title: "New view square to an edge", picks: 1, ask: () => "Click a straight edge: the view looks square to it and shows it at its true length.", what: "Adding the view" },
    note: { title: "New note", get picks() { return note.leader ? 1 : 0; }, place: true, ask: () => (hand.picks.length < HANDS.note.picks ? "Click the line that the note is about." : "Click where the note begins."), what: "Adding the note",
      more: () => ({ text: note.text, align: note.align, ...(note.cap ? { cap: +note.cap } : {}), ...(note.wrap ? { wrap: +note.wrap } : {}) }) },
    balloon: { title: "New balloon", picks: 1, place: true, ask: n => (n ? "Click where the balloon goes." : "Click a line of the part."), what: "Adding the balloon", more: () => { const l = (sheet.tables || []).find(t => t.kind === "parts_list"); return l ? { table: l.id } : {}; } },
    frame: { title: "New tolerance frame", picks: 1, place: true, sizes: true, ask: n => (n ? "Click where the frame goes." : { size: "Click a dimension: this is for a size, such as the diameter of a hole.", surface: "Click the line of a surface." }[only(frameNew.characteristic)] || "Click the line of a surface, or a dimension for its size."), what: "Adding the tolerance frame", more: () => asFrame(frameNew) },
    datum: { title: "New datum", picks: 1, place: true, sizes: true, ask: n => (n ? "Click where its letter goes." : "Click the line of a surface, or a dimension for its size."), what: "Adding the datum", more: () => (letter.trim() ? { letters: letter.trim().toUpperCase() } : {}) },
    revision_tag: { title: "New revision tag", picks: 0, place: true, ask: () => "Click where on the sheet the revision changed something.", what: "Adding the tag", more: () => ({ revision: tagged }) },
    attach: { title: "Put the end of the dimension elsewhere", picks: 1, ask: () => `Click ${TAKES[aim.takes] || "the new place"} in the view of the dimension.`, what: "Attaching the dimension", more: () => ({ dimension: aim.dimension, slot: aim.slot }) },
    attach_balloon: { title: "Point the balloon at another line", picks: 1, ask: () => "Click a line of the part in the view of the balloon.", what: "Attaching the balloon", more: () => ({ balloon: aim.balloon }) },
    projected: { title: "New view beside this one", picks: 0, place: true, more: () => ({ dimetric }), ask: () => "Click where it goes: beside, above or below the view, or between for a view from a corner.", what: "Adding the view" },
    break: { title: "Shorten the view", picks: 2, free: true, ask: n => (n ? "Click where the view goes on." : "Click where the part that isn't wanted begins."), what: "Shortening the view", more: () => ({ gap: +shorten.gap }) },
    section: { title: "New section with corners", line: true, done: "Cut along it", ask: n => (n < 2 ? "Click the points of the cutting line, from one side of the part to the other." : n === 2 ? "Click on for a half section, with one corner, or for a stepped one." : "Click on, or cut along it."), what: "Adding the section" },
  };
  function begin_(kind) { hand = { kind, view: HANDS[kind].line || kind === "section" ? view : null, picks: [], line: [] }; dim = part = null; view = HANDS[kind].line ? view : null; picked = null; why = ""; marks(); page.redraw(); }
  function handOff() { if (!hand) return false; hand = null; why = ""; marks(); page.redraw(); return true; }
  /** Where a row of dimensions goes at first: beside its view, on the side its points are nearer to. */
  function beside() {
    const box = sheet.views.find(v => v.id === hand.view)?.box, k = { horizontal: 1, vertical: 0 }[row_.direction];
    if (!box || k == null) return {};
    const mean = a => hand.picks.reduce((sum, q) => sum + q.at[a], 0) / hand.picks.length, low = mean(k) - box[k] <= box[k + 2] - mean(k), line = low ? box[k] - 10 : box[k + 2] + 10;
    return { at: k ? [mean(0), line] : [line, mean(1)] };
  }
  async function handDone(p) {
    const was = hand, h = HANDS[hand.kind], { kind, view: on, picks, line } = hand;
    if (kind === "note" && !note.text.trim()) { why = "Type the text of the note first."; return page.redraw(); }
    for (const [key, name] of [["cap", "The height of the text"], ["wrap", "The width of the text"]]) if (kind === "note" && note[key] && !(+note[key] > 0)) { why = `${name} is a number of millimetres.`; return page.redraw(); }
    const dimension = picks.find(q => q.dimension)?.dimension;
    let more;
    try {
      if (kind === "break" && !(+shorten.gap > 0)) throw new Error("The gap is a number of millimetres.");
      more = h.more?.() || {};
    } catch (e) { why = e.message; if (!h.place) hand.picks = []; marks(); return page.redraw(); }
    hand = null;
    const fine = await (dimension ? act(h.what, { do: kind, drawing: at.drawing, view: on, dimension, at: p, ...more }) : act(h.what, { do: kind, drawing: at.drawing, ...(on ? { view: on } : { sheet: at.sheet }), ...(h.line ? { line, left: slice.left } : {}), ...(picks.length ? { picks: picks.map(q => q.at) } : {}), ...(p ? { at: p } : {}), ...more }));
    // Refused: what was picked stays, to be put right. A balloon needs another part, not another place.
    if (fine === false && (h.place || h.many) && kind !== "balloon" && open && !hand && !dim && !part) { hand = was; view = null; marks(); page.redraw(); }
  }
  /** What was clicked on the paper itself goes to the sheet; refused, it can be tried again. */
  async function paperDone() {
    const h = HANDS[hand.kind], { kind, line } = hand;
    let more;
    try { more = h.more(); } catch (e) { why = e.message; hand.line = line.slice(0, -1); marks(); return page.redraw(); }
    hand = null;
    const fine = await act(h.what, { do: h.do, drawing: at.drawing, sheet: at.sheet, ...(h.do === "shape" ? { points: line } : { at: line[0] }), ...more });
    if (fine === false && open && !hand && !dim && !part) { hand = { kind, view: null, picks: [], line: h.done ? line : [] }; picked = view = null; marks(); page.redraw(); }
    else if (fine && h.do === "shape" && open && !hand && !dim && !part) begin_(kind); // the next one
  }
  async function handClick(p) {
    const h = HANDS[hand.kind], mine = hand;
    if (h.paper) {
      const q = h.free ? p : shapes.snapped(p, 10 / place.k), first = hand.line[0], closes = h.done && hand.line.length > 2 && Math.hypot(q[0] - first[0], q[1] - first[1]) < 1e-6;
      why = ""; hand.near = null; hand.line.push(closes ? first : q);
      if (closes || hand.line.length === h.points) return paperDone();
      marks();
      return page.redraw();
    }
    if (h.line) {
      // Every part of the line is level or upright.
      const from = hand.line.at(-1);
      hand.line.push(!from ? p : Math.abs(p[0] - from[0]) >= Math.abs(p[1] - from[1]) ? [p[0], from[1]] : [from[0], p[1]]);
      marks();
      return page.redraw();
    }
    if (h.place && hand.picks.length >= h.picks) return handDone(p);
    const size = h.sizes && over(p);
    if (size?.what === "dimension") { hand.view = size.view; hand.picks.push({ at: p, dimension: size.id, line: [p] }); why = ""; marks(); return page.redraw(); }
    if (h.free) {
      const v = hand.view ? sheet.views.find(v => v.id === hand.view) : over(p, true);
      if (!v || v.error) return;
      why = ""; hand.view = v.id; hand.picks.push({ at: p, line: [p] });
      if (hand.picks.length === h.picks) return handDone();
      marks();
      return page.redraw();
    }
    if (busy) { why = "The sheet is still being drawn. Click again when it is done."; return page.redraw(); }
    const v = hand.picks.length ? sheet.views.find(v => v.id === hand.view) : over(p, true);
    if (!v || v.error) return;
    why = "";
    let found;
    const pointed = f => /^(corner|centre|circle)$/.test(f.kind);
    try { ({ at: p, ...found } = await pickAt(v, p, undefined, hand.kind === "dimension_set" ? pointed : undefined)); } catch (e) { found = { error: e.message || String(e) }; }
    if (hand !== mine || !open) return;
    if (found.error || !found.kind) why = found.error || "There is no line there.";
    else if (hand.kind === "dimension_set" && !pointed(found)) why = "That is a line. Click a corner, or the edge of a hole for its middle.";
    else { hand.view = v.id; hand.picks.push({ at: p, ...found }); if (!h.place && !h.many && hand.picks.length === h.picks) return handDone(); }
    marks();
    page.redraw();
  }

  // ---- details and sections

  /** The circle or the rectangle drawn so far, as the engine takes it. */
  const region = () => {
    const [[x, y], [u, v]] = [part.from, part.to];
    return enlarge.shape === "circle" ? { circle: [x, y, Math.hypot(u - x, v - y)] } : { rectangle: [Math.min(x, u), Math.min(y, v), Math.max(x, u), Math.max(y, v)] };
  };
  /** The cutting line drawn so far: level or upright when it is nearly so. */
  const cutLine = () => {
    const [[x, y], [u, v]] = [part.from, part.to], [w, h] = [Math.abs(u - x), Math.abs(v - y)];
    return [[x, y], h < w * 0.05 ? [u, y] : w < h * 0.05 ? [x, v] : [u, v]];
  };
  function partDone() {
    const { view, cut } = part, line = cut && cutLine(), shape = cut || region();
    part = null;
    if (cut) return act("Adding the section", { do: "section", drawing: at.drawing, view, line, left: slice.left });
    act("Adding the detail", { do: "detail", drawing: at.drawing, view, ...shape, ...(enlarge.scale ? { scale: enlarge.scale } : {}) });
  }
  function partOff() { part = null; why = ""; marks(); page.redraw(); }

  // ---- the paper

  function show() {
    if (picture) URL.revokeObjectURL(picture);
    picture = null;
    if (!open || !sheet) { place = frames = null; return page.cover(); }
    // As a picture of its own: nothing a design's texts hold can act in the page.
    picture = URL.createObjectURL(new Blob([sheet.svg], { type: "image/svg+xml" }));
    const [w, h] = sheet.size, before = place?.of === at.sheet ? place : null;
    const paper = el("div", { id: "drawings-paper" }, el("img", { src: picture, alt: `Sheet of ${drawing().name}`, draggable: false }));
    paper.style.cssText = "position:absolute;background:#fff;box-shadow:0 4px 24px #0006;touch-action:none;user-select:none";
    paper.firstChild.style.cssText = "display:block;width:100%;height:100%;pointer-events:none";
    // Why a view isn't drawn, in its place.
    for (const v of sheet.views) if (v.error && v.at) {
      const said = el("div", { className: "drawings-undrawn", textContent: `${called(v)} isn't drawn: ${v.error}` });
      said.style.cssText = `position:absolute;left:${(v.at[0] / w) * 100}%;top:${(1 - v.at[1] / h) * 100}%;transform:translate(-50%,-50%);width:max-content;max-width:240px;padding:6px 10px;border:1px dashed #b03030;border-radius:4px;background:#fff;color:#8c1f1f;font-size:12px;pointer-events:none`;
      paper.append(said);
    }
    frames = el("div", {});
    paper.append(frames);
    const desk = el("div", { id: "drawings-desk" }, paper);
    desk.style.cssText = "position:absolute;inset:0;overflow:hidden;touch-action:none";
    page.cover(desk);
    // Between the panels at the sides, where that leaves room; else above them, as on a phone.
    const fit = () => {
      const r = desk.getBoundingClientRect();
      let from = 0, to = r.width, below = r.height;
      for (const p of document.querySelectorAll(".panel")) {
        const q = p.getBoundingClientRect();
        if (!q.width || q.height < 80) continue;
        if (q.left - r.left < r.width / 3) from = Math.max(from, q.right - r.left);
        else if (r.right - q.right < r.width / 3) to = Math.min(to, q.left - r.left);
      }
      if (to - from < 260) {
        const side = document.querySelector("#side")?.getBoundingClientRect();
        from = 0; to = r.width;
        if (side?.height && side.top - r.top > 160) below = side.top - r.top;
      }
      const k = Math.max(0.05, Math.min((to - from - 32) / w, (below - (below < r.height ? 16 : 40)) / h));
      return { of: at.sheet, k, x: from + (to - from - w * k) / 2, y: (below - h * k) / 2, fitted: true, paper, desk };
    };
    place = before ? { ...before, paper, desk } : fit();
    if (place.fitted) place = fit();
    settle();
    desk.onwheel = e => {
      e.preventDefault();
      const r = desk.getBoundingClientRect(), x = e.clientX - r.left, y = e.clientY - r.top, k = Math.min(60, Math.max(0.1, place.k * Math.exp(-e.deltaY * 0.0015))), f = k / place.k;
      Object.assign(place, { k, x: x - (x - place.x) * f, y: y - (y - place.y) * f, fitted: false });
      settle();
    };
    desk.ondblclick = () => { place = fit(); settle(); };
    // Two fingers zoom and slide the sheet. While something is to be clicked, one finger slides it, and a tap is the click.
    const fingers = new Map();
    let pinch = null, tap = null;
    const held = () => { const [a, b] = fingers.values(), r = desk.getBoundingClientRect(); return { far: Math.hypot(a[0] - b[0], a[1] - b[1]) || 1, x: (a[0] + b[0]) / 2 - r.left, y: (a[1] + b[1]) / 2 - r.top }; };
    const touched = e => {
      if (e.pointerType !== "touch") return false;
      if (e.type === "pointerdown") {
        fingers.set(e.pointerId, [e.clientX, e.clientY]);
        if (fingers.size === 2) { drag = tap = null; if (part) part.from = null; pinch = { ...held(), k: place.k, left: place.x, top: place.y }; marks(); }
        else if (fingers.size === 1 && (dim || hand)) { desk.setPointerCapture(e.pointerId); tap = { x: e.clientX, y: e.clientY, from: [place.x, place.y], moved: false }; }
      } else if (e.type === "pointermove") {
        if (fingers.has(e.pointerId)) fingers.set(e.pointerId, [e.clientX, e.clientY]);
        if (pinch && fingers.size === 2) {
          const now = held(), k = Math.min(60, Math.max(0.1, (pinch.k * now.far) / pinch.far)), f = k / pinch.k;
          Object.assign(place, { k, x: now.x - (pinch.x - pinch.left) * f, y: now.y - (pinch.y - pinch.top) * f, fitted: false });
          settle();
        } else if (tap && (tap.moved ||= Math.hypot(e.clientX - tap.x, e.clientY - tap.y) > 8)) { Object.assign(place, { x: tap.from[0] + e.clientX - tap.x, y: tap.from[1] + e.clientY - tap.y, fitted: false }); settle(); }
      } else {
        const done = e.type === "pointerup" && tap && !tap.moved, was = pinch || tap;
        fingers.delete(e.pointerId);
        tap = null;
        if (!fingers.size) pinch = null;
        if (done) finger = true;
        if (done) dim ? dimClick(spot(e)) : hand && handClick(spot(e));
        return !!was;
      }
      return !!(pinch || tap);
    };
    desk.onpointerdown = e => {
      if (touched(e) || e.button > 1) return;
      finger = false;
      const p = spot(e);
      if (dim && !e.button) return void dimClick(p);
      if (hand && !e.button) return void handClick(p);
      if (part && !e.button) { desk.setPointerCapture(e.pointerId); part.from = part.to = p; return; }
      const hit = e.button ? null : over(p);
      desk.setPointerCapture(e.pointerId);
      if (!e.button && tell.press(hit, e, picked || view)) { drag = null; marks(); return page.redraw(); }
      drag = { x: e.clientX, y: e.clientY, view: hit, from: [place.x, place.y], moved: false };
      if (hit && tell.has(hit.id)) { drag.all = true; return; }
      if (hit?.what === "dimension") { const mine = drag; soft(d => d.call("drawing_snaps", JSON.stringify({ drawing: at.drawing, sheet: at.sheet, dimension: hit.id }))).then(found => { if (found.unit) mine.snaps = found; }).catch(() => {}); }
      const onView = hit && !hit.what ? hit.id : null, onThing = hit?.what ? hit.id : null;
      const in_ = b => p[0] >= b[0] && p[0] <= b[2] && p[1] >= b[1] && p[1] <= b[3], row = hit?.rows?.find(r => in_(r.box)), one = row?.cells.find(c => in_(c.box));
      const onCell = one ? { row: row.key, ...one } : null;
      if (onView !== view || onThing !== picked || onCell?.row !== cell?.row || onCell?.column !== cell?.column) { view = onView; picked = onThing; cell = onCell; why = ""; marks(); page.redraw(); }
    };
    desk.onpointermove = e => {
      if (touched(e)) return;
      if (part?.from) { part.to = spot(e); return marks(); }
      if (hand && HANDS[hand.kind].paper && hand.line.length) { hand.near = shapes.snapped(spot(e), 10 / place.k); marks(); }
      if (hand && !drag) lookAhead(spot(e));
      if (!drag) { desk.style.cursor = dim || hand || part ? "crosshair" : over(spot(e)) ? "move" : "default"; return; }
      const dx = e.clientX - drag.x, dy = e.clientY - drag.y;
      if (!drag.moved && Math.hypot(dx, dy) < 4) return;
      drag.moved = true;
      if (drag.view) {
        const p = spot(e), snap = drag.snaps && !e.altKey ? snapTo(drag.snaps, p) : null;
        marks(snap ? [dx + (snap.at[0] - p[0]) * place.k, dy - (snap.at[1] - p[1]) * place.k] : [dx, dy]);
        if (snap) guides(snap);
        return;
      }
      Object.assign(place, { x: drag.from[0] + dx, y: drag.from[1] + dy, fitted: false });
      settle();
    };
    desk.onpointercancel = e => { if (touched(e)) return; drag = null; if (part) part.from = null; marks(); };
    desk.onpointerup = e => {
      if (touched(e)) return;
      if (part?.from) {
        part.to = spot(e);
        if (Math.hypot(part.to[0] - part.from[0], part.to[1] - part.from[1]) * place.k >= 4) return partDone();
        part.from = null; // a click alone draws nothing
        return marks();
      }
      const d = drag;
      drag = null;
      if (!d?.moved || !d.view) return;
      if (d.view.what && !d.all) return void shift(d.view, d.snaps && !e.altKey ? snapTo(d.snaps, spot(e)) : null, [(e.clientX - d.x) / place.k, (d.y - e.clientY) / place.k], spot(e));
      const by = [(e.clientX - d.x) / place.k, (d.y - e.clientY) / place.k];
      if (d.all) return void tell.move(by).then(() => marks());
      act("Moving the view", { do: "move", drawing: at.drawing, view: d.view.id, at: d.view.at.map((x, i) => x + by[i]) });
    };
  }

  function settle() {
    const [w, h] = sheet.size;
    Object.assign(place.paper.style, { left: place.x + "px", top: place.y + "px", width: w * place.k + "px", height: h * place.k + "px" });
    marks();
  }

  /** Put what was dragged `by` from where it was, to `to`; a dimension to where it snapped, `snap`. */
  async function shift(x, snap, by, to) {
    if (shapes.shift(x, by) !== false) return marks();
    const on = { drawing: at.drawing, [x.what]: x.id }, plus = ([a, b]) => [a + by[0], b + by[1]], [l, b, r, t] = x.box;
    if (x.what === "centre") { why = "A centre mark stays with its circle."; marks(); return page.redraw(); }
    if (x.what === "dimension") return act("Moving the dimension", snap?.along || snap?.across || noLetters ? { do: "move_dimension", ...on, at: snap?.at || to } : { do: "drag_dimension", ...on, at: by });
    if (x.what === "table") return act("Moving the table", { do: "move_table", ...on, at: plus([l, t]) });
    if (x.what === "gdt") return act(x.datum ? "Moving the datum" : "Moving the frame", { do: "move_gdt", ...on, at: x.datum ? plus([(l + r) / 2, b]) : plus([l, b]) });
    // A tag is placed by the middle of its triangle.
    if (x.what === "tag") return act("Moving the tag", { do: "move_revision_tag", ...on, at: plus([(l + r) / 2, b + (t - b) / 3]) });
    // Where these are is counted from the middle of their view.
    const all = (await page.call("drawing_text")).drawings, own = all?.find(d => d.id === at.drawing)?.[x.what + "s"]?.find(o => o.id === x.id)?.at;
    const base = x.view ? sheet?.views.find(v => v.id === x.view)?.at : [0, 0], now = Array.isArray(own) && base ? plus([own[0] + base[0], own[1] + base[1]]) : to;
    act(x.what === "note" ? "Moving the note" : "Moving the balloon", { do: "move_" + x.what, ...on, at: now });
  }

  /** The chosen view's frame, `by` pixels away while it is dragged. */
  function marks(by = [0, 0]) {
    const v = (cell && thing() ? cell : thing()) || chosen();
    if (!frames) return;
    if (dim || hand) return frames.replaceChildren(pickedLines(), ...aheadOf());
    if (part?.from) return frames.replaceChildren(drawnPart());
    const more = tell.together();
    if (more.length) return frames.replaceChildren(...more.filter(x => x.box).map(x => framed_(x.box, by)));
    if (!v?.box) return frames.replaceChildren();
    frames.replaceChildren(Object.assign(framed_(v.box, by), { id: "drawings-frame" }));
  }
  function framed_([l, b, r, t], by) {
    const k = place.k, box = el("div", { className: "drawings-one" });
    box.style.cssText = `position:absolute;border:1.5px solid var(--accent);border-radius:3px;pointer-events:none;left:${l * k - 5 + by[0]}px;top:${(sheet.size[1] - t) * k - 5 + by[1]}px;width:${(r - l) * k + 10}px;height:${(t - b) * k + 10}px`;
    return box;
  }

  /** What a click here would come to, beside the pointer. */
  function aheadOf() {
    if (!hand?.told || !hand.near_) return [];
    const [x, y] = hand.near_, k = place.k, tag = el("div", { id: "drawings-ahead", textContent: hand.told });
    tag.style.cssText = `position:absolute;left:${x * k + 14}px;top:${(sheet.size[1] - y) * k + 14}px;padding:4px 8px;border-radius:4px;background:var(--panel);color:var(--text);border:1px solid var(--accent);font-size:12px;white-space:nowrap;pointer-events:none`;
    return [tag];
  }
  /** Ask what a click at `p` would come to: one question at a time, the newest place next. */
  async function lookAhead(p) {
    const mine = hand, brk = hand.kind === "break";
    if (hand.kind !== "projected" && !(brk && hand.picks.length === 1)) return;
    hand.near_ = p; marks();
    if (hand.asks || busy) return;
    hand.asks = true;
    try {
      const on = { drawing: at.drawing, view: hand.view }, told = await soft(d => (brk ? d.call("drawing_shorter", JSON.stringify({ ...on, picks: [mine.picks[0].at, p], gap: +shorten.gap || 5 })) : d.call("drawing_projected", JSON.stringify({ ...on, at: p }))));
      mine.told = told.error ? plainly(told.error).replace(/^View \w{13}: /, "") : brk ? `${+told.shorter.toFixed(1)} mm shorter on the sheet` : `${DIRECTIONS.find(([v]) => v === told.named)?.[1] || (told.lined_up ? "Seen from this side" : "Seen from this corner")}, ${told.scale}`;
    } catch { mine.told = ""; }
    mine.asks = false;
    if (hand !== mine || !open) return;
    marks();
    if (mine.near_ !== p) lookAhead(mine.near_);
  }

  const ns = "http://www.w3.org/2000/svg";
  function overPaper(id) {
    const ink = document.createElementNS(ns, "svg");
    ink.id = id;
    ink.style.cssText = "position:absolute;inset:0;width:100%;height:100%;overflow:visible;pointer-events:none";
    return ink;
  }

  /** The place a dimension's text goes to for the pointer at `p`: the nearest snaps within a few pixels, across its line and along it. */
  function snapTo({ unit: [x, y], across, along }, p) {
    const u = p[0] * x + p[1] * y, v = p[1] * x - p[0] * y, near = (all, at) => all.filter(s => Math.abs(s[0] - at) <= 8 / place.k).sort((a, b) => Math.abs(a[0] - at) - Math.abs(b[0] - at))[0];
    const a = near(along, u), b = near(across, v), to = [a ? a[0] : u, b ? b[0] : v];
    return { at: [to[0] * x - to[1] * y, to[0] * y + to[1] * x], along: a, across: b, unit: [x, y] };
  }
  /** Lines through the place it snaps to, and what they are. */
  function guides({ at: [x, y], along, across, unit: [i, j] }) {
    const says = ([, kind, a, b]) => ({ part: "At the usual distance from the part", spacing: a === 1 ? "At the usual distance from the next one" : `At ${a} distances from the next one`, share: a === 1 && b === 2 ? "Half way between two" : `At ${a}/${b} between two`, centre: "In the middle" })[kind] || "";
    if (!along && !across) return;
    const ink = overPaper("drawings-guides"), k = place.k, h = sheet.size[1], [p, q] = [x * k, (h - y) * k];
    for (const [snap, dx, dy] of [[across, i, -j], [along, j, i]]) {
      if (!snap) continue;
      const one = document.createElementNS(ns, "path"), text = document.createElementNS(ns, "text");
      one.setAttribute("d", `M${p - dx * 160} ${q - dy * 160}L${p + dx * 160} ${q + dy * 160}`);
      one.style.cssText = "fill:none;stroke:var(--accent);stroke-width:1;stroke-dasharray:5 4";
      text.setAttribute("x", p + dx * 166 + 4); text.setAttribute("y", q + dy * 166 + 4); text.textContent = says(snap);
      text.style.cssText = "fill:var(--accent);font-size:12px";
      ink.append(one, text);
    }
    frames.append(ink);
  }

  /** The outline of a new detail, or the line of a new section, while it is drawn. */
  function drawnPart() {
    const ink = overPaper("drawings-part"), k = place.k, h = sheet.size[1];
    if (part.cut) {
      // The line, and an arrow at its middle to the side that is looked at.
      const [[x, y], [u, v]] = cutLine().map(([x, y]) => [x * k, (h - y) * k]), long = Math.hypot(u - x, v - y) || 1;
      const side = slice.left ? 1 : -1, [i, j] = [(v - y) / long * side, (x - u) / long * side], [m, n] = [(x + u) / 2, (y + v) / 2], [p, q] = [m + i * 22, n + j * 22];
      const one = document.createElementNS(ns, "path");
      one.setAttribute("d", `M${x} ${y}L${u} ${v}M${m} ${n}L${p} ${q}M${p - i * 7 - j * 5} ${q - j * 7 + i * 5}L${p} ${q}L${p - i * 7 + j * 5} ${q - j * 7 - i * 5}`);
      one.style.cssText = "fill:none;stroke:var(--accent);stroke-width:2";
      ink.append(one);
      return ink;
    }
    const { circle, rectangle } = region();
    const one = document.createElementNS(ns, circle ? "circle" : "rect");
    const places = circle ? { cx: circle[0] * k, cy: (h - circle[1]) * k, r: circle[2] * k } : { x: rectangle[0] * k, y: (h - rectangle[3]) * k, width: (rectangle[2] - rectangle[0]) * k, height: (rectangle[3] - rectangle[1]) * k };
    for (const [name, value] of Object.entries(places)) one.setAttribute(name, value);
    one.style.cssText = "fill:none;stroke:var(--accent);stroke-width:2";
    ink.append(one);
    return ink;
  }

  /** What was picked so far for a new dimension or mark, over the sheet. */
  function pickedLines() {
    const ink = overPaper("drawings-picked"), k = place.k, h = sheet.size[1];
    const paper = hand && HANDS[hand.kind].paper, going = paper ? [...hand.line, ...(hand.near ? [hand.near] : [])] : [];
    for (const { line } of dim ? dim.picks : paper ? (going.length ? [{ line: shapes.outline(hand.kind, going) }] : []) : hand.line.length ? [{ line: hand.line }] : hand.kind === "attach" && aim.lit ? aim.lit.lines.map(line => ({ line })) : hand.picks) {
      const one = document.createElementNS(ns, line.length > 1 ? "polyline" : "circle");
      if (line.length > 1) one.setAttribute("points", line.map(([x, y]) => `${x * k},${(h - y) * k}`).join(" "));
      else { one.setAttribute("cx", line[0][0] * k); one.setAttribute("cy", (h - line[0][1]) * k); one.setAttribute("r", 5); }
      one.style.cssText = "fill:none;stroke:var(--accent);stroke-width:3";
      ink.append(one);
    }
    return ink;
  }

  const spot = e => { const r = place.paper.getBoundingClientRect(); return [(e.clientX - r.left) / place.k, sheet.size[1] - (e.clientY - r.top) / place.k]; };
  const size = ([l, b, r, t]) => (r - l) * (t - b);
  /** What is there, the smallest; only a view when asked so. */
  const over = ([x, y], views = false) => { const near = (views && finger ? 12 : 4) / place.k; return [...sheet.views, ...(views ? [] : things())].filter(v => v.box && (v.what !== "shape" || shapes.touches(v, [x, y], near)) && x >= v.box[0] - near && x <= v.box[2] + near && y >= v.box[1] - near && y <= v.box[3] + near).sort((a, b) => size(a.box) - size(b.box))[0]; };

  // ---- the panel

  const pick = (text, value, choices, given) => {
    const id = "drawings-" + text.toLowerCase().replace(/\W+/g, "-");
    return el("div", { className: "field" }, el("label", { htmlFor: id, textContent: text }), el("select", { id, onchange: e => given(e.target.value) }, ...choices.map(([v, name]) => el("option", { value: v, textContent: name, selected: v === value }))));
  };
  const tick = (text, checked, given) => {
    const id = "drawings-" + text.toLowerCase().replace(/\W+/g, "-");
    return el("div", { className: "field" }, el("label", { className: "tick", htmlFor: id }, el("input", { type: "checkbox", id, checked, onchange: e => given(e.target.checked) }), text));
  };
  const row = (...nodes) => { const r = el("p", {}, ...nodes); r.style.cssText = "display:flex;flex-wrap:wrap;gap:6px"; return r; };
  const bad = text => el("p", { className: "bad", role: "alert", textContent: text });

  function newDrawing() {
    return [
      el("h4", { textContent: "New drawing" }),
      page.field("Drawing name", fresh.name, v => { fresh.name = v; }),
      ...sets.start(() => fresh.name),
      ...(sets.from ? [] : [
        pick("Paper", fresh.paper, PAPERS, v => { fresh.paper = v; }),
        pick("Orientation", fresh.way, [["landscape", "Landscape"], ["portrait", "Portrait"]], v => { fresh.way = v; }),
        pick("Projection", fresh.projection, [["third", "Third angle"], ["first", "First angle"]], v => { fresh.projection = v; }),
        tick("Border and title block", fresh.frame, v => { fresh.frame = v; }),
      ]),
      page.button("Make the drawing", () => act("Making the drawing", sets.from ? { do: "new", template: sets.from, ...(fresh.name ? { name: fresh.name } : {}) } : { do: "new", ...(fresh.name ? { name: fresh.name } : {}), paper: fresh.paper, portrait: fresh.way === "portrait", projection: fresh.projection, border: fresh.frame, title_block: fresh.frame }), true),
    ];
  }

  const STYLES = [["visible", "As lines"], ["shaded_visible", "Shaded, with lines"], ["shaded", "Shaded"], ["unlit_visible", "In plain colours, with lines"]];
  /** What a view is called: its name, else what it shows, with a number where several show the same. */
  const kindOf = v => ({ detail: "Detail", section: "Section", flat: "Flat pattern" }[v.kind] || DIRECTIONS.find(([k]) => k === v.side)?.[1] || "View");
  const called = v => { if (v.name) return v.name; const same = sheet.views.filter(o => !o.name && kindOf(o) === kindOf(v)); return kindOf(v) + (same.length > 1 ? ` ${same.indexOf(v) + 1}` : ""); };

  function ofView(v) {
    const set = (what, change) => act(what, { do: "set", drawing: at.drawing, view: v.id, ...change });
    let scale = v.scale;
    return [
      ...(v.error ? [bad(v.error)] : []),
      page.field("View scale", v.scale, x => { scale = x; }, "Such as 1:2"),
      row(page.button("Set the scale", () => set("Scaling the view", { scale })), page.button("Remove the view", () => act("Removing the view", { do: "remove", drawing: at.drawing, view: v.id }))),
      ...(v.kind === "flat" || !v.style ? [] : [pick("Drawn", v.style.replace(/_hidden$/, ""), STYLES, s => act("Changing the view", { do: "style", drawing: at.drawing, view: v.id, style: s + (v.hidden && /^(shaded_)?visible$/.test(s) ? "_hidden" : "") }))]),
      ...(v.kind === "flat" ? [] : [tick("Its hidden lines", v.hidden, hidden => set("Changing the view", { hidden })),
      tick("Its smooth edges", v.tangent, tangent => set("Changing the view", { tangent }))]),
      ...(v.kind === "detail" || v.kind === "flat" ? [] : [el("p", { className: "dim", textContent: "Add the view from another side:" }),
      row(...SIDES.map(([side, text]) => page.button(text, () => act("Adding the view", { do: "projected", drawing: at.drawing, view: v.id, side }))), page.button("Where I click", () => { const from = view; begin_("projected"); hand.view = from; marks(); }))]),
      ...(v.error || v.kind === "detail" || v.kind === "flat" ? [] : [row(page.button("Show a part of it larger", () => { part = { view: v.id, from: null }; why = ""; page.redraw(); }), ...(v.kind === "section" ? [] : [page.button("Cut through it", () => { part = { view: v.id, from: null, cut: true }; why = ""; page.redraw(); }), page.button("Cut with corners", () => begin_("section"))]), page.button("Square to an edge", () => begin_("auxiliary")))]),
      ...(v.error || v.kind !== "base" ? [] : [row(page.button("Leave a piece out", () => begin_("break")), ...(v.breaks ? [page.button("Whole again", () => act("Making the view whole", { do: "mend", drawing: at.drawing, view: v.id }))] : []))]),
      ...settings.ofView(v),
      ...(v.error ? [] : [...ofWhole(v), ...fromModel(v)]),
      ...toSheet(v),
      ...(v.error || v.left_out_marks === undefined ? [] : [
        tick("Centre marks on its holes", v.left_out_marks !== null, on => act("Changing the view", { do: "automatic_marks", drawing: at.drawing, view: v.id, on })),
        ...(v.left_out_marks !== null ? [row(page.button("Leave out a mark", () => begin_("leave_out_mark")), ...(v.left_out_marks ? [page.button("All marks back", () => act("Bringing the marks back", { do: "restore_marks", drawing: at.drawing, view: v.id }))] : []))] : []),
      ]),
    ];
  }

  /** The dimensions the design was made with, brought into the view. */
  function fromModel(v) {
    const steps = (page.state.features || []).filter(f => f.status !== "off" && !/^(construct|component|joint|move|combine|pattern|mirror)/.test(f.type));
    if (!steps.some(f => String(f.id) === brought)) brought = "";
    return [
      pick("The model's own dimensions, of", brought, [["", "The whole design"], ...steps.map(f => [String(f.id), f.name])], id => { brought = id; }),
      row(page.button("Bring them into the view", () => act("Bringing in the dimensions", { do: "model_dimensions", drawing: at.drawing, view: v.id, step: brought }).then(made => { if (made) { came = { view: v.id, ...made }; page.redraw(); document.querySelector("#drawings-came")?.scrollIntoView({ block: "nearest" }); } }))),
      ...(came?.view === v.id ? [el("div", { id: "drawings-came", role: "status" },
        el("p", { textContent: `${came.added ? `${came.added} ${came.added === 1 ? "dimension" : "dimensions"} came in.` : "No dimension fits this view."}${came.skipped.length ? ` ${came.skipped.length} stayed out.` : ""}` }),
        ...(came.skipped.length ? [el("details", {}, el("summary", { textContent: "What stayed out, and why" }), el("ul", { className: "list" }, ...came.skipped.map(x => el("li", { className: x.kind === "not_covered_here" ? "warn" : "" }, el("span", { textContent: x.name }), el("span", { className: "dim", textContent: ` · ${plainly(x.why)}` })))))] : []))] : []),
    ];
  }

  /** SolidCraft's Check Drawing: what is wrong or missing, and which steps no dimension tells of. */
  async function review(on) {
    why = ""; check = null;
    try {
      const found = await long(async d => { await ahead(d, at); return d.call("drawing_review", JSON.stringify(on)); });
      if (found.error) throw new Error(found.error);
      check = { ...found, one: !!on.sheet };
    } catch (e) { if (!open || stopped) return; why = e.message || String(e); }
    page.redraw();
    document.querySelector("#drawings-check, #pane .bad")?.scrollIntoView({ block: "nearest" });
  }
  const OBJECTS = { sheet_border: "The border", drawing_border: "The border", title_block: "The title block", table: "A table", image: "A picture", view: "A view", dimension: "A dimension", note: "A note", centre_mark: "A centre mark", centre_line: "A centre line", view_label: "The name of a view", balloon: "A balloon", revision_tag: "A revision tag", sketch: "A sketch", fill: "A fill", symbol: "A symbol", feature_frame: "A tolerance frame", datum_feature: "A datum", provenance: "The mark of where it is from" };
  /** A reason without the names that only the engine has for things. */
  const plainly = why => why.replace(/^Dimension [0-9a-z]{13} shows it$/, "The drawing shows it already").replace(/^(Edge|Face) `[^`]*`/, (_, w) => `Its ${w.toLowerCase()}`).replace(/(edge|face) `[^`]*`/g, "$1").replace(/`([^`]*)`/g, "\u201c$1\u201d");
  function checked(d) {
    if (!check) return [];
    const here = check.findings.filter(f => f.kind === "not_covered_here"), wrong = check.findings.filter(f => f.kind !== "not_covered_here"), of = c => check.coverage.filter(x => x.covered === c);
    const go = goTo;
    const line = f => el("li", {}, Object.assign(el("button", { className: "link", title: "Show it on the sheet", onclick: () => go(f), textContent: `${OBJECTS[f.object] || f.object}${f.about ? `, ${f.kind === "empty_field" ? "field " + f.about.split(", ")[0].replace(/_/g, " ") : f.about}` : ""}${d.sheets.length > 1 && !check.one ? `, on ${d.sheets.find(s => s.id === f.sheet)?.name}` : ""}` })), el("span", { textContent: f.kind === "empty_field" ? " is empty." : ` ${plainly(f.why)}` }));
    const steps = (list, title) => (list.length ? [el("details", {}, el("summary", { textContent: `${title} (${list.length})` }), el("ul", { className: "list" }, ...list.map(x => el("li", {}, el("span", { textContent: x.name }), ...(x.why ? [el("span", { className: "dim", textContent: ` · ${x.why}` })] : [])))))] : []);
    const told = of("yes").length, open_ = of("no");
    return [el("div", { id: "drawings-check", role: "status" },
      el("h4", { textContent: "The check" }),
      el("p", { textContent: wrong.length ? `${wrong.length} ${wrong.length === 1 ? "thing" : "things"} to look at:` : here.length ? "Nothing wrong was found in what can be checked here." : "Nothing wrong was found." }),
      ...(wrong.length ? [el("ul", { className: "list" }, ...wrong.map(line))] : []),
      ...(here.length ? [el("div", { className: "warn" }, el("p", { textContent: "This port can't tell of these; SolidCraft may:" }), el("ul", { className: "list" }, ...here.map(line)))] : []),
      ...(check.coverage.length ? [el("p", { className: "dim", textContent: `Dimensions and notes tell of ${told} of ${told + open_.length + of("unknown").length} steps that show in the views.` })] : []),
      ...steps(open_, "Steps that none tells of"), ...steps(of("unknown"), "Steps of which it can't be told"), ...steps(of("not_applicable"), "Steps that don't show in the views"),
      row(page.button("Close the check", () => { check = null; page.redraw(); })))];
  }

  /** The words for a drilled hole, to begin a note with. What is to be checked stands beside them. */
  function holeWords() {
    const steps = (page.state.features || []).filter(f => f.type === "hole");
    if (!steps.length) return [];
    if (!steps.some(f => String(f.id) === hole.id)) { hole.id = ""; hole.found = hole.chosen = null; }
    const use = c => { hole.chosen = c; note.text = c.text; note.leader = true; if (hand?.kind === "note" && !hand.picks.length) hand.view = null; };
    const read = async id => {
      hole.id = id; hole.found = hole.chosen = null;
      if (!id) return page.redraw();
      let found;
      try { found = await long(d => d.call("drawing_holes", JSON.stringify({ feature: id, units: page.state.units === "in" ? "in" : "mm", decimals: +measure.decimals }))); } catch (e) { found = { error: e.message || String(e) }; }
      if (hole.id !== id || !open) return;
      hole.found = found;
      if (found.callouts?.length === 1) use(found.callouts[0]);
      page.redraw();
    };
    const f = hole.found, told = [...(f?.error ? [f.error] : []), ...(f?.refused || []), ...(hole.chosen?.check || []).map(t => "To check: " + t)];
    return [
      pick("Words for a hole", hole.id, [["", "None"], ...steps.map(f => [String(f.id), f.name])], read),
      ...(f?.callouts?.length > 1 ? [row(...f.callouts.map(c => page.button(c.text.replace(/\n/g, " "), () => { use(c); marks(); page.redraw(); })))] : []),
      ...told.map(t => el("p", { className: "bad", role: "status", textContent: t })),
    ];
  }

  /** What a click on the paper goes to while something is put there. */
  function ofHand() {
    const h = HANDS[hand.kind], n = h.line || h.paper ? hand.line.length : hand.picks.length, put = (key, text, dim) => page.field(text, note[key], v => { note[key] = v; }, dim);
    return [
      el("h4", { textContent: h.title }), el("p", { id: "drawings-hand", role: "status", textContent: h.ask(n) }),
      ...(hand.kind === "note" ? holeWords() : []),
      ...(hand.kind === "note" ? [words("New text", note.text, v => { note.text = v; }), tick("With a line to a part of a view", note.leader, v => { note.leader = v; hand.picks = []; hand.view = null; marks(); page.redraw(); }), put("cap", "Height of the text, in mm", "Empty: as the sheet's"), put("wrap", "Width of the text, in mm", "Empty: as long as its lines"), aligned(note.align, v => { note.align = v; })] : []),
      ...(hand.kind === "dimension_set" ? [
        pick("Their kind", row_.kind, [["chain", "Each from the one before"], ["baseline", "All from the first"], ["ordinate", "All from the first, as numbers alone"]], v => { row_.kind = v; page.redraw(); }),
        pick("Measured", row_.direction, [["horizontal", "Horizontally"], ["vertical", "Vertically"], ["aligned", "From point to point"]], v => { row_.direction = v; }),
        pick("Decimals", measure.decimals, ["0", "1", "2", "3", "4"].map(n => [n, n]), v => { measure.decimals = v; })] : []),
      ...(hand.kind === "frame" ? frameFields(frameNew, hand.picks.length ? !!hand.picks[0].dimension : undefined) : []),
      ...(hand.kind === "datum" ? [page.field("Its letters", letter, v => { letter = v; }, "Empty: the next free ones")] : []),
      ...(hand.kind === "break" ? [page.field("Gap on the paper, in mm", shorten.gap, v => { shorten.gap = v; })] : []),
      ...(h.fields?.() || []), ...faceList(),
      ...(hand.kind === "projected" ? [pick("A view from a corner is", dimetric ? "di" : "iso", [["iso", "Isometric: all three ways as long"], ["di", "Dimetric: the depth at half its length"]], v => { dimetric = v === "di"; })] : []),
      ...(h.line ? [tick("Look to the left of the line", slice.left, left => { slice.left = left; })] : []),
      row(...(h.done && n >= (h.least || (h.line ? 2 : 1)) ? [page.button(h.done, () => (h.paper ? paperDone() : handDone()), true)] : []), page.button("Leave it", handOff)),
    ];
  }
  const aligned = (value, given) => pick("Lines begin", value, [["left", "At the left"], ["centre", "In the middle"], ["right", "At the right"]], given);
  const words = (text, value, given) => { const id = "drawings-" + text.toLowerCase().replace(/\W+/g, "-"); return el("div", { className: "field" }, el("label", { htmlFor: id, textContent: text }), el("textarea", { id, rows: 3, value, oninput: e => given(e.target.value) })); };

  function ofThing(x) {
    if (x.what === "dimension") return ofDimension(x);
    if (x.what === "gdt") return ofGdt(x);
    const own = shapes.ofThing(x);
    if (own) return own;
    const on = { drawing: at.drawing, [x.what]: x.id }, drag = text => el("p", { className: "dim", textContent: text });
    if (x.what === "centre") {
      let over = "2";
      return [el("h4", { textContent: x.kind === "center_line" || /line/.test(x.kind) ? "Centre line" : "Centre mark" }), page.field("Past the outline, in mm", over, v => { over = v; }),
        row(page.button("Set the length", () => { if (!(+over >= 0)) { why = "This is a number of millimetres."; return page.redraw(); } act("Changing the mark", { do: "set_centre", ...on, overshoot: +over }); }), page.button("Remove the mark", () => act("Removing the mark", { do: "remove_centre", ...on })))];
    }
    if (x.what === "note") {
      let text = x.text, cap = x.cap == null ? "" : String(+(+x.cap).toFixed(4)), wrap = x.wrap == null ? "" : String(+(+x.wrap).toFixed(4)), align = x.align || "left";
      const was = { cap, wrap, align }, change = () => {
        // Only what was changed: a text put in again would lose the values of the design in it.
        const more = { ...(text !== x.text ? { text } : {}), ...(align !== was.align ? { align } : {}) };
        for (const [key, now, name] of [["cap", cap, "The height of the text"], ["wrap", wrap, "The width of the text"]]) {
          if (now.trim() === was[key]) continue;
          const n = +now.trim().replace(",", ".");
          if (!(n > 0)) { why = `${name} is a number of millimetres above 0.`; return page.redraw(); }
          more[key] = n;
        }
        if (!Object.keys(more).length) { why = "Nothing of the note was changed."; return page.redraw(); }
        act("Changing the note", { do: "set_note", ...on, ...more });
      };
      return [el("h4", { textContent: "Note" }), words("Text of the note", text, v => { text = v; }), page.field("Height of its text, in mm", cap, v => { cap = v; }, x.cap == null ? "Empty: as the sheet's" : ""), page.field("Width of its text, in mm", wrap, v => { wrap = v; }, x.wrap == null ? "Empty: as long as its lines" : ""), aligned(align, v => { align = v; }), ...(x.fields ? [drag("Its text holds values of the design. Another text takes their place.")] : []),
        row(page.button("Change the note", change), page.button("Remove the note", () => act("Removing the note", { do: "remove_note", ...on }))), drag("Drag it to put it elsewhere.")];
    }
    if (x.what === "tag") {
      let size = String(x.size), text = x.text || "";
      return [el("h4", { textContent: "Revision tag" }), page.field("Size of the tag, in mm", size, v => { size = v; }), page.field("Text in place of the revision's", text, v => { text = v; }, "Empty: the revision's number"),
        row(page.button("Change the tag", () => { const n = +size.replace(",", "."); if (!(n > 0)) { why = "The size of a tag is a number of millimetres above 0."; return page.redraw(); } act("Changing the tag", { do: "set_tag", ...on, size: n, text }); }), page.button("Remove the tag", () => act("Removing the tag", { do: "remove_revision_tag", ...on }))), drag("Drag it to put it elsewhere.")];
    }
    if (x.what === "balloon") return [el("h4", { textContent: `Balloon ${x.item ?? ""}` }), row(page.button("Remove the balloon", () => act("Removing the balloon", { do: "remove_balloon", ...on }))), drag("Drag it to put it elsewhere."), ...settings.ofBalloon(x)];
    let typed = cell?.value ?? "";
    return [
      el("h4", { textContent: x.kind === "parts_list" ? "Parts list" : "Table of revisions" }),
      ...(x.kind === "parts_list" ? [pick("It lists", bill.levels, LEVELS, v => { bill.levels = v; act("Changing the parts list", { do: "set_parts_list", ...on, levels: v }); })] : []),
      ...(cell ? [page.field("Text of the cell", typed, v => { typed = v; }), row(page.button("Set the text", () => act("Changing the table", { do: "set_cell", ...on, row: cell.row, column: cell.column, text: typed })), page.button("Its own value", () => act("Changing the table", { do: "set_cell", ...on, row: cell.row, column: cell.column })))] : [drag("Click a cell to type another text into it.")]),
      row(page.button("Remove the table", () => act("Removing the table", { do: "remove_table", ...on }))), drag("Drag it to put it elsewhere."), ...settings.ofTable(x),
    ];
  }

  /** What a frame says as the engine takes it; it tells what is wrong with what was typed. */
  function asFrame(f) {
    const n = x => +String(x).trim().replace(",", "."), tolerance = n(f.tolerance);
    if (!(tolerance > 0)) throw new Error("The tolerance is a number of millimetres above 0.");
    const long = String(f.projected).trim();
    if (long && !(n(long) > 0)) throw new Error("The height it is held at is a number of millimetres above 0.");
    const datums = f.datums.split(/[\s,;|]+/).filter(Boolean).map(t => {
      const m = /^([A-Z]{1,3})(?:\((M|L)\)|(Ⓜ|Ⓛ))?$/i.exec(t);
      if (!m) throw new Error(`"${t}" is no datum: type its letters, with (M) or (L) behind them for a material condition.`);
      return [m[1].toUpperCase(), WAYS[(m[2] || { "Ⓜ": "M", "Ⓛ": "L" }[m[3]] || "").toUpperCase()] || "none"];
    });
    return { characteristic: f.characteristic, tolerance, diameter: f.diameter, material: f.material, ...(long ? { projected: n(long) } : {}), datums };
  }
  /** What alone a characteristic can be for: "size" or "surface"; "" for both. */
  const only = name => { const c = (sheet?.characteristics || []).find(c => c[0] === name); return c?.[1] && !c[2] ? "size" : c?.[2] && !c[1] ? "surface" : ""; };
  /** The fields of a frame; what the standard doesn't allow on a surface, or on a `size`, says why. Both are open while `size` is not known. */
  function frameFields(f, size) {
    const id = "drawings-characteristic", all = sheet.characteristics || [], bar = c => (size == null ? c[1] && c[2] : c[size ? 2 : 1]), of = all.find(c => c[0] === f.characteristic), kind = only(f.characteristic);
    const no = of && bar(of) && (kind ? `This is for a ${kind}, and the frame is on a ${size ? "size" : "surface"}.` : bar(of));
    return [
      el("div", { className: "field" }, el("label", { htmlFor: id, textContent: "It limits" }), el("select", { id, onchange: e => { f.characteristic = e.target.value; page.redraw(); } }, ...all.map(c => el("option", { value: c[0], textContent: CHARACTERISTICS[c[0]] || c[0], title: bar(c) || "", disabled: !!bar(c), selected: c[0] === f.characteristic })))),
      ...(no ? [bad(no)] : []),
      page.field("Tolerance, in mm", f.tolerance, v => { f.tolerance = v; }),
      tick("Its zone is round (⌀)", f.diameter, v => { f.diameter = v; }),
      page.field("Datums", f.datums, v => { f.datums = v; }, "Such as A, B(M); the first comes first"),
      pick("It holds", f.material, MATERIALS, v => { f.material = v; }),
      page.field("Held at a height of, in mm", f.projected, v => { f.projected = v; }, "Empty: at the surface itself"),
    ];
  }
  function ofGdt(x) {
    const on = { drawing: at.drawing, gdt: x.id }, off = page.button(x.datum ? "Remove the datum" : "Remove the frame", () => act(x.datum ? "Removing the datum" : "Removing the frame", { do: "remove_gdt", ...on }));
    const head = [el("h4", { textContent: x.datum ? `Datum ${x.text}` : `Tolerance frame ${x.text}` }), ...(x.attention ? [bad(x.attention)] : [])], tail = el("p", { className: "dim", textContent: "Drag it to put it elsewhere." });
    if (x.datum) { let letters = x.text; return [...head, page.field("Its letters", letters, v => { letters = v; }), row(page.button("Change the letters", () => act("Changing the datum", { do: "set_datum", ...on, letters: letters.trim().toUpperCase() })), off), tail]; }
    if (framed?.id !== x.id) return [...head, row(page.button("Change the frame", () => change_(x)), off), tail];
    return [...head, ...frameFields(framed, framed.size), row(page.button("Set the frame", () => { let more; try { more = asFrame(framed); } catch (e) { why = e.message; return page.redraw(); } framed = null; act("Changing the frame", { do: "set_frame", ...on, ...more }); }, true), page.button("Leave it as it is", () => { framed = null; why = ""; page.redraw(); }))];
  }
  /** Fill the fields with what a frame says now. */
  async function change_(x) {
    const f = (await page.call("drawing_text")).drawings?.find(d => d.id === at.drawing)?.feature_frames?.find(f => f.id === x.id), way = m => ({ maximum: "maximum", least: "least" }[typeof m === "string" ? m : ""] || "none"), short = m => ({ maximum: "(M)", least: "(L)" }[way(m)] || "");
    if (!f) return;
    framed = { id: x.id, size: !!f.controls?.dimension, characteristic: f.characteristic, tolerance: String(f.zone.value_mm), diameter: f.zone.shape === "diameter", material: way(f.zone.material), projected: f.zone.projected_height_mm == null ? "" : String(f.zone.projected_height_mm), datums: (f.datums || []).map(d => d.identifier + short(d.material)).join(", ") };
    page.redraw();
  }
  /** The view on another sheet, or a copy of it there. */
  function toSheet(v) {
    const others = drawing().sheets.filter(s => s.id !== at.sheet), to = others.find(s => s.id === over_.sheet) || others[0];
    if (!to) return [];
    const go = copy => act(copy ? "Copying the view" : "Moving the view", { do: "to_sheet", drawing: at.drawing, sheet: to.id, view: v.id, copy, linked: over_.linked });
    return [pick("Another sheet", to.id, others.map(s => [s.id, s.name]), id => { over_.sheet = id; }), tick("With the views lined up with it", over_.linked, on => { over_.linked = on; }), row(page.button("Move it there", () => go(false)), page.button("Copy it there", () => go(true)))];
  }

  /** What can be put on the sheet beside its views. */
  function ofMarks() {
    const b = (kind, text) => page.button(text, () => begin_(kind));
    return [
      el("h4", { textContent: "Add to the sheet" }),
      row(b("note", "Note"), ...(sheet?.views.length ? [b("centres", "Centre marks"), b("centre_line", "Centre line")] : [])),
      ...(sheet?.views.length ? [row(b("frame", "Tolerance frame"), b("datum", "Datum")), pick("Tolerances read by", sheet.asme ? "asme" : "iso", [["iso", "ISO 1101 and ISO 5459"], ["asme", "ASME Y14.5"]], v => act("Changing the standard", { do: "gdt_standard", drawing: at.drawing, asme: v === "asme" }))] : []),
      row(page.button("Parts list", () => act("Adding the parts list", { do: "parts_list", drawing: at.drawing, sheet: at.sheet, levels: bill.levels })), ...(sheet?.views.length && sheet.tables?.some(t => t.kind === "parts_list") ? [b("balloon", "Balloon")] : [])),
    ];
  }
  /** The drawing's revisions: another, one of them to change, and its tags on the sheet. */
  function ofRevisions() {
    const all = sheet?.revisions || [], now = all.find(r => r.id === changing), ask = (key, text) => page.field(text, change[key], v => { change[key] = v; });
    const on = { drawing: at.drawing }, empty = () => { changing = null; for (const key in change) change[key] = ""; };
    const one = r => el("li", {}, el("span", { textContent: [r.number, r.description, r.date].filter(Boolean).join(" · ") + (r.hidden ? " (not in the table)" : "") + (r.issued ? " (issued)" : "") }), row(
      ...(r.issued ? [] : [Object.assign(page.button("Issue it", () => act("Issuing the revision", { do: "issue", ...on, revision: r.id })), { title: "Keep a copy of it in the drawing as it reads now" })]),
      Object.assign(page.button("Change it", () => { changing = r.id; for (const key in change) change[key] = r[key] || ""; page.redraw(); }), { disabled: changing === r.id }),
      page.button(r.hidden ? "Show it in the table" : "Leave it out of the table", () => act("Changing the revision", { do: "set_revision", ...on, revision: r.id, hidden: !r.hidden })),
      page.button("Mark it on the sheet", () => { tagged = r.id; begin_("revision_tag"); }),
      page.button("Remove it", () => { if (changing === r.id) empty(); act("Removing the revision", { do: "remove_revision", ...on, revision: r.id }); })));
    const inner = el("details", { id: "drawings-revisions", open: revising, ontoggle: e => { revising = e.target.open; } }, el("summary", { textContent: all.length ? `Revisions (${all.length})` : "Revisions" }),
      ...(all.length ? [el("ul", { className: "list" }, ...all.map(one))] : []),
      ...(now ? [el("h4", { textContent: `Revision ${now.number || ""}` }), ask("number", "Its number")] : []),
      ask("description", "What changed"), ask("designer", "Changed by"), ask("checker", "Checked by"), ask("date", "Date"),
      row(...(now ? [page.button("Keep the revision", () => act("Changing the revision", { do: "set_revision", ...on, revision: now.id, ...change }).then(() => { if (!why) { empty(); page.redraw(); } })), page.button("Leave it as it was", () => { empty(); page.redraw(); })]
        : [page.button("Add the revision", () => act("Adding the revision", { do: "revision", ...on, ...Object.fromEntries(Object.entries(change).filter(([, v]) => v)) }).then(() => { if (!why) { change.description = ""; page.redraw(); } }))]),
        ...(all.length && !sheet.tables?.some(t => t.kind === "revision_table") ? [page.button("Show them in a table", () => act("Adding the table", { do: "revision_table", ...on, sheet: at.sheet }))] : [])));
    return [inner];
  }
  let changing = null, tagged = null; // the revision that is changed, and the one a tag is for
  let revising = false;

  function newDetail() {
    return [
      el("h4", { textContent: "New detail" }),
      el("p", { id: "drawings-detail", role: "status", textContent: enlarge.shape === "circle" ? "Drag from the middle of the part to show outwards." : "Drag from one corner of the part to show to the other." }),
      pick("Outline", enlarge.shape, [["circle", "Circle"], ["rectangle", "Rectangle"]], v => { enlarge.shape = v; page.redraw(); }),
      page.field("Scale of the detail", enlarge.scale, v => { enlarge.scale = v; }, "Such as 5:1; empty: twice the view's"),
      row(page.button("Without the detail", partOff)),
    ];
  }

  function newSection() {
    return [
      el("h4", { textContent: "New section" }),
      el("p", { id: "drawings-section", role: "status", textContent: "Drag the cutting line across the view, from one side of the part to the other." }),
      tick("Look to the left of the line", slice.left, left => { slice.left = left; }),
      row(page.button("Without the section", partOff)),
    ];
  }

  function ofDimension(m) {
    let decimals = String(m.decimals), text = m.text;
    const set = change => act("Changing the dimension", { do: "set_dimension", drawing: at.drawing, dimension: m.id, ...change });
    return [
      el("h4", { textContent: "Dimension" }),
      page.field("Decimals of the dimension", decimals, v => { decimals = v; }, "0 to 6"),
      page.field("Text of the dimension", text, v => { text = v; }, "Such as 4x {value}; empty: the number"),
      row(
        page.button("Change the dimension", () => { if (!/^[0-6]$/.test(decimals)) { why = "The decimals are a number from 0 to 6."; return page.redraw(); } set({ decimals: +decimals, text }); }),
        page.button("Remove the dimension", () => act("Removing the dimension", { do: "remove_dimension", drawing: at.drawing, dimension: m.id })),
        ...(ends?.of === m.id ? [] : [page.button("Put an end elsewhere…", () => endsOf(m.id))]),
      ),
      ...(ends?.of === m.id ? [el("p", { className: "dim", textContent: ends.all.length ? "Which end goes to another place?" : "This dimension has no ends that can be put elsewhere: add a new one." }), row(...aims(m.id, ends.all))] : []),
      el("p", { className: "dim", textContent: "Drag it to put its line elsewhere." }),
      ...settings.ofDimension(m),
    ];
  }

  /** Ask what ends the dimension has. */
  async function endsOf(id) {
    why = "";
    try { const found = await long(d => d.call("drawing_ends", JSON.stringify({ drawing: at.drawing, dimension: id }))); if (found.error) throw new Error(found.error); if (picked === id) ends = { of: id, all: found.ends }; } catch (e) { why = e.message || String(e); }
    page.redraw();
  }
  let apart = null; // the distance of new dimensions, while it is typed
  function newDimension() {
    if (!dim) return [row(page.button("Add a dimension", () => { dim = { view: null, picks: [] }; view = picked = hand = null; why = ""; marks(); page.redraw(); }), page.button("Add a row of dimensions", () => begin_("dimension_set"))), ...(sheet?.dimensions?.length ? [page.field("New dimensions stand off by, in mm", apart ?? String(sheet.spacing), v => { apart = v; }), row(page.button("Set the distance", () => { const mm = +(apart ?? String(sheet.spacing)).replace(",", "."); if (!(mm > 0)) { why = "The distance is a number of millimetres above 0."; return page.redraw(); } act("Setting the distance", { do: "spacing", drawing: at.drawing, mm }).then(() => { apart = null; page.redraw(); }); }))] : [])];
    const says = [
      "Click a line, a circle or a corner of a view.",
      ["edge", "circle"].includes(dim.picks[0]?.kind) ? "Click where the dimension goes, or a second line or corner to measure to." : "Click the second corner, centre or line.",
      "Click where the dimension goes.",
    ];
    return [
      el("h4", { textContent: "New dimension" }),
      el("p", { id: "drawings-dimension", role: "status", textContent: says[dim.picks.length] }),
      pick("Measured", measure.direction, [["aligned", "From point to point"], ["horizontal", "Horizontally"], ["vertical", "Vertically"]], v => { measure.direction = v; }),
      pick("Circles", measure.round, [["", "As they are"], ["diameter", "Diameter"], ["radius", "Radius"]], v => { measure.round = v; }),
      pick("Decimals", measure.decimals, ["0", "1", "2", "3", "4"].map(n => [n, n]), v => { measure.decimals = v; }),
      tick("The other angle of two lines", measure.other, v => { measure.other = v; }),
      row(page.button("Without the dimension", dimOff)),
    ];
  }

  function ofSheet(d) {
    const on = { drawing: at.drawing, sheet: at.sheet }, now = d.sheets.find(s => s.id === at.sheet);
    const left = sheet ? [...sheet.missing, ...sheet.views.filter(v => v.error).map(v => `${called(v)}: ${v.error}`)] : [];
    let named = now?.name || "";
    const sure = drawing()?.confirm?.length && !hand && !dim && !part ? drawing().confirm : [], checks = (sheet?.to_check || []).filter(t => !sure.some(x => x.why === t));
    const flatOf = () => (sheet.flats.includes(next.flat) ? next.flat : sheet.flats[0]);
    const write = (kind, what = on, ending = kind) => Promise.resolve(shown).catch(() => {}).then(() => long(d => d.file(ending, page.state.name || "drawing", "drawing_file", kind, JSON.stringify(what)))).then(done => { why = ""; lacks = done?.without?.length ? { kind, sheets: done.without } : null; }, e => { why = e.message; lacks = null; }).then(() => { page.redraw(); document.querySelector("#drawings-lacks, #pane .bad")?.scrollIntoView({ block: "nearest" }); });
    return [
      ...(d.sheets.length > 1 ? [pick("Sheet", at.sheet, d.sheets.map(s => [s.id, s.name]), id => { at = { drawing: d.id, sheet: id }; view = part = hand = null; refresh(); })] : []),
      ...(slow ? [el("p", { id: "drawings-slow", className: "warn", role: "status", textContent: working() }), row(page.button("Stop drawing", stop))] : []),
      ...(stopped ? [el("p", { className: "warn", textContent: "The drawing was stopped: what is shown may be older than the design." }), row(page.button("Draw it now", () => { stopped = false; refresh(); }, true))] : []),
      ...(noLetters ? [bad(noLetters)] : []),
      ...(left.length ? [el("div", { id: "drawings-missing", className: "warn" }, el("p", { textContent: "This sheet holds more than is drawn here:" }), el("ul", {}, ...left.map(textContent => el("li", { textContent }))))] : []),
      ...(lost.length && !hand && !dim && !part ? [el("div", { id: "drawings-lost", className: "warn" }, el("p", { textContent: lost.length === 1 ? "A dimension doesn't find what it measures. Show it again:" : `${lost.length} dimensions don't find what they measure. Show them again:` }),
        ...lost.slice(0, 20).map(x => el("div", {}, el("p", { className: "dim", textContent: `${called(sheet.views.find(v => v.id === x.view) || {})}: ${x.ends[0].why}` }), row(...aims(x.id, x.ends), page.button("Remove it", () => act("Removing the dimension", { do: "remove_dimension", drawing: at.drawing, dimension: x.id }))))))] : []),
      ...shapes.warning(),
      ...(loose.length && !hand && !dim && !part ? [el("div", { id: "drawings-lost-balloons", className: "warn" }, el("p", { textContent: "A balloon doesn't find what it points at. Show it again:" }),
        ...loose.slice(0, 20).map(b => row(page.button("Point it at a line", () => { aim = { balloon: b.id }; begin_("attach_balloon"); }), page.button("Remove it", () => act("Removing the balloon", { do: "remove_balloon", drawing: at.drawing, balloon: b.id })))))] : []),
      ...(sure.length ? [toConfirm(drawing())] : []),
      ...(checks.length ? [el("div", { id: "drawings-to-check", className: "warn" }, el("p", { textContent: "To check: these are drawn, but may be wrong." }), el("ul", {}, ...checks.map(textContent => el("li", { textContent }))))] : []),
      ...(sheet?.views.length ? [pick("View", view || "", [["", "None chosen"], ...sheet.views.map(v => [v.id, called(v)])], id => { view = id || null; picked = cell = null; marks(); page.redraw(); })] : []),
      ...(sheet?.left_out?.length ? [el("div", { id: "drawings-left-out", className: "warn" }, el("p", { textContent: "The sheet is without these, and so are its files:" }), el("ul", {}, ...sheet.left_out.map(textContent => el("li", { textContent }))))] : []),
      ...(sheet?.views.length && !part && !hand ? newDimension() : []),
      ...(hand ? ofHand() : dim ? [] : part ? part.cut ? newSection() : newDetail() : tell.together().length ? tell.ofGroup() : thing() ? [...ofThing(thing()), ...tell.ofThing(thing()), ...tell.stay()] : chosen() ? ofView(chosen()) : [el("p", { className: "dim", textContent: now?.views ? (matchMedia("(pointer: coarse)").matches ? "Tap a view to change it, drag it to move it. Two fingers zoom, a double tap fits the sheet." : "Click a view to change it, drag it to move it. The wheel zooms, a double click fits the sheet.") : "The sheet is empty: add a view of the design." })]),
      ...(hand || dim || part ? [] : [...tell.ofSheet(), ...ofMarks(), ...shapes.ofSheet()]),
      el("h4", { textContent: "Add a view" }),
      pick("Seen from", next.direction, DIRECTIONS, v => { next.direction = v; }),
      page.field("Scale", next.scale, v => { next.scale = v; }, "Such as 1:2; empty: one that fits"),
      tick("Hidden lines", next.hidden, v => { next.hidden = v; }),
      tick("Smooth edges", next.tangent, v => { next.tangent = v; }),
      row(
        page.button("Add the view", () => act("Adding the view", { do: "base", ...on, direction: next.direction, hidden: next.hidden, tangent: next.tangent, ...(next.scale ? { scale: next.scale } : {}) }), true),
        page.button("Front, top, side and isometric", () => act("Adding the views", { do: "standard", ...on, ...(next.scale ? { scale: next.scale } : {}) })),
      ),
      ...(sheet?.flats?.length ? [
        ...(sheet.flats.length > 1 ? [pick("Flat pattern of", flatOf(), sheet.flats.map(n => [n, n]), v => { next.flat = v; })] : []),
        pick("The flat pattern lies", next.lie, [["0", "As it is"], ["90", "Turned by 90°"], ["180", "Turned by 180°"], ["270", "Turned by 270°"], ["longest", "With its longest edge level"]], v => { next.lie = v; }),
        row(page.button("Add the flat pattern", () => act("Adding the flat pattern", { do: "flat", ...on, body: flatOf(), lie: next.lie, ...(next.scale ? { scale: next.scale } : {}) }))),
      ] : []),
      el("h4", { textContent: "The sheet" }),
      row(page.button("Save as SVG", () => write("svg")), page.button("Save as DXF", () => write("dxf")), page.button("Save as PDF", () => write("pdf")), ...(d.sheets.length > 1 ? [page.button("All sheets as PDF", () => write("pdf", { drawing: d.id }))] : [])),
      ...(sheet ? [row(page.button("Check the drawing", () => review({ drawing: d.id })), ...(d.sheets.length > 1 ? [page.button("Check this sheet", () => review(on))] : []))] : []), ...checked(d),
      ...ofRevisions(), ...settings.ofSheet(), ...settings.ofDrawing(), ...sets.ofSheet(write),
      ...(d.sheets.length > 1 ? [page.field("Name of the sheet", named, v => { named = v; }), row(page.button("Rename the sheet", () => act("Renaming the sheet", { do: "rename_sheet", ...on, name: named })),
        ...(d.sheets[0] !== now ? [page.button("Earlier", () => { const ids = d.sheets.map(s => s.id), i = ids.indexOf(at.sheet); [ids[i - 1], ids[i]] = [ids[i], ids[i - 1]]; act("Moving the sheet", { do: "order_sheets", drawing: d.id, sheets: ids }); })] : []), page.button("Delete the sheet", () => { const other = d.sheets.find(s => s !== now); act("Deleting the sheet", { do: "remove_sheet", ...on }).then(() => { if (!why) { at = { drawing: d.id, sheet: other.id }; refresh(); } }); }))] : []),
      row(page.button("Add a sheet", () => act("Adding a sheet", { do: "sheet", drawing: d.id, paper: fresh.paper, portrait: fresh.way === "portrait", border: fresh.frame, title_block: fresh.frame })), page.button("Delete the drawing", () => act("Deleting the drawing", { do: "delete", drawing: d.id }))),
      row(page.button("Other drawings", () => { at = sheet = view = part = hand = lacks = null; why = ""; show(); page.redraw(); }), page.button("Back to the model", () => page.close())),
    ];
  }

  const shapes = makeShapes({ page, act, row, pick, tick, on: () => ({ drawing: at.drawing, sheet: at.sheet }), sheet: () => sheet, say: text => { why = text; page.redraw(); }, redraw: () => page.redraw(), begin: kind => begin_(kind) });
  Object.assign(HANDS, shapes.hands);
  const settings = makeSettings({ page, act, row, pick, tick, on: () => ({ drawing: at.drawing, sheet: at.sheet }), sheet: () => sheet, say: text => { why = text; page.redraw(); }, redraw: () => page.redraw(), papers: PAPERS });
  /** Show a thing that a list names, on its sheet. */
  async function goTo(f) {
    if (f.sheet !== at.sheet) { at = { drawing: at.drawing, sheet: f.sheet }; part = hand = dim = null; await refresh(); }
    view = picked = cell = null;
    if (f.object === "view") view = f.id; else picked = things().some(x => x.id === f.id) ? f.id : null;
    marks(); page.redraw();
  }
  const tell = makeTell({ page, act, row, on: () => ({ drawing: at.drawing, sheet: at.sheet }), sheet: () => sheet, called: v => called(v), things, say: text => { why = text; page.redraw(); }, marks: () => marks(), long, go: goTo, sheets: () => drawing()?.sheets || [] });
  const sets = makeSets({ page, act, row, pick, on: () => ({ drawing: at.drawing, sheet: at.sheet }), sheet: () => sheet, say: text => { why = text; page.redraw(); }, reason: () => why, redraw: () => page.redraw() });
  const me = {
    menu: { title: "Drawings", icon: "drawings", items: () => [["drawings", "Technical drawings", "Sheets with views of the design, as SVG, DXF and PDF", start]] },
    icons: { drawings: '<path d="M3 4h18v16H3z"/><path d="M6 14h6v-5H6zM15 9h3v5h-3zM13 17h8"/>' },
    exports: () => (page.state?.bodies.length ? [["drawings", "Parts list as CSV", "What the design is made of, how often and of what", () => page.file("Listing the parts", "csv", "bom_file", JSON.stringify({ levels: bill.levels, mass: true })).catch(e => page.fail(e.message, "The parts could not be listed"))]] : []),
    render: () => {
      const d = drawing();
      return [
        el("h3", { textContent: d ? d.name : "Drawings" }),
        ...(why ? [bad(why)] : []),
        ...(d && lacks ? [el("div", { id: "drawings-lacks", className: "warn", role: "alert" }, el("p", { textContent: `Not in the ${lacks.kind.toUpperCase()} file that was just saved:` }), ...lacks.sheets.flatMap(x => [...(lacks.sheets.length > 1 || d.sheets.length > 1 ? [el("p", { textContent: x.sheet })] : []), el("ul", {}, ...x.what.map(textContent => el("li", { textContent })))]), row(page.button("I have seen it", () => { lacks = null; page.redraw(); })))] : []),
        ...(d ? ofSheet(d) : [
          ...list.map(x => row(page.button(`${x.name} (${x.sheets.length === 1 ? "1 sheet" : x.sheets.length + " sheets"})`, () => { at = { drawing: x.id, sheet: x.sheets[0].id }; view = null; why = ""; refresh(); }))),
          ...newDrawing(), el("div", { className: "end" }, page.button("Close", () => page.close())),
        ]),
      ];
    },
    changed: opened => {
      if (opened) { list = []; at = sheet = view = null; why = ""; place = null; stopped = false; dim = picked = cell = hand = part = check = came = null; tell.gone(); release(); }
      else if (!acting) check = came = null;
      if (open && !acting) refresh();
    },
    /** What it waits for. */
    mode: () => (hand ? "hand " + hand.kind : dim ? "dimension" : part ? "part" : at?.drawing || ""),
    back: () => dimOff() || handOff() || (tell.together().length > 0 && (tell.gone(), marks(), page.redraw(), true)) || (!!part && (partOff(), true)),
    closed: () => { open = false; dim = part = hand = null; turn++; drag = null; release(); show(); },
  };
  function start() { page.open(me); open = true; refresh(); }
  return me;
};
