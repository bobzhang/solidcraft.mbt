// `symmetry.rs`: the symmetries a shape can have: a mirror about a plane, and equal
// turns about an axis.

///|
/// Largest number of sectors of a `CircularAxis`.
pub const MAX_SECTORS : Int32 = 64

///|
/// The plane of the points `p` with `normal · p = offset`, `normal` of unit length.
#derive(Eq, Debug)
struct MirrorPlane {
  normal : @values.Vec3
  offset : Double
}

///|
/// The plane with the given normal, made unit here, `offset` along it from the origin.
/// `None` for a normal of no length, as `Vec3Geom::normalized` measures it (not finite,
/// or not above `EPS`), or an offset that is not finite.
pub fn MirrorPlane::new(normal : @values.Vec3, offset : Double) -> MirrorPlane? {
  guard normal.normalized() is Some(normal) && offset.is_finite() else {
    return None
  }
  Some({ normal, offset, })
}

///|
/// The plane through `point` with the given normal, made unit as in `MirrorPlane::new`.
pub fn MirrorPlane::through(
  point : @values.Vec3,
  normal : @values.Vec3,
) -> MirrorPlane? {
  guard normal.normalized() is Some(normal) else { return None }
  MirrorPlane::new(normal, normal.dot(point))
}

///|
/// The unit normal.
pub fn MirrorPlane::normal(self : MirrorPlane) -> @values.Vec3 {
  self.normal
}

///|
/// How far the plane lies from the origin along its normal.
pub fn MirrorPlane::offset(self : MirrorPlane) -> Double {
  self.offset
}

///|
/// The signed distance of `p` from the plane, positive on the normal's side.
pub fn MirrorPlane::height(self : MirrorPlane, p : @values.Vec3) -> Double {
  self.normal.dot(p) - self.offset
}

///|
/// The mirror image of a point.
pub fn MirrorPlane::reflect(
  self : MirrorPlane,
  p : @values.Vec3,
) -> @values.Vec3 {
  p - self.normal.scale(2.0 * self.height(p))
}

///|
/// The mirror image of a direction or displacement.
pub fn MirrorPlane::reflect_vector(
  self : MirrorPlane,
  v : @values.Vec3,
) -> @values.Vec3 {
  v - self.normal.scale(2.0 * self.normal.dot(v))
}

///|
/// The foot of a point on the plane.
pub fn MirrorPlane::project(
  self : MirrorPlane,
  p : @values.Vec3,
) -> @values.Vec3 {
  p - self.normal.scale(self.height(p))
}

///|
/// The part of a displacement along the plane. `None` when nothing is left of it, or it
/// is not finite.
pub fn MirrorPlane::along(
  self : MirrorPlane,
  v : @values.Vec3,
) -> @values.Vec3? {
  nonzero(v - self.normal.scale(self.normal.dot(v)))
}

///|
/// The plane carried by a linear `map` of the coordinates; its normal keeps to the side
/// its own image points to. `None` when the map flattens it: the images of two unit
/// directions along the plane then span no normal that `MirrorPlane::new` takes.
pub fn MirrorPlane::mapped(
  self : MirrorPlane,
  map : (@values.Vec3) -> @values.Vec3,
) -> MirrorPlane? {
  let along = self.normal.any_perp()
  let normal = map(along).cross(map(self.normal.cross(along)))
  let side = normal.dot(map(self.normal))
  MirrorPlane::through(
    map(self.normal.scale(self.offset)),
    if side < 0.0 {
      -normal
    } else {
      normal
    },
  )
}

///|
fn nonzero(v : @values.Vec3) -> @values.Vec3? {
  if v.is_finite() && v.len() >= 1.0e-9 {
    Some(v)
  } else {
    None
  }
}

///|
/// An axis divided into `sectors` equal turns, right-handed about its direction.
#derive(Eq, Debug)
struct CircularAxis {
  point : @values.Vec3
  direction : @values.Vec3
  sectors : Int32
}

///|
/// The axis through `point` along `direction`, made unit here, with 2 to `MAX_SECTORS`
/// sectors. It keeps its point nearest the origin, so one axis has one description.
/// `None` for another count, a direction of no length, as `Vec3Geom::normalized`
/// measures it (not finite, or not above `EPS`), or a point that is not finite.
pub fn CircularAxis::new(
  point : @values.Vec3,
  direction : @values.Vec3,
  sectors : Int32,
) -> CircularAxis? {
  guard direction.normalized() is Some(direction) else { return None }
  let point = point - direction.scale(direction.dot(point))
  if sectors >= 2 && sectors <= MAX_SECTORS && point.is_finite() {
    Some({ point, direction, sectors, })
  } else {
    None
  }
}

///|
/// The parallel axis through `point`, with as many sectors.
pub fn CircularAxis::at(
  self : CircularAxis,
  point : @values.Vec3,
) -> CircularAxis {
  { ..self, point: point - self.direction.scale(self.direction.dot(point)), }
}

///|
/// The axis point nearest the origin.
pub fn CircularAxis::point(self : CircularAxis) -> @values.Vec3 {
  self.point
}

///|
/// The unit direction.
pub fn CircularAxis::direction(self : CircularAxis) -> @values.Vec3 {
  self.direction
}

///|
/// The number of sectors.
pub fn CircularAxis::sectors(self : CircularAxis) -> Int32 {
  self.sectors
}

///|
/// The angle of `p` about the axis, from a direction that is the same for every point.
pub fn CircularAxis::angle(self : CircularAxis, p : @values.Vec3) -> Double {
  let x = self.direction.any_perp()
  let r = p - self.point
  @det.atan2(r.dot(self.direction.cross(x)), r.dot(x))
}

///|
/// `p` turned by `steps` sectors about the line through `about` along the direction.
fn CircularAxis::turned(
  self : CircularAxis,
  about : @values.Vec3,
  p : @values.Vec3,
  steps : Int32,
) -> @values.Vec3 {
  let angle = @values.TAU * steps.to_double() / self.sectors.to_double()
  rotate_about(p, about, self.direction, angle)
}

///|
/// The foot of a point on the axis.
fn CircularAxis::project(self : CircularAxis, p : @values.Vec3) -> @values.Vec3 {
  self.point + self.direction.scale(self.direction.dot(p - self.point))
}

///|
/// A symmetry as the map that carries each part of a shape onto the next: `order` steps
/// of it bring everything back.
#derive(Eq, Debug)
pub(all) enum SymmetryMap {
  /// The mirror about a plane, of order 2. It reverses the sense of turning.
  Mirror(MirrorPlane)
  /// The turn by one sector about an axis, of order `sectors`.
  Circular(CircularAxis)
}

///|
/// How many steps bring everything back.
pub fn SymmetryMap::order(self : SymmetryMap) -> Int32 {
  match self {
    Mirror(_) => 2
    Circular(axis) => axis.sectors
  }
}

///|
/// `steps` within one round, 0 to `order - 1` (a negative count, which the original's
/// type rules out, steps back).
fn SymmetryMap::step_of(self : SymmetryMap, steps : Int32) -> Int32 {
  let k = steps % self.order()
  if k < 0 {
    k + self.order()
  } else {
    k
  }
}

///|
/// A point after `steps` steps; `order` steps return `p` itself.
pub fn SymmetryMap::point(
  self : SymmetryMap,
  p : @values.Vec3,
  steps : Int32,
) -> @values.Vec3 {
  match (self, self.step_of(steps)) {
    (_, 0) => p
    (Mirror(plane), _) => plane.reflect(p)
    (Circular(axis), k) => axis.turned(axis.point, p, k)
  }
}

///|
/// A direction or displacement after `steps` steps.
pub fn SymmetryMap::vector(
  self : SymmetryMap,
  v : @values.Vec3,
  steps : Int32,
) -> @values.Vec3 {
  match (self, self.step_of(steps)) {
    (_, 0) => v
    (Mirror(plane), _) => plane.reflect_vector(v)
    (Circular(axis), k) => axis.turned(@values.vec3_zero, v, k)
  }
}

///|
/// The point nearest `p` that the symmetry leaves where it is: its foot on the plane or
/// the axis.
pub fn SymmetryMap::project(
  self : SymmetryMap,
  p : @values.Vec3,
) -> @values.Vec3 {
  match self {
    Mirror(plane) => plane.project(p)
    Circular(axis) => axis.project(p)
  }
}

///|
/// The part of a displacement the symmetry leaves as it is: along the plane or the
/// axis. `None` when nothing is left of it, or it is not finite.
pub fn SymmetryMap::along(
  self : SymmetryMap,
  v : @values.Vec3,
) -> @values.Vec3? {
  match self {
    Mirror(plane) => plane.along(v)
    Circular(axis) => nonzero(axis.direction.scale(axis.direction.dot(v)))
  }
}

///|
/// The distance of `p` from the plane or the axis.
pub fn SymmetryMap::distance(self : SymmetryMap, p : @values.Vec3) -> Double {
  match self {
    Mirror(plane) => plane.height(p).abs()
    Circular(axis) => p.dist(axis.project(p))
  }
}

///|
/// The mean of copies of one point, each given with the steps that lead to it. `None`
/// without copies.
pub fn SymmetryMap::mean(
  self : SymmetryMap,
  copies : ArrayView[(Int32, @values.Vec3)],
) -> @values.Vec3? {
  if copies.is_empty() {
    return None
  }
  let mut sum = @values.vec3_zero
  for copy in copies {
    let (steps, p) = copy
    sum = sum + self.point(p, self.order() - self.step_of(steps))
  }
  let count = copies.length().to_double()
  Some({ x: sum.x / count, y: sum.y / count, z: sum.z / count, })
}

///|
/// The plane or the axis carried by a linear `map` of the coordinates. `None` when the
/// map flattens it: a plane as in `MirrorPlane::mapped`, an axis when the image of its
/// direction is none that `CircularAxis::new` takes.
pub fn SymmetryMap::mapped(
  self : SymmetryMap,
  map : (@values.Vec3) -> @values.Vec3,
) -> SymmetryMap? {
  match self {
    Mirror(plane) => plane.mapped(map).map(p => Mirror(p))
    Circular(axis) =>
      CircularAxis::new(map(axis.point), map(axis.direction), axis.sectors).map(a => {
          Circular(a)
        },
      )
  }
}
