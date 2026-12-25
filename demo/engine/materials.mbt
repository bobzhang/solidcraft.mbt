// What the bodies are made of: the materials of SolidCraft's library and the design's own, and the
// colours they give. Ported from crates/engine/src/cmd/materials.rs, `material.assign` in
// crates/engine/src/cmd/inspect.rs and crates/doc/embedded/assets/materials/library.rs.

///|
/// Name, density in g/cm³, and the colour and opacity of a body made of it.
let library_materials : ReadOnlyArray[
  (String, Double, ((Int32, Int32, Int32), Double)?),
] = [
  ("Default", 1.29, None),
  ("Steel", 7.85, Some(((158, 164, 172), 1.0))),
  ("Stainless Steel", 8.0, Some(((186, 191, 198), 1.0))),
  ("Aluminum", 2.70, Some(((204, 208, 214), 1.0))),
  ("Brass", 8.50, Some(((208, 172, 88), 1.0))),
  ("Copper", 8.96, Some(((204, 122, 80), 1.0))),
  ("Titanium", 4.43, Some(((150, 148, 158), 1.0))),
  ("Cast Iron", 7.20, Some(((104, 104, 110), 1.0))),
  ("ABS Plastic", 1.06, Some(((222, 222, 216), 1.0))),
  ("PLA", 1.24, Some(((110, 160, 222), 1.0))),
  ("Nylon", 1.14, Some(((236, 230, 214), 1.0))),
  ("Polycarbonate", 1.20, Some(((196, 216, 232), 1.0))),
  ("Oak", 0.75, Some(((190, 146, 92), 1.0))),
  ("Glass", 2.50, Some(((170, 208, 218), 0.25))),
]

///|
const MOST_MATERIALS : Int32 = 1000

///|
fn same_material(a : String, b : String) -> Bool {
  a.trim().to_owned().to_lower() == b.trim().to_owned().to_lower()
}

///|
fn fields_of(value : Json?) -> Map[String, Json] {
  match value {
    Some(Object(fields)) => fields
    _ => Map([])
  }
}

///|
/// A look of the file: its colour and opacity.
fn kept_look(value : Json?) -> ((Int32, Int32, Int32), Double)? {
  guard value is Some(Object({ "color": Array(parts), .. } as look)) else {
    return None
  }
  guard parts is [Number(r, ..), Number(g, ..), Number(b, ..)] else {
    return None
  }
  let opacity = match look.get("opacity") {
    Some(Number(x, ..)) if x >= 0.0 && x <= 1.0 => x
    _ => 1.0
  }
  Some(((r.to_int(), g.to_int(), b.to_int()), opacity))
}

///|
/// The design's own materials: name, density and look.
fn own_materials(
  s : Session,
) -> Array[(String, Double, ((Int32, Int32, Int32), Double)?)] {
  list_of(s.model.setting("user_materials")).filter_map(item => {
    match item {
      Object({ "name": String(name), "density": Number(density, ..), .. } as m) =>
        Some((name, density, kept_look(m.get("appearance"))))
      _ => None
    }
  })
}

///|
/// The looks of the bodies shown that have none but their material's, by the bodies' names. A
/// body with a colour and a material from the file it came from keeps the file's.
fn material_looks(s : Session) -> Map[String, ((Int32, Int32, Int32), Double)] {
  let out = Map([])
  if fields_of(s.model.setting("materials")).is_empty() {
    return out
  }
  let made = @inspect.Materials::of(s.model) catch { _ => return out }
  let from_file = fields_of(s.model.setting("file_materials"))
  let own = own_materials(s)
  for b in s.shown {
    if b.color is Some(_) || out.contains(b.name) || from_file.contains(b.name) {
      continue
    }
    let (name, _) = made.body(b.name)
    let look = match
      library_materials.iter().find_first(m => same_material(m.0, name)) {
      Some(m) => m.2
      None =>
        match own.iter().find_first(m => same_material(m.0, name)) {
          Some(m) => m.2
          None => None
        }
    }
    if look is Some(look) {
      out[b.name] = look
    }
  }
  out
}

///|
/// The colour and opacity a body is shown with; no colour for the plain one.
fn shown_look(
  s : Session,
  b : @build.Shown,
) -> ((Int32, Int32, Int32)?, Double) {
  match (b.color, s.made_looks.get(b.name)) {
    (None, Some((color, opacity))) => (Some(color), opacity)
    _ => (b.color, b.opacity)
  }
}

///|
fn material_json(
  m : (String, Double, ((Int32, Int32, Int32), Double)?),
) -> Json {
  let out : Map[String, Json] = {
    "name": Json::string(m.0),
    "density": Json::number(m.1),
  }
  if m.2 is Some(((r, g, b), opacity)) {
    out["color"] = Json::array([whole(r), whole(g), whole(b)])
    out["opacity"] = Json::number(opacity)
  }
  Json::object(out)
}

///|
/// `{"library": [{"name", "density", "color", "opacity"}], "own": the design's, alike, "bodies":
/// the material of each body shown, in their order, "weightless": names of bodies that don't count in
/// the weight}`, or `{"error"}`. Densities are in g/cm³.
#export_name("materials")
pub fn materials() -> String {
  let answer : Json = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    let made = @inspect.Materials::of(s.model)
    let known : Map[String, Json] = Map([])
    {
      "library": Json::array(
        library_materials.iter().map(material_json).collect(),
      ),
      "own": Json::array(own_materials(s).map(material_json)),
      "bodies": Json::array(
        s.shown.map(b => {
          match known.get(b.name) {
            Some(name) => name
            None => {
              let name = Json::string(made.body(b.name).0)
              known[b.name] = name
              name
            }
          }
        }),
      ),
      "weightless": Json::array(
        s.shown
        .filter(b => !made.adds_mass(b.name))
        .map(b => Json::string(b.name)),
      ),
    }
  } catch {
    e => { "error": Json::string(reason(e)) }
  }
  answer.stringify()
}

///|
/// Change what bodies are made of: `{"do": "assign", "bodies": places of bodies shown,
/// "material"}`; or the design's own materials: `"create"` with `name`, `density` in g/cm³ and a
/// `color` or none, `"edit"` with `material` and any of these (a null `color` takes it away), and
/// `"delete"` with `material` and, where it is in use, `replace`.
#export_name("material")
pub fn material(text : String) -> String {
  changed(solve=false, s => {
    guard @json.parse(text) is Object({ "do": String(what), .. } as asked) else {
      raise Unfit("Nothing was asked.")
    }
    let root = s.model.design.root()
    match what {
      "assign" => assign_material(s, root, asked)
      "create" => create_material(root, asked)
      "edit" => edit_material(s, root, asked)
      "delete" => delete_material(s, root, asked)
      _ => raise Unfit("Nothing was asked.")
    }
    s.model.design.take_root(root)
  })
}

///|
/// A material as the library or the design spells it.
fn material_called(
  root : Map[String, Json],
  name : String,
) -> String raise Unfit {
  if library_materials.iter().find_first(m => same_material(m.0, name))
    is Some(m) {
    return m.0
  }
  for item in list_of(root.get("user_materials")) {
    if item is Object({ "name": String(own), .. }) && same_material(own, name) {
      return own
    }
  }
  raise Unfit("There is no material called \{name}.")
}

///|
/// Keep a list or a table of the file, or leave it out when there is nothing in it.
fn keep_table(
  root : Map[String, Json],
  key : String,
  table : Map[String, Json],
) -> Unit {
  if table.is_empty() {
    root.remove(key)
  } else {
    root[key] = Json::object(table)
  }
}

///|
fn assign_material(
  s : Session,
  root : Map[String, Json],
  asked : Map[String, Json],
) -> Unit raise {
  let name = material_called(root, typed(asked, "material"))
  let bodies : Array[String] = []
  for place in list_of(asked.get("bodies")) {
    guard place is Number(i, ..) && s.shown.get(i.to_int()) is Some(b) else {
      raise Unfit("A body is not there any more.")
    }
    if !bodies.contains(b.name) {
      bodies.push(b.name)
    }
  }
  if bodies.is_empty() {
    raise Unfit("Choose the bodies first.")
  }
  let made = @inspect.Materials::of(s.model)
  let table = fields_of(root.get("materials")).copy()
  // A copy whose original gets the material too goes on following it.
  let following = []
  for body in bodies {
    let from = made.copied_from(body)
    if !from.is_empty() && from.iter().all(b => bodies.contains(b)) {
      table.remove(body)
      following.push(body)
    } else if name == "Default" && from.is_empty() {
      table.remove(body)
    } else {
      table[body] = Json::string(name)
    }
  }
  keep_table(root, "materials", table)
  if following.is_empty() {
    return
  }
  // Where what it follows comes to something else, it says it itself.
  let resolved = made.with_assigned(texts_of_table(table))
  for body in following {
    if !same_material(resolved.body(body).0, name) {
      table[body] = Json::string(name)
    }
  }
  keep_table(root, "materials", table)
}

///|
fn texts_of_table(table : Map[String, Json]) -> Map[String, String] {
  let out = Map([])
  for key, value in table {
    if value is String(text) {
      out[key] = text
    }
  }
  out
}

///|
/// The name of a new material, which no other has.
fn new_material_name(
  root : Map[String, Json],
  text : String,
  but? : String,
) -> String raise Unfit {
  let name = text.trim().to_owned()
  if name.is_empty() {
    raise Unfit("Type a name for the material.")
  }
  if @utf8.encode(name).length() > 128 || name.iter().any(c => c.is_control()) {
    raise Unfit("The name is too long, or has a character that can't be in it.")
  }
  if library_materials.iter().any(m => same_material(m.0, name)) {
    raise Unfit("\{name} is a material of the library.")
  }
  for item in list_of(root.get("user_materials")) {
    if item is Object({ "name": String(own), .. }) &&
      same_material(own, name) &&
      !(but is Some(but) && same_material(own, but)) {
      raise Unfit("The design has a material \{own} already.")
    }
  }
  name
}

///|
fn asked_density(asked : Map[String, Json]) -> Double raise Unfit {
  match asked.get("density") {
    Some(Number(x, ..)) if x > 0.0 && x <= 1000.0 => x
    _ =>
      raise Unfit(
        "The density is a number above 0 and at most 1000, in g/cm³.",
      )
  }
}

///|
/// The look of a colour, named as the material.
fn look_of_color(color : Json, name : String) -> Json raise Unfit {
  guard color is Array([Number(r, ..), Number(g, ..), Number(b, ..)]) &&
    [r, g, b].iter().all(x => x >= 0.0 && x <= 255.0) else {
    raise Unfit("A colour's parts go from 0 to 255.")
  }
  {
    "name": Json::string(name),
    "color": Json::array([r, g, b].map(x => Json::number(x.round()))),
    "opacity": Json::number(1.0),
  }
}

///|
fn create_material(
  root : Map[String, Json],
  asked : Map[String, Json],
) -> Unit raise Unfit {
  let name = new_material_name(root, typed(asked, "name"))
  let own = list_of(root.get("user_materials"))
  if own.length() >= MOST_MATERIALS {
    raise Unfit("A design has at most \{MOST_MATERIALS} materials of its own.")
  }
  let made : Map[String, Json] = {
    "name": Json::string(name),
    "density": Json::number(asked_density(asked)),
  }
  match asked.get("color") {
    None | Some(Null) => ()
    Some(color) => made["appearance"] = look_of_color(color, name)
  }
  root["user_materials"] = Json::array([..own, Json::object(made)])
}

///|
fn own_material_at(
  root : Map[String, Json],
  name : String,
) -> (Int32, Map[String, Json]) raise Unfit {
  for i, item in list_of(root.get("user_materials")) {
    if item is Object({ "name": String(own), .. } as fields) &&
      same_material(own, name) {
      return (i, fields)
    }
  }
  raise Unfit("The design has no material \{name} of its own.")
}

///|
/// What uses a material: bodies, and rows of the table of variants.
fn material_uses(
  root : Map[String, Json],
  name : String,
) -> (Array[String], Array[String]) {
  let bodies = []
  for body, material in fields_of(root.get("materials")) {
    if material is String(m) && same_material(m, name) {
      bodies.push(body)
    }
  }
  let table = fields_of(root.get("configs"))
  let of = material_columns(table)
  let rows = list_of(table.get("rows")).filter_map(row => {
    guard row is Object(fields) else { return None }
    let cells = list_of(fields.get("cells"))
    if of
      .iter()
      .any(i => cells.get(i) is Some(String(m)) && same_material(m, name)) {
      Some(typed(fields, "name"))
    } else {
      None
    }
  })
  (bodies, rows)
}

///|
/// The columns of the table of variants that say materials.
fn material_columns(table : Map[String, Json]) -> Array[Int32] {
  let out = []
  for i, column in list_of(table.get("columns")) {
    if column is Object({ "material": _, .. }) {
      out.push(i)
    }
  }
  out
}

///|
/// Let all that uses the material `from` use `to`.
fn move_material(
  s : Session,
  root : Map[String, Json],
  from : String,
  to : String,
) -> Unit raise {
  let made = @inspect.Materials::of(s.model)
  let materials = fields_of(root.get("materials")).copy()
  for body in material_uses(root, from).0 {
    if to == "Default" && made.copied_from(body).is_empty() {
      materials.remove(body)
    } else {
      materials[body] = Json::string(to)
    }
  }
  keep_table(root, "materials", materials)
  guard root.get("configs") is Some(Object(table)) else { return }
  let of = material_columns(table)
  if of.is_empty() {
    return
  }
  let table = table.copy()
  table["rows"] = Json::array(
    list_of(table.get("rows")).map(row => {
      guard row is Object(fields) else { return row }
      let cells = list_of(fields.get("cells")).copy()
      for i in of {
        if cells.get(i) is Some(String(m)) && same_material(m, from) {
          cells[i] = Json::string(to)
        }
      }
      let fields = fields.copy()
      if fields.contains("cells") {
        fields["cells"] = Json::array(cells)
      }
      Json::object(fields)
    }),
  )
  root["configs"] = Json::object(table)
}

///|
fn edit_material(
  s : Session,
  root : Map[String, Json],
  asked : Map[String, Json],
) -> Unit raise {
  let (place, old) = own_material_at(root, typed(asked, "material"))
  let was = typed(old, "name")
  let fields = old.copy()
  let name = match asked.get("name") {
    Some(String(text)) => new_material_name(root, text, but=was)
    _ => was
  }
  fields["name"] = Json::string(name)
  if asked.contains("density") {
    fields["density"] = Json::number(asked_density(asked))
  }
  // A look named as the material goes on being named so.
  if fields.get("appearance") is Some(Object(look)) &&
    look.get("name") == Some(Json::string(was)) {
    let look = look.copy()
    look["name"] = Json::string(name)
    fields["appearance"] = Json::object(look)
  }
  match asked.get("color") {
    None => ()
    Some(Null) => fields.remove("appearance")
    Some(color) => fields["appearance"] = look_of_color(color, name)
  }
  let own = list_of(root.get("user_materials")).copy()
  own[place] = Json::object(fields)
  root["user_materials"] = Json::array(own)
  if name != was {
    move_material(s, root, was, name)
    if root.get("file_materials") is Some(Object(table)) {
      let table = table.copy()
      for body, material in fields_of(root.get("file_materials")) {
        if material is String(m) && same_material(m, was) {
          table[body] = Json::string(name)
        }
      }
      root["file_materials"] = Json::object(table)
    }
  }
}

///|
fn delete_material(
  s : Session,
  root : Map[String, Json],
  asked : Map[String, Json],
) -> Unit raise {
  let (place, old) = own_material_at(root, typed(asked, "material"))
  let name = typed(old, "name")
  let (bodies, rows) = material_uses(root, name)
  match typed(asked, "replace") {
    "" =>
      if !bodies.is_empty() || !rows.is_empty() {
        let used = [..bodies, ..rows.map(row => "the variant \{row}")]
        let more = if used.length() > 10 {
          " and \{used.length() - 10} more"
        } else {
          ""
        }
        raise Unfit(
          "\{name} is used by \{used.iter().take(10).join(", ")}\{more}: choose what they are made of instead.",
        )
      }
    other => {
      let other = material_called(root, other)
      if same_material(other, name) {
        raise Unfit("Choose another material to take its place.")
      }
      move_material(s, root, name, other)
    }
  }
  let own = list_of(root.get("user_materials")).copy()
  own.remove(place) |> ignore
  if own.is_empty() {
    root.remove("user_materials")
  } else {
    root["user_materials"] = Json::array(own)
  }
}
