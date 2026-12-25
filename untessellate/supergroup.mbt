// Ported from untessellator-rs v0.4.0 (commit 5934bc11), supergroup.rs, as it is in SolidCraft's
// crates/feature-mesh-fit. MIT: see LICENSE-MIT and LICENSE-UNTESSELLATOR in this folder.
//
// Groups of facets that lie on one surface: neighbours are joined into one face, and those apart
// share the surface.

///|
/// The facets of one face.
priv struct Group {
  mut tris : Array[Int32]
  /// None where no simple surface holds it: its facets stay as they are.
  mut fit : Fit?
  /// The largest distance of a corner from the surface.
  mut max_deviation : Double
  /// The groups apart that share its surface.
  mut shared : Int32?
  /// Found as a fillet going on from the piece beside it.
  mut continued : Bool
}

///|
fn Group::kind(self : Group) -> Kind? {
  self.fit.map(f => f.kind())
}

///|
fn Group::on(mesh : Mesh, tris : Array[Int32], surface : Surface) -> Group {
  let (fit, max_deviation) = fit_on(tris, mesh, surface)
  { tris, fit: Some(fit), max_deviation, shared: None, continued: false, }
}

///|
/// A group that no surface holds.
fn Group::bare(tris : Array[Int32]) -> Group {
  {
    tris,
    fit: None,
    max_deviation: @double.not_a_number,
    shared: None,
    continued: false,
  }
}

///|
fn Group::set(
  self : Group,
  mesh : Mesh,
  tris : Array[Int32],
  surface : Surface,
) -> Unit {
  let (fit, worst) = fit_on(tris, mesh, surface)
  self.tris = tris
  self.fit = Some(fit)
  self.max_deviation = worst
}

///|
fn Mesh::area_of(self : Mesh, tris : Array[Int32]) -> Double {
  let mut sum = 0.0
  for t in tris {
    sum += self.areas[t]
  }
  sum
}

///|
/// Groups apart on one surface.
priv struct Shared {
  mut id : Int32
  surface : Surface
  /// In order.
  mut members : Array[Int32]
}

///|
/// A group lies on a surface when all its corners are within this many times its own fit's
/// distance.
const ON_FACTOR : Double = 4.0

///|
/// Two surfaces are copies about an axis when their lengths differ by at most this much of the
/// diagonal and their angles by at most half a degree.
const COPY_LENGTH : Double = 1.0e-3

///|
const COPY_ANGLE : Double = 0.008726646259971648

///|
const COPIES_MIN : Int32 = 3

///|
const COPY_AXES : Int32 = 5

///|
/// Whether all the facets face as the surface does there.
fn faces_along(tris : Array[Int32], mesh : Mesh, s : Surface) -> Bool {
  let cos = growth_limits(mesh).1
  tris.all(t => {
    mesh.degenerate[t] ||
    dot(mesh.normals[t], s.normal(mesh.centroids[t])).abs() >= cos
  })
}

///|
/// The same for a coarse mesh of a small radius: each facet may turn as far as the surface's
/// normals at its corners do from each other, up to 45 degrees.
fn faces_along_coarse(tris : Array[Int32], mesh : Mesh, s : Surface) -> Bool {
  let base = @det.acos(growth_limits(mesh).1)
  tris.all(t => {
    if mesh.degenerate[t] {
      return true
    }
    let n0 = s.normal(mesh.corner(t, 0))
    let n1 = s.normal(mesh.corner(t, 1))
    let n2 = s.normal(mesh.corner(t, 2))
    let turn = (a, b) => @det.acos(within(dot(a, b), -1.0, 1.0))
    let spread = most(most(most(0.0, turn(n0, n1)), turn(n1, n2)), turn(n2, n0))
    let tilt = least(most(base, spread), 45.0 * RADIANS)
    dot(mesh.normals[t], s.normal(mesh.centroids[t])).abs() >= @det.cos(tilt)
  })
}

///|
/// The largest distance of the facets' corners from the surface; past `limit` the first one.
fn worst_distance(
  tris : Array[Int32],
  mesh : Mesh,
  s : Surface,
  limit~ : Double = @double.infinity,
) -> Double {
  let mut worst = 0.0
  for t in tris {
    for k in 0..<3 {
      worst = most(worst, s.distance(mesh.corner(t, k)).abs())
      if worst > limit {
        return worst
      }
    }
  }
  worst
}

///|
/// Whether every corner is within `tol` of the surface and every facet faces along it.
fn holds(tris : Array[Int32], mesh : Mesh, s : Surface, tol : Double) -> Bool {
  worst_distance(tris, mesh, s, limit=tol) <= tol && faces_along(tris, mesh, s)
}

///|
/// How far from a surface a group may be whose own fit is off by `own`.
fn on_tolerance(own : Double, mesh : Mesh) -> Double {
  let own = if @values.is_finite(own) { own } else { 0.0 }
  let tol = most(ON_FACTOR * own, mesh.exact())
  let on = mesh.on_rel * mesh.diagonal
  let doubt = doubt_rel(mesh.on_rel) * mesh.diagonal
  if own <= on {
    least(tol, on)
  } else if own <= doubt {
    least(tol, doubt)
  } else {
    tol
  }
}

///|
/// A surface as it is about an axis: what stays the same when it is turned about it.
priv struct Placed {
  kind : Kind
  shape : Array[Double]
  z : Double
  r : Double
  /// Its direction along the axis, out from it and round it, and whether the other way is the
  /// same.
  dir : (Vec3, Bool)?
}

///|
fn Placed::of(s : Surface, p : Vec3, a : Vec3, len : Double) -> Placed? {
  let (q, d, flip, shape) : (Vec3, Vec3?, Bool, Array[Double]) = match s {
    Plane(origin~, normal~) =>
      (p - normal.scale(dot(p - origin, normal)), Some(normal), true, [])
    Cylinder(axis~, point~, radius~) => {
      let b = dot(axis, a)
      let w = point - p
      // The point of its axis nearest the other one.
      let t = if 1.0 - b * b < 1.0e-12 {
        -dot(w, axis)
      } else {
        (b * dot(a, w) - dot(axis, w)) / (1.0 - b * b)
      }
      (point + axis.scale(t), Some(axis), true, [radius])
    }
    Cone(axis~, apex~, half_angle~) => (apex, Some(axis), false, [half_angle])
    Sphere(center~, radius~) => (center, None, false, [radius])
    Torus(axis~, center~, major~, minor~) =>
      (center, Some(axis), true, [major, minor])
  }
  let w = q - p
  let z = dot(w, a)
  let rv = w - a.scale(z)
  let r = norm(rv)
  let out = if r > len {
    rv.scale(1.0 / r)
  } else {
    guard d is Some(d) else { return None }
    let across = d - a.scale(dot(d, a))
    // The same all round the axis.
    if norm(across) < @det.sin(COPY_ANGLE) {
      return None
    }
    normalize(across)
  }
  let round = cross(a, out)
  Some({
    kind: s.kind(),
    shape,
    z,
    r: if r > len {
      r
    } else {
      0.0
    },
    dir: d.map(d => (vec3(dot(d, a), dot(d, out), dot(d, round)), flip)),
  })
}

///|
fn Placed::same(self : Placed, other : Placed, len : Double) -> Bool {
  if self.kind != other.kind ||
    (self.z - other.z).abs() > len ||
    (self.r - other.r).abs() > len {
    return false
  }
  let tol = if self.kind == Cone { COPY_ANGLE } else { len }
  for i, x in self.shape {
    if (x - other.shape[i]).abs() > tol {
      return false
    }
  }
  match (self.dir, other.dir) {
    (None, None) => true
    (Some((u, flip)), Some((v, _))) => {
      let close = (v : Vec3) => {
        (u.x - v.x).abs() <= COPY_ANGLE &&
        (u.y - v.y).abs() <= COPY_ANGLE &&
        (u.z - v.z).abs() <= COPY_ANGLE
      }
      close(v) || (flip && close(-v))
    }
    _ => false
  }
}

///|
/// The axes that most of the cylinders, cones and tori share, by area.
fn copy_axes(
  groups : Array[Group],
  mesh : Mesh,
  len : Double,
) -> Array[(Vec3, Vec3)] {
  let cos = @det.cos(COPY_ANGLE)
  let lines : Array[(Vec3, Vec3)] = []
  let areas : Array[Double] = []
  for g in groups {
    guard g.fit is Some(fit) else { continue }
    let (axis, point) = match fit.surface {
      Cylinder(axis~, point~, ..) => (axis, point)
      Cone(axis~, apex~, ..) => (axis, apex)
      Torus(axis~, center~, ..) => (axis, center)
      _ => continue
    }
    let area = mesh.area_of(g.tris)
    let found = lines.search_by(line => {
      let (a, p) = line
      dot(a, axis).abs() >= cos && norm(radial(point, p, a)) <= len
    })
    match found {
      Some(i) => areas[i] += area
      None => {
        lines.push((normalize(axis), point))
        areas.push(area)
      }
    }
  }
  let order = Array::makei(lines.length(), i => i)
  order.sort_by((i, j) => {
    let by_area = compare_numbers(areas[j], areas[i])
    if by_area != 0 {
      by_area
    } else {
      i.compare(j)
    }
  })
  let out = []
  for i in order {
    if out.length() < COPY_AXES {
      out.push(lines[i])
    }
  }
  out
}

///|
/// Sets of groups whose surfaces are copies of each other about one of the axes.
fn copy_sets(groups : Array[Group], mesh : Mesh) -> Array[Array[Int32]] {
  let len = COPY_LENGTH * mesh.diagonal
  let sets = []
  for line in copy_axes(groups, mesh, len) {
    let (a, p) = line
    let placed = groups.map(g => {
      match g.fit {
        Some(f) => Placed::of(f.surface, p, a, len)
        None => None
      }
    })
    let taken = FixedArray::make(groups.length(), false)
    for i in 0..<groups.length() {
      guard placed[i] is Some(x) && !taken[i] else { continue }
      let copies = []
      for j in i..<groups.length() {
        if !taken[j] && placed[j] is Some(y) && x.same(y, len) {
          copies.push(j)
        }
      }
      if copies.length() >= COPIES_MIN {
        for j in copies {
          taken[j] = true
        }
        sets.push(copies)
      }
    }
  }
  sets
}

///|
let all_kinds : FixedArray[Kind] = [Plane, Cylinder, Cone, Sphere, Torus]

///|
/// The surfaces that groups may share: each one's own, and those of copies about an axis taken
/// together.
fn candidates(mesh : Mesh, groups : Array[Group]) -> Array[Surface] {
  let out = []
  for g in groups {
    if g.fit is Some(f) {
      out.push(f.surface)
    }
  }
  for set in copy_sets(groups, mesh) {
    let tris = facets_of(set.map(g => groups[g]))
    let mut own = 0.0
    for g in set {
      own = most(own, groups[g].max_deviation)
    }
    let tol = on_tolerance(own, mesh)
    for kind in all_kinds {
      if mesh.fit_as(kind, tris) is Some(f) && holds(tris, mesh, f.surface, tol) {
        out.push(f.surface)
        break
      }
    }
  }
  out
}

///|
/// A group of this many facets is too small to tell its surface by itself, and is fitted with as
/// many as the second number of its neighbour's.
const SLIVER_FACETS : Int32 = 4

///|
const SLIVER_REACH : Int32 = 64

///|
/// The surfaces of small groups taken together with a curved neighbour whose own surface they
/// are off, where that holds both.
fn sliver_candidates(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
  touching : Array[(Int32, Int32)],
) -> Array[Surface] {
  let tol = mesh.exact()
  let out = []
  let try_pair = (a : Int32, b : Int32) => {
    let small = groups[a].tris
    guard small.length() <= SLIVER_FACETS &&
      groups[a].kind() is Some(ka) &&
      groups[b].fit is Some(fb) &&
      fb.kind() != Plane &&
      ka.rank() > fb.kind().rank() &&
      worst_distance(small, mesh, fb.surface, limit=tol) > tol else {
      return
    }
    let near = small.copy()
    let seen : Region = Set::from_array(small)
    let mut k = 0
    while k < near.length() && near.length() < small.length() + SLIVER_REACH {
      for e in mesh.adjacency[near[k]] {
        if owner[e.neighbor] == b && seen.insert_and_check(e.neighbor) {
          near.push(e.neighbor)
        }
      }
      k += 1
    }
    if mesh.fit_as(ka, near) is Some(f) &&
      worst_distance(small, mesh, f.surface, limit=tol) <= tol &&
      worst_distance(groups[b].tris, mesh, f.surface, limit=tol) <= tol {
      out.push(f.surface)
    }
  }
  for pair in touching {
    try_pair(pair.0, pair.1)
    try_pair(pair.1, pair.0)
  }
  out
}

///|
/// Whether a group lies on a surface, as closely as on its own. One that is likely on a wrong
/// surface must lie on this one exactly.
fn lies_on(g : Group, s : Surface, mesh : Mesh) -> Bool {
  let exact = mesh.exact()
  let tol = if g.max_deviation > doubt_rel(mesh.on_rel) * mesh.diagonal {
    exact
  } else {
    on_tolerance(g.max_deviation, mesh)
  }
  !g.tris.is_empty() &&
  worst_distance(g.tris, mesh, s, limit=tol) <= tol &&
  (
    faces_along(g.tris, mesh, s) ||
    (
      (
        g.kind() == Some(s.kind()) ||
        worst_distance(g.tris, mesh, s, limit=exact) <= exact
      ) &&
      faces_along_coarse(g.tris, mesh, s)
    )
  )
}

///|
/// The groups that lie on each candidate.
fn holdings(
  mesh : Mesh,
  groups : Array[Group],
  candidates : Array[Surface],
) -> Array[Array[Int32]] {
  candidates.map(s => {
    let held = []
    for i, g in groups {
      if lies_on(g, s, mesh) {
        held.push(i)
      }
    }
    held
  })
}

///|
/// The groups apart that share a surface: the surface that holds most of the area first.
fn find_shared(mesh : Mesh, groups : Array[Group]) -> Array[Shared] {
  let candidates = candidates(mesh, groups)
  let held = holdings(mesh, groups, candidates)
  let area = groups.map(g => mesh.area_of(g.tris))
  let free = FixedArray::make(groups.length(), true)
  let used = FixedArray::make(candidates.length(), false)
  let out : Array[Shared] = []
  for ;; {
    let mut best = -1
    let mut most_area = 0.0
    for c, list in held {
      if used[c] {
        continue
      }
      let mut n = 0
      let mut a = 0.0
      for g in list {
        if free[g] {
          n += 1
          a += area[g]
        }
      }
      if n >= 2 && (best < 0 || a > most_area) {
        best = c
        most_area = a
      }
    }
    if best < 0 {
      break
    }
    let mut members = held[best].filter(g => free[g])
    let first = candidates[best]
    // The surface of all members together, where it holds them as well as the candidate.
    let settle = (members : Array[Int32]) => {
      let tris = facets_of(members.map(g => groups[g]))
      let d0 = worst_distance(tris, mesh, first)
      if mesh.fit_as(first.kind(), tris) is Some(f) &&
        worst_distance(tris, mesh, f.surface) <= d0 &&
        members.all(g => {
          let tol = on_tolerance(groups[g].max_deviation, mesh)
          worst_distance(groups[g].tris, mesh, f.surface, limit=tol) <= tol
        }) &&
        faces_along_coarse(tris, mesh, f.surface) {
        f.surface
      } else {
        first
      }
    }
    let mut surface = settle(members)
    // Members on the surface aren't taken together with doubtful ones: those like the largest
    // stay.
    let on = (g : Int32) => {
      worst_distance(groups[g].tris, mesh, surface) <= mesh.exact()
    }
    let mut lead = members[0]
    for g in members {
      if area[g] > area[lead] {
        lead = g
      }
    }
    let lead_on = on(lead)
    if members.any(g => on(g) != lead_on) {
      members = members.filter(g => on(g) == lead_on)
      if members.length() < 2 {
        used[best] = true
        continue
      }
      surface = settle(members)
    }
    for g in members {
      free[g] = false
    }
    out.push({ id: 0, surface, members, })
  }
  out.sort_by_key(s => s.members[0])
  for id, s in out {
    s.id = id
  }
  out
}

///|
/// Joins neighbours that one surface holds, as a face that painting split. Doubtful groups join
/// only doubtful ones. The groups are numbered again.
fn join_neighbours(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
) -> Array[Group] {
  let n = groups.length()
  // The steepest edge between each two groups that touch.
  let steepest : Map[(Int32, Int32), Double] = Map([])
  for a, g in groups {
    for t in g.tris {
      for e in mesh.adjacency[t] {
        let o = owner[e.neighbor]
        if o >= 0 && o != a {
          let key = if a < o { (a, o) } else { (o, a) }
          let so_far = steepest.get(key).unwrap_or(0.0)
          steepest[key] = most(so_far, e.angle)
        }
      }
    }
  }
  if steepest.is_empty() {
    return groups
  }
  let touching = steepest.keys().to_array()
  touching.sort()
  let area = groups.map(g => mesh.area_of(g.tris))
  let candidates = candidates(mesh, groups)
  for s in sliver_candidates(mesh, groups, owner, touching) {
    candidates.push(s)
  }
  let held = holdings(mesh, groups, candidates)
  // On its surface, doubtful, or likely wrong.
  let class_of = (g : Int32, s : Surface) => {
    let d = worst_distance(groups[g].tris, mesh, s) / mesh.diagonal
    if d <= mesh.on_rel {
      0
    } else if d <= doubt_rel(mesh.on_rel) {
      1
    } else {
      2
    }
  }
  let adjacent : FixedArray[Array[(Int32, Double)]] = FixedArray::makei(n, _ => {
    []
  })
  for pair in touching {
    adjacent[pair.0].push((pair.1, steepest[pair]))
  }
  let free = FixedArray::make(n, true)
  let bufs = PieceBufs::new(n)
  let classes : Map[(Int32, Int32), Int32] = Map([])
  let pieces = (c : Int32) => {
    let members = held[c].filter(g => free[g])
    if members.length() < 2 {
      return []
    }
    let crease = crease_for(mesh, candidates[c].kind())
    touching_pieces(
      members,
      adjacent,
      crease,
      g => {
        match classes.get((c, g)) {
          Some(x) => x
          None => {
            let x = class_of(g, candidates[c])
            classes[(c, g)] = x
            x
          }
        }
      },
      bufs,
    )
  }
  let joins : Array[(Array[Int32], Surface)] = []
  for ;; {
    let mut best : (Int32, Array[Array[Int32]])? = None
    let mut most_area = 0.0
    for c in 0..<candidates.length() {
      let p = pieces(c)
      let mut a = 0.0
      for piece in p {
        for g in piece {
          a += area[g]
        }
      }
      if a > most_area {
        most_area = a
        best = Some((c, p))
      }
    }
    guard best is Some((c, p)) else { break }
    for piece in p {
      for g in piece {
        free[g] = false
      }
      joins.push((piece, candidates[c]))
    }
  }
  if joins.is_empty() {
    return groups
  }
  let join_of = FixedArray::make(n, -1)
  for j, join in joins {
    for g in join.0 {
      join_of[g] = j
    }
  }
  let out = []
  for r, group in groups {
    if join_of[r] >= 0 {
      let (piece, candidate) = joins[join_of[r]]
      if piece[0] != r {
        continue
      }
      let members = piece.map(m => groups[m])
      let tris = facets_of(members)
      tris.sort()
      // Its own fit where that is no further off.
      let d0 = worst_distance(tris, mesh, candidate)
      let surface = if mesh.fit_as(candidate.kind(), tris) is Some(f) &&
        worst_distance(tris, mesh, f.surface, limit=d0) <= d0 &&
        members.all(m => lies_on(m, f.surface, mesh)) {
        f.surface
      } else {
        candidate
      }
      out.push(Group::on(mesh, tris, surface))
    } else {
      out.push(group)
    }
  }
  renumber(out, owner)
  out
}

///|
/// Joins groups that share a surface and came to touch each other. The groups, and the shared
/// surfaces left, are numbered again.
fn join_touching(
  mesh : Mesh,
  groups : Array[Group],
  shared : Array[Shared],
  owner : FixedArray[Int32],
) -> (Array[Group], Array[Shared]) {
  let rep = FixedArray::makei(groups.length(), i => i)
  for t in 0..<mesh.count {
    for e in mesh.adjacency[t] {
      let a = owner[t]
      let b = owner[e.neighbor]
      if a < 0 || b < 0 || a == b {
        continue
      }
      if groups[a].shared is Some(x) && groups[b].shared is Some(y) && x == y {
        unite(rep, a, b)
      }
    }
  }
  let roots = Array::makei(groups.length(), g => root(rep, g))
  if roots.mapi((g, r) => g == r).all(x => x) {
    return (groups, shared)
  }
  let took : Region = Set([])
  for g, r in roots {
    if g != r {
      for t in groups[g].tris {
        groups[r].tris.push(t)
      }
      groups[g].tris = []
      took.insert(r)
    }
  }
  for r in took {
    let g = groups[r]
    guard g.shared is Some(s) && shared.get(s) is Some(on) else { continue }
    g.tris.sort()
    g.set(mesh, g.tris, on.surface)
  }
  let id = FixedArray::make(groups.length(), -1)
  let out = []
  for i, g in groups {
    if roots[i] == i {
      id[i] = out.length()
      out.push(g)
    }
  }
  for i, g in out {
    g.shared = None
    for t in g.tris {
      owner[t] = i
    }
  }
  let left : Array[Shared] = []
  for s in shared {
    let members = Set::from_array(s.members.map(g => id[roots[g]])).to_array()
    if members.length() < 2 {
      continue
    }
    members.sort()
    s.members = members
    s.id = left.length()
    for g in members {
      out[g].shared = Some(s.id)
    }
    left.push(s)
  }
  (out, left)
}

///|
/// A surface as the fit of facets, and the largest distance of their corners.
fn fit_on(tris : Array[Int32], mesh : Mesh, surface : Surface) -> (Fit, Double) {
  let d = vertex_distances(tris, mesh, surface)
  let mut worst = 0.0
  let mut squares = 0.0
  for x in d {
    worst = most(worst, x)
    squares += x * x
  }
  let count = if d.is_empty() { 1 } else { d.length() }
  let residual = (squares / count.to_double()).sqrt()
  (
    { ..Fit::new(surface, residual), rel_residual: residual / mesh.diagonal, },
    worst,
  )
}

///|
/// The groups that share a surface take it as their own.
fn adopt_shared(
  mesh : Mesh,
  groups : Array[Group],
  shared : Array[Shared],
) -> Unit {
  for s in shared {
    for m in s.members {
      let g = groups[m]
      g.shared = Some(s.id)
      g.set(mesh, g.tris, s.surface)
    }
  }
}

///|
/// The distance of each of the facets' corners from the surface.
fn vertex_distances(
  tris : Array[Int32],
  mesh : Mesh,
  s : Surface,
) -> Array[Double] {
  mesh.vertex_values(tris, q => s.distance(q).abs())
}

///|
/// The groups that aren't empty, numbered in order.
fn renumber(groups : Array[Group], owner : FixedArray[Int32]) -> Unit {
  groups.retain(g => !g.tris.is_empty())
  for id, g in groups {
    for t in g.tris {
      owner[t] = id
    }
  }
}

///|
fn root(parent : FixedArray[Int32], i : Int32) -> Int32 {
  let mut r = i
  while parent[r] != r {
    r = parent[r]
  }
  let mut j = i
  while parent[j] != r {
    let next = parent[j]
    parent[j] = r
    j = next
  }
  r
}

///|
/// The lower root stays.
fn unite(parent : FixedArray[Int32], a : Int32, b : Int32) -> Unit {
  let ra = root(parent, a)
  let rb = root(parent, b)
  if ra < rb {
    parent[rb] = ra
  } else {
    parent[ra] = rb
  }
}

///|
/// Kept from one call of `touching_pieces` to the next: a root for each group, and what is
/// known of the members; -1 for a group that is none.
priv struct PieceBufs {
  rep : FixedArray[Int32]
  class_of : FixedArray[Int32]
}

///|
fn PieceBufs::new(n : Int32) -> PieceBufs {
  { rep: FixedArray::makei(n, i => i), class_of: FixedArray::make(n, -1), }
}

///|
/// The pieces, of two groups or more, of `members` that touch across edges below `crease` and
/// have the same class. `adjacent` has each group's later neighbours with the steepest edge.
fn touching_pieces(
  members : Array[Int32],
  adjacent : FixedArray[Array[(Int32, Double)]],
  crease : Double,
  class_of : (Int32) -> Int32,
  bufs : PieceBufs,
) -> Array[Array[Int32]] {
  for g in members {
    bufs.rep[g] = g
    bufs.class_of[g] = class_of(g)
  }
  for a in members {
    for next in adjacent[a] {
      let (b, angle) = next
      if angle < crease && bufs.class_of[b] == bufs.class_of[a] {
        unite(bufs.rep, a, b)
      }
    }
  }
  // Roots are the lowest of their pieces, so these come in order.
  let by_root : Map[Int32, Array[Int32]] = Map([])
  for g in members {
    let r = root(bufs.rep, g)
    match by_root.get(r) {
      Some(list) => list.push(g)
      None => by_root[r] = [g]
    }
    bufs.class_of[g] = -1
  }
  by_root.values().filter(p => p.length() >= 2).to_array()
}

///|
/// The facets of all the groups, one group's after the other's.
fn facets_of(groups : Array[Group]) -> Array[Int32] {
  let tris = []
  for g in groups {
    for t in g.tris {
      tris.push(t)
    }
  }
  tris
}
