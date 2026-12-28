// Rounded and bevelled seams: `FeatureKind::SurfaceFillet` and `SurfaceChamfer` of crates/doc/src/eval_surface.rs.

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
/// A seam blended: the two surfaces sewn, and over that the two cut back and sewn to the
/// blends, the first alone so, and the blends of each seam.
priv struct SeamBlend {
  sewn : @surfaces.Made
  both : @surfaces.Made
  first : @surfaces.Made
  blends : Array[@surfaces.Made]
  /// Why the app's may differ a little.
  note : String?
}

///|
const BEVEL_END_IN_DOUBT : String = "SolidCraft may refuse this chamfer, or end it along a slightly different curve."

///|
const BEVEL_END_OVER_SIDE : String = "SolidCraft may refuse this chamfer, or end it along a slightly different curve: its end runs over its own side by a hair."

///|
fn Run::surface_fillet_step(self : Run, f : Feature) -> Unit raise Failure {
  let radius = self.length_of(f, "radius")
  if !(radius.is_finite() && radius > 0.0) {
    raise Failure::Invalid("Surface Fillet: the radius must be positive")
  }
  let run_on = is_on(f.fields, "extend")
  self.seam_step(f, "rounding", (one, two, at_a, at_b, on_solid) => {
    let made = if on_solid {
      @surfaces.round_seam_on_solid(one, two, at_a, at_b, radius, run_on)
    } else {
      @surfaces.round_seam(one, two, at_a, at_b, radius, run_on)
    }
    {
      sewn: made.sewn,
      both: made.both,
      first: made.first,
      blends: [made.round],
      note: None,
    }
  })
}

///|
fn Run::surface_chamfer_step(self : Run, f : Feature) -> Unit raise Failure {
  let distance = self.length_of(f, "distance")
  if !(distance.is_finite() && distance > 0.0) {
    raise Failure::Invalid("Surface Chamfer: the distance must be positive")
  }
  let side : @surfaces.BevelSide = if field(f.fields, "distance2") is Some(_) {
    Distance(self.length_of(f, "distance2"))
  } else if field(f.fields, "angle") is Some(_) {
    Angle(self.value_of(f.fields, "angle", Angle))
  } else {
    Equal
  }
  let flip = is_on(f.fields, "flip")
  let run_on = is_on(f.fields, "extend")
  self.seam_step(f, "bevelling", (one, two, at_a, at_b, on_solid) => {
    let made = if on_solid {
      @surfaces.bevel_seams_on_solid(
        one, two, at_a, at_b, distance, side, flip, run_on,
      )
    } else {
      @surfaces.bevel_seams(one, two, at_a, at_b, distance, side, flip, run_on)
    }
    {
      sewn: made.sewn,
      both: made.both,
      first: made.first,
      blends: made.bevels,
      note: if made.over {
        Some(BEVEL_END_OVER_SIDE)
      } else if made.rough {
        Some(BEVEL_END_IN_DOUBT)
      } else {
        None
      },
    }
  })
}

///|
/// Two surfaces, or a surface and a face of a solid, blended where they meet: `round_seam` and
/// `round_to_solid_face`.
fn Run::seam_step(
  self : Run,
  f : Feature,
  doing : String,
  blend : (@brep.Brep, @brep.Brep, @values.Vec3, @values.Vec3, Bool) -> SeamBlend raise @surfaces.SurfacesError,
) -> Unit raise Failure {
  self.no_offsets()
  let (i, at_a) = self.seam_side(f, "a")
  let (j, at_b) = self.seam_side(f, "b")
  let trim = f.text("trim", "both")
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
  if i == j {
    raise Failure::Invalid("a surface can't trim itself: pick another surface")
  }
  let a = self.bodies[i]
  let b = self.bodies[j]
  // the points are each in its own body's frame, the work in the first's
  let placed = self.seen_beside(a, b)
  if !placed.is_identity() {
    raise Failure::NotCovered("\{doing} between surfaces placed apart")
  }
  guard a.shape.brep is Some(one) && b.shape.brep is Some(two) else {
    raise Failure::NotCovered("surfaces not rebuilt")
  }
  let made = blend(one, two, at_a, at_b, on_solid) catch {
    e => raise sheet_failure(e, "\{doing} a seam")
  }
  let sewn = self.remade(f, a.name, made.sewn, [a.shape, b.shape])
  let missing = [..a.missing(), ..b.missing(), ..made.note.iter()]
  if trim == "none" {
    let names = made.blends.mapi((k, _) => self.new_name(f, k))
    for k, blend in made.blends {
      let shape = self.remade(f, names[k], blend, [sewn])
      self.add(f, names[k], shape, not_final=missing, sheet=true)
    }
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
