// Ported from untessellator-rs v0.4.0 (commit 5934bc11), smooth.rs, as it is in SolidCraft's
// crates/feature-mesh-fit. MIT: see LICENSE-MIT and LICENSE-UNTESSELLATOR in this folder.
//
// Smooths the groups' outlines: facets along them go over to the neighbour where its surface
// holds them and the outline turns less or gets shorter.

///|
/// How much an outline turns at `v` on its way from `a` to `b`, in radians.
fn turning_at(v : Vec3, a : Vec3, b : Vec3) -> Double {
  let x = a - v
  let y = b - v
  let nx = norm(x)
  let ny = norm(y)
  if !(nx > 0.0 && ny > 0.0) {
    return 0.0
  }
  PI - @det.acos(within(dot(x, y) / (nx * ny), -1.0, 1.0))
}

///|
const PI : Double = 3.141592653589793

///|
/// How many steps a group's facets about one that leaves may be from each other.
const REACH : Int32 = 64

///|
const PASSES : Int32 = 20

///|
/// The facets about each point, and the one across each edge between just two.
priv struct Topology {
  mesh : Mesh
  at : FixedArray[Vec3]
  fan : FixedArray[Array[Int32]]
  /// -1 for none.
  across : FixedArray[Int32]
}

///|
fn Topology::of(mesh : Mesh) -> Topology {
  let mut count = 0
  for id in mesh.points {
    if id >= count {
      count = id + 1
    }
  }
  let at = FixedArray::make(count, vec3_zero)
  let fan : FixedArray[Array[Int32]] = FixedArray::makei(count, _ => [])
  let edges : Map[(Int32, Int32), Array[Int32]] = Map([])
  let key_of = i => {
    let a = mesh.points[i]
    let b = mesh.points[if i % 3 == 2 { i - 2 } else { i + 1 }]
    if a < b {
      (a, b)
    } else {
      (b, a)
    }
  }
  for i, id in mesh.points {
    at[id] = mesh.corners[i]
    fan[id].push(i / 3)
    let key = key_of(i)
    match edges.get(key) {
      Some(list) => list.push(i / 3)
      None => edges[key] = [i / 3]
    }
  }
  let across = FixedArray::makei(mesh.points.length(), i => {
    let on = edges[key_of(i)]
    if on.length() != 2 {
      -1
    } else if on[0] != i / 3 {
      on[0]
    } else if on[1] != i / 3 {
      on[1]
    } else {
      -1
    }
  })
  { mesh, at, fan, across, }
}

///|
/// The two points of the edge from corner `k` of facet `t`.
fn Topology::edge(self : Topology, t : Int32, k : Int32) -> (Int32, Int32) {
  (self.mesh.points[t * 3 + k], self.mesh.points[t * 3 + (k + 1) % 3])
}

///|
/// Whether the edge is between two groups.
fn Topology::is_outline(
  self : Topology,
  t : Int32,
  k : Int32,
  owner : FixedArray[Int32],
) -> Bool {
  let n = self.across[t * 3 + k]
  n >= 0 && owner[t] >= 0 && owner[n] >= 0 && owner[t] != owner[n]
}

///|
/// How much the outline turns at a point; half a turn where three or more groups meet or it ends.
fn Topology::turning(
  self : Topology,
  v : Int32,
  owner : FixedArray[Int32],
) -> Double {
  let ends : Array[Int32] = []
  for t in self.fan[v] {
    for k in 0..<3 {
      let (a, b) = self.edge(t, k)
      if (a != v && b != v) || !self.is_outline(t, k, owner) {
        continue
      }
      let w = if a == v { b } else { a }
      if !ends.contains(w) {
        ends.push(w)
      }
    }
  }
  match ends {
    [] => 0.0
    [a, b] => turning_at(self.at[v], self.at[a], self.at[b])
    _ => PI
  }
}

///|
/// The outline's turning at a facet's corners.
fn Topology::score(
  self : Topology,
  t : Int32,
  owner : FixedArray[Int32],
) -> Double {
  let mut sum = 0.0
  for k in 0..<3 {
    sum += self.turning(self.mesh.points[t * 3 + k], owner)
  }
  sum
}

///|
/// The length of the facet's edges on the outline.
fn Topology::outline_length(
  self : Topology,
  t : Int32,
  owner : FixedArray[Int32],
) -> Double {
  let mut sum = 0.0
  for k in 0..<3 {
    if self.is_outline(t, k, owner) {
      let (a, b) = self.edge(t, k)
      sum += norm(self.at[a] - self.at[b])
    }
  }
  sum
}

///|
/// Whether the facets of group `g` beside `t` still reach each other without it.
fn Topology::stays_connected(
  self : Topology,
  t : Int32,
  g : Int32,
  owner : FixedArray[Int32],
) -> Bool {
  let mine = []
  for k in 0..<3 {
    let n = self.across[t * 3 + k]
    if n >= 0 && owner[n] == g {
      mine.push(n)
    }
  }
  if mine.length() < 2 {
    return true
  }
  let seen = [mine[0]]
  let mut i = 0
  while i < seen.length() {
    if seen.length() > REACH {
      return false
    }
    for k in 0..<3 {
      let n = self.across[seen[i] * 3 + k]
      if n >= 0 && n != t && owner[n] == g && !seen.contains(n) {
        seen.push(n)
      }
    }
    if mine.all(m => seen.contains(m)) {
      return true
    }
    i += 1
  }
  false
}

///|
/// Moves facets along the outlines until no move helps. A move must make the outline turn less or
/// be shorter there, and neither turn more nor be longer; and the group left stays in one piece.
/// How many moved.
fn smooth_outlines(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
) -> Int32 {
  let topology = Topology::of(mesh)
  let exact = mesh.exact()
  let size = groups.map(g => g.tris.length())
  let changed = FixedArray::make(groups.length(), false)
  let mut moved = 0
  for _ in 0..<PASSES {
    let mut any = false
    for t in 0..<mesh.count {
      let a = owner[t]
      if a < 0 || size[a] <= 1 {
        continue
      }
      let beside : Array[Int32] = []
      for k in 0..<3 {
        let n = topology.across[t * 3 + k]
        if n >= 0 &&
          owner[n] >= 0 &&
          owner[n] != a &&
          !beside.contains(owner[n]) {
          beside.push(owner[n])
        }
      }
      if beside.is_empty() {
        continue
      }
      let before = topology.score(t, owner)
      let long = topology.outline_length(t, owner)
      let mut best = -1
      let mut best_score = 0.0
      for b in beside {
        guard groups[b].fit is Some(fit) &&
          holds([t], mesh, fit.surface, most(exact, groups[b].max_deviation)) else {
          continue
        }
        owner[t] = b
        let after = topology.score(t, owner)
        let longer = topology.outline_length(t, owner)
        owner[t] = a
        let eps = 1.0e-9 * (1.0 + long)
        let better = (after < before - 1.0e-9 && longer <= long + eps) ||
          (longer < long - eps && after <= before + 1.0e-9)
        if better && (best < 0 || after < best_score) {
          best = b
          best_score = after
        }
      }
      if best < 0 || !topology.stays_connected(t, a, owner) {
        continue
      }
      owner[t] = best
      size[a] -= 1
      size[best] += 1
      changed[a] = true
      changed[best] = true
      moved += 1
      any = true
    }
    if !any {
      break
    }
  }
  if moved == 0 {
    return 0
  }
  for g in groups {
    g.tris = []
  }
  for t in 0..<mesh.count {
    if owner[t] >= 0 {
      groups[owner[t]].tris.push(t)
    }
  }
  for i, g in groups {
    if changed[i] && g.fit is Some(f) {
      g.set(mesh, g.tris, f.surface)
    }
  }
  moved
}
