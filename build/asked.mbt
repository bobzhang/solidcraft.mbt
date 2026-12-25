// What a page needs to draw outlines of a body in a sketch, and to open such a sketch again.

///|
/// The names of its edges, in their order, as `Shown::edge_names` has them.
pub fn Body::edge_names(self : Body) -> Array[String] {
  match self.shape.brep {
    Some(brep) => edge_names(brep, self.shape.faces)
    None => []
  }
}

///|
/// The sketch of feature `id` as it follows the bodies now; None when it could not be built.
pub fn Model::sketch_now(self : Model, id : UInt64) -> @sketch.Sketch? {
  match self.run.sketches.get(id) {
    Some(Ok(solved)) => Some(solved.sketch)
    _ => None
  }
}

///|
/// Where Hole feature `id` drills now: each hole's start on the face it enters, with what the names
/// of its faces have for its sketch point (`point:p2:`, "" at a position), and the way they go. None
/// when it drilled nothing.
pub fn Model::hole_starts(
  self : Model,
  id : UInt64,
) -> (Array[(@values.Vec3, String)], @values.Vec3)? {
  self.run.hole_starts.get(id).map(made => (made.0.copy(), made.1))
}
