// Rounded seams: `FeatureKind::SurfaceFillet` of crates/doc/src/eval_surface.rs.

///|
/// One of the two surfaces a rounded seam is between: its body and the point on it.
fn Run::seam_side(
  self : Run,
  f : Feature,
  slot : String,
) -> (Int32, @values.Vec3) raise Failure {
  guard f.fields.get(slot) is Some(Object(side)) &&
    text_in(side, "body") is Some(name) else {
    raise Failure::Invalid("damaged design: `\{slot}` is not a face")
  }
  let (i, _, _) = self.sheet_named(name)
  (i, vector_in(side, "point"))
}

///|
fn Run::surface_fillet_step(self : Run, f : Feature) -> Unit raise Failure {
  let radius = self.length_of(f, "radius")
  if !(radius.is_finite() && radius > 0.0) {
    raise Failure::Invalid("Surface Fillet: the radius must be positive")
  }
  self.no_offsets()
  let (i, at_a) = self.seam_side(f, "a")
  let (j, at_b) = self.seam_side(f, "b")
  if i == j {
    raise Failure::NotCovered("rounding a surface where it meets itself")
  }
  let trim = f.text("trim", "both")
  let run_on = is_on(f.fields, "extend")
  let solid = (k : Int32) => {
    self.bodies[k].shape.brep is Some(b) && @surfaces.boundary_edges(b) == 0
  }
  // the solid stands in for the second surface, whichever slot it is in
  let (i, at_a, j, at_b, on_solid) = match (solid(i), solid(j)) {
    (true, true) =>
      raise Failure::Invalid(
        "Surface Fillet and Chamfer: both bodies are solids: one of the two must be a surface body (use Fillet for a solid's edges)",
      )
    (true, false) => (j, at_b, i, at_a, true)
    (false, on_solid) => (i, at_a, j, at_b, on_solid)
  }
  let a = self.bodies[i]
  let b = self.bodies[j]
  // the points are each in its own body's frame, the work in the first's
  let placed = self.seen_beside(a, b)
  if !placed.is_identity() {
    raise Failure::NotCovered("rounding between surfaces placed apart")
  }
  guard a.shape.brep is Some(one) && b.shape.brep is Some(two) else {
    raise Failure::NotCovered("surfaces not rebuilt")
  }
  let made = try {
    if on_solid {
      @surfaces.round_seam_on_solid(one, two, at_a, at_b, radius, run_on)
    } else {
      @surfaces.round_seam(one, two, at_a, at_b, radius, run_on)
    }
  } catch {
    e => raise sheet_failure(e, "rounding a seam")
  }
  let sewn = self.remade(f, a.name, made.sewn, [a.shape, b.shape])
  let missing = [..a.missing(), ..b.missing()]
  if trim == "none" {
    let name = self.new_name(f, 0)
    let shape = self.remade(f, name, made.round, [sewn])
    self.add(f, name, shape, not_final=missing, sheet=true)
    return
  }
  let whole = !on_solid && trim == "both"
  let result = if whole { made.both } else { made.first }
  self.change(i, self.remade(f, a.name, result, [sewn]))
  self.bodies[i] = { ..self.bodies[i], sheet: false, }
  for why in missing {
    self.leave(i, why)
  }
  if whole {
    self.bodies = self.bodies.filter(x => x.name != b.name)
  }
}
