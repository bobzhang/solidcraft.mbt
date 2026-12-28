// Ways to see the design that change nothing in it: a scale bar, slow turning, and the components
// told apart by colour.

export default page => {
  const { el } = page, bar = el("div", { id: "scalebar", hidden: true });
  let ruled = false, turning = 0, last = 0, painted = false;
  bar.setAttribute("role", "img");
  page.view?.canvas.after(bar);

  /** The longest round length, 1, 2 or 5 times a power of ten, that fits: as scale_bar.rs of SolidCraft. */
  function rule(cam) {
    const view = page.view, unit = page.state?.unitSize || 1, high = view.canvas.getBoundingClientRect().height;
    const point = (2 * cam.halfHeight()) / high / unit, room = point * 120 * (1 + 1e-9), ten = Math.floor(Math.log10(room));
    bar.hidden = !(ruled && page.state?.bodies.length && ten >= -6 && ten <= 9);
    if (bar.hidden) return;
    const step = [5, 2, 1].map(m => m * 10 ** ten).find(v => v <= room), text = `${step.toFixed(Math.max(0, -ten))} ${page.state.units}${cam.fov > 0 ? " at the centre" : ""}`;
    bar.replaceChildren(el("span", { textContent: text }), el("i", { style: `width:${step / point}px` }));
    bar.setAttribute("aria-label", `Scale: ${text}`);
    const at = view.canvas.getBoundingClientRect(), all = view.canvas.parentElement.getBoundingClientRect();
    bar.style.left = at.left - all.left + (view.covered?.().left || 0) + 16 + "px";
    bar.style.bottom = all.bottom - at.bottom + 14 + "px";
  }
  function stop() { cancelAnimationFrame(turning); turning = 0; }
  function turn(now) {
    const view = page.view;
    if (view.anim) return stop();
    const box = view.box, about = box ? box.min.map((x, k) => (x + box.max[k]) / 2) : view.cam.target;
    view.cam.orbitAbout(Math.min(0.1, (now - last) / 1000) * 30, 0, about);
    last = now;
    view.redraw(true);
    turning = requestAnimationFrame(turn);
  }
  addEventListener("keydown", stop, true);
  addEventListener("pointerdown", e => { if (turning && !e.target.closest?.("#navbar")) stop(); }, true);
  addEventListener("wheel", stop, { capture: true, passive: true });

  async function paint() {
    const of = page.state;
    try {
      const list = (await page.call("components")).components || [], colors = new Map(list.map(c => [c.id, c.color]));
      if (painted && of === page.state) page.colour(b => colors.get(b.component) || [230, 161, 92]);
    } catch (e) { painted = false; page.colour(null); page.say(e.message); }
  }
  const need = act => () => (page.view ? act() : page.say("This needs the 3D view."));
  return {
    name: "seeing",
    menu: { title: "View", icon: "eye", items: () => [
      ["measure", ruled ? "Hide the scale bar" : "Scale bar", "A line in the view and the length it stands for", need(() => { ruled = !ruled; rule(page.view.cam); })],
      ["turn", "Turn slowly", "The view goes round the design until you click or press a key", need(() => { if (turning) return stop(); last = performance.now(); turning = requestAnimationFrame(turn); })],
      ["components", painted ? "Show the bodies' own colours" : "Colour by component", "Each component in a colour of its own; the design keeps its colours", need(() => { painted = !painted; if (painted) paint(); else page.colour(null); })],
    ] },
    camera: cam => { if (ruled || !bar.hidden) rule(cam); },
    changed: () => { if (painted) paint(); },
  };
};
