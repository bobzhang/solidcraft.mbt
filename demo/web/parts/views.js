// Several views of one design beside each other, as SolidCraft's "Show Views Together". One of them
// is the 3D view itself, where all tools work; the others are pictures of the same scene from
// cameras of their own. The pointer in one of those makes it the 3D view.
const LAYOUTS = { single: ["One view", 1], side_by_side: ["Side by side", 2], stacked: ["One above the other", 2], large_and_two: ["A large one and two", 3], grid: ["Four in a grid", 4] };
const LINKS = { off: "Each on its own", orientation: "They turn together", zoom: "They zoom together", both: "They turn and zoom together" };
const SIDES = ["Home", "Top", "Front", "Right", "Back", "Left", "Bottom"], MOST = 12, GAP = 6;

export default page => {
  const { el, view } = page, main = document.querySelector("main"), before = document.querySelector("#cover");
  let layout = "single", link = "off", active = 0, share = [0.5, 0.5], area = null, numbers = 0;
  const closed = [];
  const bars = [0, 1].map(k => {
    const bar = el("div", { className: "divider", hidden: true, tabIndex: 0, title: "Drag to give one side more room; double-click for equal sizes" });
    bar.setAttribute("role", "separator"); bar.setAttribute("aria-orientation", k ? "horizontal" : "vertical"); bar.setAttribute("aria-label", k ? "Between the upper and the lower views" : "Between the left and the right views");
    const to = v => { share[k] = Math.min(0.85, Math.max(0.15, v)); place(); };
    bar.onpointerdown = e => { bar.setPointerCapture(e.pointerId); e.preventDefault(); bar.focus(); };
    bar.onpointermove = e => { if (bar.hasPointerCapture(e.pointerId)) { const r = main.getBoundingClientRect(); to(k ? (e.clientY - r.top - area.y) / area.h : (e.clientX - r.left - area.x) / area.w); } };
    bar.ondblclick = () => equal();
    bar.onkeydown = e => { const d = { ArrowLeft: -0.02, ArrowUp: -0.02, ArrowRight: 0.02, ArrowDown: 0.02 }[e.key]; if (d) { e.preventDefault(); e.stopPropagation(); to(share[k] + d); } };
    before?.before(bar);
    return bar;
  });
  const make = (name, cam) => {
    const v = { name, cam, no: ++numbers, canvas: el("canvas", { className: "other", hidden: true }), label: el("button", { className: "viewname", hidden: true, onclick: () => activate(views.indexOf(v)) }) };
    v.canvas.addEventListener("contextmenu", e => e.preventDefault());
    v.canvas.addEventListener("pointerdown", e => hand(v, e));
    v.canvas.addEventListener("wheel", e => { e.preventDefault(); hand(v, e); }, { passive: false });
    before?.before(v.canvas, v.label);
    return v;
  };
  const views = [make("", null)];
  const side = (v, cam = views[active] === v ? now() : v.cam) => SIDES.find(s => { const c = cam.copy(); c.setView(s.toLowerCase()); return Math.abs(Math.sin((c.yaw - cam.yaw) / 2)) < 1e-4 && Math.abs(c.pitch - cam.pitch) < 1e-3; });
  /** Its own name, or the side it looks from while no view before it does, or its number. */
  const called = v => { const s = v.name ? "" : side(v); return v.name || (s && !views.slice(0, views.indexOf(v)).some(o => !o.name && side(o) === s) ? s : `View ${v.no}`); };
  const drop = v => { v.canvas.remove(); v.label.remove(); };
  /** The places in the list of the views shown together: from the first, but the active one is always among them. */
  function shown() {
    const n = Math.min(LAYOUTS[layout][1], views.length), list = [...Array(n).keys()];
    if (!list.includes(active)) list[n - 1] = active;
    return list;
  }
  const now = () => (view.anim?.to || view.cam).copy();
  const cameraOf = i => (i === active ? now() : views[i].cam);
  function fresh(side) { const c = now(); c.setView(side.toLowerCase()); return c; }
  const free = () => SIDES.find(s => !views.some(v => called(v) === s)) || "Home";
  /** A name no other view has. */
  function named(want) { let name = want, n = 2; while (views.some(v => called(v) === name)) name = `${want} ${n++}`; return name; }
  function add(name, cam, at = views.length) { const v = make(name && named(name), cam); views.splice(at, 0, v); if (active >= at) active++; return v; }

  /** What the pointer does in another view, it does in the 3D view, once that is there. */
  function hand(v, e) {
    activate(views.indexOf(v));
    if (!document.querySelector("#ink").classList.contains("on")) view.canvas.dispatchEvent(new e.constructor(e.type, e));
  }
  function activate(i) {
    if (i === active || !views[i]) return;
    views[active].cam = now();
    active = i;
    view.anim = null;
    view.cam = views[i].cam;
    place();
    view.now();
    page.redraw();
  }
  function set(to) {
    layout = to;
    view.behind = false;
    // As many views as there are places: the usual sides that no view has yet.
    while (views.length < LAYOUTS[layout][1]) add("", fitted(fresh(free())));
    place(); linked(true); fitAll();
    page.redraw();
  }
  function equal() { share = [0.5, 0.5]; place(); }
  const fitted = (cam, w = 1, h = 1) => { const c = cam.copy(), box = view.bounds(); if (box) c.fit(box, w / h); return c; };
  function fitAll() {
    for (const i of shown()) if (i !== active) { const r = views[i].rect || { w: 1, h: 1 }; views[i].cam = fitted(views[i].cam, r.w, r.h); }
    view.fit(null, 0);
  }
  function close(i) {
    if (views.length < 2) return;
    if (i === active) activate(i ? i - 1 : 1);
    const [v] = views.splice(i, 1);
    if (active > i) active--;
    closed.push({ name: v.name, cam: v.cam }); if (closed.length > MOST) closed.shift();
    drop(v);
    if (views.length < LAYOUTS[layout][1]) layout = { 1: "single", 2: layout === "stacked" ? "stacked" : "side_by_side", 3: "large_and_two" }[views.length];
    place(); page.redraw();
  }

  // ---- where they stand

  function cells(n) {
    const { x, y, w, h } = area, [sx, sy] = share, left = Math.round((w - GAP) * sx), top = Math.round((h - GAP) * sy), right = w - GAP - left, low = h - GAP - top, R = (x, y, w, h) => ({ x, y, w, h });
    if (n < 2) return [R(x, y, w, h)];
    if (layout === "stacked") return [R(x, y, w, top), R(x, y + top + GAP, w, low)];
    if (n === 2) return [R(x, y, left, h), R(x + left + GAP, y, right, h)];
    if (n === 3) return [R(x, y, left, h), R(x + left + GAP, y, right, top), R(x + left + GAP, y + top + GAP, right, low)];
    return [R(x, y, left, top), R(x + left + GAP, y, right, top), R(x, y + top + GAP, left, low), R(x + left + GAP, y + top + GAP, right, low)];
  }
  function place() {
    if (!view) return;
    const list = shown(), many = list.length > 1, all = main.getBoundingClientRect();
    view.tiled = many;
    main.classList.toggle("tiled", many);
    const put = (node, r) => Object.assign(node.style, { left: r.x + "px", top: r.y + "px", width: r.w + "px", height: r.h + "px" });
    if (many) {
      // Between the panels, where there is room for that; a folded one covers next to nothing.
      const of = id => { const n = document.querySelector(id), r = n.getBoundingClientRect(); return n.hidden || !r.width || r.height < all.height * 0.3 ? null : r; };
      const l = all.width > 820 && of("#browser"), r = all.width > 820 && of("#side"), x = l ? l.right - all.left + 8 : 0;
      area = { x, y: 0, w: Math.max(120, (r ? r.left - all.left - 8 : all.width) - x), h: all.height };
      const where = cells(list.length);
      list.forEach((i, k) => { views[i].rect = where[k]; });
    }
    for (const [i, v] of views.entries()) {
      const on = many && list.includes(i);
      v.canvas.hidden = !on || i === active; v.label.hidden = !on;
      v.label.textContent = called(v); v.label.title = i === active ? "The view where the tools work" : "Work in this view"; v.label.setAttribute("aria-pressed", i === active);
      v.canvas.setAttribute("aria-label", `${called(v)}: another view of the design`);
      if (on) { put(v.canvas, v.rect); Object.assign(v.label.style, { left: v.rect.x + 8 + "px", top: v.rect.y + 8 + "px" }); }
    }
    const r = many ? views[active].rect : null;
    for (const [k, value] of [["--vl", r && r.x + "px"], ["--vt", r && r.y + "px"], ["--vw", r && r.w + "px"], ["--vh", r && r.h + "px"]]) r ? main.style.setProperty(k, value) : main.style.removeProperty(k);
    const n = list.length, up = many && layout !== "stacked", over = many && (n > 2 || layout === "stacked");
    bars[0].hidden = !up; bars[1].hidden = !over;
    if (many) {
      const { x, y, w, h } = area, left = Math.round((w - GAP) * share[0]), top = Math.round((h - GAP) * share[1]);
      put(bars[0], { x: x + left, y, w: GAP, h });
      put(bars[1], n === 3 ? { x: x + left + GAP, y: y + top, w: w - left - GAP, h: GAP } : { x, y: y + top, w, h: GAP });
    }
    view.others = list.filter(i => i !== active).map(i => views[i]);
    view.redraw();
  }
  /** Cameras that go together: how the active one is turned, how large it shows things, or both. */
  function linked(all) {
    if (link === "off" || !view?.others.length) return;
    const c = view.cam;
    for (const v of view.others) {
      if (link !== "zoom") Object.assign(v.cam, { yaw: c.yaw, pitch: c.pitch });
      if (link !== "orientation") v.cam.distance *= c.halfHeight() / v.cam.halfHeight();
    }
  }
  if (view) {
    view.others = [];
    view.onTurn = () => linked();
    view.together = () => link !== "off";
    view.onBehind = () => { if (document.querySelector("#views-list")) page.redraw(); };
    view.settled = () => { if (view.tiled) for (const v of views) { const t = called(v); if (v.label.textContent !== t) { v.label.textContent = t; } } };
    const seen = new ResizeObserver(() => { if (view.tiled) place(); });
    for (const id of ["main", "#browser", "#side"]) seen.observe(document.querySelector(id));
  }

  // ---- the panel

  const pick = (label, list, value, act) => {
    const id = "views-" + label.toLowerCase().replace(/\W+/g, "-"), s = el("select", { id, onchange: () => act(s.value) }, ...Object.entries(list).map(([value, t]) => el("option", { value, textContent: Array.isArray(t) ? t[0] : t })));
    s.value = value;
    return el("div", { className: "field" }, el("label", { htmlFor: id, textContent: label }), s);
  };
  const small = (textContent, title, onclick, disabled = false) => el("button", { className: "second", textContent, title, onclick, disabled });
  const panel = {
    name: "views", through: true, cameras: () => views.filter((_, i) => i !== active).map(v => v.cam),
    menu: { title: "View", icon: "eye", items: () => [["views", "Views beside each other…", "Two, three or four views of the design at once, each with its own camera", () => (view ? page.open(panel) : page.say("This needs the 3D view."))]] },
    icons: { views: '<path d="M4 5h16v14H4zM12 5v14M12 12h8"/>' },
    render: () => {
      const on = shown();
      return [
        el("h3", { textContent: "Views" }),
        pick("Show", LAYOUTS, layout, set),
        pick("Cameras", LINKS, link, to => { link = to; view.behind = false; linked(); view.redraw(); page.redraw(); }),
        ...(view.behind && link !== "off" && on.length > 1 ? [el("p", { id: "views-behind", className: "warn", role: "status", textContent: "Turning all views at once is too slow here: the others follow when you let go. Choose the cameras again to try once more." })] : []),
        el("ul", { className: "list", id: "views-list" }, ...views.map((v, i) => {
          const name = el("input", { type: "text", value: called(v), maxLength: 64, title: "Its name", onchange: () => { const t = name.value.trim(); if (t !== called(v)) { v.name = t; if (t) { v.name = ""; const others = views.filter(o => o !== v).map(o => called(o)); let n = 2, own = t; while (others.includes(own)) own = `${t} ${n++}`; v.name = own; } place(); } name.value = called(v); } });
          name.setAttribute("aria-label", `Name of view ${i + 1}`);
          return el("li", { style: "display:flex;gap:4px;align-items:center;flex-wrap:wrap" + (i === active ? ";font-weight:600" : "") }, name,
            small(i === active ? "Here" : on.includes(i) ? "Work here" : "Show", i === active ? "The view where the tools work" : "Make this the view where the tools work", () => activate(i), i === active),
            small("↑", "Earlier in the list", () => { const [x] = views.splice(i, 1); views.splice(i - 1, 0, x); active = active === i ? i - 1 : active === i - 1 ? i : active; place(); page.redraw(); }, !i),
            small("Copy", "Another view that looks from the same place", () => { add(v.name, cameraOf(i).copy(), i + 1); activate(i + 1); place(); page.redraw(); }, views.length >= MOST),
            small("Close", "Close this view", () => close(i), views.length < 2));
        })),
        el("div", { className: "end", style: "display:flex;gap:8px;flex-wrap:wrap;margin-top:8px" },
          small("Another view", "A new view of the design", () => { add("", fitted(fresh(free()))); if (layout === "single") set("side_by_side"); else activate(views.length - 1); }, views.length >= MOST),
          small("Bring back", "The view that was closed last", () => { const v = closed.pop(); add(v.name, v.cam); activate(views.length - 1); }, !closed.length),
          small("Fit all", "Show all of the design in every view", fitAll),
          small("Close others", "Close all views but the one where the tools work", () => { const keep = views[active]; for (const v of [...views]) if (v !== keep) close(views.indexOf(v)); }, views.length < 2),
          small("Equal sizes", "Give all views the same room", equal, on.length < 2),
          small("Close", "Leave this panel; the views stay", () => page.close())),
        el("p", { className: "dim", textContent: "Click in a view to work in it. The section, the grid and the shading are the same in all of them. Views are not kept in the design: “Named views” does that." }),
      ];
    },
    // Another file: its own size, seen from where each view looks.
    changed: opened => { if (opened && view?.tiled) fitAll(); },
    layout: () => ({ layout, link, active, views: views.map((v, i) => ({ name: called(v), cam: cameraOf(i) })) }),
  };
  return panel;
};
