// What `dims.rs` takes from elsewhere: the dot-callable names of the plane
// geometry, Rust's number rules where core's differ, and the helpers of
// `cad_geom::sketch` and `cad_geom::label_place` that no other package has public.

///|
pub using @sketch {type LinearAxis}

///|
/// The dot-callable names this package itself uses.
extend @values.Vec2 with @geom.Vec2Geom::{
  angle,
  cross,
  dist,
  dot,
  len,
  normalized,
  perp,
}

///|
extend @values.Seg2 with @profile.Seg2Geom::{bounds, distance_to, mapped}

///|
const TAU : Double = @values.TAU

///|
const FRAC_1_SQRT_2 : Double = 0.7071067811865476

///|
/// `f64::EPSILON`.
const EPSILON : Double = 2.220446049250313e-16

///|
/// Rust's `f64::rem_euclid`: the remainder in `[0, |b|)` (up to rounding).
fn rem_euclid(a : Double, b : Double) -> Double {
  let r = a % b
  if r < 0.0 {
    r + b.abs()
  } else {
    r
  }
}

///|
/// Rust's `f64::max`: the operand that is a number when the other is NaN.
fn Double::fmax(self : Double, other : Double) -> Double {
  if self > other || other.is_nan() {
    self
  } else {
    other
  }
}

///|
/// Rust's `f64::min`: the operand that is a number when the other is NaN.
fn Double::fmin(self : Double, other : Double) -> Double {
  if self < other || other.is_nan() {
    self
  } else {
    other
  }
}

///|
/// Rust's `f64::clamp`: NaN stays NaN.
fn Double::fclamp(self : Double, lo : Double, hi : Double) -> Double {
  if self < lo {
    lo
  } else if self > hi {
    hi
  } else {
    self
  }
}

///|
/// The unit vector of `v`, or `or` where it has no direction.
fn unit(v : @values.Vec2, or : @values.Vec2) -> @values.Vec2 {
  v.normalized().unwrap_or(or)
}

///|
/// How far past the side of a circle a click must be to count as on its far half:
/// about 15 degrees. A click on the side itself, rounded either way, stays on the
/// near half.
const FAR_HALF_MARGIN : Double = 0.25

///|
/// Whether `at`, a click on a circle or arc centred at `centre`, lies clearly on
/// its half that faces away from `toward`, the nearest point of the other entity's
/// reach: more than `FAR_HALF_MARGIN` past the side. False when the side cannot be
/// told, where `toward` lies at `centre` within the round-off of their coordinates
/// and a billionth of `scale`, the size of the circle.
fn on_far_half(
  centre : @values.Vec2,
  toward : @values.Vec2,
  at : @values.Vec2,
  scale : Double,
) -> Bool {
  let to = toward - centre
  let off = at - centre
  let reach = to.len()
  let roundoff = 8.0 * EPSILON * (centre.len() + toward.len())
  if !(@values.is_finite(reach) && @values.is_finite(scale)) ||
    reach <= 1.0e-9 * (1.0 + scale.abs()) + roundoff {
    return false
  }
  to.dot(off) < -FAR_HALF_MARGIN * reach * off.len()
}

///|
/// Whether a click at `at` on a circle or arc centred at `centre` with radius
/// `radius` lies on its far half from the line through `a` and `b`: the half facing
/// away from the line. False when the line passes through the centre, or `a` and `b`
/// coincide.
fn far_half_from_line(
  centre : @values.Vec2,
  radius : Double,
  a : @values.Vec2,
  b : @values.Vec2,
  at : @values.Vec2,
) -> Bool {
  guard (b - a).normalized() is Some(d) else { return false }
  let foot = a + d.scale((centre - a).dot(d))
  on_far_half(centre, foot, at, radius)
}

///|
/// Whether a click at `at` on a circle or arc (centre `centre`, radius `radius`)
/// lies on its far half from another one (centre `other`, radius `other_radius`):
/// the half facing away from the other centre. False when the centres coincide, and
/// when one lies inside the other, where a far edge measures nothing a gap does not.
fn far_half_from_circle(
  centre : @values.Vec2,
  radius : Double,
  other : @values.Vec2,
  other_radius : Double,
  at : @values.Vec2,
) -> Bool {
  let apart = centre.dist(other)
  if apart + radius.fmin(other_radius) <= radius.fmax(other_radius) {
    return false
  }
  on_far_half(centre, other, at, radius.fmax(other_radius))
}

///|
/// The end of the segment from `a` to `b` that `p` lies clearly past along the
/// segment, or `None` when `p` lies beside it: between the perpendiculars through
/// its ends, and a tenth of its length past them, so it takes a clear pull past an
/// end to leave. `None` too where `a` and `b` coincide or `p` can't be read along
/// the segment.
fn end_passed(
  a : @values.Vec2,
  b : @values.Vec2,
  p : @values.Vec2,
) -> @values.Vec2? {
  let d = b - a
  let len = d.len()
  let along = (p - a).dot(d) / len
  let margin = len / 10.0
  if !@values.is_finite(along) || (along >= -margin && along <= len + margin) {
    None
  } else if along < 0.0 {
    Some(a)
  } else {
    Some(b)
  }
}

///|
/// How far apart `a` and `b` are and the unit direction from `a` towards `b` it is
/// measured in. Along the unit direction `dir` when one is given (a horizontal or
/// vertical dimension): the size of their offset along it, in `dir` or its reverse,
/// whichever faces `b` (`dir` where they are level along it). Without `dir`: the
/// distance between them, along the line from `a` to `b` (+x where they coincide).
fn apart_along(
  a : @values.Vec2,
  b : @values.Vec2,
  dir : @values.Vec2?,
) -> (Double, @values.Vec2) {
  match dir {
    Some(d) => {
      let offset = (b - a).dot(d)
      (offset.abs(), if offset < 0.0 { -d } else { d })
    }
    None => (a.dist(b), unit(b - a, @values.vec2_x))
  }
}

///|
/// The first of `points` that lies farthest back along the unit direction `dir`,
/// and the first that lies farthest forward: the two ends of their reach along it.
/// `None` for no points.
fn extent_along(
  points : ArrayView[@values.Vec2],
  dir : @values.Vec2,
) -> (@values.Vec2, @values.Vec2)? {
  let mut ends = None
  for p in points {
    ends = match ends {
      None => Some((p, p))
      Some((back, front)) =>
        Some(
          (
            if p.dot(dir) < back.dot(dir) {
              p
            } else {
              back
            },
            if p.dot(dir) > front.dot(dir) {
              p
            } else {
              front
            },
          ),
        )
    }
  }
  ends
}

///|
/// The point of a circle's edge a dimension from `point` runs to, and the unit
/// direction from the centre towards the point (`apart_along`): on the point's side
/// of the centre, or with `far` across it. Along a unit axis `dir` it is the
/// circle's extreme point on that side.
fn circle_edge_from_point(
  centre : @values.Vec2,
  radius : Double,
  point : @values.Vec2,
  far : Bool,
  dir : @values.Vec2?,
) -> (@values.Vec2, @values.Vec2) {
  let (_, toward) = apart_along(centre, point, dir)
  (centre + toward.scale(if far { -radius } else { radius }), toward)
}

///|
/// Whether a click at `at` on a circle or arc (centre `centre`, radius `radius`)
/// picks its far edge for a dimension from `point`. Along a unit axis `dir`, the
/// edge is the extreme point on the side of the centre the click is on, and it is
/// the far one when that side faces away from the point, as `apart_along` tells it
/// (a point level with the centre lies towards `dir`). Without `dir`, and where the
/// click is level with the centre along it within round-off, it is the half that
/// faces away from the point. The point may lie inside the circle: its far edge is
/// then across the centre.
fn far_edge_from_point(
  centre : @values.Vec2,
  radius : Double,
  point : @values.Vec2,
  at : @values.Vec2,
  dir : @values.Vec2?,
) -> Bool {
  if dir is Some(_) {
    let (_, toward) = apart_along(centre, point, dir)
    let click = (at - centre).dot(toward)
    let roundoff = 8.0 * EPSILON * (centre.len() + at.len())
    if click.abs() > 1.0e-9 + roundoff {
      return click < 0.0
    }
  }
  on_far_half(centre, point, at, radius)
}

///|
/// For a dimension along `dir` (a unit axis) between a circle centred at `centre`
/// and another centred at `other`: whether a click at `at` on the first picks its
/// far edge along the axis, the extreme point on the side of its centre away from
/// the other one. `None` when the side cannot be told: the centres, or the click and
/// the centre, line up across the axis within round-off.
fn far_side_along(
  centre : @values.Vec2,
  other : @values.Vec2,
  at : @values.Vec2,
  dir : @values.Vec2,
) -> Bool? {
  let toward = (other - centre).dot(dir)
  let click = (at - centre).dot(dir)
  let roundoff = 8.0 * EPSILON * (centre.len() + other.len() + at.len())
  let tiny = 1.0e-9 + roundoff
  if !(@values.is_finite(toward) && @values.is_finite(click)) ||
    toward.abs() <= tiny ||
    click.abs() <= tiny {
    return None
  }
  Some((toward < 0.0) != (click < 0.0))
}

///|
/// The point at `place` in the frame whose origin is `origin` and whose first axis
/// is the unit direction `dir` (the second is `dir` turned a quarter
/// counter-clockwise): `cad_geom::label_place::from_frame`.
fn from_frame(
  origin : @values.Vec2,
  dir : @values.Vec2,
  place : @values.Vec2,
) -> @values.Vec2 {
  origin + dir.scale(place.x) + dir.perp().scale(place.y)
}
