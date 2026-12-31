// The normal at a corner of a rational patch without rounding. Ported from `exact_corner_cross` of
// `solidcore/crates/solidcore-kernel/src/geom/form_fill/regularity.rs` and from `geom/expansion.rs`.

///|
/// The least product of two numbers whose rounding error is a number too.
const LEAST_PRODUCT : Double = 4.008336720017946e-292

///|
/// A number past these can't be split into halves without overflow.
const MOST_FACTOR : Double = 6.0e299

///|
fn two_sum(a : Double, b : Double) -> (Double, Double) {
  let s = a + b
  let bb = s - a
  (s, a - (s - bb) + (b - bb))
}

///|
/// `a b` as its rounding and what the rounding lost; `None` where that can't be told.
fn two_product(a : Double, b : Double) -> (Double, Double)? {
  if a == 0.0 || b == 0.0 {
    return if a.is_finite() && b.is_finite() { Some((0.0, 0.0)) } else { None }
  }
  let p = a * b
  if !(a.abs() >= @double.min_positive &&
    b.abs() >= @double.min_positive &&
    a.abs() < MOST_FACTOR &&
    b.abs() < MOST_FACTOR &&
    p.abs() >= LEAST_PRODUCT &&
    p.abs() < MOST_FACTOR) {
    return None
  }
  let halves = (x : Double) => {
    let wide = 134217729.0 * x
    let high = wide - (wide - x)
    (high, x - high)
  }
  let (ah, al) = halves(a)
  let (bh, bl) = halves(b)
  Some((p, al * bl - (p - ah * bh - al * bh - ah * bl)))
}

///|
/// `sum + b` exactly; a sum is its terms, which don't overlap.
fn grown(sum : Array[Double], b : Double) -> Array[Double] {
  let out = []
  let mut q = b
  for x in sum {
    let (s, e) = two_sum(q, x)
    if e != 0.0 {
      out.push(e)
    }
    q = s
  }
  if q != 0.0 {
    out.push(q)
  }
  out
}

///|
/// `a b - c d`.
fn exact_minors(
  a : Array[Double],
  b : Array[Double],
  c : Array[Double],
  d : Array[Double],
) -> Array[Double]? {
  let mut sum = []
  for term in [(a, b, 1.0), (c, d, -1.0)] {
    for x in term.0 {
      for y in term.1 {
        guard two_product(x, y) is Some((p, e)) else { return None }
        sum = grown(grown(sum, e * term.2), p * term.2)
      }
    }
  }
  if sum.all(x => x.is_finite()) {
    Some(sum)
  } else {
    None
  }
}

///|
/// The cross product of the ways from the corner `c` of a net to the points `u` and `v` beside it,
/// times their weights; `None` where a product is out of range.
fn exact_corner_cross(
  c : @geom.HPoint,
  u : @geom.HPoint,
  v : @geom.HPoint,
) -> Array[Array[Double]]? {
  let way = (to : @geom.HPoint) => {
    let out = []
    for pair in [(to.x, c.x), (to.y, c.y), (to.z, c.z)] {
      guard exact_minors([c.w], [pair.0], [to.w], [pair.1]) is Some(x) else {
        return None
      }
      out.push(x)
    }
    Some(out)
  }
  guard way(u) is Some([a, b, c]) && way(v) is Some([d, e, f]) else {
    return None
  }
  guard exact_minors(b, f, c, e) is Some(x) &&
    exact_minors(c, d, a, f) is Some(y) &&
    exact_minors(a, e, b, d) is Some(z) else {
    return None
  }
  Some([x, y, z])
}

///|
/// Bounds of the normal at a corner, by coordinate, and whether it is exactly zero.
fn corner_normal(
  c : @geom.HPoint,
  u : @geom.HPoint,
  v : @geom.HPoint,
  degree : (Int32, Int32),
  reverse : Bool,
) -> (Array[@geom.Interval], Bool)? {
  guard exact_corner_cross(c, u, v) is Some(cross) else { return None }
  let factor = degree.0.to_double() *
    degree.1.to_double() *
    (if reverse { -1.0 } else { 1.0 })
  let bounds = cross.map(terms => {
    terms
    .fold(init=@geom.interval_zero, (sum, x) => {
      sum.add(@geom.Interval::point(x))
    })
    .div(@geom.Interval::point(c.w))
    .scale(factor)
  })
  if bounds.all(b => b.is_finite()) {
    Some((bounds, cross.all(terms => terms.is_empty())))
  } else {
    None
  }
}
