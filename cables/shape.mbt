// The shape that a cable of a set length takes through its anchors: the curve of the least bending
// that goes through each anchor, holds each length, and leaves an anchor along its direction where
// it has one. A tied anchor holds the lengths of the spans at both its sides; one the cable slides
// through holds only their sum. Without twist, weight or thickness. Ported from
// `crates/feature-route/src/shape.rs`.

///|
/// How far the cable turns between two points that the arcs of its body go through, in radians.
pub const SWEEP_ARC_TURN : Double = 0.2

///|
/// The most pieces a whole route is solved in.
pub const MAX_SEGMENTS : Int32 = 1024

///|
/// The pieces it is solved in unless told otherwise, and the steps after which the solve gives up.
const SEGMENTS : Int32 = 160

///|
const MAX_STEPS : Int32 = 200

///|
/// An anchor of a route at a pose. `direction`: the way the cable goes there, from the first anchor
/// towards the last, of any length above 0.
pub(all) struct Anchor {
  point : @values.Vec3
  slides : Bool
  direction : @values.Vec3?
}

///|
/// A span of a shape, from its anchor to the next.
pub struct SpanShape {
  /// The cable's length on it.
  length : Double
  /// The middle of the cable, a point at each end of a piece.
  points : Array[@values.Vec3]
  /// Each piece's way.
  priv ways : Array[@values.Vec3]
}

///|
/// The way of a vector, of length 1. `None` for one of no length or that isn't finite.
pub fn unit_way(d : @values.Vec3) -> @values.Vec3? {
  if d.normalized() is Some(u) && u.is_finite() {
    Some(u)
  } else {
    None
  }
}

///|
/// A span through points that were kept. `None` where two that follow each other are one, and for
/// fewer than two.
pub fn SpanShape::through(
  length : Double,
  points : Array[@values.Vec3],
) -> SpanShape? {
  if points.length() < 2 {
    return None
  }
  let ways = []
  for i in 1..<points.length() {
    guard unit_way(points[i] - points[i - 1]) is Some(way) else { return None }
    ways.push(way)
  }
  Some({ length, points, ways, })
}

///|
/// Whether the span is as long as its anchors are apart.
fn SpanShape::pulled_straight(self : SpanShape) -> Bool {
  let reach = (self.points[self.points.length() - 1] - self.points[0]).len()
  self.length - reach <= 1.0e-7 * most(self.length, 1.0e-9)
}

///|
/// A cable's shape at a pose.
pub struct Shape {
  spans : Array[SpanShape]
  /// Its bending: 0 for a straight cable.
  energy : Double
  steps : Int32
  /// Some span is pulled straight.
  taut : Bool
}

///|
/// A shape that was kept, to start the next one from.
pub fn Shape::of_spans(spans : Array[SpanShape]) -> Shape {
  { spans, energy: 0.0, steps: 0, taut: false, }
}

///|
/// Why there is no shape.
#derive(Eq, @debug.Debug)
pub(all) suberror ShapeError {
  /// The anchors or lengths can't be used, in words.
  Invalid(String)
  /// The anchors of these spans, one or some joined by sliding anchors, are farther apart than the
  /// cable between them is long.
  TooShort(first~ : Int32, last~ : Int32, by~ : Double)
  /// The solve didn't settle: how far the cable still misses.
  Unsettled(steps~ : Int32, miss~ : Double)
  /// The span is pulled straight, so the cable can't leave this anchor along its direction.
  Straightened(span~ : Int32, anchor~ : Int32)
  /// A wall can't be leaned on, in words.
  Wall(String)
}

///|
/// A place where the cable bends, between two pieces.
pub struct Bend {
  span : Int32
  /// Which of the span's points.
  node : Int32
  at : @values.Vec3
  radius : Double
}

///|
/// Where two parts of a cable come nearer than it is thick.
pub struct Contact {
  /// The span and piece of each.
  first : (Int32, Int32)
  second : (Int32, Int32)
  /// From middle to middle.
  distance : Double
  at : @values.Vec3
}

///|
/// All points, from the first anchor to the last.
pub fn Shape::points(self : Shape) -> Array[@values.Vec3] {
  let out = []
  for span in self.spans {
    for i, p in span.points {
      if i > 0 || out.is_empty() {
        out.push(p)
      }
    }
  }
  out
}

///|
pub fn Shape::length(self : Shape) -> Double {
  let mut sum = 0.0
  for s in self.spans {
    sum += s.length
  }
  sum
}

///|
/// Every bend in the order of the route, with the radius of the circle through its turn.
pub fn Shape::bends(self : Shape) -> Array[Bend] {
  let out = []
  let mut previous : (@values.Vec3, Double)? = None
  for s, span in self.spans {
    // Two anchors at one place: no way to compare.
    if !(span.length > 0.0) {
      continue
    }
    let h = span.length / span.ways.length().to_double()
    for i, t in span.ways {
      if previous is Some((before, h_before)) {
        let turn = @det.atan2(before.cross(t).len(), before.dot(t))
        let half = @det.sin(0.5 * turn)
        if half > 0.0 {
          out.push({
            span: s,
            node: i,
            at: span.points[i],
            radius: 0.25 * (h + h_before) / half,
          })
        }
      }
      previous = Some((t, h))
    }
  }
  out
}

///|
/// The tightest bend, when the cable bends.
pub fn Shape::tightest(self : Shape) -> Bend? {
  let mut best : Bend? = None
  for b in self.bends() {
    if !(best is Some(old) && old.radius <= b.radius) {
      best = Some(b)
    }
  }
  best
}

///|
/// Arcs and lines through points, along the way given at each: two arcs between each pair. `None`
/// where no two arcs join a pair.
fn biarcs(
  points : Array[@values.Vec3],
  ways : Array[@values.Vec3],
) -> Array[@geom.PathSpan]? {
  let out = []
  for i in 0..<(points.length() - 1) {
    if !((points[i + 1] - points[i]).len() > 0.0) {
      continue
    }
    guard @geom.biarc(points[i], ways[i], points[i + 1], ways[i + 1])
      is Some((a, b)) else {
      return None
    }
    out.push(a)
    out.push(b)
  }
  Some(out)
}

///|
/// The middle of the cable as arcs and lines that join tangent, to sweep its body along. Points are
/// kept at the anchors and where the cable has turned by `turn` since the last; what turns less than
/// a fifth of that between two is a line. `None` where it turns too much between two.
pub fn Shape::arcs(self : Shape, turn : Double) -> Array[@geom.PathSpan]? {
  let turn = if turn > 0.0 { turn } else { 0.05 }
  let points = self.points()
  let pieces = []
  for s in self.spans {
    pieces.append(s.ways)
  }
  let turn_at = (k : Int32) => {
    if k > 0 && k < pieces.length() {
      @geom.vector_angle_between(pieces[k - 1], pieces[k], ZERO_SQUARE).unwrap_or(
        0.0,
      )
    } else {
      0.0
    }
  }
  // The points kept, and the turn from each to the next.
  let kept = [0]
  let turned : Array[Double] = []
  let mut offset = 0
  let mut since = 0.0
  for span in self.spans {
    let n = span.ways.length()
    for j in 1..<=n {
      let k = offset + j
      if k > 1 {
        since += least(turn_at(k - 1), PI)
      }
      if j == n || since >= turn {
        // One piece alone before an anchor would bend past its way and back: it joins what was
        // before it.
        if j == n && j > 1 && kept[kept.length() - 1] == k - 1 {
          ignore(kept.pop())
          since += turned.pop().unwrap_or(0.0)
        }
        kept.push(k)
        turned.push(since)
        since = 0.0
      }
    }
    offset += n
  }
  let straight = turned.map(t => t < 0.2 * turn)
  let at = []
  let ways = []
  for i, k in kept {
    let chord = (a : Int32, b : Int32) => {
      unit_way(points[kept[b]] - points[kept[a]])
    }
    // Beside a line, along it.
    let line = if i > 0 && straight[i - 1] {
      chord(i - 1, i)
    } else if i < straight.length() && straight[i] {
      chord(i, i + 1)
    } else {
      None
    }
    let before = if k > 0 { Some(pieces[k - 1]) } else { None }
    let after = if k < pieces.length() { Some(pieces[k]) } else { None }
    let cable = match (before, after) {
      (Some(b), Some(a)) =>
        match unit_way(b + a) {
          None => Some(a)
          way => way
        }
      (Some(d), None) | (None, Some(d)) => Some(d)
      (None, None) => None
    }
    let way = if line is None { cable } else { line }
    if way is Some(way) {
      at.push(points[k])
      ways.push(way)
    }
  }
  let out : Array[@geom.PathSpan] = []
  for i in 0..<(at.length() - 1) {
    let (a, b) = (at[i], at[i + 1])
    if i < straight.length() && straight[i] {
      if (b - a).len() > 0.0 {
        out.push(Line(a~, b~))
      }
    } else {
      guard biarcs([a, b], [ways[i], ways[i + 1]]) is Some(arcs) else {
        return None
      }
      out.append(arcs)
    }
  }
  Some(out)
}

///|
/// Where two parts of the cable come nearest, when that is nearer than `diameter`. Parts less than
/// two diameters apart along it are one bend and not told.
pub fn Shape::closest_contact(self : Shape, diameter : Double) -> Contact? {
  if !(@values.is_finite(diameter) && diameter > 0.0) {
    return None
  }
  let pieces : Array[((Int32, Int32), @values.Vec3, @values.Vec3, Double)] = []
  let mut along = 0.0
  for s, span in self.spans {
    let h = span.length / span.ways.length().to_double()
    for i in 0..<(span.points.length() - 1) {
      pieces.push(((s, i), span.points[i], span.points[i + 1], along + 0.5 * h))
      along += h
    }
  }
  let mut best : Contact? = None
  for pair in near_pairs(pieces, diameter) {
    let (first, a0, a1, sa) = pieces[pair.0]
    let (second, b0, b1, sb) = pieces[pair.1]
    if sb - sa <= 2.0 * diameter {
      continue
    }
    let (distance, at) = segment_distance(a0, a1, b0, b1)
    if distance < diameter && !(best is Some(b) && b.distance <= distance) {
      best = Some({ first, second, distance, at, })
    }
  }
  best
}

///|
/// The pairs of pieces, in order, whose boxes are within `reach` of each other.
fn near_pairs(
  pieces : Array[((Int32, Int32), @values.Vec3, @values.Vec3, Double)],
  reach : Double,
) -> Array[(Int32, Int32)] {
  let lows = pieces.map(p => {
    [least(p.1.x, p.2.x), least(p.1.y, p.2.y), least(p.1.z, p.2.z)]
  })
  let highs = pieces.map(p => {
    [most(p.1.x, p.2.x), most(p.1.y, p.2.y), most(p.1.z, p.2.z)]
  })
  let mut size = reach
  let mut axis = 0
  let mut widest = -1.0
  for a in 0..<3 {
    let mut lo = @double.infinity
    let mut hi = @double.neg_infinity
    for i in 0..<pieces.length() {
      lo = least(lo, lows[i][a])
      hi = most(hi, highs[i][a])
      size = most(size, most(lows[i][a].abs(), highs[i][a].abs()))
    }
    if hi - lo >= widest {
      widest = hi - lo
      axis = a
    }
  }
  let pad = reach + 1.0e-9 * (1.0 + size)
  let order = Array::makei(pieces.length(), i => i)
  order.sort_by((i, j) => lows[i][axis].compare(lows[j][axis]))
  let pairs = []
  for p, i in order {
    for q in (p + 1)..<order.length() {
      let j = order[q]
      if lows[j][axis] > highs[i][axis] + pad {
        break
      }
      let mut near = true
      for a in 0..<3 {
        if lows[j][a] > highs[i][a] + pad || lows[i][a] > highs[j][a] + pad {
          near = false
        }
      }
      if near {
        pairs.push(if i < j { (i, j) } else { (j, i) })
      }
    }
  }
  pairs.sort()
  pairs
}

///|
/// How far two straight pieces are apart, and the middle between their nearest points.
fn segment_distance(
  p0 : @values.Vec3,
  p1 : @values.Vec3,
  q0 : @values.Vec3,
  q1 : @values.Vec3,
) -> (Double, @values.Vec3) {
  let unit = (v : Double) => least(1.0, most(0.0, v))
  let d1 = p1 - p0
  let d2 = q1 - q0
  let r = p0 - q0
  let a = d1.dot(d1)
  let e = d2.dot(d2)
  let f = d2.dot(r)
  let (s, t) = if a <= 1.0e-300 && e <= 1.0e-300 {
    (0.0, 0.0)
  } else if a <= 1.0e-300 {
    (0.0, unit(f / e))
  } else {
    let c = d1.dot(r)
    if e <= 1.0e-300 {
      (unit(-c / a), 0.0)
    } else {
      let b = d1.dot(d2)
      let denom = a * e - b * b
      let s = if denom > 1.0e-300 { unit((b * f - c * e) / denom) } else { 0.0 }
      let t = (b * s + f) / e
      if t < 0.0 {
        (unit(-c / a), 0.0)
      } else if t > 1.0 {
        (unit((b - c) / a), 1.0)
      } else {
        (s, t)
      }
    }
  }
  let cp = p0 + d1.scale(s)
  let cq = q0 + d2.scale(t)
  ((cp - cq).len(), (cp + cq).scale(0.5))
}

///|
/// The length of each span of a cable that was cut to `cut`: how far its anchors are apart, and of
/// what is spare a share as large. `None` when the cut is too short.
pub fn lengths_for_cut(
  points : Array[@values.Vec3],
  cut : Double,
) -> Array[Double]? {
  if points.length() < 2 ||
    !points.all(p => p.is_finite()) ||
    !@values.is_finite(cut) {
    return None
  }
  let chords = spans_of(points).map(s => s.1)
  let mut total = 0.0
  for c in chords {
    total += c
  }
  if cut < total {
    return None
  }
  let spare = cut - total
  if total == 0.0 {
    return Some(chords.map(_ => cut / chords.length().to_double()))
  }
  Some(chords.map(c => c + spare * c / total))
}

///|
/// What a cable leans on: it stays where the clearance isn't below 0.
pub(all) enum Wall {
  /// The normal is on the cable's side.
  Plane(point~ : @values.Vec3, normal~ : @values.Vec3)
  /// The cable stays outside.
  Cylinder(origin~ : @values.Vec3, axis~ : @values.Vec3, radius~ : Double)
}

///|
/// From a cylinder's axis square to a point.
fn off_axis(
  p : @values.Vec3,
  origin : @values.Vec3,
  axis : @values.Vec3,
) -> @values.Vec3 {
  p - origin - axis.scale((p - origin).dot(axis))
}

///|
pub fn Wall::clearance(self : Wall, p : @values.Vec3) -> Double {
  match self {
    Plane(point~, normal~) => (p - point).dot(normal)
    Cylinder(origin~, axis~, radius~) =>
      off_axis(p, origin, axis).len() - radius
  }
}

///|
/// The normal nearest to a point. `None` on a cylinder's axis.
pub fn Wall::outward(self : Wall, p : @values.Vec3) -> @values.Vec3? {
  match self {
    Plane(normal~, ..) => Some(normal)
    Cylinder(origin~, axis~, ..) => off_axis(p, origin, axis).normalized()
  }
}

///|
/// Where a cable touches its wall.
pub struct Touch {
  span : Int32
  node : Int32
  at : @values.Vec3
}

///|
/// Solve the shape through anchors, a length for each span; between sliding anchors only the sum is
/// held. `seed`: the shape at a pose nearby, whose side a loop stays on.
pub fn shape(
  anchors : Array[Anchor],
  lengths : Array[Double],
  seed? : Shape,
  segments~ : Int32 = SEGMENTS,
  max_steps~ : Int32 = MAX_STEPS,
) -> Shape raise ShapeError {
  let spans = anchors.length() - 1
  if spans < 1 || lengths.length() != spans {
    raise Invalid("a route needs two anchors and one length a span")
  }
  // Spans joined by sliding anchors.
  let runs : Array[Array[Int32]] = []
  for s in 0..<spans {
    if s > 0 && anchors[s].slides {
      runs[runs.length() - 1].push(s)
    } else {
      runs.push([s])
    }
  }
  runs.retain(r => r.length() > 1)
  let solve = (lengths : Array[Double], seed : Shape?) => {
    tied(anchors, lengths, seed, segments, max_steps)
  }
  if runs.is_empty() {
    return solve(lengths, seed)
  }
  if !lengths.all(l => @values.is_finite(l)) ||
    !anchors.all(a => a.point.is_finite()) {
    raise Invalid("anchors and lengths must be finite, lengths not below 0")
  }
  let chord = (s : Int32) => (anchors[s + 1].point - anchors[s].point).len()
  let sum = (list : Array[Double]) => {
    let mut out = 0.0
    for v in list {
      out += v
    }
    out
  }
  // Each run's share: the seed's where it fits the sum, or by how far the anchors are apart.
  let share = lengths.copy()
  for run in runs {
    let held = sum(run.map(s => lengths[s]))
    let reach = sum(run.map(chord))
    if reach > held * (1.0 + 1.0e-12) {
      raise TooShort(first=run[0], last=run[run.length() - 1], by=reach - held)
    }
    let fits = (list : Array[Double]) => {
      let mut ok = true
      for i, s in run {
        if !(list[i] >= chord(s)) {
          ok = false
        }
      }
      ok
    }
    let even = () => {
      if reach > 0.0 {
        run.map(s => chord(s) + (held - reach) * chord(s) / reach)
      } else {
        run.map(_ => held / run.length().to_double())
      }
    }
    let given = run.map(s => lengths[s])
    let old = if seed is Some(sh) && sh.spans.length() == spans {
      Some(run.map(s => sh.spans[s].length))
    } else {
      None
    }
    let chosen = if old is Some(old) && fits(old) && sum(old) > 0.0 {
      let whole = sum(old)
      let scaled = old.map(l => l * held / whole)
      if fits(scaled) {
        scaled
      } else {
        even()
      }
    } else if fits(given) {
      given
    } else {
      even()
    }
    for i, s in run {
      share[s] = chosen[i]
    }
  }
  // Move length between neighbours, a pair at a time, to where the cable bends least: a
  // golden-section search in which each trial is a solve from the best shape so far.
  let mut best = solve(share, seed)
  let mut steps = best.steps
  let gold = 0.6180339887498948
  for _ in 0..<8 {
    let mut moved = false
    for run in runs {
      for r in 0..<(run.length() - 1) {
        let (s, t) = (run[r], run[r + 1])
        let total = share[s] + share[t]
        let mut lo = chord(s)
        let mut hi = total - chord(t)
        if !(hi - lo > 1.0e-9 * most(total, 1.0)) {
          continue
        }
        let start = best
        let trial = (x : Double, from : Shape?) => {
          let ls = share.copy()
          ls[s] = x
          ls[t] = total - x
          let from = match from {
            None => start
            Some(from) => from
          }
          let found = Some(solve(ls, Some(from))) catch { _ => None }
          if found is Some(found) {
            steps += found.steps
          }
          found
        }
        let energy = (sh : Shape?) => {
          match sh {
            Some(sh) => sh.energy
            None => @double.infinity
          }
        }
        let mut x1 = hi - gold * (hi - lo)
        let mut x2 = lo + gold * (hi - lo)
        let mut f1 = trial(x1, None)
        let mut f2 = trial(x2, None)
        for _ in 0..<40 {
          if hi - lo <= 1.0e-5 * most(total, 1.0) {
            break
          }
          if energy(f1) <= energy(f2) {
            hi = x2
            x2 = x1
            f2 = f1
            x1 = hi - gold * (hi - lo)
            f1 = trial(x1, f2)
          } else {
            lo = x1
            x1 = x2
            f1 = f2
            x2 = lo + gold * (hi - lo)
            f2 = trial(x2, f1)
          }
        }
        // And the ends, where a span is pulled straight.
        let mut found : Shape? = None
        for
          one in [f1, f2, trial(chord(s), None), trial(total - chord(t), None)] {
          if one is Some(sh) && !(found is Some(old) && old.energy <= sh.energy) {
            found = one
          }
        }
        if found is Some(found) &&
          found.energy < best.energy - 1.0e-12 * (best.energy.abs() + 1.0e-12) {
          share[s] = found.spans[s].length
          share[t] = found.spans[t].length
          best = found
          moved = true
        }
      }
    }
    if !moved {
      break
    }
  }
  { ..best, steps, }
}

///|
/// The size of a cable that tolerances go by: its length, wherever it is.
fn cable_scale(lengths : Array[Double]) -> Double {
  let mut sum = 0.0
  for l in lengths {
    sum += l
  }
  most(sum, 1.0e-9)
}

///|
/// The point, but for the anchors, that is deepest in the wall: its span, its place there and its
/// clearance, when it is below 0.
fn deepest(shape : Shape, wall : Wall, scale : Double) -> (Int32, Int32)? {
  let mut best : (Int32, Int32, Double)? = None
  for s, span in shape.spans {
    for i in 1..<(span.points.length() - 1) {
      let c = wall.clearance(span.points[i])
      if !(best is Some(b) && b.2 <= c) {
        best = Some((s, i, c))
      }
    }
  }
  if best is Some((s, i, c)) && c < -1.0e-7 * scale {
    Some((s, i))
  } else {
    None
  }
}

///|
/// The shape with every length held.
fn tied(
  anchors : Array[Anchor],
  lengths : Array[Double],
  seed : Shape?,
  segments : Int32,
  max_steps : Int32,
) -> Shape raise ShapeError {
  let problem = Problem::new(anchors, lengths, seed, segments, max_steps, None)
  let state = problem.start(seed)
  let steps = problem.solve(state, max_steps)
  problem.shape(state, steps)
}

///|
let stretch_refused : String = "the cable would take the wall along a stretch (a contact interval): one touch cannot hold it"

///|
/// The shape of a cable that leans on a wall, and where it touches it, `None` for one that stays
/// clear. One point is held to the wall, and only while the wall pushes: what would touch along a
/// stretch, or with a sliding anchor, is refused in words.
pub fn shape_on_wall(
  anchors : Array[Anchor],
  lengths : Array[Double],
  wall : Wall,
  seed? : Shape,
  segments~ : Int32 = SEGMENTS,
  max_steps~ : Int32 = MAX_STEPS,
) -> (Shape, Touch?) raise ShapeError {
  let wall : Wall = match wall {
    Plane(point~, normal~) => {
      guard unit_way(normal) is Some(normal) else {
        raise Wall("a wall's normal has no length")
      }
      Plane(point~, normal~)
    }
    Cylinder(origin~, axis~, radius~) => {
      if !(@values.is_finite(radius) && radius >= 0.0) {
        raise Wall("a wall's radius must be a finite mm not below 0")
      }
      guard unit_way(axis) is Some(axis) else {
        raise Wall("a wall's axis has no length")
      }
      Cylinder(origin~, axis~, radius~)
    }
  }
  let scale = cable_scale(lengths)
  if anchors.any(a => wall.clearance(a.point) < -1.0e-7 * scale) {
    raise Wall(
      "the wall passes through an anchor: the clamp is not the cable's to move",
    )
  }
  let free = shape(anchors, lengths, seed?, segments~, max_steps~)
  guard deepest(free, wall, scale) is Some(first) else { return (free, None) }
  for i in 1..<(anchors.length() - 1) {
    if anchors[i].slides {
      raise Wall(
        "a wall across a sliding anchor's spans is not solved yet: the sliding share and the lean are one problem",
      )
    }
  }
  let mut held = first
  for _ in 0..<9 {
    let problem = Problem::new(
      anchors,
      lengths,
      Some(free),
      segments,
      max_steps,
      Some((wall, held)),
    ) catch {
      Invalid(why) => raise Wall(why)
      e => raise e
    }
    let state = problem.start(Some(free))
    let steps = problem.solve(state, max_steps)
    let solved = problem.shape(state, steps)
    if state.reaction > 1.0e-9 * scale {
      raise Wall("the wall's hold on the cable would pull it onto the wall")
    }
    guard deepest(solved, wall, scale) is Some(next) else {
      let (span, node) = held
      return (
        solved,
        Some({ span, node, at: solved.spans[span].points[node], }),
      )
    }
    if next == held {
      break
    }
    held = next
  }
  raise Wall(stretch_refused)
}
