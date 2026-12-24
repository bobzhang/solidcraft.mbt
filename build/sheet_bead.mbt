// The Bead of a sheet in the timeline: `SheetBead` of `crates/doc/src/eval_more.rs`. The form is
// `sheetmetal`'s.

///|
/// The centrelines of a bead feature, each with its curve's name, and the plane they are drawn on.
fn Run::bead_lines(
  self : Run,
  f : Feature,
) -> (@values.Plane, Array[(String, @values.Vec3, @values.Vec3)]) raise Failure {
  guard whole(f.fields.get("sketch")) is Some(sketch) else {
    raise Invalid("damaged design: a bead has no sketch")
  }
  let ss = self.sketch_for(f, sketch)
  let curves = list_in(f.fields, "curves").map(c => {
    guard c is String(id) else {
      raise Failure::Invalid("damaged design: `curves` is not a list of names")
    }
    id
  })
  guard curves.length() >= 1 && curves.length() <= @sheetmetal.MAX_BEADS else {
    raise Invalid(
      "a bead feature needs 1…\{@sheetmetal.MAX_BEADS} centrelines",
    )
  }
  let lines = curves.map(id => {
    guard ss.sketch.curve_index(id) is Some(i) else {
      raise Failure::Unknown("curve `\{id}`")
    }
    guard drawn_pieces(ss.sketch, i) is [Line(a~, b~)] else {
      raise Failure::Invalid(
        "not supported yet: a bead along `\{id}`, which is not a straight line",
      )
    }
    (id, ss.plane.to_world(a), ss.plane.to_world(b))
  })
  (ss.plane, lines)
}

///|
/// The sheet a bead is pressed into: the named one, else the one with a planar panel the first
/// centreline lies on.
fn Run::beaded_sheet(
  self : Run,
  f : Feature,
  plane : @values.Plane,
  a : @values.Vec3,
  b : @values.Vec3,
) -> Int32 raise Failure {
  let body = body_field(f)
  let i = if body is Some(_) {
    guard self.sheet_for(body, _ => true) is Some(i) else {
      raise no_sheet(body)
    }
    i
  } else {
    let all = self.sheets()
    if all.any(s => self.bodies[s.0].component != f.component) {
      raise NotCovered("finding a sheet among several components'")
    }
    if all.any(s => s.1.lost is Some(_)) {
      if all is [(i, _)] {
        ignore(self.workable(i))
      }
      raise NotCovered("finding a sheet beside one that was changed")
    }
    let on = []
    for s in all {
      let takes = try s.1.sheet.takes_bead(plane, a, b) catch {
        @sheetmetal.SheetError::NotCovered(why) =>
          raise Failure::NotCovered(why)
        _ => false
      } noraise {
        x => x
      }
      if takes {
        on.push(s.0)
      }
    }
    match on {
      [i] => i
      [] =>
        raise Invalid(
          "a bead's centreline must lie on a planar panel of a sheet",
        )
      _ =>
        raise Invalid(
          "a bead's centreline lies on more than one sheet: name the sheet with `body`",
        )
    }
  }
  if self.bodies[i].component != f.component {
    raise NotCovered("sheet metal work on a body of another component")
  }
  i
}

///|
fn Run::sheet_bead_step(self : Run, f : Feature) -> Unit raise Failure {
  f.only("a bead", [
    "sketch", "curves", "shape", "depth", "width", "angle", "crown_width", "base_radius",
    "crown_radius", "end_length", "margin", "flip", "body",
  ])
  match field(f.fields, "shape") {
    None | Some(String("trapezoid")) => ()
    Some(shape) =>
      raise Invalid(
        "not supported yet: a bead of shape \{shape.stringify()} (only \"trapezoid\")",
      )
  }
  let (plane, lines) = self.bead_lines(f)
  let i = self.beaded_sheet(f, plane, lines[0].1, lines[0].2)
  let metal = self.workable(i)
  if metal.sheet.is_unfolded() {
    raise Invalid("refold the sheet before adding beads")
  }
  let rule = self.rule_at(metal)
  let depth = self.length_of(f, "depth")
  let width = self.length_of(f, "width")
  let crowned = field(f.fields, "crown_width") is Some(_)
  let angle = if field(f.fields, "angle") is Some(_) {
    if crowned {
      raise Invalid(
        "a bead takes its flanks' angle or its crown width, not both",
      )
    }
    self.value_of(f.fields, "angle", Angle)
  } else if crowned {
    let crown = self.length_of(f, "crown_width")
    @sheetmetal.bead_flank_angle(depth, width, crown) catch {
      e => raise metal_failure(e)
    }
  } else {
    @sheetmetal.FLANKS_45
  }
  let shape : @sheetmetal.BeadShape = {
    depth,
    width,
    angle,
    base_radius: self.length_if(f, "base_radius").unwrap_or(rule.bend_radius),
    crown_radius: self.length_if(f, "crown_radius").unwrap_or(rule.bend_radius),
    end_length: self.length_if(f, "end_length").unwrap_or(3.0 * depth),
  }
  let margin = self
    .length_if(f, "margin")
    .unwrap_or(3.0 * metal.sheet.rule().thickness)
  let flip = is_on(f.fields, "flip")
  let key = [
    ..lines.map(l => "\{l.0},\{vec_key(l.1)},\{vec_key(l.2)}"),
    vec_key(plane.origin),
    vec_key(plane.normal()),
    bits(depth),
    bits(width),
    bits(angle),
    bits(shape.base_radius),
    bits(shape.crown_radius),
    bits(shape.end_length),
    bits(margin),
    "\{flip}",
  ].join("|")
  let pockets = match self.bodies[i].shape.brep {
    Some(brep) => metal.footprints(brep)
    None => []
  }
  self.change_sheet(f, i, metal, key, () => {
    metal.sheet.bead(
      plane,
      lines,
      shape,
      margin~,
      flip~,
      pockets~,
      feature="F\{f.id}",
    )
  })
}
