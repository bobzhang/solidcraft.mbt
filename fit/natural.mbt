// Interpolation of points by a natural cubic spline, and the knots of control
// splines. Ported from
// `solidcore/crates/solidcore-kernel/src/curve/fit_projection.rs` (upstream:
// none; SolidCraft's own). References: Piegl & Tiller, *The NURBS Book*, §§1.4,
// 5.2.
//
// The cyclic fit is in `cyclic.mbt`; the rest of that file in `forms.mbt`.

///|
/// The highest degree of a control spline.
pub const MAX_DEGREE : Int32 = 9

///|
/// The most control or fit points.
pub const MAX_CONTROLS : Int32 = 16_384

///|
const MAX_WEIGHT_RATIO : Double = 1.0e12

///|
/// Why points or knots make no curve.
#derive(Eq, Debug)
pub(all) suberror FitError {
  Invalid(String)
}

///|
/// One cubic Hermite span: its ends, and its derivatives there over the span.
#derive(Eq, Debug)
pub(all) struct Span {
  a : @values.Vec2
  b : @values.Vec2
  da : @values.Vec2
  db : @values.Vec2
}

///|
/// Check the knots and weights of a clamped control spline over `n` points; no
/// `weights` are all 1.
pub fn check_control(
  n : Int32,
  degree : Int32,
  knots : ArrayView[Double],
  weights : ArrayView[Double],
  limit~ : Int32 = MAX_CONTROLS,
) -> Unit raise FitError {
  if degree < 1 ||
    degree > MAX_DEGREE ||
    n <= degree ||
    n > limit ||
    limit > MAX_CONTROLS {
    raise Invalid(
      "a clamped spline needs more controls than its degree and a bounded control count",
    )
  }
  let mut ordered = knots.length() == n + degree + 1
  for i, k in knots {
    if !@values.is_finite(k) || (i > 0 && k < knots[i - 1]) {
      ordered = false
    }
  }
  if !ordered {
    raise Invalid("invalid clamped knot count or order")
  }
  let (lo, hi) = (knots[degree], knots[n])
  let span = hi - lo
  if span <= 0.0 ||
    !@values.is_finite(span) ||
    knots[:degree + 1].any(k => k != lo) ||
    knots[n:].any(k => k != hi) {
    raise Invalid("the spline knots must clamp a finite nonempty domain")
  }
  let mut run = 0
  for i in (degree + 1)..<n {
    let x = knots[i]
    run = if knots[i - 1] == x { run + 1 } else { 1 }
    if x == lo || x == hi || run > degree {
      raise Invalid("an interior knot repeats too often")
    }
  }
  if !weights.is_empty() {
    if weights.length() != n ||
      weights.any(w => !@values.is_finite(w) || w <= 0.0) {
      raise Invalid("one finite positive weight is needed per control")
    }
    let mut least = @double.infinity
    let mut most = 0.0
    for w in weights {
      least = fmin(least, w)
      most = fmax(most, w)
    }
    if most / least > MAX_WEIGHT_RATIO {
      raise Invalid("the control weights differ too much")
    }
  }
}

///|
/// The degree a control spline over `n` points really has, and its clamped
/// uniform knots over 0 to 1.
pub fn uniform_knots(
  n : Int32,
  degree : Int32,
) -> (Int32, Array[Double]) raise FitError {
  if n < 2 || n > MAX_CONTROLS || degree < 1 || degree > MAX_DEGREE {
    raise Invalid("invalid control count or requested degree")
  }
  let d = if degree < n - 1 { degree } else { n - 1 }
  let spans = n - d
  let knots = Array::make(d + 1, 0.0)
  for i in 1..<spans {
    knots.push(i.to_double() / spans.to_double())
  }
  for _ in 0..<(d + 1) {
    knots.push(1.0)
  }
  (d, knots)
}

///|
/// The spans of the natural cubic spline through the points, with their chords
/// as parameters. Fewer than two points make none.
pub fn natural_spans(p : ArrayView[@values.Vec2]) -> Array[Span] raise FitError {
  let n = p.length()
  if n < 2 {
    return []
  }
  if n > MAX_CONTROLS || p.any(p => !p.finite()) {
    raise Invalid("invalid fit points")
  }
  let h = Array::makei(n - 1, i => fmax(distance(p[i], p[i + 1]), 1.0e-9))
  if h.any(v => !@values.is_finite(v)) {
    raise Invalid("fit chord lengths are not finite")
  }
  if n == 2 {
    let d = p[1] - p[0]
    return [{ a: p[0], b: p[1], da: d, db: d, }]
  }
  // The second derivatives at the inner points: a tridiagonal system.
  let m = n - 2
  let diag = Array::makei(m, i => 2.0 * (h[i] + h[i + 1]))
  let rhs = Array::makei(m, i => {
    ((p[i + 2] - p[i + 1]).over(h[i + 1]) - (p[i + 1] - p[i]).over(h[i])).scale(
      6.0,
    )
  })
  for i in 1..<m {
    let w = h[i] / diag[i - 1]
    diag[i] = diag[i] - w * h[i]
    rhs[i] = rhs[i] - rhs[i - 1].scale(w)
  }
  // With 0 at both ends.
  let bend = Array::make(n, @values.vec2_zero)
  for i = m - 1; i >= 0; i = i - 1 {
    let next = if i + 1 < m {
      bend[i + 2].scale(h[i + 1])
    } else {
      @values.vec2_zero
    }
    bend[i + 1] = (rhs[i] - next).over(diag[i])
  }
  Array::makei(n - 1, i => {
    let hi = h[i]
    let (a, b) = (p[i], p[i + 1])
    let slope = (b - a).over(hi)
    let d0 = slope - (bend[i].scale(2.0) + bend[i + 1]).scale(hi / 6.0)
    let d1 = slope + (bend[i] + bend[i + 1].scale(2.0)).scale(hi / 6.0)
    { a, b, da: d0.scale(hi), db: d1.scale(hi), }
  })
}
