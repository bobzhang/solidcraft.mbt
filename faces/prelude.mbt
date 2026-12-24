// New in this port: the names this package uses on other packages' types.

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dot, len}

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
fn unit_of(a : @values.Vec3) -> @values.Vec3 raise FacesError {
  let l = a.len()
  guard l > 1.0e-12 && l.is_finite() else {
    raise Unsupported("a direction of no length")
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
/// Item `i`, or a refusal: no index here is trusted.
fn[T] at(items : Array[T], i : Int32) -> T raise FacesError {
  match items.get(i) {
    Some(x) => x
    None => raise Broken("an index out of range")
  }
}

///|
const PI : Double = 3.141592653589793

///|
/// The first item `is_it` holds for.
fn[T] place_of(items : Array[T], is_it : (T) -> Bool) -> Int32? {
  for i, x in items {
    if is_it(x) {
      return Some(i)
    }
  }
  None
}

///|
/// `a`'s part across the unit vector `n`.
fn across(a : @values.Vec3, n : @values.Vec3) -> @values.Vec3 {
  a - n.scale(a.dot(n))
}

///|
/// Some unit vector square to the unit vector `n`.
fn square_to(n : @values.Vec3) -> @values.Vec3 {
  let x = n.x.abs()
  let y = n.y.abs()
  let z = n.z.abs()
  let a = if x <= y && x <= z {
    v3(1.0, 0.0, 0.0)
  } else if y <= z {
    v3(0.0, 1.0, 0.0)
  } else {
    v3(0.0, 0.0, 1.0)
  }
  let c = n.cross(a)
  c.scale(1.0 / c.len())
}

///|
/// The angle `a` moved by whole turns to within half a turn of `near`.
fn near_angle(a : Double, near : Double) -> Double {
  a - @values.TAU * ((a - near) / @values.TAU).round()
}
