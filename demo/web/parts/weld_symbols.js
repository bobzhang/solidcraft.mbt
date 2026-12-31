// The welds' symbols on the model: each faces the screen and keeps its size, its arrow on the joint. They are
// drawn as long as the design has them; with the welds open, a symbol and its arrowhead can be dragged.
import { V } from "../view.js";

const FONTS = { proportional: '"IBM Plex Sans",system-ui,sans-serif', monospace: "ui-monospace,Menlo,Consolas,monospace" };
/** Where the elbow sits from the arrow on the screen as long as nobody moved it: right, then up. */
const OUT = 36, UP = 28;
const family = name => FONTS[name] || `${JSON.stringify(name)},${FONTS.proportional}`;
const widths = {};
/** How wide the characters of a font are at a height of one. */
function table(name) {
  if (widths[name]) return widths[name];
  const g = document.createElement("canvas").getContext("2d"), out = {};
  g.font = `100px ${family(name)}`;
  for (let i = 32; i < 383; i++) if (i < 127 || i > 160) { const c = String.fromCharCode(i); out[c] = g.measureText(c).width / 100; }
  for (const c of "⌀≤≥–—‖″′") out[c] = g.measureText(c).width / 100;
  return (widths[name] = out);
}

export default page => {
  let list = [], own = {}, seen = [], held = null, asks = 0;
  const again = page.over(draw);
  async function read() {
    const mine = ++asks;
    let got = { welds: [] };
    if (page.state) try {
      const names = ["proportional", "monospace"], ask = () => page.call("weld_symbols", JSON.stringify(Object.fromEntries(names.map(n => [n, table(n)]))));
      got = await ask();
      const more = got.welds.map(w => w.ink?.font).filter(n => n && !names.includes(n));
      if (more.length) { names.push(...new Set(more)); got = await ask(); }
    } catch { got = { welds: [] }; }
    if (mine !== asks) return;
    list = got.welds; own = got.look || {}; held = null; again();
  }
  function draw(g, w, h, cam) {
    seen = [];
    const ink = getComputedStyle(document.documentElement).getPropertyValue("--text").trim();
    for (const s of list) {
      if (!s.ink || s.hidden || s.deleted || s.suppressed) continue;
      const { lines, fills, letters, font, width, scale, colour } = s.ink, color = colour ? `rgb(${colour.join()})` : ink;
      (s.ties || []).forEach((tie, n) => {
        const now = held?.id === s.id ? { ...tie, ...held.now } : tie, a = cam.toScreen(now.arrow, w, h), e = now.elbow ? cam.toScreen(now.elbow, w, h) : [a[0] + OUT * scale, a[1] - UP * scale];
        if (![...a, ...e].every(Number.isFinite)) return;
        const to = ([x, y]) => [e[0] + x, e[1] - y], box = [Infinity, Infinity, -Infinity, -Infinity], grow = ([x, y], by = 0) => { box[0] = Math.min(box[0], x - by); box[1] = Math.min(box[1], y - by); box[2] = Math.max(box[2], x + by); box[3] = Math.max(box[3], y + by); };
        const path = points => { g.beginPath(); points.forEach((p, i) => { const q = to(p); grow(q); i ? g.lineTo(...q) : g.moveTo(...q); }); };
        g.save(); g.strokeStyle = g.fillStyle = color; g.lineJoin = "round"; g.lineCap = "butt";
        // The line to the joint, with its arrowhead as long as the letters are high.
        const d = [a[0] - e[0], a[1] - e[1]], l = Math.hypot(...d), head = 12 * scale;
        g.lineWidth = width; g.beginPath(); g.moveTo(...e);
        if (l <= head) { g.lineTo(...a); g.stroke(); }
        else {
          const u = [d[0] / l, d[1] / l], b = [a[0] - u[0] * head, a[1] - u[1] * head], k = head * Math.tan(Math.PI / 12);
          g.lineTo(...b); g.stroke(); g.beginPath(); g.moveTo(...a); g.lineTo(b[0] - u[1] * k, b[1] + u[0] * k); g.lineTo(b[0] + u[1] * k, b[1] - u[0] * k); g.closePath(); g.fill();
        }
        for (const m of lines) { path(m.points); if (m.closed) g.closePath(); g.lineWidth = m.width; g.setLineDash(m.dashes ? m.dashes.slice(0, 2) : []); g.lineDashOffset = m.dashes ? m.dashes[2] : 0; g.stroke(); }
        g.setLineDash([]);
        for (const f of fills) { path(f); g.closePath(); g.fill(); }
        g.textAlign = "left"; g.textBaseline = "alphabetic";
        for (const t of letters) { g.font = `${t.height}px ${family(font)}`; const q = to(t.at); g.fillText(t.text, ...q); grow(q); grow([q[0] + g.measureText(t.text).width, q[1] - t.height]); }
        g.restore();
        seen.push({ id: s.id, n, box, a, e, tie, weld: s });
      });
    }
  }
  /** Takes hold of a symbol or of its arrowhead under the pointer. */
  function hold(event, done) {
    const r = page.view.canvas.getBoundingClientRect(), x = event.clientX - r.left, y = event.clientY - r.top, cam = page.view.cam;
    const inside = ({ box: [a, b, c, d] }) => x > a - 3 && x < c + 3 && y > b - 3 && y < d + 3, tip = s => Math.abs(x - s.a[0]) <= 6 && Math.abs(y - s.a[1]) <= 6;
    const slides = s => V.len(V.sub(s.tie.run[1], s.tie.run[0])) > 1e-9, found = seen.findLast(s => tip(s) && slides(s)) || seen.findLast(s => inside(s) || tip(s));
    if (!found) return null;
    const { tie, weld } = found, back = cam.back(), facing = i => Math.abs(V.dot(back, tie.frame[i])), [run] = tie.run;
    const on = (e, at, normal) => { const [o, d] = cam.ray(e[0], e[1], r.width, r.height), k = V.dot(d, normal); return Math.abs(k) > 1e-9 ? V.add(o, V.mul(d, V.dot(V.sub(at, o), normal) / k)) : null; };
    let set, at;
    if (tip(found) && slides(found)) {
      const normal = tie.frame[facing(2) >= facing(1) ? 2 : 1], length = V.len(V.sub(tie.run[1], run)), dir = V.mul(V.sub(tie.run[1], run), 1 / length), t0 = V.dot(V.sub(tie.arrow, run), dir) / length, from = on([x, y], tie.arrow, normal);
      at = tie.arrow;
      set = e => { const p = from && on(e, tie.arrow, normal); if (!p) return; const along = Math.min(1, Math.max(0, t0 + V.dot(V.sub(p, from), dir) / length)), arrow = V.add(run, V.mul(dir, along * length)); held = { id: weld.id, ask: { along }, now: { arrow, ...(tie.elbow ? { elbow: V.add(tie.elbow, V.sub(arrow, tie.arrow)) } : {}) } }; };
    } else {
      const across = [0, 1, 2].reduce((a, b) => (facing(b) > facing(a) ? b : a)), normal = tie.frame[across], plane = V.add(tie.arrow, V.mul(normal, weld.offset?.[across] || 0));
      const elbow = tie.elbow || on(found.e, plane, normal), from = on([x, y], plane, normal);
      if (!elbow || !from) return null;
      at = elbow;
      set = e => { const p = on(e, plane, normal); if (!p) return; const to = V.add(elbow, V.sub(p, from)), off = V.sub(to, tie.arrow); held = { id: weld.id, ask: { offset: tie.frame.map(f => V.dot(off, f)) }, now: { elbow: to } }; };
    }
    return {
      at, move(_, e) { set([e.clientX - r.left, e.clientY - r.top]); again(); },
      drop() { if (held) done({ act: "place", id: weld.id, ...held.ask }); },
      leave() { held = null; again(); },
    };
  }
  return { read, hold, again, of: id => list.find(s => s.id === id), get look() { return own; }, get list() { return list; }, get seen() { return seen; } };
};
