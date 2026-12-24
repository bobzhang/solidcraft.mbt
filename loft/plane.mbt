// Ported from solidcore-kernel: surface/plane/p1.rs, geom/axis2_placement.rs (`set_canonical`),
// geom/extent1d.rs, nurbs/crv_geom.rs (`is_line`), geom/pseudo_box.rs (`is_planar`),
// blend/fillet_cliff_overflow.rs (`plane_within`) and sweep/skin_flat_walls.rs: the edges'
// curves and the flat faces. The plane's part is as in extrude/.

///|
/// The body tolerance a new body is made with (the zone tolerance).
const BODY_TOL : Double = 1.0e-5

///|
let axis_z : @values.Vec3 = { x: 0.0, y: 0.0, z: 1.0, }

///|
fn distance(a : @values.Vec3, b : @values.Vec3) -> Double {
  @geom.vector_length(a - b)
}

///|
/// `n` roundings' relative error bound (`gamma`).
fn gamma(n : Int32) -> Double {
  let nu = n.to_double() * @geom.UNIT_ROUNDOFF
  nu / (1.0 - nu)
}

///|
fn unit_or_z(v : @values.Vec3) -> @values.Vec3 {
  @geom.vector_unit(v).unwrap_or(axis_z)
}

///|
priv struct Span {
  lo : Double
  hi : Double
}

///|
/// The value a fraction `t` along, the ends exact.
fn Span::at(self : Span, t : Double) -> Double {
  if t == 0.0 {
    self.lo
  } else if t == 1.0 {
    self.hi
  } else {
    self.lo + t * (self.hi - self.lo)
  }
}

///|
/// A curve under an edge: a line over [0, 1] or a B-spline.
priv enum Edge {
  Straight(@values.Vec3, @values.Vec3)
  Bent(SectionCurve)
}

///|
fn Edge::span(self : Edge) -> Span {
  match self {
    Straight(_, _) => { lo: 0.0, hi: 1.0, }
    Bent(c) =>
      {
        lo: c.knots.get(0).unwrap_or(0.0),
        hi: c.knots.get(c.knots.length() - 1).unwrap_or(1.0),
      }
  }
}

///|
fn Edge::eval(self : Edge, t : Double) -> @values.Vec3 {
  match self {
    Straight(a, b) =>
      if t == 0.0 {
        a
      } else if t == 1.0 {
        b
      } else {
        a + (b - a).scale(t)
      }
    Bent(c) => c.eval(t) catch { _ => v3(@double.not_a_number, 0.0, 0.0) }
  }
}

///|
fn SectionCurve::eval(
  self : SectionCurve,
  t : Double,
) -> @values.Vec3 raise LoftError {
  h_point(at(curve_points(self.degree, self.knots, [self.points], t), 0))
}

///|
/// The box of the control points, those of its two halves for a single quadratic or cubic.
fn Edge::bounds(self : Edge) -> Bounds {
  match self {
    Straight(a, b) => Bounds::of([a, b])
    Bent(c) => {
      let half = (a, b) => h_lerp(a, b, 0.5)
      let points = match c.points {
        [a, b, d] if c.degree == 2 => [a, half(a, b), half(b, d), d]
        [a, b, d, e] if c.degree == 3 => {
          let (p, m, q) = (half(a, b), half(b, d), half(d, e))
          [a, p, half(p, m), half(m, q), q, e]
        }
        points => points
      }
      Bounds::of(points.map(h_point))
    }
  }
}

///|
/// Whether the curve runs straight at an even speed (`is_line`).
fn SectionCurve::is_line(
  self : SectionCurve,
  samples : Int32,
  tol : Double,
) -> Bool raise LoftError {
  let n = self.points.length()
  let points = self.points.map(h_point)
  let start = at(points, 0)
  let end = at(points, n - 1)
  let base = end - start
  if base.dot(base) < tol * tol {
    return false
  }
  if !self.is_rational() {
    if n == 2 {
      return true
    }
    if self.degree == n - 1 {
      let step = base.scale(1.0 / (n - 1).to_double())
      let mut even = true
      for i in 1..<n {
        let e = points[i] - points[i - 1] - step
        even = even && e.dot(e) <= tol * tol
      }
      if even {
        return true
      }
    }
  }
  let span = Bent(self).span()
  let step = base.scale(1.0 / (samples - 1).to_double())
  let mut last = start
  for i in 1..<samples {
    let p = Bent(self).eval(span.at(i.to_double() / (samples - 1).to_double()))
    let e = p - last - step
    last = p
    if !(e.dot(e) <= tol * tol) {
      return false
    }
  }
  // the direction too: every control point on the line
  let along = base.scale(1.0 / base.len())
  points.iter().all(p => (p - start).cross(along).len() <= 1.0e-9 * base.len())
}

///|
/// A bounded plane: `origin + u * x * scale_u + v * y * scale_v` over its domain.
priv struct Flat {
  origin : @values.Vec3
  x : @values.Vec3
  y : @values.Vec3
  scale_u : Double
  scale_v : Double
  u : Span
  v : Span
}

///|
/// The unit, square axes a placement keeps for `x` and `y` (`set_canonical`).
fn canonical_axes(
  x : @values.Vec3,
  y : @values.Vec3,
) -> (@values.Vec3, @values.Vec3) {
  let unit = (v : @values.Vec3) => {
    if (v.dot(v) - 1.0).abs() > 1.0e-14 {
      unit_or_z(v)
    } else {
      v
    }
  }
  let (a, b) = (unit(x), unit(y))
  if a.dot(b).abs() > EFF_ZERO {
    let (p, q, _) = @geom.unit_ortho_vectors(x, Some(y)) catch {
      _ => return (a, b)
    }
    (p, q)
  } else {
    (a, b)
  }
}

///|
fn Flat::new(
  origin : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
  scale_u : Double,
  scale_v : Double,
) -> Flat {
  let (x, y) = canonical_axes(x, y)
  let unit : Span = { lo: 0.0, hi: 1.0, }
  { origin, x, y, scale_u, scale_v, u: unit, v: unit, }
}

///|
/// The plane's normal.
fn Flat::normal(self : Flat) -> @values.Vec3 {
  self.x.cross(self.y)
}

///|
/// The place of `p`'s foot in the plane, in lengths along its axes.
fn Flat::project(self : Flat, p : @values.Vec3) -> @values.Vec2 {
  let d = p - self.origin
  v2(self.x.dot(d), self.y.dot(d))
}

///|
/// The distance from `p` to the plane.
fn Flat::height(self : Flat, p : @values.Vec3) -> Double {
  let q = self.project(p)
  distance(self.origin + self.x.scale(q.x) + self.y.scale(q.y), p)
}

///|
/// The curve's image in the plane, in lengths, on the curve's own knots.
fn Flat::image(self : Flat, c : Edge) -> @brep.Curve2 raise LoftError {
  match c {
    Straight(a, b) =>
      Spline(knots=[0.0, 0.0, 1.0, 1.0], points=[
        self.project(a),
        self.project(b),
      ])
    Bent(c) if c.is_line(5, EFF_ZERO) => {
      let s = Bent(c).span()
      Spline(knots=[s.lo, s.lo, s.hi, s.hi], points=[
        self.project(c.first()),
        self.project(c.last()),
      ])
    }
    Bent(c) =>
      if c.is_rational() {
        RationalSpline(
          knots=c.knots.copy(),
          homogeneous=c.points.map(h => {
            let q = self.project(h_point(h))
            v3(h.w * q.x, h.w * q.y, h.w)
          }),
        )
      } else {
        Spline(
          knots=c.knots.copy(),
          points=c.points.map(h => self.project(h_point(h))),
        )
      }
  }
}

///|
/// The plane's v axis made square to `x` for the record (`square_plane_axis`).
fn square_plane_axis(x : @values.Vec3, y : @values.Vec3) -> @values.Vec3 {
  let square = (y : @values.Vec3) => {
    x.dot(y).abs() <= gamma(3) * @geom.vector_length(x) * @geom.vector_length(y)
  }
  let mut out = y
  for _ in 0..<2 {
    if square(out) {
      return out
    }
    let off = out - x.scale(x.dot(out) / @geom.vector_length_squared(x))
    let len = @geom.vector_length(off)
    if !(len > 0.0) {
      return y
    }
    out = off.scale(1.0 / len)
  }
  out
}

///|
/// The normal of the skin (u across, v along the sections) at the middle of its domain.
fn Skin::middle_normal(self : Skin) -> @values.Vec3? raise LoftError {
  let t = self.transposed()
  let mid = (k : Array[Double]) => {
    0.5 * (k.get(0).unwrap_or(0.0) + k.get(k.length() - 1).unwrap_or(1.0))
  }
  let slope = (c : SectionCurve, at_ : Double) => {
    let (spans, widths) = beziers(c)
    let mut from = at(c.knots, 0)
    let mut out = v3(0.0, 0.0, 0.0)
    for i, s in spans {
      let w = widths[i]
      if at_ <= from + w || i + 1 == spans.length() {
        let (l, _) = split_span(s, clamp((at_ - from) / w, 1.0e-3, 1.0))
        out = span_end_derivs(l, 1.0, true).1
        break
      }
      from = from + w
    }
    out
  }
  let um = mid(self.u_knots)
  let vm = mid(self.v_knots)
  let dv = slope(self.iso_u(um), vm)
  let du = slope(t.iso_u(vm), um)
  @geom.vector_unit(du.cross(dv))
}

///|
/// The plane a skin's wall lies in, where its control net is that flat (a hundredth of the
/// body's tolerance), its normal the wall's.
fn Skin::flat(self : Skin) -> Flat? raise LoftError {
  let n = self.rows.length() - 1
  let first = at(self.rows, 0)
  let last = at(self.rows, n)
  let m = first.length() - 1
  let p00 = h_point(at(first, 0))
  let p10 = h_point(at(last, 0))
  let p01 = h_point(at(first, m))
  let p11 = h_point(at(last, m))
  let v1 = p00 - p10 + (p01 - p11)
  let v2 = p00 - p01 + (p10 - p11)
  let mut basis = (v3(1.0, 0.0, 0.0), v3(0.0, 1.0, 0.0), axis_z)
  if v1.dot(v1) > EFF_ZERO * EFF_ZERO {
    basis = @geom.unit_ortho_vectors(v1, Some(v2)) catch { _ => return None }
  }
  let inf = @double.infinity
  let points = self.points()
  let range = (b : @values.Vec3) => {
    let mut lo = inf
    let mut hi = -inf
    for p in points {
      let d = b.dot(p)
      lo = fmin(lo, d)
      hi = fmax(hi, d)
    }
    (lo, hi)
  }
  let (b0, b1, b2) = basis
  let (r0, r1, r2) = (range(b0), range(b1), range(b2))
  let (d0, d1, d2) = (r0.1 - r0.0, r1.1 - r1.0, r2.1 - r2.0)
  let within = tol => {
    let flat = (d : Double) => d / 2.0 < tol
    if !(flat(d0) || flat(d1) || flat(d2)) {
      return None
    }
    Some(
      if !flat(d2) && flat(d1) {
        b2.cross(b0)
      } else if !flat(d2) && flat(d0) {
        b1.cross(b2)
      } else {
        b0.cross(b1)
      },
    )
  }
  let found = match within(2.0 * BODY_TOL * 0.01) {
    Some(n) => Some(n)
    None => within(EFF_ZERO * (1.0 + fmax(fmax(d0, d1), d2)))
  }
  guard found is Some(normal) && @geom.vector_unit(normal) is Some(normal) else {
    return None
  }
  let mid = (r : (Double, Double)) => Span::at({ lo: r.0, hi: r.1, }, 0.5)
  let origin = b0.scale(mid(r0)) + b1.scale(mid(r1)) + b2.scale(mid(r2))
  let axis = if normal.y.abs() < normal.x.abs() &&
    normal.y.abs() <= normal.z.abs() {
    v3(0.0, 1.0, 0.0)
  } else if normal.z.abs() < normal.x.abs() {
    axis_z
  } else {
    v3(1.0, 0.0, 0.0)
  }
  guard @geom.vector_unit(normal.cross(axis)) is Some(x) else { return None }
  let y = normal.cross(x)
  guard self.middle_normal() is Some(facing) else { return None }
  let side = facing.dot(normal)
  if side.abs() < 0.5 {
    return None
  }
  let y = if side > 0.0 { y } else { y.scale(-1.0) }
  let mut u : Span = { lo: inf, hi: -inf, }
  let mut v : Span = { lo: inf, hi: -inf, }
  for p in points {
    let d = p - origin
    let a = d.dot(x)
    let b = d.dot(y)
    u = { lo: fmin(u.lo, a), hi: fmax(u.hi, a), }
    v = { lo: fmin(v.lo, b), hi: fmax(v.hi, b), }
  }
  let size = fmax(u.hi - u.lo, v.hi - v.lo)
  guard size.is_finite() && size > 0.0 else { return None }
  let m = 0.01 * size
  let flat = Flat::new(origin, x, y, 1.0, 1.0)
  Some({
    ..flat,
    u: { lo: u.lo - m, hi: u.hi + m, },
    v: { lo: v.lo - m, hi: v.hi + m, },
  })
}
