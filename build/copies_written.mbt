// The copies that patterns of components place, in the design's file. A design is shown with
// them where it was saved; a change of it puts them where the patterns say and writes them down
// (`reconcile_component_patterns_if_changed` of `crates/engine/src/lib.rs`).

///|
/// Where the copies of components stand while the design is worked out.
priv enum Placing {
  /// Where the file has them.
  AsSaved
  /// Where their patterns put them.
  ByPatterns
}

///|
/// The occurrences that joints and rigid groups name.
fn Document::joined(self : Document) -> Set[UInt64] {
  let out : Set[UInt64] = Set([])
  let name = (id : Json) => if whole(Some(id)) is Some(id) { out.insert(id) }
  let assembly = object_in(self.root.get("assembly"))
  for item in list_in(assembly, "joints") {
    guard item is Object(joint) && !(joint.get("suppressed") is Some(True)) else {
      continue
    }
    for side in ["a", "b"] {
      let side = object_in(joint.get(side))
      if side.get("occurrence") is Some(id) {
        name(id)
      }
      for id in list_in(side, "inside") {
        name(id)
      }
    }
  }
  for item in list_in(assembly, "rigid_groups") {
    if item is Object(group) {
      for id in list_in(group, "members") {
        name(id)
      }
    }
  }
  out
}

///|
/// Writes the copies of components into the design where their patterns put them now, with those
/// a larger count adds and without those a smaller one takes away. Whether that changed it.
fn Model::write_copies(self : Model) -> Bool raise @design.DesignError {
  let run = self.run
  let document = run.document
  // With captured positions the copies stand where those have them.
  if run.placed_by.is_empty() || document.has_captures() {
    return false
  }
  let now : Map[UInt64, Occurrence] = Map([])
  for o in document.occurrences {
    now[o.id] = o
  }
  let saved : Set[UInt64] = Set([])
  let gone : Set[UInt64] = Set([])
  let moved : Set[UInt64] = Set([])
  for item in list_in(document.root, "occurrences") {
    guard item is Object(fields) && whole(fields.get("id")) is Some(id) else {
      continue
    }
    saved.insert(id)
    match now.get(id) {
      Some(o) =>
        if fields.get("transform").bind(at => Placement::read(at)) !=
          Some(o.transform) ||
          whole(fields.get("parent")) != Some(o.parent) {
          moved.insert(id)
        }
      None => gone.insert(id)
    }
  }
  let copies : Set[UInt64] = Set([])
  let mut same = gone.is_empty()
  for f in document.features {
    if run.placed_by.get(f.id) is Some(made) {
      for id in made {
        copies.insert(id)
        same = same && !moved.contains(id)
      }
      same = same &&
        made == numbers_in(f.fields, "occurrences") &&
        !run.components_left.contains(f.id)
    }
  }
  if same {
    return false
  }
  let root = self.design.root()
  @design.remove_occurrences(root, gone) |> ignore
  let number = (id : UInt64) => Json::number(id.to_double())
  let columns = (at : Placement) => {
    Json::array(at.columns.map(c => Json::array(c.map(v => Json::number(v)))))
  }
  let list = list_in(root, "occurrences").copy()
  for item in list {
    if item is Object(fields) &&
      whole(fields.get("id")) is Some(id) &&
      copies.contains(id) &&
      moved.contains(id) &&
      now.get(id) is Some(o) {
      fields["transform"] = columns(o.transform)
      fields["parent"] = number(o.parent)
    }
  }
  let mut next = whole(root.get("next_id")).unwrap_or(1)
  for o in document.occurrences {
    if copies.contains(o.id) && !saved.contains(o.id) {
      list.push(
        Json::object({
          "id": number(o.id),
          "component": number(o.component),
          "parent": number(o.parent),
          "name": Json::string(o.name),
          "transform": columns(o.transform),
          "grounded": false,
        }),
      )
      if o.id >= next {
        next = o.id + 1
      }
    }
  }
  root["occurrences"] = Json::array(list)
  root["next_id"] = number(next)
  for item in list_in(root, "features") {
    guard item is Object(fields) && whole(fields.get("id")) is Some(id) else {
      continue
    }
    if run.placed_by.get(id) is Some(made) {
      if made.is_empty() {
        fields.remove("occurrences")
      } else {
        fields["occurrences"] = Json::array(made.map(number))
      }
    }
    if run.components_left.get(id) is Some(left) {
      fields["components"] = Json::array(left.map(number))
    }
  }
  self.design.take_root(root)
  true
}
