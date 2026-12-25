// Untrim: the `SurfaceUntrim` arm of `crates/doc/src/eval_surface.rs`.

///|
const UNTRIM_SPAN_ONLY : String = "Untrim: the face isn't held as a cylinder, cone, sphere or torus, so a full outer boundary is restored to the face's span."

///|
/// A picked face restored towards its surface: a sheet of its own, or untrimmed where it is.
fn Run::surface_untrim_step(self : Run, f : Feature) -> Unit raise Failure {
  f.only("Untrim", [
    "face", "holes", "outer", "full", "in_place", "shown_pick", "face_names", "plain_face_names",
  ])
  guard field(f.fields, "face") is Some(Object(pick)) &&
    pick.get("body") is Some(String(name)) &&
    points_in(Some(Json::array([pick.get("point").unwrap_or(Json::null())])))
    is Some([point]) else {
    raise Invalid("damaged design: a face is not a body and a point")
  }
  let holes = match field(f.fields, "holes") {
    None => None
    holes => {
      guard points_in(holes) is Some(points) else {
        raise Failure::Invalid(
          "damaged design: `holes` is not a list of points",
        )
      }
      Some(points)
    }
  }
  guard self.find(name) is Some(at) else { raise Unknown("body `\{name}`") }
  let body = self.bodies[at]
  let in_place = is_on(f.fields, "in_place") && body.is_surface()
  let full = is_on(f.fields, "full")
  let outer : @surfaces.UntrimOuter = if !is_on(f.fields, "outer") {
    Kept
  } else if full {
    Full
  } else {
    Span
  }
  self.no_offsets()
  let source = if !in_place && is_on(f.fields, "shown_pick") {
    body.shape.at(self.seen_from(f, body))
  } else {
    body.shape
  }
  guard source.brep is Some(brep) else {
    raise NotCovered("`\{name}`, which this step works on,")
  }
  let one = face_at(
    source,
    point,
    f.names("face_names").get(0).unwrap_or(""),
    nowhere="Untrim: no face of \{name} at [\{point.x}, \{point.y}, \{point.z}]",
  )
  // The halves of a round wall are one face to the original.
  let faces = @faces.same_surface(brep, [one]) catch {
    e => raise faces_failure(e, "finding a picked face:")
  }
  let round = brep.faces[one].surface
    is (Cylinder(..) | Cone(..) | Sphere(..) | Torus(..))
  let named = if in_place { name } else { self.new_name(f, 0) }
  let key = [
      "untrim",
      f.id.to_string(),
      source.revision.to_string(),
      keyed(faces),
      match holes {
        None => "all"
        Some(points) =>
          points.map(p => "\{bits(p.x)},\{bits(p.y)},\{bits(p.z)}").join(";")
      },
      match outer {
        Kept => "kept"
        Span => "span"
        Full => "full"
      },
      in_place.to_string(),
    ].join("|") +
    self.naming_key(named)
  let shape = self.one(key, () => {
    let made = @surfaces.untrim(
      brep,
      faces,
      holes,
      outer,
      in_place,
      exact_size(brep),
    ) catch {
      e => raise sheet_failure(e, "untrimming")
    }
    self.remade(f, named, made, [source])
  })
  if outer is Full && !round {
    self.notes.push(UNTRIM_SPAN_ONLY)
  }
  if in_place {
    self.change(at, shape)
    // a face made whole may close the surface: a solid then
    self.bodies[at] = { ..self.bodies[at], sheet: false, }
  } else {
    self.add(f, named, shape, not_final=body.missing())
  }
}
