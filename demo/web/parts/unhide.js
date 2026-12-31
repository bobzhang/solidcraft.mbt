// A hidden body shown again by a click where it is: the nearest under the pointer, and the next one
// with the next click.
export default page => {
  const { el } = page;
  let last = "", on = false;
  const me = {
    name: "unhide",
    menu: { title: "View", icon: "eye", items: () => (page.state?.bodies.some(b => !page.shown(b)) ? [["eye", "Show a hidden body", "Click where it is; the nearest one comes back", () => { last = ""; page.open(me); on = true; }]] : []) },
    mode: () => last,
    click: hit => {
      const found = page.state.bodies.map((b, i) => [b, i]).filter(([b]) => !page.shown(b)).map(([b, i]) => [b, page.view.hit(hit.x, hit.y, i)]).filter(([, p]) => p);
      const back = page.view.cam.back(), near = p => p[0] * back[0] + p[1] * back[1] + p[2] * back[2];
      if (!found.length) last = page.state.bodies.some(b => !page.shown(b)) ? "No hidden body is there." : "No body is hidden any more.";
      else { const [b] = found.reduce((a, b) => (near(b[1]) > near(a[1]) ? b : a)); page.showBody(b.key); last = `${b.name} is shown.`; }
      page.redraw();
    },
    changed: opened => { if (on && opened) page.close(); },
    closed: () => { on = false; },
    render: () => { const n = page.state.bodies.filter(b => !page.shown(b)).length; return [el("h3", { textContent: "Show a hidden body" }), el("p", { textContent: "Click where it is. The nearest one under the pointer comes back." }), el("p", { className: "dim", role: "status", id: "unhide-said", textContent: [last, n ? `${n} ${n === 1 ? "body is" : "bodies are"} hidden.` : last ? "" : "No body is hidden."].filter(Boolean).join(" ") }), el("div", { className: "end" }, page.button("Done", () => page.close(), true))]; },
  };
  return me;
};
