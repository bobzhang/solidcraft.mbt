// New in this port: the names this package uses on other packages' types, and small helpers.

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dist, dot, len}

///|
using @values {type Vec2, type Vec3}

///|
using @geom {type HPoint}

///|
const PI : Double = 3.141592653589793

///|
const FRAC_PI_2 : Double = 1.5707963267948966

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
/// The whole number nearest to `x`.
fn nearest_whole(x : Double) -> Double {
  (x + 0.5).floor()
}

///|
/// `a / |a|`, `None` where `a` has no direction.
fn unit_or(a : Vec3) -> Vec3? {
  let l = a.len()
  if l > 0.0 && l.is_finite() {
    let u = a.scale(1.0 / l)
    if u.is_finite() {
      return Some(u)
    }
  }
  None
}

///|
fn hpoint(p : Vec3, w : Double) -> HPoint {
  { x: p.x * w, y: p.y * w, z: p.z * w, w, }
}
