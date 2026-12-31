// Not a port (see error.mbt): free-form surfaces, as lofts, sweeps and imports leave them. A
// net is held as rational Bezier patches and as cells, each nearly flat and inside a ball
// about its middle, so that the nearest point of the whole surface is found without a guess:
// balls too far are left out, and every other cell gives its own nearest point. The chart is
// the record's own parameters as angles (a whole turn where the net closes, half a turn
// else, so that both ends stay apart) times a length.

///|
priv struct Net {
  pu : Int32
  pv : Int32
  uk : Array[Double]
  vk : Array[Double]
  /// The record's rows, along u.
  rows : Array[Array[@geom.HPoint]]
  lo : @values.Vec2
  hi : @values.Vec2
  /// The angles the parameters run over, `TAU` where the net closes, and the length of 1.
  turn : @values.Vec2
  rho : @values.Vec2
  patches : Array[NetPatch]
  cells : Array[NetCell]
  /// Parameters where the speed along a parameter jumps.
  kinks : (Array[Double], Array[Double])
  /// The least radius the surface bends with (sampled).
  round : Double
  /// The last point asked for and its answer.
  last : Ref[(@values.Vec3, NetFoot)?]
  /// What was measured along each stretch, as a body's faces are measured more than once.
  measured : Map[UInt64, Measured]
}

///|
/// What a stretch of a loop adds to a net's flux from `o`, to its area, and to the integral
/// of its normal, by which the flux from elsewhere is told.
priv struct Measured {
  seg : Seg
  third : @values.Vec3
  mid : @values.Vec3
  o : @values.Vec3
  flux : Double
  area : Double
  n : @values.Vec3
}

///|
/// What a stretch adds to the flux from `o` and to the area, by `make` where it is new. One
/// known the other way round counts too, unless every digit is to be the quadrature's own
/// (`exact`).
fn Net::remember(
  self : Net,
  seg : Seg,
  o : @values.Vec3,
  exact : Bool,
  make : () -> (Double, Double, @values.Vec3),
) -> (Double, Double, @values.Vec3) {
  let (at, sign) = if !exact && seg.ta > seg.tb {
    ({ ..seg, a: seg.b, b: seg.a, ta: seg.tb, tb: seg.ta, }, -1.0)
  } else {
    (seg, 1.0)
  }
  let third = at.crv.at(at.ta + (at.tb - at.ta) / 3.0)
  let mid = at.crv.at(0.5 * (at.ta + at.tb))
  let mut key = 0UL
  for x in [at.ta, at.tb, at.a.x, at.a.y, at.b.x, at.b.y, mid.x, mid.y, mid.z] {
    key = (key ^ (key >> 29)) * 0x9E3779B97F4A7C15UL + x.reinterpret_as_uint64()
  }
  if self.measured.get(key) is Some(m) &&
    m.seg.ta == at.ta &&
    m.seg.tb == at.tb &&
    m.seg.a == at.a &&
    m.seg.b == at.b &&
    m.third == third &&
    m.mid == mid {
    return (
      sign * (m.flux + (m.o - o).dot(m.n)),
      sign * m.area,
      m.n.scale(sign),
    )
  }
  let (flux, area, n) = make()
  self.measured[key] = {
    seg: at,
    third,
    mid,
    o,
    flux: sign * flux,
    area: sign * area,
    n: n.scale(sign),
  }
  (flux, area, n)
}

///|
priv struct NetPatch {
  u0 : Double
  u1 : Double
  v0 : Double
  v1 : Double
  at : Coords
  /// Its rows' sums at the nodes of an integral along the whole of it, made when first asked
  /// for.
  mut whole : FixedArray[Double]?
}

///|
/// A part of a patch, `[s0, s1] × [t0, t1]` of its square, within `r` of `c`, its middle.
priv struct NetCell {
  patch : Int32
  s0 : Double
  s1 : Double
  t0 : Double
  t1 : Double
  c : @values.Vec3
  r : Double
  /// Its own net, and smaller balls that hold it together, made when first asked for.
  at : Coords
  mut balls : Array[(@values.Vec3, Double)]?
}

///|
/// A point of a patch with its derivatives by the net's parameters.
priv struct Jet {
  p : @values.Vec3
  u : @values.Vec3
  v : @values.Vec3
  uu : @values.Vec3
  uv : @values.Vec3
  vv : @values.Vec3
}

///|
/// The point of the net nearest a point.
priv struct NetFoot {
  u : Double
  v : Double
  j : Jet
  n : @values.Vec3
  /// The signed distance from the surface, run on straight past its ends.
  off : Double
  /// How far past an open end it is, in parameters.
  past : @values.Vec2
  /// The distance from the net itself.
  far : Double
}

///|
/// Room for the polynomials of one parameter and of the other, for the powers of a parameter
/// and of its rest, and for the sums over a net: points of nets are asked for so often that
/// making it anew each time takes half the time.
priv struct Room {
  s : FixedArray[Double]
  t : FixedArray[Double]
  x : FixedArray[Double]
  y : FixedArray[Double]
  sums : FixedArray[Double]
  rows : FixedArray[Double]
}

///|
let room : Room = {
  s: FixedArray::make(3 * 50, 0.0),
  t: FixedArray::make(3 * 50, 0.0),
  x: FixedArray::make(50, 0.0),
  y: FixedArray::make(50, 0.0),
  sums: FixedArray::make(24, 0.0),
  rows: FixedArray::make(8 * 50, 0.0),
}

///|
/// The Bernstein polynomials of degree `n` (at most 48) at `t` with their first two
/// derivatives, three numbers for each, into `out` from `at`.
fn bernstein(
  n : Int32,
  t : Double,
  out : FixedArray[Double],
  at~ : Int32 = 0,
) -> Unit {
  let g = 1.0 - t
  // t^i and (1 - t)^i
  let (px, py) = (room.x, room.y)
  let mut x = 1.0
  let mut y = 1.0
  for i in 0..<(n + 1) {
    px[i] = x
    py[i] = y
    x *= t
    y *= g
  }
  let b = binomials[n]
  for i in 0..<(n + 1) {
    let o = at + 3 * i
    out[o] = b[i] * (px[i] * py[n - i])
    out[o + 1] = 0.0
    out[o + 2] = 0.0
  }
  // those of one degree less, and of two, each added to the places it counts in
  if n < 1 {
    return
  }
  let c = n.to_double()
  let b = binomials[n - 1]
  for i in 0..<n {
    let o = at + 3 * i
    let a = c * (b[i] * (px[i] * py[n - 1 - i]))
    out[o + 1] -= a
    out[o + 4] += a
  }
  if n < 2 {
    return
  }
  let c = n.to_double() * (n - 1).to_double()
  let b = binomials[n - 2]
  for i in 0..<(n - 1) {
    let o = at + 3 * i
    let a = c * (b[i] * (px[i] * py[n - 2 - i]))
    out[o + 2] += a
    out[o + 5] -= 2.0 * a
    out[o + 8] += a
  }
}

///|
/// Sums over a net of the six products of the polynomials in `room`, into its `sums` from `at`.
fn net_sums(c : Array[Double], n : Int32, m : Int32, at : Int32) -> Unit {
  let { s: bs, t: bt, sums, .. } = room
  let mut a = 0.0
  let mut u = 0.0
  let mut v = 0.0
  let mut uu = 0.0
  let mut uv = 0.0
  let mut vv = 0.0
  let mut l = 0
  for i in 0..<(n + 1) {
    let mut x = 0.0
    let mut y = 0.0
    let mut z = 0.0
    for j in 0..<(m + 1) {
      let k = c[l]
      l += 1
      x += k * bt[3 * j]
      y += k * bt[3 * j + 1]
      z += k * bt[3 * j + 2]
    }
    let b0 = bs[3 * i]
    let b1 = bs[3 * i + 1]
    a += b0 * x
    u += b1 * x
    uu += bs[3 * i + 2] * x
    v += b0 * y
    uv += b1 * y
    vv += b0 * z
  }
  sums[at] = a
  sums[at + 1] = u
  sums[at + 2] = v
  sums[at + 3] = uu
  sums[at + 4] = uv
  sums[at + 5] = vv
}

///|
fn NetPatch::jet(self : NetPatch, s : Double, t : Double) -> Jet {
  let (n, m) = (self.at.x.du, self.at.x.dv)
  bernstein(n, s, room.s)
  bernstein(m, t, room.t)
  net_sums(self.at.x.c, n, m, 0)
  net_sums(self.at.y.c, n, m, 6)
  net_sums(self.at.z.c, n, m, 12)
  net_sums(self.at.w.c, n, m, 18)
  let q = room.sums
  let of = (i : Int32) => @values.vec3(q[i], q[i + 6], q[i + 12])
  let k = 1.0 / q[18]
  let p = @values.vec3(q[0] * k, q[6] * k, q[12] * k)
  let u = along(of(1), -q[19], p).scale(k)
  let v = along(of(2), -q[20], p).scale(k)
  let uu = along(along(of(3), -q[21], p), -2.0 * q[19], u).scale(k)
  let uv = along(along(along(of(4), -q[22], p), -q[19], v), -q[20], u).scale(k)
  let vv = along(along(of(5), -q[23], p), -2.0 * q[20], v).scale(k)
  let (a, b) = (1.0 / (self.u1 - self.u0), 1.0 / (self.v1 - self.v0))
  {
    p,
    u: u.scale(a),
    v: v.scale(b),
    uu: uu.scale(a * a),
    uv: uv.scale(a * b),
    vv: vv.scale(b * b),
  }
}

///|
/// The different knots within the domain.
fn distinct(k : Array[Double], p : Int32, n : Int32) -> Array[Double] {
  let out = [k[p]]
  for i in p..<(n + 1) {
    if k[i] > out[out.length() - 1] {
      out.push(k[i])
    }
  }
  out
}

///|
/// How far the normals on two sides of a line between patches may part, in radians: a thread's
/// flank is made of pieces that part by 1e-4 to 5e-4. A curve over such a line leaves a smooth one by
/// no more than this times a step's length, which its trace sees and shortens the step for.
const CREASE : Double = 1.0e-3

///|
/// The knots that differ, each way, and the pieces between them; `None` for a form that
/// isn't handled.
fn net_patches(
  uk : Array[Double],
  vk : Array[Double],
  rows : Array[Array[@geom.HPoint]],
) -> (Array[Double], Array[Double], Array[NetPatch])? raise BooleanError {
  guard rows.get(0) is Some(r0) else { return None }
  let (nu, nv) = (rows.length(), r0.length())
  let (pu, pv) = (uk.length() - nu - 1, vk.length() - nv - 1)
  if pu < 1 ||
    pv < 1 ||
    pu > 9 ||
    pv > 9 ||
    nu <= pu ||
    nv <= pv ||
    rows.any(row => row.length() != nv || row.iter().any(h => !(h.w > 0.0))) {
    return None
  }
  let clamped = (k : Array[Double], p : Int32, n : Int32) => {
    k[0] == k[p] && k[n] == k[n + p] && k[p] < k[n]
  }
  if !clamped(uk, pu, nu) || !clamped(vk, pv, nv) {
    return None
  }
  let us = distinct(uk, pu, nu)
  let vs = distinct(vk, pv, nv)
  let patches = []
  for i in 1..<us.length() {
    // the strip between two knots, then its pieces across
    let cols = Array::makei(nv, j => {
      restricted(pu, uk, rows.map(row => row[j]), us[i - 1], us[i]).1
    })
    if cols.any(c => c.length() != pu + 1) {
      return None
    }
    let strip = Array::makei(pu + 1, k => cols.map(c => c[k]))
    for j in 1..<vs.length() {
      let h = []
      for row in strip {
        let (_, c) = restricted(pv, vk, row, vs[j - 1], vs[j])
        if c.length() != pv + 1 {
          return None
        }
        for x in c {
          h.push(x)
        }
      }
      patches.push({
        u0: us[i - 1],
        u1: us[i],
        v0: vs[j - 1],
        v1: vs[j],
        at: Coords::new(pu, pv, h),
        whole: None,
      })
    }
  }
  Some((us, vs, patches))
}

///|
/// `None` when the net has a crease or a pole, or a form that isn't handled.
fn Net::new(
  uk : Array[Double],
  vk : Array[Double],
  rows : Array[Array[@geom.HPoint]],
) -> Net? raise BooleanError {
  guard net_patches(uk, vk, rows) is Some((us, vs, patches)) else {
    return None
  }
  let (nu, nv) = (rows.length(), rows[0].length())
  let (pu, pv) = (uk.length() - nu - 1, vk.length() - nv - 1)
  let (mu, mv) = (us.length() - 1, vs.length() - 1)
  // no pole, no fold, and the same normal over every line between patches
  let probe = [0.0, 0.25, 0.5, 0.75, 1.0]
  let mut round = inf
  for p in patches {
    for s in probe {
      for t in probe {
        let j = p.jet(s, t)
        let n = j.u.cross(j.v)
        if !(n.len() > 1.0e-3 * j.u.len() * j.v.len()) ||
          !(j.u.len() * (p.u1 - p.u0) > 1.0e-6) ||
          !(j.v.len() * (p.v1 - p.v0) > 1.0e-6) {
          return None
        }
        round = dmin(round, 1.0 / dmax(j.bent(), 1.0e-300))
      }
    }
  }
  let closed = (first : Bool) => {
    if first {
      (0)
      .until(nv)
      .all(j => vec3_of(rows[0][j]).dist(vec3_of(rows[nu - 1][j])) < 1.0e-7)
    } else {
      rows
      .iter()
      .all(row => vec3_of(row[0]).dist(vec3_of(row[nv - 1])) < 1.0e-7)
    }
  }
  let (cu, cv) = (closed(true), closed(false))
  let kinks : (Array[Double], Array[Double]) = ([], [])
  // the patches on the two sides of a line, the second's jump in speed noted
  let smooth = (a : NetPatch, b : NetPatch, first : Bool) => {
    let mut jump = false
    for t in probe {
      let (x, y) = if first {
        (a.jet(1.0, t), b.jet(0.0, t))
      } else {
        (a.jet(t, 1.0), b.jet(t, 0.0))
      }
      if x.normal().dist(y.normal()) > CREASE {
        return None
      }
      let (d, e) = if first { (x.u, y.u) } else { (x.v, y.v) }
      if d.dist(e) > 1.0e-7 * d.len() {
        jump = true
      }
    }
    Some(jump)
  }
  for i in 0..<mu {
    for j in 0..<mv {
      let a = patches[i * mv + j]
      if i + 1 < mu || cu {
        let b = patches[(i + 1) % mu * mv + j]
        guard smooth(a, b, true) is Some(jump) else { return None }
        if jump && i + 1 < mu && !kinks.0.contains(a.u1) {
          kinks.0.push(a.u1)
        }
      }
      if j + 1 < mv || cv {
        let b = patches[i * mv + (j + 1) % mv]
        guard smooth(a, b, false) is Some(jump) else { return None }
        if jump && j + 1 < mv && !kinks.1.contains(a.v1) {
          kinks.1.push(a.v1)
        }
      }
    }
  }
  let cells = []
  for i, p in patches {
    p.cut(i, cells)
  }
  let mut lu = 0.0
  let mut lv = 0.0
  for p in patches {
    let j = p.jet(0.5, 0.5)
    lu += j.u.len() * (p.u1 - p.u0) / mv.to_double()
    lv += j.v.len() * (p.v1 - p.v0) / mu.to_double()
  }
  let turn : @values.Vec2 = {
    x: if cu {
      TAU
    } else {
      PI
    },
    y: if cv {
      TAU
    } else {
      PI
    },
  }
  Some({
    pu,
    pv,
    uk,
    vk,
    rows,
    lo: { x: us[0], y: vs[0], },
    hi: { x: us[mu], y: vs[mv], },
    turn,
    rho: { x: lu / turn.x, y: lv / turn.y, },
    patches,
    cells,
    kinks,
    round,
    last: { val: None, },
    measured: {},
  })
}

///|
fn Jet::normal(self : Jet) -> @values.Vec3 {
  unit_or_z(self.u.cross(self.v))
}

///|
/// The largest curvature there, at most.
fn Jet::bent(self : Jet) -> Double {
  let n = self.normal()
  let (e, f, g) = (self.u.dot(self.u), self.u.dot(self.v), self.v.dot(self.v))
  let (l, m, k) = (self.uu.dot(n), self.uv.dot(n), self.vv.dot(n))
  let det = e * g - f * f
  let mean = 0.5 * (e * k - 2.0 * f * m + g * l) / det
  let gauss = (l * k - m * m) / det
  mean.abs() + dmax(mean * mean - gauss, 0.0).sqrt()
}

///|
/// The patch in nearly flat cells.
fn NetPatch::cut(self : NetPatch, id : Int32, out : Array[NetCell]) -> Unit {
  letrec visit = (
    at : Coords,
    s0 : Double,
    s1 : Double,
    t0 : Double,
    t1 : Double,
    depth : Int32,
  ) => {
    let (du, dv) = at.hodographs()
    let (a, b) = (cone_of(du), cone_of(dv))
    if depth < 10 && (a.1 > 0.3 || b.1 > 0.3) {
      // the way whose tangents turn more: `a` turning along either
      let (u, v) = at.turnings(du, dv)
      if u >= v {
        let (l, h) = at.halves(false)
        let m = 0.5 * (s0 + s1)
        visit(l, s0, m, t0, t1, depth + 1)
        visit(h, m, s1, t0, t1, depth + 1)
      } else {
        let (l, h) = at.halves(true)
        let m = 0.5 * (t0 + t1)
        visit(l, s0, s1, t0, m, depth + 1)
        visit(h, s0, s1, m, t1, depth + 1)
      }
      return
    }
    let c = self.jet(0.5 * (s0 + s1), 0.5 * (t0 + t1)).p
    let mut r = 0.0
    for i in 0..<at.w.c.length() {
      r = dmax(at.point(i).dist(c), r)
    }
    out.push({ patch: id, s0, s1, t0, t1, c, r, at, balls: None, })
  }
  visit(self.at, 0.0, 1.0, 0.0, 1.0, 0)
}

///|
/// Vectors that hold the tangents' directions along u and along v between them: the
/// coefficients of `A' w - A w'`, in rows as a net's.
fn Coords::hodographs(
  self : Coords,
) -> (Array[@values.Vec3], Array[@values.Vec3]) {
  let by = (second : Bool) => {
    let dw = self.w.slope(second)
    let one = (x : Bern) => {
      x.slope(second).mul(self.w).mix(1.0, x.mul(dw), -1.0).c
    }
    let (x, y, z) = (one(self.x), one(self.y), one(self.z))
    Array::makei(x.length(), i => @values.vec3(x[i], y[i], z[i]))
  }
  (by(false), by(true))
}

///|
/// How much the tangents turn along u, and along v.
fn Coords::turnings(
  self : Coords,
  du : Array[@values.Vec3],
  dv : Array[@values.Vec3],
) -> (Double, Double) {
  let (n, m) = (self.x.du, self.x.dv)
  let mut u = 0.0
  let mut v = 0.0
  for d in [(du, 2 * n - 1, 2 * m), (dv, 2 * n, 2 * m - 1)] {
    let (d, i, j) = d
    let w = j + 1
    if d.length() == (i + 1) * w {
      for y in 0..<w {
        u = dmax(u, unit_or_z(d[y]).dist(unit_or_z(d[i * w + y])))
      }
      for x in 0..<(i + 1) {
        v = dmax(v, unit_or_z(d[x * w]).dist(unit_or_z(d[x * w + j])))
      }
    }
  }
  (u, v)
}

///|
/// A direction, and the angle within which every vector lies about it (π when it is too
/// wide to tell).
fn cone_of(d : Array[@values.Vec3]) -> (@values.Vec3, Double) {
  // (none at a pole, where a whole row of them is nothing but rounding: what lies between the
  // others and nothing has the others' directions)
  let most = d.fold(init=0.0, (m, v) => dmax(v.len(), m))
  let d = d.filter(v => v.len() > 1.0e-12 * most)
  let mut sum = @values.vec3_zero
  for v in d {
    sum = sum + unit_or_z(v)
  }
  guard unit(sum) is Some(a) else { return (@values.vec3_z, PI) }
  let mut c = 1.0
  for v in d {
    let l = v.len()
    if !(l > 0.0) {
      return (a, PI)
    }
    c = dmin(c, v.dot(a) / l)
  }
  (a, @det.acos(clamp(c, -1.0, 1.0)))
}

///|
/// Smaller balls that hold the cell together: a part of a rational net lies among its points.
fn NetCell::parts(self : NetCell) -> Array[(@values.Vec3, Double)] {
  if self.balls is Some(balls) {
    return balls
  }
  let balls : Array[(@values.Vec3, Double)] = []
  let enough = self.r / 6.0
  letrec visit = (at : Coords, depth : Int32) => {
    let (n, m) = (at.x.du, at.x.dv)
    let mut lo = at.point(0)
    let mut hi = lo
    for i in 1..<at.w.c.length() {
      let p = at.point(i)
      lo = @values.vec3(dmin(lo.x, p.x), dmin(lo.y, p.y), dmin(lo.z, p.z))
      hi = @values.vec3(dmax(hi.x, p.x), dmax(hi.y, p.y), dmax(hi.z, p.z))
    }
    let c = (lo + hi).scale(0.5)
    let mut r = 0.0
    for i in 0..<at.w.c.length() {
      r = dmax(at.point(i).dist(c), r)
    }
    if r <= enough || depth >= 5 {
      balls.push((c, r))
      return
    }
    let mut u = 0.0
    let mut v = 0.0
    for j in 0..<(m + 1) {
      u = dmax(u, at.point(j).dist(at.point(n * (m + 1) + j)))
    }
    for i in 0..<(n + 1) {
      v = dmax(v, at.point(i * (m + 1)).dist(at.point(i * (m + 1) + m)))
    }
    let (l, h) = at.halves(v > u)
    visit(l, depth + 1)
    visit(h, depth + 1)
  }
  visit(self.at, 0)
  self.balls = Some(balls)
  balls
}

///|
/// Whether a point of the cell may be nearer to `p` than `best`.
fn NetCell::may_beat(self : NetCell, p : @values.Vec3, best : Double) -> Bool {
  if !(self.c.dist(p) - self.r < best) {
    return false
  }
  // (a hair more, for rounding)
  let best = best + 1.0e-12 * (1.0 + p.len())
  for b in self.parts() {
    if b.0.dist(p) - b.1 < best {
      return true
    }
  }
  false
}

///|
/// The point of a cell nearest `p`, as the patch's own parameters, looked for from the
/// cell's middle.
fn Net::nearest_in(
  self : Net,
  c : NetCell,
  p : @values.Vec3,
) -> (Double, Double, Double) {
  self.nearest_from(c, p, 0.5 * (c.s0 + c.s1), 0.5 * (c.t0 + c.t1))
}

///|
/// The point of the net at `p`, looked for from parameters near it; `None` when there is
/// none within 1e-5, or it is at a side of its patch and not on it.
fn Net::here(
  self : Net,
  p : @values.Vec3,
  near : @values.Vec2,
) -> (Double, Double)? {
  let (at, _) = self.params(near)
  let mut k = 0
  for i, q in self.patches {
    if at.x >= q.u0 && at.y >= q.v0 {
      k = i
    }
  }
  let q = self.patches[k]
  let cell : NetCell = {
    patch: k,
    s0: 0.0,
    s1: 1.0,
    t0: 0.0,
    t1: 1.0,
    c: p,
    r: 0.0,
    at: q.at,
    balls: None,
  }
  let (s, t, d) = self.nearest_from(
    cell,
    p,
    clamp((at.x - q.u0) / (q.u1 - q.u0), 0.0, 1.0),
    clamp((at.y - q.v0) / (q.v1 - q.v0), 0.0, 1.0),
  )
  let within = s > 0.0 && s < 1.0 && t > 0.0 && t < 1.0
  if d < (if within { 1.0e-5 } else { 1.0e-8 }) {
    Some((q.u0 + s * (q.u1 - q.u0), q.v0 + t * (q.v1 - q.v0)))
  } else {
    None
  }
}

///|
/// The point of a cell nearest `p`, as the patch's own parameters, looked for from `s`, `t`.
fn Net::nearest_from(
  self : Net,
  c : NetCell,
  p : @values.Vec3,
  s : Double,
  t : Double,
) -> (Double, Double, Double) {
  let patch = self.patches[c.patch]
  let (a, b) = (patch.u1 - patch.u0, patch.v1 - patch.v0)
  let mut s = s
  let mut t = t
  let mut j = patch.jet(s, t)
  let mut d = j.p.dist(p)
  for _ in 0..<40 {
    let r = j.p - p
    let (u, v) = (j.u.scale(a), j.v.scale(b))
    let (gs, gt) = (r.dot(u), r.dot(v))
    // held at an end it wants to leave by
    let hs = (s <= c.s0 && gs > 0.0) || (s >= c.s1 && gs < 0.0)
    let ht = (t <= c.t0 && gt > 0.0) || (t >= c.t1 && gt < 0.0)
    let e = u.dot(u)
    let g = v.dot(v)
    let f = u.dot(v)
    let mut x = e + r.dot(j.uu) * a * a
    let mut y = f + r.dot(j.uv) * a * b
    let mut z = g + r.dot(j.vv) * b * b
    if !(x > 0.0) || !(z > 0.0) || !(x * z - y * y > 1.0e-6 * x * z) {
      x = e
      y = f
      z = g
    }
    // (at a pole one of the parameters moves nothing)
    let hs = hs || !(x > 0.0)
    let ht = ht || !(z > 0.0)
    let (ds, dt) = if hs && ht {
      (0.0, 0.0)
    } else if hs {
      (0.0, -gt / z)
    } else if ht {
      (-gs / x, 0.0)
    } else {
      let det = x * z - y * y
      (-(gs * z - gt * y) / det, -(x * gt - y * gs) / det)
    }
    let mut k = 1.0
    let mut moved = false
    for _ in 0..<30 {
      let s1 = clamp(s + k * ds, c.s0, c.s1)
      let t1 = clamp(t + k * dt, c.t0, c.t1)
      let step = (s1 - s).abs() + (t1 - t).abs()
      if step <= 1.0e-16 {
        break
      }
      let q = patch.jet(s1, t1)
      let e = q.p.dist(p)
      // (at the bottom the distance no longer tells)
      if e < d || (step < 1.0e-6 && e <= d + 1.0e-14 * (1.0 + p.len())) {
        s = s1
        t = t1
        j = q
        d = e
        moved = step > 1.0e-15
        break
      }
      k *= 0.5
    }
    if !moved {
      break
    }
  }
  (s, t, d)
}

///|
/// The patch nearest `p`, the point of its square and the distance.
fn Net::closest(
  self : Net,
  p : @values.Vec3,
) -> (Int32, Double, Double, Double) {
  let mut first = 0
  let mut near = inf
  for i, c in self.cells {
    let d = c.c.dist(p)
    if d < near {
      near = d
      first = i
    }
  }
  let mut best = inf
  let mut at = (0, 0.0, 0.0)
  let see = (i : Int32) => {
    let c = self.cells[i]
    let (s, t, d) = self.nearest_in(c, p)
    if d < best {
      best = d
      at = (c.patch, s, t)
    }
  }
  see(first)
  for i, c in self.cells {
    if i != first && c.may_beat(p, best) {
      see(i)
    }
  }
  (at.0, at.1, at.2, best)
}

///|
fn Net::foot(self : Net, p : @values.Vec3) -> NetFoot {
  if self.last.val is Some((q, f)) && q == p {
    return f
  }
  let (i, s, t, best) = self.closest(p)
  let at = (i, s, t)
  let patch = self.patches[at.0]
  let j = patch.jet(at.1, at.2)
  let u = patch.u0 + at.1 * (patch.u1 - patch.u0)
  let v = patch.v0 + at.2 * (patch.v1 - patch.v0)
  let u = if at.1 == 0.0 {
    patch.u0
  } else if at.1 == 1.0 {
    patch.u1
  } else {
    u
  }
  let v = if at.2 == 0.0 {
    patch.v0
  } else if at.2 == 1.0 {
    patch.v1
  } else {
    v
  }
  let n = j.normal()
  let r = p - j.p
  let (e, f, g) = (j.u.dot(j.u), j.u.dot(j.v), j.v.dot(j.v))
  let det = e * g - f * f
  let (x, y) = (r.dot(j.u), r.dot(j.v))
  let a = (x * g - y * f) / det
  let b = (e * y - f * x) / det
  let out = (u : Double, lo : Double, hi : Double, turn : Double, a : Double) => {
    turn < 4.0 && ((u == lo && a < 0.0) || (u == hi && a > 0.0))
  }
  let pu = out(u, self.lo.x, self.hi.x, self.turn.x, a)
  let pv = out(v, self.lo.y, self.hi.y, self.turn.y, b)
  let past : @values.Vec2 = if pu || pv {
    { x: a, y: b, }
  } else {
    @values.vec2_zero
  }
  let foot = { u, v, j, n, off: r.dot(n), past, far: best, }
  self.last.val = Some((p, foot))
  foot
}

///|
/// The angles of parameters.
fn Net::angles(self : Net, u : Double, v : Double) -> @values.Vec2 {
  {
    x: self.turn.x * ((u - self.lo.x) / (self.hi.x - self.lo.x)),
    y: self.turn.y * ((v - self.lo.y) / (self.hi.y - self.lo.y)),
  }
}

///|
/// The angles `th` of a curve whose middle is at `middle`, in the turn the middle is in, and on
/// the seam where they pass it by no more than a curve's own error: a curve that ends on the
/// seam ends on its own side of it.
fn Net::held(
  self : Net,
  th : @values.Vec2,
  middle : @values.Vec2,
) -> @values.Vec2 {
  let one = (th : Double, middle : Double, turn : Double, rho : Double) => {
    if !(turn > 4.0) {
      return th
    }
    let slack = 1.0e-4 / dmax(rho, 1.0e-9)
    // (a curve along the seam has its middle there too, and is on the side it says)
    let th = if middle >= -slack && middle <= TAU + slack {
      th
    } else {
      th + (near_angle(middle, PI) - middle)
    }
    if (th < 0.0 && th >= -slack) || (th > TAU && th <= TAU + slack) {
      clamp(th, 0.0, TAU)
    } else {
      th
    }
  }
  {
    x: one(th.x, middle.x, self.turn.x, self.rho.x),
    y: one(th.y, middle.y, self.turn.y, self.rho.y),
  }
}

///|
/// The parameters at angles, within the net, and how far past its open ends they lie.
fn Net::params(self : Net, th : @values.Vec2) -> (@values.Vec2, @values.Vec2) {
  let one = (th : Double, turn : Double, lo : Double, hi : Double) => {
    let th = if turn > 4.0 && (th < -1.0e-9 || th > TAU + 1.0e-9) {
      near_angle(th, PI)
    } else {
      th
    }
    let u = lo + th / turn * (hi - lo)
    let c = clamp(u, lo, hi)
    (c, if turn > 4.0 { 0.0 } else { u - c })
  }
  let (u, a) = one(th.x, self.turn.x, self.lo.x, self.hi.x)
  let (v, b) = one(th.y, self.turn.y, self.lo.y, self.hi.y)
  ({ x: u, y: v, }, { x: a, y: b, })
}

///|
/// The plane an open net lies in to within rounding, as the flat sides of a swept body do, its
/// normal the net's own. (The net stays the record's, with its parameters.)
fn Net::level(self : Net) -> Srf? {
  if self.turn.x > 4.0 || self.turn.y > 4.0 {
    return None
  }
  let middle = self.jet(
    0.5 * (self.lo.x + self.hi.x),
    0.5 * (self.lo.y + self.hi.y),
  )
  guard unit(middle.u.cross(middle.v)) is Some(n) && unit(middle.u) is Some(x) else {
    return None
  }
  for row in self.rows {
    for h in row {
      if !((vec3_of(h) - middle.p).dot(n).abs() <= 1.0e-9) {
        return None
      }
    }
  }
  // (nowhere folded back on itself)
  for p in self.patches {
    for i in 0..<25 {
      let j = p.jet(0.25 * (i % 5).to_double(), 0.25 * (i / 5).to_double())
      if !(j.u.cross(j.v).dot(n) > 0.0) {
        return None
      }
    }
  }
  Some(Plane(o=middle.p, x~, y=n.cross(x), n~))
}

///|
/// The point at parameters within the net.
fn Net::jet(self : Net, u : Double, v : Double) -> Jet {
  // a hair outside, by rounding, no patch would be found
  let u = clamp(u, self.lo.x, self.hi.x)
  let v = clamp(v, self.lo.y, self.hi.y)
  let mut k = 0
  for i, p in self.patches {
    if u >= p.u0 && v >= p.v0 {
      k = i
    }
  }
  let p = self.patches[k]
  p.jet(
    clamp((u - p.u0) / (p.u1 - p.u0), 0.0, 1.0),
    clamp((v - p.v0) / (p.v1 - p.v0), 0.0, 1.0),
  )
}

///|
fn Net::chart(
  self : Net,
  p : @values.Vec3,
  near : @values.Vec2,
) -> @values.Vec2 {
  let th = match self.here(p, near) {
    Some((u, v)) => self.angles(u, v)
    None => {
      let f = self.foot(p)
      self.angles(f.u + f.past.x, f.v + f.past.y)
    }
  }
  // (past the end of an open net, however far, is not round to its other end)
  let one = (th : Double, near : Double, turn : Double) => {
    if turn > 4.0 {
      near_angle(th, near)
    } else {
      th
    }
  }
  {
    x: self.rho.x * one(th.x, near.x, self.turn.x),
    y: self.rho.y * one(th.y, near.y, self.turn.y),
  }
}

///|
fn Net::lift(self : Net, q : @values.Vec2) -> @values.Vec3 {
  let (at, past) = self.params({ x: q.x / self.rho.x, y: q.y / self.rho.y, })
  let j = self.jet(at.x, at.y)
  along(along(j.p, past.x, j.u), past.y, j.v)
}

///|
/// How the surface bends away from its normal along the unit tangent `d` at `p`.
fn Net::bend(self : Net, p : @values.Vec3, d : @values.Vec3) -> Double {
  let f = self.foot(p)
  let (a, b) = f.j.along(d)
  -(a * a * f.j.uu.dot(f.n) +
  2.0 * a * b * f.j.uv.dot(f.n) +
  b * b * f.j.vv.dot(f.n))
}

///|
/// The parameters' rates along a tangent.
fn Jet::along(self : Jet, d : @values.Vec3) -> (Double, Double) {
  let (e, f, g) = (self.u.dot(self.u), self.u.dot(self.v), self.v.dot(self.v))
  let det = e * g - f * f
  let (x, y) = (d.dot(self.u), d.dot(self.v))
  ((x * g - y * f) / det, (e * y - f * x) / det)
}

///|
/// The way the distance from the net grows fastest: its normal, turned a little past an open
/// end, where the straight lines the net runs on by turn with the end they start from.
fn Net::grad(self : Net, p : @values.Vec3) -> @values.Vec3 {
  let f = self.foot(p)
  let (x, y) = (f.past.x, f.past.y)
  if x == 0.0 && y == 0.0 {
    return f.n
  }
  let held = (u : Double, x : Double, lo : Double, hi : Double, turn : Double) => {
    turn < 4.0 && ((u == lo && x < 0.0) || (u == hi && x > 0.0))
  }
  let hu = held(f.u, x, self.lo.x, self.hi.x, self.turn.x)
  let hv = held(f.v, y, self.lo.y, self.hi.y, self.turn.y)
  let j = f.j
  let mut n = f.n
  if hv && !hu {
    n = along(n, -(x * j.uu.dot(f.n) + y * j.uv.dot(f.n)) / j.u.dot(j.u), j.u)
  } else if hu && !hv {
    n = along(n, -(x * j.uv.dot(f.n) + y * j.vv.dot(f.n)) / j.v.dot(j.v), j.v)
  }
  unit_or_z(n)
}

///|
/// How far a point lies past the open ends of the net.
fn Net::past(self : Net, p : @values.Vec3) -> Double {
  let f = self.foot(p)
  f.past.x.abs() * f.j.u.len() + f.past.y.abs() * f.j.v.len()
}

///|
/// Whether a point lies past an open end of the net.
fn Net::beyond(self : Net, p : @values.Vec3) -> Bool {
  self.past(p) > 1.0e-3
}

///|
/// Where the piece `[t0, t1]` of a curve meets the net: stretches farther from the net than
/// they are long are out, and the rest is looked at in pieces short against its bends.
fn Net::curve(
  self : Net,
  c : Crv,
  t0 : Double,
  t1 : Double,
  eps : Double,
) -> Meets raise BooleanError {
  if along_field(c, t0, t1, p => self.foot(p).far, eps) {
    return Along
  }
  let at = near_stations(
    c,
    t0,
    t1,
    clamp(0.05 * self.round, 0.01, 2.0),
    p => {
      let f = self.foot(p)
      (f.j.p, f.far)
    },
    eps,
  )
  match
    curve_field(
      c,
      t0,
      t1,
      p => {
        let f = self.foot(p)
        (f.off, f.n)
      },
      1,
      eps,
      at~,
    ) {
    Along => Along
    At(ts) => At(ts.filter(t => self.foot(c.at(t)).far <= eps))
  }
}

///|
/// Where the line from `p` along the unit `d` meets the net, `None` where it grazes it or
/// meets its border.
fn Net::ray(self : Net, p : @values.Vec3, d : @values.Vec3) -> Array[Double]? {
  let x = unit_or_z(d.any_perp())
  let y = d.cross(x)
  let out : Array[(Double, @values.Vec3)] = []
  for patch in self.patches {
    let todo = [
      (
        patch.at.towards(x, x.dot(p)),
        patch.at.towards(y, y.dot(p)),
        0.0,
        1.0,
        0.0,
        1.0,
        0,
      ),
    ]
    while todo.pop() is Some((f, g, s0, s1, t0, t1, depth)) {
      if f.sign(1.0e-9) != 0 || g.sign(1.0e-9) != 0 {
        continue
      }
      // made nearly the parameters themselves by the inverse of their slopes at the middle
      let slopes = (f : Bern) => (f.slope(false), f.slope(true))
      let ((fu, fv), (gu, gv)) = (slopes(f), slopes(g))
      let mean = (b : Bern) => {
        b.c.fold(init=0.0, (a, x) => a + x) / b.c.length().to_double()
      }
      let (a, b, c, e) = (mean(fu), mean(fv), mean(gu), mean(gv))
      let det = a * e - b * c
      let one = det.abs() > 1.0e-12 &&
        ({
          let least = (p : Bern, q : Bern, x : Double, y : Double, z : Double) => {
            // |x p + y q - z| over the square
            let mut m = 0.0
            for i in 0..<p.c.length() {
              m = dmax(m, ((x * p.c[i] + y * q.c[i]) / det - z).abs())
            }
            m
          }
          least(fu, gu, e, -b, 1.0) + least(fv, gv, e, -b, 0.0) < 0.5 &&
          least(fu, gu, -c, a, 0.0) + least(fv, gv, -c, a, 1.0) < 0.5
        })
      if one {
        // at most one crossing: Newton finds it, in the cell or not
        let mut s = 0.5
        let mut t = 0.5
        let mut inside = false
        let mut settled = false
        // (every step at least halves what is left)
        for i in 0..<80 {
          let at = (h : Bern) => {
            let { s: bs, t: bt, .. } = room
            bernstein(h.du, s, bs)
            bernstein(h.dv, t, bt)
            let mut v = 0.0
            for i in 0..<(h.du + 1) {
              for j in 0..<(h.dv + 1) {
                v += h.c[i * (h.dv + 1) + j] * bs[3 * i] * bt[3 * j]
              }
            }
            v
          }
          let (vf, vg) = (at(f), at(g))
          let ds = -(e * vf - b * vg) / det
          let dt = -(a * vg - c * vf) / det
          s += ds
          t += dt
          if !(s > -1.0 && s < 2.0 && t > -1.0 && t < 2.0) {
            settled = true
            break
          }
          // (in a small cell rounding alone is more than 1e-13)
          if ds.abs() + dt.abs() < (if i < 60 { 1.0e-13 } else { 1.0e-7 }) {
            settled = true
            inside = s >= -1.0e-9 &&
              s <= 1.0 + 1.0e-9 &&
              t >= -1.0e-9 &&
              t <= 1.0 + 1.0e-9
            break
          }
        }
        if !settled {
          return None
        }
        if inside {
          let s = clamp(s0 + s * (s1 - s0), 0.0, 1.0)
          let t = clamp(t0 + t * (t1 - t0), 0.0, 1.0)
          let j = patch.jet(s, t)
          let u = patch.u0 + s * (patch.u1 - patch.u0)
          let v = patch.v0 + t * (patch.v1 - patch.v0)
          let near = (x : Double, lo : Double, hi : Double, l : Double) => {
            dmin(x - lo, hi - x) * l < 1.0e-5
          }
          if near(u, self.lo.x, self.hi.x, j.u.len()) ||
            near(v, self.lo.y, self.hi.y, j.v.len()) ||
            j.normal().dot(d).abs() < 1.0e-3 {
            return None
          }
          if !out.iter().any(q => q.1.dist(j.p) < 1.0e-7) {
            out.push(((j.p - p).dot(d), j.p))
          }
        }
        continue
      }
      if depth > 40 {
        return None
      }
      let second = depth % 2 == 1
      let (f0, f1) = f.halves(second)
      let (g0, g1) = g.halves(second)
      if second {
        let m = 0.5 * (t0 + t1)
        todo.push((f0, g0, s0, s1, t0, m, depth + 1))
        todo.push((f1, g1, s0, s1, m, t1, depth + 1))
      } else {
        let m = 0.5 * (s0 + s1)
        todo.push((f0, g0, s0, m, t0, t1, depth + 1))
        todo.push((f1, g1, m, s1, t0, t1, depth + 1))
      }
    }
  }
  Some(out.map(q => q.0))
}

///|
/// The homogeneous point of a B-spline at a parameter of its domain.
fn blossom(
  p : Int32,
  knots : Array[Double],
  ctrl : Array[@geom.HPoint],
  t : Double,
) -> @geom.HPoint {
  let n = ctrl.length()
  let mut k = p
  for i in p..<n {
    if knots[i] <= t && knots[i] < knots[i + 1] {
      k = i
    }
  }
  let d = Array::makei(p + 1, i => ctrl[k - p + i])
  for r in 1..<(p + 1) {
    for j in 0..<(p - r + 1) {
      let j = p - j
      let i = k - p + j
      let a = (t - knots[i]) / (knots[i + p - r + 1] - knots[i])
      let (x, y) = (d[j - 1], d[j])
      let m = (u : Double, v : Double) => u + a * (v - u)
      d[j] = { x: m(x.x, y.x), y: m(x.y, y.y), z: m(x.z, y.z), w: m(x.w, y.w), }
    }
  }
  d[p]
}

///|
/// The net's line at a parameter: `first`, the one along v at `u`.
fn Net::line(self : Net, first : Bool, at : Double) -> SplineCrv? {
  let (k, ctrl) = if first {
    (
      self.vk,
      Array::makei(self.rows[0].length(), j => {
        blossom(self.pu, self.uk, self.rows.map(row => row[j]), at)
      }),
    )
  } else {
    (self.uk, self.rows.map(row => blossom(self.pv, self.vk, row, at)))
  }
  SplineCrv::new(k, ctrl, true)
}

///|
/// Where a plane cuts the net along its own lines, exactly those; `None` when it doesn't.
fn Net::plane_lines(
  self : Net,
  p : Srf,
  eps : Double,
) -> Array[Section]? raise BooleanError {
  let r = self.rows
  let (nu, nv) = (r.length(), r[0].length())
  for i in 0..<nu {
    for j in 0..<nv {
      if (r[i][j].w * r[0][0].w - r[i][0].w * r[0][j].w).abs() >
        1.0e-12 * r[i][j].w * r[0][0].w {
        return None
      }
    }
  }
  let off = r.map(row => row.map(h => p.dist(vec3_of(h))))
  let level = (first : Bool) => {
    for i in 0..<nu {
      for j in 0..<nv {
        let o = if first { off[i][0] } else { off[0][j] }
        if (off[i][j] - o).abs() > 1.0e-9 {
          return false
        }
      }
    }
    true
  }
  for first in [true, false] {
    if !level(first) {
      continue
    }
    guard self.line(!first, if first { self.lo.y } else { self.lo.x })
      is Some(across) else {
      return None
    }
    let (lo, hi) = across.domain()
    guard curve_surface(Spline(across), lo, hi, p, eps) is At(ts) else {
      raise NotCovered("a spline surface that runs along a plane")
    }
    let out = []
    for t in ts {
      let (_, d, _) = across.at(t)
      let tangent = p.grad(across.at(t).0).dot(unit_or_z(d)).abs() < 1.0e-4
      if tangent &&
        !((if first { self.turn.x } else { self.turn.y }) > 4.0 ||
        (t > lo && t < hi)) {
        // an open net's outer line is an edge, and met as such
        continue
      }
      guard self.line(first, t) is Some(c) else { return None }
      let (t0, t1) = c.domain()
      out.push({
        crv: Spline(c),
        t0,
        t1,
        closed: (if first { self.turn.y } else { self.turn.x }) > 4.0,
        tangent,
        traced: false,
      })
    }
    return Some(out)
  }
  None
}

///|
/// The middle of a cell and points beside it. (A net and its mirror image cross right through
/// the middles.)
let cell_probes : Array[(Double, Double)] = [
  (0.5, 0.5),
  (0.2, 0.3),
  (0.85, 0.25),
  (0.3, 0.8),
  (0.7, 0.65),
]

///|
/// Whether two nets are one within `eps` over the region, as far as both reach, and whether
/// their normals agree.
fn Net::same(self : Net, o : Net, region : Box, eps : Double) -> Bool? {
  let mut seen = 0
  let mut side = 0.0
  for pair in [(self, o), (o, self)] {
    let (a, b) = pair
    for c in a.cells {
      if !region.holds(c.c, c.r) {
        continue
      }
      for at in cell_probes {
        let j = a.patches[c.patch].jet(
          c.s0 + at.0 * (c.s1 - c.s0),
          c.t0 + at.1 * (c.t1 - c.t0),
        )
        if !region.holds(j.p, 0.0) {
          continue
        }
        let f = b.foot(j.p)
        if !(f.far <= eps) {
          if f.u <= b.lo.x || f.u >= b.hi.x || f.v <= b.lo.y || f.v >= b.hi.y {
            // past an end of the other, which tells nothing
            continue
          }
          return None
        }
        let k = f.n.dot(j.normal())
        if k.abs() < 0.99 {
          return None
        }
        seen += 1
        if side == 0.0 {
          side = k
        }
      }
    }
  }
  if seen < 5 {
    None
  } else {
    Some(side > 0.0)
  }
}

///|
/// The polynomials at the nodes of an integral over [0, 1], by their degree.
let node_basis : Map[Int32, FixedArray[Double]] = Map([])

///|
/// Node `k` of an integral over `[0, end]`, as `integral` has them: the low one and the high
/// one of each pair in turn.
fn node(end : Double, k : Int32) -> Double {
  let c = 0.5 * (0.0 + end)
  let h = 0.5 * (end - 0.0)
  let g = gauss[k / 2].0
  if k % 2 == 0 {
    c - h * g
  } else {
    c + h * g
  }
}

///|
/// The polynomials of degree `d` at each node over [0, 1], one node after another.
fn nodes_of_degree(d : Int32) -> FixedArray[Double] {
  node_basis.get_or_init(d, () => {
    let size = 3 * (d + 1)
    let nodes = 2 * gauss.length()
    let out = FixedArray::make(nodes * size, 0.0)
    for k in 0..<nodes {
      bernstein(d, node(1.0, k), out, at=k * size)
    }
    out
  })
}

///|
/// The sums of each row of the four nets with the polynomials `bt` (from `from`) and their
/// first derivatives, eight numbers for each row, into `out` from `at`.
fn NetPatch::row_sums(
  self : NetPatch,
  bt : FixedArray[Double],
  from : Int32,
  out : FixedArray[Double],
  at : Int32,
) -> Unit {
  let (n, m) = (self.at.x.du, self.at.x.dv)
  let one = (c : Array[Double], at : Int32) => {
    let mut l = 0
    for i in 0..<(n + 1) {
      let mut x = 0.0
      let mut y = 0.0
      for j in 0..<(m + 1) {
        let k = c[l]
        l += 1
        x += k * bt[from + 3 * j]
        y += k * bt[from + 3 * j + 1]
      }
      out[at + 8 * i] = x
      out[at + 8 * i + 1] = y
    }
  }
  one(self.at.x.c, at)
  one(self.at.y.c, at + 2)
  one(self.at.z.c, at + 4)
  one(self.at.w.c, at + 6)
}

///|
/// The integral of the flux of the position from `o`, and of the area, over `[0, end]` of
/// the second parameter at `s` of the first (`second`), or the other way round. The same
/// sums, in the same order, as over `jet`; those that don't change along the line, or from
/// one line to the next, are made once.
fn NetPatch::along_line(
  self : NetPatch,
  s : Double,
  end : Double,
  second : Bool,
  o : @values.Vec3,
) -> (Double, Double, @values.Vec3) {
  let (n, m) = (self.at.x.du, self.at.x.dv)
  let nodes = 2 * gauss.length()
  let size = 8 * (n + 1)
  let whole = end == 1.0
  let (a, b) = (1.0 / (self.u1 - self.u0), 1.0 / (self.v1 - self.v0))
  // the rows' sums at each node
  let ready = if !(second && whole) {
    None
  } else if self.whole is Some(r) {
    Some(r)
  } else {
    let bt = nodes_of_degree(m)
    let r = FixedArray::make(nodes * size, 0.0)
    for k in 0..<nodes {
      self.row_sums(bt, k * 3 * (m + 1), r, k * size)
    }
    self.whole = Some(r)
    Some(r)
  }
  let across = if !second && whole { Some(nodes_of_degree(n)) } else { None }
  let q = room.sums
  if second {
    bernstein(n, s, room.s)
  } else {
    bernstein(m, s, room.t)
    self.row_sums(room.t, 0, room.rows, 0)
  }
  let at_node = (k : Int32) => {
    let (rows, from) = match ready {
      Some(r) => (r, k * size)
      None => {
        if second {
          bernstein(m, node(end, k), room.t)
          self.row_sums(room.t, 0, room.rows, 0)
        }
        (room.rows, 0)
      }
    }
    let (bs, of) = match across {
      Some(b) => (b, k * 3 * (n + 1))
      None => {
        if !second {
          bernstein(n, node(end, k), room.s)
        }
        (room.s, 0)
      }
    }
    for c in 0..<4 {
      let mut a = 0.0
      let mut u = 0.0
      let mut v = 0.0
      for i in 0..<(n + 1) {
        let x = rows[from + 8 * i + 2 * c]
        let b0 = bs[of + 3 * i]
        a += b0 * x
        u += bs[of + 3 * i + 1] * x
        v += b0 * rows[from + 8 * i + 2 * c + 1]
      }
      q[3 * c] = a
      q[3 * c + 1] = u
      q[3 * c + 2] = v
    }
    let k = 1.0 / q[9]
    let p = @values.vec3(q[0] * k, q[3] * k, q[6] * k)
    let u = along(@values.vec3(q[1], q[4], q[7]), -q[10], p).scale(k)
    let v = along(@values.vec3(q[2], q[5], q[8]), -q[11], p).scale(k)
    let n = u.scale(a).cross(v.scale(b))
    ((p - o).dot(n), n.len(), n)
  }
  let mut x = 0.0
  let mut y = 0.0
  let mut z = @values.vec3_zero
  for i, g in gauss {
    let p = at_node(2 * i)
    let q = at_node(2 * i + 1)
    x += g.1 * (p.0 + q.0)
    y += g.1 * (p.1 + q.1)
    z = along(z, g.1, p.2 + q.2)
  }
  let h = 0.5 * (end - 0.0)
  (x * h, y * h, z.scale(h))
}

///|
/// The flux of the position from `o`, and the area, of the net's strip from its first line
/// to the parameters' own, for each unit of the other parameter.
fn Net::strip(
  self : Net,
  u : Double,
  v : Double,
  second : Bool,
  o : @values.Vec3,
) -> (Double, Double, @values.Vec3) {
  let mut flux = 0.0
  let mut area = 0.0
  let mut sum = @values.vec3_zero
  for p in self.patches {
    // the patches the strip runs through
    let (a0, a1, b0, b1, at, to) = if second {
      (p.u0, p.u1, p.v0, p.v1, u, v)
    } else {
      (p.v0, p.v1, p.u0, p.u1, v, u)
    }
    let last = if second { self.hi.x } else { self.hi.y }
    if !(at >= a0 && (at < a1 || (a1 == last && at <= a1))) || to <= b0 {
      continue
    }
    let end = (dmin(to, b1) - b0) / (b1 - b0)
    let s = (at - a0) / (a1 - a0)
    let (x, y, n) = p.along_line(s, end, second, o)
    flux += x * (b1 - b0)
    area += y * (b1 - b0)
    sum = along(sum, b1 - b0, n)
  }
  (flux, area, sum)
}
