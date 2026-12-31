///|
pub(all) suberror DomeError {
  /// In the original's words.
  Refused(String)
  /// SolidCraft builds it; this port does not.
  NotCovered(String)
}

///|
/// Rust's `f64::max`.
fn fmax(a : Double, b : Double) -> Double {
  if a > b || b.is_nan() {
    a
  } else {
    b
  }
}

///|
/// Rust's `f64::min`.
fn fmin(a : Double, b : Double) -> Double {
  if a < b || b.is_nan() {
    a
  } else {
    b
  }
}

///|
fn used_faces(edge : @brep.Edge) -> Array[Int32] {
  let out = []
  for use_ in edge.uses {
    if !out.contains(use_.face) {
      out.push(use_.face)
    }
  }
  out
}

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dot, len, normalized}
