// What the package's files share: vectors, segments and the helpers on numbers.

///|
extend @values.Vec2 with @geom.Vec2Geom::{
  angle,
  dist,
  dot,
  len,
  len2,
  lerp,
  normalized,
  perp,
}

///|
extend @values.Vec3 with @geom.Vec3Geom::{
  any_perp,
  cross,
  dist,
  dist_to_segment,
  dot,
  len,
  lerp,
  normalized,
}

///|
extend @values.Seg2 with @profile.Seg2Geom::{
  bounds,
  check,
  closest_param,
  distance_to,
  end,
  length,
  mid,
  part,
  point_at,
  polyline,
  reversed,
  similar,
  split_at,
  split_half,
  start,
  start_tangent,
}

///|
extend @values.Loop2 with @profile.Loop2Geom::{
  ccw,
  contains,
  polyline,
  reversed,
  signed_area,
}

///|
extend @values.Region2 with @profile.Region2Geom::{inradius}

///|
using @values {
  type Vec2,
  type Vec3,
  type Plane,
  type Seg2,
  vec2,
  vec3,
  vec3_zero,
}

///|
using @geom {type Aabb2}

///|
using @profile {type Similarity2}

///|
const PI : Double = 3.141592653589793

///|
const TAU : Double = 6.283185307179586

///|
/// How far apart two points may be and still be one, in millimetres (`solidcraft_geom::EPS`).
const EPS : Double = 1.0e-9

///|
/// Why a drawing, a view or a sheet can't be read, drawn or written, as the original says it.
#derive(Eq, @debug.Debug)
pub(all) suberror DrawingError {
  Invalid(String)
  /// Something this port can't do yet.
  NotYet(String)
}

///|
/// The words of the refusal.
pub fn DrawingError::message(self : DrawingError) -> String {
  match self {
    Invalid(why) => why
    NotYet(what) => "This port can't do that yet: \{what}"
  }
}

///|
pub impl Show for DrawingError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
fn require(holds : Bool, message : String) -> Unit raise DrawingError {
  if !holds {
    raise Invalid(message)
  }
}

///|
fn fmin(a : Double, b : Double) -> Double {
  if a.is_nan() || b < a {
    b
  } else {
    a
  }
}

///|
fn fmax(a : Double, b : Double) -> Double {
  if a.is_nan() || b > a {
    b
  } else {
    a
  }
}

///|
fn finite(v : Double) -> Bool {
  !v.is_nan() && !v.is_inf()
}

///|
fn rem_euclid(a : Double, b : Double) -> Double {
  let r = a % b
  if r < 0.0 {
    r + b.abs()
  } else {
    r
  }
}

///|
/// ±1 by the sign, 1 for 0 (Rust's `signum`).
fn signum(v : Double) -> Double {
  if v < 0.0 {
    -1.0
  } else {
    1.0
  }
}

///|
/// The point at `angle` on the unit circle.
fn from_angle(angle : Double) -> Vec2 {
  let (sin, cos) = @det.sin_cos(angle)
  vec2(cos, sin)
}

///|
fn imin(a : Int32, b : Int32) -> Int32 {
  if a < b {
    a
  } else {
    b
  }
}

///|
fn cross2(a : Vec2, b : Vec2) -> Double {
  a.x * b.y - a.y * b.x
}

///|
/// A sum and what its rounding left out.
fn two_sum(a : Double, b : Double) -> (Double, Double) raise DrawingError {
  let sum = a + b
  let virtual_b = sum - a
  let virtual_a = sum - virtual_b
  let error = a - virtual_a + (b - virtual_b)
  guard finite(sum) && finite(error) else {
    raise Invalid("a sum that is not a number")
  }
  (sum, error)
}
