// `solidcore-nurbs/src/knot_span.rs`: the knot span of a parameter on a clamped
// knot vector, with the rounding allowed at the domain's ends.

///|
/// Rounding allowed at the ends of a knot domain, in units of the double's
/// epsilon times its size.
pub const DOMAIN_ROUNDING : Double = 8.0

///|
/// The knot span of `u` for degree `p` and `n` control points: the last
/// non-empty span in `[p, n - 1]` that starts at or before `u` (`None` outside
/// the domain, past rounding). A parameter past an end of the domain by
/// floating-point rounding only (`DOMAIN_ROUNDING`) is at that end.
pub fn find_span(
  knots : ArrayView[Double],
  p : Int32,
  n : Int32,
  u : Double,
) -> Int32? {
  // (`n + p + 1` past the integers wraps below zero, which no length is)
  if p < 0 || n <= p || knots.length() != n + p + 1 || !u.is_finite() {
    return None
  }
  let lo = knots[p]
  let hi = knots[n]
  let slack = DOMAIN_ROUNDING * EPSILON * lo.abs().fmax(hi.abs()).fmax(1.0)
  if u < lo - slack || u > hi + slack {
    return None
  }
  let u = u.fmax(lo).fmin(hi)
  let mut k = if u >= hi {
    n - 1
  } else {
    let below = partition_point(knots[p:n], x => x <= u)
    if below == 0 {
      return None
    }
    p + below - 1
  }
  // (a NaN knot ends no span, as `<` refuses it)
  while k > p && !(knots[k] < knots[k + 1]) {
    k -= 1
  }
  Some(k)
}

///|
/// Reverse explicit spline metadata, `(knots, weights)`, by reflecting the knot
/// domain about zero. Negation preserves narrow intervals beside large finite
/// endpoints exactly.
pub fn reversed_metadata(
  knots : ArrayView[Double],
  weights : ArrayView[Double],
) -> (Array[Double], Array[Double]) {
  let back = knots.rev()
  back.map_in_place(k => -k)
  (back, weights.rev())
}
