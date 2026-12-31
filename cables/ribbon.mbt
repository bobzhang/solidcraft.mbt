// A flat cable (a ribbon) laid along lines and arcs: which way its face looks at every point, how
// much it twists between the places where its face is held, and how each arc bends it. Ported from
// `solidcore/crates/cad-geom/src/ribbon.rs`.
//
// A ribbon bends easily over its face and hardly at all in its own plane (edgewise). Its frame is
// carried along the path without turning about it; the ribbon's roll is its face normal's angle
// from that frame about the direction of travel. Holds fix the roll, at a joint or along a whole
// arc. Between them it changes evenly with length, the shorter way round; before the first and
// after the last it stays.

///|
/// Where a ribbon's roll is held.
pub(all) enum Hold {
  /// At the start of span `span` (the number of spans: at the end). Only the part of `normal` that
  /// is square to the path counts.
  Joint(span~ : Int32, normal~ : @values.Vec3)
  /// Along a whole arc: `normal` at its middle, or flat on the bend.
  Arc(span~ : Int32, normal~ : @values.Vec3?)
}

///|
/// Why a ribbon can't be laid.
#derive(Eq, @debug.Debug)
pub(all) suberror RibbonError {
  /// No path of lines and arcs with a length each, or a hold that isn't on it.
  NoPath
  /// Nothing holds the ribbon's face.
  Unheld
  /// The normal of this hold runs along the path.
  AlongPath(Int32)
  /// This hold is where another one is that holds the face another way.
  Conflicting(Int32)
}

///|
/// How an arc bends the ribbon. `edgewise` is the most that its face normal leans from the bend's
/// plane, in radians: 0 is a bend over its face, a quarter turn one wholly in its own plane.
pub struct ArcBend {
  span : Int32
  radius : Double
  edgewise : Double
}

///|
/// The ribbon's twist from one hold to the next: by how much, in radians, right-handed about the
/// direction of travel, over which length.
pub struct Twist {
  from : Int32
  to : Int32
  angle : Double
  length : Double
}

///|
/// The ribbon at a point of the path: `width`, `normal` and `tangent` are of length 1 and
/// right-handed in this order.
pub struct Station {
  /// The length of the path up to here.
  at : Double
  point : @values.Vec3
  tangent : @values.Vec3
  normal : @values.Vec3
  width : @values.Vec3
}

///|
/// A ribbon along a path.
pub struct Lay {
  priv path : Array[@geom.PathSpan]
  /// The length of the path up to each joint, one more than spans.
  priv joints : Array[Double]
  /// The carried frame at each span's start.
  priv frames : Array[@values.Vec3]
  /// Lengths along the path with the roll there, in order.
  priv pins : Array[(Double, Double)]
  bends : Array[ArcBend]
  twists : Array[Twist]
}

///|
/// The most sections that a ribbon is divided into.
const MOST_STATIONS : Double = 1.0e6

///|
/// What is left of `a` after whole multiples of `m`, never below 0.
fn over(a : Double, m : Double) -> Double {
  let r = a % m
  if r < 0.0 {
    r + m
  } else {
    r
  }
}

///|
/// An angle as one above −π, at most π.
fn wrapped(angle : Double) -> Double {
  let a = over(angle, 2.0 * PI)
  if a > PI {
    a - 2.0 * PI
  } else {
    a
  }
}

///|
/// A normal's roll about `tangent` from `u`, unless it runs along the tangent.
fn roll_of(
  normal : @values.Vec3,
  tangent : @values.Vec3,
  u : @values.Vec3,
) -> Double? {
  let size = normal.len()
  let square = normal - tangent.scale(normal.dot(tangent))
  if !(@values.is_finite(size) && size > 0.0 && square.len() > 1.0e-9 * size) {
    return None
  }
  Some(@det.atan2(square.dot(tangent.cross(u)), square.dot(u)))
}

///|
/// The point, the direction of travel and the carried frame a fraction `f` along a span.
fn frame_at(
  span : @geom.PathSpan,
  u : @values.Vec3,
  f : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise RibbonError {
  guard span.along(f) is Some((point, tangent)) else { raise NoPath }
  let u = match span {
    Arc(axis~, angle~, ..) => {
      guard unit_way(axis) is Some(axis) else { raise NoPath }
      @geom.rotate_about(
        u,
        @values.vec3(0, 0, 0),
        axis,
        angle * most(0.0, least(f, 1.0)),
      )
    }
    _ => u
  }
  (point, tangent, u)
}

///|
/// The length up to each joint and the carried frame at each span's start: anything square to the
/// path at first, turned with each arc and carried over each joint.
fn path_frames(
  path : Array[@geom.PathSpan],
) -> (Array[Double], Array[@values.Vec3]) raise RibbonError {
  let joints = [0.0]
  let frames = []
  let mut carried : (@values.Vec3, @values.Vec3)? = None
  let mut along = 0.0
  for span in path {
    guard span is (Line(..) | Arc(..)) && span.length() is Some(length) else {
      raise NoPath
    }
    // An arc of a negative angle is run backwards: `along` tells that, its tangents don't.
    guard span.along(0.0) is Some((_, start)) &&
      span.along(1.0) is Some((_, end)) &&
      length > 0.0 &&
      @values.is_finite(length) else {
      raise NoPath
    }
    let u = match carried {
      None =>
        @geom.unit_ortho_vectors(start, None).1 catch {
          _ => raise NoPath
        }
      Some((u, before)) =>
        @geom.transport(u, before, start) catch {
          _ => raise NoPath
        }
    }
    frames.push(u)
    along += length
    joints.push(along)
    carried = Some((frame_at(span, u, 1.0).2, end))
  }
  (joints, frames)
}

///|
/// What a hold makes before the side of the flat arcs is chosen: a roll at a place, or the flat
/// roll of an arc from one place to another; with the hold's number.
priv enum Pin {
  At(Double, Double, Int32)
  Flat(Double, Double, Double, Int32)
}

///|
fn Pin::start(self : Pin) -> Double {
  match self {
    At(at, _, _) | Flat(at, _, _, _) => at
  }
}

///|
/// Lay a ribbon along lines and arcs that join tangent.
pub fn lay(
  path : Array[@geom.PathSpan],
  holds : ArrayView[Hold],
) -> Lay raise RibbonError {
  let count = path.length()
  if count == 0 || count > 100000 {
    raise NoPath
  }
  if holds.is_empty() {
    raise Unheld
  }
  let (joints, frames) = path_frames(path)
  let pins : Array[Pin] = []
  for i, hold in holds {
    match hold {
      Joint(span~, normal~) => {
        if span < 0 || span > count {
          raise NoPath
        }
        let (_, tangent, u) = if span == count {
          frame_at(path[span - 1], frames[span - 1], 1.0)
        } else {
          frame_at(path[span], frames[span], 0.0)
        }
        guard roll_of(normal, tangent, u) is Some(roll) else {
          raise AlongPath(i)
        }
        pins.push(At(joints[span], roll, i))
      }
      Arc(span~, normal~) => {
        guard path.get(span) is Some(Arc(center~, ..) as arc) else {
          raise NoPath
        }
        let (point, tangent, u) = frame_at(arc, frames[span], 0.5)
        let (from, to) = (joints[span], joints[span + 1])
        match normal {
          Some(normal) => {
            guard roll_of(normal, tangent, u) is Some(roll) else {
              raise AlongPath(i)
            }
            pins.push(At(from, roll, i))
            pins.push(At(to, roll, i))
          }
          None => {
            guard roll_of(center - point, tangent, u) is Some(flat) else {
              raise NoPath
            }
            pins.push(Flat(from, to, flat, i))
          }
        }
      }
    }
  }
  // In the order of the path; those at one place stay in the order given.
  let order = Array::makei(pins.length(), i => i)
  order.sort_by((a, b) => {
    let by_place = pins[a].start().compare(pins[b].start())
    if by_place == 0 {
      a.compare(b)
    } else {
      by_place
    }
  })
  // A flat arc's face looks to the side nearer the roll before it, or else the first one after.
  let held : Array[(Double, Double, Int32)] = []
  for k, p in order {
    match pins[p] {
      At(at, roll, hold) => held.push((at, roll, hold))
      Flat(from, to, flat, hold) => {
        let by = match held.last() {
          Some(before) => Some(before.1)
          None =>
            order[k:]
            .filter_map(q => {
              if pins[q] is At(_, roll, _) {
                Some(roll)
              } else {
                None
              }
            })
            .get(0)
        }
        let roll = if by is Some(by) && wrapped(flat - by).abs() > PI / 2.0 {
          flat + PI
        } else {
          flat
        }
        held.push((from, roll, hold))
        held.push((to, roll, hold))
      }
    }
  }
  // Each change is the shorter way round.
  for k in 1..<held.length() {
    let before = held[k - 1].1
    let (at, roll, hold) = held[k]
    held[k] = (at, before + wrapped(roll - before), hold)
  }
  // The face can't turn over no length.
  let here = 1.0e-9 * most(joints[count], 1.0)
  let twists = []
  for k in 1..<held.length() {
    let (a, ra, from) = held[k - 1]
    let (b, rb, to) = held[k]
    if from == to {
      continue
    }
    if b - a > here {
      twists.push(Twist::{ from, to, angle: rb - ra, length: b - a, })
    } else if (rb - ra).abs() > 1.0e-9 {
      raise Conflicting(to)
    }
  }
  let laid = Lay::{
    path: path.copy(),
    joints,
    frames,
    pins: held.map(p => (p.0, p.1)),
    bends: [],
    twists,
  }
  { ..laid, bends: laid.arc_bends(), }
}

///|
/// The path's length.
pub fn Lay::length(self : Lay) -> Double {
  self.joints[self.joints.length() - 1]
}

///|
/// The roll so far along the path.
fn Lay::roll(self : Lay, at : Double) -> Double {
  let pins = self.pins
  if at <= pins[0].0 {
    return pins[0].1
  }
  for k in 1..<pins.length() {
    let (a, ra) = pins[k - 1]
    let (b, rb) = pins[k]
    if at <= b {
      return if b > a { ra + (rb - ra) * (at - a) / (b - a) } else { rb }
    }
  }
  pins[pins.length() - 1].1
}

///|
/// Whether the ribbon twists anywhere.
pub fn Lay::twisted(self : Lay) -> Bool {
  self.twists.any(t => t.angle.abs() > 1.0e-9)
}

///|
/// The ribbon a fraction `f` along a span.
pub fn Lay::station(self : Lay, span : Int32, f : Double) -> Station? {
  guard self.path.get(span) is Some(piece) else { return None }
  let (point, tangent, u) = frame_at(piece, self.frames[span], f) catch {
    _ => return None
  }
  let (from, to) = (self.joints[span], self.joints[span + 1])
  let at = from + (to - from) * most(0.0, least(f, 1.0))
  let (s, c) = @det.sin_cos(self.roll(at))
  guard unit_way(u.scale(c) + tangent.cross(u).scale(s)) is Some(normal) else {
    return None
  }
  Some({ at, point, tangent, normal, width: normal.cross(tangent), })
}

///|
/// The ribbon so far along the path, at most at its ends.
pub fn Lay::station_at(self : Lay, at : Double) -> Station? {
  let last = self.path.length() - 1
  let mut span = 0
  while span < last && !(at <= self.joints[span + 1]) {
    span += 1
  }
  let (from, to) = (self.joints[span], self.joints[span + 1])
  self.station(span, if to > from { (at - from) / (to - from) } else { 0.0 })
}

///|
/// The ribbon at both ends, wherever its roll is held, and evenly between those so that the roll
/// changes by at most `step` radians from one to the next, at most `spacing` apart.
pub fn Lay::stations(
  self : Lay,
  step : Double,
  spacing : Double,
) -> Array[Station]? {
  if !(step > 0.0 &&
    @values.is_finite(step) &&
    spacing > 0.0 &&
    @values.is_finite(spacing)) {
    return None
  }
  let length = self.length()
  let marks = [0.0]
  let mark = (at : Double) => {
    if (at - marks[marks.length() - 1]).abs() > 1.0e-9 * most(length, 1.0) {
      marks.push(at)
    }
  }
  for pin in self.pins {
    if pin.0 > 0.0 && pin.0 < length {
      mark(pin.0)
    }
  }
  mark(length)
  let out = []
  for k in 1..<marks.length() {
    let (a, b) = (marks[k - 1], marks[k])
    let turned = (self.roll(b) - self.roll(a)).abs() / step
    let pieces = most(1.0, most(turned, (b - a) / spacing).ceil())
    if pieces + out.length().to_double() > MOST_STATIONS {
      return None
    }
    for i in 0..<pieces.to_int() {
      guard self.station_at(a + (b - a) * i.to_double() / pieces) is Some(s) else {
        return None
      }
      out.push(s)
    }
  }
  guard self.station_at(length) is Some(s) else { return None }
  out.push(s)
  Some(out)
}

///|
/// How each arc bends the ribbon: the most its normal leans from the bend's plane is at an end of
/// the arc, or a quarter turn where the roll passes that between them.
fn Lay::arc_bends(self : Lay) -> Array[ArcBend] raise RibbonError {
  let out = []
  for span, piece in self.path {
    guard piece is Arc(a~, center~, ..) else { continue }
    let (point, tangent, u) = frame_at(piece, self.frames[span], 0.5)
    guard roll_of(center - point, tangent, u) is Some(flat) else {
      raise NoPath
    }
    let lean = (roll : Double) => {
      let d = over(roll - flat, PI)
      least(d, PI - d)
    }
    let (r0, r1) = (
      self.roll(self.joints[span]),
      self.roll(self.joints[span + 1]),
    )
    let first = ((least(r0, r1) - flat - PI / 2.0) / PI).ceil()
    let edgewise = if flat + PI / 2.0 + first * PI <= most(r0, r1) {
      PI / 2.0
    } else {
      most(lean(r0), lean(r1))
    }
    out.push(ArcBend::{ span, radius: (a - center).len(), edgewise, })
  }
  out
}

///|
/// Why a flat cable can't be laid along a route's anchors.
#derive(Eq, @debug.Debug)
pub(all) suberror RibbonLaidError {
  /// The route itself can't be laid.
  Laid(LaidError)
  /// No anchor holds its face, and it rounds no corner.
  NoFace
  /// This anchor's normal runs along the route.
  NormalAlong(Int32)
  /// This anchor is where another one is, and holds the face another way.
  Disagreeing(Int32)
}

///|
/// A flat cable along a route's anchors.
pub struct LaidRibbon {
  /// The route, split at its anchors.
  path : Array[@geom.PathSpan]
  lay : Lay
  /// The anchor of each hold; the lay's twists name holds.
  holds : Array[Int32]
  /// The span of each arc with the corner's anchor.
  arcs : Array[(Int32, Int32)]
}

///|
/// Lay a flat cable as `laid_arcs` lays a round one. `normals` hold its face at the anchors that
/// have one; at a rounded corner without one it lies flat on the bend.
pub fn laid_ribbon(
  pose : Array[@values.Vec3],
  corners : Array[(Int32, Double)],
  normals : Array[@values.Vec3?],
) -> LaidRibbon raise RibbonLaidError {
  if normals.length() != pose.length() {
    raise Laid(NoRoute)
  }
  let (path, places) = laid_path(pose, corners, split=true) catch {
    e => raise Laid(e)
  }
  let holds : Array[Hold] = []
  let anchors = []
  let arcs = []
  for i, place in places {
    match (place, normals[i]) {
      (Arc(span), normal) => {
        holds.push(Arc(span~, normal~))
        arcs.push((span, i))
      }
      (Joint(span), Some(normal)) => holds.push(Joint(span~, normal~))
      (Joint(_), None) => continue
    }
    anchors.push(i)
  }
  let lay = lay(path, holds) catch {
    Unheld => raise NoFace
    AlongPath(hold) => raise NormalAlong(anchors[hold])
    Conflicting(hold) => raise Disagreeing(anchors[hold])
    NoPath => raise Laid(NoRoute)
  }
  { path, lay, holds: anchors, arcs, }
}

///|
/// Why a flat cable can't be laid, in words.
pub fn RibbonLaidError::said(self : RibbonLaidError) -> String {
  match self {
    Laid(Sharp(corner)) =>
      "the route turns at anchor \{corner + 1} without rounding it"
    Laid(_) => "the route's rounded corners do not fit on its spans"
    NoFace =>
      "nothing holds the flat cable's face: give an anchor its normal, or round a corner"
    NormalAlong(anchor) => "anchor \{anchor + 1}'s normal runs along the route"
    Disagreeing(anchor) =>
      "anchor \{anchor + 1}'s normal holds the face another way than the anchor at the same place before it"
  }
}
