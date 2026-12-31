// The control cage of a closed flat profile extruded along the normal of its plane, for a
// subdivision surface that passes through the profile.
// Ported from solidcore/crates/cad-geom/src/cage_profile.rs.
//
// A curve is smooth pieces end to end, and the profile has a sharp corner where the directions of
// two pieces differ by more than the corner angle: never inside a piece, however coarse its
// samples. `extruded` puts stations on the chain at equal arc lengths between its sharp corners and
// solves the ring of controls whose curve passes through every station. Rings of those controls,
// stacked along the normal, are the cage's sides; a column of edges at a sharp corner stays sharp.
// With closed ends each end ring is filled with a grid of quads behind a sharp rim, which a profile
// without a sharp corner that turns inward can take.
//
// The curve of a ring is a uniform cubic B-spline: its point at a control is a sixth of the two
// neighbours and two thirds of the control itself, and a sharp corner is its own point. That is the
// limit of a Catmull-Clark cage along a sharp edge and across a regular grid whose rows are copies
// of one another, so the finished surface is the prism over that curve and its ends are flat.

///|
/// The most pairs of sides whose distance is measured to see whether a chain meets itself.
const MEETING_BUDGET : Int32 = 10000000

///|
/// One curve of a profile.
priv struct Path {
  points : Array[@values.Vec3]
  /// Its smooth pieces in order. Empty for a polyline, whose every chord is a piece.
  pieces : Array[Piece]
  /// How far its chords lie from the curve at the most: 0 when they are the curve.
  tolerance : Double
  /// Whether the chain runs along it from its start to its end.
  forward : Bool
}

///|
/// The samples of one smooth piece, and the directions in which the curve leaves the first of them
/// and arrives at the last.
priv struct Run {
  points : ArrayView[@values.Vec3]
  leaves : @values.Vec3
  arrives : @values.Vec3
}

///|
/// An extruded profile's cage.
priv struct Extruded {
  /// The controls: the rings from the start of the distance to its end, each in the profile's
  /// order, then the controls inside the start cap and inside the end cap.
  points : Array[@values.Vec3]
  /// Quads of controls, facing outward: the sides ring by ring, then the two caps.
  faces : Array[Array[Int32]]
  /// The edges that stay sharp: the columns at the profile's corners and, with closed ends, both
  /// rims.
  creases : Array[(Int32, Int32)]
}

///|
/// Why a profile was not extruded.
#derive(@debug.Debug)
priv suberror Refused {
  /// The source has no points, too many, or one that is not finite or lies too far out, or a
  /// curve's pieces do not match its samples.
  Source
  /// The source curves do not join end to end into one closed chain.
  Open
  /// The chain does not lie in one plane, or encloses no area.
  NotFlat
  /// Two parts of the chain cross or touch.
  MeetsItself
  /// More pairs of the chain's sides lie close together than are measured to see whether it meets
  /// itself.
  Tangled
  /// The profile has more sharp corners than segments: the number of corners.
  Corners(Int32)
  /// Two neighbouring stations fall on one point.
  Crowded
  /// The stations lie in one line, so the ring of their controls encloses no area.
  Collapsed
  /// With closed ends: a sharp corner of the profile turns inward.
  InwardCorner
  /// With closed ends: no grid of quads fills an end without folding.
  NoCap
}

///|
/// Its smooth pieces in its own direction.
fn Path::runs(self : Path) -> Array[Run] raise Refused {
  let points = self.points
  let runs = []
  if self.pieces.is_empty() {
    for i in 1..<points.length() {
      let way = points[i] - points[i - 1]
      runs.push({ points: points[i - 1:i + 1], leaves: way, arrives: way, })
    }
    return runs
  }
  let mut first = 0
  for piece in self.pieces {
    let last = piece.last
    if last <= first ||
      last >= points.length() ||
      !piece.leaves.is_finite() ||
      !piece.arrives.is_finite() {
      raise Source
    }
    // Where the curve's derivative vanishes, its first or last chord is its direction.
    let or_chord = (way : @values.Vec3, at : Int32) => {
      if way.len() <= 0.0 {
        points[at + 1] - points[at]
      } else {
        way
      }
    }
    runs.push({
      points: points[first:last + 1],
      leaves: or_chord(piece.leaves, first),
      arrives: or_chord(piece.arrives, last - 1),
    })
    first = last
  }
  if first + 1 != points.length() {
    raise Source
  }
  runs
}

///|
/// The cage of the closed chain `paths` extruded along the normal of its plane. One path ends where
/// the next starts, and the last where the first starts. The normal is the one the chain runs
/// anticlockwise about, or the one of the two that points along `toward` when that is given (a sketch
/// plane's own normal).
fn extruded(
  paths : Array[Path],
  toward : @values.Vec3?,
  settings : @forms.ExtrudeSettings,
) -> Extruded raise Refused {
  let { distance, symmetric, layers, corner_angle, caps, .. } = settings
  let (chain, turns) = joined(paths)
  let (source, turns, normal) = flat(chain, turns, toward)
  let tolerance = paths.fold(init=0.0, (most, path) => {
    @cmp.maximum(most, path.tolerance)
  })
  if meets_itself(source, normal, tolerance) {
    raise MeetsItself
  }
  let segments = settings.segments +
    (if caps && settings.segments % 2 == 1 { 1 } else { 0 })
  let section = Section::new(
    source,
    turns,
    corner_angle * (@values.TAU / 2.0 / 180.0),
    segments,
  )
  let around = section.controls.length()
  let start = if symmetric { -0.5 * distance } else { 0.0 }
  let offset = (ring : Int32) => {
    normal.scale(start + distance * ring.to_double() / layers.to_double())
  }
  let points = []
  for ring in 0..<=layers {
    let shift = offset(ring)
    for control in section.controls {
      points.push(control + shift)
    }
  }
  // Seen against `normal` the ring runs anticlockwise, so a side quad faces outward when its second
  // ring lies further along `normal`.
  let forward = distance > 0.0
  let next = (index : Int32) => if index + 1 == around { 0 } else { index + 1 }
  let faces = []
  let creases = []
  for layer in 0..<layers {
    let low = layer * around
    let high = low + around
    for index, sharp in section.sharp {
      faces.push(
        outward(
          [low + index, low + next(index), high + next(index), high + index],
          forward,
        ),
      )
      if sharp {
        creases.push((low + index, high + index))
      }
    }
  }
  if caps {
    if sharp_corner_turns_inward(section.controls, section.sharp, normal) {
      raise InwardCorner
    }
    guard cap_grid(section.controls, normal) is Some(cap) else { raise NoCap }
    // The grid runs anticlockwise about `normal`: it faces outward on the ring that lies further
    // along `normal`.
    for end in [(0, !forward), (layers, forward)] {
      let (ring, keep) = end
      let first = ring * around
      let inner = points.length()
      let shift = offset(ring)
      for point in cap.points {
        points.push(point + shift)
      }
      for quad in cap.faces {
        faces.push(
          outward(
            quad.map(node => {
              if node < around {
                first + node
              } else {
                inner + node - around
              }
            }),
            keep,
          ),
        )
      }
      for index in 0..<around {
        creases.push((first + index, first + next(index)))
      }
    }
  }
  { points, faces, creases, }
}

///|
/// The quad as given, or turned over.
fn outward(quad : Array[Int32], keep : Bool) -> Array[Int32] {
  if keep {
    quad
  } else {
    quad.rev()
  }
}

///|
/// The paths joined into one closed chain of distinct points, the last point not repeated, and how
/// far the profile turns at each of them, in radians: 0 inside a smooth piece.
fn joined(
  paths : Array[Path],
) -> (Array[@values.Vec3], Array[Double]) raise Refused {
  let mut total = 0
  for path in paths {
    if path.points.length() < 2 ||
      path.points.length() > MAX_SOURCE_POINTS - total {
      raise Source
    }
    total += path.points.length()
  }
  if paths.is_empty() {
    raise Source
  }
  // One straight line closes no loop.
  if total < 3 {
    raise Open
  }
  let out : Array[@values.Vec3] = []
  let turns = []
  // The directions in which the chain left its first point and arrived at its last.
  let mut ends : (@values.Vec3, @values.Vec3)? = None
  for path in paths {
    let runs = path.runs()
    if !path.forward {
      runs.rev_in_place()
    }
    for number, run in runs {
      let count = run.points.length()
      let (leaves, arrives) = if path.forward {
        (run.leaves, run.arrives)
      } else {
        (-run.arrives, -run.leaves)
      }
      let before = @cmp.maximum(out.length(), 1)
      for index in 0..<count {
        let point = run.points[if path.forward {
            index
          } else {
            count - 1 - index
          }]
        if out_of_reach([point]) {
          raise Source
        }
        if out.last() is Some(last) {
          if number == 0 && index == 0 && last.dist(point) > JOIN_TOLERANCE {
            raise Open
          }
          // A piece starts on the point the one before ended on, and a curve may repeat a sample.
          if index == 0 || last.dist(point) <= REPEAT {
            continue
          }
        }
        out.push(point)
        turns.push(0.0)
      }
      // A piece without length joins nothing.
      if out.length() > before {
        if ends is Some((left, arrived)) {
          turns[before - 1] = turn(arrived, leaves)
          ends = Some((left, arrives))
        } else {
          ends = Some((leaves, arrives))
        }
      }
    }
  }
  if out[0].dist(out[out.length() - 1]) > JOIN_TOLERANCE {
    raise Open
  }
  ignore(out.pop())
  ignore(turns.pop())
  if out.length() < 3 {
    raise Open
  }
  // The chain's last piece ends on its first point.
  if ends is Some((left, arrived)) {
    turns[0] = turn(arrived, left)
  }
  (out, turns)
}

///|
/// The vector area of the closed chain `points`; `None` when it is far below the square of the
/// chain's length, as that of a chain that only goes out and back.
fn enclosed(points : Array[@values.Vec3]) -> @values.Vec3? {
  let ring = @geom.Ring::new(points)
  let mut length = 0.0
  for edge in ring.edges() {
    length += edge.0.dist(edge.1)
  }
  let area = ring.area_vector()
  if area.len() > 1.0e-9 * length * length {
    Some(area)
  } else {
    None
  }
}

///|
/// The chain running anticlockwise about the unit normal of its plane, with its turns, and that
/// normal: the one along `toward`, when given.
fn flat(
  chain : Array[@values.Vec3],
  turns : Array[Double],
  toward : @values.Vec3?,
) -> (Array[@values.Vec3], Array[Double], @values.Vec3) raise Refused {
  let origin = chain[0]
  guard enclosed(chain) is Some(area) && area.normalized() is Some(normal) else {
    raise NotFlat
  }
  let mut reach = 0.0
  for point in chain {
    reach = @cmp.maximum(reach, point.dist(origin))
  }
  if chain
    .iter()
    .any(p => (p - origin).dot(normal).abs() > 1.0e-7 * (1.0 + reach)) {
    raise NotFlat
  }
  if toward is Some(toward) && toward.dot(normal) < 0.0 {
    (chain.rev(), turns.rev(), -normal)
  } else {
    (chain, turns, normal)
  }
}

///|
/// Whether two parts of the closed chain `source`, flat about the unit `normal`, cross or touch.
/// Two of its sides that are not neighbours cross or touch when they come within `JOIN_TOLERANCE` of
/// each other. Where the sides are chords that lie up to `tolerance` from their curves, two curves
/// that touch have chords up to twice that apart, wherever the samples fall: such sides touch too,
/// unless the chain between them is thin (`thin`), where its chords are up to three times as far
/// apart. The sides are swept in the order in which they start along one direction of the plane, and
/// only two whose boxes meet are measured, at most `MEETING_BUDGET` pairs.
fn meets_itself(
  source : Array[@values.Vec3],
  normal : @values.Vec3,
  tolerance : Double,
) -> Bool raise Refused {
  let origin = source[0]
  let across = normal.any_perp()
  let along = normal.cross(across)
  // A side shorter than the tolerance is left out, so that the two beside it are neighbours.
  let corners : Array[@values.Vec2] = []
  for point in source {
    let corner = @values.vec2(
      (point - origin).dot(across),
      (point - origin).dot(along),
    )
    if !(corners.last() is Some(last) && last.dist(corner) <= JOIN_TOLERANCE) {
      corners.push(corner)
    }
  }
  while corners.length() > 1 &&
        corners[0].dist(corners[corners.length() - 1]) <= JOIN_TOLERANCE {
    ignore(corners.pop())
  }
  let count = corners.length()
  let around = @geom.Ring::new(corners).edges().collect()
  let sides = around.mapi((index, side) => (index, side.0, side.1))
  let reach = JOIN_TOLERANCE + 2.0 * tolerance
  let left = (side : (Int32, @values.Vec2, @values.Vec2)) => {
    @cmp.minimum(side.1.x, side.2.x)
  }
  sides.sort_by((s, t) => {
    let order = left(s).compare(left(t))
    if order == 0 {
      s.0.compare(t.0)
    } else {
      order
    }
  })
  let measured = Ref(0)
  for position in 0..<sides.length() {
    let (index, a, b) = sides[position]
    let right = @cmp.maximum(a.x, b.x) + reach
    for at in (position + 1)..<sides.length() {
      let (other, c, d) = sides[at]
      if @cmp.minimum(c.x, d.x) > right {
        break
      }
      let apart = (index - other).abs()
      if apart == 1 ||
        apart + 1 == count ||
        !(@cmp.minimum(c.y, d.y) <= @cmp.maximum(a.y, b.y) + reach &&
        @cmp.minimum(a.y, b.y) <= @cmp.maximum(c.y, d.y) + reach) {
        continue
      }
      measured.val += 1
      if measured.val > MEETING_BUDGET {
        raise Tangled
      }
      let distance = segment_distance(a, b, c, d)
      if distance <= JOIN_TOLERANCE {
        return true
      }
      if distance > reach {
        continue
      }
      // Either way round the chain from one to the other.
      let first = @cmp.minimum(index, other)
      let second = @cmp.maximum(index, other)
      let tip = thin(around, first, second, 3.0 * reach, measured) ||
        thin(around, second, first + count, 3.0 * reach, measured)
      if measured.val > MEETING_BUDGET {
        raise Tangled
      }
      if !tip {
        return true
      }
    }
  }
  false
}

///|
/// Whether the closed chain of the sides `around` stays within `link` of itself all the way from its
/// side `from` on to its side `to`, the sides numbered on round the chain: the two are then the sides
/// of one thin tip, such as a trailing edge, or of a thin stretch of the profile, and not two parts
/// of it that touch. One of the two gives way to the side next to it, nearer to the other, when the
/// corner between those lies within `link` of the other, until the two are neighbours. `measured`
/// counts the distances measured, which stops the search above `MEETING_BUDGET`.
fn thin(
  around : Array[(@values.Vec2, @values.Vec2)],
  from : Int32,
  to : Int32,
  link : Double,
  measured : Ref[Int32],
) -> Bool {
  let side = (index : Int32) => around[index % around.length()]
  // Whether the side `starts` begins within `link` of the side `facing`.
  let close = (starts : Int32, facing : Int32) => {
    let (corner, _) = side(starts)
    let (c, d) = side(facing)
    segment_distance(corner, corner, c, d) <= link
  }
  let mut from = from
  let mut to = to
  while to > from + 1 && measured.val <= MEETING_BUDGET {
    measured.val += 2
    if close(from + 1, to) {
      from += 1
    } else if close(to, from) {
      to -= 1
    } else {
      return false
    }
  }
  to <= from + 1
}

///|
/// The distance between two segments of a plane. Ported from `segment_distance` of
/// solidcore/crates/cad-geom/src/profile.rs.
fn segment_distance(
  a : @values.Vec2,
  b : @values.Vec2,
  c : @values.Vec2,
  d : @values.Vec2,
) -> Double {
  let side = (p : @values.Vec2, q : @values.Vec2, r : @values.Vec2) => {
    (q - p).cross(r - p)
  }
  let apart = (s : Double, t : Double) => {
    (s > 0.0 && t < 0.0) || (s < 0.0 && t > 0.0)
  }
  if apart(side(c, d, a), side(c, d, b)) && apart(side(a, b, c), side(a, b, d)) {
    return 0.0
  }
  let to = (p : @values.Vec2, s : @values.Vec2, e : @values.Vec2) => {
    let v = e - s
    let len2 = v.dot(v)
    let t = if len2 > 0.0 {
      ((p - s).dot(v) / len2).clamp(min=0.0, max=1.0)
    } else {
      0.0
    }
    p.dist(s + v.scale(t))
  }
  @cmp.minimum(
    @cmp.minimum(to(a, c, d), to(b, c, d)),
    @cmp.minimum(to(c, a, b), to(d, a, b)),
  )
}

///|
/// The angle between two directions, 0 to pi.
fn turn(before : @values.Vec3, after : @values.Vec3) -> Double {
  @det.atan2(before.cross(after).len(), before.dot(after))
}

///|
/// A profile sampled into a ring.
priv struct Section {
  /// The ring's controls, one for each station.
  controls : Array[@values.Vec3]
  /// The stations at sharp corners.
  sharp : Array[Bool]
}

///|
/// `segments` stations on the closed chain `source`, which turns by `turns` (radians) at its points.
/// A point where it turns by more than `corner_angle` is a station of its own and stays sharp; the
/// first one starts the ring. Between two corners, or once round a chain without any, the stations
/// lie at equal arc lengths.
fn Section::new(
  source : Array[@values.Vec3],
  turns : Array[Double],
  corner_angle : Double,
  segments : Int32,
) -> Section raise Refused {
  let count = source.length()
  let corners = turns.map(turn => turn > corner_angle)
  let first_corner = corners.search_by(corner => corner)
  let smooth = first_corner is None
  let first = first_corner.unwrap_or(0)
  // Once round from the first corner and back onto it.
  let spans = []
  let mut span = []
  for index in 0..<=count {
    let at = (first + index) % count
    span.push(source[at])
    if index > 0 && (corners[at] || index == count) {
      spans.push(span)
      span = [source[at]]
    }
  }
  if spans.length() > segments {
    raise Corners(spans.length())
  }
  let stations = []
  let sharp = []
  let mut controls = []
  let shares = shares(spans, segments)
  for number, span in spans {
    let own = divided(span, shares[number])
    for index in 0..<own.length() {
      sharp.push(index == 0 && !smooth)
    }
    stations.append(own)
    if smooth {
      controls = cyclic(own)
    } else {
      // The span's controls end on the next corner, which the next span starts with.
      own.push(span[span.length() - 1])
      controls.append(fixed_ends(own))
    }
  }
  let crowded = (points : Array[@values.Vec3]) => {
    @geom.Ring::new(points)
    .edges()
    .any(edge => !(edge.0.dist(edge.1) > JOIN_TOLERANCE))
  }
  if stations.length() != segments || crowded(stations) || crowded(controls) {
    raise Crowded
  }
  // Stations in one line have their controls in it too.
  if enclosed(controls) is None {
    raise Collapsed
  }
  { controls, sharp, }
}

///|
/// How many of `segments` each span takes: one each, then the span whose segments are longest takes
/// the next. Among equals the longer span goes first, then the earlier one, so the equal sides of a
/// symmetric profile take equal numbers.
fn shares(spans : Array[Array[@values.Vec3]], segments : Int32) -> Array[Int32] {
  let lengths = spans.map(length)
  let counts = Array::make(spans.length(), 1)
  for _ in spans.length()..<segments {
    let mut widest = 0
    let mut old = lengths[0] / counts[0].to_double()
    for span in 1..<spans.length() {
      let width = lengths[span] / counts[span].to_double()
      if width > old * (1.0 + 1.0e-9) ||
        (
          width >= old * (1.0 - 1.0e-9) &&
          lengths[span] > lengths[widest] * (1.0 + 1.0e-9)
        ) {
        widest = span
        old = width
      }
    }
    counts[widest] += 1
  }
  counts
}

///|
/// `count` points on a polyline at equal arc lengths, from its first point; its last point is left
/// to whatever follows.
fn divided(points : Array[@values.Vec3], count : Int32) -> Array[@values.Vec3] {
  let total = length(points)
  let out = []
  let mut walked = 0.0
  let mut at = 0
  let last = points.length() - 2
  for step in 0..<count {
    let target = total * step.to_double() / count.to_double()
    while at <= last {
      let way = points[at + 1] - points[at]
      let long = way.len()
      // The last chord takes whatever rounding left over.
      if walked + long >= target || at == last {
        let along = if long > 0.0 {
          @cmp.minimum((target - walked) / long, 1.0)
        } else {
          0.0
        }
        out.push(points[at] + way.scale(along))
        break
      }
      walked += long
      at += 1
    }
  }
  out
}

///|
/// Solve `c[i-1] + 4 c[i] + c[i+1] = right[i]` with nothing before the first unknown and nothing
/// after the last, by elimination along the diagonal. The pivots stay above 3.7.
fn solved(right : Array[@values.Vec3]) -> Array[@values.Vec3] {
  let uppers = []
  let mut upper = 0.0
  let mut before = @values.vec3(0, 0, 0)
  for i in 0..<right.length() {
    let pivot = 4.0 - upper
    before = (right[i] - before).over(pivot)
    right[i] = before
    upper = 1.0 / pivot
    uppers.push(upper)
  }
  let mut after = @values.vec3(0, 0, 0)
  for i = right.length() - 1; i >= 0; i = i - 1 {
    after = right[i] - after.scale(uppers[i])
    right[i] = after
  }
  right
}

///|
/// The controls of a span from one sharp corner to the next, without the last: the curve passes
/// through `stations`, whose first and last are the corners and their own controls.
fn fixed_ends(stations : Array[@values.Vec3]) -> Array[@values.Vec3] {
  let last = stations.length() - 1
  let right = Array::makei(last - 1, i => stations[i + 1].scale(6.0))
  if !right.is_empty() {
    right[0] = right[0] - stations[0]
    right[last - 2] = right[last - 2] - stations[last]
  }
  [stations[0], ..solved(right)]
}

///|
/// The controls of a ring without corners whose curve passes through `stations`. The first control is
/// found last: the others are solved once without it and once for its share.
fn cyclic(stations : Array[@values.Vec3]) -> Array[@values.Vec3] {
  let rest = stations.length() - 1
  let without = solved(Array::makei(rest, i => stations[i + 1].scale(6.0)))
  // Each of the two neighbours of the first control has one of it on its right-hand side.
  let right = Array::make(rest, 0.0)
  right[0] -= 1.0
  right[rest - 1] -= 1.0
  let share = solved(right.map(x => @values.vec3(x, 0, 0)))
  let control = (stations[0].scale(6.0) - (without[0] + without[rest - 1])).over(
    4.0 + (share[0].x + share[rest - 1].x),
  )
  let out = [control]
  for i in 0..<rest {
    out.push(without[i] + control.scale(share[i].x))
  }
  out
}
