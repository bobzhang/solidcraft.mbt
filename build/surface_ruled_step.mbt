// Ruled Surface: the `SurfaceRuled` arm of `crates/doc/src/eval_surface.rs`.

///|
/// The far curves a design saves: for each edge of the chain its handles, or none.
fn far_handles(f : Feature) -> Array[Array[@values.Vec3]?] raise Failure {
  let far : Array[Array[@values.Vec3]?] = []
  for json in list_in(f.fields, "far") {
    match json {
      Null => far.push(None)
      json => {
        guard points_in(Some(json)) is Some(points) else {
          raise Failure::Invalid(
            "damaged design: `far` is not a list of points",
          )
        }
        far.push(Some(points))
      }
    }
  }
  far
}

///|
/// Strips ruled from a chain of a body's edges, a new surface body.
fn Run::surface_ruled_step(self : Run, f : Feature) -> Unit raise Failure {
  f.only("Ruled Surface", [
    "body", "edges", "distance", "mode", "angle", "direction", "flip", "corners",
    "face", "far", "stays_surface", "shown_pick", "face_names", "plain_face_names",
    "edge_names", "plain_edge_names",
  ])
  let distance = self.length_of(f, "distance")
  let direction = match field(f.fields, "direction") {
    None => None
    Some(_) => Some(vector_in(f.fields, "direction"))
  }
  let mode : @surfaces.RuledMode = match f.text("mode", "normal") {
    "normal" => Normal
    "tangent" => Tangent
    "angle" => {
      guard field(f.fields, "angle") is Some(_) else {
        raise Invalid("a ruled surface at an angle needs `angle`")
      }
      Angle(self.value_of(f.fields, "angle", Angle), direction)
    }
    "direction" => {
      guard direction is Some(d) else {
        raise Invalid("a ruled surface along a direction needs `direction`")
      }
      Direction(d)
    }
    other => raise Invalid("damaged design: a ruled surface's mode `\{other}`")
  }
  let corners : @surfaces.RuledCorners = match f.text("corners", "mitre") {
    "mitre" => Mitre
    "round" => Round
    other =>
      raise Invalid("damaged design: a ruled surface's corners `\{other}`")
  }
  let flip = is_on(f.fields, "flip")
  let far = far_handles(f)
  let picks = points_of(f, "edges")
  let name = f.text("body", "")
  guard self.find(name) is Some(at) else { raise Unknown("body `\{name}`") }
  let body = self.bodies[at]
  self.no_offsets()
  let source = if is_on(f.fields, "shown_pick") {
    body.shape.at(self.seen_from(f, body))
  } else {
    body.shape
  }
  guard source.brep is Some(brep) && EdgeTable::of(source) is Some(table) else {
    raise NotCovered("`\{name}`, which this step works on,")
  }
  let names = f.names("edge_names")
  let picks = picks.mapi((i, p) => {
    self.pick_now(f, [table], names.get(i).unwrap_or(""), p)
  })
  self.say_of_ends_at(brep, picks)
  let face = match field(f.fields, "face") {
    None => []
    Some(_) => {
      let one = face_at(
        source,
        vector_in(f.fields, "face"),
        f.names("face_names").get(0).unwrap_or(""),
      )
      // The halves of a round wall are one face to the original.
      @faces.same_surface(brep, [one]) catch {
        e => raise faces_failure(e, "finding a picked face:")
      }
    }
  }
  let named = self.new_name(f, 0)
  let written = (p : @values.Vec3) => "\{bits(p.x)},\{bits(p.y)},\{bits(p.z)}"
  let key = [
      "ruled",
      f.id.to_string(),
      source.revision.to_string(),
      picks.map(written).join(";"),
      bits(distance).to_string(),
      match mode {
        Normal => "normal"
        Tangent => "tangent"
        Angle(a, r) => "angle \{bits(a)} \{r.map(written).unwrap_or("-")}"
        Direction(d) => "direction \{written(d)}"
      },
      flip.to_string(),
      (corners is Round).to_string(),
      keyed(face),
      far
      .map(h => {
        match h {
          None => "-"
          Some(h) => h.map(written).join(";")
        }
      })
      .join("/"),
    ].join("|") +
    self.naming_key(named)
  let shape = self.one(key, () => {
    let made = @surfaces.ruled_surface(
      brep,
      picks,
      { distance, mode, flip, corners, face, },
      far,
    ) catch {
      e => raise sheet_failure(e, "a ruled surface")
    }
    self.remade(f, named, made, [source])
  })
  self.add(
    f,
    named,
    shape,
    not_final=body.missing(),
    sheet=is_on(f.fields, "stays_surface"),
  )
}
