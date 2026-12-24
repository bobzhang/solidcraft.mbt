// The view and the placements of `solidcore-hlr/src/hlr.rs`.

///|
/// An orthographic view: screen `x` and `y` in space and the direction of sight `d` (from the
/// viewer into the scene), all of length one and square to each other.
pub(all) struct View {
  x : Vec3
  y : Vec3
  d : Vec3
}

///|
/// The view along `d` with `up` upright on the screen.
pub fn View::new(d : Vec3, up : Vec3) -> View raise HlrError {
  guard d.normalized() is Some(d) else { raise Invalid("view direction") }
  guard d.cross(up).normalized() is Some(x) else {
    raise Invalid("view up direction")
  }
  { x, y: x.cross(d), d, }
}

///|
/// Where `p` is seen.
pub fn View::screen(self : View, p : Vec3) -> (Double, Double) {
  (p.dot(self.x), p.dot(self.y))
}

///|
/// A body standing in the scene: `rotation` holds the images of its x, y and z.
pub(all) struct Placement {
  /// Which of the prepared bodies.
  body : Int32
  rotation : (Vec3, Vec3, Vec3)
  translation : Vec3
}

///|
/// Body `body` where it was modelled.
pub fn Placement::unmoved(body : Int32) -> Placement {
  {
    body,
    rotation: (vec3(1.0, 0.0, 0.0), vec3(0.0, 1.0, 0.0), vec3(0.0, 0.0, 1.0)),
    translation: vec3_zero,
  }
}

///|
fn Placement::world_dir(self : Placement, v : Vec3) -> Vec3 {
  let (a, b, c) = self.rotation
  a.scale(v.x) + b.scale(v.y) + c.scale(v.z)
}

///|
fn Placement::apply(self : Placement, p : Vec3) -> Vec3 {
  self.world_dir(p) + self.translation
}

///|
fn Placement::local_dir(self : Placement, v : Vec3) -> Vec3 {
  let (a, b, c) = self.rotation
  vec3(a.dot(v), b.dot(v), c.dot(v))
}

///|
fn Placement::local_point(self : Placement, p : Vec3) -> Vec3 {
  self.local_dir(p - self.translation)
}

///|
fn finite3(v : Vec3) -> Bool {
  !(v.x.is_nan() ||
  v.x.is_inf() ||
  v.y.is_nan() ||
  v.y.is_inf() ||
  v.z.is_nan() ||
  v.z.is_inf())
}

///|
fn finite(x : Double) -> Bool {
  !(x.is_nan() || x.is_inf())
}

///|
/// Whether it is a rotation and a translation.
fn Placement::rigid(self : Placement) -> Bool {
  let (a, b, c) = self.rotation
  let unit = (v : Vec3) => finite3(v) && (v.len() - 1.0).abs() < 1.0e-9
  unit(a) &&
  unit(b) &&
  unit(c) &&
  a.dot(b).abs() < 1.0e-9 &&
  a.dot(c).abs() < 1.0e-9 &&
  b.dot(c).abs() < 1.0e-9 &&
  (a.cross(b).dot(c) - 1.0).abs() < 1.0e-9 &&
  finite3(self.translation)
}

///|
/// The corners of the box `lo hi`.
fn corners(lo : Vec3, hi : Vec3) -> Array[Vec3] {
  Array::makei(8, k => {
    vec3(
      if (k & 1) == 0 {
        lo.x
      } else {
        hi.x
      },
      if (k & 2) == 0 {
        lo.y
      } else {
        hi.y
      },
      if (k & 4) == 0 {
        lo.z
      } else {
        hi.z
      },
    )
  })
}

///|
/// A box on the screen, growing point by point.
priv struct Box2 {
  mut lo : Pair
  mut hi : Pair
}

///|
fn Box2::empty() -> Box2 {
  { lo: (MAX, MAX), hi: (-MAX, -MAX), }
}

///|
fn Box2::add(self : Box2, p : Pair) -> Unit {
  self.lo = (self.lo.0.fmin(p.0), self.lo.1.fmin(p.1))
  self.hi = (self.hi.0.fmax(p.0), self.hi.1.fmax(p.1))
}
