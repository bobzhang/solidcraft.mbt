// `axis_geom.rs`: an axis (a line through a point along a direction) and what is
// seen about it: whether a direction is square to it, the way it runs in a plane,
// how far a run of points turns round it and reaches along it, whether a direction
// at a point points to it, and how wide a cone about it is within a box.

///|
/// Whether directions `a` and `b` are square to each other: their dot product is
/// within `slack` of zero. For unit directions the dot product is the cosine of the
/// angle between them, so `slack` is about how far from square, in radians, they may
/// be.
pub fn is_square_to(a : @values.Vec3, b : @values.Vec3, slack : Double) -> Bool {
  a.dot(b).abs() <= slack
}

///|
/// The unit direction in `plane` that `direction` runs along, seen square on: its
/// components along the plane's x and y axes, normalised (`Vec2Geom::normalized`).
/// `None` where `direction` is square to the plane, its shadow shorter than `EPS`.
pub fn direction_in_plane(
  plane : @values.Plane,
  direction : @values.Vec3,
) -> @values.Vec2? {
  @values.vec2(direction.dot(plane.x), direction.dot(plane.y)).normalized()
}

///|
/// How far the run of points `points` turns round the axis through `on_axis` along
/// `axis`, in radians: the sum of the turns from each point to the next, each the
/// shorter way round (from -π up to π), positive from `zero` toward `axis × zero`.
/// The angle of a point is measured from the half-plane `zero` points into; `axis`
/// and `zero` are unit directions square to each other. A run that closes once round
/// the axis turns by ±2π (or nearly, where its points are far apart), one that does
/// not by less. 0 for fewer than two points.
pub fn winding_turn(
  points : ArrayView[@values.Vec3],
  on_axis : @values.Vec3,
  axis : @values.Vec3,
  zero : @values.Vec3,
) -> Double {
  let side = axis.cross(zero)
  let angle = (p : @values.Vec3) => {
    let from = p - on_axis
    @det.atan2(from.dot(side), from.dot(zero))
  }
  let mut turned = 0.0
  for i in 1..<points.length() {
    turned = turned +
      rem_euclid(angle(points[i]) - angle(points[i - 1]) + PI, @values.TAU) -
      PI
  }
  turned
}

///|
/// How far the points `points` reach along the axis through `on_axis` along `axis`
/// (any length but zero, taken as its unit direction): the least and the most of
/// `(p - on_axis) · unit`. `None` for no points, or an `axis` with no direction
/// (`Vec3Geom::normalized`).
pub fn span_along_axis(
  points : ArrayView[@values.Vec3],
  on_axis : @values.Vec3,
  axis : @values.Vec3,
) -> (Double, Double)? {
  guard axis.normalized() is Some(unit) && points is [first, .. rest] else {
    return None
  }
  let first = (first - on_axis).dot(unit)
  let mut lo = first
  let mut hi = first
  for p in rest {
    let t = (p - on_axis).dot(unit)
    lo = lo.fmin(t)
    hi = hi.fmax(t)
  }
  Some((lo, hi))
}

///|
/// Whether `direction`, at `point`, points to the axis through `on_axis` along the
/// unit `axis`: its dot product with the way out from the axis to `point`
/// (`point - on_axis` less its part along the axis) is below `-slack` times their two
/// lengths, so `slack` is the cosine of the least angle it must make past square.
/// False for a point on the axis.
pub fn points_to_axis(
  direction : @values.Vec3,
  point : @values.Vec3,
  on_axis : @values.Vec3,
  axis : @values.Vec3,
  slack : Double,
) -> Bool {
  let from = point - on_axis - axis.scale((point - on_axis).dot(axis))
  direction.dot(from) < -slack * direction.len() * from.len()
}

///|
/// The radius of the cone with its apex at `apex`, about the unit `axis`, of half
/// angle `half_angle` (radians), where the box `min`..`max` reaches farthest along
/// the half of the cone that `on` lies on: the half along `axis` where `on` is level
/// with the apex or past it that way, else the half along `-axis`. That is how far
/// the box reaches that way from the apex (`span_along`; 0 where all of it is behind
/// the apex) times the tangent of the half angle. The widest the cone is anywhere in
/// the box, on that half.
pub fn cone_radius_within(
  apex : @values.Vec3,
  axis : @values.Vec3,
  half_angle : Double,
  on : @values.Vec3,
  min : @values.Vec3,
  max : @values.Vec3,
) -> Double {
  let way = if (on - apex).dot(axis) >= 0.0 { axis } else { -axis }
  let (_, far) = span_along(min, max, apex, way)
  far.fmax(0.0) * @det.tan(half_angle)
}
