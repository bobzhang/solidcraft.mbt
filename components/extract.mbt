// A component made a design of its own, with a link to it left in its place. Ported from
// `crates/engine/src/cmd/component_extract.rs` and `clone_assembly_with_joint_ids` of
// `component_clone_assembly.rs` beside it.
//
// Refused though the original does it: components with canvases or bodies of triangles, and those
// that hold every placement of a linked part made outside them.

///|
/// What `extract` made.
pub struct Extracted {
  component : UInt64
  feature : UInt64
  /// The file of the new design.
  bytes : Bytes
  /// The component's bodies, by name.
  bodies : Array[String]
  /// What stays behind or was left out.
  notices : Array[String]
  warnings : Array[String]
  /// Other components whose history builds the same bodies.
  copies : Array[UInt64]
}

///|
/// What `replace_with_link` did.
pub struct Replaced {
  component : UInt64
  /// The names of the components replaced.
  replaced : Array[String]
  warnings : Array[String]
}

///|
/// A component that can leave the design, and what goes with it.
priv struct Scope {
  comp : UInt64
  name : String
  /// The component and its subcomponents.
  subtree : Set[UInt64]
  /// Its own placements, and those of its subcomponents.
  own : Set[UInt64]
  inner : Set[UInt64]
  /// The features that leave the design, those that built its bodies outside it among them.
  inside : Set[UInt64]
  /// Those that built its bodies outside it.
  pulled : Set[UInt64]
  /// Features copied to the new design and kept here: the sketches those use, and the imports of
  /// the linked parts that go along.
  carried : Set[UInt64]
  bodies : Set[String]
  /// Linked parts placed inside it and elsewhere: they go along as links and stay here too.
  along : Set[UInt64]
  /// Linked parts made inside it and placed outside too: they stay, moved up out of it.
  stay : Set[UInt64]
  /// The design's bodies after each feature, in order.
  states : Array[Array[@build.Body]]
}

///|
/// The bodies after each feature.
fn states(model : @build.Model) -> Array[Array[@build.Body]] {
  let now = model.marker()
  let out = []
  for i in 1..<=model.features().length() {
    model.set_marker(i)
    out.push(model.own_bodies().to_owned())
  }
  model.set_marker(now)
  out
}

///|
fn body_of(state : Array[@build.Body], name : String) -> @build.Body? {
  state.iter().find_first(b => b.name == name)
}

///|
/// The bodies a feature built, changed, moved to another component or used up.
fn touched(
  before : Array[@build.Body],
  after : Array[@build.Body],
) -> Set[String] {
  let out = Set([])
  for b in before {
    if body_of(after, b.name) is None {
      out.insert(b.name)
    }
  }
  for b in after {
    let same = match body_of(before, b.name) {
      Some(old) =>
        old.component == b.component &&
        old.feature == b.feature &&
        (match (old.shape.brep, b.shape.brep) {
          (Some(x), Some(y)) => physical_equal(x, y)
          (None, None) =>
            match (old.shape.mesh, b.shape.mesh) {
              (Some(x), Some(y)) => physical_equal(x, y)
              (None, None) => true
              _ => false
            }
          _ => false
        })
      None => false
    }
    if !same {
      out.insert(b.name)
    }
  }
  out
}

///|
/// The features outside a component that built, changed or moved in `wanted`, its bodies built
/// outside it, back to where they started. Refused when one also builds or changes a body that
/// stays outside.
fn history_from_outside(
  model : @build.Model,
  states : Array[Array[@build.Body]],
  inside : Set[UInt64],
  wanted : Set[String],
  owned : (String) -> Bool,
  name : String,
) -> Set[UInt64] raise @timeline.Refused {
  let features = model.features()
  let now = states.last().unwrap_or([])
  let pulled = Set([])
  for i in 0..<features.length() {
    let i = features.length() - 1 - i
    let f = features[i]
    let t = touched(if i == 0 { [] } else { states[i - 1] }, states[i])
    guard t.iter().find_first(b => wanted.contains(b)) is Some(mine) else {
      continue
    }
    if inside.contains(f.id) {
      for b in t {
        if body_of(now, b) is None {
          wanted.insert(b)
        }
      }
      continue
    }
    if t.iter().find_first(b => body_of(now, b) is Some(_) && !owned(b))
      is Some(other) {
      refuse(
        "\{f.name} builds body \{mine} of \{name} and also body \{other} outside it, so it can't go with \{name}",
      )
    }
    pulled.insert(f.id)
    for b in t {
      wanted.insert(b)
    }
  }
  pulled
}

///|
/// The last feature that put a body in another component.
fn mover(
  model : @build.Model,
  states : Array[Array[@build.Body]],
  body : String,
) -> String? {
  let mut found = None
  let mut was : UInt64? = None
  for i, state in states {
    let now = body_of(state, body).map(b => b.component)
    if was is Some(_) && now is Some(_) && now != was {
      found = Some(model.features()[i].name)
    }
    if now is Some(_) {
      was = now
    }
  }
  found
}

///|
/// Whether a component is a linked part that two designs can place at once: nothing is made or
/// placed inside it.
fn Tree::shareable(self : Tree, c : UInt64) -> Bool {
  self.link(c) is Some(link) &&
  !text_at(link, "path").trim().is_empty() &&
  self.kept(c).is_empty() &&
  !fields_of(self.root, "parts").contains(c.to_string()) &&
  !self.components().any(k => id_at(k, "parent") == c) &&
  !self.occurrences().any(o => id_at(o, "parent") == c)
}

///|
fn yet(what : String) -> String {
  "\{what} can't be done here yet"
}

///|
/// A body with the component it is in, once for each name.
fn owners(model : @build.Model) -> Map[String, UInt64] {
  let out = Map([])
  for b in model.own_bodies() {
    out[b.name] = b.component
  }
  out
}

///|
/// The bodies a plane is attached to, however deep.
fn anchored_to(plane : Json, out : Array[String]) -> Unit {
  guard plane is Object(fields) else { return }
  if fields.get("anchor") is Some(Object({ "target": Object(target), .. })) {
    out.push(text_at(target, "body"))
  }
  if fields.get("base") is Some(base) {
    anchored_to(base, out)
  }
}

///|
/// The construction plane a plane is, or is derived from by moving or turning it.
fn construction_under(plane : Json) -> UInt64? {
  match plane {
    Object({ "type": String("construction"), "feature": id, .. }) =>
      whole(Some(id))
    Object({ "base": base, .. }) => construction_under(base)
    _ => None
  }
}

///|
/// The bodies a projection reads.
fn read_bodies(value : Json, out : Array[String]) -> Unit {
  match value {
    Object(fields) =>
      for name, value in fields {
        match value {
          String(body) if name == "body" => out.push(body)
          _ => read_bodies(value, out)
        }
      }
    Array(items) =>
      for item in items {
        read_bodies(item, out)
      }
    _ => ()
  }
}

///|
let sketch_fields : Array[String] = [
  "sketch", "path_sketch", "cell_sketch", "profile",
]

///|
/// The sketches a feature uses.
fn sketches_in(value : Json, out : Set[UInt64]) -> Unit {
  match value {
    Object(fields) =>
      for name, value in fields {
        if value is Number(_) && sketch_fields.contains(name) {
          if whole(Some(value)) is Some(id) {
            out.insert(id)
          }
        } else {
          sketches_in(value, out)
        }
      }
    Array(items) =>
      for item in items {
        sketches_in(item, out)
      }
    _ => ()
  }
}

///|
/// The components made outside `subtree` that are placed only inside it, added to it.
fn Tree::placed_only_inside(
  self : Tree,
  comp : UInt64,
  subtree : Set[UInt64],
) -> Unit {
  for ;; {
    let only : Map[UInt64, Bool] = Map([])
    for o in self.occurrences() {
      let c = id_at(o, "component")
      if !subtree.contains(c) {
        only[c] = only.get(c).unwrap_or(true) &&
          subtree.contains(id_at(o, "parent"))
      }
    }
    let adopted = []
    for c, inside in only {
      if inside && !self.within(comp, c) && self.link(c) is None {
        adopted.push(c)
      }
    }
    if adopted.is_empty() {
      return
    }
    for c in adopted {
      for inner in self.tree_of(c) {
        subtree.insert(inner)
      }
    }
  }
}

///|
/// What goes with a component, or why it can't go on its own.
fn scope(
  model : @build.Model,
  tree : Tree,
  comp : UInt64,
  replacing~ : Bool = false,
) -> Scope raise @timeline.Refused {
  if comp == 0 {
    refuse("pick a component, not the design")
  }
  tree.need_component(comp)
  let c = tree.component(comp).unwrap()
  let name = text_at(c, "name")
  if tree.link(comp) is Some(link) {
    let relink = if replacing && !link.contains("importer") {
      ": to point it at another file, use Relink Source (component.relink)"
    } else {
      ""
    }
    refuse("\{name} is linked to a design file already\{relink}")
  }
  tree.free_component(comp)
  if fields_of(tree.root, "parts").contains(comp.to_string()) {
    refuse("\{name} is a standard part")
  }
  if model.marker() < model.features().length() {
    refuse("move the timeline marker to the end first")
  }
  let subtree = tree.tree_of(comp)
  tree.placed_only_inside(comp, subtree)
  let occurrences = tree.occurrences()
  for _, link in fields_of(tree.root, "links") {
    guard link is Object({ "tree": Object(kept), .. }) else { continue }
    for id in flexible_of(kept).keys() {
      if tree.occurrence(id) is Some(o) && subtree.contains(id_at(o, "parent")) {
        refuse(
          "\{text_at(o, "name")} is a flexible occurrence of a linked subassembly: make it rigid (component.link_mode) first, since its joints and its pose stay in this design",
        )
      }
    }
  }
  let own = Set([])
  let inner = Set([])
  for o in occurrences {
    let (id, c, parent) = (
      id_at(o, "id"),
      id_at(o, "component"),
      id_at(o, "parent"),
    )
    if c == comp {
      own.insert(id)
    }
    if subtree.contains(parent) {
      inner.insert(id)
    }
  }
  let stay = Set([])
  for o in occurrences {
    let (c, parent) = (id_at(o, "component"), id_at(o, "parent"))
    if c != comp && subtree.contains(c) && !subtree.contains(parent) {
      if !tree.shareable(c) {
        refuse(
          "\{text_at(o, "name")} is placed outside \{name} too: extract \{tree.name(c)} to a file of its own first, and it goes with \{name} as a link",
        )
      }
      stay.insert(c)
    }
  }
  for o in occurrences {
    let (c, parent) = (id_at(o, "component"), id_at(o, "parent"))
    if subtree.contains(parent) && !subtree.contains(c) && !tree.shareable(c) {
      let shared = tree.name(c)
      refuse(
        "\{shared} is placed inside \{name} and elsewhere in the design, so it can't go with \{name}: extract \{shared} to a file of its own first, and it goes with \{name} as a link",
      )
    }
  }
  for c in stay {
    subtree.remove(c)
  }
  let along = Set([])
  let carried = Set([])
  for o in occurrences {
    let (c, parent) = (id_at(o, "component"), id_at(o, "parent"))
    if subtree.contains(parent) && !subtree.contains(c) {
      along.insert(c)
      if tree.link(c) is Some(link) {
        carried.insert(id_at(link, "feature"))
      }
    }
  }
  let along_features = carried.copy()
  let features = tree.features()
  let inside = Set([])
  for f in features {
    let (id, c) = (id_at(f, "id"), id_at(f, "component"))
    if along.contains(c) && !carried.contains(id) {
      refuse(
        "linked part \{tree.name(c)} has local feature \{text_at(f, "name")}, so its history can't be shared with \{name}",
      )
    }
    if subtree.contains(c) {
      inside.insert(id)
    }
  }
  let owners = owners(model)
  let owned = (body : String) => {
    owners.get(body) is Some(c) && subtree.contains(c)
  }
  let states = states(model)
  let outer = Set([])
  for b in model.own_bodies() {
    if owned(b.name) && !inside.contains(b.feature) {
      outer.insert(b.name)
    }
  }
  let pulled = if outer.is_empty() {
    Set([])
  } else {
    history_from_outside(model, states, inside, outer, owned, name)
  }
  for id in pulled {
    inside.insert(id)
  }
  let sketches_of = (id : UInt64) => {
    let used = Set([])
    for f in features {
      if id_at(f, "id") == id && text_at(f, "type") != "sketch" {
        sketches_in(Json::object(f), used)
      }
    }
    used
  }
  for id in pulled {
    for sketch in sketches_of(id) {
      if !inside.contains(sketch) {
        carried.insert(sketch)
      }
    }
  }
  for f in model.features() {
    if inside.contains(f.id) {
      match f.outcome {
        Failed(_) => refuse("\{f.name} fails; fix it first")
        NotCovered(what) => refuse(yet(what))
        _ => ()
      }
    }
  }
  for f in features {
    if !inside.contains(id_at(f, "id")) && text_at(f, "type") != "sketch" {
      if sketches_of(id_at(f, "id")).iter().any(id => inside.contains(id)) {
        refuse("\{text_at(f, "name")} uses a sketch of \{name}")
      }
    }
  }
  let outside = (body : String) => {
    match owners.get(body) {
      Some(c) if !subtree.contains(c) => Some(c)
      _ => None
    }
  }
  let of = (c : UInt64) => if c == 0 { "" } else { " of \{tree.name(c)}" }
  for f in features {
    if !inside.contains(id_at(f, "id")) && !carried.contains(id_at(f, "id")) {
      continue
    }
    let plane = f.get("plane").unwrap_or(null)
    let named = text_at(f, "name")
    let anchors = []
    anchored_to(plane, anchors)
    for body in anchors {
      if outside(body) is Some(c) {
        refuse("\{named} sits on \{body}\{of(c)}, which stays outside \{name}")
      }
    }
    guard text_at(f, "type") == "sketch" else { continue }
    let mut next = construction_under(plane)
    while next is Some(id) {
      let used = features.iter().find_first(u => id_at(u, "id") == id)
      if !inside.contains(id) && !carried.contains(id) {
        let used = used.map_or("a construction plane", u => text_at(u, "name"))
        refuse("\{named} is drawn on \{used}, which stays outside \{name}")
      }
      next = used
        .bind(u => construction_under(u.get("plane").unwrap_or(null)))
        .filter(under => under < id)
    }
    if f.get("sketch") is Some(Object(sketch)) {
      for link in objects(sketch, "links") {
        if link.get("frozen") == Some(true) {
          continue
        }
        let read = []
        read_bodies(link.get("source").unwrap_or(null), read)
        for body in read {
          if outside(body) is Some(c) {
            refuse(
              "\{named} reads \{body}\{of(c)}, which stays outside \{name}",
            )
          }
        }
      }
    }
  }
  for f in features {
    if text_at(f, "type") == "body_transfer" &&
      subtree.contains(id_at(f, "from")) &&
      !subtree.contains(id_at(f, "to")) {
      refuse("\{text_at(f, "name")} moves bodies out of \{name}")
    }
  }
  let sc : Scope = {
    comp,
    name,
    subtree,
    own,
    inner,
    inside,
    pulled,
    carried,
    bodies: Set([]),
    along,
    stay,
    states,
  }
  for j in tree.joint_list() {
    let (a, b) = sides(j)
    if [a, b].any(side => @design.names_one(side, inner)) &&
      ![a, b].all(side => sc.holds(side)) {
      refuse(
        "joint \{text_at(j, "name")} connects a part of \{name} to the rest of the design",
      )
    }
  }
  for b in model.own_bodies() {
    let mine = subtree.contains(b.component)
    if mine != inside.contains(b.feature) {
      refuse(
        match mover(model, states, b.name) {
          Some(f) => "\{f} moves body \{b.name} out of \{name}"
          None => "body \{b.name} was moved into or out of \{name}"
        },
      )
    }
    if mine {
      sc.bodies.insert(b.name)
    } else if along.contains(b.component) && !along_features.contains(b.feature) {
      refuse(
        "body \{b.name} of linked part \{tree.name(b.component)} is changed in this design, so it can't go with \{name}",
      )
    }
  }
  sc
}

///|
fn sides(joint : Map[String, Json]) -> (Json, Json) {
  (joint.get("a").unwrap_or(null), joint.get("b").unwrap_or(null))
}

///|
/// Where a placement here is in the new design: a subcomponent's stays, and the component's own,
/// when it has only one, is the design itself.
fn Scope::place(self : Scope, id : UInt64) -> UInt64? {
  if self.inner.contains(id) {
    Some(id)
  } else if self.own.contains(id) && self.own.length() == 1 {
    Some(0)
  } else {
    None
  }
}

///|
/// Whether every placement a side of a joint names goes along.
fn Scope::holds(self : Scope, side : Json) -> Bool {
  match side {
    Object(fields) =>
      fields
      .iter()
      .all(entry => {
        match entry {
          ("occurrence" | "inner", Number(_) as id) =>
            whole(Some(id)) is Some(id) && self.place(id) is Some(_)
          ("inside" | "through" | "path", Array(ids)) =>
            ids.all(id => {
              whole(Some(id)) is Some(id) && self.place(id) is Some(_)
            })
          (_, inner) => self.holds(inner)
        }
      })
    Array(items) => items.all(item => self.holds(item))
    _ => true
  }
}

///|
/// The same with the placements as the new design has them.
fn Scope::placed(self : Scope, side : Json) -> Json {
  let one = (id : Json) => {
    match whole(Some(id)) {
      Some(id) => id_json(self.place(id).unwrap_or(id))
      None => id
    }
  }
  match side {
    Object(fields) => {
      let out = Map([])
      for name, value in fields {
        out[name] = match (name, value) {
          ("occurrence" | "inner", Number(_)) => one(value)
          ("inside" | "through", Array(ids)) => Json::array(ids.map(one))
          ("path", Array(_)) => self.local_path(value)
          _ => self.placed(value)
        }
      }
      Json::object(out)
    }
    Array(items) => Json::array(items.map(item => self.placed(item)))
    _ => side
  }
}

///|
/// A path of placements from the new design on: without those down to the component's own.
fn Scope::local_path(self : Scope, path : Json) -> Json {
  guard path is Array(ids) else { return path }
  let mut from = 0
  for i, id in ids {
    if whole(Some(id)) is Some(id) && self.own.contains(id) {
      from = i + 1
    }
  }
  Json::array(ids[from:].to_owned())
}

///|
/// Every path of placements in a feature, from the new design on.
fn Scope::local_paths(self : Scope, value : Json) -> Json {
  match value {
    Object(fields) => {
      let out = Map([])
      for name, value in fields {
        out[name] = match (name, value) {
          ("path" | "author_path", Array(ids)) if ids.all(id => id is Number(_)) =>
            self.local_path(value)
          ("placements", Array(paths)) =>
            Json::array(paths.map(path => self.local_path(path)))
          _ => self.local_paths(value)
        }
      }
      Json::object(out)
    }
    Array(items) => Json::array(items.map(item => self.local_paths(item)))
    _ => value
  }
}

///|
/// What a design says about its own part, which for the new one the component says.
let of_the_part : Array[String] = [
  "part_number", "part_number_expression", "description", "revision", "material",
  "finish",
]

///|
/// A component's look on its bodies that have none of their own, for when the component goes.
fn Tree::keep_component_looks(
  self : Tree,
  owners : Map[String, UInt64],
  gone : Set[UInt64],
) -> Unit {
  guard self.root.get("appearances") is Some(Object(looks)) &&
    looks.get("components") is Some(Object(of)) else {
    return
  }
  for body, owner in owners {
    if gone.contains(owner) &&
      of.get(owner.to_string()) is Some(look) &&
      !fields_of(looks, "bodies").contains(body) {
      made_in(looks, "bodies")[body] = look
    }
  }
}

///|
/// Keep the entries of the map `name` that `keep` takes; one left empty goes.
fn keep_entries(
  fields : Map[String, Json],
  name : String,
  keep : (String) -> Bool,
) -> Unit {
  if fields.get(name) is Some(Object(map)) {
    map.retain((key, _) => keep(key))
    if map.is_empty() {
      fields.remove(name)
    }
  }
}

///|
/// The joints and the like that are wholly inside `sc`, in the new design `part` under ids of its
/// own; what is left out is said.
fn Scope::take_assembly(
  self : Scope,
  part : Tree,
  assembly : Map[String, Json],
  said : Array[String],
) -> Map[UInt64, UInt64] {
  // Ids count on from the largest one the design has of these.
  let mut id = id_at(part.root, "next_id")
  let fresh = () => {
    let now = id
    id += 1
    now
  }
  let out : Map[String, Json] = Map([])
  let put = (name : String, item : Map[String, Json]) => {
    list_of(out, name).push(Json::object(item))
  }
  let skipped = (kind : String, name : String) => {
    said.push(
      "Skipped \{kind} `\{name}`: references outside the copied component tree or geometry without a copied identity.",
    )
  }
  for o in objects(assembly, "origins") {
    let o = Json::object(o)
    if self.holds(o) && self.placed(o) is Object(o) {
      put("origins", o)
    }
  }
  let joints : Map[UInt64, UInt64] = Map([])
  for j in objects(assembly, "joints") {
    let (a, b) = sides(j)
    if self.holds(a) &&
      self.holds(b) &&
      self.placed(Json::object(j)) is Object(j) {
      let own = fresh()
      joints[id_at(j, "id")] = own
      j["id"] = id_json(own)
      put("joints", j)
    }
  }
  for l in objects(assembly, "links") {
    match (joints.get(id_at(l, "a")), joints.get(id_at(l, "b"))) {
      (Some(a), Some(b)) =>
        if self.holds(l.get("coupling").unwrap_or(null)) &&
          self.placed(Json::object(l)) is Object(l) {
          l["a"] = id_json(a)
          l["b"] = id_json(b)
          put("links", l)
        } else {
          skipped("motion link", "\{id_at(l, "a")} → \{id_at(l, "b")}")
        }
      (None, None) => ()
      _ => skipped("motion link", "\{id_at(l, "a")} → \{id_at(l, "b")}")
    }
  }
  let mapped = (ids : Json) => {
    ids is Array(ids) &&
    ids.all(id => whole(Some(id)) is Some(id) && self.place(id) is Some(_))
  }
  for set in objects(assembly, "contact_sets") {
    let ids = set.get("occurrences").unwrap_or([])
    if mapped(ids) && ids is Array(ids) {
      let set = set.copy()
      set["id"] = id_json(fresh())
      set["occurrences"] = Json::array(
        ids.map(id => id_json(self.place(whole(Some(id)).unwrap()).unwrap())),
      )
      put("contact_sets", set)
    }
  }
  for study in objects(assembly, "studies") {
    let keys = objects(study, "keys")
    let known = keys.filter(k => joints.contains(id_at(k, "joint"))).length()
    if known == 0 {
      continue
    }
    if known < keys.length() {
      skipped("motion study", text_at(study, "name"))
      continue
    }
    let study = study.copy()
    study["id"] = id_json(fresh())
    study["keys"] = Json::array(
      keys.map(k => {
        let k = k.copy()
        k["joint"] = id_json(joints[id_at(k, "joint")])
        Json::object(k)
      }),
    )
    put("studies", study)
  }
  for view in objects(assembly, "exploded") {
    guard view.get("moves") is Some(Array(moves)) && !moves.is_empty() else {
      continue
    }
    let made = moves.filter_map(m => {
      match m {
        Array([id, .. rest]) if whole(Some(id)) is Some(id) &&
          self.place(id) is Some(id) => Some(Json::array([id_json(id), ..rest]))
        _ => None
      }
    })
    if made.length() == moves.length() {
      let view = view.copy()
      view["id"] = id_json(fresh())
      view["moves"] = Json::array(made)
      put("exploded", view)
    }
  }
  for group in objects(assembly, "rigid_groups") {
    let of = id_at(group, "component")
    guard of != self.comp &&
      self.subtree.contains(of) &&
      group.get("members") is Some(Array(members)) else {
      continue
    }
    let members = members.filter(m => {
      whole(Some(m)) is Some(m) && self.inner.contains(m)
    })
    if !members.is_empty() {
      let group = group.copy()
      group["id"] = id_json(fresh())
      group["name"] = Json::string(part.name(of))
      group["members"] = Json::array(members)
      put("rigid_groups", group)
    }
  }
  if out.is_empty() {
    part.root.remove("assembly")
  } else {
    part.root["assembly"] = Json::object(out)
    part.root["next_id"] = id_json(id)
  }
  joints
}

///|
/// What belongs to a design as a whole and not to a part of it.
let left_behind : Array[String] = [
  "marker", "named_views", "home_view", "saved_sections", "configs", "cable_routes",
  "drawings", "drawing", "visibility",
]

///|
/// The design `sc` makes on its own, called `stem`, checked to build the bodies it has here.
fn part_design(
  model : @build.Model,
  sc : Scope,
  stem : String,
  path : String,
  said : Array[String],
) -> (@build.Model, Int32) raise @timeline.Refused {
  let part = read(model)
  let root = part.root
  for
    name in [
      "canvases", "notes", "annotations", "welds", "bend_notes", "point_clouds",
    ] {
    if objects(root, name).any(item => {
        sc.subtree.contains(id_at(item, "component"))
      }) {
      refuse(
        yet("extracting a component with \{name.replace_all(old="_", new=" ")}"),
      )
    }
    root.remove(name)
  }
  let had_configurations = root.get("configs") is Some(Object(configs)) &&
    configs.get("rows") is Some(Array([_, ..]))
  let owners = owners(model)
  let goes = (c : UInt64) => sc.subtree.contains(c) || sc.along.contains(c)
  let results = model.features()
  let steps = Map::from_iter(results.iter().mapi((i, f) => (f.id, i)))
  // The bodies that go, and those of them that a feature outside uses up, by that feature.
  let going = sc.bodies.copy()
  for b in model.own_bodies() {
    if sc.along.contains(b.component) {
      going.insert(b.name)
    }
  }
  let used_up : Map[(UInt64, String), Int32] = Map([])
  let set_on = going.copy()
  let their_owners = Map([])
  let assembly = fields_of(root, "assembly")
  root["name"] = Json::string(stem)
  let to_root = (c : UInt64) => if c == sc.comp || !goes(c) { 0UL } else { c }
  let move_component = (item : Map[String, Json], field : String) => {
    if whole(item.get(field)) is Some(c) {
      match to_root(c) {
        0 if field == "component" => item.remove(field)
        c => item[field] = id_json(c)
      }
    }
  }
  if part.component(sc.comp) is Some(c) {
    let metadata = made_in(root, "metadata")
    let own = fields_of(c, "metadata")
    for key in of_the_part {
      match own.get(key) {
        Some(value) => metadata[key] = value
        None => metadata.remove(key)
      }
    }
    metadata["step.properties"] = Json::object(fields_of(c, "properties"))
  }
  let features = []
  for f in part.features() {
    let id = id_at(f, "id")
    guard sc.inside.contains(id) || sc.carried.contains(id) else { continue }
    guard sc.local_paths(Json::object(f)) is Object(f) else { continue }
    move_component(f, "component")
    if whole(f.get("made_component")) is Some(c) {
      match to_root(c) {
        0 => f.remove("made_component")
        c => f["made_component"] = id_json(c)
      }
    }
    if steps.get(id) is Some(i) {
      let built = []
      for b in sc.states[i] {
        if b.feature != id {
          continue
        }
        built.push(b.name)
        if going.contains(b.name) {
          continue
        }
        for k in (i + 1)..<results.length() {
          let gone = match body_of(sc.states[k], b.name) {
            Some(now) => now.feature != id
            None => true
          }
          if gone {
            if !sc.inside.contains(results[k].id) {
              used_up[(id, b.name)] = k
              their_owners[b.name] = b.component
              if !owners.contains(b.name) {
                set_on.insert(b.name)
              }
            }
            break
          }
        }
      }
      let stored = objects_or_texts(f, "body_names")
      if !built.is_empty() && (stored.is_empty() || named_by(stored, built)) {
        f["body_names"] = Json::array(built.map(n => Json::string(n)))
      }
    }
    if text_at(f, "type") == "body_transfer" {
      let (from, to) = (to_root(id_at(f, "from")), to_root(id_at(f, "to")))
      if from == 0 && to == 0 {
        continue
      }
      f["from"] = id_json(from)
      f["to"] = id_json(to)
    }
    features.push(Json::object(f))
  }
  root["features"] = Json::array(features)
  keep_items(root, "components", c => {
    c is Object(c) && id_at(c, "id") != sc.comp && goes(id_at(c, "id"))
  })
  for c in part.components() {
    c["parent"] = id_json(to_root(id_at(c, "parent")))
  }
  keep_items(root, "occurrences", o => {
    o is Object(o) && sc.inner.contains(id_at(o, "id"))
  })
  for o in part.occurrences() {
    o["parent"] = id_json(to_root(id_at(o, "parent")))
  }
  let child = (key : String) => {
    number(key) is Some(c) && c != sc.comp && sc.subtree.contains(c)
  }
  let linked = (key : String) => {
    number(key) is Some(c) && c != sc.comp && goes(c)
  }
  let mine = (body : String) => set_on.contains(body)
  part.keep_component_looks(owners, Set([sc.comp]))
  for name in ["parts", "gears"] {
    keep_entries(root, name, child)
  }
  keep_entries(root, "links", linked)
  for _, link in fields_of(root, "links") {
    if link is Object(link) {
      link["path"] = Json::string(path_beside(path, text_at(link, "path")))
    }
  }
  for name in ["body_components", "body_offsets"] {
    keep_entries(root, name, body => going.contains(body))
  }
  for name in ["materials", "collision_shapes"] {
    keep_entries(root, name, mine)
  }
  if root.get("body_components") is Some(Object(of)) {
    for body in of.keys().to_array() {
      if whole(of.get(body)) is Some(c) {
        of[body] = id_json(to_root(c))
      }
    }
  }
  keep_items(root, "massless_bodies", b => b is String(b) && mine(b))
  if root.get("appearances") is Some(Object(looks)) {
    keep_entries(looks, "bodies", mine)
    keep_items(looks, "faces", f => f is Object(f) && mine(text_at(f, "body")))
  }
  // A body used up has the look it had, also when a later one has its name.
  part.keep_component_looks(their_owners, Set([sc.comp]))
  if root.get("appearances") is Some(Object(looks)) {
    keep_entries(looks, "components", linked)
    if looks.is_empty() {
      root.remove("appearances")
    }
  }
  keep_items(root, "browser_groups", g => {
    g is Object(g) && goes(id_at(g, "component"))
  })
  for g in objects(root, "browser_groups") {
    g["component"] = id_json(to_root(id_at(g, "component")))
  }
  if root.get("browser_order") is Some(Object(order)) {
    let kept = Map([])
    for key, items in order {
      if key.find("/") is Some(at) &&
        number(key[:at].to_owned()) is Some(c) &&
        goes(c) {
        kept["\{to_root(c)}\{key[at:]}"] = items
      }
    }
    if kept.is_empty() {
      root.remove("browser_order")
    } else {
      root["browser_order"] = Json::object(kept)
    }
  }
  for name in left_behind {
    root.remove(name)
  }
  let joints = sc.take_assembly(part, assembly, said)
  let folders = objects(root, "timeline_groups")
  for g in folders {
    keep_items(g, "features", id => {
      whole(Some(id)) is Some(id) && sc.inside.contains(id)
    })
    if g.get("joints") is Some(Array(ids)) {
      let ids = ids.filter_map(id => {
        whole(Some(id)).bind(id => joints.get(id)).map(id_json)
      })
      if ids.is_empty() {
        g.remove("joints")
      } else {
        g["joints"] = Json::array(ids)
      }
    }
  }
  let parents = Set::from_iter(
    folders.iter().filter_map(g => whole(g.get("parent"))),
  )
  keep_items(root, "timeline_groups", g => {
    g is Object(g) &&
    (
      g.get("features") is Some(Array([_, ..])) ||
      g.get("joints") is Some(Array([_, ..])) ||
      parents.contains(id_at(g, "id"))
    )
  })
  if had_configurations {
    said.push("the configurations stay in this design; \{stem} has none")
  }
  let made = {
    let text = @utf8.encode(Json::object(root).stringify())
    let design = @design.Design::open(text) catch { e => refuse(reason(e)) }
    prune(design) catch {
      e => refuse(reason(e))
    }
    @build.Model::of(design) catch {
      e => refuse(reason(e))
    }
  }
  let failing = []
  for f in made.features() {
    match f.outcome {
      Failed(why) => failing.push("\{f.name} (\{why})")
      NotCovered(what) => refuse(yet(what))
      _ => ()
    }
  }
  if !failing.is_empty() {
    refuse(
      "\{sc.name} does not build on its own: \{failing.iter().take(5).join("; ")}",
    )
  }
  let built = Map([])
  // The link comes after the last feature that goes, but before what uses one of its bodies up.
  let mut at = -1
  for i, f in results {
    if sc.inside.contains(f.id) {
      at = i
    }
  }
  let mut taken = 0
  let count = made.own_bodies().length()
  for b in made.own_bodies() {
    built[b.name] = b
    if !going.contains(b.name) &&
      used_up.get((b.feature, b.name)) is Some(user) &&
      steps.get(b.feature) is Some(start) {
      let mut first = user
      for i in (start + 1)..<user {
        if !sc.inside.contains(results[i].id) &&
          reads_body(model, results[i].id, b.name) {
          first = i
          break
        }
      }
      at = Int32::min(at, first)
      taken += 1
    }
  }
  if count != going.length() + taken {
    refuse(
      "\{sc.name} builds \{count} bodies on its own instead of \{going.length() + taken}",
    )
  }
  for was in model.own_bodies() {
    guard going.contains(was.name) else { continue }
    guard built.get(was.name) is Some(now) else {
      refuse("\{sc.name} does not build body \{was.name} on its own")
    }
    if was.not_final
      .iter()
      .find_first(why => {
        !now.not_final.contains(why) &&
        // The app can't do such a step either.
        !why.has_suffix("what it was picked on is not found any more.")
      })
      is Some(why) {
      refuse(yet("extracting body \{was.name}, which isn't final (\{why})"))
    }
    if !matches(
        Form::of(was.shape.brep, was.shape.mesh),
        Form::of(now.shape.brep, now.shape.mesh),
      ) {
      let why = match results.iter().find_first(f => f.id == was.feature) {
        Some(f) if sc.pulled.contains(f.id) =>
          "\{f.name} builds it from outside \{sc.name}"
        _ => "something outside \{sc.name} changes it"
      }
      refuse("body \{was.name} comes out differently on its own: \{why}")
    }
  }
  let tree = read(model)
  let names = (which : (UInt64) -> Bool, of : Set[UInt64]) => {
    of.iter().filter(which).map(c => tree.name(c)).join(", ")
  }
  let elsewhere = (c : UInt64) => {
    tree
    .occurrences()
    .any(o => id_at(o, "component") == c && !sc.inner.contains(id_at(o, "id")))
  }
  let (both, only) = (
    names(elsewhere, sc.along),
    names(c => !elsewhere(c), sc.along),
  )
  if only != "" {
    // A part placed nowhere is given a place when the design is read.
    refuse(yet("extracting a component with a linked part placed only in it"))
  }
  if both != "" {
    said.push(
      "linked parts placed inside \{sc.name} and elsewhere go into \{stem} as links of their own and stay here: \{both}",
    )
  }
  if !sc.stay.is_empty() {
    said.push(
      "linked parts defined in \{sc.name} and placed outside it stay in this design, moved up out of it: \{names(_ => true, sc.stay)}",
    )
  }
  (made, at)
}

///|
/// Whether a feature names a body in what it works on.
fn reads_body(model : @build.Model, feature : UInt64, body : String) -> Bool {
  fn names(value : Json) -> Bool {
    match value {
      String(text) => text == body
      Array(items) => items.any(names)
      Object(fields) => fields.values().any(names)
      _ => false
    }
  }

  let list = objects(model.design.root() catch { _ => return true }, "features")
  list.any(f => {
    id_at(f, "id") == feature &&
    f
    .iter()
    .any(field => {
      !["name", "body_names", "type"].contains(field.0) && names(field.1)
    })
  })
}

///|
fn objects_or_texts(fields : Map[String, Json], name : String) -> Array[String] {
  match fields.get(name) {
    Some(Array(items)) =>
      items.map(item => if item is String(text) { text } else { "" })
    _ => []
  }
}

///|
/// Whether the bodies a feature built have its stored names, one for one: as stored, or with a
/// number after it.
fn named_by(stored : Array[String], built : Array[String]) -> Bool {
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
/// Take the parameters out that nothing in the design uses any more, directly or through others.
fn prune(design : @design.Design) -> Unit raise @design.DesignError {
  let gone = Set([])
  for ;; {
    let unused = design
      .parameters()
      .filter(p => {
        p.source is User &&
        (design.parameter_users(p.name) catch { _ => [""] }).is_empty()
      })
    if unused.is_empty() {
      break
    }
    for p in unused {
      design.remove_parameter(p.name)
      gone.insert(p.name)
    }
  }
  if !gone.is_empty() {
    let root = design.root()
    keep_entries(root, "param_comments", name => !gone.contains(name))
    keep_items(root, "favorites", name => {
      !(name is String(name) && gone.contains(name))
    })
    design.take_root(root)
  }
}

///|
/// A linked file's path as a design saved as `design` names it: from that one's folder on, when
/// both are whole paths or neither is.
fn path_beside(design : String, file : String) -> String {
  if design == "" ||
    file == "" ||
    design.has_prefix("/") != file.has_prefix("/") {
    return file
  }
  let parts = (path : String) => {
    path.split("/").map(p => p.to_owned()).to_array()
  }
  let (from, to) = (parts(design), parts(file))
  let mut same = 0
  while same < from.length() - 1 &&
        same < to.length() - 1 &&
        from[same] == to[same] {
    same += 1
  }
  let up = Array::make(from.length() - 1 - same, "..")
  [..up, ..to[same:]].join("/")
}

///|
/// What a body is compared by: its measure, and its box and counts where it has none.
priv struct Form {
  measure : @tess.Measures?
  min : @values.Vec3
  max : @values.Vec3
  counts : (Int32, Int32, Int32)
  /// The area of a mesh.
  skin : Double
}

///|
fn Form::of(brep : @brep.Brep?, mesh : @build.Mesh?) -> Form? {
  if mesh is Some(mesh) {
    let mesh = mesh.body()
    let (min, max) = mesh.bounds()
    return Some({
      measure: None,
      min,
      max,
      counts: (mesh.triangles.length(), mesh.points.length(), -1),
      skin: mesh.area(),
    })
  }
  guard brep is Some(brep) && brep.vertices is [first, ..] else { return None }
  let mut min = first.point
  let mut max = first.point
  for v in brep.vertices {
    let p = v.point
    min = {
      x: Double::min(min.x, p.x),
      y: Double::min(min.y, p.y),
      z: Double::min(min.z, p.z),
    }
    max = {
      x: Double::max(max.x, p.x),
      y: Double::max(max.y, p.y),
      z: Double::max(max.z, p.z),
    }
  }
  let measure = Some(@tess.measure(brep)) catch { _ => None }
  if measure is Some(m) {
    min = m.min
    max = m.max
  }
  Some({
    measure,
    min,
    max,
    counts: (brep.faces.length(), brep.edges.length(), brep.vertices.length()),
    skin: 0.0,
  })
}

///|
fn span(v : @values.Vec3) -> Double {
  (v.x * v.x + v.y * v.y + v.z * v.z).sqrt()
}

///|
/// Whether two bodies are the same.
fn matches(a : Form?, b : Form?) -> Bool {
  guard a is Some(a) && b is Some(b) else { return false }
  let tolerance = 1.0e-4 * (1.0 + span(a.max - a.min))
  let near = (x : Double, y : Double) => {
    (x - y).abs() <= 1.0e-4 * (1.0 + x.abs())
  }
  span(a.min - b.min) <= tolerance &&
  span(a.max - b.max) <= tolerance &&
  (match (a.measure, b.measure) {
    (Some(m), Some(n)) =>
      near(m.volume, n.volume) &&
      near(m.area, n.area) &&
      span(m.centre - n.centre) <= tolerance
    (None, None) => a.counts == b.counts && near(a.skin, b.skin)
    _ => false
  })
}

///|
/// The first body of `was` that `now` has no equal for, or how many more `now` has. Bodies of one
/// name are compared with each other first.
fn unmatched(
  was : Array[(String, Form?)],
  now : Array[(String, Form?)],
) -> String? {
  let left = now.copy()
  let rest = []
  for x in was {
    match left.search_by(y => y.0 == x.0 && matches(x.1, y.1)) {
      Some(i) => left.remove(i) |> ignore
      None => rest.push(x)
    }
  }
  for x in rest {
    match left.search_by(y => matches(x.1, y.1)) {
      Some(i) => left.remove(i) |> ignore
      None => return Some("body \{x.0}")
    }
  }
  if left.is_empty() {
    None
  } else {
    Some("\{left.length()} more pieces of bodies")
  }
}

///|
/// The bodies a design shows, each where it stands.
fn world(model : @build.Model) -> Array[(String, Form?)] {
  model.bodies().map(b => (b.name, Form::of(b.brep, b.mesh)))
}

///|
/// The bodies the link of a component brings in.
fn linked_forms(
  model : @build.Model,
  feature : UInt64,
) -> Array[(String, Form?)] {
  model
  .own_bodies()
  .iter()
  .filter(b => b.feature == feature)
  .map(b => (b.name, Form::of(b.shape.brep, b.shape.mesh)))
  .to_array()
}

///|
/// The design before a component's history leaves it.
priv struct Before {
  world : Array[(String, Form?)]
  places : Map[UInt64, @joints.Mat]
  worked : Map[UInt64, Bool]
  left_out : Map[UInt64, Array[String]]
  /// The joints that didn't solve.
  joints : Set[String]
  /// The component's bodies.
  bodies : Array[@build.Body]
}

///|
fn joint_errors(model : @build.Model) -> Array[@joints.Report] {
  let solved = model.solve_joints() catch { _ => None }
  match solved {
    Some(placed) => [..placed.solution.errors, ..placed.solution.conflicts]
    None => []
  }
}

///|
fn Before::take(
  model : @build.Model,
  tree : Tree,
  sc : Scope,
) -> Before raise @timeline.Refused {
  let (worked, left_out) = @timeline.standing(model)
  let places = Map([])
  for o in tree.occurrences() {
    places[id_at(o, "id")] = place_of(o)
  }
  {
    world: world(model),
    places,
    worked,
    left_out,
    joints: Set::from_iter(joint_errors(model).iter().map(e => e.name)),
    bodies: model
    .own_bodies()
    .iter()
    .filter(b => sc.subtree.contains(b.component))
    .to_array(),
  }
}

///|
/// Refuse a change by which a feature fails or a body looks different; then let the joints place
/// the parts, and say which they moved.
fn Before::check(
  self : Before,
  model : @build.Model,
  name : String,
) -> Array[String] raise {
  let (broken, unknown) = @timeline.newly_broken(
    self.worked,
    self.left_out,
    model,
  )
  if !broken.is_empty() {
    let list = broken.iter().take(5).map(b => b.name).join(", ")
    let verb = if broken.length() == 1 { "depends" } else { "depend" }
    refuse("\{list} \{verb} on the history of \{name}")
  }
  if unknown.get(0) is Some(why) {
    refuse(why)
  }
  if unmatched(self.world, world(model)) is Some(what) {
    refuse("\{what} would look different without the history of \{name}")
  }
  let errors = joint_errors(model)
  let moved = []
  for o in read(model).occurrences() {
    if self.places.get(id_at(o, "id")) is Some(was) {
      let (by, turn) = apart(was, place_of(o))
      if by > 1.0e-9 || turn > 1.0e-7 {
        moved.push(text_at(o, "name"))
      }
    }
  }
  let said = []
  if !moved.is_empty() {
    said.push(
      "the joints now place \{moved.join(", ")}: nothing in their chain is grounded",
    )
  }
  for e in errors {
    if !self.joints.contains(e.name) {
      said.push("joint \{e.name}: \{e.why}")
    }
  }
  said
}

///|
/// Everything a design has on record for its bodies by their names.
fn set_on_bodies(root : Map[String, Json]) -> Map[String, Json] {
  let out = Map([])
  for
    name in [
      "materials", "file_materials", "appearances", "collision_shapes", "edgeless_bodies",
      "triangle_edge_bodies", "massless_bodies", "print_faces", "plastic", "browser_groups",
      "browser_order", "configs",
    ] {
    if root.get(name) is Some(value) {
      out[name] = value
    }
  }
  out
}

///|
fn put_back(root : Map[String, Json], had : Map[String, Json]) -> Unit {
  for name, value in had {
    root[name] = value
  }
}

///|
/// Take the history of `sc` out of the design: its features, subcomponents, their placements and
/// the joints among them. The component itself and its own placements stay.
fn clear_history(model : @build.Model, sc : Scope) -> Unit raise {
  let owners = owners(model)
  // An import made in the component or pulled in owns the components it brought: they stay.
  edit(model, tree => {
    for f in tree.features() {
      if sc.inside.contains(id_at(f, "id")) &&
        (id_at(f, "component") == sc.comp || sc.pulled.contains(id_at(f, "id"))) {
        f.remove("made_component")
      }
    }
  })
  let doomed = read(model)
    .features()
    .map(f => id_at(f, "id"))
    .filter(id => sc.inside.contains(id))
  // Names the bodies got by themselves are kept from later ones too.
  let made = Map([])
  for i, f in model.features() {
    if sc.inside.contains(f.id) {
      made[f.id] = sc.states[i]
        .iter()
        .filter(b => b.feature == f.id)
        .map(b => b.name)
        .to_array()
    }
  }
  model.design.keep_body_names(made)
  // Bodies of the same names take the place of these: what is set on them stays.
  let set_on = set_on_bodies(model.design.root())
  let gone : Set[UInt64] = Set([])
  for id in doomed {
    if !gone.contains(id) {
      for id in model.design.delete_feature(id, with_component=true) {
        gone.insert(id)
      }
    }
  }
  let tree : Tree = { root: model.design.root(), }
  let root = tree.root
  put_back(root, set_on)
  // A linked part inside goes as a whole, with what is set on its bodies.
  let linked = Set([])
  for c in sc.subtree {
    if c != sc.comp && tree.link(c) is Some(link) {
      linked.insert(id_at(link, "feature"))
    }
  }
  tree.forget_bodies(
    Set::from_iter(
      model
      .own_bodies()
      .iter()
      .filter(b => linked.contains(b.feature))
      .map(b => b.name),
    ),
  )
  let children = Set([])
  for c in sc.subtree {
    if c != sc.comp {
      children.insert(c)
    }
  }
  tree.keep_component_looks(owners, children)
  let assembly = fields_of(root, "assembly")
  let on_inner = (item : Json) => @design.names_one(item, sc.inner)
  let joints = objects(assembly, "joints")
    .filter(j => {
      let (a, b) = sides(j)
      on_inner(a) || on_inner(b)
    })
    .map(j => id_at(j, "id"))
  if !joints.is_empty() {
    let a_joint = (item : Json, field : String) => {
      item is Object(item) && joints.contains(id_at(item, field))
    }
    keep_items(assembly, "joints", j => !a_joint(j, "id"))
    keep_items(assembly, "links", l => !a_joint(l, "a") && !a_joint(l, "b"))
    keep_items(assembly, "studies", s => {
      !(s is Object(s) &&
      objects(s, "keys").any(k => joints.contains(id_at(k, "joint"))))
    })
    for g in objects(root, "timeline_groups") {
      keep_items(g, "joints", id => {
        !(whole(Some(id)) is Some(id) && joints.contains(id))
      })
    }
  }
  keep_items(assembly, "origins", o => !on_inner(o))
  keep_items(assembly, "rigid_groups", g => {
    !(g is Object(g) && sc.subtree.contains(id_at(g, "component")))
  })
  let up = tree.component(sc.comp).map_or(0UL, c => id_at(c, "parent"))
  for c in tree.components() {
    if sc.stay.contains(id_at(c, "id")) {
      c["parent"] = id_json(up)
    }
  }
  if !children.is_empty() {
    tree.remove_components(children, children)
  }
  if !sc.inner.is_empty() {
    @design.remove_occurrences(tree.root, sc.inner) |> ignore
  }
  let own_key = sc.comp.to_string()
  keep_entries(root, "gears", key => key != own_key)
  keep_entries(root, "body_offsets", body => !sc.bodies.contains(body))
  keep_entries(root, "body_components", body => !sc.bodies.contains(body))
  keep_items(root, "canvases", c => {
    !(c is Object(c) && sc.subtree.contains(id_at(c, "component")))
  })
  keep_items(root, "browser_groups", g => {
    guard g is Object(g) else { return true }
    let c = id_at(g, "component")
    !children.contains(c) && (c != sc.comp || text_at(g, "folder") == "bodies")
  })
  keep_entries(root, "browser_order", key => {
    guard key.find("/") is Some(at) && number(key[:at].to_owned()) is Some(c) else {
      return true
    }
    !children.contains(c) && (c != sc.comp || key[at:].to_owned() == "/bodies")
  })
  model.design.take_root(root)
}

///|
/// What a face or an edge is told by: its kind, and its corners in the component.
fn marks(brep : @brep.Brep) -> (Array[Mark], Array[Mark]) {
  let point = (i : Int32) => brep.vertices[i].point
  let faces = brep.faces.map(f => {
    let corners = []
    let mut edges = 0
    for l in f.loops {
      guard l is Edges(edges=uses) else { continue }
      for use_ in uses {
        let (a, b) = brep.edges[use_.edge].vertices
        corners.push(point(a))
        corners.push(point(b))
        edges += 1
      }
    }
    {
      kind: "\{surface_kind(f.surface)} \{f.loops.length()} \{edges}",
      corners,
    }
  })
  let edges = brep.edges.map(e => {
    let kind = match e.curve {
      Line(..) => "line"
      Circle(radius~, ..) => "circle \{(radius * 1.0e4).round()}"
      _ => "curve"
    }
    { kind, corners: [point(e.vertices.0), point(e.vertices.1)], }
  })
  (faces, edges)
}

///|
priv struct Mark {
  kind : String
  corners : Array[@values.Vec3]
}

///|
fn surface_kind(s : @brep.Surface) -> String {
  match s {
    Plane(..) | PlaneThrough(..) => "plane"
    Cylinder(..) => "cylinder"
    Cone(..) => "cone"
    Sphere(..) | BallPatch(..) => "sphere"
    Torus(..) => "torus"
    _ => "other"
  }
}

///|
/// Whether two marks have the same corners, in any order.
fn Mark::is_at(self : Mark, other : Mark, tolerance : Double) -> Bool {
  let among = (a : Array[@values.Vec3], b : Array[@values.Vec3]) => {
    a.all(p => b.any(q => span(p - q) <= tolerance))
  }
  self.kind == other.kind &&
  among(self.corners, other.corners) &&
  among(other.corners, self.corners)
}

///|
/// The names of `now` for those of `was`, by where faces or edges are. One that is found twice or
/// not at all is left out.
fn same_places(
  was : (Array[String], Array[Mark]),
  now : (Array[String], Array[Mark]),
  tolerance : Double,
  out : Map[String, String],
) -> Unit {
  for i, name in was.0 {
    guard name != "" && was.1.get(i) is Some(mark) else { continue }
    let same = now.1.get(i) is Some(other) && mark.is_at(other, tolerance)
    let at = []
    for k, other in now.1 {
      if mark.is_at(other, tolerance) {
        at.push(k)
      }
    }
    let k = match at {
      [k] => k
      _ if same && was.1.length() == now.1.length() => i
      _ => continue
    }
    if now.0.get(k) is Some(new) && new != "" {
      out[name] = new
    }
  }
}

///|
/// Joints on the component name faces and edges of features that are gone: give them the names of
/// the same faces and edges of the link's bodies.
fn rename_faces(
  model : @build.Model,
  was : Array[@build.Body],
  feature : UInt64,
) -> Unit raise {
  let left = model
    .own_bodies()
    .iter()
    .filter(b => b.feature == feature)
    .to_array()
  let names : Map[String, String] = Map([])
  for old in was {
    guard old.shape.brep is Some(from) else { continue }
    let form = Form::of(old.shape.brep, old.shape.mesh)
    let fits = (b : @build.Body) => {
      matches(form, Form::of(b.shape.brep, b.shape.mesh))
    }
    let found = match left.search_by(b => b.name == old.name && fits(b)) {
      Some(i) => Some(i)
      None => left.search_by(fits)
    }
    guard found is Some(i) else { continue }
    let new = left.remove(i)
    guard new.shape.brep is Some(to) && form is Some(m) else { continue }
    let tolerance = 1.0e-4 * (1.0 + span(m.max - m.min))
    let ((faces, edges), (new_faces, new_edges)) = (marks(from), marks(to))
    same_places(
      (old.shape.faces.map(f => f.name), faces),
      (new.shape.faces.map(f => f.name), new_faces),
      tolerance,
      names,
    )
    same_places(
      (old.edge_names(), edges),
      (new.edge_names(), new_edges),
      tolerance,
      names,
    )
  }
  let root = model.design.root()
  guard root.get("assembly") is Some(assembly) && !names.is_empty() else {
    return
  }
  fn renamed(value : Json) -> Json {
    match value {
      String(text) =>
        match names.get(text) {
          Some(name) => Json::string(name)
          None => value
        }
      Array(items) => Json::array(items.map(renamed))
      Object(fields) => {
        let out = Map([])
        for name, value in fields {
          out[name] = renamed(value)
        }
        Json::object(out)
      }
      _ => value
    }
  }

  root["assembly"] = renamed(assembly)
  model.design.take_root(root)
  model.update()
}

///|
/// The names of the link's bodies, and those of them the design had or gets, in order of the
/// alphabet. A linked part placed here too has its bodies already: the link's get free names.
fn link_names(
  model : @build.Model,
  sc : Scope,
  taken : Taken,
) -> (Array[String], Array[String]) {
  let solids = taken.bodies.map(b => b.name)
  let names = sc.bodies.copy()
  let shared = taken.bodies.map(b => sc.along.contains(b.component))
  if shared.contains(true) {
    let preferred = Set::from_iter(solids.iter())
    let used = Set::from_iter(model.own_bodies().iter().map(b => b.name))
    for i, name in solids {
      if !shared[i] {
        used.insert(name)
      }
    }
    for i, name in solids {
      if !shared[i] {
        continue
      }
      let mut free = name
      if used.contains(name) {
        let base = unnumbered(name)
        let mut n = 2
        free = "\{base} (\{n})"
        while preferred.contains(free) || used.contains(free) {
          n += 1
          free = "\{base} (\{n})"
        }
      }
      used.insert(free)
      solids[i] = free
      names.insert(free)
    }
  }
  let names = names.to_array()
  names.sort_by((a, b) => a[:].lexical_compare(b[:]))
  (solids, names)
}

///|
/// A name without the number that told it from another, as in `Pin (2)`.
fn unnumbered(name : String) -> String {
  guard name.strip_suffix(")") is Some(rest) && rest.rev_find(" (") is Some(at) else {
    return name
  }
  let digits = rest[at + 2:]
  if at > 0 && !digits.is_empty() && digits.iter().all(c => c is ('0'..<='9')) {
    rest[:at].to_owned()
  } else {
    name
  }
}

///|
/// The names of the bodies a feature made, by place; empty for one that a later feature used up.
fn still_there(model : @build.Model, feature : UInt64) -> Array[String] {
  let now = model.marker()
  let mut names = []
  for i, f in model.features() {
    if f.id == feature {
      model.set_marker(i + 1)
      names = model
        .own_bodies()
        .iter()
        .filter(b => b.feature == feature)
        .map(b => b.name)
        .to_array()
    }
  }
  model.set_marker(now)
  names.map(name => {
    if model
      .own_bodies()
      .iter()
      .any(b => b.name == name && b.feature == feature) {
      name
    } else {
      ""
    }
  })
}

///|
/// Write down the names of the bodies there are now: a step whose body has left makes one of its
/// own.
fn pin_names(model : @build.Model) -> Unit raise {
  // A frame member's body has the name of its profile.
  let members = Set([])
  for f in objects(model.design.root(), "features") {
    if text_at(f, "type") == "frame_member" {
      members.insert(id_at(f, "id"))
    }
  }
  let names = Map([])
  for f in model.features() {
    if f.outcome is Made && !members.contains(f.id) {
      let made = f.after.filter(b => b.feature == f.id).map(b => b.name)
      if !made.is_empty() {
        names[f.id] = made
      }
    }
  }
  model.design.keep_body_names(names)
  model.update()
}

///|
/// What about a component would be written otherwise than SolidCraft writes it.
fn unsure(model : @build.Model, sc : Scope) -> String? {
  if model.design.format != CURRENT_FORMAT {
    return Some(
      "extracting from a design saved by an older version (open it in SolidCraft and save it there first)",
    )
  }
  for b in model.own_bodies() {
    if (sc.bodies.contains(b.name) || sc.subtree.contains(b.component)) &&
      b.shape.faces.iter().find_first(f => is_numbered(f.name)) is Some(f) {
      return Some(
        "extracting body \{b.name}, whose faces are told apart by numbers only (\{f.name})",
      )
    }
  }
  None
}

///|
/// The format that SolidCraft 0.70.0 writes.
const CURRENT_FORMAT : UInt32 = 99

///|
/// Make a component a design of its own, to be saved as `path`, and a link to it here: its
/// features, subcomponents and the joints among them leave this design, its placements and the
/// joints on it stay. The caller writes the file.
pub fn extract(
  model : @build.Model,
  component : UInt64,
  path : String,
) -> Extracted raise @timeline.Refused {
  let tree = read(model)
  let sc = scope(model, tree, component)
  if path.trim().is_empty() || path.length() >= 4096 {
    refuse("`path` is required")
  }
  let lower = path.to_lower()
  if ![".sc", ".scprt", ".scasm"].any(end => lower.has_suffix(end)) {
    refuse("the new design must be a design file: .sc, .scprt or .scasm")
  }
  for _, link in fields_of(tree.root, "links") {
    if link is Object(link) && text_at(link, "path") == path {
      refuse(
        "\{path} is a file this design links (\{path}): choose another file",
      )
    }
  }
  if unsure(model, sc) is Some(what) {
    refuse(yet(what))
  }
  let stem = match stem(last_name(path)) {
    "" => sc.name
    stem => stem
  }
  let notices = []
  let (part, last) = part_design(model, sc, stem, path, notices)
  pin_names(part) catch {
    e => refuse(@timeline.said(e))
  }
  let bytes = part.save() catch { e => refuse(reason(e)) }
  let taken = take(bytes, last_name(path), structure=false, joints=false)
  let digest = content_mark(bytes, last_name(path))
  let mut at = 0
  for i, f in model.features() {
    if i < last && !sc.inside.contains(f.id) {
      at += 1
    }
  }
  let (solids, names) = link_names(model, sc, taken)
  @timeline.changing(model, () => {
    let before = Before::take(model, tree, sc)
    clear_history(model, sc)
    let fields = taken.records(last_name(path))
    fields["component"] = id_json(component)
    fields["body_names"] = Json::array(solids.map(n => Json::string(n)))
    let feature = model.design.add_feature({
      kind: "import",
      title: stem,
      fields,
      inputs: 0,
      bodies: 0,
    })
    model.design.rename_feature(feature, stem)
    let history = model.design.history()
    if history.order.length() > at + 1 {
      history.reorder(feature, Position(at)) |> ignore
      model.design.take_history(history)
    }
    let own = Tree::{ root: model.design.root(), }
    made_in(own.root, "links")[component.to_string()] = {
      "path": Json::string(path),
      "feature": id_json(feature),
      "source_names": Json::array(taken.names.map(n => Json::string(n))),
      "file_sha256": Json::string(digest),
    }
    model.design.take_root(own.root)
    model.update()
    model.set_marker(model.features().length())
    made_by(model, feature) |> ignore
    let bodies = still_there(model, feature)
    edit(model, tree => tree.inherit_looks(component, bodies, taken))
    rename_faces(model, before.bodies, feature)
    pin_names(model)
    let warnings = taken.said.copy()
    warnings.append(before.check(model, sc.name))
    {
      component,
      feature,
      bytes,
      bodies: names,
      notices,
      warnings,
      copies: copies(model, component),
    }
  })
}

///|
/// Why a linked component can't be what another one is compared with: its link keeps its design's
/// components.
fn Tree::kept_refusal(self : Tree, linked : UInt64) -> String? {
  if pairs(self.kept(linked), "occurrences").is_empty() {
    return None
  }
  let name = self.name(linked)
  Some(
    "\{name} keeps its linked design's components (a linked subassembly). Replace with Link and Find Identical Copies compare a component body for body with a link that holds its design in one component: use component.link_mode with `structure: false` on \{name} first, and `structure: true` again afterwards",
  )
}

///|
/// The components, not linked themselves, whose own history builds the same bodies as the linked
/// component does.
pub fn copies(
  model : @build.Model,
  linked : UInt64,
) -> Array[UInt64] raise @timeline.Refused {
  let tree = read(model)
  guard tree.link(linked) is Some(link) else {
    refuse("that component is not linked to a design")
  }
  if tree.kept_refusal(linked) is Some(why) {
    refuse(why)
  }
  let reference = linked_forms(model, id_at(link, "feature"))
  let volume = (bodies : Array[(String, Form?)]) => {
    bodies.fold(init=0.0, (sum, b) => {
      match b.1 {
        Some({ measure: Some(m), .. }) => sum + m.volume
        _ => sum
      }
    })
  }
  let expected = volume(reference)
  let out = []
  if reference.is_empty() {
    return out
  }
  for c in tree.components() {
    let id = id_at(c, "id")
    if id == linked ||
      tree.link(id) is Some(_) ||
      fields_of(tree.root, "parts").contains(id.to_string()) ||
      tree.within(linked, id) ||
      tree.within(id, linked) {
      continue
    }
    let inside = tree.tree_of(id)
    let owned = model
      .own_bodies()
      .iter()
      .filter(b => inside.contains(b.component))
      .map(b => (b.name, Form::of(b.shape.brep, b.shape.mesh)))
      .to_array()
    if owned.length() != reference.length() ||
      (volume(owned) - expected).abs() > 1.0e-4 * (1.0 + expected.abs()) {
      continue
    }
    let (part, _) = part_design(
      model,
      scope(model, tree, id),
      text_at(c, "name"),
      "",
      [],
    ) catch {
      _ => continue
    }
    if unmatched(reference, world(part)) is None {
      out.push(id)
    }
  }
  out
}

///|
/// Place the linked component `linked` where each of `components` is, which lose their history and
/// go. One that doesn't build the same bodies as the link refuses the whole.
pub fn replace_with_link(
  model : @build.Model,
  components : Array[UInt64],
  linked : UInt64,
) -> Replaced raise @timeline.Refused {
  if components.is_empty() {
    refuse("`component` or `components` is required")
  }
  let tree = read(model)
  tree.need_component(linked)
  guard tree.link(linked) is Some(link) else {
    refuse("the replacement is not linked to a design")
  }
  let shown = tree.name(linked)
  if tree.kept_refusal(linked) is Some(why) {
    refuse(why)
  }
  let feature = id_at(link, "feature")
  let warnings = []
  let replaced = []
  @timeline.changing(model, () => {
    for i, target in components {
      if i > 0 && components[i - 1] == target {
        continue
      }
      let tree = read(model)
      if target == linked ||
        tree.within(linked, target) ||
        tree.within(target, linked) {
        refuse("\{shown} can't replace itself")
      }
      let sc = scope(model, tree, target, replacing=true)
      let (part, _) = part_design(model, sc, sc.name, "", [])
      if unmatched(linked_forms(model, feature), world(part)) is Some(_) {
        refuse("\{sc.name} is not the same as \{shown}")
      }
      let before = Before::take(model, tree, sc)
      clear_history(model, sc)
      let own = Tree::{ root: model.design.root(), }
      let occurrences = own.occurrences()
      let mut k = occurrences
        .iter()
        .filter(o => id_at(o, "component") == linked)
        .count()
      let taken = Set::from_iter(
        occurrences
        .iter()
        .filter(o => id_at(o, "component") != target)
        .map(o => text_at(o, "name")),
      )
      for o in occurrences {
        if id_at(o, "component") != target {
          continue
        }
        k += 1
        let mut n = k
        if taken.contains("\{shown}:\{n}") {
          n = 1
          while taken.contains("\{shown}:\{n}") {
            n += 1
          }
        }
        taken.insert("\{shown}:\{n}")
        o["component"] = id_json(linked)
        o["name"] = Json::string("\{shown}:\{n}")
      }
      own.remove_components(Set([target]), Set([target]))
      own.forget_bodies(sc.bodies)
      keep_items(own.root, "browser_groups", g => {
        !(g is Object(g) && id_at(g, "component") == target)
      })
      keep_entries(own.root, "browser_order", key => {
        !key.has_prefix("\{target}/")
      })
      model.design.take_root(own.root)
      model.update()
      model.set_marker(model.features().length())
      rename_faces(model, before.bodies, feature)
      pin_names(model)
      warnings.append(before.check(model, sc.name))
      replaced.push(sc.name)
    }
    { component: linked, replaced, warnings, }
  })
}

///|
/// Take out what was set on bodies by their names, which other bodies may be given later.
fn Tree::forget_bodies(self : Tree, gone : Set[String]) -> Unit {
  let stays = (body : String) => !gone.contains(body)
  let other = (body : Json) => !(body is String(body) && gone.contains(body))
  for
    name in [
      "body_offsets", "materials", "file_materials", "collision_shapes", "print_faces",
    ] {
    keep_entries(self.root, name, stays)
  }
  for name in ["edgeless_bodies", "triangle_edge_bodies", "massless_bodies"] {
    keep_items(self.root, name, other)
  }
  if self.root.get("appearances") is Some(Object(looks)) {
    keep_entries(looks, "bodies", stays)
    keep_items(looks, "faces", f => {
      !(f is Object(f) && gone.contains(text_at(f, "body")))
    })
  }
  if self.root.get("plastic") is Some(Object(plastic)) {
    keep_entries(plastic, "assigned", stays)
  }
  self.forget_columns(c => {
    ["material", "appearance"].any(kind => {
      c.get(kind) is Some(String(body)) && gone.contains(body)
    })
  })
  for g in objects(self.root, "browser_groups") {
    if text_at(g, "folder") == "bodies" {
      keep_items(g, "items", other)
    }
  }
  if self.root.get("browser_order") is Some(Object(order)) {
    for key in order.keys().to_array() {
      if key.has_suffix("/bodies") {
        keep_items(order, key, other)
      }
    }
  }
}

///|
/// Why a component can't be extracted, as a sentence, for a menu; `None` when it can. A component
/// that doesn't build the same on its own is only found by `extract`.
pub fn extract_refusal(model : @build.Model, component : UInt64) -> String? {
  try {
    let sc = scope(model, read(model), component)
    match unsure(model, sc) {
      Some(what) => {
        let why = yet(what)
        Some(why[:1].to_owned().to_upper() + why[1:].to_owned())
      }
      None => None
    }
  } catch {
    Refused(why) => Some(why[:1].to_owned().to_upper() + why[1:].to_owned())
  }
}
