///|
/// Rust's `f64::EPSILON`.
const EPSILON : Double = 2.220446049250313e-16

///|
/// Rust's `f64::MIN_POSITIVE`, the smallest normal number.
const MIN_POSITIVE : Double = 2.2250738585072014e-308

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

///|
/// Rust's `f64::clamp`, for bounds in order; a NaN stays one.
fn Double::held(self : Double, lo : Double, hi : Double) -> Double {
  if self < lo {
    lo
  } else if self > hi {
    hi
  } else {
    self
  }
}

///|
/// Rust's `f64::total_cmp`: IEEE 754's total order.
fn total_cmp(a : Double, b : Double) -> Int32 {
  let key = (x : Double) => {
    let bits = x.reinterpret_as_int64()
    bits ^ ((bits >> 63).reinterpret_as_uint64() >> 1).reinterpret_as_int64()
  }
  key(a).compare(key(b))
}

///|
/// `x` as Rust's `{}` writes it: the shortest digits that read back, never with
/// an exponent.
fn shown(x : Double) -> String {
  if x.is_nan() {
    return "NaN"
  }
  let sign = if x.reinterpret_as_int64() < 0L { "-" } else { "" }
  if x.is_inf() {
    return sign + "inf"
  }
  let text = x.abs().to_string()
  guard text.find("e") is Some(at) else { return sign + text }
  let digits = StringBuilder()
  let mut point = -1
  let mut count = 0
  let mut exponent = 0
  let mut below = false
  for i, c in text {
    if i < at {
      if c == '.' {
        point = count
      } else {
        digits.write_char(c)
        count += 1
      }
    } else if c == '-' {
      below = true
    } else if c is ('0'..<='9') {
      exponent = exponent * 10 + (c.to_int() - '0'.to_int())
    }
  }
  if point < 0 {
    point = count
  }
  // The decimal point falls after this many of the digits.
  let whole = if below { point - exponent } else { point + exponent }
  let digits = digits.to_string()
  if whole <= 0 {
    "\{sign}0.\{"0".repeat(-whole)}\{digits}"
  } else if whole >= count {
    "\{sign}\{digits}\{"0".repeat(whole - count)}"
  } else {
    "\{sign}\{digits[:whole].to_owned()}.\{digits[whole:].to_owned()}"
  }
}
