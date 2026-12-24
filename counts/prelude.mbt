// The names and small numeric helpers this package uses throughout.

///|
extend @values.Vec3 with @geom.Vec3Geom::{
  cross,
  dist,
  dist_to_segment,
  dot,
  len,
  len2,
  normalized,
}

///|
using @values {type Vec3}

///|
using @geom {type HPoint}

///|
const TAU : Double = 6.283185307179586

///|
let inf : Double = @double.infinity

///|
/// Rust's `f64::max`: the other operand where one is not a number.
fn fmax(a : Double, b : Double) -> Double {
  if a > b || b.is_nan() {
    a
  } else {
    b
  }
}

///|
/// Rust's `f64::min`: the other operand where one is not a number.
fn fmin(a : Double, b : Double) -> Double {
  if a < b || b.is_nan() {
    a
  } else {
    b
  }
}

///|
/// Rust's `f64::round`: to the nearest whole number, halves away from zero.
fn round(x : Double) -> Double {
  let whole = x.trunc()
  let rest = x - whole
  if rest >= 0.5 {
    whole + 1.0
  } else if rest <= -0.5 {
    whole - 1.0
  } else {
    whole
  }
}
