// Ported from solidcore-sweep: sweep/loft_sections.rs ("Pairing"): the correspondence between
// two loops. The search over the starts is the original's without its pruning, which never
// changes what is found; grids past `MAX_CELLS`, which the original pairs through a band, are
// refused.

///|
/// The weight of the tangent terms against the distance between the points.
const TURN : Double = 1.0

///|
/// What a lone vertex costs on top of its distance and tangents.
const UNPAIRED : Double = 0.1

///|
/// The most cells the grid of a pairing may have.
const MAX_CELLS : Int32 = 4000000

///|
/// Shares of a gap closer than this are the same point.
const SAME_SHARE : Double = 1.0e-9

///|
/// The shortest edge a match makes where the sections have none (the kernel's zone tolerance).
const MIN_EDGE : Double = 1.0e-5

///|
/// The least step between two cuts of one segment, and between a cut and the segment's ends.
const CUT_GAP : Double = 1.0e-9

///|
fn[T] unpaired() -> T raise LoftError {
  raise Failed(
    "loft sections could not be paired: loft sections could not be paired",
  )
}

///|
/// `i` round a loop of `n` (0 for an empty loop).
fn wrap(i : Int32, n : Int32) -> Int32 {
  if n > 0 {
    i % n
  } else {
    0
  }
}

///|
/// `v` started at its element `k` (unchanged for `k` past its end).
fn[T] rotated(v : Array[T], k : Int32) -> Array[T] {
  let n = v.length()
  if k >= n {
    return v.copy()
  }
  Array::makei(n, i => v[(i + k) % n])
}

///|
/// A section's plane coordinates in the frame the loft's sections share: the rotation (a
/// reflection where the section's plane faces back) from the plane's axes to the shared ones,
/// then the loop's centroid moved to the origin and its area scaled to one.
priv struct Frame {
  u : @values.Vec2
  v : @values.Vec2
  centre : @values.Vec2
  scale : Double
}

///|
fn Frame::new(
  u : @values.Vec2,
  v : @values.Vec2,
  segs : Array[@values.Seg2],
) -> Frame {
  let area = loop_area(segs).abs().sqrt()
  let perimeter = sum_of(segs.map(seg_length))
  let scale = if area.is_finite() && area > 0.0 {
    area
  } else if perimeter.is_finite() && perimeter > 0.0 {
    perimeter / 4.0
  } else {
    1.0
  }
  { u, v, centre: loop_centroid(segs), scale, }
}

///|
fn Frame::dir(self : Frame, d : @values.Vec2) -> @values.Vec2 {
  v2(dot2(self.u, d), dot2(self.v, d))
}

///|
fn Frame::point(self : Frame, p : @values.Vec2) -> @values.Vec2 {
  self.dir(p - self.centre).scale(1.0 / self.scale)
}

///|
/// The plane direction of the shared direction `q`.
fn Frame::undir(self : Frame, q : @values.Vec2) -> @values.Vec2 {
  self.u.scale(q.x) + self.v.scale(q.y)
}

///|
/// The plane point of the shared point `q`.
fn Frame::plane_point(self : Frame, q : @values.Vec2) -> @values.Vec2 {
  self.centre + (self.u.scale(q.x) + self.v.scale(q.y)).scale(self.scale)
}

///|
/// Whether the shared axes are orthonormal to rounding.
fn Frame::is_orthonormal(self : Frame) -> Bool {
  (len2(self.u) - 1.0).abs() <= 1.0e-12 &&
  (len2(self.v) - 1.0).abs() <= 1.0e-12 &&
  dot2(self.u, self.v).abs() <= 1.0e-12
}

///|
/// A line in the shared frame, for its nearest points.
priv struct LineCache {
  a : @values.Vec2
  d : @values.Vec2
  inverse : Double
}

///|
/// One loop as the pairing sees it: its segments, and its vertices' places and tangents in the
/// shared frame.
priv struct Side {
  segs : Array[@values.Seg2]
  /// Whether each vertex is hard: only hard vertices pair.
  hard : Array[Bool]
  frame : Frame
  at : Array[@values.Vec2]
  /// The unit tangent arriving at each vertex, and leaving it.
  before : Array[@values.Vec2]
  after : Array[@values.Vec2]
  len : Array[Double]
  chords : Array[Array[@values.Vec2]]
  lines : Array[LineCache?]
}

///|
fn Side::new(
  segs : Array[@values.Seg2],
  hard : Array[Bool],
  frame : Frame,
) -> Side raise LoftError {
  let n = segs.length()
  let places = segs.map(s => frame.point(seg_start(s)))
  let after = segs.map(s => frame.dir(seg_tangent(s, 0.0)))
  let before = Array::makei(n, i => {
    frame.dir(seg_tangent(segs[(i + n - 1) % n], 1.0))
  })
  let len = segs.map(seg_length)
  let total = sum_of(len)
  if n == 0 ||
    !places.iter().all(finite2) ||
    !before.iter().all(finite2) ||
    !after.iter().all(finite2) ||
    !(total.is_finite() && total > 0.0) {
    no_length()
  }
  let chords = segs.map(s => {
    if is_plain(s) {
      []
    } else {
      Array::makei(CHORDS + 1, k => {
        seg_point(s, k.to_double() / CHORDS.to_double())
      })
    }
  })
  let square = frame.is_orthonormal()
  let lines = segs.map(s => {
    match s {
      Line(a~, b~) if square => {
        let a = frame.point(a)
        let d = frame.point(b) - a
        let l2 = len2(d)
        let inverse = if l2 > 0.0 && l2.is_finite() { 1.0 / l2 } else { 0.0 }
        Some({ a, d, inverse, })
      }
      _ => None
    }
  })
  { segs, hard, frame, at: places, before, after, len, chords, lines, }
}

///|
fn[T] no_length() -> T raise LoftError {
  raise Invalid(
    "these loft sections cannot be matched (no length, or plane axes that are not a frame)",
  )
}

///|
fn Side::count(self : Side) -> Int32 {
  self.segs.length()
}

///|
fn Side::is_hard(self : Side, i : Int32) -> Bool {
  self.hard.get(i).unwrap_or(true)
}

///|
/// Where the shared point `q` lands on segment `e`: the parameter of the segment's nearest
/// point, that point and the unit tangent there (both in the shared frame).
fn Side::land(
  self : Side,
  e : Int32,
  q : @values.Vec2,
) -> (Double, @values.Vec2, @values.Vec2) {
  let s = self.segs[e]
  let t = nearest(s, self.chords[e], self.frame.plane_point(q))
  let tangent = unit2(seg_derivative(s, t)).unwrap_or_else(() => {
    seg_tangent(s, if t < 0.5 { 0.0 } else { 1.0 })
  })
  (t, self.frame.point(seg_point(s, t)), self.frame.dir(tangent))
}

///|
/// Nearest shared-frame point and unit tangent on segment `e` for shared point `q`.
fn Side::land_point_tangent(
  self : Side,
  e : Int32,
  q : @values.Vec2,
) -> (@values.Vec2, @values.Vec2) {
  match self.lines[e] {
    Some(l) => {
      let t = if l.inverse > 0.0 {
        let u = dot2(q - l.a, l.d) * l.inverse
        if u.is_finite() {
          clamp(u, 0.0, 1.0)
        } else {
          0.0
        }
      } else {
        0.0
      }
      (l.a + l.d.scale(t), self.after[e])
    }
    None => {
      let (_, p, t) = self.land(e, q)
      (p, t)
    }
  }
}

///|
/// The vertices from vertex `i` on round to vertex `k` (once round when they are the same),
/// each with the length of the loop from `i` to it.
fn Side::run(self : Side, i : Int32, k : Int32) -> Array[(Int32, Double)] {
  let n = self.count()
  let out : Array[(Int32, Double)] = []
  let mut at = wrap(i, n)
  let mut d = 0.0
  for _ in 0..<n {
    d = d + self.len[at]
    at = wrap(at + 1, n)
    out.push((at, d))
    if at == wrap(k, n) {
      break
    }
  }
  out
}

///|
/// A point moving forward round a loop from one of its vertices, without going past the vertex
/// `end`.
priv struct Cursor {
  side : Side
  mut seg : Int32
  end : Int32
  mut before : Double
}

///|
fn Cursor::to(self : Cursor, d : Double) -> (Int32, Double) {
  let n = self.side.count()
  for ;; {
    let l = self.side.len[self.seg]
    let next = wrap(self.seg + 1, n)
    if d < self.before + l || next == wrap(self.end, n) {
      let t = param_at(self.side.segs[self.seg], d - self.before, l)
      return (self.seg, clamp(t, 1.0e-9, 1.0 - 1.0e-9))
    }
    self.before = self.before + l
    self.seg = next
  }
}

///|
/// How much two unit tangents differ: 0 when they agree, 2 when they are opposite.
fn turn2(a : @values.Vec2, b : @values.Vec2) -> Double {
  1.0 - dot2(a, b)
}

///|
/// The two loops of a pairing: `a` along the grid's rows, `b` along its columns.
priv struct Grid {
  a : Side
  b : Side
}

///|
/// Vertex `i` of `a` paired with vertex `j` of `b`.
fn Grid::pair(self : Grid, i : Int32, j : Int32) -> Double {
  let (a, b) = (self.a, self.b)
  if !(a.is_hard(i) && b.is_hard(j)) {
    return @double.infinity
  }
  dist(a.at[i], b.at[j]) +
  TURN * 0.5 * (turn2(a.before[i], b.before[j]) + turn2(a.after[i], b.after[j]))
}

///|
/// Vertex `i` of `x` alone, on segment `e` of `y`.
fn alone(x : Side, i : Int32, y : Side, e : Int32) -> Double {
  let q = x.at[i]
  let (p, t) = y.land_point_tangent(e, q)
  dist(q, p) +
  TURN * 0.5 * (turn2(x.before[i], t) + turn2(x.after[i], t)) +
  UNPAIRED
}

///|
/// A step of a walk through the grid: from node (i, j), vertex i of `a` paired with vertex j of
/// `b`, or either alone, landing on the other loop's segment between the vertex behind and the
/// one ahead.
priv enum Step {
  Pair
  A
  B
}

///|
/// A walk from node (0, `start`) to (m, `start` + n): one correspondence round both loops.
priv struct Walk {
  mut start : Int32
  cost : Double
  steps : Array[Step]
}

///|
/// For each row, the least and the greatest column the walk visits there.
fn Walk::bounds(self : Walk, m : Int32) -> (Array[Int32], Array[Int32]) {
  let lo = Array::make(m + 1, 2147483647)
  let hi = Array::make(m + 1, 0)
  let mut i = 0
  let mut j = self.start
  let visit = (i : Int32, j : Int32) => {
    if i <= m {
      if j < lo[i] {
        lo[i] = j
      }
      if j > hi[i] {
        hi[i] = j
      }
    }
  }
  visit(i, j)
  for s in self.steps {
    match s {
      Pair => {
        i = i + 1
        j = j + 1
      }
      A => i = i + 1
      B => j = j + 1
    }
    visit(i, j)
  }
  (lo, hi)
}

///|
/// The least-cost walk from (0, `s`) to (m, `s` + n) through the nodes of row i at columns
/// `lo[i]..=hi[i]`. Ties go to a pair, then to `a`'s vertex alone.
fn walk(g : Grid, s : Int32, lo : Array[Int32], hi : Array[Int32]) -> Walk? {
  let (m, n) = (g.a.count(), g.b.count())
  if m == 0 || n == 0 {
    return None
  }
  let end = s + n
  let inf = @double.infinity
  let starts : Array[Int32] = []
  let back : Array[Array[Int32]] = []
  let mut prev : Array[Double] = []
  let mut prev_lo = 1
  let mut prev_hi = 0
  for i in 0..<=m {
    let l = if lo[i] > s { lo[i] } else { s }
    let h = if hi[i] < end { hi[i] } else { end }
    if l > h {
      return None
    }
    let cur : Array[Double] = []
    let hows : Array[Int32] = []
    let e_a = if i == 0 { m - 1 } else { i - 1 }
    let mut left = inf
    for j in l..<=h {
      let j_prev = (j + n - 1) % n
      let mut best = if i == 0 && j == s { 0.0 } else { inf }
      let mut how = 3
      if i > 0 {
        if j > prev_lo && j - 1 <= prev_hi {
          let p = prev[j - 1 - prev_lo]
          if p.is_finite() {
            let c = p + g.pair(i - 1, j_prev)
            if c < best {
              best = c
              how = 0
            }
          }
        }
        if j >= prev_lo && j <= prev_hi {
          let p = prev[j - prev_lo]
          if p.is_finite() {
            let c = p + alone(g.a, i - 1, g.b, j_prev)
            if c < best {
              best = c
              how = 1
            }
          }
        }
      }
      if j > l && left.is_finite() {
        let c = left + alone(g.b, j_prev, g.a, e_a)
        if c < best {
          best = c
          how = 2
        }
      }
      left = best
      cur.push(best)
      hows.push(how)
    }
    starts.push(l)
    back.push(hows)
    prev = cur
    prev_lo = l
    prev_hi = h
  }
  if end < prev_lo || end > prev_hi {
    return None
  }
  let cost = prev[end - prev_lo]
  if !cost.is_finite() {
    return None
  }
  let steps : Array[Step] = []
  let mut i = m
  let mut j = end
  while i != 0 || j != s {
    guard back.get(i) is Some(row) && row.get(j - starts[i]) is Some(how) else {
      return None
    }
    match how {
      0 => {
        steps.push(Pair)
        i = i - 1
        j = j - 1
      }
      1 => {
        steps.push(A)
        i = i - 1
      }
      2 => {
        steps.push(B)
        j = j - 1
      }
      _ => return None
    }
    if i < 0 || j < starts[i] {
      return None
    }
  }
  steps.rev_in_place()
  Some({ start: s, cost, steps, })
}

///|
/// Whether `w` is better than `best`: cheaper beyond rounding, or as cheap from an earlier
/// start.
fn better(w : Walk, best : Walk) -> Bool {
  let tol = 1.0e-12 * fmax(best.cost.abs(), 1.0)
  w.cost < best.cost - tol ||
  (w.cost <= best.cost + tol && w.start < best.start)
}

///|
/// The least-cost walk over every start. The best walks from two starts can be chosen not to
/// cross, so a start's walk is searched only between the walks of the starts either side of it.
fn best_walk(g : Grid) -> Walk raise LoftError {
  let (m, n) = (g.a.count(), g.b.count())
  let full_lo = Array::make(m + 1, 0)
  let full_hi = Array::make(m + 1, 2 * n)
  let s0 = if m * n > 256 {
    let mut at = -1
    let mut least = @double.infinity
    for j in 0..<n {
      let c = g.pair(0, j)
      if c.is_finite() && (at < 0 || total_cmp(c, least) < 0) {
        at = j
        least = c
      }
    }
    if at < 0 {
      at = 0
      least = dist(g.a.at[0], g.b.at[0])
      for j in 1..<n {
        let c = dist(g.a.at[0], g.b.at[j])
        if total_cmp(c, least) < 0 {
          at = j
          least = c
        }
      }
    }
    at
  } else {
    0
  }
  guard walk(g, s0, full_lo, full_hi) is Some(anchor) else { unpaired() }
  let (lo, hi) = anchor.bounds(m)
  let best : Ref[Walk] = Ref(anchor)
  between(g, (s0, lo), (s0 + n, hi.map(c => c + n)), best)
  best.val
}

///|
/// Every start strictly between `low.0` and `high.0`: the walks searched to the right of the
/// columns `low.1` and to the left of `high.1`.
fn between(
  g : Grid,
  low : (Int32, Array[Int32]),
  high : (Int32, Array[Int32]),
  best : Ref[Walk],
) -> Unit raise LoftError {
  if high.0 <= low.0 + 1 {
    return
  }
  let (m, n) = (g.a.count(), g.b.count())
  let mid = low.0 + (high.0 - low.0) / 2
  guard walk(g, mid, low.1, high.1) is Some(w) else { unpaired() }
  let (lo, hi) = w.bounds(m)
  w.start = wrap(w.start, n)
  if better(w, best.val) {
    best.val = w
  }
  between(g, low, (mid, hi), best)
  between(g, (mid, lo), high, best)
}

///|
/// What an event of the correspondence is on one of the loops: one of its vertices, or a point
/// inside one of its segments.
priv enum Place {
  Vertex(Int32)
  On(Int32, Double)
}

///|
/// Where the cuts go that make two loops correspond: `a_cuts[i]` and `b_cuts[j]` are the
/// increasing parameters, inside (0, 1), at which segment `i` of the first and segment `j` of
/// the second split; the second's segment `b_start`, once cut, joins the first's segment 0.
priv struct Correspondence {
  a_cuts : Array[Array[Double]]
  b_cuts : Array[Array[Double]]
  /// Whether each cut's vertex is hard: as the vertex of the other loop that lands there.
  a_hard : Array[Array[Bool]]
  b_hard : Array[Array[Bool]]
  b_start : Int32
}

///|
/// The correspondence between loop `a` (in frame `fa`) and loop `b` (in frame `fb`): both wound
/// counter-clockwise in the shared frame. Between two pairs, the lone vertices of each loop land
/// on the other at the same share of the length between the pairs; with no pair at all, each
/// lands on the nearest point of the segment its walk puts it on. With `pair_starts` the two
/// vertices 0 pair.
fn correspond(
  a : Traced,
  fa : Frame,
  b : Traced,
  fb : Frame,
  pair_starts : Bool,
) -> Correspondence raise LoftError {
  let ha = Array::makei(a.segs.length(), i => a.is_hard(i))
  let hb = Array::makei(b.segs.length(), i => b.is_hard(i))
  let g : Grid = { a: Side::new(a.segs, ha, fa), b: Side::new(b.segs, hb, fb), }
  let (m, n) = (g.a.count(), g.b.count())
  if (m + 1).to_double() * (n + 1).to_double() > MAX_CELLS.to_double() {
    raise Unsupported("loft sections of \{m} and \{n} segments")
  }
  let w = if pair_starts {
    // the first vertices paired: the first step, then the rest of the grid
    let lo = Array::makei(m + 1, i => if i == 0 { 0 } else { 1 })
    let hi = Array::makei(m + 1, i => if i == 0 { 0 } else { n })
    guard walk(g, 0, lo, hi) is Some(w) else { unpaired() }
    w
  } else {
    best_walk(g)
  }
  let mut events : Array[(Place, Place)] = []
  let mut i = 0
  let mut j = w.start
  for s in w.steps {
    match s {
      Pair => {
        events.push((Vertex(i), Vertex(wrap(j, n))))
        i = i + 1
        j = j + 1
      }
      A => {
        let e = wrap(j + n - 1, n)
        let (t, _, _) = g.b.land(e, at(g.a.at, i))
        events.push((Vertex(i), On(e, t)))
        i = i + 1
      }
      B => {
        let e = wrap(i + m - 1, m)
        let (t, _, _) = g.a.land(e, at(g.b.at, wrap(j, n)))
        events.push((On(e, t), Vertex(wrap(j, n))))
        j = j + 1
      }
    }
  }
  events = from_first(events)
  let pairs : Array[Int32] = []
  for k, e in events {
    if e is (Vertex(_), Vertex(_)) {
      pairs.push(k)
    }
  }
  if pairs.is_empty() {
    keep_in_order(events, (_, _, ts) => increasing(ts))
  } else {
    events = from_first(by_share(g, events, pairs))
    // lone vertices that land on one point of a segment, or nearer each other or its ends than
    // `MIN_EDGE`, are moved apart along it, as little as keeps them in order
    keep_in_order(events, (side, e, ts) => {
      let sd = if side == 0 { g.a } else { g.b }
      spaced(sd.segs[e], sd.len[e], ts)
    })
  }
  let a_marked : Array[Array[(Double, Bool)]] = Array::makei(m, _ => [])
  let b_marked : Array[Array[(Double, Bool)]] = Array::makei(n, _ => [])
  for x in events {
    match x {
      (On(e, t), Vertex(j)) => at(a_marked, e).push((t, hb[j]))
      (Vertex(i), On(e, t)) => at(b_marked, e).push((t, ha[i]))
      _ => ()
    }
  }
  let (a_cuts, a_hard) = split_marked(a_marked)
  let (b_cuts, b_hard) = split_marked(b_marked)
  let before = (e : Int32) => {
    let mut sum = e
    for k in 0..<e {
      sum = sum + b_cuts[k].length()
    }
    sum
  }
  let b_start = match at(events, 0).1 {
    Vertex(k) => before(k)
    On(e, t) => {
      let mut count = 0
      for c in at(b_cuts, e) {
        if c < t {
          count = count + 1
        } else {
          break
        }
      }
      before(e) + 1 + count
    }
  }
  { a_cuts, b_cuts, a_hard, b_hard, b_start, }
}

///|
/// The events from the one at `a`'s vertex 0.
fn from_first(
  events : Array[(Place, Place)],
) -> Array[(Place, Place)] raise LoftError {
  for k, e in events {
    if e.0 is Vertex(0) {
      return rotated(events, k)
    }
  }
  unpaired()
}

///|
fn split_marked(
  marked : Array[Array[(Double, Bool)]],
) -> (Array[Array[Double]], Array[Array[Bool]]) raise LoftError {
  let cuts : Array[Array[Double]] = []
  let hard : Array[Array[Bool]] = []
  for given in marked {
    let c = stable_sort(given, (x, y) => total_cmp(x.0, y.0))
    spread_soft(c)
    let ts = c.map(x => x.0)
    if !valid_cuts(ts) {
      unpaired()
    }
    cuts.push(ts)
    hard.push(c.map(x => x.1))
  }
  (cuts, hard)
}

///|
/// The cuts of one segment with each run of soft ones moved to even parameters between the hard
/// cuts (or the segment's ends) either side of it, in their order.
fn spread_soft(cuts : Array[(Double, Bool)]) -> Unit {
  let mut i = 0
  while i < cuts.length() {
    if cuts[i].1 {
      i = i + 1
      continue
    }
    let mut j = i
    while j < cuts.length() && !cuts[j].1 {
      j = j + 1
    }
    let lo = if i > 0 { cuts[i - 1].0 } else { 0.0 }
    let hi = if j < cuts.length() { cuts[j].0 } else { 1.0 }
    let k = (j - i).to_double()
    for q in 0..<(j - i) {
      cuts[i + q] = (
        lo + (hi - lo) * (q.to_double() + 1.0) / (k + 1.0),
        cuts[i + q].1,
      )
    }
    i = j
  }
}

///|
/// Whether `ts` are strictly increasing, inside (0, 1).
fn valid_cuts(ts : Array[Double]) -> Bool {
  for i, t in ts {
    if !(t > 0.0 && t < 1.0) || (i > 0 && !(t > ts[i - 1])) {
      return false
    }
  }
  true
}

///|
/// The events with every lone vertex moved, between each two consecutive pairs, to the point of
/// the other loop at the same share of the length between the pairs. Two lone vertices that land
/// on each other become a pair. The events start at the first pair.
fn by_share(
  g : Grid,
  events : Array[(Place, Place)],
  pairs : Array[Int32],
) -> Array[(Place, Place)] raise LoftError {
  let out : Array[(Place, Place)] = []
  for q, k0 in pairs {
    let k1 = at(pairs, wrap(q + 1, pairs.length()))
    guard at(events, k0) is (Vertex(i0), Vertex(j0)) &&
      at(events, k1) is (Vertex(i1), Vertex(j1)) else {
      unpaired()
    }
    out.push((Vertex(i0), Vertex(j0)))
    // the lone vertices between, each with its share of its own loop's length between
    let shares = (run : Array[(Int32, Double)]) => {
      let total = match run.last() {
        Some(x) => x.1
        None => 0.0
      }
      let lone = Array::makei(run.length() - 1, i => {
        (run[i].0, run[i].1 / total)
      })
      (total, lone)
    }
    let (la, lone_a) = shares(g.a.run(i0, i1))
    let (lb, lone_b) = shares(g.b.run(j0, j1))
    let soft = (side : Side, run : Array[(Int32, Double)]) => {
      run.iter().all(x => !side.is_hard(x.0))
    }
    if !lone_a.is_empty() &&
      !lone_b.is_empty() &&
      soft(g.a, lone_a) &&
      soft(g.b, lone_b) {
      out.append(
        soft_paired(lone_a.map(x => x.0), lone_b.map(x => x.0), i0, j0),
      )
      continue
    }
    let on_a : Cursor = { side: g.a, seg: i0, end: i1, before: 0.0, }
    let on_b : Cursor = { side: g.b, seg: j0, end: j1, before: 0.0, }
    let mut x = 0
    let mut y = 0
    let mut steps = 0
    while x < lone_a.length() || y < lone_b.length() {
      steps = steps + 1
      if steps > lone_a.length() + lone_b.length() {
        unpaired()
      }
      let (ka, sa) = lone_a.get(x).unwrap_or((0, @double.infinity))
      let (kb, sb) = lone_b.get(y).unwrap_or((0, @double.infinity))
      if (sa - sb).abs() <= SAME_SHARE ||
        (sa - sb).abs() * fmin(la, lb) < MIN_EDGE {
        out.push((Vertex(ka), Vertex(kb)))
        x = x + 1
        y = y + 1
      } else if sa < sb {
        let (e, t) = on_b.to(sa * lb)
        out.push((Vertex(ka), On(e, t)))
        x = x + 1
      } else {
        let (e, t) = on_a.to(sb * la)
        out.push((On(e, t), Vertex(kb)))
        y = y + 1
      }
    }
  }
  out
}

///|
/// The soft lone vertices `a` and `b` of one strip between two pairs as events: each vertex of
/// the loop with fewer paired with one of the other's, spread evenly among them, and each vertex
/// left lands on the other loop's segment after the vertex it last paired with, the landings of
/// one segment evenly apart.
fn soft_paired(
  a : Array[Int32],
  b : Array[Int32],
  i0 : Int32,
  j0 : Int32,
) -> Array[(Place, Place)] {
  let a_long = a.length() >= b.length()
  let (long, short) = if a_long { (a, b) } else { (b, a) }
  let (l, sh) = (long.length(), short.length())
  // short vertex y pairs with long vertex (y + 1)(l + 1) / (s + 1) - 1
  let partner : Array[Int32] = Array::make(l, -1)
  for y in 1..<=sh {
    let x = (y.to_int64() * (l + 1).to_int64() / (sh + 1).to_int64()).to_int() -
      1
    partner[x] = short[y - 1]
  }
  let out : Array[(Place, Place)] = []
  let mut seg = if a_long { j0 } else { i0 }
  let lone : Array[Int32] = []
  let flush = (seg : Int32) => {
    let count = lone.length().to_double() + 1.0
    for r, k in lone {
      let on = On(seg, (r.to_double() + 1.0) / count)
      out.push(if a_long { (Vertex(k), on) } else { (on, Vertex(k)) })
    }
    lone.clear()
  }
  for x, k in long {
    let kb = partner[x]
    if kb >= 0 {
      flush(seg)
      out.push(
        if a_long {
          (Vertex(k), Vertex(kb))
        } else {
          (Vertex(kb), Vertex(k))
        },
      )
      seg = kb
    } else {
      lone.push(k)
    }
  }
  flush(seg)
  out
}

///|
/// The landings of the events kept in their order along each segment, as `adjust` places them:
/// from the side (0 for `a`, 1 for `b`), the segment and the landings' parameters in order. The
/// events start at `a`'s vertex 0; along the segment of `b` that point lies inside, the landings
/// the events end with come first.
fn keep_in_order(
  events : Array[(Place, Place)],
  adjust : (Int32, Int32, Array[Double]) -> Array[Double],
) -> Unit {
  let count = events.length()
  let mut lead = 0
  while lead < count && events[lead].1 is On(_, _) {
    lead = lead + 1
  }
  for side in 0..<2 {
    let runs : Map[Int32, Array[(Int32, Double)]] = Map([])
    for i in 0..<count {
      let k = if side == 0 { i } else { (i + lead) % count }
      let place = if side == 0 { events[k].0 } else { events[k].1 }
      if place is On(s, t) {
        match runs.get(s) {
          Some(list) => list.push((k, t))
          None => runs[s] = [(k, t)]
        }
      }
    }
    for s, list in runs {
      let ts = adjust(side, s, list.map(x => x.1))
      for q, x in list {
        if ts.get(q) is Some(t) {
          let (p, r) = events[x.0]
          events[x.0] = if side == 0 { (On(s, t), r) } else { (p, On(s, t)) }
        }
      }
    }
  }
}

///|
/// `ts` made strictly increasing inside (0, 1), each moved as little as the order allows.
fn increasing(ts : Array[Double]) -> Array[Double] {
  let k = ts.length()
  let gap = fmin(1.0e-3, 0.5 / (k.to_double() + 1.0))
  let out : Array[Double] = []
  for q, t in ts {
    let floor = if q > 0 { out[q - 1] + gap } else { gap }
    let ceil = 1.0 - gap * (k - q).to_double()
    out.push(fmin(fmax(t, floor), ceil))
  }
  for i in 1..<k {
    let q = k - 1 - i
    out[q] = fmin(out[q], out[q + 1] - gap)
  }
  if valid_cuts(out) {
    out
  } else {
    Array::makei(k, q => (q + 1).to_double() / (k.to_double() + 1.0))
  }
}

///|
/// `ts` (in order along a segment) unchanged when they are strictly increasing inside (0, 1);
/// otherwise each moved on to at least `CUT_GAP` past the one before, and back to at least that
/// before the one after (and the segment's end).
fn spread(ts : Array[Double]) -> Array[Double] {
  if valid_cuts(ts) {
    return ts
  }
  let out : Array[Double] = []
  for q, t in ts {
    out.push(fmax(t, if q > 0 { out[q - 1] + CUT_GAP } else { CUT_GAP }))
  }
  let mut next = 1.0
  for i in 0..<out.length() {
    let q = out.length() - 1 - i
    out[q] = fmin(out[q], next - CUT_GAP)
    next = out[q]
  }
  out
}

///|
/// `ts` (in order along the segment `s`, of length `l`) unchanged when they are strictly
/// increasing inside (0, 1) and at least `MIN_EDGE` apart along it and from its ends. Otherwise
/// moved apart along its length as little as keeps them in order: to `MIN_EDGE` when the segment
/// has room for that, else evenly.
fn spaced(s : @values.Seg2, l : Double, ts : Array[Double]) -> Array[Double] {
  let k = ts.length()
  let d = ts.map(t => length_to(s, t))
  if !(l.is_finite() && d.iter().all(x => x.is_finite())) {
    return spread(ts)
  }
  let mut apart = valid_cuts(ts)
  let mut prev = 0.0
  for x in d {
    apart = apart && x - prev >= MIN_EDGE
    prev = x
  }
  if apart && l - prev >= MIN_EDGE {
    return ts
  }
  let placed = if l > MIN_EDGE * (k.to_double() + 1.0) {
    let out : Array[Double] = []
    for q, x in d {
      out.push(fmax(x, if q > 0 { out[q - 1] + MIN_EDGE } else { MIN_EDGE }))
    }
    let mut next = l
    for i in 0..<k {
      let q = k - 1 - i
      out[q] = fmin(out[q], next - MIN_EDGE)
      next = out[q]
    }
    out
  } else {
    Array::makei(k, q => l * (q + 1).to_double() / (k.to_double() + 1.0))
  }
  let out = placed.map(x => param_at(s, x, l))
  if valid_cuts(out) {
    out
  } else {
    spread(ts)
  }
}
