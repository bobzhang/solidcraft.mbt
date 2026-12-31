///|
type Vec3 = @values.Vec3

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dot, len}

///|
#derive(Eq, @debug.Debug)
pub(all) suberror Refused {
  Refused(String)
}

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

///|
fn along(p : Vec3, axis : Int32) -> Double {
  match axis {
    0 => p.x
    1 => p.y
    _ => p.z
  }
}

///|
/// The two axes seen when looking along one.
fn others(axis : Int32) -> (Int32, Int32) {
  match axis {
    0 => (1, 2)
    1 => (2, 0)
    _ => (0, 1)
  }
}

///|
/// A triangle: the numbers of its corners, and where they are.
priv struct Tri {
  ids : FixedArray[Int32]
  at : FixedArray[Vec3]
  /// The axis along which it isn't seen as a line, once that is known; before, -1.
  mut seen : Int32
}

///|
fn Tri::has(self : Tri, vertex : Int32) -> Bool {
  self.ids[0] == vertex || self.ids[1] == vertex || self.ids[2] == vertex
}

///|
/// Which of its corners is the vertex.
fn Tri::corner(self : Tri, vertex : Int32) -> Int32 {
  if self.ids[0] == vertex {
    0
  } else if self.ids[1] == vertex {
    1
  } else {
    2
  }
}

///|
/// The normal of a triangle, unless it is too thin to tell.
fn normal_of(at : FixedArray[Vec3]) -> Vec3? {
  let u = at[1] - at[0]
  let v = at[2] - at[0]
  let mut scale = 0.0
  for x in [u.x, u.y, u.z, v.x, v.y, v.z] {
    scale = scale.fmax(x.abs())
  }
  if !(scale > 0.0 && @values.is_finite(scale)) {
    return None
  }
  let u = @values.vec3(u.x / scale, u.y / scale, u.z / scale)
  let v = @values.vec3(v.x / scale, v.y / scale, v.z / scale)
  let n = u.cross(v)
  let length = (n.x * n.x + n.y * n.y + n.z * n.z).sqrt()
  if !@values.is_finite(length) || length <= 1.0e-14 {
    return None
  }
  Some(@values.vec3(n.x / length, n.y / length, n.z / length))
}
