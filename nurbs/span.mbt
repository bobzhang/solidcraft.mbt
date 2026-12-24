// `solidcore-nurbs/src/span.rs`: the knot span search and the basis functions
// on one span (NURBS Book A2.1-A2.2, eq. 2.7).

///|
/// How many of `knots` come before the first that `below` refuses (Rust's
/// `partition_point`), by bisection.
fn partition_point(
  knots : ArrayView[Double],
  below : (Double) -> Bool,
) -> Int32 {
  let mut lo = 0
  let mut hi = knots.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if below(knots[mid]) {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo
}

///|
/// Whether every knot the basis functions of degree `p` on `span` read,
/// `span + 1 - p` to `span + p`, is there.
fn span_in_reach(knots : ArrayView[Double], span : Int32, p : Int32) -> Bool {
  p == 0 ||
  (
    p > 0 &&
    p < W &&
    span < knots.length() &&
    span + 1 - p >= 0 &&
    span + p < knots.length()
  )
}

///|
/// The knot span used at `t`: the last non-empty span starting at or before `t`,
/// clamped to the valid spans `p <= k < n` so parameters just outside the domain
/// extend the end spans.
pub fn span_of(
  knots : ArrayView[Double],
  p : Int32,
  n : Int32,
  t : Double,
) -> Int32 {
  let end = n.min(knots.length() - 1)
  if p < 0 || p >= end || t.is_nan() {
    return p
  }
  let below = partition_point(knots[p:end], x => x <= t)
  if below == 0 {
    return p
  }
  // `k + 1 <= end`, a knot there is.
  let mut k = p + below - 1
  while k > p && !(knots[k] < knots[k + 1]) {
    k -= 1
  }
  k
}

///|
/// The non-zero basis functions of degree `p` on span `span` (NURBS Book A2.2)
/// into `n`, which has at least `W` slots: element `j` is `N_{span-p+j}`, the
/// rest are zero. False for a degree of `W` or more, or knots that do not reach
/// the span's.
pub fn basis_funs(
  knots : ArrayView[Double],
  span : Int32,
  p : Int32,
  t : Double,
  n : FixedArray[Double],
) -> Bool {
  if p >= W || n.length() < W {
    return false
  }
  n.fill(0.0)
  n[0] = 1.0
  if !span_in_reach(knots, span, p) {
    return false
  }
  for j in 1..<(p + 1) {
    let mut saved = 0.0
    for r in 0..<j {
      // right[r + 1] and left[j - r] of A2.2.
      let right = knots[span + r + 1] - t
      let left = t - knots[span + 1 + r - j]
      let den = right + left
      let temp = if den != 0.0 { n[r] / den } else { 0.0 }
      n[r] = saved + right * temp
      saved = left * temp
    }
    n[j] = saved
  }
  true
}

///|
/// The non-zero basis functions of degree `p` on span `span` and their first
/// derivatives (NURBS Book eq. 2.7, from the degree `p - 1` functions on the
/// same span), as `(values, slopes)` of `W` slots each: `values[j]` is
/// `N_{span-p+j}`, `slopes[j]` its derivative.
pub fn basis_ders(
  knots : ArrayView[Double],
  span : Int32,
  p : Int32,
  t : Double,
) -> (FixedArray[Double], FixedArray[Double])? {
  let values = FixedArray::make(W, 0.0)
  let slopes = FixedArray::make(W, 0.0)
  if basis_ders_into(knots, span, p, t, values, slopes) {
    Some((values, slopes))
  } else {
    None
  }
}

///|
/// `basis_ders` into tables the caller keeps, of at least `W` slots each. False
/// where `basis_ders` is `None`.
pub fn basis_ders_into(
  knots : ArrayView[Double],
  span : Int32,
  p : Int32,
  t : Double,
  values : FixedArray[Double],
  slopes : FixedArray[Double],
) -> Bool {
  if p <= 0 ||
    p >= W ||
    values.length() < W ||
    slopes.length() < W ||
    !span_in_reach(knots, span, p) {
    return false
  }
  // The degree p - 1 functions first, kept in the derivative row, then one A2.2
  // step into `values` for degree p (avoiding recomputing degrees 1..p - 1); the
  // derivative row is then walked from the top down so each slot still holds
  // degree p - 1 when read.
  if !basis_funs(knots, span, p - 1, t, slopes) {
    return false
  }
  values.fill(0.0)
  let mut saved = 0.0
  for r in 0..<p {
    let right = knots[span + r + 1] - t
    let left = t - knots[span + 1 + r - p]
    let den = right + left
    let nr = slopes[r]
    let temp = if den != 0.0 { nr / den } else { 0.0 }
    values[r] = saved + right * temp
    saved = left * temp
  }
  values[p] = saved
  // N'_{i,p} = p·(N_{i,p-1}/(u_{i+p}-u_i) - N_{i+1,p-1}/(u_{i+p+1}-u_{i+1})),
  // i = span - p + r.
  for r = p; r >= 0; r = r - 1 {
    let mut d = 0.0
    if r >= 1 {
      let den = knots[span + r] - knots[span + r - p]
      if den != 0.0 {
        d += slopes[r - 1] / den
      }
    }
    if r < p {
      let den = knots[span + r + 1] - knots[span + r + 1 - p]
      if den != 0.0 {
        d -= slopes[r] / den
      }
    }
    slopes[r] = d * p.to_double()
  }
  true
}

///|
/// The non-zero basis functions of degree `p` on span `span` and their
/// derivatives up to `order` (NURBS Book A2.3) into `ders`, whose rows have at
/// least `W` slots each: `ders[k][j]` is the `k`-th derivative of
/// `N_{span-p+j}`, derivatives above `p` zero. One pass over the span's triangle
/// of basis functions. Every quotient's denominator is the width of a run of
/// knots that holds the span, so positive on a non-empty span. False for a
/// degree of `W` or more, an order with no row in `ders`, or knots that do not
/// reach the span's.
pub fn basis_ders_upto(
  knots : ArrayView[Double],
  span : Int32,
  p : Int32,
  t : Double,
  order : Int32,
  ders : FixedArray[FixedArray[Double]],
) -> Bool {
  if p < 0 ||
    p >= W ||
    order < 0 ||
    order >= ders.length() ||
    ders.any(row => row.length() < W) ||
    !span_in_reach(knots, span, p) {
    return false
  }
  // Tables sized to the degree, so a low one clears no more than it uses.
  let size = p + 1
  let ndu = FixedArray::makei(size, _ => FixedArray::make(size, 0.0))
  let left = FixedArray::make(size, 0.0)
  let right = FixedArray::make(size, 0.0)
  ndu[0][0] = 1.0
  for j in 1..<size {
    left[j] = t - knots[span + 1 - j]
    right[j] = knots[span + j] - t
    let mut saved = 0.0
    for r in 0..<j {
      // The lower triangle holds the knot differences, the upper the basis
      // functions.
      let rt = right[r + 1]
      let lf = left[j - r]
      let den = rt + lf
      ndu[j][r] = den
      let temp = ndu[r][j - 1] / den
      ndu[r][j] = saved + rt * temp
      saved = lf * temp
    }
    ndu[j][j] = saved
  }
  for row in ders {
    row.fill(0.0)
  }
  for j in 0..<size {
    ders[0][j] = ndu[j][p]
  }
  let n = order.min(p)
  // a[s][j]: the coefficients of the k-th derivative's sum, the rows
  // alternating.
  let a = [FixedArray::make(size, 0.0), FixedArray::make(size, 0.0)]
  for r in 0..<size {
    let mut s1 = 0
    let mut s2 = 1
    a[0][0] = 1.0
    for k in 1..<(n + 1) {
      let mut d = 0.0
      let pk = p - k
      if r >= k {
        let rk = r - k
        let v = a[s1][0] / ndu[pk + 1][rk]
        a[s2][0] = v
        d = v * ndu[rk][pk]
      }
      // j from max(1, k - r) to min(k - 1, p - r).
      let j1 = if r + 1 >= k { 1 } else { k - r }
      let j2 = if r <= pk + 1 { k - 1 } else { p - r }
      for j in j1..<(j2 + 1) {
        let rkj = r + j - k
        let v = (a[s1][j] - a[s1][j - 1]) / ndu[pk + 1][rkj]
        a[s2][j] = v
        d += v * ndu[rkj][pk]
      }
      if r <= pk {
        let v = -a[s1][k - 1] / ndu[pk + 1][r]
        a[s2][k] = v
        d += v * ndu[r][pk]
      }
      ders[k][r] = d
      let s = s1
      s1 = s2
      s2 = s
    }
  }
  // Times p!/(p - k)!.
  let mut f = p.to_double()
  for k in 1..<(n + 1) {
    for j in 0..<size {
      ders[k][j] = ders[k][j] * f
    }
    f = f * (p - k).to_double()
  }
  true
}
