///|
const PI : Double = 3.141592653589793

///|
const FRAC_PI_2 : Double = 1.5707963267948966

///|
/// Rust's `f64::rem_euclid`: the remainder in `[0, |b|)` (up to rounding).
fn rem_euclid(a : Double, b : Double) -> Double {
  let r = a % b
  if r < 0.0 {
    r + b.abs()
  } else {
    r
  }
}

///|
/// Rust's `f64::total_cmp`: IEEE 754's total order, which tells -0 from 0 and
/// places every NaN.
fn total_cmp(a : Double, b : Double) -> Int32 {
  let key = (x : Double) => {
    let bits = x.reinterpret_as_int64()
    bits ^ ((bits >> 63).reinterpret_as_uint64() >> 1).reinterpret_as_int64()
  }
  key(a).compare(key(b))
}

///|
/// Rust's `f64::max`: the operand that is a number when the other is NaN.
/// (Core's gives NaN.)
fn Double::fmax(self : Double, other : Double) -> Double {
  if self > other || other.is_nan() {
    self
  } else {
    other
  }
}

///|
/// Rust's `f64::min`: the operand that is a number when the other is NaN.
fn Double::fmin(self : Double, other : Double) -> Double {
  if self < other || other.is_nan() {
    self
  } else {
    other
  }
}
