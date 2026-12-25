// Faces of a sheet turned over: `reverse_faces` of crates/kernel-solidcore/src/surfaces.rs and
// its check in crates/kernel-solidcore/src/checks.rs.

///|
/// The sheet `body` with the faces for which `chosen` holds turned over, so that they face the
/// other way. Operand 0 is `body`, every face its own (`Kept`). `solid` tells that the body is
/// no surface: its faces face out and are not turned.
pub fn reverse_faces(
  body : @brep.Brep,
  solid : Bool,
  chosen : (Int32) -> Bool,
) -> Made raise SurfacesError {
  if solid {
    raise Refused("a solid's faces face out: unstitch it into surfaces first")
  }
  let net = Net::new(0.0)
  net.add(body, i => Some(same_face(0, i, Kept))) |> ignore
  for i, f in net.faces {
    if chosen(i) {
      f.forward = !f.forward
    }
  }
  net.made()
}

///|
/// A point of a face of the sheet `body`, and the way the face faces there: inside it, or for a
/// spline face in the middle of its surface.
pub fn facing_inside(
  body : @brep.Brep,
  face : Int32,
) -> (@values.Vec3, @values.Vec3) raise SurfacesError {
  let net = Net::of(body, 0)
  let f = at(net.faces, face)
  let (surface, domain) = (f.nurbs.unwrap_or(f.surface), f.domain)
  if surface is (Spline(_) | RationalSpline(_)) {
    let ((a, b), (c, d)) = domain
    let (p, du, dv) = surface_at(surface, (a + b) / 2.0, (c + d) / 2.0)
    let n = unit_of(du.cross(dv))
    return (p, if f.forward { n } else { -n })
  }
  let p = net.inner_point(f)
  (p, f.facing(p))
}
