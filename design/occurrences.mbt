// Taking occurrences out of a design with what refers to them. Ported from `remove_occurrences`
// of `crates/doc/src/component_removal.rs`.

///|
/// The list `name` of `fields` with the items to keep; an empty one goes.
fn keep_in(
  fields : Map[String, Json],
  name : String,
  keep : (Json) -> Bool,
) -> Unit {
  guard fields.get(name) is Some(Array(items)) else { return }
  let kept = items.filter(keep)
  if kept.length() == items.length() {
    return
  }
  if kept.is_empty() {
    fields.remove(name)
  } else {
    fields[name] = Json::array(kept)
  }
}

///|
/// Whether a side of a joint, or a joint origin, names one of the occurrences.
pub fn names_one(value : Json, gone : Set[UInt64]) -> Bool {
  match value {
    Object(fields) =>
      fields
      .iter()
      .any(entry => {
        match (entry.0, entry.1) {
          ("occurrence" | "inner", Number(_) as id) =>
            whole(Some(id)) is Some(id) && gone.contains(id)
          ("inside" | "through" | "path", Array(ids)) =>
            ids.any(id => whole(Some(id)) is Some(id) && gone.contains(id))
          (_, inner) => names_one(inner, gone)
        }
      })
    Array(items) => items.any(item => names_one(item, gone))
    _ => false
  }
}

///|
/// Takes the occurrences out of a design's file with every record that refers to them, and
/// answers the joints that went.
pub fn remove_occurrences(
  root : Map[String, Json],
  gone : Set[UInt64],
) -> Array[UInt64] {
  if gone.is_empty() {
    return []
  }
  let one = (value : Json) => {
    whole(Some(value)) is Some(id) && gone.contains(id)
  }
  let objects = (fields : Map[String, Json], name : String) => {
    guard fields.get(name) is Some(Array(items)) else { return [] }
    items.filter_map(o => if o is Object(o) { Some(o) } else { None })
  }
  let joints : Set[UInt64] = Set([])
  if root.get("assembly") is Some(Object(assembly)) {
    for j in objects(assembly, "joints") {
      if (
          names_one(j.get("a").unwrap_or(null), gone) ||
          names_one(j.get("b").unwrap_or(null), gone)
        ) &&
        whole(j.get("id")) is Some(id) {
        joints.insert(id)
      }
    }
    let of_gone = (item : Json, name : String) => {
      item is Object(item) &&
      whole(item.get(name)) is Some(id) &&
      joints.contains(id)
    }
    keep_in(assembly, "joints", j => !of_gone(j, "id"))
    keep_in(assembly, "links", l => !of_gone(l, "a") && !of_gone(l, "b"))
    keep_in(assembly, "origins", o => !names_one(o, gone))
    keep_in(assembly, "poses", p => !names_one(p, gone))
    for set in objects(assembly, "contact_sets") {
      keep_in(set, "occurrences", o => !one(o))
    }
    for study in objects(assembly, "studies") {
      keep_in(study, "keys", k => !of_gone(k, "joint"))
    }
    for view in objects(assembly, "exploded") {
      keep_in(view, "moves", m => !(m is Array([id, ..]) && one(id)))
    }
    for group in objects(assembly, "rigid_groups") {
      keep_in(group, "members", o => !one(o))
    }
    if assembly.is_empty() {
      root.remove("assembly")
    }
  }
  if root.get("links") is Some(Object(links)) {
    for _, link in links {
      guard link is Object({ "tree": Object(tree), .. }) else { continue }
      if tree.get("flexible") is Some(Object(flexible)) {
        flexible.retain((id, _) => !gone.iter().any(g => g.to_string() == id))
        if flexible.is_empty() {
          tree.remove("flexible")
        }
      }
      keep_in(tree, "nested", o => !one(o))
    }
  }
  for group in objects(root, "timeline_groups") {
    keep_in(group, "joints", id => {
      !(whole(Some(id)) is Some(id) && joints.contains(id))
    })
  }
  if root.get("configs") is Some(Object(configs)) {
    keep_in(configs, "suppressed_occurrences", id => !one(id))
    if configs.get("columns") is Some(Array(columns)) {
      let goes = (column : Json) => {
        column is Object(c) &&
        (
          (whole(c.get("suppress_occurrence")) is Some(id) && gone.contains(id)) ||
          (whole(c.get("suppress_joint")) is Some(id) && joints.contains(id))
        )
      }
      let stays = columns.map(c => !goes(c))
      if stays.contains(false) {
        let kept = (items : Array[Json]) => {
          let out = []
          for i, item in items {
            if stays.get(i).unwrap_or(true) {
              out.push(item)
            }
          }
          Json::array(out)
        }
        configs["columns"] = kept(columns)
        for row in objects(configs, "rows") {
          if row.get("cells") is Some(Array(cells)) {
            row["cells"] = kept(cells)
          }
        }
      }
    }
  }
  keep_in(root, "occurrences", o => {
    !(o is Object(o) && whole(o.get("id")) is Some(id) && gone.contains(id))
  })
  joints.to_array()
}
