// `interval/box3.rs`: vector arithmetic on three outward-rounded component
// intervals.

///|
/// An enclosure of the three components of a vector.
#derive(Eq, Debug)
pub(all) struct Box3 {
  x : Ivl
  y : Ivl
  z : Ivl
}

///|
/// Enclose a point or vector given by its three exact coordinates.
pub fn Box3::boxed(v : @values.Vec3) -> Box3 {
  { x: Ivl::point(v.x), y: Ivl::point(v.y), z: Ivl::point(v.z), }
}

///|
/// Enclose the componentwise sum.
pub impl Add for Box3 with fn add(self, o) {
  { x: self.x + o.x, y: self.y + o.y, z: self.z + o.z, }
}

///|
/// Enclose the componentwise difference (`box3::subtract`).
pub impl Sub for Box3 with fn sub(self, o) {
  { x: self.x - o.x, y: self.y - o.y, z: self.z - o.z, }
}

///|
/// Enclose the product with a scalar.
pub fn Box3::scale(self : Box3, scalar : Ivl) -> Box3 {
  { x: self.x * scalar, y: self.y * scalar, z: self.z * scalar, }
}

///|
/// Enclose the dot product of two vectors.
pub fn Box3::dot(self : Box3, o : Box3) -> Ivl {
  self.x * o.x + self.y * o.y + self.z * o.z
}

///|
/// Enclose the cross product of two vectors.
pub fn Box3::cross(self : Box3, o : Box3) -> Box3 {
  {
    x: self.y * o.z - self.z * o.y,
    y: self.z * o.x - self.x * o.z,
    z: self.x * o.y - self.y * o.x,
  }
}

///|
/// Enclose the squared length. Each component is squared over its own interval.
pub fn Box3::norm_squared(self : Box3) -> Ivl {
  let sum = self.x.square() + self.y.square() + self.z.square()
  { lo: sum.lo.fmax(0.0), hi: sum.hi, }
}

///|
/// Enclose the length.
pub fn Box3::norm(self : Box3) -> Ivl {
  self.norm_squared().sqrt()
}
