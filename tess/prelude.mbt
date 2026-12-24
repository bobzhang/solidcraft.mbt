///|
extend @values.Vec2 with @geom.Vec2Geom::{cross, dot, len}

///|
extend @values.Vec3 with @geom.Vec3Geom::{
  cross,
  dist,
  dist_to_segment,
  dot,
  len,
  normalized,
}

///|
const PI : Double = 3.141592653589793

///|
const FRAC_PI_2 : Double = 1.5707963267948966

///|
const TAU : Double = 6.283185307179586

///|
let inf : Double = @double.infinity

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
/// Rust's `f64::clamp`: a NaN stays NaN.
fn Double::within(self : Double, lo : Double, hi : Double) -> Double {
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
/// Rust's stable `sort_by` (core's own isn't stable).
fn[T] stable_sort(items : Array[T], order : (T, T) -> Int32) -> Unit {
  let n = items.length()
  if n < 2 {
    return
  }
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
        if i < mid && (j >= hi || order(from[i], from[j]) <= 0) {
          to[k] = from[i]
          i += 1
        } else {
          to[k] = from[j]
          j += 1
        }
      }
      lo = hi
    }
    let swap = from
    from = to
    to = swap
    if width > n / 2 {
      break
    }
    width = width * 2
  }
  for i in 0..<n {
    items[i] = from[i]
  }
}

///|
/// Sorted, each value once (`sort_unstable` and `dedup`).
fn sorted_once(items : Array[Int32]) -> Array[Int32] {
  let out = items.copy()
  out.sort()
  out.dedup()
  out
}

///|
/// Component `d` of a parameter pair: 0 is u, 1 is v.
fn comp(p : @values.Vec2, d : Int32) -> Double {
  if d == 0 {
    p.x
  } else {
    p.y
  }
}

///|
/// The parameter pair with component `d` replaced.
fn with_comp(p : @values.Vec2, d : Int32, x : Double) -> @values.Vec2 {
  if d == 0 {
    { x, y: p.y, }
  } else {
    { x: p.x, y: x, }
  }
}
