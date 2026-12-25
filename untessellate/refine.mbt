// Ported from untessellator-rs v0.4.0 (commit 5934bc11), refine.rs, as it is in SolidCraft's
// crates/feature-mesh-fit. MIT: see LICENSE-MIT and LICENSE-UNTESSELLATOR in this folder.
//
// Puts right what painting left: facets go to the neighbours they lie on, groups take the
// simplest surface that holds them, and those with none are split into a few that have one.

///|
/// How many facets deep a group gives back from its edge, and at most how much of itself.
const LAYERS : Int32 = 2

///|
const AT_MOST : Double = 0.25

///|
/// Whether a group is on a surface to within the tolerance.
fn Group::is_exact(self : Group, tol : Double) -> Bool {
  self.fit is Some(_) && self.max_deviation <= tol
}

///|
fn Group::surface(self : Group) -> Surface? {
  self.fit.map(f => f.surface)
}

///|
/// The simplest surface that holds the facets.
fn holding(tris : Array[Int32], mesh : Mesh, tol : Double) -> Surface? {
  for kind in all_kinds {
    guard mesh.fit_as(kind, tris) is Some(f) else { continue }
    if holds(tris, mesh, f.surface, tol) {
      return Some(f.surface)
    }
  }
  None
}

///|
/// The facets of group `gi` that its neighbours' surfaces hold, from its edge up to `layers`
/// deep, each with the neighbour that takes it.
fn spread(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
  gi : Int32,
  layers : Int32,
  exact_only : Bool,
) -> Map[Int32, Int32] {
  let tol = mesh.exact()
  let give : Map[Int32, Int32] = Map([])
  for _ in 0..<layers {
    let next = []
    for t in groups[gi].tris {
      if give.contains(t) {
        continue
      }
      for e in mesh.adjacency[t] {
        let n = e.neighbor
        let h = if owner[n] == gi {
          guard give.get(n) is Some(h) else { continue }
          h
        } else if owner[n] >= 0 {
          owner[n]
        } else {
          continue
        }
        let to = groups[h]
        guard to.surface() is Some(s) &&
          !(exact_only && !(to.max_deviation <= tol)) else {
          continue
        }
        if holds([t], mesh, s, most(tol, to.max_deviation)) {
          next.push((t, h))
          break
        }
      }
    }
    if next.is_empty() {
      break
    }
    for one in next {
      give[one.0] = one.1
    }
  }
  give
}

///|
/// Moves facets to the neighbours that take them.
fn hand_over(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
  give : Map[Int32, Int32],
) -> Unit {
  let touched : Region = Set([])
  for t, h in give {
    groups[h].tris.push(t)
    owner[t] = h
    touched.insert(h)
  }
  for h in sorted(touched) {
    let g = groups[h]
    g.tris.sort()
    if g.surface() is Some(s) {
      g.set(mesh, g.tris, s)
    }
  }
}

///|
/// A group without an exact surface goes to its exact neighbours when these hold all of it, or
/// gives them the facets along its edge when what is left then has an exact surface.
fn give_back(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
) -> Unit {
  let tol = mesh.exact()
  for gi, g in groups {
    if g.is_exact(tol) || g.tris.is_empty() {
      continue
    }
    let all = spread(mesh, groups, owner, gi, 2147483647, true)
    if all.length() == g.tris.length() {
      hand_over(mesh, groups, owner, all)
      g.tris = []
      continue
    }
    if g.tris.length() < 4 {
      continue
    }
    let give = spread(mesh, groups, owner, gi, LAYERS, false)
    if give.is_empty() ||
      give.length().to_double() > AT_MOST * g.tris.length().to_double() {
      continue
    }
    let rest = g.tris.filter(t => !give.contains(t))
    guard holding(rest, mesh, tol) is Some(surface) else { continue }
    g.set(mesh, rest, surface)
    hand_over(mesh, groups, owner, give)
  }
  renumber(groups, owner)
}

///|
/// As many facets are a sliver at most.
const SLIVER : Int32 = 8

///|
/// A sliver whose corners all lie on a larger neighbour's exact surface joins it, when its facets
/// turn from that by no more than twice what growing allows.
fn adopt_slivers(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
) -> Unit {
  let tol = mesh.exact()
  let cos = @det.cos(2.0 * @det.acos(growth_limits(mesh).1))
  for gi, g in groups {
    let n = g.tris.length()
    if n == 0 || n > SLIVER {
      continue
    }
    let mut best = -1
    let mut nearest = @double.infinity
    for h in next_to(mesh, owner, g.tris, gi) {
      let to = groups[h]
      guard to.surface() is Some(s) &&
        to.tris.length() > n &&
        to.max_deviation <= tol else {
        continue
      }
      let d = worst_distance(g.tris, mesh, s, limit=tol)
      if d <= tol &&
        d < nearest &&
        g.tris.all(t => {
          mesh.degenerate[t] ||
          dot(mesh.normals[t], s.normal(mesh.centroids[t])).abs() >= cos
        }) {
        nearest = d
        best = h
      }
    }
    if best >= 0 {
      let give : Map[Int32, Int32] = Map([])
      for t in g.tris {
        give[t] = best
      }
      g.tris = []
      hand_over(mesh, groups, owner, give)
    }
  }
  renumber(groups, owner)
}

///|
/// Each group takes the simplest surface that holds it exactly.
fn simplest_types(mesh : Mesh, groups : Array[Group]) -> Unit {
  let tol = mesh.exact()
  let found = groups.map(g => {
    guard g.fit is Some(own) &&
      own.kind() != Plane &&
      g.tris.length() >= 3 &&
      g.shared is None else {
      return None
    }
    let at = mesh.centroids[g.tris[0]]
    let plausible = !implausible(own.surface, at, mesh.diagonal)
    for kind in all_kinds {
      if kind.rank() >= own.kind().rank() {
        break
      }
      guard mesh.fit_as(kind, g.tris) is Some(f) else { continue }
      if holds(g.tris, mesh, f.surface, tol) &&
        !(plausible && implausible(f.surface, at, mesh.diagonal)) {
        return Some(f.surface)
      }
    }
    None
  })
  for i, g in groups {
    if found[i] is Some(s) {
      g.set(mesh, g.tris, s)
    }
  }
}

///|
/// Whether a radius is larger than the part, or a cone's tip further away than that: a few facets
/// may fit such a surface by chance.
fn implausible(s : Surface, at : Vec3, diagonal : Double) -> Bool {
  match s {
    Plane(..) => false
    Cylinder(radius~, ..) | Sphere(radius~, ..) => radius > diagonal
    Torus(major~, minor~, ..) => major > diagonal || minor > diagonal
    Cone(apex~, ..) => norm(apex - at) > diagonal
  }
}

///|
/// A group on an implausible surface takes the simplest plausible one that holds it, if there is
/// one simpler than its own.
fn plausible_types(mesh : Mesh, groups : Array[Group]) -> Unit {
  let tol = mesh.exact()
  for g in groups {
    guard g.surface() is Some(own) && g.shared is None && g.tris.length() >= 3 else {
      continue
    }
    let at = mesh.centroids[g.tris[0]]
    if !implausible(own, at, mesh.diagonal) {
      continue
    }
    for kind in all_kinds {
      if kind.rank() >= own.kind().rank() {
        break
      }
      guard mesh.fit_as(kind, g.tris) is Some(f) else { continue }
      if !implausible(f.surface, at, mesh.diagonal) &&
        worst_distance(g.tris, mesh, f.surface, limit=tol) <= tol &&
        faces_along_coarse(g.tris, mesh, f.surface) {
        g.set(mesh, g.tris, f.surface)
        break
      }
    }
  }
}

///|
/// A region is split into at most this many pieces, each of so much of its area and so many
/// facets, that together are so much of it.
const MAX_PIECES : Int32 = 3

///|
const PIECE_SHARE : Double = 0.03

///|
const PIECE_MIN : Int32 = 8

///|
const REGROWN : Double = 0.95

///|
/// How often a piece is fitted and grown again.
const GROW_ROUNDS : Int32 = 4

///|
/// How many facets may give no piece before a region is left as it is.
const MISSES : Int32 = 2

///|
/// A cylinder, cone or torus is told by corners in this many directions round its axis, or in the
/// second number for a cylinder with a radius that the part has elsewhere.
const MIN_DIRECTIONS : Int32 = 6

///|
const KNOWN_DIRECTIONS : Int32 = 4

///|
/// `n` free facets about `seed`, always the one across the edge that bends least next.
fn patch_about(
  mesh : Mesh,
  seed : Int32,
  free : FixedArray[Bool],
  n : Int32,
) -> Array[Int32] {
  let out = [seed]
  while out.length() < n {
    let mut best : Edge? = None
    for t in out {
      for e in mesh.adjacency[t] {
        if !free[e.neighbor] || out.contains(e.neighbor) {
          continue
        }
        match best {
          Some(b) if b.angle < e.angle ||
            (b.angle == e.angle && b.neighbor <= e.neighbor) => ()
          _ => best = Some(e)
        }
      }
    }
    guard best is Some(e) else { break }
    out.push(e.neighbor)
  }
  out
}

///|
/// In how many directions round the surface's axis the facets' corners lie, a fifth of a degree
/// apart; none for a surface without an axis.
fn directions_round(mesh : Mesh, piece : Array[Int32], s : Surface) -> Int32? {
  let (axis, at) = match s {
    Cylinder(axis~, point~, ..) => (axis, point)
    Cone(axis~, apex~, ..) => (axis, apex)
    Torus(axis~, center~, ..) => (axis, center)
    _ => return None
  }
  let u = perp(axis)
  let v = cross(axis, u)
  let angles = mesh.vertex_values(piece, q => {
    let d = q - at
    @det.atan2(dot(d, v), dot(d, u))
  })
  angles.sort_by(compare_numbers)
  let step = 0.2 * RADIANS
  let mut n = 0
  let mut last = @double.neg_infinity
  for a in angles {
    if a - last > step {
      n += 1
    }
    last = a
  }
  if n > 1 && angles[0] + 2.0 * PI - last <= step {
    n -= 1
  }
  Some(n)
}

///|
/// Whether the facets pin the surface down: a few directions round an axis fit some circle
/// whatever their shape is.
fn determined(
  mesh : Mesh,
  piece : Array[Int32],
  s : Surface,
  radii : Array[Double],
  tol : Double,
) -> Bool {
  guard directions_round(mesh, piece, s) is Some(n) else { return true }
  n >= MIN_DIRECTIONS ||
  (
    n >= KNOWN_DIRECTIONS &&
    s is Cylinder(radius~, ..) &&
    radii.any(r => (r - radius).abs() <= tol)
  )
}

///|
/// The radii of the exact cylinders that their own facets pin down.
fn known_radii(
  mesh : Mesh,
  groups : Array[Group],
  tol : Double,
) -> Array[Double] {
  let radii = []
  for g in groups {
    if g.max_deviation <= tol &&
      g.surface() is Some(Cylinder(radius~, ..) as s) &&
      directions_round(mesh, g.tris, s) is Some(n) &&
      n >= MIN_DIRECTIONS {
      radii.push(radius)
    }
  }
  radii
}

///|
/// The free facets joined to `seed` that the surface holds.
fn held_piece(
  mesh : Mesh,
  s : Surface,
  seed : Int32,
  free : FixedArray[Bool],
  tol : Double,
) -> Array[Int32] {
  let piece = [seed]
  let seen : Region = Set([seed])
  let mut i = 0
  while i < piece.length() {
    for e in mesh.adjacency[piece[i]] {
      let n = e.neighbor
      if free[n] && seen.insert_and_check(n) && holds([n], mesh, s, tol) {
        piece.push(n)
      }
    }
    i += 1
  }
  piece.sort()
  piece
}

///|
/// Splits a region into a few pieces that surfaces hold exactly. From the largest facet left,
/// all kinds are fitted to the facets about it, besides the surfaces `around` it, and the one that
/// holds the most takes it. None when they aren't `cover` of the region, or are too many.
fn split_exact(
  mesh : Mesh,
  region : Array[Int32],
  around : Array[Surface],
  radii : Array[Double],
  tol : Double,
  cover : Double,
  max_misses : Int32,
) -> (Array[(Array[Int32], Surface)], Array[Int32])? {
  let total = mesh.area_of(region)
  let free = FixedArray::make(mesh.count, false)
  for t in region {
    free[t] = true
  }
  let order = region.copy()
  order.sort_by((a, b) => {
    let by_area = compare_numbers(mesh.areas[b], mesh.areas[a])
    if by_area != 0 {
      by_area
    } else {
      a.compare(b)
    }
  })
  let pieces : Array[(Array[Int32], Surface)] = []
  let mut covered = 0.0
  let mut misses = 0
  for seed in order {
    if !free[seed] {
      continue
    }
    let settled = covered >= cover * total
    if pieces.length() == MAX_PIECES {
      if settled {
        break
      }
      return None
    }
    let mut best : (Double, Array[Int32], Surface)? = None
    let consider = (s : Surface) => {
      let piece = held_piece(mesh, s, seed, free, tol)
      if determined(mesh, piece, s, radii, tol) {
        let a = mesh.area_of(piece)
        match best {
          Some((b, _, _)) if !(a > b * (1.0 + 1.0e-9)) => ()
          _ => best = Some((a, piece, s))
        }
      }
    }
    for s in around {
      if holds([seed], mesh, s, tol) {
        consider(s)
      }
    }
    for n in [4, 8, 16] {
      let p = patch_about(mesh, seed, free, n)
      if p.length() < n {
        continue
      }
      for kind in all_kinds {
        // A torus holds any few facets.
        if kind == Torus && n < 16 {
          continue
        }
        if mesh.fit_as(kind, p) is Some(f) && holds(p, mesh, f.surface, tol) {
          consider(f.surface)
        }
      }
    }
    guard best is Some((a, piece, s)) &&
      piece.length() >= PIECE_MIN &&
      (settled || a >= PIECE_SHARE * total) else {
      misses += 1
      if misses > max_misses {
        if settled {
          break
        }
        return None
      }
      continue
    }
    let mut a = a
    let mut piece = piece
    let mut s = s
    for _ in 0..<GROW_ROUNDS {
      guard mesh.fit_as(s.kind(), piece) is Some(f) &&
        holds(piece, mesh, f.surface, tol) else {
        break
      }
      s = f.surface
      let more = held_piece(mesh, s, seed, free, tol)
      if more.length() <= piece.length() {
        break
      }
      a = mesh.area_of(more)
      piece = more
    }
    for t in piece {
      free[t] = false
    }
    covered += a
    pieces.push((piece, s))
  }
  if covered < cover * total {
    None
  } else {
    Some((pieces, region.filter(t => free[t])))
  }
}

///|
/// The groups beside `tris`, which are of group `gi`, in order.
fn next_to(
  mesh : Mesh,
  owner : FixedArray[Int32],
  tris : Array[Int32],
  gi : Int32,
) -> Array[Int32] {
  let near : Region = Set([])
  for t in tris {
    for e in mesh.adjacency[t] {
      let o = owner[e.neighbor]
      if o >= 0 && o != gi {
        near.insert(o)
      }
    }
  }
  sorted(near)
}

///|
/// Those of them on an exact surface.
fn exact_near(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
  tris : Array[Int32],
  gi : Int32,
) -> Array[Int32] {
  let tol = mesh.exact()
  next_to(mesh, owner, tris, gi).filter(h => groups[h].is_exact(tol))
}

///|
/// Which of the groups `near` takes each facet of `part`, from the edges inwards: a facet beside
/// one, or beside a facet that already goes to it, when the group's surface `suits` it.
fn takers(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
  part : Array[Int32],
  near : Array[Int32],
  suits : (Int32, Surface) -> Bool,
) -> Map[Int32, Int32] {
  let taker : Map[Int32, Int32] = Map([])
  for ;; {
    let before = taker.length()
    for t in part {
      if taker.contains(t) {
        continue
      }
      for e in mesh.adjacency[t] {
        let n = e.neighbor
        let h = match taker.get(n) {
          Some(h) => h
          None =>
            if owner[n] >= 0 && near.contains(owner[n]) {
              owner[n]
            } else {
              continue
            }
        }
        if groups[h].surface() is Some(s) && suits(t, s) {
          taker[t] = h
          break
        }
      }
    }
    if taker.length() == before {
      break taker
    }
  }
}

///|
/// Facets of groups without a surface go to the exact neighbours that hold them. What is left
/// takes a surface of its own when one holds it.
fn repaint_patches(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
) -> Bool {
  let tol = mesh.exact()
  let mut any = false
  for gi, g in groups {
    if g.fit is Some(_) || g.shared is Some(_) || g.tris.is_empty() {
      continue
    }
    let near = exact_near(mesh, groups, owner, g.tris, gi)
    let taker = takers(mesh, groups, owner, g.tris, near, (t, s) => {
      holds([t], mesh, s, tol)
    })
    if taker.is_empty() {
      continue
    }
    any = true
    hand_over(mesh, groups, owner, taker)
    let rest = g.tris.filter(t => !taker.contains(t))
    g.tris = rest
    if rest.is_empty() {
      continue
    }
    let at = mesh.centroids[rest[0]]
    for kind in all_kinds {
      if mesh.fit_as(kind, rest) is Some(f) &&
        holds(rest, mesh, f.surface, tol) &&
        !implausible(f.surface, at, mesh.diagonal) &&
        determined(mesh, rest, f.surface, [], tol) {
        g.set(mesh, rest, f.surface)
        break
      }
    }
  }
  any
}

///|
/// A curved group that its facets don't pin down goes to its exact neighbours when these hold
/// all of it.
fn give_back_undetermined(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
) -> Bool {
  let tol = mesh.exact()
  let radii = known_radii(mesh, groups, tol)
  let mut any = false
  for gi, g in groups {
    guard g.surface() is Some(s) &&
      g.shared is None &&
      !g.tris.is_empty() &&
      s is (Cylinder(..) | Cone(..) | Torus(..)) &&
      !determined(mesh, g.tris, s, radii, tol) else {
      continue
    }
    let near = exact_near(mesh, groups, owner, g.tris, gi).filter(h => {
      !groups[h].tris.is_empty()
    })
    let taker = takers(mesh, groups, owner, g.tris, near, (t, s) => {
      worst_distance([t], mesh, s, limit=tol) <= tol &&
      faces_along_coarse([t], mesh, s)
    })
    if taker.length() < g.tris.length() {
      continue
    }
    hand_over(mesh, groups, owner, taker)
    g.tris = []
    any = true
  }
  any
}

///|
/// A group splits into at most this many.
const SPLIT_GROUPS : Int32 = 3

///|
const SPLIT_MISSES : Int32 = 8

///|
/// Splits groups with no surface, or only doubtful on theirs, into exact pieces. Each part left
/// over goes to a neighbour or a piece that holds it; where none does the group stays as it was.
fn split_patches(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
) -> Bool {
  let tol = mesh.exact()
  let radii = known_radii(mesh, groups, tol)
  let patches = []
  for gi, g in groups {
    if !g.is_exact(tol) && g.shared is None && g.tris.length() >= 2 * PIECE_MIN {
      patches.push(gi)
    }
  }
  let holder = (tris : Array[Int32], gi : Int32) => {
    for h in exact_near(mesh, groups, owner, tris, gi) {
      if groups[h].surface() is Some(s) && holds(tris, mesh, s, tol) {
        return Some(h)
      }
    }
    None
  }
  let mut any = false
  for gi in patches {
    let g = groups[gi]
    let around = exact_near(mesh, groups, owner, g.tris, gi).filter_map(h => {
      groups[h].surface()
    })
    guard split_exact(mesh, g.tris, around, radii, tol, 0.0, SPLIT_MISSES)
      is Some((pieces, rest)) &&
      !pieces.is_empty() else {
      continue
    }
    let give : Map[Int32, Int32] = Map([])
    let mut placed = true
    for part in mesh.parts(rest) {
      if holder(part, gi) is Some(h) {
        for t in part {
          give[t] = h
        }
        continue
      }
      let mut joined = false
      for k, piece in pieces {
        let tris = [..piece.0, ..part]
        if mesh.fit_as(piece.1.kind(), tris) is Some(f) &&
          holds(tris, mesh, f.surface, tol) {
          pieces[k] = (tris, f.surface)
          joined = true
          break
        }
      }
      if joined {
        continue
      }
      let near = exact_near(mesh, groups, owner, part, gi)
      let each = takers(mesh, groups, owner, part, near, (t, s) => {
        holds([t], mesh, s, tol)
      })
      if each.length() == part.length() {
        for t, h in each {
          give[t] = h
        }
        continue
      }
      if part.length() < PIECE_MIN && holding(part, mesh, tol) is Some(s) {
        pieces.push((part, s))
        continue
      }
      placed = false
      break
    }
    if !placed {
      continue
    }
    let held = pieces.map(p => holder(p.0, gi) is Some(_))
    let alone = held.filter(h => !h).length()
    if alone + (if held[0] { 1 } else { 0 }) > SPLIT_GROUPS {
      continue
    }
    hand_over(mesh, groups, owner, give)
    g.tris = []
    for piece in pieces {
      let (tris, s) = piece
      tris.sort()
      if holder(tris, gi) is Some(h) {
        let give : Map[Int32, Int32] = Map([])
        for t in tris {
          give[t] = h
        }
        hand_over(mesh, groups, owner, give)
        continue
      }
      let id = if g.tris.is_empty() { gi } else { groups.length() }
      for t in tris {
        owner[t] = id
      }
      if id == gi {
        g.set(mesh, tris, s)
      } else {
        groups.push(Group::on(mesh, tris, s))
      }
    }
    any = true
  }
  any
}

///|
/// Regions of facets without a surface that a few exact faces cover become these.
fn regrow(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
) -> Unit {
  let tol = mesh.exact()
  let radii = known_radii(mesh, groups, tol)
  let free = []
  for t in 0..<mesh.count {
    if owner[t] >= 0 && groups[owner[t]].fit is None {
      free.push(t)
    }
  }
  let regions = mesh.parts(free)
  let found = regions.map(region => {
    let around = exact_near(mesh, groups, owner, region, -1).filter_map(h => {
      groups[h].surface()
    })
    split_exact(mesh, region, around, radii, tol, REGROWN, MISSES)
  })
  if found.all(f => f is None) {
    return
  }
  let made = []
  for i, f in found {
    guard f is Some((pieces, left)) else { continue }
    for t in regions[i] {
      owner[t] = -2
    }
    for piece in pieces {
      made.push(Group::on(mesh, piece.0, piece.1))
    }
    if !left.is_empty() {
      left.sort()
      made.push(Group::bare(left))
    }
  }
  for g in groups {
    g.tris = g.tris.filter(t => owner[t] != -2)
  }
  for g in made {
    groups.push(g)
  }
  renumber(groups, owner)
}
