// Midsurfaces: `FeatureKind::SurfaceMidsurface` of crates/doc/src/eval_surface.rs.

///|
fn Run::surface_midsurface_step(self : Run, f : Feature) -> Unit raise Failure {
  let length = (name : String) => {
    match field(f.fields, name) {
      Some(_) => self.length_of(f, name)
      None => 0.0
    }
  }
  let spec : @surfaces.MidSpec = {
    max_thickness: self.length_of(f, "max_thickness"),
    min_thickness: length("min_thickness"),
    carry_holes: !(field(f.fields, "carry_holes") is Some(False)),
    suppress_holes_below: length("suppress_holes_below"),
    stitch: !(field(f.fields, "stitch") is Some(False)),
  }
  if field(f.fields, "tolerance") is Some(_) {
    let t = self.length_of(f, "tolerance")
    if !(t.is_finite() && t > 0.0) {
      raise Failure::Invalid(
        "Midsurface: the tolerance must be a length above 0, not \{t}",
      )
    }
  }
  guard points_in(f.fields.get("faces")) is Some(points) &&
    !points.is_empty() &&
    points.length() % 2 == 0 else {
    raise Failure::Invalid(
      "Midsurface: `faces` must hold two points for each pair of faces",
    )
  }
  self.no_offsets()
  let at = self.picked_body(f, f.names("face_names"))
  let body = self.bodies[at]
  if body.component != f.component {
    raise Failure::Invalid(
      "Midsurface: activate the solid's component before building its midsurface",
    )
  }
  let source = body.shape
  guard source.brep is Some(brep) else {
    raise Failure::NotCovered("`\{body.name}`, which this step works on,")
  }
  // the names must still be there, but the faces are told by their points alone, as the original does
  ignore(self.named_picks(f, at, points, f.names("face_names")))
  let pairs = Array::makei(points.length() / 2, k => {
    let (a, b) = (points[2 * k], points[2 * k + 1])
    let on = (p : @values.Vec3) => {
      @surfaces.face_on(brep, p) catch {
        e => raise sheet_failure(e, "the midsurface")
      }
    }
    guard (on(a), on(b)) is (Some(fa), Some(fb)) else {
      let at = (p : @values.Vec3) => "[\{p.x}, \{p.y}, \{p.z}]"
      raise Failure::Invalid(
        "midsurface: no face of the body at \{at(a)} or \{at(b)}",
      )
    }
    (fa, fb)
  })
  let made = @surfaces.midsurface(brep, pairs, spec) catch {
    e => raise sheet_failure(e, "the midsurface")
  }
  let missing = body.missing()
  let settled = self.as_first_made(body.name)
  if is_on(f.fields, "remove_original") {
    ignore(self.bodies.remove(at))
  }
  for k, m in made {
    let name = self.new_name(f, k)
    let shape = self.remade(f, name, m, [])
    if shape.said != "" {
      self.notes.push("Midsurface: \{shape.said}")
    }
    let sheet = @surfaces.boundary_edges(m.body) > 0
    self.add(f, name, shape, not_final=missing, sheet~)
    if sheet && !settled {
      self.unsided.push(name)
    }
  }
}

///|
/// Whether a body is still as the box, cylinder or extrusion it began as, but for moves: only
/// those number their faces here as SolidCraft does, and the lower-numbered face of each wall
/// says which way its sheet faces.
fn Run::as_first_made(self : Run, name : String) -> Bool {
  let mut begun = false
  for f in self.document.features[:self.at] {
    guard self.feature_bodies.get(f.id) is Some(names) && names.contains(name) else {
      continue
    }
    if !begun &&
      f.kind is ("box" | "cylinder" | "extrude") &&
      f.text("operation", "") == "new_body" {
      begun = true
    } else if f.kind != "move" {
      return false
    }
  }
  begun
}

///|
fn mentions(value : Json, name : String) -> Bool {
  match value {
    String(s) => s == name
    Array(items) => items.iter().any(v => mentions(v, name))
    Object(fields) => fields.iter().any(p => mentions(p.1, name))
    _ => false
  }
}

///|
/// Raises where `f` may depend on the side a sheet faces that isn't known here.
fn Run::check_sides(self : Run, f : Feature) -> Unit raise Failure {
  if self.unsided.is_empty() ||
    f.kind
    is ("move"
    | "pattern"
    | "mirror"
    | "scale"
    | "body_transfer"
    | "stitch"
    | "unstitch"
    | "surface_trim"
    | "surface_fillet"
    | "remove") {
    return
  }
  for name in self.unsided {
    if f.fields.iter().any(p => mentions(p.1, name)) {
      raise Failure::NotCovered(
        "what depends on the side the midsurface of an edited body faces",
      )
    }
  }
}

///|
/// The sheets that `f` made from one whose side isn't known: theirs isn't either.
fn Run::follow_sides(self : Run, f : Feature) -> Unit {
  if self.unsided.iter().any(n => f.fields.iter().any(p => mentions(p.1, n))) {
    for b in self.bodies {
      if b.sheet &&
        self.touched.contains(b.name) &&
        !self.unsided.contains(b.name) {
        self.unsided.push(b.name)
      }
    }
  }
}
