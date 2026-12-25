// Ported from solidcore-faceted's mesh_reduce/topology.rs (`retile_split_seals`,
// `sealed_dropped_patch`): triangles without an area that hold a mesh together.

///|
/// The edges while triangles change: those of the start, less some, and some more.
priv struct Uses {
  start : Edges
  gone : Set[(Int32, Int64)]
  /// By the smaller vertex.
  more : Map[Int32, Array[Int64]]
}

///|
/// How many triangles but this one have the edge, counted up to `most`, and the last one's entry.
fn Uses::others(
  self : Uses,
  a : Int32,
  b : Int32,
  i : Int32,
  most : Int32,
) -> (Int32, Int64) {
  let (a, b) = (a.min(b), a.max(b))
  let mut count = 0
  let mut last = 0L
  let (from, to) = self.start.find(a, b)
  for k in from..<to {
    let entry = self.start.uses[k]
    if triangle_of(entry) != i && !self.gone.contains((a, entry)) {
      count += 1
      last = entry
      if count == most {
        return (count, last)
      }
    }
  }
  if self.more.get(a) is Some(list) {
    for entry in list {
      if vertex_of(entry) == b && triangle_of(entry) != i {
        count += 1
        last = entry
        if count == most {
          return (count, last)
        }
      }
    }
  }
  (count, last)
}

///|
fn Uses::replace(self : Uses, i : Int32, old : Corners, new : Corners) -> Unit {
  for s in sides_of(i, old) {
    match self.more.get(s.0) {
      Some(list) if list.search(s.1) is Some(k) => list.remove(k) |> ignore
      _ => self.gone.insert(s)
    }
  }
  for s in sides_of(i, new) {
    if self.gone.contains(s) {
      self.gone.remove(s)
    } else {
      let list = self.more.get_or_init(s.0, () => [])
      let mut k = list.length()
      while k > 0 && list[k - 1] > s.1 {
        k -= 1
      }
      list.insert(k, s.1)
    }
  }
}

///|
/// Which corner of a triangle in one line lies between the other two.
fn middle_corner(at : FixedArray[Vec3]) -> Int32? {
  let { lo, hi, } = box_of(at)
  let mut axis = 0
  for k in 1..<3 {
    if along(hi, k) - along(lo, k) > along(hi, axis) - along(lo, axis) {
      axis = k
    }
  }
  if !(along(hi, axis) - along(lo, axis) > 0.0) {
    return None
  }
  for k in 0..<3 {
    let v = along(at[k], axis)
    let x = along(at[(k + 1) % 3], axis)
    let y = along(at[(k + 2) % 3], axis)
    if (x < v && v < y) || (y < v && v < x) {
      return Some(k)
    }
  }
  None
}

///|
/// A triangle (a, b, m) without an area, m between a and b, and the triangle (b, a, d) beside it,
/// whose corner `start` is b.
priv struct Seal {
  a : Int32
  b : Int32
  m : Int32
  d : Int32
  beside : Int32
  start : Int32
  /// Where m is on the way from a to b.
  t : Double
}

///|
fn Work::seal(self : Work, i : Int32, uses : Uses) -> Seal? {
  let t = self.triangles[i]
  guard middle_corner(self.at(t)) is Some(k) else { return None }
  let (m, a, b) = match k {
    0 => t
    1 => (t.1, t.2, t.0)
    _ => (t.2, t.0, t.1)
  }
  let paired = (from : Int32, to : Int32) => {
    let (count, entry) = uses.others(from, to, i, 2)
    if count == 1 && upward(entry) != (from < to) {
      triangle_of(entry)
    } else {
      -1
    }
  }
  let beside = paired(a, b)
  if beside < 0 || paired(b, m) < 0 || paired(m, a) < 0 || !self.kept[beside] {
    return None
  }
  let o = self.triangles[beside]
  let (start, d) = if o.0 == b && o.1 == a {
    (0, o.2)
  } else if o.1 == b && o.2 == a {
    (1, o.0)
  } else {
    (2, o.1)
  }
  if d == m || uses.others(d, m, -1, 1).0 != 0 {
    return None
  }
  let (pa, pb, pm) = (self.points[a], self.points[b], self.points[m])
  let mut axis = 0
  for k in 1..<3 {
    if (along(pb, k) - along(pa, k)).abs() >
      (along(pb, axis) - along(pa, axis)).abs() {
      axis = k
    }
  }
  let t = (along(pm, axis) - along(pa, axis)) /
    (along(pb, axis) - along(pa, axis))
  if @values.is_finite(t) {
    Some({ a, b, m, d, beside, start, t, })
  } else {
    None
  }
}

///|
/// Takes triangles without an area out by cutting the triangle on their long side at the corner
/// between: what is covered stays the same, and a closed mesh closed. Those that can't go this way
/// stay in `flat`. How many there were.
fn Work::cut_seals(self : Work) -> Int32 {
  let live = Array::makei(self.triangles.length(), i => i).filter(i => {
    self.kept[i]
  })
  let uses : Uses = {
    start: Edges::new(self.points.length(), [..live, ..self.flat], i => {
      self.triangles[i]
    }),
    gone: Set([]),
    more: Map([]),
  }
  let queue = self.flat.copy()
  let mut count = 0
  for head = 0; head < queue.length(); head = head + 1 {
    let i = queue[head]
    if self.kept[i] {
      continue
    }
    guard self.seal(i, uses) is Some(seal) else { continue }
    let { a, b, m, d, beside, start, t, } = seal
    if self.normals is Some(normals) {
      let list = normals[beside]
      let (nb, na, nd) = (
        list[start],
        list[(start + 1) % 3],
        list[(start + 2) % 3],
      )
      let nm = na.scale(1.0 - t) + nb.scale(t)
      if !nm.is_finite() {
        continue
      }
      normals[beside] = [na, nd, nm]
      normals[i] = [nd, nb, nm]
    }
    let cut = (a, d, m)
    let piece = (d, b, m)
    uses.replace(beside, self.triangles[beside], cut)
    uses.replace(i, self.triangles[i], piece)
    self.triangles[beside] = cut
    self.triangles[i] = piece
    self.kept[i] = true
    count += 1
    // Another one may have the triangle now that it lacked.
    for way in [(b, m, i), (m, a, beside)] {
      let (n, entry) = uses.others(way.0, way.1, way.2, -1)
      if n > 0 && !self.kept[triangle_of(entry)] {
        queue.push(triangle_of(entry))
      }
    }
  }
  self.flat.retain(i => !self.kept[i])
  count
}

///|
/// Whether one triangle has this edge, the other way round.
fn Edges::pairs(self : Edges, a : Int32, entry : Int64) -> Bool {
  let (from, to) = self.find(a, vertex_of(entry))
  to - from == 1 && upward(self.uses[from]) != upward(entry)
}

///|
/// A triangle without an area that leaves the mesh open where it was closed, alone or with others
/// beside it.
fn Work::opened(self : Work, edges : Edges) -> Int32? raise Refused {
  for i in self.flat {
    let mut all = true
    for s in sides_of(i, self.triangles[i]) {
      if !edges.pairs(s.0, s.1) {
        all = false
      }
    }
    if all {
      return Some(i)
    }
  }
  let flat = self.flat
  let slot : Map[Int32, Int32] = Map([])
  for k, i in flat {
    slot[i] = k
  }
  let parent = FixedArray::makei(flat.length(), k => k)
  let root = (k : Int32) => {
    let mut k = k
    while parent[k] != k {
      parent[k] = parent[parent[k]]
      k = parent[k]
    }
    k
  }
  let own = Edges::new(self.points.length(), flat, i => self.triangles[i])
  let at = (k : Int32) => slot.get_or_default(triangle_of(own.uses[k]), 0)
  own.each((_, _, from, to) => {
    for k in (from + 1)..<to {
      parent[root(at(k))] = root(at(from))
    }
  })
  let closed = FixedArray::make(flat.length(), true)
  let opens = FixedArray::make(flat.length(), -1)
  own.each((a, b, from, to) => {
    let r = root(at(from))
    let entry = own.uses[from]
    if to - from == 1 && edges.pairs(a, entry) {
      let i = triangle_of(entry)
      if opens[r] < 0 || i < opens[r] {
        opens[r] = i
      }
      return
    }
    let (x, y) = edges.find(a, b)
    if !(to - from == 2 && upward(entry) != upward(own.uses[from + 1]) && x == y) {
      closed[r] = false
    }
  })
  let mut least = -1
  for r in 0..<flat.length() {
    if closed[r] && opens[r] >= 0 && (least < 0 || opens[r] < least) {
      least = opens[r]
    }
  }
  if least < 0 {
    None
  } else {
    Some(least)
  }
}
