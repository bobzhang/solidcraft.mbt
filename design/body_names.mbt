// Another name for a body, and with it for everything that says the body by its name. Ported from
// `rename_one`, `apply_feature_body_renames` and `remap_feature_bodies` of
// `crates/engine/src/cmd/browser.rs`, `rename_body_keys_slice`, `pin_body_names` and
// `pattern_pins` of `crates/doc/src/document.rs`, `rename_bodies` of `crates/doc/src/drawing.rs`
// and `follow_placed_renames` of `crates/engine/src/cmd/sketch_project.rs`.
//
// Which feature made the body, and what the bodies of the others are called, takes the evaluated
// model: `rename_body` of the package `timeline` finds that out and calls what is here.

///|
/// The longest name of a body, in characters.
const MAX_BODY_NAME : Int32 = 128

///|
/// Where a feature keeps the name of a body.
pub(all) enum BodySlot {
  /// Its body with this number, in the order it makes them.
  Made(Int32)
  /// The piece with this number that a join split off what it joined.
  Split(Int32)
  /// The member of a frame along this line.
  Member(String)
}

///|
/// The names the bodies of a feature have now, written down so that they keep them.
pub(all) enum HeldNames {
  /// In the order it makes them.
  InOrder(Array[String])
  /// By the lines of a frame's members.
  ByLine(Map[String, String])
}

///|
/// A body's new name, and what the model says of it.
pub(all) struct NewBodyName {
  old : String
  name : String
  /// The feature that keeps the name.
  maker : UInt64
  slot : BodySlot
  /// The names the bodies of `maker` have now.
  own : HeldNames
  /// Those of later features that would be called otherwise once this body is.
  held : Array[(UInt64, HeldNames)]
  /// From which feature of the timeline on `old` is this body, and not an earlier one.
  from : Int32
  /// Pieces that joins split off this body and that are called after it, by the names they have now.
  along : Map[String, String]
}

///|
/// A body's name without the spaces around it; raises for one a body can't have.
pub fn checked_body_name(name : String) -> String raise DesignError {
  let name = name.trim().to_owned()
  if name == "" || name.iter().count() > MAX_BODY_NAME {
    raise Invalid("a body's name must be 1…\{MAX_BODY_NAME} characters")
  }
  if name
    .iter()
    .any(c => {
      let c = c.to_int()
      c < 0x20 || (c >= 0x7f && c < 0xa0)
    }) {
    raise Invalid(
      "a body's name must not contain line breaks or other control characters",
    )
  }
  name
}

///|
/// The fields whose strings name bodies, wherever they are in a feature (`BODY_KEYS`, and the
/// other fields of the type `BodyName`).
let body_keys : Array[String] = [
  "body", "bodies", "member", "target", "target_bodies", "targets", "tools", "tool_body",
  "tool_bodies", "faces_body", "path_body", "face_bodies", "with", "with_more",
]

///|
/// The fields that hold names of faces and edges.
let face_keys : Array[String] = [
  "name", "face_name", "edge_name", "edges", "face_names", "edge_names", "faces",
]

///|
/// `value` with bodies called otherwise. `is_body` says that its strings name bodies, `is_face`
/// that they name faces or edges, which have the name of the body in them when it has no history.
fn NameChange::in_json(
  self : NameChange,
  value : Json,
  is_body~ : Bool,
  is_face~ : Bool,
  depth : Int32,
) -> Json raise DesignError {
  if depth > 128 {
    raise Invalid("damaged design: nested too deeply")
  }
  match value {
    String(text) =>
      if is_body {
        self.names.get(text).map_or(value, name => Json::string(name))
      } else if is_face {
        Json::string(self.face(text))
      } else {
        value
      }
    Array(items) =>
      Json::array(
        items.map(item => self.in_json(item, is_body~, is_face~, depth + 1)),
      )
    Object(fields) => {
      let out = Map([])
      for key, inner in fields {
        out[key] = self.in_json(
          inner,
          is_body=body_keys.contains(key),
          is_face=face_keys.contains(key),
          depth + 1,
        )
      }
      Json::object(out)
    }
    _ => value
  }
}

///|
/// New names of bodies by their old ones.
priv struct NameChange {
  names : Map[String, String]
}

///|
/// The name of a face or an edge with `Body1:face:3` in it for the renamed body's.
fn NameChange::face(self : NameChange, name : String) -> String {
  let mut out = name
  for old, new in self.names {
    if old.contains("|") || new.contains("|") {
      continue
    }
    let sign = "\{old}:face:"
    if !out.contains(sign) {
      continue
    }
    let text = StringBuilder()
    let mut i = 0
    while i < out.length() {
      if (i == 0 || out[i - 1] is ('|' | '(' | '[' | ',' | '@' | ':' | '?')) &&
        out[i:].has_prefix(sign) {
        text.write_string("\{new}:face:")
        i += sign.length()
      } else {
        text.write_string(out[i:i + 1].to_owned())
        i += 1
      }
    }
    // An edge is called by its faces in the order of their names.
    let same : Copies = { ids: Map([]), names: Map([]), bodies: Map([]), }
    out = same.topology(text.to_string())
  }
  out
}

///|
/// The names in a feature that is not the body's own.
fn NameChange::in_feature(
  self : NameChange,
  f : Map[String, Json],
) -> Unit raise DesignError {
  let kind = text_at(f, "type")
  for key in f.keys().collect() {
    guard f.get(key) is Some(value) else { continue }
    let named = match key {
      "participants" => true
      // An import has the names of its file in it, and nothing of this design but where it stands.
      _ if kind is ("import" | "mesh_import") => continue
      "id" | "name" | "type" | "body_names" | "kept_names" | "split_names" =>
        continue
      "requested_body_names" | "requested_kept_names" | "param_names" =>
        continue
      "tool" => kind == "solid_sweep"
      "base" | "control" => kind == "surface_morph"
      _ => body_keys.contains(key)
    }
    f[key] = self.in_json(
      value,
      is_body=named,
      is_face=face_keys.contains(key),
      0,
    )
  }
  // A solid made of a mesh is called as the mesh.
  if kind == "mesh_convert" &&
    items_at(f, "body_names") is [String(first), ..] &&
    self.names.get(first) is Some(new) {
    items_at(f, "body_names")[0] = Json::string(new)
  }
}

///|
/// The keys of the map at `name` of `fields` that name renamed bodies.
fn NameChange::keys_of(
  self : NameChange,
  fields : Map[String, Json],
  name : String,
) -> Unit {
  guard fields.get(name) is Some(Object(map)) &&
    map.keys().any(k => self.names.contains(k)) else {
    return
  }
  let out = Map([])
  for key, value in map {
    out[self.names.get(key).unwrap_or(key)] = value
  }
  let keys = out.keys().collect()
  keys.sort_by((a, b) => a.lexical_compare(b))
  fields[name] = Json::object(
    Map::from_iter(keys.iter().map(key => (key, out[key]))),
  )
}

///|
/// The strings of the list at `name` of `fields` that name renamed bodies.
fn NameChange::list_of(
  self : NameChange,
  fields : Map[String, Json],
  name : String,
) -> Bool {
  let list = items_at(fields, name)
  let mut any = false
  for i, item in list {
    if item is String(text) && self.names.get(text) is Some(new) {
      list[i] = Json::string(new)
      any = true
    }
  }
  any
}

///|
/// The `body` of a record.
fn NameChange::body_of(self : NameChange, record : Json) -> Unit {
  if record is Object(record) &&
    record.get("body") is Some(String(old)) &&
    self.names.get(old) is Some(new) {
    record["body"] = Json::string(new)
  }
}

///|
/// What the design has on record for bodies outside the timeline (`rename_body_keys_slice`).
fn NameChange::in_records(
  self : NameChange,
  root : Map[String, Json],
) -> Unit raise DesignError {
  for
    map in [
      "materials", "file_materials", "collision_shapes", "print_faces", "body_offsets",
      "body_components",
    ] {
    self.keys_of(root, map)
  }
  if fields_at(root, "print_faces") is Some(faces) {
    for _, face in faces {
      self.body_of(face)
    }
  }
  if fields_at(root, "plastic") is Some(plastic) {
    self.keys_of(plastic, "assigned")
  }
  for list in ["edgeless_bodies", "triangle_edge_bodies", "massless_bodies"] {
    if self.list_of(root, list) {
      items_at(root, list).sort_by((a, b) => {
        match (a, b) {
          (String(a), String(b)) => a.lexical_compare(b)
          _ => 0
        }
      })
    }
  }
  if fields_at(root, "appearances") is Some(looks) {
    self.keys_of(looks, "bodies")
    if looks.contains("faces") {
      looks["faces"] = self.in_json(
        looks["faces"],
        is_body=false,
        is_face=false,
        0,
      )
    }
  }
  for weld in items_at(root, "welds") {
    guard weld is Object(weld) else { continue }
    let settings = fields_at(weld, "settings").unwrap_or(weld)
    if fields_at(settings, "picks") is Some(picks) {
      for _, some in picks {
        if some is Array(some) {
          for pick in some {
            self.body_of(pick)
          }
        }
      }
    }
  }
  if fields_at(root, "plugin_screens") is Some(screens) {
    for _, screen in screens {
      self.body_of(screen)
    }
  }
  if fields_at(root, "configs") is Some(configs) {
    for column in items_at(configs, "columns") {
      guard column is Object(column) else { continue }
      for kind in ["material", "appearance"] {
        if column.get(kind) is Some(String(old)) &&
          self.names.get(old) is Some(new) {
          column[kind] = Json::string(new)
        }
      }
      if column.get("face_appearance") is Some(face) {
        self.body_of(face)
      }
    }
  }
  for group in items_at(root, "browser_groups") {
    if group is Object(group) && is_text(group, "folder", "bodies") {
      self.list_of(group, "items") |> ignore
    }
  }
  if fields_at(root, "browser_order") is Some(orders) {
    for key in orders.keys().collect() {
      if key.has_suffix("/bodies") {
        self.list_of(orders, key) |> ignore
      }
    }
  }
  // What was saved under the new name was of a body that is gone, and stays so.
  let taken = (name : String) => self.names.values().any(new => new == name)
  for selection in items_at(root, "named_selections") {
    guard selection is Object(selection) else { continue }
    for item in items_at(selection, "items") {
      guard item is Object(item) else { continue }
      let key = match text_at(item, "type") {
        "body" => "name"
        "face" | "edge" => "body"
        _ => continue
      }
      guard item.get(key) is Some(String(named)) else { continue }
      if self.names.get(named) is Some(new) {
        item[key] = Json::string(new)
      } else if taken(named) {
        item["gone"] = Json::boolean(true)
      }
    }
  }
  if fields_at(root, "assembly") is Some(assembly) {
    for contact in items_at(assembly, "intended_contacts") {
      guard contact is Object(contact) else { continue }
      for side in ["a", "b"] {
        if contact.get(side) is Some(Object({ "body": String(named), .. })) &&
          !self.names.contains(named) &&
          taken(named) {
          contact[side] = { "gone_body": Json::string(named) }
        }
      }
    }
    self.in_contacts(assembly)
    // A joint finds a face by its name.
    for list in ["joints", "constraints", "origins"] {
      if assembly.contains(list) {
        assembly[list] = self.in_json(
          assembly[list],
          is_body=false,
          is_face=false,
          0,
        )
      }
    }
  }
  if root.contains("canvases") {
    root["canvases"] = self.in_json(
      root["canvases"],
      is_body=false,
      is_face=false,
      0,
    )
  }
  self.in_view(root)
}

///|
/// The bodies that are meant to touch, which may be placed copies.
fn NameChange::in_contacts(
  self : NameChange,
  assembly : Map[String, Json],
) -> Unit {
  for contact in items_at(assembly, "intended_contacts") {
    if contact is Object(contact) {
      for side in ["a", "b"] {
        contact.get(side).map(side => self.body_of(side)) |> ignore
      }
    }
  }
}

///|
/// What is hidden, locked or see-through, by the names bodies have where they are placed.
fn NameChange::in_view(self : NameChange, root : Map[String, Json]) -> Unit {
  guard fields_at(root, "visibility") is Some(view) else { return }
  self.list_of(view, "hidden_bodies") |> ignore
  self.list_of(view, "locked_bodies") |> ignore
  if fields_at(view, "opacity") is Some(opacity) {
    self.keys_of(opacity, "bodies")
  }
}

///|
/// The names stored for a feature's bodies with those they have now, and where each of these is
/// stored. An import's bodies that are left out keep their places, and so do the copies a pattern
/// doesn't make now.
fn held_in_order(
  f : Map[String, Json],
  made : Array[String],
) -> (Array[String], Array[Int32]) raise DesignError {
  let stored = texts_at(f, "body_names")
  if !is_text(f, "type", "import") && stored.length() > made.length() {
    let slots = []
    for name in made {
      let found = Array::makei(stored.length(), k => k).filter(k => {
        stored[k].trim() == name && !slots.contains(k)
      })
      guard found is [k, ..] else {
        raise Invalid(
          "\{text_at(f, "name")} makes fewer bodies now than it has names for, so it can't be told which name is whose",
        )
      }
      slots.push(k)
    }
    return (stored, slots)
  }
  let skip = items_at(f, "skip").filter_map(k => whole(Some(k)))
  let slots = []
  let mut k = 0
  for name in made {
    while skip.contains(k.to_uint64()) {
      k += 1
    }
    while stored.length() <= k {
      stored.push("")
    }
    stored[k] = name
    slots.push(k)
    k += 1
  }
  (stored, slots)
}

///|
fn put_name(
  f : Map[String, Json],
  list : String,
  k : Int32,
  name : String,
) -> Unit {
  let names = texts_at(f, list)
  while names.length() <= k {
    names.push("")
  }
  names[k] = name
  f[list] = Json::array(names.map(n => Json::string(n)))
}

///|
/// Write down the names of a feature's bodies.
fn hold_names(
  f : Map[String, Json],
  names : HeldNames,
) -> Array[Int32] raise DesignError {
  match names {
    ByLine(names) => {
      let keys = names.keys().collect()
      keys.sort_by((a, b) => a.lexical_compare(b))
      f["names"] = Json::object(
        Map::from_iter(keys.iter().map(k => (k, Json::string(names[k])))),
      )
      f.remove("body_names")
      []
    }
    InOrder(made) => {
      let (stored, slots) = held_in_order(f, made)
      if stored != texts_at(f, "body_names") {
        f["body_names"] = Json::array(stored.map(n => Json::string(n)))
      }
      slots
    }
  }
}

///|
/// Call a body otherwise, here and wherever the design says it by its name. That it has the old
/// name, that no other has the new one, and that the design still builds the same is for the
/// caller to see to.
pub fn Design::rename_body(
  self : Design,
  to : NewBodyName,
) -> Unit raise DesignError {
  let name = checked_body_name(to.name)
  // The drawings are changed as well.
  self.settle()
  self.become({ ..self, })
  let drawings = self.drawings()
  let root = self.root()
  let change : NameChange = { names: Map::from_array([(to.old, name)]), }
  let mut own = None
  for i, f in features_of(root) {
    let id = id_at(f, "id").unwrap_or(0)
    if id == to.maker {
      own = Some(f)
      continue
    }
    if to.held.iter().find_first(h => h.0 == id) is Some((_, names)) {
      hold_names(f, names) |> ignore
    }
    if i >= to.from {
      change.in_feature(f)
    }
  }
  guard own is Some(own) else {
    raise Invalid("the feature that made the body is gone")
  }
  match to.slot {
    Split(k) => put_name(own, "split_names", k, name)
    Member(line) => {
      hold_names(own, to.own) |> ignore
      let names = fields_at(own, "names").unwrap_or(Map([]))
      names[line] = Json::string(name)
      own["names"] = Json::object(names)
    }
    Made(k) => {
      let slots = hold_names(own, to.own)
      guard slots.get(k) is Some(slot) else {
        raise Invalid("the feature that made the body has no such body")
      }
      put_name(own, "body_names", slot, name)
      put_name(own, "requested_body_names", slot, name)
    }
  }
  change.in_records(root)
  // A name with a number stays taken, so that no later body gets it.
  let reserved = texts_at(root, "reserved_body_names")
  if number_after("Body", to.old) is n &&
    to.old == "Body\{n}" &&
    !reserved.contains(to.old) {
    reserved.push(to.old)
    reserved.sort_by((a, b) => a.lexical_compare(b))
    root["reserved_body_names"] = Json::array(
      reserved.map(n => Json::string(n)),
    )
  }
  self.take_root(root)
  let now = drawings.map(d => change.in_json(d, is_body=false, is_face=false, 0))
  if now != drawings {
    self.set_drawings(now, checked=false)
  }
}

///|
/// Follow the names that placed copies of bodies have (`Lid (Housing:2)`), by their old ones:
/// sketches that take edges of a copy, the tools of a combine or a split, bodies meant to touch,
/// and what is hidden. True when the design says one of them.
pub fn Design::rename_placed_bodies(
  self : Design,
  names : Map[String, String],
) -> Bool raise DesignError {
  if names.is_empty() {
    return false
  }
  let root = self.root()
  let change : NameChange = { names, }
  for f in features_of(root) {
    match text_at(f, "type") {
      "sketch" =>
        if fields_at(f, "sketch") is Some(sketch) {
          for list in ["links", "wire_constraints"] {
            if sketch.contains(list) {
              sketch[list] = change.in_json(
                sketch[list],
                is_body=false,
                is_face=false,
                0,
              )
            }
          }
        }
      "combine" => change.list_of(f, "tools") |> ignore
      "split" => change.list_of(f, "tool_bodies") |> ignore
      _ => ()
    }
  }
  if fields_at(root, "assembly") is Some(assembly) {
    change.in_contacts(assembly)
  }
  change.in_view(root)
  let had = self.text
  self.take_root(root)
  self.text != had
}
