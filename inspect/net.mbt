// The control points of the spline surface a face lies on. Ported from
// crates/kernel-api/src/nets.rs and, of solidcore, solidcore-ops/src/surface_cvs.rs and
// solidcore-kernel/src/nurbs/b_spline_surface/net_ties.rs.

///|
/// The control net of the whole surface a face lies on, also where the face is less than it.
pub struct ControlNet {
  degree : (Int32, Int32)
  knots : (Array[Double], Array[Double])
  /// By their place along u, then along v.
  points : Array[Array[@values.Vec3]]
  /// Laid out as the points; none where the surface isn't rational.
  weights : Array[Array[Double]]?
  /// Where the surface runs: along u, along v.
  domain : ((Double, Double), (Double, Double))
  /// Whether the surface begins and ends at its outer points, along u and v.
  clamped : (Bool, Bool)
  /// The face is only part of its surface.
  trimmed : Bool
  /// Whether the face looks to where the surface's own normal points.
  forward : Bool?
  /// The points that are one point, as at a seam or a pole.
  ties : Array[Array[(Int32, Int32)]]
}

///|
/// The most control points of a face's net.
pub const MOST_NET_POINTS : Int32 = 65536

///|
/// The net of a face that lies on a spline surface. Others have none.
pub fn control_net(body : @brep.Brep, face : Int32) -> ControlNet raise Refused {
  guard body.faces.get(face) is Some(f) else {
    raise Refused("There is no face \{face}.")
  }
  let (u, v, points, weights) = match (f.surface, f.nurbs) {
    (Spline(u_knots~, v_knots~, points~), None) =>
      (u_knots, v_knots, points, None)
    (RationalSpline(u_knots~, v_knots~, homogeneous~), None) => {
      let points = homogeneous.map(row => {
        row.map(h => {
          guard h.project() is Some(p) else {
            raise Refused("The face's surface could not be read.")
          }
          p
        })
      })
      (
        u_knots,
        v_knots,
        points,
        Some(homogeneous.map(row => row.map(h => h.w))),
      )
    }
    (surface, _) =>
      raise Refused(
        "The face is \{kind_of(surface)}, not a spline surface, so it has no control net.",
      )
  }
  let nu = points.length()
  let nv = match points.get(0) {
    Some(row) => row.length()
    None => 0
  }
  let p = u.length() - nu - 1
  let q = v.length() - nv - 1
  if nv < 1 ||
    p < 1 ||
    q < 1 ||
    nu <= p ||
    nv <= q ||
    points.iter().any(row => row.length() != nv) {
    raise Refused("The face's surface could not be read.")
  }
  if nu.to_int64() * nv.to_int64() > MOST_NET_POINTS.to_int64() {
    raise Refused(
      "The control net has \{nu.to_int64() * nv.to_int64()} points, more than the \{MOST_NET_POINTS} shown.",
    )
  }
  let domain = ((u[p], u[nu]), (v[q], v[nv]))
  let ends = (knots : Array[Double], degree : Int32) => {
    let last = knots.length() - 1
    knots[:degree + 1].iter().all(k => k == knots[0]) &&
    knots[last - degree:].iter().all(k => k == knots[last])
  }
  let clamped = (ends(u, p), ends(v, q))
  {
    degree: (p, q),
    knots: (u, v),
    points,
    weights,
    domain,
    clamped,
    trimmed: is_trimmed(f, domain),
    forward: sense_of(body, face),
    ties: tied(points, clamped, body.tolerance),
  }
}

///|
fn kind_of(surface : @brep.Surface) -> String {
  match surface {
    Plane(..) | PlaneThrough(..) => "a plane"
    Cylinder(..) => "a cylinder"
    Cone(..) => "a cone"
    Sphere(..) | BallPatch(..) => "a sphere"
    Torus(..) => "a torus"
    Spline(..) | RationalSpline(..) => "on a simpler surface"
    PlacedRevolution(..) => "a turned surface"
    Blend(..) => "a blend"
    Sweep(..) => "a swept surface"
  }
}

///|
/// Whether the face is less than its surface: its sides are not the surface's.
fn is_trimmed(
  f : @brep.Face,
  domain : ((Double, Double), (Double, Double)),
) -> Bool {
  if f.domain != domain {
    return true
  }
  guard f.loops is [Edges(edges~)] else { return true }
  let ((u0, u1), (v0, v1)) = domain
  edges
  .iter()
  .any(used => {
    guard used.pcurve is Spline(points~, ..) else { return true }
    !(points.iter().all(p => p.x == u0) ||
    points.iter().all(p => p.x == u1) ||
    points.iter().all(p => p.y == v0) ||
    points.iter().all(p => p.y == v1))
  })
}

///|
fn sense_of(body : @brep.Brep, face : Int32) -> Bool? {
  for shell in body.shells {
    if shell is Faces(faces~, ..) &&
      faces.iter().find_first(u => u.face == face) is Some(used) {
      return Some(used.forward)
    }
  }
  None
}

///|
/// The points of a net that are one: the two sides of a seam, and the row of a pole.
fn tied(
  points : Array[Array[@values.Vec3]],
  clamped : (Bool, Bool),
  tolerance : Double,
) -> Array[Array[(Int32, Int32)]] {
  let nu = points.length()
  let nv = points[0].length()
  let same = (a : (Int32, Int32), b : (Int32, Int32)) => {
    (points[a.0][a.1] - points[b.0][b.1]).len() <= tolerance
  }
  let groups : Array[Array[(Int32, Int32)]] = []
  let tie = (a : (Int32, Int32), b : (Int32, Int32)) => {
    let i = groups.search_by(g => g.contains(a))
    let j = groups.search_by(g => g.contains(b))
    match (i, j) {
      (None, None) => groups.push([a, b])
      (Some(i), None) => groups[i].push(b)
      (None, Some(j)) => groups[j].push(a)
      (Some(i), Some(j)) =>
        if i != j {
          let (low, high) = if i < j { (i, j) } else { (j, i) }
          groups[low].append(groups.remove(high))
        }
    }
  }
  let sides : Array[(Array[(Int32, Int32)], Array[(Int32, Int32)])] = []
  if clamped.0 && nu > 1 {
    sides.push(
      (Array::makei(nv, j => (0, j)), Array::makei(nv, j => (nu - 1, j))),
    )
  }
  if clamped.1 && nv > 1 {
    sides.push(
      (Array::makei(nu, i => (i, 0)), Array::makei(nu, i => (i, nv - 1))),
    )
  }
  for side in sides {
    let (first, last) = side
    if first.iter().zip(last.iter()).all(p => same(p.0, p.1)) {
      for i, a in first {
        tie(a, last[i])
      }
    }
  }
  for side in sides {
    for line in [side.0, side.1] {
      if line.length() > 1 && line[1:].iter().all(p => same(line[0], p)) {
        for p in line[1:] {
          tie(line[0], p)
        }
      }
    }
  }
  for g in groups {
    g.sort()
  }
  groups.sort_by((a, b) => a[0].compare(b[0]))
  groups
}
