// Ported from solidcore-meshfit's mesh_reconstruction/mod.rs (`weld`, `resolve_slivers`,
// `restore_closing_needles`, `check_edge_uses`) and parts.rs (`orient`): the triangles of a mesh
// on shared corners, each edge between two of them.

///|
type Vec3 = @values.Vec3

///|
#derive(@debug.Debug)
pub(all) suberror Refused {
  Refused(String)
}

///|
/// The most triangles of a mesh.
pub const MAX_TRIANGLES : Int32 = 200_000

///|
/// The most comparisons of two corners while they are joined.
const MOST_COMPARISONS : Int32 = 8_000_000

///|
/// A vector no longer than this has no direction.
const MIN_DIRECTION : Double = 1.0e-9

///|
priv struct Mesh {
  points : Array[Vec3]
  triangles : Array[(Int32, Int32, Int32)]
}

///|
/// Two corners in one number, which sorts as the pair does.
fn pair(a : Int32, b : Int32) -> Int64 {
  (a.to_int64() << 32) | b.to_int64()
}

///|
/// The number of an edge, the same from both sides.
fn edge(a : Int32, b : Int32) -> Int64 {
  pair(a.min(b), a.max(b))
}

///|
/// The sides of a triangle, from corner to corner, each with the third corner.
fn sides(t : (Int32, Int32, Int32)) -> FixedArray[(Int32, Int32, Int32)] {
  [(t.0, t.1, t.2), (t.1, t.2, t.0), (t.2, t.0, t.1)]
}

///|
fn[V] add_to(map : Map[Int64, Array[V]], key : Int64, value : V) -> Unit {
  match map.get(key) {
    Some(list) => list.push(value)
    None => map[key] = [value]
  }
}

///|
fn unit(v : Vec3) -> Vec3? {
  let length = v.len()
  if length > MIN_DIRECTION && @values.is_finite(length) {
    Some(v.scale(1.0 / length))
  } else {
    None
  }
}

///|
/// Twice the area of a triangle, along its normal.
fn Mesh::cross(self : Mesh, t : (Int32, Int32, Int32)) -> Vec3 {
  let a = self.points[t.0]
  (self.points[t.1] - a).cross(self.points[t.2] - a)
}

///|
/// The diagonal of the box about some points.
fn extent(points : ArrayView[Vec3]) -> Double {
  guard points is [first, ..] else { return 0.0 }
  let mut lo = first
  let mut hi = first
  for p in points {
    lo = @values.vec3(lo.x.fmin(p.x), lo.y.fmin(p.y), lo.z.fmin(p.z))
    hi = @values.vec3(hi.x.fmax(p.x), hi.y.fmax(p.y), hi.z.fmax(p.z))
  }
  (hi - lo).len()
}

///|
/// What the triangles enclose, measured from one of their corners.
fn Mesh::volume(self : Mesh) -> Double {
  guard self.points is [origin, ..] else { return 0.0 }
  let mut sum = 0.0
  for t in self.triangles {
    sum += (self.points[t.0] - origin).dot(
      (self.points[t.1] - origin).cross(self.points[t.2] - origin),
    )
  }
  sum / 6.0
}

///|
/// A triangle whose third corner lies on its long side, as good as.
priv struct Sliver {
  from : Int32
  to : Int32
  middle : Int32
  /// The triangle, if it has any area.
  source : (Int32, Int32, Int32)?
}

///|
/// Joins corners that are as good as the same, takes slivers and fins out without opening the mesh,
/// and turns all triangles the same way round, outward if the mesh is closed.
fn weld(
  points : ArrayView[Vec3],
  triangles : ArrayView[(Int32, Int32, Int32)],
  tolerance : Double,
) -> Mesh raise Refused {
  guard triangles.length() <= MAX_TRIANGLES else {
    raise Refused(
      "the mesh has \{triangles.length()} triangles, more than the \{MAX_TRIANGLES} this can take",
    )
  }
  guard points.length() <= 3 * MAX_TRIANGLES else {
    raise Refused(
      "the mesh has \{points.length()} vertices, more than the \{3 * MAX_TRIANGLES} this can take",
    )
  }
  let near = (extent(points).fmax(1.0) * 1.0e-7)
    .fmin(tolerance * 0.01)
    .fmax(1.0e-9)
  let fits = (v : Double) => @values.is_finite(v) && (v / near).abs() <= 1.0e15
  guard @values.is_finite(near) &&
    points.all(p => fits(p.x) && fits(p.y) && fits(p.z)) else {
    raise Refused(
      "the mesh has a vertex that is not a finite point, or one too far away",
    )
  }
  let cell = (p : Vec3) => {
    (
      (p.x / near).floor().to_int64(),
      (p.y / near).floor().to_int64(),
      (p.z / near).floor().to_int64(),
    )
  }
  let grid : Map[(Int64, Int64, Int64), Array[Int32]] = Map([])
  let joined : Array[Vec3] = []
  let mut comparisons = 0
  let number = Array(capacity=points.length())
  for p in points {
    let (x, y, z) = cell(p)
    let mut found = -1
    for dx in -1L..<=1L {
      for dy in -1L..<=1L {
        for dz in -1L..<=1L {
          guard grid.get((x + dx, y + dy, z + dz)) is Some(list) else {
            continue
          }
          for i in list {
            comparisons += 1
            if comparisons > MOST_COMPARISONS {
              raise Refused("the mesh has too many vertices close together")
            }
            if (joined[i] - p).len() <= near {
              found = i
              break
            }
          }
        }
      }
    }
    if found < 0 {
      found = joined.length()
      joined.push(p)
      match grid.get((x, y, z)) {
        Some(list) => list.push(found)
        None => grid[(x, y, z)] = [found]
      }
    }
    number.push(found)
  }
  let kept = []
  let slivers = []
  let all : Mesh = { points: joined, triangles: kept, }
  for t in triangles {
    guard number.get(t.0) is Some(a) &&
      number.get(t.1) is Some(b) &&
      number.get(t.2) is Some(c) else {
      raise Refused("a triangle of the mesh names a vertex that isn't there")
    }
    let cross = all.cross((a, b, c))
    let mut long = ((joined[b] - joined[a]).len(), c, a, b)
    let ab : Array[(Double, Int32, Int32, Int32)] = [
      ((joined[c] - joined[b]).len(), a, b, c),
      ((joined[a] - joined[c]).len(), b, c, a),
    ]
    for other in ab {
      if other.0 >= long.0 {
        long = other
      }
    }
    let solid = unit(cross) is Some(_)
    if solid && cross.len() > near * long.0 {
      kept.push((a, b, c))
    } else if a != b && b != c && c != a {
      slivers.push({
        from: long.2,
        to: long.3,
        middle: long.1,
        source: if solid {
          Some((a, b, c))
        } else {
          None
        },
      })
    }
  }
  remove_fins(kept)
  resolve_slivers(kept, slivers)
  let used = Array::make(joined.length(), -1)
  let mesh : Mesh = { points: [], triangles: [], }
  for t in kept {
    let keep = (i : Int32) => {
      if used[i] < 0 {
        used[i] = mesh.points.length()
        mesh.points.push(joined[i])
      }
      used[i]
    }
    let a = keep(t.0)
    let b = keep(t.1)
    mesh.triangles.push((a, b, keep(t.2)))
  }
  guard !mesh.triangles.is_empty() else {
    raise Refused("the mesh has no triangle of any area")
  }
  mesh.orient()
  mesh
}

///|
/// Takes out pairs of triangles on the same corners that face opposite ways: they enclose nothing.
fn remove_fins(kept : Array[(Int32, Int32, Int32)]) -> Unit {
  // Of the triangles on three corners, those that go round one way and the other way.
  let ways : Map[(Int32, Int32, Int32), (Array[Int32], Array[Int32])] = Map([])
  for i, t in kept {
    let (a, b, c) = t
    let lo = a.min(b).min(c)
    let hi = a.max(b).max(c)
    let corners = (lo, a ^ b ^ c ^ lo ^ hi, hi)
    let both = match ways.get(corners) {
      Some(both) => both
      None => {
        let both : (Array[Int32], Array[Int32]) = ([], [])
        ways[corners] = both
        both
      }
    }
    let rising = [a < b, b < c, c < a].iter().filter(up => up).count()
    if rising == 2 {
      both.0.push(i)
    } else {
      both.1.push(i)
    }
  }
  let fin = Array::make(kept.length(), false)
  let mut any = false
  for _, both in ways {
    for i in 0..<both.0.length().min(both.1.length()) {
      fin[both.0[i]] = true
      fin[both.1[i]] = true
      any = true
    }
  }
  if any {
    let rest = []
    for i, t in kept {
      if !fin[i] {
        rest.push(t)
      }
    }
    kept.clear()
    kept.append(rest)
  }
}

///|
/// Splits, for each sliver, the one triangle on its long side at its middle corner. Where that side
/// is a short side of another sliver, it waits for that one. Those that still wait at the end stay
/// as triangles where that closes the mesh.
fn resolve_slivers(
  kept : Array[(Int32, Int32, Int32)],
  slivers : Array[Sliver],
) -> Unit {
  guard !slivers.is_empty() else { return }
  let users : Map[Int64, Array[Int32]] = Map([])
  for i, t in kept {
    for s in sides(t) {
      add_to(users, edge(s.0, s.1), i)
    }
  }
  let ready = slivers.copy()
  let waiting : Map[Int64, Array[Sliver]] = Map([])
  let mut next = 0
  while next < ready.length() {
    let sliver = ready[next]
    next += 1
    let long = edge(sliver.from, sliver.to)
    guard users.get(long) is Some([i]) else {
      add_to(waiting, long, sliver)
      continue
    }
    let t = kept[i]
    guard sides(t).iter().find_first(s => edge(s.0, s.1) == long)
      is Some((x, y, z)) else {
      continue
    }
    for s in sides(t) {
      if users.get(edge(s.0, s.1)) is Some(list) {
        list.retain(j => j != i)
      }
    }
    let left = (x, sliver.middle, z)
    let right = (sliver.middle, y, z)
    let j = kept.length()
    kept[i] = left
    kept.push(right)
    for s in sides(left) {
      add_to(users, edge(s.0, s.1), i)
    }
    for s in sides(right) {
      add_to(users, edge(s.0, s.1), j)
    }
    for half in [edge(x, sliver.middle), edge(sliver.middle, y)] {
      if waiting.get(half) is Some(list) {
        waiting.remove(half)
        ready.append(list)
      }
    }
  }
  let needles = []
  for _, list in waiting {
    for sliver in list {
      if sliver.source is Some(t) {
        needles.push(t)
      }
    }
  }
  restore_closing_needles(kept, users, needles)
}

///|
/// Adds the needles that close a gap. Those that share a side stand or fall together: they are added
/// if each side they touch has one triangle at most and two with them, and at least one side has one.
fn restore_closing_needles(
  kept : Array[(Int32, Int32, Int32)],
  users : Map[Int64, Array[Int32]],
  given : Array[(Int32, Int32, Int32)],
) -> Unit {
  // From the lowest corner on, so that the same needle twice counts once.
  let needles = given.map(t => {
    let (a, b, c) = t
    if a <= b && a <= c {
      (a, b, c)
    } else if b <= c {
      (b, c, a)
    } else {
      (c, a, b)
    }
  })
  needles.sort()
  needles.dedup()
  remove_fins(needles)
  let on_side : Map[Int64, Array[Int32]] = Map([])
  for i, t in needles {
    for s in sides(t) {
      add_to(on_side, edge(s.0, s.1), i)
    }
  }
  let seen = Array::make(needles.length(), false)
  for start in 0..<needles.length() {
    guard !seen[start] else { continue }
    seen[start] = true
    let group = []
    let stack = [start]
    let added : Map[Int64, Int32] = Map([])
    while stack.pop() is Some(i) {
      group.push(needles[i])
      for s in sides(needles[i]) {
        let side = edge(s.0, s.1)
        added[side] = added.get_or_default(side, 0) + 1
        for j in on_side.get_or_default(side, []) {
          if !seen[j] {
            seen[j] = true
            stack.push(j)
          }
        }
      }
    }
    let mut closes = true
    let mut holds = false
    for side, n in added {
      let before = match users.get(side) {
        Some(list) => list.length()
        None => 0
      }
      closes = closes && before <= 1 && before + n == 2
      holds = holds || before == 1
    }
    if closes && holds {
      kept.append(group)
    }
  }
}

///|
/// The triangles on each edge.
fn Mesh::edges(self : Mesh) -> Map[Int64, Array[Int32]] {
  let edges : Map[Int64, Array[Int32]] = Map([])
  for i, t in self.triangles {
    for s in sides(t) {
      add_to(edges, edge(s.0, s.1), i)
    }
  }
  edges
}

///|
/// Whether a triangle goes from `a` to `b`.
fn goes(t : (Int32, Int32, Int32), a : Int32, b : Int32) -> Bool {
  (t.0 == a && t.1 == b) || (t.1 == a && t.2 == b) || (t.2 == a && t.0 == b)
}

///|
/// Turns each triangle as its neighbours are, and all of a closed mesh if it encloses less than
/// nothing.
fn Mesh::orient(self : Mesh) -> Unit {
  let edges = self.edges()
  let seen = Array::make(self.triangles.length(), false)
  for seed in 0..<self.triangles.length() {
    guard !seen[seed] else { continue }
    seen[seed] = true
    let stack = [seed]
    while stack.pop() is Some(i) {
      for s in sides(self.triangles[i]) {
        guard edges.get(edge(s.0, s.1)) is Some([left, right]) else { continue }
        let other = if left == i { right } else { left }
        guard !seen[other] else { continue }
        seen[other] = true
        let t = self.triangles[other]
        if goes(t, s.0, s.1) {
          self.triangles[other] = (t.0, t.2, t.1)
        }
        stack.push(other)
      }
    }
  }
  if self.volume() < 0.0 && self.gaps(edges) is None {
    for i, t in self.triangles {
      self.triangles[i] = (t.0, t.2, t.1)
    }
  }
}

///|
/// What keeps the mesh from being closed, or None: how many edges have a triangle on one side only,
/// how many more than two, how many two that don't fit together, and where one of these edges is.
fn Mesh::gaps(self : Mesh, edges : Map[Int64, Array[Int32]]) -> String? {
  let mut open = 0
  let mut crowded = 0
  let mut turned = 0
  let mut first = 0x7fff_ffff_ffff_ffffL
  for number, list in edges {
    match list {
      [_] => open += 1
      [i, j] => {
        let a = (number >> 32).to_int()
        let b = (number & 0xffff_ffffL).to_int()
        if goes(self.triangles[i], a, b) != goes(self.triangles[j], a, b) {
          continue
        }
        turned += 1
      }
      _ => crowded += 1
    }
    if number < first {
      first = number
    }
  }
  guard open + crowded + turned > 0 else { return None }
  let kinds = []
  let one = (n : Int32, what : String) => {
    if n > 0 {
      kinds.push(
        "\{n} \{if n == 1 { "edge has" } else { "edges have" }} \{what}",
      )
    }
  }
  one(open, "a triangle on one side only")
  one(crowded, "more than two triangles")
  one(turned, "two triangles that face opposite ways")
  let p = self.points[(first >> 32).to_int()]
  let short = (x : Double) => (x * 1000.0).round() / 1000.0
  Some(
    "the mesh isn't closed: \{kinds.join(", ")}, one of them at (\{short(p.x)}, \{short(p.y)}, \{short(p.z)})",
  )
}
