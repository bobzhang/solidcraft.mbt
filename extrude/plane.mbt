// Ported from solidcore-kernel/src/surface/plane/p1.rs, geom/axis2_placement.rs
// (`set_canonical`) and the plane part of surface/from_parameters.rs: the flat faces.

///|
/// A bounded plane: `origin + u * x * scale_u + v * y * scale_v` over its domain.
priv struct Flat {
  origin : Vec3
  x : Vec3
  y : Vec3
  scale_u : Double
  scale_v : Double
  u : Span
  v : Span
}

///|
/// The unit, square axes a placement keeps for `x` and `y` (`set_canonical`).
fn canonical_axes(x : Vec3, y : Vec3) -> (Vec3, Vec3) {
  let unit = (v : Vec3) => {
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
  origin : Vec3,
  x : Vec3,
  y : Vec3,
  scale_u : Double,
  scale_v : Double,
) -> Flat {
  let (x, y) = canonical_axes(x, y)
  { origin, x, y, scale_u, scale_v, u: unit_span, v: unit_span, }
}

///|
fn Flat::point(self : Flat, u : Double, v : Double) -> Vec3 {
  let { origin: o, x, y, scale_u: a, scale_v: b, .. } = self
  {
    x: o.x + u * x.x * a + v * y.x * b,
    y: o.y + u * x.y * a + v * y.y * b,
    z: o.z + u * x.z * a + v * y.z * b,
  }
}

///|
/// The (u, v) of the foot of `p`.
fn Flat::project(self : Flat, p : Vec3) -> Vec2 {
  let d = p - self.origin
  { x: self.x.dot(d) / self.scale_u, y: self.y.dot(d) / self.scale_v, }
}

///|
/// The distance from `p` to the nearest point of the plane's rectangle.
fn Flat::drop(self : Flat, p : Vec3) -> Double {
  let q = self.project(p)
  distance(self.point(self.u.clamp(q.x), self.v.clamp(q.y)), p)
}

///|
/// The plane seen from its other side: u and v exchanged.
fn Flat::swapped(self : Flat) -> Flat {
  {
    origin: self.origin,
    x: self.y,
    y: self.x,
    scale_u: self.scale_v,
    scale_v: self.scale_u,
    u: self.v,
    v: self.u,
  }
}

///|
/// Where the line `p + t * v` crosses the rectangle (`intersect_with_infinite_line`).
fn Flat::crossing(self : Flat, p : Vec2, v : Vec2, tol : Double) -> Span? {
  let (tol_u, tol_v) = (tol / self.scale_u, tol / self.scale_v)
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  let add = t => {
    if t < lo {
      lo = t
    }
    if t > hi {
      hi = t
    }
  }
  if v.x.abs() > EFF_ZERO {
    for bound in [self.u.lo, self.u.hi] {
      let t = (bound - p.x) / v.x
      let at = p.y + t * v.y
      if at >= self.v.lo - tol_v && at <= self.v.hi + tol_v {
        add(t)
      }
    }
  }
  if v.y.abs() > EFF_ZERO {
    for bound in [self.v.lo, self.v.hi] {
      let t = (bound - p.y) / v.y
      let at = p.x + t * v.x
      if at >= self.u.lo - tol_u && at <= self.u.hi + tol_u {
        add(t)
      }
    }
  }
  if hi > lo - fmax(tol_u, tol_v) {
    Some({ lo, hi, })
  } else {
    None
  }
}

///|
/// The (u, v) line of a straight edge from `start` to `end` over `knots` (`drop_curve`).
fn Flat::drop_line(
  self : Flat,
  start : Vec3,
  end : Vec3,
  knots : Span,
  tol : Double,
) -> Nurb? {
  let mut p = self.project(start)
  let mut q = self.project(end)
  let v = q - p
  guard self.crossing(p, v, tol) is Some(found) else { return None }
  let lo = fmax(found.lo, 0.0)
  let hi = fmin(found.hi, 1.0)
  guard lo <= hi else { return None }
  if !(lo.abs() <= EFF_ZERO && (hi - 1.0).abs() <= EFF_ZERO) {
    q = { x: p.x + hi * v.x, y: p.y + hi * v.y, }
    p = { x: p.x + lo * v.x, y: p.y + lo * v.y, }
  }
  uv_line(p, q, knots)
}

///|
/// The line from `p` to `q` in (u, v) over `knots`.
fn uv_line(p : Vec2, q : Vec2, knots : Span) -> Nurb? {
  let start : Vec3 = { x: p.x, y: p.y, z: 0.0, }
  let end : Vec3 = { x: q.x, y: q.y, z: 0.0, }
  guard LineCurve::segment(start, end) is Some(line) else { return None }
  Some({ ..line, knots, }.nurb())
}

///|
/// The (u, v) curve of a NURBS edge: its control points' feet on the same knots.
fn Flat::drop_nurb(self : Flat, c : Nurb) -> Nurb {
  let points = c.points.map(q => {
    let uv = self.project(euclid(q, c.rational))
    weighted({ x: uv.x, y: uv.y, z: 0.0, }, if c.rational { q.w } else { 1.0 })
  })
  { ..c, points, }
}

///|
/// The plane's v axis made square to `x` for the record (`square_plane_axis`); `y` itself
/// where two passes don't square it.
fn square_plane_axis(x : Vec3, y : Vec3) -> Vec3 {
  let square = (y : Vec3) => {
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
    out = off.over(len)
  }
  out
}
