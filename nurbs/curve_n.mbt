// `solidcore-nurbs/src/spline.rs`, its last part: `CurveN` and `ArcLength`.

///|
/// A non-rational B-spline curve whose control points have any one number of
/// coordinates: a point in space together with other values that vary along it (an
/// intersection curve with its parameters on both surfaces).
#derive(Eq, Debug)
pub(all) struct CurveN {
  degree : Int32
  knots : Array[Double]
  ctrl : Array[Array[Double]]
}

///|
/// The curve of degree `degree` through `points` at the increasing parameters
/// `params` (global interpolation, The NURBS Book A9.1: clamped, interior knots by
/// averaging the parameters).
pub fn CurveN::interpolate(
  params : ArrayView[Double],
  points : ArrayView[Array[Double]],
  degree : Int32,
) -> CurveN raise SplineError {
  let fit = interpolate_curve(params, points, degree) catch {
    e => raise Invalid(e.to_string())
  }
  { degree, knots: fit.knots, ctrl: fit.controls, }
}

///|
/// The closed curve of odd degree `degree` through `points` at `params`, back at
/// the first point at the last parameter (one parameter more than points), its
/// first `degree - 1` derivatives equal at its two ends: it runs on across its
/// seam without a corner.
pub fn CurveN::interpolate_closed(
  params : ArrayView[Double],
  points : ArrayView[Array[Double]],
  degree : Int32,
) -> CurveN raise SplineError {
  let fit = interpolate_closed_curve(params, points, degree) catch {
    e => raise Invalid(e.to_string())
  }
  { degree, knots: fit.knots, ctrl: fit.controls, }
}

///|
/// The point and first derivative at `t` (clamped to the curve's range).
pub fn CurveN::eval(
  self : CurveN,
  t : Double,
) -> (Array[Double], Array[Double])? {
  if self.fits() && finite_in_order(self.knots) {
    self.eval_unchecked_knots(t)
  } else {
    None
  }
}

///|
/// Whether the degree, knot and control counts fit together, and every control
/// has as many coordinates as the first (Rust's type says so).
fn CurveN::fits(self : CurveN) -> Bool {
  let p = self.degree
  let n = self.ctrl.length()
  p >= 0 &&
  n > p &&
  self.knots.length() == n + p + 1 &&
  self.ctrl.all(c => c.length() == self.ctrl[0].length())
}

///|
/// Evaluates at `t` a curve that `fits` and whose knots are known to be finite and
/// non-decreasing (used by `ArcLength`, which checks once upfront).
fn CurveN::eval_unchecked_knots(
  self : CurveN,
  t : Double,
) -> (Array[Double], Array[Double])? {
  let p = self.degree
  let n = self.ctrl.length()
  if p < 0 || n <= p || self.knots.length() != n + p + 1 || !t.is_finite() {
    return None
  }
  let lo = self.knots[p]
  let hi = self.knots[n]
  if !(lo.is_finite() && hi.is_finite() && lo <= hi) {
    return None
  }
  let t = t.held(lo, hi)
  let span = span_of(self.knots, p, n, t)
  // (`p <= span < n`)
  if !(t >= self.knots[span] && t <= self.knots[span + 1]) {
    return None
  }
  guard basis_ders(self.knots, span, p, t) is Some((b, db)) else { return None }
  let size = self.ctrl[0].length()
  let x = Array::make(size, 0.0)
  let dx = Array::make(size, 0.0)
  for j in 0..<(p + 1) {
    for k, ck in self.ctrl[span - p + j] {
      // (a control longer than the first can only come of one changed since)
      if k < size {
        x[k] += b[j] * ck
        dx[k] += db[j] * ck
      }
    }
  }
  if !x.all(v => v.is_finite()) || !dx.all(v => v.is_finite()) {
    return None
  }
  Some((x, dx))
}

///|
/// The speed in space (the length of the first three coordinates' derivative) at
/// `t`.
fn CurveN::speed(self : CurveN, t : Double) -> Double? {
  guard self.eval_unchecked_knots(t) is Some((_, d)) else { return None }
  let mut sum = -0.0
  for k, x in d {
    if k < 3 {
      sum += x * x
    }
  }
  Some(@det.sqrt(sum))
}

///|
/// The length in space (the first three coordinates) from `a` to `b`: 8-point
/// Gauss–Legendre.
fn CurveN::length_between(self : CurveN, a : Double, b : Double) -> Double? {
  let mid = 0.5 * (a + b)
  let half = 0.5 * (b - a)
  let mut sum = 0.0
  for node in gauss_8 {
    let (x, w) = node
    guard self.speed(mid + half * x) is Some(speed) else { return None }
    sum += w * half * speed
  }
  Some(sum)
}

///|
/// Nodes and weights of the 8-point Gauss–Legendre rule on [-1, 1].
pub let gauss_8 : ReadOnlyArray[(Double, Double)] = [
  (-0.9602898564975362, 0.10122853629037626),
  (-0.7966664774136267, 0.22238103445337447),
  (-0.525532409916329, 0.3137066458778873),
  (-0.1834346424956498, 0.362683783378362),
  (0.1834346424956498, 0.362683783378362),
  (0.525532409916329, 0.3137066458778873),
  (0.7966664774136267, 0.22238103445337447),
  (0.9602898564975362, 0.10122853629037626),
]

///|
/// Pieces of each knot span that `ArcLength` integrates over.
const ARC_PIECES_PER_SPAN : Int32 = 8

///|
/// Length in space along a `CurveN` (its first three coordinates), for points
/// evenly spaced by length: each knot span split into 8 pieces, each integrated
/// with 8-point Gauss–Legendre (a polynomial curve's speed is smooth within a
/// span, so this is exact to rounding for the cubics it is used on).
#derive(Eq, Debug)
struct ArcLength {
  /// Each piece's start and end parameter and the length before it.
  pieces : Array[(Double, Double, Double)]
  total : Double
}

///|
/// The table of `c` (`None` for a curve that does not evaluate or has no finite
/// length).
pub fn ArcLength::of(c : CurveN) -> ArcLength? {
  let p = c.degree
  let n = c.ctrl.length()
  if n > MAX_KNOTS || !c.fits() || !finite_in_order(c.knots) {
    return None
  }
  let pieces = []
  let mut total = 0.0
  for k in p..<n {
    let a = c.knots[k]
    let b = c.knots[k + 1]
    if !(b > a) {
      continue
    }
    let per = ARC_PIECES_PER_SPAN.to_double()
    for i in 0..<ARC_PIECES_PER_SPAN {
      let s = a + (b - a) * i.to_double() / per
      let e = a + (b - a) * (i + 1).to_double() / per
      pieces.push((s, e, total))
      guard c.length_between(s, e) is Some(length) else { return None }
      total += length
    }
  }
  if total.is_finite() && !pieces.is_empty() {
    Some({ pieces, total, })
  } else {
    None
  }
}

///|
/// The whole length.
pub fn ArcLength::total(self : ArcLength) -> Double {
  self.total
}

///|
/// The parameter of `c` (the curve the table is of) at length `s` along it
/// (clamped to the curve): Newton's method within the piece holding it, kept inside
/// that piece by bisection.
pub fn ArcLength::param_at(self : ArcLength, c : CurveN, s : Double) -> Double? {
  if !s.is_finite() {
    return None
  }
  let s = s.held(0.0, self.total)
  let mut k = 0
  let mut end = self.pieces.length()
  while k < end {
    let mid = k + (end - k) / 2
    if self.pieces[mid].2 <= s {
      k = mid + 1
    } else {
      end = mid
    }
  }
  k = (k - 1).max(0)
  guard self.pieces.get(k) is Some((a, b, before)) else { return None }
  let tol = 1.0e-13 * (1.0 + self.total)
  let mut lo = a
  let mut hi = b
  let after = match self.pieces.get(k + 1) {
    Some(q) => q.2
    None => self.total
  }
  let piece = after - before
  let mut u = if piece > 0.0 {
    a + (b - a) * ((s - before) / piece).held(0.0, 1.0)
  } else {
    a
  }
  for _ in 0..<60 {
    guard c.length_between(a, u) is Some(length) else { return None }
    let f = before + length - s
    if f.abs() <= tol {
      break
    }
    if f > 0.0 {
      hi = u
    } else {
      lo = u
    }
    guard c.speed(u) is Some(v) else { return None }
    // (a speed of zero gives no step)
    let next = if v > 0.0 { u - f / v } else { @double.infinity }
    u = if next.is_finite() && next > lo && next < hi {
      next
    } else {
      0.5 * (lo + hi)
    }
  }
  Some(u)
}
