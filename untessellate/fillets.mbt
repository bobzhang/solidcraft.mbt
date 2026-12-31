// Ported from untessellator-rs v0.4.0 (commit 5934bc11), refine.rs, as it is in SolidCraft's
// crates/feature-mesh-fit. MIT: see LICENSE-MIT and LICENSE-UNTESSELLATOR in this folder.
//
// Fillets and small rounds that a coarse mesh has only a few chords of. Their own facets don't
// tell the surface, but the faces beside them do.

///|
/// Faces turned from each other by less, a degree, are joined by no fillet.
const FILLET_ANGLE : Double = 0.017453292519943295

///|
/// How far a fillet's facet may tilt from its axis: 15 degrees.
const FILLET_TILT : Double = 0.2617993877991494

///|
const FILLET_STRIPS : Int32 = 64

///|
/// The cosine of 45 degrees.
const HALF_WAY : Double = 0.7071067811865476

///|
/// The sum of the facets' normals by area.
fn facing(mesh : Mesh, tris : Array[Int32]) -> Vec3 {
  let mut sum = vec3_zero
  for t in tris {
    sum = sum + mesh.normals[t].scale(mesh.areas[t])
  }
  sum
}

///|
/// A plane as a point and the normal that its facets have.
fn plane_of(mesh : Mesh, s : Surface?, tris : Array[Int32]) -> (Vec3, Vec3)? {
  guard s is Some(Plane(origin~, normal~)) else { return None }
  Some(
    (
      origin,
      if dot(normal, facing(mesh, tris)) < 0.0 {
        -normal
      } else {
        normal
      },
    ),
  )
}

///|
/// The points of the facets, each once and in order.
fn points_of(mesh : Mesh, tris : Array[Int32]) -> Array[Vec3] {
  let points = mesh.vertex_values(tris, q => q)
  points.sort_by((a, b) => {
    let by_x = compare_numbers(a.x, b.x)
    if by_x != 0 {
      return by_x
    }
    let by_y = compare_numbers(a.y, b.y)
    if by_y != 0 {
      return by_y
    }
    compare_numbers(a.z, b.z)
  })
  points
}

///|
fn angle_between(a : Vec3, b : Vec3) -> Double {
  @det.acos(within(dot(a, b), -1.0, 1.0))
}

///|
/// The pairs of planes a fillet may join, those turned from each other the most first.
fn fillet_pairs(normals : Array[Vec3]) -> Array[(Double, Int32, Int32)] {
  let pairs = []
  for a in 0..<normals.length() {
    for b in (a + 1)..<normals.length() {
      let angle = angle_between(normals[a], normals[b])
      if angle > FILLET_ANGLE && angle < PI - FILLET_ANGLE {
        pairs.push((angle, a, b))
      }
    }
  }
  pairs.sort_by((x, y) => {
    let by_angle = compare_numbers(y.0, x.0)
    if by_angle != 0 {
      by_angle
    } else if x.1 != y.1 {
      x.1.compare(y.1)
    } else {
      x.2.compare(y.2)
    }
  })
  pairs
}

///|
/// Groups without a surface are split into flat strips and the fillets between them or the planes
/// beside them.
fn fillet_patches(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
) -> Bool {
  let tol = mesh.exact()
  let mut any = false
  for gi in 0..<groups.length() {
    let g = groups[gi]
    if g.fit is Some(_) || g.shared is Some(_) || g.tris.length() < 4 {
      continue
    }
    guard fillet_pieces(mesh, groups, owner, gi, tol) is Some(pieces) else {
      continue
    }
    for k, piece in pieces {
      let id = if k == 0 { gi } else { groups.length() }
      for t in piece.0 {
        owner[t] = id
      }
      let made = Group::on(mesh, piece.0, piece.1)
      if k == 0 {
        groups[gi] = made
      } else {
        groups.push(made)
      }
    }
    any = true
  }
  any
}

///|
/// The fillets and flat strips of a group; none when it has no fillet.
fn fillet_pieces(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
  gi : Int32,
  tol : Double,
) -> Array[(Array[Int32], Surface)]? {
  let tris = groups[gi].tris
  let strip_of : Map[Int32, Int32] = Map([])
  let strips : Array[Array[Int32]] = []
  let same = @det.cos(0.1 * RADIANS)
  for t in tris {
    if strip_of.contains(t) || mesh.degenerate[t] {
      continue
    }
    let id = strips.length()
    let strip = [t]
    strip_of[t] = id
    let mut i = 0
    while i < strip.length() {
      for e in mesh.adjacency[strip[i]] {
        let n = e.neighbor
        if owner[n] == gi &&
          !mesh.degenerate[n] &&
          !strip_of.contains(n) &&
          dot(mesh.normals[n], mesh.normals[t]) >= same {
          strip_of[n] = id
          strip.push(n)
        }
      }
      i += 1
    }
    strips.push(strip)
    if strips.length() > FILLET_STRIPS {
      return None
    }
  }
  if strips.length() < 2 {
    return None
  }
  let planes : Array[(Vec3, Vec3)] = []
  for strip in strips {
    guard mesh.fit_as(Plane, strip) is Some(f) &&
      worst_distance(strip, mesh, f.surface, limit=tol) <= tol &&
      plane_of(mesh, Some(f.surface), strip) is Some(plane) else {
      return None
    }
    planes.push(plane)
  }
  let on_plane = (k : Int32) => {
    Surface::Plane(origin=planes[k].0, normal=planes[k].1)
  }
  // A facet without an area goes with a strip beside it.
  for t in tris {
    if strip_of.contains(t) {
      continue
    }
    let mut k = -1
    for e in mesh.adjacency[t] {
      if strip_of.get(e.neighbor) is Some(beside) &&
        worst_distance([t], mesh, on_plane(beside), limit=tol) <= tol {
        k = beside
        break
      }
    }
    if k < 0 {
      return None
    }
    strip_of[t] = k
    strips[k].push(t)
  }
  // The faces a fillet may join: first the strips, then the planes beside the group.
  let walls = planes.copy()
  let beside = []
  for h in next_to(mesh, owner, tris, gi) {
    let g = groups[h]
    if g.is_exact(tol) && plane_of(mesh, g.surface(), g.tris) is Some(plane) {
      walls.push(plane)
      beside.push(h)
    }
  }
  let touches = (t : Int32, wall : Int32) => {
    mesh.adjacency[t].any(e => {
      if wall < strips.length() {
        strip_of.get(e.neighbor) == Some(wall)
      } else {
        owner[e.neighbor] == beside[wall - strips.length()]
      }
    })
  }
  let taken = FixedArray::make(strips.length(), false)
  let is_taken = (wall : Int32) => wall < strips.length() && taken[wall]
  let pieces : Array[(Array[Int32], Surface)] = []
  for pair in fillet_pairs(walls.map(w => w.1)) {
    let (angle, a, b) = pair
    if is_taken(a) || is_taken(b) {
      continue
    }
    let na = walls[a].1
    let nb = walls[b].1
    let axis = normalize(cross(na, nb))
    let between = (n : Vec3) => {
      let p = n - axis.scale(dot(n, axis))
      let l = norm(p)
      if l <= 0.0 || dot(n, axis).abs() > @det.sin(FILLET_TILT) {
        return false
      }
      faces_between(p.scale(1.0 / l), na, nb, angle)
    }
    let suits = []
    for k, strip in strips {
      if !taken[k] &&
        a != k &&
        b != k &&
        strip.all(t => between(mesh.normals[t])) {
        suits.push(k)
      }
    }
    let seen : Region = Set([])
    for first in suits {
      if !seen.insert_and_check(first) {
        continue
      }
      let set = [first]
      let mut i = 0
      while i < set.length() {
        for t in strips[set[i]] {
          for e in mesh.adjacency[t] {
            if strip_of.get(e.neighbor) is Some(k) &&
              suits.contains(k) &&
              seen.insert_and_check(k) {
              set.push(k)
            }
          }
        }
        i += 1
      }
      let facets = []
      for k in set {
        for t in strips[k] {
          facets.push(t)
        }
      }
      guard facets.any(t => touches(t, a)) &&
        facets.any(t => touches(t, b)) &&
        tangent_cylinder(mesh, facets, walls[a], walls[b], axis, tol) is Some(s) else {
        continue
      }
      for k in set {
        taken[k] = true
      }
      facets.sort()
      pieces.push((facets, s))
    }
  }
  if pieces.is_empty() {
    return None
  }
  for k, strip in strips {
    if !taken[k] {
      strip.sort()
      pieces.push((strip, on_plane(k)))
    }
  }
  Some(pieces)
}

///|
/// Whether a unit normal lies between the normals of two faces that are `angle` apart.
fn faces_between(n : Vec3, na : Vec3, nb : Vec3, angle : Double) -> Bool {
  let x = angle_between(na, n)
  let y = angle_between(n, nb)
  x > FILLET_ANGLE / 2.0 &&
  y > FILLET_ANGLE / 2.0 &&
  x + y <= angle + FILLET_ANGLE / 2.0
}

///|
/// The cylinder along `axis` that touches both planes and has all corners of the facets on it,
/// some of them off both planes. Its centre is as far from both, so that each corner gives a
/// radius.
fn tangent_cylinder(
  mesh : Mesh,
  facets : Array[Int32],
  a : (Vec3, Vec3),
  b : (Vec3, Vec3),
  axis : Vec3,
  tol : Double,
) -> Surface? {
  let (oa, na) = a
  let (ob, nb) = b
  let c = dot(na, nb)
  let den = dot(na, cross(nb, axis))
  if den.abs() < 1.0e-12 {
    return None
  }
  let p0 = (cross(nb, axis).scale(dot(na, oa)) +
  cross(axis, na).scale(dot(nb, ob))).scale(1.0 / den)
  let points = points_of(mesh, facets)
  if !points.any(v => dot(v - oa, na).abs() > tol && dot(v - ob, nb).abs() > tol) {
    return None
  }
  let across = points.map(v => radial(v, p0, axis))
  let qa = (1.0 - c) / (1.0 + c)
  let step = if points.length() / 32 > 1 { points.length() / 32 } else { 1 }
  let mut best : Surface? = None
  let mut best_worst = @double.infinity
  for sign in [-1.0, 1.0] {
    let w = (na + nb).scale(sign / (1.0 + c))
    let mut i = 0
    while i < across.length() {
      let d = across[i]
      i += step
      let bw = dot(d, w)
      let dd = dot(d, d)
      let disc = bw * bw - qa * dd
      if disc < 0.0 {
        continue
      }
      for r in [(bw - disc.sqrt()) / qa, (bw + disc.sqrt()) / qa] {
        if !(@values.is_finite(r) && r > tol) {
          continue
        }
        let mut worst = 0.0
        for v in across {
          worst = most(worst, (norm(v - w.scale(r)) - r).abs())
        }
        if worst <= tol && worst < best_worst {
          best_worst = worst
          best = Some(Cylinder(axis~, point=p0 + w.scale(r), radius=r))
        }
      }
    }
  }
  best
}

///|
/// Groups of this many facets beside a chord may be an end of its fillet, and so many of them.
const CHORD_END : Int32 = 6

///|
const CHORD_GROUPS : Int32 = 8

///|
/// A fillet meshed as one flat strip along it, whose arc shows only at its ends: the cylinder
/// that touches both faces beside the strip and holds it with one of the ends.
fn chord_fillets(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
) -> Bool {
  let tol = mesh.exact()
  let same = @det.cos(0.1 * RADIANS)
  let wall = (g : Group) => {
    if g.max_deviation <= tol {
      plane_of(mesh, g.surface(), g.tris)
    } else {
      None
    }
  }
  let mut any = false
  for si, g in groups {
    guard g.tris.length() > CHORD_END && wall(g) is Some((_, sn)) else {
      continue
    }
    let t0 = g.tris[0]
    if g.tris.any(t => {
        !mesh.degenerate[t] && dot(mesh.normals[t], mesh.normals[t0]) < same
      }) {
      continue
    }
    let small = h => {
      h != si &&
      !groups[h].tris.is_empty() &&
      groups[h].tris.length() <= CHORD_END
    }
    let beside = next_to(mesh, owner, g.tris, si)
    let ends = beside.filter(small)
    if ends.is_empty() {
      continue
    }
    let mut i = 0
    while i < ends.length() && ends.length() <= CHORD_GROUPS {
      for h in next_to(mesh, owner, groups[ends[i]].tris, ends[i]) {
        if small(h) && !ends.contains(h) {
          ends.push(h)
        }
      }
      i += 1
    }
    if ends.length() > CHORD_GROUPS {
      continue
    }
    let walls = beside
      .filter(h => !ends.contains(h))
      .filter_map(h => wall(groups[h]))
    let mut fillet : Surface? = None
    for pair in fillet_pairs(walls.map(w => w.1)) {
      let (angle, a, b) = pair
      let na = walls[a].1
      let nb = walls[b].1
      let axis = normalize(cross(na, nb))
      if dot(sn, axis).abs() > @det.sin(FILLET_TILT) ||
        !faces_between(sn, na, nb, angle) {
        continue
      }
      for h in ends {
        let facets = [..g.tris, ..groups[h].tris]
        fillet = tangent_cylinder(mesh, facets, walls[a], walls[b], axis, tol)
        if fillet is Some(_) {
          break
        }
      }
      if fillet is Some(_) {
        break
      }
    }
    guard fillet is Some(s) else { continue }
    // The ends' facets on it, reached from the strip.
    let tris = g.tris.copy()
    let stack = g.tris.copy()
    let seen : Region = Set::from_array(stack)
    while stack.pop() is Some(t) {
      for e in mesh.adjacency[t] {
        let u = e.neighbor
        if owner[u] < 0 || !ends.contains(owner[u]) || !seen.insert_and_check(u) {
          continue
        }
        if on_cylinder(mesh, [t0, u], s, tol) {
          tris.push(u)
          stack.push(u)
        }
      }
    }
    tris.sort()
    for h in ends {
      let end = groups[h]
      let rest = end.tris.filter(t => tris.binary_search(t) is Err(_))
      if rest.length() == end.tris.length() {
        continue
      }
      if rest.is_empty() {
        end.shared = None
        end.tris = rest
      } else if end.surface() is Some(s) {
        end.set(mesh, rest, s)
      } else {
        end.tris = rest
      }
    }
    for t in tris {
      owner[t] = si
    }
    g.set(mesh, tris, s)
    g.shared = None
    any = true
  }
  any
}

///|
/// An exact group may be a piece of a coarse cylinder with at most this many facets.
const COAXIAL_FACETS : Int32 = 8

///|
/// The cosine of a degree: directions closer than this are one.
const ONE_DIRECTION : Double = 0.9998476951563913

///|
/// A small hole of a few uneven chords, on the axis of a cylinder that was found: groups whose
/// corners are all as far from it become one cylinder when their corners lie in three directions.
fn coaxial_cylinders(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
) -> Bool {
  let tol = mesh.exact()
  let same_axis = (a : Vec3, p : Vec3, axis : Vec3, point : Vec3) => {
    dot(a, axis).abs() >= 1.0 - 1.0e-9 && norm(radial(point, p, a)) <= tol
  }
  let axes : Array[(Vec3, Vec3)] = []
  for g in groups {
    if g.surface() is Some(Cylinder(axis~, point~, ..)) &&
      !(g.max_deviation > tol) &&
      !g.tris.is_empty() &&
      !axes.any(line => same_axis(line.0, line.1, axis, point)) {
      axes.push((axis, point))
    }
  }
  let mut any = false
  for line in axes {
    let (axis, point) = line
    // The least and the largest distance from the axis.
    let distances = (tris : Array[Int32]) => {
      let mut lo = @double.infinity
      let mut hi = 0.0
      for t in tris {
        for k in 0..<3 {
          let r = norm(radial(mesh.corner(t, k), point, axis))
          lo = least(lo, r)
          hi = most(hi, r)
        }
      }
      (lo, hi)
    }
    let radius : Map[Int32, Double] = Map([])
    for h, g in groups {
      let exact = g.is_exact(tol)
      if g.tris.is_empty() || (exact && g.tris.length() > COAXIAL_FACETS) {
        continue
      }
      if exact &&
        g.surface() is Some(Cylinder(axis=a, point=p, ..)) &&
        dot(a, axis).abs() >= 1.0 - 1.0e-9 &&
        norm(radial(p, point, axis)) <= tol {
        continue
      }
      let (lo, hi) = distances(g.tris)
      if hi - lo <= tol && lo > tol {
        radius[h] = 0.5 * (lo + hi)
      }
    }
    let done : Region = Set([])
    for first, r0 in radius {
      if !done.insert_and_check(first) {
        continue
      }
      let set = [first]
      let mut i = 0
      while i < set.length() {
        for h in next_to(mesh, owner, groups[set[i]].tris, set[i]) {
          if radius.get(h) is Some(r) &&
            (r - r0).abs() <= tol &&
            done.insert_and_check(h) {
            set.push(h)
          }
        }
        i += 1
      }
      let tris = facets_of(set.map(h => groups[h]))
      tris.sort()
      let (lo, hi) = distances(tris)
      let s = Surface::Cylinder(axis~, point~, radius=0.5 * (lo + hi))
      if !on_cylinder(mesh, tris, s, tol) {
        continue
      }
      let directions : Array[Vec3] = []
      for v in mesh.vertex_values(tris, q => q) {
        let u = normalize(radial(v, point, axis))
        if !directions.any(w => dot(u, w) >= ONE_DIRECTION) {
          directions.push(u)
        }
      }
      if directions.length() < 3 {
        continue
      }
      set.sort()
      for h in set {
        groups[h].tris = []
        groups[h].shared = None
      }
      for t in tris {
        owner[t] = set[0]
      }
      groups[set[0]].set(mesh, tris, s)
      any = true
    }
  }
  any
}

///|
/// Whether the cylinder holds the facets and they face across it, all out or all in.
fn on_cylinder(
  mesh : Mesh,
  tris : Array[Int32],
  s : Surface,
  tol : Double,
) -> Bool {
  guard s is Cylinder(axis~, point~, ..) &&
    !(worst_distance(tris, mesh, s, limit=tol) > tol) else {
    return false
  }
  let mut out = 0
  let mut into = 0
  for t in tris {
    if mesh.degenerate[t] {
      continue
    }
    let r = radial(mesh.centroids[t], point, axis)
    let c = if norm(r) > 0.0 { dot(normalize(r), mesh.normals[t]) } else { 0.0 }
    if c >= HALF_WAY {
      out += 1
    } else if c <= -HALF_WAY {
      into += 1
    } else {
      return false
    }
  }
  (out > 0) != (into > 0)
}

///|
/// Planes beside an exact torus or sphere that lie on the cylinder going on from it become that
/// cylinder.
fn round_continuations(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
) -> Bool {
  let tol = mesh.exact()
  let free_plane = (g : Group) => {
    g.shared is None && g.max_deviation <= tol && g.surface() is Some(Plane(..))
  }
  let on : Map[Int32, Surface] = Map([])
  for ti, g in groups {
    guard g.surface() is Some(Torus(..) | Sphere(..) as round) &&
      !(g.max_deviation > tol) &&
      !g.tris.is_empty() else {
      continue
    }
    for h in next_to(mesh, owner, g.tris, ti) {
      guard !on.contains(h) &&
        free_plane(groups[h]) &&
        groups[h].surface() is Some(Plane(normal~, ..)) else {
        continue
      }
      let tris = groups[h].tris
      guard tris.search_by(f => {
          mesh.adjacency[f].any(e => owner[e.neighbor] == ti)
        })
        is Some(i) else {
        continue
      }
      for k in 0..<3 {
        let v = mesh.corner(tris[i], k)
        let s = match round {
          Torus(axis~, center~, major~, minor~) => {
            let r = radial(v, center, axis)
            if !(norm(r) > 0.0) {
              continue
            }
            let out = normalize(r)
            Surface::Cylinder(
              axis=normalize(cross(axis, out)),
              point=center + out.scale(major),
              radius=minor,
            )
          }
          Sphere(center~, radius~) => {
            let along = cross(normal, v - center)
            if !(norm(along) > 0.0) {
              continue
            }
            Cylinder(axis=normalize(along), point=center, radius~)
          }
          _ => continue
        }
        if on_cylinder(mesh, tris, s, tol) {
          on[h] = s
          break
        }
      }
    }
  }
  let mut any = false
  let done : Region = Set([])
  let first = on.keys().to_array()
  first.sort()
  for h0 in first {
    if !done.insert_and_check(h0) {
      continue
    }
    let s = on[h0]
    let set = [h0]
    let mut i = 0
    while i < set.length() {
      for h in next_to(mesh, owner, groups[set[i]].tris, set[i]) {
        if !done.contains(h) &&
          free_plane(groups[h]) &&
          on_cylinder(mesh, groups[h].tris, s, tol) {
          done.insert(h)
          set.push(h)
        }
      }
      i += 1
    }
    let tris = facets_of(set.map(h => groups[h]))
    tris.sort()
    for h in set {
      if h != h0 {
        groups[h].tris = []
        any = true
      }
    }
    for t in tris {
      owner[t] = h0
    }
    groups[h0].set(mesh, tris, s)
  }
  any
}
