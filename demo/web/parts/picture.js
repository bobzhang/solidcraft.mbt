// The 3D view as a picture: a PNG file or on the clipboard, in a size of one's own.
const SIZES = { view: "As the view", "1920x1080": "1920 × 1080", "3840x2160": "3840 × 2160", "2048x2048": "2048 × 2048", own: "Another size" };
/** What a picture on the clipboard may have, as in SolidCraft: a side, and in all. */
const SIDE = 4096, ALL = 4194304;

export default page => {
  const { el, view } = page;
  let size = "view", own = [1600, 1200], grid = false, whole = false, why = "", told = "";
  const wanted = () => {
    if (size === "view") { const r = view.canvas.getBoundingClientRect(), k = Math.min(devicePixelRatio || 1, 2); return [Math.round(r.width * k), Math.round(r.height * k)]; }
    return size === "own" ? own : size.split("x").map(Number);
  };
  /** The picture as a PNG. A given size shows what the view shows from its top to its bottom, or all of the design. */
  async function png(most) {
    const [w, h] = wanted(), side = Math.min(8192, view.most());
    if (![w, h].every(n => Number.isInteger(n) && n >= 16 && n <= side)) throw new Error(`Width and height go from 16 to ${side}.`);
    if (most && (w > SIDE || h > SIDE || w * h > ALL)) throw new Error(`On the clipboard a picture has at most ${SIDE} pixels on a side and ${ALL.toLocaleString("en")} in all. Save it as a file instead.`);
    const cam = (view.anim?.to || view.cam).copy(), box = view.bounds(), was = view.style.grid, unit = devicePixelRatio || 1;
    if (whole && box) cam.fit(box, w / h);
    view.style.grid = grid;
    let px;
    try { px = view.picture(w, h, cam, { dpr: Math.max(1, Math.min(4, size === "view" ? Math.min(unit, 2) : h / 900)), clean: true }); } finally { view.style.grid = was; view.redraw(); }
    if (!px) throw new Error("The 3D view can't be drawn now.");
    const c = el("canvas", { width: w, height: h });
    c.getContext("2d").putImageData(new ImageData(new Uint8ClampedArray(px.buffer), w, h), 0, 0);
    const blob = await new Promise(done => c.toBlob(done, "image/png"));
    if (!blob) throw new Error("The browser could not make a picture of that size.");
    return blob;
  }
  const say = (error, text) => { why = error; told = text; page.redraw(); };
  async function save() {
    try { const blob = await png(false), [w, h] = wanted(); page.save(new Uint8Array(await blob.arrayBuffer()), `${page.state.name || "design"}.png`); say("", `Saved: ${w} × ${h} pixels.`); } catch (e) { say(e.message, ""); }
  }
  async function copy() {
    try {
      if (!navigator.clipboard?.write || !window.ClipboardItem) throw new Error("This browser doesn't let a page put pictures on the clipboard. Save it as a file instead.");
      await navigator.clipboard.write([new ClipboardItem({ "image/png": await png(true) })]);
      say("", "The picture is on the clipboard.");
    } catch (e) { say(e.name === "NotAllowedError" ? "The browser did not allow it. Save the picture as a file instead." : e.message, ""); }
  }
  const tick = (textContent, checked, given) => el("label", { style: "display:flex;gap:6px;align-items:center;margin:6px 0" }, el("input", { type: "checkbox", checked, onchange: e => given(e.target.checked) }), el("span", { textContent }));
  const part = {
    name: "picture", through: true,
    exports: () => [["picture", "Picture…", "What the 3D view shows, as a PNG file or on the clipboard", () => (view ? (why = told = "", page.open(part)) : page.say("This needs the 3D view."))]],
    icons: { picture: '<path d="M4 5h16v14H4zM4 16l5-5 4 4 3-3 4 4"/><circle cx="15.500" cy="9" r="1.500"/>' },
    render: () => {
      const s = el("select", { id: "picture-size", onchange: () => { size = s.value; why = told = ""; page.redraw(); } }, ...Object.entries(SIZES).map(([value, textContent]) => el("option", { value, textContent })));
      s.value = size;
      return [
        el("h3", { textContent: "Picture" }),
        el("div", { className: "field" }, el("label", { htmlFor: "picture-size", textContent: "Size" }), s),
        ...(size === "own" ? [page.field("Width", String(own[0]), t => { own = [Number(t), own[1]]; }), page.field("Height", String(own[1]), t => { own = [own[0], Number(t)]; }, "In pixels.")] : []),
        tick("All of the design, not just what the view shows", whole, on => { whole = on; }),
        tick("With the grid", grid, on => { grid = on; }),
        el("div", { className: "end", style: "display:flex;gap:8px;margin-top:10px" }, page.button("Save PNG", save, true), page.button("Copy", copy), page.button("Close", page.close)),
        ...(why ? [el("p", { className: "error", role: "alert", textContent: why })] : told ? [el("p", { role: "status", textContent: told })] : []),
        el("p", { className: "dim", textContent: "Drawn as the 3D view is, with its colours, shading and section. What is selected is not marked in it. This is not SolidCraft's renderer." }),
      ];
    },
  };
  return part;
};
