// The outlines as profiles: the whole of one, the space between two teeth, what a cutter leaves
// at its end, and the sections of chamfers. Ported from
// `crates/feature-shaft-spline/src/{outline, section}.rs`.

///|
/// Where the segments of a piece of an outline are in its loop.
#derive(Eq, Debug)
pub struct LoopPiece {
  /// An arc of the largest circle.
  top : Bool
  role : Role
  /// The angle of the middle of a top, else 0.
  middle : Double
  /// The angle at which a curve starts on the largest circle.
  corner : Double?
  first : Int32
  count : Int32
}

///|
/// An outline as a closed loop of a profile. `joints` are the points where two segments of one
/// curve meet: a wall swept from them is one face.
#derive(Eq, Debug)
pub struct OutlineLoop {
  segs : Array[@values.Seg2]
  joints : Array[@values.Vec2]
  pieces : Array[LoopPiece]
}

///|
/// The number of the tooth whose top is nearest the angle `at`, tooth 0 at `zero`.
pub fn tooth_at(teeth : Int32, zero : Double, at : Double) -> Int32 {
  if teeth <= 0 {
    return 0
  }
  let count = teeth.to_double()
  let k = round_away((at - zero) / (TAU / count))
  let rest = k % count
  let k = if rest < 0.0 { rest + count } else { rest }
  if is_finite(k) {
    @cmp.minimum(k.to_int(), teeth - 1)
  } else {
    0
  }
}

///|
/// The nearest whole number, halves away from zero.
fn round_away(x : Double) -> Double {
  let whole = x.trunc()
  if (x - whole).abs() >= 0.5 {
    whole + signum(x)
  } else {
    whole
  }
}

///|
fn segment_of(points : Array[Point]) -> @values.Seg2 raise Failure {
  match points {
    [a, b] => Line(a~, b~)
    [a, apex, b] => Conic(a~, apex~, b~, w=1.0)
    [p0, p1, p2, p3] => Cubic(p0~, p1~, p2~, p3~)
    _ => {
      if points.length() < 5 || points.length() > 10 {
        raise Refused(NotAProfile(NotASpline))
      }
      Bezier(points)
    }
  }
}

///|
/// Adds the segments of a piece, and the joints within it.
fn add_segments(
  piece : Piece,
  segs : Array[@values.Seg2],
  joints : Array[Point],
) -> Unit raise Failure {
  match piece {
    Line(from~, to~, ..) =>
      if distance(from, to) > 1.0e-12 * (1.0 + from.x.abs() + from.y.abs()) {
        segs.push(Line(a=from, b=to))
      }
    Arc(centre~, radius~, start~, sweep~, ..) =>
      if radius > 1.0e-9 && sweep.abs() > 1.0e-12 {
        segs.push(Arc(center=centre, radius~, start~, sweep~))
      }
    Spline(degree~, knots~, control~, ..) => {
      let pieces = spline_pieces(degree, knots, control) catch {
        Invalid(why) => raise Refused(NotAProfile(why))
        e => raise e
      }
      for k, points in pieces {
        if k > 0 {
          joints.push(points[0])
        }
        segs.push(segment_of(points))
      }
    }
    Curve(..) => raise Refused(NotFitted)
  }
}

///|
fn turned_segment(seg : @values.Seg2, s : Double, c : Double) -> @values.Seg2 {
  let t = (p : Point) => pt(p.x * c - p.y * s, p.x * s + p.y * c)
  match seg {
    Line(a~, b~) => Line(a=t(a), b=t(b))
    Arc(center~, radius~, start~, sweep~) =>
      Arc(center=t(center), radius~, start=start + @det.atan2(s, c), sweep~)
    Cubic(p0~, p1~, p2~, p3~) => Cubic(p0=t(p0), p1=t(p1), p2=t(p2), p3=t(p3))
    Conic(a~, apex~, b~, w~) => Conic(a=t(a), apex=t(apex), b=t(b), w~)
    Bezier(points) => Bezier(points.map(t))
  }
}

///|
/// The first point of a free-form segment.
fn curve_start(seg : @values.Seg2) -> Point? {
  match seg {
    Cubic(p0~, ..) => Some(p0)
    Conic(a~, ..) => Some(a)
    Bezier(points) => points.get(0)
    _ => None
  }
}

///|
/// The last point of a free-form segment.
fn curve_end(seg : @values.Seg2) -> Point? {
  match seg {
    Cubic(p3~, ..) => Some(p3)
    Conic(b~, ..) => Some(b)
    Bezier(points) => points.last()
    _ => None
  }
}

///|
/// Whether one segment carries on the curve of another, for joints of a loop.
pub fn one_curve(
  joints : Array[@values.Vec2],
) -> (@values.Seg2, @values.Seg2) -> Bool {
  let key = (p : Point) => {
    (p.x.reinterpret_as_uint64(), p.y.reinterpret_as_uint64())
  }
  let met = Set::from_iter(joints.iter().map(key))
  (a, b) => {
    curve_end(a) is Some(p) &&
    curve_start(b) is Some(q) &&
    p == q &&
    met.contains(key(q))
  }
}

///|
fn on_axis(centre : Point, top : Double) -> Bool {
  radius_of(centre) <= 1.0e-9 * (1.0 + top)
}

///|
/// The whole outline, turned by `turn` (rad).
pub fn Outline::as_loop(
  self : Outline,
  turn : Double,
) -> OutlineLoop raise Failure {
  let top = self.radii.1
  let near_top = (r : Double) => (r - top).abs() <= 1.0e-6 * (1.0 + top)
  let template : Array[@values.Seg2] = []
  let points = []
  let one : Array[LoopPiece] = []
  for piece in self.tooth {
    let first = template.length()
    let arc = match piece {
      Arc(centre~, radius~, start~, sweep~, ..) if on_axis(centre, top) &&
        near_top(radius) &&
        sweep.abs() > 1.0e-12 => Some(start + sweep / 2.0)
      _ => None
    }
    add_segments(piece, template, points)
    let corner = match template.get(first).bind(curve_start) {
      Some(p) if near_top(radius_of(p)) => Some(angle_of(p))
      _ => None
    }
    one.push({
      top: arc is Some(_),
      role: piece.role(),
      middle: arc.unwrap_or(0.0),
      corner,
      first,
      count: template.length() - first,
    })
  }
  let segs = []
  let joints = []
  let pieces : Array[LoopPiece] = []
  for k in 0..<self.teeth {
    let by = turn + self.pitch_angle() * k.to_double()
    let (s, c) = @det.sin_cos(by)
    let start = segs.length()
    for seg in template {
      segs.push(turned_segment(seg, s, c))
    }
    for p in one {
      pieces.push({
        ..p,
        middle: p.middle + by,
        corner: p.corner.map(at => at + by),
        first: start + p.first,
      })
    }
    for q in points {
      joints.push(pt(q.x * c - q.y * s, q.x * s + q.y * c))
    }
  }
  { segs, joints, pieces, }
}

///|
fn role_word(role : Role) -> String {
  match role {
    Flank => "flank"
    Fillet => "fillet"
    Tip => "tip"
    Root => "root"
  }
}

///|
/// What the pieces of the floor of a space are called in its order: `flank:0`, `root`, `flank:1`.
fn floor_names(floor : Array[Role]) -> Array[String] {
  let met : Map[String, Int32] = Map([])
  floor.map(role => {
    let word = role_word(role)
    let nth = met.get_or_default(word, 0)
    met[word] = nth + 1
    if floor.iter().filter(r => r == role).count() > 1 {
      "\{word}:\{nth}"
    } else {
      word
    }
  })
}

///|
fn span_name(name : String, span : Int32) -> String {
  if span == 0 {
    name
  } else {
    "\{name}.\{span}"
  }
}

///|
/// The name of the face each segment of the loop is swept into: `tip3`, `space3:flank:1`,
/// `space3:root`; `between` is what the space between two tops is called.
pub fn OutlineLoop::names(
  self : OutlineLoop,
  between : String,
  teeth : Int32,
  zero : Double,
) -> Array[String] {
  let pieces = self.pieces
  let count = pieces.length()
  let named = Array::make(count, "")
  let tooth = (at : Double) => tooth_at(teeth, zero, at)
  // Where each run of pieces starts, and the tooth it follows.
  let starts : Array[(Int32, Int32, Bool)] = []
  for i, p in pieces {
    if p.top {
      named[i] = "\{role_word(p.role)}\{tooth(p.middle)}"
      starts.push((i, tooth(p.middle), true))
    }
  }
  if starts.is_empty() {
    for i, p in pieces {
      if p.corner is Some(at) {
        starts.push((i, tooth(at), false))
      }
    }
  }
  let runs : Array[(Int32, Array[Int32])] = if starts.is_empty() {
    [(0, Array::makei(count, i => i))]
  } else {
    starts.mapi((t, run) => {
      let (from, k, after_top) = run
      let to = match starts.get(t + 1) {
        Some(next) => next.0
        None => starts[0].0 + count
      }
      let own = []
      for i in (if after_top { from + 1 } else { from })..<to {
        own.push(i % count)
      }
      (k, own)
    })
  }
  for run in runs {
    let (k, own) = run
    let own = own.rev()
    for i, name in floor_names(own.map(i => pieces[i].role)) {
      named[own[i]] = "\{between}\{k}:\{name}"
    }
  }
  let met : Map[String, Int32] = Map([])
  for i, name in named {
    match met.get(name) {
      Some(n) => {
        met[name] = n + 1
        named[i] = "\{name}:\{n}"
      }
      None => met[name] = 1
    }
  }
  let names = Array::make(self.segs.length(), "")
  for i, p in pieces {
    for span in 0..<p.count {
      names[p.first + span] = span_name(named[i], span)
    }
  }
  names
}

///|
/// The space after a tooth: its floor from the corner of the tooth after it to that of the tooth
/// before.
#derive(Eq, Debug)
pub struct SpaceSection {
  floor : Array[Piece]
  /// The corner of the tooth after the space, and of the one before.
  after : @values.Vec2
  before : @values.Vec2
  /// The tops on either side are arcs, and the spaces don't touch.
  apart : Bool
}

///|
/// The radius, the start and the sweep of a piece on the largest circle.
fn top_arc(piece : Piece, top : Double) -> (Double, Double, Double)? {
  match piece {
    Arc(centre~, radius~, start~, sweep~, ..) if on_axis(centre, top) &&
      (radius - top).abs() <= 1.0e-6 * (1.0 + top) &&
      sweep > 1.0e-12 => Some((radius, start, sweep))
    _ => None
  }
}

///|
fn reversed_piece(piece : Piece) -> Piece {
  match piece {
    Arc(centre~, radius~, start~, sweep~, role~) =>
      Arc(centre~, radius~, start=start + sweep, sweep=-sweep, role~)
    Line(from~, to~, role~) => Line(from=to, to=from, role~)
    Curve(points~, role~) => Curve(points=points.rev(), role~)
    Spline(degree~, knots~, control~, role~) => {
      let ends = knots[0] + knots[knots.length() - 1]
      Spline(
        degree~,
        knots=knots.rev().map(k => ends - k),
        control=control.rev(),
        role~,
      )
    }
  }
}

///|
/// The space after the tooth whose top is nearest the angle `tooth` (rad).
pub fn Outline::space_after(
  self : Outline,
  tooth : Double,
  out_to : Double,
) -> SpaceSection raise Failure {
  let top = self.radii.1
  if !is_finite(tooth) {
    raise Invalid(ToothAngleNotANumber)
  }
  let top = in_range("largest radius", top, 0.0, MAX_LENGTH)
  ignore(in_range("radius", out_to, top, MAX_LENGTH))
  let count = self.tooth.length()
  let total = count * self.teeth
  let piece_at = (k : Int32) => {
    turned_piece(
      self.tooth[k % count],
      self.pitch_angle() * (k / count).to_double(),
    )
  }
  let off = (angle : Double) => {
    (tooth + wrapped(angle - tooth + PI) - PI - tooth).abs()
  }
  let nearest = (angle : (Piece) -> Double?) => {
    let mut best : (Int32, Double)? = None
    for k in 0..<total {
      if angle(piece_at(k)) is Some(a) {
        let far = off(a)
        if !(best is Some((_, least)) && !(far < least)) {
          best = Some((k, far))
        }
      }
    }
    best.map(b => b.0)
  }
  let corner = (p : Point) => (radius_of(p) - top).abs() <= 1.0e-6 * (1.0 + top)
  let first = nearest(p => top_arc(p, top).map(arc => arc.1 + arc.2 / 2.0))
  let between = []
  if first is Some(first) {
    let mut k = first
    while k + 1 < first + total && top_arc(piece_at(k + 1), top) is Some(_) {
      k += 1
    }
    k += 1
    let last = k + total
    while top_arc(piece_at(k), top) is None {
      between.push(piece_at(k))
      k += 1
      if k >= last {
        raise Invalid(NoTopNearAngle)
      }
    }
  } else {
    guard nearest(p => {
        match p.start() {
          Some(p) if corner(p) => Some(angle_of(p))
          _ => None
        }
      })
      is Some(first) else {
      raise Invalid(NoTopNearAngle)
    }
    let mut k = first
    while true {
      if k >= first + total {
        raise Invalid(NoTopNearAngle)
      }
      let piece = piece_at(k)
      between.push(piece)
      k += 1
      if piece.end() is Some(p) && corner(p) {
        break
      }
    }
  }
  let floor = between.rev().map(reversed_piece)
  guard floor.get(0).bind(p => p.start()) is Some(after) &&
    floor.last().bind(p => p.end()) is Some(before) else {
    raise Invalid(TopsMeet)
  }
  { floor, after, before, apart: first is Some(_), }
}

///|
/// The widest space one section of a cutter reaches round (rad).
const MOST_SPACE : Double = 2.9670597283903604

///|
/// The names of the segments of a space's floor, by how many each piece is.
fn SpaceSection::floor_names(
  self : SpaceSection,
  spans : Array[Int32],
) -> Array[String] {
  let names = []
  for i, name in floor_names(self.floor.map(p => p.role())) {
    for span in 0..<spans[i] {
      names.push(span_name(name, span))
    }
  }
  names.append(["wall:1", "top", "wall:0"])
  names
}

///|
fn SpaceSection::floor_segments(
  self : SpaceSection,
) -> (Array[@values.Seg2], Array[Int32], Array[Point]) raise Failure {
  let segs = []
  let joints = []
  let spans = []
  for piece in self.floor {
    let before = segs.length()
    add_segments(piece, segs, joints)
    spans.push(segs.length() - before)
  }
  (segs, spans, joints)
}

///|
/// The angle of the corner before the space, and how wide the space is.
fn SpaceSection::width(self : SpaceSection) -> (Double, Double) raise Failure {
  let from = angle_of(self.before)
  let wide = wrapped(angle_of(self.after) - from)
  if !(is_finite(from) && is_finite(wide)) {
    raise Invalid(OutlineNotFinite)
  }
  if !(wide > 0.0) {
    raise Invalid(TopsMeet)
  }
  (from, wide)
}

///|
/// A section of a tool in the plane across the shaft, with the name of each segment's face.
#derive(Eq, Debug)
pub struct ToolSection {
  segs : Array[@values.Seg2]
  joints : Array[@values.Vec2]
  names : Array[String]
}

///|
/// The section of a tool with the space's floor and straight walls, and how it is turned out of
/// the shaft at the end of the space.
#derive(Eq, Debug)
pub struct CutterSection {
  section : ToolSection
  /// The angle of the middle of the space.
  middle : Double
  /// The two corners as they lie with the middle on the x axis.
  from : @values.Vec2
  to : @values.Vec2
  /// The axis of the cutter.
  axis_at : @values.Vec2
  axis_dir : @values.Vec2
}

///|
/// What a cutter of this radius takes out of the space where it leaves the shaft, or `None` where
/// the space is too wide for one.
pub fn SpaceSection::cutter(
  self : SpaceSection,
  root : Double,
  radius : Double,
  out_to : Double,
) -> CutterSection? raise Failure {
  let (from, wide) = self.width()
  if wide >= MOST_SPACE {
    return None
  }
  let middle = from + 0.5 * wide
  let (s, c) = @det.sin_cos(middle)
  let (segs, spans, joints) = self.floor_segments()
  let up = (p : Point) => {
    let rise = out_to - (p.x * c + p.y * s)
    pt(p.x + rise * c, p.y + rise * s)
  }
  let (before, after) = (up(self.before), up(self.after))
  segs.append([
    Line(a=self.before, b=before),
    Line(a=before, b=after),
    Line(a=after, b=self.after),
  ])
  let flat = (p : Point) => pt(p.x * c + p.y * s, p.y * c - p.x * s)
  Some({
    section: { segs, joints, names: self.floor_names(spans), },
    middle,
    from: flat(self.before),
    to: flat(self.after),
    axis_at: pt((root + radius) * c, (root + radius) * s),
    axis_dir: pt(-s, c),
  })
}

///|
/// The whole space out to a circle, however wide.
pub fn SpaceSection::region(
  self : SpaceSection,
  out_to : Double,
) -> ToolSection raise Failure {
  let (from, wide) = self.width()
  let corner = larger(length_of(self.before), length_of(self.after))
  if !(out_to > corner && out_to <= MAX_LENGTH) {
    raise OutOfRange(
      what="radius",
      value=out_to,
      above=corner,
      up_to=MAX_LENGTH,
    )
  }
  let (segs, spans, joints) = self.floor_segments()
  let (s0, c0) = @det.sin_cos(from)
  let (s1, c1) = @det.sin_cos(from + wide)
  segs.append([
    Line(a=self.before, b=pt(out_to * c0, out_to * s0)),
    Arc(center=pt(0.0, 0.0), radius=out_to, start=from, sweep=wide),
    Line(a=pt(out_to * c1, out_to * s1), b=self.after),
  ])
  { segs, joints, names: self.floor_names(spans), }
}

///|
fn length_of(p : Point) -> Double {
  (p.x * p.x + p.y * p.y).sqrt()
}

///|
/// A chamfer on the end of a round face of `radius`, `past` beyond the face's end, and the radius
/// of the step it stops at.
#derive(Eq, Debug)
pub(all) struct EndChamfer {
  radius : Double
  radial : Double
  axial : Double
  past : Double
  flush : Double?
}

///|
/// The section of the tool of a chamfer: across the axis and along it into the face. `slope` is
/// which of its sides is the chamfer.
#derive(Eq, Debug)
pub struct ChamferSection {
  points : Array[@values.Vec2]
  slope : Int32
}

///|
/// `None` where there is no such section clear of the axis.
pub fn EndChamfer::section(
  self : EndChamfer,
  margin : Double,
  outside~ : Bool,
) -> ChamferSection? {
  let c = self
  if ![c.radial, c.axial, c.past, c.radius, margin].iter().all(is_finite) ||
    !(c.radial > 0.0 && c.axial > 0.0 && c.radius > 0.0) {
    return None
  }
  let more = margin / smaller(c.radial, c.axial)
  let sign = if outside { 1.0 } else { -1.0 }
  let on_end = pt(c.radius - sign * c.radial, -c.past)
  let on_face = pt(c.radius, -c.past + c.axial)
  let along = on_face - on_end
  let top = on_face + along.scale(more)
  let low = if c.flush is Some(_) { on_end } else { on_end - along.scale(more) }
  let corner = pt(top.x, low.y)
  let stop = match c.flush {
    Some(neck) if (if outside { neck > low.x } else { neck < low.x }) => c.flush
    _ => None
  }
  let (points, slope) = match (stop, outside) {
    (None, true) => ([low, corner, top], 2)
    (None, false) => ([corner, low, top], 1)
    (Some(neck), true) => {
      if neck >= c.radius {
        return None
      }
      let rise = c.axial * (neck - low.x) / c.radial
      ([pt(neck, low.y), corner, top, pt(neck, low.y + rise)], 2)
    }
    (Some(neck), false) => {
      if neck <= c.radius {
        return None
      }
      let rise = c.axial * (low.x - neck) / c.radial
      ([corner, pt(neck, low.y), pt(neck, low.y + rise), top], 2)
    }
  }
  if !points.iter().all(p => p.is_finite() && p.x > 0.0) {
    return None
  }
  Some({ points, slope, })
}
