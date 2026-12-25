// Ported from untessellator-rs v0.4.0 (commit 5934bc11), refine.rs, as it is in SolidCraft's
// crates/feature-mesh-fit. MIT: see LICENSE-MIT and LICENSE-UNTESSELLATOR in this folder.
//
// A fillet's bends, going on from its pieces that were found. A fillet keeps its radius, and the
// line of its centres runs on from one piece to the next: the torus that goes on has the same
// smaller radius, and only which way it bends and how far is left to find.

///|
const SPINE_ROUNDS : Int32 = 8

///|
/// The search starts from this many bends and as many radii.
const SPINE_STARTS : Int32 = 24

///|
/// A bend must have this many facets and rows of corners round its line.
const SPINE_FACETS : Int32 = 3

///|
/// The rings of facets about an end that a bend is fitted to.
const SPINE_RINGS : Int32 = 6

///|
/// Its rows reach at least this far round it, 30 degrees.
const SPINE_SPAN : Double = 0.5235987755982988

///|
fn continue_fillets(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
) -> Bool {
  let tol = mesh.exact()
  let mut any = false
  for _ in 0..<SPINE_ROUNDS {
    let mut more = 0
    let mut ki = 0
    while ki < groups.length() {
      if continue_from(mesh, groups, owner, ki, tol) {
        more += 1
      } else {
        ki += 1
      }
      if more > groups.length() {
        break
      }
    }
    if more == 0 {
      break
    }
    any = true
  }
  any
}

///|
/// The point of a fillet's centre line nearest `v`, and the line's direction there.
fn spine_at(s : Surface, v : Vec3) -> (Vec3, Vec3)? {
  match s {
    Cylinder(axis~, point~, ..) =>
      Some((point + axis.scale(dot(v - point, axis)), axis))
    Torus(axis~, center~, major~, ..) => {
      let r = radial(v, center, axis)
      if !(norm(r) > 0.0) {
        return None
      }
      let u = normalize(r)
      Some((center + u.scale(major), normalize(cross(axis, u))))
    }
    _ => None
  }
}

///|
/// Whether the surface holds facet `t`, which faces as it does on the side of `side`.
fn on_facing(
  mesh : Mesh,
  t : Int32,
  s : Surface,
  tol : Double,
  side : Double,
) -> Bool {
  !mesh.degenerate[t] &&
  worst_distance([t], mesh, s, limit=tol) <= tol &&
  side * dot(mesh.normals[t], s.normal(mesh.centroids[t])) >= HALF_WAY
}

///|
fn worst_of(points : Array[Vec3], s : Surface) -> Double {
  let mut worst = 0.0
  for v in points {
    worst = most(worst, s.distance(v).abs())
  }
  worst
}

///|
/// The torus of the smaller radius `rho` whose centre line passes `j` along `t` that is nearest
/// the facets' corners, and how far off it is.
fn continued_torus(
  mesh : Mesh,
  facets : Array[Int32],
  j : Vec3,
  t : Vec3,
  rho : Double,
  side : Double,
) -> (Surface, Double)? {
  let u = perp(t)
  let w = cross(t, u)
  let points = points_of(mesh, facets)
  let torus = (phi : Double, log : Double) => {
    let n = u.scale(@det.cos(phi)) + w.scale(@det.sin(phi))
    let major = @det.exp(log)
    Surface::Torus(
      axis=normalize(cross(t, n)),
      center=j + n.scale(major),
      major~,
      minor=rho,
    )
  }
  let mut across = vec3_zero
  for f in facets {
    let d = mesh.centroids[f] + mesh.normals[f].scale(side * rho) - j
    across = across + (d - t.scale(dot(d, t)))
  }
  let phi0 = if norm(across) > 0.0 {
    @det.atan2(dot(across, w), dot(across, u))
  } else {
    0.0
  }
  let mut phi = phi0
  let mut log = @det.ln(2.0 * rho)
  let mut best = @double.infinity
  for a in 0..<SPINE_STARTS {
    let p = phi0 + 2.0 * PI * a.to_double() / SPINE_STARTS.to_double()
    for r in 0..<SPINE_STARTS {
      let l = @det.ln(1.05 * rho) +
        @det.ln(1000.0) * r.to_double() / (SPINE_STARTS - 1).to_double()
      let c = worst_of(points, torus(p, l))
      if c < best {
        phi = p
        log = l
        best = c
      }
    }
  }
  let mut step = 2.0 * PI / SPINE_STARTS.to_double()
  let mut count = 0
  while count < 400 && step > 1.0e-10 {
    count += 1
    let mut improved = false
    for way in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)] {
      let p = phi + way.0 * step
      let l = log + way.1 * step
      let c = worst_of(points, torus(p, l))
      if c < best {
        phi = p
        log = l
        best = c
        improved = true
      }
    }
    if !improved {
      step *= 0.5
    }
  }
  if @det.exp(log) > rho {
    Some((torus(phi, log), best))
  } else {
    None
  }
}

///|
/// The same where the two centre lines cross at an angle, near `j`.
fn kinked_torus(
  mesh : Mesh,
  facets : Array[Int32],
  j : Vec3,
  t : Vec3,
  rho : Double,
  side : Double,
) -> (Surface, Double)? {
  let pts = facets.map(f => {
    mesh.centroids[f] + mesh.normals[f].scale(side * rho) - j
  })
  if pts.length() < 3 {
    return None
  }
  // The plane through `j` nearest them, and the circle in it through `j`.
  let m : FixedArray[Double] = FixedArray::make(6, 0.0)
  for p in pts {
    m[0] += p.x * p.x
    m[1] += p.x * p.y
    m[2] += p.x * p.z
    m[3] += p.y * p.y
    m[4] += p.y * p.z
    m[5] += p.z * p.z
  }
  let a0 = normalize(eigen3(m).1[0])
  let u0 = perp(a0)
  let w0 = cross(a0, u0)
  let mut sxx = 0.0
  let mut sxy = 0.0
  let mut syy = 0.0
  let mut bx = 0.0
  let mut by = 0.0
  for p in pts {
    let x = dot(p, u0)
    let y = dot(p, w0)
    let q = 0.5 * (x * x + y * y)
    sxx += x * x
    sxy += x * y
    syy += y * y
    bx += q * x
    by += q * y
  }
  let det = sxx * syy - sxy * sxy
  if !(det.abs() > 0.0) {
    return None
  }
  let c0 = u0.scale((bx * syy - by * sxy) / det) +
    w0.scale((by * sxx - bx * sxy) / det)
  if !(norm(c0) > rho) {
    return None
  }
  let points = points_of(mesh, facets)
  // The axis tilted off `a0` by two angles, the turn round it, the larger radius's logarithm, and
  // how far along `t` the lines cross.
  let torus = (x : FixedArray[Double]) => {
    let j = j + t.scale(x[4] * rho)
    let axis = normalize(a0 + (u0.scale(x[0]) + w0.scale(x[1])))
    let d0 = normalize(c0 - axis.scale(dot(c0, axis)))
    let n = d0.scale(@det.cos(x[2])) + cross(axis, d0).scale(@det.sin(x[2]))
    let major = @det.exp(x[3])
    Surface::Torus(axis~, center=j + n.scale(major), major~, minor=rho)
  }
  let mut x : FixedArray[Double] = [0.0, 0.0, 0.0, @det.ln(norm(c0)), 0.0]
  let mut best = worst_of(points, torus(x))
  let mut step = 0.1
  let mut count = 0
  while count < 800 && step > 1.0e-10 {
    count += 1
    let mut improved = false
    for k in 0..<5 {
      for sign in [1.0, -1.0] {
        let y = x.copy()
        y[k] += sign * step
        let c = worst_of(points, torus(y))
        if c < best {
          x = y
          best = c
          improved = true
        }
      }
    }
    if !improved {
      step *= 0.5
    }
  }
  // That stalls where the five depend on each other.
  let residuals = (y : FixedArray[Double], out : FixedArray[Double]) => {
    let s = torus(y)
    for i, v in points {
      out[i] = s.distance(v)
    }
  }
  if least_squares(x, points.length(), residuals, 1.0e-7, 200) is Some(y) {
    let c = worst_of(points, torus(y))
    if c < best {
      x = y
      best = c
    }
  }
  if @det.exp(x[3]) > rho {
    Some((torus(x), best))
  } else {
    None
  }
}

///|
/// Finds a bend that goes on from the fillet `ki` at one of its ends, as a new group.
fn continue_from(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
  ki : Int32,
  tol : Double,
) -> Bool {
  let g = groups[ki]
  guard g.surface() is Some(piece) else { return false }
  let rho = match piece {
    Cylinder(radius~, ..) => radius
    Torus(minor~, ..) => minor
    _ => return false
  }
  if g.max_deviation > tol || g.tris.length() <= COAXIAL_FACETS || !(rho > tol) {
    return false
  }
  // Whether the centre line is before the facets or behind them.
  let mut before = 0.0
  for f in g.tris {
    if spine_at(piece, mesh.centroids[f]) is Some((p, _)) {
      before += dot(mesh.normals[f], p - mesh.centroids[f])
    }
  }
  let side = if before >= 0.0 { 1.0 } else { -1.0 }
  // Groups it may take facets from: small ones, and those with no surface or a doubtful one.
  let loose = (h : Int32) => {
    let g = groups[h]
    h != ki &&
    !g.tris.is_empty() &&
    !g.continued &&
    (
      g.fit is None ||
      g.max_deviation > tol ||
      g.tris.length() <= COAXIAL_FACETS
    )
  }
  // Facets of groups without a surface that lie on the piece's own count as its.
  let piece_side = t => {
    side * dot(mesh.normals[t], piece.normal(mesh.centroids[t])) <= 0.0
  }
  let joined : Region = Set([])
  let stack = g.tris.copy()
  while stack.pop() is Some(t) {
    for e in mesh.adjacency[t] {
      let u = e.neighbor
      let o = owner[u]
      if o < 0 ||
        o == ki ||
        joined.contains(u) ||
        !loose(o) ||
        groups[o].fit is Some(_) {
        continue
      }
      if worst_distance([u], mesh, piece, limit=tol) <= tol &&
        dot(mesh.normals[u], piece.normal(mesh.centroids[u])).abs() >= HALF_WAY &&
        piece_side(u) == piece_side(t) {
        joined.insert(u)
        stack.push(u)
      }
    }
  }
  let in_piece = f => owner[f] == ki || joined.contains(f)
  let beside : Region = Set([])
  for list in [g.tris, sorted(joined)] {
    for t in list {
      for e in mesh.adjacency[t] {
        let u = e.neighbor
        if owner[u] >= 0 && !in_piece(u) && loose(owner[u]) {
          beside.insert(u)
        }
      }
    }
  }
  let seen : Region = Set([])
  for c0 in sorted(beside) {
    if !seen.insert_and_check(c0) {
      continue
    }
    let end = [c0]
    let mut i = 0
    while i < end.length() {
      for e in mesh.adjacency[end[i]] {
        if beside.contains(e.neighbor) && seen.insert_and_check(e.neighbor) {
          end.push(e.neighbor)
        }
      }
      i += 1
    }
    // Where the end meets the piece: all at one point of the centre line.
    let at : Array[(Vec3, Vec3)] = []
    for f in end {
      for e in mesh.adjacency[f] {
        if !in_piece(e.neighbor) {
          continue
        }
        for a in 0..<3 {
          let v = mesh.corner(f, a)
          let shared = v == mesh.corner(e.neighbor, 0) ||
            v == mesh.corner(e.neighbor, 1) ||
            v == mesh.corner(e.neighbor, 2)
          if shared && spine_at(piece, v) is Some(p) {
            at.push(p)
          }
        }
      }
    }
    guard at.get(0) is Some((_, t0)) else { continue }
    let mut sum = vec3_zero
    let mut along = vec3_zero
    for one in at {
      sum = sum + one.0
      along = along + (if dot(one.1, t0) < 0.0 { -one.1 } else { one.1 })
    }
    let j = sum.scale(1.0 / at.length().to_double())
    if at.any(one => norm(one.0 - j) > rho) {
      continue
    }
    let t = normalize(along)
    // Fitted to the facets about the end; while no torus holds them the farthest one is left out.
    let near = end.copy()
    let met : Region = Set::from_array(near)
    let mut from = 0
    for _ in 0..<SPINE_RINGS {
      let till = near.length()
      for i in from..<till {
        for e in mesh.adjacency[near[i]] {
          let u = e.neighbor
          if owner[u] >= 0 &&
            !in_piece(u) &&
            loose(owner[u]) &&
            met.insert_and_check(u) {
            near.push(u)
          }
        }
      }
      from = till
    }
    let mut got : Surface? = None
    while near.length() >= SPINE_FACETS {
      let smooth = continued_torus(mesh, near, j, t, rho, side)
      let fit = if smooth is Some((_, w)) && w <= tol {
        smooth
      } else {
        match (smooth, kinked_torus(mesh, near, j, t, rho, side)) {
          (Some(a), Some(b)) => Some(if b.1 < a.1 { b } else { a })
          (Some(a), None) => Some(a)
          (None, other) => other
        }
      }
      guard fit is Some((s, w)) else { break }
      if w <= tol {
        got = Some(s)
        break
      }
      let mut k = 0
      let mut far = -1.0
      for i, f in near {
        let d = worst_distance([f], mesh, s)
        if d >= far {
          k = i
          far = d
        }
      }
      near.remove(k) |> ignore
    }
    guard got is Some(torus) else { continue }
    let facing = if dot(mesh.normals[c0], torus.normal(mesh.centroids[c0])) >=
      0.0 {
      1.0
    } else {
      -1.0
    }
    if !end.all(f => on_facing(mesh, f, torus, tol, facing)) {
      continue
    }
    // All it holds from the end on, and whole groups that lie on it.
    let region = end.copy()
    let within_region : Region = Set::from_array(region)
    let whole : Map[Int32, Bool] = Map([])
    let mut i = 0
    while i < region.length() {
      for e in mesh.adjacency[region[i]] {
        let u = e.neighbor
        let h = owner[u]
        if h < 0 || in_piece(u) || within_region.contains(u) {
          continue
        }
        if loose(h) {
          if on_facing(mesh, u, torus, tol, facing) {
            within_region.insert(u)
            region.push(u)
          }
        } else if !(groups[h].surface() is Some(Cylinder(..) | Torus(..))) {
          let on = match whole.get(h) {
            Some(on) => on
            None => {
              let on = groups[h].tris.all(f => {
                on_facing(mesh, f, torus, tol, facing)
              })
              whole[h] = on
              on
            }
          }
          if on {
            for f in groups[h].tris {
              if within_region.insert_and_check(f) {
                region.push(f)
              }
            }
          }
        }
      }
      i += 1
    }
    // A bend leaves the piece's surface; a narrow band along it only seems to be one.
    if region.length() < SPINE_FACETS ||
      worst_distance(region, mesh, piece) < 0.5 * rho {
      continue
    }
    let rows : Array[Vec3] = []
    for v in mesh.vertex_values(region, q => q) {
      if spine_at(torus, v) is Some((p, _)) {
        let r = normalize(v - p)
        if !rows.any(q => dot(q, r) >= ONE_DIRECTION) {
          rows.push(r)
        }
      }
    }
    let mut span = 0.0
    for a in rows {
      for b in rows {
        span = most(span, angle_between(a, b))
      }
    }
    if rows.length() < SPINE_FACETS || span < SPINE_SPAN {
      continue
    }
    region.sort()
    if !joined.is_empty() {
      take_from(mesh, groups, owner, joined, ki)
      let tris = g.tris.copy()
      for f in joined {
        owner[f] = ki
        tris.push(f)
      }
      tris.sort()
      g.set(mesh, tris, piece)
      g.shared = None
    }
    let id = groups.length()
    take_from(mesh, groups, owner, within_region, id)
    for f in region {
      owner[f] = id
    }
    let made = Group::on(mesh, region, torus)
    made.continued = true
    groups.push(made)
    return true
  }
  false
}

///|
/// Takes facets out of the groups that have them, for the group `to`.
fn take_from(
  mesh : Mesh,
  groups : Array[Group],
  owner : FixedArray[Int32],
  taken : Region,
  to : Int32,
) -> Unit {
  let from : Region = Set([])
  for f in taken {
    if owner[f] >= 0 && owner[f] != to {
      from.insert(owner[f])
    }
  }
  for h in from {
    let g = groups[h]
    let rest = g.tris.filter(f => !taken.contains(f))
    g.shared = None
    if g.surface() is Some(s) && !rest.is_empty() {
      g.set(mesh, rest, s)
    } else {
      g.tris = rest
    }
  }
}
