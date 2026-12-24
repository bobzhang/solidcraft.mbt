// Cluster decomposition: places points that are rigid relative to known ones but
// that no construction point by point reaches. Ported from
// `crates/sketch/src/decompose.rs`.
//
// Owen (1991, §3) splits a constraint graph at articulation pairs into triangles;
// Fudos and Hoffmann (1997) run the same reduction bottom-up, as here. A cluster
// is a set of points whose places relative to each other are known, in its own
// frame. Every dimension between two points starts as one; the known points are
// the ground cluster. Three clusters that pairwise share a point become one by
// constructing the triangle (circle ∩ circle); a rigid cluster that shares two
// points with another is moved onto it; oriented clusters (known up to a
// translation) merge at one shared point; a rigid one turns until a horizontal
// or vertical relation holds. A point outside a cluster whose relations to it
// cross at one place joins it.
//
// Every constructed triangle keeps the turn its points have in the reference
// (Owen §2.4.3, §5), and a cluster is never reflected. A rigid cluster that
// never reaches the ground is placed by its reference pose (`floats`): a guess
// at free motion that nothing is built on. What stays unplaced is left to the
// numerical solve, which also checks everything placed here.

///|
/// With more starting clusters than this the sketch is left to the solver.
const MAX_CLUSTERS : Int32 = 20_000

///|
/// The scans one merge search may make: about 0.3 s in the original.
const MAX_WORK : Int64 = 20_000_000L

///|
/// The scans the solves of one live drag frame may make together.
const FRAME_WORK : Int64 = 1_000_000L

///|
/// Dense arithmetic operations charged as one unit of a drag frame's work.
const FRAME_DENSE_OPS_PER_UNIT : Int64 = 16L

///|
/// Shorter than this (mm), two points give no direction to align on.
const DEGENERATE : Double = 1.0e-9

///|
/// Work shared by several solves: the steps of one drag frame, or of one value
/// edit. Decomposition charges scans, the numerical solves estimates of their
/// arithmetic. The units are deterministic and only stand for time.
struct Budget {
  mut left : Int64
  mut spent : Int64
  mut cut : Bool
  /// What the numerical solves may still do; `None`: not counted.
  mut numeric_left : Int64?
  /// Whether they stop when that is spent (a value edit's), rather than only
  /// being counted (a drag frame's).
  numeric_stops : Bool
  /// Dense arithmetic operations charged as one unit.
  dense_per_unit : Int64
}

///|
/// A budget of `work` units: scans or estimated dense arithmetic operations.
pub fn Budget::new(work : Int64) -> Budget {
  {
    left: work,
    spent: 0L,
    cut: false,
    numeric_left: None,
    numeric_stops: false,
    dense_per_unit: 1L,
  }
}

///|
/// The budget of one solve.
pub fn Budget::full() -> Budget {
  Budget::new(MAX_WORK)
}

///|
/// The budget of one live drag frame, and as much again for its numerical
/// solves.
pub fn Budget::frame() -> Budget {
  {
    ..Budget::new(FRAME_WORK),
    numeric_left: Some(FRAME_WORK),
    dense_per_unit: FRAME_DENSE_OPS_PER_UNIT,
  }
}

///|
/// The numerical solves have done their share: a drag takes no more steps this
/// frame.
pub fn Budget::numeric_exhausted(self : Budget) -> Bool {
  self.numeric_left is Some(0)
}

///|
/// This budget with `work` units for its numerical solves.
pub fn Budget::with_numeric(self : Budget, work : Int64) -> Budget {
  { ..self, numeric_left: Some(work), }
}

///|
/// This budget with `work` units for its numerical solves, which stop when it is
/// spent.
fn Budget::for_edit(self : Budget, work : Int64) -> Budget {
  { ..self, numeric_left: Some(work), numeric_stops: true, }
}

///|
/// The work one numerical solve may do; `None` when it is not counted.
fn Budget::meter(self : Budget) -> Budget? {
  match self.numeric_left {
    Some(left) if self.numeric_stops => Some(Budget::new(left))
    Some(_) => Some(Budget::new(@int64.MAX_VALUE))
    None => None
  }
}

///|
/// Count a numerical solve's work.
fn Budget::charge_numeric(self : Budget, work : Int64) -> Unit {
  if self.numeric_left is Some(left) {
    self.numeric_left = Some(if work > left { 0L } else { left - work })
  }
}

///|
/// Some work stopped because the budget ran out.
pub fn Budget::exhausted(self : Budget) -> Bool {
  self.cut
}

///|
/// The work charged so far.
pub fn Budget::spent(self : Budget) -> Int64 {
  self.spent
}

///|
/// Reserve `operations` of dense arithmetic before starting them; false, with
/// nothing charged, when they are more than what is left.
fn Budget::try_charge(self : Budget, operations : Int64) -> Bool {
  let per = if self.dense_per_unit < 1L { 1L } else { self.dense_per_unit }
  let work = operations / per + (if operations % per > 0L { 1L } else { 0L })
  if work > self.left {
    self.cut = true
    return false
  }
  self.charge(work, false)
  true
}

///|
/// Charge a decomposition's `work`; `cut` when it stopped at the budget.
fn Budget::charge(self : Budget, work : Int64, cut : Bool) -> Unit {
  self.left = if work > self.left { 0L } else { self.left - work }
  self.spent += work
  self.cut = self.cut || cut
}

///|
/// Graphs built so far, for tests.
let graph_builds : Ref[Int32] = Ref(0)

///|
/// The work of the last seed's decomposition, 0 when it built no graph; for
/// tests.
let last_work : Ref[Int64] = Ref(0L)

///|
/// The constraint graph of a sketch reduced by cluster merging, relative to the
/// known points. More can become known later.
priv struct Decomposition {
  /// `None` when nothing can be placed or the sketch is too large.
  graph : Graph?
}

///|
/// Reduce the graph of the reading relative to the points `known`. `edits`: the
/// solve applies edits (it is no drag step), so a floating part whose relations
/// miss at the reference may float. `limit` bounds the work over its life.
fn Decomposition::new(
  reading : Reading,
  known : Array[@values.Vec2?],
  edits : Bool,
  limit : Int64,
) -> Decomposition {
  fn known_at(i : Int32) -> @values.Vec2? {
    match known.get(i) {
      Some(Some(p)) if p.is_finite() => Some(p)
      _ => None
    }
  }

  if !may_place(reading, known_at, edits) {
    return { graph: None, }
  }
  let graph = Graph::build(reading, known_at, limit)
  if graph is Some(g) {
    g.edits = edits
    g.reduce()
  }
  { graph, }
}

///|
fn Decomposition::built(self : Decomposition) -> Bool {
  self.graph is Some(_)
}

///|
/// The points are now known: merge what that lets merge.
fn Decomposition::know(
  self : Decomposition,
  points : Array[(Int32, @values.Vec2)],
) -> Unit {
  guard self.graph is Some(g) else { return }
  for p in points {
    if p.1.is_finite() {
      g.know(p.0, p.1)
    }
  }
  g.reduce()
}

///|
/// Where the ground cluster has point `i`, if it reached it.
fn Decomposition::pos(self : Decomposition, i : Int32) -> @values.Vec2? {
  guard self.graph is Some(g) else { return None }
  match g.pos(g.ground, g.node(i)) {
    Some(p) if p.is_finite() => Some(p)
    _ => None
  }
}

///|
/// The work the merge search did, and whether it stopped at its limit.
fn Decomposition::work(self : Decomposition) -> (Int64, Bool) {
  match self.graph {
    Some(g) => (g.work, g.work > g.limit)
    None => (0L, false)
  }
}

///|
fn Decomposition::exhausted(self : Decomposition) -> Bool {
  match self.graph {
    Some(g) => g.work > g.limit
    None => true
  }
}

///|
/// The rigid clusters that are free, or pinned at one point `anchor` gives, each
/// placed by its reference pose: its points but the pin with their places.
/// Pinned ones first, larger ones first, and only those the pose moves.
fn Decomposition::floats(
  self : Decomposition,
  anchor : (Int32) -> @values.Vec2?,
) -> Array[Array[(Int32, @values.Vec2)]] {
  match self.graph {
    Some(g) => g.floats(anchor)
    None => []
  }
}

///|
/// Can a decomposition place anything? A point it places has two relations (a
/// coincidence counts twice) to known points and to points that are rigid
/// themselves. Peeling the unknown points with fewer keeps every point it could
/// place; it places something only if one is kept next to a known point, or
/// (`edits`) a kept one misses a relation at the reference.
fn may_place(
  reading : Reading,
  known : (Int32) -> @values.Vec2?,
  edits : Bool,
) -> Bool {
  let n = reading.points()
  let adj : Array[Array[(Int32, Int32)]] = Array::makei(n, _ => [])
  let degree = Array::make(n, 0)
  fn join(p : Int32, q : Int32, w : Int32) {
    adj[p].push((q, w))
    degree[p] += w
    adj[q].push((p, w))
    degree[q] += w
  }

  for r in reading.rels {
    join(r.0, r.1, if r.2.joins() { 2 } else { 1 })
  }
  for pts in reading.tie_points {
    for i, p in pts {
      for k in (i + 1)..<pts.length() {
        join(p, pts[k], 1)
      }
    }
  }
  let alive = Array::makei(n, i => known(i) is None)
  let peel = []
  for i in 0..<n {
    if alive[i] && degree[i] < 2 {
      peel.push(i)
    }
  }
  while peel.pop() is Some(i) {
    alive[i] = false
    for entry in adj[i] {
      let (o, w) = entry
      if alive[o] {
        let was = degree[o]
        degree[o] = if w > was { 0 } else { was - w }
        if was >= 2 && degree[o] < 2 {
          peel.push(o)
        }
      }
    }
  }
  let view = { at: i => reading.before(i), oriented: true, }
  for i in 0..<n {
    if !alive[i] {
      continue
    }
    if adj[i].any(e => known(e.0) is Some(_)) {
      return true
    }
    if edits {
      match reading.before(i) {
        Some(at) if reading.holds(i, at, view) => ()
        _ => return true
      }
    }
  }
  false
}

///|
/// How much of a cluster's place is still free, least free first.
#derive(Eq, Compare)
priv enum Frame {
  /// The sketch's coordinates.
  Ground
  /// Those up to a translation.
  Oriented
  /// Those up to a rotation and a translation.
  Rigid
}

///|
priv struct Cluster {
  mut frame : Frame
  /// Each node's place in the cluster's frame.
  pts : @sorted_map.SortedMap[Int32, @values.Vec2]
  /// The point the cluster's constraints are written on at a node: coincident
  /// points may be apart in the reference.
  via : @sorted_map.SortedMap[Int32, Int32]
  /// The nodes whose neighbours `grow` has not tried yet.
  mut fresh : Array[Int32]
}

///|
priv enum BondAxis {
  AxisX
  AxisY
}

///|
/// The coordinate along the axis.
fn BondAxis::along(self : BondAxis, v : @values.Vec2) -> Double {
  match self {
    AxisX => v.x
    AxisY => v.y
  }
}

///|
fn BondAxis::join(
  self : BondAxis,
  along : Double,
  other : Double,
) -> @values.Vec2 {
  match self {
    AxisX => @values.vec2(along, other)
    AxisY => @values.vec2(other, along)
  }
}

///|
/// One horizontal or vertical relation alone between two nodes: along the axis
/// `hi` is `delta` past `lo`. `ends` are the points it is written on.
priv struct AxisBond {
  lo : Int32
  hi : Int32
  ends : (Int32, Int32)
  axis : BondAxis
  delta : Double
}

///|
/// The relations between one pair of nodes, signed from the lower to the higher;
/// `ends` the lowest pair of points they are written on.
priv struct Bundle {
  mut ends : (Int32, Int32)
  mut dist : Span?
  mut dx : Span?
  mut dy : Span?
}

///|
/// The agreed distance, dx and dy; `None` when readings disagree.
fn Bundle::agreed(self : Bundle) -> (Double?, Double?, Double?)? {
  fn one(s : Span?) -> Double?? {
    match s {
      None => Some(None)
      Some(s) =>
        match s.agreed() {
          Some(v) => Some(Some(v))
          None => None
        }
    }
  }

  guard one(self.dist) is Some(dist) &&
    one(self.dx) is Some(dx) &&
    one(self.dy) is Some(dy) else {
    return None
  }
  if dist is Some(len) &&
    dx is Some(x) &&
    dy is Some(y) &&
    !Rel::Dist(len).holds(@values.vec2_zero, @values.vec2(x, y), 0.0) {
    return None
  }
  Some((dist, dx, dy))
}

///|
/// A rotation then a translation taking `from` to `to`.
priv struct Motion {
  /// (cos, sin) of the rotation.
  rot : @values.Vec2
  from : @values.Vec2
  to : @values.Vec2
}

///|
fn Motion::translate(from : @values.Vec2, to : @values.Vec2) -> Motion {
  { rot: @values.vec2_x, from, to, }
}

///|
/// The motion taking `ua` to `wa` and the direction `ua`→`ub` onto `wa`→`wb`.
fn Motion::onto(
  ua : @values.Vec2,
  ub : @values.Vec2,
  wa : @values.Vec2,
  wb : @values.Vec2,
) -> Motion? {
  let (u, w) = (ub - ua, wb - wa)
  if !(u.len() > DEGENERATE && w.len() > DEGENERATE) {
    return None
  }
  guard @values.vec2(u.dot(w), u.cross(w)).normalized() is Some(rot) else {
    return None
  }
  Some({ rot, from: ua, to: wa, })
}

///|
fn Motion::apply(self : Motion, p : @values.Vec2) -> @values.Vec2 {
  let d = p - self.from
  self.to +
  @values.vec2(
    self.rot.x * d.x - self.rot.y * d.y,
    self.rot.y * d.x + self.rot.x * d.y,
  )
}

///|
/// (cos, sin) of the rotation turning each first vector onto its second best in
/// the least-squares sense; `None` when it is undecided.
fn best_turn(pairs : Array[(@values.Vec2, @values.Vec2)]) -> @values.Vec2? {
  let mut sum = @values.vec2_zero
  let mut scale = 0.0
  for pair in pairs {
    let (u, w) = pair
    sum = sum + @values.vec2(u.dot(w), u.cross(w))
    scale += u.len() * w.len()
  }
  if !(sum.len() > 1.0e-9 * scale) {
    return None
  }
  sum.normalized()
}

///|
/// A merge: the clusters taking part, each with its motion into the merged frame
/// (the first one's places win), and that frame.
priv struct Merge {
  frame : Frame
  parts : Array[(Int32, Motion?)]
}

///|
/// The point at distance `r` from `centre` whose coordinate along `axis` is
/// `along` past the centre's, on the side `ref_point` is on in the reference.
fn on_axis(
  axis : BondAxis,
  centre : @values.Vec2,
  r : Double,
  along : Double,
  ref_centre : @values.Vec2?,
  ref_point : @values.Vec2?,
) -> @values.Vec2? {
  fn loci(c : @values.Vec2) -> (Locus, Locus) {
    (Ring(c~, r~), Straight(o=c + axis.join(along, 0.0), d=axis.join(0.0, 1.0)))
  }

  crossing(loci(centre), ref_centre.map(loci), ref_point)
}

///|
/// The constraint graph reduced by cluster merging.
priv struct Graph {
  reading : Reading
  /// The node each point is: coincident points are one, the lowest of them.
  node_of : Array[Int32]
  points_of : Array[Array[Int32]]
  /// `None` once merged into another; a merge keeps its first cluster's slot.
  clusters : Array[Cluster?]
  /// Per cluster: waiting in `queue`.
  queued : Array[Bool]
  /// Per node: in a pair whose readings disagree.
  conflicted : Array[Bool]
  mut edits : Bool
  /// Per node: the clusters holding it, merged-away ones dropped lazily.
  holders : Array[Array[Int32]]
  bonds : Array[AxisBond]
  bonds_of : Array[Array[Int32]]
  queue : @deque.Deque[Int32]
  /// Every scan of the search is charged here; past `limit` it stops.
  mut work : Int64
  limit : Int64
  /// The ground cluster's slot, which no merge changes.
  mut ground : Int32
}

///|
fn new_cluster(frame : Frame) -> Cluster {
  {
    frame,
    pts: @sorted_map.from_array([]),
    via: @sorted_map.from_array([]),
    fresh: [],
  }
}

///|
fn Graph::build(
  reading : Reading,
  known : (Int32) -> @values.Vec2?,
  limit : Int64,
) -> Graph? {
  graph_builds.val += 1
  let n = reading.points()
  let parent = Array::makei(n, i => i)
  for r in reading.rels {
    if r.2.joins() {
      let a = @union_find.find(parent, r.0)
      let b = @union_find.find(parent, r.1)
      if a < b {
        @union_find.union(parent, b, a)
      } else {
        @union_find.union(parent, a, b)
      }
    }
  }
  let node_of = Array::makei(n, i => @union_find.find(parent, i))
  let points_of : Array[Array[Int32]] = Array::makei(n, _ => [])
  for i, node in node_of {
    points_of[node].push(i)
  }
  let g : Graph = {
    reading,
    node_of,
    points_of,
    clusters: [],
    queued: [],
    conflicted: Array::make(n, false),
    edits: false,
    holders: Array::makei(n, _ => []),
    bonds: [],
    bonds_of: Array::makei(n, _ => []),
    queue: @deque.Deque([]),
    work: 0L,
    limit,
    ground: 0,
  }
  let ground = new_cluster(Ground)
  for i in 0..<n {
    if known(i) is Some(p) {
      let node = g.node(i)
      if !ground.pts.contains(node) {
        ground.pts[node] = p
        ground.via[node] = i
      }
    }
  }
  let bundles : @sorted_map.SortedMap[(Int32, Int32), Bundle] = @sorted_map.from_array([],
  )
  for r in reading.rels {
    let (p, q, rel) = r
    let (axis, value) = match rel {
      Same => continue
      Dist(v) => (None, v)
      SameX => (Some(AxisX), 0.0)
      SameY => (Some(AxisY), 0.0)
      OffsetX(v) => (Some(AxisX), v)
      OffsetY(v) => (Some(AxisY), v)
    }
    let (a, b) = (g.node(p), g.node(q))
    if a == b {
      continue
    }
    let (lo, lp, hi, hp) = if a < b { (a, p, b, q) } else { (b, q, a, p) }
    // A signed offset takes the side its points are on before the solve; one
    // whose side is unknown is left to the solver.
    let v = match axis {
      None => value
      Some(_) if value == 0.0 => 0.0
      Some(axis) => {
        guard reading.before(lp) is Some(from) &&
          reading.before(hp) is Some(to) &&
          side(axis.along(to - from), value, fmax(mag(from), mag(to)))
          is Some(s) else {
          continue
        }
        s * value
      }
    }
    let bundle = match bundles.get((lo, hi)) {
      Some(bundle) => bundle
      None => {
        let bundle = { ends: (lp, hp), dist: None, dx: None, dy: None, }
        bundles[(lo, hi)] = bundle
        bundle
      }
    }
    if (lp, hp) < bundle.ends {
      bundle.ends = (lp, hp)
    }
    match axis {
      None => bundle.dist = Some(Span::including(bundle.dist, v))
      Some(AxisX) => bundle.dx = Some(Span::including(bundle.dx, v))
      Some(AxisY) => bundle.dy = Some(Span::including(bundle.dy, v))
    }
  }
  let pairs : Array[Cluster] = []
  for key, bundle in bundles {
    let (lo, hi) = key
    // Readings that disagree are left to the solver, which reports them.
    guard bundle.agreed() is Some((dist, dx, dy)) else {
      g.conflicted[lo] = true
      g.conflicted[hi] = true
      continue
    }
    let ends = bundle.ends
    if ground.pts.contains(lo) && ground.pts.contains(hi) {
      continue
    }
    let (ra, rb) = (reading.before(ends.0), reading.before(ends.1))
    fn oriented(v : @values.Vec2?) -> (@values.Vec2, Frame)? {
      v.map(v => (v, Oriented))
    }

    let offset = match (dx, dy, dist) {
      (Some(x), Some(y), _) => oriented(Some(@values.vec2(x, y)))
      (Some(x), None, Some(len)) =>
        oriented(on_axis(AxisX, @values.vec2_zero, len, x, ra, rb))
      (None, Some(y), Some(len)) =>
        oriented(on_axis(AxisY, @values.vec2_zero, len, y, ra, rb))
      (None, None, Some(len)) => {
        let dir = match (ra, rb) {
          (Some(a), Some(b)) => (b - a).normalized()
          _ => None
        }
        Some((dir.unwrap_or(@values.vec2_x).scale(len), Rigid))
      }
      (Some(delta), None, None) => {
        g.bond({ lo, hi, ends, axis: AxisX, delta, })
        None
      }
      (None, Some(delta), None) => {
        g.bond({ lo, hi, ends, axis: AxisY, delta, })
        None
      }
      (None, None, None) => None
    }
    if offset is Some((v, frame)) {
      let base = reading.before(lo).unwrap_or(@values.vec2_zero)
      let c = new_cluster(frame)
      c.pts[lo] = base
      c.pts[hi] = base + v
      c.via[lo] = ends.0
      c.via[hi] = ends.1
      c.fresh = [lo, hi]
      pairs.push(c)
    }
    if pairs.length() > MAX_CLUSTERS {
      return None
    }
  }
  g.ground = 0
  g.clusters.push(Some(ground))
  for c in pairs {
    g.clusters.push(Some(c))
  }
  for id, c in g.clusters {
    if c is Some(c) {
      for node in c.pts.keys() {
        g.holders[node].push(id)
      }
    }
    g.queued.push(true)
    g.queue.push_back(id)
  }
  Some(g)
}

///|
/// Point `i` is known at `at`: add it to the ground and queue the other clusters
/// holding it.
fn Graph::know(self : Graph, i : Int32, at : @values.Vec2) -> Unit {
  let node = self.node(i)
  guard self.cluster(self.ground) is Some(ground) else { return }
  if ground.pts.contains(node) {
    return
  }
  ground.pts[node] = at
  ground.via[node] = i
  self.join(node, self.ground)
}

///|
/// `node` joined cluster `id`: queue the other clusters holding it.
fn Graph::join(self : Graph, node : Int32, id : Int32) -> Unit {
  guard self.holders.get(node) is Some(list) else { return }
  for c in list {
    enqueue(self.queued, self.queue, c)
  }
  list.push(id)
}

///|
fn Graph::bond(self : Graph, b : AxisBond) -> Unit {
  let id = self.bonds.length()
  self.bonds.push(b)
  self.bonds_of[b.lo].push(id)
  self.bonds_of[b.hi].push(id)
}

///|
/// The node of point `i`.
fn Graph::node(self : Graph, i : Int32) -> Int32 {
  self.node_of.get(i).unwrap_or(i)
}

///|
/// Where the reference has `node`, as cluster `id` constrains it.
fn Graph::at_node(self : Graph, id : Int32, node : Int32) -> @values.Vec2? {
  let point = match self.cluster(id) {
    Some(c) => c.via.get(node).unwrap_or(node)
    None => node
  }
  self.reading.before(point)
}

///|
fn Graph::cluster(self : Graph, id : Int32) -> Cluster? {
  match self.clusters.get(id) {
    Some(c) => c
    None => None
  }
}

///|
fn Graph::pos(self : Graph, id : Int32, node : Int32) -> @values.Vec2? {
  match self.cluster(id) {
    Some(c) => c.pts.get(node)
    None => None
  }
}

///|
fn Graph::frame(self : Graph, id : Int32) -> Frame {
  match self.cluster(id) {
    Some(c) => c.frame
    None => Rigid
  }
}

///|
/// The nodes `x` and `y` share.
fn Graph::common(self : Graph, x : Int32, y : Int32) -> Array[Int32] {
  guard self.cluster(x) is Some(a) && self.cluster(y) is Some(b) else {
    return []
  }
  let (small, big) = if a.pts.length() <= b.pts.length() {
    (a, b)
  } else {
    (b, a)
  }
  let out = []
  for n in small.pts.keys() {
    if big.pts.contains(n) {
      out.push(n)
    }
  }
  out
}

///|
/// The cost of scanning a rigid cluster's nodes and their axis bonds.
fn Graph::bond_load(self : Graph, id : Int32) -> Int64 {
  let mut load = 0L
  if self.cluster(id) is Some(c) && c.frame is Rigid {
    for n in c.pts.keys() {
      load += 1L + self.bonds_of[n].length().to_int64()
    }
  }
  load
}

///|
/// Merge and grow clusters until no step applies. A cluster is queued again only
/// after a step changed it or one it shares a node with, and every scan is
/// charged, which bounds the loop.
fn Graph::reduce(self : Graph) -> Unit {
  while self.queue.pop_front() is Some(id) {
    self.queued[id] = false
    self.work += 1L
    if self.work > self.limit {
      return
    }
    if self.find_merge(id) is Some(m) {
      self.absorb(m)
    } else if self.grow(id) {
      enqueue(self.queued, self.queue, id)
    }
  }
}

///|
/// The first step `id` takes part in.
fn Graph::find_merge(self : Graph, id : Int32) -> Merge? {
  self.work += self.bond_load(id)
  if self.orient(id) is Some(m) {
    return Some(m)
  }
  guard self.cluster(id) is Some(xc) else { return None }
  let nodes = xc.pts.keys().to_array()
  // Pairs first, up to the first merge.
  let tried : Map[Int32, Unit] = Map([])
  for n in nodes {
    for other in self.holders[n] {
      self.work += 1L
      if self.work > self.limit {
        return None
      }
      guard self.cluster(other) is Some(c) else { continue }
      if other == id || tried.contains(other) {
        continue
      }
      tried[other] = ()
      let size = c.pts.length()
      self.work += (if size < nodes.length() { size } else { nodes.length() }).to_int64()
      if self.pair(id, other, self.common(id, other)) is Some(m) {
        return Some(m)
      }
    }
  }
  if self.work > self.limit {
    return None
  }
  // The neighbours with the nodes they share.
  let shared : @sorted_map.SortedMap[Int32, Array[Int32]] = @sorted_map.from_array([],
  )
  for node in nodes {
    let list = self.holders[node]
    list.retain(c => self.cluster(c) is Some(_))
    self.work += list.length().to_int64()
    for other in list {
      if other != id {
        match shared.get(other) {
          Some(ns) => ns.push(node)
          None => shared[other] = [node]
        }
      }
    }
  }
  // Triangles: y shares `a` with x, z holds a node `b` of y and shares another
  // node `c` with x.
  for y, ys in shared {
    guard ys is [a, ..] && self.cluster(y) is Some(yc) else { continue }
    for b in yc.pts.keys() {
      if xc.pts.contains(b) {
        continue
      }
      self.work += 1L
      for z in self.holders[b] {
        self.work += 1L
        if self.work > self.limit {
          return None
        }
        if z != y &&
          shared.get(z) is Some(zs) &&
          other_than(zs, a) is Some(c) &&
          self.triangle(id, y, z, a, b, c) is Some(m) {
          return Some(m)
        }
      }
    }
  }
  if self.work > self.limit {
    return None
  }
  for other, nodes in shared {
    if nodes is [pivot] {
      self.work += self.bond_load(id) + self.bond_load(other)
      if self.work > self.limit {
        return None
      }
      if self.hinge(id, other, pivot) is Some(m) {
        return Some(m)
      }
    }
  }
  None
}

///|
/// A rigid cluster holding both ends of an axis bond turns until it holds, the
/// bond's other component staying on its reference side.
fn Graph::orient(self : Graph, id : Int32) -> Merge? {
  guard self.cluster(id) is Some(c) && c.frame is Rigid else { return None }
  for n in c.pts.keys() {
    for b in self.bonds_of[n] {
      let bond = self.bonds[b]
      if c.pts.get(bond.lo) is Some(lo) &&
        c.pts.get(bond.hi) is Some(hi) &&
        on_axis(
          bond.axis,
          lo,
          lo.dist(hi),
          bond.delta,
          self.reading.before(bond.ends.0),
          self.reading.before(bond.ends.1),
        )
        is Some(target) &&
        Motion::onto(lo, hi, lo, target) is Some(m) {
        return Some({ frame: Oriented, parts: [(id, Some(m))], })
      }
    }
  }
  None
}

///|
/// Two clusters sharing points: two that are not rigid by translation, a rigid
/// one onto two shared points.
fn Graph::pair(
  self : Graph,
  x : Int32,
  y : Int32,
  shared : Array[Int32],
) -> Merge? {
  // The least free frame is kept; between equals the larger one stays put.
  fn key(c : Int32) -> (Frame, Int32) {
    (
      self.frame(c),
      match self.cluster(c) {
        Some(c) => -c.pts.length()
        None => 0
      },
    )
  }

  let (base, moved) = if key(y) < key(x) { (y, x) } else { (x, y) }
  guard shared is [a, .. rest] &&
    self.pos(base, a) is Some(wa) &&
    self.pos(moved, a) is Some(ua) else {
    return None
  }
  let m = if !(self.frame(moved) is Rigid) {
    Motion::translate(ua, wa)
  } else {
    // The shared point farthest from `a` gives the best direction.
    let mut far = -1
    let mut far_dist = -1.0
    for n in rest {
      let d = match self.pos(base, n) {
        Some(w) => w.dist(wa)
        None => 0.0
      }
      if d >= far_dist || d.is_nan() {
        far = n
        far_dist = d
      }
    }
    guard self.pos(moved, far) is Some(ub) &&
      self.pos(base, far) is Some(wb) &&
      Motion::onto(ua, ub, wa, wb) is Some(m) else {
      return None
    }
    m
  }
  Some({ frame: self.frame(base), parts: [(base, None), (moved, Some(m))], })
}

///|
/// Owen's triangle step: x ∋ c, a; y ∋ a, b; z ∋ b, c. The triangle is
/// constructed in the frame of the least free cluster, keeping its turn in the
/// reference, and the other two, rigid, are moved onto it.
fn Graph::triangle(
  self : Graph,
  x : Int32,
  y : Int32,
  z : Int32,
  a : Int32,
  b : Int32,
  c : Int32,
) -> Merge? {
  // Each cluster with the two shared nodes it holds, in cyclic order.
  let held : FixedArray[(Int32, Int32, Int32)] = [
    (x, c, a),
    (y, a, b),
    (z, b, c),
  ]
  let mut base = 0
  for i in 1..<3 {
    if self.frame(held[i].0) < self.frame(held[base].0) {
      base = i
    }
  }
  let (kp, p, r) = held[base]
  let (kr, _, q) = held[(base + 1) % 3]
  let (kq, _, _) = held[(base + 2) % 3]
  if !(self.frame(kr) is Rigid && self.frame(kq) is Rigid) {
    return None
  }
  guard self.pos(kp, p) is Some(wp) &&
    self.pos(kp, r) is Some(wr) &&
    self.pos(kr, r) is Some(rr) &&
    self.pos(kr, q) is Some(rq) &&
    self.pos(kq, q) is Some(qq) &&
    self.pos(kq, p) is Some(qp) else {
    return None
  }
  let (to_p, to_r) = (qp.dist(qq), rr.dist(rq))
  fn circles(p : @values.Vec2, r : @values.Vec2) -> (Locus, Locus) {
    (Ring(c=p, r=to_p), Ring(c=r, r=to_r))
  }

  let then = match (self.at_node(kp, p), self.at_node(kp, r)) {
    (Some(p), Some(r)) => Some(circles(p, r))
    _ => None
  }
  // q keeps the turn p→r→q it has in the reference.
  guard crossing(circles(wp, wr), then, self.at_node(kr, q)) is Some(wq) &&
    Motion::onto(rr, rq, wr, wq) is Some(mr) &&
    Motion::onto(qq, qp, wq, wp) is Some(mq) else {
    return None
  }
  Some({
    frame: self.frame(kp),
    parts: [(kp, None), (kr, Some(mr)), (kq, Some(mq))],
  })
}

///|
/// A rigid cluster pinned at one point of one that is not turns about the pin
/// until an axis bond between them holds.
fn Graph::hinge(self : Graph, x : Int32, y : Int32, pivot : Int32) -> Merge? {
  let (base, moved) = if self.frame(y) < self.frame(x) {
    (y, x)
  } else {
    (x, y)
  }
  if self.frame(base) is Rigid || !(self.frame(moved) is Rigid) {
    return None
  }
  guard self.cluster(base) is Some(bc) &&
    self.cluster(moved) is Some(mc) &&
    bc.pts.get(pivot) is Some(centre) &&
    mc.pts.get(pivot) is Some(local_pivot) else {
    return None
  }
  let pin = self.at_node(moved, pivot)
  for u, local_u in mc.pts {
    if u == pivot {
      continue
    }
    let radius = local_u.dist(local_pivot)
    for b in self.bonds_of[u] {
      let bond = self.bonds[b]
      let (other, delta, end) = if bond.hi == u {
        (bond.lo, bond.delta, bond.ends.1)
      } else {
        (bond.hi, -bond.delta, bond.ends.0)
      }
      guard bc.pts.get(other) is Some(at) else { continue }
      let along = bond.axis.along(at - centre)
      if on_axis(
          bond.axis,
          centre,
          radius,
          along + delta,
          pin,
          self.reading.before(end),
        )
        is Some(target) &&
        Motion::onto(local_pivot, local_u, centre, target) is Some(m) {
        return Some({
          frame: self.frame(base),
          parts: [(base, None), (moved, Some(m))],
        })
      }
    }
  }
  None
}

///|
/// Owen's single-point merge: every point outside cluster `id` whose relations
/// and ties to its points cross at one place joins it. Only the neighbours of
/// nodes not tried before are tried. The ground grows by propagation instead.
/// True when a point joined.
fn Graph::grow(self : Graph, id : Int32) -> Bool {
  if self.ground == id {
    return false
  }
  guard self.cluster(id) is Some(c) else { return false }
  let oriented = !(c.frame is Rigid)
  let scan = c.fresh
  c.fresh = []
  let mut grown = false
  let view = { at: i => c.pts.get(self.node(i)), oriented, }
  // Out of budget: the nodes not scanned stay fresh.
  fn stop(node : Int32) {
    c.fresh.append(scan)
    c.fresh.push(node)
  }

  while scan.pop() is Some(node) {
    // The points outside the cluster related to a point of `node`.
    let candidates : @sorted_map.SortedMap[Int32, Unit] = @sorted_map.from_array([],
    )
    for p in self.points_of[node] {
      let woken = self.reading.woken(p)
      self.work += woken.length().to_int64()
      let near = self.reading.adj(p).map(e => e.other(p))
      near.append(woken)
      for o in near {
        self.work += 1L
        if self.work > self.limit {
          stop(node)
          return grown
        }
        if !c.pts.contains(self.node(o)) {
          candidates[o] = ()
        }
      }
    }
    for t in candidates.keys() {
      if self.work > self.limit {
        stop(node)
        return grown
      }
      let joining = self.node(t)
      if c.pts.contains(joining) {
        continue
      }
      let items = self.reading.items(t, view)
      let fix = place(items, self.reading.before(t))
      let pairs = items.length().to_int64()
      self.work += 1L +
        self.reading.adj(t).length().to_int64() +
        self.reading.ties_of(t).length().to_int64() +
        pairs * pairs
      guard fix is Some({ at, transversal: true, .. }) else { continue }
      c.pts[joining] = at
      c.via[joining] = t
      self.join(joining, id)
      scan.push(joining)
      grown = true
    }
  }
  grown
}

///|
/// See `Decomposition::floats`.
fn Graph::floats(
  self : Graph,
  anchor : (Int32) -> @values.Vec2?,
) -> Array[Array[(Int32, @values.Vec2)]] {
  fn node_at(n : Int32) -> @values.Vec2? {
    for i in self.points_of[n] {
      if anchor(i) is Some(at) {
        return Some(at)
      }
    }
    None
  }

  let work = Ref(0L)
  // (pinned first, larger first, lower slot first) and the pin with its place.
  let picks : Array[((Bool, Int32, Int32), (Int32, @values.Vec2)?)] = []
  for id, c in self.clusters {
    guard c is Some(c) && self.ground != id else { continue }
    work.val += c.pts.length().to_int64()
    if self.work + work.val > self.limit {
      self.work += work.val
      return []
    }
    if c.pts.keys().any(n => self.conflicted[n]) {
      continue
    }
    let mut pin = None
    let mut more = false
    for n in c.pts.keys() {
      if node_at(n) is Some(at) {
        if pin is Some(_) {
          more = true
          break
        }
        pin = Some((n, at))
      }
    }
    let eligible = match c.frame {
      Rigid => c.pts.length() >= 3 && !more
      Oriented => c.pts.length() >= 2 && pin is None
      Ground => false
    }
    if eligible &&
      (
        (pin is Some((n, at)) && self.at_node(id, n) != Some(at)) ||
        (self.edits && self.misses(c, work))
      ) {
      picks.push(((pin is None, -c.pts.length(), id), pin))
    }
  }
  self.work += work.val
  picks.sort_by((a, b) => a.0.compare(b.0))
  let out = []
  for pick in picks {
    if self.pose(pick.0.2, pick.1) is Some(places) {
      out.push(places)
    }
  }
  out
}

///|
/// Does a relation or tie among the cluster's points miss at the reference, or a
/// point have no place there?
fn Graph::misses(self : Graph, c : Cluster, work : Ref[Int64]) -> Bool {
  let view = {
    at: i => {
      if c.pts.contains(self.node(i)) {
        self.reading.before(i)
      } else {
        None
      }
    },
    oriented: true,
  }
  for n in c.pts.keys() {
    for i in self.points_of[n] {
      work.val += 1L +
        self.reading.adj(i).length().to_int64() +
        self.reading.ties_of(i).length().to_int64()
      match self.reading.before(i) {
        Some(at) if self.reading.holds(i, at, view) => ()
        _ => return true
      }
    }
  }
  false
}

///|
/// The points of cluster `id` but the pin's where its reference pose puts them:
/// free, the rotation and translation that fit its points to their reference
/// best; pinned, that turn about the pin; oriented, a translation. `None` when
/// the reference decides no pose.
fn Graph::pose(
  self : Graph,
  id : Int32,
  pin : (Int32, @values.Vec2)?,
) -> Array[(Int32, @values.Vec2)]? {
  guard self.cluster(id) is Some(c) else { return None }
  let moved = []
  for n, p in c.pts {
    if !(pin is Some((q, _)) && q == n) {
      moved.push((n, p))
    }
  }
  // Each node but the pin: its place in the cluster and in the reference.
  let pairs = []
  for m in moved {
    if self.at_node(id, m.0) is Some(at) {
      pairs.push((m.1, at))
    }
  }
  fn centroids() {
    let mut su = @values.vec2_zero
    let mut sw = @values.vec2_zero
    for pair in pairs {
      su = su + pair.0
      sw = sw + pair.1
    }
    let k = pairs.length().to_double()
    (su.over(k), sw.over(k))
  }

  // The point the cluster turns about, in its frame and at its reference, where
  // it goes, and whether the cluster turns.
  let (from, about, to, turns) = match (c.frame, pin) {
    (Oriented, None) if !pairs.is_empty() => {
      let (from, to) = centroids()
      (from, to, to, false)
    }
    (Rigid, Some((pin, at))) => {
      guard c.pts.get(pin) is Some(from) else { return None }
      (from, self.at_node(id, pin).unwrap_or(at), at, true)
    }
    (Rigid, None) if pairs.length() >= 2 => {
      let (from, to) = centroids()
      (from, to, to, true)
    }
    _ => return None
  }
  let rot = if turns {
    guard best_turn(pairs.map(p => (p.0 - from, p.1 - about))) is Some(rot) else {
      return None
    }
    rot
  } else {
    @values.vec2_x
  }
  let motion : Motion = { rot, from, to, }
  let out = []
  for m in moved {
    let at = motion.apply(m.1)
    if !at.is_finite() {
      return None
    }
    for i in self.points_of[m.0] {
      out.push((i, at))
    }
  }
  Some(out)
}

///|
/// Replace the merged clusters by their union, in the first one's slot, and
/// queue it.
fn Graph::absorb(self : Graph, m : Merge) -> Unit {
  guard m.parts is [(base, base_motion), .. rest] &&
    self.cluster(base) is Some(merged) else {
    return
  }
  merged.frame = m.frame
  // Only `orient` moves the first one; an oriented cluster reads relations along
  // the axes, so every node is tried again.
  if rest.is_empty() {
    self.work += merged.pts.length().to_int64()
    let nodes = merged.pts.keys().to_array()
    if base_motion is Some(motion) {
      for n in nodes {
        if merged.pts.get(n) is Some(p) {
          merged.pts[n] = motion.apply(p)
        }
      }
    }
    merged.fresh = nodes
  }
  for part in rest {
    let (id, motion) = part
    guard self.cluster(id) is Some(c) && motion is Some(motion) else {
      continue
    }
    self.clusters[id] = None
    self.work += c.pts.length().to_int64()
    for node, p in c.pts {
      if !merged.pts.contains(node) {
        merged.pts[node] = motion.apply(p)
        merged.fresh.push(node)
        if c.via.get(node) is Some(point) && !merged.via.contains(node) {
          merged.via[node] = point
        }
        self.holders[node].push(base)
      }
    }
  }
  // The ground grows by propagation: it keeps no nodes to try.
  if merged.frame is Ground {
    merged.fresh.clear()
  }
  enqueue(self.queued, self.queue, base)
}

///|
/// The first of `nodes` that is not `a`.
fn other_than(nodes : Array[Int32], a : Int32) -> Int32? {
  for n in nodes {
    if n != a {
      return Some(n)
    }
  }
  None
}

///|
/// Queue `i` unless it waits there already.
fn enqueue(
  queued : Array[Bool],
  queue : @deque.Deque[Int32],
  i : Int32,
) -> Unit {
  if queued.get(i) is Some(false) {
    queued[i] = true
    queue.push_back(i)
  }
}
