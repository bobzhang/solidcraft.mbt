// A body's faces taken apart into surfaces. Ported from `unstitch` of
// `crates/kernel-solidcore/src/surfaces.rs` and the `Unstitch` arm of
// `crates/doc/src/eval_surface.rs`.

///|
/// Each picked face, every one when none is, as a surface body of its own; the faces left
/// keep the body's name.
fn Run::unstitch_step(self : Run, f : Feature) -> Unit raise Failure {
  let name = f.text("body", "")
  guard self.find(name) is Some(i) else { raise Unknown("body `\{name}`") }
  let picks = points_of(f, "faces")
  let body = self.bodies[i]
  let finder = FaceFinder::new(self, f)
  let table = finder.table(i)
  let brep = table.brep
  if picks.length() > 10_000 {
    raise Kernel("too many faces picked")
  }
  // The halves of a wall all round are one face to the original.
  let groups : Array[Array[Int32]] = []
  let taken = Set([])
  let take = face => {
    if !taken.contains(face) {
      let group = finder.halves(i, face)
      group.each(k => taken.insert(k))
      groups.push(group)
    }
  }
  for k in 0..<table.faces.length() {
    take(k)
  }
  if groups.length() < 2 {
    raise Kernel("the body has one face: nothing to unstitch")
  }
  if !picks.is_empty() {
    groups.clear()
    taken.clear()
    for p in picks {
      take(finder.nearest_face(i, p))
    }
  }
  self.no_offsets()
  let key = "unstitch|\{f.id}|\{body.shape.revision}|\{groups.map(keyed).join(";")}"
  let part = (faces : (Int32) -> Bool, name : String, which : String) => {
    self.one("\{key}|\{which}\{self.naming_key(name)}", () => {
      let made = @surfaces.open_sheet(brep, k => {
        if faces(k) {
          Some({ origins: [Face(operand=0, face=k)], change: Kept, })
        } else {
          None
        }
      }) catch {
        e => raise sheet_failure(e, "taking faces apart")
      }
      self.remade(f, name, made, [body.shape])
    })
  }
  let missing = body.missing()
  let rest = if taken.length() < table.faces.length() {
    Some(part(k => !taken.contains(k), name, "rest"))
  } else {
    None
  }
  let after = self.bodies[i + 1:].to_owned()
  self.bodies = self.bodies[:if rest is None { i } else { i + 1 }].to_owned()
  if rest is Some(rest) {
    self.change(i, rest)
    self.bodies[i] = { ..self.bodies[i], sheet: false, }
  }
  // The names in use are those of all the bodies, not only of the ones before.
  let had = self.bodies.length()
  self.bodies.append(after)
  let name_note = if picks.is_empty() && !self.faces_in_order(f, body) {
    Some(
      "\{f.name} took every face of `\{body.name}` apart, and which of them SolidCraft gives this name can't be told yet.",
    )
  } else {
    None
  }
  for k, group in groups {
    let name = self.new_name(f, k)
    self.add(
      f,
      name,
      part(k => group.contains(k), name, "\{k}"),
      component=body.component,
      not_final=missing,
      name_note~,
    )
  }
  let pieces = self.bodies[had + after.length():].to_owned()
  self.bodies = [..self.bodies[:had].to_owned(), ..pieces, ..after]
}

///|
/// Whether a body's faces are known to lie in SolidCraft's own order here: those of solids that
/// were drawn whole and at most rounded. Its kernel lists a sheet's, and what a cut leaves, in
/// an order of its own.
fn Run::faces_in_order(self : Run, f : Feature, body : Body) -> Bool {
  if body.is_surface() {
    return false
  }
  for g in self.document.features {
    if g.id == f.id {
      break
    }
    if g.suppressed {
      continue
    }
    match g.kind {
      "sketch"
      | "construction_plane"
      | "construction_axis"
      | "construction_point"
      | "fillet"
      | "reverse_normal" => ()
      "box" | "cylinder" | "extrude" =>
        if g.text("operation", "") != "new_body" {
          return false
        }
      _ => return false
    }
  }
  true
}

///|
/// The face of a body nearest a point, however far: not one of several as near.
fn FaceFinder::nearest_face(
  self : FaceFinder,
  body : Int32,
  p : @values.Vec3,
) -> Int32 raise Failure {
  let far = face_distances(self.table(body).brep, p)
  let mut best = 0
  for i, d in far {
    if d < far[best] {
      best = i
    }
  }
  let near = far.get(best).unwrap_or(0.0)
  let one = self.halves(body, best)
  for i, d in far {
    if d - near <= 1.0e-6 * (1.0 + self.table(body).size) && !one.contains(i) {
      raise NotCovered("a face picked on an edge")
    }
  }
  best
}
