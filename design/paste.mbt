// Copies of features (`timeline.paste` within one design). Ported from `paste` of
// `crates/engine/src/cmd/clipboard.rs`, `crates/doc/src/clipboard.rs`, and
// `transform_geometry` and `map_exprs` of `crates/doc/src/assembly.rs`.
//
// References to what is copied too go to the copies; the others stay.

///|
/// Text as the original compares and numbers copies: `Cube`, `Cube (2)`, `Cube (2)(2)`
/// (`copy_name`).
pub fn copy_name(name : String, taken : (String) -> Bool) -> String {
  let name = name.trim().to_owned()
  let gap = if name.has_suffix(")") { "" } else { " " }
  for i in 2..<100002 {
    let copy = "\{name}\{gap}(\{i})"
    if !taken(copy) {
      return copy
    }
  }
  "\{name}\{gap}(2)"
}

///|
/// What the copies are called and numbered, by the originals.
priv struct Copies {
  ids : Map[UInt64, UInt64]
  names : Map[String, String]
  bodies : Map[String, String]
}

///|
/// The name of a face or an edge on the copies (`remap_topology`).
fn Copies::topology(self : Copies, name : String) -> String {
  // An older design's name has a mark before it.
  if name.has_prefix("?") {
    return "?" + self.topology(name[1:].to_owned())
  }
  // `Body1:face:3`, a face of a body without a history.
  let body_face = (text : String) => {
    match text.rev_find(":face:") {
      Some(at) =>
        self.bodies
        .get(text[:at].to_owned())
        .map(new => new + text[at:].to_owned())
      None => None
    }
  }
  if body_face(name) is Some(new) && !name.contains("|") {
    return new
  }
  // An edge is its faces in order; the bars in brackets belong to names inside them.
  let faces = []
  let mut depth = 0
  let mut start = 0
  for i = 0; i < name.length(); i = i + 1 {
    match name[i] {
      '(' | '[' => depth += 1
      ')' | ']' => depth -= 1
      '|' if depth == 0 => {
        faces.push(name[start:i].to_owned())
        start = i + 1
      }
      _ => ()
    }
  }
  if !faces.is_empty() && !self.bodies.keys().any(b => b.contains("|")) {
    let mut last = name[start:].to_owned()
    let mut tie = ""
    if last.rev_find("~") is Some(at) &&
      last[at + 1:].iter().all(c => c is ('0'..<='9')) &&
      at + 1 < last.length() {
      tie = last[at:].to_owned()
      last = last[:at].to_owned()
    }
    faces.push(last)
    let faces = faces.map(face => self.topology(face))
    faces.sort_by((a, b) => a.lexical_compare(b))
    return faces.join("|") + tie
  }
  let out = StringBuilder()
  let mut i = 0
  while i < name.length() {
    let starts = i == 0 ||
      name[i - 1] is ('@' | ':' | '|' | '[' | ',' | '.' | '(')
    if name[i] == 'F' && starts {
      let mut end = i + 1
      while end < name.length() && name[end] is ('0'..<='9') {
        end += 1
      }
      if end > i + 1 &&
        end - i < 18 &&
        end < name.length() &&
        name[end] is (':' | '.') {
        let mut id = 0UL
        for k in 1..<(end - i) {
          id = id * 10 + (name[i + k].to_int() - '0').to_uint64()
        }
        if self.ids.get(id) is Some(new) {
          out.write_string("F\{new}")
          i = end
          continue
        }
      }
    }
    out.write_string(name[i:i + 1].to_owned())
    i += 1
  }
  let out = out.to_string()
  body_face(out).unwrap_or(out)
}

///|
/// The fields that name bodies.
let uses_bodies : Array[String] = [
  "body", "bodies", "target", "targets", "tools", "tool", "tool_body", "tool_bodies",
  "target_bodies", "faces_body", "path_body", "face_bodies", "with", "with_more",
  "base", "control", "member",
]

///|
/// The fields that hold names of faces and edges.
let uses_faces : Array[String] = ["name", "face_name", "edge_name", "edges"]

///|
/// A field of a feature with its references on the copies. `face` says that names in it are of
/// faces and edges.
fn Copies::field(self : Copies, name : String, value : Json) -> Json {
  let id = (value : Json) => {
    match whole(Some(value)) {
      Some(id) => self.ids.get(id).map_or(value, id_json)
      None => value
    }
  }
  match value {
    Number(_) if uses_by_id.contains(name) || name == "origin_feature" =>
      id(value)
    String(text) =>
      if name == "feature" {
        Json::string(self.names.get(text).unwrap_or(text))
      } else if uses_bodies.contains(name) {
        Json::string(self.bodies.get(text).unwrap_or(text))
      } else {
        value
      }
    Array(items) => Json::array(items.map(item => self.field(name, item)))
    Object(fields) => {
      let out = Map([])
      // A pick by its name: a face, an edge, or a corner by the edges that meet there.
      let pick = fields.get("type") is Some(String("face" | "edge" | "vertex")) ||
        fields.contains("origin_feature")
      for key, value in fields {
        out[key] = match value {
          String(text) if pick && uses_faces.contains(key) =>
            Json::string(self.topology(text))
          Array(items) if pick && key == "edges" =>
            Json::array(
              items.map(item => {
                if item is String(text) {
                  Json::string(self.topology(text))
                } else {
                  item
                }
              }),
            )
          _ => self.field(key, value)
        }
      }
      Json::object(out)
    }
    _ => value
  }
}

///|
/// The fields with a place in space, as numbers or as expressions.
let places_in_space : Array[String] = [
  "faces", "edges", "vertices", "offset_faces", "position", "to", "from", "face",
  "additional_faces", "path_edges", "keep_name_at", "tool_faces", "keep", "keep_more",
  "keep_with", "keep_with_more", "exclude", "origin", "a", "b", "fixed", "bends",
  "holes", "points", "point", "p", "cells", "corner", "base", "center", "at", "anchor",
  "axis_origin", "edge", "skip", "engrave", "seam", "align", "far",
]

///|
/// The fields with a direction or sizes, which stay when a feature moves without turning.
let not_places : Array[String] = [
  "axis", "axis_dir", "dir", "x_dir", "y_dir", "x", "y", "z", "normal", "direction",
  "along", "pull", "hook", "dir1", "dir2", "axes", "from_normal", "to_normal", "rotate_axis",
  "translate", "param_names", "body_names", "scales", "margins",
]

///|
/// A coordinate that is one plain number.
fn plain_number(text : String) -> Double? {
  guard @expr.is_bare_number(text) else { return None }
  let value = @expr.eval_with(text, name => raise @expr.ExprError(name)) catch {
    _ => return None
  }
  Some(value.v)
}

///|
/// A field with the places in it moved by `by`.
fn shifted(
  name : String,
  value : Json,
  by : (Double, Double, Double),
) -> Json raise DesignError {
  match value {
    Array([Number(x, ..), Number(y, ..), Number(z, ..)]) =>
      if places_in_space.contains(name) {
        Json::array([
          Json::number(x + by.0),
          Json::number(y + by.1),
          Json::number(z + by.2),
        ])
      } else if not_places.contains(name) {
        value
      } else {
        raise Invalid("`\{name}` can't be moved with a copy here yet")
      }
    Array([String(x), String(y), String(z)]) if places_in_space.contains(name) => {
      let all = [(x, by.0), (y, by.1), (z, by.2)]
      let numbers = all.map(c => plain_number(c.0))
      let whole = numbers.all(n => n is Some(_))
      Json::array(
        Array::makei(3, i => {
          let (text, by) = all[i]
          let shown = (x : Double) => Json::number(x).stringify()
          Json::string(
            if numbers[i] is Some(n) {
              if whole {
                shown(n + by)
              } else {
                "\{shown(n + by)} mm"
              }
            } else {
              let text = text.trim_start()
              let text = if text.has_prefix("=") { text[1:] } else { text }
              if by.abs() < 1.0e-12 {
                "(\{text})"
              } else if by < 0 {
                "(\{text}) - \{shown(-by)} mm"
              } else {
                "(\{text}) + \{shown(by)} mm"
              }
            },
          )
        }),
      )
    }
    Array(items) => Json::array(items.map(item => shifted(name, item, by)))
    Object({ "type": String("placed_edge"), .. })
    | Object({ "circle": _, .. }) =>
      raise Invalid(
        "what it is measured from can't be moved with a copy here yet",
      )
    Object(fields) => {
      let out = Map([])
      for key, value in fields {
        // The place of an attachment on its face stays as it is.
        out[key] = if key is ("anchor" | "transform") && value is Object(_) {
          value
        } else {
          shifted(key, value, by)
        }
      }
      Json::object(out)
    }
    _ => value
  }
}

///|
/// An origin plane written out, so that it can move (`explicit_planes`).
fn explicit_plane(plane : Json) -> Json {
  match plane {
    Object({ "type": String("origin"), "name": String(name), .. }) => {
      guard @values.Plane::named(name) is Some(named) else { return plane }
      let list = (v : @values.Vec3) => {
        Json::array([v.x, v.y, v.z].map(n => Json::number(n)))
      }
      Json::object({
        "type": "custom",
        "plane": Json::object({
          "origin": list(named.origin),
          "x_dir": list(named.x),
          "y_dir": list(named.y),
        }),
      })
    }
    Object({ "base": base, .. } as fields) => {
      let fields = fields.copy()
      fields["base"] = explicit_plane(base)
      Json::object(fields)
    }
    _ => plane
  }
}

///|
/// The attachment of a plane to a face, however deep.
fn attachment(plane : Json) -> Map[String, Json]? {
  match plane {
    Object({ "anchor": Object(anchor), .. }) => Some(anchor)
    Object({ "base": base, .. }) => attachment(base)
    _ => None
  }
}

///|
/// What a feature keeps for itself or for the body it was made on, and a copy doesn't get.
let not_copied : Array[String] = [
  "edge_refs", "edge_names", "face_names", "plain_face_names", "piece_face_names",
  "participants", "requested_body_names", "started_component", "shell_piece_order",
  "kernel_piece_order", "least_face_piece_order", "name_kept_by", "pattern_names_in_order",
  "made_component", "link_faces", "link_threads", "requested_kept_names", "split_names",
  "profile_frame", "component", "comments",
]

///|
/// A feature that was pasted.
#derive(Debug)
pub struct Pasted {
  from : UInt64
  id : UInt64
  name : String
}

///|
/// Paste copies of the features `ids`, moved by `by`, at the place `at` of the timeline: without it
/// where the design is rolled back to, or the end. `made` has the bodies each of them makes now, in order, those it keeps
/// of what it cuts away apart, and `taken` the names bodies have.
pub fn Design::paste_features(
  self : Design,
  ids : Array[UInt64],
  made : Map[UInt64, (Array[String], Array[String])],
  taken : Set[String],
  by~ : (Double, Double, Double) = (0, 0, 0),
  at? : Int32,
) -> Array[Pasted] raise DesignError {
  self.settle()
  let table = self.table()
  self.check_open(table)
  if self.newer {
    raise Invalid(
      "a later version of SolidCraft saved this design: its features can't be copied here",
    )
  }
  if self.rules().iter().any(enabled) {
    raise Invalid(
      "the design's configurations have rules, which would go for the copies too: they can't be made here yet",
    )
  }
  if ids.is_empty() || ids.length() > 1000 {
    raise Invalid("`features` must list 1…1000 features")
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
    ids.contains(whole(f.get("id")).unwrap_or(0)) &&
    text_at(f, "type") != "body_transfer"
  })
  if given.is_empty() {
    raise Invalid(
      "body transfers are not pasted: the copies go into the component they are pasted into",
    )
  }
  if given.iter().find_first(f => whole(f.get("component")) != Some(0))
    is Some(f) {
    raise Invalid(
      "\{text_at(f, "name")} is in a component: its copy can't be made here yet",
    )
  }
  if features.length() + given.length() > MAX_FEATURES {
    raise Invalid("too many features")
  }
  let moves = by.0 != 0 || by.1 != 0 || by.2 != 0
  let used = Set::from_iter(taken.iter())
  let history = self.history()
  let end = history.order.length()
  let place = at.unwrap_or(history.marker.unwrap_or(end)).clamp(min=0, max=end)
  for f in features[place:] {
    for list in ["body_names", "kept_names"] {
      for name in items_at(f, list) {
        if name is String(name) {
          used.insert(name)
        }
      }
    }
    if f.get("names") is Some(Object(names)) {
      for _, name in names {
        if name is String(name) && name != "" {
          used.insert(name)
        }
      }
    }
  }
  // As many names for inputs and dimensions as there can be.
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
  let copies = { ids: Map([]), names: Map([]), bodies: Map([]), }
  let parameters : Map[String, String] = Map([])
  let rows = []
  let out = []
  let items = []
  let mut id = self.history().next_id
  let kinds = Map([])
  for f in features {
    kinds[text_at(f, "name")] = true
  }
  for f in given {
    let old = whole(f.get("id")).unwrap_or(0)
    let kind = text_at(f, "type")
    let title = text_at(f, "name")
    let made_on = fields => copies_of(copies, kind, fields)
    let fields = f.copy()
    for name in not_copied {
      fields.remove(name)
    }
    for name in ["body_names", "kept_names", "param_names"] {
      fields.remove(name)
    }
    if moves &&
      kind == "sketch" &&
      attachment(f.get("plane").unwrap_or(null)) is Some(anchor) &&
      !(anchor.get("target") is Some(Object({ "body": String(body), .. })) &&
      copies.bodies.contains(body)) {
      raise Invalid(
        "a moved paste (translated, or into a component placed elsewhere) retains an external exact face attachment; explicitly convert it to a fixed plane first",
      )
    }
    let fields = made_on(fields)
    if kind == "sketch" && fields.get("sketch") is Some(Object(sketch)) {
      let sketch = sketch.copy()
      if moves &&
        (
          !items_at(sketch, "wires").is_empty() ||
          !items_at(sketch, "wire_constraints").is_empty()
        ) {
        raise Invalid(
          "\{title} has curves in space, which can't be moved with a copy here yet",
        )
      }
      for list in ["constraints", "wire_constraints"] {
        if !sketch.contains(list) {
          continue
        }
        let now = []
        for c in items_at(sketch, list) {
          guard c is Object(c) else {
            now.push(c)
            continue
          }
          let c = c.copy()
          if c.get("param") is Some(String(param)) && free.pop() is Some(fresh) {
            let (expr, unit) = match table.param(param) {
              Some(i) => (table.params[i].expr, table.params[i].unit)
              None => (param, "mm")
            }
            rows.push((fresh, expr, unit))
            parameters[param] = fresh
            c["param"] = Json::string(fresh)
          }
          if c.get("driven") == Some(true) &&
            c.get("driven_param") is Some(String(param)) {
            let mut n = 2
            while table.has("\{param}_\{n}") ||
                  parameters.values().any(p => p == "\{param}_\{n}") {
              n += 1
            }
            let fresh = "\{param}_\{n}"
            parameters[param] = fresh
            c["driven_param"] = Json::string(fresh)
          }
          now.push(Json::object(c))
        }
        sketch[list] = Json::array(now)
      }
      fields["sketch"] = Json::object(sketch)
    }
    if moves {
      if kind is ("sketch" | "construction_plane") {
        fields["plane"] = explicit_plane(fields.get("plane").unwrap_or(null))
      }
      let sketch = fields.get("sketch")
      if kind == "sketch" {
        fields.remove("sketch")
      }
      for name, value in fields {
        fields[name] = shifted(name, value, by) catch {
          Invalid(why) => raise Invalid("\{title}: \{why}")
        }
      }
      if kind == "sketch" && sketch is Some(sketch) {
        fields["sketch"] = sketch
      }
    }
    // Its bodies' names. Later features know a body as it is shown, which is not always how the
    // name is stored.
    let named = (names : Array[String], shown : Array[String]) => {
      Json::array(
        Array::makei(names.length(), i => {
          let shown = shown[i]
          if shown.trim() == "" {
            return Json::string("")
          }
          let name = copy_name(shown, n => used.contains(n))
          used.insert(name)
          copies.bodies[shown] = name
          Json::string(name)
        }),
      )
    }
    let (built, kept) = made.get(old).unwrap_or(([], []))
    let kept = named(kept, kept)
    let stored = items_at(f, "body_names").map(n => {
      if n is String(n) {
        n
      } else {
        ""
      }
    })
    let stored = if stored.is_empty() { built } else { stored }
    let shown = if built.length() == stored.length() { built } else { stored }
    let bodies = named(stored, shown)
    if bodies is Array([_, ..]) {
      fields["body_names"] = bodies
    }
    if kept is Array([_, ..]) {
      fields["kept_names"] = kept
    }
    if kind == "emboss" && fields.contains("face") {
      fields["face_names"] = Json::array(
        items_at(f, "face_names").map(n => {
          if n is String(n) {
            Json::string(copies.topology(n))
          } else {
            n
          }
        }),
      )
    }
    if fields.get("operation") == Some("cut") || kind == "hole" {
      fields["name_kept_by"] = Json::array([])
    }
    let inputs = items_at(f, "param_names")
    if !inputs.is_empty() {
      fields["param_names"] = Json::array(
        inputs.map(name => {
          guard name is String(name) && name != "" && free.pop() is Some(fresh) else {
            return Json::string("")
          }
          parameters[name] = fresh
          Json::string(fresh)
        }),
      )
    }
    let lower = kind == "sketch"
    let name = copy_name(title, n => {
      kinds.contains(n) ||
      (lower && kinds.keys().any(k => k.to_lower() == n.to_lower()))
    })
    kinds[name] = true
    fields["id"] = id_json(id)
    fields["name"] = Json::string(name)
    copies.ids[old] = id
    copies.names[title] = name
    items.push(Json::object(fields))
    out.push({ from: old, id, name, })
    id += 1
  }
  let made = self.with_paste(items, rows, place, id)
  let made = made.with_parameters(place, items.length(), parameters)
  self.become(made)
  out
}

///|
/// The fields of a feature on the copies. A copied sketch's links stay on what they were taken
/// from, but for the border of the face it is on.
fn copies_of(
  copies : Copies,
  kind : String,
  fields : Map[String, Json],
) -> Map[String, Json] {
  let out = Map([])
  for name, value in fields {
    out[name] = if name is ("name" | "type") ||
      (name == "base" && kind != "surface_morph") ||
      (kind == "sketch" && name == "sketch") {
      value
    } else {
      copies.field(name, value)
    }
  }
  guard kind == "sketch" && out.get("sketch") is Some(Object(sketch)) else {
    return out
  }
  let links = items_at(sketch, "links")
  if links.is_empty() {
    return out
  }
  let sketch = sketch.copy()
  let face = attachment(out.get("plane").unwrap_or(null))
    .bind(a => a.get("target"))
    .bind(t => if t is Object({ "name": name, .. }) { Some(name) } else { None })
  sketch["links"] = Json::array(
    links.map(link => {
      guard link is Object(link) else { return link }
      let link = link.copy()
      link.remove("sketch_placements")
      if link.get("auto_face") == Some(true) && face is Some(face) {
        if link.get("source")
          is Some(Object({ "body": String(body), .. } as source)) &&
          copies.bodies.get(body) is Some(new) {
          let source = source.copy()
          source["body"] = Json::string(new)
          link["source"] = Json::object(source)
          link.remove("placement")
        }
        link["face_name"] = face
      }
      Json::object(link)
    }),
  )
  out["sketch"] = Json::object(sketch)
  out
}

///|
/// The design with features put in at `place`, parameters added and the counter at `next`.
fn Design::with_paste(
  self : Design,
  items : Array[Json],
  rows : Array[(String, String, String)],
  place : Int32,
  next : UInt64,
) -> Design raise DesignError {
  let history = self.history()
  let edits = self.edits()
  edits.add_items("features", items)
  if !rows.is_empty() {
    edits.add_items(
      "params",
      rows.map(row => {
        Json::object({
          "expr": Json::string(row.1),
          "model": Json::boolean(true),
          "name": Json::string(row.0),
          "unit": Json::string(row.2),
        })
      }),
    )
  }
  edits.set_field([], "next_id", id_json(next))
  let made = self.with_edits(edits)
  let count = items.length()
  if place < history.order.length() {
    // They go into the folder that is open there.
    let after = made.history()
    let new = after.order[after.order.length() - count:].to_owned()
    let folder = after.folder_at(place)
    after.order = [
      ..after.order[:place],
      ..new,
      ..after.order[place:after.order.length() - count],
    ]
    if folder is Some(folder) {
      folder.features.append(new)
      after.sort_folders()
    }
    made.take_history(after)
  }
  guard history.marker is Some(marker) && place <= marker else { return made }
  let edits = made.edits()
  edits.set_field([], "marker", Json::number((marker + count).to_double()))
  made.with_edits(edits)
}

///|
/// The innermost folder that has both the feature before `place` and the one there
/// (`timeline_group_at_insertion`).
fn History::folder_at(self : History, place : Int32) -> Folder? {
  guard place > 0 && place < self.order.length() else { return None }
  let id = self.common([self.order[place - 1], self.order[place]], [])
  self.folders.iter().find_first(f => Some(f.id) == id)
}

///|
/// The design with the parameters `names` called otherwise in `count` features from `place` on,
/// and in the parameters of their dimensions.
fn Design::with_parameters(
  self : Design,
  place : Int32,
  count : Int32,
  names : Map[String, String],
) -> Design raise DesignError {
  if names.is_empty() {
    return self
  }
  let table = self.table()
  let edits = self.edits()
  let fresh = Set::from_iter(names.values())
  let lookup = (name : String) => names.get(name)
  let put = (path : Array[@inputs.Step], was : String) => {
    let now = @expr.rename_references(was, lookup)
    if now != was {
      if too_long(now) {
        raise Invalid("an expression of the copy is longer than 4096 bytes")
      }
      edits.put(edits.find(path), Json::string(now))
    }
  }
  for i, p in table.params {
    if fresh.contains(p.name) {
      put([Key("params"), At(i), Key("expr")], p.expr)
    }
  }
  for at in 0..<count {
    let i = place + at
    for input in table.features[i].inputs {
      if input.stored {
        put([Key("features"), At(i), ..input.path], input.expr)
      }
    }
  }
  let olds = names.keys().to_array()
  for saved in self.sketches {
    guard saved.feature >= place &&
      saved.feature < place + count &&
      mentions(table.sketch_json(saved), olds) else {
      continue
    }
    let opened = self.original(saved)
    let sketch = opened.sketch.copy()
    for old, new in names {
      (sketch.rename_parameter(old, new) |> ignore) catch {
        e => raise Invalid("\{saved.name}: \{said(e)}")
      }
    }
    if sketch != opened.sketch {
      edits.changes.push((saved.place, self.written(saved, opened, sketch)))
    }
  }
  self.with_edits(edits)
}
