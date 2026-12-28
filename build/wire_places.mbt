///|
/// Where the planes of the model that 3D curves of the sketch `f`, which lies in `plane`, are held to
/// are now, and why one can't be told. Ported from `refresh_wire_targets` and
/// `resolve_model_plane` of `crates/doc/src/project.rs`.
fn Run::wire_places(
  self : Run,
  f : Feature,
  plane : @values.Plane,
) -> (@sketch.WirePlaces, Array[String]) {
  let places : @sketch.WirePlaces = { plane: Some(plane), planes: Map([]), }
  let lost = []
  guard f.fields.get("sketch") is Some(Object(sketch)) else {
    return (places, lost)
  }
  for law in list_in(sketch, "wire_constraints") {
    guard law is Object(law) &&
      text_in(law, "id") is Some(id) &&
      law.get("plane") is Some(Object(held)) &&
      held.get("source") is Some(Object(source)) else {
      continue
    }
    try {
      places.planes[id] = self.wire_plane(f, source, text_in(held, "face_name"))
    } catch {
      e => lost.push("3D constraint \{id}: \{e.message()}")
    }
  }
  (places, lost)
}

///|
fn Run::wire_plane(
  self : Run,
  f : Feature,
  source : Map[String, Json],
  face : String?,
) -> @values.Plane raise Failure {
  match text_in(source, "type") {
    Some("plane") =>
      self.plane(
        f,
        Some({
          "type": "origin",
          "name": source.get("name").unwrap_or(Json::null()),
        }),
        0,
      ).plane
    Some("construction_plane") => {
      let at = self.plane(
        f,
        Some({
          "type": "construction",
          "feature": source.get("feature").unwrap_or(Json::null()),
        }),
        0,
      )
      if at.stored || at.left {
        raise NotCovered("following the plane")
      }
      at.plane
    }
    Some("face") => {
      let body = text_in(source, "body").unwrap_or("")
      guard face is Some(name) else {
        raise Invalid("the face of \{body} has no name to find it by")
      }
      guard self.bodies.search_by(b => b.name == body) is Some(b) &&
        self.seen_from(f, self.bodies[b]).is_identity() else {
        raise NotCovered("a 3D curve held to a face of another component")
      }
      let finder = FaceFinder::new(self, f)
      guard finder.locate(
          Some(b),
          face_written_now(name),
          vector_in(source, "at"),
        )
        is At(found, i) &&
        found == b else {
        raise Invalid("the planar face \{name} of \{body} no longer exists")
      }
      let brep = finder.table(b).brep
      guard flat_face(brep.faces[i].surface) is Some((at, n)) else {
        raise Invalid("the planar face \{name} of \{body} no longer exists")
      }
      let out = if looks_out(brep, brep.faces[i]) is Some(false) {
        -n
      } else {
        n
      }
      guard perpendicular(out) is Some(x) else {
        raise Invalid("the planar face \{name} of \{body} has no direction")
      }
      { origin: at, x, y: out.cross(x), }
    }
    _ => raise NotCovered("a 3D curve held to this")
  }
}
