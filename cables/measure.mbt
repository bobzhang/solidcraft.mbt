// What a cable's route through its anchors comes to: lengths, turns, rounded corners, and the exact
// lines and arcs it is laid along. Ported from `crates/feature-route/src/lib.rs`.

///|
extend @values.Vec3 with @geom.Vec3Geom::{any_perp, cross, dot, len, normalized}

///|
const PI : Double = 3.141592653589793

///|
const EPSILON : Double = 2.220446049250313e-16

///|
/// What counts as no length, squared.
const ZERO_SQUARE : Double = 1.0e-24

///|
fn most(a : Double, b : Double) -> Double {
  if b > a {
    b
  } else {
    a
  }
}

///|
fn least(a : Double, b : Double) -> Double {
  if b < a {
    b
  } else {
    a
  }
}

///|
/// The most a cable changes its direction at an anchor between two others over the poses, and the
/// size of the bend there with the radius given.
pub struct Turn {
  anchor : Int32
  degrees : Double
  at_sample : Int32
  radius : Double?
  /// How long the bend is, and how far its middle is from its ends' tangents' crossing side.
  arc : Double?
  bulge : Double?
}

///|
/// The deepest arc that a span would hang in with all the spare cable.
pub struct SlackLoop {
  span : Int32
  at_sample : Int32
  depth : Double
}

///|
/// The routes of the poses, in mm and degrees.
pub struct Measured {
  /// Straight from anchor to anchor, of each pose.
  lengths : Array[Double]
  shortest : Double
  longest : Double
  shortest_sample : Int32
  longest_sample : Int32
  turns : Array[Turn]
  /// How much of the cable is spare at each pose, when its cut length is given.
  excess : Array[Double]?
  slack_loop : SlackLoop?
}

///|
/// The spans between the anchors: each one's way and length.
fn spans_of(pose : Array[@values.Vec3]) -> Array[(@values.Vec3, Double)] {
  Array::makei(pose.length() - 1, i => {
    let leg = pose[i + 1] - pose[i]
    (leg, leg.len())
  })
}

///|
/// Measure poses of the same anchors. `radii`: the bend radius of each anchor that has one. `None`
/// without poses, for fewer than two anchors and for a pose with another number of them.
pub fn measure(
  poses : Array[Array[@values.Vec3]],
  radii : Array[Double?],
  cut_length? : Double,
) -> Measured? {
  let anchors = radii.length()
  if poses.is_empty() || anchors < 2 || poses.any(p => p.length() != anchors) {
    return None
  }
  let lengths = []
  let excess = []
  let mut deepest : SlackLoop? = None
  let turns = Array::make(anchors - 2, (@double.neg_infinity, 0))
  for sample, pose in poses {
    let spans = spans_of(pose)
    let mut length = 0.0
    for s in spans {
      length += s.1
    }
    lengths.push(length)
    for i in 0..<(anchors - 2) {
      let (a, l1) = spans[i]
      let (b, l2) = spans[i + 1]
      // Anchors at one place have no direction: the worst case, a fold back.
      let turn = if l1 < 1.0e-9 || l2 < 1.0e-9 {
        PI
      } else {
        @det.acos(most(-1.0, least(1.0, a.dot(b) / (l1 * l2))))
      }
      if turn > turns[i].0 {
        turns[i] = (turn, sample)
      }
    }
    if cut_length is Some(cut) {
      let spare = cut - length
      excess.push(spare)
      if spare > 0.0 {
        for span, s in spans {
          let depth = loop_depth(s.1, s.1 + spare)
          if !(deepest is Some(best) && depth <= best.depth) {
            deepest = Some({ span, at_sample: sample, depth, })
          }
        }
      }
    }
  }
  let mut shortest = 0
  let mut longest = 0
  for i, l in lengths {
    if l < lengths[shortest] {
      shortest = i
    }
    if l >= lengths[longest] {
      longest = i
    }
  }
  Some({
    lengths,
    shortest: lengths[shortest],
    longest: lengths[longest],
    shortest_sample: shortest,
    longest_sample: longest,
    turns: turns.mapi((i, t) => {
      let radius = radii[i + 1]
      {
        anchor: i + 1,
        degrees: t.0 * (180.0 / PI),
        at_sample: t.1,
        radius,
        arc: radius.map(r => r * t.0),
        bulge: radius.map(r => r * (1.0 - @det.cos(t.0 / 2.0))),
      }
    }),
    excess: if cut_length is Some(_) {
      Some(excess)
    } else {
      None
    },
    slack_loop: deepest,
  })
}

///|
/// How deep an arc of a length over a chord is: with no chord, a circle's diameter.
fn loop_depth(chord : Double, length : Double) -> Double {
  if chord < 1.0e-9 || length / chord > 1.0e9 {
    return length / PI
  }
  // θ / sin θ grows from 1 without end between 0 and π.
  let want = length / chord
  let mut lo = 1.0e-9
  let mut hi = PI - 1.0e-9
  for _ in 0..<60 {
    let mid = 0.5 * (lo + hi)
    if mid / @det.sin(mid) < want {
      lo = mid
    } else {
      hi = mid
    }
  }
  let theta = 0.5 * (lo + hi)
  chord / (2.0 * @det.sin(theta)) * (1.0 - @det.cos(theta))
}

///|
/// Whether the arcs of the rounded corners fit at a pose. A span is named by the anchor it starts at.
#derive(Eq, @debug.Debug)
pub(all) enum Rounded {
  /// How long the route is with them.
  Fits(Double)
  /// A span is shorter than the arcs at its ends take, and by how much.
  Short(span~ : Int32, by~ : Double)
  /// The route turns straight back at a corner.
  FoldBack(Int32)
  /// A corner is where its neighbour is.
  Coincident(Int32)
  /// Whether a span is long enough is beyond what the numbers tell, within so many mm.
  SpanUnclear(span~ : Int32, within~ : Double)
  /// So nearly turned back that the numbers don't tell.
  NearFoldBack(Int32)
  /// So near its neighbour, for the size of the coordinates, that the numbers don't tell.
  NearCoincident(Int32)
}

///|
/// Whether each corner is an anchor between others, named once, with a radius above 0.
fn right_corners(anchors : Int32, corners : Array[(Int32, Double)]) -> Bool {
  let seen = Set([])
  anchors >= 2 &&
  corners.all(c => {
    c.0 > 0 &&
    c.0 < anchors - 1 &&
    seen.insert_and_check(c.0) &&
    @values.is_finite(c.1) &&
    c.1 > 0.0
  })
}

///|
/// Round the corners, each an anchor and a radius, at every pose. `None` for what `right_corners`
/// refuses and for poses with different numbers of anchors.
pub fn rounded(
  poses : Array[Array[@values.Vec3]],
  corners : Array[(Int32, Double)],
) -> Array[Rounded]? {
  guard poses is [first, ..] else { return None }
  let anchors = first.length()
  if poses.any(p => p.length() != anchors) || !right_corners(anchors, corners) {
    return None
  }
  Some(poses.map(p => rounded_pose(p, corners).0))
}

///|
/// The arc of one corner.
priv struct Rounding {
  from : @values.Vec3
  to : @values.Vec3
  /// The way of the span coming in, and square to it towards the arc's centre.
  along : @values.Vec3
  inward : @values.Vec3
  radius : Double
  sweep : Double
}

///|
fn Rounding::point(self : Rounding, k : Int32, steps : Int32) -> @values.Vec3 {
  if k == steps {
    return self.to
  }
  let angle = self.sweep * k.to_double() / steps.to_double()
  // From where it starts: no large centre is taken off, and a shallow turn keeps its height.
  let half = @det.sin(angle * 0.5)
  self.from +
  self.along.scale(self.radius * @det.sin(angle)) +
  self.inward.scale(self.radius * 2.0 * half * half)
}

///|
/// One pose's corners, and their arcs by anchor: none where the route goes straight on.
fn rounded_pose(
  pose : Array[@values.Vec3],
  corners : Array[(Int32, Double)],
) -> (Rounded, Array[Rounding?]) {
  let legs = spans_of(pose)
  let mut size = 0.0
  for p in pose {
    size = most(size, most(p.x.abs(), most(p.y.abs(), p.z.abs())))
  }
  // A leg as short as this has no direction at the size of the coordinates.
  let unreadable = 1024.0 * EPSILON * size
  // What each span loses at its start and end, the radius that takes it, and how far that may be off.
  let from_start = Array::make(legs.length(), (0.0, 0.0, 0.0))
  let from_end = Array::make(legs.length(), (0.0, 0.0, 0.0))
  let built : Array[Rounding?] = Array::make(pose.length(), None)
  let mut arcs = 0.0
  for c in corners {
    let (corner, r) = c
    let (a, la) = legs[corner - 1]
    let (b, lb) = legs[corner]
    if la == 0.0 || lb == 0.0 {
      return (Coincident(corner), [])
    }
    if la <= unreadable || lb <= unreadable {
      return (NearCoincident(corner), [])
    }
    let u = a.over(la)
    let v = b.over(lb)
    let cross = u.cross(v)
    let sin = cross.len()
    let cos = u.dot(v)
    if sin == 0.0 && cos < 0.0 {
      return (FoldBack(corner), [])
    }
    if cos < 0.0 && sin < 64.0 * EPSILON {
      return (NearFoldBack(corner), [])
    }
    // r · tan(θ/2), in the form that keeps its digits on each side of a right angle.
    let setback = if cos >= 0.0 {
      r * sin / (1.0 + cos)
    } else {
      r * (1.0 - cos) / sin
    }
    let error = if cos >= 0.0 {
      64.0 * EPSILON * r
    } else {
      32.0 * EPSILON * r * (1.0 / sin + (1.0 - cos) / (sin * sin))
    }
    let turn = @det.atan2(sin, cos)
    arcs += r * turn
    if sin > 0.0 {
      built[corner] = Some({
        from: pose[corner] - u.scale(setback),
        to: pose[corner] + v.scale(setback),
        along: u,
        inward: cross.over(sin).cross(u),
        radius: r,
        sweep: turn,
      })
    }
    from_end[corner - 1] = (setback, r, error)
    from_start[corner] = (setback, r, error)
  }
  let mut length = arcs
  let mut short : (Int32, Double)? = None
  let mut unclear : (Int32, Double)? = None
  for span, leg in legs {
    let (start, rs, es) = from_start[span]
    let (end, re, ee) = from_end[span]
    let left = leg.1 - start - end
    let tolerance = 1.0e-12 * (leg.1 + start + end + rs + re) + es + ee
    length += most(left, 0.0)
    if left > tolerance {
      continue
    }
    if left < -tolerance {
      if !(short is Some((_, by)) && -left <= by) {
        short = Some((span, -left))
      }
    } else if !(unclear is Some((_, within)) && tolerance <= within) {
      unclear = Some((span, tolerance))
    }
  }
  let found : Rounded = match (short, unclear) {
    (Some((span, by)), _) => Short(span~, by~)
    (_, Some((span, within))) => SpanUnclear(span~, within~)
    _ => Fits(length)
  }
  (found, built)
}

///|
/// The route with its corners rounded as points to draw, `steps` (1 to 256) pieces for each bend.
/// `None` where the arcs don't fit: the anchors joined straight can be drawn then.
pub fn centreline(
  pose : Array[@values.Vec3],
  corners : Array[(Int32, Double)],
  steps : Int32,
) -> Array[@values.Vec3]? {
  if steps < 1 ||
    steps > 256 ||
    !pose.all(p => p.is_finite()) ||
    !right_corners(pose.length(), corners) {
    return None
  }
  guard rounded_pose(pose, corners) is (Fits(_), built) else { return None }
  let line = []
  for i, p in pose {
    match built[i] {
      Some(arc) => {
        line.push(arc.from)
        for k in 1..<=steps {
          line.push(arc.point(k, steps))
        }
      }
      None => line.push(p)
    }
  }
  if line.all(p => p.is_finite()) {
    Some(line)
  } else {
    None
  }
}

///|
/// Why a route can't be laid as lines and arcs.
#derive(Eq, @debug.Debug)
pub(all) suberror LaidError {
  /// Its anchors or corners make no route.
  NoRoute
  /// The arcs don't fit.
  Rounding(Rounded)
  /// It turns at an anchor without rounding it, which no swept tube does.
  Sharp(Int32)
}

///|
/// Where an anchor is on a path that was split at its anchors.
priv enum AnchorPlace {
  /// At the start of a span; the number of spans for the end.
  Joint(Int32)
  /// Along this arc.
  Arc(Int32)
}

///|
/// The route as lines and circular arcs that join tangent: straight between the anchors, round at
/// each corner given.
pub fn laid_arcs(
  pose : Array[@values.Vec3],
  corners : Array[(Int32, Double)],
) -> Array[@geom.PathSpan] raise LaidError {
  laid_path(pose, corners, split=false).0
}

///|
/// The same, and where each anchor is on it. `split`: a joint at each anchor that it passes straight.
fn laid_path(
  pose : Array[@values.Vec3],
  corners : Array[(Int32, Double)],
  split~ : Bool,
) -> (Array[@geom.PathSpan], Array[AnchorPlace]) raise LaidError {
  let n = pose.length()
  if n < 2 ||
    !pose.all(p => p.is_finite()) ||
    !(corners.is_empty() || right_corners(n, corners)) {
    raise NoRoute
  }
  let (found, built) = rounded_pose(pose, corners)
  if !(found is Fits(_) || corners.is_empty()) {
    raise Rounding(found)
  }
  let out : Array[@geom.PathSpan] = []
  let places : Array[AnchorPlace] = [Joint(0)]
  let mut from = pose[0]
  let line_to = (a : @values.Vec3, b : @values.Vec3) => {
    if (b - a).len() > 0.0 {
      out.push(Line(a~, b~))
    }
  }
  for i in 1..<(n - 1) {
    if built[i] is Some(arc) {
      line_to(from, arc.from)
      // A turn too shallow for an arc is a line: the anchor is a joint then.
      let span = @geom.arc_leaving(arc.from, arc.along, arc.to)
      places.push(
        if span is Arc(..) {
          Arc(out.length())
        } else {
          Joint(out.length())
        },
      )
      out.push(span)
      from = arc.to
      continue
    }
    if @geom.vector_angle_between(
        pose[i] - pose[i - 1],
        pose[i + 1] - pose[i],
        ZERO_SQUARE,
      )
      is Some(t) &&
      t > 1.0e-9 {
      raise Sharp(i)
    }
    if split {
      line_to(from, pose[i])
      from = pose[i]
    }
    places.push(Joint(out.length()))
  }
  line_to(from, pose[n - 1])
  places.push(Joint(out.length()))
  if out.is_empty() {
    raise NoRoute
  }
  (out, places)
}

///|
/// How far an arc that rounds a corner starts from it, for each mm of its radius. `None` where the
/// route goes straight on or an anchor is where its neighbour is; without end at a fold back.
fn corner_setback(
  before : @values.Vec3,
  at : @values.Vec3,
  after : @values.Vec3,
) -> Double? {
  let a = at - before
  let b = after - at
  guard @geom.vector_angle_between(a, b, ZERO_SQUARE) is Some(turn) &&
    turn > 1.0e-9 else {
    return None
  }
  let u = a.over(a.len())
  let v = b.over(b.len())
  let sin = u.cross(v).len()
  let cos = u.dot(v)
  Some(
    if sin == 0.0 {
      @double.infinity
    } else if cos >= 0.0 {
      sin / (1.0 + cos)
    } else {
      (1.0 - cos) / sin
    },
  )
}

///|
/// The corners a cable's body rounds: the route's own as they are, and every other one it turns at
/// with `radius`, or less where that takes more of a span than there is. Then those with less.
/// `None` for a radius that isn't above 0.
pub fn body_corners(
  pose : Array[@values.Vec3],
  own : Array[(Int32, Double)],
  radius : Double,
) -> (Array[(Int32, Double)], Array[(Int32, Double)])? {
  if !(radius > 0.0 && @values.is_finite(radius)) ||
    !pose.all(p => p.is_finite()) {
    return None
  }
  let n = pose.length()
  let own_radius = (i : Int32) => {
    own.iter().find_first(c => c.0 == i).map(c => c.1)
  }
  let setback = (i : Int32) => corner_setback(pose[i - 1], pose[i], pose[i + 1])
  let added : Array[(Int32, Double)] = []
  for i in 1..<(n - 1) {
    if own_radius(i) is None && setback(i) is Some(k) {
      added.push((i, k))
    }
  }
  // Just short of a whole span: whether the arcs fit is clear then.
  let room = (i : Int32, other : Int32) => {
    (pose[other] - pose[i]).len() * (1.0 - 1.0e-6)
  }
  let wants = added.map(c => {
    let (i, k) = c
    let mut want = radius * k
    for other in [i - 1, i + 1] {
      if added.any(a => a.0 == other) {
        continue
      }
      let taken = match own_radius(other) {
        Some(r) if other > 0 && other < n - 1 =>
          match setback(other) {
            Some(k) if @values.is_finite(k) => r * k
            _ => 0.0
          }
        _ => 0.0
      }
      want = least(want, room(i, other) - taken)
    }
    want
  })
  let corners = own.copy()
  let smaller = []
  for at, c in added {
    let (i, k) = c
    let want = wants[at]
    let mut taken = want
    for other in [i - 1, i + 1] {
      guard added.search_by(a => a.0 == other) is Some(their) else { continue }
      let theirs = wants[their]
      let room = room(i, other)
      let share = if want + theirs <= room || want <= room / 2.0 {
        want
      } else if theirs <= room / 2.0 {
        room - theirs
      } else {
        room / 2.0
      }
      taken = least(taken, share)
    }
    let fit = taken / k
    let r = if fit > 0.0 && fit < radius { fit } else { radius }
    if r < radius {
      smaller.push((i, r))
    }
    corners.push((i, r))
  }
  corners.sort_by((a, b) => a.0.compare(b.0))
  Some((corners, smaller))
}

///|
/// How far a polygon of so many sides falls short of the round tube it stands for.
pub fn tube_chord_error(radius : Double, sides : Int32) -> Double {
  radius * (1.0 - @det.cos(PI / sides.to_double()))
}

///|
/// The tube along a route as triangles: a prism along each span, its ends closed. `None` for a radius
/// that isn't above 0 and for other than 3 to 256 sides.
pub fn tube(
  route : Array[@values.Vec3],
  radius : Double,
  sides : Int32,
) -> (Array[@values.Vec3], Array[(Int32, Int32, Int32)])? {
  if !(radius > 0.0 && @values.is_finite(radius)) || sides < 3 || sides > 256 {
    return None
  }
  let positions = []
  let triangles = []
  for i in 0..<(route.length() - 1) {
    let a = route[i]
    let b = route[i + 1]
    let span = (b - a).len()
    if !(span >= 1.0e-9) {
      continue
    }
    let axis = (b - a).over(span)
    let across = if axis.z.abs() < 0.9 {
      @values.vec3(0, 0, 1)
    } else {
      @values.vec3(1, 0, 0)
    }
    let side = axis.cross(across)
    let u = side.over(side.len())
    let v = axis.cross(u)
    let base = positions.length()
    for centre in [a, b] {
      for k in 0..<sides {
        let (s, c) = @det.sin_cos(2.0 * PI * k.to_double() / sides.to_double())
        positions.push(centre + u.scale(radius * c) + v.scale(radius * s))
      }
    }
    positions.push(a)
    positions.push(b)
    for k in 0..<sides {
      let next = (k + 1) % sides
      let (ra, rb) = (base + k, base + sides + k)
      let (na, nb) = (base + next, base + sides + next)
      triangles.push((ra, rb, nb))
      triangles.push((ra, nb, na))
      triangles.push((base + 2 * sides, ra, na))
      triangles.push((base + 2 * sides + 1, nb, rb))
    }
  }
  Some((positions, triangles))
}
