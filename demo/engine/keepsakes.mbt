// What a design keeps beside its shape: named views and its Home view, notes at points of it, and
// its properties.

///|
let property_names : Array[String] = [
  "project", "part_number", "revision", "author", "organization", "description",
  "material", "finish", "license",
]

///|
/// `{"views": [camera], "home": camera or null, "notes": [{"id", "anchor", "text", "hidden",
/// "component"}], "properties": {name: text}, "written": the expression the part number follows}`,
/// or `{"error"}`. A camera is as the file has it.
#export_name("keepsakes")
pub fn keepsakes() -> String {
  let answer : Json = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    let root = s.model.design.root()
    let said = match root.get("metadata") {
      Some(Object(all)) => all
      _ => Map([])
    }
    let properties : Map[String, Json] = Map([])
    for name in property_names {
      if said.get(name) is Some(String(text)) && text != "" {
        properties[name] = Json::string(text)
      }
    }
    Json::object({
      "views": Json::array(list_of(root.get("named_views"))),
      "home": root.get("home_view").unwrap_or(Json::null()),
      "notes": Json::array(list_of(root.get("notes"))),
      "properties": Json::object(properties),
      "written": said.get("part_number_expression").unwrap_or(Json::null()),
    })
  } catch {
    e => { "error": Json::string(reason(e)) }
  }
  answer.stringify()
}

///|
/// Change what the design keeps: `{"do": "view", "name", "camera"}`, `"rename_view"` with `name`
/// and `to`, `"delete_view"`, `"home"` with a `camera` or none to forget it, `"note"` with
/// `anchor` and `text`, `"change_note"` with `id` and any of `text`, `anchor` and `hidden`,
/// `"delete_note"`, `"frame"` with the design's own `front` and `top`
/// in `frame` or none, `"plane_size"` with `id` and `extent`, and `"properties"` with `values`, where an empty text takes one away.
#export_name("keepsake")
pub fn keepsake(text : String) -> String {
  changed(solve=false, s => {
    guard @json.parse(text) is Object({ "do": String(what), .. } as asked) else {
      raise Unfit("Nothing was asked.")
    }
    let root = s.model.design.root()
    match what {
      "view" | "rename_view" | "delete_view" => keep_camera(root, what, asked)
      "home" =>
        match asked.get("camera") {
          Some(Object(camera)) =>
            root["home_view"] = Json::object(kept_camera("", camera))
          _ => root.remove("home_view")
        }
      "frame" => {
        // The design's own front and top: two axes of the world, square to each other.
        let axis = (v : Json?) => {
          if v is Some([Number(x, ..), Number(y, ..), Number(z, ..)]) &&
            x.abs() + y.abs() + z.abs() == 1.0 &&
            x.abs().max(y.abs()).max(z.abs()) == 1.0 {
            Some(@values.vec3(x, y, z))
          } else {
            None
          }
        }
        match asked.get("frame") {
          Some(Object(frame)) => {
            guard axis(frame.get("front")) is Some(front) &&
              axis(frame.get("top")) is Some(top) &&
              dot(front, top) == 0.0 else {
              raise Unfit("The front and the top are two axes at right angles.")
            }
            root["view_frame"] = { "front": point(front), "top": point(top) }
          }
          _ => root.remove("view_frame")
        }
      }
      "plane_size" => keep_plane_size(root, asked)
      "note" | "change_note" | "delete_note" => keep_note(root, what, asked)
      "properties" => keep_properties(root, asked)
      _ => raise Unfit("Nothing was asked.")
    }
    s.model.design.take_root(root)
  })
}

///|
fn view_name(asked : Map[String, Json], key : String) -> String raise Unfit {
  let name = typed(asked, key).trim().to_owned()
  if name.char_length() > 128 {
    raise Unfit("The name is too long.")
  }
  name
}

///|
fn keep_camera(
  root : Map[String, Json],
  what : String,
  asked : Map[String, Json],
) -> Unit raise Unfit {
  let views = list_of(root.get("named_views"))
  let place = (name : String) => {
    views.search_by(v => v is Object({ "name": String(n), .. }) && n == name)
  }
  let mut name = view_name(asked, "name")
  match what {
    "view" => {
      guard asked.get("camera") is Some(Object(camera)) else {
        raise Unfit("There is no view to keep.")
      }
      if name == "" {
        let mut n = views.length() + 1
        while place("Named View\{n}") is Some(_) {
          n += 1
        }
        name = "Named View\{n}"
      }
      if views.length() >= 1000 {
        raise Unfit("The design has too many named views.")
      }
      let kept = kept_camera(name, camera)
      if place(name) is Some(i) {
        views.remove(i) |> ignore
      }
      views.push(Json::object(kept))
    }
    _ => {
      guard place(name) is Some(i) else {
        raise Unfit("The design has no view called \{name}.")
      }
      if what == "delete_view" {
        views.remove(i) |> ignore
      } else {
        let to = view_name(asked, "to")
        if to == "" {
          raise Unfit("Give the view a name.")
        }
        if place(to) is Some(other) && other != i {
          raise Unfit("Another view is called \{to}.")
        }
        guard views[i] is Object(view) else { return }
        let view = view.copy()
        view["name"] = Json::string(to)
        views[i] = Json::object(view)
      }
    }
  }
  if views.is_empty() {
    root.remove("named_views")
  } else {
    root["named_views"] = Json::array(views)
  }
}

///|
/// A camera as a design keeps it.
fn kept_camera(
  name : String,
  camera : Map[String, Json],
) -> Map[String, Json] raise Unfit {
  let number = (key : String) => {
    guard camera.get(key) is Some(Number(x, ..)) &&
      @values.is_finite(x) &&
      x.abs() <= 1.0e9 else {
      raise Unfit("There is no view to keep.")
    }
    x
  }
  guard camera.get("target")
    is Some([Number(x, ..), Number(y, ..), Number(z, ..)]) else {
    raise Unfit("There is no view to keep.")
  }
  let (distance, fov) = (number("distance"), number("fov"))
  if !(distance > 0.0 && fov >= 0.0 && fov < 3.141592653589793) {
    raise Unfit("There is no view to keep.")
  }
  let kept : Map[String, Json] = {
    "name": Json::string(name),
    "target": point(@values.vec3(x, y, z)),
    "yaw": Json::number(number("yaw")),
    "pitch": Json::number(number("pitch")),
    "distance": Json::number(distance),
    "fov": Json::number(fov),
    "roll": Json::number(
      if camera.contains("roll") {
        number("roll")
      } else {
        0.0
      },
    ),
    "up": Json::string("z"),
  }
  if camera.get("frame") is Some(Object(_) as frame) {
    kept["frame"] = frame
  }
  kept
}

///|
/// How large the construction plane `id` is drawn: `extent`, `[x0, y0, x1, y1]` in the plane's own
/// x and y from its origin in mm, or none for a size that suits the design.
fn keep_plane_size(
  root : Map[String, Json],
  asked : Map[String, Json],
) -> Unit raise Unfit {
  guard asked.get("id") is Some(Number(id, ..)) else {
    raise Unfit("The plane is not there any more.")
  }
  let sizes = match root.get("plane_extents") {
    Some(Object(all)) => all.copy()
    _ => Map([])
  }
  let id = id.to_uint64().to_string()
  match asked.get("extent") {
    Some([Number(a, ..), Number(b, ..), Number(c, ..), Number(d, ..)] as extent) => {
      if [a, b, c, d].iter().any(x => !(x.abs() <= 1.0e7)) ||
        !(c - a >= 1.0e-3 && d - b >= 1.0e-3) {
        raise Unfit(
          "The plane needs a width and a height above 0, within 10 km.",
        )
      }
      sizes[id] = extent
    }
    _ => sizes.remove(id)
  }
  keep_table(root, "plane_extents", sizes)
}

///|
fn keep_note(
  root : Map[String, Json],
  what : String,
  asked : Map[String, Json],
) -> Unit raise Unfit {
  let notes = list_of(root.get("notes"))
  let text = typed(asked, "text")
  let read = () => {
    if text.trim().is_empty() {
      raise Unfit("Type the text of the note.")
    }
    if text.char_length() > 4000 {
      raise Unfit("The note is too long: it has room for 4000 characters.")
    }
    Json::string(text)
  }
  let place = () => {
    guard asked.get("anchor")
      is Some([Number(x, ..), Number(y, ..), Number(z, ..)]) else {
      raise Unfit("Click where the note belongs.")
    }
    point(@values.vec3(x, y, z))
  }
  if what == "note" {
    if notes.length() >= 10000 {
      raise Unfit("The design has too many notes.")
    }
    let (text, anchor) = (read(), place())
    guard root.get("next_id") is Some(Number(id, ..)) else {
      raise Unfit("The design has no number for a new note.")
    }
    root["next_id"] = Json::number(id + 1.0)
    notes.push({ "id": Json::number(id), "anchor": anchor, "text": text })
  } else {
    guard notes.search_by(n => {
        n is Object(n) &&
        n.get("id") is Some(Number(id, ..)) &&
        asked.get("id") is Some(Number(wanted, ..)) &&
        id == wanted
      })
      is Some(i) &&
      notes[i] is Object(note) else {
      raise Unfit("The note is not there any more.")
    }
    if what == "delete_note" {
      notes.remove(i) |> ignore
    } else {
      let note = note.copy()
      if asked.contains("text") {
        note["text"] = read()
      }
      if asked.contains("anchor") {
        note["anchor"] = place()
      }
      match asked.get("hidden") {
        Some(True) => note["hidden"] = Json::boolean(true)
        Some(False) => note.remove("hidden")
        _ => ()
      }
      notes[i] = Json::object(note)
    }
  }
  if notes.is_empty() {
    root.remove("notes")
  } else {
    root["notes"] = Json::array(notes)
  }
}

///|
fn keep_properties(
  root : Map[String, Json],
  asked : Map[String, Json],
) -> Unit raise Unfit {
  guard asked.get("values") is Some(Object(values)) else {
    raise Unfit("Nothing was asked.")
  }
  let kept = match root.get("metadata") {
    Some(Object(all)) => all.copy()
    _ => Map([])
  }
  for name, value in values {
    guard property_names.contains(name) && value is String(text) else {
      raise Unfit("A design has no property called \{name}.")
    }
    if @utf8.encode(text).length() > 4096 {
      raise Unfit("The \{name.replace_all(old="_", new=" ")} is too long.")
    }
    for c in text {
      if c.is_control() && !(c is ('\n' | '\t' | '\r')) {
        raise Unfit(
          "The \{name.replace_all(old="_", new=" ")} has a character that can't be kept.",
        )
      }
    }
    let had = kept.get(name)
    if text == "" {
      kept.remove(name)
    } else {
      kept[name] = Json::string(text)
    }
    // A part number typed in doesn't follow its expression any more.
    if name == "part_number" && kept.get(name) != had {
      kept.remove("part_number_expression")
    }
  }
  if kept.is_empty() {
    root.remove("metadata")
  } else {
    root["metadata"] = Json::object(kept)
  }
}
