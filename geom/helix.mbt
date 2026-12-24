// `helix.rs`: where a helix wound on a cylinder or a cone lies: from the round surface,
// the face's extent along its axis and what is asked of the helix (where it starts and
// ends, its turns or its pitch, and which way it winds), the frame, height, radii and
// turns a kernel's helix constructor takes (`place_helix`). The curve itself is the
// kernel's.
//
// Angles are measured about the surface's axis from a reference direction square to it:
// the world axis X, Y or Z least aligned with the surface's axis (the first of them on a
// tie), with its part along the axis taken away (`angle_reference`).
//
// A helix ends where its end condition says: at an angle, or at a point (its angle and
// its height along the axis). So the turns the helix makes can only be the whole turns
// plus the part of a turn from the start angle to the end angle in the direction it
// winds; a number of turns asked for (or the turns a pitch would give) is a target, and
// the helix takes the number of turns nearest it that ends at the end angle.
// `HelixPlacement` gives the turns and pitch made.

///|
/// The most turns asked for, before the kernel's own bound on the turns of one curve.
pub const MAX_HELIX_TURNS : Double = 1.0e4

///|
/// A part of a turn closer than this to a whole turn is a whole turn.
const WHOLE_TURN : Double = 1.0e-9

///|
/// A cylinder or a cone: the radius at a point `s` along `axis` from `origin` is
/// `radius_at_origin + slope * s`. A cylinder has slope 0; a cone with its apex at
/// `origin`, its `axis` pointing into it, has radius 0 there and slope
/// `tan(half-angle)`.
#derive(Eq, Debug)
pub(all) struct RoundSurface {
  /// A point on the axis.
  origin : @values.Vec3
  /// The axis, a unit vector.
  axis : @values.Vec3
  /// The radius at `origin`.
  radius_at_origin : Double
  /// How fast the radius grows along `axis`.
  slope : Double
}

///|
/// The cylinder of `radius` about the unit `axis` through `origin`.
pub fn RoundSurface::cylinder(
  origin : @values.Vec3,
  axis : @values.Vec3,
  radius : Double,
) -> RoundSurface {
  { origin, axis, radius_at_origin: radius, slope: 0.0, }
}

///|
/// The cone with its apex at `apex`, the unit `axis` pointing into it, of `half_angle`
/// (radians).
pub fn RoundSurface::cone(
  apex : @values.Vec3,
  axis : @values.Vec3,
  half_angle : Double,
) -> RoundSurface {
  { origin: apex, axis, radius_at_origin: 0.0, slope: @det.tan(half_angle), }
}

///|
/// The radius at `s` along the axis from the origin.
pub fn RoundSurface::radius_at(self : RoundSurface, s : Double) -> Double {
  self.radius_at_origin + self.slope * s
}

///|
/// What a helix is given besides where it starts and ends.
#derive(Eq, Debug)
pub(all) enum HelixInput {
  /// The turns: the helix runs the face's height (or to the end point), the pitch
  /// follows.
  Turns
  /// The pitch: the helix runs the face's height (or to the end point), the turns
  /// follow.
  Pitch
  /// Both: the height is the turns times the pitch. The end is an angle.
  TurnsAndPitch
}

///|
/// Where a helix starts or ends.
#derive(Eq, Debug)
pub(all) enum HelixEnd {
  /// At an angle about the axis (degrees, from `angle_reference`): a start at the
  /// face's end along the axis, an end where the turns or the pitch put it.
  Angle(Double)
  /// At the point on the surface nearest this one along the axis and about it.
  Point(@values.Vec3)
}

///|
/// What is asked of a helix on a round face (`place_helix`).
#derive(Eq, Debug)
pub(all) struct HelixAsk {
  /// The face's surface.
  surface : RoundSurface
  /// The face's extent along the axis, `(low, high)`, measured from the surface's
  /// origin (`axial_extent`).
  extent : (Double, Double)
  /// Which of `turns` and `pitch` are given.
  input : HelixInput
  /// The turns asked for (with `Turns` and `TurnsAndPitch`).
  turns : Double
  /// The pitch asked for, the rise per turn (with `Pitch` and `TurnsAndPitch`).
  pitch : Double
  /// Where it starts.
  start : HelixEnd
  /// Where it ends.
  end : HelixEnd
  /// Clockwise as seen from the start looking along the axis toward the end (a
  /// right-hand helix); otherwise counter-clockwise (a left-hand helix).
  clockwise : Bool
}

///|
/// A helix placed: in its own frame it starts at `(radius_start, 0, 0)`, winds about
/// `+z` (anticlockwise seen from `+z` when `right_handed`) and rises `height` over
/// `turns` turns, its radius going linearly to `radius_end`. `matrix` takes that frame
/// to the world.
#derive(Eq, Debug)
pub(all) struct HelixPlacement {
  /// The row-vector map from the helix's frame to the world: rows the images of x, y
  /// and z, then the image of the origin (the point on the axis level with the start).
  matrix : Matrix
  /// The rise from start to end, along the axis, more than 0.
  height : Double
  /// The radius at the start.
  radius_start : Double
  /// The radius at the end.
  radius_end : Double
  /// The turns made.
  turns : Double
  /// The rise per turn made: `height / turns`.
  pitch : Double
  /// Anticlockwise about the frame's `z` as it rises.
  right_handed : Bool
  /// The start point.
  start : @values.Vec3
  /// The end point.
  end : @values.Vec3
}

///|
/// Why `place_helix` places no helix.
#derive(Eq, Debug)
pub(all) suberror HelixRefusal {
  /// The surface's axis is not a unit vector, or a number is not finite.
  Surface
  /// The turns are not more than 0 and at most `MAX_HELIX_TURNS`.
  Turns
  /// The pitch is not more than 0.
  Pitch
  /// A start or end point lies on the axis, where it has no angle.
  PointOnAxis
  /// An angle is not finite.
  Angle
  /// Turns and pitch fix the height, so the end cannot be a point too.
  EndPointWithTurnsAndPitch
  /// The start and end are level along the axis: no height.
  NoHeight
  /// The helix would reach or pass a cone's apex.
  Apex
  /// Given the pitch and ending at an angle, even the fewest turns that end there rise
  /// past the face's end.
  PitchPastFace
}

///|
pub impl Show for HelixRefusal with fn output(self, logger) {
  logger.write_string(
    match self {
      Surface => "the face is not a cylinder or a cone the helix can wind on"
      Turns => "the turns must be more than 0 and at most 10000"
      Pitch => "the pitch must be more than 0"
      PointOnAxis =>
        "a start or end point lies on the face's axis, where it has no angle; pick a point on the face"
      Angle => "an angle must be a number of degrees"
      EndPointWithTurnsAndPitch =>
        "turns and pitch fix where the helix ends: end it at an angle, or give only the turns or only the pitch"
      NoHeight =>
        "the helix would have no height: its start and end are level along the face's axis"
      Apex =>
        "the helix would reach the cone's apex: start or end it further from the apex"
      PitchPastFace =>
        "at this pitch the helix would run past the face's end before it reaches the end angle: give a shorter pitch, or end it at a point"
    },
  )
}

///|
pub extend HelixRefusal with Show::{to_string}

///|
/// The chord tolerance a helix of `height` and radii `radius_start` and `radius_end` is
/// made to: a millionth of its largest size, at least 1e-6.
pub fn helix_tolerance(
  height : Double,
  radius_start : Double,
  radius_end : Double,
) -> Double {
  (height.fmax(radius_start).fmax(radius_end) * 1.0e-6).fmax(1.0e-6)
}

///|
/// The direction angles about `axis` are measured from: the world axis X, Y or Z least
/// aligned with `axis` (the first of them on a tie), with its part along `axis` taken
/// away, made unit. `None` when `axis` has no length.
pub fn angle_reference(axis : @values.Vec3) -> @values.Vec3? {
  guard vector_unit(axis) is Some(k) else { return None }
  let mut best = @values.vec3_x
  let mut best_dot = @double.infinity
  for e in [@values.vec3_x, @values.vec3_y, @values.vec3_z] {
    let d = e.dot(k).abs()
    if d < best_dot {
      best = e
      best_dot = d
    }
  }
  vector_unit(best - k.scale(best.dot(k)))
}

///|
/// The extent along the unit `axis` from `origin` of `points`: the least and the most
/// distance along it. `None` with no points, or a point that is not finite.
pub fn axial_extent(
  origin : @values.Vec3,
  axis : @values.Vec3,
  points : ArrayView[@values.Vec3],
) -> (Double, Double)? {
  let mut out : (Double, Double)? = None
  for p in points {
    let s = (p - origin).dot(axis)
    if !s.is_finite() {
      return None
    }
    out = match out {
      None => Some((s, s))
      Some((lo, hi)) => Some((lo.fmin(s), hi.fmax(s)))
    }
  }
  out
}

///|
/// The turns nearest `target` (or, `at_most`, the most turns not past it) whose part of
/// a turn is `part` (in `[0, 1)`): a whole number of turns plus `part`. Never fewer than
/// `part`, or one turn when `part` is a whole turn.
fn turns_ending_at(target : Double, part : Double, at_most : Bool) -> Double {
  let part = if part < WHOLE_TURN || part > 1.0 - WHOLE_TURN {
    0.0
  } else {
    part
  }
  let fewest = if part == 0.0 { 1.0 } else { part }
  let whole = if at_most {
    (target - part + WHOLE_TURN).floor()
  } else {
    @values.round_half_away(target - part)
  }
  let turns = whole + part
  if turns < fewest - WHOLE_TURN {
    fewest
  } else {
    turns
  }
}

///|
/// Where the helix `ask` describes lies (`HelixPlacement`): see the file's notes for how
/// the end conditions, the turns and the pitch decide it.
///
/// - The start is at an angle on the face's end along the axis (the low end, or the end
///   further from an end point), or at a point.
/// - It runs along the axis toward the end point, or from a start point toward the
///   face's end further from it, or from the low end toward the high end.
/// - With `HelixInput::Turns` the turns are the nearest to those asked that end at the
///   end angle, over the face's height (or to the end point); with `HelixInput::Pitch`
///   to the end point, the turns nearest the height over the pitch, and to an angle, the
///   most turns of that pitch that stay on the face (refused when not even the part of a
///   turn to the end angle, or a whole turn back to it, does); with
///   `HelixInput::TurnsAndPitch` the turns nearest those asked, the height their
///   product.
///
/// Raises `HelixRefusal` for a surface or number that is not finite or not in range, a
/// point on the axis, turns and pitch with an end point, a helix of no height, one that
/// reaches a cone's apex, or a pitch to an end angle that runs past the face.
pub fn place_helix(ask : HelixAsk) -> HelixPlacement raise HelixRefusal {
  let surface = ask.surface
  if !surface.origin.is_finite() ||
    !surface.axis.is_finite() ||
    !surface.radius_at_origin.is_finite() ||
    !surface.slope.is_finite() {
    raise HelixRefusal::Surface
  }
  let (lo, hi) = ask.extent
  if !(lo.is_finite() && hi.is_finite() && lo <= hi) {
    raise HelixRefusal::Surface
  }
  guard vector_unit(surface.axis) is Some(k) else {
    raise HelixRefusal::Surface
  }
  guard angle_reference(k) is Some(x_ref) else { raise HelixRefusal::Surface }
  let y_ref = k.cross(x_ref)
  let wants_turns = ask.input is (Turns | TurnsAndPitch)
  let wants_pitch = ask.input is (Pitch | TurnsAndPitch)
  if wants_turns &&
    !(ask.turns.is_finite() && ask.turns > 0.0 && ask.turns <= MAX_HELIX_TURNS) {
    raise HelixRefusal::Turns
  }
  if wants_pitch && !(ask.pitch.is_finite() && ask.pitch > 0.0) {
    raise HelixRefusal::Pitch
  }
  if ask.input is TurnsAndPitch && ask.end is Point(_) {
    raise EndPointWithTurnsAndPitch
  }
  let size = (hi - lo)
    .abs()
    .fmax(surface.radius_at(lo).abs())
    .fmax(surface.radius_at(hi).abs())
    .fmax(1.0)
  // A condition as the direction square to the axis it starts or ends in, and how far
  // along the axis a point puts it.
  fn condition(c : HelixEnd) -> (@values.Vec3, Double?) raise HelixRefusal {
    match c {
      Angle(a) => {
        if !a.is_finite() {
          raise HelixRefusal::Angle
        }
        let (sin, cos) = @det.sin_cos(a % 360.0 * (PI / 180.0))
        (x_ref.scale(cos) + y_ref.scale(sin), None)
      }
      Point(p) => {
        if !p.is_finite() {
          raise PointOnAxis
        }
        let v = p - surface.origin
        let s = v.dot(k)
        let radial = v - k.scale(s)
        if @det.sqrt(radial.dot(radial)) <= size * 1.0e-9 {
          raise PointOnAxis
        }
        guard vector_unit(radial) is Some(way) else { raise PointOnAxis }
        (way, Some(s))
      }
    }
  }

  let (start_dir, start_s) = condition(ask.start)
  let (end_dir, end_s) = condition(ask.end)
  // Where it starts along the axis, and which way it goes.
  let s0 = match (start_s, end_s) {
    (Some(s), _) => s
    (None, Some(e)) => if (e - lo).abs() >= (e - hi).abs() { lo } else { hi }
    (None, None) => lo
  }
  let far = if (s0 - lo).abs() >= (s0 - hi).abs() { lo } else { hi }
  let face_height = (far - s0).abs()
  let up = match end_s {
    Some(e) => e >= s0
    None => far >= s0
  }
  let z = if up { k } else { k.scale(-1.0) }
  let x = start_dir
  let y = z.cross(x)
  // The part of a turn from the start angle to the end angle, the way it winds.
  let right_handed = ask.clockwise
  let swept = @det.atan2(end_dir.dot(y), end_dir.dot(x))
  let swept = if right_handed { swept } else { -swept }
  let part = rem_euclid(swept / @values.TAU, 1.0)
  let (turns, height) = match (ask.input, end_s) {
    (Turns, Some(e)) =>
      (turns_ending_at(ask.turns, part, false), (e - s0).abs())
    (Turns, None) => (turns_ending_at(ask.turns, part, false), face_height)
    (Pitch, Some(e)) => {
      let h = (e - s0).abs()
      (turns_ending_at(h / ask.pitch, part, false), h)
    }
    (Pitch, None) => {
      let t = turns_ending_at(face_height / ask.pitch, part, true)
      let h = t * ask.pitch
      // The fewest turns (the part of a turn to the end angle, or one turn) may still
      // rise past the face. What is let past is only what is not a real overrun: a
      // billionth of the height (turns that close to whole are whole), and the rounding
      // of the extent. Each end of it is a difference of coordinates dotted with the
      // axis, off by at most about 5 EPSILON of the coordinates' size, 10 for the two
      // ends; 16 is above that.
      let reach = @det.sqrt(surface.origin.dot(surface.origin)) +
        lo.abs().fmax(hi.abs()) +
        size
      if h >
        face_height * (1.0 + WHOLE_TURN) + 16.0 * 2.220446049250313e-16 * reach {
        raise PitchPastFace
      }
      (t, h)
    }
    (TurnsAndPitch, _) => {
      let t = turns_ending_at(ask.turns, part, false)
      (t, t * ask.pitch)
    }
  }
  if !(height.is_finite() && height > size * 1.0e-9) {
    raise NoHeight
  }
  if !(turns.is_finite() && turns > 0.0 && turns <= MAX_HELIX_TURNS + 1.0) {
    raise HelixRefusal::Turns
  }
  let s1 = if up { s0 + height } else { s0 - height }
  let radius_start = surface.radius_at(s0)
  let radius_end = surface.radius_at(s1)
  let tiny = size * 1.0e-9
  if !(radius_start > tiny && radius_end > tiny) {
    raise Apex
  }
  let centre = surface.origin + k.scale(s0)
  let end_centre = surface.origin + k.scale(s1)
  let row = (v : @values.Vec3, w : Double) => row4(v.x, v.y, v.z, w)
  {
    matrix: {
      x: row(x, 0.0),
      y: row(y, 0.0),
      z: row(z, 0.0),
      t: row(centre, 1.0),
    },
    height,
    radius_start,
    radius_end,
    turns,
    pitch: height / turns,
    right_handed,
    start: centre + x.scale(radius_start),
    end: end_centre + end_dir.scale(radius_end),
  }
}
