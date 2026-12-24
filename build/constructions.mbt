///|
/// A construction plane, axis or point where the design has it.
pub(all) enum Constructed {
  Plane(@values.Plane)
  /// A point of the axis, and which way it runs.
  Axis(@values.Vec3, @values.Vec3)
  Point(@values.Vec3)
}

///|
/// The construction geometry of the features before the marker, by the feature that made it,
/// carried along with the bodies it was built on and where its component is placed.
pub fn Model::constructions(self : Model) -> Array[(UInt64, Constructed)] {
  let out = []
  for i, f in self.results {
    guard i < self.marker else { break }
    guard self.run.constructs.get(f.id) is Some(made) else { continue }
    let at = self.run.document.component_transform(made.component)
    match made.geometry {
      Flat(flat) =>
        if at.plane(flat.plane) is Some(plane) {
          out.push((f.id, Constructed::Plane(plane)))
        }
      Axis(line, _) =>
        out.push((f.id, Axis(at.point(line.origin), at.vector(line.dir))))
      Spot(p) => out.push((f.id, Point(at.point(p))))
    }
  }
  out
}

///|
/// The names of its edges, in their order: `<face A>|<face B>`, numbered when repeated.
pub fn Shown::edge_names(self : Shown) -> Array[String] {
  match self.brep {
    Some(brep) => edge_names(brep, self.faces)
    None => []
  }
}

///|
/// The middle of its flat face `face`, by its area; `None` for another face.
pub fn Shown::face_middle(self : Shown, face : Int32) -> @values.Vec3? {
  guard self.brep is Some(brep) && face >= 0 && face < brep.faces.length() else {
    return None
  }
  Some(flat_middle(brep, [face])) catch {
    _ => None
  }
}

///|
/// Where the construction `id` was picked on, for drawing it near there; `None` when it follows
/// from planes and numbers alone.
pub fn Model::construction_spot(self : Model, id : UInt64) -> @values.Vec3? {
  guard self.run.document.feature(id) is Some(f) else { return None }
  let of = f.fields.get("plane").unwrap_or(f.fields.get("def").unwrap_or(null))
  // An offset plane has its origin where it belongs.
  guard !(of is Object({ "type": String("offset"), .. })) &&
    picked_at(of) is Some(at) else {
    return None
  }
  Some(self.run.document.component_transform(f.component).point(at))
}

///|
/// The first place picked in a saved plane, axis or point.
fn picked_at(json : Json) -> @values.Vec3? {
  match json {
    Object(fields) => {
      for name in ["at", "axis_origin"] {
        if fields.get(name)
          is Some(Array([Number(x, ..), Number(y, ..), Number(z, ..)])) {
          return Some({ x, y, z, })
        }
      }
      fields
      .values()
      .find_first(inner => inner is Object(_) && picked_at(inner) is Some(_))
      .bind(picked_at)
    }
    _ => None
  }
}
