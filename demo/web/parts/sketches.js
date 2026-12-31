// The sketches as they lie in the design, drawn among the bodies: which are shown, and their
// colours. The engine's side is demo/engine/sketch_lines.mbt.
export default page => {
  const { el } = page;
  let all = [], asked = 0, also = "", open = false;
  const step = id => page.state.features.find(f => f.id === id), list = () => all.filter(s => step(s.id));
  /** Its part is hidden with everything in it. */
  const away = s => { const own = s.component ? page.state.bodies.filter(b => b.component === s.component) : []; return own.length > 0 && own.every(b => !page.shown(b)); };
  function draw() {
    if (!page.view) return;
    const light = page.view.theme === "light", ink = light ? [38, 74, 128] : [150, 190, 245], soft = light ? [130, 138, 150] : [120, 128, 142];
    page.view.setStill(list().filter(s => s.lines && (s.shown && !away(s) || String(s.id) === also) && String(s.id) !== page.sketchOpen()).flatMap(s => s.lines.map(l => ({ points: l.path, color: String(s.id) === also ? [255, 157, 46] : l.soft ? soft : s.color || ink, width: l.soft ? 1.1 : 1.8, through: String(s.id) === also }))));
  }
  async function read() {
    const mine = ++asked;
    try { const got = await page.call("sketch_lines", also); if (mine !== asked) return; all = got.sketches; } catch { return; }
    draw(); page.browser();
  }
  const look = (what, to) => page.change(what, "sketch_look", JSON.stringify(to)).catch(e => page.say(e.message, true));
  const eye = (some, label) => { const on = some.some(s => s.shown); return el("button", { title: (on ? "Hide " : "Show ") + label, onclick: e => { e.stopPropagation(); look(on ? "Hiding" : "Showing", { ids: some.map(s => s.id), show: !on }); } }, page.icon(on ? "eye" : "eyeoff")); };
  return {
    name: "sketches",
    menu: { title: "View", icon: "eye", items: () => [["eye", "Planes, axes and sketches", "Hide them all, or show them again when none is shown", () => {
      const some = list(), on = some.some(s => s.shown) || page.constructs();
      page.constructs(!on);
      if (some.length) look(on ? "Hiding" : "Showing", { ids: some.map(s => s.id), show: !on });
    }]] },
    changed: () => read(),
    themed: draw,
    /** The step chosen: its sketch is drawn whether it is shown or not. */
    chosen: f => { const id = f?.type === "sketch" ? String(f.id) : ""; if (id === also) return; also = id; read(); },
    /** The step of the shown sketch whose line is under a point of the page, not behind `hit`. */
    at(x, y, hit) {
      const r = page.view.canvas.getBoundingClientRect(), q = [x - r.left, y - r.top];
      let best = null, far = 4;
      const back = page.view.cam.back(), front = p => p[0] * back[0] + p[1] * back[1] + p[2] * back[2], wall = hit ? front(hit) - page.view.cam.halfHeight() * 0.004 : -Infinity;
      for (const s of list()) if (s.lines && s.shown && !away(s)) for (const { path } of s.lines) for (let i = 1; i < path.length; i++) {
        const [a, b] = [path[i - 1], path[i]].map(p => page.view.cam.toScreen(p, r.width, r.height)), d = [b[0] - a[0], b[1] - a[1]], l = d[0] ** 2 + d[1] ** 2, t = l ? Math.min(Math.max(((q[0] - a[0]) * d[0] + (q[1] - a[1]) * d[1]) / l, 0), 1) : 0;
        const e = Math.hypot(a[0] + t * d[0] - q[0], a[1] + t * d[1] - q[1]);
        if (e < far && front(path[i - 1]) + t * (front(path[i]) - front(path[i - 1])) >= wall) { far = e; best = s.id; }
      }
      return best;
    },
    tree: () => {
      const some = list();
      if (!some.length) return [];
      const head = el("div", { className: "row" + (open ? " open" : ""), title: "Sketches", onclick: () => { open = !open; page.browser(); } });
      head.setAttribute("role", "treeitem"); head.setAttribute("aria-expanded", open);
      head.style.paddingLeft = "2px";
      head.append(el("button", { className: "twist", tabIndex: -1 }, page.icon("chevron")), page.icon("sketch"), el("span", { className: "name", textContent: "Sketches" }), el("span", { className: "n", textContent: some.length }), eye(some, "sketches"));
      return [head, ...(open ? some.slice(0, 300).map(s => {
        const row = el("div", { className: "row" + (s.shown ? "" : " off") + (String(s.id) === also ? " on" : ""), title: step(s.id).name, onclick: () => page.pick(page.state.features.findIndex(f => f.id === s.id)) });
        row.setAttribute("role", "treeitem");
        row.style.paddingLeft = "22px";
        row.append(page.icon("sketch"), el("span", { className: "name", textContent: step(s.id).name }), eye([s], step(s.id).name));
        return row;
      }) : [])];
    },
    about: f => {
      const s = f.type === "sketch" && list().find(s => s.id === f.id);
      if (!s) return [];
      const c = s.color || [150, 190, 245], color = el("input", { type: "color", id: "sketch-color", value: "#" + c.map(v => v.toString(16).padStart(2, "0")).join(""), onchange: () => look("Colouring the sketch", { id: s.id, color: [1, 3, 5].map(i => parseInt(color.value.slice(i, i + 2), 16)) }) });
      return [el("div", { className: "acts" }, el("button", { className: "second", textContent: s.shown ? "Hide it in the view" : "Show it in the view", onclick: () => look(s.shown ? "Hiding" : "Showing", { ids: [s.id], show: !s.shown }) })),
        el("div", { className: "paint" }, el("label", { htmlFor: "sketch-color", className: "dim", textContent: "Its lines" }), color, ...(s.color ? [el("button", { className: "second", textContent: "As the others", onclick: () => look("Colouring the sketch", { id: s.id, color: null }) })] : []))];
    },
  };
};
