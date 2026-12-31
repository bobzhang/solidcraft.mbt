// Features added to the end of the timeline of a design, as SolidCraft's commands add
// them: an id, a numbered name, names for the feature's parameters and its new bodies.
// Written for this port against what `crates/doc/src/document.rs` saves; which fields
// a feature needs is for its maker to know, and SolidCraft checks them on opening.

///|
/// The names a feature may take: its own, one for each of its inputs, one for each body.
#derive(Debug)
pub(all) struct NewFeature {
  /// The kind as files have it, `box`, and as a name begins, `Box`.
  kind : String
  title : String
  /// What it is made of: every field but `type`, `id`, `name` and `param_names`.
  fields : Map[String, Json]
  /// How many inputs get a parameter of their own (`d1`).
  inputs : Int32
  /// How many new bodies it makes, which get names when `body_names` is not given.
  bodies : Int32
}

///|
/// The number at the end of `name` after `prefix`; 0 for another name.
fn number_after(prefix : String, name : String) -> Int32 {
  guard name.strip_prefix(prefix) is Some(rest) &&
    rest.length() is (1..<=9) &&
    rest.iter().all(c => c is ('0'..<='9')) else {
    return 0
  }
  rest.iter().fold(init=0, (n, c) => n * 10 + (c.to_int() - '0'))
}

///|
/// Add a feature after the last one, or at the marker of a history rolled back, and give the id
/// it got. Refused for a design a later version saved, and when the design is full.
pub fn Design::add_feature(
  self : Design,
  feature : NewFeature,
) -> UInt64 raise DesignError {
  self.add_features([(feature, None)])[0]
}

///|
/// Add features one after another, those with a name under it and the others under the next free
/// number of their title. It is far quicker for many than one at a time.
pub fn Design::add_features(
  self : Design,
  added : Array[(NewFeature, String?)],
) -> Array[UInt64] raise DesignError {
  self.settle()
  let table = self.table()
  self.check_open(table)
  if self.newer {
    raise Invalid(
      "a later version of SolidCraft saved this design: a feature added here may not fit it",
    )
  }
  guard parse(self.text) is Object(root) else {
    raise Invalid("not a SolidCraft design (expected a JSON object)")
  }
  let features = list_at(root, "features")
  if features.length() + added.length() > MAX_FEATURES {
    raise Invalid("document too large")
  }
  if added.is_empty() {
    return []
  }
  // Ids are never used again, so the file counts them.
  let mut id = whole(root.get("next_id")).unwrap_or(0)
  if id == 0 {
    id = 1
  }
  // Its name and its inputs' take the lowest numbers that are free.
  let numbers : Map[String, Set[Int32]] = Map([])
  let mut inputs = 0
  for one in added {
    if one.1 is None {
      numbers[one.0.title.to_lower()] = Set([])
    }
    inputs += one.0.inputs
  }
  // The names in a component: two features there have different ones, two sketches also apart from
  // capitals.
  let names : Map[(UInt64?, String), String] = Map([])
  let sketches : Map[(UInt64?, String), String] = Map([])
  let named = added.any(one => one.1 is Some(_))
  let keep = (fields : Map[String, Json], name : String) => {
    let component = whole(fields.get("component"))
    names[(component, name)] = name
    if fields.get("type") == Some(Json::string("sketch")) {
      sketches[(component, name.to_lower())] = name
    }
  }
  let mut body = 0
  for list in ["components", "occurrences"] {
    for item in list_at(root, list) {
      if item is Object(item) &&
        whole(item.get("id")) is Some(theirs) &&
        theirs >= id {
        id = theirs + 1
      }
    }
  }
  let see_body = name => body = Int32::max(body, number_after("Body", name))
  for item in list_at(root, "reserved_body_names") {
    if item is String(name) {
      see_body(name)
    }
  }
  for other in features {
    guard other is Object(other) else { continue }
    if whole(other.get("id")) is Some(theirs) && theirs >= id {
      id = theirs + 1
    }
    if other.get("name") is Some(String(name)) {
      let small = name.to_lower()
      for base, taken in numbers {
        let number = number_after(base, small)
        if small == "\{base}\{number}" {
          taken.insert(number)
        }
      }
      if named {
        keep(other, name)
      }
    }
    for name in list_at(other, "body_names") {
      if name is String(name) {
        see_body(name)
      }
    }
  }
  let free = free_input_names(table, inputs)
  let ids = []
  let items = []
  for one in added {
    let (feature, name) = one
    if id >= 9007199254740991 {
      raise Invalid("document too large")
    }
    let value = feature.fields.copy()
    value["type"] = Json::string(feature.kind)
    value["id"] = Json::number(id.to_double())
    let name = match name {
      Some(name) => {
        let name = name.trim().to_owned()
        if name == "" || name.iter().count() > 128 {
          raise Invalid("a name must be 1…128 characters")
        }
        let component = whole(value.get("component"))
        let theirs = match names.get((component, name)) {
          None if feature.kind == "sketch" =>
            sketches.get((component, name.to_lower()))
          theirs => theirs
        }
        if theirs is Some(theirs) {
          raise Invalid("another feature is called `\{theirs}`")
        }
        name
      }
      None => {
        let base = feature.title.to_lower()
        let taken = numbers.get(base).unwrap_or(Set([]))
        let mut number = 1
        while taken.contains(number) {
          number += 1
        }
        "\{feature.title}\{number}"
      }
    }
    let small = name.to_lower()
    for base, taken in numbers {
      let number = number_after(base, small)
      if small == "\{base}\{number}" {
        taken.insert(number)
      }
    }
    keep(value, name)
    value["name"] = Json::string(name)
    if !value.contains("suppressed") {
      value["suppressed"] = Json::boolean(false)
    }
    if feature.inputs > 0 {
      value["param_names"] = Json::array(
        Array::makei(feature.inputs, _ => Json::string(free.remove(0))),
      )
    }
    if feature.bodies > 0 && !value.contains("body_names") {
      value["body_names"] = Json::array(
        Array::makei(feature.bodies, i => Json::string("Body\{body + 1 + i}")),
      )
    }
    for name in list_at(value, "body_names") {
      if name is String(name) {
        see_body(name)
      }
    }
    ids.push(id)
    items.push(Json::object(value))
    id += 1
  }
  let edits = self.edits()
  edits.add_items("features", items)
  let root_place = edits.places.root()
  match edits.places.field(root_place, "next_id") {
    Some(place) => edits.put(place, Json::number(id.to_double()))
    None =>
      edits.add_fields(root_place, [("next_id", Json::number(id.to_double()))])
  }
  let made = self.with_text(spliced(self.text, edits.changes))
  let history = made.history()
  // With the history rolled back they go where the marker stands, into the folder open there.
  if history.marker is Some(marker) && marker < features.length() {
    let folder = history.folder_at(marker)
    history.order = [
      ..history.order[:marker],
      ..ids,
      ..history.order[marker:features.length()],
    ]
    if folder is Some(folder) {
      folder.features.append(ids)
      history.sort_folders()
    }
    made.take_history(history)
    let edits = made.edits()
    edits.set_field(
      [],
      "marker",
      Json::number((marker + ids.length()).to_double()),
    )
    self.become(made.with_edits(edits))
  } else {
    self.become(made)
  }
  ids
}

///|
/// Writes the occurrences that `take_steps` gives the components without one into the file, with
/// the same ids, and moves `next_id` past them. Needed before anything else in the file names an
/// occurrence. Nothing changes when none is missing.
pub fn Design::write_missing_occurrences(
  self : Design,
) -> Unit raise DesignError {
  self.settle()
  guard parse(self.text) is Object(root) else {
    raise Invalid("not a SolidCraft design (expected a JSON object)")
  }
  let had = list_at(root, "occurrences").length()
  // The steps before may take ids too.
  self.take_steps(root)
  let missing = list_at(root, "occurrences")[had:].to_owned()
  if missing.is_empty() {
    return
  }
  self.check_open(self.table())
  self.check_places()
  let edits = self.edits()
  edits.add_items("occurrences", missing)
  let next = root.get("next_id").unwrap_or(null)
  let place = edits.places.root()
  match edits.places.field(place, "next_id") {
    Some(at) => edits.put(at, next)
    None => edits.add_fields(place, [("next_id", next)])
  }
  self.become(self.with_text(spliced(self.text, edits.changes)))
}

///|
/// The name of a sheet metal rule with this thickness and bend radius, each an expression:
/// one the design has, or a new one, which becomes the active one if none was.
pub fn Design::sheet_rule(
  self : Design,
  thickness : String,
  bend_radius : String,
) -> String raise DesignError {
  self.settle()
  self.check_open(self.table())
  guard parse(self.text) is Object(root) else {
    raise Invalid("not a SolidCraft design (expected a JSON object)")
  }
  let sheet = match root.get("sheet") {
    Some(Object(sheet)) => sheet.copy()
    _ => Map([])
  }
  let rules = list_at(sheet, "rules").copy()
  let taken = Map([("Steel (mm)", true)])
  // The unit of a bare number beside a parameter (`Document::rule_units`): none for mm.
  let design = self.units()
  let units = if doc_len(design) == 1.0 { "" } else { design }
  for rule in rules {
    guard rule is Object({ "name": String(name), .. } as rule) else { continue }
    let own = if rule.get("units") is Some(String(own)) { own } else { "" }
    if own == units &&
      rule.get("thickness") is Some(String(t)) &&
      t == thickness &&
      rule.get("bend_radius") is Some(String(r)) &&
      r == bend_radius {
      return name
    }
    taken[name] = true
  }
  let mut n = 1
  while taken.contains("Sheet\{n}") {
    n += 1
  }
  let name = "Sheet\{n}"
  // What is left out is as in the rule SolidCraft starts with.
  let made : Map[String, Json] = {
    "name": Json::string(name),
    "thickness": Json::string(thickness),
    "k_factor": "0.44",
    "bend_radius": Json::string(bend_radius),
  }
  if units != "" {
    made["units"] = Json::string(units)
  }
  rules.push(Json::object(made))
  sheet["rules"] = Json::array(rules)
  if !(sheet.get("active") is Some(String(_))) {
    sheet["active"] = Json::string(name)
  }
  let edits = self.edits()
  let root_place = edits.places.root()
  match edits.places.field(root_place, "sheet") {
    Some(place) => edits.put(place, Json::object(sheet))
    None => edits.add_fields(root_place, [("sheet", Json::object(sheet))])
  }
  self.become(self.with_text(spliced(self.text, edits.changes)))
  name
}

///|
/// The thickness and the bend radius of the sheet metal rule `name`, as they are written.
pub fn Design::sheet_rule_sizes(
  self : Design,
  name : String,
) -> (String, String)? raise DesignError {
  self.settle()
  guard parse(self.text) is Object(root) &&
    root.get("sheet") is Some(Object(sheet)) else {
    return None
  }
  for rule in list_at(sheet, "rules") {
    if rule is Object(rule) && text_at(rule, "name") == name {
      return Some((text_at(rule, "thickness"), text_at(rule, "bend_radius")))
    }
  }
  None
}

///|
/// Add an empty sketch on `plane`, as files have planes, and give its id.
/// `write_sketch` fills it.
pub fn Design::add_sketch(
  self : Design,
  plane : Json,
  among~ : Map[String, Json] = {},
) -> UInt64 raise DesignError {
  let fields = among.copy()
  fields["plane"] = plane
  fields["sketch"] = parse(@sketch.Sketch::new().save())
  self.add_feature({
    kind: "sketch",
    title: "Sketch",
    fields,
    // The distance of a plane beside another has a name, as other inputs do.
    inputs: if plane is Object({ "type": String("offset"), .. }) {
      1
    } else {
      0
    },
    bodies: 0,
  })
}

///|
/// `replace`, for a sketch with new dimensions: each gets a parameter of its own (`d1`),
/// as SolidCraft gives them. `typed` has, by the id of its constraint, what was typed for
/// the value of a dimension, such as `width / 2`; the sketch then follows that.
pub fn Design::write_sketch(
  self : Design,
  index : Int32,
  sketch : @sketch.Sketch,
  typed : Map[String, String],
) -> Followed raise DesignError {
  self.settle()
  let table = self.table()
  let sketch = sketch.copy()
  let named = self.named_measures(table, index, sketch)
  let fresh = free_input_names(
    table,
    sketch.constraints
    .filter(c => c.param is None && c.kind.value() is Some(_))
    .length() +
    named.length(),
  ).filter(name => !named.contains(name))
  let rows = []
  let formulas = []
  let first = []
  for c in sketch.constraints {
    guard c.kind.value() is Some(value) && !c.driven else { continue }
    let angle = c.kind.is_angle()
    let name = match c.param {
      Some(name) => {
        // A formula stands in the way of another value: the number goes there first.
        if typed.contains(c.id) {
          first.push((name, expression(name, value, angle)))
        }
        name
      }
      None => {
        // A dimension that measured under a name of its own gives the size under that name.
        let name = match c.driven_param {
          Some(own) if named.get(own) == Some(c.id) => own
          _ => fresh.remove(0)
        }
        c.driven_param = None
        let unit = if angle { "deg" } else { table.units }
        rows.push(
          Json::object({
            "expr": Json::string(expression(name, value, angle)),
            "model": Json::boolean(true),
            "name": Json::string(name),
            "unit": Json::string(unit),
          }),
        )
        c.param = Some(name)
        name
      }
    }
    if typed.get(c.id) is Some(text) {
      formulas.push((name, text))
    }
  }
  if !rows.is_empty() {
    let edits = self.edits()
    edits.add_items("params", rows)
    self.become(self.with_text(spliced(self.text, edits.changes)))
  }
  if !first.is_empty() {
    self.change_parameters(first) |> ignore
  }
  let followed = self.replace(index, sketch)
  self.settle()
  if formulas.is_empty() {
    return followed
  }
  self.change_parameters(formulas)
}

///|
/// The names of the measuring dimensions of a sketch that no parameter has yet, and which
/// dimension has each: made to give the size, it is a parameter of that name. A damaged design
/// can have one twice, or one that is no name for a parameter.
fn Design::named_measures(
  self : Design,
  table : Table,
  index : Int32,
  sketch : @sketch.Sketch,
) -> Map[String, String] {
  let feature = self.sketches.get(index).map(s => s.feature)
  let out : Map[String, String] = Map([])
  let twice = []
  for c in sketch.constraints {
    guard c.driven_param is Some(name) else { continue }
    if out.contains(name) ||
      !@expr.is_name_shaped(name) ||
      @expr.is_reserved(name) ||
      table.params.any(p => p.name == name) ||
      table.texts.any(p => p.name == name) ||
      table.features.any(f => f.names.contains(name)) ||
      table.driven.any(d => d.name == name && Some(d.feature) != feature) {
      twice.push(name)
    } else {
      out[name] = c.id
    }
  }
  for name in twice {
    out.remove(name)
  }
  out
}

///|
/// The design as it is now, on its own: changes to one leave the other.
pub fn Design::copy(self : Design) -> Design raise DesignError {
  self.with_text(spliced(self.text, self.pending()))
}

///|
/// Make this the design that `copy` kept, for undoing.
pub fn Design::restore(self : Design, kept : Design) -> Unit raise DesignError {
  if (self.archive is Some(_)) != (kept.archive is Some(_)) ||
    self.format != kept.format {
    raise Invalid("this is a copy of another design")
  }
  self.become(kept.copy(), tell=false)
}
