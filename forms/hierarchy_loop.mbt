// The way of a new loop across a cage that is refined in places: through its leaves, whatever their
// depth, and along the edges that lie on it already. Ported from
// `crates/feature-forms/src/hierarchy/topology.rs`.

///|
/// An edge on a side of a leaf: from its lower end, with where its ends are on the leaf's root.
priv struct SideEdge {
  edge : (Int32, Int32)
  uv : ((Int32, Int32), (Int32, Int32))
}

///|
/// A leaf with the edges on each of its sides, from `v0` round to `u0`: more than one where a
/// neighbour is finer.
priv struct SidedLeaf {
  id : Int32
  root : Int32
  domain : (Int32, Int32, Int32, Int32)
  sides : Array[Array[SideEdge]]
}

///|
/// A leaf cut in two at `coordinate` of its root's u (`axis` 0) or v (1).
#derive(Debug, Eq)
pub(all) struct LeafCut {
  parent : Int32
  axis : Int32
  coordinate : Int32
}

///|
/// Where a loop meets an edge: at `fraction` of `edge`, or at its end `existing`.
priv struct LoopPoint {
  root : Int32
  uv : (Int32, Int32)
  existing : Int32?
  edge : (Int32, Int32)
  fraction : Double
}

///|
priv struct AlignedLoop {
  cuts : Array[LeafCut]
  points : Array[LoopPoint]
}

///|
/// The coordinate along u (0) or v (1).
fn along(p : (Int32, Int32), axis : Int32) -> Int32 {
  if axis == 0 {
    p.0
  } else {
    p.1
  }
}

///|
/// How far a rectangle on the grid reaches along u (0) or v (1).
fn reach_of(d : (Int32, Int32, Int32, Int32), axis : Int32) -> (Int32, Int32) {
  if axis == 0 {
    (d.0, d.2)
  } else {
    (d.1, d.3)
  }
}

///|
/// Of every active leaf the edges on its sides.
fn Hierarchy::sided_leaves(
  self : Hierarchy,
) -> Array[SidedLeaf] raise FormError {
  self.check_no_trim_wall()
  if !self.dissolved_edges.is_empty() {
    refuse("parameter-side insertion requires undissolved rectangular leaves")
  }
  let layout = self.layout()
  let places : Map[(Int32, Int32), (Int32, Int32)] = Map([])
  for k, vertex in self.locations().at {
    let (root, u, v) = from_grid_key(k)
    if places.get((root, vertex)) is Some(other) && other != (u, v) {
      refuse("a source vertex has ambiguous coordinates in its root chart")
    }
    places[(root, vertex)] = (u, v)
  }
  let out = []
  for id, leaf in self.leaves {
    guard leaf.active else { continue }
    let face = layout.faces[id]
    let (u, v, x, y) = leaf.domain
    let sides = [[], [], [], []]
    for i, a in face {
      let b = face[(i + 1) % face.length()]
      let edge = @cmp.minmax(a, b)
      guard (places.get((leaf.root, edge.0)), places.get((leaf.root, edge.1)))
        is (Some(p), Some(q)) else {
        refuse("logical edge has no exact root coordinate")
      }
      let side = if p.1 == v && q.1 == v {
        0
      } else if p.0 == x && q.0 == x {
        1
      } else if p.1 == y && q.1 == y {
        2
      } else if p.0 == u && q.0 == u {
        3
      } else {
        refuse("logical boundary leaves its rectangular parameter side")
      }
      sides[side].push({ edge, uv: (p, q), })
    }
    if sides.any(s => s.is_empty()) {
      refuse("logical leaf is missing a parameter side")
    }
    out.push({ id, root: leaf.root, domain: leaf.domain, sides, })
  }
  out
}

///|
/// Cut leaves in two, each at one place, and leave all others as they are.
pub fn Hierarchy::split_at(
  self : Hierarchy,
  cuts : Array[LeafCut],
) -> Hierarchy raise FormError {
  self.sided_leaves() |> ignore
  if cuts.length() > 512 {
    refuse("aligned Insert Loop exceeds its leaf or cut budget")
  }
  let plan = cuts.copy()
  plan.sort_by((a, b) => a.parent.compare(b.parent))
  plan.dedup()
  for i in 1..<plan.length() {
    if plan[i].parent == plan[i - 1].parent {
      refuse("aligned Insert Loop revisits a parent with incompatible cuts")
    }
  }
  if self.leaves.length() + 2 * plan.length() > MAX_LEAVES {
    refuse("aligned Insert Loop exceeds its leaf budget")
  }
  let leaves = self.leaves.copy()
  for cut in plan {
    let { parent, axis, coordinate, } = cut
    if axis != 0 && axis != 1 {
      refuse("cut axis must be U or V")
    }
    guard leaves.get(parent) is Some(leaf) && leaf.active else {
      refuse("select an active cut parent")
    }
    let (low, high) = reach_of(leaf.domain, axis)
    if coordinate <= low || coordinate >= high {
      refuse("cut coordinate must be strictly inside its parameter extent")
    }
    let (u, v, x, y) = leaf.domain
    let (first, second) = if axis == 0 {
      ((u, v, coordinate, y), (coordinate, v, x, y))
    } else {
      ((u, v, x, coordinate), (u, coordinate, x, y))
    }
    leaves[parent] = { ..leaf, active: false, }
    leaves.push({ ..leaf, domain: first, })
    leaves.push({ ..leaf, domain: second, })
  }
  { ..self, leaves, }.deepened()
}

///|
/// The points that a loop's places became, now that its cuts are made.
fn Hierarchy::loop_vertices(
  self : Hierarchy,
  points : Array[LoopPoint],
) -> Array[Int32] raise FormError {
  let locations = self.locations()
  points.map(point => {
    let vertex = locations.find(
      point.root,
      point.uv.0,
      point.uv.1,
      "missing aligned endpoint identity",
    )
    if (point.existing is Some(id) && id != vertex) ||
      self.control(vertex) is None {
      refuse("aligned insertion changed an existing control identity")
    }
    vertex
  })
}

///|
/// The way of a loop through a place on an edge. It has to be a place of the grid that the leaves
/// lie on, all the way round.
fn Hierarchy::aligned_loop(
  self : Hierarchy,
  edge : (Int32, Int32),
  fraction : Double,
) -> AlignedLoop raise FormError {
  if !(fraction >= 1.0e-6 && fraction <= 1.0 - 1.0e-6) || edge.0 == edge.1 {
    refuse("insert positions must be inside a nondegenerate logical edge")
  }
  let canonical = @cmp.minmax(edge.0, edge.1)
  let leaves = self.sided_leaves()
  for leaf in leaves {
    for side in leaf.sides {
      for segment in side {
        guard segment.edge == canonical else { continue }
        let (p, q) = segment.uv
        let varying = if p.0 == q.0 { 1 } else { 0 }
        // From the end that the caller starts at: the rest of a rounded two thirds isn't a third.
        let (a, b) = if edge == canonical { (p, q) } else { (q, p) }
        let a = along(a, varying).to_double()
        let b = along(b, varying).to_double()
        let value = a + (b - a) * fraction
        if value.floor() != value || (value - a) / (b - a) != fraction {
          let steps = (b - a).abs().to_int()
          refuse(
            "the faces along this loop are refined to different depths, so it " +
            (if steps < 2 {
              "cannot cut this edge"
            } else {
              "can only cut this edge in steps of 1/\{steps}"
            }),
          )
        }
        return self.loop_from(
          leaves,
          leaf.root,
          varying,
          value.to_int(),
          along(p, 1 - varying),
        )
      }
    }
  }
  refuse("select a visible source logical edge")
}

///|
/// The way of a loop through the middle of a leaf, across its u (`axis` 0) or v (1).
fn Hierarchy::aligned_loop_from_leaf(
  self : Hierarchy,
  face : Int32,
  axis : Int32,
) -> AlignedLoop raise FormError {
  let leaves = self.sided_leaves()
  guard leaves.iter().find_first(leaf => leaf.id == face) is Some(leaf) else {
    refuse("select an active rectangular logical face")
  }
  let (low, high) = reach_of(leaf.domain, axis)
  if high - low < 2 || (high - low) % 2 != 0 {
    refuse("the requested midpoint is outside the aligned dyadic depth budget")
  }
  let coordinate = (low + high) / 2
  let plan = self.loop_from(
    leaves,
    leaf.root,
    axis,
    coordinate,
    reach_of(leaf.domain, 1 - axis).0,
  )
  if !plan.cuts.contains({ parent: face, axis, coordinate, }) {
    refuse("the aligned contour did not cross its requested leaf")
  }
  plan
}

///|
/// A place on an edge as the parts of it that lie before and in all, in lowest terms; an end of
/// one by its number, with (0, 0).
type StationKey = (Int64, Int32, Int32)

///|
/// Across which root a loop goes on: at `coordinate` of its `axis`, entered at `entry` of the other.
type LoopState = (Int32, Int32, Int32, Int32)

///|
priv struct LoopGraph {
  leaves : Array[SidedLeaf]
  /// How far the leaves of each root reach.
  bounds : Map[Int32, (Int32, Int32, Int32, Int32)]
  points : Map[StationKey, LoopPoint]
  edges : Map[(StationKey, StationKey), LeafCut?]
  pending : Array[LoopState]
  /// What may still be looked at.
  mut remaining : Int64
}

///|
fn Hierarchy::loop_from(
  self : Hierarchy,
  leaves : Array[SidedLeaf],
  root : Int32,
  axis : Int32,
  coordinate : Int32,
  entry : Int32,
) -> AlignedLoop raise FormError {
  let graph : LoopGraph = {
    leaves,
    bounds: Map([]),
    points: Map([]),
    edges: Map([]),
    pending: [(root, axis, coordinate, entry)],
    remaining: 4_000_000,
  }
  for leaf in self.leaves {
    let d = leaf.domain
    graph.bounds[leaf.root] = match graph.bounds.get(leaf.root) {
      Some(b) =>
        (
          @cmp.minimum(b.0, d.0),
          @cmp.minimum(b.1, d.1),
          @cmp.maximum(b.2, d.2),
          @cmp.maximum(b.3, d.3),
        )
      None => d
    }
  }
  let seed = graph.station(root, on_axis(axis, coordinate, entry))
  let visited : Set[LoopState] = Set([])
  while graph.pending.pop() is Some(state) {
    if visited.contains(state) {
      continue
    }
    visited.insert(state)
    if visited.length() > 512 {
      refuse("aligned Insert Loop exceeds its root-state budget")
    }
    graph.expand(state)
  }
  let beside : Map[StationKey, Array[StationKey]] = Map([])
  let join = (a : StationKey, b : StationKey) => {
    match beside.get(a) {
      Some(l) => l.push(b)
      None => beside[a] = [b]
    }
  }
  for pair in graph.edges.keys() {
    join(pair.0, pair.1)
    join(pair.1, pair.0)
  }
  // What is joined to the place that it began at.
  let component : Set[StationKey] = Set([])
  let next = [seed]
  while next.pop() is Some(at) {
    if component.contains(at) {
      continue
    }
    component.insert(at)
    if component.length() > 256 {
      refuse("aligned Insert Loop exceeds 256 stations")
    }
    guard beside.get(at) is Some(others) else {
      refuse("aligned station has no seam continuation")
    }
    if others.length() > 2 {
      refuse("aligned Insert Loop has branching continuation at a source pole")
    }
    next.append(others)
  }
  let cuts : Map[Int32, LeafCut] = Map([])
  for pair, cut in graph.edges {
    guard component.contains(pair.0) && cut is Some(cut) else { continue }
    if cuts.contains(cut.parent) {
      refuse("aligned Insert Loop crosses one leaf more than once")
    }
    cuts[cut.parent] = cut
  }
  let cuts = cuts.values().to_array()
  cuts.sort_by((a, b) => a.parent.compare(b.parent))
  let keys = component.to_array()
  keys.sort()
  { cuts, points: keys.map(k => graph.points[k]), }
}

///|
/// The place at `coordinate` of `axis` and `other` of the other one.
fn on_axis(axis : Int32, coordinate : Int32, other : Int32) -> (Int32, Int32) {
  if axis == 0 {
    (coordinate, other)
  } else {
    (other, coordinate)
  }
}

///|
/// Count what is looked at, so that no Form keeps it going for long.
fn LoopGraph::spend(self : LoopGraph, work : Int32) -> Unit raise FormError {
  self.remaining -= work.to_int64()
  if self.remaining < 0 {
    refuse("aligned Insert Loop exceeds its shared traversal budget")
  }
}

///|
/// The edge or point at a place on the boundary of a leaf.
fn LoopGraph::station(
  self : LoopGraph,
  root : Int32,
  uv : (Int32, Int32),
) -> StationKey raise FormError {
  self.spend(self.leaves.length() * 4)
  let mut found : (StationKey, LoopPoint)? = None
  for leaf in self.leaves {
    guard leaf.root == root else { continue }
    for side in leaf.sides {
      self.spend(side.length() * 2)
      for segment in side {
        let (p, q) = segment.uv
        let varying = if p.0 == q.0 { 1 } else { 0 }
        let at = along(uv, varying)
        let from = along(p, varying)
        let to = along(q, varying)
        if along(uv, 1 - varying) != along(p, 1 - varying) ||
          at < @cmp.minimum(from, to) ||
          at > @cmp.maximum(from, to) {
          continue
        }
        let offset = (at - from).abs()
        let span = (to - from).abs()
        if span == 0 {
          refuse("degenerate source parameter segment")
        }
        let (stop, existing) : (StationKey, Int32?) = if offset == 0 {
          ((segment.edge.0.to_int64(), 0, 0), Some(segment.edge.0))
        } else if offset == span {
          ((segment.edge.1.to_int64(), 0, 0), Some(segment.edge.1))
        } else {
          let mut a = offset
          let mut b = span
          while b != 0 {
            let r = a % b
            a = b
            b = r
          }
          ((key(segment.edge.0, segment.edge.1), offset / a, span / a), None)
        }
        if found is Some((other, _)) && other != stop {
          refuse("parameter side station has conflicting source identities")
        }
        found = Some(
          (
            stop,
            {
              root,
              uv,
              existing,
              edge: segment.edge,
              fraction: offset.to_double() / span.to_double(),
            },
          ),
        )
      }
    }
  }
  guard found is Some((stop, point)) else {
    refuse("aligned station is not on an original logical boundary")
  }
  if !self.points.contains(stop) {
    if self.points.length() >= 4096 {
      refuse("aligned Insert Loop exceeds its station traversal budget")
    }
    self.points[stop] = point
  }
  stop
}

///|
fn LoopGraph::connect(
  self : LoopGraph,
  a : StationKey,
  b : StationKey,
  cut : LeafCut?,
) -> Unit raise FormError {
  if a == b {
    refuse("aligned seam has coincident endpoint identities")
  }
  let pair = @cmp.minmax(a, b)
  match self.edges.get(pair) {
    Some(other) =>
      if other != cut {
        refuse("aligned seam has ambiguous source ownership")
      }
    None => {
      if self.edges.length() >= 4096 {
        refuse("aligned Insert Loop exceeds its seam traversal budget")
      }
      self.edges[pair] = cut
    }
  }
}

///|
/// Follow a loop across one root, and on into the roots at both ends.
fn LoopGraph::expand(
  self : LoopGraph,
  state : LoopState,
) -> Unit raise FormError {
  let (root, axis, coordinate, entry) = state
  let bounds = self.bounds[root]
  let (low, high) = reach_of(bounds, axis)
  if coordinate <= low || coordinate >= high {
    refuse("aligned continuation reaches an ambiguous root corner")
  }
  self.spend(self.leaves.length() * 4)
  let varying = 1 - axis
  // The leaves that it touches, in runs without a gap.
  let touched = self.leaves.filter(leaf => {
    let (low, high) = reach_of(leaf.domain, axis)
    leaf.root == root && coordinate >= low && coordinate <= high
  })
  let intervals = touched.map(leaf => reach_of(leaf.domain, varying))
  intervals.sort()
  let runs : Array[(Int32, Int32)] = []
  for interval in intervals {
    match runs.last() {
      Some(last) if last.1 >= interval.0 =>
        runs[runs.length() - 1] = (last.0, @cmp.maximum(last.1, interval.1))
      _ => runs.push(interval)
    }
  }
  guard runs.iter().find_first(r => entry >= r.0 && entry <= r.1) is Some(run) else {
    refuse("aligned entry has no active continuation")
  }
  let stops : Map[(Int32, Int32), StationKey] = Map([])
  for leaf in touched {
    self.spend(1)
    let (from, to) = reach_of(leaf.domain, varying)
    if from < run.0 || to > run.1 {
      continue
    }
    let (low, high) = reach_of(leaf.domain, axis)
    if coordinate > low && coordinate < high {
      let a = on_axis(axis, coordinate, from)
      let b = on_axis(axis, coordinate, to)
      let first = self.station(root, a)
      let second = self.station(root, b)
      self.connect(first, second, Some({ parent: leaf.id, axis, coordinate, }))
      stops[a] = first
      stops[b] = second
    } else {
      for side in leaf.sides {
        for segment in side {
          let (p, q) = segment.uv
          guard along(p, axis) == coordinate && along(q, axis) == coordinate else {
            continue
          }
          self.spend(1)
          let a = self.station(root, p)
          let b = self.station(root, q)
          self.connect(a, b, None)
          stops[p] = a
          stops[q] = b
        }
      }
    }
  }
  let (first, last) = reach_of(bounds, varying)
  for uv, stop in stops {
    let at = along(uv, varying)
    if at == first || at == last {
      self.transition(root, stop)
    }
  }
}

///|
/// Go on from a place on the boundary of a root into the root on the other side.
fn LoopGraph::transition(
  self : LoopGraph,
  root : Int32,
  stop : StationKey,
) -> Unit raise FormError {
  self.spend(self.leaves.length() * 2)
  let (edge, n, d) = stop
  let next : Set[LoopState] = Set([])
  for leaf in self.leaves {
    guard leaf.root != root else { continue }
    for side in leaf.sides {
      self.spend(side.length() * 2)
      for segment in side {
        let (p, q) = segment.uv
        let uv = if d == 0 {
          if segment.edge.0.to_int64() == edge {
            p
          } else if segment.edge.1.to_int64() == edge {
            q
          } else {
            continue
          }
        } else {
          guard key(segment.edge.0, segment.edge.1) == edge else { continue }
          let u = (q.0 - p.0) * n
          let v = (q.1 - p.1) * n
          if u % d != 0 || v % d != 0 {
            refuse("aligned station exceeds the root dyadic depth budget")
          }
          (p.0 + u / d, p.1 + v / d)
        }
        let b = self.bounds[leaf.root]
        let axis = match
          (uv.0 == b.0 || uv.0 == b.2, uv.1 == b.1 || uv.1 == b.3) {
          (true, false) => 1
          (false, true) => 0
          (true, true) =>
            refuse("aligned continuation reaches an ambiguous root corner")
          (false, false) => continue
        }
        next.insert((leaf.root, axis, along(uv, axis), along(uv, 1 - axis)))
      }
    }
  }
  if next.length() > 1 {
    refuse("aligned source boundary has branching root continuation")
  }
  for state in next {
    self.pending.push(state)
  }
}
