// Fair Surface: the `SurfaceFair` arm of `crates/doc/src/eval_surface.rs`.

///|
/// The picked faces of a body, every one when none is, faired in place.
fn Run::surface_fair_step(self : Run, f : Feature) -> Unit raise Failure {
  f.only("Fair", [
    "body", "faces", "strength", "iterations", "keep_edges", "tolerance", "face_names",
    "plain_face_names",
  ])
  let number = (key : String, otherwise : Double) => {
    match field(f.fields, key) {
      None => otherwise
      Some(Number(n, ..)) => n
      _ => raise Failure::Invalid("damaged design: a fairing's `\{key}`")
    }
  }
  let tolerance = self.length_of(f, "tolerance")
  let iterations = number("iterations", 1.0)
  if !(iterations >= 0.0 &&
    iterations <= 4294967295.0 &&
    iterations == iterations.floor()) {
    raise Invalid("damaged design: a fairing's `iterations`")
  }
  let strength = number("strength", 1.0)
  let keep_edges = match field(f.fields, "keep_edges") {
    None | Some(True) => true
    Some(False) => false
    _ => raise Invalid("damaged design: a fairing's `keep_edges`")
  }
  let opts = @network.FairOptions::new(
    strength,
    iterations.to_int64(),
    keep_edges,
    tolerance,
  ) catch {
    FairInvalid(why) | FairTooLarge(why) => raise refused(why)
  }
  let name = f.text("body", "")
  guard self.find(name) is Some(i) else { raise Unknown("body `\{name}`") }
  let body = self.bodies[i]
  let finder = FaceFinder::new(self, f)
  let brep = finder.table(i).brep
  let names = f.names("face_names")
  let points = points_of(f, "faces")
  let picked = []
  if points.is_empty() {
    for k in 0..<brep.faces.length() {
      picked.push(k)
    }
  }
  for k, p in points {
    let written = names.get(k).unwrap_or("")
    let face = if written == "" {
      finder.face_under(i, "Fair", p)
    } else {
      face_at(body.shape, p, written)
    }
    if !picked.contains(face) {
      picked.push(face)
    }
  }
  if picked.is_empty() {
    raise Invalid("the body has no faces to fair")
  }
  self.no_offsets()
  if picked.iter().any(face => self.cut_at_mitre(brep, face, self.at)) {
    raise NotCovered("the net of a wall cut at a sweep's mitre")
  }
  let key = "surface_fair|\{f.id}|\{body.shape.revision}|\{keyed(picked)}|\{bits(opts.strength)}|\{opts.iterations}|\{opts.keep_edges}|\{bits(tolerance)}" +
    self.naming_key(name)
  let shape = self.one(key, () => {
    let (made, report) = @surfaces.fair_faces(brep, picked, opts) catch {
      e => raise sheet_failure(e, "fairing a surface")
    }
    let said = "faired \{picked.length()} face(s): energy \{fixed(report.energy_before, 6)} → \{fixed(report.energy_after, 6)} in \{report.steps} step(s), control points moved up to \{fixed(report.movement, 4)} mm"
    self.remade(f, name, { ..made, notes: [said], }, [body.shape])
  })
  self.notes.push(shape.said)
  self.change(i, shape)
}
