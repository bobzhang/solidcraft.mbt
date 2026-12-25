// Copies of the features of a component for an independent copy of it (`component.paste_new`).
// Ported from `build_to` of `crates/engine/src/cmd/component_clone.rs` and `remap_references` of
// `crates/doc/src/clipboard.rs`.
//
// Unlike a paste of features, a copy keeps everything its feature has.

///|
/// What the parts of a copied component are called and numbered, by the originals.
pub struct ComponentCopies {
  features : Map[UInt64, UInt64]
  bodies : Map[String, String]
  parameters : Map[String, String]
  /// The features copied that still use something outside the copy, with it.
  outside : Array[(String, String)]
}

///|
/// A copied reference by the name of a face, an edge or a corner.
pub fn ComponentCopies::topology(
  self : ComponentCopies,
  name : String,
) -> String {
  { ids: self.features, names: Map([]), bodies: self.bodies, }.topology(name)
}

///|
/// Names of faces and edges in lists beside a feature's own fields or a link's.
fn Copies::named_list(
  self : Copies,
  fields : Map[String, Json],
  name : String,
) -> Unit {
  match fields.get(name) {
    Some(String(text)) => fields[name] = Json::string(self.topology(text))
    Some(Array(names)) =>
      fields[name] = Json::array(
        names.map(n => {
          if n is String(n) && n != "" {
            Json::string(self.topology(n))
          } else {
            n
          }
        }),
      )
    _ => ()
  }
}

///|
/// Every name of a face by the feature that made it, `F12:…`, wherever it is.
fn Copies::face_names(self : Copies, value : Json) -> Json {
  match value {
    String(['F', '0'..<='9', ..] as text) => Json::string(self.topology(text))
    Array(items) => Json::array(items.map(item => self.face_names(item)))
    Object(fields) => Json::object(fields.map((_, v) => self.face_names(v)))
    _ => value
  }
}

///|
/// A list of bodies' names on the copies.
fn Copies::body_list(
  self : Copies,
  fields : Map[String, Json],
  name : String,
) -> Unit {
  if fields.get(name) is Some(Array(names)) {
    fields[name] = Json::array(
      names.map(n => {
        if n is String(n) {
          Json::string(self.bodies.get(n).unwrap_or(n))
        } else {
          n
        }
      }),
    )
  }
}

///|
/// A sketch's links and the planes its curves in space are held to, on the copies.
fn Copies::sketch(self : Copies, sketch : Map[String, Json]) -> Json {
  let sketch = sketch.copy()
  if sketch.contains("links") {
    sketch["links"] = Json::array(
      items_at(sketch, "links").map(link => {
        guard link is Object(link) else { return link }
        let link = link.copy()
        if link.get("source") is Some(source) {
          link["source"] = self.field("source", source)
        }
        if link.contains("sketch_placements") {
          link["sketch_placements"] = Json::array(
            items_at(link, "sketch_placements").map(pin => {
              guard pin is Object(pin) else { return pin }
              let pin = pin.copy()
              if pin.get("sketch") is Some(id) {
                pin["sketch"] = self.field("sketch", id)
              }
              Json::object(pin)
            }),
          )
        }
        for
          name in [
            "face_name", "edge_name", "vertex_name", "omit_edges", "curve_edges",
          ] {
          self.named_list(link, name)
        }
        Json::object(link)
      }),
    )
  }
  if sketch.contains("wire_constraints") {
    sketch["wire_constraints"] = Json::array(
      items_at(sketch, "wire_constraints").map(c => self.held(c)),
    )
  }
  Json::object(sketch)
}

///|
/// A constraint in space held to a plane of the model.
fn Copies::held(self : Copies, value : Json) -> Json {
  match value {
    Object(fields) => {
      let model = fields.get("source") is Some(Object(_))
      let out = Map([])
      for name, value in fields {
        out[name] = if name == "source" && model {
          self.field(name, value)
        } else {
          self.held(value)
        }
      }
      if model {
        self.named_list(out, "face_name")
      }
      Json::object(out)
    }
    Array(items) => Json::array(items.map(item => self.held(item)))
    _ => value
  }
}

///|
/// The names a feature's bodies have in the design where they are its stored names, numbered.
fn built_as_stored(stored : Array[String], built : Array[String]) -> Bool {
  !stored.is_empty() &&
  stored.length() == built.length() &&
  stored
  .iter()
  .mapi((i, name) => {
    let base = name.trim().to_owned()
    base != "" &&
    (
      built[i] == base ||
      (
        built[i].strip_prefix("\{base} (") is Some(rest) &&
        rest.strip_suffix(")") is Some(digits) &&
        !digits.is_empty() &&
        digits.iter().all(c => c is ('0'..<='9'))
      )
    )
  })
  .all(ok => ok)
}

///|
/// Copy the features of the components that `into` has a copy of, to the end of the timeline and
/// into those copies. `made` has the bodies each feature makes, those it keeps of what it cuts away
/// apart, `taken` the names bodies have, and `edited` the body a feature that names none works on.
/// `place` puts what a feature says of placements and components on the copies.
pub fn Design::copy_component_features(
  self : Design,
  into : Map[UInt64, UInt64],
  made : Map[UInt64, (Array[String], Array[String])],
  taken : Set[String],
  edited : Map[UInt64, String],
  place : (Map[String, Json], (String) -> Bool) -> Map[String, Json] raise DesignError,
) -> ComponentCopies raise DesignError {
  self.settle()
  let table = self.table()
  self.check_open(table)
  if self.newer {
    raise Invalid(
      "a later version of SolidCraft saved this design: its features can't be copied here",
    )
  }
  guard parse(self.text) is Object(root) else {
    raise Invalid("not a SolidCraft design (expected a JSON object)")
  }
  let features = items_at(root, "features").filter_map(f => {
    if f is Object(f) {
      Some(f)
    } else {
      None
    }
  })
  let given = features.filter(f => {
    into.contains(whole(f.get("component")).unwrap_or(0))
  })
  if features.length() + given.length() > MAX_FEATURES {
    raise Invalid("too many features to copy")
  }
  let texts = (f : Map[String, Json], name : String) => {
    items_at(f, name).map(n => if n is String(n) { n } else { "" })
  }
  let used = Set::from_iter(taken.iter())
  let copies = { ids: Map([]), names: Map([]), bodies: Map([]), }
  let name_body = (name : String) => {
    if name.trim() != "" && !copies.bodies.contains(name) {
      let new = copy_name(name, n => used.contains(n))
      used.insert(new)
      copies.bodies[name] = new
    }
  }
  let stored_as : Map[UInt64, Array[String]] = Map([])
  for f in given {
    let id = whole(f.get("id")).unwrap_or(0)
    let (built, kept) = made.get(id).unwrap_or(([], []))
    for name in kept {
      name_body(name)
    }
    for name in built {
      name_body(name)
    }
    let stored = texts(f, "body_names")
    stored_as[id] = if built_as_stored(stored, built) {
      built
    } else {
      for name in stored {
        name_body(name)
      }
      if stored.is_empty() {
        built
      } else {
        stored
      }
    }
  }
  // The inputs' names first, then those of the sketches' dimensions.
  let mut count = 0
  for f in given {
    count += items_at(f, "param_names").length()
    if f.get("sketch") is Some(Object(sketch)) {
      count += items_at(sketch, "constraints").length() +
        items_at(sketch, "wire_constraints").length()
    }
  }
  let free = free_input_names(table, count)
  free.rev_in_place()
  let parameters : Map[String, String] = Map([])
  let titles = Set::from_iter(features.iter().map(f => text_at(f, "name")))
  let history = self.history()
  let mut next = history.next_id
  for f in given {
    let title = text_at(f, "name")
    let name = copy_name(title, n => titles.contains(n))
    titles.insert(name)
    copies.names[title] = name
    copies.ids[whole(f.get("id")).unwrap_or(0)] = next
    next += 1
    for name in texts(f, "param_names") {
      if free.pop() is Some(fresh) && name != "" {
        parameters[name] = fresh
      }
    }
  }
  let rows = []
  let lists = ["constraints", "wire_constraints"]
  let dimensions = (f : Map[String, Json], each : (Map[String, Json]) -> Unit) => {
    if f.get("sketch") is Some(Object(sketch)) {
      for list in lists {
        for c in items_at(sketch, list) {
          if c is Object(c) {
            each(c)
          }
        }
      }
    }
  }
  for f in given {
    dimensions(f, c => {
      if c.get("param") is Some(String(param)) &&
        !parameters.contains(param) &&
        table.param(param) is Some(i) &&
        table.params[i].model &&
        free.pop() is Some(fresh) {
        rows.push((fresh, table.params[i].expr, table.params[i].unit))
        parameters[param] = fresh
      }
    })
    dimensions(f, c => {
      if c.get("driven_param") is Some(String(param)) &&
        !parameters.contains(param) {
        let taken = (name : String) => {
          table.has(name) || parameters.values().any(p => p == name)
        }
        let mut n = 2
        while taken("\{param}_\{n}") {
          n += 1
        }
        parameters[param] = "\{param}_\{n}"
      }
    })
  }
  let known = Map::from_iter(
    features
    .iter()
    .map(f => (whole(f.get("id")).unwrap_or(0), text_at(f, "name"))),
  )
  let owner = Map::from_iter(
    features.iter().map(f => (whole(f.get("id")), whole(f.get("component")))),
  )
  // The marks of end plates, each type of plate has one of its own (`fresh_marks`).
  let marks = Map([])
  let marked = Set([])
  for f in features {
    if text_at(f, "type") == "frame_end_plate" {
      marked.insert(text_at(f, "mark"))
    }
  }
  let plates = given.filter(f => text_at(f, "type") == "frame_end_plate")
  plates.sort_by_key(f => whole(f.get("id")).unwrap_or(0))
  for f in plates {
    let mut n = 1
    while marked.contains("EP-\{n}") {
      n += 1
    }
    marked.insert("EP-\{n}")
    marks[whole(f.get("id")).unwrap_or(0)] = "EP-\{n}"
  }
  let outside = []
  let items = []
  for f in given {
    let old = whole(f.get("id")).unwrap_or(0)
    let kind = text_at(f, "type")
    let title = text_at(f, "name")
    let used = Set([])
    for name, value in f {
      if !["name", "type", "id"].contains(name) {
        used_in(Json::object(Map([(name, value)])), used, Set([]))
      }
    }
    for id in used {
      if !copies.ids.contains(id) && known.get(id) is Some(name) {
        outside.push((title, name))
      }
    }
    let f = f.copy()
    // The place of a profile in another component; one in its own has none.
    if used
      .iter()
      .any(id => owner.get(Some(id)) == Some(whole(f.get("component")))) {
      f.remove("profile_frame")
    }
    if edited.get(old) is Some(body) {
      f["body"] = Json::string(body)
    }
    let fields = Map([])
    for name, value in place(f, body => copies.bodies.contains(body)) {
      fields[name] = match (name, value) {
        ("id" | "name" | "type" | "component" | "body_names" | "kept_names", _) =>
          value
        ("base", _) if kind != "surface_morph" => value
        ("sketch", Object(sketch)) if kind == "sketch" => copies.sketch(sketch)
        _ => copies.face_names(copies.field(name, value))
      }
    }
    for name in ["face_names", "edge_names"] {
      copies.named_list(fields, name)
    }
    for name in ["participants", "requested_body_names", "requested_kept_names"] {
      copies.body_list(fields, name)
    }
    if fields.contains("name_kept_by") {
      fields["name_kept_by"] = Json::array([])
    }
    if marks.get(old) is Some(mark) {
      fields["mark"] = Json::string(mark)
    }
    fields["id"] = id_json(copies.ids[old])
    fields["name"] = Json::string(copies.names[title])
    let component = whole(f.get("component")).unwrap_or(0)
    fields["component"] = id_json(into.get(component).unwrap_or(component))
    let bodies = stored_as.get(old).unwrap_or([])
    if bodies.is_empty() {
      fields.remove("body_names")
    } else {
      fields["body_names"] = Json::array(
        bodies.map(n => Json::string(copies.bodies.get(n).unwrap_or(n))),
      )
    }
    let kept = made.get(old).map_or([], m => m.1)
    if !kept.is_empty() {
      fields["kept_names"] = Json::array(
        kept.map(n => Json::string(copies.bodies.get(n).unwrap_or(n))),
      )
    }
    if f.contains("param_names") {
      fields["param_names"] = Json::array(
        texts(f, "param_names").map(n => {
          Json::string(parameters.get(n).unwrap_or(n))
        }),
      )
    }
    if fields.get("sketch") is Some(Object(sketch)) && kind == "sketch" {
      for list in lists {
        for c in items_at(sketch, list) {
          if c is Object(c) {
            for name in ["param", "driven_param"] {
              if c.get(name) is Some(String(param)) &&
                parameters.get(param) is Some(fresh) {
                c[name] = Json::string(fresh)
              }
            }
          }
        }
      }
    }
    items.push(Json::object(fields))
  }
  let end = history.order.length()
  let made = self.with_paste(items, rows, end, next)
  self.become(made.with_parameters(end, items.length(), parameters))
  { features: copies.ids, bodies: copies.bodies, parameters, outside, }
}
