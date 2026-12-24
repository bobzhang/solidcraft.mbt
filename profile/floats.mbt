///|
const TAU : Double = 6.283185307179586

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
/// Rust's `f64::clamp`: NaN stays NaN.
fn Double::fclamp(self : Double, lo : Double, hi : Double) -> Double {
  if self < lo {
    lo
  } else if self > hi {
    hi
  } else {
    self
  }
}

///|
/// Rust's `slice::sort_by`: a stable merge sort (core's `sort_by` is not
/// stable).
fn[T] stable_sort(items : Array[T], cmp : (T, T) -> Int32) -> Unit {
  let n = items.length()
  let mut from = items.copy()
  let mut to = items.copy()
  let mut width = 1
  while width < n {
    let mut lo = 0
    while lo < n {
      let mid = if n - lo > width { lo + width } else { n }
      let hi = if n - mid > width { mid + width } else { n }
      let mut i = lo
      let mut j = mid
      for k in lo..<hi {
        if i < mid && (j >= hi || cmp(from[i], from[j]) <= 0) {
          to[k] = from[i]
          i += 1
        } else {
          to[k] = from[j]
          j += 1
        }
      }
      lo = hi
    }
    let sorted = to
    to = from
    from = sorted
    // `width` stays below `n`, so doubling it cannot overflow past an array.
    width = if width > n / 2 { n } else { width * 2 }
  }
  for i in 0..<n {
    items[i] = from[i]
  }
}

///|
/// Rust's `f64::copysign`: the size of `x` with the sign bit of `sign`.
fn copysign(x : Double, sign : Double) -> Double {
  let bit = 0x8000000000000000UL
  let size = x.reinterpret_as_uint64() & (bit ^ 0xFFFFFFFFFFFFFFFFUL)
  (size | (sign.reinterpret_as_uint64() & bit)).reinterpret_as_double()
}
