// What is picked on the net of a Form: points "v12", edges "e3-7" (the lower point first) and faces "f5",
// how they hang together, and which one the pointer is on.
import { V } from "../camera.js";

export const edgeKey = (a, b) => (a < b ? `e${a}-${b}` : `e${b}-${a}`);
export const numbers = key => key.slice(1).split("-").map(Number);
const sides = face => face.map((a, i) => [a, face[(i + 1) % face.length]]);

/** The faces beside each edge, and the edges at each point; `bound` are points that follow from others and can't be picked. */
export function netOf(faces, bound = []) {
  const beside = new Map(), at = new Map();
  faces.forEach((face, f) => { for (const [a, b] of sides(face)) { const k = edgeKey(a, b); if (beside.has(k)) beside.get(k).push(f); else beside.set(k, [f]); for (const p of [a, b]) at.has(p) ? at.get(p).add(k) : at.set(p, new Set([k])); } });
  const fixed = new Set(bound);
  return { faces, beside, at, fixed, points: [...at.keys()].filter(p => !fixed.has(p)) };
}
/** What is next to an element of its own kind. */
function next(net, key) {
  const [a, b] = numbers(key), out = new Set();
  if (key[0] === "v") for (const e of net.at.get(a) || []) for (const p of numbers(e)) out.add("v" + p);
  else if (key[0] === "e") for (const p of [a, b]) for (const e of net.at.get(p) || []) out.add(e);
  else for (const [p, q] of sides(net.faces[a] || [])) for (const f of net.beside.get(edgeKey(p, q))) out.add("f" + f);
  out.delete(key);
  return out;
}
function ways(net, from) {
  const far = new Map([[from, 0]]), line = [from];
  for (const k of line) for (const n of next(net, k)) if (!far.has(n)) { far.set(n, far.get(k) + 1); line.push(n); }
  return far;
}
/** All that hangs together with what is picked. */
export function connected(net, keys) { const out = new Set(keys); for (const k of keys) for (const n of ways(net, k).keys()) out.add(n); return out; }
/** Everything on a shortest way between two of a kind, both with it; null where there is none. */
export function between(net, a, b) {
  if (a[0] !== b[0]) return null;
  const x = ways(net, a), y = ways(net, b), whole = x.get(b);
  return whole == null ? null : new Set([...x].filter(([k, d]) => y.has(k) && d + y.get(k) === whole).map(([k]) => k));
}
/** The line that an edge lies in: on over each point to the one edge that shares no face with it. */
export function loop(net, seed) {
  const out = new Set(), open = [seed];
  while (open.length) {
    const e = open.pop();
    if (out.has(e) || !net.beside.has(e)) continue;
    out.add(e);
    for (const p of numbers(e)) { const on = [...net.at.get(p)].filter(o => o !== e && !net.beside.get(o).some(f => net.beside.get(e).includes(f))); if (on.length === 1) open.push(on[0]); }
  }
  return out;
}
/** The points of what is picked. */
export function pointsOf(net, keys) { const out = new Set(); for (const k of keys) for (const p of k[0] === "f" ? net.faces[numbers(k)[0]] || [] : numbers(k)) out.add(p); return [...out].sort((a, b) => a - b); }
/** The edges round the faces picked, where they end. */
export function rimOf(net, faces) { const count = new Map(); for (const f of faces) for (const [a, b] of sides(net.faces[f] || [])) { const k = edgeKey(a, b); count.set(k, (count.get(k) || 0) + 1); } return [...count].filter(([, n]) => n === 1).map(([k]) => k); }
export const exists = (net, key) => (key[0] === "v" ? net.at.has(numbers(key)[0]) && !net.fixed.has(numbers(key)[0]) : key[0] === "e" ? net.beside.has(key) : !!net.faces[numbers(key)[0]]?.length);

/** The Form as the engine drew it: its mesh as the bodies have theirs, the lines of its edges, the points of the net and those on the surface. */
export function readDrawn(all) {
  const m = all.buffer, ints = new Int32Array(m), [nv, nt, ns] = ints;
  if (all.length < 5) return null;
  let at = 3;
  const take = (Kind, n) => { const a = new Kind(m, at * 4, n); at += n; return a; };
  const mesh = { positions: take(Float32Array, nv * 3), normals: take(Float32Array, nv * 3), faces: take(Uint32Array, nv), triangles: take(Uint32Array, nt * 3), edges: take(Float32Array, ns * 6), edgeOf: take(Uint32Array, ns), min: [Infinity, Infinity, Infinity], max: [-Infinity, -Infinity, -Infinity], sheet: true };
  const P = mesh.positions; for (let k = 0; k < P.length; k++) { const a = k % 3; if (P[k] < mesh.min[a]) mesh.min[a] = P[k]; if (P[k] > mesh.max[a]) mesh.max[a] = P[k]; }
  const lines = ints[at], points = ints[at + 1]; at += 2;
  const names = Array.from({ length: lines }, (_, i) => edgeKey(ints[at + 2 * i], ints[at + 2 * i + 1])); at += lines * 2;
  const places = () => { const f = take(Float32Array, points * 3); return Array.from({ length: points }, (_, i) => [f[3 * i], f[3 * i + 1], f[3 * i + 2]]); };
  const net = places(), on = places(), curves = new Map(names.map(n => [n, []])), E = mesh.edges;
  mesh.edgeOf.forEach((e, k) => { const c = curves.get(names[e]); if (!c.length) c.push([...E.subarray(k * 6, k * 6 + 3)]); c.push([...E.subarray(k * 6 + 3, k * 6 + 6)]); });
  return { mesh, net, on, curves };
}

/** The element under a pixel of the view, { key, at, far }, and for an edge `share`, how far along it from its lower point: a point in reach before an edge, an edge before a face. `kinds` says which count. */
export function under(view, drawn, net, x, y, kinds, places = drawn.on) {
  const r = view.canvas.getBoundingClientRect(), px = x - r.left, py = y - r.top, cam = view.cam, to = p => cam.toScreen(p, r.width, r.height), back = cam.back();
  const { min, max } = drawn.mesh, hair = 0.01 * V.len(V.sub(max, min)) + 1e-6;
  const seen = p => { const [u, v] = to(p), h = view.through(u + r.left, v + r.top, drawn.mesh); return !h || V.dot(p, back) >= V.dot(h.point, back) - hair; };
  const first = list => list.sort((a, b) => a.far - b.far).slice(0, 12).find(c => places !== drawn.on || seen(c.at));
  if (kinds.includes("v")) {
    const near = [];
    for (const p of net.points) { const [u, v] = to(places[p]), far = Math.hypot(u - px, v - py); if (far <= 11) near.push({ key: "v" + p, at: places[p], far }); }
    const hit = first(near); if (hit) return hit;
  }
  if (kinds.includes("e")) {
    const near = [];
    for (const [key, line] of drawn.curves) {
      if (!net.beside.has(key)) continue;
      let best = null, whole = 0;
      const long = [];
      for (let k = 1; k < line.length; k++) { const l = V.len(V.sub(line[k], line[k - 1])); long.push(l); whole += l; }
      for (let k = 1, gone = 0; k < line.length; gone += long[k - 1], k++) {
        const a = to(line[k - 1]), b = to(line[k]), dx = b[0] - a[0], dy = b[1] - a[1], l = dx * dx + dy * dy, t = l ? Math.min(Math.max(((px - a[0]) * dx + (py - a[1]) * dy) / l, 0), 1) : 0;
        const far = Math.hypot(a[0] + dx * t - px, a[1] + dy * t - py);
        if (far <= 8 && (!best || far < best.far)) best = { key, far, at: V.add(line[k - 1], V.mul(V.sub(line[k], line[k - 1]), t)), share: whole ? (gone + long[k - 1] * t) / whole : 0.5 };
      }
      if (best) near.push(best);
    }
    const hit = first(near); if (hit) return hit;
  }
  if (kinds.includes("f")) { const h = view.through(x, y, drawn.mesh); if (h) return { key: "f" + h.face, at: h.point, far: 0 }; }
  return null;
}
