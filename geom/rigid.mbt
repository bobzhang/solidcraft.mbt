// `rigid.rs`: rigid motions of the plane, applied exactly to every kind of profile
// segment, and of space.

///|
/// How far from a unit vector, or from square to another, a frame's axis may be.
const FRAME_TOL : Double = 1.0e-9

///|
/// A rigid motion of the plane: a turn about the origin (its cosine and sine), then
/// a shift. It never reflects, so a panel keeps its handedness and an arc its sense
/// of turning. Its fields can be read but not set from outside, so no value scales
/// or reflects: it is made only by its constructors.
#derive(Eq, Debug)
pub struct Rigid2 {
  /// The turn's cosine.
  cos : Double
  /// The turn's sine.
  sin : Double
  /// The shift after the turn.
  shift : @values.Vec2
}

///|
/// The motion that moves nothing.
pub let rigid2_identity : Rigid2 = {
  cos: 1.0,
  sin: 0.0,
  shift: @values.vec2_zero,
}

///|
/// The turn by `angle` radians about the origin.
pub fn Rigid2::turn(angle : Double) -> Rigid2 {
  { cos: @det.cos(angle), sin: @det.sin(angle), shift: @values.vec2_zero, }
}

///|
/// The pure shift by `by`, no turn.
pub fn Rigid2::shifted(by : @values.Vec2) -> Rigid2 {
  { cos: 1.0, sin: 0.0, shift: by, }
}

///|
/// The turn that takes the x axis to the unit direction `dir`, then the shift
/// `shift`. `dir` must have length one: its parts become the turn's cosine and sine
/// as they are.
pub fn Rigid2::along_unit(dir : @values.Vec2, shift : @values.Vec2) -> Rigid2 {
  { cos: dir.x, sin: dir.y, shift, }
}

///|
/// This motion, then a shift by `by`.
pub fn Rigid2::then_shift(self : Rigid2, by : @values.Vec2) -> Rigid2 {
  { ..self, shift: self.shift + by, }
}

///|
/// The motion that puts the point `from` on `to` and turns the direction `from_dir`
/// to `to_dir`. `None` when either direction has no length.
pub fn Rigid2::onto(
  from : @values.Vec2,
  from_dir : @values.Vec2,
  to : @values.Vec2,
  to_dir : @values.Vec2,
) -> Rigid2? {
  guard from_dir.normalized() is Some(f) && to_dir.normalized() is Some(t) else {
    return None
  }
  let turned : Rigid2 = {
    cos: f.dot(t),
    sin: f.cross(t),
    shift: @values.vec2_zero,
  }
  Some({ ..turned, shift: to - turned.vector(from), })
}

///|
/// The turn this motion makes, in radians.
pub fn Rigid2::angle(self : Rigid2) -> Double {
  @det.atan2(self.sin, self.cos)
}

///|
/// A vector turned.
pub fn Rigid2::vector(self : Rigid2, v : @values.Vec2) -> @values.Vec2 {
  { x: self.cos * v.x - self.sin * v.y, y: self.sin * v.x + self.cos * v.y, }
}

///|
/// A point moved.
pub fn Rigid2::point(self : Rigid2, p : @values.Vec2) -> @values.Vec2 {
  self.vector(p) + self.shift
}

///|
/// This motion, then `next`.
pub fn Rigid2::then(self : Rigid2, next : Rigid2) -> Rigid2 {
  {
    cos: next.cos * self.cos - next.sin * self.sin,
    sin: next.sin * self.cos + next.cos * self.sin,
    shift: next.vector(self.shift) + next.shift,
  }
}

///|
/// The motion undone.
pub fn Rigid2::inverse(self : Rigid2) -> Rigid2 {
  let back : Rigid2 = {
    cos: self.cos,
    sin: -self.sin,
    shift: @values.vec2_zero,
  }
  { ..back, shift: -back.vector(self.shift), }
}

///|
/// A segment moved: control points move, and an arc keeps its radius and sweep and
/// turns its start angle. Exact for every kind of segment, since a rigid motion maps
/// each one to one of its own kind.
pub fn Rigid2::seg(self : Rigid2, s : @values.Seg2) -> @values.Seg2 {
  match s {
    Line(a~, b~) => Line(a=self.point(a), b=self.point(b))
    Arc(center~, radius~, start~, sweep~) =>
      Arc(
        center=self.point(center),
        radius~,
        start=start + self.angle(),
        sweep~,
      )
    Cubic(p0~, p1~, p2~, p3~) =>
      Cubic(
        p0=self.point(p0),
        p1=self.point(p1),
        p2=self.point(p2),
        p3=self.point(p3),
      )
    Conic(a~, apex~, b~, w~) =>
      Conic(a=self.point(a), apex=self.point(apex), b=self.point(b), w~)
    Bezier(p) => Bezier(p.map(q => self.point(q)))
  }
}

///|
/// A loop moved, segment by segment.
pub fn Rigid2::loop2(self : Rigid2, l : @values.Loop2) -> @values.Loop2 {
  { segs: l.segs.map(s => self.seg(s)), }
}

///|
/// A region moved, loop by loop.
pub fn Rigid2::region(self : Rigid2, r : @values.Region2) -> @values.Region2 {
  { outer: self.loop2(r.outer), holes: r.holes.map(h => self.loop2(h)), }
}

///|
/// A rigid motion of space: a turn that puts the axes on `x`, `y` and `z` (unit
/// vectors, square to each other and right-handed), then a shift. It never reflects.
#derive(Eq, Debug, ToJson, FromJson)
pub(all) struct Rigid3 {
  /// Where the x axis goes.
  x : @values.Vec3
  /// Where the y axis goes.
  y : @values.Vec3
  /// Where the z axis goes.
  z : @values.Vec3
  /// The shift after the turn.
  shift : @values.Vec3
}

///|
/// The motion that moves nothing.
pub let rigid3_identity : Rigid3 = {
  x: @values.vec3_x,
  y: @values.vec3_y,
  z: @values.vec3_z,
  shift: @values.vec3_zero,
}

///|
/// The frame at `origin` whose axes are `x`, `y` and `x × y`. `None` unless `x` and
/// `y` are unit vectors square to each other, within 1e-9.
pub fn Rigid3::frame(
  origin : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
) -> Rigid3? {
  let unit = (v : @values.Vec3) => (v.len() - 1.0).abs() <= FRAME_TOL
  if origin.is_finite() && unit(x) && unit(y) && x.dot(y).abs() <= FRAME_TOL {
    Some({ x, y, z: x.cross(y), shift: origin, })
  } else {
    None
  }
}

///|
/// A vector turned.
pub fn Rigid3::vector(self : Rigid3, v : @values.Vec3) -> @values.Vec3 {
  self.x.scale(v.x) + self.y.scale(v.y) + self.z.scale(v.z)
}

///|
/// A point moved.
pub fn Rigid3::point(self : Rigid3, p : @values.Vec3) -> @values.Vec3 {
  self.vector(p) + self.shift
}

///|
/// This motion, then `next`.
pub fn Rigid3::then(self : Rigid3, next : Rigid3) -> Rigid3 {
  {
    x: next.vector(self.x),
    y: next.vector(self.y),
    z: next.vector(self.z),
    shift: next.point(self.shift),
  }
}

///|
/// The motion undone.
pub fn Rigid3::inverse(self : Rigid3) -> Rigid3 {
  // The turn's transpose.
  let { x, y, z, shift, } = self
  let back : Rigid3 = {
    x: { x: x.x, y: y.x, z: z.x, },
    y: { x: x.y, y: y.y, z: z.y, },
    z: { x: x.z, y: y.z, z: z.z, },
    shift: @values.vec3_zero,
  }
  { ..back, shift: -back.vector(shift), }
}

///|
/// The angle of the turn from this motion's to `other`'s, in radians.
pub fn Rigid3::angle_to(self : Rigid3, other : Rigid3) -> Double {
  let trace = self.x.dot(other.x) + self.y.dot(other.y) + self.z.dot(other.z)
  @det.acos(((trace - 1.0) / 2.0).clamp(min=-1.0, max=1.0))
}
