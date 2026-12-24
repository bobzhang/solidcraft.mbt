// `interval/rounded.rs`: rounded interval arithmetic for certified bounds. Every
// result is widened outward past its rounding error, so it holds the exact result
// of the operation on any numbers in the operands. An empty or undefined result (a
// division by an interval holding 0, a NaN) is the whole line, which no test
// passes. The original forks `sm_Ivl` of SMLib's `SmFilletSection.cpp`. The scalar
// helpers are in rounding.mbt.

///|
/// The closed interval `[lo, hi]`, with `+ - * /`.
#derive(Eq, Debug)
pub(all) struct Ivl {
  /// The lower end.
  lo : Double
  /// The upper end.
  hi : Double
}

///|
pub impl Default for Ivl with fn default() {
  { lo: 0.0, hi: 0.0, }
}

///|
pub fn Ivl::new(lo : Double, hi : Double) -> Ivl {
  { lo, hi, }
}

///|
/// The point interval `[d, d]` (`Ivl::from`).
pub fn Ivl::point(d : Double) -> Ivl {
  { lo: d, hi: d, }
}

///|
/// The whole line.
pub fn Ivl::whole() -> Ivl {
  { lo: @double.neg_infinity, hi: @double.infinity, }
}

///|
/// `[a, b]` rounded outward, or the whole line if either is NaN.
pub fn Ivl::checked(a : Double, b : Double) -> Ivl {
  if a.is_nan() || b.is_nan() {
    Ivl::whole()
  } else {
    { lo: round_down(a), hi: round_up(b), }
  }
}

///|
/// `self * Ivl::point(s)`, returning exact `[0.0, 0.0]` when `s == 0.0` and
/// `self` is finite (avoids `1e-300` widening on exact zero factors).
pub fn Ivl::mul_f64(self : Ivl, s : Double) -> Ivl {
  if s == 0.0 && self.lo.is_finite() && self.hi.is_finite() {
    return { lo: 0.0, hi: 0.0, }
  }
  Ivl::of_two(product(self.lo, s), product(self.hi, s))
}

///|
/// The checked range of two end products, or the whole line if either is NaN.
fn Ivl::of_two(p0 : Double, p1 : Double) -> Ivl {
  if p0.is_nan() || p1.is_nan() {
    return Ivl::whole()
  }
  Ivl::checked(cmin(p0, p1), cmax(p0, p1))
}

///|
/// Every number in it is positive.
pub fn Ivl::is_positive(self : Ivl) -> Bool {
  self.lo > 0.0
}

///|
/// The square roots of its non-negative part (the whole line if it has none).
pub fn Ivl::sqrt(self : Ivl) -> Ivl {
  // A NaN end fails it too.
  if !(self.hi >= 0.0) {
    return Ivl::whole()
  }
  Ivl::checked(
    non_negative_sqrt(cmax(self.lo, 0.0)),
    non_negative_sqrt(self.hi),
  )
}

///|
/// The range of the square, with zero as its lower bound where the interval
/// spans zero.
pub fn Ivl::square(self : Ivl) -> Ivl {
  if !self.is_finite() {
    return Ivl::whole()
  }
  let lower = Ivl::point(self.mig()) * Ivl::point(self.mig())
  let upper = Ivl::point(self.mag()) * Ivl::point(self.mag())
  { lo: lower.lo.fmax(0.0), hi: upper.hi, }
}

///|
/// The largest magnitude in it.
pub fn Ivl::mag(self : Ivl) -> Double {
  cmax(self.lo.abs(), self.hi.abs())
}

///|
/// The least magnitude in it, 0 where it holds 0.
pub fn Ivl::mig(self : Ivl) -> Double {
  if self.lo > 0.0 {
    self.lo
  } else if self.hi < 0.0 {
    -self.hi
  } else {
    0.0
  }
}

///|
/// Its middle.
pub fn Ivl::mid(self : Ivl) -> Double {
  0.5 * (self.lo + self.hi)
}

///|
/// The smallest interval holding both.
pub fn Ivl::hull(self : Ivl, b : Ivl) -> Ivl {
  { lo: cmin(self.lo, b.lo), hi: cmax(self.hi, b.hi), }
}

///|
/// Both ends are finite and in order.
pub fn Ivl::is_finite(self : Ivl) -> Bool {
  self.lo.is_finite() && self.hi.is_finite() && self.lo <= self.hi
}

///|
/// `[lo, hi]` moved outward by one ulp at each end, or the whole line unless both
/// ends are finite and in order.
///
/// Soundness: a correctly rounded operation returns the double nearest its exact
/// result, so the exact result lies between that double's neighbours (an overflow
/// past the largest double moves the end to infinity). This is the tighter
/// sibling of `Ivl::checked`, whose relative `2.3e-16 |x|` step can reach two ulps
/// and widens exact zeros by `1e-300`. Proofs that must close at an exactly
/// attained bound use the `*_ulp` operations built on it.
pub fn Ivl::outward_ulp(lo : Double, hi : Double) -> Ivl {
  if lo.is_finite() && hi.is_finite() && lo <= hi {
    { lo: -@numerics.next_up(-lo), hi: @numerics.next_up(hi), }
  } else {
    Ivl::whole()
  }
}

///|
/// Whether both ends are exactly `x`.
fn Ivl::is_point(self : Ivl, x : Double) -> Bool {
  self.lo == x && self.hi == x
}

///|
/// Square roots of the non-negative part, one ulp outward, without the absolute
/// widening floor of `Ivl::sqrt`. An exact zero stays zero.
pub fn Ivl::sqrt_ulp(self : Ivl) -> Ivl {
  if !self.is_finite() || self.hi < 0.0 {
    return Ivl::whole()
  }
  if self.hi == 0.0 {
    return Ivl::point(0.0)
  }
  let root = Ivl::outward_ulp(
    non_negative_sqrt(self.lo),
    non_negative_sqrt(self.hi),
  )
  { lo: root.lo.fmax(0.0), hi: root.hi, }
}

///|
/// `self + b` rounded one ulp outward. Adding an exact 0 is exact and is returned
/// unwidened. Not finite: the whole line.
pub fn Ivl::add_ulp(self : Ivl, b : Ivl) -> Ivl {
  if !self.is_finite() || !b.is_finite() {
    Ivl::whole()
  } else if self.is_point(0.0) {
    b
  } else if b.is_point(0.0) {
    self
  } else {
    Ivl::outward_ulp(self.lo + b.lo, self.hi + b.hi)
  }
}

///|
/// `self - b` rounded one ulp outward. Subtracting an exact 0 is exact, and
/// `[x, x] - [x, x]` is exactly 0. Not finite: the whole line.
pub fn Ivl::sub_ulp(self : Ivl, b : Ivl) -> Ivl {
  if !self.is_finite() || !b.is_finite() {
    Ivl::whole()
  } else if self.lo == self.hi && self == b {
    Ivl::point(0.0)
  } else if b.is_point(0.0) {
    self
  } else {
    Ivl::outward_ulp(self.lo - b.hi, self.hi - b.lo)
  }
}

///|
/// `self * b` rounded one ulp outward. A product with an exact 0 or 1 is exact
/// and is returned unwidened. Not finite: the whole line.
pub fn Ivl::mul_ulp(self : Ivl, b : Ivl) -> Ivl {
  if !self.is_finite() || !b.is_finite() {
    return Ivl::whole()
  }
  if self.is_point(0.0) || b.is_point(0.0) {
    return Ivl::point(0.0)
  }
  if self.is_point(1.0) {
    return b
  }
  if b.is_point(1.0) {
    return self
  }
  // Finite operands: a product overflows to infinity but is never NaN.
  let p0 = self.lo * b.lo
  let p1 = self.lo * b.hi
  let p2 = self.hi * b.lo
  let p3 = self.hi * b.hi
  Ivl::outward_ulp(least_of_4(p0, p1, p2, p3), greatest_of_4(p0, p1, p2, p3))
}

///|
/// `self / b` rounded one ulp outward, for a divisor that excludes 0 (otherwise
/// the whole line). Dividing by an exact 1, dividing an exact 0, and
/// `[x, x] / [x, x]` are exact and are returned unwidened. Not finite: the whole
/// line.
pub fn Ivl::div_ulp(self : Ivl, b : Ivl) -> Ivl {
  let excludes_zero = b.lo > 0.0 || b.hi < 0.0
  if !self.is_finite() || !b.is_finite() || !excludes_zero {
    return Ivl::whole()
  }
  if self.is_point(0.0) || b.is_point(1.0) {
    return self
  }
  if self.lo == self.hi && self == b {
    return Ivl::point(1.0)
  }
  let q0 = self.lo / b.lo
  let q1 = self.lo / b.hi
  let q2 = self.hi / b.lo
  let q3 = self.hi / b.hi
  Ivl::outward_ulp(least_of_4(q0, q1, q2, q3), greatest_of_4(q0, q1, q2, q3))
}

///|
/// Upper bound on a vector's Euclidean length, or infinity if no finite bound is
/// obtained. Scaling before squaring keeps extreme lengths in range; directed
/// operations enclose positive results that round to zero.
pub fn norm3_upper(v : @values.Vec3) -> Double {
  if !v.is_finite() {
    return @double.infinity
  }
  let m = v.x.abs().fmax(v.y.abs()).fmax(v.z.abs())
  if m == 0.0 {
    return 0.0
  }
  let scale = Ivl::point(m)
  let squared = (x : Double) => {
    let t = Ivl::point(x.abs()).div_ulp(scale)
    t.mul_ulp(t)
  }
  squared(v.x)
  .add_ulp(squared(v.y))
  .add_ulp(squared(v.z))
  .sqrt_ulp()
  .mul_ulp(scale).hi
}

///|
pub impl Add for Ivl with fn add(self, b) {
  Ivl::checked(self.lo + b.lo, self.hi + b.hi)
}

///|
pub impl Sub for Ivl with fn sub(self, b) {
  Ivl::checked(self.lo - b.hi, self.hi - b.lo)
}

///|
/// Whether both ends are the same bits, as `Ivl::point` makes them.
fn Ivl::same_ends(self : Ivl) -> Bool {
  self.lo.reinterpret_as_uint64() == self.hi.reinterpret_as_uint64()
}

///|
pub impl Mul for Ivl with fn mul(self, b) {
  // A point operand gives two distinct end products, not four: the other two are
  // the same products again.
  if b.same_ends() {
    return Ivl::of_two(product(self.lo, b.lo), product(self.hi, b.lo))
  }
  if self.same_ends() {
    return Ivl::of_two(product(self.lo, b.lo), product(self.lo, b.hi))
  }
  // Sign-separated finite intervals determine their min and max from two
  // products, matching the four-product ends bit for bit.
  if self.lo <= self.hi && b.lo <= b.hi {
    if self.lo > 0.0 && self.hi < @double.infinity {
      if b.lo > 0.0 && b.hi < @double.infinity {
        return Ivl::checked(product(self.lo, b.lo), product(self.hi, b.hi))
      }
      if b.hi < 0.0 && b.lo > @double.neg_infinity {
        return Ivl::checked(product(self.hi, b.lo), product(self.lo, b.hi))
      }
    } else if self.hi < 0.0 && self.lo > @double.neg_infinity {
      if b.hi < 0.0 && b.lo > @double.neg_infinity {
        return Ivl::checked(product(self.hi, b.hi), product(self.lo, b.lo))
      }
      if b.lo > 0.0 && b.hi < @double.infinity {
        return Ivl::checked(product(self.lo, b.hi), product(self.hi, b.lo))
      }
    }
  }
  let p0 = product(self.lo, b.lo)
  let p1 = product(self.lo, b.hi)
  let p2 = product(self.hi, b.lo)
  let p3 = product(self.hi, b.hi)
  // A NaN `p0` is kept by `cmin` and caught by `checked`.
  if p1.is_nan() || p2.is_nan() || p3.is_nan() {
    return Ivl::whole()
  }
  Ivl::checked(
    cmin(cmin(cmin(p0, p1), p2), p3),
    cmax(cmax(cmax(p0, p1), p2), p3),
  )
}

///|
pub impl Div for Ivl with fn div(self, b) {
  if !(b.lo > 0.0 || b.hi < 0.0) {
    return Ivl::whole()
  }
  self * Ivl::checked(1.0 / b.hi, 1.0 / b.lo)
}

///|
/// `[1/k, 1/k]` rounded outward: the very interval `x / [k, k]` multiplies by.
fn taylor_step(k : Int32) -> Ivl {
  let k = k.to_double()
  Ivl::checked(1.0 / k, 1.0 / k)
}

///|
/// The reciprocals the sine's Taylor steps multiply by, `k = 2n (2n + 1)` for
/// `n = 1..=20` (index `n - 1`).
let sine_steps : FixedArray[Ivl] = FixedArray::makei(20, i => {
  let n = i + 1
  taylor_step(2 * n * (2 * n + 1))
})

///|
/// The same for the cosine, `k = (2n - 1) 2n`.
let cosine_steps : FixedArray[Ivl] = FixedArray::makei(20, i => {
  let n = i + 1
  taylor_step((2 * n - 1) * 2 * n)
})

///|
/// Rigorous sine and cosine intervals from Taylor's alternating remainder on
/// `|x| <= 1.5`. Twenty terms are evaluated with outward arithmetic and widened by
/// the next term, so no assumption is made about a platform libm's error.
fn sin_cos_local(x : Ivl) -> (Ivl, Ivl) {
  if !x.is_finite() || x.mag() > 1.5 {
    return (Ivl::whole(), Ivl::whole())
  }
  let square = x * x
  let mut sine = x
  let mut cosine = Ivl::point(1.0)
  let mut st = x
  let mut ct = Ivl::point(1.0)
  for n in 1..<=20 {
    st = st * square * sine_steps[n - 1]
    ct = ct * square * cosine_steps[n - 1]
    if n % 2 == 0 {
      sine = sine + st
      cosine = cosine + ct
    } else {
      sine = sine - st
      cosine = cosine - ct
    }
  }
  let sr = (st * square / Ivl::point(42.0 * 43.0)).mag()
  let cr = (ct * square / Ivl::point(41.0 * 42.0)).mag()
  (sine + Ivl::new(-sr, sr), cosine + Ivl::new(-cr, cr))
}

///|
/// Sine and cosine with interval-enclosed quadrant reduction. The selected
/// quadrant is an exactly representable integer; the remainder must fit the local
/// Taylor interval. Unproved argument reduction returns the whole line in both.
pub fn sin_cos_certified(angle : Ivl) -> (Ivl, Ivl) {
  let quadrant = @values.round_half_away(angle.mid() / FRAC_PI_2)
  // A double represents every integer through 2^52 exactly.
  if !quadrant.is_finite() || quadrant.abs() > 4503599627370496.0 {
    return (Ivl::whole(), Ivl::whole())
  }
  let reduced = angle -
    Ivl::point(quadrant) *
    (Ivl::checked(@values.TAU, @values.TAU) / Ivl::point(4.0))
  let (s, c) = sin_cos_local(reduced)
  let negative = (x : Ivl) => Ivl::point(0.0) - x
  // `& 3` is the Euclidean remainder by 4 in two's complement.
  match quadrant.to_int64() & 3L {
    0L => (s, c)
    1L => (c, negative(s))
    2L => (negative(s), negative(c))
    _ => (negative(c), s)
  }
}

///|
/// Tangent on an interval inside `[-1.5, 1.5]`, by monotonic endpoint evaluation.
/// If the interval exceeds the local range or a positive cosine cannot be proved,
/// the whole line.
pub fn tan_certified(x : Ivl) -> Ivl {
  if !x.is_finite() || x.mag() > 1.5 {
    return Ivl::whole()
  }
  fn endpoint(x : Double) -> Ivl? {
    let (s, c) = sin_cos_local(Ivl::point(x))
    if c.lo > 0.0 {
      Some(s / c)
    } else {
      None
    }
  }

  match (endpoint(x.lo), endpoint(x.hi)) {
    (Some(lo), Some(hi)) => { lo: lo.lo, hi: hi.hi, }
    _ => Ivl::whole()
  }
}
