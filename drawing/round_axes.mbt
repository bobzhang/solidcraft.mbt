// Ported from crates/feature-drawing/src/round_axes.rs: the axes of a body's round features that a
// view sees from the side. A round feature is the cylinder and cone faces on one axis that
// together go more than half round it.

///|
const MAX_ROUND_FACES : Int32 = 4096

///|
const MAX_AXIS_POINTS : Int32 = 1000000

///|
/// How far past half a turn the faces go: a slot's end is exactly half a turn.
const OVER_HALF : Double = 1.0e-6

///|
/// One round feature's axis from end to end, and its edges that are circles round it.
priv struct RoundAxis {
  ends : (Vec3, Vec3)
  rims : Array[Int32]
}

///|
fn off_axis(p : Vec3, q : Vec3, axis : Vec3) -> Double {
  let d = p - q
  (d - axis.scale(d.dot(axis))).len()
}

///|
/// The round features whose axes a view along `normal` sees from the side.
fn side_on_axes(
  brep : @brep.Brep,
  normal : Vec3,
) -> Array[RoundAxis] raise DrawingError {
  let refused = (why : String) => Invalid("automatic centre lines: \{why}")
  if brep.faces.length() > MAX_HOLE_FACES {
    raise refused("a body of more than 20000 faces")
  }
  guard normal.normalized() is Some(normal) && normal.is_finite() else {
    raise refused("the view's direction is zero or not finite")
  }
  let tol = if finite(brep.tolerance) && brep.tolerance > 0.0 {
    fmin(fmax(brep.tolerance, 1.0e-9), 1.0e-3) * 10.0
  } else {
    1.0e-5
  }
  let mut rounds = 0
  let groups : Array[(Vec3, Vec3, Array[Int32])] = []
  for i, face in brep.faces {
    let frame = match face.surface {
      Cylinder(frame~, radius~) if finite(radius) && radius > 0.0 => frame
      Cone(frame~, radius_at_origin~, half_angle~) if finite(radius_at_origin) &&
        finite(half_angle) => frame
      _ => continue
    }
    guard frame_axis(frame) is Some((point, axis)) else { continue }
    rounds += 1
    if rounds > MAX_ROUND_FACES {
      raise refused("a body of more than 4096 cylinder and cone faces")
    }
    match
      groups
      .iter()
      .find_first(g => {
        g.1.dot(axis).abs() > SAME_WAY && off_axis(point, g.0, g.1) <= tol
      }) {
      Some(group) => group.2.push(i)
      None => groups.push((point, axis, [i]))
    }
  }
  let budget = Ref(MAX_AXIS_POINTS)
  let out = []
  for group in groups {
    let (point, axis, faces) = group
    if axis.dot(normal).abs() <= SEEN_EDGE_ON &&
      axis_reach(brep, point, axis, faces, tol, budget) is Some(found) {
      out.push(found)
    }
  }
  if budget.val < 0 {
    raise refused("a body with more curve points than a scan reads")
  }
  out
}

///|
/// The feature `faces` make on an axis; none when they go no more than half round it, or have no
/// length along it.
fn axis_reach(
  brep : @brep.Brep,
  point : Vec3,
  axis : Vec3,
  faces : Array[Int32],
  tol : Double,
  budget : Ref[Int32],
) -> RoundAxis? {
  let x = axis.any_perp()
  let y = axis.cross(x)
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  let angles = []
  let widen = (from : Double, to : Double) => {
    lo = fmin(lo, from)
    hi = fmax(hi, to)
  }
  let see = (p : Vec3, along : Bool) => {
    budget.val -= 1
    if budget.val >= 0 {
      let d = p - point
      let t = d.dot(axis)
      if along {
        widen(t, t)
      }
      if (d - axis.scale(t)).len() > tol {
        angles.push(@det.atan2(d.dot(y), d.dot(x)))
      }
    }
  }
  // A circle or an ellipse reaches as far along the axis as the whole of it does.
  let conic = (edge : @brep.Edge, centre : Vec3, u : Vec3, v : Vec3) => {
    let mid = (centre - point).dot(axis)
    let half = @det.hypot(u.dot(axis), v.dot(axis))
    if finite(mid) && finite(half) {
      widen(mid - half, mid + half)
    }
    if edge.nurbs is Some(form) {
      for p in hull(form) {
        see(p, false)
      }
    } else {
      let (t0, t1) = edge.interval
      if finite(t0) && finite(t1) {
        for k in 1..<4 {
          let t = t0 + (t1 - t0) * k.to_double() / 4.0
          see(centre + u.scale(@det.cos(t)) + v.scale(@det.sin(t)), false)
        }
      }
    }
  }
  let mut whole = false
  let rims = []
  for face in faces {
    for one in edge_uses(brep.faces[face]) {
      if one.1 >= 2 {
        whole = true
      }
      guard brep.edges.get(one.0) is Some(edge) else { continue }
      for v in [edge.vertices.0, edge.vertices.1] {
        if brep.vertices.get(v) is Some(vertex) && vertex.point.is_finite() {
          see(vertex.point, true)
        }
      }
      match edge.curve {
        Circle(frame~, radius~) => {
          if frame_axis(frame) is Some((_, n)) &&
            n.dot(axis).abs() > SAME_WAY &&
            off_axis(frame.origin, point, axis) <= tol &&
            !rims.contains(one.0) {
            rims.push(one.0)
          }
          conic(
            edge,
            frame.origin,
            frame.x_axis.scale(radius),
            frame.y_axis.scale(radius),
          )
        }
        Ellipse(frame~, radii~) =>
          conic(
            edge,
            frame.origin,
            frame.x_axis.scale(radii.0),
            frame.y_axis.scale(radii.1),
          )
        SurfaceIntersection(leader~, tolerance~, ..) => {
          for p in hull(leader) {
            see(p, true)
          }
          if finite(tolerance) && tolerance >= 0.0 {
            lo -= tolerance
            hi += tolerance
          }
        }
        curve =>
          for p in hull(curve) {
            see(p, true)
          }
      }
    }
  }
  if (!whole && !past_half_turn(angles)) ||
    !(finite(lo) && finite(hi) && hi - lo > tol) {
    return None
  }
  Some({ ends: (point + axis.scale(lo), point + axis.scale(hi)), rims, })
}

///|
/// The points whose hull holds a polyline or a spline.
fn hull(curve : @brep.Curve) -> Array[Vec3] {
  match curve {
    Polyline(points~) | Spline(points~, ..) => points.filter(p => p.is_finite())
    RationalSpline(homogeneous~, ..) =>
      homogeneous.filter_map(h => {
        if !(finite(h.w) && h.w > 0.0) {
          return None
        }
        let p = vec3(h.x / h.w, h.y / h.w, h.z / h.w)
        if p.is_finite() {
          Some(p)
        } else {
          None
        }
      })
    _ => []
  }
}

///|
/// Whether points at these angles round an axis go more than half round it.
fn past_half_turn(angles : Array[Double]) -> Bool {
  angles.sort_by((a, b) => a.compare(b))
  guard angles is [first, .., last] else { return false }
  let mut widest = first + TAU - last
  for i in 1..<angles.length() {
    widest = fmax(widest, angles[i] - angles[i - 1])
  }
  TAU - widest > PI + OVER_HALF
}
