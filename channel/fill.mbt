// Filling a channel: the region between two walls, closed across their open ends by a face of a
// chosen contour, as a planar section (`prism/fill.rs`).
//
// Each wall is a chain of lines and arcs that runs from its toe on the face side away from the
// face. Seen from the face side, `left` is on the left. The walls end apart when the channel is
// open on the far side, or at one point (closed). The run-out of a face along sides at any angle
// is not here: only a fillet asks for it, and the beads build their own.

///|
/// How one side of the fill is closed between its toes.
#derive(Eq, Debug)
pub(all) enum Contour {
  /// A straight chord between the toes.
  Flat
  /// An arc through the toes, its crest this high off the chord.
  Convex(Double)
  /// The convex arc run out tangentially `overlap` past each toe.
  ConvexBlended(height~ : Double, overlap~ : Double)
  /// An arc through the toes dipping this deep below the chord.
  Concave(Double)
}

///|
/// One channel: its two walls in the section plane, from their toes away from the face.
pub(all) struct Channel {
  left : Array[Seg2]
  right : Array[Seg2]
  /// Points out of the face side: the depth runs from the deeper toe along its opposite, and the
  /// sides beyond the toes run square to it. `None`: the depth runs from the chord, square to it,
  /// and blended toes are refused.
  depth_normal : Vec2?
}

///|
pub(all) struct FillOptions {
  face : Contour
  /// Closes the far side between the wall ends, where the channel is open there and filled
  /// whole; `None` for a flat one.
  second_face : Contour?
  /// `None` fills the whole channel.
  depth : Double?
  /// How far the face runs out past each toe, blended into the wall's line or arc carried on.
  run_out : Double?
}

///|
/// The face, or the second one on the far side.
#derive(Eq, Debug)
pub(all) enum Side {
  Face
  Second
}

///|
/// What a caller may want to report about a fill that built.
#derive(Eq, Debug)
pub(all) enum FillNote {
  /// The channel is closed at depth `channel`, less than asked: filled whole.
  DeeperThanChannel(asked~ : Double, channel~ : Double)
  /// The channel opens on the far side at depth `opening`, less than asked: filled whole.
  DeeperThanOpening(asked~ : Double, opening~ : Double)
  /// A face no higher or deeper than the zone tolerance.
  BuiltFlat(side~ : Side, asked~ : Double)
  /// Blended toes with an overlap no longer than the zone tolerance.
  SharpToes(side~ : Side, overlap~ : Double, asked~ : Double, height~ : Double)
  /// A concave face: how deep below the chord, below each toe's level (left, right), and as a
  /// share of the channel's depth.
  BelowToes(
    side~ : Side,
    depth~ : Double,
    below~ : (Double, Double),
    ratio~ : Double,
  )
}

///|
/// Why a fill is refused.
#derive(Eq, Debug)
pub(all) enum FillFailure {
  /// A concave face this deep reaches a wall, the other face or the bottom.
  ConcaveFaceCrossesWall(Side, Double)
  /// A concave face past half a circle, touching nothing.
  ConcaveFaceTooDeep(Side, Double)
  /// Past the zone tolerance, but shallower than the smallest arc a profile builds.
  FaceTooShallow(Side, Double)
  /// A convex face past half a circle.
  ConvexFaceTooHigh(Side, Double)
  /// The sides beyond the toes cannot take blended toes.
  BlendedToesOffChord(Side)
}

///|
/// The nearest size that builds.
#derive(Eq, Debug)
pub(all) enum Fit {
  AtMost(Double)
  AtLeast(Double)
}

///|
pub fn Fit::size(self : Fit) -> Double {
  match self {
    AtMost(x) | AtLeast(x) => x
  }
}

///|
#derive(Debug)
pub(all) suberror FillError {
  /// Input no channel has.
  Invalid(String)
  Refused(FillFailure, Fit?)
}

///|
#derive(Eq, Debug)
pub struct Filled {
  /// One counter-clockwise loop, no holes.
  region : @values.Region2
  channel_depth : Double
  /// The depth asked where the fill ends inside the channel, else the channel's.
  filled_depth : Double
  /// Whether the channel is open on the far side.
  through : Bool
  notes : Array[FillNote]
}

///|
/// Points nearer than this are one.
pub const ZONE : Double = 1.0e-5

///|
/// The radius an arc of a profile stays below.
const MAX_ARC_RADIUS : Double = 1.0e9

///|
/// The most lines and arcs a profile takes.
const MAX_SEGMENTS : Int32 = 8192

///|
/// The narrowest arc a profile builds, in degrees.
const SMALLEST_SWEEP : Double = 1.0e-6 + 1.0e-11

///|
fn smallest_arc_sweep(radius : Double) -> Double {
  (ZONE / radius).max(SMALLEST_SWEEP * (PI / 180.0))
}

///|
/// The depth margin a face of the channel's fill keeps from what it touches: the larger of the
/// section's allowance (1e-9 of its size) and the zone tolerance.
pub fn Channel::margin(self : Channel) -> Double {
  self.allowance().max(ZONE)
}

///|
fn Channel::allowance(self : Channel) -> Double {
  1.0e-9 * scale([..self.left, ..self.right])
}

///|
/// The channel between its walls filled, closed by its faces.
pub fn Channel::fill(
  self : Channel,
  options : FillOptions,
) -> Filled raise FillError {
  let second_asked = options.second_face.unwrap_or(Flat)
  self.check(options, second_asked)
  let { left, right, .. } = self
  let l0 = @geom.seg_start(left[0])
  let r0 = @geom.seg_start(right[0])
  let lb = @geom.seg_end(left[left.length() - 1])
  let rb = @geom.seg_end(right[right.length() - 1])
  let eps = self.allowance()
  let chord = r0 - l0
  let width = len2(chord)
  if width <= eps {
    raise Invalid("the two toes at one point")
  }
  let chord_up = left_normal(chord.scale(1.0 / width))
  let under_chord = (p : Vec2) => -dot2(p - l0, chord_up)
  if under_chord(lb) <= eps || under_chord(rb) <= eps {
    raise Invalid(
      "a wall that does not run away from the face (left and right swapped?)",
    )
  }
  // what the depth is measured from: the deeper toe, along the depth normal where given; else
  // the chord
  let normal : Vec2? = match self.depth_normal {
    Some(n) => {
      // scaled by its larger part first, so that neither overflow nor underflow matters
      let m = n.x.abs().max(n.y.abs())
      let n : Vec2 = { x: n.x / m, y: n.y / m, }
      let up = n.scale(1.0 / len2(n))
      if dot2(up, chord_up) <= 0.0 {
        raise Invalid("a depth normal that points into the channel")
      }
      Some(up)
    }
    None => None
  }
  let (origin, up) = match normal {
    Some(up) => (if dot2(l0 - r0, up) <= 0.0 { l0 } else { r0 }, up)
    None => (l0, chord_up)
  }
  let below = (p : Vec2) => -dot2(p - origin, up)
  let mut channel_depth = 0.0
  for s in [..left, ..right] {
    for p in deepest_points(s, -up) {
      channel_depth = channel_depth.max(below(p))
    }
  }
  if channel_depth <= eps {
    raise Invalid("a channel of no depth below the deeper toe")
  }
  let through = dist2(lb, rb) > eps
  // where an open channel opens on the far side: past it the channel is filled whole
  let full = if through { below(lb).min(below(rb)) } else { channel_depth }
  let notes = []
  // the walls as far as the fill reaches, and the closure at their far ends
  let mut left_wall = left
  let mut right_wall = right
  let mut bottom : Array[Seg2] = []
  let mut cut = false
  let mut filled_depth = channel_depth
  if options.depth is Some(s) {
    if s < full - eps {
      guard cut_chain(left, s, origin, up, eps) is Some(l) &&
        cut_chain(right, s, origin, up, eps) is Some(r) else {
        raise Invalid("a depth that cuts one wall only")
      }
      let (le, re) = (
        @geom.seg_end(l[l.length() - 1]),
        @geom.seg_end(r[r.length() - 1]),
      )
      left_wall = l
      right_wall = r
      if dist2(re, le) > eps {
        bottom.push(Line(a=re, b=le))
      }
      cut = true
      filled_depth = s
    } else if s > full + eps {
      notes.push(
        if through {
          DeeperThanOpening(asked=s, opening=full)
        } else {
          DeeperThanChannel(asked=s, channel=channel_depth)
        },
      )
    }
  }
  let second_used = through && !cut
  // the direction of the sides beyond a face's toes, from `p`'s toe towards `q`'s, where the
  // toes lie at two levels
  let beside = (p : Vec2, q : Vec2) => {
    match normal {
      Some(n) if dot2(q - p, n).abs() > eps => {
        let along : Vec2 = { x: n.y, y: -n.x, }
        Some(if dot2(along, q - p) >= 0.0 { along } else { -along })
      }
      _ => None
    }
  }
  // each face's own limits first, blended toes before the heights
  let mut face = toes(
    Face,
    options.face,
    0.5 * dist2(l0, r0),
    normal is Some(_),
    eps,
    notes,
  )
  let mut second : Contour = if second_used {
    toes(
      Second,
      second_asked,
      0.5 * dist2(rb, lb),
      normal is Some(_),
      eps,
      notes,
    )
  } else {
    second_asked
  }
  let pieces = (contour : Contour) => {
    match contour {
      ConvexBlended(height~, overlap~) if overlap > 0.0 && height > ZONE => 5
      _ => 1
    }
  }
  let count = pieces(face) +
    (if options.run_out is Some(_) { 4 } else { 0 }) +
    right_wall.length() +
    left_wall.length() +
    (if second_used { pieces(second) } else { bottom.length() })
  if count > MAX_SEGMENTS {
    raise Invalid(
      "a section of more lines and arcs than a profile takes (MAX_SEGMENTS)",
    )
  }
  // a fit for blended toes at two levels that the blends would not build at isn't offered
  let two_level = (
    e : FillError,
    side : Side,
    p : Vec2,
    q : Vec2,
    contour : Contour,
  ) => {
    match (contour, beside(p, q), e) {
      (ConvexBlended(overlap~, ..), Some(_) as along, Refused(_, Some(fit))) if close_beside(
          p,
          q,
          ConvexBlended(height=fit.size(), overlap~),
          along,
        )
        is None => FillError::Refused(BlendedToesOffChord(side), None)
      _ => e
    }
  }
  let face_asked = face
  let (face_, face_floor) = shallow(Face, l0, r0, face, notes) catch {
    e => raise two_level(e, Face, l0, r0, face_asked)
  }
  face = face_
  let mut second_floor = 0.0
  if second_used {
    let asked = second
    let (contour, floor) = shallow(Second, rb, lb, second, notes) catch {
      e => raise two_level(e, Second, rb, lb, asked)
    }
    second = contour
    second_floor = floor
    check_face(Second, rb, lb, second, eps) catch {
      e => raise two_level(e, Second, rb, lb, second)
    }
  }
  check_face(Face, l0, r0, face, eps) catch {
    e => raise two_level(e, Face, l0, r0, face)
  }
  let second_path = if second_used {
    close_beside(rb, lb, second, beside(rb, lb))
  } else {
    None
  }
  let face_path = close_beside(l0, r0, face, beside(l0, r0))
  // a concave face: the deepest that touches none of the section's other sides
  let limits = []
  if face is Concave(depth) {
    let others = [
      ..right_wall,
      ..left_wall,
      ..if second_used {
        second_path.unwrap_or([Line(a=rb, b=lb)])
      } else {
        bottom
      },
    ]
    limits.push(
      (Side::Face, depth, arc_clearance(l0, r0, others, eps), face_floor),
    )
  }
  if second_used && second is Concave(depth) {
    let others = [
      ..right_wall,
      ..left_wall,
      ..face_path.unwrap_or([Line(a=l0, b=r0)]),
    ]
    limits.push(
      (Side::Second, depth, arc_clearance(rb, lb, others, eps), second_floor),
    )
  }
  // it builds from its smallest arc up to the margin short of the touch, or up to the half
  // circle with nothing touched; outside that the fit is the nearest size that builds
  let delta = eps.max(ZONE)
  for limit in limits {
    let (side, depth, (touch, contact), floor) = limit
    let (upper, slack) = if contact {
      (touch - delta, 0.0)
    } else {
      (touch, eps)
    }
    if depth >= floor && depth <= upper + slack {
      continue
    }
    let why = if depth < floor {
      FaceTooShallow(side, depth)
    } else if contact {
      ConcaveFaceCrossesWall(side, depth)
    } else {
      ConcaveFaceTooDeep(side, depth)
    }
    let fit = if upper < floor {
      AtMost(ZONE)
    } else if depth < floor {
      AtLeast(floor)
    } else {
      AtMost(upper)
    }
    raise Refused(why, Some(fit))
  }
  let unbuilt_at = (side : Side, p : Vec2, q : Vec2, contour : Contour) => {
    if contour is ConvexBlended(..) && beside(p, q) is Some(_) {
      FillError::Refused(BlendedToesOffChord(side), None)
    } else {
      unbuilt(side, p, q, contour)
    }
  }
  if second_used {
    guard second_path is Some(path) else {
      raise unbuilt_at(Second, rb, lb, second)
    }
    bottom = path
  }
  guard face_path is Some(face_path) else {
    raise unbuilt_at(Face, l0, r0, face)
  }
  let face_path = match options.run_out {
    None => face_path
    Some(o) => {
      if o <= ZONE {
        raise Invalid("a run-out no longer than the zone tolerance")
      }
      guard run_out(face_path[0], (l0, r0), (left[0], right[0]), face, o)
        is Some(all) else {
        raise Refused(BlendedToesOffChord(Face), None)
      }
      all
    }
  }
  // the loop, clockwise: face, right wall down, bottom, left wall up
  let segs = [
    ..face_path,
    ..right_wall,
    ..bottom,
    ..left_wall.rev().map(@geom.seg_reversed),
  ]
  // no two sides of it cross; a face's own pieces are built to meet
  let group = [
    ..face_path.map(_ => 1),
    ..right_wall.map(_ => 0),
    ..bottom.map(_ => if second_used { 2 } else { 0 }),
    ..left_wall.map(_ => 0),
  ]
  if loop_crosses(segs, group, near_miss(eps)) {
    raise Invalid("a section that crosses itself (walls that cross)")
  }
  let clockwise : @values.Loop2 = { segs, }
  let outer = @profile.Loop2Geom::reversed(clockwise)
  // the loop's joins: within the section's allowance, or within the rounding of an arc's ends
  let mut reach = 0.0
  for s in outer.segs {
    if s is Arc(center~, radius~, start~, sweep~) {
      reach = reach.max(
        center.x.abs().max(center.y.abs()) +
        radius * (1.0 + start.abs() + sweep.abs()),
      )
    }
  }
  let unit = 1.1102230246251565e-16
  let gamma = 8.0 * unit / (1.0 - 8.0 * unit)
  check_loop(outer, eps.max(1.0e-12).max(gamma * reach))
  if !(@profile.Loop2Geom::signed_area(outer) > 0.0) {
    raise Invalid("a section of no area (left and right swapped?)")
  }
  // a concave face's dip: below the chord, and below each toe's level
  for
    one in [
      (Side::Face, face, face_path, (l0, r0), normal),
      (Second, second, bottom, (lb, rb), normal.map(n => -n)),
    ] {
    let (side, contour, closing, toes, out) = one
    guard side is Face || second_used else { continue }
    guard contour is Concave(depth) else { continue }
    let below = match out {
      Some(n) => {
        let lowest = (toe : Vec2) => {
          let mut most = 0.0
          for s in closing {
            for q in deepest_points(s, -n) {
              most = most.max(dot2(toe - q, n))
            }
          }
          most
        }
        (lowest(toes.0), lowest(toes.1))
      }
      None => (depth, depth)
    }
    notes.push(BelowToes(side~, depth~, below~, ratio=depth / channel_depth))
  }
  {
    region: { outer, holes: [], },
    channel_depth,
    filled_depth,
    through,
    notes,
  }
}

///|
fn Channel::check(
  self : Channel,
  options : FillOptions,
  second : Contour,
) -> Unit raise FillError {
  for wall in [self.left, self.right] {
    if wall.is_empty() {
      raise Invalid("an empty wall")
    }
    for s in wall {
      let ok = match s {
        Line(a~, b~) => a.is_finite() && b.is_finite()
        Arc(center~, radius~, start~, sweep~) =>
          center.is_finite() &&
          @values.is_finite(radius) &&
          radius > 0.0 &&
          @values.is_finite(start) &&
          @values.is_finite(sweep) &&
          sweep.abs() < TAU
        _ => raise Invalid("a wall segment that is not a line or an arc")
      }
      if !ok {
        raise Invalid("a wall segment that is not finite")
      }
    }
  }
  let eps = self.allowance()
  for wall in [self.left, self.right] {
    for i in 1..<wall.length() {
      if dist2(@geom.seg_end(wall[i - 1]), @geom.seg_start(wall[i])) >
        eps.max(1.0e-12) * 10.0 {
        raise Invalid("a wall whose segments do not join")
      }
    }
  }
  if self.depth_normal is Some(n) &&
    (!n.is_finite() || (n.x == 0.0 && n.y == 0.0)) {
    raise Invalid("a depth normal that is not finite and non-zero")
  }
  let positive = (v : Double) => @values.is_finite(v) && v > 0.0
  for contour in [options.face, second] {
    let ok = match contour {
      Flat => true
      Convex(x) | Concave(x) => positive(x)
      ConvexBlended(height~, overlap~) =>
        positive(height) && @values.is_finite(overlap) && overlap >= 0.0
    }
    if !ok {
      raise Invalid("a contour height or depth that is not finite and positive")
    }
  }
  if options.depth is Some(s) && !positive(s) {
    raise Invalid("a depth that is not finite and positive")
  }
  if options.run_out is Some(o) {
    if !positive(o) {
      raise Invalid("a run-out that is not finite and positive")
    }
    if options.face is ConvexBlended(..) {
      raise Invalid("a run-out on a face whose toes are already blended")
    }
  }
}

///|
/// A loop of lines and arcs a profile takes: each side finite and of some length, each starting
/// where the one before ends.
fn check_loop(outer : @values.Loop2, tol : Double) -> Unit raise FillError {
  let near = (p : Vec2) => {
    p.is_finite() && p.x.abs() < 1.0e9 && p.y.abs() < 1.0e9
  }
  for s in outer.segs {
    let ok = match s {
      Line(a~, b~) => near(a) && near(b) && dist2(a, b) > 1.0e-12
      Arc(center~, radius~, start~, sweep~) =>
        near(center) &&
        radius > 0.0 &&
        radius < MAX_ARC_RADIUS &&
        @values.is_finite(start) &&
        radius * TAU > ZONE &&
        sweep.abs() > smallest_arc_sweep(radius) &&
        sweep.abs() < TAU - (0.01 + 1.0e-11) * (PI / 180.0)
      _ => false
    }
    if !ok {
      raise Invalid(
        "a line or arc of the section that does not build (too short or too small)",
      )
    }
  }
  let n = outer.segs.length()
  for i in 0..<n {
    let gap = dist2(
      @geom.seg_end(outer.segs[i]),
      @geom.seg_start(outer.segs[(i + 1) % n]),
    )
    if !(gap <= 10.0 * tol) {
      raise Invalid("the section loop has an open join")
    }
  }
}

///|
/// The size of the walls: their largest coordinate, at least 1 and at least a millionth of any
/// arc's radius (which keeps the near-miss tolerance above the rounding of an arc's points).
fn scale(segs : Array[Seg2]) -> Double {
  let mut most = 1.0
  let take = (p : Vec2) => most = most.max(p.x.abs()).max(p.y.abs())
  for s in segs {
    take(@geom.seg_start(s))
    take(@geom.seg_end(s))
    if s is Arc(radius~, ..) {
      most = most.max(radius * 1.0e-6)
      for d in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)] {
        for p in deepest_points(s, { x: d.0, y: d.1, }) {
          take(p)
        }
      }
    }
  }
  most
}

///|
/// The points of `s` that may lie furthest along `dir`: its ends, and an arc's point facing
/// `dir` where the arc passes it.
fn deepest_points(s : Seg2, dir : Vec2) -> Array[Vec2] {
  let out = [@geom.seg_start(s), @geom.seg_end(s)]
  if s is Arc(center~, radius~, ..) {
    let p = center + dir.scale(radius)
    if on_arc(s, p, 1.0e-12) {
      out.push(p)
    }
  }
  out
}

///|
/// A face closing the run from `p` to `q`, its outside on the left of the run; blended toes run
/// out along `beside` (from `p`'s side towards `q`'s) where the sides lie at two levels, else
/// along the chord. `None` past half a circle, or where a blend has no circle tangent to its side
/// and to the crest's arc.
fn close_beside(
  p : Vec2,
  q : Vec2,
  contour : Contour,
  beside : Vec2?,
) -> Array[Seg2]? {
  let chord = q - p
  let c = len2(chord)
  if !(@values.is_finite(c) && c > 0.0) {
    return None
  }
  let e = chord.scale(1.0 / c)
  let n = left_normal(e)
  let m = (p + q).scale(0.5)
  let a = 0.5 * c
  let (h, o) = match contour {
    Flat => return Some([Line(a=p, b=q)])
    Convex(height) => return sagitta_arc(p, q, height).map(arc => [arc])
    Concave(depth) => return sagitta_arc(p, q, -depth).map(arc => [arc])
    ConvexBlended(height~, overlap~) => (height, overlap)
  }
  if o <= 0.0 {
    return sagitta_arc(p, q, h).map(arc => [arc])
  }
  let x = a + o
  let sum = (x * x + h * h) / (2.0 * h)
  let big = a * sum / x
  let small = sum - big
  let at = (u : Double, v : Double) => m + e.scale(u) + n.scale(v)
  let c_main = at(0.0, h - big)
  let (first, last) = match beside {
    None => {
      let blend = (u : Double) => {
        let c = at(u, small)
        (c, c_main + (c - c_main).scale(big / sum), at(u, 0.0))
      }
      (blend(-x), blend(x))
    }
    Some(along) => {
      // each blend: the circle tangent to its side `o` past its toe and to the arc
      let out = left_normal(along)
      let top = at(0.0, h)
      let blend = (toe : Vec2, run : Double) => {
        let t = toe + along.scale(run)
        two_level_blend(t - top, n, out, big).map(b => {
          (t + out.scale(b.0), top + b.1, t)
        })
      }
      guard blend(p, -o) is Some(first) && blend(q, o) is Some(last) else {
        return None
      }
      (first, last)
    }
  }
  guard arc_about(first.0, first.2, first.1, true) is Some(one) &&
    arc_about(c_main, first.1, last.1, false) is Some(two) &&
    arc_about(last.0, last.1, last.2, true) is Some(three) else {
    return None
  }
  Some([Line(a=p, b=first.2), one, two, three, Line(a=last.2, b=q)])
}

///|
/// The arc from `p` to `q` whose middle stands `sagitta` off the chord, on the left of the run
/// when positive. `None` past half a circle.
fn sagitta_arc(p : Vec2, q : Vec2, sagitta : Double) -> Seg2? {
  bulge_arc(p, -2.0 * sagitta / len2(q - p), q)
}

///|
/// The arc from `from` to `to` whose quarter sweep has the tangent `bulge`.
fn bulge_arc(from : Vec2, bulge : Double, to : Vec2) -> Seg2? {
  if !(@values.is_finite(bulge) && bulge != 0.0 && bulge.abs() <= 1.0) {
    return None
  }
  let chord = to - from
  let length = @det.hypot(chord.x, chord.y)
  if !@values.is_finite(length) || length == 0.0 {
    return None
  }
  let scaled = length * 0.25 / bulge
  let radius = scaled.abs() * (1.0 + bulge * bulge)
  let center = from.scale(0.5) +
    to.scale(0.5) +
    left_normal({ x: chord.x / length, y: chord.y / length, }).scale(
      scaled * (1.0 - bulge * bulge),
    )
  let radial = from - center
  if !center.is_finite() ||
    !@values.is_finite(radius) ||
    (radial.x == 0.0 && radial.y == 0.0) {
    return None
  }
  Some(
    Arc(
      center~,
      radius~,
      start=@det.atan2(radial.y, radial.x),
      sweep=4.0 * @det.atan(bulge),
    ),
  )
}

///|
/// The arc about `center` from `p` to `q`; `None` past half a circle.
fn arc_about(center : Vec2, p : Vec2, q : Vec2, ccw : Bool) -> Seg2? {
  let (dp, dq) = (p - center, q - center)
  let turn = rem_euclid(@det.atan2(dq.y, dq.x) - @det.atan2(dp.y, dp.x), TAU)
  let sweep = if ccw { turn } else { turn - TAU }
  bulge_arc(p, @det.tan(sweep / 4.0), q)
}

///|
/// The circle tangent to a side at `t` (its outward normal `out`) and to the crest's arc of
/// radius `big` (`w` is `t` from the arc's top, `n` the chord's normal): its radius, and where it
/// meets the arc, from the top. Taken about the top, not the centre: a crest low over a long
/// chord has a large radius.
fn two_level_blend(
  w : Vec2,
  n : Vec2,
  out : Vec2,
  big : Double,
) -> (Double, Vec2)? {
  let tilt = out - n
  let power = dot2(w, w) + 2.0 * big * dot2(n, w)
  let reach = 0.5 * big * dot2(tilt, tilt) - dot2(out, w)
  let r = power / (2.0 * reach)
  if @values.is_finite(r) && r > 0.0 {
    Some((r, (w + tilt.scale(r)).scale(big / (big + r))))
  } else {
    None
  }
}

///|
/// The face `face` (one line or arc from the toe `l` to the toe `r`, its outside on the left) run
/// out `o` past each toe: beyond a toe its wall's first line or arc carries on away from the wall,
/// and the circle tangent to that side `o` past the toe and to the face joins them. `None` where a
/// circle meets the face outside its own toe's half, or a round side is too narrow for `o`.
pub fn run_out(
  face : Seg2,
  toes : (Vec2, Vec2),
  walls : (Seg2, Seg2),
  contour : Contour,
  o : Double,
) -> Array[Seg2]? {
  let (l, r) = toes
  let chord = r - l
  let width = len2(chord)
  let e = chord.scale(1.0 / width)
  let n = left_normal(e)
  let m = (l + r).scale(0.5)
  let a = 0.5 * width
  // the face's top or bottom and its signed radius
  let (top, big) = match contour {
    Flat => (m, None)
    Convex(h) => (m + n.scale(h), Some((a * a + h * h) / (2.0 * h)))
    Concave(d) => (m - n.scale(d), Some(-(a * a + d * d) / (2.0 * d)))
    ConvexBlended(..) => return None
  }
  // a toe's side to where the circle touches it, and the way in to the fill there
  let side = (wall : Seg2, toe : Vec2, other : Vec2) => {
    match wall {
      Line(a=p, b~) => {
        let run = p - b
        let d = run.scale(1.0 / len2(run))
        let t = toe + d.scale(o)
        let normal = left_normal(d)
        let out = if dot2(normal, other - toe) >= 0.0 {
          normal
        } else {
          -normal
        }
        Some((Seg2::Line(a=toe, b=t), t, out))
      }
      Arc(center~, radius~, start~, sweep~) => {
        let turn = o / radius
        if turn >= 0.5 * PI {
          return None
        }
        let piece = Seg2::Arc(
          center~,
          radius~,
          start~,
          sweep=if sweep < 0.0 { turn } else { -turn },
        )
        let t = @geom.seg_end(piece)
        let radial = (t - center).scale(1.0 / radius)
        let out = if dot2(toe - center, other - toe) >= 0.0 {
          radial
        } else {
          -radial
        }
        Some((piece, t, out))
      }
      _ => None
    }
  }
  let blend = (t : Vec2, out : Vec2) => {
    let w = t - top
    let met = match big {
      Some(b) => two_level_blend(w, n, out, b)
      None => {
        let tilt = out - n
        let r = 2.0 * dot2(n, w) / dot2(tilt, tilt)
        if r > 0.0 && r < 1.0e300 {
          Some((r, w + tilt.scale(r)))
        } else {
          None
        }
      }
    }
    met.map(x => (t + out.scale(x.0), top + x.1))
  }
  let on_half = (q : Vec2, first : Bool) => {
    let along = dot2(q - l, e)
    let off = dot2(q - l, n)
    let half = if first {
      along > 0.0 && along <= a * (1.0 + 1.0e-9)
    } else {
      along >= a * (1.0 - 1.0e-9) && along < width
    }
    half &&
    (match big {
      Some(b) if b > 0.0 => off >= -1.0e-9 * width
      Some(_) => off <= 1.0e-9 * width
      None => true
    })
  }
  guard side(walls.0, l, r) is Some((left_piece, t_left, out_left)) &&
    side(walls.1, r, l) is Some((right_piece, t_right, out_right)) &&
    blend(t_left, out_left) is Some((c_left, q_left)) &&
    blend(t_right, out_right) is Some((c_right, q_right)) &&
    on_half(q_left, true) &&
    on_half(q_right, false) else {
    return None
  }
  let minor = (c : Vec2, p : Vec2, q : Vec2) => {
    let (dp, dq) = (p - c, q - c)
    let turn = @det.atan2(dq.y, dq.x) - @det.atan2(dp.y, dp.x)
    arc_about(c, p, q, rem_euclid(turn, TAU) <= PI)
  }
  let middle = match face {
    Arc(center~, sweep~, ..) => arc_about(center, q_left, q_right, sweep > 0.0)
    _ => Some(Seg2::Line(a=q_left, b=q_right))
  }
  guard minor(c_left, t_left, q_left) is Some(first) &&
    middle is Some(middle) &&
    minor(c_right, q_right, t_right) is Some(last) else {
    return None
  }
  Some([left_piece, first, middle, last, @geom.seg_reversed(right_piece)])
}

///|
/// A face too shallow for an arc is built flat up to the zone tolerance, with a note; past it, a
/// face lower than the smallest arc a profile builds is refused with that height. A concave one
/// is sized with it later. Gives the contour and that smallest height.
fn shallow(
  side : Side,
  p : Vec2,
  q : Vec2,
  contour : Contour,
  notes : Array[FillNote],
) -> (Contour, Double) raise FillError {
  let (size, overlap) = match contour {
    Convex(height) => (height, 0.0)
    ConvexBlended(height~, overlap~) => (height, overlap.max(0.0))
    Concave(depth) => (depth, 0.0)
    Flat => return (contour, 0.0)
  }
  if size <= ZONE {
    notes.push(BuiltFlat(side~, asked=size))
    return (Flat, 0.0)
  }
  let a = 0.5 * dist2(p, q)
  let x = a + overlap
  let m = a.max(overlap)
  let b = MAX_ARC_RADIUS
  let turn = if overlap > 0.0 { 0.5 } else { 0.25 }
  let floor = (x * @det.tan(turn * smallest_arc_sweep(@double.max_value))).max(
      x * m / (b + (b * b - m * m).max(0.0).sqrt()),
    ) *
    (1.0 + 1.0e-9)
  if size < floor && !(contour is Concave(_)) {
    raise Refused(FaceTooShallow(side, size), Some(AtLeast(floor)))
  }
  (contour, floor)
}

///|
/// Blended toes, before a face's heights are sized (`a` half the chord): an overlap no longer
/// than the zone tolerance is built with sharp toes, with a note; a longer one only where the
/// sides beyond the toes have a direction (`along`).
fn toes(
  side : Side,
  contour : Contour,
  a : Double,
  along : Bool,
  eps : Double,
  notes : Array[FillNote],
) -> Contour raise FillError {
  guard contour is ConvexBlended(height~, overlap~) &&
    height > ZONE &&
    overlap > 0.0 else {
    return contour
  }
  if overlap <= ZONE {
    let built = if height <= a + overlap + eps { height.min(a) } else { height }
    notes.push(SharpToes(side~, overlap~, asked=height, height=built))
    return Convex(built)
  }
  if !along {
    raise Refused(BlendedToesOffChord(side), None)
  }
  contour
}

///|
/// A convex face no higher than half a circle allows.
fn check_face(
  side : Side,
  p : Vec2,
  q : Vec2,
  contour : Contour,
  eps : Double,
) -> Unit raise FillError {
  let (height, overlap) = match contour {
    Convex(height) => (height, 0.0)
    ConvexBlended(height~, overlap~) => (height, overlap.max(0.0))
    Flat | Concave(_) => return
  }
  let fit = 0.5 * dist2(p, q) + overlap
  if height > fit + eps {
    raise Refused(ConvexFaceTooHigh(side, height), Some(AtMost(fit)))
  }
}

///|
/// Why a face whose limits hold still has no arcs: a rounding past half a circle at the limit.
fn unbuilt(side : Side, p : Vec2, q : Vec2, contour : Contour) -> FillError {
  let a = 0.5 * dist2(p, q)
  match contour {
    Convex(height) => Refused(ConvexFaceTooHigh(side, height), Some(AtMost(a)))
    ConvexBlended(height~, overlap~) =>
      Refused(
        ConvexFaceTooHigh(side, height),
        Some(AtMost(a + overlap.max(0.0))),
      )
    Concave(depth) => Refused(ConcaveFaceTooDeep(side, depth), Some(AtMost(a)))
    Flat => Invalid("a face that does not build")
  }
}

///|
/// The deepest circular arc from `p` to `q` (dipping on the right of the run) that clears
/// `others`: the depth where the arc first comes within the crossing check's reach of one of
/// them, and whether it does (`false`: none is touched up to the half circle). The arcs through
/// `p` and `q` are a pencil of circles, each deeper one below the one before, so the first that
/// reaches a side does so at a vertex's circle or where it is tangent to the side: quadratics in
/// the dip.
pub fn arc_clearance(
  p : Vec2,
  q : Vec2,
  others : Array[Seg2],
  eps : Double,
) -> (Double, Bool) {
  let chord = q - p
  let a = 0.5 * len2(chord)
  if !(@values.is_finite(a) && a > 0.0) {
    return (0.0, false)
  }
  let e = chord.scale(0.5 / a)
  let n = left_normal(e)
  let m = (p + q).scale(0.5)
  let circle = (s : Double) => {
    let r = (a * a + s * s) / (2.0 * s)
    (m + n.scale(r - s), r)
  }
  // within the arcs' reach: below the chord, between the toes
  let inside = (x : Vec2) => {
    dot2(x - m, n) <= eps && dot2(x - m, e).abs() <= a + eps
  }
  let tol = near_miss(eps)
  // every side grown towards the arcs by twice what the crossing check flags
  let off = 2.0 * tol
  let mut best = a
  let mut contact = false
  let take = (s : Double) => {
    if s >= 0.0 && s <= best {
      best = s
      contact = true
    }
  }
  let in_range = (s : Double) => s > eps && s <= a + eps
  let to_toe = (x : Vec2) => dist2(x, p).min(dist2(x, q))
  for seg in others {
    // a side leaving a toe at the angle t: the arc leaves it 2 atan(s / a) below the chord, so
    // it reaches the side's line at the toe at s = a tan(t / 2); stopped at the circle through
    // that line `off` behind the toe
    for one in [(p, q), (q, p)] {
      let (toe, other) = one
      guard leaving(seg, toe, tol) is Some(dir) else { continue }
      let toward = (other - toe).scale(1.0 / (2.0 * a))
      let angle = @det.atan2(-dot2(dir, n), dot2(dir, toward))
      if angle > 0.0 && angle < PI {
        // read from the step back past the toe, not from the point's coordinates
        let back = -dir.scale(off)
        let wn = dot2(m - toe, n) - dot2(back, n)
        let toe_power = dot2(toe - other + back, back)
        let mut found = false
        for s in roots(-wn, toe_power, wn * a * a) {
          if in_range(s) {
            take(s)
            found = true
          }
        }
        if !found {
          // a side all but along the chord: the touch itself
          take(a * @det.tan(0.5 * angle))
        }
      }
    }
    for x in [@geom.seg_start(seg), @geom.seg_end(seg)] {
      let v = x - m
      let under = dot2(v, n)
      if to_toe(x) <= eps || under >= -eps || dot2(v, e).abs() >= a {
        continue
      }
      // a vertex within `off` of the chord between the toes: no arc clears it
      if under > -off {
        take(0.0)
        continue
      }
      // the first arc within `off` of the vertex: centre distance R + off
      let wn = dot2(m - x, n)
      let power = dot2(x - p, x - q)
      for s in roots(-wn - off, power - off * off, (wn - off) * a * a) {
        if in_range(s) {
          take(s)
        }
      }
    }
    match seg {
      Line(a=l0, b=l1) => {
        let d = l1 - l0
        let len = len2(d)
        if len <= eps {
          continue
        }
        let t = d.scale(1.0 / len)
        let ln = left_normal(t)
        let (g, k) = (dot2(m - l0, ln), dot2(n, ln))
        for sigma in [1.0, -1.0] {
          // the line moved `off` towards the arc: g + k (R - s) = sigma (R + off)
          let g = g - sigma * off
          for s in roots(-k - sigma, 2.0 * g, (k - sigma) * a * a) {
            if !in_range(s) {
              continue
            }
            let (c, _) = circle(s)
            let x = c - ln.scale(dot2(c - l0, ln))
            let u = dot2(x - l0, t)
            if u >= -tol && u <= len + tol && inside(x) && to_toe(x) > tol {
              take(s)
            }
          }
        }
      }
      Arc(center~, radius~, ..) => {
        let w = m - center
        let wn = dot2(w, n)
        // outside the side its radius grows by `off`; inside, the side's circle grows if the
        // arc's circle holds it and shrinks if it holds the arc's circle
        for
          one in [
            (1.0, radius + off, None),
            (-1.0, radius + off, Some(false)),
            (-1.0, radius - off, Some(true)),
          ] {
          let (sigma, grown, holds) = one
          for
            s in roots(
              -wn - sigma * grown,
              dot2(w, w) - a * a - grown * grown,
              (wn - sigma * grown) * a * a,
            ) {
            if !in_range(s) || grown <= 0.0 {
              continue
            }
            let (c, r) = circle(s)
            if holds is Some(h) && h != (radius > r) {
              continue
            }
            let span = c - center
            let dist = len2(span)
            if dist <= eps {
              continue
            }
            let u = span.scale(1.0 / dist).scale(radius)
            let (x1, x2) = (center + u, center - u)
            let miss = (x : Vec2) => (dist2(x, c) - r).abs()
            let x = if miss(x2) < miss(x1) { x2 } else { x1 }
            if on_seg(seg, x, tol) && inside(x) && to_toe(x) > tol {
              take(s)
            }
          }
        }
      }
      _ => ()
    }
  }
  (best, contact)
}

///|
/// The unit direction a side runs in from `toe`, where it starts or ends there.
fn leaving(seg : Seg2, toe : Vec2, tol : Double) -> Vec2? {
  let start = dist2(@geom.seg_start(seg), toe) <= tol
  if !(start || dist2(@geom.seg_end(seg), toe) <= tol) {
    return None
  }
  let d : Vec2 = match seg {
    Line(a~, b~) => if start { b - a } else { a - b }
    Arc(start=s, sweep~, ..) => {
      let at = if start { s } else { s + sweep }
      let sign = if (sweep >= 0.0) == start { 1.0 } else { -1.0 }
      { x: -@det.sin(at) * sign, y: @det.cos(at) * sign, }
    }
    _ => return None
  }
  let len = len2(d)
  if len > 0.0 {
    Some(d.scale(1.0 / len))
  } else {
    None
  }
}

///|
/// The real roots of `a x² + b x + c` (one of `b x + c` when `a` is zero).
fn roots(a : Double, b : Double, c : Double) -> Array[Double] {
  if a.abs() <= 1.0e-15 * (b.abs() + c.abs()) {
    return if b == 0.0 { [] } else { [-c / b] }
  }
  let disc = b * b - 4.0 * a * c
  if disc < 0.0 {
    return []
  }
  // the root without cancellation, and the other from the product
  let sign = if b < 0.0 || (b == 0.0 && 1.0 / b < 0.0) { -1.0 } else { 1.0 }
  let r = -0.5 * (b + sign * disc.sqrt())
  if r == 0.0 {
    return [0.0]
  }
  [r / a, c / r]
}

///|
/// The chain of lines and arcs up to where it first reaches `s` below the line through `origin`
/// square to `up`, ending there; `None` when it never does or does at its start.
pub fn cut_chain(
  chain : Array[Seg2],
  s : Double,
  origin : Vec2,
  up : Vec2,
  eps : Double,
) -> Array[Seg2]? {
  let below = (p : Vec2) => -dot2(p - origin, up)
  let out : Array[Seg2] = []
  for seg in chain {
    // the fraction along the segment where it does, and the segment's length
    let (hit, len) : (Double?, Double) = match seg {
      Line(a~, b~) => {
        let (da, db) = (below(a) - s, below(b) - s)
        (
          if da * db <= 0.0 && da != db {
            Some(da / (da - db))
          } else {
            None
          },
          dist2(a, b),
        )
      }
      Arc(center~, radius~, start~, sweep~) => {
        // below(centre + r u) = below(centre) - r (u . up)
        let k = -(s - below(center)) / radius
        let mut first = None
        if k.abs() <= 1.0 {
          let base = @det.atan2(up.y, up.x)
          let off = @det.acos(k)
          for ang in [base + off, base - off] {
            let t = if sweep >= 0.0 {
              rem_euclid(ang - start, TAU)
            } else {
              rem_euclid(start - ang, TAU)
            }
            if t <= sweep.abs() + eps / radius {
              let t = t / sweep.abs()
              first = Some(
                match first {
                  Some(m) => t.min(m)
                  None => t
                },
              )
            }
          }
        }
        (first, radius * sweep.abs())
      }
      _ => (None, 0.0)
    }
    match hit {
      Some(t) if t * len <= eps =>
        return if out.is_empty() { None } else { Some(out) }
      Some(t) => {
        out.push(if (1.0 - t) * len > eps { part(seg, t) } else { seg })
        return Some(out)
      }
      None => out.push(seg)
    }
  }
  None
}

///|
/// The first fraction `t` of a line or arc.
fn part(seg : Seg2, t : Double) -> Seg2 {
  match seg {
    Line(a~, b~) => Line(a~, b=a + (b - a).scale(t))
    Arc(center~, radius~, start~, sweep~) =>
      Arc(center~, radius~, start~, sweep=sweep * t)
    other => other
  }
}
