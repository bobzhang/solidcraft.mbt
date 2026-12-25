// The value of a dimension for other uses than its text, such as a tolerance stack.

///|
/// What a dimension measures.
pub struct Reading {
  /// In millimetres, or in radians of an angle; of a set, from its first point to its last or
  /// farthest.
  value : Double
  /// Of a chain, a baseline or an ordinate set, each distance.
  members : Array[Double]
  is_angle : Bool
}

///|
/// The ids of its dimensions, in the order they are stored.
pub fn Drawing::dimensions(self : Drawing) -> Array[UInt64] {
  let out = []
  for json in self.stored("dimensions") {
    if json is Object(fields) &&
      (Some(as_id(needed(fields, "id"))) catch { _ => None }) is Some(id) {
      out.push(id)
    }
  }
  out
}

///|
/// What dimension `id` measures of the bodies as they are now, never the text put in its place.
/// One whose edges can't be told by their names alone isn't read.
pub fn Drawing::read_dimension(
  self : Drawing,
  id : UInt64,
  bodies : Bodies,
) -> Reading raise DrawingError {
  for json in self.stored("dimensions") {
    guard json is Object(fields) &&
      (Some(as_id(needed(fields, "id"))) catch { _ => None }) is Some(own) &&
      own == id else {
      continue
    }
    let d = Dimension::read(json)
    let view = self.resolve(d.view)
    let found = self.source_bodies(view, () => Ok(bodies)).measured(d, view)
    if found.by_size || found.by_place {
      raise Invalid(
        "what it measures can't be told for certain: place the dimension anew",
      )
    }
    return {
      value: found.value,
      members: found.members,
      is_angle: d.kind.is_angle(),
    }
  }
  raise Invalid("no dimension \{encode_id(id)}")
}
