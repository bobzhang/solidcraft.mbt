///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dot, len, normalized}

///|
/// The larger; the one that is a number when the other isn't.
fn Double::fmax(self : Double, other : Double) -> Double {
  if self > other || other.is_nan() {
    self
  } else {
    other
  }
}

///|
/// The smaller; the one that is a number when the other isn't.
fn Double::fmin(self : Double, other : Double) -> Double {
  if self < other || other.is_nan() {
    self
  } else {
    other
  }
}
