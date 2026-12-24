// New in this port: the names this package uses on other packages' types, and small helpers.

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dot, len, dist}

///|
extend @values.Vec2 with @geom.Vec2Geom::{
  cross as cross2,
  dist as dist2,
  dot as dot2,
  len as len2,
}

///|
extend @values.Plane with @geom.PlaneGeom::{normal, to_world}

///|
extend @values.Seg2 with @profile.Seg2Geom::{
  start,
  end,
  start_tangent,
  end_tangent,
  reversed as turned_back,
}

///|
extend @values.Loop2 with @profile.Loop2Geom::{
  ccw,
  is_ccw as is_left,
  reversed as run_back,
}

///|
fn v3(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
fn v2(x : Double, y : Double) -> @values.Vec2 {
  @values.vec2(x, y)
}

///|
/// `a / |a|`, or a refusal where `a` has no direction.
fn unit_of(a : @values.Vec3) -> @values.Vec3 raise SurfacesError {
  let l = a.len()
  guard l > 1.0e-12 && l.is_finite() else {
    raise NotCovered("a direction of no length")
  }
  a.scale(1.0 / l)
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
/// Item `i`, or an error: no index here is trusted.
fn[T] at(items : Array[T], i : Int32) -> T raise SurfacesError {
  match items.get(i) {
    Some(x) => x
    None => raise Broken("an index out of range")
  }
}

///|
/// Sets item `i`.
fn[T] put(items : Array[T], i : Int32, x : T) -> Unit raise SurfacesError {
  guard i >= 0 && i < items.length() else {
    raise Broken("an index out of range")
  }
  items[i] = x
}

///|
const PI : Double = 3.141592653589793
