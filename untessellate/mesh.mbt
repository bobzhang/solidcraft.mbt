// Ported from untessellator-rs v0.4.0 (commit 5934bc11), mesh.rs, as it is in SolidCraft's
// crates/feature-mesh-fit. MIT: see LICENSE-MIT and LICENSE-UNTESSELLATOR in this folder.
//
// A mesh's facets with their neighbours and curvature.

///|
/// A facet across an edge, and the angle between the two facets' normals in degrees.
priv struct Edge {
  neighbor : Int32
  angle : Double
}

///|
priv struct Mesh {
  count : Int32
  /// Three for each facet.
  corners : FixedArray[Vec3]
  /// The number of each corner's point: the same for corners with the same coordinates.
  points : FixedArray[Int32]
  centroids : FixedArray[Vec3]
  normals : FixedArray[Vec3]
  areas : FixedArray[Double]
  degenerate : FixedArray[Bool]
  mut adjacency : FixedArray[Array[Edge]]
  /// The curvatures across and along each facet, the stronger one first.
  k1 : FixedArray[Double]
  k2 : FixedArray[Double]
  curved : FixedArray[Bool]
  /// Of the box about it.
  diagonal : Double
  /// The median of the square roots of the facets' areas.
  median_size : Double
  /// The median angle at the edges that bend by 1 to 60 degrees: large for a coarse mesh.
  mut step_angle : Double
  /// The fits made so far: painting asks for the same ones again and again.
  fits : Map[(Kind, Array[Int32]), Fit?]
  classes : Map[Array[Int32], Fit?]
  /// The tolerance as a part of the diagonal.
  mut on_rel : Double
}

///|
/// The mesh of facets given by their corners, three each.
fn Mesh::new(corners : FixedArray[Vec3]) -> Mesh {
  let count = corners.length() / 3
  let centroids = FixedArray::make(count, vec3_zero)
  let normals = FixedArray::make(count, vec3_zero)
  let areas = FixedArray::make(count, 0.0)
  let degenerate = FixedArray::make(count, false)
  let mut lo = vec3(@double.infinity, @double.infinity, @double.infinity)
  let mut hi = -lo
  for t in 0..<count {
    let p = corners[t * 3]
    let q = corners[t * 3 + 1]
    let r = corners[t * 3 + 2]
    let n = cross(q - p, r - p)
    let len = norm(n)
    areas[t] = 0.5 * len
    if len > 1.0e-20 {
      normals[t] = n.scale(1.0 / len)
    } else {
      degenerate[t] = true
    }
    centroids[t] = vec3(
      (p.x + q.x + r.x) / 3.0,
      (p.y + q.y + r.y) / 3.0,
      (p.z + q.z + r.z) / 3.0,
    )
    for c in [p, q, r] {
      lo = vec3(least(lo.x, c.x), least(lo.y, c.y), least(lo.z, c.z))
      hi = vec3(most(hi.x, c.x), most(hi.y, c.y), most(hi.z, c.z))
    }
  }
  let diagonal = norm(hi - lo)
  let median_size = if count == 0 {
    1.0
  } else {
    let size = nth(areas.map(a => most(a, 0.0).sqrt()), count / 2)
    if size > 0.0 {
      size
    } else {
      1.0
    }
  }
  let mesh = {
    count,
    corners,
    points: number_points(corners),
    centroids,
    normals,
    areas,
    degenerate,
    adjacency: [],
    k1: FixedArray::make(count, 0.0),
    k2: FixedArray::make(count, 0.0),
    curved: FixedArray::make(count, false),
    diagonal,
    median_size,
    step_angle: 0.0,
    fits: Map([]),
    classes: Map([]),
    on_rel: preflight_dev,
  }
  mesh.adjacency = mesh.neighbours()
  mesh.step_angle = mesh.find_step_angle()
  mesh.find_curvature()
  mesh
}

///|
/// Points with the same coordinates to the last bit have the same number.
fn number_points(corners : FixedArray[Vec3]) -> FixedArray[Int32] {
  let ids : Map[(UInt64, UInt64, UInt64), Int32] = Map([])
  corners.map(p => {
    let key = (
      p.x.reinterpret_as_uint64(),
      p.y.reinterpret_as_uint64(),
      p.z.reinterpret_as_uint64(),
    )
    match ids.get(key) {
      Some(id) => id
      None => {
        let id = ids.length()
        ids[key] = id
        id
      }
    }
  })
}

///|
/// The tolerance as a length.
fn Mesh::exact(self : Mesh) -> Double {
  self.on_rel * self.diagonal
}

///|
/// Sets the tolerance: at least `preflight_dev` of the diagonal, and at most `max_tol` of it.
fn Mesh::set_tolerance(self : Mesh, mm : Double) -> Unit raise Refused {
  let rel = mm / self.diagonal
  if !(@values.is_finite(rel) && rel > 0.0) {
    raise Refused("the tolerance must be a positive length")
  }
  if rel > max_tol {
    raise Refused(
      "the tolerance is more than \{max_tol} of the mesh's diagonal: a surface would hold what it should not",
    )
  }
  self.on_rel = most(rel, preflight_dev)
}

///|
/// The connected parts of a set of facets, each in order.
fn Mesh::parts(self : Mesh, tris : Array[Int32]) -> Array[Array[Int32]] {
  // 1: of the set, 2: met
  let state = FixedArray::make(self.count, b'\x00')
  for t in tris {
    state[t] = 1
  }
  let parts = []
  for s in tris {
    if state[s] == 2 {
      continue
    }
    state[s] = 2
    let part = [s]
    let mut i = 0
    while i < part.length() {
      for e in self.adjacency[part[i]] {
        if state[e.neighbor] == 1 {
          state[e.neighbor] = 2
          part.push(e.neighbor)
        }
      }
      i += 1
    }
    part.sort()
    parts.push(part)
  }
  parts
}

///|
/// `f` of each point of the facets, in the order in which they come.
fn[T] Mesh::vertex_values(
  self : Mesh,
  tris : Array[Int32],
  f : (Vec3) -> T,
) -> Array[T] {
  let seen : Set[Int32] = Set([])
  let out = []
  for t in tris {
    for k in 0..<3 {
      if seen.insert_and_check(self.points[t * 3 + k]) {
        out.push(f(self.corners[t * 3 + k]))
      }
    }
  }
  out
}

///|
fn Mesh::corner(self : Mesh, t : Int32, k : Int32) -> Vec3 {
  self.corners[t * 3 + k]
}

///|
/// The facets across each facet's edges: corners are joined at a millionth of the diagonal.
fn Mesh::neighbours(self : Mesh) -> FixedArray[Array[Edge]] {
  let n = self.count
  let quant = if self.diagonal > 0.0 && @values.is_finite(self.diagonal) {
    1.0e6 / self.diagonal
  } else {
    1.0e4
  }
  let ids : Map[(Int64, Int64, Int64), Int32] = Map([])
  let verts : Array[Vec3] = []
  let idx = FixedArray::make(n * 3, 0)
  for t in 0..<n {
    for k in 0..<3 {
      let p = self.corner(t, k)
      let key = (
        (p.x * quant + 0.5).floor().to_int64(),
        (p.y * quant + 0.5).floor().to_int64(),
        (p.z * quant + 0.5).floor().to_int64(),
      )
      idx[t * 3 + k] = match ids.get(key) {
        Some(id) => id
        None => {
          let id = verts.length()
          verts.push(p)
          ids[key] = id
          id
        }
      }
    }
    if self.degenerate[t] {
      idx[t * 3 + 1] = idx[t * 3]
      idx[t * 3 + 2] = idx[t * 3]
    }
  }
  let across = pair_edges(idx, verts)
  let adjacency = FixedArray::makei(n, _ => [])
  for a in 0..<n {
    for k in 0..<3 {
      let b = across[a * 3 + k]
      if b <= a {
        continue
      }
      let d = within(dot(self.normals[a], self.normals[b]), -1.0, 1.0)
      let angle = @det.acos(d) * DEGREES
      adjacency[a].push({ neighbor: b, angle, })
      adjacency[b].push({ neighbor: a, angle, })
    }
  }
  adjacency
}

///|
const DEGREES : Double = 57.29577951308232

///|
/// The facet across each edge, from corner `k` to the next, of each facet; -1 for none. Where
/// more than two meet at an edge they are paired by their order round it, so that each has its
/// neighbour in the same solid.
fn pair_edges(idx : FixedArray[Int32], v : Array[Vec3]) -> FixedArray[Int32] {
  let nt = idx.length() / 3
  let across = FixedArray::make(nt * 3, -1)
  let edges : Map[(Int32, Int32), Array[Int32]] = Map([])
  for t in 0..<nt {
    let a = idx[t * 3]
    let b = idx[t * 3 + 1]
    let c = idx[t * 3 + 2]
    if a == b || b == c || a == c {
      continue
    }
    for k in 0..<3 {
      let u = idx[t * 3 + k]
      let w = idx[t * 3 + (k + 1) % 3]
      let key = if u < w { (u, w) } else { (w, u) }
      match edges.get(key) {
        Some(list) => list.push(t * 3 + k)
        None => edges[key] = [t * 3 + k]
      }
    }
  }
  for key, list in edges {
    if list.length() < 2 {
      continue
    }
    if list.length() == 2 {
      across[list[0]] = list[1] / 3
      across[list[1]] = list[0] / 3
      continue
    }
    let (ea, eb) = key
    let e = normalize(v[eb] - v[ea])
    let b1 = normalize(cross(e, if e.x.abs() < 0.9 { vec3_x } else { vec3_y }))
    let b2 = cross(e, b1)
    // The angle, whether it runs along the edge, and the corner.
    let items = list.map(corner => {
      let t = corner / 3
      let k = corner % 3
      let r = v[idx[t * 3 + (k + 2) % 3]] - v[ea]
      (@det.atan2(dot(r, b2), dot(r, b1)), idx[corner] == ea, corner)
    })
    items.sort_by((x, y) => {
      let by_angle = compare_numbers(x.0, y.0)
      if by_angle != 0 {
        by_angle
      } else if x.1 != y.1 {
        if x.1 {
          -1
        } else {
          1
        }
      } else {
        x.2.compare(y.2)
      }
    })
    for i, item in items {
      if item.1 {
        continue
      }
      let next = items[(i + 1) % items.length()]
      if next.1 {
        across[item.2] = next.2 / 3
        across[next.2] = item.2 / 3
      }
    }
  }
  across
}

///|
fn Mesh::find_step_angle(self : Mesh) -> Double {
  let angles = []
  for a, edges in self.adjacency {
    for e in edges {
      if e.neighbor > a && e.angle >= 1.0 && e.angle < 60.0 {
        angles.push(e.angle)
      }
    }
  }
  if angles.is_empty() {
    0.0
  } else {
    nth(FixedArray::from_array(angles), angles.length() / 2)
  }
}

///|
/// The curvatures of each facet, from how the normals at its corners differ.
fn Mesh::find_curvature(self : Mesh) -> Unit {
  let sums = FixedArray::make(self.count * 3, vec3_zero)
  for t in 0..<self.count {
    if self.degenerate[t] {
      continue
    }
    let n = self.normals[t].scale(self.areas[t])
    for k in 0..<3 {
      let i = self.points[t * 3 + k]
      sums[i] = sums[i] + n
    }
  }
  let at_points = sums.map(v => {
    let l = norm(v)
    if l > 1.0e-20 {
      v.scale(1.0 / l)
    } else {
      vec3_zero
    }
  })
  for t in 0..<self.count {
    if self.degenerate[t] {
      continue
    }
    let p0 = self.corner(t, 0)
    let p1 = self.corner(t, 1)
    let p2 = self.corner(t, 2)
    let along = p1 - p0
    let length = norm(along)
    if !(length > 1.0e-20) {
      continue
    }
    let u = along.scale(1.0 / length)
    let v = cross(self.normals[t], u)
    let n0 = at_points[self.points[t * 3]]
    let n1 = at_points[self.points[t * 3 + 1]]
    let n2 = at_points[self.points[t * 3 + 2]]
    let m = FixedArray::makei(3, _ => FixedArray::make(4, 0.0))
    let add_row = (row : FixedArray[Double], r : Double) => {
      for i in 0..<3 {
        m[i][3] += row[i] * r
        for j in 0..<3 {
          m[i][j] += row[i] * row[j]
        }
      }
    }
    for pair in [(p2 - p1, n2 - n1), (p0 - p2, n0 - n2), (p1 - p0, n1 - n0)] {
      let (e, dn) = pair
      let eu = dot(e, u)
      let ev = dot(e, v)
      add_row([eu, ev, 0.0], dot(dn, u))
      add_row([0.0, eu, ev], dot(dn, v))
    }
    guard solve_scaled(m, 3) is Some([sa, sb, sc]) else { continue }
    let tr = sa + sc
    let det = sa * sc - sb * sb
    let rt = most(tr * tr / 4.0 - det, 0.0).sqrt()
    let e1 = tr / 2.0 + rt
    let e2 = tr / 2.0 - rt
    if !@values.is_finite(e1) || !@values.is_finite(e2) {
      continue
    }
    if e1.abs() >= e2.abs() {
      self.k1[t] = e1
      self.k2[t] = e2
    } else {
      self.k1[t] = e2
      self.k2[t] = e1
    }
    self.curved[t] = true
  }
}
