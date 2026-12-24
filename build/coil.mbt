// Coils: a section carried round a helix. Ported from the Coil arm of `eval_feature_kind` in
// `crates/doc/src/eval.rs`; the sweeping itself is `dress`'s.

///|
fn Run::coil_step(self : Run, f : Feature) -> Unit raise Failure {
  let reversed = is_on(f.fields, "reversed")
  let clockwise = is_on(f.fields, "clockwise")
  if field(f.fields, "axis_ref") is Some(_) {
    raise NotCovered("a coil about a picked axis")
  }
  let pitch = self.length_of(f, "pitch")
  let turns = self.value_of(f.fields, "turns", Unitless)
  let base = self.point(f.fields.get("base"))
  let up = self.axis(f)
  if field(f.fields, "sketch") is Some(_) {
    if ["diameter", "section_size", "start_angle"].any(name => {
        field(f.fields, name) is Some(_)
      }) ||
      f.text("section", "circular") != "circular" ||
      whole_number(f.fields.get("position")) != Some(0) ||
      f.text("end_cut", "axial") != "axial" {
      raise Invalid(
        "a coil with a `sketch` cannot also set `diameter`, `section_size`, `section`, `section_position`, `start_angle` or `end_cut`",
      )
    }
    raise NotCovered("a coil of a sketch")
  }
  if field(f.fields, "diameter") is None {
    raise Invalid(
      "a coil needs a `sketch`, a `diameter`, or a circular edge or round end face to take it from",
    )
  }
  let diameter = self.length_of(f, "diameter")
  if field(f.fields, "section_size") is None {
    raise Invalid("a coil needs a `sketch` or a `section_size`")
  }
  let section_size = self.length_of(f, "section_size")
  if !(diameter > 0.0 && section_size > 0.0 && turns > 0.0) {
    raise Invalid(
      "the coil diameter, section size and revolutions must be positive",
    )
  }
  let section : @dress.CoilShape = match f.text("section", "circular") {
    "circular" => Circular
    "square" => Square
    "triangle" => Triangle
    _ => raise NotCovered("a coil of this section")
  }
  guard whole_number(f.fields.get("position")) is Some(position) else {
    raise Invalid("damaged design: `position` is not a number")
  }
  let depth = match section {
    Triangle => section_size * 3.0.sqrt() / 2.0
    Circular | Square => section_size
  }
  if diameter / 2.0 + position.to_double() * depth / 2.0 <= depth / 2.0 {
    raise Invalid("the section reaches the coil's axis")
  }
  let start_angle = if field(f.fields, "start_angle") is Some(_) {
    self.value_of(f.fields, "start_angle", Angle)
  } else {
    0.0
  }
  let spec : @dress.CoilSpec = {
    base,
    axis: up,
    reversed,
    diameter,
    pitch,
    turns,
    section_size,
    section,
    position,
    start_angle,
    clockwise,
    square_ends: f.text("end_cut", "axial") == "square",
  }
  let key = [
    "coil",
    f.id.to_string(),
    vec_key(base),
    vec_key(up),
    ..[diameter, pitch, turns, section_size, start_angle].map(bits),
    f.text("section", "circular"),
    "\{position} \{reversed} \{clockwise} \{spec.square_ends}",
  ].join("|")
  let operation = f.text("operation", "new_body")
  let targets = self.tool_targets(f, operation)
  guard self.keep(key, () => {
      let made = @dress.coil(spec) catch {
        e => raise dress_failure(e, "coiling")
      }
      // The original gives a coil's faces no names of their own.
      Tools([{ brep: made.body, roles: made.faces.map(_ => []), prism: None, }])
    })
    is Tools(tools) else {
    return
  }
  self.apply(f, key, tools, operation, targets)
}

///|
/// A small whole number, 0 when absent.
fn whole_number(json : Json?) -> Int32? {
  match json {
    None | Some(Null) => Some(0)
    Some(Number(x, ..)) if x == x.floor() && x.abs() < 1.0e6 => Some(x.to_int())
    _ => None
  }
}
