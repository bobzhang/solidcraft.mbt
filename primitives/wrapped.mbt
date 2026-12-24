// Ported from the `Wrap` of crates/feature-plastic/src/emboss.rs (`wrapped_loop`,
// `exact_piece`, `fitted`, `pcurve`, `fit_spans`, `derivative_bounds`, `crossings`): a profile
// laid round a cylinder, as a solid of its own between two radii.

///|
/// The most cubic pieces one fitted edge or (u, v) curve takes.
const MOST_SPANS : Double = 512.0

///|
/// And all of one profile's together.
const MOST_SPANS_IN_ALL : Int32 = 50000

///|
/// How far a fitted edge may stray: a quarter of the body's tolerance.
const WRAP_FIT : Double = 5.0e-6

///|
/// Longer than this off the axis or the way round it, a line is slanted.
const UPRIGHT_TOL : Double = 1.0e-9

///|
/// The wrap: the point at arc length s round the wall of radius `r` and height z is
/// `o + z * up + radius * (cos(s / r) * x + sin(s / r) * y)`.
priv struct Wrap {
  o : Vec3
  x : Vec3
  y : Vec3
  up : Vec3
  r : Double
  mut spans : Int32
}

///|
fn too_detailed() -> PrimitiveError {
  Failed("the profiles are too detailed to wrap")
}

///|
fn Wrap::at(self : Wrap, p : Vec2, radius : Double) -> Vec3 {
  let t = p.x / self.r
  self.o +
  self.up.scale(p.y) +
  (self.x.scale(@det.cos(t)) + self.y.scale(@det.sin(t))).scale(radius)
}

///|
fn Wrap::take(self : Wrap, n : Int32) -> Unit raise PrimitiveError {
  self.spans -= n
  if self.spans < 0 {
    raise too_detailed()
  }
}

///|
/// The control points of a segment that is a polynomial curve.
fn seg_controls(s : Seg2) -> Array[Vec2]? {
  match s {
    Line(a~, b~) => Some([a, b])
    Cubic(p0~, p1~, p2~, p3~) => Some([p0, p1, p2, p3])
    Bezier(p) => Some(p)
    Arc(_) | Conic(_) => None
  }
}

///|
/// The rate of change of the segment's point with its own parameter.
fn seg_rate(s : Seg2, t : Double) -> Vec2 {
  match s {
    Arc(radius~, start~, sweep~, ..) => {
      let a = start + t * sweep
      let m = radius * sweep
      { x: -m * @det.sin(a), y: m * @det.cos(a), }
    }
    Conic(a~, apex~, b~, w~) => {
      let n = (q0 : Double, q1 : Double, q2 : Double) => {
        let s = 1.0 - t
        (
          s * s * q0 + 2.0 * s * t * q1 + t * t * q2,
          2.0 * (s * (q1 - q0) + t * (q2 - q1)),
        )
      }
      let (d, dd) = n(1.0, w, 1.0)
      let one = (a : Double, m : Double, b : Double) => {
        let (p, dp) = n(a, w * m, b)
        (dp * d - p * dd) / (d * d)
      }
      { x: one(a.x, apex.x, b.x), y: one(a.y, apex.y, b.y), }
    }
    _ => {
      guard seg_controls(s) is Some(p) && p.length() > 1 else {
        return { x: 0.0, y: 0.0, }
      }
      let degree = (p.length() - 1).to_double()
      let mut row = Array::makei(p.length() - 1, i => {
        (p[i + 1] - p[i]).scale(degree)
      })
      while row.length() > 1 {
        row = Array::makei(row.length() - 1, i => {
          row[i] + (row[i + 1] - row[i]).scale(t)
        })
      }
      row[0]
    }
  }
}

///|
/// Bounds on the size of a segment's derivatives 1 to 4 in its own parameter; `None` for a
/// conic whose weight is not positive.
fn derivative_bounds(s : Seg2) -> Array[Double]? {
  let b = match s {
    Line(a~, b~) => [b.dist(a), 0.0, 0.0, 0.0]
    Arc(radius~, sweep~, ..) => {
      let s = sweep.abs()
      [radius * s, radius * s * s, radius * s * s * s, radius * s * s * s * s]
    }
    Conic(a~, apex~, b~, w~) => {
      if !finite(w) || w <= 0.0 {
        return None
      }
      let (q1, q2) = ((apex - a).scale(w), b - a)
      let b0 = fmax((apex - a).len(), q2.len())
      let n1 = fmax(q1.scale(2.0).len(), (q2 - q1).scale(2.0).len())
      let n2 = (q2 - q1.scale(2.0)).scale(2.0).len()
      let (d1, d2) = (2.0 * (w - 1.0).abs(), 4.0 * (w - 1.0).abs())
      let dmin = fmin(0.5 * (1.0 + w), 1.0)
      let b1 = (n1 + d1 * b0) / dmin
      let b2 = (n2 + 2.0 * d1 * b1 + d2 * b0) / dmin
      let b3 = (3.0 * d1 * b2 + 3.0 * d2 * b1) / dmin
      let b4 = (4.0 * d1 * b3 + 6.0 * d2 * b2) / dmin
      [b1, b2, b3, b4]
    }
    Cubic(..) | Bezier(_) => {
      let out = [0.0, 0.0, 0.0, 0.0]
      let mut diffs = seg_controls(s).unwrap_or([])
      let mut factor = 1.0
      for k in 0..<4 {
        let degree = diffs.length() - 1
        if degree <= 0 {
          break
        }
        factor *= degree.to_double()
        let row = diffs
        diffs = Array::makei(degree, i => row[i + 1] - row[i])
        out[k] = factor * diffs.fold(init=0.0, (m, d) => fmax(m, d.len()))
      }
      out
    }
  }
  if b.all(finite) {
    Some(b)
  } else {
    None
  }
}

///|
/// The same of its first coordinate alone, the way round the wall.
fn across_bounds(s : Seg2) -> Array[Double]? {
  let flat = (p : Vec2) => ({ x: p.x, y: 0.0, } : Vec2)
  derivative_bounds(
    match s {
      Arc(_) => s
      Line(a~, b~) => Line(a=flat(a), b=flat(b))
      Cubic(p0~, p1~, p2~, p3~) =>
        Cubic(p0=flat(p0), p1=flat(p1), p2=flat(p2), p3=flat(p3))
      Conic(a~, apex~, b~, w~) =>
        Conic(a=flat(a), apex=flat(apex), b=flat(b), w~)
      Bezier(p) => Bezier(p.map(flat))
    },
  )
}

///|
/// How many even cubic pieces keep a Hermite fit whose fourth derivative is at most `m` within
/// `room`, over the part `of` of the segment.
fn hermite_spans(m : Double, room : Double, of : Double) -> Int32? {
  if !(room > 0.0) {
    return None
  }
  let n = (of * @det.powf(3.0.sqrt() * m / (384.0 * room), 0.25)).ceil()
  let n = fmax(n, 1.0)
  if finite(n) && n <= MOST_SPANS {
    Some(n.to_int())
  } else {
    None
  }
}

///|
/// The parameters in (0, 1) where the segment's first coordinate is `x`.
fn seg_crossings(s : Seg2, x : Double) -> Array[Double] {
  let out : Array[Double] = []
  match s {
    Line(a~, b~) => if b.x != a.x { out.push((x - a.x) / (b.x - a.x)) }
    Arc(center~, radius~, start~, sweep~) => {
      let k = (x - center.x) / radius
      if k.abs() <= 1.0 && sweep != 0.0 {
        let phi = @det.acos(k)
        let tau = 2.0 * PI
        let (lo, hi) = if sweep > 0.0 {
          (start, start + sweep)
        } else {
          (start + sweep, start)
        }
        for base in [phi, -phi] {
          let mut m = ((lo - base) / tau).floor()
          while base + m * tau <= hi && out.length() < 8 {
            out.push((base + m * tau - start) / sweep)
            m += 1.0
          }
        }
      }
    }
    Conic(a~, apex~, b~, w~) =>
      bernstein_roots([a.x - x, w * (apex.x - x), b.x - x], 0.0, 1.0, out, {
        val: 4096,
      })
    Cubic(..) | Bezier(_) =>
      bernstein_roots(
        seg_controls(s).unwrap_or([]).map(p => p.x - x),
        0.0,
        1.0,
        out,
        { val: 4096, },
      )
  }
  out.filter(t => finite(t) && t > 1.0e-12 && t < 1.0 - 1.0e-12)
}

///|
/// The roots of the polynomial with Bernstein coefficients `c` over `lo` to `hi`, by halving
/// where they change sign.
fn bernstein_roots(
  c : Array[Double],
  lo : Double,
  hi : Double,
  out : Array[Double],
  budget : Ref[Int32],
) -> Unit {
  if c.is_empty() || c.all(x => x > 0.0) || c.all(x => x < 0.0) {
    return
  }
  if hi - lo < 1.0e-13 || budget.val == 0 {
    let t = 0.5 * (lo + hi)
    if !(out.last() is Some(l) && t - l <= 1.0e-10) {
      out.push(t)
    }
    return
  }
  budget.val -= 1
  let mut row = c
  let left = []
  let right = []
  while !row.is_empty() {
    left.push(row[0])
    right.push(row[row.length() - 1])
    let last = row
    row = Array::makei(last.length() - 1, i => 0.5 * (last[i] + last[i + 1]))
  }
  let mid = 0.5 * (lo + hi)
  bernstein_roots(left, lo, mid, out, budget)
  bernstein_roots(right.rev(), mid, hi, out, budget)
}

///|
/// A box round a segment.
fn seg_box(s : Seg2) -> (Vec2, Vec2) {
  let points = match s {
    Arc(center~, radius~, start~, sweep~) => {
      let v = [@geom.seg_start(s), @geom.seg_end(s)]
      let (lo, hi) = if sweep >= 0.0 {
        (start, start + sweep)
      } else {
        (start + sweep, start)
      }
      let mut k = (lo / (PI / 2.0)).ceil()
      while k * (PI / 2.0) <= hi && v.length() < 8 {
        v.push(center + @geom.from_angle(k * (PI / 2.0)).scale(radius))
        k += 1.0
      }
      v
    }
    Conic(a~, apex~, b~, ..) => [a, apex, b]
    _ => seg_controls(s).unwrap_or([])
  }
  let mut lo : Vec2 = { x: @double.infinity, y: @double.infinity, }
  let mut hi : Vec2 = { x: @double.neg_infinity, y: @double.neg_infinity, }
  for p in points {
    lo = { x: fmin(lo.x, p.x), y: fmin(lo.y, p.y), }
    hi = { x: fmax(hi.x, p.x), y: fmax(hi.y, p.y), }
  }
  (lo, hi)
}

///|
/// The two ends of the solid: the cylinder at one radius, its angles from `from` (radians), in
/// arcs of `phi`, each `k` long in u.
priv struct WrapCap {
  face : Turned
  radius : Double
  from : Double
  phi : Double
  k : Double
}

///|
/// u at the angle `theta` from the frame of the wrap: on an arc of sweep φ,
/// `tan(ψ/2 − φ/4) = tan(φ/4)(2t − 1)`. And its rate of change.
fn WrapCap::u(self : WrapCap, theta : Double) -> (Double, Double) {
  let theta = theta - self.from
  let j = (theta / self.phi + 1.0e-12).floor()
  let psi = fmin(fmax(theta - j * self.phi, 0.0), self.phi)
  let half = @det.tan(0.25 * self.phi)
  let c = @det.cos(0.5 * psi - 0.25 * self.phi)
  (
    self.k * (j + 0.5 * (@det.tan(0.5 * psi - 0.25 * self.phi) / half + 1.0)),
    self.k / (4.0 * half * c * c),
  )
}

///|
fn Wrap::cap(self : Wrap, radius : Double, lo : Vec2, hi : Vec2) -> WrapCap? {
  let pad = BODY_TOL * 100.0
  let (a0, a1) = (lo.x / self.r, hi.x / self.r)
  let pad_u = fmin(pad / self.r, 0.5 * (2.0 * PI * (1.0 - 1.0e-8) - (a1 - a0)))
  if !(pad_u > 0.0) {
    return None
  }
  let from = a0 - pad_u
  let turn = a1 - a0 + 2.0 * pad_u
  let (c, s) = (@det.cos(from), @det.sin(from))
  let frame = Placement::new(
    self.o,
    self.x.scale(c) + self.y.scale(s),
    self.y.scale(c) - self.x.scale(s),
  )
  let line = LineCurve::new(self.o + times(frame.x, radius), self.up, 1.0, {
    lo: lo.y - pad,
    hi: hi.y + pad,
  })
  guard turned_face(Cylinder(radius~), frame, turn * 180.0 / PI, Straight(line))
    is Some(face) else {
    return None
  }
  let pieces = (face.net.rows.length() - 1) / 2
  let span = face.net.u()
  if pieces < 1 || span.lo != 0.0 {
    return None
  }
  let n = pieces.to_double()
  Some({ face, radius, from, phi: turn / n, k: span.hi / n, })
}

///|
/// The part of a curve of quadratic pieces between two of its parameters, on the same
/// parameters.
fn Nurb::part(self : Nurb, from : Double, to : Double) -> Nurb? {
  let p = self.degree
  let pieces = (self.points.length() - 1) / p
  let knots = Array::make(p + 1, from)
  let points : Array[HPoint] = []
  for piece in 0..<pieces {
    let a = at(self.knots, piece * p + 1)
    let b = at(self.knots, (piece + 1) * p + 1)
    if b <= from || a >= to {
      continue
    }
    let mut row = Array::makei(p + 1, i => self.point(piece * p + i))
    let mut start = a
    if from > a {
      row = @geom.bezier_split(row, (from - a) / (b - a)).1
      start = from
    }
    let end = fmin(b, to)
    if to < b {
      row = @geom.bezier_split(row, (to - start) / (b - start)).0
    }
    if points.is_empty() {
      points.append(row)
    } else {
      points.append(row[1:].to_owned())
    }
    for _ in 0..<p {
      knots.push(end)
    }
  }
  guard knots.last() is Some(end) && points.length() > p else { return None }
  knots.push(end)
  Some({ degree: p, knots, points, rational: true, })
}

///|
/// The wrap of a segment along the axis or round the wall on one cap: its edge, whether the
/// loop runs along it, and its (u, v) curve there.
fn Wrap::exact_edge(
  self : Wrap,
  cap : WrapCap,
  p : Vec2,
  q : Vec2,
) -> (EdgeCurve, Bool, Nurb?)? {
  let (up, _) = cap.u(p.x / self.r)
  if (q.x - p.x).abs() <= UPRIGHT_TOL {
    guard LineCurve::segment(self.at(p, cap.radius), self.at(q, cap.radius))
      is Some(line) else {
      return None
    }
    let trim = uv_line({ x: up, y: p.y, }, { x: up, y: q.y, }, line.knots)
    return Some((Straight(line), true, trim))
  }
  let (uq, _) = cap.u(q.x / self.r)
  let along = up < uq
  let (lo, hi) = if along { (up, uq) } else { (uq, up) }
  guard cap.face.net.ring_at(p.y).part(lo, hi) is Some(nurb) else {
    return None
  }
  let { x, y, .. } = cap.face.frame
  let angle = (s : Double) => (s / self.r - cap.from) * 180.0 / PI
  let ring : Ring = {
    frame: Placement::new(self.o + self.up.scale(p.y), x, y),
    radius: cap.radius,
    arc: { lo: angle(fmin(p.x, q.x)), hi: angle(fmax(p.x, q.x)), },
    nurb,
  }
  let trim = uv_line({ x: lo, y: p.y, }, { x: hi, y: p.y, }, { lo, hi, })
  Some((Round(ring), along, trim))
}

///|
/// The (u, v) curve of a fitted edge on a cap (`pcurve`): cubic pieces through the places and
/// rates at breaks that include every end of the cap's arcs the segment crosses.
fn Wrap::cap_curve(
  self : Wrap,
  cap : WrapCap,
  s : Seg2,
  q : Vec2,
) -> Nurb raise PrimitiveError {
  guard derivative_bounds(s) is Some([_, _, _, b4]) &&
    across_bounds(s) is Some([t1, t2, t3, t4]) else {
    raise Failed("a profile curve whose shape cannot be bounded")
  }
  let r = self.r
  let (t1, t2, t3, t4) = (t1 / r, t2 / r, t3 / r, t4 / r)
  let t = @det.tan(0.25 * cap.phi)
  let sq = 1.0 + t * t
  let (g1, g2, g3, g4) = (
    sq / (4.0 * t),
    0.25 * sq,
    (2.0 * sq * sq + 4.0 * sq * t * t) / (16.0 * t),
    0.25 * (2.0 * sq * sq + sq * t * t),
  )
  let u4 = g1 * t4 +
    g2 * (4.0 * t1 * t3 + 3.0 * t2 * t2) +
    6.0 * g3 * t1 * t1 * t2 +
    g4 * t1 * t1 * t1 * t1
  let m = cap.radius * 4.0 * t * u4 + b4
  let cuts = [0.0]
  let (lo, hi) = seg_box(s)
  let mut k = ((lo.x / r - cap.from) / cap.phi).ceil()
  while k * cap.phi + cap.from <= hi.x / r && cuts.length() < 64 {
    cuts.append(seg_crossings(s, (k * cap.phi + cap.from) * r))
    k += 1.0
  }
  cuts.sort()
  cuts.push(1.0)
  let breaks = [0.0]
  for i in 1..<cuts.length() {
    let (a, z) = (breaks[breaks.length() - 1], cuts[i])
    if z - a < 1.0e-10 {
      continue
    }
    guard hermite_spans(m, WRAP_FIT, z - a) is Some(n) else {
      raise Failed("a profile curve is too detailed to wrap")
    }
    for i in 1..<=n {
      breaks.push(
        if i == n {
          z
        } else {
          a + (z - a) * i.to_double() / n.to_double()
        },
      )
    }
  }
  self.take(breaks.length())
  hermite(breaks, (t, last) => {
    let c = if last { q } else { @geom.seg_point_at(s, t) }
    let d = seg_rate(s, t)
    let (u, du) = cap.u(c.x / r)
    ({ x: u, y: c.y, z: 0.0, }, { x: du * d.x / r, y: d.y, z: 0.0, })
  })
}

///|
/// The cubic spline through the points and rates `f` gives at the breaks.
fn hermite(
  breaks : Array[Double],
  f : (Double, Bool) -> (Vec3, Vec3),
) -> Nurb raise PrimitiveError {
  let last = breaks.length() - 1
  let knots = Array::make(4, breaks[0])
  let points = []
  for i, t in breaks {
    let (p, d) = f(t, i == last)
    if !finite_vec(p) || !finite_vec(d) {
      raise Failed("a profile curve that does not evaluate")
    }
    if i > 0 {
      points.push(p - d.scale((t - breaks[i - 1]) / 3.0))
    }
    if i == 0 || i == last {
      points.push(p)
    }
    if i < last {
      points.push(p + d.scale((breaks[i + 1] - t) / 3.0))
      if i > 0 {
        knots.append([t, t])
      }
    }
  }
  for _ in 0..<4 {
    knots.push(breaks[last])
  }
  {
    degree: 3,
    knots,
    points: points.map(p => weighted(p, 1.0)),
    rational: false,
  }
}

///|
/// The wrap of a curved or slanted segment at the radii of the two caps: cubic splines on the
/// same parameters (`fitted`).
fn Wrap::fitted_edges(
  self : Wrap,
  near : WrapCap,
  far : WrapCap,
  s : Seg2,
  q : Vec2,
) -> (Nurb, Nurb) raise PrimitiveError {
  let r = self.r
  let room = WRAP_FIT / fmax(far.radius / r, 1.0) - @geom.seg_end(s).dist(q)
  guard derivative_bounds(s) is Some([_, _, _, b4]) &&
    across_bounds(s) is Some([s1, s2, s3, _]) else {
    raise Failed("a profile curve whose shape cannot be bounded")
  }
  let m = 2.0 * b4 +
    (4.0 * s1 * s3 + 3.0 * s2 * s2) / r +
    6.0 * s1 * s1 * s2 / (r * r) +
    s1 * s1 * s1 * s1 / (r * r * r)
  guard hermite_spans(m, room, 1.0) is Some(n) else {
    raise Failed("a profile curve is too detailed to wrap")
  }
  self.take(n)
  let breaks = Array::makei(n + 1, i => {
    if i == n {
      1.0
    } else {
      i.to_double() * (1.0 / n.to_double())
    }
  })
  let at = (radius : Double) => {
    let made = hermite(breaks, (t, last) => {
      let c = if last { q } else { @geom.seg_point_at(s, t) }
      let d = seg_rate(s, t)
      let a = c.x / r
      let way = self.y.scale(@det.cos(a)) - self.x.scale(@det.sin(a))
      (self.at(c, radius), self.up.scale(d.y) + way.scale(d.x * radius / r))
    })
    made
  }
  (at(near.radius), at(far.radius))
}

///|
/// A profile laid round a cylinder, as the solid over it from the radius `small` to `large`.
/// The plane's origin is on the axis and its x axis points to where the profile's first
/// coordinate is 0; that coordinate is the length round the wall of `radius` towards the
/// plane's y axis, the second one the height along its normal. A wall comes from the segment
/// its origin tells; the start cap is the one at `small`.
pub fn wrapped_region(
  plane : Plane,
  region : Region2,
  radius : Double,
  small : Double,
  large : Double,
) -> Solid raise PrimitiveError {
  if !(radius > 1.0e-6 && small > 1.0e-6 && large - small > 1.0e-6) ||
    !finite(large) {
    raise Invalid("the radii of a wrapped profile")
  }
  let wrap : Wrap = {
    o: plane.origin,
    x: plane.x,
    y: plane.y,
    up: plane.x.cross(plane.y),
    r: radius,
    spans: MOST_SPANS_IN_ALL,
  }
  let mut lo : Vec2 = { x: @double.infinity, y: @double.infinity, }
  let mut hi : Vec2 = { x: @double.neg_infinity, y: @double.neg_infinity, }
  // the outer loop counter-clockwise seen from outside the wall, the others the other way
  let loops = region
    .loops()
    .mapi((k, l) => {
      let segs = l.segs.mapi((i, s) => (s, i))
      if (loop_area(l) > 0.0) == (k == 0) {
        segs
      } else {
        segs.rev().map(item => (@geom.seg_reversed(item.0), item.1))
      }
    })
  for row in loops {
    if row.is_empty() {
      raise Invalid("empty profile")
    }
    for item in row {
      let (a, b) = seg_box(item.0)
      lo = { x: fmin(lo.x, a.x), y: fmin(lo.y, a.y), }
      hi = { x: fmax(hi.x, b.x), y: fmax(hi.y, b.y), }
    }
  }
  if ![lo.x, lo.y, hi.x, hi.y].all(finite) {
    raise Invalid("a profile that is not finite")
  }
  guard wrap.cap(small, lo, hi) is Some(near) &&
    wrap.cap(large, lo, hi) is Some(far) else {
    raise Failed("profile wraps a whole turn")
  }
  let work = Work::new(first_stays=true)
  let inner = []
  let outer = []
  for k, row in loops {
    // a loop of one closed curve is two walls
    let row = match row {
      [(s, i)] => {
        let (a, b) = halves(s)
        [(a, i), (b, i)]
      }
      _ => row
    }
    let below = []
    let above = []
    for j, item in row {
      let (s, i) = item
      let p = @geom.seg_start(s)
      let q = @geom.seg_start(row[(j + 1) % row.length()].0)
      let origin : FaceOrigin = Segment(loop_=k, segments=[i])
      let made = wrap.wall(work, near, far, s, p, q, origin)
      below.push(made.0)
      above.push(made.1)
    }
    inner.push(below)
    outer.push(above)
  }
  work.add_face(StartCap, Turned(near.face), false, inner, true)
  work.add_face(EndCap, Turned(far.face), true, outer, true)
  work.glue_vertices()
  guard work.glue_edges().last() is Some(start) &&
    work.edges.all(e => e.uses.length() != 1) else {
    raise Failed("the wrapped profile is not closed")
  }
  let mut same = 0
  for face in work.faces {
    if !face.outward {
      same += 1
    }
  }
  let facing = work.faces.length() - same > same
  guard work.record([work.face_order(start, true)], facing) is Some(solid) else {
    raise Failed("the wrapped profile makes no solid")
  }
  solid
}

///|
/// One side wall, added to the work: its two edges on the caps, as the caps' loops take them.
fn Wrap::wall(
  self : Wrap,
  work : Work,
  near : WrapCap,
  far : WrapCap,
  s : Seg2,
  p : Vec2,
  q : Vec2,
  origin : FaceOrigin,
) -> ((EdgeCurve, Bool, Nurb?), (EdgeCurve, Bool, Nurb?)) raise PrimitiveError {
  let (a0, a1) = (self.at(p, near.radius), self.at(p, far.radius))
  let (b0, b1) = (self.at(q, near.radius), self.at(q, far.radius))
  guard LineCurve::segment(a0, a1) is Some(from) &&
    LineCurve::segment(b0, b1) is Some(to) else {
    raise Failed("a wall of no height")
  }
  let d = q - p
  if s is Line(_) && (d.x.abs() <= UPRIGHT_TOL || d.y.abs() <= UPRIGHT_TOL) {
    guard self.exact_edge(near, p, q) is Some(below) &&
      self.exact_edge(far, p, q) is Some(above) else {
      raise Failed("a wall of no width")
    }
    // along the loop's way, then out from the axis: the normal is out of the body
    let mid = (p + q).scale(0.5)
    let (x, y) = if d.x.abs() <= UPRIGHT_TOL {
      (self.up.scale(if d.y > 0.0 { 1.0 } else { -1.0 }), a1 - a0)
    } else {
      (b1 - a1, self.at(mid, 1.0) - self.at(mid, 0.0))
    }
    guard @geom.vector_unit(x) is Some(x) && @geom.vector_unit(y) is Some(y) else {
      raise Failed("a wall of no width")
    }
    let around = [a0, a1, b0, b1, ..below.0.hull(), ..above.0.hull()]
    let mut u : Span = { lo: 0.0, hi: 0.0, }
    let mut v : Span = { lo: 0.0, hi: 0.0, }
    for c in around {
      let (cu, cv) = ((c - a0).dot(x), (c - a0).dot(y))
      u = { lo: fmin(u.lo, cu), hi: fmax(u.hi, cu), }
      v = { lo: fmin(v.lo, cv), hi: fmax(v.hi, cv), }
    }
    let (pu, pv) = (0.05 * u.length(), 0.05 * v.length())
    let corner = (cu : Double, cv : Double) => a0 + x.scale(cu) + y.scale(cv)
    let (u0, u1) = (u.lo - pu, u.hi + pu)
    let (v0, v1) = (v.lo - pv, v.hi + pv)
    guard plane_of_corners(
        corner(u0, v0),
        corner(u1, v0),
        corner(u0, v1),
        corner(u1, v1),
      )
      is Some(plane) else {
      raise Failed("a wall of no area")
    }
    let face = Flat(plane)
    let along = plane.x.cross(plane.y).dot(x.cross(y)) > 0.0
    let use_ = (c : EdgeCurve, forward : Bool) => {
      (c, forward, face.drop_curve(c))
    }
    let items = [
      use_(below.0, below.1),
      use_(Straight(to), true),
      use_(above.0, !above.1),
      use_(Straight(from), false),
    ]
    let items = if along {
      items
    } else {
      items.rev().map(i => (i.0, !i.1, i.2))
    }
    work.add_face(origin, face, along, [items], false)
    return (below, above)
  }
  let (lower, upper) = self.fitted_edges(near, far, s, q)
  let net : Net = {
    u_degree: 3,
    v_degree: 1,
    u_knots: lower.knots,
    v_knots: [0.0, 0.0, 1.0, 1.0],
    rows: lower.points.mapi((i, a) => [a, upper.point(i)]),
  }
  let face = Turned({ ..near.face, kind: Swept, net, profile: Free(lower), })
  let side = (a : (Double, Double), b : (Double, Double)) => {
    uv_line({ x: a.0, y: a.1, }, { x: b.0, y: b.1, }, unit_span)
  }
  work.add_face(
    origin,
    face,
    true,
    [
      [
        (Free(lower), true, side((0.0, 0.0), (1.0, 0.0))),
        (Straight(to), true, side((1.0, 0.0), (1.0, 1.0))),
        (Free(upper), false, side((0.0, 1.0), (1.0, 1.0))),
        (Straight(from), false, side((0.0, 0.0), (0.0, 1.0))),
      ],
    ],
    false,
  )
  (
    (Free(lower), true, Some(self.cap_curve(near, s, q))),
    (Free(upper), true, Some(self.cap_curve(far, s, q))),
  )
}

///|
/// Points the curve lies within the hull of.
fn EdgeCurve::hull(self : EdgeCurve) -> Array[Vec3] {
  match self {
    Straight(l) => [l.start, l.end]
    Round(r) => r.nurb.polygon()
    Free(c) => c.polygon()
  }
}

///|
/// A closed segment's two halves.
fn halves(s : Seg2) -> (Seg2, Seg2) {
  match s {
    Arc(center~, radius~, start~, sweep~) => {
      let half = 0.5 * sweep
      (
        Arc(center~, radius~, start~, sweep=half),
        Arc(center~, radius~, start=start + half, sweep=half),
      )
    }
    Conic(_) => (s, s)
    _ => {
      let p = seg_controls(s).unwrap_or([])
      let left = []
      let right = []
      let mut row = p
      while !row.is_empty() {
        left.push(row[0])
        right.push(row[row.length() - 1])
        let last = row
        row = Array::makei(last.length() - 1, i => {
          (last[i] + last[i + 1]).scale(0.5)
        })
      }
      (Bezier(left), Bezier(right.rev()))
    }
  }
}

///|
/// The signed area of a loop, near enough for its sense.
fn loop_area(l : Loop2) -> Double {
  let points = []
  for s in l.segs {
    for i in 0..<16 {
      points.push(@geom.seg_point_at(s, i.to_double() / 16.0))
    }
  }
  let mut sum = 0.0
  for i, p in points {
    sum += p.cross(points[(i + 1) % points.length()])
  }
  0.5 * sum
}
