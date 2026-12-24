// `solidcore-nurbs/src/clamped.rs`: the check that a knot vector is clamped and
// usable for `count` controls: its degree, its domain, end knots repeated
// `degree + 1` times and no interior knot repeated more than `degree` times,
// under a shared work budget.

///|
/// Most controls along one axis.
pub const CLAMPED_MAX_CONTROLS : Int32 = 16_384

///|
/// Most knots along one axis.
pub const CLAMPED_MAX_KNOTS : Int32 = 16_401

///|
/// Why a knot vector is refused.
#derive(Eq, Debug)
pub(all) suberror ClampedRefusal {
  /// More controls or knots than the bounds.
  Budget
  /// Not a clamped knot vector of a supported degree for these controls.
  Invalid
  /// The shared work budget ran out (charged one unit per knot).
  WorkExhausted
}

///|
/// The degree and domain of a nondecreasing finite knot vector for `count`
/// controls.
pub fn clamped_basis(
  knots : ArrayView[Double],
  count : Int32,
  work : Ref[Int64],
) -> (Int32, (Double, Double)) raise ClampedRefusal {
  if count > CLAMPED_MAX_CONTROLS || knots.length() > CLAMPED_MAX_KNOTS {
    raise Budget
  }
  let left = work.val - knots.length().to_int64()
  if left < 0L {
    raise WorkExhausted
  }
  work.val = left
  let degree = knots.length() - count - 1
  if count < 0 ||
    degree < 1 ||
    degree > MAX_SPLINE_DEGREE ||
    count <= degree ||
    !finite_in_order(knots) {
    raise Invalid
  }
  let lo = knots[degree]
  let hi = knots[count]
  if lo >= hi {
    raise Invalid
  }
  (degree, (lo, hi))
}

///|
/// Whether every knot is a finite number and none is below the one before.
fn finite_in_order(knots : ArrayView[Double]) -> Bool {
  for i, k in knots {
    if !k.is_finite() || (i > 0 && knots[i - 1] > k) {
      return false
    }
  }
  true
}

///|
/// `clamped_basis`, and the vector is clamped: both ends repeated `degree + 1`
/// times, interior knots at most `degree` times.
pub fn clamped_validate(
  knots : ArrayView[Double],
  count : Int32,
  work : Ref[Int64],
) -> (Int32, (Double, Double)) raise ClampedRefusal {
  let (degree, (lo, hi)) = clamped_basis(knots, count, work)
  if knots[:degree + 1].any(k => k != lo) || knots[count:].any(k => k != hi) {
    raise Invalid
  }
  let mut run = 0
  for i, k in knots {
    run = if i > 0 && knots[i - 1] == k { run + 1 } else { 1 }
    let limit = if k == lo || k == hi { degree + 1 } else { degree }
    if run > limit {
      raise Invalid
    }
  }
  (degree, (lo, hi))
}
