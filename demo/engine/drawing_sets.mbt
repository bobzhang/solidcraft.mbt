// What a whole drawing is made with: a template, its own properties, pictures on a sheet and in
// the title block.

///|
/// The text cells of a sheet's title block that show a picture.
fn logos_on(sheet : @drawing.Sheet) -> Array[String] {
  let out = []
  if sheet.title_block is Some(block) {
    for cell in block.cells {
      if cell.kind is Value({ image: Some(_), .. }) {
        out.push(cell.name)
      }
    }
  }
  out
}

///|
/// What a template drops from the title blocks, as the page says it: texts typed there, and
/// pictures.
fn lost_of(
  d : @drawing.Drawing,
  next : @drawing.Drawing,
  changed : Array[@drawing.Restyled],
) -> Array[Json] {
  let out = []
  for sheet in d.sheets {
    let kept = match next.sheets.iter().find_first(s => s.id == sheet.id) {
      Some(sheet) => logos_on(sheet)
      None => []
    }
    for cell in logos_on(sheet) {
      if !kept.contains(cell) {
        out.push(Json::string("the picture in \{cell} on \{sheet.name}"))
      }
    }
  }
  for one in changed {
    let sheet = d.sheets.iter().find_first(s => s.id == one.sheet)
    for cell in one.lost {
      out.push(
        Json::string(
          match sheet {
            Some(sheet) => "\{cell} on \{sheet.name}"
            None => cell
          },
        ),
      )
    }
  }
  out
}

///|
/// The template asked for: a file's, or the built-in one named `template`.
fn asked_template(
  asked : Map[String, Json],
  file : Bytes?,
) -> @drawing.Drawing raise {
  if file is Some(bytes) {
    // Another program's sheet format goes by the name of its file.
    if asked_text(asked, "format") is Some(name) {
      return @drawing.import_template(bytes, name).template
    }
    return @drawing.read_template(bytes)
  }
  let name = asked_text(asked, "template").unwrap_or("")
  guard @drawing.built_in_template(name) is Some(template) else {
    raise Unfit("There is no template named \{name}.")
  }
  template
}

///|
/// The rectangle a picture gets: its lower left corner at `at`, `width` wide, its own shape kept.
fn asked_rect(
  asked : Map[String, Json],
  bytes : Bytes,
) -> @geom.Aabb2 raise Unfit {
  guard asked_point(asked) is Some(at) else {
    raise Unfit("That is no place on the sheet.")
  }
  guard asked.get("width") is Some(Number(width, ..)) &&
    width > 0.0 &&
    width <= 10000.0 else {
    raise Unfit("The width of a picture is a number of millimetres above 0.")
  }
  guard @pixels.header(bytes) is Some(header) &&
    header.shown() is (across, up) &&
    across > 0 else {
    raise Unfit(
      "This is no picture that can be put here: take a PNG or a JPEG.",
    )
  }
  let height = width * up.to_double() / across.to_double()
  { min: at, max: { x: at.x + width, y: at.y + height, }, }
}

///|
/// A change of what a whole drawing is made with; None for another kind of change. `file` is what
/// came with the request.
fn furnished(
  d : @drawing.Drawing,
  what : String,
  asked : Map[String, Json],
  file : Bytes?,
  ids : @drawing.IdSource,
  made : Map[String, Json],
) -> @drawing.Drawing? raise {
  match what {
    "properties" => {
      guard asked.get("values") is Some(Object(values)) else {
        raise Unfit("Nothing was asked.")
      }
      Some(d.set_properties(values).0)
    }
    "template" => {
      let (next, changed) = d.apply_template(asked_template(asked, file), ids)
      if changed.is_empty() {
        raise Unfit("The drawing already looks like that template.")
      }
      made["lost"] = Json::array(lost_of(d, next, changed))
      Some(next)
    }
    "picture" => {
      guard file is Some(bytes) else { raise Unfit("There is no picture.") }
      let (next, id) = d.add_image(
        asked_sheet(d, asked),
        bytes,
        asked_rect(asked, bytes),
        ids,
      )
      made["picture"] = id_text(id)
      Some(next)
    }
    "remove_picture" => Some(d.remove_image(asked_id(asked, "picture")))
    "logo" => {
      let cell = asked_text(asked, "cell").unwrap_or("")
      Some(d.set_logo(cell, file, ids).0)
    }
    _ => None
  }
}

///|
/// The built-in templates as JSON: `[{name, title, assembly}]`.
#export_name("drawing_templates")
pub fn drawing_templates() -> String {
  Json::array(
    @drawing.built_in_templates().map(t => {
      Json::object({
        "name": Json::string(t.name),
        "title": Json::string(t.title),
        "assembly": Json::boolean(t.assembly),
      })
    }),
  ).stringify()
}

///|
/// What a sheet is made with, for the page: `properties`, the drawing's own texts by name; `cells`,
/// the text cells of its title block `{name, label, logo}`; `pictures`, those placed on it `{id,
/// box}`; `pictured`, how many pictures it shows with the logos.
fn furnished_on(
  d : @drawing.Drawing,
  sheet : UInt64,
  picture : @drawing.SheetPicture,
  out : Map[String, Json],
) -> Unit {
  let texts : Map[String, Json] = Map([])
  for key, value in d.properties() {
    if value is String(_) {
      texts[key] = value
    }
  }
  out["properties"] = Json::object(texts)
  let cells = []
  if d.sheets.iter().find_first(s => s.id == sheet)
    is Some({ title_block: Some(block), .. }) {
    for cell in block.cells {
      if cell.kind is Value(text) {
        cells.push(
          Json::object({
            "name": Json::string(cell.name),
            "label": Json::string(
              match cell.label {
                Some((label, _)) => label
                None => cell.name
              },
            ),
            "logo": Json::boolean(text.image is Some(_)),
          }),
        )
      }
    }
  }
  out["cells"] = Json::array(cells)
  let pictures = []
  if d.to_json() is Object({ "placed_images": Array(places), .. }) {
    for place in places {
      if place is Object({ "id": id, "sheet": String(on), "rect_mm": box, .. }) &&
        on == @drawing.encode_id(sheet) {
        pictures.push(Json::object({ "id": id, "box": box }))
      }
    }
  }
  out["pictures"] = Json::array(pictures)
  out["pictured"] = whole(picture.scene.pictures())
}
