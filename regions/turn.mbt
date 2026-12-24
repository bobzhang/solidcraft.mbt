// `crates/sketch/src/profiles.rs`: which piece a loop takes at a corner.

///|
/// Whether two pieces leaving one corner `angle` radians apart, with curvatures `dk`
/// apart and the shorter `reach` mm long, leave it the same way, so that curvature
/// orders them: their tangents are within `TANGENT_ANGLE_TOL`, or the bend crosses
/// them back within `TANGENT_JOIN_TOL` of the corner and within both pieces. An end
/// joined that far along a tangent tilts an arc's tangent by about that over its
/// radius (7e-6 rad for 1e-4 mm on a radius of 15).
fn leave_same_way(angle : Double, dk : Double, reach : Double) -> Bool {
  angle.abs() <=
  TANGENT_ANGLE_TOL.fmax(dk.abs() * reach.fclamp(0.0, TANGENT_JOIN_TOL) * 0.5)
}

///|
/// A piece's chord, the length `leave_same_way` gives the bend to cross back within.
fn chord(s : @values.Seg2) -> Double {
  s.start().dist(s.end())
}

///|
/// Signed curvature at the start of a segment (left turns positive).
fn curvature(s : @values.Seg2) -> Double {
  match s {
    Line(..) => 0.0
    Arc(radius~, sweep~, ..) => signum(sweep) / radius.fmax(1.0e-12)
    Cubic(..) | Conic(..) | Bezier(_) => {
      let h = 1.0e-5
      let d1 = s.derivative(0.0)
      let d2 = (s.derivative(h) - d1).over(h)
      d1.cross(d2) / @det.powi(d1.len(), 3).fmax(1.0e-300)
    }
  }
}

///|
/// The piece a loop takes at a corner: of the pieces `leaving` it (each with its
/// tag), the first clockwise turn from the way back, `back` (the angle of the
/// arriving piece's end tangent run back), the arriving piece bending `kt` run back
/// and `reach` long. Directions are compared a short way along each piece (curvature
/// decides between equal tangents, e.g. a line tangent to an arc, or an arc leaving
/// back along the arriving line). Tangents that `leave_same_way` are equal: a solved
/// tangency leaves them that far apart either way, and the turn the round-off picked
/// lost every region at a corner where two arcs leave along one line. Of equal turns
/// the first in `leaving` is taken.
fn first_turn(
  back : Double,
  kt : Double,
  reach : Double,
  leaving : Array[(@values.Seg2, Int32)],
) -> Int32? {
  // (clockwise turn from the way back, curvature, chord, tag)
  let turns = leaving.map(piece => {
    let (os, o) = piece
    let k = curvature(os)
    let length = chord(os)
    let raw = rem_euclid(back - os.start_tangent().angle(), TAU)
    // Leaving along the way back: just clockwise of it when it bends away to the
    // right of it, a whole turn round otherwise.
    let turn = if leave_same_way(
        raw.fmin(TAU - raw),
        kt - k,
        reach.fmin(length),
      ) {
      if kt - k > 1.0e-12 {
        0.0
      } else {
        TAU
      }
    } else {
      raw
    }
    (turn, k, length, o)
  })
  // Of the first turns, the one bending most to the left comes first; between equal
  // bends (two lines) the tangents decide.
  guard turns is [head, .. rest] else { return None }
  let mut first = head
  for t in rest {
    if total_cmp(t.0, first.0) < 0 {
      first = t
    }
  }
  let mut best : (Double, Double, Double, Int32)? = None
  for t in turns {
    if !leave_same_way(t.0 - first.0, t.1 - first.1, t.2.fmin(first.2)) {
      continue
    }
    let sooner = match best {
      None => true
      Some(b) => {
        let bend = total_cmp(b.1, t.1)
        bend < 0 || (bend == 0 && total_cmp(t.0, b.0) < 0)
      }
    }
    if sooner {
      best = Some(t)
    }
  }
  best.map(t => t.3)
}
