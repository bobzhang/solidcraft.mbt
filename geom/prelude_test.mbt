///|
extend @values.Vec2 with @geom.Vec2Geom::{
  angle_between,
  dist,
  length,
  perp,
  unit_above,
}

///|
extend @values.Vec3 with @geom.Vec3Geom::{
  cross,
  dist,
  dist_to_segment,
  distance,
  dot,
  lerp,
  normalized,
  unit,
  unit_by_reciprocal,
}

///|
extend @values.Plane with @geom.PlaneGeom::{
  dir_to_local,
  dir_to_world,
  flipped,
  height,
  intersect_ray,
  matches_oriented_face,
  normal,
  offset,
  to_local,
  to_world,
  turned,
}

///|
let nan : Double = @double.not_a_number

///|
let inf : Double = @double.infinity

///|
/// `f64::MIN_POSITIVE`.
let min_positive : Double = 2.2250738585072014e-308

///|
let pi : Double = 3.141592653589793

///|
/// The originals' xorshift generator.
fn xorshift(seed : UInt64) -> () -> UInt64 {
  let mut s = seed
  () => {
    s = s ^ (s << 13)
    s = s ^ (s >> 7)
    s = s ^ (s << 17)
    s
  }
}
