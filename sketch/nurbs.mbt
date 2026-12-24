// A control spline with knots and weights of its own, and the closed control
// spline. Ported from `crates/sketch/src/nurbs.rs`.
//
// Not ported: `rational_record`, which hands a weighted spline to the kernel's
// general curves; `@fit.rational_closest` serves here instead.

///|
/// The knots and weights of a control spline over `n` points: clamped (each end
/// knot `degree + 1` times, no inner one more than `degree` times), `n + degree
/// + 1` knots that never fall, and one positive weight a point (none: all 1).
#derive(Eq, Debug)
pub(all) struct Nurbs {
  knots : Array[Double]
  weights : Array[Double]
}

///|
fn[T] fitted(f : () -> T raise @fit.FitError) -> T raise SketchError {
  f() catch {
    Invalid(why) => raise SketchError::Invalid(why)
  }
}

///|
/// How far a span raised in degree may miss the one it was raised from, as a
/// share of its largest coordinate or weight.
const RAISED_ROUNDOFF : Double = 1.0e-12

///|
/// The Bézier span of one degree less that `span` was raised from, if it was.
fn lowered_exactly(span : Array[@geom.HPoint]) -> Array[@geom.HPoint]? {
  let n = span.length() - 1
  if n < 2 {
    return None
  }
  let nf = n.to_double()
  let q = [span[0]]
  for i in 1..<n {
    let fi = i.to_double()
    q.push((span[i].scale(nf) - q[i - 1].scale(fi)).scale(1.0 / (nf - fi)))
  }
  fn size(p : @geom.HPoint) {
    fmax(fmax(p.x.abs(), p.y.abs()), p.z.abs())
  }

  let mut scale = 0.0
  let mut weights = 0.0
  for p in span {
    scale = fmax(scale, size(p))
    weights = fmax(weights, p.w.abs())
  }
  for i, p in span {
    let fi = i.to_double()
    let left = if i == 0 { @geom.hpoint_zero } else { q[i - 1].scale(fi / nf) }
    let right = if i == n {
      @geom.hpoint_zero
    } else {
      q[i].scale(1.0 - fi / nf)
    }
    let miss = left + right - p
    if !(size(miss) <= RAISED_ROUNDOFF * scale &&
      miss.w.abs() <= RAISED_ROUNDOFF * weights) {
      return None
    }
  }
  Some(q)
}

///|
fn flat(q : @geom.HPoint) -> @values.Vec2? {
  q.project().map(p => @values.vec2(p.x, p.y))
}

///|
/// The points of a span; `None` when one is at infinity.
fn flat_all(span : Array[@geom.HPoint]) -> Array[@values.Vec2]? {
  let out = []
  for q in span {
    guard flat(q) is Some(p) else { return None }
    out.push(p)
  }
  Some(out)
}

///|
/// The Bézier spans of the closed uniform spline over `ctrl`, one a control
/// point: the first `degree` points come again after the last. `None` for fewer
/// than `degree + 1` points.
fn closed_control_beziers(
  ctrl : Array[@values.Vec2],
  degree : Int32,
) -> Array[Array[@values.Vec2]]? {
  let n = ctrl.length()
  if degree <= 0 || n < degree + 1 {
    return None
  }
  let wrapped = Array::makei(n + degree, i => {
    let p = ctrl[i % n]
    @geom.HPoint::{ x: p.x, y: p.y, z: 0.0, w: 1.0, }
  })
  let knots = Array::makei(n + 2 * degree + 1, i => i.to_double())
  guard @fit.bezier_spans(
      knots,
      wrapped,
      degree,
      degree.to_double(),
      (n + degree).to_double(),
    )
    is Some(spans) else {
    return None
  }
  let pieces = []
  for span in spans {
    guard flat_all(span) is Some(piece) else { return None }
    pieces.push(piece)
  }
  guard pieces is [first, .., last] else { return None }
  // One point, reached by different roundings from its two sides.
  last[last.length() - 1] = first[0]
  Some(pieces)
}

///|
/// The curve through the points as exact control splines.
pub fn Nurbs::from_fit_points(
  points : Array[@values.Vec2],
  periodic : Bool,
) -> Array[(Array[@values.Vec2], Nurbs)] raise SketchError {
  if points.length() < 2 ||
    points.length() > MAX_SPLINE_POINTS ||
    points.any(p => !p.is_finite()) {
    raise Invalid(
      "spline knots: fit points must be finite and within the spline point limit",
    )
  }
  fitted(() => @fit.fit_splines(points, periodic, MAX_SPLINE_POINTS)).map(s => {
    (s.points, { knots: s.knots, weights: s.weights, })
  })
}

///|
/// Do they fit a control spline of `degree` over `n` points.
pub fn Nurbs::check(
  self : Nurbs,
  n : Int32,
  degree : Int32,
) -> Unit raise SketchError {
  fitted(() => {
    @fit.check_control(
      n,
      degree,
      self.knots,
      self.weights,
      limit=MAX_SPLINE_POINTS,
    )
  })
}

///|
fn Nurbs::fits(self : Nurbs, n : Int32, degree : Int32) -> Bool {
  try self.check(n, degree) catch {
    _ => false
  } noraise {
    _ => true
  }
}

///|
/// A weighted spline without exact pieces of the kinds a sketch has.
fn Nurbs::is_general(self : Nurbs, degree : Int32) -> Bool {
  degree != 2 && self.is_rational()
}

///|
fn Nurbs::is_rational(self : Nurbs) -> Bool {
  self.weights.any(w => w != self.weights[0])
}

///|
fn Nurbs::homogeneous(
  self : Nurbs,
  p : Array[@values.Vec2],
) -> Array[@geom.HPoint] {
  try @fit.homogeneous_controls(p, self.weights) catch {
    _ => []
  } noraise {
    h => h
  }
}

///|
/// The same curve run the other way, with its points in reverse too. The knots
/// are mirrored about zero, which keeps every one exactly.
pub fn Nurbs::reversed(self : Nurbs) -> Nurbs {
  let (knots, weights) = @nurbs.reversed_metadata(self.knots, self.weights)
  { knots, weights, }
}

///|
/// The point over `p` at `t` from 0 to 1 across the knots; `None` when they do
/// not fit the points.
pub fn Nurbs::point(
  self : Nurbs,
  p : Array[@values.Vec2],
  degree : Int32,
  t : Double,
) -> @values.Vec2? {
  let n = p.length()
  if !self.fits(n, degree) {
    return None
  }
  let (lo, hi) = (self.knots[degree], self.knots[n])
  self.eval(
    self.homogeneous(p),
    degree,
    lo + (hi - lo) * fmin(fmax(t, 0.0), 1.0),
  )
}

///|
/// The point at the knot `u`, by de Boor's algorithm, for knots that fit.
fn Nurbs::eval(
  self : Nurbs,
  h : Array[@geom.HPoint],
  d : Int32,
  u : Double,
) -> @values.Vec2? {
  let k = self.knots
  let n = h.length()
  if n <= d {
    return None
  }
  // The last knot up to `u` that starts a span.
  let mut s = d
  while s + 1 < n && k[s + 1] <= u {
    s += 1
  }
  let c = h[s - d:s + 1].to_owned()
  for r in 1..<=d {
    for j = d; j >= r; j = j - 1 {
      let i = s + j - d
      let (a, b) = (k[i], k[i + d + 1 - r])
      let alpha = if b > a { (u - a) / (b - a) } else { 0.0 }
      c[j] = c[j - 1].scale(1.0 - alpha) + c[j].scale(alpha)
    }
  }
  flat(c[d])
}

///|
/// The ends of the line the spline covers when its points lie on one, to within
/// `roundoff`; `None` for any other curve.
pub fn Nurbs::linear_image(
  self : Nurbs,
  p : Array[@values.Vec2],
  degree : Int32,
  roundoff : Double,
) -> (@values.Vec2, @values.Vec2)? raise SketchError {
  self.check(p.length(), degree)
  fitted(() => @fit.linear_image(p, degree, self.knots, self.weights, roundoff))
}

///|
/// The spline over `p` as its exact pieces, one a knot span: Béziers, or conics
/// for a weighted spline whose spans are conics or were raised from them.
/// `None` for any other weighted one.
pub fn Nurbs::segs(
  self : Nurbs,
  p : Array[@values.Vec2],
  degree : Int32,
) -> Array[@values.Seg2]? {
  let n = p.length()
  if !self.fits(n, degree) {
    return None
  }
  let (lo, hi) = (self.knots[degree], self.knots[n])
  guard @fit.bezier_spans(self.knots, self.homogeneous(p), degree, lo, hi)
    is Some(spans) else {
    return None
  }
  let rational = self.is_rational()
  let out = []
  for span in spans {
    if !rational {
      guard flat_all(span) is Some(piece) && @profile.bezier(piece) is Some(seg) else {
        return None
      }
      out.push(seg)
      continue
    }
    let mut h = span
    while h.length() > 3 {
      guard lowered_exactly(h) is Some(lower) else { return None }
      h = lower
    }
    guard h is [ha, hx, hb] &&
      flat(ha) is Some(a) &&
      flat(hx) is Some(apex) &&
      flat(hb) is Some(b) else {
      return None
    }
    let w = hx.w / (ha.w * hb.w).sqrt()
    if !(@values.is_finite(w) && w > 0.0) {
      return None
    }
    out.push(Conic(a~, apex~, b~, w~))
  }
  Some(out)
}

///|
/// Points along the spline over `p`, evenly within each knot span.
pub fn Nurbs::polyline(
  self : Nurbs,
  p : Array[@values.Vec2],
  degree : Int32,
) -> Array[@values.Vec2] {
  let n = p.length()
  if !self.fits(n, degree) {
    return []
  }
  let (lo, hi) = (self.knots[degree], self.knots[n])
  let breaks = self.knots.filter(x => x >= lo && x <= hi)
  breaks.dedup()
  let h = self.homogeneous(p)
  let out = []
  fn add(u : Double) {
    if self.eval(h, degree, u) is Some(q) {
      out.push(q)
    }
  }

  for i in 1..<breaks.length() {
    let (a, b) = (breaks[i - 1], breaks[i])
    for k in 0..<SPAN_SAMPLES {
      add(a + (b - a) * k.to_double() / SPAN_SAMPLES.to_double())
    }
  }
  add(hi)
  out
}

///|
/// Do the knots and weights of every spline fit it.
pub fn Sketch::validate_spline_knots(self : Sketch) -> Unit raise SketchError {
  for c in self.curves {
    if c.kind is Spline(pts~, control~, degree~, periodic~, nurbs=Some(own), ..) {
      if !control || periodic {
        raise Invalid(
          "spline knots: only an open control spline has its own knots",
        )
      }
      own.check(pts.length(), degree)
    }
  }
}
