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
