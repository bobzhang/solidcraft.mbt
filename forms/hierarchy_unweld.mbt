// A closed refined Form taken apart along edges into two open ones that keep the whole cage and all its
// numbers. Ported from `crates/feature-forms/src/hierarchy/topology.rs`.

///|
/// Refused when the leaves that belong to the other part are none.
fn Hierarchy::check_detached(self : Hierarchy) -> Unit raise FormError {
  let ids = self.detached_leaves
  if ids.length() > MAX_LEAVES {
    refuse("invalid detached Unweld leaf ownership")
  }
  for i, id in ids {
    if id < 0 ||
      id >= self.leaves.length() ||
      (i > 0 && ids[i - 1] >= id) ||
      self.leaves[id].active ||
      !self.leaves[id].is_proper() {
      refuse("invalid detached Unweld leaf ownership")
    }
  }
}

///|
/// Whether the leaf gives its neighbours corners: it is shown, or in the other part.
fn Hierarchy::exposes(self : Hierarchy, id : Int32) -> Bool {
  self.leaves[id].active || self.detached_leaves.binary_search(id) is Ok(_)
}

///|
/// The two parts on either side of a closed cut, and the cut's edges in their order, each as the first
/// part and as the second has it.
pub fn Hierarchy::split_seam(
  self : Hierarchy,
  edges : Array[(Int32, Int32)],
) -> (Hierarchy, Hierarchy, Array[(RimSide, RimSide)]) raise FormError {
  if !self.supports_hole_restoration() ||
    self.has_quad_cap() ||
    !self.dissolved_edges.is_empty() ||
    !self.detached_leaves.is_empty() {
    refuse(
      "refined Unweld requires original undivided skin charts without caps, trim walls or extrusions",
    )
  }
  let source = self.layout()
  let (first, second, rim) = source.split_seam(edges)
  let half = (detached : Array[Int32]) => {
    let leaves = self.leaves.copy()
    for id in detached {
      leaves[id] = { ..leaves[id], active: false, }
    }
    let half = { ..self, leaves, detached_leaves: detached, }.with_visible_controls()
    for i, face in half.layout().faces {
      if !face.is_empty() && face != source.faces[i] {
        refuse("refined Unweld changed surviving logical face boundaries")
      }
    }
    half
  }
  (half(second), half(first), rim)
}

///|
/// The faces on either side of the cut, in order.
fn Layout::split_seam(
  self : Layout,
  edges : Array[(Int32, Int32)],
) -> (Array[Int32], Array[Int32], Array[(RimSide, RimSide)]) raise FormError {
  if edges.length() < 3 ||
    edges.length() > 256 ||
    self.owners.is_empty() ||
    self.owners.contains(-1) {
    refuse("refined Unweld needs one bounded separating seam on a closed skin")
  }
  let selected : Map[Int64, Unit] = Map([])
  for e in edges {
    let k = key(e.0, e.1)
    if e.0 == e.1 || selected.contains(k) {
      refuse("select distinct logical seam edges")
    }
    selected[k] = ()
  }
  // Of each edge the faces beside it, and whether each takes it from its lower point on.
  let uses : Map[Int64, Array[(Int32, Bool)]] = Map([])
  for owner, face in self.faces {
    for i, a in face {
      let b = face[(i + 1) % face.length()]
      let use_ = (owner, a < b)
      match uses.get(key(a, b)) {
        Some(row) => {
          if row.length() == 2 {
            refuse("refined Unweld found a nonmanifold logical seam")
          }
          row.push(use_)
        }
        None => uses[key(a, b)] = [use_]
      }
    }
  }
  let beside : Array[Array[Int32]] = self.faces.map(_ => [])
  for k, row in uses {
    guard row is [(a, one), (b, other)] else {
      refuse("refined Unweld requires a closed logical skin")
    }
    if a == b || one == other {
      refuse("refined Unweld found inconsistent logical winding")
    }
    if !selected.contains(k) {
      beside[a].push(b)
      beside[b].push(a)
    }
  }
  let groups : Array[Array[Int32]] = []
  let part = Array::make(self.faces.length(), -1)
  for id, face in self.faces {
    if face.is_empty() || part[id] >= 0 {
      continue
    }
    if groups.length() == 2 {
      refuse("refined Unweld seam separates more than two regions")
    }
    let group = []
    let pending = [id]
    part[id] = groups.length()
    while pending.pop() is Some(owner) {
      group.push(owner)
      for next in beside[owner] {
        if part[next] < 0 {
          part[next] = groups.length()
          pending.push(next)
        }
      }
    }
    group.sort()
    groups.push(group)
  }
  guard groups is [first, second] else {
    refuse("the logical seam does not separate the Form into two regions")
  }
  let by_start : Map[Int32, (RimSide, RimSide)] = Map([])
  let mut start = @int.MAX_VALUE
  for k, _ in selected {
    guard uses.get(k) is Some([(a, one), (b, _)]) else {
      refuse("select existing interior logical seam edges")
    }
    if part[a] == part[b] {
      refuse("the selected seam includes a side inside one region")
    }
    let (low, high) = ends(k)
    let edge = if one { (low, high) } else { (high, low) }
    let one : RimSide = { edge, owner: a, }
    let other : RimSide = { edge: (edge.1, edge.0), owner: b, }
    let pair = if part[a] == 0 { (one, other) } else { (other, one) }
    let from = pair.0.edge.0
    if by_start.contains(from) {
      refuse("refined Unweld requires one simple closed seam")
    }
    by_start[from] = pair
    start = @cmp.minimum(start, from)
  }
  let rim = []
  let mut at = start
  while !by_start.is_empty() {
    guard by_start.get(at) is Some(pair) else {
      refuse("refined Unweld requires one complete seam cycle")
    }
    by_start.remove(at)
    at = pair.0.edge.1
    rim.push(pair)
  }
  if at != start {
    refuse("the logical Unweld seam does not close")
  }
  (first, second, rim)
}
