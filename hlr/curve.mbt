// `solidcore-hlr/src/hlr/curve.rs`: evaluation of the edges of a body. Lines, circle and ellipse
// arcs, polynomial and rational splines (a traced intersection whose leader is a spline is that
// spline, within its tolerance). Records' curves are unbounded: every curve here is cut to its
// edge's interval, so `domain` and `breaks` are the edge's.

///|
/// A bounded curve in space.
priv enum C3 {
  Line(a~ : Vec3, b~ : Vec3)
  /// origin + x*rx*cos(t) + y*ry*sin(t), t in `range`.
  Arc(o~ : Vec3, x~ : Vec3, y~ : Vec3, r~ : Pair, range~ : Pair)
  /// Homogeneous control points (w = 1 for polynomial splines), and the same curve as Bézier
  /// pieces (none when it could not be split).
  Spline(
    degree~ : Int32,
    knots~ : Array[Double],
    points~ : Array[HPoint],
    pieces~ : Array[Piece3],
  )
  Polyline(Array[Vec3])
}

///|
/// Whether every sample of `c`, a few to each of its breaks, lies within `tolerance` of both
/// `surfaces`.
fn on_both_surfaces(
  c : C3,
  surfaces : (@brep.Surface, @brep.Surface),
  tolerance : Double,
) -> Bool {
  // Most samples checked; a longer curve's are spread evenly over it.
  let max_samples = 512
  let a = gap_to(surfaces.0) catch { _ => return false }
  let b = gap_to(surfaces.1) catch { _ => return false }
  let breaks = c.breaks()
  let samples = []
  for i in 0..<(breaks.length() - 1) {
    for k in 0..<4 {
      samples.push(
        breaks[i] + (breaks[i + 1] - breaks[i]) * k.to_double() / 4.0,
      )
    }
  }
  if breaks.last() is Some(t) {
    samples.push(t)
  }
  let stride = (samples.length() / max_samples).max(1)
  for i = 0; i < samples.length(); i = i + stride {
    let p = c.at(samples[i])
    if !(p.is_finite() && a(p) <= tolerance && b(p) <= tolerance) {
      return false
    }
  }
  true
}

///|
/// The angles of an edge's ends on its circle or ellipse, from its interval on its NURBS form,
/// unwrapped forward along the edge (a whole turn for a closed edge); its interval when it has no
/// form (`eval/label.rs`, `curve_interval`).
fn conic_interval(
  frame : @brep.Frame,
  radii : Pair,
  form : @brep.Curve?,
  interval : Pair,
) -> Pair raise HlrError {
  guard form is Some(form) else { return interval }
  let point = form_points(form)
  let angle = (t : Double) => {
    let p = point(t) - frame.origin
    rem_euclid(
      @det.atan2(p.dot(frame.y_axis) / radii.1, p.dot(frame.x_axis) / radii.0),
      TAU,
    )
  }
  let a0 = angle(interval.0)
  let a1 = angle(interval.1)
  let sweep = rem_euclid(a1 - a0, TAU)
  if !(a0.is_finite() && sweep.is_finite()) {
    raise Invalid("edge form")
  }
  (a0, a0 + (if sweep <= 1.0e-12 { TAU } else { sweep }))
}

///|
/// The points of a curve by its own parameter.
fn form_points(form : @brep.Curve) -> ((Double) -> Vec3) raise HlrError {
  match form {
    Line(start~, end~) => t => start + (end - start).scale(t)
    Spline(knots~, points~) => {
      let c = spline(
        knots,
        points.map(p => { x: p.x, y: p.y, z: p.z, w: 1.0, }),
      )
      t => c.at(t)
    }
    RationalSpline(knots~, homogeneous~) => {
      let c = spline(knots, homogeneous)
      t => c.at(t)
    }
    _ => raise Invalid("edge form")
  }
}

///|
/// The bounded curve of an edge. A line, circle or ellipse with a NURBS form has its bounds on the
/// form: a line's ends are evaluated there, a conic's angles come from `conic_interval`.
fn C3::of_edge(e : @brep.Edge) -> (C3, CurveAccuracy) raise HlrError {
  match (e.curve, e.nurbs) {
    (SurfaceIntersection(surfaces~, leader~, tolerance~), form) => {
      // A spline to follow (its form, or the leader itself) is a fitted curve, good to the
      // record's tolerance; a polyline leader carries no such curve.
      let fitted = match (form, leader) {
        (Some(Spline(..) | RationalSpline(..) as n), _) => n
        (None, Spline(..) as n) => n
        _ => raise Unsupported("surface intersection curve")
      }
      let c = C3::bounded(fitted, e.interval)
      // What is drawn is that spline: it has to lie on both surfaces, or the tolerance the record
      // claims says nothing and the drawing would show a wrong line.
      if !on_both_surfaces(c, surfaces, tolerance) {
        raise Unsupported("surface intersection curve")
      }
      (c, Bounded(tolerance))
    }
    (Line(..), Some(form)) => {
      let point = form_points(form)
      let a = point(e.interval.0)
      let b = point(e.interval.1)
      if !(a.is_finite() && b.is_finite()) {
        raise Invalid("edge form")
      }
      (Line(a~, b~), Analytic)
    }
    (Circle(frame~, radius~) as curve, form) =>
      (
        C3::bounded(
          curve,
          conic_interval(frame, (radius, radius), form, e.interval),
        ),
        Analytic,
      )
    (Ellipse(frame~, radii~) as curve, form) =>
      (
        C3::bounded(curve, conic_interval(frame, radii, form, e.interval)),
        Analytic,
      )
    (curve, _) => (C3::bounded(curve, e.interval), Analytic)
  }
}

///|
/// `c` between the parameters `t` on its own parameter (a line then runs over [0, 1], a polyline
/// over [0, its segments]).
fn C3::bounded(c : @brep.Curve, t : Pair) -> C3 raise HlrError {
  if !(t.0.is_finite() && t.1.is_finite() && t.0 < t.1) {
    raise Invalid("curve interval")
  }
  match c {
    Line(start~, end~) => {
      let d = end - start
      let a = start + d.scale(t.0)
      let b = start + d.scale(t.1)
      if !(a.is_finite() && b.is_finite()) {
        raise Invalid("curve interval")
      }
      Line(a~, b~)
    }
    Circle(frame~, radius~) =>
      Arc(
        o=frame.origin,
        x=frame.x_axis,
        y=frame.y_axis,
        r=(radius, radius),
        range=t,
      )
    Ellipse(frame~, radii~) =>
      Arc(o=frame.origin, x=frame.x_axis, y=frame.y_axis, r=radii, range=t)
    Polyline(points~) => Polyline(polyline_part(points, t))
    Spline(knots~, points~) =>
      part(knots, points.map(p => { x: p.x, y: p.y, z: p.z, w: 1.0, }), t)
    RationalSpline(knots~, homogeneous~) => part(knots, homogeneous, t)
    SurfaceIntersection(..) => raise Unsupported("surface intersection curve")
  }
}

///|
/// The curve under a placement: `point` maps positions, `direction` directions (a rigid motion,
/// which keeps the arcs' parameter and a spline's weights).
fn C3::placed(
  self : C3,
  point : (Vec3) -> Vec3,
  direction : (Vec3) -> Vec3,
) -> C3 raise HlrError {
  match self {
    Line(a~, b~) => Line(a=point(a), b=point(b))
    Arc(o~, x~, y~, r~, range~) =>
      Arc(o=point(o), x=direction(x), y=direction(y), r~, range~)
    Polyline(p) => Polyline(p.map(point))
    Spline(knots~, points~, ..) =>
      spline(
        knots,
        points.map(h => {
          let q = point(vec3(h.x / h.w, h.y / h.w, h.z / h.w))
          { x: q.x * h.w, y: q.y * h.w, z: q.z * h.w, w: h.w, }
        }),
      )
  }
}

///|
fn C3::domain(self : C3) -> Pair {
  match self {
    Line(..) => (0.0, 1.0)
    Arc(range~, ..) => range
    Spline(degree~, knots~, points~, ..) =>
      (
        knots.get(degree).unwrap_or(0.0),
        knots.get(points.length()).unwrap_or(1.0),
      )
    Polyline(p) => (0.0, (p.length() - 1).max(0).to_double())
  }
}

///|
fn C3::at(self : C3, t : Double) -> Vec3 {
  match self {
    Line(a~, b~) => a + (b - a).scale(t)
    Arc(o~, x~, y~, r~, ..) => {
      let (sin, cos) = @det.sin_cos(t)
      o + x.scale(r.0 * cos) + y.scale(r.1 * sin)
    }
    Spline(degree~, knots~, points~, ..) => de_boor(degree, knots, points, t)
    Polyline(p) => {
      let n = p.length()
      if n == 0 || t.is_nan() {
        return vec3_zero
      }
      let t = clamp_to(t, 0.0, (n - 1).to_double())
      let i = t.floor().to_int().min((n - 2).max(0))
      if i + 1 < n {
        p[i].lerp(p[i + 1], t - i.to_double())
      } else {
        p[i]
      }
    }
  }
}

///|
/// First derivative, by a central difference scaled to the domain for splines and polylines.
fn C3::d1(self : C3, t : Double) -> Vec3 {
  match self {
    Line(a~, b~) => b - a
    Arc(x~, y~, r~, ..) => {
      let (sin, cos) = @det.sin_cos(t)
      x.scale(-r.0 * sin) + y.scale(r.1 * cos)
    }
    _ => {
      let (t0, t1) = self.domain()
      let h = (t1 - t0) * 1.0e-6
      let a = (t - h).fmax(t0)
      let b = (t + h).fmin(t1)
      if b - a <= 0.0 {
        vec3_zero
      } else {
        (self.at(b) - self.at(a)).over(b - a)
      }
    }
  }
}

///|
/// Parameters that split the curve into pieces turning little, plus all interior knots.
fn C3::breaks(self : C3) -> Array[Double] {
  let (t0, t1) = self.domain()
  let out = [t0, t1]
  match self {
    Spline(knots~, ..) =>
      for k in knots {
        if k > t0 && k < t1 {
          out.push(k)
        }
      }
    Polyline(p) =>
      for i in 1..<(p.length() - 1) {
        out.push(i.to_double())
      }
    Arc(..) => {
      let n = ((t1 - t0) / (PI / 8.0)).ceil().fmax(1.0).to_int()
      for i in 1..<n {
        out.push(t0 + (t1 - t0) * i.to_double() / n.to_double())
      }
    }
    Line(..) => ()
  }
  // Only equal knots merge: a span narrower than rounding can still carry a whole arc.
  sorted_distinct(out)
}

///|
fn spline(knots : Array[Double], points : Array[HPoint]) -> C3 raise HlrError {
  let degree = knots.length() - points.length() - 1
  if degree < 0 {
    raise Unsupported("spline knot count")
  }
  if degree == 0 ||
    degree > @nurbs.MAX_SPLINE_DEGREE ||
    points.length() <= degree {
    raise Unsupported("spline degree")
  }
  Spline(degree~, knots~, points~, pieces=pieces(knots, points))
}

///|
/// The polyline's points between the parameters `t` (segment i spans [i, i + 1]).
fn polyline_part(points : Array[Vec3], t : Pair) -> Array[Vec3] raise HlrError {
  let n = points.length()
  if n < 2 {
    raise Invalid("polyline")
  }
  let last = (n - 1).to_double()
  let t0 = clamp_to(t.0, 0.0, last)
  let t1 = clamp_to(t.1, 0.0, last)
  let at = (x : Double) => {
    let i = x.floor().to_int().max(0).min(n - 2)
    points[i].lerp(points[i + 1], x - i.to_double())
  }
  let out = [at(t0)]
  for i in (t0.floor().to_int() + 1)..<t1.ceil().to_int() {
    if i < n {
      out.push(points[i])
    }
  }
  out.push(at(t1))
  out
}

///|
/// The spline's part between the parameters `t`, itself a clamped spline on them: the whole
/// spline as it stands when `t` is its whole active interval.
fn part(
  knots : Array[Double],
  points : Array[HPoint],
  t : Pair,
) -> C3 raise HlrError {
  let p = knots.length() - points.length() - 1
  guard p >= 0 &&
    knots.get(p) is Some(lo) &&
    knots.get(points.length()) is Some(hi) else {
    raise Unsupported("spline knot count")
  }
  if t.0 <= lo && hi <= t.1 {
    return spline(knots, points)
  }
  let a = t.0.fmax(lo)
  let b = t.1.fmin(hi)
  if !(a < b) {
    raise Unsupported("spline edge interval")
  }
  guard segment(p, knots, points, a, b) is Some((cut, net)) else {
    raise Unsupported("spline edge interval")
  }
  spline(cut, net)
}

///|
/// The Bernstein coefficients of the product of two polynomials given by theirs.
fn bernstein_product(a : Array[Double], b : Array[Double]) -> Array[Double] {
  let m = a.length() - 1
  let n = b.length() - 1
  if m < 0 || n < 0 {
    return []
  }
  Array::makei(m + n + 1, k => {
    let mut sum = 0.0
    for i in (k - n).max(0)..<(k.min(m) + 1) {
      sum += binomial(m, i) * binomial(n, k - i) * a[i] * b[k - i]
    }
    sum / binomial(m + n, k)
  })
}

///|
/// The sign a polynomial in Bernstein form keeps over its interval: +1, -1, 0 when it is zero (to
/// rounding) all along, `None` when that cannot be certified. All coefficients of one sign mean
/// the polynomial has it (their hull holds its graph); otherwise the interval is halved.
fn definite_sign(c : Array[Double], depth : Int32) -> Double? {
  let scale = c.fold(init=0.0, (m, x) => m.fmax(x.abs()))
  let eps = 1.0e-12 * scale
  if c.all(x => x.abs() <= eps) {
    return Some(0.0)
  }
  if c.all(x => x >= -eps) {
    return Some(1.0)
  }
  if c.all(x => x <= eps) {
    return Some(-1.0)
  }
  if depth >= 16 {
    return None
  }
  // de Casteljau at the middle.
  let row = c.copy()
  let n = c.length()
  let left = []
  let right = []
  for k = n; k > 0; k = k - 1 {
    left.push(row[0])
    right.push(row[k - 1])
    for i in 0..<(k - 1) {
      row[i] = 0.5 * (row[i] + row[i + 1])
    }
  }
  right.rev_in_place()
  guard definite_sign(left, depth + 1) is Some(a) &&
    definite_sign(right, depth + 1) is Some(b) else {
    return None
  }
  if a == b || b == 0.0 {
    Some(a)
  } else if a == 0.0 {
    Some(b)
  } else {
    None
  }
}

///|
/// The part of the piece within `r`, as fractions of the piece's span; `None` when it holds none.
fn Piece3::within(self : Piece3, r : Pair) -> Pair? {
  let a = r.0.fmax(self.span.0)
  let b = r.1.fmin(self.span.1)
  let len = self.span.1 - self.span.0
  if !(b > a && len > 0.0) {
    return None
  }
  let fa = clamp_to((a - self.span.0) / len, 0.0, 1.0)
  let fb = clamp_to((b - self.span.0) / len, 0.0, 1.0)
  if fb > fa {
    Some((fa, fb))
  } else {
    None
  }
}

///|
/// The way a spline's part `r` turns about the centre `o` in the plane of `u` and `v`: +1 or -1
/// when its angular speed keeps that sign all along (certified on each Bézier piece from the
/// Bernstein coefficients of `X Y' - Y X'`, which has the speed's sign as the weights are
/// positive), 0 when it does not turn, `None` when it turns back or this cannot be certified.
fn C3::turn_sign(self : C3, r : Pair, o : Vec3, u : Vec3, v : Vec3) -> Double? {
  guard self is Spline(pieces~, ..) else { return None }
  let mut sign = 0.0
  let mut checked = false
  for piece in pieces {
    guard piece.within(r) is Some((fa, fb)) else { continue }
    guard bezier_segment(piece.ctrl, fa, fb) is Some(seg) else { return None }
    if seg.any(q => !(q.w > 0.0)) {
      return None
    }
    let rel = (q : HPoint) => q.xyz() - o.scale(q.w)
    let x = seg.map(q => rel(q).dot(u))
    let y = seg.map(q => rel(q).dot(v))
    let p = seg.length() - 1
    if p <= 0 {
      return None
    }
    let d = (c : Array[Double]) => {
      Array::makei(p, i => p.to_double() * (c[i + 1] - c[i]))
    }
    let xy = bernstein_product(x, d(y))
    let yx = bernstein_product(y, d(x))
    guard definite_sign(xy.mapi((i, a) => a - yx[i]), 0) is Some(s) else {
      return None
    }
    checked = true
    if s != 0.0 {
      if sign != 0.0 && s != sign {
        return None
      }
      sign = s
    }
  }
  if checked {
    Some(sign)
  } else {
    None
  }
}

///|
/// Points whose hull holds the spline's part `r`: the projected control points of its Bézier
/// pieces cut to `r`. They close in on the curve as `r` shrinks. `None` for other curves, or when
/// a weight is not positive.
fn C3::hull(self : C3, r : Pair) -> Array[Vec3]? {
  guard self is Spline(pieces~, ..) else { return None }
  let out = []
  // The pieces run in parameter order: start at the first one that can reach past r.0 and stop
  // after r.1, so a part costs its own pieces, not the whole curve's.
  for i in partition_point(pieces, p => p.span.1 <= r.0)..<pieces.length() {
    let piece = pieces[i]
    if piece.span.0 >= r.1 {
      break
    }
    guard piece.within(r) is Some((fa, fb)) else { continue }
    guard bezier_segment(piece.ctrl, fa, fb) is Some(seg) else { return None }
    for q in seg {
      if !(q.w > 0.0) {
        return None
      }
      guard q.project() is Some(p) else { return None }
      out.push(p)
    }
  }
  if out.is_empty() {
    None
  } else {
    Some(out)
  }
}

///|
/// De Boor evaluation of a (rational) B-spline at `t`, clamped to the active domain.
fn de_boor(
  p : Int32,
  knots : Array[Double],
  ctrl : Array[HPoint],
  t : Double,
) -> Vec3 {
  let n = ctrl.length()
  if p < 1 || n <= p || knots.length() < n + p + 1 || t.is_nan() {
    return vec3_zero
  }
  let t = clamp_to(t, knots[p], knots[n])
  // Span k with knots[k] <= t < knots[k+1], last nonempty span at the end.
  let k = p + partition_point(knots[p + 1:n], u => u <= t)
  let d = FixedArray::makei(p + 1, j => ctrl[j + k - p])
  for r in 1..<(p + 1) {
    for j = p; j >= r; j = j - 1 {
      let a = knots[j + k - p]
      let b = knots[j + 1 + k - r]
      let alpha = if b - a == 0.0 { 0.0 } else { (t - a) / (b - a) }
      let beta = 1.0 - alpha
      let q = d[j - 1]
      let c = d[j]
      d[j] = {
        x: beta * q.x + alpha * c.x,
        y: beta * q.y + alpha * c.y,
        z: beta * q.z + alpha * c.z,
        w: beta * q.w + alpha * c.w,
      }
    }
  }
  let h = d[p]
  if h.w == 0.0 {
    vec3_zero
  } else {
    vec3(h.x / h.w, h.y / h.w, h.z / h.w)
  }
}

///|
/// The circle a curve lies on, if it is one: centre, unit normal, radius. Checked at many
/// parameters against `tol` (relative to the radius), so rational circle splines are recognised.
fn as_circle(c : C3, tol : Double) -> (Vec3, Vec3, Double)? {
  match c {
    Arc(o~, x~, y~, r~, ..) => {
      if !((r.0 - r.1).abs() <= tol * r.0) {
        return None
      }
      guard x.cross(y).normalized() is Some(n) else { return None }
      Some((o, n, r.0))
    }
    Spline(degree~, points~, ..) => {
      let (t0, t1) = c.domain()
      let at = (f : Double) => c.at(t0 + (t1 - t0) * f)
      let a = at(0.0)
      let b = at(1.0)
      let m = at(0.5)
      // Circumcentre of a, m and a third point (b may equal a for a full circle).
      let third = if a.dist(b) < 1.0e-9 * (1.0 + a.len()) {
        at(0.25)
      } else {
        b
      }
      let u = m - a
      let v = third - a
      let n = u.cross(v)
      let n2 = n.len2()
      if n2 <= 1.0e-24 {
        return None
      }
      let centre = a +
        (v.scale(u.len2()) - u.scale(v.len2())).cross(n).scale(1.0 / (2.0 * n2))
      guard n.normalized() is Some(normal) else { return None }
      let r = centre.dist(a)
      // On one knot span of a (rational) spline of degree p, f = w^2 (|P - c|^2 - r^2) is a
      // polynomial of degree 2p. At 2p + 3 Chebyshev points of the span it is at most
      // w_max^2 2 r d (d the largest distance from the circle there), so everywhere at most 4
      // times that (their Lebesgue constant is below 4), and as w >= w_min the distance anywhere
      // is at most 4 (w_max / w_min)^2 d: weights near zero cannot hide a swerve.
      let mut w_min = MAX
      let mut w_max = -MAX
      for h in points {
        w_min = w_min.fmin(h.w)
        w_max = w_max.fmax(h.w)
      }
      if !(w_min > 0.0 && w_max.is_finite()) {
        return None
      }
      let off = (p : Vec3) => {
        (p.dist(centre) - r).abs().fmax((p - centre).dot(normal).abs())
      }
      let n = (2 * degree + 3).max(9)
      let mut d = 0.0
      let breaks = c.breaks()
      for i in 0..<(breaks.length() - 1) {
        let s0 = breaks[i]
        let s1 = breaks[i + 1]
        let mid = 0.5 * (s0 + s1)
        let half = 0.5 * (s1 - s0)
        d = d.fmax(off(c.at(s0))).fmax(off(c.at(s1)))
        for k in 0..<n {
          d = d.fmax(
            off(
              c.at(
                mid +
                half *
                @det.cos(PI * (2 * k + 1).to_double() / (2 * n).to_double()),
              ),
            ),
          )
        }
      }
      // Relative to the curve's own size when that is smaller than the radius: a nearly straight
      // curve fits a huge circle, whose radius says nothing about the error.
      let size = match hull_box(points) {
        Some((lo, hi)) => (hi - lo).len()
        None => r
      }
      if 4.0 * @det.powi(w_max / w_min, 2) * d <= tol * r.fmin(size) {
        Some((centre, normal, r))
      } else {
        None
      }
    }
    _ => None
  }
}

///|
/// The box of the points.
fn box_of(points : Array[Vec3]) -> (Vec3, Vec3)? {
  guard points.get(0) is Some(first) else { return None }
  let mut lo = first
  let mut hi = first
  for p in points {
    lo = lo.min(p)
    hi = hi.max(p)
  }
  Some((lo, hi))
}

///|
/// The box of control points.
fn hull_box(points : Array[HPoint]) -> (Vec3, Vec3)? {
  box_of(points.filter(h => h.w != 0.0).map(h => h.xyz().over(h.w)))
}
