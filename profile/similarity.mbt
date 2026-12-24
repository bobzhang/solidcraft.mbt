// `profile.rs`: the maps of the plane that keep shapes, as segments take them.

///|
/// How a map of the plane that keeps shapes moves an arc (`Seg2Geom::mapped`): it
/// turns it by `angle` after mirroring it across the x axis when `mirrored`, and
/// scales its radius by `scale`.
#derive(Eq, Debug)
pub(all) struct ArcMap {
  /// The turn, in radians, after the mirror.
  angle : Double
  /// Whether it mirrors across the x axis first.
  mirrored : Bool
  /// The factor on the radius.
  scale : Double
}

///|
/// A turn by `angle`, after a mirror when `mirrored`, that keeps lengths.
pub fn ArcMap::turn(angle : Double, mirrored : Bool) -> ArcMap {
  { angle, mirrored, scale: 1.0, }
}

///|
/// The arc map of `f`, a map of points that keeps lengths (a turn, a mirror and a
/// shift), as its images of the origin and the unit axes give it: the x axis's
/// angle, and whether the axes come out reversed. Its scale is 1, never a
/// measured length.
pub fn ArcMap::rigid(f : (@values.Vec2) -> @values.Vec2) -> ArcMap {
  let o = f(@values.vec2_zero)
  let ax = f(@values.vec2(1.0, 0.0)) - o
  let ay = f(@values.vec2(0.0, 1.0)) - o
  ArcMap::turn(@det.atan2(ax.y, ax.x), ax.cross(ay) < 0.0)
}

///|
/// A similarity of the plane: a point is scaled by `scale` (above 0) about the
/// origin, turned `angle` radians counter-clockwise, then moved by `shift`. It
/// keeps shapes and the direction curves turn in, so an arc stays an arc
/// (`Seg2Geom::similar`).
#derive(Eq, Debug)
pub struct Similarity2 {
  /// The scale about the origin.
  scale : Double
  /// The turn, in radians counter-clockwise.
  angle : Double
  shift : @values.Vec2
  /// The angle's cosine and sine times the scale, worked out once rather than
  /// per point.
  cos : Double
  sin : Double
}

///|
/// `None` unless `scale` is finite and above 0 and `angle` and `shift` are
/// finite.
pub fn Similarity2::new(
  scale : Double,
  angle : Double,
  shift : @values.Vec2,
) -> Similarity2? {
  if !(scale.is_finite() &&
    scale > 0.0 &&
    angle.is_finite() &&
    shift.is_finite()) {
    return None
  }
  let (sin, cos) = @det.sin_cos(angle)
  Some({ scale, angle, shift, cos: cos * scale, sin: sin * scale, })
}

///|
/// The image of the point `p`.
pub fn Similarity2::apply(self : Similarity2, p : @values.Vec2) -> @values.Vec2 {
  @values.vec2(self.cos * p.x - self.sin * p.y, self.sin * p.x + self.cos * p.y) +
  self.shift
}

///|
/// The point `apply` takes to `p`: moved back, turned back and scaled back.
pub fn Similarity2::unapply(
  self : Similarity2,
  p : @values.Vec2,
) -> @values.Vec2 {
  @geom.similarity_preimage(self.cos, self.sin, self.shift, p)
}
