// What of the page is shown around the design, what dragging does, and turning the view by an angle.
const TICKS = {
  browser: ["Browser", "The list of components and bodies", true], history: ["History", "The steps of the design, at the bottom", true],
  axes: ["Axes in the corner", "They show how the view is turned; a click looks along one", true], angles: ["Angles under the axes", "How far the view is turned and tilted, in degrees", false],
};
const DRAGS = { "": "Turns the view", pan: "Moves the view", zoom: "Zooms" }, WAYS = { left: "To the left", right: "To the right", up: "Upwards", down: "Downwards", around: "To the other side" };

export default page => {
  const { el, view } = page, main = document.querySelector("main"), readout = el("div", { id: "angles", hidden: true });
  document.querySelector("#axes").after(readout);
  const on = Object.fromEntries(Object.entries(TICKS).map(([k, t]) => [k, t[2]]));
  try { const kept = JSON.parse(page.store.get("shown") || "{}"); for (const k in on) if (typeof kept[k] === "boolean") on[k] = kept[k]; } catch { /* as at first */ }
  let way = "left", by = "90", why = "";
  function apply() {
    main.classList.toggle("nobrowser", !on.browser); main.classList.toggle("noaxes", !on.axes); main.classList.toggle("angled", on.angles && on.axes);
    document.body.classList.toggle("nohistory", !on.history);
    readout.hidden = !on.angles;
    if (view) read(view.cam);
  }
  function read(cam) {
    if (readout.hidden) return;
    const deg = x => { const d = ((x * 180) / Math.PI) % 360, r = Math.round((d > 180 ? d - 360 : d <= -180 ? d + 360 : d) * 10) / 10; return (r || 0).toFixed(1) + "°"; };
    readout.replaceChildren(`Tilt ${deg(cam.pitch)}`, el("br"), `Turn ${deg(cam.yaw)}`, el("br"), cam.fov > 0 ? "Perspective" : "Parallel");
  }
  const free = () => { view.dragging = ""; view.canvas.style.cursor = ""; page.redraw(); };
  function drag(to) { view.dragging = to; view.canvas.style.cursor = { pan: "grab", zoom: "ns-resize" }[to] || ""; page.redraw(); }
  function turn() {
    const d = way === "around" ? 180 : Number(by);
    if (!(d > 0 && d <= 180)) { why = "Give an angle above 0 and up to 180 degrees."; return page.redraw(); }
    why = "";
    const c = (view.anim?.to || view.cam).copy(), a = (d * Math.PI) / 180, top = Math.PI / 2;
    if (way === "up" || way === "down") {
      // Over the top it comes down on the other side, upright.
      const to = c.pitch + (way === "up" ? a : -a), over = Math.abs(to) > top + 1e-9;
      c.pitch = over ? Math.sign(to) * Math.PI - to : to;
      if (over) c.yaw += Math.PI;
    } else c.yaw += way === "right" ? -a : a;
    view.moveTo(c); page.redraw();
  }
  const choose = (id, label, list, value, act) => { const s = el("select", { id, onchange: () => act(s.value) }, ...Object.entries(list).map(([value, textContent]) => el("option", { value, textContent }))); s.value = value; return el("div", { className: "field" }, el("label", { htmlFor: id, textContent: label }), s); };
  const tick = (textContent, title, checked, given) => el("label", { title, style: "display:flex;gap:6px;align-items:center;margin:6px 0" }, el("input", { type: "checkbox", checked, onchange: e => given(e.target.checked) }), el("span", { textContent }));
  const plain = () => !view.style.ao && !view.style.shadow && !!view.coarse;
  const part = {
    name: "shown", through: true, free,
    menu: { title: "View", icon: "eye", items: () => [["shown", "What is shown…", "The Browser, the History, the axes; what dragging does; turning by an angle", () => (view ? page.open(part) : page.say("This needs the 3D view."))]] },
    icons: { shown: '<path d="M4 5h16v14H4zM9 5v14M4 15h16"/>' },
    camera: read,
    render: () => [
      el("h3", { textContent: "What is shown" }),
      ...Object.entries(TICKS).map(([k, [text, title]]) => tick(text, title, on[k], v => { on[k] = v; page.store.set("shown", JSON.stringify(on)); apply(); })),
      tick("Plain drawing, for a slow computer", "No soft shading and no shadow, and fewer pixels on fine screens", plain(), v => { view.coarse = v; if ((view.style.ao || view.style.shadow) === v) document.querySelector("#n-ao").click(); view.redraw(); }),
      el("h3", { textContent: "Moving the view" }),
      choose("shown-drag", "Dragging", DRAGS, view.dragging || "", drag),
      ...(view.dragging ? [el("p", { className: "dim", textContent: "Until you press Esc. Shift-drag and the right button move the view as always." })] : []),
      choose("shown-way", "Turn the view", WAYS, way, to => { way = to; why = ""; page.redraw(); }),
      ...(way === "around" ? [] : [page.field("Degrees", by, t => { by = t; })]),
      el("div", { className: "end", style: "display:flex;gap:8px;margin-top:8px" }, page.button("Turn", turn, true), page.button("Close", page.close)),
      ...(why ? [el("p", { role: "status", textContent: why })] : []),
    ],
  };
  apply();
  return part;
};
