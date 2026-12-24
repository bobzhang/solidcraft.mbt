// Where a curve of another sketch crosses the plane of this one. Ported from
// `crates/sketch/src/pierce.rs`.
//
// Crossings come back in this sketch's coordinates, in the order the curve meets
// the plane. A curve that does not reach the plane has none, nor does one that
// lies in it: it meets the plane everywhere, so there is no one point to take.

///|
extend @values.Plane with @geom.PlaneGeom::{height, to_local, to_world}

///|
extend @values.Vec3 with @geom.Vec3Geom::{len, lerp}

///|
/// A point this close to the plane is on it, as a share of how far the curve
/// reaches from the plane's origin.
const PIERCE_TOL : Double = 1.0e-9

///|
/// Where a curve crosses `plane`, the curve given by its points on its own
/// sketch's plane `curve_plane`.
pub fn pierce_points(
  plane : @values.Plane,
  curve_plane : @values.Plane,
  curve_points : ArrayView[@values.Vec2],
) -> Array[@values.Vec2] {
  pierce_points_world(plane, curve_points.map(p => curve_plane.to_world(p)))
}

///|
/// The first of `pierce_points`.
pub fn pierce_point(
  plane : @values.Plane,
  curve_plane : @values.Plane,
  curve_points : ArrayView[@values.Vec2],
) -> @values.Vec2? {
  pierce_points(plane, curve_plane, curve_points).get(0)
}

///|
/// Where a curve in space, given by its points, crosses `plane`.
pub fn pierce_points_world(
  plane : @values.Plane,
  curve : ArrayView[@values.Vec3],
) -> Array[@values.Vec2] {
  let mut reach = 0.0
  for p in curve {
    reach = fmax(reach, (p - plane.origin).len())
  }
  let tol = fmax(reach, 1.0) * PIERCE_TOL
  let out : Array[@values.Vec2] = []
  for i in 1..<curve.length() {
    let (a, b) = (curve[i - 1], curve[i])
    let (ha, hb) = (plane.height(a), plane.height(b))
    let (on_a, on_b) = (ha.abs() <= tol, hb.abs() <= tol)
    let p = if on_a && on_b {
      // In the plane all along.
      continue
    } else if on_a {
      a
    } else if on_b {
      b
    } else if (ha > 0.0) == (hb > 0.0) {
      continue
    } else {
      a.lerp(b, ha / (ha - hb))
    }
    let at = plane.to_local(p)
    // A corner on the plane is the crossing of both its segments.
    if !out.any(q => q.dist(at) <= tol) {
      out.push(at)
    }
  }
  out
}

///|
/// The first of `pierce_points_world`.
pub fn pierce_point_world(
  plane : @values.Plane,
  curve : ArrayView[@values.Vec3],
) -> @values.Vec2? {
  pierce_points_world(plane, curve).get(0)
}

///|
/// The points of a curve in space with its exact crossings `hits` of `plane` (in
/// the sketch's coordinates) laid in, each into the segment nearest it: the
/// polyline then crosses the plane where the curve does, not where its chord
/// does. A curve of fewer than two points comes back as it is.
pub fn with_exact_crossings(
  plane : @values.Plane,
  curve : ArrayView[@values.Vec3],
  hits : ArrayView[@values.Vec2],
) -> Array[@values.Vec3] {
  if curve.length() < 2 || hits.is_empty() {
    return curve.to_owned()
  }
  // The segment, the share along it, and the crossing in space.
  let placed : Array[(Int32, Double, @values.Vec3)] = []
  for hit in hits {
    let x = plane.to_world(hit)
    let mut best : (Int32, Double, Double)? = None
    for i in 1..<curve.length() {
      let (a, b) = (curve[i - 1], curve[i])
      let ab = b - a
      let ax = x - a
      let len2 = ab.len() * ab.len()
      let t = if len2 > 0.0 {
        clamp01((ax.x * ab.x + ax.y * ab.y + ax.z * ab.z) / len2)
      } else {
        0.0
      }
      let d = (a.lerp(b, t) - x).len()
      if best is Some((_, _, e)) && !(d < e) {
        continue
      }
      best = Some((i - 1, t, d))
    }
    if best is Some((i, t, _)) {
      placed.push((i, t, x))
    }
  }
  let order = Array::makei(placed.length(), i => i)
  order.sort_by((i, j) => {
    let (p, q) = (placed[i], placed[j])
    let c = p.0.compare(q.0)
    if c != 0 {
      return c
    }
    let c = p.1.compare(q.1)
    if c != 0 {
      c
    } else {
      i.compare(j)
    }
  })
  let out = []
  let mut next = 0
  for i, p in curve {
    out.push(p)
    while next < order.length() && placed[order[next]].0 == i {
      out.push(placed[order[next]].2)
      next += 1
    }
  }
  out
}

///|
/// Held to 0 and 1; NaN stays.
fn clamp01(t : Double) -> Double {
  if t < 0.0 {
    0.0
  } else if t > 1.0 {
    1.0
  } else {
    t
  }
}

///|
/// Put every pierced point where the other sketch's curve crosses this plane.
/// It is held there, so the solve keeps it.
fn Sketch::place_pierced_points(self : Sketch) -> Unit {
  for c in self.constraints {
    if c.kind is Pierce(p~, plane~, world~, ..) &&
      pierce_point_world(plane, world) is Some(at) &&
      self.points.get(p) is Some(point) {
      point.pos = at
    }
  }
}
