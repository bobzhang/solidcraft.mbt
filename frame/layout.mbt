// Ported from crates/doc/src/frame_layout.rs: a frame's laying order. The members in one sketch
// plane that meet form a group, the members on a group's outline are outer, and a fabricator lays
// them outer first, then inner, squarest first. `plan` then decides what happens at each point: the
// corner, the ends cut to fit, the overrides. Pure geometry on straight members.

///|
/// A member's plane: (normal, sketch x) for a line of a 2D sketch, none otherwise.
pub type MemberPlane = (@values.Vec3, @values.Vec3)?

///|
/// One member's place in the laying order.
#derive(Eq, @debug.Debug)
pub(all) struct Rank {
  /// A line from `ranks`; a piece (into `Plan::pieces`) in `Plan::ranks`.
  who : Int32
  /// Its group's place in the laying order; the members in no group plane share the one after the
  /// last.
  group : Int32
  outer : Bool
  /// An outer member that runs against its line: the outline runs anticlockwise, seen from the
  /// sketch's front.
  reverse : Bool
}

///|
/// Two unit directions whose cross product is shorter than this are parallel.
const PARALLEL : Double = 1.0e-6

///|
/// One straight member of a group: its nodes are its two ends and the points on its middle where
/// other members end or cross, in order along it.
priv struct Line {
  who : Int32
  nodes : Array[Int32]
  dir : @values.Vec3
  length : Double
}

///|
priv struct Group {
  lines : Array[Line]
  /// The sketch's x and y axes, from the first-drawn line of the group's plane.
  x : @values.Vec3
  y : @values.Vec3
}

///|
/// A place in an order: compared first to last.
type Key = (Int32, Int32)

///|
fn compare_keys(a : Key, b : Key) -> Int32 {
  let c = a.0.compare(b.0)
  if c != 0 {
    c
  } else {
    a.1.compare(b.1)
  }
}

///|
/// Hundredths of a degree off an axis, then a place in the drawing order.
type Tie = (Int64, Key)

///|
fn compare_ties(a : Tie, b : Tie) -> Int32 {
  let c = a.0.compare(b.0)
  if c != 0 {
    c
  } else {
    compare_keys(a.1, b.1)
  }
}

///|
/// Every member in laying order: each planar group's members, groups by their longest member, then
/// the members in no group plane, longest first.
pub fn ranks(
  members : Array[Member],
  planes : Array[MemberPlane],
  drawn : Array[Int32],
) -> Array[Rank] {
  laying(members, planes, drawn).0
}

///|
fn length_of(members : Array[Member], m : Int32) -> Double {
  match members.get(m) {
    Some(s) => s.a.dist(s.b)
    None => 0.0
  }
}

///|
/// `ranks`, and each laid group's sketch x: a member is in a group when its rank's group indexes
/// these.
fn laying(
  members : Array[Member],
  planes : Array[MemberPlane],
  drawn : Array[Int32],
) -> (Array[Rank], Array[@values.Vec3]) {
  // Everything is worked in drawing order, so the pick order never matters.
  let key = (m : Int32) => (drawn.get(m).unwrap_or(m), m)
  let order = stable_sort(Array::makei(members.length(), i => i), (a, b) => {
    compare_keys(key(a), key(b))
  })
  let length = (m : Int32) => {
    let l = length_of(members, m)
    if @values.is_finite(l) {
      l
    } else {
      0.0
    }
  }
  let points = Points::none()
  let groups : Array[Group] = []
  for set in plane_sets(members, planes, order) {
    let (normal, x, ms) = set
    let y = normal.cross(x)
    for lines in connected(graph(members, ms, points)) {
      groups.push({ lines, x, y, })
    }
  }
  let longest = (g : Int32) => {
    groups[g].lines.fold(init=0.0, (l, line) => fmax(l, line.length))
  }
  let first = (g : Int32) => {
    let mut best : Key = (LAST, LAST)
    for l in groups[g].lines {
      let k = key(l.who)
      if compare_keys(k, best) < 0 {
        best = k
      }
    }
    best
  }
  let laid = longest_first(Array::makei(groups.length(), i => i), longest, (
    a,
    b,
  ) => compare_keys(first(a), first(b)))
  let out : Array[Rank] = []
  let grouped = Array::make(members.length(), false)
  for gi, g in laid {
    let group = groups[g]
    for place in group_order(group, key, points.at) {
      let line = group.lines[place.0]
      grouped[line.who] = true
      out.push({ who: line.who, group: gi, outer: place.1, reverse: place.2, })
    }
  }
  let rest = order.filter(m => !grouped[m])
  for m in longest_first(rest, length, (a, b) => compare_keys(key(a), key(b))) {
    out.push({ who: m, group: laid.length(), outer: false, reverse: false, })
  }
  (out, laid.map(g => groups[g].x))
}

///|
/// The planar members in sets that lie in one plane (whichever way their sketches face), each with
/// the first-drawn member's unit normal and sketch x. A member with a non-finite or degenerate line
/// or plane is in none.
fn plane_sets(
  members : Array[Member],
  planes : Array[MemberPlane],
  order : Array[Int32],
) -> Array[(@values.Vec3, @values.Vec3, Array[Int32])] {
  // (normal, x, a point on it, members)
  let sets : Array[(@values.Vec3, @values.Vec3, @values.Vec3, Array[Int32])] = []
  for m in order {
    guard members.get(m) is Some(s) else { continue }
    guard planes.get(m) is Some(Some((n, x))) else { continue }
    let len = s.a.dist(s.b)
    if !s.a.is_finite() ||
      !s.b.is_finite() ||
      !@values.is_finite(len) ||
      len <= 2.0 * CORNER_TOL ||
      !x.is_finite() {
      continue
    }
    guard n.normalized() is Some(n) else { continue }
    let on = (pn : @values.Vec3, p0 : @values.Vec3) => {
      n.cross(pn).len() <= PARALLEL &&
      (s.a - p0).dot(pn).abs() <= CORNER_TOL &&
      (s.b - p0).dot(pn).abs() <= CORNER_TOL
    }
    match sets.iter().find_first(set => on(set.0, set.2)) {
      Some(set) => set.3.push(m)
      None => {
        let x = match (x - n.scale(x.dot(n))).normalized() {
          Some(x) => x
          None =>
            match @geom.Vec3Geom::any_perp(n).normalized() {
              Some(x) => x
              None => continue
            }
        }
        sets.push((n, x, s.a, [m]))
      }
    }
  }
  sets.map(s => (s.0, s.1, s.3))
}

///|
/// The points where members meet: points within `CORNER_TOL` of one already found are that one.
priv struct Points {
  at : Array[@values.Vec3]
  grid : Map[(Int64, Int64, Int64), Array[Int32]]
}

///|
fn Points::none() -> Points {
  { at: [], grid: Map([]), }
}

///|
fn Points::node(self : Points, p : @values.Vec3) -> Int32 {
  let cell = cell_of(p, CORNER_TOL)
  for i in around_cell(self.grid, cell) {
    if self.at[i].dist(p) <= CORNER_TOL {
      return i
    }
  }
  let i = self.at.length()
  self.at.push(p)
  file_in(self.grid, cell, i)
  i
}

///|
/// The lines of the members `ms` (one plane's, in drawing order), each with its nodes: its ends, the
/// other members' ends on its middle (a touch) and the points where its middle crosses another's.
fn graph(
  members : Array[Member],
  ms : Array[Int32],
  points : Points,
) -> Array[Line] {
  graph_of(members, ms, points, candidate_pairs)
}

///|
/// `graph`, looking at the pairs `pairs` finds.
fn graph_of(
  members : Array[Member],
  ms : Array[Int32],
  points : Points,
  pairs : (Array[(Int32, @values.Vec3, @values.Vec3)]) -> Array[(Int32, Int32)],
) -> Array[Line] {
  let ends = ms.map(m => (m, members[m].a, members[m].b))
  let nodes = ends.map(e => {
    let na = points.node(e.1)
    (na, points.node(e.2))
  })
  let middles : Array[Array[(Double, Int32)]] = Array::makei(ends.length(), _ => {
    []
  })
  // A point is on a line's middle when within CORNER_TOL of it and not of its ends.
  let on_middle = (p : @values.Vec3, a : @values.Vec3, b : @values.Vec3) => {
    dist_to_seg(p, a, b) <= CORNER_TOL &&
    p.dist(a) > CORNER_TOL &&
    p.dist(b) > CORNER_TOL
  }
  // Only the pairs whose boxes may touch are looked at, in (i, j) order, so the points are found in
  // the same order as when every pair was.
  for pair in pairs(ends) {
    let (i, j) = pair
    let (_, a1, b1) = ends[i]
    let (_, a2, b2) = ends[j]
    if apart(a1, b1, a2, b2) {
      continue
    }
    let (na1, nb1) = nodes[i]
    let (na2, nb2) = nodes[j]
    guard (b1 - a1).normalized() is Some(d1) else { continue }
    guard (b2 - a2).normalized() is Some(d2) else { continue }
    // One's end on the other's middle.
    let touches = (
      p : @values.Vec3,
      n : Int32,
      on : Int32,
      a : @values.Vec3,
      b : @values.Vec3,
      d : @values.Vec3,
    ) => if on_middle(p, a, b) { middles[on].push(((p - a).dot(d), n)) }
    touches(a2, na2, i, a1, b1, d1)
    touches(b2, nb2, i, a1, b1, d1)
    touches(a1, na1, j, a2, b2, d2)
    touches(b1, nb1, j, a2, b2, d2)
    // Two middles crossing: where the two lines come closest.
    if d1.cross(d2).len() <= PARALLEL {
      continue
    }
    let r = a1 - a2
    let c = d1.dot(d2)
    let e = d1.dot(r)
    let f = d2.dot(r)
    let s = (c * f - e) / (1.0 - c * c)
    let t = (f - c * e) / (1.0 - c * c)
    let p1 = a1 + d1.scale(s)
    let p2 = a2 + d2.scale(t)
    let p = (p1 + p2).scale(0.5)
    if p.is_finite() &&
      p1.dist(p2) <= CORNER_TOL &&
      on_middle(p, a1, b1) &&
      on_middle(p, a2, b2) {
      let n = points.node(p)
      middles[i].push((s, n))
      middles[j].push((t, n))
    }
  }
  let out : Array[Line] = []
  for k, e in ends {
    let (who, a, b) = e
    let (na, nb) = nodes[k]
    guard (b - a).normalized() is Some(dir) else { continue }
    let through = [na]
    for q in stable_sort(middles[k], (p, q) => total_cmp(p.0, q.0)) {
      if q.1 != na && q.1 != nb {
        through.push(q.1)
      }
    }
    through.push(nb)
    out.push({ who, nodes: dedup(through), dir, length: a.dist(b), })
  }
  out
}

///|
/// Whether the boxes of two lines, the first's grown by `CORNER_TOL`, are apart.
fn apart(
  a : @values.Vec3,
  b : @values.Vec3,
  c : @values.Vec3,
  d : @values.Vec3,
) -> Bool {
  let tol = v3(CORNER_TOL, CORNER_TOL, CORNER_TOL)
  let lo = low(a, b) - tol
  let hi = high(a, b) + tol
  let lo2 = low(c, d)
  let hi2 = high(c, d)
  hi2.x < lo.x ||
  hi2.y < lo.y ||
  hi2.z < lo.z ||
  lo2.x > hi.x ||
  lo2.y > hi.y ||
  lo2.z > hi.z
}

///|
/// The pairs of lines `(i, j)`, `i < j`, in that order, whose boxes (grown by `CORNER_TOL`) may
/// touch: found by sweeping the boxes along x. A line with a coordinate not finite or very large is
/// paired with every other.
fn candidate_pairs(
  ends : Array[(Int32, @values.Vec3, @values.Vec3)],
) -> Array[(Int32, Int32)] {
  let slack = 2.0 * CORNER_TOL
  let boxes = []
  let wild = []
  for k, e in ends {
    if indexable(e.1) && indexable(e.2) {
      boxes.push((low(e.1, e.2), high(e.1, e.2), k))
    } else {
      wild.push(k)
    }
  }
  let boxes = stable_sort(boxes, (p, q) => total_cmp(p.0.x, q.0.x))
  let pairs : Array[(Int32, Int32)] = []
  for at, b in boxes {
    let (lo, hi, i) = b
    for next in (at + 1)..<boxes.length() {
      let (lo2, hi2, j) = boxes[next]
      if !(lo2.x <= hi.x + slack) {
        break
      }
      if hi2.y >= lo.y - slack &&
        lo2.y <= hi.y + slack &&
        hi2.z >= lo.z - slack &&
        lo2.z <= hi.z + slack &&
        hi2.x >= lo.x - slack {
        pairs.push(if i < j { (i, j) } else { (j, i) })
      }
    }
  }
  for w in wild {
    for k in 0..<ends.length() {
      if k != w {
        pairs.push(if k < w { (k, w) } else { (w, k) })
      }
    }
  }
  pairs.sort_by(compare_keys)
  dedup(pairs)
}

///|
/// node → the lines through it or ending at it.
fn node_lines(lines : Array[Line]) -> Map[Int32, Array[Int32]] {
  let at : Map[Int32, Array[Int32]] = Map([])
  for k, l in lines {
    for n in l.nodes {
      file_under(at, n, k)
    }
  }
  at
}

///|
fn[T] file_under(at : Map[Int32, Array[T]], n : Int32, k : T) -> Unit {
  match at.get(n) {
    Some(l) => l.push(k)
    None => at[n] = [k]
  }
}

///|
/// The lines in groups joined through shared points, each group in drawing order.
fn connected(lines : Array[Line]) -> Array[Array[Line]] {
  let at = node_lines(lines)
  let group = Array::make(lines.length(), -1)
  let mut count = 0
  for start in 0..<lines.length() {
    if group[start] != -1 {
      continue
    }
    let todo = [start]
    while todo.pop() is Some(k) {
      if group[k] != -1 {
        continue
      }
      group[k] = count
      for n in lines[k].nodes {
        todo.append(at.get(n).unwrap_or([]))
      }
    }
    count += 1
  }
  let out : Array[Array[Line]] = Array::makei(count, _ => [])
  for k, l in lines {
    out[group[k]].push(l)
  }
  out
}

///|
/// The group's lines in laying order, as (line index, outer, reverse).
fn group_order(
  g : Group,
  key : (Int32) -> Key,
  at : Array[@values.Vec3],
) -> Array[(Int32, Bool, Bool)] {
  let length = (k : Int32) => g.lines[k].length
  // Ties: nearer the sketch's X axis, to 0.01°, then drawn first.
  let tie = (k : Int32) => {
    let l = g.lines[k]
    let off = to_degrees(@det.atan2(l.dir.dot(g.y).abs(), l.dir.dot(g.x).abs()))
    (@values.round_half_away(off * 100.0).to_int64(), key(l.who))
  }
  let by_tie = (a : Int32, b : Int32) => compare_ties(tie(a), tie(b))
  let all = Array::makei(g.lines.length(), i => i)
  let (walked, bridges) = outline(g.lines, g.x, g.y, at)
  let order = if walked.iter().all(w => w is None) {
    longest_first(all, length, by_tie) // no closed shape: longest first
  } else {
    let outer = walked.map(w => w is Some(_))
    let at_node = node_lines(g.lines)
    // Inner lines running the full way between two outer ones first, then the other inner lines.
    let between = []
    let inner = []
    for k in all {
      if outer[k] || bridges[k] {
        continue
      }
      let nodes = g.lines[k].nodes
      let on_outer = (n : Int32) => {
        !others(g, at_node, k, n, Some(outer)).is_empty()
      }
      if on_outer(nodes[0]) && on_outer(nodes[nodes.length() - 1]) {
        between.push(k)
      } else {
        inner.push(k)
      }
    }
    let order = longest_first(all.filter(k => outer[k]), length, by_tie)
    let lay = (class : Array[Int32], among : Array[Bool]?) => {
      let off = class.map(k => (squareness(g, at_node, k, among), k))
      let steps = off.map(o => o.0)
      steps.sort()
      for step in dedup(steps) {
        let ks = off.filter(o => o.0 == step).map(o => o.1)
        order.append(longest_first(ks, length, by_tie))
      }
    }
    lay(between, Some(outer))
    lay(inner, None)
    order.append(longest_first(all.filter(k => bridges[k]), length, by_tie))
    order
  }
  order.map(k => (k, walked[k] is Some(_), walked[k] == Some(true)))
}

///|
/// Longest first; a run of items within `EQUAL_LENGTH` of the run's longest is ordered by tie
/// instead.
fn longest_first(
  items : Array[Int32],
  length : (Int32) -> Double,
  tie : (Int32, Int32) -> Int32,
) -> Array[Int32] {
  let items = stable_sort(items, (a, b) => total_cmp(length(b), length(a)))
  let out = []
  let mut from = 0
  while from < items.length() {
    let first = length(items[from])
    let mut to = from + 1
    while to < items.length() && first - length(items[to]) <= EQUAL_LENGTH {
      to += 1
    }
    out.append(stable_sort(items[from:to].to_owned(), tie))
    from = to
  }
  out
}

///|
/// Half-edge: (line, from, to, angle).
type Half = (Int32, Int32, Int32, Double)

///|
/// For each line, Some(reverse) when it is outer, and whether it is a bridge. The lines are cut at
/// their nodes into pieces, the dangling pieces dropped, and the outside of the rest walked
/// anticlockwise about x × y from the lowest point, taking the most clockwise turn at each point; a
/// line runs the way the walk first passes it. A piece the walk runs out along and back is a
/// bridge's, not the outline's. All None with no closed shape.
fn outline(
  lines : Array[Line],
  x : @values.Vec3,
  y : @values.Vec3,
  at : Array[@values.Vec3],
) -> (Array[Bool?], Array[Bool]) {
  let walked : Array[Bool?] = Array::make(lines.length(), None)
  let bridges = Array::make(lines.length(), false)
  let mut pieces : Array[(Int32, Int32, Int32)] = []
  for k, l in lines {
    for i in 1..<l.nodes.length() {
      pieces.push((k, l.nodes[i - 1], l.nodes[i]))
    }
  }
  while true {
    let degree : Map[Int32, Int32] = Map([])
    for p in pieces {
      degree[p.1] = degree.get(p.1).unwrap_or(0) + 1
      degree[p.2] = degree.get(p.2).unwrap_or(0) + 1
    }
    let before = pieces.length()
    let held = (n : Int32) => degree.get(n).unwrap_or(0) > 1
    pieces = pieces.filter(p => held(p.1) && held(p.2))
    if pieces.length() == before {
      break
    }
  }
  // Half-edge 2p runs piece p along its line, 2p + 1 against it.
  let half : Array[Half] = []
  for p in pieces {
    let (k, a, b) = p
    let d = lines[k].dir
    half.push((k, a, b, @det.atan2(d.dot(y), d.dot(x))))
    half.push((k, b, a, @det.atan2((-d).dot(y), (-d).dot(x))))
  }
  let leave : Map[Int32, Array[Int32]] = Map([])
  for h, e in half {
    file_under(leave, e.1, h)
  }
  // How far anticlockwise from the way back h leaves: the smallest is the most clockwise turn.
  let turn = (h : Int32, back : Double) => {
    let t = rem_euclid(half[h].3 - back, TAU)
    if t <= 0.0 {
      TAU
    } else {
      t
    }
  }
  let lowest_at = (n : Int32) => {
    let p = at[n]
    (
      @values.round_half_away(p.dot(y) * 1.0e6),
      @values.round_half_away(p.dot(x) * 1.0e6),
    )
  }
  let mut lowest : Int32? = None
  for e in half {
    let below = match lowest {
      None => true
      Some(b) => {
        let la = lowest_at(e.1)
        let lb = lowest_at(b)
        let c = total_cmp(la.0, lb.0)
        let c = if c != 0 { c } else { total_cmp(la.1, lb.1) }
        (if c != 0 { c } else { e.1.compare(b) }) < 0
      }
    }
    if below {
      lowest = Some(e.1)
    }
  }
  guard lowest is Some(lowest) else { return (walked, bridges) }
  // The least of the half-edges leaving n, `back` last when it is given.
  let least = (n : Int32, angle : Double, back : Int32) => {
    let mut best = -1
    for h in leave.get(n).unwrap_or([]) {
      if best == -1 {
        best = h
        continue
      }
      let c = (h == back).compare(best == back)
      let c = if c != 0 {
        c
      } else {
        total_cmp(turn(h, angle), turn(best, angle))
      }
      if (if c != 0 { c } else { h.compare(best) }) < 0 {
        best = h
      }
    }
    best
  }
  // The lowest point is on the outline: the walk starts there heading along +x, as if it came
  // from -x.
  let start = least(lowest, PI, -1)
  guard start != -1 else { return (walked, bridges) }
  let passed = Array::make(half.length(), false)
  let walk = []
  let mut h = start
  for _ in 0..<half.length() {
    walk.push(h)
    passed[h] = true
    let back = h ^ 1
    let next = least(half[h].2, half[back].3, back)
    if next == -1 || next == start {
      break
    }
    h = next
  }
  // Passed both ways: the walk ran out along it and back.
  let both = (h : Int32) => passed[h] && passed[h ^ 1]
  for h in walk {
    let k = half[h].0
    if !both(h) && walked[k] is None {
      walked[k] = Some(h % 2 == 1)
    }
  }
  for h in walk {
    let k = half[h].0
    if both(h) && walked[k] is None {
      bridges[k] = true
    }
  }
  (walked, bridges)
}

///|
/// The group's other lines at node n (only those marked in among, if given).
fn others(
  g : Group,
  at : Map[Int32, Array[Int32]],
  k : Int32,
  n : Int32,
  among : Array[Bool]?,
) -> Array[Line] {
  let out = []
  for j in at.get(n).unwrap_or([]) {
    let marked = match among {
      Some(v) => v[j]
      None => true
    }
    if j != k && marked {
      out.push(g.lines[j])
    }
  }
  out
}

///|
/// How far line k's worse end is from 90°, each end against the line there (in among, if given) it
/// is nearest to square with, in hundredths of a degree; an end in mid-air is square.
fn squareness(
  g : Group,
  at : Map[Int32, Array[Int32]],
  k : Int32,
  among : Array[Bool]?,
) -> Int64 {
  let line = g.lines[k]
  let mut worst = 0.0
  for end in [line.nodes[0], line.nodes[line.nodes.length() - 1]] {
    let mut nearest : Double? = None
    for o in others(g, at, k, end, among) {
      let off = 90.0 -
        to_degrees(@det.acos(fmin(line.dir.dot(o.dir).abs(), 1.0)))
      if nearest is Some(n) && total_cmp(off, n) >= 0 {
        continue
      }
      nearest = Some(off)
    }
    if nearest is Some(n) {
      worst = fmax(worst, n)
    }
  }
  @values.round_half_away(worst * 100.0).to_int64()
}

// --- The plan: at each point the corner, the ends cut to fit, and the overrides ---

///|
/// How a corner is jointed.
#derive(Eq, @debug.Debug)
pub(all) enum Joint {
  /// The long tube cut square, the short one cut at the angle and sitting on it.
  AngledButt
  Mitred
  /// The long tube runs through, the short one is cut to fit against its side.
  Butted
  /// Not jointed here: the corner lies inside an earlier Frame Member's tube (the builder's call,
  /// never plan's).
  Free
}

///|
/// Where the two earliest group tubes at a point end and no group tube passes through it.
#derive(Eq, @debug.Debug)
pub(all) struct AutoCorner {
  point : @values.Vec3
  /// The long tube's end and the short one's, by length with ties; a Flip already applied.
  long : End
  short : End
  /// How far the short tube swings from in line with the long one: 0 in line, 90 square.
  angle_deg : Double
  /// The table's joint for the angle; between different sections a butt for a mitre.
  joint : Joint
  /// What builds it: Auto for `joint`, else its override's type.
  kind : CornerType
  /// Its override's Flip, already applied to `long` and `short`.
  flip : Bool
  /// Whether an override matched it (an Auto one included): such a corner is jointed even inside an
  /// earlier Frame Member's tube.
  overridden : Bool
  /// Its override's weld gap (mm); none: the frame's.
  gap : Double?
  /// Whether its butt is coped, as its override says; none: the frame's Coped.
  coped : Bool?
}

///|
/// A member's end cut to fit the tubes already at its point.
#derive(Eq, @debug.Debug)
pub(all) struct Fit {
  who : Int32
  at_start : Bool
  /// The members to fit against, in laying order.
  against : Array[Int32]
  /// The weld gap (mm) of the override of its point or crossing; none: the frame's.
  gap : Double?
  /// Whether it fits the real shape of the tubes it meets, as its corner's override says; none: the
  /// frame's Coped.
  coped : Bool?
}

///|
/// A corner between two members in no group plane, chained and mitred unless an override says
/// otherwise.
#derive(Eq, @debug.Debug)
pub(all) struct ChainCorner {
  /// The earlier member's end in laying order, and the later one's.
  a : End
  b : End
  /// Its override's type, an Auto override meaning the chain's own joint; Mitre without one.
  kind : CornerType
  /// Its override's Flip.
  flip : Bool
  /// Whether an override matched it: such a corner is jointed even where it lies inside a tube.
  overridden : Bool
  /// Its override's weld gap (mm); none: the frame's.
  gap : Double?
  /// Whether its butt is coped, as its override says; none: the frame's Coped.
  coped : Bool?
}

///|
/// A stretch of one line between two of its cuts (or its ends): a member of its own.
#derive(Eq, @debug.Debug)
pub(all) struct Piece {
  /// Its line.
  parent : Int32
  /// Its span along the line as drawn: 0 at the line's start, 1 at its end.
  from : Double
  to : Double
  /// `L`, its line's id, for the piece from the line's start; `L>X` for a later one, X the id of the
  /// line that stays whole at the piece's start cut.
  id : String
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct Plan {
  /// Every member is a piece: a line with no cut is one piece, from 0 to 1, with the line's id.
  /// Every member index in the plan (ranks, corners, fits, chained) indexes these.
  pieces : Array[Piece]
  /// The points where a line was cut in two.
  crossings : Array[@values.Vec3]
  /// The overrides that match a crossing: only their Flip counts.
  crossing_overrides : Array[Int32]
  ranks : Array[Rank]
  corners : Array[AutoCorner]
  /// In laying order.
  fits : Array[Fit]
  /// The corners between members in no group plane.
  chained : Array[ChainCorner]
}

///|
/// The joint for an angle in degrees from in line, compared rounded to 0.01° so a boundary never
/// flips.
pub fn table(angle_deg : Double) -> Joint {
  let a = @values.round_half_away(angle_deg * 100.0) / 100.0
  if a <= 30.0 {
    AngledButt
  } else if a < 60.0 {
    Mitred
  } else if a <= 120.0 {
    Butted
  } else {
    Mitred
  }
}

///|
/// What happens at each point where members meet, wherever their planes.
///
/// Crossings come first, decided on the whole lines: where two or more of one group's lines pass
/// through a point, the earliest stays whole (the second-earliest when a crossing override with Flip
/// matches) and every other is cut there. Each line is then one or more pieces, the members of
/// everything after; a piece takes its line's place in the laying order and counts as long or short
/// by its line's length.
///
/// Then at each point: with a group tube passing through, each group end there fits it and the ends
/// laid earlier (never a sibling piece); else the two earliest group ends make a corner and later
/// ones fit; one end alone is left. Members in no group plane come after: where no group tube passes
/// through and no group end is, the two earliest of theirs chain; any other end fits every tube
/// already there.
///
/// An override matches the point whose ending lines, or whose crossing lines, are exactly its
/// `members`; one that matches nothing fails. Of three or more, its first two are the two that make
/// the corner, or that a crossing's Flip chooses between. `same_section` takes two line indices.
pub fn plan(
  members : Array[Member],
  planes : Array[MemberPlane],
  drawn : Array[Int32],
  same_section : (Int32, Int32) -> Bool,
  overrides : Array[Override],
) -> Plan raise FrameError {
  let (plan, matched) = planned(members, planes, drawn, same_section, overrides)
  if matched.contains(false) {
    raise Invalid("A corner override is not at a corner of the frame")
  }
  plan
}

///|
/// An end at a point: (laying place, piece, at_start). A line's pieces share its place.
type Laid = (Int32, Int32, Bool)

///|
fn compare_laid(a : Laid, b : Laid) -> Int32 {
  let c = compare_keys((a.0, a.1), (b.0, b.1))
  if c != 0 {
    c
  } else {
    a.2.compare(b.2)
  }
}

///|
fn[T] sorted_keys(m : Map[Int32, T]) -> Array[Int32] {
  let keys = m.keys().to_array()
  keys.sort()
  keys
}

///|
/// Whether `ids` holds exactly the lines `wanted` names, each once or more.
fn same_lines(wanted : Array[String], ids : Array[String]) -> Bool {
  wanted.iter().all(w => ids.contains(w)) &&
  ids.iter().all(i => wanted.contains(i))
}

///|
/// `plan`, and whether each override matched.
pub fn planned(
  members : Array[Member],
  planes : Array[MemberPlane],
  drawn : Array[Int32],
  same_section : (Int32, Int32) -> Bool,
  overrides : Array[Override],
) -> (Plan, Array[Bool]) {
  let (laid, xs) = laying(members, planes, drawn)
  let place = Array::make(members.length(), LAST)
  for i, r in laid {
    place[r.who] = i
  }
  let pos = (m : Int32) => place[m]
  let grouped = (m : Int32) => laid[pos(m)].group < xs.length()
  let length = (m : Int32) => length_of(members, m)
  let id = (m : Int32) => members[m].id
  // Every member's line, met in laying order, so the points never depend on the pick order.
  let valid = laid
    .map(r => r.who)
    .filter(m => {
      let s = members[m]
      s.a.is_finite() &&
      s.b.is_finite() &&
      @values.is_finite(length(m)) &&
      length(m) > 2.0 * CORNER_TOL
    })
  let points = Points::none()
  let lines = graph(members, valid, points)
  let used = Array::make(overrides.length(), false)
  let found = (ids : Array[String]) => {
    let mut at : Int32? = None
    for k, o in overrides {
      if at is None && same_lines(o.members, ids) {
        at = Some(k)
      }
    }
    at
  }
  let matching = (ids : Array[String]) => {
    let at = found(ids)
    if at is Some(k) {
      used[k] = true
    }
    at
  }

  // Crossings: each line's cuts, as node → the line staying whole there.
  let through : Map[Int32, Array[Int32]] = Map([])
  for l in lines {
    for i in 1..<(l.nodes.length() - 1) {
      file_under(through, l.nodes[i], l.who)
    }
  }
  let cuts : Array[Map[Int32, Int32]] = Array::makei(members.length(), _ => {
    Map([])
  })
  let crossings = []
  let crossing_overrides = []
  // Each overridden crossing's weld gap, by node: its pieces' ends there stand off by it.
  let crossing_gaps : Map[Int32, Double] = Map([])
  for n in sorted_keys(through) {
    // Only a group's own lines are cut, and only by each other.
    let sets : Map[Int32, Array[Int32]] = Map([])
    for m in through.get(n).unwrap_or([]) {
      if grouped(m) {
        file_under(sets, laid[pos(m)].group, m)
      }
    }
    let mut cut = false
    for g in sorted_keys(sets) {
      let set = dedup(
        stable_sort(sets.get(g).unwrap_or([]), (a, b) => pos(a).compare(pos(b))),
      )
      if set.length() < 2 {
        continue
      }
      let o = matching(set.map(id))
      if o is Some(k) {
        crossing_overrides.push(k)
      }
      let o = o.map(k => overrides[k])
      if o is Some(o) {
        crossing_gaps[n] = o.gap
      }
      let set = pair_first(set, o, id)
      let whole = if o is Some({ flip: true, .. }) { set[1] } else { set[0] }
      for m in set {
        if m != whole {
          cuts[m][n] = whole
          cut = true
        }
      }
    }
    if cut {
      crossings.push(points.at[n])
    }
  }

  // Each line's pieces from its drawn start; node → the ends there, and the pieces passing through.
  let line_of : Array[Int32] = Array::make(members.length(), -1)
  for k, l in lines {
    line_of[l.who] = k
  }
  let pieces : Array[Piece] = []
  let spans = []
  let ends : Map[Int32, Array[Laid]] = Map([])
  let whole_at : Map[Int32, Array[Int32]] = Map([])
  for m, s in members {
    let start = pieces.length()
    if line_of[m] == -1 {
      pieces.push({ parent: m, from: 0.0, to: 1.0, id: s.id, })
      spans.push((start, pieces.length()))
      continue
    }
    let nodes = lines[line_of[m]].nodes
    let cut = cuts[m]
    let last = nodes.length() - 1
    let bounds = [0]
    for i in 1..<last {
      if cut.contains(nodes[i]) {
        bounds.push(i)
      }
    }
    bounds.push(last)
    // How far along the line node n lies, 0 at its start and 1 at its end.
    let d = s.b - s.a
    let along = (n : Int32) => {
      let t = (points.at[n] - s.a).dot(d) / d.dot(d)
      if @values.is_finite(t) {
        clamp(t, 0.0, 1.0)
      } else {
        0.0
      }
    }
    for w in 1..<bounds.length() {
      let i = bounds[w - 1]
      let j = bounds[w]
      let na = nodes[i]
      let nb = nodes[j]
      let k = pieces.length()
      let piece_id = match cut.get(na) {
        Some(x) if i > 0 => "\{s.id}>\{id(x)}"
        _ => s.id
      }
      pieces.push({
        parent: m,
        from: if i == 0 {
          0.0
        } else {
          along(na)
        },
        to: if j == last {
          1.0
        } else {
          along(nb)
        },
        id: piece_id,
      })
      if na != nb {
        file_under(ends, na, (pos(m), k, true))
        file_under(ends, nb, (pos(m), k, false))
        for q in (i + 1)..<j {
          file_under(whole_at, nodes[q], k)
        }
      }
    }
    spans.push((start, pieces.length()))
  }
  let ranks : Array[Rank] = []
  for r in laid {
    let (from, to) = spans[r.who]
    for k in from..<to {
      ranks.push({ ..r, who: k, })
    }
  }

  // The ends at each point, of pieces k.
  let parent = (k : Int32) => pieces[k].parent
  let at = (k : Int32) => pos(parent(k))
  let key = (m : Int32) => (drawn.get(m).unwrap_or(m), m)
  let corners : Array[AutoCorner] = []
  let fits : Array[Fit] = []
  let chained : Array[ChainCorner] = []
  // End e fits against these pieces (not itself), in laying order, standing off by `gap` and coped
  // as `coped` says; against nothing it is left alone.
  let fit = (e : Laid, against : Array[Int32], gap : Double?, coped : Bool?) => {
    let against = dedup(
      stable_sort(against.filter(k => k != e.1), (a, b) => at(a).compare(at(b))),
    )
    if !against.is_empty() {
      fits.push({ who: e.1, at_start: e.2, against, gap, coped, })
    }
  }
  for n in sorted_keys(ends) {
    let here = stable_sort(ends.get(n).unwrap_or([]), compare_laid)
    let whole = whole_at.get(n).unwrap_or([])
    let line_id = (e : Laid) => id(parent(e.1))
    let ids = here.map(line_id)
    // The override here, if any (marked used only where it finishes a corner): its first two make
    // the corner.
    let o = found(ids).map(k => overrides[k])
    let group = pair_first(here.filter(e => grouped(parent(e.1))), o, line_id)
    let rest = pair_first(here.filter(e => !grouped(parent(e.1))), o, line_id)
    let group_whole = whole.filter(k => grouped(parent(k)))
    let mut done = 0
    if group.length() >= 2 && group_whole.is_empty() {
      done = 2
      let a = group[0]
      let b = group[1]
      // Ties: nearer the earlier one's group's sketch X axis, to 0.01°, then drawn first.
      let x = xs.get(laid[a.0].group).unwrap_or(axis_x)
      let tie = (k : Int32) => {
        let m = parent(k)
        let off = match (members[m].b - members[m].a).normalized() {
          Some(d) => to_degrees(@det.acos(fmin(d.dot(x).abs(), 1.0)))
          None => 90.0
        }
        (@values.round_half_away(off * 100.0).to_int64(), key(m))
      }
      let a_long = longest_first([a.1, b.1], k => length(parent(k)), (p, q) => {
          compare_ties(tie(p), tie(q))
        })[0] ==
        a.1
      let o = matching(ids).map(k => overrides[k])
      let swap = o is Some(o) && o.flip && o.corner.flips()
      let (long, short) = if a_long != swap {
        ((a.1, a.2), (b.1, b.2))
      } else {
        ((b.1, b.2), (a.1, a.2))
      }
      // A piece runs the way its line does.
      let angle_deg = match
        (
          away(members, (parent(long.0), long.1)),
          away(members, (parent(short.0), short.1)),
        ) {
        (Some(l), Some(s)) =>
          to_degrees(@det.acos(clamp((-l).dot(s), -1.0, 1.0)))
        _ => 0.0
      }
      let joint = match table(angle_deg) {
        Mitred =>
          if same_section(parent(long.0), parent(short.0)) {
            Mitred
          } else {
            Butted
          }
        j => j
      }
      let (kind, flip) = match o {
        Some(o) => (o.corner, o.flip)
        None => (Auto, false)
      }
      corners.push({
        point: points.at[n],
        long,
        short,
        angle_deg,
        joint,
        kind,
        flip,
        overridden: o is Some(_),
        gap: o.map(o => o.gap),
        coped: o.bind(o => o.coped),
      })
    } else if group_whole.is_empty() {
      done = group.length() // one end alone
    }
    // Against the ends laid earlier: a sibling piece shares its line's place, so is never one. An
    // override's own pair, made the corner instead of the two laid first, is fitted against too.
    let pair = if o is Some(o) && o.members.length() > 2 {
      group[:done].iter().map(e => e.1).to_array()
    } else {
      []
    }
    // The ends fitted here stand off by the gap of the override of this point, or of the crossing.
    let gap = match o {
      Some(o) => Some(o.gap)
      None => crossing_gaps.get(n)
    }
    // They are coped as that override says, where its type has a Coped (a butt, or Auto).
    let coped = match o {
      Some(o) if o.corner.flips() => o.coped
      _ => None
    }
    for i in done..<group.length() {
      let e = group[i]
      let against = group_whole.copy()
      against.append(pair)
      for q in group {
        if q.0 < e.0 {
          against.push(q.1)
        }
      }
      fit(e, against, gap, coped)
    }
    let mut done = 0
    // Where a group tube passes through or group ends meet, the others are fitted, never chained.
    if rest.length() >= 2 && group_whole.is_empty() && group.is_empty() {
      done = 2
      let a = rest[0]
      let b = rest[1]
      // An Auto override at a chain's corner is its own joint, a mitre.
      let o = matching(ids).map(k => overrides[k])
      let (kind, flip) = match o {
        Some(o) => (if o.corner == Auto { Mitre } else { o.corner }, o.flip)
        None => (Mitre, false)
      }
      chained.push({
        a: (a.1, a.2),
        b: (b.1, b.2),
        kind,
        flip,
        overridden: o is Some(_),
        gap: o.map(o => o.gap),
        coped: o.bind(o => o.coped),
      })
    }
    for j in done..<rest.length() {
      let against = whole.copy()
      against.append(group.map(e => e.1))
      for q in rest[:j] {
        against.push(q.1)
      }
      fit(rest[j], against, gap, coped)
    }
  }
  let fits = stable_sort(fits, (a, b) => {
    compare_keys((at(a.who), a.who), (at(b.who), b.who))
  })
  (
    { pieces, crossings, crossing_overrides, ranks, corners, fits, chained, },
    used,
  )
}

///|
/// `items` (in laying order) with the two that override `o`'s first two lines name first, in laying
/// order, and the rest after them as they were: of three or more members its first two make the
/// corner. As they were without such an override, or when those two aren't both among them.
fn[T] pair_first(
  items : Array[T],
  o : Override?,
  id : (T) -> String,
) -> Array[T] {
  guard o is Some(o) && o.members.length() > 2 else { return items }
  let named = (t : T) => {
    let i = id(t)
    i == o.members[0] || i == o.members[1]
  }
  let pair = items.filter(named)
  guard pair.length() == 2 else { return items }
  pair.append(items.filter(t => !named(t)))
  pair
}
