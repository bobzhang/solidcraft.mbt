///|
/// The dot-callable names this package itself uses. The types belong to
/// `values`, so a package that wants `seg.length()` or `region.area()` writes
/// the lines it needs:
///
/// ```mbt nocheck
/// extend @values.Seg2 with @profile.Seg2Geom::{length, point_at}
///
/// extend @values.Region2 with @profile.Region2Geom::{area, contains}
/// ```
extend @values.Vec2 with @geom.Vec2Geom::{
  angle,
  cross,
  dist,
  dot,
  len,
  len2,
  lerp,
  perp,
}

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dot, normalized}

///|
extend @values.Plane with @geom.PlaneGeom::{normal, to_local}

///|
extend @values.Seg2 with Seg2Geom::{
  area_term,
  bounds,
  closest_param,
  derivative,
  distance_to,
  end,
  length,
  map_controls,
  mapped,
  mid,
  part,
  point_at,
  polyline,
  reversed,
  split_at,
  start,
}

///|
extend @values.Loop2 with Loop2Geom::{
  centroid,
  is_ccw,
  polyline,
  reversed,
  signed_area,
}

///|
extend @values.Region2 with Region2Geom::{centroid, contains, prepared}
