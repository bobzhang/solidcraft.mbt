// What a design says of a gear's steps, moved to the steps that take their place: joints and motion
// links on its faces, its columns and rules in the configurations, its place in folders. Ported from
// `follow_rebuilt_faces` of `crates/engine/src/cmd/parts.rs`, `hold_feature_configuration` and
// `restore_feature_configuration` of `crates/doc/src/config.rs`, and `check_tooth_picks` of
// `crates/engine/src/cmd/gears.rs`.

///|
/// Joints, joint origins and the radii of motion links picked on faces of the old steps go to the
/// new ones. What names a curve or a point of an outline that is drawn otherwise now stays, and is
/// reported as lost: it would be another tooth.
fn follow(
  model : @build.Model,
  into : Map[UInt64, UInt64],
  was : Array[Drawing],
  now : Array[Drawing],
) -> Unit raise {
  let root = model.design.root()
  guard root.get("assembly") is Some(Object(assembly)) else { return }
  let steps_now = Map([])
  for step in steps(model) {
    steps_now[step.id] = step.id
  }
  let sketches = into.copy()
  for old, new in into {
    steps_now[old] = new
  }
  let sides = []
  for old in was {
    if into.get(old.sketch) is Some(id) &&
      now.any(n => {
        n.sketch == id && n.points == old.points && n.curves == old.curves
      }) {
      continue
    }
    sketches.remove(old.sketch)
    for user in old.users {
      sides.push("F\{user}:side")
    }
  }
  let assembly = assembly.copy()
  let name = (text : String) => {
    if sides.any(side => text.contains(side)) {
      text
    } else {
      renamed(text, steps_now).unwrap_or(text)
    }
  }
  let sketch = (id : UInt64) => sketches.get(id).unwrap_or(id)
  let mut changed = false
  for list in ["joints", "origins", "links"] {
    if assembly.get(list) is Some(value) {
      let new = sides_in(value, snap => snap_with(snap, name, sketch))
      if new != value {
        assembly[list] = new
        changed = true
      }
    }
  }
  if changed {
    root["assembly"] = Json::object(assembly)
    model.design.take_root(root)
  }
}

///|
/// `value` with every side of a joint in it changed.
fn sides_in(
  value : Json,
  change : (Map[String, Json]) -> Map[String, Json],
) -> Json {
  match value {
    Array(items) => Json::array(items.map(v => sides_in(v, change)))
    Object(fields) => {
      let out = Map([])
      for name, v in fields {
        out[name] = if name == "snap" && v is Object(snap) {
          Json::object(change(snap))
        } else {
          sides_in(v, change)
        }
      }
      Json::object(out)
    }
    _ => value
  }
}

///|
/// A side with the names of its faces and edges by `name`, and its sketches and construction
/// features by `sketch`.
fn snap_with(
  snap : Map[String, Json],
  name : (String) -> String,
  sketch : (UInt64) -> UInt64,
) -> Map[String, Json] {
  // The direction of x may be a face, an edge, or a sketch's line.
  fn direction(value : Json) -> Json {
    match value {
      String(['F', '0'..<='9', ..] as text) => Json::string(name(text))
      Array(items) => Json::array(items.map(direction))
      Object(fields) => {
        let out = Map([])
        for key, v in fields {
          out[key] = if key is ("sketch" | "feature") && whole64(v) is Some(id) {
            id_json(sketch(id))
          } else {
            direction(v)
          }
        }
        Json::object(out)
      }
      _ => value
    }
  }

  let out = Map([])
  for key, v in snap {
    out[key] = match (key, v) {
      ("face" | "end" | "edge" | "corner", String(text)) =>
        Json::string(name(text))
      ("a" | "b", Object({ "face": String(text), .. } as pick)) => {
        let pick = pick.copy()
        pick["face"] = Json::string(name(text))
        Json::object(pick)
      }
      ("snap", Object(inner)) => Json::object(snap_with(inner, name, sketch))
      ("sketch", _) if whole64(v) is Some(id) => id_json(sketch(id))
      ("x", _) => direction(v)
      _ => v
    }
  }
  out
}

///|
/// The name of a face or an edge with the steps in it by `now`; None when one of them is gone.
fn renamed(name : String, now : Map[UInt64, UInt64]) -> String? {
  let out = StringBuilder()
  let mut i = 0
  while i < name.length() {
    let starts = i == 0 ||
      name[i - 1] is ('@' | ':' | '|' | '[' | ',' | '.' | '(')
    if name[i] == 'F' && starts {
      let mut end = i + 1
      let mut id = 0UL
      while end < name.length() && name[end] is ('0'..<='9') {
        id = id * 10 + (name[end].to_int() - '0').to_uint64()
        end += 1
      }
      if end > i + 1 && end < name.length() && name[end] is (':' | '.') {
        guard now.get(id) is Some(new) else { return None }
        out.write_string("F\{new}")
        i = end
        continue
      }
    }
    out.write_string(name[i:i + 1].to_owned())
    i += 1
  }
  Some(out.to_string())
}

///|
/// Refuse when something is on a side of a tooth or on the outline. The step keeps its id, so
/// after an edit the same name could be another tooth.
fn check_picks(
  model : @build.Model,
  profile : UInt64,
  solid : UInt64,
) -> Unit raise {
  let side = "F\{solid}:side"
  let blocked = (name : String) => {
    refuse(
      "`\{name}` refers to this gear's tooth outline, whose numbering may change",
    )
  }
  fn on(value : Json) -> Bool {
    match value {
      String(text) => text.contains(side)
      Array(items) => items.any(on)
      Object(fields) =>
        fields
        .iter()
        .any(entry => {
          (
            entry.0 is ("sketch" | "path_sketch" | "of_sketch") &&
            whole64(entry.1) == Some(profile)
          ) ||
          on(entry.1)
        })
      _ => false
    }
  }

  for step in steps(model) {
    if step.id != solid && step.id != profile && on(Json::object(step.fields)) {
      blocked(step.name)
    }
  }
  guard model.design.root().get("assembly") is Some(Object(assembly)) else {
    return
  }
  for list in ["joints", "origins"] {
    for it in items(assembly, list) {
      if on(it) {
        let name = if it is Object({ "name": String(name), .. }) {
          name
        } else {
          ""
        }
        blocked(name)
      }
    }
  }
  for link in items(assembly, "links") {
    if link is Object({ "coupling": coupling, .. }) && on(coupling) {
      blocked("motion link")
    }
  }
}

///|
/// The columns, the rules and the folders of steps that are taken out and built again.
priv struct Held {
  /// Its place, the step and each row's cell.
  columns : Array[(Int32, UInt64, Map[UInt64, String])]
  rules : Array[Json]
  folders : Array[(UInt64, UInt64)]
  /// The columns and the rules' ids as they were.
  column_order : Array[String]
  rule_order : Array[String]
}

///|
fn configurations(root : Map[String, Json]) -> Map[String, Json] {
  if root.get("configs") is Some(Object(table)) {
    table.copy()
  } else {
    Map([])
  }
}

///|
fn cells_of(row : Json) -> (UInt64, Array[Json]) {
  guard row is Object(row) else { return (0, []) }
  (row.get("id").bind(whole64).unwrap_or(0), items(row, "cells"))
}

///|
fn id_text(rule : Json) -> String {
  if rule is Object({ "id": id, .. }) {
    id.stringify()
  } else {
    ""
  }
}

///|
fn Held::of(model : @build.Model, ids : Array[UInt64]) -> Held raise {
  let root = model.design.root()
  let table = configurations(root)
  let columns = []
  let all = items(table, "columns")
  for i, column in all {
    guard column is Object({ "suppress": id, .. }) &&
      whole64(id) is Some(id) &&
      ids.contains(id) else {
      continue
    }
    let cells = Map([])
    for row in items(table, "rows") {
      let (row, cells_here) = cells_of(row)
      cells[row] = if cells_here.get(i) is Some(String(text)) {
        text
      } else {
        ""
      }
    }
    columns.push((i, id, cells))
  }
  let rules = items(table, "rules").filter(rule => {
    features_in(rule).any(id => ids.contains(id))
  })
  let rule_order = items(table, "rules").map(id_text)
  let folders = []
  for group in items(root, "timeline_groups") {
    guard group is Object(group) && group.get("id").bind(whole64) is Some(of) else {
      continue
    }
    for id in items(group, "features") {
      if whole64(id) is Some(id) && ids.contains(id) {
        folders.push((of, id))
      }
    }
  }
  if !rules.is_empty() {
    // They go with the steps, so that taking those out doesn't leave rules on nothing.
    table["rules"] = Json::array(
      items(table, "rules").filter(rule => !rules.contains(rule)),
    )
    root["configs"] = Json::object(table)
    model.design.take_root(root)
  }
  {
    columns,
    rules,
    folders,
    column_order: all.map(c => c.stringify()),
    rule_order,
  }
}

///|
/// The steps a rule names: those its condition reads and the one it drives.
fn features_in(rule : Json) -> Array[UInt64] {
  match rule {
    Object(fields) => {
      let out = []
      for name, value in fields {
        if name == "feature" {
          if whole64(value) is Some(id) {
            out.push(id)
          }
        } else {
          out.append(features_in(value))
        }
      }
      out
    }
    Array(items) => items.map(features_in).flatten()
    _ => []
  }
}

///|
fn with_features(rule : Json, into : Map[UInt64, UInt64]) -> Json {
  match rule {
    Object(fields) => {
      let out = Map([])
      for name, value in fields {
        out[name] = if name == "feature" && whole64(value) is Some(id) {
          id_json(into.get(id).unwrap_or(id))
        } else {
          with_features(value, into)
        }
      }
      Json::object(out)
    }
    Array(items) => Json::array(items.map(v => with_features(v, into)))
    _ => rule
  }
}

///|
/// Give what was held to the steps that took the old ones' places.
fn Held::put_back(
  self : Held,
  model : @build.Model,
  into : Map[UInt64, UInt64],
) -> Unit raise {
  if self.columns.is_empty() && self.rules.is_empty() && self.folders.is_empty() {
    return
  }
  let root = model.design.root()
  let there = Set::from_iter(steps(model).iter().map(s => s.id))
  let groups = items(root, "timeline_groups").copy()
  for folder in self.folders {
    guard into.get(folder.1) is Some(id) && there.contains(id) else { continue }
    let holds = (g : Json) => {
      g is Object(g) && items(g, "features").any(f => whole64(f) == Some(id))
    }
    if groups.any(holds) {
      continue
    }
    for i, g in groups {
      if g is Object(g) && g.get("id").bind(whole64) == Some(folder.0) {
        let g = g.copy()
        g["features"] = Json::array([..items(g, "features"), id_json(id)])
        groups[i] = Json::object(g)
        break
      }
    }
  }
  if !groups.is_empty() {
    root["timeline_groups"] = Json::array(groups)
  }
  let table = configurations(root)
  let columns = items(table, "columns").copy()
  let rows = items(table, "rows").map(row => (row, cells_of(row).1.copy()))
  let place : Map[String, Int32] = Map([])
  for column in self.columns {
    guard into.get(column.1) is Some(id) && there.contains(id) else { continue }
    let new : Json = { "suppress": id_json(id) }
    if columns.any(c => c.stringify() == new.stringify()) {
      continue
    }
    columns.push(new)
    place[new.stringify()] = column.0
    for row in rows {
      row.1.push(
        Json::string(column.2.get(cells_of(row.0).0).unwrap_or("false")),
      )
    }
  }
  if !place.is_empty() {
    let rank = (c : Json) => {
      let text = c.stringify()
      place
      .get(text)
      .unwrap_or(self.column_order.search(text).unwrap_or(@int.MAX_VALUE))
    }
    let order = Array::makei(columns.length(), i => i)
    order.sort_by((a, b) => {
      let by = rank(columns[a]).compare(rank(columns[b]))
      if by == 0 {
        a.compare(b)
      } else {
        by
      }
    })
    table["columns"] = Json::array(order.map(i => columns[i]))
    table["rows"] = Json::array(
      rows.map(row => {
        guard row.0 is Object(fields) else { return row.0 }
        let fields = fields.copy()
        fields["cells"] = Json::array(
          order.map(i => row.1.get(i).unwrap_or("")),
        )
        Json::object(fields)
      }),
    )
  }
  if !self.rules.is_empty() {
    let rules = items(table, "rules").copy()
    for rule in self.rules {
      let rule = with_features(rule, into)
      if features_in(rule).all(id => there.contains(id)) &&
        !rules.any(r => id_text(r) == id_text(rule)) {
        rules.push(rule)
      }
    }
    let at = (rule : Json) => {
      self.rule_order.search(id_text(rule)).unwrap_or(@int.MAX_VALUE)
    }
    rules.sort_by((a, b) => at(a).compare(at(b)))
    table["rules"] = Json::array(rules)
  }
  if !table.is_empty() {
    root["configs"] = Json::object(table)
  }
  model.design.take_root(root)
}
