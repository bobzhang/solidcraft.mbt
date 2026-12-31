// A shaft and its hub together, how far the hub turns before it touches, and the master spline
// that lets it on in one position only. Ported from `crates/feature-shaft-spline/src/{straight,
// master_spline}.rs`.

///|
/// The outlines of a shaft and its hub, both around one axis.
#derive(Eq, Debug)
pub struct Pair {
  shaft : Outline
  hub : Outline
}

///|
pub fn External::pair(
  self : External,
  fit : InvoluteFit,
  tolerance : Double,
) -> Pair raise Failure {
  let hub = self.hub(fit)
  { shaft: self.outline(tolerance), hub: hub.outline(tolerance), }
}

///|
fn Profile::pair(
  self : Profile,
  hub : Profile,
  tolerance : Double,
) -> Pair raise Failure {
  { shaft: self.outline(tolerance), hub: hub.outline(tolerance), }
}

///|
/// How far the hub turns from the middle of its play until it touches (rad).
fn Profile::play(self : Profile, hub : Profile) -> Double raise Failure {
  let pair = self.pair(hub, 1.0e-3 * (1.0 + self.outer))
  let fixed = pieces_near(pair.shaft)
  let turning = pieces_near(pair.hub)
  let cycle = TAU / self.teeth.to_double()
  guard first_touch(fixed, turning, smaller(cycle.abs(), TAU)) is Some(turn) else {
    raise Invalid(TurnsFreely)
  }
  turn
}

///|
pub fn StraightTeeth::pair(
  self : StraightTeeth,
  fit : StraightFit,
  tolerance : Double,
) -> Pair raise Failure {
  let profile = self.profile()
  profile.pair(profile.hub_for(fit), tolerance)
}

///|
pub fn StraightTeeth::turning_play(
  self : StraightTeeth,
  fit : StraightFit,
) -> Double raise Failure {
  let profile = self.profile()
  profile.play(profile.hub_for(fit))
}

///|
pub fn Serration::pair(
  self : Serration,
  fit : StraightFit,
  tolerance : Double,
) -> Pair raise Failure {
  let profile = self.profile()
  profile.pair(profile.hub_for(fit), tolerance)
}

///|
pub fn Serration::turning_play(
  self : Serration,
  fit : StraightFit,
) -> Double raise Failure {
  let profile = self.profile()
  profile.play(profile.hub_for(fit))
}

///|
/// The tooth at the x axis and those next to it.
fn pieces_near(outline : Outline) -> Array[Piece] {
  let turns = if outline.teeth < 5 {
    Array::makei(outline.teeth, i => i)
  } else {
    [-2, -1, 0, 1, 2]
  }
  let pitch = outline.pitch_angle()
  let out = []
  for k in turns {
    for piece in outline.tooth {
      out.push(turned_piece(piece, pitch * k.to_double()))
    }
  }
  out
}

///|
fn turned_piece(piece : Piece, angle : Double) -> Piece {
  match piece {
    Arc(centre~, radius~, start~, sweep~, role~) =>
      Arc(
        centre=rotated(centre, angle),
        radius~,
        start=start + angle,
        sweep~,
        role~,
      )
    Line(from~, to~, role~) =>
      Line(from=rotated(from, angle), to=rotated(to, angle), role~)
    Curve(points~, role~) =>
      Curve(points=points.map(p => rotated(p, angle)), role~)
    Spline(degree~, knots~, control~, role~) =>
      Spline(
        degree~,
        knots~,
        control=control.map(p => rotated(p, angle)),
        role~,
      )
  }
}

///|
/// Whether a point on the line or the circle of a piece is on the piece.
fn within_piece(piece : Piece, q : Point, within : Double) -> Bool {
  match piece {
    Line(from~, to~, ..) => {
      let along = to - from
      let long = radius_of(along)
      if !(long > 0.0) {
        return radius_of(q - from) <= within
      }
      let t = dot(q - from, along) / long
      t >= -within && t <= long + within
    }
    Arc(centre~, radius~, start~, sweep~, ..) => {
      if !(radius > within) {
        return radius_of(q - centre) <= radius + within
      }
      let slack = within / radius
      let into = wrapped((angle_of(q - centre) - start) * signum(sweep))
      into <= sweep.abs() + slack || into >= TAU - slack
    }
    _ => false
  }
}

///|
fn turns_to(
  p : Point,
  sense : Double,
  towards : Double,
  ratio : Double,
) -> Array[Double] {
  if !(ratio.abs() <= 1.0 + 1.0e-12) {
    return []
  }
  let half = @det.acos(clamped(ratio, -1.0, 1.0))
  let from = angle_of(p)
  [half, -half].map(x => {
    let turn = wrapped(sense * (towards + x - from))
    if turn > TAU - 1.0e-12 {
      0.0
    } else {
      turn
    }
  })
}

///|
/// The turns that bring `p` onto the line `offset` along `normal`.
fn onto_line(
  p : Point,
  sense : Double,
  normal : Point,
  offset : Double,
) -> Array[Double] {
  let r = radius_of(p)
  if !(r > 0.0) {
    return []
  }
  turns_to(p, sense, angle_of(normal), offset / r)
}

///|
/// The turns that bring `p` onto a circle.
fn onto_circle(
  p : Point,
  sense : Double,
  centre : Point,
  radius : Double,
) -> Array[Double] {
  let (r, c) = (radius_of(p), radius_of(centre))
  if !(r > 0.0 && c > 1.0e-12 * (1.0 + r)) {
    return []
  }
  turns_to(
    p,
    sense,
    angle_of(centre),
    (r * r + c * c - radius * radius) / (2.0 * r * c),
  )
}

///|
/// The unit normal of a line and how far along it the line lies.
fn line_of(from : Point, to : Point) -> (Point, Double)? {
  let along = to - from
  let long = radius_of(along)
  if !(long > 0.0) {
    return None
  }
  let normal = pt(along.y / long, -along.x / long)
  Some((normal, dot(normal, from)))
}

///|
/// The first turn of the one set of lines and arcs at which it touches the other.
fn first_touch(
  fixed : Array[Piece],
  turning : Array[Piece],
  limit : Double,
) -> Double? {
  let corners = (pieces : Array[Piece]) => {
    let out : Array[Point] = []
    for piece in pieces {
      if piece.start() is Some(p) {
        out.push(p)
      }
      if piece.end() is Some(p) {
        out.push(p)
      }
    }
    out
  }
  let fixed_corners = corners(fixed)
  let turning_corners = corners(turning)
  let mut size = 1.0
  for p in fixed_corners {
    size = larger(size, radius_of(p))
  }
  for p in turning_corners {
    size = larger(size, radius_of(p))
  }
  let within = 1.0e-9 * size
  let mut best : Double? = None
  let keep = (turn : Double) => {
    if turn <= limit && !(best is Some(b) && !(turn < b)) {
      best = Some(turn)
    }
  }
  for set in [(turning_corners, fixed, 1.0), (fixed_corners, turning, -1.0)] {
    let (corners, pieces, sense) = set
    for corner in corners {
      for piece in pieces {
        let turns = match piece {
          Line(from~, to~, ..) =>
            match line_of(from, to) {
              Some((n, k)) => onto_line(corner, sense, n, k)
              None => []
            }
          Arc(centre~, radius~, ..) =>
            onto_circle(corner, sense, centre, radius)
          _ => []
        }
        for turn in turns {
          if within_piece(piece, rotated(corner, sense * turn), within) {
            keep(turn)
          }
        }
      }
    }
  }
  for round in turning {
    guard round is Arc(centre=ct, radius=e, ..) else { continue }
    if !(radius_of(ct) > within && e > 0.0) {
      continue
    }
    for piece in fixed {
      match piece {
        Line(from~, to~, ..) => {
          guard line_of(from, to) is Some((n, k)) else { continue }
          for level in [k + e, k - e] {
            for turn in onto_line(ct, 1.0, n, level) {
              let at = rotated(ct, turn)
              let q = at - n.scale(dot(n, at) - k)
              if within_piece(piece, q, within) &&
                within_piece(round, rotated(q, -turn), within) {
                keep(turn)
              }
            }
          }
        }
        Arc(centre=cf, radius=d, ..) =>
          for case in [(d + e, true), ((d - e).abs(), d > e)] {
            let (reach, outward) = case
            if !(reach > 0.0) {
              continue
            }
            for turn in onto_circle(ct, 1.0, cf, reach) {
              let at = rotated(ct, turn)
              let apart = radius_of(at - cf)
              if !(apart > 0.0) {
                continue
              }
              let q = cf +
                (at - cf).scale(if outward { d / apart } else { -d / apart })
              if within_piece(piece, q, within) &&
                within_piece(round, rotated(q, -turn), within) {
                keep(turn)
              }
            }
          }
        _ => ()
      }
    }
  }
  for round in fixed {
    guard round is Arc(centre=cf, radius=d, ..) else { continue }
    if !(radius_of(cf) > within && d > 0.0) {
      continue
    }
    for line in turning {
      guard line is Line(from~, to~, ..) else { continue }
      guard line_of(from, to) is Some((n, k)) else { continue }
      for level in [k + d, k - d] {
        for turn in onto_line(cf, -1.0, n, level) {
          let at = rotated(cf, -turn)
          let q = at - n.scale(dot(n, at) - k)
          if within_piece(line, q, within) &&
            within_piece(round, rotated(q, turn), within) {
            keep(turn)
          }
        }
      }
    }
  }
  best
}

///|
/// What marks the one position of a hub on its shaft.
#derive(Eq, Debug)
pub(all) enum Form {
  ToothLeftOut
  /// Two teeth in one, with the space between them filled.
  WideTooth
}

///|
/// An arc around the axis.
#derive(Eq, Debug)
pub struct Span {
  radius : Double
  start : Double
  end : Double
}

///|
/// The outline turned about the axis.
pub fn Outline::turned(self : Outline, angle : Double) -> Outline raise Failure {
  if !is_finite(angle) {
    raise Invalid(AngleNotANumber)
  }
  Outline::new(
    self.teeth,
    self.tooth.map(p => turned_piece(p, angle)),
    self.tolerance,
  )
}

///|
/// The outline in one piece all around, with the tooth or the space that holds the angle `at`
/// replaced by an arc of the smallest or the largest circle.
fn Outline::with_period_replaced(
  self : Outline,
  hub : Bool,
  form : Form,
  at : Double,
) -> (Outline, Span) raise Failure {
  if self.teeth < 2 {
    raise OutOfRange(
      what="teeth",
      value=self.teeth.to_double(),
      above=1.0,
      up_to=MAX_TEETH.to_double(),
    )
  }
  if !is_finite(at) {
    raise Invalid(AngleNotANumber)
  }
  let smallest = form == ToothLeftOut
  let on = if smallest { self.radii.0 } else { self.radii.1 }
  let near = 1.0e-6 * (1.0 + on)
  let mut joint : (Int32, Point, Double)? = None
  for i, piece in self.tooth {
    if piece.start() is Some(q) {
      let r = radius_of(q)
      if (r - on).abs() <= near &&
        !(joint is Some((_, _, best)) && !((r - on).abs() < (best - on).abs())) {
        joint = Some((i, q, r))
      }
    }
  }
  guard joint is Some((first, corner, radius)) else {
    raise Invalid(if smallest { NoCornerOnSmallest } else { NoCornerOnLargest })
  }
  let pitch = self.pitch_angle()
  let period : Array[Piece] = [..self.tooth[first:]]
  for i in 0..<first {
    period.push(turned_piece(self.tooth[i], pitch))
  }
  let start = angle_of(corner)
  let holding = (wrapped(at - start) / pitch).floor()
  let left_out = if is_finite(holding) && holding > 0.0 {
    @cmp.minimum(holding.to_int(), self.teeth - 1)
  } else {
    0
  }
  let from = start + pitch * left_out.to_double()
  let arc : Span = { radius, start: from, end: from + pitch, }
  let mut role : Role = if hub == smallest { Tip } else { Root }
  for piece in period {
    if piece is Arc(centre~, radius=r, role=own, ..) &&
      radius_of(centre) < 1.0e-9 &&
      (r - radius).abs() <= 1.0e-6 * (1.0 + r) {
      role = own
      break
    }
  }
  let pieces : Array[Piece] = []
  let mut placed = 0
  for k in 0..<self.teeth {
    if k == left_out {
      placed = pieces.length()
      pieces.push(
        Arc(
          centre=@values.vec2_zero,
          radius~,
          start=arc.start,
          sweep=pitch,
          role~,
        ),
      )
    } else {
      let turn = pitch * k.to_double()
      for piece in period {
        pieces.push(turned_piece(piece, turn))
      }
    }
  }
  (Outline::new(1, run_on(pieces, placed), self.tolerance), arc)
}

///|
/// Radii no farther apart than this share are one circle.
const ON_ONE_CIRCLE : Double = 3.552713678800501e-15

///|
/// The arc at `at` made one with those before and after it on the same circle.
fn run_on(pieces : Array[Piece], at : Int32) -> Array[Piece] {
  let n = pieces.length()
  guard n >= 3 && pieces[at] is Arc(radius~, start~, sweep~, role~, ..) else {
    return pieces
  }
  let on_circle = (i : Int32) => {
    match pieces[i] {
      Arc(centre~, radius=r, start=s, sweep=w, role=other) if other == role &&
        centre.x == 0.0 &&
        centre.y == 0.0 &&
        (r - radius).abs() <= ON_ONE_CIRCLE * radius &&
        w > 0.0 => Some((centre, r, s, w))
      _ => None
    }
  }
  let before = if at == 0 { n - 1 } else { at - 1 }
  let after = if at + 1 >= n { 0 } else { at + 1 }
  let (b, a) = (on_circle(before), on_circle(after))
  let (centre, radius, from) = match (b, a) {
    (Some((centre, r, s, _)), _) => (centre, r, s)
    (None, Some((centre, r, _, _))) => (centre, r, start)
    (None, None) => return pieces
  }
  let swept = (arc : (Point, Double, Double, Double)?) => {
    match arc {
      Some((_, _, _, w)) => w
      None => 0.0
    }
  }
  let total = swept(b) + sweep + swept(a)
  if !(total < TAU) {
    return pieces
  }
  let out = []
  for i, piece in pieces {
    if i == at {
      out.push(Piece::Arc(centre~, radius~, start=from, sweep=total, role~))
    } else if (b is Some(_) && i == before) || (a is Some(_) && i == after) {
      continue
    } else {
      out.push(piece)
    }
  }
  out
}

///|
/// Which tooth is marked, and by how much the teeth turn so that the mark sits at the angle asked.
#derive(Eq, Debug)
pub struct Placement {
  tooth : Int32
  /// The middle of the mark in teeth from the first.
  middle : Double
  /// In radians.
  turn : Double
}

///|
/// The largest angle of a master spline (degrees).
const MOST_MASTER_ANGLE : Double = 360.0

///|
pub fn Placement::new(
  teeth : Int32,
  form : Form,
  angle : Double,
) -> Placement raise Failure {
  if teeth < 2 || teeth > MAX_TEETH {
    raise OutOfRange(
      what="teeth",
      value=teeth.to_double(),
      above=1.0,
      up_to=MAX_TEETH.to_double(),
    )
  }
  if !(is_finite(angle) && angle.abs() <= MOST_MASTER_ANGLE) {
    raise Invalid(MasterAngleRange)
  }
  let z = teeth.to_double()
  let half = if form == WideTooth { 0.5 } else { 0.0 }
  let near = (angle / 360.0 * z - half + 0.5).floor()
  let rest = near % z
  let tooth = @cmp.minimum(
    (if rest < 0.0 { rest + z } else { rest }).to_int(),
    teeth - 1,
  )
  let middle = near + half
  { tooth, middle, turn: radians(angle - middle * 360.0 / z), }
}

///|
/// A shaft and its hub that go together in one position only.
#derive(Eq, Debug)
pub struct MasterSpline {
  pair : Pair
  placement : Placement
  /// The angle of the middle of the mark (rad).
  middle : Double
  shaft_arc : Span
  hub_arc : Span
}

///|
/// `angle` (degrees) is where the mark sits.
pub fn Pair::with_master_spline(
  self : Pair,
  form : Form,
  angle : Double,
) -> MasterSpline raise Failure {
  let placement = Placement::new(self.shaft.teeth, form, angle)
  let half = if form == WideTooth { 0.5 } else { 0.0 }
  let at = self.shaft.pitch_angle() * (placement.tooth.to_double() + half)
  let (shaft, shaft_arc) = self.shaft.with_period_replaced(false, form, at)
  let (hub, hub_arc) = self.hub.with_period_replaced(true, form, at)
  let turn = placement.turn
  let moved = (s : Span) => Span::{
    radius: s.radius,
    start: s.start + turn,
    end: s.end + turn,
  }
  {
    pair: { shaft: shaft.turned(turn), hub: hub.turned(turn), },
    placement,
    middle: placement.middle * self.shaft.pitch_angle() + turn,
    shaft_arc: moved(shaft_arc),
    hub_arc: moved(hub_arc),
  }
}
