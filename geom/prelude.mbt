///|
/// The dot-callable names this package itself uses. `Vec2`, `Vec3` and `Plane`
/// belong to `values`, so another package can't make methods public on them;
/// each package that wants `a.dot(b)` writes the lines it needs, which is what
/// `use cad_geom::prelude::*` was:
///
/// ```mbt nocheck
/// extend @values.Vec2 with @geom.Vec2Geom::{dot, len}
///
/// extend @values.Vec3 with @geom.Vec3Geom::{cross, dot, normalized}
///
/// extend @values.Plane with @geom.PlaneGeom::{normal, to_world}
/// ```
extend @values.Vec2 with Vec2Geom::{cross, dist, dot, len, lerp, normalized}

///|
extend @values.Vec3 with Vec3Geom::{
  any_perp,
  cross,
  dist,
  distance,
  dot,
  len,
  len2,
  length,
  max,
  min,
  normalized,
}

///|
extend @values.Plane with PlaneGeom::{
  dir_to_local,
  dir_to_world,
  height,
  normal,
  to_local,
  to_world,
}

///|
/// A unit vector reads as the vector it holds.
pub extend UnitVec3 with Vec3Geom::{
  any_perp,
  cross,
  dist,
  dist_to_segment,
  distance,
  dot,
  len,
  len2,
  length,
  lerp,
  max,
  min,
  normalized,
  unit,
  unit_by_reciprocal,
  unitized,
  vec,
}
