// Technical drawings: the sheets of a design, shown on white paper over the 3D view, with their
// views placed and moved there, and written as SVG and DXF. The engine draws every sheet
// (engine/drawings.mbt); places are millimetres on the paper from its lower left corner, y up.

const FONTS = ["liberation-sans/LiberationSans-Regular", "drawing-symbols/SolidCraftDrawingSymbols"];
const DIRECTIONS = [["front", "Front"], ["back", "Back"], ["top", "Top"], ["bottom", "Bottom"], ["left", "Left"], ["right", "Right"], ["iso_front_right", "Isometric, front right"], ["iso_front_left", "Isometric, front left"], ["iso_back_right", "Isometric, back right"], ["iso_back_left", "Isometric, back left"]];
const PAPERS = [["a4", "A4"], ["a3", "A3"], ["a2", "A2"], ["a1", "A1"], ["a0", "A0"], ["letter", "Letter"], ["legal", "Legal"], ["ansi_b", "ANSI B"], ["ansi_c", "ANSI C"], ["ansi_d", "ANSI D"]];
const SIDES = [["left", "Left of it"], ["right", "Right of it"], ["above", "Above it"], ["below", "Below it"]];

export default page => {
  const { el } = page;
  let list = [], at = null, sheet = null, view = null, why = "", letters = null, noLetters = "", turn = 0, open = false, slow = 0;
  let second = null, busy = false, stopped = false, acting = false, shown = null; // the engine that draws, and what goes on
  let picture = null, place = null, frames = null, drag = null;
  const fresh = { name: "", paper: "a3", way: "landscape", projection: "third", frame: true };
  const next = { direction: "front", scale: "", hidden: true, tangent: true };

  const drawing = () => list.find(d => d.id === at?.drawing);
  const chosen = () => sheet?.views?.find(v => v.id === view);
  const seed = () => { const [a, b] = crypto.getRandomValues(new Uint32Array(2)); return (a & 0x1fffff) * 4294967296 + b || 1; };

  /** The two fonts, fetched when a sheet is first shown. Without them a sheet says which texts are missing. */
  const lettered = () => (letters ||= Promise.all(FONTS.map(async f => {
    const r = await fetch(`fonts/${f}.ttf`);
    if (!r.ok) throw new Error(`the server answered ${r.status}`);
    return new Uint8Array(await r.arrayBuffer());
  })).then(files => { noLetters = ""; return files; }).catch(e => { letters = null; noLetters = `The letters of the drawing could not be loaded: ${e.message || e}`; }));

  /** Work for the second engine, on the design as it is now. What it still did for an older one is ended. The panel says how long it takes. */
  async function long(work) {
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
  function release() { second?.end(); second = null; busy = false; slow = 0; }
  const working = () => `Drawing the views of ${page.state.bodies.length} bodies, for ${Math.round((Date.now() - slow) / 1000)} s now. You can go on working meanwhile; a change of the design starts it again.`;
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
      shown = long(d => d.call("drawing_show", JSON.stringify(at)));
      const drawn = await shown;
      if (late()) return;
      if (drawn.error) throw new Error(drawn.error);
      sheet = drawn;
      if (!chosen()) view = null;
    } catch (e) {
      if (late()) return;
      sheet = null;
      why = e.message || String(e);
    }
    show();
    page.redraw();
  }

  /** A change of the drawings: one step for undo. */
  async function act(what, change) {
    why = "";
    stopped = false;
    acting = true;
    turn++;
    try {
      const text = JSON.stringify({ seed: seed(), ...change });
      // A new view is sized by the bodies: that is work for the second engine, and the first takes the result.
      let made;
      if (["base", "standard", "projected"].includes(change.do)) {
        const [from, to] = await long(async d => {
          d.of = null; // what it tries is taken over below, or it gets the design again
          const from = await d.call("drawing_text");
          made = await d.call("drawing_do", text);
          if (made.error) throw new Error(made.error);
          return [from, await d.call("drawing_text")];
        });
        await page.change(what, "drawing_keep", JSON.stringify({ from: from.drawings, to: to.drawings }));
      } else made = await page.change(what, "drawing_do", text);
      if ((made.drawing || made.sheet) && change.do !== "delete") at = { drawing: made.drawing || at.drawing, sheet: made.sheet || at?.sheet };
      if (made.view) view = made.view;
    } catch (e) {
      if (stopped || !open) return;
      why = e.message || String(e);
    } finally { acting = false; }
    await refresh();
  }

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
    frames = el("div", {});
    paper.append(frames);
    const desk = el("div", { id: "drawings-desk" }, paper);
    desk.style.cssText = "position:absolute;inset:0;overflow:hidden;touch-action:none";
    page.cover(desk);
    // Between the panels at the sides, where that leaves room.
    const fit = () => {
      const r = desk.getBoundingClientRect();
      let from = 0, to = r.width;
      for (const p of document.querySelectorAll(".panel")) {
        const q = p.getBoundingClientRect();
        if (!q.width || q.height < 80) continue;
        if (q.left - r.left < r.width / 3) from = Math.max(from, q.right - r.left);
        else if (r.right - q.right < r.width / 3) to = Math.min(to, q.left - r.left);
      }
      if (to - from < 260) { from = 0; to = r.width; }
      const k = Math.max(0.05, Math.min((to - from - 32) / w, (r.height - 40) / h));
      return { of: at.sheet, k, x: from + (to - from - w * k) / 2, y: (r.height - h * k) / 2, fitted: true, paper, desk };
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
    desk.onpointerdown = e => {
      if (e.button > 1) return;
      const p = spot(e), hit = e.button ? null : over(p);
      desk.setPointerCapture(e.pointerId);
      drag = { x: e.clientX, y: e.clientY, view: hit, from: [place.x, place.y], moved: false };
      if ((hit?.id || null) !== view) { view = hit?.id || null; marks(); page.redraw(); }
    };
    desk.onpointermove = e => {
      if (!drag) { desk.style.cursor = over(spot(e)) ? "move" : "default"; return; }
      const dx = e.clientX - drag.x, dy = e.clientY - drag.y;
      if (!drag.moved && Math.hypot(dx, dy) < 4) return;
      drag.moved = true;
      if (drag.view) return marks([dx, dy]);
      Object.assign(place, { x: drag.from[0] + dx, y: drag.from[1] + dy, fitted: false });
      settle();
    };
    desk.onpointercancel = () => { drag = null; marks(); };
    desk.onpointerup = e => {
      const d = drag;
      drag = null;
      if (!d?.moved || !d.view) return;
      const by = [(e.clientX - d.x) / place.k, (d.y - e.clientY) / place.k];
      act("Moving the view", { do: "move", drawing: at.drawing, view: d.view.id, at: d.view.at.map((x, i) => x + by[i]) });
    };
  }

  function settle() {
    const [w, h] = sheet.size;
    Object.assign(place.paper.style, { left: place.x + "px", top: place.y + "px", width: w * place.k + "px", height: h * place.k + "px" });
    marks();
  }

  /** The chosen view's frame, `by` pixels away while it is dragged. */
  function marks(by = [0, 0]) {
    const v = chosen();
    if (!frames) return;
    if (!v?.box) return frames.replaceChildren();
    const [l, b, r, t] = v.box, k = place.k, box = el("div", { id: "drawings-frame" });
    box.style.cssText = `position:absolute;border:1.5px solid var(--accent);border-radius:3px;pointer-events:none;left:${l * k - 5 + by[0]}px;top:${(sheet.size[1] - t) * k - 5 + by[1]}px;width:${(r - l) * k + 10}px;height:${(t - b) * k + 10}px`;
    frames.replaceChildren(box);
  }

  const spot = e => { const r = place.paper.getBoundingClientRect(); return [(e.clientX - r.left) / place.k, sheet.size[1] - (e.clientY - r.top) / place.k]; };
  const size = ([l, b, r, t]) => (r - l) * (t - b);
  const over = ([x, y]) => { const near = 4 / place.k; return sheet.views.filter(v => v.box && x >= v.box[0] - near && x <= v.box[2] + near && y >= v.box[1] - near && y <= v.box[3] + near).sort((a, b) => size(a.box) - size(b.box))[0]; };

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
      pick("Paper", fresh.paper, PAPERS, v => { fresh.paper = v; }),
      pick("Orientation", fresh.way, [["landscape", "Landscape"], ["portrait", "Portrait"]], v => { fresh.way = v; }),
      pick("Projection", fresh.projection, [["third", "Third angle"], ["first", "First angle"]], v => { fresh.projection = v; }),
      tick("Border and title block", fresh.frame, v => { fresh.frame = v; }),
      page.button("Make the drawing", () => act("Making the drawing", { do: "new", ...(fresh.name ? { name: fresh.name } : {}), paper: fresh.paper, portrait: fresh.way === "portrait", projection: fresh.projection, border: fresh.frame, title_block: fresh.frame }), true),
    ];
  }

  /** What a view is called: its own name, or its place among those of the sheet. */
  const called = v => v.name || `View ${sheet.views.indexOf(v) + 1}`;

  function ofView(v) {
    const set = (what, change) => act(what, { do: "set", drawing: at.drawing, view: v.id, ...change });
    let scale = v.scale;
    return [
      ...(v.error ? [bad(v.error)] : []),
      page.field("View scale", v.scale, x => { scale = x; }, "Such as 1:2"),
      row(page.button("Set the scale", () => set("Scaling the view", { scale })), page.button("Remove the view", () => act("Removing the view", { do: "remove", drawing: at.drawing, view: v.id }))),
      tick("Its hidden lines", v.hidden, hidden => set("Changing the view", { hidden })),
      tick("Its smooth edges", v.tangent, tangent => set("Changing the view", { tangent })),
      el("p", { className: "dim", textContent: "Add the view from another side:" }),
      row(...SIDES.map(([side, text]) => page.button(text, () => act("Adding the view", { do: "projected", drawing: at.drawing, view: v.id, side })))),
    ];
  }

  function ofSheet(d) {
    const on = { drawing: at.drawing, sheet: at.sheet }, now = d.sheets.find(s => s.id === at.sheet);
    const left = sheet ? [...sheet.missing, ...sheet.views.filter(v => v.error).map(v => `${called(v)}: ${v.error}`)] : [];
    const write = kind => Promise.resolve(shown).catch(() => {}).then(() => long(d => d.file(kind, page.state.name || "drawing", "drawing_file", kind, JSON.stringify(on)))).then(() => { why = ""; }, e => { why = e.message; }).then(page.redraw);
    return [
      ...(d.sheets.length > 1 ? [pick("Sheet", at.sheet, d.sheets.map(s => [s.id, s.name]), id => { at = { drawing: d.id, sheet: id }; view = null; refresh(); })] : []),
      ...(slow ? [el("p", { id: "drawings-slow", className: "warn", role: "status", textContent: working() }), row(page.button("Stop drawing", stop))] : []),
      ...(stopped ? [el("p", { className: "warn", textContent: "The drawing was stopped: what is shown may be older than the design." }), row(page.button("Draw it now", () => { stopped = false; refresh(); }, true))] : []),
      ...(noLetters ? [bad(noLetters)] : []),
      ...(left.length ? [el("div", { id: "drawings-missing", className: "warn" }, el("p", { textContent: "This sheet holds more than is drawn here:" }), el("ul", {}, ...left.map(textContent => el("li", { textContent }))))] : []),
      ...(sheet?.views.length ? [pick("View", view || "", [["", "None chosen"], ...sheet.views.map(v => [v.id, called(v)])], id => { view = id || null; marks(); page.redraw(); })] : []),
      ...(chosen() ? ofView(chosen()) : [el("p", { className: "dim", textContent: now?.views ? "Click a view to change it, drag it to move it. The wheel zooms, a double click fits the sheet." : "The sheet is empty: add a view of the design." })]),
      el("h4", { textContent: "Add a view" }),
      pick("Seen from", next.direction, DIRECTIONS, v => { next.direction = v; }),
      page.field("Scale", next.scale, v => { next.scale = v; }, "Such as 1:2; empty: one that fits"),
      tick("Hidden lines", next.hidden, v => { next.hidden = v; }),
      tick("Smooth edges", next.tangent, v => { next.tangent = v; }),
      row(
        page.button("Add the view", () => act("Adding the view", { do: "base", ...on, direction: next.direction, hidden: next.hidden, tangent: next.tangent, ...(next.scale ? { scale: next.scale } : {}) }), true),
        page.button("Front, top, side and isometric", () => act("Adding the views", { do: "standard", ...on, ...(next.scale ? { scale: next.scale } : {}) })),
      ),
      el("h4", { textContent: "The sheet" }),
      row(page.button("Save as SVG", () => write("svg")), page.button("Save as DXF", () => write("dxf"))),
      row(page.button("Add a sheet", () => act("Adding a sheet", { do: "sheet", drawing: d.id, paper: fresh.paper, portrait: fresh.way === "portrait", border: fresh.frame, title_block: fresh.frame })), page.button("Delete the drawing", () => act("Deleting the drawing", { do: "delete", drawing: d.id }))),
      row(page.button("Other drawings", () => { at = sheet = view = null; why = ""; show(); page.redraw(); })),
    ];
  }

  const me = {
    menu: { title: "Drawings", icon: "drawings", items: () => [["drawings", "Technical drawings", "Sheets with views of the design, as SVG and DXF", start]] },
    icons: { drawings: '<path d="M3 4h18v16H3z"/><path d="M6 14h6v-5H6zM15 9h3v5h-3zM13 17h8"/>' },
    render: () => {
      const d = drawing();
      return [
        el("h3", { textContent: d ? d.name : "Drawings" }),
        ...(why ? [bad(why)] : []),
        ...(d ? ofSheet(d) : [
          ...list.map(x => row(page.button(`${x.name} (${x.sheets.length === 1 ? "1 sheet" : x.sheets.length + " sheets"})`, () => { at = { drawing: x.id, sheet: x.sheets[0].id }; view = null; why = ""; refresh(); }))),
          ...newDrawing(),
        ]),
      ];
    },
    changed: opened => {
      if (opened) { list = []; at = sheet = view = null; why = ""; place = null; stopped = false; release(); }
      if (open && !acting) refresh();
    },
    closed: () => { open = false; turn++; drag = null; release(); show(); },
  };
  function start() { page.open(me); open = true; refresh(); }
  return me;
};
