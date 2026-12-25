// New: the edge table that mesh_reduce/topology.rs sorts, by vertices.

///|
/// The edges of a mesh's triangles, in order: those of the first vertex, by the other one. Each
/// entry is the other vertex and, in its low half, the triangle that has the edge, twice, and 1 if
/// it runs from the smaller vertex to the larger.
priv struct Edges {
  first : FixedArray[Int32]
  uses : FixedArray[Int64]
}

///|
type Corners = (Int32, Int32, Int32)

///|
/// The sides of a triangle: the smaller vertex and the entry.
fn sides_of(i : Int32, t : Corners) -> FixedArray[(Int32, Int64)] {
  [use_of(i, t.0, t.1), use_of(i, t.1, t.2), use_of(i, t.2, t.0)]
}

///|
fn use_of(i : Int32, from : Int32, to : Int32) -> (Int32, Int64) {
  if from < to {
    (from, (to.to_int64() << 32) | (2 * i + 1).to_int64())
  } else {
    (to, (from.to_int64() << 32) | (2 * i).to_int64())
  }
}

///|
fn vertex_of(entry : Int64) -> Int32 {
  (entry >> 32).to_int()
}

///|
fn triangle_of(entry : Int64) -> Int32 {
  (entry & 0xFFFFFFFFL).to_int() / 2
}

///|
fn upward(entry : Int64) -> Bool {
  (entry & 1L) == 1L
}

///|
/// The edges of these triangles, which bear the numbers `ids`.
fn Edges::new(
  vertices : Int32,
  ids : Array[Int32],
  triangle : (Int32) -> Corners,
) -> Edges {
  let first = FixedArray::make(vertices + 1, 0)
  for i in ids {
    let t = triangle(i)
    first[t.0.min(t.1)] += 1
    first[t.1.min(t.2)] += 1
    first[t.2.min(t.0)] += 1
  }
  let mut sum = 0
  for v in 0..<first.length() {
    let n = first[v]
    first[v] = sum
    sum += n
  }
  let uses = FixedArray::make(sum, 0L)
  let next = first.copy()
  for i in ids {
    for s in sides_of(i, triangle(i)) {
      uses[next[s.0]] = s.1
      next[s.0] += 1
    }
  }
  for v in 0..<vertices {
    sort_part(uses, first[v], first[v + 1])
  }
  { first, uses, }
}

///|
fn sort_part(list : FixedArray[Int64], from : Int32, to : Int32) -> Unit {
  if to - from > 24 {
    let part = Array::makei(to - from, i => list[from + i])
    part.sort()
    for i, x in part {
      list[from + i] = x
    }
    return
  }
  for i in (from + 1)..<to {
    let x = list[i]
    let mut j = i
    while j > from && list[j - 1] > x {
      list[j] = list[j - 1]
      j -= 1
    }
    list[j] = x
  }
}

///|
/// Where the uses of the edge are, from the smaller vertex to the other.
fn Edges::find(self : Edges, a : Int32, b : Int32) -> (Int32, Int32) {
  let mut lo = self.first[a]
  let mut hi = self.first[a + 1]
  let end = hi
  let least = b.to_int64() << 32
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if self.uses[mid] < least {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  let from = lo
  while lo < end && vertex_of(self.uses[lo]) == b {
    lo += 1
  }
  (from, lo)
}

///|
/// Calls `each` for every edge: its vertices and where its uses are.
fn Edges::each(
  self : Edges,
  each : (Int32, Int32, Int32, Int32) -> Unit raise Refused,
) -> Unit raise Refused {
  for a in 0..<(self.first.length() - 1) {
    let end = self.first[a + 1]
    let mut i = self.first[a]
    while i < end {
      let b = vertex_of(self.uses[i])
      let mut j = i + 1
      while j < end && vertex_of(self.uses[j]) == b {
        j += 1
      }
      each(a, b, i, j)
      i = j
    }
  }
}
