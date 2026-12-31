// The camera of the 3D view. Ported from crates/viewport/src/camera.rs of SolidCraft:
// the same angles, zoom to a point, orbit about a pivot, fit and clip planes.
export const V = {
  add: (a, b) => [a[0] + b[0], a[1] + b[1], a[2] + b[2]],
  sub: (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]],
  mul: (a, k) => [a[0] * k, a[1] * k, a[2] * k],
  dot: (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2],
  cross: (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]],
  len: a => Math.hypot(a[0], a[1], a[2]),
  unit: a => { const l = Math.hypot(a[0], a[1], a[2]); return l > 0 ? [a[0] / l, a[1] / l, a[2] / l] : [0, 0, 1]; },
};

const TAU = Math.PI * 2, HALF = Math.PI / 2;

/** The front and the top the design has given itself, as axes of the world; null: −Y and Z. Every camera's angles are in it. */
let own = null;
export const frame = () => own;
/** Both are axes at right angles; anything else is none, as in SolidCraft. */
export function setFrame(f) {
  const axis = v => Array.isArray(v) && v.length === 3 && v.filter(x => x === 0).length === 2 && v.some(x => Math.abs(x) === 1);
  own = f && axis(f.front) && axis(f.top) && !V.dot(f.front, f.top) ? { front: [...f.front], top: [...f.top], right: V.cross(f.top, f.front) } : null;
}
const world = (v, f = own) => (f ? V.add(V.add(V.mul(f.right, v[0]), V.mul(f.front, -v[1])), V.mul(f.top, v[2])) : v);
const inside = (w, f = own) => (f ? [V.dot(w, f.right), -V.dot(w, f.front), V.dot(w, f.top)] : w);

/** (yaw, pitch) of the named views. Yaw 0 looks along +Y. */
export const VIEWS = {
  front: [0, 0], back: [Math.PI, 0], right: [-HALF, 0], left: [HALF, 0],
  top: [0, HALF], bottom: [0, -HALF], home: [-Math.PI / 4, 0.6154797086703874],
};

/** The name of the side of the design that an axis of the world points out of. */
export function sideOf(axis) {
  const [x, y, z] = inside(axis);
  return z > 0.5 ? "top" : z < -0.5 ? "bottom" : y < -0.5 ? "front" : y > 0.5 ? "back" : x > 0 ? "right" : "left";
}

/** Column-major a·b. */
export function matMul(a, b) {
  const r = new Float64Array(16);
  for (let c = 0; c < 4; c++) for (let w = 0; w < 4; w++) {
    let s = 0;
    for (let k = 0; k < 4; k++) s += a[k * 4 + w] * b[c * 4 + k];
    r[c * 4 + w] = s;
  }
  return r;
}

/** Inverse of a 4×4 matrix (column-major), or null. */
export function matInv(m) {
  const a = Array.from({ length: 4 }, (_, r) => Array.from({ length: 8 }, (_, c) => (c < 4 ? m[c * 4 + r] : c - 4 === r ? 1 : 0)));
  for (let i = 0; i < 4; i++) {
    let p = i;
    for (let r = i + 1; r < 4; r++) if (Math.abs(a[r][i]) > Math.abs(a[p][i])) p = r;
    if (!(Math.abs(a[p][i]) > 0)) return null;
    [a[i], a[p]] = [a[p], a[i]];
    const d = a[i][i];
    for (let c = 0; c < 8; c++) a[i][c] /= d;
    for (let r = 0; r < 4; r++) if (r !== i) {
      const f = a[r][i];
      if (f) for (let c = 0; c < 8; c++) a[r][c] -= f * a[i][c];
    }
  }
  const o = new Float64Array(16);
  for (let c = 0; c < 4; c++) for (let r = 0; r < 4; r++) o[c * 4 + r] = a[r][c + 4];
  return o;
}

export class Camera {
  constructor() {
    this.target = [0, 0, 0];
    [this.yaw, this.pitch] = VIEWS.home;
    this.distance = 200;
    this.roll = 0; // about the line of sight
    this.fov = 0; // 0: parallel projection
  }
  copy() { return Object.assign(new Camera(), this, { target: [...this.target] }); }
  back() {
    const cp = Math.cos(this.pitch), sp = Math.sin(this.pitch);
    return world(V.unit([-Math.sin(this.yaw) * cp, -Math.cos(this.yaw) * cp, sp]));
  }
  /** Screen right, screen up, and from the target to the eye. */
  basis() {
    const b = this.back(), r = world([Math.cos(this.yaw), -Math.sin(this.yaw), 0]), u = V.unit(V.cross(b, r));
    if (!this.roll) return [r, u, b];
    const s = Math.sin(this.roll), c = Math.cos(this.roll);
    return [V.add(V.mul(r, c), V.mul(u, s)), V.sub(V.mul(u, c), V.mul(r, s)), b];
  }
  /** Turn so that `back` points at the eye; upright, or with `right` to the right of the screen. */
  aim(back, right) {
    const v = inside(V.unit(back)), flat = Math.hypot(v[0], v[1]) < 1e-9;
    this.pitch = Math.asin(Math.min(1, Math.max(-1, v[2])));
    if (!flat) this.yaw = Math.atan2(-v[0], -v[1]);
    this.roll = 0;
    if (right) { const [r, u] = this.basis(); this.roll = Math.atan2(V.dot(right, u), V.dot(right, r)); if (Math.abs(this.roll) < 1e-9) this.roll = 0; }
    return this;
  }
  /** As the angles are without a frame of the design's own; null when it would lean. */
  flat() {
    const now = own, [right, , back] = this.basis();
    own = null;
    const c = this.copy().aim(back, right);
    own = now;
    return Math.abs(c.roll) > 1e-6 ? null : { target: [...c.target], yaw: c.yaw, pitch: c.pitch, distance: c.distance, fov: c.fov };
  }
  /** As a design keeps it; and one a design kept, in whatever frame. */
  kept() { return { target: [...this.target], yaw: this.yaw, pitch: this.pitch, roll: this.roll, distance: this.distance, fov: this.fov, ...(own ? { frame: { front: own.front, top: own.top } } : {}) }; }
  take(v) {
    const now = own;
    setFrame(v.frame || (v.up === "y" ? { front: [0, 0, 1], top: [0, 1, 0] } : null));
    Object.assign(this, { target: [...v.target], yaw: v.yaw, pitch: v.pitch, roll: v.roll || 0, distance: v.distance, fov: v.fov || 0 });
    const [right, , back] = this.basis(), same = JSON.stringify(own) === JSON.stringify(now);
    own = now;
    return same ? this : this.aim(back, right);
  }
  eye() { return V.add(this.target, V.mul(this.back(), this.distance)); }
  halfHeight() { return this.fov > 0 ? this.distance * Math.tan(this.fov / 2) : this.distance * 0.4; }
  /** View matrix for points given relative to `origin`. */
  view(origin) {
    const [r, u, b] = this.basis(), e = V.sub(this.eye(), origin);
    return Float64Array.of(r[0], u[0], b[0], 0, r[1], u[1], b[1], 0, r[2], u[2], b[2], 0, -V.dot(r, e), -V.dot(u, e), -V.dot(b, e), 1);
  }
  clip(radius) {
    const r = Math.max(radius, 1e-3), d = this.distance;
    return this.fov > 0 ? [Math.max(d - r * 2, d * 1e-3, 1e-3), d + r * 2] : [d - r * 4 - 1, d + r * 4 + 1];
  }
  clipBounds(box) {
    if (!box) return this.clip(Math.max(this.halfHeight() * 2, 50));
    const c = V.mul(V.add(box.min, box.max), 0.5);
    const radius = V.len(V.sub(box.max, box.min)) / 2 + V.len(V.sub(c, this.target));
    let [near, far] = this.clip(Math.max(radius, this.halfHeight() * 2, 10));
    if (this.fov <= 0) return [near, far];
    const b = this.back(), nearest = [0, 1, 2].map(i => (b[i] >= 0 ? box.max[i] : box.min[i]));
    const depth = this.distance + V.dot(V.sub(this.target, nearest), b);
    near = Math.min(near, Math.max(depth * 0.5, Math.min(Math.max(this.distance * 1e-3, 1e-6), 1e-3)));
    return [near, far];
  }
  /** Projection with depth −1…1 (WebGL). */
  proj(aspect, near, far) {
    const n = near, f = Math.max(far, near + 1e-6), m = new Float64Array(16);
    if (this.fov > 0) {
      const t = 1 / Math.tan(this.fov / 2);
      m[0] = t / aspect; m[5] = t; m[10] = (f + n) / (n - f); m[11] = -1; m[14] = (2 * f * n) / (n - f);
    } else {
      const h = this.halfHeight();
      m[0] = 1 / (h * aspect); m[5] = 1 / h; m[10] = 2 / (n - f); m[14] = (f + n) / (n - f); m[15] = 1;
    }
    return m;
  }
  /** The ray through a pixel: a point on it and its direction. */
  ray(x, y, w, h) {
    const [r, u, b] = this.basis(), hh = this.halfHeight(), a = w / Math.max(h, 1);
    const nx = (x / Math.max(w, 1)) * 2 - 1, ny = 1 - (y / Math.max(h, 1)) * 2;
    const side = V.add(V.mul(r, nx * hh * a), V.mul(u, ny * hh));
    if (this.fov > 0) return [this.eye(), V.unit(V.sub(side, V.mul(b, this.distance)))];
    return [V.add(V.add(this.target, side), V.mul(b, this.distance * 4)), V.mul(b, -1)];
  }
  /** The pixel a point is drawn at. */
  toScreen(p, w, h) {
    const [r, u, b] = this.basis(), d = V.sub(p, this.target), k = this.fov > 0 ? this.distance / Math.max(this.distance - V.dot(d, b), 1e-9) : 1, by = (h / 2 / this.halfHeight()) * k;
    return [w / 2 + V.dot(d, r) * by, h / 2 - V.dot(d, u) * by];
  }
  /** Zoom by `factor` (under 1: closer) keeping `anchor` where it is on screen. */
  zoomAt(factor, anchor) {
    const f = Number.isFinite(factor) ? Math.min(Math.max(factor, 0.05), 20) : 1;
    const nd = Math.min(Math.max(this.distance * f, Math.min(this.distance, 1e-3)), Math.max(this.distance, 1e7));
    if (anchor) {
      const k = nd / this.distance;
      if (this.fov > 0) this.target = V.add(anchor, V.mul(V.sub(this.target, anchor), k));
      else {
        const b = this.back(), d = V.sub(anchor, this.target);
        this.target = V.add(this.target, V.mul(V.sub(d, V.mul(b, V.dot(d, b))), 1 - k));
      }
    }
    this.distance = nd;
  }
  pan(dx, dy, h) {
    const [r, u] = this.basis(), k = (2 * this.halfHeight()) / Math.max(h, 1);
    this.target = V.add(V.sub(this.target, V.mul(r, dx * k)), V.mul(u, dy * k));
  }
  orbitAbout(dx, dy, pivot) {
    let [r, u, b] = this.basis();
    const d = V.sub(pivot, this.target), at = [V.dot(d, r), V.dot(d, u), V.dot(d, b)];
    const lim = HALF - 1e-4;
    this.yaw = (this.yaw + dx * 0.008) % TAU;
    this.pitch = Math.min(Math.max(this.pitch + dy * 0.008, -lim), lim);
    [r, u, b] = this.basis();
    this.target = V.sub(pivot, V.add(V.add(V.mul(r, at[0]), V.mul(u, at[1])), V.mul(b, at[2])));
  }
  setView(name) {
    const lim = HALF - 1e-6;
    this.roll = 0;
    this.yaw = VIEWS[name][0];
    this.pitch = Math.min(Math.max(VIEWS[name][1], -lim), lim);
  }
  /** Frame a box in a picture of `aspect` (width over height). */
  fit(box, aspect) {
    if (!box) return;
    this.target = V.mul(V.add(box.min, box.max), 0.5);
    const r = Math.max(V.len(V.sub(box.max, box.min)) / 2, 1);
    this.distance = this.fov > 0 ? (r / Math.sin(this.fov / 2)) * 1.1 : (r / 0.4) * 1.15;
    if (aspect > 0 && aspect < 1) this.distance /= aspect;
  }
  /** Switch between parallel and perspective, keeping the size of what is at the target. */
  setFov(fov) {
    const h = this.halfHeight();
    this.fov = fov;
    this.distance = fov > 0 ? h / Math.tan(fov / 2) : h / 0.4;
  }
}

/** Between two cameras at `t` (0…1), turning the short way. */
export function between(a, b, t) {
  const e = t * t * (3 - 2 * t), c = b.copy();
  let turn = (b.yaw - a.yaw) % TAU;
  if (turn > Math.PI) turn -= TAU;
  if (turn < -Math.PI) turn += TAU;
  let lean = (b.roll - a.roll) % TAU;
  if (lean > Math.PI) lean -= TAU;
  if (lean < -Math.PI) lean += TAU;
  c.roll = t < 1 ? a.roll + lean * e : b.roll;
  c.yaw = a.yaw + turn * e;
  c.pitch = a.pitch + (b.pitch - a.pitch) * e;
  c.distance = a.distance * Math.pow(b.distance / a.distance, e);
  c.target = [0, 1, 2].map(i => a.target[i] + (b.target[i] - a.target[i]) * e);
  return c;
}
