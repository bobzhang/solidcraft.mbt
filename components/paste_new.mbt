// Independent copies of a component and what it holds (`component.paste_new`). Ported from
// `crates/engine/src/cmd/component_clone.rs` and `component_clone_assembly.rs`.

///|
/// An independent copy of a component.
#derive(Debug)
pub struct Copied {
  component : UInt64
  occurrence : UInt64
  name : String
  /// How many components were copied, with the ones inside it.
  components : Int32
  features : Array[UInt64]
  bodies : Array[String]
  /// What was left out, or still depends on what is outside the copy.
  notices : Array[String]
}

///|
/// The numbers of the copies, by the originals.
priv struct Copying {
  components : Map[UInt64, UInt64]
  occurrences : Map[UInt64, UInt64]
  /// The placements of the component itself, and the way down to its copy.
  roots : Set[UInt64]
  root_path : Array[UInt64]
}

///|
/// The components in `root`'s tree of placements, holders before what they hold.
fn Tree::placed_under(
  self : Tree,
  root : UInt64,
) -> Array[UInt64] raise @timeline.Refused {
  let children : Map[UInt64, Array[UInt64]] = Map([])
  for o in self.occurrences() {
    children
    .get_or_init(id_at(o, "parent"), () => [])
    .push(id_at(o, "component"))
  }
  let known = Set([])
  let todo = [root]
  let found = []
  while todo.pop() is Some(at) {
    if known.contains(at) {
      continue
    }
    known.insert(at)
    self.need_component(at)
    found.push(at)
    for child in children.get(at).unwrap_or([]).rev() {
      todo.push(child)
    }
  }
  // In the order in which everything that holds a component comes before it.
  let holders : Map[UInt64, Int32] = Map::from_iter(
    found.iter().map(c => (c, 0)),
  )
  for at in found {
    for child in children.get(at).unwrap_or([]) {
      holders[child] = holders[child] + 1
    }
  }
  let sorted = []
  let ready = [root]
  let mut next = 0
  while next < ready.length() {
    let at = ready[next]
    next += 1
    sorted.push(at)
    for child in children.get(at).unwrap_or([]) {
      holders[child] = holders[child] - 1
      if holders[child] == 0 {
        ready.push(child)
      }
    }
  }
  if sorted.length() != found.length() {
    refuse("component graph contains a cycle")
  }
  sorted
}

///|
/// A path of placements that leads into the copied component, for its copy (`cloned_path`).
fn Copying::path(self : Copying, path : Json) -> Json? {
  guard path is Array(ids) else { return None }
  let ids = ids.map(id => whole(Some(id)).unwrap_or(0))
  guard ids.search_by(id => self.roots.contains(id)) is Some(at) else {
    return None
  }
  let out = self.root_path.copy()
  for id in ids[at + 1:] {
    guard self.occurrences.get(id) is Some(new) else { return None }
    out.push(new)
  }
  Some(Json::array(out.map(id_json)))
}

///|
/// What a feature says of components and placements, for its copy.
fn Copying::place(
  self : Copying,
  f : Map[String, Json],
  copied : (String) -> Bool,
) -> Map[String, Json] raise @design.DesignError {
  fn walk(value : Json) -> Json raise @design.DesignError {
    match value {
      Array(items) => {
        let out = []
        for item in items {
          out.push(walk(item))
        }
        Json::array(out)
      }
      Object(fields) => {
        // A pick of a face or an edge on a placed part, or a plane that follows a face.
        let body = match fields.get("target") {
          Some(Object(target)) => text_at(target, "body")
          _ => text_at(fields, "body")
        }
        let placed = fields.contains("author_path")
        let out = Map([])
        for name, value in fields {
          out[name] = match name {
            "path" | "author_path" if value is Array([_, ..] as ids) &&
              ids.all(id => id is Number(_)) =>
              match self.path(value) {
                Some(path) => path
                None if name == "path" && !(placed && copied(body)) => value
                None =>
                  raise @design.Invalid(
                    "the copied reference names a placement outside the copied tree",
                  )
              }
            "component" if placed && fields.contains("target") && copied(body) =>
              match whole(Some(value)).bind(c => self.components.get(c)) {
                Some(new) => id_json(new)
                None =>
                  raise @design.Invalid(
                    "anchored source component is outside copied graph",
                  )
              }
            _ => walk(value)
          }
        }
        Json::object(out)
      }
      _ => value
    }
  }

  let out = Map([])
  for name, value in f {
    out[name] = walk(value)
  }
  let mapped = (of : Map[UInt64, UInt64], value : Json) => {
    whole(Some(value)).bind(id => of.get(id)).map(id_json)
  }
  let all = (of : Map[UInt64, UInt64], name : String, why : String) => {
    if out.get(name) is Some(Array(ids)) {
      let new = ids.filter_map(id => mapped(of, id))
      if new.length() != ids.length() {
        raise @design.Invalid(why)
      }
      out[name] = Json::array(new)
    }
  }
  if out.contains("made_component") {
    match mapped(self.components, out["made_component"]) {
      Some(id) => out["made_component"] = id
      None => out.remove("made_component")
    }
  }
  match text_at(f, "type") {
    "body_transfer" =>
      for name in ["from", "to"] {
        guard mapped(self.components, out.get(name).unwrap_or(null)) is Some(id) else {
          raise @design.Invalid("transfer is outside the copied graph")
        }
        out[name] = id
      }
    "pattern" => {
      all(
        self.components,
        "components",
        "patterned component is outside the copied graph",
      )
      all(
        self.occurrences,
        "seeds",
        "a patterned placement is outside the copied graph",
      )
      // It places copies of its own.
      if out.contains("occurrences") {
        out.remove("occurrences")
      }
    }
    _ => ()
  }
  out
}

///|
/// A side of a joint, or something else of the assembly, on the copies: nothing when it names what
/// has none (`origin`).
fn Copying::side(
  self : Copying,
  tree : Tree,
  copies : @design.ComponentCopies,
  side : Json,
) -> Json? {
  let one = (id : Json) => {
    whole(Some(id)).bind(id => self.occurrences.get(id)).map(id_json)
  }
  match side {
    Object(fields) => {
      let out = Map([])
      for name, value in fields {
        let new = match (name, value) {
          ("occurrence" | "inner", Number(_)) => one(value)
          ("inside" | "through", Array(ids)) => {
            let new = ids.filter_map(one)
            if new.length() == ids.length() {
              Some(Json::array(new))
            } else {
              None
            }
          }
          ("path", Array([.., last])) =>
            one(last)
            .bind(id => whole(Some(id)))
            .bind(id => tree.occurrence(id))
            .map(o => {
              Json::array(
                [..tree.first_path(id_at(o, "parent")), id_at(o, "id")].map(
                  id_json,
                ),
              )
            })
          ("sketch" | "feature", Number(_)) =>
            whole(Some(value)).bind(id => copies.features.get(id)).map(id_json)
          ("type" | "name" | "names" | "kind", String(text)) if !of_a_face(text) =>
            Some(value)
          (_, String(text)) => {
            let new = copies.topology(text)
            if new == text && of_a_face(text) {
              None
            } else {
              Some(Json::string(new))
            }
          }
          _ => self.side(tree, copies, value)
        }
        guard new is Some(new) else { return None }
        out[name] = new
      }
      Some(Json::object(out))
    }
    Array(items) => {
      let new = items.filter_map(item => {
        if item is String(text) {
          let new = copies.topology(text)
          if new == text && of_a_face(text) {
            None
          } else {
            Some(Json::string(new))
          }
        } else {
          self.side(tree, copies, item)
        }
      })
      if new.length() == items.length() {
        Some(Json::array(new))
      } else {
        None
      }
    }
    _ => Some(side)
  }
}

///|
/// Whether text is the name of a face or an edge by the feature that made it, `F12:…`.
fn of_a_face(text : String) -> Bool {
  guard text is ['F', '0'..<='9', .. rest] else { return false }
  let mut left = rest
  while left is ['0'..<='9', .. more] {
    left = more
  }
  left is [':' | '.', ..]
}

///|
/// The joints and the like that are wholly inside the copied component, for its copy.
fn Copying::assembly(
  self : Copying,
  tree : Tree,
  copies : @design.ComponentCopies,
  notices : Array[String],
) -> Unit raise @timeline.Refused {
  guard tree.root.get("assembly") is Some(Object(assembly)) else { return }
  let skipped = (kind : String, name : String) => {
    notices.push(
      "Skipped \{kind} `\{name}`: references outside the copied component tree or geometry without a copied identity.",
    )
  }
  let known = (id : UInt64) => self.occurrences.contains(id)
  // A name of its own where the list has it already.
  let named = (list : String, name : String) => {
    let taken = Set::from_iter(
      objects(assembly, list).iter().map(x => text_at(x, "name")),
    )
    Json::string(
      if taken.contains(name) {
        @design.copy_name(name, n => taken.contains(n))
      } else {
        name
      },
    )
  }
  let put = (list : String, item : Map[String, Json]) => {
    list_of(assembly, list).push(Json::object(item))
  }
  let moved = (item : Map[String, Json], fields : Array[String]) => {
    let out = item.copy()
    for name in fields {
      if item.get(name) is Some(value) {
        guard self.side(tree, copies, value) is Some(new) else { return None }
        out[name] = new
      }
    }
    Some(out)
  }
  for old in objects(assembly, "origins") {
    let at = match old.get("origin") {
      Some(Object(origin)) => id_at(origin, "occurrence")
      _ => id_at(old, "occurrence")
    }
    if !known(at) {
      continue
    }
    let name = text_at(old, "name")
    let own = old.copy()
    own.remove("name")
    match self.side(tree, copies, Json::object(own)) {
      Some(Object(new)) => {
        new["name"] = named("origins", name)
        put("origins", new)
      }
      _ => skipped("joint origin", name)
    }
  }
  let linked = Set([])
  for _, link in fields_of(tree.root, "links") {
    if link is Object({ "tree": Object(kept), .. }) {
      for _, joints in fields_of(kept, "flexible") {
        if joints is Object(joints) {
          for _, id in joints {
            linked.insert(whole(Some(id)).unwrap_or(0))
          }
        }
      }
    }
  }
  let joints : Map[UInt64, UInt64] = Map([])
  let touched = Set([])
  for old in objects(assembly, "joints") {
    let id = id_at(old, "id")
    let on = (side : String) => {
      old.get(side) is Some(Object(side)) && known(id_at(side, "occurrence"))
    }
    if linked.contains(id) || !(on("a") || on("b")) {
      continue
    }
    touched.insert(id)
    match moved(old, ["a", "b"]) {
      Some(new) => {
        let own = tree.take_joint_id()
        new["id"] = id_json(own)
        new["name"] = named("joints", text_at(old, "name"))
        joints[id] = own
        put("joints", new)
      }
      None => skipped("joint", text_at(old, "name"))
    }
  }
  for old in objects(assembly, "links") {
    let (a, b) = (id_at(old, "a"), id_at(old, "b"))
    if !touched.contains(a) && !touched.contains(b) {
      continue
    }
    match (joints.get(a), joints.get(b), moved(old, ["coupling"])) {
      (Some(a), Some(b), Some(new)) => {
        new["a"] = id_json(a)
        new["b"] = id_json(b)
        put("links", new)
      }
      _ => skipped("motion link", "\{a} → \{b}")
    }
  }
  for old in objects(assembly, "contact_sets") {
    let ids = ids(old.get("occurrences"))
    if !ids.any(known) {
      continue
    }
    if ids.all(known) {
      let new = old.copy()
      new["id"] = id_json(tree.take_joint_id())
      new["name"] = named("contact_sets", text_at(old, "name"))
      new["occurrences"] = Json::array(
        ids.map(id => id_json(self.occurrences[id])),
      )
      put("contact_sets", new)
    } else {
      skipped("contact set", text_at(old, "name"))
    }
  }
  for old in objects(assembly, "studies") {
    let keys = objects(old, "keys")
    if !keys.any(k => touched.contains(id_at(k, "joint"))) {
      continue
    }
    if keys.all(k => joints.contains(id_at(k, "joint"))) {
      let new = old.copy()
      new["id"] = id_json(tree.take_joint_id())
      new["name"] = named("studies", text_at(old, "name"))
      new["keys"] = Json::array(
        keys.map(k => {
          let k = k.copy()
          k["joint"] = id_json(joints[id_at(k, "joint")])
          Json::object(k)
        }),
      )
      put("studies", new)
    } else {
      skipped("motion study", text_at(old, "name"))
    }
  }
  for old in objects(assembly, "exploded") {
    guard old.get("moves") is Some(Array(moves)) else { continue }
    let of = (m : Json) => {
      match m {
        Array([id, ..]) => whole(Some(id)).unwrap_or(0)
        _ => 0
      }
    }
    if !moves.any(m => known(of(m))) {
      continue
    }
    if moves.all(m => known(of(m))) {
      let new = old.copy()
      new["id"] = id_json(tree.take_joint_id())
      new["name"] = named("exploded", text_at(old, "name"))
      new["moves"] = Json::array(
        moves.map(m => {
          if m is Array([_, .. rest]) {
            Json::array([id_json(self.occurrences[of(m)]), ..rest])
          } else {
            m
          }
        }),
      )
      put("exploded", new)
    } else {
      skipped("exploded view", text_at(old, "name"))
    }
  }
  for old in objects(assembly, "rigid_groups") {
    let members = ids(old.get("members")).filter_map(m => {
      self.occurrences.get(m)
    })
    guard !members.is_empty() &&
      self.components.get(id_at(old, "component")) is Some(component) &&
      component != 0 else {
      continue
    }
    if objects(assembly, "rigid_groups").any(g => {
        id_at(g, "component") == component
      }) {
      continue
    }
    put("rigid_groups", {
      "id": id_json(tree.take_joint_id()),
      "name": Json::string(tree.name(component)),
      "component": id_json(component),
      "members": Json::array(members.map(id_json)),
    })
  }
}

///|
/// What is said of a body by its name, for its copy.
let of_a_body : Array[String] = [
  "materials", "file_materials", "collision_shapes", "body_offsets",
]

///|
/// The looks, materials and the like of what was copied.
fn Copying::settings(
  self : Copying,
  tree : Tree,
  copies : @design.ComponentCopies,
) -> Unit {
  let root = tree.root
  let copy_entries = (
    fields : Map[String, Json],
    name : String,
    new_key : (String) -> String?,
  ) => {
    if fields.get(name) is Some(Object(entries)) {
      for key in entries.keys().to_array() {
        if new_key(key) is Some(new) {
          entries[new] = entries[key]
        }
      }
    }
  }
  let body = (name : String) => copies.bodies.get(name)
  let component = (key : String) => {
    number(key).bind(c => self.components.get(c)).map(c => c.to_string())
  }
  for name in of_a_body {
    copy_entries(root, name, body)
  }
  if root.get("body_components") is Some(Object(entries)) {
    for key in entries.keys().to_array() {
      if body(key) is Some(new) &&
        whole(entries.get(key)).bind(c => self.components.get(c)) is Some(c) {
        entries[new] = id_json(c)
      }
    }
  }
  for name in ["massless_bodies", "edgeless_bodies", "triangle_edge_bodies"] {
    if root.get(name) is Some(Array(names)) {
      let all = Set([])
      for n in names {
        if n is String(n) {
          all.insert(n)
          if body(n) is Some(new) {
            all.insert(new)
          }
        }
      }
      let all = all.to_array()
      all.sort_by((a, b) => a.lexical_compare(b))
      root[name] = Json::array(all.map(n => Json::string(n)))
    }
  }
  if root.get("plastic") is Some(Object(plastic)) {
    copy_entries(plastic, "assigned", body)
  }
  if root.get("print_faces") is Some(Object(faces)) {
    for key in faces.keys().to_array() {
      if body(key) is Some(new) && faces.get(key) is Some(Object(face)) {
        faces[new] = Json::object(copied_face(copies, face, new))
      }
    }
  }
  for name in ["parts", "gears"] {
    copy_entries(root, name, component)
  }
  copy_entries(root, "plane_extents", key => {
    number(key).bind(f => copies.features.get(f)).map(f => f.to_string())
  })
  if root.get("appearances") is Some(Object(looks)) {
    copy_entries(looks, "bodies", body)
    copy_entries(looks, "components", component)
    if looks.get("faces") is Some(Array(faces)) {
      for face in faces.copy() {
        if face is Object(face) && body(text_at(face, "body")) is Some(new) {
          faces.push(Json::object(copied_face(copies, face, new)))
        }
      }
    }
  }
  if root.get("param_comments") is Some(Object(comments)) {
    for old, new in copies.parameters {
      if comments.get(old) is Some(comment) {
        comments[new] = comment
      }
    }
  }
  let params = objects(root, "params")
  for old, new in copies.parameters {
    if params.iter().find_first(p => text_at(p, "name") == old)
      is Some({ "comment": comment, .. }) &&
      params.iter().find_first(p => text_at(p, "name") == new) is Some(p) {
      p["comment"] = comment
    }
  }
}

///|
/// A face something is said of, on the copy `body`.
fn copied_face(
  copies : @design.ComponentCopies,
  face : Map[String, Json],
  body : String,
) -> Map[String, Json] {
  let face = face.copy()
  face["body"] = Json::string(body)
  if face.get("name") is Some(String(name)) {
    face["name"] = Json::string(copies.topology(name))
  }
  if whole(face.get("origin_feature")).bind(f => copies.features.get(f))
    is Some(f) {
    face["origin_feature"] = id_json(f)
  }
  if face.get("certificate") is Some(certificate) {
    face["certificate"] = with_features(copies, certificate)
  }
  face
}

///|
fn with_features(copies : @design.ComponentCopies, value : Json) -> Json {
  match value {
    Object(fields) => {
      let out = Map([])
      for name, value in fields {
        out[name] = match value {
          Number(_) if name.has_suffix("feature") =>
            match whole(Some(value)).bind(f => copies.features.get(f)) {
              Some(f) => id_json(f)
              None => value
            }
          _ => with_features(copies, value)
        }
      }
      Json::object(out)
    }
    Array(items) => Json::array(items.map(item => with_features(copies, item)))
    _ => value
  }
}

///|
/// The columns of the configurations that set something of the copied component, for its copy
/// (`clone_targets`).
fn Copying::configurations(
  self : Copying,
  tree : Tree,
  copies : @design.ComponentCopies,
) -> Unit raise @timeline.Refused {
  guard tree.root.get("configs") is Some(Object(configs)) else { return }
  if !objects(configs, "rules").is_empty() {
    refuse(
      yet(
        "copying a component of a design whose configurations have rules, which would go for the copy too",
      ),
    )
  }
  guard configs.get("columns") is Some(Array(columns)) else { return }
  let rows = objects(configs, "rows")
  for i, column in columns.copy() {
    guard column is Object(column) else { continue }
    let id = (name : String, of : Map[UInt64, UInt64]) => {
      whole(column.get(name)).bind(id => of.get(id)).map(id_json)
    }
    let text = (name : String, of : Map[String, String]) => {
      of.get(text_at(column, name)).map(new => Json::string(new))
    }
    let mut parameter = false
    let new = if column.contains("param") {
      parameter = true
      text("param", copies.parameters).map(v => ("param", v))
    } else if column.contains("suppress") {
      id("suppress", copies.features).map(v => ("suppress", v))
    } else if column.contains("material") {
      text("material", copies.bodies).map(v => ("material", v))
    } else if column.contains("appearance") {
      text("appearance", copies.bodies).map(v => ("appearance", v))
    } else if column.contains("component_appearance") {
      id("component_appearance", self.components).map(v => {
        ("component_appearance", v)
      })
    } else if column.get("face_appearance") is Some(Object(face)) &&
      copies.bodies.get(text_at(face, "body")) is Some(body) {
      Some(("face_appearance", Json::object(copied_face(copies, face, body))))
    } else {
      None
    }
    guard new is Some(new) else { continue }
    columns.push(Json::object(Map([new])))
    for row in rows {
      if row.get("cells") is Some(Array(cells)) {
        let value = cells.get(i).unwrap_or("")
        cells.push(
          if parameter && value is String(text) {
            Json::string(
              @expr.rename_references(text, n => copies.parameters.get(n)),
            )
          } else {
            value
          },
        )
      }
    }
  }
}

///|
/// Copy a component and everything in it as a new one that shares nothing with it: `component`, or that of the
/// placement `source`; "Bracket" becomes "Bracket (2)", with features, sketches, dimensions, joints and looks of its own. The
/// copy goes beside the placement `source`, the first one when it isn't given, or into `parent`,
/// moved by `by`; with `in_place` where `source` stands in the design, by `parent_path`.
pub fn paste_new(
  model : @build.Model,
  component? : UInt64,
  source? : UInt64,
  path? : Array[UInt64],
  parent? : UInt64,
  parent_path? : Array[UInt64],
  in_place~ : Bool = false,
  by~ : (Double, Double, Double) = (0, 0, 0),
) -> Copied raise @timeline.Refused {
  @timeline.changing(model, () => {
    model.design.write_missing_occurrences()
    pin_names(model) catch {
      e => refuse(@timeline.said(e))
    }
    let tree = read(model)
    let component = match (component, source) {
      (Some(id), _) => id
      (None, Some(id)) => id_at(tree.need_occurrence(id), "component")
      (None, None) => 0
    }
    if component == 0 {
      refuse("pick a component, not the design")
    }
    tree.need_component(component)
    let origin = match source {
      Some(id) => {
        let o = tree.need_occurrence(id)
        if id_at(o, "component") != component {
          refuse("occurrence belongs to another component")
        }
        Some(o)
      }
      None =>
        tree
        .occurrences()
        .iter()
        .find_first(o => id_at(o, "component") == component)
    }
    guard origin is Some(origin) else {
      refuse("the component is not placed anywhere")
    }
    let into = parent.unwrap_or(id_at(origin, "parent"))
    tree.need_component(into)
    tree.free_component(into)
    tree.holds_nothing(into)
    if tree.inside(into, component) {
      refuse("can't paste a copy of \{tree.name(component)} inside itself")
    }
    if model.marker() < model.features().length() {
      refuse("move the timeline marker to the end before Paste New")
    }
    let from = match path {
      Some(path) => {
        if path.last() != Some(id_at(origin, "id")) {
          refuse(
            "path and occurrence disagree: `occurrence` is the last entry of `path`",
          )
        }
        path
      }
      None => {
        let above = tree.first_path(id_at(origin, "parent"))
        if (in_place || into == id_at(origin, "parent")) &&
          above.any(id => tree.placed_again(id)) {
          refuse("occurrence has multiple placements; supply its `path`")
        }
        [..above, id_at(origin, "id")]
      }
    }
    guard @joints.Mat::from_columns([
        [1, 0, 0, 0],
        [0, 1, 0, 0],
        [0, 0, 1, 0],
        [by.0, by.1, by.2, 1],
      ])
      is Some(step) else {
      refuse("copy transform exceeds supported numeric range")
    }
    let place = if in_place {
      guard tree.along(from) is Some((_, world)) else {
        refuse("the component is not placed there")
      }
      let holder = match parent_path {
        Some(path) => path
        None => {
          if tree.places(into, 2).length() > 1 {
            refuse(
              "\{tree.name(into)} is placed more than once: activate the placement to work in, or give it as `parent_path`",
            )
          }
          tree.first_path(into)
        }
      }
      guard tree.along(holder) is Some((at, frame)) &&
        at == into &&
        frame.inverse() is Some(back) else {
        refuse("`parent_path` is no placement of the parent")
      }
      back.times(step.times(world))
    } else {
      step.times(place_of(origin))
    }
    let definitions = tree.placed_under(component)
    let inside = Set::from_iter(definitions.iter())
    can_be_copied(model, tree, component, inside)
    let made : Map[UInt64, (Array[String], Array[String])] = Map([])
    let edited = Map([])
    let states = states(model)
    for i, f in model.features() {
      let bodies = states[i].filter(b => b.feature == f.id)
      // What a cut keeps of what it takes away is named apart.
      let kept = kept_names(tree, f.id)
      made[f.id] = (
        bodies.filter(b => !kept.contains(b.name)).map(b => b.name),
        kept,
      )
      if edits_one_body(tree, f.id) {
        let before = if i == 0 { [] } else { states[i - 1] }
        let changed = touched(before, states[i])
          .iter()
          .filter(name => {
            body_of(before, name) is Some(_) &&
            body_of(states[i], name) is Some(_)
          })
          .collect()
        if changed is [name] {
          edited[f.id] = name
        }
      }
    }
    // The components, with a placement of the copy itself.
    let names = Set::from_iter(
      tree.components().iter().map(c => text_at(c, "name")),
    )
    let components : Map[UInt64, UInt64] = Map([])
    let mut placed = 0UL
    for old in definitions {
      guard tree.component(old) is Some(c) else { continue }
      let name = @design.copy_name(text_at(c, "name"), n => names.contains(n))
      names.insert(name)
      let holder = if old == component {
        into
      } else {
        components.get(id_at(c, "parent")).unwrap_or(components[component])
      }
      let new = tree.add_component(Some(name), holder)
      components[old] = new
      if tree.component(new) is Some(added) {
        for key, value in c {
          if !["id", "name", "parent", "identification_color_index"].contains(
              key,
            ) {
            added[key] = value
          }
        }
      }
      if old == component {
        let o = tree.add_occurrence(new, into, place)
        if origin.get("bom_type") is Some(kind) {
          o["bom_type"] = kind
        }
        placed = id_at(o, "id")
      } else {
        // The number of a placement that isn't kept.
        tree.take_id() |> ignore
      }
    }
    let occurrences : Map[UInt64, UInt64] = Map([(id_at(origin, "id"), placed)])
    for old in tree.occurrences() {
      if !inside.contains(id_at(old, "parent")) {
        continue
      }
      let new = tree.add_occurrence(
        components[id_at(old, "component")],
        components[id_at(old, "parent")],
        place_of(old),
      )
      for key in ["grounded", "bom_type"] {
        if old.get(key) is Some(value) {
          new[key] = value
        }
      }
      occurrences[id_at(old, "id")] = id_at(new, "id")
    }
    let above = if id_at(origin, "parent") == into {
      from[:from.length() - 1].to_owned()
    } else {
      tree.first_path(into)
    }
    let copying = {
      components,
      occurrences,
      roots: Set::from_iter(
        tree
        .occurrences()
        .iter()
        .filter(o => id_at(o, "component") == component)
        .map(o => id_at(o, "id")),
      ),
      root_path: [..above, placed],
    }
    model.design.take_root(tree.root)
    let taken = Set::from_iter(model.own_bodies().iter().map(b => b.name))
    let copies = model.design.copy_component_features(
      components,
      made,
      taken,
      edited,
      (f, copied) => copying.place(f, copied),
    )
    let tree = read(model)
    let notices = copies.outside.map(use_ => {
      "\{use_.0} still uses \{use_.1}, which was not copied"
    })
    copying.settings(tree, copies)
    copying.configurations(tree, copies)
    copying.assembly(tree, copies, notices)
    // The parts inside follow the parameters their moves were typed with, as those of the source do.
    for old in tree.occurrences() {
      if occurrences.get(id_at(old, "id")) is Some(new) &&
        new != placed &&
        old.get("expressed_moves") is Some(Array(moves)) &&
        tree.occurrence(new) is Some(new) {
        let kept = moves.filter(m => !(m is Object({ "world": True, .. })))
        if !kept.is_empty() {
          new["expressed_moves"] = Json::array(
            kept.map(m => renamed(m, copies.parameters)),
          )
        }
      }
    }
    model.design.take_root(tree.root)
    let was = model.own_bodies().to_owned()
    model.update()
    model.set_marker(model.features().length())
    let copied = Set::from_iter(copies.features.values())
    for f in model.features() {
      if copied.contains(f.id) {
        match f.outcome {
          Failed(why) => refuse("copied feature failed: \{why}")
          NotCovered(what) => refuse(yet(what))
          _ => ()
        }
      }
    }
    let now = model.own_bodies()
    let bodies = []
    for old in was {
      let same = now.iter().find_first(b => b.name == old.name)
      if !matches(
          Form::of(old.shape.brep, old.shape.mesh),
          Form::of(same.bind(b => b.shape.brep), same.bind(b => b.shape.mesh)),
        ) {
        refuse(
          "copy would modify a source body; external destructive dependencies are not supported",
        )
      }
      guard inside.contains(old.component) else { continue }
      guard copies.bodies.get(old.name) is Some(name) &&
        now.iter().find_first(b => b.name == name) is Some(new) else {
        refuse("copy did not reproduce body \{old.name}")
      }
      if !matches(
          Form::of(old.shape.brep, old.shape.mesh),
          Form::of(new.shape.brep, new.shape.mesh),
        ) {
        refuse("copy geometry differs for body \{old.name}")
      }
      bodies.push(name)
    }
    if now.length() != was.length() + bodies.length() {
      refuse("copy produced an incomplete or unexpected set of bodies")
    }
    notices.sort_by((a, b) => a.lexical_compare(b))
    notices.dedup()
    let tree = read(model)
    {
      component: components[component],
      occurrence: placed,
      name: tree.name(components[component]),
      components: components.length(),
      features: copies.features.values().collect(),
      bodies,
      notices,
    }
  })
}

///|
/// A move typed with parameters, by the names of the copy's.
fn renamed(value : Json, names : Map[String, String]) -> Json {
  match value {
    String(text) =>
      Json::string(@expr.rename_references(text, n => names.get(n)))
    Array(items) => Json::array(items.map(item => renamed(item, names)))
    Object(fields) => {
      let out = Map([])
      for name, value in fields {
        out[name] = if name == "type" { value } else { renamed(value, names) }
      }
      Json::object(out)
    }
    _ => value
  }
}

///|
/// Whether the component of a placement has another one.
fn Tree::placed_again(self : Tree, id : UInt64) -> Bool {
  guard self.occurrence(id) is Some(o) else { return false }
  self
  .occurrences()
  .iter()
  .filter(x => id_at(x, "component") == id_at(o, "component"))
  .count() >
  1
}

///|
fn kept_names(tree : Tree, id : UInt64) -> Array[String] {
  match tree.features().iter().find_first(f => id_at(f, "id") == id) {
    Some(f) => objects_or_texts(f, "kept_names").filter(n => n != "")
    None => []
  }
}

///|
/// Whether a feature works on one body at its picks and names none.
fn edits_one_body(tree : Tree, id : UInt64) -> Bool {
  guard tree.features().iter().find_first(f => id_at(f, "id") == id) is Some(f) else {
    return false
  }
  if f.get("body") is Some(String(_)) {
    return false
  }
  match text_at(f, "type") {
    "shell"
    | "dome"
    | "draft"
    | "dogbone"
    | "offset_face"
    | "delete_face"
    | "replace_face"
    | "boss"
    | "lip"
    | "snap_fit"
    | "rest" => true
    "split_face" => !(f.get("face_bodies") is Some(Array([_, ..])))
    _ => false
  }
}

///|
/// Refuse what this port can't copy yet.
fn can_be_copied(
  model : @build.Model,
  tree : Tree,
  component : UInt64,
  inside : Set[UInt64],
) -> Unit raise @timeline.Refused {
  let name = tree.name(component)
  let owner = Map::from_iter(
    tree.features().iter().map(f => (id_at(f, "id"), id_at(f, "component"))),
  )
  let mine = (feature : UInt64) => {
    owner.get(feature) is Some(c) && inside.contains(c)
  }
  for f in tree.features() {
    if text_at(f, "type") == "capture_position" {
      refuse(yet("copying a component of a design with captured positions"))
    }
    if mine(id_at(f, "id")) &&
      text_at(f, "type") == "body_transfer" &&
      !inside.contains(id_at(f, "from")) {
      refuse(yet("copying a component with a body from another part"))
    }
  }
  for list in ["canvases"] {
    if objects(tree.root, list).any(item => {
        inside.contains(id_at(item, "component"))
      }) {
      refuse(yet("copying a component with pictures"))
    }
  }
  let states = states(model)
  // The names the bodies of the copied features have had.
  let own = Set([])
  for i, f in model.features() {
    if mine(f.id) {
      match f.outcome {
        Failed(_) => refuse("source feature \{f.name} has an evaluation error")
        NotCovered(what) => refuse(yet(what))
        _ => ()
      }
      for b in states[i] {
        if b.feature == f.id {
          own.insert(b.name)
        }
      }
      continue
    }
    let changed = touched(if i == 0 { [] } else { states[i - 1] }, states[i])
    if changed.iter().find_first(b => own.contains(b)) is Some(body) {
      refuse(
        yet(
          "copying a component whose body \{body} is changed by \{f.name}, a feature outside it",
        ),
      )
    }
  }
  for b in model.own_bodies() {
    if inside.contains(b.component) != mine(b.feature) {
      refuse(
        yet("copying \{name}, whose body \{b.name} has been in another part"),
      )
    }
  }
}
