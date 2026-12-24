// New in this port: the names this package uses on other packages' types, and Rust's float
// functions where core's differ.

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dot, len}

///|
extend @values.Plane with @geom.PlaneGeom::{normal, to_world}

///|
const PI : Double = 3.141592653589793

///|
const TAU : Double = 6.283185307179586

///|
/// `f64::EPSILON`.
const EPSILON : Double = 2.220446049250313e-16

///|
/// The kernel's zeros (solidcore-kernel's math.rs).
const EFF_ZERO : Double = 1.0e-12

///|
const EFF_ZERO_SQRT : Double = 1.0e-6

///|
const EFF_ZERO_DEG : Double = 1.0e-4

///|
/// `EFF_ZERO_DEG * PI / 180.0`.
let eff_zero_rad : Double = EFF_ZERO_DEG * PI / 180.0

///|
fn v3(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
fn v2(x : Double, y : Double) -> @values.Vec2 {
  @values.vec2(x, y)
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
/// Item `i`, or a failure: no index here is trusted.
fn[T] at(items : Array[T], i : Int32) -> T raise LoftError {
  match items.get(i) {
    Some(x) => x
    None => raise Failed("an index out of range")
  }
}

///|
fn sum_of(items : Array[Double]) -> Double {
  let mut s = 0.0
  for x in items {
    s = s + x
  }
  s
}

///|
/// Rust's stable `sort_by`: core's isn't.
fn[T] stable_sort(items : Array[T], compare : (T, T) -> Int32) -> Array[T] {
  let tagged = Array::makei(items.length(), i => (i, items[i]))
  tagged.sort_by((a, b) => {
    let c = compare(a.1, b.1)
    if c != 0 {
      c
    } else {
      a.0.compare(b.0)
    }
  })
  tagged.map(x => x.1)
}
