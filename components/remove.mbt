// Components and placements taken out of a design, with every record that refers to them. Ported
// from `crates/doc/src/component_removal.rs`, `delete_components` of
// `crates/engine/src/cmd/component.rs` and the columns' removal of
// `crates/doc/src/config_styles.rs`.

///|
/// The components inside `root`, with it.
fn Tree::tree_of(self : Tree, root : UInt64) -> Set[UInt64] {
  let children : Map[UInt64, Array[UInt64]] = Map([])
  for c in self.components() {
    children.get_or_init(id_at(c, "parent"), () => []).push(id_at(c, "id"))
  }
  let inside = Set([])
  let todo = [root]
  while todo.pop() is Some(id) {
    if !inside.contains(id) {
      inside.insert(id)
      todo.append(children.get(id).unwrap_or([]))
    }
  }
  inside
}

///|
/// Take out of `tree`, the trees under `roots`, the components that one outside it still places,
/// with what is in those.
fn Tree::leave_shared(
  self : Tree,
  roots : Set[UInt64],
  tree : Set[UInt64],
) -> Unit {
  let occurrences = self.occurrences()
  for ;; {
    let kept = occurrences
      .iter()
      .filter(o => {
        let id = id_at(o, "component")
        !roots.contains(id) &&
        tree.contains(id) &&
        !tree.contains(id_at(o, "parent"))
      })
      .map(o => id_at(o, "component"))
      .collect()
    if kept.is_empty() {
      break
    }
    for id in kept {
      for inner in self.tree_of(id) {
        tree.remove(inner)
      }
    }
  }
}

///|
/// The placements that go with the components `gone`.
fn Tree::placements_of(self : Tree, gone : Set[UInt64]) -> Set[UInt64] {
  let out = Set([])
  for o in self.occurrences() {
    if gone.contains(id_at(o, "component")) || gone.contains(id_at(o, "parent")) {
      out.insert(id_at(o, "id"))
    }
  }
  out
}

///|
/// The components that go with `root`: those in it that no other places, and the linked designs
/// this leaves without a placement. Their topmost ones are given first.
fn Tree::going_with(self : Tree, root : UInt64) -> (Set[UInt64], Set[UInt64]) {
  let roots = Set([root])
  let gone = self.tree_of(root)
  self.leave_shared(roots, gone)
  let links = fields_of(self.root, "links")
  for ;; {
    let occurrences = self.placements_of(gone)
    let stay = Set([])
    let go = Set([])
    for o in self.occurrences() {
      (if occurrences.contains(id_at(o, "id")) { go } else { stay }).insert(
        id_at(o, "component"),
      )
    }
    let more = links
      .keys()
      .filter_map(number)
      .filter(id => !gone.contains(id) && go.contains(id) && !stay.contains(id))
      .collect()
    if more.is_empty() {
      return (roots, gone)
    }
    for id in more {
      roots.insert(id)
      for inner in self.tree_of(id) {
        gone.insert(inner)
      }
    }
    self.leave_shared(roots, gone)
  }
}

///|
/// Take the components out, with their placements and what the design has on record for them.
/// Their features are gone already.
fn Tree::remove_components(
  self : Tree,
  roots : Set[UInt64],
  gone : Set[UInt64],
) -> Unit {
  @design.remove_occurrences(self.root, self.placements_of(gone)) |> ignore
  let by_name = (name : String) => {
    if self.root.get(name) is Some(Object(map)) {
      map.retain((id, _) => !(number(id) is Some(id) && gone.contains(id)))
      if map.is_empty() {
        self.root.remove(name)
      }
    }
  }
  for map in ["parts", "gears", "links"] {
    by_name(map)
  }
  if self.root.get("appearances") is Some(Object(looks)) &&
    looks.get("components") is Some(Object(of)) {
    of.retain((id, _) => !(number(id) is Some(id) && gone.contains(id)))
    if of.is_empty() {
      looks.remove("components")
    }
  }
  if self.root.get("body_components") is Some(Object(of)) {
    of.retain((_, id) => !(whole(Some(id)) is Some(id) && gone.contains(id)))
    if of.is_empty() {
      self.root.remove("body_components")
    }
  }
  let on_gone = (item : Json) => {
    item is Object(item) &&
    whole(item.get("component")) is Some(id) &&
    gone.contains(id)
  }
  keep_items(self.root, "canvases", c => !on_gone(c))
  let planes = Set([])
  if self.root.get("annotations") is Some(Object(annotations)) {
    for plane in objects(annotations, "planes") {
      if on_gone(Json::object(plane)) {
        planes.insert(id_at(plane, "id"))
      }
    }
    keep_items(annotations, "planes", p => !on_gone(p))
  }
  keep_items(self.root, "notes", n => {
    !on_gone(n) &&
    !(n is Object(n) && whole(n.get("plane")) is Some(id) && planes.contains(id))
  })
  if self.root.get("assembly") is Some(Object(assembly)) {
    keep_items(assembly, "rigid_groups", g => !on_gone(g))
  }
  self.forget_columns(c => {
    whole(c.get("component_appearance")) is Some(id) && gone.contains(id)
  })
  // What stays but was made in one of them moves up to where that sat.
  for c in self.components() {
    if gone.contains(id_at(c, "id")) || !gone.contains(id_at(c, "parent")) {
      continue
    }
    let mut up = id_at(c, "parent")
    while gone.contains(up) && self.component(up) is Some(above) {
      let at_root = roots.contains(up)
      up = id_at(above, "parent")
      if at_root {
        break
      }
    }
    c["parent"] = id_json(up)
  }
  keep_items(self.root, "components", c => {
    !(c is Object(c) && gone.contains(id_at(c, "id")))
  })
}

///|
/// Take the folders of the timeline out that `held` something and are empty now.
fn Tree::remove_emptied_folders(self : Tree, held : Set[UInt64]) -> Unit {
  let gone = Set([])
  let is_empty = (f : Map[String, Json]) => {
    !(f.get("features") is Some(Array([_, ..]))) &&
    !(f.get("joints") is Some(Array([_, ..])))
  }
  for ;; {
    let folders = objects(self.root, "timeline_groups")
    let empty = folders.filter(f => {
      let id = id_at(f, "id")
      held.contains(id) &&
      is_empty(f) &&
      !folders.any(inner => whole(inner.get("parent")) == Some(id))
    })
    if empty.is_empty() {
      break
    }
    for f in empty {
      gone.insert(id_at(f, "id"))
      if whole(f.get("parent")) is Some(up) {
        held.insert(up)
      }
    }
    keep_items(self.root, "timeline_groups", f => {
      !(f is Object(f) && gone.contains(id_at(f, "id")))
    })
  }
  self.forget_columns(c => {
    whole(c.get("suppress_folder")) is Some(id) && gone.contains(id)
  })
}

///|
/// The folders that hold a feature or a joint.
fn Tree::held_folders(self : Tree) -> Set[UInt64] {
  let held = Set([])
  for f in objects(self.root, "timeline_groups") {
    if f.get("features") is Some(Array([_, ..])) ||
      f.get("joints") is Some(Array([_, ..])) {
      held.insert(id_at(f, "id"))
    }
  }
  held
}

///|
/// What was deleted.
pub struct Deleted {
  /// The placements, with the names they had.
  occurrences : Array[(UInt64, String)]
  joints : Array[UInt64]
  /// The joint origins, by name.
  origins : Array[String]
  components : Array[UInt64]
  features : Array[UInt64]
  /// The features that worked before and fail now.
  failing : Array[@timeline.Broken]
}

///|
/// Take out the bodies of `gone` that an imported file outside it brings: the file leaves them
/// out from now on. The other bodies in `gone` go with the features `doomed`.
fn Tree::leave_out_bodies(
  self : Tree,
  gone : Set[UInt64],
  doomed : Array[UInt64],
) -> Unit raise @timeline.Refused {
  let owners = fields_of(self.root, "body_components")
  let of_gone = (name : String) => {
    whole(owners.get(name)) is Some(id) && gone.contains(id)
  }
  let left_out = Set([])
  for f in self.features() {
    guard !doomed.contains(id_at(f, "id")) else { continue }
    guard f.get("body_names") is Some(Array(names)) else { continue }
    if !names.iter().any(name => name is String(name) && of_gone(name)) {
      continue
    }
    if text_at(f, "type") != "import" {
      refuse(
        "a body of \{text_at(f, "name")} is in this component: it can't be deleted here yet",
      )
    }
    let skip = ids(f.get("skip"))
    let more = []
    for k, name in names {
      let k = k.to_uint64()
      if name is String(name) && of_gone(name) && !skip.contains(k) {
        more.push(k)
        left_out.insert(name)
      }
    }
    f["skip"] = ids_json(sorted(Set::from_iter(skip.iter() + more.iter())))
    for _, link in fields_of(self.root, "links") {
      guard link is Object(link) && id_at(link, "feature") == id_at(f, "id") else {
        continue
      }
      let inherited = objects(link, "inherited")
      for k in more {
        if inherited.get(k.to_int()) is Some(took) {
          took["material"] = Json::string("")
          took.remove("material_fingerprint")
        }
      }
    }
  }
  owners.retain((name, _) => !of_gone(name))
  if owners.is_empty() {
    self.root.remove("body_components")
  }
  if !left_out.is_empty() {
    let forget = (root : Map[String, Json], name : String) => {
      if root.get(name) is Some(Object(of)) {
        of.retain((name, _) => !left_out.contains(name))
        if of.is_empty() {
          root.remove(name)
        }
      }
    }
    forget(self.root, "materials")
    if self.root.get("appearances") is Some(Object(looks)) {
      forget(looks, "bodies")
      keep_items(looks, "faces", face => {
        !(face is Object(face) && left_out.contains(text_at(face, "body")))
      })
    }
  }
}

///|
/// Take a component with those in it out of the design, with their placements and features; the
/// features that went are added to `features`. `model` is not built again.
fn delete_tree(
  model : @build.Model,
  id : UInt64,
  features : Array[UInt64],
) -> Set[UInt64] raise {
  if id == 0 {
    refuse("the design itself can't be deleted")
  }
  let tree = { root: model.design.root(), }
  tree.need_component(id)
  tree.free_component(id)
  let (roots, gone) = tree.going_with(id)
  let occurrences = tree.placements_of(gone)
  let held = tree.held_folders()
  let doomed = []
  for f in tree.features() {
    let kind = text_at(f, "type")
    if gone.contains(id_at(f, "component")) {
      doomed.push(id_at(f, "id"))
      continue
    }
    if kind == "body_transfer" &&
      (gone.contains(id_at(f, "from")) || gone.contains(id_at(f, "to"))) {
      refuse(
        "component supplies a recorded body transfer outside this subtree; remove that transfer history before deleting its source",
      )
    }
    // A pattern of components with nothing left to place goes too.
    let placed = ids(f.get("components"))
    if kind == "pattern" &&
      !placed.is_empty() &&
      placed.iter().all(c => gone.contains(c)) {
      doomed.push(id_at(f, "id"))
    }
  }
  let materials = tree.linked_materials()
  if tree.root.contains("body_components") {
    tree.leave_out_bodies(gone, doomed)
    model.design.take_root(tree.root)
  }
  model.delete_steps(doomed, features)
  let tree = { root: model.design.root(), }
  // One that places other components too keeps placing those.
  for f in tree.features() {
    if text_at(f, "type") == "pattern" &&
      ids(f.get("components")).iter().any(c => gone.contains(c)) {
      thin(f, "components", gone)
      thin(f, "occurrences", occurrences)
      thin(f, "seeds", occurrences)
    }
  }
  tree.remove_components(roots, gone)
  tree.drop_materials(materials)
  tree.remove_emptied_folders(held)
  model.design.take_root(tree.root)
  gone
}

///|
/// Delete a component with those in it, their placements and features, and the joints and other
/// records on them. A part that a component outside it still places stays; a linked design goes
/// with its last placement.
pub fn delete(
  model : @build.Model,
  id : UInt64,
) -> Deleted raise @timeline.Refused {
  delete_placed(model, [], components=[id])
}
