// The colours bodies have from the file they came in. Ported from `ImportedLook`, `imported`,
// `file_name`, `display_look_with_look` and `imported_face_colors` of
// `crates/doc/src/appearance.rs`, and `colour_name` of `crates/kernel-api/src/look.rs`.

///|
/// A colour with its opacity and the name it is written with in a file.
priv struct Paint {
  color : (Int32, Int32, Int32)
  opacity : Double
  name : String?
}

///|
/// The colours of a body from its file, which it keeps through later steps: its own, and its
/// faces' by their names, as steps change the places of faces.
priv struct FileLook {
  body : Paint?
  faces : Map[String, Paint]
}

///|
const MAX_COLOR_NAME : Int32 = 128

///|
/// A colour's name without control characters and space around it, `None` when nothing is left.
fn color_name(raw : String) -> String? {
  let kept = raw.iter().filter(c => !c.is_control()).to_array()
  let name = String::from_array(kept).trim().to_owned()
  let short = String::from_iter(name.iter().take(MAX_COLOR_NAME))
    .trim_end()
    .to_owned()
  if short.is_empty() {
    None
  } else {
    Some(short)
  }
}

///|
/// What a colour of a file is called that has no name there.
fn unnamed_color(color : (Int32, Int32, Int32), opacity : Double) -> String {
  let (r, g, b) = color
  let hundredths = (opacity * 100.0).round().to_int()
  if hundredths == 100 {
    return "Custom(\{r},\{g},\{b})"
  }
  let (tens, ones) = (hundredths / 10, hundredths % 10)
  let digits = if ones == 0 { "\{tens}" } else { "\{tens}\{ones}" }
  "Custom(\{r},\{g},\{b},0.\{digits})"
}

///|
fn Paint::of(c : @step.Color) -> Paint {
  let whole = (x : Float) => {
    (x.to_double().max(0.0).min(1.0) * 255.0).round().to_int()
  }
  let (r, g, b) = c.rgb
  let color = (whole(r), whole(g), whole(b))
  let opacity = c.opacity.to_double().max(0.0).min(1.0)
  let name = match color_name(c.name) {
    Some(name) => name
    None => unnamed_color(color, opacity)
  }
  { color, opacity, name: Some(name), }
}

///|
/// The colour in an appearance of the design. "Custom" says nothing, so it isn't written.
fn Paint::given(json : Json?) -> Paint? {
  guard look_in(json) is Some((color, opacity)) else { return None }
  let name = match json {
    Some(Object({ "name": String(name), .. })) if name != "Custom" =>
      color_name(name)
    _ => None
  }
  Some({ color, opacity, name, })
}

///|
fn FileLook::of(part : @step.Part, names : Array[FaceName]) -> FileLook? {
  if part.color is None && part.faces.is_empty() {
    return None
  }
  let faces = Map([])
  for entry in part.faces {
    if names.get(entry.0) is Some(name) {
      faces[strip_piece(name.name)] = Paint::of(entry.1)
    }
  }
  Some({ body: part.color.map(Paint::of), faces, })
}

///|
/// The colours in the record of a body: `color`, and what `paint` says of it and of its faces, by
/// their places in the file (`body_paint` of `crates/kernel-solidcore/src/step_in/records.rs`).
fn FileLook::of_record(
  record : Map[String, Json],
  names : Array[FaceName],
) -> FileLook? {
  let share = (x : Json) => {
    let x = if x is Number(x, ..) { x } else { 1.0 }
    if x.is_nan() {
      1.0
    } else {
      x.max(0.0).min(1.0)
    }
  }
  let paint_in = (from : Map[String, Json], color : Json?) => {
    guard color is Some(Array([r, g, b])) else { return None }
    let whole = (x : Json) => (share(x) * 255.0).round().to_int()
    let color = (whole(r), whole(g), whole(b))
    let opacity = match from.get("opacity") {
      Some(o) => share(o)
      None => 1.0
    }
    let name = match from.get("name") {
      Some(String(name)) => color_name(name)
      _ => None
    }
    Some({
      color,
      opacity,
      name: Some(name.unwrap_or_else(() => unnamed_color(color, opacity))),
    })
  }
  let paint = object_in(record.get("paint"))
  let body = paint_in(paint, record.get("color"))
  let origin = list_in(record, "face_origin")
  let faces = Map([])
  for one in list_in(paint, "faces") {
    let one = object_in(Some(one))
    guard paint_in(one, one.get("color")) is Some(look) &&
      whole(one.get("face")) is Some(face) else {
      continue
    }
    for i, name in names {
      if whole(origin.get(i)) == Some(face) {
        faces[strip_piece(name.name)] = look
      }
    }
  }
  if body is None && faces.is_empty() {
    None
  } else {
    Some({ body, faces, })
  }
}

///|
/// The colours a face has from the file, by its place in `names`.
fn FileLook::on(
  self : FileLook,
  names : Array[FaceName],
) -> Array[(Int32, Paint)] {
  let out = []
  if self.faces.is_empty() {
    return out
  }
  for i, name in names {
    if self.faces.get(strip_piece(name.name)) is Some(paint) {
      out.push((i, paint))
    }
  }
  out
}

///|
/// The same colours for a copy, whose faces are those of `from` in their order.
fn FileLook::copied(
  self : FileLook,
  from : Array[FaceName],
  to : Array[FaceName],
) -> FileLook {
  let faces = Map([])
  for entry in self.on(from) {
    if to.get(entry.0) is Some(name) {
      faces[strip_piece(name.name)] = entry.1
    }
  }
  { ..self, faces, }
}

///|
/// Every body has the colours that the body of its name had before the step. One without such a
/// body has what the step gave it: a copy has its original's, a piece cut off has none.
fn Run::keep_file_looks(self : Run, before : Array[Body]) -> Unit {
  if self.bodies.all(b => b.file_look is None) &&
    before.all(b => b.file_look is None) {
    return
  }
  let had : Map[String, FileLook?] = Map([])
  for b in before {
    if !had.contains(b.name) {
      had[b.name] = b.file_look
    }
  }
  for i, b in self.bodies {
    if had.get(b.name) is Some(file_look) {
      self.bodies[i] = { ..b, file_look, }
    }
  }
}
