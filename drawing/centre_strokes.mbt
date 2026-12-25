// Ported from crates/feature-drawing/src/drawing_centre_mark.rs, solidcore's
// cad-geom/src/circle_points.rs and the strokes of crates/engine/src/drawing_scene_marks.rs: the
// lines of centre marks, centre lines and pitch circles on paper.

///|
/// How far a centre mark reaches past its circle on paper, unless it says otherwise.
pub const CENTRE_MARK_OVERSHOOT_MM : Double = 2.0

///|
fn centre_refused(why : String) -> DrawingError {
  Invalid("centre mark: \{why}")
}

///|
fn check_overshoots(over : Array[Double]) -> Unit raise DrawingError {
  if !over.all(o => finite(o) && o >= 0.0 && o <= MAX_SIDE_MM) {
    raise centre_refused(
      "the paper overshoot must be finite and between zero and the maximum sheet side",
    )
  }
}

///|
/// The two strokes of a mark through `centre`: from its -x to its +x end and from its -y to its +y
/// end, each arm `over` (+x, +y, -x, -y) past the rim, which lies `radii` away along the sheet.
fn centre_cross(
  centre : Vec2,
  radii : (Double, Double),
  over : Array[Double],
) -> Array[Seg2] raise DrawingError {
  if !centre.is_finite() {
    raise centre_refused("the centre must be finite")
  }
  let (rx, ry) = radii
  if !(finite(rx) && rx > 0.0 && finite(ry) && ry > 0.0) {
    raise centre_refused("the paper radius must be finite and above zero")
  }
  check_overshoots(over)
  let arms = [rx + over[0], ry + over[1], rx + over[2], ry + over[3]]
  let ends = [
    centre - vec2(arms[2], 0.0),
    centre + vec2(arms[0], 0.0),
    centre - vec2(0.0, arms[3]),
    centre + vec2(0.0, arms[1]),
  ]
  if !gap_point(centre) ||
    !arms.all(arm => finite(arm) && arm > GAP_EPS) ||
    !ends.all(gap_point) {
    raise centre_refused(
      "the mark must have length and fit within the paper scene's coordinate limit",
    )
  }
  [Line(a=ends[0], b=ends[1]), Line(a=ends[2], b=ends[3])]
}

///|
/// The line from `a` to `b`, `over` past each of them.
fn centre_line(
  a : Vec2,
  b : Vec2,
  over : (Double, Double),
) -> Seg2 raise DrawingError {
  if !a.is_finite() || !b.is_finite() {
    raise centre_refused("the endpoints must be finite")
  }
  check_overshoots([over.0, over.1])
  let d = b - a
  let length = d.len()
  if !finite(length) || length <= GAP_EPS {
    raise centre_refused("the endpoints must be distinct")
  }
  let start = a - d.scale(over.0 / length)
  let end = b + d.scale(over.1 / length)
  let fits = (p : Vec2) => {
    p.is_finite() &&
    p.x.abs() <= MAX_COORDINATE_MM &&
    p.y.abs() <= MAX_COORDINATE_MM
  }
  if !fits(start) || !fits(end) {
    raise centre_refused(
      "the line must fit within the paper scene's coordinate limit",
    )
  }
  Line(a=start, b=end)
}

///|
/// A pitch circle's two halves, split a quarter turn from its first hole, and the line straight out
/// through each hole, `over` past its rim.
fn pitch_circle(
  centre : Vec2,
  radius : Double,
  holes : Array[(Vec2, Double)],
  over : Double,
) -> (Array[Seg2], Array[Seg2]) raise DrawingError {
  if !centre.is_finite() {
    raise centre_refused("the centre must be finite")
  }
  if !finite(radius) ||
    radius <= 0.0 ||
    centre.x.abs() + radius > MAX_COORDINATE_MM ||
    centre.y.abs() + radius > MAX_COORDINATE_MM {
    raise centre_refused(
      "the paper radius must be above zero and the circle within the paper scene's coordinate limit",
    )
  }
  let radial = (hole : (Vec2, Double)) => {
    let (at, half) = hole
    if !finite(half) || half <= 0.0 {
      raise centre_refused(
        "a hole's paper radius must be finite and above zero",
      )
    }
    let out = at - centre
    let len = out.len()
    if !(at.is_finite() && finite(len) && len > 0.0) {
      raise centre_refused(
        "a hole must be finite and away from the circle's centre",
      )
    }
    let unit = out.scale(1.0 / len)
    let reach = unit.scale(half)
    (at - reach, at + reach, unit.angle())
  }
  guard holes is [first, ..] else {
    raise centre_refused("a pitch circle needs at least one hole")
  }
  let (_, _, at_first) = radial(first)
  let halves = [at_first - PI / 2.0, at_first + PI / 2.0].map(start => {
    Seg2::Arc(center=centre, radius~, start~, sweep=PI)
  })
  let lines = []
  for hole in holes {
    let (a, b, _) = radial(hole)
    lines.push(centre_line(a, b, (over, over)))
  }
  (halves, lines)
}

///|
/// The dashes of a centre line `length` long in lines of `group`, a long dash at its middle: on
/// ISO sheets the dash and dot of ISO 128, else a long and a short dash.
fn centre_dashes(length : Double, group : LineGroup, iso : Bool) -> Dashes {
  let d = group.narrow()
  if iso {
    return chain_line(d, length)
  }
  let lengths = [20.0 * d, 3.0 * d, d, 3.0 * d]
  centred_dashes(lengths, length)
}

///|
fn centre_stroke(seg : Seg2, group : LineGroup, iso : Bool) -> Item {
  let length = match seg {
    Arc(radius~, sweep~, ..) => radius * sweep
    _ => (seg.end() - seg.start()).len()
  }
  Stroke(
    path=[seg],
    closed=false,
    width=group.narrow(),
    pattern=Some(centre_dashes(length, group, iso)),
  )
}
