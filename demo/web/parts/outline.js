// The silhouette of what is shown, and where a point lies beside a body. The engine's side is demo/engine/silhouette.mbt and points.mbt.
const VIEWS = [["front", "The front"], ["back", "The back"], ["left", "The left"], ["right", "The right"], ["top", "Above"], ["bottom", "Below"], ["iso", "A corner"], ["now", "Where you look from"]];
const ROWS = 400, CLASSES = { inside: "Inside the body.", outside: "Outside the body.", on: "On its surface." };
export default page => {
  const { el } = page;
  let kind = "silhouette", view = "front", body = "", place = ["0", "0", "0"], found = null, why = "", turn = 0, on = false;
  const size = () => page.state.unitSize || 1, units = () => page.state.units || "mm", mm = x => page.length(x), near = x => +(+x).toPrecision(4);
  const p = (text, className = "dim") => el("p", { className, textContent: text.replace(/`([^`]*)`/g, "\u201c$1\u201d") });
  const facts = pairs => { const d = el("dl", { className: "facts" }); for (const [k, v] of pairs) d.append(el("dt", { textContent: k }), el("dd", { textContent: v })); return d; };
  const shown = () => page.state.bodies.filter((b, i) => page.view ? page.view.looks[i]?.shown : b.shown).map(b => b.name);
  function question() {
    if (kind === "points") {
      const at = place.map(t => Number(t.trim().replace(",", ".")));
      if (place.some(t => !t.trim()) || !at.every(Number.isFinite)) throw new Error("The place is three numbers.");
      return { command: "points", body, points: [at.map(x => x * size())] };
    }
    const bodies = shown();
    if (!bodies.length) throw new Error("No body is shown.");
    const c = view === "now" && page.view?.cam;
    return { command: "silhouette", bodies, rows: ROWS, ...(c ? { camera: { target: [...c.target], yaw: c.yaw, pitch: c.pitch, distance: c.distance, fov: c.fov || 0 } } : { view }) };
  }
  async function ask() {
    const mine = ++turn;
    found = null; why = "";
    try {
      const answer = await page.call("inspect", JSON.stringify(question()));
      if (mine !== turn || !on) return;
      if (answer.error) why = answer.error; else found = answer;
    } catch (e) { if (mine !== turn) return; why = e.message; }
    page.mark(found?.results ? { spots: [{ at: point(), text: "" }, ...(found.results[0].class === "on" ? [] : [{ at: found.results[0].closest, text: mm(Math.abs(found.results[0].distance_mm)) }])], lines: found.results[0].class === "on" ? [] : [{ body: 0, points: [point(), found.results[0].closest], color: [47, 158, 68], width: 4, over: true }] } : {});
    page.redraw();
  }
  const point = () => place.map(t => Number(t.trim().replace(",", ".")) * size());
  /** The silhouette as a picture. */
  function picture(f) {
    const c = el("canvas", { width: f.width, height: f.height, id: "outline-picture", role: "img" }), g = c.getContext("2d");
    c.setAttribute("aria-label", "The silhouette");
    c.style.cssText = "display:block;width:100%;height:auto;max-height:220px;object-fit:contain;background:#fff;border-radius:4px;margin:8px 0";
    g.fillStyle = "#1f2937";
    f.mask.forEach((row, y) => row.forEach(([a, b]) => g.fillRect(a, y, b - a, 1)));
    return c;
  }
  const select = (id, label, value, all, set) => { const x = el("select", { id, onchange: () => { set(x.value); ask(); } }, ...all.map(([v, t]) => el("option", { value: v, textContent: t }))); x.value = value; return el("div", { className: "field" }, el("label", { htmlFor: id, textContent: label }), x); };
  const me = {
    name: "outline",
    menu: { title: "Inspect", icon: "measure", items: () => (page.state?.bodies.length ? [["measure", "Silhouette", "The outline of what is shown, its size and the area it covers", () => open("silhouette")], ["measure", "Where a point lies", "Inside a body or outside, and how far from its surface", () => open("points")]] : []) },
    changed: opened => { found = null; why = ""; turn++; if (opened || !page.state.bodies.some(b => b.name === body)) body = page.state.bodies[0]?.name || ""; if (on && !opened && page.state.bodies.length) ask(); },
    closed: () => { on = false; turn++; found = null; why = ""; },
    render: () => kind === "points" ? [
      el("h3", { textContent: "Where a point lies" }),
      select("outline-body", "Body", body, page.state.bodies.map(b => [b.name, b.name]), v => { body = v; }),
      ...["X", "Y", "Z"].map((a, k) => el("div", { className: "field" }, el("label", { htmlFor: `outline-at-${k}`, textContent: `${a}, in ${units()}` }), el("input", { type: "text", id: `outline-at-${k}`, value: place[k], spellcheck: false, onchange: e => { place[k] = e.target.value; ask(); } }))),
      ...(found ? [p(CLASSES[found.results[0].class], ""), ...(found.results[0].class === "on" ? [] : [facts([["From the surface", mm(Math.abs(found.results[0].distance_mm))], ["Nearest place", found.results[0].closest.map(x => +(x / size()).toFixed(3)).join(", ") + " " + units()]])])] : []),
      p(why, "bad"), el("div", { className: "end" }, page.button("Close", () => page.close())),
    ] : [
      el("h3", { textContent: "Silhouette" }), p("Of the bodies that are shown."), select("outline-view", "Seen from", view, VIEWS, v => { view = v; }),
      ...(found ? drawn(found) : []),
      p(why, "bad"), el("div", { className: "end" }, page.button("Close", () => page.close())),
    ],
  };
  function drawn(f) {
    const [[x0, y0], [x1, y1]] = f.box_mm, flat = f.projection === "parallel", area = f.mask.reduce((n, row) => n + row.reduce((m, [a, b]) => m + b - a, 0), 0) * f.mm_per_px ** 2;
    return [picture(f), facts([[flat ? "Wide" : "Wide, about", mm(near(x1 - x0))], [flat ? "High" : "High, about", mm(near(y1 - y0))], ["Covers about", page.area(near(area))]]),
      ...(flat ? [] : [p("Seen with perspective, so the sizes are those at the middle of the view.")]), ...(f.perforations_left_out?.length ? [p(`The holes of the perforation of ${f.perforations_left_out.join(", ")} are covered here.`, "warn")] : [])];
  }
  function open(what) { kind = what; page.open(me); on = true; ask(); }
  return me;
};
