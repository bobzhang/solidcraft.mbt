// `chord_step.rs`: copies along a path spaced by a straight line, as a chain's links
// sit on their pins: each copy starts where a straight line of length `step` from the
// previous copy's start meets the path further on (`next_station`). On a straight run
// that is `step` along the path; on a bend of radius `r` each copy takes
// `2 r asin(step / 2r)` of it. `chord_copies` gives every copy's station, its move
// from the original and, when the copies follow the path, its turn.
//
// The path is given as `point(d)`, its point at a distance `d` along it, and
// `tangent(d)`, its direction there; the caller owns the path (lines, arcs, a closed
// loop).
//
// Pattern maths on plain values: a Pattern on Path whose spacing is a straight line
// turns these copies into placements.

///|
/// Most steps of `step` along the path `next_station` takes looking for a point `step`
/// away before it gives up: past them the path turns too tightly for the spacing.
pub const MAX_REACH_STEPS : Int32 = 64

///|
/// Probes per step `next_station` takes along the path: a point `step` away is looked
/// for every `step / PROBES_PER_STEP`, so a bend that brings the path back within
/// `step` between two probes a whole step apart is not stepped over.
pub const PROBES_PER_STEP : Int32 = 8

///|
/// Halvings of the interval `next_station` narrows the station down by.
pub const BISECTIONS : Int32 = 64

///|
/// Why `chord_copies` found no copies.
#derive(Eq, Debug)
pub(all) suberror ChordStepError {
  /// No point `step` away within `MAX_REACH_STEPS` steps along the path: it turns too
  /// tightly for the spacing.
  TooTight
  /// The copies run past the end of an open path.
  PastEnd
  /// A spacing that is not a positive finite number, or a point or direction the path
  /// could not give.
  Invalid
}

///|
/// One copy along the path (`chord_copies`).
#derive(Eq, Debug)
pub(all) struct ChordCopy {
  /// How far along the path the copy starts.
  station : Double
  /// The move from the original's start to the copy's start.
  offset : @values.Vec3
  /// The angle (radians, right-handed about the normal) that turns the original onto
  /// the copy about the original's start; 0 when the copies are only moved.
  turn : Double
}

///|
/// What the path gives at `d`, if it is finite.
fn on_path(
  path : (Double) -> @values.Vec3?,
  d : Double,
) -> @values.Vec3 raise ChordStepError {
  match path(d) {
    Some(p) if p.is_finite() => p
    _ => raise Invalid
  }
}

///|
/// The first distance past `s` whose point is `step` from `s`'s in a straight line, to
/// `1 / 2^BISECTIONS` of a step. Along a path a straight line is never longer than the
/// path, so it is at least `step` further on; from there the path is probed every
/// `step / PROBES_PER_STEP` up to the first probe that far away, then bisected. `end`
/// is the furthest an open path's points go, and its last probe.
///
/// Raises `PastEnd` when the path ends before a point `step` away, `TooTight` when none
/// is found within `MAX_REACH_STEPS` steps, and `Invalid` for a point the path cannot
/// give or a spacing that is not a positive finite number.
pub fn next_station(
  point : (Double) -> @values.Vec3?,
  s : Double,
  step : Double,
  end : Double?,
) -> Double raise ChordStepError {
  if !(step.is_finite() && step > 0.0 && s.is_finite()) {
    raise Invalid
  }
  let at = on_path(point, s)
  let short = (d : Double) => on_path(point, d).distance(at) - step < 0.0
  let probe = step / PROBES_PER_STEP.to_double()
  let mut lo = s
  let mut hi = s + step
  let mut tries = 0
  while short(hi) {
    // An open path's points stop at its end, so no point past it is any further away.
    if end is Some(end) && hi >= end {
      raise PastEnd
    }
    lo = hi
    hi = match end {
      Some(end) => (hi + probe).fmin(end)
      None => hi + probe
    }
    tries += 1
    if tries > MAX_REACH_STEPS * PROBES_PER_STEP {
      raise TooTight
    }
  }
  for _ in 0..<BISECTIONS {
    let mid = 0.5 * (lo + hi)
    if short(mid) {
      lo = mid
    } else {
      hi = mid
    }
  }
  hi
}

///|
/// Whether station `s` is past an open path's `end`, beyond a small allowance for
/// rounding.
fn beyond_end(s : Double, end : Double?) -> Bool {
  end is Some(end) && s > end * (1.0 + 1.0e-5) + 1.0e-6
}

///|
/// The copies `1 .. n` of an original starting `from` along the path, spaced by a
/// straight line of `step` (`next_station`). With `orient` each copy lies along the
/// line to the next copy's start, as the original lies along the line to its own next,
/// so every copy's far end is the next one's start; the last one, with no start after
/// it on the path, turns with the path (`tangent`) instead. Without `orient` the
/// copies are moved, not turned. `normal` is the axis the copies turn about, `end` the
/// furthest a copy may start (an open path's end).
///
/// Raises what `next_station` does, and `PastEnd` when the last copy starts past `end`.
pub fn chord_copies(
  point : (Double) -> @values.Vec3?,
  tangent : (Double) -> @values.Vec3?,
  normal : @values.Vec3,
  orient : Bool,
  from : Double,
  step : Double,
  n : Int32,
  end : Double?,
) -> Array[ChordCopy] raise ChordStepError {
  // The start of every copy.
  let starts = [from]
  let mut s = from
  for _ in 1..<n {
    s = next_station(point, s, step, end)
    starts.push(s)
  }
  if beyond_end(s, end) {
    raise PastEnd
  }
  // The start after the last copy, which the last one lies toward, when the path has
  // one.
  if orient {
    let after = Some(next_station(point, s, step, end)) catch { _ => None }
    if after is Some(after) && !beyond_end(after, end) {
      starts.push(after)
    }
  }
  // The direction copy `i` lies along: to the next copy's start, else the path's.
  let along = (i : Int32) => {
    let a = starts.get(i).unwrap_or(from)
    if starts.get(i + 1) is Some(b) {
      let d = on_path(point, b) - on_path(point, a)
      if d.length() > 1.0e-12 {
        return d
      }
    }
    on_path(tangent, a)
  }
  let p0 = on_path(point, from)
  let d0 = if orient { along(0) } else { @values.vec3_zero }
  let out : Array[ChordCopy] = []
  for i in 1..<n {
    let station = starts.get(i).unwrap_or(from)
    let turn = if orient {
      let dk = along(i)
      @det.atan2(d0.cross(dk).dot(normal), d0.dot(dk))
    } else {
      0.0
    }
    out.push({ station, offset: on_path(point, station) - p0, turn, })
  }
  out
}
