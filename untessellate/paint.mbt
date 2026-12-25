// Ported from untessellator-rs v0.4.0 (commit 5934bc11), paint.rs, as it is in SolidCraft's
// crates/feature-mesh-fit. MIT: see LICENSE-MIT and LICENSE-UNTESSELLATOR in this folder.
//
// Paints the whole mesh with surfaces, from the facets whose surroundings one simple surface
// explains best on.

///|
/// The facets about a seed that tell how well it suits, and its kind; none across a steeper edge,
/// in degrees.
const SEED_RING : Int32 = 24

///|
const SEED_CREASE : Double = 30.0

///|
/// Islands of up to this many facets join a group beside them.
const ISLAND : Int32 = 8

///|
/// This close to a surface, as part of the diagonal, is on it.
const ON_SURFACE : Double = 1.0e-6

///|
/// An edge that bends less, in degrees, is inside one plane.
const FLAT_DEGREES : Double = 0.05

///|
const LOCAL_FACETS : Int32 = 16

///|
/// Four surfaces through a ring of facets, each found in one step.
priv struct Quick {
  plane : (Vec3, Vec3)?
  sphere : (Vec3, Double)?
  cylinder : (Vec3, Vec3, Double)?
  /// Its axis, apex, and the sine and cosine of its half angle.
  cone : (Vec3, Vec3, Double, Double)?
}

///|
/// The least-squares solution of the rows, each with its right side last.
fn normal_solution(
  rows : Array[FixedArray[Double]],
  n : Int32,
) -> FixedArray[Double]? {
  let m = zeros(n, n + 1)
  for row in rows {
    for i in 0..<n {
      m[i][n] += row[i] * row[n]
      for j in 0..<n {
        m[i][j] += row[i] * row[j]
      }
    }
  }
  solve_scaled(m, n)
}

///|
/// The middle of the facets, and their mean distance from it.
fn middle_of(ring : Array[Int32], mesh : Mesh) -> (Vec3, Double) {
  let n = ring.length().to_double()
  let mut m = vec3_zero
  for t in ring {
    m = m + mesh.centroids[t]
  }
  m = m.scale(1.0 / n)
  let mut sum = 0.0
  for t in ring {
    let d = mesh.centroids[t] - m
    sum += dot(d, d)
  }
  (m, (sum / n).sqrt())
}

///|
fn quick_fits(ring : Array[Int32], mesh : Mesh) -> Quick? {
  let n = ring.length().to_double()
  if ring.length() < 3 {
    return None
  }
  let (m, s) = middle_of(ring, mesh)
  if !(s > 0.0) {
    return None
  }
  let normals = ring.map(t => mesh.normals[t])
  let mut sum = vec3_zero
  for q in normals {
    sum = sum + q
  }
  let p = ring.map(t => (mesh.centroids[t] - m).scale(1.0 / s))
  let length = norm(sum)
  let plane = if length > 1.0e-12 {
    Some((m, sum.scale(1.0 / length)))
  } else {
    None
  }
  let mut sphere = None
  if normal_solution(
      p.map(q => [2.0 * q.x, 2.0 * q.y, 2.0 * q.z, 1.0, dot(q, q)]),
      4,
    )
    is Some(x) {
    let r2 = x[3] + x[0] * x[0] + x[1] * x[1] + x[2] * x[2]
    if r2 > 0.0 {
      sphere = Some((m + vec3(x[0], x[1], x[2]).scale(s), s * r2.sqrt()))
    }
  }
  let nm : FixedArray[Double] = FixedArray::make(6, 0.0)
  for q in normals {
    nm[0] += q.x * q.x
    nm[1] += q.x * q.y
    nm[2] += q.x * q.z
    nm[3] += q.y * q.y
    nm[4] += q.y * q.z
    nm[5] += q.z * q.z
  }
  // The axis is the direction the normals avoid; a circle across it.
  let mut cylinder = None
  let axis = eigen3(nm).1[0]
  let u = perp(axis)
  let v = cross(axis, u)
  if normal_solution(
      p.map(q => {
        let x = dot(q, u)
        let y = dot(q, v)
        [2.0 * x, 2.0 * y, 1.0, x * x + y * y]
      }),
      3,
    )
    is Some(x) {
    let r2 = x[2] + x[0] * x[0] + x[1] * x[1]
    if r2 > 0.0 {
      cylinder = Some(
        (axis, m + (u.scale(x[0]) + v.scale(x[1])).scale(s), s * r2.sqrt()),
      )
    }
  }
  // The normals are at one angle to the axis, and every tangent plane passes the apex.
  let mut cone = None
  let mn = sum.scale(1.0 / n)
  let covariance : FixedArray[Double] = [
    nm[0] / n - mn.x * mn.x,
    nm[1] / n - mn.x * mn.y,
    nm[2] / n - mn.x * mn.z,
    nm[3] / n - mn.y * mn.y,
    nm[4] / n - mn.y * mn.z,
    nm[5] / n - mn.z * mn.z,
  ]
  let mut axis = eigen3(covariance).1[0]
  let mut along = 0.0
  for q in normals {
    along += dot(q, axis)
  }
  along = along / n
  if along < 0.0 {
    axis = -axis
    along = -along
  }
  let sin = least(along, 1.0)
  let rows = []
  for i, q in normals {
    let row : FixedArray[Double] = [q.x, q.y, q.z, dot(q, p[i])]
    rows.push(row)
  }
  if normal_solution(rows, 3) is Some(x) {
    cone = Some(
      (
        axis,
        m + vec3(x[0], x[1], x[2]).scale(s),
        sin,
        most(1.0 - sin * sin, 0.0).sqrt(),
      ),
    )
  }
  Some({ plane, sphere, cylinder, cone, })
}

///|
/// The distance of a facet from each of the four surfaces, and the cosine of the angle it is
/// turned from it.
fn Quick::distances(
  self : Quick,
  c : Vec3,
  normal : Vec3,
) -> Array[(Double, Double)?] {
  let round = (w : Vec3, radius : Double) => {
    let y = norm(w)
    if y > 1.0e-30 {
      ((y - radius).abs(), dot(normal, w).abs() / y)
    } else {
      (@double.infinity, 0.0)
    }
  }
  [
    self.plane.map(s => (dot(c - s.0, s.1).abs(), dot(normal, s.1).abs())),
    self.cylinder.map(s => round(radial(c, s.1, s.0), s.2)),
    self.cone.map(s => {
      let (axis, apex, sin, cos) = s
      let v = c - apex
      let h = dot(v, axis)
      let w = v - axis.scale(h)
      let y = norm(w)
      if !(y > 1.0e-30) {
        return (@double.infinity, 0.0)
      }
      let sign = if h < 0.0 { -1.0 } else { 1.0 }
      let out = w.scale(cos / y) - axis.scale(sin * sign)
      ((y * cos - h.abs() * sin).abs(), dot(normal, out).abs())
    }),
    self.sphere.map(s => round(c - s.0, s.1)),
  ]
}

///|
/// How badly the best simple surface explains the facets about `t`.
fn incoherence(t : Int32, mesh : Mesh) -> Double {
  let ring = crease_ring(t, mesh, SEED_RING, SEED_CREASE, None)
  guard ring.length() >= 8 && quick_fits(ring, mesh) is Some(fits) else {
    return @double.infinity
  }
  let n = ring.length().to_double()
  let spread = middle_of(ring, mesh).1
  let radius = if spread > 0.0 { spread } else { 1.0 }
  let squares : FixedArray[Double] = FixedArray::make(4, 0.0)
  let turned : FixedArray[Double] = FixedArray::make(4, 0.0)
  let missing = FixedArray::make(4, false)
  for u in ring {
    for i, one in fits.distances(mesh.centroids[u], mesh.normals[u]) {
      match one {
        Some((d, cos)) => {
          squares[i] += d * d
          turned[i] += 1.0 - least(cos, 1.0)
        }
        None => missing[i] = true
      }
    }
  }
  let mut best = @double.infinity
  for i in 0..<4 {
    let score = (squares[i] / n).sqrt() / radius + turned[i] / n
    if !missing[i] && @values.is_finite(score) && score < best {
      best = score
    }
  }
  best
}

///|
/// The facets with an area, the best seed first and the larger of two alike.
fn seed_order(mesh : Mesh) -> Array[Int32] {
  let scores = FixedArray::makei(mesh.count, t => {
    if mesh.degenerate[t] {
      @double.infinity
    } else {
      incoherence(t, mesh)
    }
  })
  let ids = Array::makei(mesh.count, t => t).filter(t => !mesh.degenerate[t])
  ids.sort_by((a, b) => {
    let by_score = compare_numbers(scores[a], scores[b])
    if by_score != 0 {
      return by_score
    }
    let by_area = compare_numbers(mesh.areas[b], mesh.areas[a])
    if by_area != 0 {
      by_area
    } else {
      a.compare(b)
    }
  })
  ids
}

///|
/// Whether the surface fitted to the region passes the seed: fitted without the flat patch that
/// the seed is on, it must hold that patch as closely as the rest.
fn passes_seed(
  seed : Int32,
  region : Region,
  kind : Kind,
  mesh : Mesh,
  flat : Region,
) -> Bool {
  if !region.contains(seed) {
    return false
  }
  let all = sorted(region)
  let core = all.filter(t => !flat.contains(t))
  let on = if core.length() >= (if kind == Plane { 1 } else { 3 }) {
    core
  } else {
    all
  }
  guard mesh.fit_as(kind, on) is Some(fit) else { return false }
  let rest = vertex_distances(on, mesh, fit.surface)
  rest.sort_by(compare_numbers)
  let p90 = if rest.is_empty() {
    0.0
  } else {
    rest[(0.9 * (rest.length() - 1).to_double()).floor().to_int()]
  }
  let mine = all.filter(t => t == seed || flat.contains(t))
  worst_distance(mine, mesh, fit.surface) <=
  most(3.0 * p90, ON_SURFACE * mesh.diagonal)
}

///|
/// The facets of the region on the plane of the flat patch, joined to the seed.
fn on_plane_of(
  seed : Int32,
  flat : Region,
  region : Region,
  mesh : Mesh,
) -> Region {
  let list = sorted(flat)
  guard mesh.fit_as(Plane, list) is Some(fit) else { return region }
  let tol = most(
    ON_SURFACE * mesh.diagonal,
    3.0 * worst_distance(list, mesh, fit.surface),
  )
  let on = region.filter(t => {
    flat.contains(t) || worst_distance([t], mesh, fit.surface) <= tol
  })
  crease_component(seed, t => on.contains(t), mesh, 181.0)
}

///|
/// The free facets on one surface with the seed, and its kind; without a kind when no surface
/// explains them.
fn fill(seed : Int32, mesh : Mesh, taken : FixedArray[Bool]) -> (Region, Kind?) {
  let ring = crease_ring(seed, mesh, SEED_RING, SEED_CREASE, Some(taken))
  let mut found = None
  for size in [SEED_RING, SEED_RING / 2] {
    let r = ring[:if ring.length() < size { ring.length() } else { size }].to_owned()
    if r.length() < 3 {
      break
    }
    if mesh.classify(r) is Some(f) {
      found = Some((f.kind(), Set::from_array(r)))
      break
    }
  }
  guard found is Some((kind, start)) else {
    return (
      connected_piece(seed, Set::from_array(ring), mesh, SEED_CREASE),
      None,
    )
  }
  let region = grow_fill(seed, kind, mesh, start, taken)
  if region.is_empty() {
    return (region, Some(kind))
  }
  // The ring may reach past a tangent edge, and tell the neighbour's kind.
  let flat = neighbourhood(seed, mesh, taken, 2147483647, FLAT_DEGREES)
  if passes_seed(seed, region, kind, mesh, flat) {
    return (region, Some(kind))
  }
  let tries : Array[(Kind, Region)] = []
  if flat.length() >= 2 && kind != Plane {
    tries.push((Plane, flat))
  }
  let near = sorted(neighbourhood(seed, mesh, taken, LOCAL_FACETS, SEED_CREASE))
  if near.length() >= 3 &&
    mesh.classify(near) is Some(f) &&
    f.kind() != kind &&
    !tries.any(one => one.0 == f.kind()) {
    let crease = crease_for(mesh, f.kind())
    tries.push(
      (f.kind(), neighbourhood(seed, mesh, taken, LOCAL_FACETS, crease)),
    )
  }
  for one in tries {
    let (k, from) = one
    let mut other = grow_fill(seed, k, mesh, from, taken)
    if k == Plane {
      other = on_plane_of(seed, flat, other, mesh)
    }
    if passes_seed(seed, other, k, mesh, flat) {
      return (other, Some(k))
    }
  }
  (region, Some(kind))
}

///|
fn grow_fill(
  seed : Int32,
  kind : Kind,
  mesh : Mesh,
  start : Region,
  taken : FixedArray[Bool],
) -> Region {
  let (region, _) = paint_from(seed, kind, mesh, Some(start), taken)
  let piece = connected_piece(seed, region, mesh, crease_for(mesh, kind))
  trim_to_surface(seed, piece, kind, mesh)
}

///|
/// A region whose middle corner is this close to its surface, as part of the diagonal, is a face
/// of an exact mesh.
const EXACT_REGION : Double = 1.0e-5

///|
/// Then facets with a corner this many times as far off aren't on it.
const OFF_SURFACE : Double = 10.0

///|
/// Leaves out the first row of facets of a tangent neighbour, which growing takes along on an
/// exact mesh.
fn trim_to_surface(
  seed : Int32,
  region : Region,
  kind : Kind,
  mesh : Mesh,
) -> Region {
  let mut region = region
  for _ in 0..<2 {
    let tris = sorted(region)
    guard mesh.fit_as(kind, tris) is Some(fit) else { break }
    let all = vertex_distances(tris, mesh, fit.surface)
    if all.is_empty() {
      break
    }
    all.sort_by(compare_numbers)
    let median = all[all.length() / 2]
    if median > EXACT_REGION * mesh.diagonal {
      break
    }
    let tol = most(OFF_SURFACE * median, ON_SURFACE * mesh.diagonal)
    let on : Region = Set::from_array(
      tris.filter(t => worst_distance([t], mesh, fit.surface) <= tol),
    )
    if on.length() == region.length() || !on.contains(seed) {
      break
    }
    region = crease_component(seed, t => on.contains(t), mesh, 181.0)
  }
  region
}

///|
/// The mesh's facets in groups, each on a surface where one was found.
fn Mesh::paint(self : Mesh) -> Array[Group] {
  let mesh = self
  let n = mesh.count
  let taken = mesh.degenerate.copy()
  let owner = FixedArray::make(n, -1)
  let fills : Array[(Array[Int32], Kind?)] = []
  for seed in seed_order(mesh) {
    if taken[seed] {
      continue
    }
    let (region, kind) = fill(seed, mesh, taken)
    let claim = sorted(region).filter(t => !taken[t])
    if claim.is_empty() {
      continue
    }
    for t in claim {
      taken[t] = true
      owner[t] = fills.length()
    }
    fills.push((claim, kind))
  }
  // An island left joins the group it shares the most gentle edges with.
  let seen = FixedArray::make(n, false)
  for s in 0..<n {
    if taken[s] || seen[s] || mesh.degenerate[s] {
      continue
    }
    let island = [s]
    seen[s] = true
    let votes : Map[Int32, Int32] = Map([])
    let mut i = 0
    while i < island.length() {
      for e in mesh.adjacency[island[i]] {
        let u = e.neighbor
        if !taken[u] && !mesh.degenerate[u] {
          if !seen[u] {
            seen[u] = true
            island.push(u)
          }
        } else if owner[u] >= 0 && e.angle < SEED_CREASE {
          votes[owner[u]] = votes.get_or_default(owner[u], 0) + 1
        }
      }
      i += 1
    }
    if island.length() > ISLAND || votes.is_empty() {
      continue
    }
    let mut best = -1
    let mut count = 0
    for id, c in votes {
      if c > count || (c == count && id < best) {
        best = id
        count = c
      }
    }
    for t in island {
      taken[t] = true
      owner[t] = best
      fills[best].0.push(t)
    }
  }
  let groups = []
  for one in fills {
    let (tris, painted) = one
    tris.sort()
    let g = Group::bare(tris)
    if final_kind(tris, mesh, painted) is Some(kind) &&
      mesh.fit_as(kind, tris) is Some(fit) {
      g.fit = Some(fit)
      g.max_deviation = worst_distance(tris, mesh, fit.surface)
    }
    groups.push(g)
  }
  drop_loose(mesh, groups)
  regrow(mesh, groups, owner)
  give_back(mesh, groups, owner)
  simplest_types(mesh, groups)
  adopt_slivers(mesh, groups, owner)
  let groups = join_neighbours(mesh, groups, owner)
  let shared = find_shared(mesh, groups)
  adopt_shared(mesh, groups, shared)
  if smooth_outlines(mesh, groups, owner) > 0 {
    simplest_types(mesh, groups)
  }
  let mut changed = split_patches(mesh, groups, owner)
  changed = repaint_patches(mesh, groups, owner) || changed
  changed = fillet_patches(mesh, groups, owner) || changed
  let chords = chord_fillets(mesh, groups, owner)
  let coaxial = coaxial_cylinders(mesh, groups, owner)
  let bends = continue_fillets(mesh, groups, owner)
  if chords || coaxial || bends {
    leave_shared(groups, shared)
    changed = true
  }
  changed = round_continuations(mesh, groups, owner) || changed
  changed = give_back_undetermined(mesh, groups, owner) || changed
  if changed {
    drop_empty(groups, shared, owner)
  }
  let (groups, _) = join_touching(mesh, groups, shared, owner)
  plausible_types(mesh, groups)
  groups
}

///|
/// Leaves out groups without facets.
fn drop_empty(
  groups : Array[Group],
  shared : Array[Shared],
  owner : FixedArray[Int32],
) -> Unit {
  let id = FixedArray::make(groups.length(), -1)
  let mut next = 0
  for old, g in groups {
    if !g.tris.is_empty() {
      id[old] = next
      next += 1
    }
  }
  renumber(groups, owner)
  for s in shared {
    s.members = s.members.map(m => id[m]).filter(m => m >= 0)
  }
}

///|
/// Leaves out members that a pass took from their shared surface, and surfaces with fewer than
/// two members then.
fn leave_shared(groups : Array[Group], shared : Array[Shared]) -> Unit {
  for s in shared {
    s.members = s.members.filter(m => groups[m].shared == Some(s.id))
    if s.members.length() < 2 {
      for m in s.members {
        groups[m].shared = None
      }
      s.members = []
    }
  }
  shared.retain(s => !s.members.is_empty())
  for i, s in shared {
    s.id = i
    for m in s.members {
      groups[m].shared = Some(i)
    }
  }
}

///|
/// On a mostly exact mesh a group further from its surface, as part of the diagonal, has none.
const LOOSE : Double = 1.0e-4

///|
fn drop_loose(mesh : Mesh, groups : Array[Group]) -> Unit {
  let mut total = 0.0
  let mut exact = 0.0
  for g in groups {
    let area = mesh.area_of(g.tris)
    total += area
    if g.is_exact(mesh.exact()) {
      exact += area
    }
  }
  if !(total > 0.0) || exact < 0.5 * total {
    return
  }
  for g in groups {
    if g.fit is Some(_) && g.max_deviation > LOOSE * mesh.diagonal {
      g.fit = None
      g.max_deviation = @double.not_a_number
    }
  }
}

///|
/// The kind of a finished group: another than painted when that holds every corner, and is told
/// by enough of them; a plane for one or two flat facets.
fn final_kind(tris : Array[Int32], mesh : Mesh, painted : Kind?) -> Kind? {
  if tris.length() < 3 {
    if painted == Some(Plane) || tris.is_empty() {
      return painted
    }
    if mesh.fit_as(Plane, tris) is Some(plane) &&
      worst_distance(tris, mesh, plane.surface) <= 5.0e-4 * mesh.diagonal {
      return Some(Plane)
    }
    return painted
  }
  guard mesh.classify(tris) is Some(c) else { return painted }
  let kind = c.kind()
  if painted is None {
    return Some(kind)
  }
  if painted == Some(kind) {
    return painted
  }
  let d = vertex_distances(tris, mesh, c.surface)
  if d.length() >= 3 * kind.freedoms() &&
    worst_distance(tris, mesh, c.surface) <= ON_SURFACE * mesh.diagonal {
    Some(kind)
  } else {
    painted
  }
}
