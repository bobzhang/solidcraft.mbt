// The silhouette of what is shown, how it matches a picture, and where a point lies beside a body.
// The engine's side is demo/engine/silhouettes.mbt, pictures.mbt and points.mbt.
const VIEWS = [["front", "The front"], ["back", "The back"], ["left", "The left"], ["right", "The right"], ["top", "Above"], ["bottom", "Below"], ["iso", "A corner"], ["now", "Where you look from"]];
const ROWS = 400, CLASSES = { inside: "Inside the body.", outside: "Outside the body.", on: "On its surface." };
export default page => {
  const { el } = page;
  let kind = "silhouette", view = "front", body = "", place = ["0", "0", "0"], found = null, why = "", turn = 0, on = false;
  let given = null, busy = false; // the picture to compare with: { name, width, height, pixels }
  const how = { fit: "width", whole: false, crop: ["0", "0", "100", "100"] };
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
    if (kind === "compare") {
      const crop = how.crop.map(t => Number(String(t).trim().replace(",", ".")) / 100);
      if (!crop.every(x => Number.isFinite(x) && x >= 0 && x <= 1) || !(crop[2] > 0 && crop[3] > 0)) throw new Error("The part of the picture is given in per cent, from 0 to 100.");
      return { bodies, rows: ROWS, fit: how.fit, whole: how.whole, ...(crop.join() === "0,0,1,1" ? {} : { crop }), ...(c ? { camera: { target: [...c.target], yaw: c.yaw, pitch: c.pitch, distance: c.distance, fov: c.fov || 0 } } : { view }) };
    }
    return { command: "silhouette", bodies, rows: ROWS, ...(c ? { camera: { target: [...c.target], yaw: c.yaw, pitch: c.pitch, distance: c.distance, fov: c.fov || 0 } } : { view }) };
  }
  async function ask() {
    const mine = ++turn;
    found = null; why = "";
    try {
      if (kind === "compare" && !given) return page.redraw();
      busy = kind === "compare";
      if (busy) page.redraw();
      const answer = kind === "compare" ? await page.bytes("compare_picture", [given.pixels], given.width, given.height, JSON.stringify(question())) : await page.call("inspect", JSON.stringify(question()));
      if (mine !== turn || !on) return;
      if (answer.error) why = answer.error; else found = answer;
    } catch (e) { if (mine !== turn) return; why = e.message; } finally { if (mine === turn) busy = false; }
    page.mark(found?.results ? { spots: [{ at: point(), text: "" }, ...(found.results[0].class === "on" ? [] : [{ at: found.results[0].closest, text: mm(Math.abs(found.results[0].distance_mm)) }])], lines: found.results[0].class === "on" ? [] : [{ body: 0, points: [point(), found.results[0].closest], color: [47, 158, 68], width: 4, over: true }] } : {});
    page.redraw();
  }
  const point = () => place.map(t => Number(t.trim().replace(",", ".")) * size());
  /** A picture file as its pixels. */
  function choose() {
    const x = el("input", { type: "file", id: "outline-file", accept: ".png,.jpg,.jpeg,image/png,image/jpeg", hidden: true, onchange: async () => {
      const f = x.files[0]; x.remove();
      if (!f) return;
      given = found = null; why = "";
      try {
        const image = await createImageBitmap(f, { premultiplyAlpha: "none", colorSpaceConversion: "none" }), { width, height } = image;
        if (width * height > 16777216) throw new Error(`The picture is ${width} by ${height} pixels, more than the 16 million this can take.`);
        const c = el("canvas", { width, height }), g = c.getContext("2d", { willReadFrequently: true });
        g.drawImage(image, 0, 0);
        given = { name: f.name, width, height, pixels: new Uint8Array(g.getImageData(0, 0, width, height).data.buffer) };
      } catch (e) { why = /pixels/.test(e.message) ? e.message : "This file can't be read as a picture."; return page.redraw(); }
      ask();
    } });
    document.querySelector("#outline-file")?.remove();
    document.body.append(x);
    x.click();
  }
  /** The outlines over each other. */
  function overlaid({ width, height, rows }) {
    const c = el("canvas", { width, height, id: "outline-overlay", role: "img" }), g = c.getContext("2d");
    c.setAttribute("aria-label", "The bodies in red over the part in the picture in blue");
    c.style.cssText = "display:block;width:100%;height:auto;max-height:260px;object-fit:contain;background:#fafafa;border-radius:4px;margin:8px 0";
    rows.forEach((row, y) => { let x = 0; for (const [n, what] of row) { if (what) { g.fillStyle = what === 2 ? "#eb3c3c" : "#466ee6"; g.fillRect(x, y, n, 1); } x += n; } });
    return c;
  }
  function compared(f) {
    const reach = all => { const x = all.filter(v => v != null); if (!x.length) return "nothing to compare"; const [a, b] = [Math.min(...x), Math.max(...x)], say = v => (Math.abs(v) < f.mm_per_px[0] ? "even" : `${mm(near(Math.abs(v)))} ${v > 0 ? "too far out" : "too short"}`); return say(a) === say(b) ? say(a) : `${say(a)} to ${say(b)}`; };
    return [overlaid(f.overlay), facts([["The same", `${+(f.overlap * 100).toFixed(1)} %`], ["At the top", reach(f.edges.top)], ["At the bottom", reach(f.edges.bottom)], ["At the left", reach(f.edges.left)], ["At the right", reach(f.edges.right)]]),
      ...(Math.abs(f.aspect_mismatch - 1) > 0.01 ? [p(`For its height, the part in the picture is ${+(Math.abs(f.aspect_mismatch - 1) * 100).toFixed(1)} % ${f.aspect_mismatch > 1 ? "wider" : "narrower"} than the bodies.`, "warn")] : []),
      p(`Red: the bodies. Blue: what only the picture has. Holes are not compared. One square is ${mm(near(f.mm_per_px[0]))}.`), ...(f.perforations_left_out?.length ? [p(`The holes of the perforation of ${f.perforations_left_out.join(", ")} are covered here.`, "warn")] : [])];
  }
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
    menu: { title: "Inspect", icon: "measure", items: () => (page.state?.bodies.length ? [["measure", "Silhouette", "The outline of what is shown, its size and the area it covers", () => open("silhouette")], ["measure", "Compare with a picture", "How the outline matches a part in a photo or a drawing", () => open("compare")], ["measure", "Where a point lies", "Inside a body or outside, and how far from its surface", () => open("points")]] : []) },
    changed: opened => { found = null; why = ""; turn++; if (opened || !page.state.bodies.some(b => b.name === body)) body = page.state.bodies[0]?.name || ""; if (on && !opened && page.state.bodies.length) ask(); },
    closed: () => { on = false; turn++; found = null; why = ""; },
    render: () => kind === "points" ? [
      el("h3", { textContent: "Where a point lies" }),
      select("outline-body", "Body", body, page.state.bodies.map(b => [b.name, b.name]), v => { body = v; }),
      ...["X", "Y", "Z"].map((a, k) => el("div", { className: "field" }, el("label", { htmlFor: `outline-at-${k}`, textContent: `${a}, in ${units()}` }), el("input", { type: "text", id: `outline-at-${k}`, value: place[k], spellcheck: false, onchange: e => { place[k] = e.target.value; ask(); } }))),
      ...(found ? [p(CLASSES[found.results[0].class], ""), ...(found.results[0].class === "on" ? [] : [facts([["From the surface", mm(Math.abs(found.results[0].distance_mm))], ["Nearest place", found.results[0].closest.map(x => +(x / size()).toFixed(3)).join(", ") + " " + units()]])])] : []),
      p(why, "bad"), el("div", { className: "end" }, page.button("Close", () => page.close())),
    ] : kind === "compare" ? [
      el("h3", { textContent: "Compare with a picture" }), p("How the outline of the bodies that are shown matches the part in a photo or a drawing, scaled to the same size. The part should stand out from an even background."),
      el("div", { className: "end" }, page.button(given ? "Another picture…" : "Choose a picture…", choose, !given)), ...(given ? [p(`${given.name}, ${given.width} by ${given.height} pixels`)] : []),
      select("outline-view", "Seen from", view, VIEWS, v => { view = v; }), select("outline-fit", "Size taken from", how.fit, [["width", "The width"], ["height", "The height"]], v => { how.fit = v; }),
      ...["From the left, in %", "From the top, in %", "Width used, in %", "Height used, in %"].map((t, k) => el("div", { className: "field" }, el("label", { htmlFor: `outline-crop-${k}`, textContent: t }), el("input", { type: "text", id: `outline-crop-${k}`, value: how.crop[k], spellcheck: false, onchange: e => { how.crop[k] = e.target.value; ask(); } }))),
      el("div", { className: "field" }, el("label", { className: "tick", htmlFor: "outline-whole" }, el("input", { type: "checkbox", id: "outline-whole", checked: how.whole, onchange: e => { how.whole = e.target.checked; ask(); } }), "This piece of the picture is just the part")),
      ...(busy ? [p("Comparing…")] : found ? compared(found) : []),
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
