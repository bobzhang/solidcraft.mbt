// Placements taken out of a design one by one. Ported from `selection.delete`
// (crates/engine/src/cmd/delete.rs) and `remove_pattern_seeds` of
// crates/doc/src/component_removal.rs.

///|
/// Take the ids `gone` out of the list `name`; an empty one goes.
fn thin(fields : Map[String, Json], name : String, gone : Set[UInt64]) -> Unit {
  keep_items(fields, name, id => {
    !(whole(Some(id)) is Some(id) && gone.contains(id))
  })
}

///|
/// Take steps out of the timeline, with the copies that patterns of components among them place.
/// Those that went are added to `features`.
fn @build.Model::delete_steps(
  self : @build.Model,
  doomed : Array[UInt64],
  features : Array[UInt64],
) -> Unit raise {
  let tree = { root: self.design.root(), }
  let copies = Set([])
  for f in tree.features() {
    if text_at(f, "type") == "pattern" && doomed.contains(id_at(f, "id")) {
      for id in ids(f.get("occurrences")) {
        copies.insert(id)
      }
    }
  }
  if !copies.is_empty() {
    @design.remove_occurrences(tree.root, copies) |> ignore
    self.design.take_root(tree.root)
  }
  for id in doomed {
    if !features.contains(id) {
      features.append(self.design.delete_feature(id, with_component=true))
    }
  }
}

///|
/// The placement a pattern of `components` copies the one at `index` from. Of a component listed
/// more than once, each listing has its own among `seeds`.
fn Tree::pattern_seed_at(
  self : Tree,
  components : Array[UInt64],
  seeds : Array[UInt64],
  index : Int32,
) -> UInt64? {
  let component = components[index]
  let of_it = self
    .occurrences()
    .filter(o => id_at(o, "component") == component)
    .map(o => id_at(o, "id"))
  let before = components[:index].iter().filter(c => c == component).count()
  let listed = components.iter().filter(c => c == component).count()
  if seeds.is_empty() {
    return of_it.get(0)
  }
  if listed == 1 {
    return match of_it.iter().find_first(id => seeds.contains(id)) {
      Some(id) => Some(id)
      None => of_it.get(0)
    }
  }
  match seeds.filter(id => of_it.contains(id)).get(before) {
    Some(id) => Some(id)
    None => if before == 0 { of_it.get(0) } else { None }
  }
}

///|
/// Before the placement `gone` goes while its component stays: a pattern that copies a component
/// from it loses that component with its copies, and goes when nothing is left for it to place.
/// One that copies the component's first placement copies the next one from then on, unless that
/// is a copy of its own.
fn remove_pattern_seed(
  model : @build.Model,
  gone : UInt64,
  features : Array[UInt64],
) -> Unit raise {
  // A pattern less may leave another one without a placement to copy.
  while remove_seed_once(model, gone, features) {

  }
}

///|
/// Whether a pattern lost a component.
fn remove_seed_once(
  model : @build.Model,
  gone : UInt64,
  features : Array[UInt64],
) -> Bool raise {
  let tree = { root: model.design.root(), }
  let doomed = []
  let copies_gone = Set([])
  let mut changed = false
  for f in tree.features() {
    guard text_at(f, "type") == "pattern" else { continue }
    let components = ids(f.get("components"))
    let seeds = ids(f.get("seeds"))
    let copies = ids(f.get("occurrences"))
    let lost = []
    for i, component in components {
      lost.push(
        tree.pattern_seed_at(components, seeds, i) == Some(gone) &&
        (
          seeds.contains(gone) ||
          (
            tree
            .occurrences()
            .iter()
            .find_first(o => {
              id_at(o, "component") == component && id_at(o, "id") != gone
            })
            is Some(next) &&
            copies.contains(id_at(next, "id"))
          )
        ),
      )
    }
    guard lost.contains(true) else { continue }
    if lost.iter().all(l => l) {
      doomed.push(id_at(f, "id"))
      continue
    }
    // The copies of each listing are a block of one length, in the order of `components`.
    let per = copies.length() / components.length()
    let kept = []
    for i, copy in copies {
      if per > 0 && lost.get(i / per) == Some(false) {
        kept.push(copy)
      } else {
        copies_gone.insert(copy)
      }
    }
    let write = (name : String, list : Array[UInt64]) => {
      if list.is_empty() {
        f.remove(name)
      } else {
        f[name] = Json::array(list.map(id_json))
      }
    }
    write("occurrences", kept)
    let left = []
    for i, component in components {
      if !lost[i] {
        left.push(component)
      }
    }
    write("components", left)
    write("seeds", seeds.filter(id => id != gone))
    changed = true
  }
  if changed {
    model.design.take_root(tree.root)
  }
  model.delete_steps(doomed, features)
  if !copies_gone.is_empty() {
    let tree = { root: model.design.root(), }
    @design.remove_occurrences(tree.root, copies_gone) |> ignore
    model.design.take_root(tree.root)
  }
  changed || !doomed.is_empty()
}

///|
/// The numbers of texts compare as SolidCraft sorts what is picked: by their digits.
fn by_digits(a : UInt64, b : UInt64) -> Int32 {
  a.to_string().lexical_compare(b.to_string())
}

///|
/// Delete placements, and `components` whole. A placement goes alone, with the joints and other
/// records on it, while its component has others; the last one takes the component. A pattern that
/// copies from it loses those copies.
pub fn delete_placed(
  model : @build.Model,
  occurrences : Array[UInt64],
  components~ : Array[UInt64] = [],
) -> Deleted raise @timeline.Refused {
  @timeline.changing(model, () => {
    model.design.write_missing_occurrences()
    let before = read(model)
    let picked = Set::from_iter(occurrences.iter()).to_array()
    picked.sort_by(by_digits)
    let placed = picked.map(id => {
      (id, id_at(before.need_occurrence(id), "component"))
    })
    if picked.is_empty() && components.is_empty() {
      refuse("nothing to delete")
    }
    let (worked, left_out) = @timeline.standing(model)
    @timeline.keep_names(model)
    let features = []
    let whole_ones = []
    for item in placed {
      let (id, component) = item
      // It went with an earlier one.
      guard read(model).occurrence(id) is Some(o) else { continue }
      read(model).free_occurrence(o)
      remove_pattern_seed(model, id, features)
      let tree = read(model)
      let others = tree
        .occurrences()
        .any(o => id_at(o, "component") == component && id_at(o, "id") != id)
      if others {
        @design.remove_occurrences(tree.root, Set([id])) |> ignore
        model.design.take_root(tree.root)
      } else {
        whole_ones.push(component)
      }
    }
    whole_ones.append(components)
    let gone = Set([])
    for id in whole_ones {
      // One deleted before it may have taken it along.
      if !gone.contains(id) {
        for id in delete_tree(model, id, features) {
          gone.insert(id)
        }
      }
    }
    let tree = read(model)
    for name in ["assembly", "materials"] {
      if tree.root.get(name) is Some(Object(left)) && left.is_empty() {
        tree.root.remove(name)
      }
    }
    model.design.take_root(tree.root)
    model.update()
    let (failing, unknown) = @timeline.newly_broken(worked, left_out, model)
    if unknown.get(0) is Some(why) {
      refuse(why)
    }
    let after = read(model)
    let assembly = fields_of(before.root, "assembly")
    let left = fields_of(after.root, "assembly")
    let went = (list : String) => {
      let still = Set::from_iter(
        objects(left, list).iter().map(j => id_at(j, "id")),
      )
      objects(assembly, list)
      .map(j => id_at(j, "id"))
      .filter(id => !still.contains(id))
    }
    let origins = objects(left, "origins").map(o => text_at(o, "name"))
    {
      occurrences: before
      .occurrences()
      .filter(o => after.occurrence(id_at(o, "id")) is None)
      .map(o => (id_at(o, "id"), text_at(o, "name"))),
      joints: went("joints"),
      origins: objects(assembly, "origins")
      .map(o => text_at(o, "name"))
      .filter(name => !origins.contains(name)),
      components: gone.to_array(),
      features,
      failing,
    }
  })
}

///|
/// Delete a pattern of components with the copies it made. `None` when the step is another.
pub fn delete_pattern(
  model : @build.Model,
  id : UInt64,
) -> Deleted? raise @timeline.Refused {
  let tree = read(model)
  guard tree.features().iter().find_first(f => id_at(f, "id") == id) is Some(f) else {
    return None
  }
  guard text_at(f, "type") == "pattern" && !ids(f.get("occurrences")).is_empty() else {
    return None
  }
  @timeline.changing(model, () => {
    let copies = Set::from_iter(ids(f.get("occurrences")).iter())
    let (worked, left_out) = @timeline.standing(model)
    @timeline.keep_names(model)
    let features = []
    model.delete_steps([id], features)
    model.update()
    let (failing, unknown) = @timeline.newly_broken(worked, left_out, model)
    if unknown.get(0) is Some(why) {
      refuse(why)
    }
    let after = read(model)
    let still = Set::from_iter(
      objects(fields_of(after.root, "assembly"), "joints")
      .iter()
      .map(j => id_at(j, "id")),
    )
    Some({
      occurrences: tree
      .occurrences()
      .filter(o => copies.contains(id_at(o, "id")))
      .map(o => (id_at(o, "id"), text_at(o, "name"))),
      joints: objects(fields_of(tree.root, "assembly"), "joints")
      .map(j => id_at(j, "id"))
      .filter(id => !still.contains(id)),
      origins: [],
      components: [],
      features,
      failing,
    })
  })
}
