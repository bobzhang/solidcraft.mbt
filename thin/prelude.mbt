// What `thin.rs` takes from Rust's standard library that core does otherwise, and the
// dot-callable names this package uses. New in this port.

///|
extend @values.Vec2 with @geom.Vec2Geom::{
  angle,
  cross,
  dist,
  dot,
  len,
  len2,
  lerp,
  normalized,
  perp,
}

///|
extend @values.Seg2 with @profile.Seg2Geom::{
  area_term,
  bounds,
  closest_param,
  derivative,
  end,
  end_tangent,
  length,
  mapped,
  mid,
  point_at,
  polyline,
  reversed,
  start,
  start_tangent,
}

///|
extend @values.Loop2 with @profile.Loop2Geom::{contains, signed_area}

///|
extend @values.Region2 with @profile.Region2Geom::{area, interior_point}

///|
const TAU : Double = 6.283185307179586

///|
const PI : Double = 3.141592653589793

///|
/// Rust's `f64::rem_euclid`.
fn rem_euclid(a : Double, b : Double) -> Double {
  let r = a % b
  if r < 0.0 {
    r + b.abs()
  } else {
    r
  }
}

///|
/// Rust's `f64::total_cmp`.
fn total_cmp(a : Double, b : Double) -> Int32 {
  let key = (x : Double) => {
    let bits = x.reinterpret_as_int64()
    bits ^ ((bits >> 63).reinterpret_as_uint64() >> 1).reinterpret_as_int64()
  }
  key(a).compare(key(b))
}

///|
/// Rust's `f64::max`: the operand that is a number when the other is NaN.
fn fmax(a : Double, b : Double) -> Double {
  if a > b || b.is_nan() {
    a
  } else {
    b
  }
}

///|
/// Rust's `f64::min`: the operand that is a number when the other is NaN.
fn fmin(a : Double, b : Double) -> Double {
  if a < b || b.is_nan() {
    a
  } else {
    b
  }
}

///|
/// Rust's `f64::clamp`: NaN stays NaN.
fn clamp(x : Double, lo : Double, hi : Double) -> Double {
  if x < lo {
    lo
  } else if x > hi {
    hi
  } else {
    x
  }
}

///|
/// Rust's `f64::signum`: ±1 by the sign bit, zeros too; NaN for NaN.
fn signum(x : Double) -> Double {
  if x.is_nan() {
    x
  } else if x.reinterpret_as_int64() < 0L {
    -1.0
  } else {
    1.0
  }
}

///|
/// Rust's `slice::sort_by`, which is stable.
fn[T] stable_sort(items : Array[T], cmp : (T, T) -> Int32) -> Unit {
  let keyed = items.mapi((i, x) => (i, x))
  keyed.sort_by((a, b) => {
    let c = cmp(a.1, b.1)
    if c != 0 {
      c
    } else {
      a.0.compare(b.0)
    }
  })
  for i, x in keyed {
    items[i] = x.1
  }
}

///|
/// The item of `items` that `key` makes least, the first of equal ones.
fn[T] least_by(items : Array[T], key : (T) -> Double) -> T? {
  let mut best : (Double, T)? = None
  for x in items {
    let k = key(x)
    if best is Some((b, _)) && total_cmp(b, k) <= 0 {
      continue
    }
    best = Some((k, x))
  }
  best.map(b => b.1)
}
