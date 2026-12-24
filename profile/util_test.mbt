// Shared by the tests, all ported from `profile.rs`'s own.

///|
extend @values.Vec2 with @geom.Vec2Geom::{cross, dist, len, lerp}

///|
extend @values.Seg2 with @profile.Seg2Geom::{
  bounds,
  closest_param,
  derivative,
  distance_to,
  end,
  length,
  part,
  point_at,
  polyline,
  reversed,
  start,
  uncovered_by,
}

///|
extend @values.Loop2 with @profile.Loop2Geom::{
  centroid,
  contains,
  inradius,
  is_closed,
  polyline,
  reversed,
  signed_area,
}

///|
extend @values.Region2 with @profile.Region2Geom::{
  area,
  bounds,
  centroid,
  contains,
  inradius,
  interior_point,
  prepared,
  triangulate,
}

///|
const PI : Double = 3.141592653589793

///|
const FRAC_PI_2 : Double = 1.5707963267948966

///|
const TAU : Double = 6.283185307179586

///|
let v : (Double, Double) -> @values.Vec2 = @values.vec2

///|
let zero : @values.Vec2 = @values.vec2_zero

///|
let nan : Double = @double.not_a_number

///|
let inf : Double = @double.infinity

///|
fn close(a : Double, b : Double, by : Double) -> Bool {
  (a - b).abs() < by
}

///|
fn line(a : @values.Vec2, b : @values.Vec2) -> @values.Seg2 {
  Line(a~, b~)
}

///|
fn cubic(
  p0 : @values.Vec2,
  p1 : @values.Vec2,
  p2 : @values.Vec2,
  p3 : @values.Vec2,
) -> @values.Seg2 {
  Cubic(p0~, p1~, p2~, p3~)
}

///|
fn arc(
  center : @values.Vec2,
  radius : Double,
  start : Double,
  sweep : Double,
) -> @values.Seg2 {
  Arc(center~, radius~, start~, sweep~)
}

///|
fn square(x : Double, y : Double, size : Double) -> @values.Loop2 {
  @values.Loop2::polygon([
    v(x, y),
    v(x + size, y),
    v(x + size, y + size),
    v(x, y + size),
  ])
}

///|
fn solid(l : @values.Loop2) -> @values.Region2 {
  { outer: l, holes: [], }
}

///|
fn circle(center : @values.Vec2, radius : Double) -> @values.Loop2 {
  @values.Loop2::circle(center, radius)
}
