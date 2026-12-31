// The vector operations used here.

///|
extend @values.Vec3 with @geom.Vec3Geom::{
  any_perp,
  cross,
  dist,
  dot,
  len,
  len2,
  length,
  normalized,
}

///|
extend @values.Vec2 with @geom.Vec2Geom::{cross, dist, dot}

///|
extend @values.Plane with @geom.PlaneGeom::{dir_to_world, to_world}
