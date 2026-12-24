// `cylinder.rs`: points on a cylinder's wall, and the frame it was built on. (Its
// `generator` and `station` have `cylinder_` before their names here.)

///|
/// Enclose distances from the line `origin + t axis` over an axis-aligned box. Every
/// operation rounds outward. Component dependencies may widen the enclosure,
/// especially for tilted axes; it is a bound, not a closest-point solve. Invalid
/// inputs, a zero axis, and arithmetic overflow return `None`.
pub fn box_axis_distances(
  origin : @values.Vec3,
  axis : @values.Vec3,
  lo : @values.Vec3,
  hi : @values.Vec3,
) -> Interval? {
  let from = (low : Double, high : Double, o : Double) => {
    if low.is_finite() && high.is_finite() && low <= high && o.is_finite() {
      Some(({ lo: low, hi: high, } : Interval).sub(Interval::point(o)))
    } else {
      None
    }
  }
  guard from(lo.x, hi.x, origin.x) is Some(x) &&
    from(lo.y, hi.y, origin.y) is Some(y) &&
    from(lo.z, hi.z, origin.z) is Some(z) &&
    axis.is_finite() else {
    return None
  }
  let a = Interval::point(axis.x)
  let b = Interval::point(axis.y)
  let c = Interval::point(axis.z)
  let norm = (x : Interval, y : Interval, z : Interval) => {
    let sum = interval_zero.add(x.square()).add(y.square()).add(z.square())
    ({ lo: sum.lo.fmax(0.0), hi: sum.hi, } : Interval).sqrt()
  }
  let denominator = norm(a, b, c)
  if denominator.lo <= 0.0 {
    return None
  }
  let distance = norm(
    y.mul(c).sub(z.mul(b)),
    z.mul(a).sub(x.mul(c)),
    x.mul(b).sub(y.mul(a)),
  ).div(denominator)
  if distance.is_finite() {
    Some(distance)
  } else {
    None
  }
}

///|
/// The range of distances from the line `origin + t axis` that a face round it keeps
/// within.
#derive(Eq, Debug)
pub(all) struct RadiusBand {
  /// A point of the line.
  origin : @values.Vec3
  /// The line's direction, of any length but zero.
  axis : @values.Vec3
  /// The distances, rounded outward.
  range : Interval
}

///|
/// Prove that a box lies wholly inside or wholly outside the range. Only a strict
/// separation from the outward-rounded distances proves it; an uncertain input never
/// does.
pub fn RadiusBand::excludes_box(
  self : RadiusBand,
  lo : @values.Vec3,
  hi : @values.Vec3,
) -> Bool {
  match box_axis_distances(self.origin, self.axis, lo, hi) {
    Some(d) => d.hi < self.range.lo || d.lo > self.range.hi
    None => false
  }
}

///|
/// A point of the generator in the unit radial direction `way`, and the normal of the
/// plane through that generator and the cylinder axis. `axis` and `way` are in the
/// same frame.
pub fn cylinder_generator(
  origin : @values.Vec3,
  axis : @values.Vec3,
  radius : Double,
  way : @values.Vec3,
) -> (@values.Vec3, @values.Vec3) {
  (origin + way.scale(radius), axis.cross(way))
}

///|
/// The point on the wall of the cylinder of `radius` round the unit `axis` through
/// `axis_point`, between `start` and `end` along the axis, square across from `p`,
/// kept off the rims: where `p` lies within 1% of the wall's length (at most 1e-3) of
/// a rim or beyond it, the point is a tenth of the wall's length (of at most 1) in
/// from that rim. `None` when `p` is on the axis, or the wall has no length or is not
/// finite.
pub fn wall_point(
  p : @values.Vec3,
  axis_point : @values.Vec3,
  axis : @values.Vec3,
  radius : Double,
  start : Double,
  end : Double,
) -> @values.Vec3? {
  let v = p - axis_point
  let along = v.dot(axis)
  let radial = v - axis.scale(along)
  let r_len = radial.len()
  if r_len <= 1.0e-12 || end <= start || !(start.is_finite() && end.is_finite()) {
    return None
  }
  let margin = ((end - start) * 0.01).fmin(1.0e-3)
  let inset = (end - start).fmin(1.0) * 0.1
  let along_on = if along > start + margin && along < end - margin {
    along
  } else {
    along.clamp(min=start + inset, max=end - inset)
  }
  Some(axis_point + axis.scale(along_on) + radial.scale(radius / r_len))
}

///|
/// The point of the circle of `radius` round `axis` (any length) about `centre` that
/// lies farthest along `along` (any length): the centre moved by `radius` along
/// `along`'s part square to the axis. A drawing's dimension to the outermost point of
/// a round edge ends there. `None` when `along` runs along the axis, so every point of
/// the circle is as far along it, or when a direction has no length, the radius isn't
/// over 0 or a number isn't finite.
pub fn circle_extreme(
  centre : @values.Vec3,
  axis : @values.Vec3,
  radius : Double,
  along : @values.Vec3,
) -> @values.Vec3? {
  guard vector_length_and_unit(axis) is Some((_, axis)) &&
    vector_length_and_unit(along) is Some((_, along)) &&
    centre.is_finite() &&
    radius.is_finite() &&
    radius > 0.0 &&
    vector_unit(along - axis.scale(along.dot(axis))) is Some(way) else {
    return None
  }
  Some(centre + way.scale(radius))
}

///|
/// The vector from `point` square towards the line through `origin` along unit `axis`.
pub fn towards_axis(
  point : @values.Vec3,
  origin : @values.Vec3,
  axis : @values.Vec3,
) -> @values.Vec3 {
  let v = origin - point
  v - axis.scale(v.dot(axis))
}

///|
/// Whether an outward normal at a cylinder wall point faces into its unit axis.
pub fn inward_normal(
  point : @values.Vec3,
  origin : @values.Vec3,
  axis : @values.Vec3,
  normal : @values.Vec3,
) -> Bool {
  let v = point - origin
  let radial = v - axis.scale(v.dot(axis))
  radial.dot(normal) < 0.0
}

///|
/// The y axis of the frame that, turned by the angle `u` about its normal, gives the
/// unit frame `x`, `y`: `sin u x + cos u y`. A frame turned from the axes `a`, `b` is
/// `x = cos u a + sin u b`, `y = -sin u a + cos u b`; turned back with the same
/// `sin u` and `cos u`, the terms that cancel are the same floating-point products,
/// so a frame turned from world axes comes back to them exactly across them
/// (`sin u cos u - cos u sin u` is 0), and within a rounding of unit length along
/// them. A record cylinder built on a plane is framed so, turned by the angle its
/// seam starts at.
pub fn y_turned_back(
  x : @values.Vec3,
  y : @values.Vec3,
  u : Double,
) -> @values.Vec3 {
  let (s, c) = @det.sin_cos(u)
  x.scale(s) + y.scale(c)
}

///|
/// Whether the cylinder built on the unit frame `origin`, `x`, `y` (its axis `x × y`)
/// lies on the line through `point` along the unit `axis`, and which way its own axis
/// points along that line: `Some(false)` along `axis`, `Some(true)` against it. `None`
/// when its axis is turned off the line's (by more than about 4.5e-5 rad), or its
/// origin lies further than `off` from the line.
pub fn frame_on_axis(
  origin : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
  point : @values.Vec3,
  axis : @values.Vec3,
  off : Double,
) -> Bool? {
  let along = x.cross(y).dot(axis)
  let o = origin - point
  let across = o - axis.scale(o.dot(axis))
  // Not finite: not on it.
  if along.abs() >= 1.0 - 1.0e-9 && vector_length_squared(across) <= off * off {
    Some(along < 0.0)
  } else {
    None
  }
}

///|
/// How far `p` lies along the unit `axis` from `axis_point`.
pub fn cylinder_station(
  p : @values.Vec3,
  axis_point : @values.Vec3,
  axis : @values.Vec3,
) -> Double {
  (p - axis_point).dot(axis)
}

///|
/// Four vectors of length `radius` square across from the unit `axis`, a quarter turn
/// apart.
pub fn quarter_radials(
  axis : @values.Vec3,
  radius : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3, @values.Vec3) {
  let other = if axis.x.abs() < 0.9 { @values.vec3_x } else { @values.vec3_y }
  let u = axis.cross(other)
  let u = u.scale(radius / u.len())
  let v = axis.cross(u)
  (u, v, u.scale(-1.0), v.scale(-1.0))
}

///|
/// How far a region reaches from its `centre` across a wall's tangent plane, at the
/// widest: the larger of its two distances from the centre to the bounds `lo` and `hi`
/// (corners on the sketch), measured along the sketch's y where `along_axis` (the text
/// runs along the axis) and along x otherwise.
pub fn region_half_width(
  centre : @values.Vec2,
  lo : @values.Vec2,
  hi : @values.Vec2,
  along_axis : Bool,
) -> Double {
  if along_axis {
    (centre.y - lo.y).fmax(hi.y - centre.y)
  } else {
    (centre.x - lo.x).fmax(hi.x - centre.x)
  }
}

///|
/// How deep a prism through a wall's ring (outer radius `r`, inner radius `r_in`)
/// reaches each side of the region's tangent plane, so it covers the ring under a
/// region `w` wide at its widest (see `region_half_width`), for an emboss `reach` deep
/// (its depth and overlap) and overlapping the wall by `overlap`: past the ring's
/// inside, which falls `sag` away from the tangent plane at `w`, and short of the
/// ring's far side.
pub fn ring_pad(
  r : Double,
  r_in : Double,
  w : Double,
  reach : Double,
  overlap : Double,
) -> Double {
  let half = @det.sqrt((r_in * r_in - w * w).fmax(0.0))
  let sag = r - half
  let far = (r + half - overlap).fmax(r)
  (reach * 2.5 + 2.0 + sag).fmin(far)
}

///|
/// The box `(angle_low, angle_high, height_low, height_high)` round every curve that
/// lies in the convex hull of `points` (a Bézier curve's control points with positive
/// weights, a polyline's points), seen from the unit `axis` through `axis_point`:
/// angles from `radial` towards `tangent` (unit, square to the axis and each other),
/// on the turn about the angle `near`, heights along the axis from `axis_point`.
/// Exact: the hull lies in the wedge between the points' least and greatest angles
/// once that wedge is narrower than a half turn (a wedge that narrow is convex), and
/// between their heights. `None` when the wedge is a half turn or wider, a point is on
/// the axis (it has no angle), or a number is not finite.
pub fn hull_round_axis(
  points : ArrayView[@values.Vec3],
  axis_point : @values.Vec3,
  axis : @values.Vec3,
  radial : @values.Vec3,
  tangent : @values.Vec3,
  near : Double,
) -> (Double, Double, Double, Double)? {
  let tau = @values.TAU
  if points.is_empty() || !near.is_finite() {
    return None
  }
  let mut angle_low = @double.infinity
  let mut angle_high = @double.neg_infinity
  let mut height_low = @double.infinity
  let mut height_high = @double.neg_infinity
  for p in points {
    let v = p - axis_point
    let h = v.dot(axis)
    let off = v - axis.scale(h)
    let len = off.len()
    if !(len > 0.0 && len.is_finite() && h.is_finite()) {
      return None
    }
    let a = @det.atan2(off.dot(tangent), off.dot(radial)) - near
    let a = near + (a - tau * @values.round_half_away(a / tau))
    angle_low = angle_low.fmin(a)
    angle_high = angle_high.fmax(a)
    height_low = height_low.fmin(h)
    height_high = height_high.fmax(h)
  }
  if angle_high - angle_low < PI &&
    angle_low.is_finite() &&
    angle_high.is_finite() &&
    height_low.is_finite() &&
    height_high.is_finite() {
    Some((angle_low, angle_high, height_low, height_high))
  } else {
    None
  }
}
