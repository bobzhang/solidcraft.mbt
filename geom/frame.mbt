// `frame.rs`: proper orthonormal frames from a first axis and a second direction,
// the check that three axes form one, and the parallel transport of a perpendicular
// from one tangent to the next. (Its `frame` is `proper_frame` here; its
// `DIRECTION_EPS` is `EPS`.) A frame is its axes `(x, y, z)`.

///|
/// Whether `x`, `y` and `z` are a proper (right-handed) orthonormal frame to within
/// `tolerance`: each finite and of squared length within `tolerance` of 1, each
/// pair's dot product within `tolerance` of 0 and `(x × y) · z` at least
/// `1 - tolerance`. `tolerance` must be finite and in `[0, 1)`.
pub fn proper_axes(
  axes : (@values.Vec3, @values.Vec3, @values.Vec3),
  tolerance : Double,
) -> Bool {
  let (x, y, z) = axes
  let unit = (v : @values.Vec3) => {
    v.is_finite() && (vector_length_squared(v) - 1.0).abs() <= tolerance
  }
  tolerance.is_finite() &&
  tolerance >= 0.0 &&
  tolerance < 1.0 &&
  unit(x) &&
  unit(y) &&
  unit(z) &&
  x.dot(y).abs() <= tolerance &&
  y.dot(z).abs() <= tolerance &&
  z.dot(x).abs() <= tolerance &&
  x.cross(y).dot(z) >= 1.0 - tolerance
}

///|
/// The proper frame `(x, y, z)` whose `x` is along `x` and whose xy-plane holds `xy`;
/// `None` when `x`, or `x × xy`, has no direction (a length not above `EPS`).
pub fn proper_frame(
  x : @values.Vec3,
  xy : @values.Vec3,
) -> (@values.Vec3, @values.Vec3, @values.Vec3)? {
  guard x.normalized() is Some(x) && x.cross(xy).normalized() is Some(z) else {
    return None
  }
  Some((x, z.cross(x), z))
}

///|
/// The unit axes and the major radius of the ellipse about `center` lying in the
/// plane of `normal`, its major axis running to `major_end`: `x` is the unit
/// direction from `center` to `major_end`, `y` is the unit `normal` crossed with `x`,
/// and the radius is the distance to `major_end`. `None` for a `major_end` on
/// `center` or a `normal` with no length, or numbers that are not finite.
pub fn ellipse_axes(
  center : @values.Vec3,
  major_end : @values.Vec3,
  normal : @values.Vec3,
) -> (@values.Vec3, @values.Vec3, Double)? {
  guard vector_length_and_unit(major_end - center) is Some((radius, x)) &&
    vector_length_and_unit(normal) is Some((_, n)) else {
    return None
  }
  Some((x, n.cross(x), radius))
}

///|
/// Why `transport` gives no direction. Its words are the kernel's Form pipe words.
#derive(Eq, Debug)
pub(all) suberror TransportRefused {
  /// The next tangent turns back on the previous one.
  Reverses
  /// The carried direction lies along the next tangent.
  LostPerpendicular
}

///|
pub impl Show for TransportRefused with fn output(self, logger) {
  logger.write_string(
    match self {
      Reverses => "pipe path reverses direction"
      LostPerpendicular => "pipe frame lost a perpendicular direction"
    },
  )
}

///|
pub extend TransportRefused with Show::{to_string}

///|
/// Carries `u`, perpendicular to the unit tangent `a`, to the unit tangent `b`: it
/// turns `u` by the rotation taking `a` to `b`
/// (`u + k × u + k × (k × u) / (1 + a · b)` with `k = a × b`, and `1 + a · b` as
/// `|k|² / (1 - a · b)` past a quarter turn), then takes the part perpendicular to
/// `b` and makes it unit.
///
/// Raises `Reverses` when `a · b` is within `1e-10` of `-1`, and `LostPerpendicular`
/// when the result has no direction.
pub fn transport(
  u : @values.Vec3,
  a : @values.Vec3,
  b : @values.Vec3,
) -> @values.Vec3 raise TransportRefused {
  let along = a.dot(b).clamp(min=-1.0, max=1.0)
  if along < -1.0 + 1.0e-10 {
    raise Reverses
  }
  let axis = a.cross(b)
  let turned = axis.cross(axis.cross(u))
  // 1 + a · b, written as |a × b|² / (1 - a · b) when the turn is past a quarter
  // (equal for unit tangents, as |a × b|² = 1 - (a · b)²), so a tangent just short of
  // reversing does not lose k to cancellation and the turn stays a rotation to
  // rounding, as in `z_frame`.
  let k = if along < 0.0 {
    vector_length_squared(axis) / (1.0 - along)
  } else {
    1.0 + along
  }
  let rotated = u + axis.cross(u) + turned.over(k)
  match (rotated - b.scale(rotated.dot(b))).normalized() {
    Some(way) => way
    None => raise LostPerpendicular
  }
}

///|
/// Why `z_frame` has no frame.
#derive(Eq, Debug)
pub(all) suberror ZFrameRefused {
  /// `z` is zero or not finite.
  NoZ
  /// The `x` given is zero or not finite.
  NoX
  /// The `x` given lies along `z` (its part across `z` is not above `EPS` of its
  /// length).
  XAlongZ
}

///|
/// The proper frame `(x, y, z)` of something placed with its +z along `z` (any finite
/// non-zero length). With `x`, it is turned about `z` so that its x is `x`'s part
/// across `z`. With none, it is the shortest turn taking +Z to `z` (`k = Z × z`,
/// `R = I + [k]× + [k]×² / (1 + Z · z)`), and a half turn about +X when `z` is within
/// `1e-12` of -Z.
///
/// Raises `ZFrameRefused` for a `z` or `x` with no direction, or an `x` along `z`.
pub fn z_frame(
  z : @values.Vec3,
  x : @values.Vec3?,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise ZFrameRefused {
  guard vector_length_and_unit(z) is Some((_, z)) else { raise NoZ }
  if x is Some(x) {
    guard vector_length_and_unit(x) is Some((_, x)) else { raise NoX }
    guard (x - z.scale(x.dot(z))).normalized() is Some(x) else { raise XAlongZ }
    return (x, z.cross(x), z)
  }
  let { x: a, y: b, z: c, } = z
  // 1 + c, written as (a² + b²) / (1 - c) on the lower half (equal for a unit z), so
  // a z just off -Z does not lose k to cancellation and the frame stays orthonormal
  // to rounding.
  let k = if c < 0.0 { (a * a + b * b) / (1.0 - c) } else { 1.0 + c }
  if k <= 1.0e-12 {
    return (
      { x: 1.0, y: 0.0, z: 0.0, },
      { x: 0.0, y: -1.0, z: 0.0, },
      { x: 0.0, y: 0.0, z: -1.0, },
    )
  }
  (
    { x: 1.0 - a * a / k, y: -a * b / k, z: -a, },
    { x: -a * b / k, y: 1.0 - b * b / k, z: -b, },
    z,
  )
}
