// `solidcore-nurbs/src/basis.rs`: B-spline basis functions (Piegl & Tiller, *The
// NURBS Book*, eq. 2.5 and 2.9, with the 0/0 = 0 convention).

///|
/// Which one-sided limit a basis evaluation takes at a knot. Basis functions
/// live on half-open spans `[u_i, u_{i+1})` (`Right`); at the right end of a
/// domain the left limit on `(u_i, u_{i+1}]` (`Left`) keeps the closing span.
#derive(Eq, Debug)
pub(all) enum Side {
  Right
  Left
}

///|
/// One B-spline basis function of degree `p = knots.length() - 2` given by its
/// local knot vector, and its derivatives up to order `n`: element `k` is the
/// `k`-th derivative at `u`. Cox–de Boor recursion (NURBS Book eq. 2.5) with the
/// 0/0 = 0 convention, derivatives by eq. 2.9 applied repeatedly. A knot vector
/// shorter than two knots gives zeros.
pub fn local_basis(
  knots : ArrayView[Double],
  u : Double,
  side : Side,
  n : Int32,
) -> Array[Double] {
  let ders = local_basis_array(knots, u, side, n)
  Array::makei(n.max(0) + 1, k => if k < W { ders[k] } else { 0.0 })
}

///|
/// The `degree + 1` basis functions of a B-spline with `knots` and `count`
/// control points alive at `t`, with their derivatives up to `order`: the index
/// of the first of them and, for each, its value and derivatives (element `k`
/// the `k`-th) (`basis_derivatives_array`).
pub fn basis_derivatives(
  knots : ArrayView[Double],
  degree : Int32,
  count : Int32,
  t : Double,
  order : Int32,
) -> (Int32, Array[Array[Double]])? {
  let rows = if order < SHORT_ORDERS { SHORT_ORDERS } else { W }
  let used = order.min(MAX_SPLINE_DEGREE)
  guard basis_derivatives_array(knots, degree, count, t, used, rows)
    is Some((first, ders)) else {
    return None
  }
  let at = (k, j) => if k < rows && j < W { ders[k][j] } else { 0.0 }
  Some(
    (
      first,
      Array::makei(degree + 1, j => Array::makei(order + 1, k => at(k, j))),
    ),
  )
}

///|
/// Derivative orders `basis_derivatives` keeps a short table for (the evaluators
/// read at most the fourth).
const SHORT_ORDERS : Int32 = 5

///|
/// `basis_derivatives` as a table of `rows` rows of `W`, for an `order` below
/// `rows`: the index of the first of the `degree + 1` basis functions alive at
/// `t`, and `ders[k][j]` the `k`-th derivative of the `j`-th of them (zero past
/// the degree). On the span used at `t` (the last non-empty span starting at or
/// before it, the domain's last span at its end, from the left), by NURBS Book
/// A2.3 (`basis_ders_upto`). Outside the domain (and past the largest degree)
/// each function comes from its own local knots (`local_basis_array`). `None` for
/// a malformed spline, a `t` that is not finite or an order of `rows` or more.
pub fn basis_derivatives_array(
  knots : ArrayView[Double],
  degree : Int32,
  count : Int32,
  t : Double,
  order : Int32,
  rows : Int32,
) -> (Int32, FixedArray[FixedArray[Double]])? {
  if degree <= 0 ||
    count <= degree ||
    knots.length() != count + degree + 1 ||
    !t.is_finite() ||
    order < 0 ||
    order >= rows {
    return None
  }
  let span = span_of(knots, degree, count, t)
  let first = span - degree
  let ders = FixedArray::makei(rows, _ => FixedArray::make(W, 0.0))
  let lo = knots[degree]
  let hi = knots[count]
  if degree > MAX_SPLINE_DEGREE || t < lo || t > hi {
    let side = if t >= hi { Left } else { Right }
    for j in 0..<(degree + 1) {
      let i = first + j
      let own = local_basis_array(knots[i:i + degree + 2], t, side, order)
      if j < W {
        for k in 0..<rows.min(W) {
          ders[k][j] = own[k]
        }
      }
    }
    return Some((first, ders))
  }
  if basis_ders_upto(knots, span, degree, t, order, ders) {
    Some((first, ders))
  } else {
    None
  }
}

///|
/// `local_basis` into an array of `W`: element `k` is the `k`-th derivative, for
/// `k <= min(n, MAX_SPLINE_DEGREE)`, the rest zero.
pub fn local_basis_array(
  knots : ArrayView[Double],
  u : Double,
  side : Side,
  n : Int32,
) -> FixedArray[Double] {
  let out = FixedArray::make(W, 0.0)
  let p = knots.length() - 2
  if p < 0 || p > MAX_SPLINE_DEGREE || !u.is_finite() {
    return out
  }
  let ratio = (num, den) => if den > 0.0 { num / den } else { 0.0 }
  // table[k][j]: k-th derivative of N_{j,q} for the current degree q
  // (j = 0..=p-q), updated in place: k descending (level k reads level k-1 of
  // the previous degree), j ascending (N_{j,q} reads N_{j+1,q-1}, not yet
  // overwritten). Derivatives above p are zero.
  let levels = n.max(0).min(p)
  let table = FixedArray::makei(levels + 1, _ => FixedArray::make(p + 1, 0.0))
  for j in 0..<(p + 1) {
    let a = knots[j]
    let b = knots[j + 1]
    let inside = match side {
      Right => a <= u && u < b
      Left => a < u && u <= b
    }
    table[0][j] = if inside { 1.0 } else { 0.0 }
  }
  for q in 1..<(p + 1) {
    for k = levels; k >= 0; k = k - 1 {
      for j in 0..<(p - q + 1) {
        let d1 = knots[j + q] - knots[j]
        let d2 = knots[j + q + 1] - knots[j + 1]
        table[k][j] = if k == 0 {
          ratio(u - knots[j], d1) * table[0][j] +
          ratio(knots[j + q + 1] - u, d2) * table[0][j + 1]
        } else {
          q.to_double() *
          (ratio(table[k - 1][j], d1) - ratio(table[k - 1][j + 1], d2))
        }
      }
    }
  }
  for k in 0..<(levels + 1) {
    out[k] = table[k][0]
  }
  out
}

///|
/// The binomial coefficient `(n k)` (zero for `k > n`).
pub fn binomial(n : Int32, k : Int32) -> Double {
  if k > n || k < 0 {
    return 0.0
  }
  let mut c = 1.0
  for m in 0..<k {
    c = c * (n - m).to_double() / (m + 1).to_double()
  }
  c
}
