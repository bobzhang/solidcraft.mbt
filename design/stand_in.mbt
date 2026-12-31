// Steps that were deleted and made again, as when a standard part gets another size: what the
// design says of the old ones goes to the new. Ported from `follow_rebuilt_faces` of
// crates/engine/src/cmd/parts.rs and `restore_feature_configuration` of crates/doc/src/config.rs.

///|
fn steps_among(
  root : Map[String, Json],
  ids : Array[UInt64],
) -> Array[Map[String, Json]] {
  items_at(root, "features").filter_map(f => {
    if f is Object(f) && id_at(f, "id") is Some(id) && ids.contains(id) {
      Some(f)
    } else {
      None
    }
  })
}

///|
/// What a sketch draws: how many points, and which curves in which order.
fn drawn_as(sketch : Map[String, Json]) -> (Int32, Array[(String, String)])? {
  guard sketch.get("sketch") is Some(Object(drawing)) else { return None }
  let curves = items_at(drawing, "curves").map(c => {
    if c is Object(c) {
      (text_at(c, "id"), text_at(c, "type"))
    } else {
      ("", "")
    }
  })
  Some((items_at(drawing, "points").length(), curves))
}

///|
/// The features `made` stand in for `gone`, which `before` still has: the n-th of a kind for the
/// n-th of that kind, and their bodies have the names of the old. They get the folders of the old
/// ones, what the configurations say of them and what the design has on record for the bodies, and joints and joint origins on faces of the old ones go to the same faces of the new;
/// not where a sketch was drawn otherwise, as its curves then name other faces.
pub fn Design::stand_in(
  self : Design,
  before : Design,
  gone : Array[UInt64],
  made : Array[UInt64],
) -> Unit raise DesignError {
  let was = before.root()
  let root = self.root()
  let old = steps_among(was, gone)
  let new = steps_among(root, made)
  let kind = (f : Map[String, Json]) => text_at(f, "type")
  let id = (f : Map[String, Json]) => id_at(f, "id").unwrap_or(0)
  let stands : Map[UInt64, UInt64] = Map([])
  let taken : Map[String, Int32] = Map([])
  for f in old {
    let nth = taken.get_or_default(kind(f), 0)
    taken[kind(f)] = nth + 1
    if new.filter(n => kind(n) == kind(f)).get(nth) is Some(n) {
      stands[id(f)] = id(n)
    }
  }
  keep_records(was, root)
  keep_folders(was, root, stands)
  keep_table(was, root, stands)
  let mut alike = true
  for i, f in old {
    if new.get(i) is Some(n) && kind(n) != kind(f) {
      alike = false
    }
  }
  if alike && root.get("assembly") is Some(Object(assembly)) {
    let sketches = stands.copy()
    let sides = []
    for f in old {
      guard kind(f) == "sketch" else { continue }
      if stands.get(id(f)) is Some(now) &&
        new.iter().find_first(n => id(n) == now) is Some(n) &&
        drawn_as(n) == drawn_as(f) {
        continue
      }
      sketches.remove(id(f))
      for user in items_at(was, "features") {
        if user is Object(fields) &&
          kind(fields) != "sketch" &&
          takes_sketch(user, [id(f)]) {
          sides.push("F\{id(fields)}:side")
        }
      }
    }
    let known = Set([])
    for f in items_at(root, "features") {
      if f is Object(f) {
        known.insert(id(f))
      }
    }
    let standing : Standing = { faces: stands, sketches, sides, known, }
    for list in ["joints", "origins", "links"] {
      if assembly.get(list) is Some(Array(items)) {
        assembly[list] = Json::array(items.map(i => standing.on_new(i, false)))
      }
    }
  }
  self.take_root(root)
}

///|
priv struct Standing {
  faces : Map[UInt64, UInt64]
  /// Those of `faces` that are sketches drawn as before.
  sketches : Map[UInt64, UInt64]
  /// Beginnings of names that mean another face now.
  sides : Array[String]
  known : Set[UInt64]
}

///|
/// `value` with what is in its `snap`s on the new features.
fn Standing::on_new(self : Standing, value : Json, snap : Bool) -> Json {
  match value {
    String(name) if snap => Json::string(self.name(name))
    Array(items) => Json::array(items.map(item => self.on_new(item, snap)))
    Object(fields) =>
      Json::object(
        Map::from_iter(
          fields
          .iter()
          .map(field => {
            let (key, value) = field
            if snap &&
              key is ("sketch" | "feature") &&
              value is Number(_) &&
              whole(Some(value)) is Some(id) &&
              self.sketches.get(id) is Some(now) {
              return (key, Json::number(now.to_double()))
            }
            (key, self.on_new(value, snap || key == "snap"))
          }),
        ),
      )
    _ => value
  }
}

///|
/// A name of a face or an edge on the new features; as it is where a feature in it is gone.
fn Standing::name(self : Standing, name : String) -> String {
  guard name is ['F', '0'..<='9', ..] &&
    !self.sides.any(side => name.contains(side)) else {
    return name
  }
  let copies : Copies = { ids: self.faces, names: Map([]), bodies: Map([]), }
  let out = copies.topology(name)
  let mut i = 0
  while i < name.length() {
    if name[i] == 'F' &&
      (i == 0 || name[i - 1] is ('@' | ':' | '|' | '[' | ',' | '.' | '(')) {
      let mut end = i + 1
      let mut id = 0UL
      while end < name.length() &&
            name[end] is ('0'..<='9' as c) &&
            end - i < 16 {
        id = id * 10 + (c.to_int() - '0').to_uint64()
        end += 1
      }
      if end > i + 1 && !self.known.contains(id) && !self.faces.contains(id) {
        return name
      }
      i = end
    } else {
      i += 1
    }
  }
  out
}

///|
/// What the design says of bodies by their names, which went with the old ones.
fn keep_records(was : Map[String, Json], root : Map[String, Json]) -> Unit {
  for
    name in [
      "materials", "file_materials", "collision_shapes", "print_faces", "body_offsets",
      "appearances", "plastic", "edgeless_bodies", "triangle_edge_bodies", "massless_bodies",
    ] {
    if was.get(name) is Some(old) {
      root[name] = old
    }
  }
}

///|
/// Each new feature goes into the folder of the old one, unless it is in one.
fn keep_folders(
  was : Map[String, Json],
  root : Map[String, Json],
  stands : Map[UInt64, UInt64],
) -> Unit {
  let folders = items_at(root, "timeline_groups")
  for old in items_at(was, "timeline_groups") {
    guard old is Object(old) &&
      folders
      .iter()
      .find_first(f => f is Object(f) && id_at(f, "id") == id_at(old, "id"))
      is Some(Object(folder)) else {
      continue
    }
    for f in items_at(old, "features") {
      guard whole(Some(f)) is Some(f) && stands.get(f) is Some(now) else {
        continue
      }
      let now = Json::number(now.to_double())
      if folders.any(f => {
          f is Object(f) && items_at(f, "features").contains(now)
        }) {
        continue
      }
      folder["features"] = Json::array([..items_at(folder, "features"), now])
    }
  }
}

///|
/// The columns that suppress an old feature, those of the bodies, and the rules that name a
/// feature, on the new.
fn keep_table(
  was : Map[String, Json],
  root : Map[String, Json],
  stands : Map[UInt64, UInt64],
) -> Unit {
  guard was.get("configs") is Some(Object(old)) else { return }
  let configs = match root.get("configs") {
    Some(Object(configs)) => configs
    _ => return
  }
  let there = Set([])
  for f in items_at(root, "features") {
    if f is Object(f) && id_at(f, "id") is Some(id) {
      there.insert(id)
    }
  }
  let on_new = (column : Json) => {
    if column is Object({ "suppress": id, .. }) &&
      whole(Some(id)) is Some(id) &&
      stands.get(id) is Some(now) {
      Some(({ "suppress": now.to_double() } : Json))
    } else if column is Object({ "material": _, .. } | { "appearance": _, .. }) {
      Some(column)
    } else {
      None
    }
  }
  // Each column in the order of the old table, with the cells of its row.
  let old_columns = items_at(old, "columns")
  let columns = items_at(configs, "columns")
  let left = columns.filter(c => {
    !old_columns.contains(c) && !old_columns.any(o => on_new(o) == Some(c))
  })
  let order : Array[(Json, Int32?)] = []
  for i, c in old_columns {
    match on_new(c) {
      Some(c) => order.push((c, Some(i)))
      None => if columns.contains(c) { order.push((c, None)) }
    }
  }
  for c in left {
    order.push((c, None))
  }
  if order.any(o => o.1 is Some(_)) {
    let old_rows = items_at(old, "rows")
    for row in items_at(configs, "rows") {
      guard row is Object(row) else { continue }
      let cells = items_at(row, "cells")
      let held = old_rows
        .iter()
        .find_first(r => r is Object(r) && r.get("id") == row.get("id"))
        .map_or([], r => if r is Object(r) { items_at(r, "cells") } else { [] })
      row["cells"] = Json::array(
        order.map(o => {
          match o.1 {
            Some(i) => held.get(i).unwrap_or("false")
            None =>
              match columns.search(o.0) {
                Some(i) => cells.get(i).unwrap_or("")
                None => ""
              }
          }
        }),
      )
    }
    configs["columns"] = Json::array(order.map(o => o.0))
  }
  let rules = items_at(configs, "rules")
  let kept = []
  for rule in items_at(old, "rules") {
    let named = Set([])
    let now = rule_on(rule, stands, named)
    if named.iter().any(id => stands.contains(id)) {
      if named.iter().all(id => there.contains(stands.get(id).unwrap_or(id))) {
        kept.push(now)
      }
    } else if rules.contains(rule) {
      kept.push(rule)
    }
  }
  if !kept.is_empty() {
    configs["rules"] = Json::array(kept)
  }
}

///|
/// A rule on the new features; `named` gets the old ones it names.
fn rule_on(
  value : Json,
  stands : Map[UInt64, UInt64],
  named : Set[UInt64],
) -> Json {
  match value {
    Array(items) => Json::array(items.map(i => rule_on(i, stands, named)))
    Object(fields) =>
      Json::object(
        Map::from_iter(
          fields
          .iter()
          .map(field => {
            let (key, value) = field
            if key == "feature" &&
              value is Number(_) &&
              whole(Some(value)) is Some(id) {
              named.insert(id)
              return (
                key,
                stands.get(id).map_or(value, n => Json::number(n.to_double())),
              )
            }
            (key, rule_on(value, stands, named))
          }),
        ),
      )
    _ => value
  }
}
