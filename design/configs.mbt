// The table of configurations: rows are variants of the design, columns what they set. Ported
// from `crates/doc/src/config.rs` and `crates/engine/src/cmd/config.rs`.
//
// The table stays as the file has it, and what is changed is written into it. Columns for the
// looks of single faces are kept and copied with their rows, but none is added or applied here.

///|
/// What a column of the table sets.
#derive(Eq)
pub(all) enum Column {
  /// The expression of a parameter.
  Param(String)
  /// Whether a feature is suppressed, by its id; then a joint, a placement, a timeline folder.
  Suppress(UInt64)
  SuppressJoint(UInt64)
  SuppressOccurrence(UInt64)
  SuppressFolder(UInt64)
  /// What a body is made of, and how a body and a component look.
  Material(String)
  Appearance(String)
  ComponentAppearance(UInt64)
  /// The look of a face, as the file has it.
  FaceAppearance(Json)
}

///|
/// A row by its id or its name.
pub(all) enum RowKey {
  Id(UInt64)
  Name(String)
}

///|
fn RowKey::text(self : RowKey) -> String {
  match self {
    Id(id) => id.to_string()
    Name(name) => name
  }
}

///|
const MAX_COLUMNS : Int32 = 500

///|
const MAX_ROWS : Int32 = 2000

///|
/// The library of materials, as the file names them.
let materials : ReadOnlyArray[String] = [
  "Default", "Steel", "Stainless Steel", "Aluminum", "Brass", "Copper", "Titanium",
  "Cast Iron", "ABS Plastic", "PLA", "Nylon", "Polycarbonate", "Oak", "Glass",
]

///|
/// The design's file with its table of configurations, while it is changed.
priv struct Configs {
  root : Map[String, Json]
  table : Map[String, Json]
}

///|
fn configs_of(root : Map[String, Json]) -> Configs {
  match root.get("configs") {
    Some(Object(table)) => { root, table, }
    _ => {
      let table = Map([])
      root["configs"] = Json::object(table)
      { root, table, }
    }
  }
}

///|
/// The list `name` to change it in place.
fn own_list(fields : Map[String, Json], name : String) -> Array[Json] {
  match fields.get(name) {
    Some(Array(list)) => list
    _ => {
      let list = []
      fields[name] = Json::array(list)
      list
    }
  }
}

///|
fn Column::read(json : Json) -> Column raise DesignError {
  let id = (value : Json) => {
    guard whole(Some(value)) is Some(id) else {
      raise Invalid(
        "damaged design: a column of the configurations is not whole",
      )
    }
    id
  }
  match json {
    { "param": String(name), .. } => Param(name)
    { "suppress": value, .. } => Suppress(id(value))
    { "suppress_joint": value, .. } => SuppressJoint(id(value))
    { "suppress_occurrence": value, .. } => SuppressOccurrence(id(value))
    { "suppress_folder": value, .. } => SuppressFolder(id(value))
    { "material": String(body), .. } => Material(body)
    { "appearance": String(body), .. } => Appearance(body)
    { "component_appearance": value, .. } => ComponentAppearance(id(value))
    { "face_appearance": target, .. } => FaceAppearance(target)
    _ =>
      raise Invalid(
        "damaged design: a column of the configurations is not whole",
      )
  }
}

///|
pub fn Column::to_json(self : Column) -> Json {
  match self {
    Param(name) => { "param": Json::string(name) }
    Suppress(id) => { "suppress": id_json(id) }
    SuppressJoint(id) => { "suppress_joint": id_json(id) }
    SuppressOccurrence(id) => { "suppress_occurrence": id_json(id) }
    SuppressFolder(id) => { "suppress_folder": id_json(id) }
    Material(body) => { "material": Json::string(body) }
    Appearance(body) => { "appearance": Json::string(body) }
    ComponentAppearance(id) => { "component_appearance": id_json(id) }
    FaceAppearance(target) => { "face_appearance": target }
  }
}

///|
fn Configs::columns(self : Configs) -> Array[Column] raise DesignError {
  let out = []
  for column in items_at(self.table, "columns") {
    out.push(Column::read(column))
  }
  out
}

///|
fn Configs::rows(self : Configs) -> Array[Map[String, Json]] {
  items_at(self.table, "rows").filter_map(row => {
    if row is Object(row) {
      Some(row)
    } else {
      None
    }
  })
}

///|
fn cells_of(row : Map[String, Json]) -> Array[String] {
  items_at(row, "cells").map(cell => {
    if cell is String(text) {
      text
    } else {
      ""
    }
  })
}

///|
fn set_cells(row : Map[String, Json], cells : Array[String]) -> Unit {
  row["cells"] = Json::array(cells.map(text => Json::string(text)))
}

///|
fn Configs::row(self : Configs, key : RowKey) -> Map[String, Json]? {
  self
  .rows()
  .iter()
  .find_first(row => {
    match key {
      Id(id) => id_at(row, "id") == Some(id)
      Name(name) => text_at(row, "name") == name
    }
  })
}

///|
fn Configs::active(self : Configs) -> String? {
  if self.table.get("active") is Some(String(name)) {
    Some(name)
  } else {
    None
  }
}

///|
/// The record `id` of the list `name` of the design.
fn Configs::item(
  self : Configs,
  name : String,
  id : UInt64,
) -> Map[String, Json]? {
  let list = if name == "joints" {
    joints_of(self.root)
  } else {
    items_at(self.root, name).filter_map(item => {
      if item is Object(item) {
        Some(item)
      } else {
        None
      }
    })
  }
  list.iter().find_first(item => id_at(item, "id") == Some(id))
}

///|
/// The features and joints of a folder and of those in it, or only one of these kinds.
fn Configs::held(
  self : Configs,
  folder : UInt64,
  lists~ : ArrayView[String] = ["features", "joints"],
) -> Array[Map[String, Json]] {
  let folders = items_at(self.root, "timeline_groups").filter_map(f => {
    if f is Object(f) {
      Some(f)
    } else {
      None
    }
  })
  let seen : Set[UInt64] = Set([])
  let todo = [folder]
  let out = []
  while todo.pop() is Some(id) {
    guard !seen.contains(id) else { continue }
    seen.insert(id)
    for f in folders {
      if f.contains("parent") && id_at(f, "parent") == Some(id) {
        todo.push(id_at(f, "id").unwrap_or(0))
      }
      if id_at(f, "id") == Some(id) {
        for list in lists {
          for id in ids_at(f, list) {
            if self.item(list, id) is Some(item) {
              out.push(item)
            }
          }
        }
      }
    }
  }
  out
}

///|
/// A list of those left out by the row that was applied last.
fn Configs::left_out(self : Configs) -> Array[UInt64] {
  ids_at(self.table, "suppressed_occurrences")
}

///|
/// The name of an item, when it is the only one called so and is no number; else its id.
fn Configs::name_or_id(self : Configs, list : String, id : UInt64) -> String {
  let named = if list == "joints" {
    joints_of(self.root)
  } else {
    items_at(self.root, list).filter_map(item => {
      if item is Object(item) {
        Some(item)
      } else {
        None
      }
    })
  }
  guard named.iter().find_first(item => id_at(item, "id") == Some(id))
    is Some(item) else {
    return id.to_string()
  }
  let name = text_at(item, "name")
  if name == "" ||
    name.iter().all(c => c.is_ascii_digit()) ||
    named.iter().filter(item => text_at(item, "name") == name).count() > 1 {
    id.to_string()
  } else {
    name
  }
}

///|
/// How a column is called: its kind and what it is for.
fn Configs::key(self : Configs, column : Column) -> String {
  match column {
    Param(name) => "param:\{name}"
    Suppress(id) => "suppress:\{self.name_or_id("features", id)}"
    SuppressJoint(id) => "suppress_joint:\{self.name_or_id("joints", id)}"
    SuppressOccurrence(id) => "suppress_occurrence:\{id}"
    SuppressFolder(id) =>
      "suppress_folder:\{self.name_or_id("timeline_groups", id)}"
    Material(body) => "material:\{body}"
    Appearance(body) => "appearance:\{body}"
    ComponentAppearance(id) => "component_appearance:\{id}"
    FaceAppearance(target) =>
      if target is Object(target) {
        let body = text_at(target, "body")
        "face_appearance:\{@utf8.encode(body).length()}:\{body}\{text_at(target, "name")}"
      } else {
        "face_appearance:"
      }
  }
}

///|
/// How a column is headed (`crates/engine/src/cmd/config.rs`).
fn Configs::label(self : Configs, column : Column) -> String {
  let named = (list : String, id : UInt64) => {
    self.item(list, id).map_or(id.to_string(), item => text_at(item, "name"))
  }
  match column {
    SuppressOccurrence(id) => "Suppress Occurrence: \{named("occurrences", id)}"
    SuppressJoint(id) => "Suppress Joint: \{named("joints", id)}"
    SuppressFolder(id) => "Suppress Folder: \{named("timeline_groups", id)}"
    ComponentAppearance(id) => "Component: \{named("components", id)}"
    _ => self.key(column)
  }
}

///|
/// A number as files of SolidCraft spell one with a fraction.
fn fraction(n : Double) -> String {
  let text = Json::number(n).stringify()
  if text.contains_char('.') || text.contains_char('e') {
    text
  } else {
    text + ".0"
  }
}

///|
/// A look as a cell has it.
fn look_text(look : Map[String, Json]) -> String {
  let parts = ["\"name\":\{Json::string(text_at(look, "name")).stringify()}"]
  parts.push("\"color\":\{Json::array(items_at(look, "color")).stringify()}")
  let opacity = if look.get("opacity") is Some(Number(n, ..)) { n } else { 1 }
  parts.push("\"opacity\":\{fraction(opacity)}")
  if look.get("origin") is Some(Object(_) as origin) {
    parts.push("\"origin\":\{origin.stringify()}")
  }
  if look.get("pbr") is Some(Object(pbr)) {
    let values = []
    for name in ["metallic", "roughness", "dielectric_ior"] {
      if pbr.get(name) is Some(Number(n, ..)) {
        values.push("\"\{name}\":\{fraction(n)}")
      }
    }
    parts.push("\"pbr\":{\{values.join(",")}}")
  }
  "{\{parts.join(",")}}"
}

///|
/// The look a cell says, `None` for that of the material.
fn look_cell(text : String) -> Map[String, Json]? raise DesignError {
  let text = text.trim().to_owned()
  if text == "" || text.to_lower() == "default" {
    return None
  }
  if too_long(text) {
    raise Invalid("appearance value too long")
  }
  let unknown = "unknown configuration appearance `\{text}`"
  guard text.has_prefix("{") else {
    raise Invalid(
      unknown +
      " (this version doesn't have SolidCraft's library of appearances: give a colour)",
    )
  }
  guard parse(text) is Object(look) else { raise Invalid(unknown) }
  guard look.get("name") is Some(String(name)) &&
    look.get("color")
    is Some(Array([Number(r, ..), Number(g, ..), Number(b, ..)])) &&
    [r, g, b].iter().all(n => n >= 0 && n <= 255 && n == n.floor()) &&
    look.get("opacity") is (None | Some(Number(_))) else {
    raise Invalid(unknown)
  }
  let opacity = if look.get("opacity") is Some(Number(n, ..)) { n } else { 1 }
  if name.iter().count() > 128 || !(opacity >= 0.0 && opacity <= 1.0) {
    raise Invalid(
      "appearance requires a name up to 128 characters and opacity in 0..1",
    )
  }
  look["opacity"] = Json::number(opacity)
  Some(look)
}

///|
/// Whether a cell says that something is suppressed.
fn suppression_cell(text : String) -> Bool raise DesignError {
  match text.trim().to_owned().to_lower() {
    "true" | "1" | "yes" => true
    "false" | "0" | "no" => false
    _ => raise Invalid("suppression must be true or false")
  }
}

///|
/// The library of materials, and those of the design.
fn Configs::materials(self : Configs) -> Array[String] {
  let own = items_at(self.root, "user_materials").filter_map(m => {
    if m is Object(m) {
      Some(text_at(m, "name"))
    } else {
      None
    }
  })
  [..materials, ..own]
}

///|
/// A material as the library or the design spells it, `None` for the usual one.
fn Configs::material_cell(
  self : Configs,
  text : String,
) -> String? raise DesignError {
  let asked = text.trim().to_owned().to_lower()
  match self.materials().iter().find_first(name => name.to_lower() == asked) {
    Some("Default") => None
    Some(name) => Some(name)
    None => raise Invalid("unknown configuration material `\{text}`")
  }
}

///|
/// The looks of bodies or of components.
fn Configs::looks(self : Configs, of : String) -> Map[String, Json] {
  match self.root.get("appearances") {
    Some(Object(looks)) if looks.get(of) is Some(Object(looks)) => looks
    _ => Map([])
  }
}

///|
/// What the design has now for a column, as a cell; `None` when there is no such thing.
fn Configs::current(self : Configs, table : Table, column : Column) -> String? {
  let on = (item : Map[String, Json]) => is_true(item, "suppressed").to_string()
  let look = (of : String, name : String) => {
    if self.looks(of).get(name) is Some(Object(look)) {
      look_text(look)
    } else {
      ""
    }
  }
  match column {
    Param(name) =>
      if table.text(name) is Some(i) {
        Some(@paramtext.exported(table.texts[i].text, table.texts[i].built))
      } else if table.param(name) is Some(i) {
        Some(table.params[i].expr)
      } else if table.input(name) is Some(named) {
        // A saved bare length is in mm, while one typed is in the design's unit.
        let input = named.input
        if input.kind is Length &&
          table.units != "mm" &&
          @expr.is_bare_number(input.expr) {
          Some("\{input.expr.trim()} mm")
        } else {
          Some(input.expr)
        }
      } else {
        None
      }
    Suppress(id) => self.item("features", id).map(on)
    SuppressJoint(id) => self.item("joints", id).map(on)
    SuppressOccurrence(id) =>
      self
      .item("occurrences", id)
      .map(_ => self.left_out().contains(id).to_string())
    SuppressFolder(id) =>
      self
      .item("timeline_groups", id)
      .map(_ => {
        let held = self.held(id)
        (!held.is_empty() && held.all(item => is_true(item, "suppressed"))).to_string()
      })
    Material(body) =>
      match self.root.get("materials") {
        Some(Object(of)) if of.get(body) is Some(String(name)) => Some(name)
        _ => Some("Default")
      }
    Appearance(body) => Some(look("bodies", body))
    ComponentAppearance(id) => Some(look("components", id.to_string()))
    FaceAppearance(_) => None
  }
}

///|
/// An id that nothing has yet. The file counts them.
fn Configs::take_id(self : Configs) -> UInt64 raise DesignError {
  let mut id = UInt64::max(whole(self.root.get("next_id")).unwrap_or(1), 1)
  for list in ["features", "components", "occurrences", "timeline_groups"] {
    for item in items_at(self.root, list) {
      if item is Object(item) && id_at(item, "id") is Some(own) && own >= id {
        id = own + 1
      }
    }
  }
  for row in self.rows() {
    if id_at(row, "id") is Some(own) && own >= id {
      id = own + 1
    }
  }
  if id >= 9007199254740991 {
    raise Invalid("too many items in the design")
  }
  self.root["next_id"] = id_json(id + 1)
  id
}

///|
/// The number that tells a new row from others that had its id: the same for the same id and
/// name (`row_identity_seed` and splitmix64 of `crates/doc/src/ids.rs`).
fn row_identity(id : UInt64, name : String, used : Set[UInt64]) -> UInt64 {
  let mut state = 0xcbf29ce484222325UL
  let mix = (byte : UInt64) => state = (state ^ byte) * 0x100000001b3UL
  for i in 0..<8 {
    mix((id >> (8 * i)) & 255)
  }
  for byte in @utf8.encode(name) {
    mix(byte.to_uint64())
  }
  while true {
    state = state + 0x9e3779b97f4a7c15UL
    let mut z = state
    z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9UL
    z = (z ^ (z >> 27)) * 0x94d049bb133111ebUL
    z = z ^ (z >> 31)
    if z != 0 && !used.contains(z) {
      return z
    }
  }
  state
}

///|
fn Configs::add_row(
  self : Configs,
  name : String,
  cells : Array[String],
) -> UInt64 raise DesignError {
  let rows = own_list(self.table, "rows")
  if rows.length() >= MAX_ROWS {
    raise Invalid("configuration table limit is \{MAX_ROWS} rows")
  }
  let id = self.take_id()
  let had = match self.table.get("row_identities") {
    Some(Object(had)) => had.copy()
    _ => Map([])
  }
  let used : Set[UInt64] = Set([])
  for own in had.values() {
    // They have more digits than a Double: read as they are written.
    try @string.parse_uint64(own.stringify()) catch {
      _ => ()
    } noraise {
      n => used.insert(n)
    }
  }
  let own = row_identity(id, name, used)
  had[id.to_string()] = Json::number(own.to_double(), repr=own.to_string())
  self.table["row_identities"] = sorted_ids(had)
  let row : Map[String, Json] = {
    "id": id_json(id),
    "name": Json::string(name),
  }
  set_cells(row, cells)
  rows.push(Json::object(row))
  id
}

///|
/// Fields that are ids, in their order.
fn sorted_ids(fields : Map[String, Json]) -> Json {
  let ids = fields.to_array()
  ids.sort_by((a, b) => {
    let by = a.0.length().compare(b.0.length())
    if by != 0 {
      by
    } else {
      a.0.lexical_compare(b.0)
    }
  })
  Json::object(Map::from_array(ids))
}
