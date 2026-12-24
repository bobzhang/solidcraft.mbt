// Ported from crates/kernel-solidcore/src/topo.rs (`seam_flags`) and
// crates/kernel-solidcore/src/smooth_edges.rs (`tangent_joins` and the creases): which edges a
// person sees as edges, and across which the faces go on tangentially.

///|
/// How the faces at an edge meet.
#derive(Eq, @debug.Debug)
pub(all) struct EdgeJoin {
  /// Only a seam of one curved surface: no edge to a person.
  seam : Bool
  /// The faces share a tangent plane all along it, and it isn't an authored split.
  tangent : Bool
}

///|
/// The stations along an edge between its ends (`STATIONS`).
const JOIN_STATIONS : Int32 = 8

///|
/// The largest angle between two faces' normals that counts as tangent: half a degree
/// (`ANGLE`).
const JOIN_ANGLE : Double = 0.5 * 3.141592653589793 / 180.0

///|
/// The angle rounding alone can put between two unit normals of one tangent plane
/// (`ROUNDOFF`).
const JOIN_ROUNDOFF : Double = 1.0e-12

///|
/// A face at a station: its point, its normal out of the material and its largest curvature.
priv struct JoinStation {
  point : Vec3
  normal : Vec3
  curvature : Double?
}

///|
/// How the faces meet at every edge of `brep`, in its order. `size` is the body's size
/// (`Body::size`), `keep` the lines faces were split along on purpose.
pub fn edge_joins(
  brep : @brep.Brep,
  size : Double,
  keep : ArrayView[Array[Vec3]],
) -> Array[EdgeJoin] raise CountError {
  check_indices(brep)
  let faces = Faces::of(brep, fmax(size * 1.0e-4, 1.0e-6) * 10.0)
  let forward : Array[Bool?] = Array::make(brep.faces.length(), None)
  for shell in brep.shells {
    if shell is Faces(faces~, ..) {
      for f in faces {
        if forward.get(f.face) is Some(None) {
          forward[f.face] = Some(f.forward)
        }
      }
    }
  }
  let curved = (f : Int32) => !(faces.surfs[f] is Some(Plane(..)))
  brep.edges.mapi((e, edge) => {
    let used : Array[Int32] = []
    for u in edge.uses {
      if !used.contains(u.face) {
        used.push(u.face)
      }
    }
    let one_surface = match used {
      [x, y] => curved(x) && faces.same(x, y)
      [x] => edge.uses.length() == 2 && curved(x)
      _ => false
    }
    let (crease, tangent) = if !keep.is_empty() &&
      on_split_line(edge_points(edge), keep) {
      (true, false)
    } else {
      join_of(brep, forward, e)
    }
    { seam: one_surface && !crease, tangent, }
  })
}

///|
/// Whether the two uses of edge `e` meet at a crease somewhere, and whether tangentially
/// everywhere.
fn join_of(
  brep : @brep.Brep,
  forward : Array[Bool?],
  e : Int32,
) -> (Bool, Bool) {
  let unknown = (false, false)
  let edge = brep.edges[e]
  guard edge.uses is [first, second] else { return unknown }
  let side = (u : @brep.EdgeUseRef) => {
    guard brep.faces.get(u.face) is Some(face) &&
      face.loops.get(u.loop_) is Some(Edges(edges~)) &&
      edges.get(u.position) is Some(used) &&
      used.edge == e &&
      forward.get(u.face) is Some(Some(out)) else {
      return None
    }
    Some((face.parameters(), out, used.pcurve))
  }
  guard side(first) is Some(a) && side(second) is Some(b) else {
    return unknown
  }
  let (t0, t1) = edge.interval
  if !(t0.is_finite() && t1.is_finite() && t0 < t1) {
    return unknown
  }
  let curve = edge.parameters()
  let mut measured = false
  let mut crease = false
  let mut tangent = true
  for k in 0..<(JOIN_STATIONS + 2) {
    let end = k >= JOIN_STATIONS
    let t = if k == JOIN_STATIONS {
      t0
    } else if end {
      t1
    } else {
      t0 + (t1 - t0) * (k.to_double() + 0.5) / JOIN_STATIONS.to_double()
    }
    let sa = join_station(a.0, a.1, a.2, t)
    let sb = join_station(b.0, b.1, b.2, t)
    let (sa, sb) = match (sa, sb) {
      (Some(Some(sa)), Some(Some(sb))) => (sa, sb)
      (Some(_), Some(_)) => continue
      _ => if end { continue } else { return unknown }
    }
    let angle = @det.atan2(
      sa.normal.cross(sb.normal).len(),
      sa.normal.dot(sb.normal),
    )
    if !angle.is_finite() {
      return unknown
    }
    measured = true
    tangent = tangent && angle <= JOIN_ANGLE
    let off = match curve_point(curve, t) {
      Some(c) =>
        fmax(fmax(sa.point.dist(c), sb.point.dist(c)), sa.point.dist(sb.point))
      None => edge.tolerance
    }
    if (sa.curvature, sb.curvature) is (Some(ka), Some(kb)) &&
      angle > off * (ka + kb) + JOIN_ROUNDOFF {
      crease = true
    }
    if angle > JOIN_ANGLE {
      crease = true
    }
  }
  if measured {
    (crease, tangent)
  } else {
    unknown
  }
}

///|
/// A surface where its pcurve runs at `t`; `Some(None)` where its normal is undefined, `None`
/// where it doesn't evaluate.
fn join_station(
  surface : @brep.Surface,
  forward : Bool,
  pcurve : @brep.Curve2,
  t : Double,
) -> JoinStation?? {
  let at = match pcurve {
    Spline(knots~, points~) =>
      spline_derivs(knots, points, q => { x: q.x, y: q.y, z: 0.0, w: 1.0, }, t)
    RationalSpline(knots~, homogeneous~) =>
      spline_derivs(
        knots,
        homogeneous,
        q => { x: q.x, y: q.y, z: 0.0, w: q.z, },
        t,
      )
  }
  guard at is Some((uv, _)) &&
    surface_derivs(surface, uv.x, uv.y) is Some((point, su, sv)) else {
    return None
  }
  let n = su.cross(sv)
  if !(n.len() > 1.0e-9 * su.len() * sv.len()) {
    return Some(None)
  }
  guard n.normalized() is Some(unit) else { return Some(None) }
  Some(
    Some({
      point,
      normal: if forward {
        unit
      } else {
        -unit
      },
      curvature: largest_curvature(surface, point),
    }),
  )
}

///|
/// The larger principal curvature's size of an analytic surface at a point of it.
fn largest_curvature(surface : @brep.Surface, p : Vec3) -> Double? {
  let from_axis = (f : @brep.Frame) => {
    let z = f.x_axis.cross(f.y_axis)
    let d = p - f.origin
    (d - z.scale(d.dot(z))).len()
  }
  let k = match surface {
    Plane(..) | PlaneThrough(..) => 0.0
    Cylinder(radius~, ..) | Sphere(radius~, ..) => 1.0 / radius.abs()
    Cone(frame~, half_angle~, ..) =>
      @det.cos(half_angle).abs() / from_axis(frame)
    Torus(frame~, major_radius~, minor_radius~, ..) => {
      let ring = from_axis(frame)
      let round = (ring - major_radius).abs() / (minor_radius.abs() * ring)
      fmax(1.0 / minor_radius.abs(), round)
    }
    _ => return None
  }
  if k.is_finite() {
    Some(k)
  } else {
    None
  }
}
