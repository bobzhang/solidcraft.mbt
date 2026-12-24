// Reverse Normal: the `ReverseNormal` arm of `crates/doc/src/eval_surface.rs`.

///|
/// The picked faces of a surface body, every one when none is, turned over.
fn Run::reverse_normal_step(self : Run, f : Feature) -> Unit raise Failure {
  let name = f.text("body", "")
  guard self.find(name) is Some(i) else { raise Unknown("body `\{name}`") }
  let body = self.bodies[i]
  let finder = FaceFinder::new(self, f)
  let brep = finder.table(i).brep
  let solid = material_regions(brep) > 0
  let picks = points_of(f, "faces")
  if !solid && picks.length() > 10_000 {
    raise Kernel("too many faces picked")
  }
  let chosen = Set([])
  if !solid {
    for p in picks {
      // The halves of a wall all round are one face to the original.
      for k in finder.halves(i, finder.nearest_face(i, p)) {
        chosen.insert(k)
      }
    }
  }
  self.no_offsets()
  let turned = chosen.iter().to_array()
  turned.sort()
  let key = "reverse_normal|\{f.id}|\{body.shape.revision}|\{keyed(turned)}\{self.naming_key(name)}"
  let shape = self.one(key, () => {
    let made = @surfaces.reverse_faces(brep, solid, k => {
      chosen.is_empty() || chosen.contains(k)
    }) catch {
      e => raise sheet_failure(e, "turning faces over")
    }
    self.remade(f, name, made, [body.shape])
  })
  self.change(i, shape)
}
