///|
/// Where a plane that a design has saved outside its steps lies now, in the frame of the
/// component it is kept in: the plane of a canvas (`Document::canvas_plane_local` of
/// `crates/doc/src/canvas.rs`), which follows a face as a sketch on it does. With it, whether
/// the face it was on is gone from there, so that the plane is as it was saved.
pub fn Model::plane_at(
  self : Model,
  plane : Json,
  component~ : UInt64 = 0,
) -> Result[(@values.Plane, Bool), String] {
  let holder = { ..frame_of(component), name: "the canvas", kind: "canvas", }
  try {
    let at = self.run.plane(holder, Some(plane), 0)
    Ok((at.plane, at.left))
  } catch {
    NotCovered(_) => Err("finding its plane again isn't covered yet")
    why => Err(why.message())
  }
}
