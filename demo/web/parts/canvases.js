// Pictures on planes, to draw over, and on faces, as a label: SolidCraft's canvases and decals.
// The engine's side is demo/engine/canvases.mbt; the view draws them (setPictures).
import { V } from "../view.js";

const MOST = 16 * 2 ** 20, SHARP = 4096, DRAWN = 1024, FILES = ".png,.jpg,.jpeg,.svg,image/png,image/jpeg,image/svg+xml";
const PLANES = [["XY", "Top plane, XY"], ["XZ", "Front plane, XZ"], ["YZ", "Side plane, YZ"]];

/** The file without the note of how the camera was held, which the browser would follow by itself. */
function plain(b) {
  const out = [], word = i => (b[i] << 8) | b[i + 1];
  if (b[0] === 0xff && b[1] === 0xd8) {
    let i = 2;
    out.push(b.subarray(0, 2));
    while (i + 4 <= b.length && b[i] === 0xff && b[i + 1] !== 0xda) { const n = b[i + 1] === 0xff ? 1 : 2 + word(i + 2); if (b[i + 1] !== 0xe1) out.push(b.subarray(i, i + n)); i += n; }
    out.push(b.subarray(i));
    return new Blob(out, { type: "image/jpeg" });
  }
  let i = 8;
  out.push(b.subarray(0, 8));
  while (i + 12 <= b.length) { const n = 12 + word(i) * 65536 + word(i + 2); if (String.fromCharCode(...b.subarray(i + 4, i + 8)) !== "eXIf") out.push(b.subarray(i, i + n)); i += n; }
  return new Blob(out, { type: "image/png" });
}
/** The picture as the view takes it, no finer than it can show. Raises for one that can't be read. */
async function read(bytes) {
  let image;
  try { image = await createImageBitmap(plain(bytes), { premultiplyAlpha: "none" }); } catch { throw new Error("This picture can't be read: the file is damaged, or no picture."); }
  const k = SHARP / Math.max(image.width, image.height);
  if (k >= 1) return image;
  const small = await createImageBitmap(image, { premultiplyAlpha: "none", resizeWidth: Math.max(1, Math.round(image.width * k)), resizeHeight: Math.max(1, Math.round(image.height * k)), resizeQuality: "high" });
  image.close();
  return small;
}
/** An SVG drawn into a PNG, its longest side DRAWN pixels, as SolidCraft does. */
async function drawn(bytes) {
  const text = new TextDecoder().decode(bytes), doc = new DOMParser().parseFromString(text, "image/svg+xml"), svg = doc.documentElement;
  const bad = () => new Error("This SVG can't be read.");
  if (svg.localName !== "svg") throw bad();
  const box = svg.getAttribute("viewBox")?.trim().split(/[\s,]+/).map(Number), side = name => { const t = svg.getAttribute(name); return t && !t.endsWith("%") ? parseFloat(t) : NaN; };
  const [w, h] = [side("width") || box?.[2], side("height") || box?.[3]];
  if (!(w > 0 && h > 0)) throw new Error("This SVG doesn't say how large it is: it needs a width and a height, or a viewBox.");
  if (!box) svg.setAttribute("viewBox", `0 0 ${w} ${h}`);
  const k = DRAWN / Math.max(w, h), size = [w, h].map(x => Math.max(1, Math.round(x * k)));
  svg.setAttribute("width", size[0]); svg.setAttribute("height", size[1]);
  const url = URL.createObjectURL(new Blob([new XMLSerializer().serializeToString(doc)], { type: "image/svg+xml" })), image = new Image();
  try {
    await new Promise((done, not) => { image.onload = done; image.onerror = () => not(bad()); image.src = url; });
    const c = Object.assign(document.createElement("canvas"), { width: size[0], height: size[1] });
    c.getContext("2d").drawImage(image, 0, 0, ...size);
    return new Uint8Array(await (await new Promise(done => c.toBlob(done, "image/png"))).arrayBuffer());
  } finally { URL.revokeObjectURL(url); }
}

export default page => {
  const { el } = page;
  let list = [], images = new Map(), broken = new Map(), chosen = null, open = false, why = "", told = "";
  // Where the next one goes; `two`: what two clicks are for, with the points so far.
  let on = "XY", face = null, offset = "", wide = "", two = null, far = "", way = "0", asking = 0, before = null; // `before`: those there were when one is being added
  const size = () => page.state?.unitSize || 1, units = () => page.state?.units || "mm";
  const one = () => list.find(c => c.id === chosen);
  const number = (text, least = -Infinity) => { const x = Number(String(text).trim().replace(",", ".").replace(new RegExp(` *(${units()}|deg|°|%)$`), "")); if (String(text).trim() === "" || !Number.isFinite(x) || x < least) throw new Error(`"${text}" is not a number that fits here.`); return x; };
  const shown = x => +(x / size()).toFixed(4);

  /** Give the view what is to be seen. */
  function show() {
    page.view?.setPictures(list.filter(c => c.visible && images.get(c.key)).map(c => ({ image: images.get(c.key), quads: c.quads, opacity: c.opacity, turned: c.orientation })));
    lines();
  }
  async function refresh() {
    const mine = ++asking;
    let now = [];
    try { now = page.state ? await page.call("canvases") : []; if (now.error) { why = now.error; now = []; } } catch (e) { why = e.message; }
    if (mine !== asking) return;
    // An old plain design has its pictures under no name: they go by their id.
    for (const c of now) c.key = c.picture || "id " + c.id;
    list = now;
    const added = before && list.find(c => !before.has(c.id));
    if (added) { chosen = added.id; before = null; }
    if (chosen && !one()) { chosen = null; two = null; }
    for (const c of list) if (!images.has(c.key) && !broken.has(c.key)) {
      try { images.set(c.key, await read(await page.taken("canvas_picture", c.id))); } catch (e) { broken.set(c.key, e.message); }
      if (mine !== asking) return;
    }
    show();
    for (const [key, image] of images) if (!list.some(c => c.key === key)) { images.delete(key); image.close(); }
    if (open) page.redraw();
  }
  /** The chosen one's outline, and the line of two clicks. */
  function lines() {
    if (!open) return;
    const c = one(), out = (c?.quads || []).map(q => ({ points: [...q, q[0]], color: [0, 127, 255], width: 2, over: true }));
    if (c?.plane && two?.at.length) { const [a, b] = two.at.map(p => world(c, p)); out.push(...[a, b].filter(Boolean).flatMap(p => cross(c, p)), ...(b ? [{ points: [a, b], color: [224, 49, 49], width: 2, over: true }] : [])); }
    page.mark({ lines: out });
  }
  const world = (c, [x, y]) => V.add(c.plane.origin, V.add(V.mul(c.plane.x, x), V.mul(c.plane.y, y)));
  const cross = (c, p) => { const k = c.width * 0.012; return [c.plane.x, c.plane.y].map(d => ({ points: [V.sub(p, V.mul(d, k)), V.add(p, V.mul(d, k))], color: [224, 49, 49], width: 2, over: true })); };

  async function act(what, change, file) {
    why = told = "";
    try { await (file ? page.changeWith(what, "canvas_do", [file], JSON.stringify(change)) : page.change(what, "canvas_do", 0, JSON.stringify(change))); return true; } catch (e) { why = e.message; page.redraw(); return false; }
  }
  const edit = (what, change) => act(what, { do: "edit", canvas: chosen, ...change });

  async function add(file) {
    why = told = "";
    try {
      const mb = n => (n / 2 ** 20).toFixed(1) + " MB";
      if (file.size > MOST) throw new Error(`The picture is too large (${mb(file.size)}; at most ${mb(MOST)}). Save it at a lower quality or resolution first.`);
      let bytes = new Uint8Array(await file.arrayBuffer());
      const start = new TextDecoder().decode(bytes.subarray(0, 512));
      if (!(bytes[0] === 0x89 && bytes[1] === 0x50) && !(bytes[0] === 0xff && bytes[1] === 0xd8)) { if (/\.svg$/i.test(file.name) || /<svg|<\?xml/.test(start)) bytes = await drawn(bytes); else throw new Error("Only PNG, JPEG and SVG pictures can be put on a plane."); }
      (await read(bytes)).close();
      const onFace = on === "face" || on === "decal", width = wide === "" ? 100 : number(wide, 1e-6) * size();
      if (onFace && !face) throw new Error("Click the flat face it goes on first.");
      const at = onFace ? { face, decal: on === "decal" } : on.startsWith("c") ? { construct: +on.slice(1) } : { plane: on };
      before = new Set(list.map(c => c.id));
      if (!await act("Putting the picture there", { do: "insert", ...at, width, ...(offset && on !== "decal" ? { offset } : {}) }, bytes)) { before = null; return; }
      await refresh();
      told = "It is saved inside the design.";
    } catch (e) { why = e.message; }
    page.redraw();
  }
  function choose() {
    const x = el("input", { type: "file", id: "canvases-file", accept: FILES, hidden: true, onchange: () => { const f = x.files[0]; x.remove(); if (f) add(f); } });
    document.querySelector("#canvases-file")?.remove();
    document.body.append(x);
    x.click();
  }
  /** Where the pointer is on the chosen picture's plane. */
  function spot(hit) {
    const c = one(), r = page.view.canvas.getBoundingClientRect(), [o, d] = page.view.cam.ray(hit.x - r.left, hit.y - r.top, r.width, r.height), n = V.cross(c.plane.x, c.plane.y), k = V.dot(d, n);
    if (Math.abs(k) < 1e-3) return null;
    const p = V.sub(V.add(o, V.mul(d, V.dot(V.sub(c.plane.origin, o), n) / k)), c.plane.origin);
    return [V.dot(p, c.plane.x), V.dot(p, c.plane.y)];
  }

  const b = (text, act, title = "", off = false) => Object.assign(page.button(text, act), { title, disabled: off });
  const row = (...inner) => el("div", { className: "acts" }, ...inner);
  const dim = textContent => el("p", { className: "dim", textContent });
  const tick = (id, label, checked, given, off = false) => el("label", { className: "tick", htmlFor: id }, el("input", { type: "checkbox", id, checked, disabled: off, onchange: e => given(e.target.checked) }), label);
  const box = (id, label, value, given, off = false) => el("div", { className: "field" }, el("label", { htmlFor: id, textContent: label }), el("input", { type: "text", id, value, spellcheck: false, disabled: off, onchange: e => { try { given(e.target.value.trim()); } catch (x) { why = x.message; page.redraw(); } } }));
  const oneOf = (id, label, value, from, given) => el("div", { className: "field" }, el("label", { htmlFor: id, textContent: label }), el("select", { id, onchange: e => given(e.target.value) }, ...from.map(([v, textContent]) => el("option", { value: v, textContent, selected: v === value }))));

  function place() {
    const planes = (page.state?.constructions || []).filter(c => c.kind === "plane").map(c => ["c" + c.id, page.state.features.find(f => String(f.id) === String(c.id))?.name || "Plane"]);
    return [
      oneOf("canvases-on", "On", on, [...PLANES, ...planes, ["face", "A flat face, to draw over"], ["decal", "A flat face, as a label (decal)"]], v => { on = v; page.redraw(); }),
      ...(on === "face" || on === "decal" ? [dim(face ? "Its middle goes where you clicked the face." : "Click the flat face now.")] : []),
      ...(on === "decal" ? [] : [box("canvases-offset", `At this distance from it, in ${units()}`, offset, v => { offset = v; })]),
      box("canvases-wide", `Width, in ${units()}`, wide === "" ? shown(100) : wide, v => { number(v, 1e-6); wide = v; }),
      row(b("Choose the picture…", choose, "A PNG, JPEG or SVG file of this computer")),
      dim("PNG, JPEG or SVG, up to 16 MB. The picture is saved inside the design and stays in this browser."),
    ];
  }
  function clicks(c) {
    const n = two.at.length, sizing = two.for === "size";
    return [
      el("p", { id: "canvases-clicks", role: "status", textContent: n === 0 ? "Click the first point on the picture." : n === 1 ? "Click the second point." : sizing ? "How far apart are the two points in truth?" : "Which way should the line between them run?" }),
      ...(n < 2 ? [] : sizing ? [box("canvases-far", `Distance, in ${units()}`, far, v => { number(v, 1e-9); far = v; })] : [oneOf("canvases-way", "Direction", way, [["0", "Level"], ["90", "Upright"]], v => { way = v; })]),
      row(...(n < 2 ? [] : [b(sizing ? "Set the size" : "Turn it", async () => {
        const [a, z] = two.at;
        try { const change = sizing ? { do: "calibrate", distance: number(far, 1e-9) * size() } : { do: "straighten", angle: +way }; if (await act(sizing ? "Setting the size" : "Turning the picture", { ...change, canvas: c.id, a, b: z })) { two = null; lines(); } } catch (e) { why = e.message; }
        page.redraw();
      })]), b("Never mind", () => { two = null; lines(); page.redraw(); })),
    ];
  }
  function details(c) {
    const fixed = c.locked || !!c.sketch, id = "canvases-of-", feature = c.sketch && page.state.features.find(f => String(f.id) === c.sketch);
    const slide = el("input", { type: "range", id: id + "opacity", min: 0, max: 100, step: 1, value: Math.round(c.opacity * 100), style: "width:100%", title: "How much of what is behind it shows through", oninput: () => { c.opacity = slide.value / 100; show(); }, onchange: () => edit("Changing the picture", { opacity: slide.value / 100 }) });
    const begin = what => () => { two = { for: what, at: [] }; why = told = ""; page.view.square(V.cross(c.plane.x, c.plane.y)); page.redraw(); };
    if (two) return [el("h4", { textContent: c.name }), ...clicks(c)];
    return [
      el("h4", { textContent: c.name }),
      ...(broken.has(c.key) ? [el("p", { className: "bad", textContent: broken.get(c.key) })] : []), ...(c.trouble ? [el("p", { className: "bad", textContent: c.trouble })] : []),
      ...(c.sketch ? [dim(`Its corners follow the sketch ${feature?.name || ""}: change its place and size there.`), ...(c.locked ? [] : [row(b("Let go of the sketch", () => edit("Letting it go", { anchor: null }), "It stays where its own numbers put it"))])] : []),
      box(id + "name", "Name", c.name, v => v && edit("Naming the picture", { name: v })),
      box(id + "width", `Width, in ${units()}`, shown(c.width), v => edit("Changing the size", { width: number(v, 1e-6) * size() }), fixed),
      box(id + "height", `Height, in ${units()}`, shown(c.height), v => edit("Changing the size", { height: number(v, 1e-6) * size() }), fixed),
      ...(c.stretched && !fixed ? [row(b("Its own shape", () => edit("Changing the size", { height: null }), "The height follows the width again"))] : []),
      box(id + "x", `Middle, across, in ${units()}`, shown(c.center[0]), v => edit("Moving the picture", { center: [number(v) * size(), c.center[1]] }), fixed),
      box(id + "y", `Middle, up, in ${units()}`, shown(c.center[1]), v => edit("Moving the picture", { center: [c.center[0], number(v) * size()] }), fixed),
      box(id + "angle", "Turned, in degrees", +c.angle.toFixed(4), v => edit("Turning the picture", { angle: number(v) }), fixed),
      el("label", { htmlFor: id + "opacity", textContent: "How solid it looks" }), slide,
      tick(id + "flip", "Mirrored", c.flip, flip => edit("Mirroring the picture", { flip }), c.locked), tick(id + "lock", "Locked: it stays as it is", c.locked, locked => edit(locked ? "Locking the picture" : "Unlocking the picture", { locked })),
      row(b("Size by two points", begin("size"), "Click two points of the picture and say how far apart they are", fixed || !c.plane), b("Straighten", begin("way"), "Click two points on a line that should be level or upright", fixed || !c.plane)),
      row(b("Look at it", () => page.view.square(V.cross(c.plane.x, c.plane.y), V.mul(V.add(c.quads[0][0], c.quads[0][2]), 0.5)), "Square on, to draw over it", !c.quads.length), b("Delete", () => act("Deleting the picture", { do: "delete", canvas: c.id }), "Undo brings it back", c.locked)),
    ];
  }
  const me = {
    name: "canvases",
    icons: { photo: '<rect x="3" y="5" width="18" height="14" rx="2"/><circle cx="8.5" cy="10" r="1.6"/><path d="M4 18l6-5 4 3 3-2.5 4 3.5"/>' },
    menu: { title: "View", icon: "eye", items: () => [["photo", "Pictures on planes", "A photo or a plan to draw over, or a label on a face", () => page.open(me)]] },
    changed: opened => {
      if (opened) { page.view?.setPictures([]); for (const i of images.values()) i.close(); images = new Map(); broken = new Map(); list = []; chosen = null; two = null; face = null; why = told = ""; }
      if (on.startsWith("c") && !(page.state?.constructions || []).some(c => "c" + c.id === on)) on = "XY";
      refresh();
    },
    closed: () => { open = false; two = null; },
    click: hit => {
      if (two && one() && two.at.length < 2) { const p = spot(hit); if (p) two.at.push(p); else why = "The picture is seen from its edge here: turn the view."; lines(); return page.redraw(); }
      if ((on === "face" || on === "decal") && hit.body != null) {
        if (hit.face == null || !page.view.flat(hit.body, hit.face)) { why = "That face isn't flat."; return page.redraw(); }
        face = { body: page.state.bodies[hit.body].key, face: hit.face, point: hit.point }; why = "";
        page.redraw();
      }
    },
    back: () => { if (!two) return false; two = null; lines(); page.redraw(); return true; },
    render: () => {
      if (!open) { open = true; lines(); }
      const c = one();
      return [
        el("h3", { textContent: "Pictures on planes" }),
        ...(list.length ? [el("ul", { className: "list" }, ...list.map(p => el("li", { className: p.id === chosen ? "on" : "" },
          el("button", { className: "link", textContent: p.name, title: "Its size, place and look", ariaPressed: String(p.id === chosen), onclick: () => { chosen = p.id === chosen ? null : p.id; two = null; why = told = ""; lines(); page.redraw(); } }),
          el("span", { className: "dim", textContent: (p.decal ? " · on a face" : "") + (broken.has(p.key) ? " · can't be read" : p.trouble ? " · look here" : "") }),
          row(b(p.visible ? "Hide" : "Show", () => act(p.visible ? "Hiding the picture" : "Showing the picture", { do: "edit", canvas: p.id, visible: !p.visible }))))))] : []),
        ...(c ? details(c) : []),
        ...(two ? [] : [el("details", { id: "canvases-new", open: !c }, el("summary", { textContent: list.length ? "Another picture" : "A new picture" }), ...place())]),
        ...(told ? [el("p", { role: "status", textContent: told })] : []), el("p", { className: "bad", id: "canvases-why", role: "alert", textContent: why }),
        el("div", { className: "end" }, b("Close", () => page.close())),
      ];
    },
  };
  return me;
};
