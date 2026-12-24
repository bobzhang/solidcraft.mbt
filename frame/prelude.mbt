// New in this port: the names this package uses on other packages' types, Rust's float and
// sorting functions where core's differ, and the package's error.

///|
/// Why a frame can't be laid out: the original's `DocError::Invalid`.
#derive(@debug.Debug)
pub(all) suberror FrameError {
  Invalid(String)
  /// What SolidCraft does and this package doesn't.
  NotCovered(String)
}

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dot, len, dist, normalized}

///|
extend @values.Vec2 with @geom.Vec2Geom::{
  cross as cross2,
  dist as dist2,
  dot as dot2,
  len as len2,
  normalized as normalized2,
  perp,
  angle,
}

///|
extend @values.Seg2 with @profile.Seg2Geom::{
  start,
  end,
  derivative,
  point_at,
  polyline,
  start_tangent,
  end_tangent,
}

///|
extend @values.Loop2 with @profile.Loop2Geom::{ccw, reversed, signed_area}

///|
const PI : Double = 3.141592653589793

///|
const TAU : Double = 6.283185307179586

///|
const HALF_PI : Double = 1.5707963267948966

///|
let zero2 : @values.Vec2 = { x: 0.0, y: 0.0, }

///|
let axis_x : @values.Vec3 = { x: 1.0, y: 0.0, z: 0.0, }

///|
let axis_y : @values.Vec3 = { x: 0.0, y: 1.0, z: 0.0, }

///|
let axis_z : @values.Vec3 = { x: 0.0, y: 0.0, z: 1.0, }

///|
fn v2(x : Double, y : Double) -> @values.Vec2 {
  { x, y, }
}

///|
fn v3(x : Double, y : Double, z : Double) -> @values.Vec3 {
  { x, y, z, }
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
/// Rust's `f64::to_radians`.
pub fn to_radians(d : Double) -> Double {
  d * (PI / 180.0)
}

///|
/// Rust's `f64::to_degrees`.
pub fn to_degrees(r : Double) -> Double {
  r * (180.0 / PI)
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

///|
/// Rust's `partition_point`: how many items lead with `pred` true.
fn[T] partition_point(items : Array[T], pred : (T) -> Bool) -> Int32 {
  let mut lo = 0
  let mut hi = items.length()
  while lo < hi {
    let mid = (lo + hi) / 2
    if pred(items[mid]) {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo
}

///|
/// `items` without neighbours that repeat.
fn[T : Eq] dedup(items : Array[T]) -> Array[T] {
  let out : Array[T] = []
  for x in items {
    if out.last() != Some(x) {
      out.push(x)
    }
  }
  out
}

///|
/// Later than every place in an order: of a member the order doesn't list.
pub const LAST : Int32 = 2147483647

///|
extend @values.Plane with @geom.PlaneGeom::{to_world}
