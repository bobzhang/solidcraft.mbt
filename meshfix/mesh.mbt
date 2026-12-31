// Ported from solidcore-faceted's faceted_exchange/repair.rs, mesh.rs (`weld_mapped`) and
// winding.rs (`orient_sheets`): the parts of a triangle mesh and how they hang together.

///|
type Vec3 = @values.Vec3

///|
type Tri = (Int32, Int32, Int32)

///|
#derive(@debug.Debug)
pub(all) suberror Refused {
  Refused(String)
}

///|
/// The most triangles of a mesh.
pub const MAX_TRIANGLES : Int32 = 1_000_000

///|
/// The most work one repair may take.
const MOST_WORK : Int64 = 600_000_000

///|
priv struct Work {
  mut spent : Int64
}

///|
fn Work::take(self : Work, n : Int64) -> Unit raise Refused {
  self.spent += n
  if self.spent > MOST_WORK {
    raise Refused("the mesh is too large to repair")
  }
}

///|
/// The number of an edge, the same from both sides.
fn edge(a : Int32, b : Int32) -> Int64 {
  (a.min(b).to_int64() << 32) | a.max(b).to_int64()
}

///|
fn sides(t : Tri) -> FixedArray[(Int32, Int32)] {
  [(t.0, t.1), (t.1, t.2), (t.2, t.0)]
}

///|
fn corners(t : Tri) -> FixedArray[Int32] {
  [t.0, t.1, t.2]
}

///|
fn has(t : Tri, c : Int32) -> Bool {
  t.0 == c || t.1 == c || t.2 == c
}

///|
fn runs(t : Tri, side : (Int32, Int32)) -> Bool {
  (t.0, t.1) == side || (t.1, t.2) == side || (t.2, t.0) == side
}

///|
fn turned(t : Tri) -> Tri {
  (t.0, t.2, t.1)
}

///|
/// Whether its corners are three.
fn whole(t : Tri) -> Bool {
  t.0 != t.1 && t.1 != t.2 && t.2 != t.0
}

///|
fn renamed(t : Tri, to : (Int32) -> Int32) -> Tri {
  (to(t.0), to(t.1), to(t.2))
}

///|
/// A triangle's corners in order: the same for every copy of it, whichever way it runs.
fn sorted(t : Tri) -> Tri {
  let lo = t.0.min(t.1).min(t.2)
  let hi = t.0.max(t.1).max(t.2)
  // Exact also where two of them are one.
  let mid = (t.0.to_int64() +
  t.1.to_int64() +
  t.2.to_int64() -
  lo.to_int64() -
  hi.to_int64()).to_int()
  (lo, mid, hi)
}

///|
/// Whether a triangle runs round its corners the way they are sorted.
fn forward(t : Tri) -> Bool {
  let s = sorted(t)
  runs(t, (s.0, s.1))
}

///|
/// Twice the area of a triangle, along its normal.
fn area(points : Array[Vec3], t : Tri) -> Vec3 {
  let a = points[t.0]
  (points[t.1] - a).cross(points[t.2] - a)
}

///|
fn direction(v : Vec3) -> Vec3? {
  let length = v.len()
  if length > 1.0e-300 && @values.is_finite(length) {
    Some(v.scale(1.0 / length))
  } else {
    None
  }
}

///|
/// How many triangles each edge has.
fn edge_counts(triangles : Array[Tri]) -> Map[Int64, Int32] {
  let uses : Map[Int64, Int32] = Map([])
  for t in triangles {
    for s in sides(t) {
      let e = edge(s.0, s.1)
      uses[e] = uses.get_or_default(e, 0) + 1
    }
  }
  uses
}

///|
/// The triangles round each corner.
fn around(triangles : Array[Tri]) -> Map[Int32, Array[Int32]] {
  let around : Map[Int32, Array[Int32]] = Map([])
  for i, t in triangles {
    for c in corners(t) {
      add(around, c, i)
    }
  }
  around
}

///|
fn[K : Hash + Eq, V] add(map : Map[K, Array[V]], key : K, value : V) -> Unit {
  match map.get(key) {
    Some(list) => list.push(value)
    None => map[key] = [value]
  }
}

///|
/// The triangle that runs along each edge this way.
fn along(triangles : Array[Tri]) -> Map[(Int32, Int32), Int32] {
  let along : Map[(Int32, Int32), Int32] = Map([])
  for i, t in triangles {
    for s in sides(t) {
      along[s] = i
    }
  }
  along
}

///|
/// Only the triangles for which this holds, by number.
fn keep(list : Array[Tri], holds : (Int32) -> Bool) -> Unit {
  let mut n = 0
  for i in 0..<list.length() {
    if holds(i) {
      list[n] = list[i]
      n += 1
    }
  }
  list.truncate(n)
}

///|
fn root(group : Array[Int32], i : Int32) -> Int32 {
  let mut i = i
  while group[i] != i {
    group[i] = group[group[i]]
    i = group[i]
  }
  i
}

///|
/// The piece each triangle is in, as the number of one triangle of it: those that share an edge
/// that joins are in one.
fn pieces(triangles : Array[Tri], joins : (Int64) -> Bool) -> Array[Int32] {
  let group = Array::makei(triangles.length(), i => i)
  let first : Map[Int64, Int32] = Map([])
  for i, t in triangles {
    for s in sides(t) {
      let e = edge(s.0, s.1)
      guard joins(e) else { continue }
      match first.get(e) {
        Some(other) => {
          let x = root(group, i)
          group[x] = root(group, other)
        }
        None => first[e] = i
      }
    }
  }
  Array::makei(triangles.length(), i => root(group, i))
}

///|
/// The number of the first corner kept that lies within `by` of a point.
fn near(
  cells : Map[(Int64, Int64, Int64), Array[Int32]],
  kept : Array[Vec3],
  p : Vec3,
  cell : (Int64, Int64, Int64),
  next : (Int64, Int64, Int64),
  by : Double,
) -> Int32? {
  for dx in [0L, next.0] {
    for dy in [0L, next.1] {
      for dz in [0L, next.2] {
        guard cells.get((cell.0 + dx, cell.1 + dy, cell.2 + dz)) is Some(list) else {
          continue
        }
        for id in list {
          let d = kept[id] - p
          if d.dot(d) <= by * by {
            return Some(id)
          }
        }
      }
    }
  }
  None
}

///|
/// Corners nearer than `by` to an earlier one become it. Gives the corners left and which one each
/// became.
fn weld(points : Array[Vec3], by : Double) -> (Array[Vec3], Array[Int32]) {
  let width = 2.0 * by
  let cells : Map[(Int64, Int64, Int64), Array[Int32]] = Map([])
  let kept = []
  let place = (x : Double) => {
    let at = x / width
    let floor = at.floor()
    (floor.to_int64(), if at - floor < 0.5 { -1L } else { 1L })
  }
  let became = points.map(p => {
    let (x, y, z) = (place(p.x), place(p.y), place(p.z))
    let cell = (x.0, y.0, z.0)
    match near(cells, kept, p, cell, (x.1, y.1, z.1), by) {
      Some(id) => id
      None => {
        kept.push(p)
        add(cells, cell, kept.length() - 1)
        kept.length() - 1
      }
    }
  })
  (kept, became)
}

///|
/// Each corner as the first one in the very same place.
fn same_points(points : Array[Vec3]) -> Array[Int32] {
  let first : Map[(Double, Double, Double), Int32] = Map([])
  Array::makei(points.length(), i => {
    // Nothing, whatever its sign, is nothing.
    let p = (points[i].x + 0.0, points[i].y + 0.0, points[i].z + 0.0)
    match first.get(p) {
      Some(id) => id
      None => {
        first[p] = i
        i
      }
    }
  })
}

///|
/// Each sheet's triangles turned to run one way, across the edges that two have, and one that is
/// closed so that it encloses more than nothing.
fn orient(points : Array[Vec3], triangles : Array[Tri]) -> Unit {
  let on : Map[Int64, (Int32, Int32, Int32)] = Map([])
  for i, t in triangles {
    for s in sides(t) {
      let e = edge(s.0, s.1)
      on[e] = match on.get(e) {
        Some((n, a, b)) => (n + 1, a, if n == 1 { i } else { b })
        None => (1, i, -1)
      }
    }
  }
  let seen = Array::make(triangles.length(), false)
  for start in 0..<triangles.length() {
    guard !seen[start] else { continue }
    seen[start] = true
    let sheet = [start]
    let mut closed = true
    let mut at = 0
    while at < sheet.length() {
      let i = sheet[at]
      at += 1
      for s in sides(triangles[i]) {
        guard on.get(edge(s.0, s.1)) is Some((2, a, b)) else {
          closed = false
          continue
        }
        let j = if a == i { b } else { a }
        guard !seen[j] else { continue }
        seen[j] = true
        if runs(triangles[j], s) {
          triangles[j] = turned(triangles[j])
        }
        sheet.push(j)
      }
    }
    if closed && enclosed(points, triangles, sheet) < 0.0 {
      for i in sheet {
        triangles[i] = turned(triangles[i])
      }
    }
  }
}

///|
/// Six times what some triangles enclose, measured from one of their own corners.
fn enclosed(
  points : Array[Vec3],
  triangles : Array[Tri],
  list : Array[Int32],
) -> Double {
  let mut volume = 0.0
  let o = points[triangles[list[0]].0]
  for i in list {
    let t = triangles[i]
    volume += (points[t.0] - o).dot((points[t.1] - o).cross(points[t.2] - o))
  }
  volume
}

///|
/// Copies of a triangle made one: those that run one way cancel those that run the other, and of
/// what is left one stays, the first. For each triangle, whether it stays.
fn single(triangles : Array[Tri]) -> Array[Bool] {
  let count = balance(triangles.filter(whole))
  triangles.map(t => {
    guard whole(t) else { return false }
    let key = sorted(t)
    let left = count.get_or_default(key, 0)
    if left != 0 && (left > 0) == forward(t) {
      count[key] = 0
      true
    } else {
      false
    }
  })
}

///|
/// For each three corners, how many more triangles run the way they are sorted than the other.
fn balance(triangles : Array[Tri]) -> Map[Tri, Int32] {
  let count : Map[Tri, Int32] = Map([])
  for t in triangles {
    let key = sorted(t)
    count[key] = count.get_or_default(key, 0) +
      (if forward(t) { 1 } else { -1 })
  }
  count
}

///|
/// The closed pieces, each by the numbers of its triangles, but not a sheet doubled onto its own
/// back.
fn closed_pieces(triangles : Array[Tri]) -> Array[Array[Int32]] {
  let piece = pieces(triangles, _ => true)
  let uses = edge_counts(triangles)
  let ways = balance(triangles)
  let open = Array::make(triangles.length(), false)
  let solid = Array::make(triangles.length(), false)
  let members : Map[Int32, Array[Int32]] = Map([])
  for i, t in triangles {
    let of = piece[i]
    for s in sides(t) {
      if uses.get_or_default(edge(s.0, s.1), 0) != 2 {
        open[of] = true
      }
    }
    if ways.get_or_default(sorted(t), 0) != 0 {
      solid[of] = true
    }
    add(members, of, i)
  }
  let found = []
  for of, list in members {
    if !open[of] && solid[of] {
      found.push(list)
    }
  }
  found
}

///|
/// The triangles of the pieces that are gone when the corners are renamed: with fewer than four of
/// their own left, or less than half of what they enclosed. `facing` are the same triangles, each
/// piece turned one way.
fn lost(
  before : Array[Vec3],
  after : Array[Vec3],
  triangles : Array[Tri],
  facing : Array[Tri],
  members : Array[Array[Int32]],
  to : (Int32) -> Int32,
) -> Array[Int32] {
  if members.is_empty() {
    return []
  }
  let kept = single(triangles.map(t => renamed(t, to)))
  let found = []
  for list in members {
    let mut own = 0
    let origin = before[triangles[list[0]].0]
    let mut was = 0.0
    let mut now = 0.0
    let part = (a : Vec3, b : Vec3, c : Vec3) => {
      (a - origin).dot((b - origin).cross(c - origin))
    }
    for i in list {
      if kept[i] {
        own += 1
      }
      let t = facing[i]
      was += part(before[t.0], before[t.1], before[t.2])
      let t = renamed(t, to)
      now += part(after[t.0], after[t.1], after[t.2])
    }
    if own < 4 || !(now * was > 0.0 && now.abs() >= was.abs() / 2.0) {
      found.append(list)
    }
  }
  found
}
