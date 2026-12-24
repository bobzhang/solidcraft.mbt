// The shapes themselves live in `sketch`, whose offsets need them too.

///|
pub using @sketch {type Shape, intersections, intersections_within, shape_of}

///|
using @sketch {arc_seg, line_or_arc_seg}

///|
/// The dot-callable names this package itself uses.
extend @values.Vec2 with @geom.Vec2Geom::{
  angle,
  cross,
  dist,
  dot,
  len,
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
  mid,
  part,
  point_at,
  polyline,
  reversed,
  split_at,
  start,
  start_tangent,
}

///|
extend @values.Loop2 with @profile.Loop2Geom::{
  ccw,
  centroid,
  polyline,
  reversed,
  signed_area,
}

///|
extend @values.Region2 with @profile.Region2Geom::{
  area,
  centroid,
  interior_point,
}
