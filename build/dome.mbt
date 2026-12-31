// The `Dome` step of crates/doc/src/eval.rs: a dome on a flat face, built by `domes/`.

///|
fn dome_refused(why : String) -> Failure {
  Invalid(why)
}

///|
fn h_position(h : @geom.HPoint) -> @values.Vec3 {
  @values.vec3(h.x / h.w, h.y / h.w, h.z / h.w)
}

///|
fn Run::dome_step(self : Run, f : Feature) -> Unit raise Failure {
  let height = self.length_of(f, "height")
  let p = vector_in(f.fields, "face")
  let owner = self.body_under(f, [p])
  let name = self.bodies[owner].name
  let finder = FaceFinder::new(self, f)
  let face = finder.face_under(owner, "Dome", p) catch {
    Invalid(_) => raise Invalid("the dome's face is not on the body")
    e => raise e
  }
  let spherical = match f.text("shape", "elliptical") {
    "elliptical" => false
    "spherical" => true
    _ => raise NotCovered("a dome of this shape")
  }
  if is_on(f.fields, "reverse") {
    raise dome_refused("a dome cut into the body is not supported yet")
  }
  if height.is_nan() || height.is_inf() {
    raise dome_refused("the height is not a finite number")
  }
  if height <= 0.0 {
    raise dome_refused("the height must be positive")
  }
  let edit : FaceEdit = {
    owner: Some(name),
    points: () => [p],
    again: (brep, faces, _, _) => {
      guard faces is [face] else { raise Failure::NotCovered("a dome again") }
      guard brep.faces.get(face) is Some(flat) &&
        flat_side(flat.surface) is Some((_, normal)) else {
        raise dome_refused("the face is not planar")
      }
      let out = way_out(brep, face, normal)
      let middle = flat_middle(brep, [face])
      let out = @domes.domed(brep, face, out, middle, height, spherical) catch {
        Refused(why) => raise dome_refused(why)
        NotCovered(why) => raise NotCovered(why)
      }
      out.body.validate_built() catch {
        e => raise Failure::NotCovered("this dome (\{e.to_string()})")
      }
      out
    },
    key: "dome|\{vec_key(p)}|\{bits(height)}|\{spherical}",
  }
  self.edit_faces(f, { body: owner, faces: [face], at: [p], which: [0], }, edit)
}
