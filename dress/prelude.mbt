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
fn unit_of(a : @values.Vec3) -> @values.Vec3 raise DressError {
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
/// Item `i`, or a refusal: no index here is trusted.
fn[T] at(items : Array[T], i : Int32) -> T raise DressError {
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
