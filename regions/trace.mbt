// `crates/sketch/src/profiles.rs`, `island_loops`, its last part: tracing the closed loops of
// an island's graph.

///|
/// One island's closed loops, and whether its search was cut short.
priv struct Island {
  loops : Array[IslandLoop]
  incomplete : Bool
}

///|
priv struct IslandLoop {
  lp : @values.Loop2
  poly : @geom.Ring[@values.Vec2]
  ids : Array[String]
  /// For each piece of `ids`, the other curves lying on it (`without_overlaps`); empty for a
  /// whole circle.
  alternates : Array[Array[String]]
  /// Connected component within the island (loops of one component never nest); below 0 for a
  /// whole circle.
  comp : Int32
  complete : Array[String]?
  /// Place in the order a search over the whole sketch finds loops: (0, circle curve, 0) for a
  /// whole circle, (1, curve of the first edge, first half-edge) for a traced face.
  key : (Int32, Int32, Int32)
  bounds : @geom.Aabb2
  area : Double
}

///|
fn IslandLoop::new(
  lp : @values.Loop2,
  ids : Array[String],
  alternates : Array[Array[String]],
  comp : Int32,
  complete : Array[String]?,
  key : (Int32, Int32, Int32),
) -> IslandLoop {
  let poly = lp.polyline(CONTAINS_TOL)
  let bounds = hull(poly.items)
  let area = lp.signed_area().abs()
  { lp, poly, ids, alternates, comp, complete, key, bounds, area, }
}

///|
/// The closed loops of one island of profile curves (`curves`, in sketch order), before they
/// are nested into profiles. Everything here only looks at curves of the island: curves of
/// other islands are too far away to cut, join or overlap any of them (see `islands`).
fn island_loops(
  d : Drawing,
  curves : Array[Int32],
  max_edges : Int32,
) -> Island {
  let tol = MERGE_TOL * 10.0
  let island = IslandEnds::of(d, curves)
  let groups = Array::makei(island.points.length(), i => i)
  let joined = merge_nearby_endpoints(d, island, groups, max_edges)
  let groups = Array::makei(groups.length(), i => @union_find.find(groups, i))
  let given = Shapes::of(d, curves, max_edges, tol)
  let incomplete = !joined ||
    !given.complete ||
    given.shapes.length() > MAX_PROFILE_EDGES
  let found = find_cuts(d, given, island, groups, tol)
  let corners : Corners = {
    nodes: Nodes::new(tol),
    island,
    groups,
    of_group: Array::make(groups.length(), None),
  }
  // Where curves meet at their carriers' crossing, the cuts on each lie within the tolerance of
  // that point, though not always of each other: they meet at a node there.
  for a in found.anchors {
    corners.node(a, None) |> ignore
  }
  let loops : Array[IslandLoop] = []
  let edges = split(d, given, found, corners, tol, loops)
  let n = corners.nodes.points.length()
  let collapsed = collapse_short(n, edges, tol)
  // One edge where pieces overlap, then prune dangling edges.
  let twins = without_overlaps(edges, tol)
  let alive = twins.map(t => t is None)
  // The curves of the pieces left out on each kept piece (a side drawn on a projected edge).
  let also : Array[Array[String]] = Array::makei(edges.length(), _ => [])
  for i, twin in twins {
    if twin is Some(k) && !also[k].contains(edges[i].id) {
      also[k].push(edges[i].id)
    }
  }
  let unambiguous = !collapsed && alive.all(a => a)
  let degree = prune_dangling_edges(n, edges, alive)
  check_coverage(d, edges, alive, degree, unambiguous)
  // Components over nodes for nesting.
  let comp = Array::makei(n, i => i)
  for i, e in edges {
    if alive[i] {
      @union_find.union(comp, e.v, e.u)
    }
  }
  let ends = if alive.contains(true) { own_ends(given.shapes, tol) } else { [] }
  let tracer : Tracer = {
    d,
    tol,
    given,
    n,
    edges,
    alive,
    also,
    comp,
    ends: CurveEndIndex::new(ends, tol),
    courses: Array::make(edges.length() * 2, None),
  }
  let slivers = tracer.trace(loops, true)
  if !slivers.is_empty() {
    // Without the slivers' chords, once more.
    for i in slivers {
      alive[i] = false
    }
    let whole = loops.filter(l => l.key.0 == 0)
    tracer.trace(whole, false) |> ignore
    return { loops: whole, incomplete, }
  }
  { loops, incomplete, }
}

///|
/// The curves' own ends: a piece end no other piece of the same curve shares (a free-form
/// curve's chord joints are shared; a closed curve has none).
fn own_ends(shapes : Array[Drawn], tol : Double) -> Array[@values.Vec2] {
  let by_curve : Map[Int32, Array[@values.Vec2]] = Map([])
  for s in shapes {
    if shape_ends(s.shape) is Some((a, b)) {
      by_curve.add_to(s.curve, a)
      by_curve.add_to(s.curve, b)
    }
  }
  let out = []
  for _, pts in by_curve {
    for i, p in pts {
      // A chord joint's match is the neighbouring endpoint, so test those first: the scan stays
      // linear for a curve of many chords, and only true curve ends search the rest.
      let near = (j : Int32) => pts.get(j) is Some(q) && q.dist(p) <= tol
      if (i > 0 && near(i - 1)) || near(i + 1) {
        continue
      }
      let mut shared = false
      for j in 0..<pts.length() {
        if j != i && near(j) {
          shared = true
          break
        }
      }
      if !shared {
        out.push(p)
      }
    }
  }
  out
}

///|
/// What the walk around the graph's faces reads.
priv struct Tracer {
  d : Drawing
  tol : Double
  given : Shapes
  n : Int32
  edges : Array[Edge]
  alive : Array[Bool]
  also : Array[Array[String]]
  comp : Array[Int32]
  ends : CurveEndIndex
  /// The walk asks for a half-edge's course when it takes it, at its twin, and at each corner
  /// it turns past it. It depends only on the edge, which no pass changes: worked out once.
  courses : Array[@values.Seg2?]
}

///|
fn Tracer::step(self : Tracer, h : Int32) -> Step {
  let edge = self.edges[h / 2]
  if h % 2 == 0 {
    { half: h, from: edge.u, to: edge.v, edge, }
  } else {
    { half: h, from: edge.v, to: edge.u, edge, }
  }
}

///|
/// The segment of a step in its own direction.
fn Step::seg(self : Step) -> @values.Seg2 {
  if self.forward() {
    self.edge.seg
  } else {
    self.edge.seg.reversed()
  }
}

///|
/// How a half-edge leaves its start and reaches its end: a chord sampled from a free-form curve
/// by the part of the exact curve it stands for, so that the turn at a corner sees the curve's
/// own tangent and bend (a chord of a spline that leaves a corner along an arc, on the arc's
/// outside, starts off on its inside).
fn Tracer::course(self : Tracer, h : Int32) -> @values.Seg2 {
  if self.courses[h] is Some(s) {
    return s
  }
  let step = self.step(h)
  let seg = step.seg()
  let mut course = seg
  if step.edge.tag is Some(tag) &&
    self.given.exact.get(tag.curve) is Some(ex) &&
    ex.get(tag.segment) is Some(whole) &&
    exact_between(whole, seg.start(), seg.end(), self.tol) is Some(part) {
    course = part
  }
  self.courses[h] = Some(course)
  course
}

///|
/// The half-edges around the face to the left of `start`, marking them in `visited`; `None`
/// where the walk does not come back to it.
fn Tracer::walk(
  self : Tracer,
  start : Int32,
  outgoing : Array[Array[Int32]],
  visited : Array[Bool],
) -> Array[Step]? {
  let steps = []
  let mut h = start
  while true {
    visited[h] = true
    let step = self.step(h)
    steps.push(step)
    let back = (-self.course(h).end_tangent()).angle()
    let twin = h ^ 1
    let kt = curvature(self.course(twin))
    let leaving = []
    for o in outgoing[step.to] {
      if o != twin {
        leaving.push((self.course(o), o))
      }
    }
    guard first_turn(back, kt, chord(step.edge.seg), leaving) is Some(next) else {
      return None
    }
    if next == start {
      return Some(steps)
    }
    if visited[next] {
      return None
    }
    h = next
  }
  None
}

///|
/// Traces every face of the alive edges and adds its loop to `loops`. On the `first` pass,
/// returns the chords (as edges) of the slivers found.
fn Tracer::trace(
  self : Tracer,
  loops : Array[IslandLoop],
  first : Bool,
) -> Array[Int32] {
  let halves = self.edges.length() * 2
  let slivers = []
  // Half-edges whose twins lobes left out, and for each loop kept its half-edges where it is
  // thinner than `LOBE_WIDTH`.
  let lobe_twins : @hashset.HashSet[Int32] = @hashset.HashSet([])
  let thin : Map[Int32, Array[Step]] = Map([])
  let joints = node_joints(self.n, self.edges, self.alive)
  let outgoing : Array[Array[Int32]] = Array::makei(self.n, _ => [])
  for i, e in self.edges {
    if self.alive[i] {
      outgoing[e.u].push(2 * i)
      outgoing[e.v].push(2 * i + 1)
    }
  }
  let visited = Array::make(halves, false)
  for start in 0..<halves {
    if !self.alive[start / 2] || visited[start] {
      continue
    }
    guard self.walk(start, outgoing, visited) is Some(walked) else { continue }
    let mut steps = walked
    let mut segs = steps.map(s => s.seg())
    let keep = without_lobes_of_no_area(segs, steps, p => self.ends.contains(p))
    if keep.contains(false) {
      // The lobe traced from its other side is a loop of its own: no region either (below).
      for i, k in keep {
        if !k {
          lobe_twins.insert(steps[i].half ^ 1)
        }
      }
      segs = kept_of(segs, keep)
      steps = kept_of(steps, keep)
    }
    close_graph_joints(segs, steps, joints, TANGENT_JOIN_TOL)
    let tagged = (of : (Edge) -> Piece?) => {
      steps.map(s => {
        of(s.edge).map(piece => Tag::{ piece, forward: s.forward(), })
      })
    }
    let segs = restore_exact(segs, tagged(e => e.tag), self.given.exact)
    close_line_joints(segs, ENDPOINT_JOIN_TOL)
    let lp : @values.Loop2 = { segs, }
    let area = lp.signed_area()
    let perimeter = perimeter(segs)
    // A sliver a chorded curve's chords leave against an analytic curve where the two only
    // touch: the tangent contact is found as two crossings a few hundredths apart. The drawing
    // has no region there, so its longest chord goes and the sliver joins the region across it
    // (one more pass) -- but only where its corners are crossings, not a curve's own ends: a
    // thin region a curve closes against its chord, at its ends, is a region.
    if first &&
      area > 1.0e-9 &&
      area < SLIVER_AREA &&
      2.0 * area / perimeter.fmax(1.0e-12) < SLIVER_WIDTH &&
      !segs.any(s => self.ends.contains(s.start())) {
      let mut longest : (Double, Int32)? = None
      for s in steps {
        if !s.edge.analytic {
          let length = s.edge.seg.length()
          if longest is None ||
            (longest is Some((l, _)) && total_cmp(length, l) >= 0) {
            longest = Some((length, s.half / 2))
          }
        }
      }
      if longest is Some((_, i)) {
        slivers.push(i)
      }
    }
    // A loop smaller than 1e-9 mm squared is still a region where it is wider than the merge
    // tolerance: a circle crossing a polygon's sides a hair from a corner leaves a sliver of
    // 5e-11 mm squared that is 3e-6 mm wide (#20992). Only a loop thinner than that (round-off)
    // is no region.
    let has_width = area > 0.0 &&
      2.0 * area / perimeter.fmax(1.0e-12) > MERGE_TOL
    if area > 1.0e-9 || has_width {
      let edge = self.edges[start / 2]
      let complete = if self.given.complete {
        complete_loop(tagged(e => e.coverage), self.given.expected, self.d)
      } else {
        None
      }
      if 2.0 * area.abs() < LOBE_WIDTH * perimeter {
        thin[loops.length()] = steps
      }
      loops.push(
        IslandLoop::new(
          lp,
          steps.map(s => s.edge.id),
          steps.map(s => self.also[s.half / 2]),
          @union_find.find(self.comp, edge.u),
          complete,
          (1, edge.curve, start),
        ),
      )
    }
  }
  // A thin loop made only of the other sides of lobes another loop left out is that lobe seen
  // from outside: no region of its own, so "all" doesn't build it alone (#22630).
  let mut i = 0
  loops.retain(_ => {
    let gone = thin.get(i) is Some(steps) &&
      !steps.is_empty() &&
      steps.all(s => lobe_twins.contains(s.half))
    i += 1
    !gone
  })
  slivers
}

///|
/// The length of a loop.
fn perimeter(segs : Array[@values.Seg2]) -> Double {
  let mut sum = 0.0
  for s in segs {
    sum += s.length()
  }
  sum
}

///|
/// The items whose place in `keep` says so.
fn[T] kept_of(items : Array[T], keep : Array[Bool]) -> Array[T] {
  let out = []
  for i, item in items {
    if keep[i] {
      out.push(item)
    }
  }
  out
}

///|
/// Which half-edges of a traced loop stay: a lobe (a stretch back to the node it left) of no
/// area is left out, as the lens two near-tangent crossings leave (#14182), and so is one
/// thinner than `LOBE_WIDTH` in a loop that is not, as an outline folding back on itself leaves
/// (#22630): where two curves cross, never at a curve's end (`at_end`), where a thin region
/// drawn on its own touches another outline at a corner.
fn without_lobes_of_no_area(
  segs : Array[@values.Seg2],
  steps : Array[Step],
  at_end : (@values.Vec2) -> Bool,
) -> Array[Bool] {
  let n = segs.length()
  let keep = Array::make(n, true)
  // The edges leaving each node, in loop order: a lobe closes only at a node two edges leave. A
  // loop through its nodes once each (an imported outline does) has none, so the search below
  // would look the whole loop round for every edge of it: time in the square of its length.
  // Where two edges do leave a node, the next of them after an edge is found without scanning.
  let starts : Map[Int32, Array[Int32]] = Map([])
  for i, s in steps {
    starts.add_to(s.from, i)
  }
  if starts.length() == steps.length() {
    return keep
  }
  // Thin lobes go only from a loop that is not thin itself: a thin region (a flat curve over
  // its chord, sampled into pieces that meet the chord) is made of such lobes and stays whole.
  let wide_loop = 2.0 * area_about_start(segs).abs() >=
    LOBE_WIDTH * perimeter(segs)
  // The edges taken out so far: the search stops at the first of them, as the loop it walks
  // does.
  let removed : @sorted_set.SortedSet[Int32] = @sorted_set.SortedSet([])
  let none_removed = (low : Int32, high : Int32) => {
    low > high || removed.range(low~, high~).next() is None
  }
  let mut i = 0
  while i < n {
    if !keep[i] {
      i += 1
      continue
    }
    let at = i
    let lobe = lobe_from(at, segs, starts, steps, none_removed)
    let gone = match lobe {
      Some(idx) if idx.length() < n => {
        let lobe = idx.map(k => segs[k])
        let area = area_about_start(lobe)
        area.abs() <= 1.0e-9 ||
        (
          wide_loop &&
          2.0 * area.abs() < LOBE_WIDTH * perimeter(lobe) &&
          !at_end(segs[at].start())
        )
      }
      _ => false
    }
    if gone && lobe is Some(idx) {
      for k in idx {
        keep[k] = false
        removed.insert(k)
      }
    } else {
      i += 1
    }
  }
  keep
}

///|
/// The stretch of the loop from step `i` back to the node it leaves, where there is one with
/// nothing taken out of it.
fn lobe_from(
  i : Int32,
  segs : Array[@values.Seg2],
  starts : Map[Int32, Array[Int32]],
  steps : Array[Step],
  none_removed : (Int32, Int32) -> Bool,
) -> Array[Int32]? {
  let n = segs.length()
  guard starts.get(steps[i].from) is Some(leaves) && leaves.length() > 1 else {
    return None
  }
  // The next edge leaving the node after `i`, around the loop.
  let next = partition_point(leaves, j => j <= i)
  let j = if next < leaves.length() { leaves[next] } else { leaves[0] }
  if j == i {
    return None
  }
  // A lobe is a stretch back to the node it left: anything taken out before that node is
  // reached ends the walk, and with it the search for one.
  let clear = if j > i {
    none_removed(i + 1, j)
  } else {
    none_removed(i + 1, n - 1) && none_removed(0, j)
  }
  if !clear {
    return None
  }
  let count = if j > i { j - i } else { j + n - i }
  Some(Array::makei(count, k => (i + k) % n))
}

///|
/// Signed area about the loop's first point: far from the origin a loop closed only to
/// round-off is off by the gap times the distance.
fn area_about_start(segs : Array[@values.Seg2]) -> Double {
  guard segs is [first, ..] else { return 0.0 }
  let o = first.start()
  let mut sum = 0.0
  for s in segs {
    sum += s.area_term() - 0.5 * o.cross(s.end() - s.start())
  }
  sum
}

///|
/// Prove each represented source uses all its original spans exactly once and consistently in
/// one direction: the ids of the curves, sorted. Work and storage are bounded by the graph's
/// edge budget.
fn complete_loop(
  tags : Array[Tag?],
  expected : Map[Int32, Array[Int32]],
  d : Drawing,
) -> Array[String]? {
  if tags.length() > MAX_PROFILE_EDGES {
    return None
  }
  guard tags is [.., Some(last)] else { return None }
  let mut previous = last.piece.curve
  let runs : @hashset.HashSet[Int32] = @hashset.HashSet([])
  let seen : @hashset.HashSet[(Int32, Int32, Int32)] = @hashset.HashSet([])
  // For each curve, the way it is run and its pieces in the loop's order.
  let curves : Map[Int32, (Bool, Array[(Int32, Int32)])] = Map([])
  for tag in tags {
    guard tag is Some({ piece: { curve, segment, piece, pieces, }, forward, }) &&
      expected.get(curve) is Some(spans) &&
      spans.get(segment) is Some(want) else {
      return None
    }
    if pieces == 0 ||
      pieces != want ||
      piece >= pieces ||
      seen.contains((curve, segment, piece)) {
      return None
    }
    seen.insert((curve, segment, piece))
    if previous != curve {
      if runs.contains(curve) {
        return None
      }
      runs.insert(curve)
    }
    previous = curve
    match curves.get(curve) {
      Some((way, order)) => {
        if way != forward {
          return None
        }
        order.push((segment, piece))
      }
      None => curves[curve] = (forward, [(segment, piece)])
    }
  }
  let ids = []
  for ci, used in curves {
    let (forward, order) = used
    guard expected.get(ci) is Some(spans) && d.curves.get(ci) is Some(c) else {
      return None
    }
    let offsets = []
    let mut total = 0
    for count in spans {
      if count == 0 {
        return None
      }
      offsets.push(total)
      total += count
      if total > MAX_PROFILE_EDGES {
        return None
      }
    }
    if total != order.length() {
      return None
    }
    let place = (k : Int32) => offsets[order[k].0] + order[k].1
    for k in 1..<total {
      let want = if forward {
        (place(k - 1) + 1) % total
      } else {
        (place(k - 1) + total - 1) % total
      }
      if place(k) != want {
        return None
      }
    }
    ids.push(c.id)
  }
  stable_sort(ids, str_cmp)
  for k in 1..<ids.length() {
    if ids[k - 1] == ids[k] {
      return None
    }
  }
  Some(ids)
}
