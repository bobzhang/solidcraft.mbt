// `solidcore-nurbs/src/plan.rs` (`EvalSurface`), `plan/uv.rs` (its domain, periods and
// wrapping) and `solidcore-kernel/src/eval/surface_plan.rs`: a face's surface in the form it is
// evaluated in. Cylinders and cones given without a NURBS form are exact revolutions of
// their generator; spheres, tori, revolutions, blends and sweeps aren't covered.

///|
/// A surface in the evaluator's own form.
priv enum EvalSurface {
  /// `origin + u·du + v·dv`.
  Plane(@values.Vec3, @values.Vec3, @values.Vec3)
  Nurbs(NurbsForm)
  /// The generator from `a` (at height `top`) down to `b` (at height `bottom`), at
  /// parameter minus the height, turned about the unit `axis` through `origin`.
  Revolved(
    a~ : @values.Vec3,
    b~ : @values.Vec3,
    top~ : Double,
    bottom~ : Double,
    origin~ : @values.Vec3,
    axis~ : @values.Vec3,
  )
}

///|
/// A rational tensor B-spline; control point `(i, j)` is `ctrl[j·nu + i]`.
priv struct NurbsForm {
  degree : (Int32, Int32)
  knots : (Array[Double], Array[Double])
  count : (Int32, Int32)
  ctrl : Array[@geom.HPoint]
  /// Whether it closes on itself along each direction.
  closed : (Bool, Bool)
  /// Whether each side is one point: u's least and greatest, v's least and
  /// greatest.
  points : (Bool, Bool, Bool, Bool)
  basis : (Basis, Basis)
}

///|
/// The basis functions and slopes along one direction at the last parameter asked for:
/// a grid asks for the same one many times.
priv struct Basis {
  mut at : Double
  mut span : Int32
  values : FixedArray[Double]
  slopes : FixedArray[Double]
}

///|
fn Basis::new() -> Basis {
  {
    at: @double.not_a_number,
    span: 0,
    values: FixedArray::make(@nurbs.W, 0.0),
    slopes: FixedArray::make(@nurbs.W, 0.0),
  }
}

///|
/// The functions at `t`, for `knots` of degree `p` over `n` controls. False where
/// there are none.
fn Basis::move_to(
  self : Basis,
  knots : Array[Double],
  p : Int32,
  n : Int32,
  t : Double,
) -> Bool {
  if self.at == t {
    return true
  }
  // (most often the span of the parameter before)
  let k = self.span
  let span = if k >= p && k < n && knots[k] <= t && t < knots[k + 1] {
    k
  } else {
    @nurbs.span_of(knots, p, n, t)
  }
  if p <= 2 && span >= p && span + p < knots.length() {
    low_basis(knots, span, p, t, self.values, self.slopes)
  } else if !@nurbs.basis_ders_into(knots, span, p, t, self.values, self.slopes) {
    self.at = @double.not_a_number
    return false
  }
  self.span = span
  self.at = t
  true
}

///|
/// `@nurbs.basis_ders_into` for degree 1 or 2, operation for operation, its loops
/// written out: most surfaces are of these.
fn low_basis(
  knots : Array[Double],
  span : Int32,
  p : Int32,
  t : Double,
  values : FixedArray[Double],
  slopes : FixedArray[Double],
) -> Unit {
  let over = (a : Double, den : Double) => {
    if den != 0.0 {
      a / den
    } else {
      0.0
    }
  }
  let k0 = knots[span]
  let k1 = knots[span + 1]
  let right = k1 - t
  let left = t - k0
  let temp = over(1.0, right + left)
  if p == 1 {
    values[0] = right * temp
    values[1] = left * temp
    let d = over(1.0, k1 - k0)
    slopes[0] = -d
    slopes[1] = d
    return
  }
  // The functions of degree 1, then a step of A2.2 to degree 2.
  let n0 = right * temp
  let n1 = left * temp
  let below = knots[span - 1]
  let above = knots[span + 2]
  let a = over(n0, right + (t - below))
  let b = over(n1, above - t + left)
  values[0] = right * a
  values[1] = (t - below) * a + (above - t) * b
  values[2] = left * b
  let d0 = over(n0, k1 - below)
  let d1 = over(n1, above - k0)
  slopes[0] = (0.0 - d0) * 2.0
  slopes[1] = (d0 - d1) * 2.0
  slopes[2] = d1 * 2.0
}

///|
/// Point and first partials at (u, v): `@nurbs.nurbs_derivs`, operation for operation,
/// without its tables made anew each time. Where cancellation asks for that function's
/// second way, it is called.
fn NurbsForm::derivs(
  self : NurbsForm,
  u : Double,
  v : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3)? {
  let (pu, pv) = self.degree
  let (nu, nv) = self.count
  let (bu, bv) = self.basis
  if !bu.move_to(self.knots.0, pu, nu, u) ||
    !bv.move_to(self.knots.1, pv, nv, v) {
    return None
  }
  let u0 = bu.span - pu
  let v0 = bv.span - pv
  let mut x = 0.0
  let mut y = 0.0
  let mut z = 0.0
  let mut w = 0.0
  let mut xu = 0.0
  let mut yu = 0.0
  let mut zu = 0.0
  let mut wu = 0.0
  let mut xv = 0.0
  let mut yv = 0.0
  let mut zv = 0.0
  let mut wv = 0.0
  let mut max_xyz = 0.0
  let mut max_weight = 0.0
  for b in 0..<(pv + 1) {
    let start = (v0 + b) * nu + u0
    let nb = bv.values[b]
    let db = bv.slopes[b]
    for a in 0..<(pu + 1) {
      let c = self.ctrl[start + a]
      max_xyz = max_xyz.fmax(c.x.abs()).fmax(c.y.abs()).fmax(c.z.abs())
      max_weight = max_weight.fmax(c.w.abs())
      let k = bu.values[a] * nb
      x += c.x * k
      y += c.y * k
      z += c.z * k
      w += c.w * k
      let k = bu.slopes[a] * nb
      xu += c.x * k
      yu += c.y * k
      zu += c.z * k
      wu += c.w * k
      let k = bu.values[a] * db
      xv += c.x * k
      yv += c.y * k
      zv += c.z * k
      wv += c.w * k
    }
  }
  if w.abs() > 1.0e-300 {
    let p = @values.vec3(x / w, y / w, z / w)
    let over = 1.0 / w
    let du = @values.vec3(
      (xu - p.x * wu) * over,
      (yu - p.y * wu) * over,
      (zu - p.z * wu) * over,
    )
    let dv = @values.vec3(
      (xv - p.x * wv) * over,
      (yv - p.y * wv) * over,
      (zv - p.z * wv) * over,
    )
    if p.is_finite() && du.is_finite() && dv.is_finite() {
      let scale = (max_xyz + most(p) * max_weight) / w.abs() * ROOT_EPSILON
      if most(du) > scale * sum_abs(bu.slopes, pu) * sum_abs(bv.values, pv) &&
        most(dv) > scale * sum_abs(bv.slopes, pv) * sum_abs(bu.values, pu) {
        return Some((p, du, dv))
      }
    }
  }
  @nurbs.nurbs_derivs(
    self.degree,
    (self.knots.0, self.knots.1),
    self.count,
    self.ctrl,
    (u, v),
  )
}

///|
/// The square root of the double's epsilon, 2⁻²⁶.
const ROOT_EPSILON : Double = 1.4901161193847656e-8

///|
fn most(v : @values.Vec3) -> Double {
  v.x.abs().fmax(v.y.abs()).fmax(v.z.abs())
}

///|
fn sum_abs(b : FixedArray[Double], p : Int32) -> Double {
  let mut sum = 0.0
  for k in 0..<(p + 1) {
    sum += b[k].abs()
  }
  sum
}

///|
/// How a face's record parameters become its evaluator's.
priv enum Params {
  Same
  /// A cylinder or cone without a NURBS form: (angle, height) to (−height, angle).
  Height
}

///|
fn Params::to_eval(self : Params, uv : @values.Vec2) -> @values.Vec2 {
  match self {
    Same => uv
    Height => { x: -uv.y, y: uv.x, }
  }
}

///|
/// The parameter box of a surface and its periods.
priv struct Domain {
  range : ((Double, Double)?, (Double, Double)?)
  period : (Double?, Double?)
}

///|
fn Domain::range_of(self : Domain, d : Int32) -> (Double, Double)? {
  if d == 0 {
    self.range.0
  } else {
    self.range.1
  }
}

///|
fn Domain::period_of(self : Domain, d : Int32) -> Double? {
  if d == 0 {
    self.period.0
  } else {
    self.period.1
  }
}

///|
/// The parameter box and periods of the surface.
fn EvalSurface::domain(self : EvalSurface) -> Domain {
  match self {
    Plane(_, _, _) => { range: (None, None), period: (None, None), }
    Nurbs(n) => {
      let u = n.interval(0)
      let v = n.interval(1)
      let period = (r : (Double, Double), shut : Bool) => {
        if shut && r.1 - r.0 > 0.0 {
          Some(r.1 - r.0)
        } else {
          None
        }
      }
      {
        range: (Some(u), Some(v)),
        period: (period(u, n.closed.0), period(v, n.closed.1)),
      }
    }
    Revolved(top~, bottom~, ..) =>
      {
        range: (Some((-top, -bottom)), Some((0.0, TAU))),
        period: (None, Some(TAU)),
      }
  }
}

///|
/// The active knot interval along `d`.
fn NurbsForm::interval(self : NurbsForm, d : Int32) -> (Double, Double) {
  if d == 0 {
    (self.knots.0[self.degree.0], self.knots.0[self.count.0])
  } else {
    (self.knots.1[self.degree.1], self.knots.1[self.count.1])
  }
}

///|
/// Relative closeness of a spline's first and last control rows that makes it
/// closed.
const CLOSED : Double = 1.0e-9

///|
fn cartesian(c : @geom.HPoint) -> @values.Vec3? {
  if c.w != 0.0 {
    Some(@values.vec3(c.x / c.w, c.y / c.w, c.z / c.w))
  } else {
    None
  }
}

///|
/// The diagonal of a control net's box; `None` when a weight vanishes or the net
/// is a point.
fn net_extent(ctrl : Array[@geom.HPoint]) -> Double? {
  let bounds = Bounds::new()
  for c in ctrl {
    guard cartesian(c) is Some(p) else { return None }
    bounds.add(p)
  }
  let extent = bounds.diagonal()
  if extent.is_finite() && extent > 0.0 {
    Some(extent)
  } else {
    None
  }
}

///|
/// Two control points the same within `CLOSED` of the net's extent, weights
/// included.
fn same_point(a : @geom.HPoint, b : @geom.HPoint, extent : Double) -> Bool {
  match (cartesian(a), cartesian(b)) {
    (Some(p), Some(q)) =>
      p.dist(q) <= CLOSED * extent &&
      (a.w - b.w).abs() <= CLOSED * a.w.abs().fmax(b.w.abs())
    _ => false
  }
}

///|
/// Knots of degree `p` over `n` control points, clamped at both ends. The
/// outermost knots take no part in the spline over its interval, so they need
/// not repeat.
fn clamped(p : Int32, n : Int32, k : Array[Double]) -> Bool {
  if p < 1 || k.length() != n + p + 1 {
    return false
  }
  for i in 1..<p {
    if k[i] != k[i + 1] || k[n + i - 1] != k[n + i] {
      return false
    }
  }
  true
}

///|
/// The tensor spline of a record's net, `rows[i][j]` with i along u.
fn NurbsForm::of(
  u_knots : Array[Double],
  v_knots : Array[Double],
  rows : Array[Array[@geom.HPoint]],
) -> NurbsForm? {
  let nu = rows.length()
  if nu == 0 {
    return None
  }
  let nv = rows[0].length()
  if rows.iter().any(r => r.length() != nv) {
    return None
  }
  let ctrl = []
  for j in 0..<nv {
    for i in 0..<nu {
      ctrl.push(rows[i][j])
    }
  }
  // (each direction checked as a curve of its first control points)
  guard EvalSpline::checked(u_knots, Array::makei(nu, i => rows[i][0]))
    is Some(u) &&
    EvalSpline::checked(v_knots, rows[0]) is Some(v) else {
    return None
  }
  if ctrl
    .iter()
    .any(c => {
      !(c.x.is_finite() && c.y.is_finite() && c.z.is_finite() && c.w.is_finite())
    }) {
    return None
  }
  let mut closed = (false, false)
  let mut points = (false, false, false, false)
  if net_extent(ctrl) is Some(extent) {
    let same = (a : Int32, b : Int32) => same_point(ctrl[a], ctrl[b], extent)
    let all = (n : Int32, f : (Int32) -> Bool) => {
      for i in 0..<n {
        if !f(i) {
          break false
        }
      } nobreak {
        true
      }
    }
    closed = (
      clamped(u.degree, nu, u_knots) &&
      all(nv, j => same(j * nu, j * nu + nu - 1)),
      clamped(v.degree, nv, v_knots) && all(nu, i => same(i, (nv - 1) * nu + i)),
    )
    let one = (a : Int32, b : Int32) => {
      match (cartesian(ctrl[a]), cartesian(ctrl[b])) {
        (Some(p), Some(q)) => p.dist(q) <= CLOSED * extent
        _ => false
      }
    }
    points = (
      all(nv, j => one(0, j * nu)),
      all(nv, j => one(nu - 1, j * nu + nu - 1)),
      all(nu, i => one(0, i)),
      all(nu, i => one((nv - 1) * nu, (nv - 1) * nu + i)),
    )
  }
  Some({
    degree: (u.degree, v.degree),
    knots: (u_knots, v_knots),
    count: (nu, nv),
    ctrl,
    closed,
    points,
    basis: (Basis::new(), Basis::new()),
  })
}

///|
/// How far past an end of the interval, relative to its size, a parameter is
/// still that end: rounding, not a period away.
const WRAP_SLACK : Double = 1.0e-12

///|
/// `x` moved by whole periods into `[a, b]` when it lies outside. A parameter a
/// rounding past an end is that end.
fn wrap_into(x : Double, range : (Double, Double)) -> Double {
  let (a, b) = range
  let period = b - a
  if (x >= a && x <= b) || !(period > 0.0) {
    return x
  }
  let slack = WRAP_SLACK * period.fmax(a.abs()).fmax(b.abs())
  if x > b && x - b <= slack {
    return b
  }
  if x < a && a - x <= slack {
    return a
  }
  let w = x - ((x - a) / period).floor() * period
  w.fmax(a).fmin(b)
}

///|
/// `x` moved by whole periods to lie within half a period of `near`.
fn unwrap_near(x : Double, near : Double, period : Double?) -> Double {
  match period {
    Some(p) if p > 0.0 => x - round((x - near) / p) * p
    _ => x
  }
}

///|
/// Rust's `f64::round`: halves away from zero.
fn round(x : Double) -> Double {
  let t = x.trunc()
  if (x - t).abs() >= 0.5 {
    if x < 0.0 {
      t - 1.0
    } else {
      t + 1.0
    }
  } else {
    t
  }
}

///|
/// `uv` with each parameter along which a spline closes on itself moved by whole
/// periods into the active knot interval.
fn EvalSurface::wrap(self : EvalSurface, uv : @values.Vec2) -> @values.Vec2 {
  match self {
    Nurbs(n) =>
      {
        x: if n.closed.0 {
          wrap_into(uv.x, n.interval(0))
        } else {
          uv.x
        },
        y: if n.closed.1 {
          wrap_into(uv.y, n.interval(1))
        } else {
          uv.y
        },
      }
    _ => uv
  }
}

///|
/// Point and first partial derivatives.
fn EvalSurface::derivs(
  self : EvalSurface,
  u : Double,
  v : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3)? {
  if !(u.is_finite() && v.is_finite()) {
    return None
  }
  match self {
    Plane(origin, du, dv) => Some((origin + du.scale(u) + dv.scale(v), du, dv))
    Nurbs(n) => {
      let q = if n.closed.0 || n.closed.1 {
        self.wrap({ x: u, y: v, })
      } else {
        { x: u, y: v, }
      }
      n.derivs(q.x, q.y)
    }
    Revolved(a~, b~, top~, bottom~, origin~, axis~) => {
      // The generator, a line from −top to −bottom.
      let span = top - bottom
      let dc = (b - a).scale(1.0 / span)
      let c = a + (b - a).scale((u + top) / span)
      let (sin, cos) = @det.sin_cos(v)
      let rot = (x : @values.Vec3) => {
        x.scale(cos) +
        axis.cross(x).scale(sin) +
        axis.scale(axis.dot(x) * (1.0 - cos))
      }
      let r = rot(c - origin)
      Some((origin + r, rot(dc), axis.cross(r)))
    }
  }
}

///|
/// The point at `q`, where the surface evaluates.
fn EvalSurface::point(self : EvalSurface, q : @values.Vec2) -> @values.Vec3? {
  match self.derivs(q.x, q.y) {
    Some((p, _, _)) => Some(p)
    None => None
  }
}

///|
/// The unit normal from the first partials: `None` where they are parallel or
/// one vanishes. (`plan/normal.rs`)
fn unit_normal(a : @values.Vec3, b : @values.Vec3) -> @values.Vec3? {
  let n = a.cross(b)
  let scale = a.dot(a) * b.dot(b)
  let n2 = n.dot(n)
  if scale > 1.0e-290 && scale < inf && n2 > 1.0e-290 && n2 < inf {
    if n2 <= 1.0e-20 * scale {
      return None
    }
    if n.normalized() is Some(unit) {
      return Some(unit)
    }
  }
  guard direction(a) is Some(a) && direction(b) is Some(b) else { return None }
  let n = a.cross(b)
  if n.dot(n) > 1.0e-20 {
    direction(n)
  } else {
    None
  }
}

///|
/// The unit direction of a vector of any length.
fn direction(v : @values.Vec3) -> @values.Vec3? {
  let scale = v.x.abs().fmax(v.y.abs()).fmax(v.z.abs())
  if !(scale > 0.0 && scale < inf) || !v.is_finite() {
    return None
  }
  let v = v.over(scale)
  Some(v.over(v.len()))
}

///|
/// Point and unit normal (`S_u × S_v`). A degenerate point takes its normal from
/// a step inside the domain; anything that still fails gives +Z rather than NaN.
fn EvalSurface::eval(
  self : EvalSurface,
  q : @values.Vec2,
) -> (@values.Vec3, @values.Vec3)? {
  guard self.derivs(q.x, q.y) is Some((p, du, dv)) else { return None }
  if unit_normal(du, dv) is Some(n) {
    return Some((p, n))
  }
  let h = 1.0e-6 * (1.0 + q.x.abs().fmax(q.y.abs()))
  let dom = self.domain()
  let inside = (d : Int32, t : Double) => {
    match dom.range_of(d) {
      Some((lo, hi)) => t >= lo && t <= hi
      None => true
    }
  }
  for step in [(1.0, 1.0), (-1.0, 1.0), (1.0, -1.0), (-1.0, -1.0)] {
    let u = q.x + step.0 * h
    let v = q.y + step.1 * h
    if inside(0, u) &&
      inside(1, v) &&
      self.derivs(u, v) is Some((_, a, b)) &&
      unit_normal(a, b) is Some(n) {
      return Some((p, n))
    }
  }
  Some((p, @values.vec3_z))
}

///|
/// Whether the surface is collapsed along direction `d` at `q`, to a point or to within
/// `reach`: a pole, where moving along `d` does not move the point (a cone's apex, a
/// sphere's pole). (`mesher/poles.rs`; the original asks its kernel's certified
/// classifier, this reads the control points of the iso-line through `q`.)
fn EvalSurface::pole(
  self : EvalSurface,
  q : @values.Vec2,
  d : Int32,
  reach : Double,
) -> Bool {
  guard self is Nurbs(n) else { return false }
  if !(q.x.is_finite() && q.y.is_finite()) {
    return false
  }
  let q = self.wrap(q)
  let other = 1 - d
  let (lo, hi) = n.interval(other)
  let x = comp(q, other)
  let near = 1.0e-9 * (hi - lo)
  let (first, last) = if d == 1 {
    (n.points.0, n.points.1)
  } else {
    (n.points.2, n.points.3)
  }
  if (first && (x - lo).abs() <= near) || (last && (x - hi).abs() <= near) {
    return true
  }
  reach > 0.0 && n.row_within(d, x.within(lo, hi), reach)
}

///|
/// Whether the box round the control points of the iso-line along `d` at `x` of the other
/// parameter is no larger than `reach`. Most are larger after two points.
fn NurbsForm::row_within(
  self : NurbsForm,
  d : Int32,
  x : Double,
  reach : Double,
) -> Bool {
  let (nu, nv) = self.count
  let (degree, knots, across, along, basis) = if d == 0 {
    (self.degree.1, self.knots.1, nv, nu, self.basis.1)
  } else {
    (self.degree.0, self.knots.0, nu, nv, self.basis.0)
  }
  if !basis.move_to(knots, degree, across, x) {
    return false
  }
  let first = basis.span - degree
  if first < 0 || basis.span >= across {
    return false
  }
  let bounds = Bounds::new()
  for i in 0..<along {
    let mut sum = @geom.hpoint_zero
    for k in 0..<(degree + 1) {
      let w = basis.values[k]
      let j = first + k
      let at = if d == 0 { j * nu + i } else { i * nu + j }
      sum = sum + self.ctrl[at].scale(w)
    }
    guard cartesian(sum) is Some(p) else { return false }
    bounds.add(p)
    if !(bounds.diagonal() <= reach) {
      return false
    }
  }
  along > 0 || inf <= reach
}

///|
/// Whether `q` is a pole along either direction.
fn EvalSurface::any_pole(
  self : EvalSurface,
  q : @values.Vec2,
  reach : Double,
) -> Bool {
  self.may_have_pole(reach) &&
  (self.pole(q, 0, reach) || self.pole(q, 1, reach))
}

///|
/// Whether any point can be a pole at all.
fn EvalSurface::may_have_pole(self : EvalSurface, reach : Double) -> Bool {
  self.has_pole() || (reach > 0.0 && self is Nurbs(_))
}

///|
/// Whether any side of the surface is one point.
fn EvalSurface::has_pole(self : EvalSurface) -> Bool {
  match self {
    Nurbs({ points: (false, false, false, false), .. }) => false
    Nurbs(_) => true
    _ => false
  }
}

///|
/// The surface kind of a face, for an error that names it.
fn kind(s : @brep.Surface) -> String {
  match s {
    Plane(..) | PlaneThrough(..) => "plane"
    Cylinder(..) => "cylinder"
    Cone(..) => "cone"
    Sphere(..) => "sphere"
    BallPatch(..) => "ball patch"
    Torus(..) => "torus"
    Spline(..) => "spline"
    RationalSpline(..) => "rational spline"
    PlacedRevolution(..) => "revolution"
    Blend(..) => "blend"
    Sweep(..) => "sweep"
  }
}

///|
/// Face `fi`'s surface in the evaluator's form, and how the record's parameters
/// map onto it.
fn eval_face(
  fi : Int32,
  face : @brep.Face,
) -> (EvalSurface, Params) raise TessError {
  let malformed = (what : String) => {
    TessError::Invalid("face \{fi} (\{kind(face.surface)}): \{what}")
  }
  // The generator of a cylinder or cone over the face's heights.
  let revolved = (frame : @brep.Frame, at : (Double) -> Double) => {
    let (h0, h1) = face.domain.1
    if !(h0.is_finite() && h1.is_finite() && h1 > h0) {
      raise malformed("a cylinder or cone face with no height")
    }
    guard frame.x_axis.cross(frame.y_axis).normalized() is Some(axis) else {
      raise malformed("an analytic surface's frame")
    }
    if !(at(h0) > 0.0 && at(h1) > 0.0) {
      raise Unsupported(
        kind=kind(face.surface),
        what="face \{fi} (\{kind(face.surface)}): it reaches its apex",
      )
    }
    let p = (h : Double) => {
      frame.origin + frame.x_axis.scale(at(h)) + axis.scale(h)
    }
    (
      EvalSurface::Revolved(
        a=p(h1),
        b=p(h0),
        top=h1,
        bottom=h0,
        origin=frame.origin,
        axis~,
      ),
      Params::Height,
    )
  }
  let surface = face.parameters()
  match surface {
    Plane(origin~, u_axis~, v_axis~) => (Plane(origin, u_axis, v_axis), Same)
    PlaneThrough(origin~, u_point~, v_point~) =>
      (Plane(origin, u_point - origin, v_point - origin), Same)
    Spline(u_knots~, v_knots~, points~) => {
      let rows = points.map(r => r.map(p => hpoint(p, 1.0)))
      guard NurbsForm::of(u_knots, v_knots, rows) is Some(n) else {
        raise malformed("a malformed spline surface")
      }
      (Nurbs(n), Same)
    }
    RationalSpline(u_knots~, v_knots~, homogeneous~) => {
      guard NurbsForm::of(u_knots, v_knots, homogeneous) is Some(n) else {
        raise malformed("a malformed rational spline surface")
      }
      (Nurbs(n), Same)
    }
    Cylinder(frame~, radius~) => revolved(frame, _ => radius)
    Cone(frame~, radius_at_origin~, half_angle~) => {
      let slope = @det.tan(half_angle)
      revolved(frame, h => radius_at_origin + h * slope)
    }
    _ =>
      raise Unsupported(
        kind=kind(surface),
        what="face \{fi} (\{kind(surface)}): this kind of surface",
      )
  }
}

///|
/// A box grown point by point.
priv struct Bounds {
  mut lo : @values.Vec3
  mut hi : @values.Vec3
}

///|
fn Bounds::new() -> Bounds {
  { lo: @values.vec3(inf, inf, inf), hi: @values.vec3(-inf, -inf, -inf), }
}

///|
fn Bounds::add(self : Bounds, p : @values.Vec3) -> Unit {
  let { lo, hi, } = self
  self.lo = @values.vec3(lo.x.fmin(p.x), lo.y.fmin(p.y), lo.z.fmin(p.z))
  self.hi = @values.vec3(hi.x.fmax(p.x), hi.y.fmax(p.y), hi.z.fmax(p.z))
}

///|
fn Bounds::diagonal(self : Bounds) -> Double {
  self.hi.dist(self.lo)
}
