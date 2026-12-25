// `solidcore-ops/src/label.rs` (`form_turns`), the direction read from nearby points of the form.

///|
/// Whether a cylinder or cone face's NURBS form turns its normal against its surface's, which
/// points away from the axis, at the middle of its domain. `Some(false)` without a form; `None`
/// where the form does not evaluate, and for another surface.
pub fn form_turns(face : @brep.Face) -> Bool? {
  let frame = match face.surface {
    Cylinder(frame~, ..) | Cone(frame~, ..) => frame
    _ => return None
  }
  let net = match face.nurbs {
    None => return Some(false)
    Some(RationalSpline(u_knots~, v_knots~, homogeneous~)) =>
      Net::new(u_knots, v_knots, homogeneous)
    Some(Spline(u_knots~, v_knots~, points~)) =>
      Net::new(
        u_knots,
        v_knots,
        points.map(row => row.map(p => { x: p.x, y: p.y, z: p.z, w: 1.0, })),
      )
    _ => None
  }
  guard net is Some(net) else { return None }
  let ((u0, u1), (v0, v1)) = face.domain
  let (u, v) = (0.5 * (u0 + u1), 0.5 * (v0 + v1))
  let (hu, hv) = ((u1 - u0) * 1.0e-3, (v1 - v0) * 1.0e-3)
  guard net.eval(u, v) is Some(p) &&
    net.eval(u + hu, v) is Some(a) &&
    net.eval(u - hu, v) is Some(b) &&
    net.eval(u, v + hv) is Some(c) &&
    net.eval(u, v - hv) is Some(d) else {
    return None
  }
  let z = frame.x_axis.cross(frame.y_axis)
  let out = p - frame.origin
  let out = out - z.scale(out.dot(z) / z.dot(z))
  let along = (a - b).cross(c - d).dot(out)
  if along.abs() > 0.0 {
    Some(along < 0.0)
  } else {
    None
  }
}
