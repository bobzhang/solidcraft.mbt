///|
/// Area, area centroid and a shared facet direction for a mesh body measured as
/// one face. The direction uses the legacy angular test on facet normals.
/// `None` if stopped, if a triangle names a missing corner, or if the area or
/// centroid is not finite.
pub fn faceted_area_properties(
  points : ArrayView[@values.Vec3],
  triangles : ArrayView[Triangle],
  stopped : () -> Bool,
) -> (Double, @values.Vec3, @values.Vec3?)? {
  let zero = @values.vec3_zero
  let mut area = 0.0
  let mut first_moment = zero
  let mut normal = zero
  let mut one_direction = true
  for t in triangles {
    if stopped() {
      return None
    }
    guard (item(points, t.0), item(points, t.1), item(points, t.2))
      is (Some(a), Some(b), Some(c)) else {
      return None
    }
    let doubled = cross(b - a, c - a)
    let triangle_area = length(doubled) * 0.5
    area += triangle_area
    first_moment = first_moment + (a + b + c).scale(triangle_area / 3.0)
    if normalized(doubled) is Some(n) {
      if normal == zero {
        normal = n
      } else if dot(normal, n) < 1.0 - 1.0e-6 {
        one_direction = false
      }
    }
  }
  let centroid = if area > 0.0 { first_moment.over(area) } else { zero }
  guard @values.is_finite(area) && centroid.is_finite() else { return None }
  let direction = if one_direction && normal != zero {
    Some(normal)
  } else {
    None
  }
  Some((area, centroid, direction))
}

///|
/// Volume and centroidal inertia of a uniformly filled triangle mesh at unit
/// density.
#derive(Eq, Debug)
pub(all) struct MeshMassProperties {
  /// Enclosed volume, independent of winding.
  volume : Double
  /// Center of mass in the input coordinates.
  centroid : @values.Vec3
  /// Inertia about the center of mass, in the input axes: three rows of three.
  inertia : Array[Array[Double]]
}

///|
/// Integrate over an indexed mesh whose edges each occur once in both
/// directions. `None` for missing vertices, non-finite results or volume at
/// most 1e-12.
pub fn closed_mesh_mass_properties(
  points : ArrayView[@values.Vec3],
  triangles : ArrayView[Triangle],
) -> MeshMassProperties? {
  // Using a corner keeps both the tetrahedra and the parallel-axis correction
  // on the scale of the part, however far it lies from the coordinate origin.
  guard triangles is [head, ..] && item(points, head.0) is Some(origin) else {
    return None
  }
  let edges : Map[(UInt32, UInt32), Unit] = Map([])
  let mut six = 0.0
  let mut first = @values.vec3_zero
  let second = Array::makei(3, _ => Array::make(3, 0.0))
  for t in triangles {
    let (i, j, k) = t
    for edge in [(i, j), (j, k), (k, i)] {
      if edges.contains(edge) {
        return None
      }
      edges[edge] = ()
    }
    guard (item(points, i), item(points, j), item(points, k))
      is (Some(a), Some(b), Some(c)) else {
      return None
    }
    let a = a - origin
    let b = b - origin
    let c = c - origin
    let det = dot(a, cross(b, c))
    let sum = a + b + c
    six += det
    first = first + sum.scale(det)
    // Integral of x xᵀ over (0,a,b,c) = det/120 · (Σ p pᵀ + sum sumᵀ).
    let axes = [
      [a.x, b.x, c.x, sum.x],
      [a.y, b.y, c.y, sum.y],
      [a.z, b.z, c.z, sum.z],
    ]
    for r in 0..<3 {
      let v = axes[r]
      for s in 0..<3 {
        let w = axes[s]
        second[r][s] += det /
          120.0 *
          (v[0] * w[0] + v[1] * w[1] + v[2] * w[2] + v[3] * w[3])
      }
    }
  }
  let volume = six.abs() / 6.0
  if !@values.is_finite(volume) || volume <= 1.0e-12 {
    return None
  }
  for edge, _ in edges {
    if !edges.contains((edge.1, edge.0)) {
      return None
    }
  }
  let local_center = first.over(4.0 * six)
  let c = [local_center.x, local_center.y, local_center.z]
  let sign = if six < 0.0 { -1.0 } else { 1.0 }
  for r in 0..<3 {
    for s in 0..<3 {
      second[r][s] = sign * second[r][s] - volume * c[r] * c[s]
    }
  }
  let xx = second[0][0]
  let xy = second[0][1]
  let xz = second[0][2]
  let yy = second[1][1]
  let yz = second[1][2]
  let zz = second[2][2]
  let inertia = [[yy + zz, -xy, -xz], [-xy, xx + zz, -yz], [-xz, -yz, xx + yy]]
  let centroid = origin + local_center
  if centroid.is_finite() &&
    inertia.all(row => row.all(v => @values.is_finite(v))) {
    Some({ volume, centroid, inertia, })
  } else {
    None
  }
}

///|
/// Signed volume and volume centroid of a surface that is closed once its
/// corners are matched by position (so a mesh welded or not): every edge is met
/// as often the other way round. It is measured from a corner of one of its
/// triangles, on the scale of the part. The volume is negative when the surface
/// faces inwards; the centroid is `None` where the volume is too small to place
/// one. A triangle with a missing vertex is left out. `None` for an open
/// surface, one with no triangles, or a non-finite result.
pub fn closed_surface_volume(
  points : ArrayView[@values.Vec3],
  triangles : ArrayView[Triangle],
) -> (Double, @values.Vec3?)? {
  let mut origin = None
  let edges = Map([])
  let mut six = 0.0
  let mut first = @values.vec3_zero
  for t in triangles {
    guard (item(points, t.0), item(points, t.1), item(points, t.2))
      is (Some(a), Some(b), Some(c)) else {
      continue
    }
    let from = match origin {
      Some(o) => o
      None => {
        origin = Some(a)
        a
      }
    }
    let (ka, kb, kc) = (bits(a), bits(b), bits(c))
    for side in [(ka, kb), (kb, kc), (kc, ka)] {
      edges[side] = edges.get(side).unwrap_or(0) + 1
      let back = (side.1, side.0)
      edges[back] = edges.get(back).unwrap_or(0) - 1
    }
    let a = a - from
    let b = b - from
    let c = c - from
    let det = dot(a, cross(b, c))
    six += det
    first = first + (a + b + c).scale(det)
  }
  guard origin is Some(origin) else { return None }
  let volume = six / 6.0
  if !@values.is_finite(volume) {
    return None
  }
  for _, n in edges {
    if n != 0 {
      return None
    }
  }
  let centroid = if six.abs() > 1.0e-12 {
    Some(origin + first.over(4.0 * six))
  } else {
    None
  }
  Some((volume, centroid))
}
