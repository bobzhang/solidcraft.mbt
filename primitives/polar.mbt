// Ported from solidcore-kernel/src/curve/ellipse/{p1,p2}.rs (`PolarConversion`,
// `drop_point_fast`), geom/geom_utility/p1.rs (`transform_point_to_start_plane`) and the
// `drop_point_fast` of curve/line.rs and surface/surf_of_revolution/p3.rs: the nearest point
// of a circle, a line and a turned face.

///|
/// `EFF_ZERO_DEG`, degrees.
const ANGLE_ZERO : Double = 1.0e-4

///|
/// `periodic_wrap`: `v` moved into the interval by whole lengths of it.
fn Span::wrap(self : Span, v : Double) -> Double {
  let period = self.hi - self.lo
  if !(period > EFF_ZERO) {
    return v
  }
  let snap = (v : Double) => {
    let v = if (v - self.lo).abs() < EFF_ZERO { self.lo } else { v }
    if (v - self.hi).abs() < EFF_ZERO {
      self.hi
    } else {
      v
    }
  }
  let mut v = snap(v)
  if v + period == v {
    return v
  }
  if v < self.lo {
    let mut k = ((self.lo - v) / period).ceil()
    if k > 1.0 && v + (k - 1.0) * period >= self.lo - EFF_ZERO {
      k -= 1.0
    }
    v += k * period
  } else if v > self.hi {
    let mut k = ((v - self.hi) / period).ceil()
    if k > 1.0 && v - (k - 1.0) * period <= self.hi + EFF_ZERO {
      k -= 1.0
    }
    v -= k * period
  }
  if v < self.lo - EFF_ZERO {
    v += period
  } else if v > self.hi + EFF_ZERO {
    v -= period
  }
  snap(v)
}

///|
/// Where an angle lies in an arc of degrees (`contains_periodic_value`).
priv struct Within {
  inside : Bool
  value : Double
  to_lo : Double
  to_hi : Double
}

///|
fn Span::within_turn(self : Span, v : Double, tol : Double) -> Within {
  let zero = if tol > 0.0 { tol } else { ANGLE_ZERO }
  if v >= self.lo - zero && v <= self.hi + zero {
    return {
      inside: true,
      value: v,
      to_lo: (v - self.lo).abs(),
      to_hi: (v - self.hi).abs(),
    }
  }
  let turn : Span = { lo: self.lo, hi: self.lo + 360.0, }
  let mut map = if v >= turn.lo - zero && v <= turn.hi + zero {
    v
  } else {
    turn.wrap(v)
  }
  let mut inside = map > self.lo - zero && map < self.hi + zero
  let mut down = false
  if !inside && (map - turn.hi).abs() <= zero {
    let next = map - 360.0
    if next > self.lo - zero && next < self.hi + zero {
      map = next
      inside = true
      down = true
    }
  }
  let half = (d : Double) => if d > 180.0 { 360.0 - d } else { d }
  let to_lo = map - self.lo
  {
    inside,
    value: map,
    to_lo: half(if down { to_lo.abs() } else { to_lo }),
    to_hi: half((self.hi - map).abs()),
  }
}

///|
/// `clamp_periodic_value`.
fn Span::clamp_turn(self : Span, v : Double, tol : Double) -> Double {
  let c = self.within_turn(v, tol)
  if c.inside {
    c.value
  } else if c.to_lo < c.to_hi {
    self.lo
  } else {
    self.hi
  }
}

///|
/// The point turned about the frame's axis into the half plane of its x axis, and the angles
/// it was at: two on the seam of a full turn or on the axis.
fn Placement::start_plane(
  self : Placement,
  p : Vec3,
  arc : Span,
  tol : Double,
) -> (Vec3, Array[Double], Double, Bool)? {
  let { origin: center, x, .. } = self
  let z = self.z()
  let t = (p - center).dot(z) / @geom.vector_length_squared(z)
  let foot = along(center, t, z)
  let off = dist(foot, p)
  if off < EFF_ZERO * (1.0 + @geom.max_dimension(p)) {
    return Some((p, [arc.lo, arc.hi], off, true))
  }
  let v = p - center
  let angle = ccw_angle(z, x, v)
  let angle = if angle < EFF_ZERO {
    if angle > -EFF_ZERO {
      0.0
    } else {
      angle + 2.0 * PI
    }
  } else {
    angle
  }
  let degrees = angle * (180.0 / PI)
  let found = arc.within_turn(degrees, -1.0)
  let mut degrees = found.value
  if arc.length() >= 360.0 && !(degrees >= arc.lo && degrees <= arc.hi) {
    degrees = ({ lo: arc.lo, hi: arc.lo + 360.0, } : Span).wrap(degrees)
  }
  if !found.inside && degrees < 0.0 {
    degrees += 360.0
  }
  let edge = tol / off * (180.0 / PI)
  let whole = (arc.length() - 360.0).abs() <= 100.0 * EFF_ZERO * 361.0
  let angles = if whole &&
    ({
      let c = arc.within_turn(degrees, edge)
      c.to_lo < edge || c.to_hi < edge
    }) {
    if (arc.lo - degrees).abs() < (arc.hi - degrees).abs() {
      [degrees, arc.hi]
    } else {
      [arc.lo, degrees]
    }
  } else {
    [degrees]
  }
  let up = z.dot(v)
  let flat = v - z.scale(v.dot(z))
  let size = @geom.vector_length(flat)
  Some((center + z.scale(up) + x.scale(size), angles, off, found.inside))
}

///|
/// A circle with the angles of its NURBS form's knots.
priv struct Polar {
  ring : Ring
  knots : Array[Double]
  angles : Array[Double]
}

///|
fn Ring::arc_span(self : Ring) -> Span {
  self.arc
}

///|
/// The angle a point is at (`step_inversion`).
fn Ring::angle_of(self : Ring, p : Vec3) -> Double {
  let { origin, x, y, } = self.frame
  let v = p - origin
  let (dx, dy) = (v.dot(x), v.dot(y))
  let angle = if self.radius != 0.0 {
    @det.atan2(self.radius / self.radius * dy, dx)
  } else {
    0.0
  }
  let angle = if angle < 0.0 { angle + TAU } else { angle }
  let arc = self.arc_span()
  let degrees = arc.within_turn(angle * (180.0 / PI), -1.0).value
  if (arc.hi - degrees).abs() <= ANGLE_ZERO {
    let a = arc.hi * PI / 180.0
    let end = origin +
      x.scale(self.radius * @det.cos(a)) +
      y.scale(self.radius * @det.sin(a))
    let scale = @geom.max_dimension(origin) + self.radius.abs()
    let short = (arc.length() - 360.0).abs()
    if dist(end, p) <= BODY_TOL / 100.0 &&
      short <= ANGLE_ZERO &&
      self.radius.abs() * (short * PI / 180.0) <= EFF_ZERO * (1.0 + scale) {
      return arc.lo
    }
  }
  degrees
}

///|
/// `set_up_polar_conversion`.
fn Polar::new(ring : Ring) -> Polar {
  let knots : Array[Double] = []
  for t in ring.nurb.knots {
    if knots.last() != Some(t) {
      knots.push(t)
    }
  }
  let arc = ring.arc_span()
  let n = knots.length()
  let near = (a : Double, b : Double) => (a - b).abs() < ANGLE_ZERO
  let angles = knots.mapi((i, t) => {
    let a = ring.angle_of(ring.nurb.evaluate(t))
    if i == 0 && (near(a, arc.lo) || near(a, arc.hi)) {
      arc.lo
    } else if i == n - 1 && (near(a, arc.lo) || near(a, arc.hi)) {
      arc.hi
    } else if near(a, 0.0) {
      0.0
    } else if near(a, 360.0) {
      360.0
    } else {
      a
    }
  })
  { ring, knots, angles, }
}

///|
/// The parameter of one quadratic piece at an angle (`angle_param_to_nurb_param`), its end
/// weights one.
fn piece_parameter(
  knots : (Double, Double),
  angles : (Double, Double),
  angle : Double,
) -> Double? {
  let (k0, k1) = knots
  let (a0, a1) = angles
  if !(angle >= a0 && angle <= a1) {
    return None
  }
  if (angle - a0).abs() < ANGLE_ZERO {
    return Some(k0)
  }
  if (angle - a1).abs() < ANGLE_ZERO {
    return Some(k1)
  }
  let theta = (a1 - a0) / 2.0 * PI / 180.0
  let rad = (angle - a0) * PI / 180.0
  let unit = (t : Double) => t >= 0.0 && t <= 1.0
  if theta.abs() < PI / 2.0 && (theta.abs() < 0.1 || rad.abs() < 1.0e-2) {
    let half = 0.5 * PI / 180.0
    let s0 = @det.sin((angle - a0) * half)
    let s1 = @det.sin((a1 - angle) * half)
    let t = s0 / (s1 + s0)
    return if unit(t) { Some((k1 - k0) * t + k0) } else { None }
  }
  let cos_angle = @det.cos(rad)
  let cos_theta = @det.cos(theta)
  let a = 2.0 * cos_angle * (1.0 - cos_theta) -
    1.0 +
    2.0 * cos_theta -
    @det.cos(2.0 * theta)
  let b = 2.0 * cos_angle * (-1.0 + cos_theta) + 2.0 - 2.0 * cos_theta
  let c = cos_angle - 1.0
  let d = b * b - 4.0 * a * c
  if !(d >= 0.0) {
    return None
  }
  let d = d.sqrt()
  let t = (-b + d) / (2.0 * a)
  let t = if unit(t) { t } else { (-b - d) / (2.0 * a) }
  if !unit(t) {
    return None
  }
  let t = t / (1.0 - t + t)
  Some((k1 - k0) * t + k0)
}

///|
/// The NURBS parameter at an angle (`convert_to_nurbs_parameter`). The point there is the
/// circle's to rounding, so the original's refinement of it has nothing to do.
fn Polar::parameter(self : Polar, degrees : Double) -> Double? {
  let n = self.knots.length()
  guard self.angles.get(0) is Some(first) &&
    self.angles.last() is Some(last) &&
    first <= last else {
    return None
  }
  let mut a = degrees
  if !(a >= first - ANGLE_ZERO && a <= last + ANGLE_ZERO) {
    a = ({ lo: first, hi: last, } : Span).clamp(a)
  }
  if (a - first).abs() <= ANGLE_ZERO {
    return self.knots.get(0)
  }
  for i in 1..<n {
    let angle = at(self.angles, i)
    if (a - angle).abs() <= ANGLE_ZERO {
      return self.knots.get(i)
    }
    if a <= angle {
      return piece_parameter(
        (at(self.knots, i - 1), at(self.knots, i)),
        (at(self.angles, i - 1), angle),
        a,
      )
    }
  }
  None
}

///|
/// The angle at a NURBS parameter (`convert_to_polar_parameter`).
fn Polar::angle(self : Polar, t : Double) -> Double {
  let arc = self.ring.arc_span()
  let span = self.ring.nurb.span()
  if (t - span.lo).abs() <= EFF_ZERO {
    arc.lo
  } else if (t - span.hi).abs() <= EFF_ZERO {
    arc.hi
  } else {
    self.ring.angle_of(self.ring.nurb.evaluate(t))
  }
}

///|
/// The nearest places on the circle's arc: parameters and distances (`drop_point_fast`).
fn Polar::drop(self : Polar, p : Vec3) -> Array[(Double, Double)] {
  let arc = self.ring.arc_span()
  guard self.ring.frame.start_plane(p, arc, BODY_TOL) is Some((_, angles, _, _)) else {
    return []
  }
  let out = []
  for a in angles {
    let a = if angles.length() == 1 {
      arc.clamp_turn(a, ANGLE_ZERO)
    } else {
      arc.clamp(a)
    }
    if self.parameter(a) is Some(t) {
      let t = self.ring.nurb.span().clamp(t)
      out.push((t, dist(self.ring.nurb.evaluate(t), p)))
    }
  }
  out
}

///|
/// The nearest place on the line's segment: its parameter and distance.
fn LineCurve::drop(self : LineCurve, p : Vec3) -> (Double, Double) {
  let v = self.vector
  let t = (p - self.point).dot(v) / @geom.vector_length_squared(v)
  let gap = dist(along(self.point, t, v), p)
  let step = t / self.scale
  let raw = self.knots.lo +
    (step - self.domain.lo) / self.domain.length() * self.knots.length()
  let t = self.knots.clamp(raw)
  if t != raw {
    (t, dist(self.eval(t), p))
  } else {
    (t, gap)
  }
}

///|
/// The turned face's point at NURBS parameters (`evaluate_point`): a cylinder's and a cone's
/// from its angle and height, the others' from the net.
fn Turned::point(self : Turned, u : Double, v : Double) -> Vec3 {
  let radius : Double = match self.kind {
    Cylinder(radius~) => radius
    Cone(radius~, half_angle~) =>
      cone_radius(radius, half_angle, self.height(v))
    _ => return self.net.eval(u, v)
  }
  let { origin: o, x, y, } = self.frame
  let a = self.polar.angle(u)
  let cos = @det.cos(a * PI / 180.0)
  let sin = @det.sin(a * PI / 180.0)
  o +
  (x.scale(cos) + y.scale(sin)).scale(radius) +
  self.frame.z().scale(self.height(v))
}

///|
/// The height above the frame's origin at `v`.
fn Turned::height(self : Turned, v : Double) -> Double {
  let span = self.net.v()
  guard self.profile is Straight(line) else { return v }
  let step = line.domain
  step.lo + (v - span.lo) / span.length() * step.length()
}

///|
/// The point of the net at (u, v).
fn Net::eval(self : Net, u : Double, v : Double) -> Vec3 {
  let (us, nu) = basis(self.u_knots, self.u_degree, u)
  let (vs, nv) = basis(self.v_knots, self.v_degree, v)
  let blend = (sum : HPoint, k : Double, q : HPoint) => {
    (
      {
        x: sum.x + k * q.x,
        y: sum.y + k * q.y,
        z: sum.z + k * q.z,
        w: sum.w + k * q.w,
      } : HPoint)
  }
  let zero : HPoint = { x: 0.0, y: 0.0, z: 0.0, w: 0.0, }
  let mut out = zero
  for i, a in nu {
    let row = self.rows.get(us - self.u_degree + i).unwrap_or([])
    let mut sum = zero
    for j, b in nv {
      sum = blend(
        sum,
        b,
        row.get(vs - self.v_degree + j).unwrap_or(@geom.hpoint_zero),
      )
    }
    out = blend(out, a, sum)
  }
  euclid(out, true)
}

///|
/// The feet of `p` on the turned face with their distances, nearest first: two for a point on
/// a seam.
fn Turned::feet(self : Turned, p : Vec3) -> Array[(Vec2, Double)] {
  let out : Array[(Vec2, Double)] = []
  let arc : Span = { lo: 0.0, hi: self.degrees, }
  guard self.frame.start_plane(p, arc, BODY_TOL)
    is Some((flat, angles, _, true)) else {
    return out
  }
  let heights = match self.profile {
    Straight(line) => [line.drop(flat).0]
    Round(ring) => Polar::new(ring).drop(flat).map(found => found.0)
    Free(curve) => curve.feet(flat)
  }
  let (u_span, v_span) = (self.net.u(), self.net.v())
  for a in angles {
    guard self.polar.parameter(a) is Some(u) else { continue }
    for v in heights {
      if !(u >= u_span.lo && u <= u_span.hi && v >= v_span.lo && v <= v_span.hi) {
        continue
      }
      let gap = dist(p, self.point(u, v))
      let mut i = out.length()
      while i > 0 && out.get(i - 1) is Some((_, d)) && gap < d {
        i -= 1
      }
      out.insert(i, ({ x: u, y: v, }, gap))
    }
  }
  out
}

///|
/// The nearest place on the turned face to `p` and how far it is; of several, the one next to
/// `guess`.
fn Turned::drop(self : Turned, p : Vec3, guess : Vec2?) -> (Vec2, Double)? {
  let feet = self.feet(p)
  guard guess is Some(g) else { return feet.get(0) }
  let mut best : (Vec2, Double)? = None
  let mut score = @double.infinity
  for foot in feet {
    let d = foot.0 - g
    let off = d.x * d.x + d.y * d.y
    if off < score {
      score = off
      best = Some(foot)
    }
  }
  best
}

///|
/// The span of `u`, the basis functions on it and their first derivatives
/// (`univariate_first`).
fn basis_first(
  knots : Array[Double],
  p : Int32,
  u : Double,
) -> (Int32, FixedArray[Double], FixedArray[Double]) {
  let k = span_of(knots, p, u)
  let ndu = FixedArray::makei(p + 1, _ => FixedArray::make(p + 1, 0.0))
  let left = FixedArray::make(p + 1, 0.0)
  let right = FixedArray::make(p + 1, 0.0)
  ndu[0][0] = 1.0
  for j in 1..<(p + 1) {
    left[j] = u - at(knots, k + 1 - j)
    right[j] = at(knots, k + j) - u
    let mut saved = 0.0
    for r in 0..<j {
      ndu[j][r] = right[r + 1] + left[j - r]
      let temp = ndu[r][j - 1] / ndu[j][r]
      ndu[r][j] = saved + right[r + 1] * temp
      saved = left[j - r] * temp
    }
    ndu[j][j] = saved
  }
  let d0 = FixedArray::makei(p + 1, j => ndu[j][p])
  let d1 = FixedArray::makei(p + 1, r => {
    let mut d = 0.0
    if r >= 1 {
      d = 1.0 / ndu[p][r - 1] * ndu[r - 1][p - 1]
    }
    if r <= p - 1 {
      d += -1.0 / ndu[p][r] * ndu[r][p - 1]
    }
    d * p.to_double()
  })
  (k, d0, d1)
}

///|
/// The derivatives along u and v at (u, v) (`first_derivs_span`).
fn Net::partials(self : Net, u : Double, v : Double) -> (Vec3, Vec3) {
  let (ku, du0, du1) = basis_first(self.u_knots, self.u_degree, u)
  let (kv, dv0, dv1) = basis_first(self.v_knots, self.v_degree, v)
  let point = (i : Int32, j : Int32) => {
    self.rows
    .get(ku - self.u_degree + i)
    .unwrap_or([])
    .get(kv - self.v_degree + j)
    .unwrap_or(@geom.hpoint_zero)
  }
  let weight = (du : FixedArray[Double], dv : FixedArray[Double]) => {
    let mut x = 0.0
    for i, a in du {
      let mut t = 0.0
      for j, b in dv {
        t += point(i, j).w * b
      }
      x += t * a
    }
    x
  }
  let inv = 1.0 / weight(du0, dv0)
  let c0 = weight(du0, dv1)
  let c1 = weight(du1, dv0)
  let mut du = vec_zero
  let mut dv = vec_zero
  for i, a0 in du0 {
    for j, b0 in dv0 {
      let q = point(i, j)
      let p = euclid(q, true)
      let r00 = q.w * a0 * b0 * inv
      let r01 = (q.w * a0 * dv1[j] - c0 * r00) * inv
      let r10 = (q.w * du1[i] * b0 - c1 * r00) * inv
      du = along(du, r10, p)
      dv = along(dv, r01, p)
    }
  }
  (du, dv)
}

///|
/// The curve's direction at its start.
fn EdgeCurve::start_tangent(self : EdgeCurve) -> Vec3 {
  match self {
    Straight(l) => l.vector.scale(l.scale)
    Round(r) => r.nurb.derivs2(r.nurb.lo()).1
    Free(c) => c.derivs2(c.lo()).1
  }
}

///|
/// The knot next to a parameter, or the parameter itself when none is (`snap_to_knots`).
fn nearest_knot(knots : Array[Double], t : Double) -> Double {
  for k in knots {
    if (k - t).abs() < EFF_ZERO_SQRT / 100.0 {
      return k
    }
  }
  t
}

///|
/// The (u, v) line of an edge that runs round the axis or along the profile
/// (`drop_iso_curve`); `None` for any other curve.
fn Turned::drop_iso(self : Turned, c : EdgeCurve) -> Nurb? {
  if self.kind is Swept {
    return self.drop_side(c)
  }
  let span = c.span()
  let start = c.eval(span.lo)
  let feet = self.feet(start)
  guard feet.get(0) is Some((foot, _)) else { return None }
  let (u_span, v_span) = (self.net.u(), self.net.v())
  let tangent = c.start_tangent()
  let (du, _) = self.net.partials(foot.x, foot.y)
  // a curve that starts at a pole goes out at the u of the points just past it
  let foot : Vec2 = if @geom.vector_length(du) < EFF_ZERO &&
    self.feet(c.eval(span.at(0.001))).get(0) is Some((next, _)) {
    { x: nearest_knot(self.net.u_knots, next.x), y: foot.y, }
  } else {
    foot
  }
  let (du, dv) = self.net.partials(foot.x, foot.y)
  let degree = PI / 180.0
  let turn = (d : Vec3) => {
    @geom.vector_angle_between(d, tangent, 1.0e-24).unwrap_or(PI / 2.0)
  }
  let (round, forward) = if turn(du) < degree {
    (true, true)
  } else if turn(du) > PI - degree {
    (true, false)
  } else if turn(dv) < degree {
    (false, true)
  } else if turn(dv) > PI - degree {
    (false, false)
  } else {
    return None
  }
  // on a seam the end the curve goes in from
  let whole = feet.length() > 1
  let from = (at : Double, span : Span) => {
    let near = 1.0e-9 * span.length()
    if whole && ((at - span.lo).abs() <= near || (at - span.hi).abs() <= near) {
      if forward {
        span.lo
      } else {
        span.hi
      }
    } else {
      at
    }
  }
  let start_uv : Vec2 = if round {
    { x: from(foot.x, u_span), y: foot.y, }
  } else {
    { x: foot.x, y: from(foot.y, v_span), }
  }
  let (du, dv) = self.net.partials(start_uv.x, start_uv.y)
  let speed = @geom.vector_length(tangent)
  let scale = @geom.vector_length(if round { du } else { dv }) / speed
  let step = (if forward { 1.0 } else { -1.0 }) * span.length() / scale
  let end_uv : Vec2 = if round {
    { x: u_span.clamp(start_uv.x + step), y: v_span.clamp(start_uv.y), }
  } else {
    { x: u_span.clamp(start_uv.x), y: v_span.clamp(start_uv.y + step), }
  }
  if !(dist(self.point(end_uv.x, end_uv.y), c.eval(span.hi)) <= BODY_TOL) {
    return None
  }
  uv_line(start_uv, end_uv, span)
}
