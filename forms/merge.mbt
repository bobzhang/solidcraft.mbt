// Faces joined across the edges between them. Ported from
// `crates/feature-forms/src/hierarchy/topology.rs`.

///|
/// Why faces can't be joined; each tool has its own words for it.
priv enum MergeRefusal {
  /// An edge given twice.
  Duplicate
  /// An edge without two faces, its lower point first.
  NotInterior(Int32, Int32)
  /// The outline of the joined face leaves or reaches this point twice.
  Branching(Int32)
  /// The outline has fewer or more corners than asked for.
  Corners
  /// The outline breaks off.
  Open
  /// The outline is more than one loop.
  Hole
}

///|
priv struct Merge {
  faces : Array[Array[Int32]]
  uses : Map[Int64, Array[Int32]]
  /// The faces of each joined face, in order, the group with the lowest face first.
  groups : Array[Array[Int32]]
}

///|
/// The faces at each edge.
fn edge_uses(faces : Array[Array[Int32]]) -> Map[Int64, Array[Int32]] {
  let uses : Map[Int64, Array[Int32]] = Map([])
  for id, face in faces {
    for i, a in face {
      let k = key(a, face[(i + 1) % face.length()])
      match uses.get(k) {
        Some(at) => at.push(id)
        None => uses[k] = [id]
      }
    }
  }
  uses
}

///|
fn Merge::across(
  faces : Array[Array[Int32]],
  edges : Array[(Int32, Int32)],
) -> Result[Merge, MergeRefusal] {
  let uses = edge_uses(faces)
  let beside : Map[Int32, Array[Int32]] = Map([])
  let seen : Map[Int64, Unit] = Map([])
  for e in edges {
    let k = key(e.0, e.1)
    if seen.contains(k) {
      return Err(Duplicate)
    }
    seen[k] = ()
    guard uses.get(k) is Some([first, second]) else {
      let (a, b) = if e.0 < e.1 { e } else { (e.1, e.0) }
      return Err(NotInterior(a, b))
    }
    for pair in [(first, second), (second, first)] {
      match beside.get(pair.0) {
        Some(at) => at.push(pair.1)
        None => beside[pair.0] = [pair.1]
      }
    }
  }
  let starts = beside.keys().collect()
  starts.sort()
  let grouped : Map[Int32, Unit] = Map([])
  let groups = []
  for start in starts {
    if grouped.contains(start) {
      continue
    }
    let group = []
    let pending = [start]
    while pending.pop() is Some(id) {
      if grouped.contains(id) {
        continue
      }
      grouped[id] = ()
      group.push(id)
      for next in beside.get(id).unwrap_or([]) {
        if !grouped.contains(next) {
          pending.push(next)
        }
      }
    }
    group.sort()
    groups.push(group)
  }
  Ok({ faces, uses, groups, })
}

///|
/// The outline of `group` as one loop the way its faces are wound, from its lowest point.
fn Merge::boundary(
  self : Merge,
  group : Array[Int32],
  least : Int32,
  most : Int32,
) -> Result[Array[Int32], MergeRefusal] {
  let next : Map[Int32, Int32] = Map([])
  let reached : Map[Int32, Unit] = Map([])
  let mut begin = @int.MAX_VALUE
  for id in group {
    let face = self.faces[id]
    for i, a in face {
      let b = face[(i + 1) % face.length()]
      if self.uses.get(key(a, b)) is Some([first, second]) &&
        group.binary_search(first) is Ok(_) &&
        group.binary_search(second) is Ok(_) {
        continue
      }
      if next.contains(a) {
        return Err(Branching(a))
      }
      next[a] = b
      if reached.contains(b) {
        return Err(Branching(b))
      }
      reached[b] = ()
      if a < begin {
        begin = a
      }
    }
  }
  let count = next.length()
  if count < least || count > most || count == 0 {
    return Err(Corners)
  }
  let ring = []
  let mut at = begin
  for _ in 0..<count {
    ring.push(at)
    match next.get(at) {
      Some(to) => at = to
      None => return Err(Open)
    }
    if at == begin {
      break
    }
  }
  if at != begin || ring.length() != count {
    return Err(Hole)
  }
  Ok(ring)
}
