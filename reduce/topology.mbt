// Ported from solidcore-faceted's mesh_reduce/topology.rs: what of a mesh may change. Triangles
// given twice and those without an area go, every edge is between two triangles or on the border,
// and corners on the border or where sharp edges end or meet stay.

///|
/// An edge is sharp if the triangles beside it turn by 30 degrees or more.
const SHARP : Double = 0.8660254037844386

///|
/// The mesh while it is looked at.
priv struct Work {
  points : ArrayView[Vec3]
  triangles : Array[Corners]
  /// The shading at each triangle's corners, if there is one.
  normals : Array[FixedArray[Vec3]]?
  kept : FixedArray[Bool]
  /// Triangles without an area.
  flat : Array[Int32]
}

///|
fn Work::at(self : Work, t : Corners) -> FixedArray[Vec3] {
  [self.points[t.0], self.points[t.1], self.points[t.2]]
}

///|
priv struct Topology {
  /// The mesh, seals cut. Only the triangles kept count.
  work : Work
  /// Vertices that stay where they are.
  fixed : FixedArray[Bool]
  /// For a vertex within a sharp edge the two beside it on that edge, else -1: it may only move
  /// onto one of these.
  before : FixedArray[Int32]
  after : FixedArray[Int32]
  twice : Int32
  flat : Int32
  closed : Bool
}

///|
/// Whether two directions are the same, whatever their lengths.
fn same_way(a : Vec3, b : Vec3) -> Bool {
  let size = (v : Vec3) => v.x.abs().fmax(v.y.abs()).fmax(v.z.abs())
  if !a.is_finite() || !b.is_finite() {
    return false
  }
  let (s, t) = (size(a), size(b))
  if s == 0.0 || t == 0.0 {
    return false
  }
  a == b ||
  (
    (a.x / s - b.x / t).abs() <= 7.105427357601002e-15 &&
    (a.y / s - b.y / t).abs() <= 7.105427357601002e-15 &&
    (a.z / s - b.z / t).abs() <= 7.105427357601002e-15
  )
}

///|
/// Whether the area is certainly more than nothing, seen along some axis.
fn has_area(at : FixedArray[Vec3]) -> Bool {
  for axis in 0..<3 {
    let (x, y) = others(axis)
    let (ax, ay) = (along(at[0], x), along(at[0], y))
    let p = (along(at[1], x) - ax) * (along(at[2], y) - ay)
    let q = (along(at[1], y) - ay) * (along(at[2], x) - ax)
    let det = p - q
    let bound = (p.abs() + q.abs()) * 1.0e-14 + LEAST_NORMAL
    if @values.is_finite(det) && @values.is_finite(bound) && det.abs() > bound {
      return true
    }
  }
  false
}

///|
fn has_none(at : FixedArray[Vec3]) -> Bool {
  try {
    for axis in 0..<3 {
      if exact_turn(at[0], at[1], at[2], axis) != 0 {
        return false
      }
    }
    true
  } catch {
    Unsure => false
  }
}

///|
/// A point for a sentence.
fn shown(p : Vec3) -> String {
  let round = (x : Double) => {
    let y = (x * 1000.0).round() / 1000.0
    if y == 0.0 {
      0.0
    } else {
      y
    }
  }
  "(\{round(p.x)}, \{round(p.y)}, \{round(p.z)})"
}

///|
fn sorted(t : Corners) -> Corners {
  let lo = t.0.min(t.1).min(t.2)
  let hi = t.0.max(t.1).max(t.2)
  // The one that is neither.
  (lo, t.0 ^ t.1 ^ t.2 ^ lo ^ hi, hi)
}

///|
/// Leaves of triangles with the same corners only the first.
fn Work::drop_twice(self : Work) -> Int32 raise Refused {
  let count = self.triangles.length()
  let first = FixedArray::make(self.points.length() + 1, 0)
  for i in 0..<count {
    if self.kept[i] {
      first[sorted(self.triangles[i]).0 + 1] += 1
    }
  }
  for v in 1..<first.length() {
    first[v] += first[v - 1]
  }
  let list = FixedArray::make(first[first.length() - 1], 0)
  let next = first.copy()
  for i in 0..<count {
    if self.kept[i] {
      let v = sorted(self.triangles[i]).0
      list[next[v]] = i
      next[v] += 1
    }
  }
  let mut twice = 0
  let drop = (i : Int32, old : Int32) => {
    self.same_triangle(old, i)
    self.kept[i] = false
    twice += 1
  }
  for v in 0..<self.points.length() {
    let (from, to) = (first[v], first[v + 1])
    if to - from > 16 {
      let seen : Map[(Int32, Int32), Int32] = Map([])
      for k in from..<to {
        let (_, b, c) = sorted(self.triangles[list[k]])
        match seen.get((b, c)) {
          Some(old) => drop(list[k], old)
          None => seen[(b, c)] = list[k]
        }
      }
      continue
    }
    for k in (from + 1)..<to {
      let t = sorted(self.triangles[list[k]])
      for j in from..<k {
        if self.kept[list[j]] && sorted(self.triangles[list[j]]) == t {
          drop(list[k], list[j])
          break
        }
      }
    }
  }
  twice
}

///|
fn Work::same_triangle(self : Work, i : Int32, j : Int32) -> Unit raise Refused {
  let (a, b) = (self.triangles[i], self.triangles[j])
  let start = if a.0 == b.0 { 0 } else if a.1 == b.0 { 1 } else { 2 }
  let next = match start {
    0 => a.1
    1 => a.2
    _ => a.0
  }
  guard next == b.1 else {
    raise Refused(
      "the triangle at \{shown(self.points[a.0])} is there twice, facing opposite ways",
    )
  }
  if self.normals is Some(normals) {
    for k in 0..<3 {
      if normals[i][(start + k) % 3] != normals[j][k] {
        raise Refused(
          "the triangle at \{shown(self.points[a.0])} is there twice, shaded in two ways",
        )
      }
    }
  }
}

///|
/// Looks at the mesh. Triangles without an area are left out; only where that would open it are
/// they taken out by cutting the ones beside them.
fn topology(
  points : ArrayView[Vec3],
  triangles : ArrayView[Corners],
  normals : ArrayView[FixedArray[Vec3]]?,
) -> Topology raise Refused {
  match look(points, triangles, normals, false) {
    Whole(found) => found
    Opened(_) =>
      match look(points, triangles, normals, true) {
        Whole(found) => found
        Opened(p) =>
          raise Refused(
            "a triangle without an area at \{shown(p)} holds the mesh together",
          )
      }
  }
}

///|
priv enum Looked {
  Whole(Topology)
  /// Where a triangle without an area can't be left out.
  Opened(Vec3)
}

///|
fn look(
  points : ArrayView[Vec3],
  triangles : ArrayView[Corners],
  normals : ArrayView[FixedArray[Vec3]]?,
  cut : Bool,
) -> Looked raise Refused {
  let given = triangles.length()
  let work : Work = {
    points,
    triangles: triangles.to_owned(),
    normals: normals.map(list => list.to_owned()),
    kept: FixedArray::make(given, true),
    flat: [],
  }
  let n = points.length()
  for i, t in work.triangles {
    let (a, b, c) = t
    if a == b || b == c || c == a || a.min(b).min(c) < 0 || a.max(b).max(c) >= n {
      raise Refused("triangle \{i + 1} doesn't have three corners")
    }
    let at = work.at(t)
    if !has_area(at) {
      if !has_none(at) {
        raise Refused(
          "the triangle at \{shown(at[0])} is too small to tell which way it faces",
        )
      }
      work.kept[i] = false
      work.flat.push(i)
    }
  }
  let flat = work.flat.length()
  if flat == given && given > 0 {
    raise Refused("none of the triangles has an area")
  }
  let twice = work.drop_twice()
  let mut count = given - flat - twice
  if cut && flat > 0 {
    count += work.cut_seals()
  }
  let live = Array::makei(given, i => i).filter(i => work.kept[i])
  let edges = Edges::new(n, live, i => work.triangles[i])
  // How many sharp edges end at each vertex, 3 for those that stay, and where two lead.
  let ends = FixedArray::make(n, 0)
  let before = FixedArray::make(n, -1)
  let after = FixedArray::make(n, -1)
  let mut closed = count != 0
  edges.each((a, b, from, to) => {
    let wrong = to - from > 2 ||
      (
        to - from == 2 &&
        upward(edges.uses[from]) == upward(edges.uses[from + 1])
      )
    if wrong {
      let why = if to - from > 2 {
        "has \{to - from} triangles"
      } else {
        "has two triangles that face opposite ways"
      }
      raise Refused("the edge at \{shown(points[a])} \{why}")
    }
    let stays = if to - from == 1 {
      closed = false
      true
    } else if ends[a] == 3 && ends[b] == 3 {
      return
    } else {
      let i = triangle_of(edges.uses[from])
      let j = triangle_of(edges.uses[from + 1])
      let (s, t) = (work.triangles[i], work.triangles[j])
      let seam = match work.normals {
        Some(normals) => {
          let of = (i : Int32, t : Corners, v : Int32) => {
            normals[i][if t.0 == v { 0 } else if t.1 == v { 1 } else { 2 }]
          }
          !same_way(of(i, s, a), of(j, t, a)) ||
          !same_way(of(i, s, b), of(j, t, b))
        }
        None => false
      }
      match (normal_of(work.at(s)), normal_of(work.at(t))) {
        _ if seam => true
        (Some(x), Some(y)) => {
          if x.dot(y) > SHARP {
            return
          }
          false
        }
        _ => true
      }
    }
    for way in [(a, b), (b, a)] {
      let (v, other) = way
      if stays || ends[v] >= 2 {
        ends[v] = 3
      } else if ends[v] == 0 {
        ends[v] = 1
        before[v] = other
      } else {
        ends[v] = 2
        after[v] = other
      }
    }
  })
  if !closed && !work.flat.is_empty() && work.opened(edges) is Some(i) {
    return Opened(points[work.triangles[i].0])
  }
  for v in 0..<n {
    if ends[v] != 2 {
      before[v] = -1
      after[v] = -1
    }
  }
  Whole({
    work,
    fixed: FixedArray::makei(n, v => ends[v] == 1 || ends[v] == 3),
    before,
    after,
    twice,
    flat,
    closed,
  })
}
