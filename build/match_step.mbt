// Surface matches: the SurfaceMatch arm of `crates/doc/src/eval_surface.rs`; the face is rebuilt
// by `surfaces`'s `match_surface`.
//
// The original takes the bodies and picks in each body's own frame; bodies placed apart from
// each other are `NotCovered` here.

///|
fn Run::surface_match_step(self : Run, f : Feature) -> Unit raise Failure {
  let name = f.text("body", "")
  guard self.find(name) is Some(i) else {
    raise Failure::Unknown("body `\{name}`")
  }
  let other = f.text("target", "")
  guard self.find(other) is Some(j) else {
    raise Failure::Unknown("body `\{other}`")
  }
  let edges = points_of(f, "edges")
  if edges.is_empty() {
    raise Failure::Invalid("a match needs a chain of the target's edges")
  }
  let (_, body, brep) = self.sheet_named(name)
  let (_, target, beside) = self.sheet_named(other)
  self.no_offsets()
  if !self.seen_from(f, body).is_identity() ||
    !self.seen_from(f, target).is_identity() {
    raise Failure::NotCovered("a match of bodies placed by their components")
  }
  if material_regions(brep) != 0 {
    raise Failure::Kernel("match rebuilds a surface body: this one is closed")
  }
  let order = match field(f.fields, "order") {
    None => 2
    json => continuity_order(json)
  }
  let picks = points_of(f, "faces")
  let key = "match|\{f.id}|\{self.places_key()}|\{body.shape.revision}|\{target.shape.revision}|\{picks.map(vec_key).join(" ")}|\{edges.map(vec_key).join(" ")}|\{order}\{self.naming_key(name)}"
  let shape = self.one(key, () => {
    let doing = "matching a surface"
    let picks = if picks.is_empty() {
      // Without a pick it is the body's first face, at its middle. The original may number the
      // faces of a sheet of several otherwise.
      if brep.faces.length() != 1 {
        raise Failure::NotCovered(
          "\{doing} of several faces, none of them picked,",
        )
      }
      let measures = @tess.measure(brep) catch {
        _ => raise Failure::NotCovered("\{doing}: the middle of its face")
      }
      [measures.centre]
    } else {
      picks
    }
    let made = @surfaces.match_surface(brep, picks, beside, edges, order) catch {
      e => raise sheet_failure(e, doing)
    }
    self.remade_by_place(f, name, made, [body.shape, target.shape])
  })
  self.change(i, shape)
  self.bodies[i] = { ..self.bodies[i], sheet: body.sheet, }
  if i != j {
    for why in target.missing() {
      self.leave(i, why)
    }
  }
}
