///|
/// Why a mesh operation refused its input.
#derive(Eq, Debug)
pub(all) suberror MeshError {
  Invalid(String)
}

///|
pub impl Show for MeshError with fn output(self, logger) {
  let Invalid(message) = self
  logger.write_string(message)
}

///|
/// The root of `k`'s smoothing fan, halving the path on the way.
fn root(parent : Array[Int32], k : Int32) -> Int32 {
  let mut k = k
  while parent[k] != k {
    parent[k] = parent[parent[k]]
    k = parent[k]
  }
  k
}

///|
/// The sides of the triangles that meet between two vertices: the first and the
/// last one seen (as `3 * triangle + side`) and how many there are.
priv struct SideUse {
  first : Int32
  mut second : Int32
  mut count : Int32
}

///|
/// Generate angle-weighted corner normals without changing positions or
/// connectivity. (From `crates/geom`'s `MeshGeom`.)
///
/// Only opposite, two-face manifold edges join a smoothing fan. A group of zero
/// stays flat; different groups, boundaries and creases never share a normal.
/// Degenerate faces do not join or weight a fan; their corner metadata uses a
/// unit fallback so mesh-body validation can discard repeated-index faces.
/// Without `groups` this is an explicitly requested crease policy for
/// unannotated meshes. `angle` is in radians, from 0 to π.
pub fn Mesh::crease_corner_normals(
  self : Mesh,
  angle : Double,
  groups? : ArrayView[UInt32],
) -> Array[(@values.Vec3, @values.Vec3, @values.Vec3)] raise MeshError {
  let count = self.triangles.length()
  let pi = 3.141592653589793
  if !(angle >= 0.0 && angle <= pi) ||
    (groups is Some(g) && g.length() != count) {
    raise Invalid("invalid mesh smoothing angle or group count")
  }
  if count > 0x7FFF_FFFF / 3 {
    raise Invalid("mesh smoothing size overflow")
  }
  let parent = Array::makei(count * 3, i => i)
  // The first vertex at each position stands for all of them.
  let weld = Map([])
  let canonical = []
  for p in self.positions {
    if !p.is_finite() {
      raise Invalid("non-finite mesh smoothing position")
    }
    let key = bits_unsigned_zero(p)
    let vertex = match weld.get(key) {
      Some(v) => v
      None => {
        let next = weld.length()
        weld[key] = next
        next
      }
    }
    canonical.push(vertex)
  }
  let zero = @values.vec3_zero
  let normals = []
  // Each triangle's vertices, checked to be in range.
  let corners = []
  // A third incident face makes an edge non-manifold and prevents a join.
  let edges : Map[(Int32, Int32), SideUse] = Map([])
  for i, t in self.triangles {
    guard self.tri(t) is Some((a, b, c)) else {
      raise Invalid("mesh smoothing index is missing")
    }
    let at = [
      t.0.reinterpret_as_int(),
      t.1.reinterpret_as_int(),
      t.2.reinterpret_as_int(),
    ]
    corners.push(at)
    let sides_usable = [b - a, c - b, a - c].all(side => {
      normalized(side) is Some(v) && v.is_finite()
    })
    guard normalized(cross(b - a, c - a)) is Some(n) &&
      n.is_finite() &&
      sides_usable else {
      // An unusable face must not turn its neighbours' shared edge into a
      // non-manifold edge or contribute a fabricated fan direction.
      normals.push(zero)
      continue
    }
    normals.push(n)
    for k in 0..<3 {
      let a = canonical[at[k]]
      let b = canonical[at[(k + 1) % 3]]
      let key = if a < b { (a, b) } else { (b, a) }
      match edges.get(key) {
        Some(use_) => {
          use_.second = i * 3 + k
          use_.count += 1
        }
        None => edges[key] = { first: i * 3 + k, second: -1, count: 1, }
      }
    }
  }
  let cosine = @det.cos(angle)
  for _, side in edges {
    guard side.count == 2 else { continue }
    let first = side.first
    let second = side.second
    let a = first / 3
    let b = second / 3
    if dot(normals[a], normals[b]) < cosine {
      continue
    }
    if groups is Some(g) && (g[a] == 0 || g[a] != g[b]) {
      continue
    }
    let ak = first % 3
    let bk = second % 3
    // Consistent winding is required; do not smooth across an ambiguous join.
    if canonical[corners[a][ak]] != canonical[corners[b][(bk + 1) % 3]] ||
      canonical[corners[a][(ak + 1) % 3]] != canonical[corners[b][bk]] {
      continue
    }
    for pair in [(first, b * 3 + (bk + 1) % 3), (a * 3 + (ak + 1) % 3, second)] {
      let x = root(parent, pair.0)
      let y = root(parent, pair.1)
      parent[y] = x
    }
  }
  let sums = Array::make(count * 3, zero)
  for i, at in corners {
    if normals[i] == zero {
      continue
    }
    for k in 0..<3 {
      let p = self.positions[at[k]]
      guard normalized(self.positions[at[(k + 1) % 3]] - p) is Some(a) &&
        normalized(self.positions[at[(k + 2) % 3]] - p) is Some(b) else {
        raise Invalid("degenerate smoothing corner")
      }
      let weight = @det.acos(dot(a, b).clamp(min=-1.0, max=1.0))
      let r = root(parent, i * 3 + k)
      sums[r] = sums[r] + normals[i].scale(weight)
    }
  }
  normals.mapi((i, n) => {
    if n == zero {
      return (@values.vec3_z, @values.vec3_z, @values.vec3_z)
    }
    let corner = (k : Int32) => {
      match normalized(sums[root(parent, i * 3 + k)]) {
        Some(v) if dot(v, n) > 0.0 => v
        _ => n
      }
    }
    (corner(0), corner(1), corner(2))
  })
}
