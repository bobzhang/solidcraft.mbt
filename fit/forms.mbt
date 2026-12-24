// Control splines in homogeneous points: their Bézier spans, a fitted spline as
// a control spline, and the extent of one that is a line. Ported from
// `solidcore/crates/solidcore-kernel/src/curve/fit_projection.rs` (upstream:
// none; SolidCraft's own) and, for `bezier_spans`, from
// `crates/sketch/src/nurbs.rs`.

///|
const EPSILON : Double = 2.220446049250313e-16

///|
/// A control spline with its own knots; no `weights` are all 1.
#derive(Eq, Debug)
pub(all) struct PlanarSpline {
  degree : Int32
  knots : Array[Double]
  points : Array[@values.Vec2]
  weights : Array[Double]
}

///|
/// Homogeneous control points. Only the ratios of weights matter: the largest
/// becomes 1, so that none overflows.
pub fn homogeneous_controls(
  p : ArrayView[@values.Vec2],
  weights : ArrayView[Double],
) -> Array[@geom.HPoint] raise FitError {
  if (!weights.is_empty() && weights.length() != p.length()) ||
    p.any(p => !p.finite()) ||
    weights.any(w => !@values.is_finite(w) || w <= 0.0) {
    raise Invalid("invalid points or weights")
  }
  let mut most = if weights.is_empty() { 1.0 } else { weights[0] }
  for w in weights {
    most = fmax(most, w)
  }
  p.mapi((i, q) => {
    let w = (if weights.is_empty() { 1.0 } else { weights[i] }) / most
    { x: q.x * w, y: q.y * w, z: 0.0, w, }
  })
}

///|
/// The Bézier spans of the spline of degree `d` with these knots over `c`, in
/// order, between the knots `lo` and `hi`: each knot there, the ends too, is
/// inserted until it is there `d` times. Without the ends the first span of an
/// open knot vector would keep a control point off the curve.
pub fn bezier_spans(
  knots : ArrayView[Double],
  c : ArrayView[@geom.HPoint],
  d : Int32,
  lo : Double,
  hi : Double,
) -> Array[Array[@geom.HPoint]]? {
  let domain = []
  for x in knots {
    if x >= lo && x <= hi && !(domain is [.., last] && last == x) {
      domain.push(x)
    }
  }
  let (k, c) = try @nurbs.insert_to_multiplicity(d, knots, c, domain, d) catch {
    _ => return None
  } noraise {
    r => r
  }
  if d < 1 || k.length() <= c.length() {
    return None
  }
  let spans = []
  for i in d..<c.length() {
    if k[i] < k[i + 1] {
      spans.push(c[i - d:i + 1].to_owned())
    }
  }
  Some(spans)
}

///|
/// A fitted spline as control splines of at most `limit` points each. The knots
/// are the chords from the start where that keeps the shape to rounding, and
/// else each Bézier span keeps its own points.
pub fn fit_splines(
  p : ArrayView[@values.Vec2],
  periodic : Bool,
  limit : Int32,
) -> Array[PlanarSpline] raise FitError {
  let n = p.length()
  if n < 2 ||
    n > MAX_CONTROLS ||
    p.any(p => !p.finite()) ||
    limit < 4 ||
    limit > MAX_CONTROLS {
    raise Invalid(
      "fit points and the control budget must be finite and bounded",
    )
  }
  let h = Array::makei(n - 1, i => fmax(distance(p[i], p[i + 1]), 1.0e-9))
  if h.any(v => !@values.is_finite(v)) {
    raise Invalid("fit chord lengths are not finite")
  }
  let spans = fit_beziers(p, periodic~).map(s => {
    match s {
      Cubic(p0~, p1~, p2~, p3~) => FixedArray::from_array([p0, p1, p2, p3])
      _ => []
    }
  })
  if spans.length() != h.length() ||
    spans.any(s => s.length() != 4 || s.any(p => !p.finite())) {
    raise Invalid("fit spans cannot be represented accurately")
  }
  let out = []
  let size = limit - 3
  for from = 0; from < spans.length(); from = from + size {
    let to = if from + size < spans.length() {
      from + size
    } else {
      spans.length()
    }
    let spans = spans[from:to]
    if compact_fit(spans, h[from:to]) is Some(compact) {
      out.push(compact)
      continue
    }
    for spans in spans.chunks((limit - 1) / 3) {
      let points = [spans[0][0]]
      let knots = [0.0, 0.0, 0.0, 0.0]
      for i, s in spans {
        points.append([s[1], s[2], s[3]])
        for _ in 0..<(if i + 1 == spans.length() { 4 } else { 3 }) {
          knots.push((i + 1).to_double())
        }
      }
      check_control(points.length(), 3, knots, [], limit~)
      out.push({ degree: 3, knots, points, weights: [], })
    }
  }
  out
}

///|
fn lerp(a : @values.Vec2, b : @values.Vec2, t : Double) -> @values.Vec2 {
  a + (b - a).scale(t)
}

///|
/// Spans that join with continuous curvature as one control spline over their
/// chords; `None` when the spans made from it again would miss by more than
/// rounding.
fn compact_fit(
  spans : ArrayView[FixedArray[@values.Vec2]],
  h : ArrayView[Double],
) -> PlanarSpline? {
  let n = spans.length()
  if n == 0 || h.length() != n {
    return None
  }
  let (first, last) = (spans[0], spans[n - 1])
  let knots = [0.0, 0.0, 0.0, 0.0]
  let widths = []
  let mut t = 0.0
  for i, length in h {
    let next = t + length
    if next <= t || !@values.is_finite(next) {
      return None
    }
    widths.push(next - t)
    t = next
    for _ in 0..<(if i + 1 == n { 4 } else { 1 }) {
      knots.push(t)
    }
  }
  let points = [first[0], first[1]]
  for i in 1..<n {
    let (left, right) = (spans[i - 1], spans[i])
    let (h0, h1) = (widths[i - 1], widths[i])
    // Carried on from the longer span: by its own length at most.
    let (b, c, ratio) = if h1 >= h0 {
      (right[1], right[2], h0 / h1)
    } else {
      (left[2], left[1], h1 / h0)
    }
    points.push(b + (b - c).scale(ratio))
  }
  points.push(last[2])
  points.push(last[3])
  let ok = try check_control(points.length(), 3, knots, []) catch {
    _ => false
  } noraise {
    _ => true
  }
  if !ok {
    return None
  }
  // The inner points of each span, from the control points.
  let inner = widths.mapi((i, b) => {
    let a = if i > 0 { widths[i - 1] } else { 0.0 }
    let c = if i + 1 < n { widths[i + 1] } else { 0.0 }
    let sum = a + b + c
    (
      lerp(points[i + 1], points[i + 2], a / sum),
      lerp(points[i + 2], points[i + 1], c / sum),
    )
  })
  let mut scale = 1.0
  for s in spans {
    for p in s {
      scale = fmax(fmax(scale, p.x.abs()), p.y.abs())
    }
  }
  let tolerance = scale * EPSILON * 128.0
  for i, expected in spans {
    let (b, c) = inner[i]
    let a = if i == 0 {
      first[0]
    } else {
      lerp(inner[i - 1].1, b, widths[i - 1] / (widths[i - 1] + widths[i]))
    }
    let d = if i + 1 == n {
      last[3]
    } else {
      lerp(c, inner[i + 1].0, widths[i] / (widths[i] + widths[i + 1]))
    }
    for k, p in [a, b, c, d] {
      if distance(p, expected[k]) > tolerance || !p.finite() {
        return None
      }
    }
  }
  Some({ degree: 3, knots, points, weights: [], })
}

///|
/// The two ends of the line that a spline covers when its control points all lie
/// on one, to within `roundoff`: one point twice when it does not move. `None`
/// for a curve that is not a line.
pub fn linear_image(
  p : ArrayView[@values.Vec2],
  degree : Int32,
  knots : ArrayView[Double],
  weights : ArrayView[Double],
  roundoff : Double,
) -> (@values.Vec2, @values.Vec2)? raise FitError {
  check_control(p.length(), degree, knots, weights)
  if !@values.is_finite(roundoff) || roundoff < 0.0 || p.any(p => !p.finite()) {
    raise Invalid("invalid projected controls or roundoff budget")
  }
  let origin = p[0]
  let mut far = origin
  for q in p {
    if distance(q, origin) >= distance(far, origin) {
      far = q
    }
  }
  let length = distance(far, origin)
  if length <= roundoff {
    return Some((origin, origin))
  }
  if !@values.is_finite(length) || length <= 0.0 {
    raise Invalid("invalid projected direction")
  }
  let axis = (far - origin).over(length)
  if p.any(p => axis.cross(p - origin).abs() > roundoff) {
    return None
  }
  let scalar = p.map(p => @values.vec2((p - origin).dot(axis), 0.0))
  let mut scale = 1.0
  for s in scalar {
    scale = fmax(scale, s.x.abs())
  }
  let accuracy = fmax(scale * EPSILON * 8192.0, 1.0e-10)
  let controls = homogeneous_controls(scalar, weights)
  guard bezier_spans(knots, controls, degree, knots[degree], knots[p.length()])
    is Some(spans) else {
    raise Invalid("the spline has no spans")
  }
  let work = Ref((64 * spans.length() + 4096) * (degree + 1) * (degree + 1))
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for span in spans {
    let (a, b) = bezier_scalar_range(span, accuracy, work)
    lo = fmin(lo, a)
    hi = fmax(hi, b)
  }
  // Once more the accuracy, for the mapping and the taking of spans.
  Some((origin + axis.scale(lo - accuracy), origin + axis.scale(hi + accuracy)))
}

///|
/// Bounds of a coordinate and of its weight, rounded outwards.
priv struct Bound {
  x0 : Double
  x1 : Double
  w0 : Double
  w1 : Double
}

///|
fn Bound::range(self : Bound) -> (Double, Double) raise FitError {
  let { x0, x1, w0, w1, } = self
  if w0 <= 0.0 {
    raise Invalid("scalar range weight lost numerical precision")
  }
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for v in [x0 / w0, x0 / w1, x1 / w0, x1 / w1] {
    lo = fmin(lo, v)
    hi = fmax(hi, v)
  }
  let (lo, hi) = (@numerics.next_down(lo), @numerics.next_up(hi))
  if !(@values.is_finite(lo) && @values.is_finite(hi)) {
    raise Invalid("scalar range overflow")
  }
  (lo, hi)
}

///|
fn Bound::mid(self : Bound, o : Bound) -> Bound {
  fn below(a : Double, b : Double) {
    @numerics.next_down(
      @numerics.next_down(a * 0.5) + @numerics.next_down(b * 0.5),
    )
  }

  fn above(a : Double, b : Double) {
    @numerics.next_up(@numerics.next_up(a * 0.5) + @numerics.next_up(b * 0.5))
  }

  {
    x0: below(self.x0, o.x0),
    x1: above(self.x1, o.x1),
    w0: below(self.w0, o.w0),
    w1: above(self.w1, o.w1),
  }
}

///|
/// Bounds of `x / w` over a Bézier span with positive weights, each within
/// `tolerance` of a value it takes. `work` is what it may cost, and is lowered
/// by what it did.
pub fn bezier_scalar_range(
  ctrl : ArrayView[@geom.HPoint],
  tolerance : Double,
  work : Ref[Int32],
) -> (Double, Double) raise FitError {
  if ctrl.length() < 2 ||
    ctrl.length() > MAX_DEGREE + 1 ||
    !@values.is_finite(tolerance) ||
    tolerance <= 0.0 ||
    ctrl.any(p => !p.is_finite() || p.w <= 0.0 || !@values.is_finite(p.x / p.w)) {
    raise Invalid(
      "scalar range needs finite controls, positive weights and tolerance",
    )
  }
  let whole = ctrl.map(p => Bound::{ x0: p.x, x1: p.x, w0: p.w, w1: p.w, })
  let stack = [(whole, 0)]
  let mut inner = (@double.infinity, @double.neg_infinity)
  let mut outer = inner
  while stack.pop() is Some((points, depth)) {
    let n = points.length()
    let ranges = points.map(p => p.range())
    let (f, l) = (ranges[0], ranges[n - 1])
    inner = (fmin(fmin(inner.0, f.1), l.1), fmax(fmax(inner.1, f.0), l.0))
    let mut lo = @double.infinity
    let mut hi = @double.neg_infinity
    for r in ranges {
      lo = fmin(lo, r.0)
      hi = fmax(hi, r.1)
    }
    if lo >= inner.0 - tolerance && hi <= inner.1 + tolerance {
      outer = (fmin(outer.0, lo), fmax(outer.1, hi))
      continue
    }
    let cost = n * n
    if depth >= 48 || work.val < cost {
      raise Invalid(
        "could not certify the projected spline extent within the precision/work limit",
      )
    }
    work.val -= cost
    let left = []
    let right = []
    let mut level = points
    while !level.is_empty() {
      left.push(level[0])
      right.push(level[level.length() - 1])
      let from = level
      level = Array::makei(from.length() - 1, i => from[i].mid(from[i + 1]))
    }
    right.rev_in_place()
    stack.push((right, depth + 1))
    stack.push((left, depth + 1))
  }
  outer
}
