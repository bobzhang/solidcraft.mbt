// Interpolation of points by a closed cubic spline. Ported from
// `solidcore/crates/solidcore-kernel/src/curve/fit_projection.rs` (upstream:
// none; SolidCraft's own).

///|
/// Can a closed spline run through these points: the last is the first, there
/// are three different ones, and no two neighbours are one.
pub fn check_periodic(p : ArrayView[@values.Vec2]) -> Unit raise FitError {
  let n = p.length()
  let ok = n >= 4 &&
    n <= MAX_CONTROLS &&
    p[0] == p[n - 1] &&
    p.all(p => p.finite() && p.x.abs() < 1.0e9 && p.y.abs() < 1.0e9)
  let mut regular = ok
  for i in 1..<n {
    let h = distance(p[i - 1], p[i])
    if !(@values.is_finite(h) && h > 1.0e-9) {
      regular = false
      break
    }
  }
  if !regular {
    raise Invalid(
      "periodic fit needs three distinct cyclic samples, exact closure, and regular bounded chords",
    )
  }
  let distinct = []
  for p in p {
    if !distinct.contains(p) {
      distinct.push(p)
    }
    if distinct.length() == 3 {
      return
    }
  }
  raise Invalid("periodic fit needs three distinct samples")
}

///|
/// The spans of the closed spline through the points, with their chords as
/// parameters and the curvature continuous all round: a cyclic tridiagonal
/// system, solved as an open one with a correction of rank one.
fn cyclic_beziers(
  p : ArrayView[@values.Vec2],
) -> Array[@values.Seg2] raise FitError {
  check_periodic(p)
  let n = p.length() - 1
  let h = Array::makei(n, i => distance(p[i], p[i + 1]))
  fn previous(i : Int32) -> Int32 {
    if i == 0 {
      n - 1
    } else {
      i - 1
    }
  }

  let diagonal = Array::makei(n, i => 2.0 * (h[previous(i)] + h[i]))
  let rhs = Array::makei(n, i => {
    let j = previous(i)
    ((p[i + 1] - p[i]).over(h[i]) - (p[i] - p[j]).over(h[j])).scale(6.0)
  })
  let corner = h[n - 1]
  let gamma = -diagonal[0]
  diagonal[0] = diagonal[0] - gamma
  diagonal[n - 1] = diagonal[n - 1] - corner * corner / gamma
  fn solve(rhs : Array[@values.Vec2]) -> Unit raise FitError {
    let diagonal = diagonal.copy()
    fn check(i : Int32) raise FitError {
      let d = diagonal[i]
      if !@values.is_finite(d) || d.abs() < 1.0e-12 * (h[i] + h[previous(i)]) {
        raise Invalid("cyclic interpolation has an ill-conditioned pivot")
      }
      d
    }

    for i in 1..<n {
      let factor = h[i - 1] / check(i - 1)
      diagonal[i] = diagonal[i] - factor * h[i - 1]
      rhs[i] = rhs[i] - rhs[i - 1].scale(factor)
    }
    for i = n - 1; i >= 0; i = i - 1 {
      let d = check(i)
      let next = if i + 1 < n {
        rhs[i + 1].scale(h[i])
      } else {
        @values.vec2_zero
      }
      let r = (rhs[i] - next).over(d)
      if !r.finite() {
        raise Invalid("cyclic interpolation overflow")
      }
      rhs[i] = r
    }
  }

  solve(rhs)
  let correction = Array::make(n, @values.vec2_zero)
  correction[0] = @values.vec2(gamma, 0.0)
  correction[n - 1] = @values.vec2(corner, 0.0)
  solve(correction)
  let denominator = 1.0 + correction[0].x + corner * correction[n - 1].x / gamma
  if !@values.is_finite(denominator) || denominator.abs() <= 1.0e-12 {
    raise Invalid("cyclic interpolation correction is singular")
  }
  let factor = (rhs[0] + rhs[n - 1].scale(corner / gamma)).over(denominator)
  let second = rhs.mapi((i, v) => v - factor.scale(correction[i].x))
  let out = []
  for i in 0..<n {
    let next = if i + 1 == n { 0 } else { i + 1 }
    let (a, b) = (p[i], p[i + 1])
    let chord = b - a
    let share = h[i] * h[i] / 6.0
    let t0 = chord - (second[i].scale(2.0) + second[next]).scale(share)
    let t1 = chord + (second[i] + second[next].scale(2.0)).scale(share)
    let (p1, p2) = (a + t0.over(3.0), b - t1.over(3.0))
    for p in [a, p1, p2, b] {
      if !(p.finite() && p.x.abs() < 1.0e9 && p.y.abs() < 1.0e9) {
        raise Invalid("cyclic interpolation controls are out of range")
      }
    }
    out.push(@values.Seg2::Cubic(p0=a, p1~, p2~, p3=b))
  }
  out
}

///|
/// The spline through the points as cubic Bézier segments: a natural one, or a
/// closed one, whose last point is its first.
pub fn fit_beziers(
  p : ArrayView[@values.Vec2],
  periodic~ : Bool = false,
) -> Array[@values.Seg2] raise FitError {
  if periodic {
    return cyclic_beziers(p)
  }
  natural_spans(p).map(s => {
    Cubic(p0=s.a, p1=s.a + s.da.over(3.0), p2=s.b - s.db.over(3.0), p3=s.b)
  })
}
