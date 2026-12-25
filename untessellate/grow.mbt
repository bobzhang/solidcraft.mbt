// Ported from untessellator-rs v0.4.0 (commit 5934bc11), grow.rs, as it is in SolidCraft's
// crates/feature-mesh-fit. MIT: see LICENSE-MIT and LICENSE-UNTESSELLATOR in this folder.
//
// Growing a region of facets on a surface: grown, fitted again and grown again until it settles.

///|
type Region = Set[Int32]

///|
fn sorted(region : Region) -> Array[Int32] {
  let v = region.to_array()
  v.sort()
  v
}

///|
/// A mesh whose edges mostly bend by this much or more is coarse: more is allowed there.
const COARSE_STEP : Double = 18.0

///|
/// The angle in degrees across which a region of each kind never grows.
fn crease_for(mesh : Mesh, kind : Kind) -> Double {
  let step = mesh.step_angle
  let coarse = step >= COARSE_STEP
  match kind {
    Plane => 2.0
    Torus => if coarse { within(2.0 * step, 45.0, 80.0) } else { 45.0 }
    _ => if coarse { within(2.0 * step, 30.0, 80.0) } else { 30.0 }
  }
}

///|
const RADIANS : Double = 0.017453292519943295

///|
/// How far a facet's centre may lie from the surface, and the cosine of how far its normal may
/// turn from the surface's.
fn growth_limits(mesh : Mesh) -> (Double, Double) {
  let (scale, angle) = if mesh.step_angle < COARSE_STEP {
    (0.5, 15.0)
  } else {
    (0.75, most(1.5 * mesh.step_angle, 15.0))
  }
  (scale * mesh.median_size, @det.cos(angle * RADIANS))
}

///|
/// The allowed facets joined to `seed` across edges that bend by less than `crease`.
fn crease_component(
  seed : Int32,
  allowed : (Int32) -> Bool,
  mesh : Mesh,
  crease : Double,
) -> Region {
  let out : Region = Set([seed])
  let stack = [seed]
  while stack.pop() is Some(t) {
    for e in mesh.adjacency[t] {
      if e.angle < crease &&
        allowed(e.neighbor) &&
        out.insert_and_check(e.neighbor) {
        stack.push(e.neighbor)
      }
    }
  }
  out
}

///|
/// Up to `want` free facets about `seed`, the nearest first, never across `crease`.
fn neighbourhood(
  seed : Int32,
  mesh : Mesh,
  taken : FixedArray[Bool],
  want : Int32,
  crease : Double,
) -> Region {
  let out : Region = Set([seed])
  let queue = [seed]
  let mut i = 0
  while i < queue.length() && out.length() < want {
    for e in mesh.adjacency[queue[i]] {
      if taken[e.neighbor] || out.contains(e.neighbor) || e.angle >= crease {
        continue
      }
      out.insert(e.neighbor)
      queue.push(e.neighbor)
      if out.length() >= want {
        break
      }
    }
    i += 1
  }
  out
}

///|
/// Up to `want` facets in rings about `seed`, each ring in the order of its numbers.
fn crease_ring(
  seed : Int32,
  mesh : Mesh,
  want : Int32,
  crease : Double,
  taken : FixedArray[Bool]?,
) -> Array[Int32] {
  let seen : Region = Set([seed])
  let ids = [seed]
  let mut frontier = [seed]
  while ids.length() < want && !frontier.is_empty() {
    let next = []
    for f in frontier {
      for e in mesh.adjacency[f] {
        let nb = e.neighbor
        if e.angle >= crease || (taken is Some(x) && x[nb]) {
          continue
        }
        if seen.insert_and_check(nb) {
          next.push(nb)
        }
      }
    }
    next.sort()
    for f in next {
      if ids.length() >= want {
        break
      }
      ids.push(f)
    }
    frontier = next
  }
  ids
}

///|
/// The free facets joined to `start` that lie on the surface.
fn grow_on(
  start : Region,
  mesh : Mesh,
  surface : Surface,
  limits : (Double, Double),
  taken : FixedArray[Bool],
  crease : Double,
) -> Region {
  let (far, cos) = limits
  let fits = (t : Int32) => {
    let c = mesh.centroids[t]
    surface.distance(c).abs() <= far &&
    dot(mesh.normals[t], surface.normal(c)).abs() >= cos
  }
  let region : Region = Set([])
  let stack = []
  for s in sorted(start) {
    if !taken[s] && fits(s) {
      region.insert(s)
      stack.push(s)
    }
  }
  while stack.pop() is Some(t) {
    for e in mesh.adjacency[t] {
      let nb = e.neighbor
      if taken[nb] || region.contains(nb) || e.angle >= crease || !fits(nb) {
        continue
      }
      region.insert(nb)
      stack.push(nb)
    }
  }
  region
}

///|
/// Starts from what `seed` reaches of `from`, or from the dozen facets about it, and grows and
/// fits up to four times, until as many facets come out as went in.
fn paint_from(
  seed : Int32,
  kind : Kind,
  mesh : Mesh,
  from : Region?,
  taken : FixedArray[Bool],
) -> (Region, Fit?) {
  let limits = growth_limits(mesh)
  let crease = crease_for(mesh, kind)
  let mut region = match from {
    Some(r) if !r.is_empty() =>
      crease_component(seed, t => r.contains(t) && !taken[t], mesh, crease)
    _ => neighbourhood(seed, mesh, taken, 12, crease)
  }
  guard mesh.fit_as(kind, sorted(region)) is Some(first) else {
    return (Set([seed]), None)
  }
  let mut fit = first
  for _ in 0..<4 {
    let grown = grow_on(region, mesh, fit.surface, limits, taken, crease)
    if grown.is_empty() {
      break
    }
    guard mesh.fit_as(kind, sorted(grown)) is Some(refit) else { break }
    let stable = grown.length() == region.length()
    region = grown
    fit = refit
    if stable {
      break
    }
  }
  (region, Some(fit))
}

///|
/// The part of `region` that `seed` reaches without crossing `crease`; the largest part when the
/// seed isn't in it.
fn connected_piece(
  seed : Int32,
  region : Region,
  mesh : Mesh,
  crease : Double,
) -> Region {
  if region.contains(seed) {
    return crease_component(seed, t => region.contains(t), mesh, crease)
  }
  let seen : Region = Set([])
  let mut best : Region = Set([])
  for t in sorted(region) {
    if seen.contains(t) {
      continue
    }
    let piece = crease_component(t, t => region.contains(t), mesh, crease)
    for p in piece {
      seen.insert(p)
    }
    if piece.length() > best.length() {
      best = piece
    }
  }
  best
}
