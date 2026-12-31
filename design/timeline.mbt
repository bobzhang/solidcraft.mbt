// Steps of the timeline suppressed, renamed and deleted. Ported from `delete_features`,
// `prune_model_params` and `forget_input_marks` of `crates/doc/src/document.rs`,
// `forget_bodies` of `crates/doc/src/component_removal.rs`, and the commands
// `timeline.suppress`, `timeline.rename` and `timeline.delete` of
// `crates/engine/src/cmd/edit.rs`.
//
// The commands also write down the names the bodies of the other steps have when they are
// numbered apart (`VIS (3)`), which takes the evaluated model. Here such a name may move.

///|
/// The features as the text has them, and the place of the one with `id`.
fn Design::timeline_with(
  self : Design,
  id : UInt64,
) -> (Map[String, Json], Array[Json], Int32) raise DesignError {
  if self.newer {
    raise Invalid(
      "a later version of SolidCraft saved this design: its timeline can't be changed here",
    )
  }
  guard parse(self.text) is Object(root) else {
    raise Invalid("not a SolidCraft design (expected a JSON object)")
  }
  let features = list_at(root, "features")
  let index = features.search_by(f => {
    f is Object({ "id": id_, .. }) && whole(Some(id_)) == Some(id)
  })
  guard index is Some(index) else { raise Invalid("unknown feature \{id}") }
  (root, features, index)
}

///|
/// Leave the feature `id` out of the model, or take it back in.
pub fn Design::suppress_feature(
  self : Design,
  id : UInt64,
  suppressed : Bool,
) -> Unit raise DesignError {
  self.settle()
  let (_, _, index) = self.timeline_with(id)
  let edits = self.edits()
  edits.set_field(
    [Key("features"), At(index)],
    "suppressed",
    Json::boolean(suppressed),
  )
  self.become(self.with_edits(edits))
}

///|
/// Give the feature `id` another name. Refused when another feature of its component has
/// that name; for a sketch, another sketch in any letter case.
pub fn Design::rename_feature(
  self : Design,
  id : UInt64,
  name : String,
) -> Unit raise DesignError {
  self.settle()
  let (_, features, index) = self.timeline_with(id)
  let name = name.trim().to_owned()
  if name == "" || name.iter().count() > 128 {
    raise Invalid("a name must be 1…128 characters")
  }
  guard features[index] is Object(own) else { return }
  if own.get("type") is Some(String(kind)) &&
    kind.has_prefix("construction_") &&
    own.get("name") != Some(Json::string(name)) {
    // Other features refer to these by name.
    raise Invalid("planes, axes and points can't be renamed here yet")
  }
  let sketch = own.get("type") == Some(Json::string("sketch"))
  for i, other in features {
    guard i != index &&
      other is Object(other) &&
      whole(other.get("component")) == whole(own.get("component")) &&
      other.get("name") is Some(String(theirs)) else {
      continue
    }
    if theirs == name ||
      (
        sketch &&
        other.get("type") == Some(Json::string("sketch")) &&
        theirs.to_lower() == name.to_lower()
      ) {
      raise Invalid("another feature is called `\{theirs}`")
    }
  }
  let edits = self.edits()
  edits.set_field([Key("features"), At(index)], "name", Json::string(name))
  self.become(self.with_edits(edits))
}

///|
/// Whether `value` refers to one of the sketches `gone`: every place a feature has the id
/// of a sketch in is called one of these.
fn takes_sketch(value : Json, gone : Array[UInt64]) -> Bool {
  match value {
    Array(items) => items.any(item => takes_sketch(item, gone))
    Object(fields) => {
      for name, value in fields {
        if name is ("sketch" | "path_sketch" | "cell_sketch") &&
          value is Number(_) {
          if whole(Some(value)) is Some(id) && gone.contains(id) {
            return true
          }
        } else if takes_sketch(value, gone) {
          return true
        }
      }
      false
    }
    _ => false
  }
}

///|
/// The sketch of a flange's outline.
fn profile_of(f : Json) -> UInt64? {
  match f {
    Object(
      { "type": String("sheet_flange"), "profile": Number(_) as sketch, .. },
    ) => whole(Some(sketch))
    _ => None
  }
}

///|
/// Every name that an expression somewhere in `value` may read.
fn names_read(value : Json, out : @set.Set[String]) -> Unit {
  match value {
    String(text) if !too_long(text) =>
      for name in @expr.references(text) {
        out.insert(name)
      }
    Array(items) =>
      for item in items {
        names_read(item, out)
      }
    Object(fields) =>
      for _, value in fields {
        names_read(value, out)
      }
    _ => ()
  }
}

///|
/// Take the parts at the places `gone`, in order, out of a list or an object.
fn Edits::take_all_out(
  self : Edits,
  parts : Array[Span],
  gone : Array[Int32],
) -> Unit {
  // The first ones go up to the next that stays, the others from the one before.
  let mut first = 0
  while gone.get(first) == Some(first) {
    first += 1
  }
  if first > 0 {
    let end = match parts.get(first) {
      Some(next) => next.start
      None => parts[first - 1].end
    }
    self.changes.push(({ start: parts[0].start, end, }, ""))
  }
  for i in gone[first:] {
    self.changes.push(({ start: parts[i - 1].end, end: parts[i].end, }, ""))
  }
}

///|
/// Take what `leave` says out of the list at `path`, when there is one.
fn Edits::thin_list(
  self : Edits,
  path : ArrayView[@inputs.Step],
  leave : (Json) -> Bool,
) -> Unit raise DesignError {
  guard self.places.at(self.places.root(), path) is Some(place) &&
    parse(self.places.text[place.start:place.end].to_owned()) is Array(items) else {
    return
  }
  let gone = []
  for i, item in items {
    if leave(item) {
      gone.push(i)
    }
  }
  if !gone.is_empty() {
    self.take_all_out(self.places.items(place.start), gone)
  }
}

///|
/// Take the fields that `leave` says out of the object at `path`, when there is one.
fn Edits::thin_object(
  self : Edits,
  path : ArrayView[@inputs.Step],
  leave : (String) -> Bool,
) -> Unit {
  guard self.places.at(self.places.root(), path) is Some(place) &&
    self.places.text[place.start] == '{' else {
    return
  }
  let entries = self.places.entries(place.start)
  let gone = []
  for i, entry in entries {
    if leave(entry.name) {
      gone.push(i)
    }
  }
  if !gone.is_empty() {
    self.take_all_out(whole_fields(entries), gone)
  }
}

///|
/// Delete the feature `id`, and with a sketch the features made from it. The parameters
/// of its dimensions that nothing reads any more go too, and what the design has on
/// record for its bodies. Gives the ids of all that went, `id` first.
///
/// Refused for what takes more with it than this port knows of: files with components, forms,
/// patterns of components and sheet metal flanges. The caller that deletes the whole component
/// and the copies too says so by `with_component`: then an imported file or a pattern of
/// components is deleted. Configurations keep a
/// column that suppresses it, as in SolidCraft, and say that it is gone when a row is applied.
pub fn Design::delete_feature(
  self : Design,
  id : UInt64,
  with_component~ : Bool = false,
) -> Array[UInt64] raise DesignError {
  self.settle()
  let table = self.table()
  self.check_open(table)
  let (root, features, index) = self.timeline_with(id)
  let kind_of = (f : Json) => {
    match f {
      Object({ "type": String(kind), .. }) => kind
      _ => ""
    }
  }
  let uses = (f : Json, ids : Array[UInt64]) => {
    (kind_of(f) != "sketch" && takes_sketch(f, ids)) ||
    (profile_of(f) is Some(sketch) && ids.contains(sketch))
  }
  let id_of = (f : Json) => {
    match f {
      Object(fields) => whole(fields.get("id")).unwrap_or(0)
      _ => 0
    }
  }
  let gone = [id]
  for i, f in features {
    if i != index && uses(f, [id]) {
      gone.push(id_of(f))
    }
  }
  // A flange takes the sketch of its outline with it, unless another feature uses it.
  for f in features {
    if gone.contains(id_of(f)) &&
      profile_of(f) is Some(sketch) &&
      !gone.contains(sketch) &&
      !features.any(g => !gone.contains(id_of(g)) && uses(g, [sketch])) {
      gone.push(sketch)
    }
  }
  let places = []
  for i, f in features {
    guard f is Object(fields) && (i == index || gone.contains(id_of(f))) else {
      continue
    }
    match (kind_of(f), fields.get("occurrences")) {
      ("import" | "mesh_import" | "pattern", _) if with_component && i == index =>
        ()
      // It made no component: the beads of a weld as bodies.
      ("import", _) if fields.contains("records") &&
        list_at(fields, "components").is_empty() => ()
      ("import" | "mesh_import" | "form" as kind, _) =>
        raise Invalid(
          "a feature of the type `\{kind}` can't be deleted here yet",
        )
      ("pattern", Some(Array([_, ..]))) =>
        raise Invalid("a pattern of components can't be deleted here yet")
      _ => ()
    }
    places.push(i)
  }
  let captures = places.any(i => kind_of(features[i]) == "capture_position")
  if captures && root.get("assembly") is Some(Object(assembly)) {
    if list_at(assembly, "joints").any(j => {
        j is Object(j) && j.contains("starts_at")
      }) {
      raise Invalid(
        "a joint of the design begins later in the timeline: a captured position can't be deleted here yet",
      )
    }
  }
  let edits = self.edits()
  edits.take_all_out(
    edits.places.items(edits.find([Key("features")]).start),
    places,
  )
  // Their names, by id: what refers to one of them then says which it was.
  let names = match root.get("deleted_feature_names") {
    Some(Object(names)) => names.copy()
    _ => Map([])
  }
  let inputs = []
  let bodies = Set([])
  let others = Set([])
  let read = Set([])
  for i, f in features {
    guard f is Object(fields) else { continue }
    let its_bodies = list_at(fields, "body_names")
    if !places.contains(i) {
      for name in its_bodies {
        if name is String(name) {
          others.insert(name)
        }
      }
      continue
    }
    if fields.get("name") is Some(name) {
      names[whole(fields.get("id")).unwrap_or(0).to_string()] = name
    }
    for name in list_at(fields, "param_names") {
      if name is String(name) && name != "" {
        inputs.push(name)
      }
    }
    for name in its_bodies {
      if name is String(name) && name != "" {
        bodies.insert(name)
      }
    }
    names_read(f, read)
  }
  edits.set_field([], "deleted_feature_names", by_number(names))
  keep_body_numbers(edits, root, bodies, others)
  if root.get("marker") is Some(Number(marker, ..)) {
    let before = places.filter(i => i.to_double() < marker).length()
    edits.set_field(
      [],
      "marker",
      Json::number(Double::max(0, marker - before.to_double())),
    )
  }
  let of_gone = (value : Json) => {
    value is Number(_) && whole(Some(value)) is Some(id) && gone.contains(id)
  }
  for i, _ in list_at(root, "timeline_groups") {
    edits.thin_list([Key("timeline_groups"), At(i), Key("features")], of_gone)
  }
  // A part no other step captured stands where it was made, and a joint is at what it was.
  if captures {
    let still = Set([])
    let held = Set([])
    for i, f in features {
      if !places.contains(i) &&
        kind_of(f) == "capture_position" &&
        f is Object(f) {
        for step in list_at(f, "moves") {
          if step is Object(step) && whole(step.get("occurrence")) is Some(id) {
            still.insert(id)
          }
        }
        for step in list_at(f, "joints") {
          if step is Object(step) && whole(step.get("joint")) is Some(id) {
            held.insert(id)
          }
        }
      }
    }
    let joints = match root.get("assembly") {
      Some(Object(assembly)) => list_at(assembly, "joints")
      _ => []
    }
    for i, j in joints {
      guard j is Object(j) &&
        whole(j.get("id")) is Some(id) &&
        !held.contains(id) &&
        j.get("base_values") is Some(base) else {
        continue
      }
      let at : Array[@inputs.Step] = [Key("assembly"), Key("joints"), At(i)]
      edits.set_field(at, "values", base)
      // What drove it before the first captured position drives it again.
      let driven = list_at(j, "base_exprs").copy()
      while driven.last() is Some(Null) {
        driven.pop() |> ignore
      }
      let exprs = match j.get("exprs") {
        Some(Object(exprs)) => exprs.copy()
        _ => Map([])
      }
      if driven.is_empty() {
        exprs.remove("values")
      } else {
        exprs["values"] = Json::array(driven)
      }
      if !exprs.is_empty() {
        edits.set_field(at, "exprs", Json::object(exprs))
      }
      edits.thin_object(at, name => {
        name is ("base_values" | "base_exprs" | "captured") ||
        (name == "exprs" && exprs.is_empty())
      })
    }
    for i, o in list_at(root, "occurrences") {
      if o is Object({ "base_transform": Array(_) as base, "id": id, .. }) &&
        whole(Some(id)) is Some(id) &&
        !still.contains(id) {
        edits.set_field([Key("occurrences"), At(i)], "transform", base)
        edits.thin_object([Key("occurrences"), At(i)], name => {
          name == "base_transform"
        })
      }
    }
  }
  edits.thin_object([Key("plane_extents")], name => {
    gone.any(id => id.to_string() == name)
  })
  // What is on record for a body goes, unless another feature has one of that name.
  if root.get("body_components") is Some(Object(placed)) {
    for name, _ in placed {
      others.insert(name)
    }
  }
  let lost = name => bodies.contains(name) && !others.contains(name)
  for
    map in (
      [
        [Key("materials")],
        [Key("file_materials")],
        [Key("collision_shapes")],
        [Key("print_faces")],
        [Key("body_offsets")],
        [Key("appearances"), Key("bodies")],
        [Key("plastic"), Key("assigned")],
      ] : Array[Array[@inputs.Step]]) {
    edits.thin_object(map, lost)
  }
  for list in ["edgeless_bodies", "triangle_edge_bodies", "massless_bodies"] {
    edits.thin_list([Key(list)], name => name is String(name) && lost(name))
  }
  edits.thin_list([Key("appearances"), Key("faces")], face => {
    guard face is Object(face) else { return false }
    (face.get("body") is Some(String(body)) && lost(body)) ||
    (
      face.get("strict_name") == Some(Json::boolean(true)) &&
      face.get("name") is Some(String(name)) &&
      gone.any(id => name.has_prefix("F\{id}:"))
    )
  })
  if root.get("appearances")
    is Some(Object({ "bodies": Object(looks), .. } as all)) &&
    all.length() == 1 &&
    looks.keys().all(lost) {
    edits.thin_object([], name => name == "appearances")
  }
  let mut next = self.with_edits(edits)
  next.forget_columns(c => {
    match c {
      Suppress(id) => gone.contains(id)
      Material(name) | Appearance(name) => lost(name)
      _ => false
    }
  })
  // The parameters of its dimensions, and then those only they read.
  let todo = read.to_array()
  while todo.pop() is Some(name) {
    let table = next.table()
    guard table.param(name) is Some(i) else { continue }
    let p = table.params[i]
    guard p.model && next.parameter_users(name).is_empty() else { continue }
    todo.append(@expr.references(p.expr))
    next.remove_parameter(name)
  }
  // A later feature may take the name of an input: no comment waits for it.
  let table = next.table()
  let free = name => inputs.contains(name) && !table.has(name)
  if table.comments.keys().any(free) || table.favorites.any(free) {
    let draft = next.draft()
    let comments = Map([])
    for name, comment in table.comments {
      if !free(name) {
        comments[name] = comment
      }
    }
    draft.write_comments(comments)
    draft.write_favorites(table.favorites.filter(name => !free(name)))
    next = draft.made()
  }
  self.become(next)
  gone
}

///|
/// Keeps the counted names of the bodies that go, `Body1`, so that no later body takes one of
/// them, as `Session::pin_body_names_pass` of `crates/engine/src/lib.rs` does; without a named
/// body left the count starts again.
fn keep_body_numbers(
  edits : Edits,
  root : Map[String, Json],
  gone : Set[String],
  left : Set[String],
) -> Unit raise DesignError {
  if left.iter().all(name => name.trim().is_empty()) {
    edits.thin_object([], name => name == "reserved_body_names")
    return
  }
  let kept : Set[String] = Set([])
  for item in list_at(root, "reserved_body_names") {
    if item is String(name) {
      kept.insert(name)
    }
  }
  let had = kept.length()
  for name in gone {
    if name.strip_prefix("Body") is Some(digits) &&
      !digits.is_empty() &&
      digits.iter().all(c => c is ('0'..<='9')) {
      kept.insert(name)
    }
  }
  if kept.length() == had {
    return
  }
  let kept = kept.to_array()
  kept.sort_by((a, b) => a.lexical_compare(b))
  edits.set_field(
    [],
    "reserved_body_names",
    Json::array(kept.map(name => Json::string(name))),
  )
}

///|
/// The object with its fields in the order of the numbers they are called, as files have
/// a map by id.
fn by_number(fields : Map[String, Json]) -> Json {
  let keys = fields.keys().to_array()
  keys.sort_by((a, b) => {
    let by_length = a.length().compare(b.length())
    if by_length != 0 {
      by_length
    } else {
      a.lexical_compare(b)
    }
  })
  let out = Map([])
  for key in keys {
    out[key] = fields[key]
  }
  Json::object(out)
}
