// What SolidCraft 0.70.0 made of standard parts whose size, length or thread was changed, recorded
// from it.

///|
/// The commands that a design of a case is made with.
fn begun(design : String, steps : String) -> @build.Model raise {
  let model = @build.Model::open(@utf8.encode(design))
  let active = @components.Active::design()
  guard @json.parse(steps) is Array(steps) else { fail(steps) }
  for step in steps {
    guard step is [String(name), Object(p)] else { fail(step.stringify()) }
    if name == "parts.insert" {
      @parts.insert(model, active, p) |> ignore
      continue
    }
    guard p.get("component") is Some(String(called)) &&
      model.design.root().get("components") is Some(Array(list)) &&
      list.iter().find_first(c => c is { "name": String(n), .. } && n == called)
      is Some({ "id": Number(id, ..), .. }) else {
      fail(step.stringify())
    }
    let id = id.to_uint64()
    let by = match p.get("translate") {
      Some([Number(x, ..), Number(y, ..), Number(z, ..)]) => (x, y, z)
      _ => (0.0, 0.0, 0.0)
    }
    match (name, p.get("name")) {
      ("component.rename", Some(String(to))) =>
        @components.rename(model, id, to)
      ("occurrence.copy", _) => {
        guard @components.paths(model, id) is [([.., last], _), ..] else {
          fail(step.stringify())
        }
        @components.copy_occurrence(model, active, last, by~) |> ignore
      }
      ("component.paste_new", _) =>
        @components.paste_new(model, component=id, by~) |> ignore
      _ => fail(name)
    }
  }
  model
}

///|
/// The parts of a design that a change of size touches, and where the copies and seats are.
fn looked_at(model : @build.Model) -> (Json, Array[Double]) raise {
  let root = model.design.root()
  let list = (from : Map[String, Json], key : String) => {
    match from.get(key) {
      Some(Array(items)) => items
      _ => []
    }
  }
  let names = (key : String) => {
    Json::array(
      list(root, key).map(c => {
        if c is { "name": name, .. } {
          name
        } else {
          Json::null()
        }
      }),
    )
  }
  let near = []
  for o in list(root, "occurrences") {
    if o is { "transform": [_, _, _, [x, y, z, _]], .. } {
      near.push_iter([x, y, z].iter())
    }
  }
  if root.get("assembly") is Some(Object(assembly)) {
    for j in list(assembly, "joints") {
      if j is { "b": { "snap": { "point": Array(point), .. }, .. }, .. } {
        near.push_iter(point.iter())
      }
    }
  }
  let found = Json::object({
    "components": names("components"),
    "occurrences": names("occurrences"),
    "features": Json::array(
      list(root, "features").map(f => {
        guard f is Object(f) else { return f }
        let at = (key : String) => f.get(key).unwrap_or(Json::null())
        Json::array([
          at("id"),
          at("name"),
          at("type"),
          at("tools"),
          at("requested_body_names"),
        ])
      }),
    ),
    "next_id": root.get("next_id").unwrap_or(Json::null()),
    "materials": root.get("materials").unwrap_or(Json::null()),
    "parts": root.get("parts").unwrap_or(Json::null()),
    "folders": root.get("timeline_groups").unwrap_or(Json::null()),
    "configs": root.get("configs").unwrap_or(Json::null()),
  })
  (
    found,
    near.map(x => {
      match x {
        Number(x, ..) => x
        _ => @double.not_a_number
      }
    }),
  )
}

///|
/// A plate and a block with holes through both, blind, tapped and countersunk.
let stacked : String =
  #|{"format": "solidcraft/99", "name": "T", "units": "mm", "next_id": 60, "params": [], "features": [{"id": 1, "name": "Box1", "type": "box", "corner": [0, 0, 34], "length": "160", "width": "30", "height": "10", "operation": "new_body", "body_names": ["Top"]}, {"id": 2, "name": "Box2", "type": "box", "corner": [0, 0, 30], "length": "160", "width": "30", "height": "4", "operation": "new_body", "body_names": ["Mid"]}, {"id": 3, "name": "Box3", "type": "box", "corner": [0, 0, 0], "length": "160", "width": "30", "height": "30", "operation": "new_body", "body_names": ["Low"]}, {"id": 4, "name": "Cyl4", "type": "cylinder", "base": [10, 15, 34], "axis": [0, 0, 1], "radius": "3.3", "height": "10", "operation": "cut", "participants": ["Top"]}, {"id": 5, "name": "Cyl5", "type": "cylinder", "base": [10, 15, 30], "axis": [0, 0, 1], "radius": "3.3", "height": "4", "operation": "cut", "participants": ["Mid"]}, {"id": 6, "name": "Cyl6", "type": "cylinder", "base": [10, 15, 0], "axis": [0, 0, 1], "radius": "2.5", "height": "30", "operation": "cut", "participants": ["Low"]}, {"id": 7, "name": "Cyl7", "type": "cylinder", "base": [30, 15, 34], "axis": [0, 0, 1], "radius": "3.3", "height": "10", "operation": "cut", "participants": ["Top"]}, {"id": 8, "name": "Cyl8", "type": "cylinder", "base": [30, 15, 30], "axis": [0, 0, 1], "radius": "3.3", "height": "4", "operation": "cut", "participants": ["Mid"]}, {"id": 9, "name": "Cyl9", "type": "cylinder", "base": [30, 15, 18], "axis": [0, 0, 1], "radius": "2.5", "height": "12", "operation": "cut", "participants": ["Low"]}, {"id": 10, "name": "Cyl10", "type": "cylinder", "base": [50, 15, 34], "axis": [0, 0, 1], "radius": "3.3", "height": "10", "operation": "cut", "participants": ["Top"]}, {"id": 11, "name": "Cyl11", "type": "cylinder", "base": [50, 15, 30], "axis": [0, 0, 1], "radius": "3.3", "height": "4", "operation": "cut", "participants": ["Mid"]}, {"id": 12, "name": "Cyl12", "type": "cylinder", "base": [50, 15, 0], "axis": [0, 0, 1], "radius": "3.3", "height": "30", "operation": "cut", "participants": ["Low"]}, {"id": 13, "name": "Cyl13", "type": "cylinder", "base": [70, 15, 34], "axis": [0, 0, 1], "radius": "3.3", "height": "10", "operation": "cut", "participants": ["Top"]}, {"id": 14, "name": "Cyl14", "type": "cylinder", "base": [70, 15, 30], "axis": [0, 0, 1], "radius": "2.5", "height": "4", "operation": "cut", "participants": ["Mid"]}, {"id": 15, "name": "Cyl15", "type": "cylinder", "base": [70, 15, 0], "axis": [0, 0, 1], "radius": "3.3", "height": "30", "operation": "cut", "participants": ["Low"]}, {"id": 16, "name": "Cyl16", "type": "cylinder", "base": [90, 15, 34], "axis": [0, 0, 1], "radius": "3.3", "height": "10", "operation": "cut", "participants": ["Top"]}, {"id": 17, "name": "Sink", "type": "chamfer", "edges": [[93.3, 15, 44]], "distance": "3"}, {"id": 18, "name": "Cyl18", "type": "cylinder", "base": [90, 15, 30], "axis": [0, 0, 1], "radius": "3.3", "height": "4", "operation": "cut", "participants": ["Mid"]}, {"id": 19, "name": "Cyl19", "type": "cylinder", "base": [90, 15, 0], "axis": [0, 0, 1], "radius": "2.5", "height": "30", "operation": "cut", "participants": ["Low"]}, {"id": 20, "name": "Cyl20", "type": "cylinder", "base": [110, 15, 34], "axis": [0, 0, 1], "radius": "3.3", "height": "10", "operation": "cut", "participants": ["Top"]}, {"id": 21, "name": "Cyl21", "type": "cylinder", "base": [110, 15, 30], "axis": [0, 0, 1], "radius": "3.3", "height": "4", "operation": "cut", "participants": ["Mid"]}, {"id": 22, "name": "Cyl22", "type": "cylinder", "base": [110, 15, 25], "axis": [0, 0, 1], "radius": "3.3", "height": "5", "operation": "cut", "participants": ["Low"]}, {"id": 23, "name": "Cyl23", "type": "cylinder", "base": [130, 15, 34], "axis": [0, 0, 1], "radius": "3.4", "height": "10", "operation": "cut", "participants": ["Top"]}, {"id": 24, "name": "Cyl24", "type": "cylinder", "base": [130, 15, 30], "axis": [0, 0, 1], "radius": "3.4", "height": "4", "operation": "cut", "participants": ["Mid"]}, {"id": 25, "name": "Cyl25", "type": "cylinder", "base": [130, 15, 0], "axis": [0, 0, 1], "radius": "2.55", "height": "30", "operation": "cut", "participants": ["Low"]}, {"id": 26, "name": "Cyl26", "type": "cylinder", "base": [150, 15, 34], "axis": [0, 0, 1], "radius": "3.3", "height": "10", "operation": "cut", "participants": ["Top"]}, {"id": 27, "name": "Cyl27", "type": "cylinder", "base": [150, 15, 30], "axis": [0, 0, 1], "radius": "3.3", "height": "4", "operation": "cut", "participants": ["Mid"]}, {"id": 28, "name": "Cyl28", "type": "cylinder", "base": [150, 15, 10], "axis": [0, 0, 1], "radius": "2.5", "height": "20", "operation": "cut", "participants": ["Low"]}]}

///|
/// Designs a part is changed in: steps from the ones above, the change, what the app replies or
/// why it refuses, and what is in the design then.
let changes : ReadOnlyArray[(Bool, String, String, String, String, String)] = [
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M8\"}]]", "{\"component\": 1, \"name\": \"SHCS M8x20\", \"size\": \"M8\", \"length\": 20}",
    "{\"components\": [\"SHCS M8x20\"], \"occurrences\": [\"SHCS M8x20:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Extrude1\", \"extrude\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"length\": 20.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"component\": 1, \"length\": 30}]]", "{\"component\": 1, \"name\": \"SHCS M6x30\", \"size\": \"M6\", \"length\": 30}",
    "{\"components\": [\"SHCS M6x30\"], \"occurrences\": [\"SHCS M6x30:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Extrude1\", \"extrude\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 30.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"m8\", \"length\": 30}]]",
    "{\"component\": 1, \"name\": \"SHCS M8x30\", \"size\": \"M8\", \"length\": 30}",
    "{\"components\": [\"SHCS M8x30\"], \"occurrences\": [\"SHCS M8x30:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Extrude1\", \"extrude\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"length\": 30.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"component\": 1}]]", "{\"component\": 1, \"name\": \"SHCS M6x20\", \"size\": \"M6\", \"length\": 20}",
    "{\"components\": [\"SHCS M6x20\"], \"occurrences\": [\"SHCS M6x20:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Extrude1\", \"extrude\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": null, \"length\": null, \"thread\": null}]]",
    "{\"component\": 1, \"name\": \"SHCS M6x20\", \"size\": \"M6\", \"length\": 20}",
    "{\"components\": [\"SHCS M6x20\"], \"occurrences\": [\"SHCS M6x20:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Extrude1\", \"extrude\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M8\"}], [\"parts.resize\", {\"component\": 1, \"size\": \"M6\", \"length\": 20}]]",
    "{\"component\": 1, \"name\": \"SHCS M6x20\", \"size\": \"M6\", \"length\": 20}",
    "{\"components\": [\"SHCS M6x20\"], \"occurrences\": [\"SHCS M6x20:1\"], \"features\": [[13, \"Sketch1\", \"sketch\", null, null], [14, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [15, \"Sketch2\", \"sketch\", null, null], [16, \"Extrude1\", \"extrude\", null, null], [17, \"Thread1\", \"thread\", null, null]], \"next_id\": 18, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"component\": \"SHCS M6x20\", \"size\": \"M8\"}]]", "{\"component\": 1, \"name\": \"SHCS M8x20\", \"size\": \"M8\", \"length\": 20}",
    "{\"components\": [\"SHCS M8x20\"], \"occurrences\": [\"SHCS M8x20:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Extrude1\", \"extrude\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"length\": 20.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"component\": \"nobody\", \"size\": \"M8\"}]]", "no component `nobody`",
    "", "",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"component\": 999, \"size\": \"M8\"}]]", "no component `999`",
    "", "",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"size\": \"M8\"}]]", "`component` must be an id or a name",
    "", "",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"component\": 0}]]", "that component is not a standard part",
    "", "",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"component\": true}]]", "`component` must be an id or a name",
    "", "",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M7\"}]]", "no ISO 4762 size `M7` (parts.library lists them)",
    "", "",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"component\": 1, \"length\": 0}]]", "`length` must be 0…2000 mm",
    "", "",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"component\": 1, \"length\": 2001}]]", "`length` must be 0…2000 mm",
    "", "",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"component\": 1, \"length\": \"x\"}]]", "`length` must be 0…2000 mm",
    "", "",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"component\": 1, \"thread\": \"x\"}]]", "`thread` must be cosmetic or modeled",
    "", "",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"\"}]]", "no metric size `` (parts.library lists them)",
    "", "",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20, \"thread\": \"modeled\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M8\"}]]", "{\"component\": 1, \"name\": \"SHCS M8x20\", \"size\": \"M8\", \"length\": 20}",
    "{\"components\": [\"SHCS M8x20\"], \"occurrences\": [\"SHCS M8x20:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Extrude1\", \"extrude\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"length\": 20.0, \"thread\": \"modeled\"}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20, \"thread\": \"modeled\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"thread\": \"cosmetic\"}]]", "{\"component\": 1, \"name\": \"SHCS M6x20\", \"size\": \"M6\", \"length\": 20}",
    "{\"components\": [\"SHCS M6x20\"], \"occurrences\": [\"SHCS M6x20:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Extrude1\", \"extrude\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_nut\", \"size\": \"M6\", \"thread\": \"modeled\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M8\"}]]", "{\"component\": 1, \"name\": \"Hex Nut M8\", \"size\": \"M8\", \"length\": null}",
    "{\"components\": [\"Hex Nut M8\"], \"occurrences\": [\"Hex Nut M8:1\"], \"features\": [[9, \"Sketch1\", \"sketch\", null, null], [10, \"Extrude1\", \"extrude\", null, [\"Body1\"]], [11, \"Cylinder1\", \"cylinder\", null, null], [12, \"Sketch2\", \"sketch\", null, null], [13, \"Revolve1\", \"revolve\", null, null], [14, \"Thread1\", \"thread\", null, null]], \"next_id\": 15, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_nut\", \"size\": \"M8\", \"thread\": \"modeled\"}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_nut\", \"size\": \"M6\", \"thread\": \"modeled\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M8\", \"thread\": \"cosmetic\"}]]",
    "{\"component\": 1, \"name\": \"Hex Nut M8\", \"size\": \"M8\", \"length\": null}",
    "{\"components\": [\"Hex Nut M8\"], \"occurrences\": [\"Hex Nut M8:1\"], \"features\": [[9, \"Sketch1\", \"sketch\", null, null], [10, \"Extrude1\", \"extrude\", null, [\"Body1\"]], [11, \"Cylinder1\", \"cylinder\", null, null], [12, \"Sketch2\", \"sketch\", null, null], [13, \"Revolve1\", \"revolve\", null, null], [14, \"Thread1\", \"thread\", null, null]], \"next_id\": 15, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_nut\", \"size\": \"M8\"}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_cap_screw_inch\", \"size\": \"1/4-20 UNC\", \"length\": 25.4}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"3/8-16 unc\", \"length\": 25.4}]]",
    "{\"component\": 1, \"name\": \"Hex Cap Screw 3/8-16 UNC x 1\", \"size\": \"3/8-16 UNC\", \"length\": 25.4}",
    "{\"components\": [\"Hex Cap Screw 3/8-16 UNC x 1\"], \"occurrences\": [\"Hex Cap Screw 3/8-16 UNC x 1:1\"], \"features\": [[7, \"Sketch1\", \"sketch\", null, null], [8, \"Extrude1\", \"extrude\", null, [\"Body1\"]], [9, \"Sketch2\", \"sketch\", null, null], [10, \"Revolve1\", \"revolve\", null, null]], \"next_id\": 11, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_cap_screw_inch\", \"size\": \"3/8-16 UNC\", \"length\": 25.4}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_cap_screw_inch\", \"size\": \"1/4-20 UNC\", \"length\": 25.4}]]",
    "[[\"parts.resize\", {\"component\": 1, \"thread\": \"modeled\"}]]", "`thread` is for a part with a metric thread: this one has none (parts.library: threads)",
    "", "",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_cap_screw_inch\", \"size\": \"1/4-20 UNC\", \"length\": 25.4}]]",
    "[[\"parts.resize\", {\"component\": 1, \"length\": 38.1}]]", "{\"component\": 1, \"name\": \"Hex Cap Screw 1/4-20 UNC x 1-1/2\", \"size\": \"1/4-20 UNC\", \"length\": 38.1}",
    "{\"components\": [\"Hex Cap Screw 1/4-20 UNC x 1-1/2\"], \"occurrences\": [\"Hex Cap Screw 1/4-20 UNC x 1-1/2:1\"], \"features\": [[7, \"Sketch1\", \"sketch\", null, null], [8, \"Extrude1\", \"extrude\", null, [\"Body1\"]], [9, \"Sketch2\", \"sketch\", null, null], [10, \"Revolve1\", \"revolve\", null, null]], \"next_id\": 11, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_cap_screw_inch\", \"size\": \"1/4-20 UNC\", \"length\": 38.1}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20, \"grade\": \"A2\"}], [\"occurrence.copy\", {\"component\": \"SHCS M6x20 A2\", \"translate\": [40, 0, 0]}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M8\"}]]", "{\"component\": 1, \"name\": \"SHCS M8x20 A2\", \"size\": \"M8\", \"length\": 20}",
    "{\"components\": [\"SHCS M8x20 A2\"], \"occurrences\": [\"SHCS M8x20 A2:1\", \"SHCS M8x20 A2:2\"], \"features\": [[9, \"Sketch1\", \"sketch\", null, null], [10, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [11, \"Sketch2\", \"sketch\", null, null], [12, \"Extrude1\", \"extrude\", null, null], [13, \"Thread1\", \"thread\", null, null]], \"next_id\": 14, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"length\": 20.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0, 40.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"washer\", \"size\": \"M6\", \"hardness_class\": \"300 HV\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M8\"}]]", "{\"component\": 1, \"name\": \"Washer M8\", \"size\": \"M8\", \"length\": null}",
    "{\"components\": [\"Washer M8\"], \"occurrences\": [\"Washer M8:1\"], \"features\": [[5, \"Sketch1\", \"sketch\", null, null], [6, \"Revolve1\", \"revolve\", null, [\"Body1\"]]], \"next_id\": 7, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"washer\", \"size\": \"M8\"}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}], [\"occurrence.copy\", {\"component\": \"SHCS M6x20\", \"translate\": [40, 0, 0]}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M8\"}]]", "{\"component\": 1, \"name\": \"SHCS M8x20\", \"size\": \"M8\", \"length\": 20}",
    "{\"components\": [\"SHCS M8x20\"], \"occurrences\": [\"SHCS M8x20:1\", \"SHCS M8x20:2\"], \"features\": [[9, \"Sketch1\", \"sketch\", null, null], [10, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [11, \"Sketch2\", \"sketch\", null, null], [12, \"Extrude1\", \"extrude\", null, null], [13, \"Thread1\", \"thread\", null, null]], \"next_id\": 14, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"length\": 20.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0, 40.0, 0.0, 0.0]",
  ),
  (
    true, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 30, \"at\": [13.3, 15, 44], \"flip\": true}]]",
    "[[\"parts.resize\", {\"component\": 60, \"size\": \"M8\"}]]", "{\"component\": 60, \"name\": \"SHCS M8x20\", \"size\": \"M8\", \"length\": 20}",
    "{\"components\": [\"SHCS M8x20\"], \"occurrences\": [\"SHCS M8x20:1\"], \"features\": [[1, \"Box1\", \"box\", null, null], [2, \"Box2\", \"box\", null, null], [3, \"Box3\", \"box\", null, null], [4, \"Cyl4\", \"cylinder\", null, null], [5, \"Cyl5\", \"cylinder\", null, null], [6, \"Cyl6\", \"cylinder\", null, null], [7, \"Cyl7\", \"cylinder\", null, null], [8, \"Cyl8\", \"cylinder\", null, null], [9, \"Cyl9\", \"cylinder\", null, null], [10, \"Cyl10\", \"cylinder\", null, null], [11, \"Cyl11\", \"cylinder\", null, null], [12, \"Cyl12\", \"cylinder\", null, null], [13, \"Cyl13\", \"cylinder\", null, null], [14, \"Cyl14\", \"cylinder\", null, null], [15, \"Cyl15\", \"cylinder\", null, null], [16, \"Cyl16\", \"cylinder\", null, null], [17, \"Sink\", \"chamfer\", null, null], [18, \"Cyl18\", \"cylinder\", null, null], [19, \"Cyl19\", \"cylinder\", null, null], [20, \"Cyl20\", \"cylinder\", null, null], [21, \"Cyl21\", \"cylinder\", null, null], [22, \"Cyl22\", \"cylinder\", null, null], [23, \"Cyl23\", \"cylinder\", null, null], [24, \"Cyl24\", \"cylinder\", null, null], [25, \"Cyl25\", \"cylinder\", null, null], [26, \"Cyl26\", \"cylinder\", null, null], [27, \"Cyl27\", \"cylinder\", null, null], [28, \"Cyl28\", \"cylinder\", null, null], [68, \"Sketch1\", \"sketch\", null, null], [69, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [70, \"Sketch2\", \"sketch\", null, null], [71, \"Extrude1\", \"extrude\", null, null], [72, \"Thread1\", \"thread\", null, null]], \"next_id\": 73, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"60\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"length\": 20.0}}, \"folders\": null, \"configs\": null}",
    "[10.0, 15.0, 44.0, 0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20, \"name\": \"SCREW_M6x20\"}], [\"component.rename\", {\"component\": \"SCREW_M6x20\", \"name\": \"SCREW_M8x20\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M8\"}]]", "{\"component\": 1, \"name\": \"SCREW_M8x20\", \"size\": \"M8\", \"length\": 20}",
    "{\"components\": [\"SCREW_M8x20\"], \"occurrences\": [\"SCREW_M8x20:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Extrude1\", \"extrude\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"length\": 20.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}], [\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M8\"}]]", "{\"component\": 1, \"name\": \"SHCS M8x20\", \"size\": \"M8\", \"length\": 20}",
    "{\"components\": [\"SHCS M8x20\", \"SHCS M8x20\"], \"occurrences\": [\"SHCS M8x20:2\", \"SHCS M8x20:1\"], \"features\": [[15, \"Sketch1\", \"sketch\", null, null], [16, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [17, \"Sketch2\", \"sketch\", null, null], [18, \"Extrude1\", \"extrude\", null, null], [19, \"Thread1\", \"thread\", null, null], [10, \"Sketch3\", \"sketch\", null, null], [11, \"Revolve2\", \"revolve\", null, null], [12, \"Sketch4\", \"sketch\", null, null], [13, \"Extrude2\", \"extrude\", null, null], [14, \"Thread2\", \"thread\", null, null]], \"next_id\": 20, \"materials\": {\"Body1\": \"Steel\", \"Body2\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"length\": 20.0}, \"8\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"length\": 20.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0, 0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}], [\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"component\": 8, \"size\": \"M6\"}]]", "{\"component\": 8, \"name\": \"SHCS M6x16\", \"size\": \"M6\", \"length\": 16}",
    "{\"components\": [\"SHCS M6x20\", \"SHCS M6x16\"], \"occurrences\": [\"SHCS M6x20:1\", \"SHCS M6x16:1\"], \"features\": [[3, \"Sketch1\", \"sketch\", null, null], [4, \"Revolve1\", \"revolve\", null, null], [5, \"Sketch2\", \"sketch\", null, null], [6, \"Extrude1\", \"extrude\", null, null], [7, \"Thread1\", \"thread\", null, null], [15, \"Sketch3\", \"sketch\", null, null], [16, \"Revolve2\", \"revolve\", null, [\"Body2\"]], [17, \"Sketch4\", \"sketch\", null, null], [18, \"Extrude2\", \"extrude\", null, null], [19, \"Thread2\", \"thread\", null, null]], \"next_id\": 20, \"materials\": {\"Body1\": \"Steel\", \"Body2\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20.0}, \"8\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 16.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0, 0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_bolt\", \"size\": \"M8\", \"length\": 25}], [\"component.paste_new\", {\"component\": \"Hex Bolt M8x25\", \"translate\": [40, 0, 0]}]]",
    "[[\"parts.resize\", {\"component\": 8, \"size\": \"M6\", \"length\": 35}]]",
    "{\"component\": 8, \"name\": \"Hex Bolt M6x35 (2)\", \"size\": \"M6\", \"length\": 35}",
    "{\"components\": [\"Hex Bolt M8x25\", \"Hex Bolt M6x35 (2)\"], \"occurrences\": [\"Hex Bolt M8x25:1\", \"Hex Bolt M6x35 (2):1\"], \"features\": [[3, \"Sketch1\", \"sketch\", null, null], [4, \"Extrude1\", \"extrude\", null, null], [5, \"Sketch2\", \"sketch\", null, null], [6, \"Revolve1\", \"revolve\", null, null], [7, \"Thread1\", \"thread\", null, null], [15, \"Sketch3\", \"sketch\", null, null], [16, \"Extrude2\", \"extrude\", null, [\"Body1 (2)\"]], [17, \"Sketch4\", \"sketch\", null, null], [18, \"Revolve2\", \"revolve\", null, null], [19, \"Thread2\", \"thread\", null, null]], \"next_id\": 20, \"materials\": {\"Body1\": \"Steel\", \"Body1 (2)\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_bolt\", \"size\": \"M8\", \"length\": 25.0}, \"8\": {\"family\": \"hex_bolt\", \"size\": \"M6\", \"length\": 35.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0, 40.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_bolt\", \"size\": \"M8\", \"length\": 25}], [\"component.paste_new\", {\"component\": \"Hex Bolt M8x25\", \"translate\": [40, 0, 0]}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M6\", \"length\": 35}]]",
    "{\"component\": 1, \"name\": \"Hex Bolt M6x35\", \"size\": \"M6\", \"length\": 35}",
    "{\"components\": [\"Hex Bolt M6x35\", \"Hex Bolt M8x25 (2)\"], \"occurrences\": [\"Hex Bolt M6x35:1\", \"Hex Bolt M8x25 (2):1\"], \"features\": [[15, \"Sketch1\", \"sketch\", null, null], [16, \"Extrude1\", \"extrude\", null, [\"Body1\"]], [17, \"Sketch2\", \"sketch\", null, null], [18, \"Revolve1\", \"revolve\", null, null], [19, \"Thread1\", \"thread\", null, null], [10, \"Sketch1 (2)\", \"sketch\", null, null], [11, \"Extrude1 (2)\", \"extrude\", null, null], [12, \"Sketch2 (2)\", \"sketch\", null, null], [13, \"Revolve1 (2)\", \"revolve\", null, null], [14, \"Thread1 (2)\", \"thread\", null, null]], \"next_id\": 20, \"materials\": {\"Body1\": \"Steel\", \"Body1 (2)\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_bolt\", \"size\": \"M6\", \"length\": 35.0}, \"8\": {\"family\": \"hex_bolt\", \"size\": \"M8\", \"length\": 25.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0, 40.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_bolt\", \"size\": \"M8\", \"length\": 25}], [\"component.paste_new\", {\"component\": \"Hex Bolt M8x25\", \"translate\": [40, 0, 0]}], [\"parts.insert\", {\"family\": \"hex_bolt\", \"size\": \"M6\", \"length\": 35}], [\"component.paste_new\", {\"component\": \"Hex Bolt M6x35\", \"translate\": [80, 0, 0]}]]",
    "[[\"parts.resize\", {\"component\": 8, \"size\": \"M6\", \"length\": 35}]]",
    "{\"component\": 8, \"name\": \"Hex Bolt M6x35 (3)\", \"size\": \"M6\", \"length\": 35}",
    "{\"components\": [\"Hex Bolt M8x25\", \"Hex Bolt M6x35 (3)\", \"Hex Bolt M6x35\", \"Hex Bolt M6x35 (2)\"], \"occurrences\": [\"Hex Bolt M8x25:1\", \"Hex Bolt M6x35 (3):1\", \"Hex Bolt M6x35:1\", \"Hex Bolt M6x35 (2):1\"], \"features\": [[3, \"Sketch1\", \"sketch\", null, null], [4, \"Extrude1\", \"extrude\", null, null], [5, \"Sketch2\", \"sketch\", null, null], [6, \"Revolve1\", \"revolve\", null, null], [7, \"Thread1\", \"thread\", null, null], [29, \"Sketch5\", \"sketch\", null, null], [30, \"Extrude3\", \"extrude\", null, [\"Body1 (2)\"]], [31, \"Sketch6\", \"sketch\", null, null], [32, \"Revolve3\", \"revolve\", null, null], [33, \"Thread3\", \"thread\", null, null], [17, \"Sketch3\", \"sketch\", null, null], [18, \"Extrude2\", \"extrude\", null, null], [19, \"Sketch4\", \"sketch\", null, null], [20, \"Revolve2\", \"revolve\", null, null], [21, \"Thread2\", \"thread\", null, null], [24, \"Sketch3 (2)\", \"sketch\", null, null], [25, \"Extrude2 (2)\", \"extrude\", null, null], [26, \"Sketch4 (2)\", \"sketch\", null, null], [27, \"Revolve2 (2)\", \"revolve\", null, null], [28, \"Thread2 (2)\", \"thread\", null, null]], \"next_id\": 34, \"materials\": {\"Body1\": \"Steel\", \"Body1 (2)\": \"Steel\", \"Body2\": \"Steel\", \"Body2 (2)\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_bolt\", \"size\": \"M8\", \"length\": 25.0}, \"8\": {\"family\": \"hex_bolt\", \"size\": \"M6\", \"length\": 35.0}, \"15\": {\"family\": \"hex_bolt\", \"size\": \"M6\", \"length\": 35.0}, \"22\": {\"family\": \"hex_bolt\", \"size\": \"M6\", \"length\": 35.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0, 40.0, 0.0, 0.0, 0.0, 0.0, 0.0, 80.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_bolt\", \"size\": \"M8\", \"length\": 25}], [\"component.paste_new\", {\"component\": \"Hex Bolt M8x25\", \"translate\": [40, 0, 0]}], [\"parts.insert\", {\"family\": \"hex_bolt\", \"size\": \"M6\", \"length\": 35}], [\"component.paste_new\", {\"component\": \"Hex Bolt M6x35\", \"translate\": [80, 0, 0]}]]",
    "[[\"parts.resize\", {\"component\": 8, \"size\": \"M6\", \"length\": 35}], [\"parts.resize\", {\"component\": 8, \"thread\": \"modeled\"}]]",
    "{\"component\": 8, \"name\": \"Hex Bolt M6x35 (3)\", \"size\": \"M6\", \"length\": 35}",
    "{\"components\": [\"Hex Bolt M8x25\", \"Hex Bolt M6x35 (3)\", \"Hex Bolt M6x35\", \"Hex Bolt M6x35 (2)\"], \"occurrences\": [\"Hex Bolt M8x25:1\", \"Hex Bolt M6x35 (3):1\", \"Hex Bolt M6x35:1\", \"Hex Bolt M6x35 (2):1\"], \"features\": [[3, \"Sketch1\", \"sketch\", null, null], [4, \"Extrude1\", \"extrude\", null, null], [5, \"Sketch2\", \"sketch\", null, null], [6, \"Revolve1\", \"revolve\", null, null], [7, \"Thread1\", \"thread\", null, null], [34, \"Sketch5\", \"sketch\", null, null], [35, \"Extrude3\", \"extrude\", null, [\"Body1 (2)\"]], [36, \"Sketch6\", \"sketch\", null, null], [37, \"Revolve3\", \"revolve\", null, null], [38, \"Thread3\", \"thread\", null, null], [17, \"Sketch3\", \"sketch\", null, null], [18, \"Extrude2\", \"extrude\", null, null], [19, \"Sketch4\", \"sketch\", null, null], [20, \"Revolve2\", \"revolve\", null, null], [21, \"Thread2\", \"thread\", null, null], [24, \"Sketch3 (2)\", \"sketch\", null, null], [25, \"Extrude2 (2)\", \"extrude\", null, null], [26, \"Sketch4 (2)\", \"sketch\", null, null], [27, \"Revolve2 (2)\", \"revolve\", null, null], [28, \"Thread2 (2)\", \"thread\", null, null]], \"next_id\": 39, \"materials\": {\"Body1\": \"Steel\", \"Body1 (2)\": \"Steel\", \"Body2\": \"Steel\", \"Body2 (2)\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_bolt\", \"size\": \"M8\", \"length\": 25.0}, \"8\": {\"family\": \"hex_bolt\", \"size\": \"M6\", \"length\": 35.0, \"thread\": \"modeled\"}, \"15\": {\"family\": \"hex_bolt\", \"size\": \"M6\", \"length\": 35.0}, \"22\": {\"family\": \"hex_bolt\", \"size\": \"M6\", \"length\": 35.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0, 40.0, 0.0, 0.0, 0.0, 0.0, 0.0, 80.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_bolt\", \"size\": \"M8\", \"length\": 25}], [\"component.rename\", {\"component\": \"Hex Bolt M8x25\", \"name\": \"Hex Bolt M8x25 (3)(2)\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M6\", \"length\": 35}]]",
    "{\"component\": 1, \"name\": \"Hex Bolt M6x35 (3)(2)\", \"size\": \"M6\", \"length\": 35}",
    "{\"components\": [\"Hex Bolt M6x35 (3)(2)\"], \"occurrences\": [\"Hex Bolt M6x35 (3)(2):1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Extrude1\", \"extrude\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Revolve1\", \"revolve\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_bolt\", \"size\": \"M6\", \"length\": 35.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_bolt\", \"size\": \"M8\", \"length\": 25}], [\"component.rename\", {\"component\": \"Hex Bolt M8x25\", \"name\": \"Hex Bolt M8x25 (custom)\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M6\", \"length\": 35}]]",
    "{\"component\": 1, \"name\": \"Hex Bolt M8x25 (custom)\", \"size\": \"M6\", \"length\": 35}",
    "{\"components\": [\"Hex Bolt M8x25 (custom)\"], \"occurrences\": [\"Hex Bolt M8x25 (custom):1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Extrude1\", \"extrude\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Revolve1\", \"revolve\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_bolt\", \"size\": \"M6\", \"length\": 35.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_bolt\", \"size\": \"M8\", \"length\": 25}], [\"component.rename\", {\"component\": \"Hex Bolt M8x25\", \"name\": \"Hex Bolt M8x25 (2) left\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M6\", \"length\": 35}]]",
    "{\"component\": 1, \"name\": \"Hex Bolt M8x25 (2) left\", \"size\": \"M6\", \"length\": 35}",
    "{\"components\": [\"Hex Bolt M8x25 (2) left\"], \"occurrences\": [\"Hex Bolt M8x25 (2) left:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Extrude1\", \"extrude\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Revolve1\", \"revolve\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_bolt\", \"size\": \"M6\", \"length\": 35.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_bolt\", \"size\": \"M8\", \"length\": 25}], [\"component.rename\", {\"component\": \"Hex Bolt M8x25\", \"name\": \"Hex Bolt M8x250\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M6\", \"length\": 35}]]",
    "{\"component\": 1, \"name\": \"Hex Bolt M8x250\", \"size\": \"M6\", \"length\": 35}",
    "{\"components\": [\"Hex Bolt M8x250\"], \"occurrences\": [\"Hex Bolt M8x250:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Extrude1\", \"extrude\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Revolve1\", \"revolve\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_bolt\", \"size\": \"M6\", \"length\": 35.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_bolt\", \"size\": \"M8\", \"length\": 25}], [\"component.rename\", {\"component\": \"Hex Bolt M8x25\", \"name\": \"Hex Bolt M8x25 (02)\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M6\", \"length\": 35}]]",
    "{\"component\": 1, \"name\": \"Hex Bolt M8x25 (02)\", \"size\": \"M6\", \"length\": 35}",
    "{\"components\": [\"Hex Bolt M8x25 (02)\"], \"occurrences\": [\"Hex Bolt M8x25 (02):1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Extrude1\", \"extrude\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Revolve1\", \"revolve\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_bolt\", \"size\": \"M6\", \"length\": 35.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_bolt\", \"size\": \"M8\", \"length\": 25}], [\"component.rename\", {\"component\": \"Hex Bolt M8x25\", \"name\": \"Hex Bolt M8x25(2)\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M6\", \"length\": 35}]]",
    "{\"component\": 1, \"name\": \"Hex Bolt M8x25(2)\", \"size\": \"M6\", \"length\": 35}",
    "{\"components\": [\"Hex Bolt M8x25(2)\"], \"occurrences\": [\"Hex Bolt M8x25(2):1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Extrude1\", \"extrude\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Revolve1\", \"revolve\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_bolt\", \"size\": \"M6\", \"length\": 35.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_bolt\", \"size\": \"M8\", \"length\": 25}], [\"component.rename\", {\"component\": \"Hex Bolt M8x25\", \"name\": \"Hinge bolt (2)\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M6\", \"length\": 35}]]",
    "{\"component\": 1, \"name\": \"Hinge bolt (2)\", \"size\": \"M6\", \"length\": 35}",
    "{\"components\": [\"Hinge bolt (2)\"], \"occurrences\": [\"Hinge bolt (2):1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Extrude1\", \"extrude\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Revolve1\", \"revolve\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_bolt\", \"size\": \"M6\", \"length\": 35.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    true, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 30, \"at\": [[13.3, 15, 44], [53.3, 15, 44]]}]]",
    "[[\"parts.resize\", {\"component\": 60, \"size\": \"M8\"}]]", "{\"component\": 60, \"name\": \"SHCS M8x20\", \"size\": \"M8\", \"length\": 20}",
    "{\"components\": [\"SHCS M8x20\"], \"occurrences\": [\"SHCS M8x20:1\", \"SHCS M8x20:2\"], \"features\": [[1, \"Box1\", \"box\", null, null], [2, \"Box2\", \"box\", null, null], [3, \"Box3\", \"box\", null, null], [4, \"Cyl4\", \"cylinder\", null, null], [5, \"Cyl5\", \"cylinder\", null, null], [6, \"Cyl6\", \"cylinder\", null, null], [7, \"Cyl7\", \"cylinder\", null, null], [8, \"Cyl8\", \"cylinder\", null, null], [9, \"Cyl9\", \"cylinder\", null, null], [10, \"Cyl10\", \"cylinder\", null, null], [11, \"Cyl11\", \"cylinder\", null, null], [12, \"Cyl12\", \"cylinder\", null, null], [13, \"Cyl13\", \"cylinder\", null, null], [14, \"Cyl14\", \"cylinder\", null, null], [15, \"Cyl15\", \"cylinder\", null, null], [16, \"Cyl16\", \"cylinder\", null, null], [17, \"Sink\", \"chamfer\", null, null], [18, \"Cyl18\", \"cylinder\", null, null], [19, \"Cyl19\", \"cylinder\", null, null], [20, \"Cyl20\", \"cylinder\", null, null], [21, \"Cyl21\", \"cylinder\", null, null], [22, \"Cyl22\", \"cylinder\", null, null], [23, \"Cyl23\", \"cylinder\", null, null], [24, \"Cyl24\", \"cylinder\", null, null], [25, \"Cyl25\", \"cylinder\", null, null], [26, \"Cyl26\", \"cylinder\", null, null], [27, \"Cyl27\", \"cylinder\", null, null], [28, \"Cyl28\", \"cylinder\", null, null], [70, \"Sketch1\", \"sketch\", null, null], [71, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [72, \"Sketch2\", \"sketch\", null, null], [73, \"Extrude1\", \"extrude\", null, null], [74, \"Thread1\", \"thread\", null, null]], \"next_id\": 75, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"60\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"length\": 20.0}}, \"folders\": null, \"configs\": null}",
    "[10.0, 15.0, 44.0, 50.0, 15.0, 44.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]",
  ),
  (
    true, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 30, \"at\": [[13.3, 15, 44], [53.3, 15, 44]]}]]",
    "[[\"parts.resize\", {\"component\": 60, \"size\": \"M5\", \"length\": 25}]]",
    "{\"component\": 60, \"name\": \"SHCS M5x25\", \"size\": \"M5\", \"length\": 25}",
    "{\"components\": [\"SHCS M5x25\"], \"occurrences\": [\"SHCS M5x25:1\", \"SHCS M5x25:2\"], \"features\": [[1, \"Box1\", \"box\", null, null], [2, \"Box2\", \"box\", null, null], [3, \"Box3\", \"box\", null, null], [4, \"Cyl4\", \"cylinder\", null, null], [5, \"Cyl5\", \"cylinder\", null, null], [6, \"Cyl6\", \"cylinder\", null, null], [7, \"Cyl7\", \"cylinder\", null, null], [8, \"Cyl8\", \"cylinder\", null, null], [9, \"Cyl9\", \"cylinder\", null, null], [10, \"Cyl10\", \"cylinder\", null, null], [11, \"Cyl11\", \"cylinder\", null, null], [12, \"Cyl12\", \"cylinder\", null, null], [13, \"Cyl13\", \"cylinder\", null, null], [14, \"Cyl14\", \"cylinder\", null, null], [15, \"Cyl15\", \"cylinder\", null, null], [16, \"Cyl16\", \"cylinder\", null, null], [17, \"Sink\", \"chamfer\", null, null], [18, \"Cyl18\", \"cylinder\", null, null], [19, \"Cyl19\", \"cylinder\", null, null], [20, \"Cyl20\", \"cylinder\", null, null], [21, \"Cyl21\", \"cylinder\", null, null], [22, \"Cyl22\", \"cylinder\", null, null], [23, \"Cyl23\", \"cylinder\", null, null], [24, \"Cyl24\", \"cylinder\", null, null], [25, \"Cyl25\", \"cylinder\", null, null], [26, \"Cyl26\", \"cylinder\", null, null], [27, \"Cyl27\", \"cylinder\", null, null], [28, \"Cyl28\", \"cylinder\", null, null], [70, \"Sketch1\", \"sketch\", null, null], [71, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [72, \"Sketch2\", \"sketch\", null, null], [73, \"Extrude1\", \"extrude\", null, null], [74, \"Thread1\", \"thread\", null, null]], \"next_id\": 75, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"60\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M5\", \"length\": 25.0}}, \"folders\": null, \"configs\": null}",
    "[10.0, 15.0, 44.0, 50.0, 15.0, 44.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]",
  ),
  (
    true, "[[\"parts.insert\", {\"family\": \"countersunk_socket_screw\", \"size\": \"M5\", \"length\": 30, \"at\": [93.3, 15, 41]}]]",
    "[[\"parts.resize\", {\"component\": 60, \"size\": \"M6\", \"length\": 30}]]",
    "{\"component\": 60, \"name\": \"CSK M6x30\", \"size\": \"M6\", \"length\": 30}",
    "{\"components\": [\"CSK M6x30\"], \"occurrences\": [\"CSK M6x30:1\"], \"features\": [[1, \"Box1\", \"box\", null, null], [2, \"Box2\", \"box\", null, null], [3, \"Box3\", \"box\", null, null], [4, \"Cyl4\", \"cylinder\", null, null], [5, \"Cyl5\", \"cylinder\", null, null], [6, \"Cyl6\", \"cylinder\", null, null], [7, \"Cyl7\", \"cylinder\", null, null], [8, \"Cyl8\", \"cylinder\", null, null], [9, \"Cyl9\", \"cylinder\", null, null], [10, \"Cyl10\", \"cylinder\", null, null], [11, \"Cyl11\", \"cylinder\", null, null], [12, \"Cyl12\", \"cylinder\", null, null], [13, \"Cyl13\", \"cylinder\", null, null], [14, \"Cyl14\", \"cylinder\", null, null], [15, \"Cyl15\", \"cylinder\", null, null], [16, \"Cyl16\", \"cylinder\", null, null], [17, \"Sink\", \"chamfer\", null, null], [18, \"Cyl18\", \"cylinder\", null, null], [19, \"Cyl19\", \"cylinder\", null, null], [20, \"Cyl20\", \"cylinder\", null, null], [21, \"Cyl21\", \"cylinder\", null, null], [22, \"Cyl22\", \"cylinder\", null, null], [23, \"Cyl23\", \"cylinder\", null, null], [24, \"Cyl24\", \"cylinder\", null, null], [25, \"Cyl25\", \"cylinder\", null, null], [26, \"Cyl26\", \"cylinder\", null, null], [27, \"Cyl27\", \"cylinder\", null, null], [28, \"Cyl28\", \"cylinder\", null, null], [68, \"Sketch1\", \"sketch\", null, null], [69, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [70, \"Sketch2\", \"sketch\", null, null], [71, \"Extrude1\", \"extrude\", null, null], [72, \"Thread1\", \"thread\", null, null]], \"next_id\": 73, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"60\": {\"family\": \"countersunk_socket_screw\", \"size\": \"M6\", \"length\": 30.0}}, \"folders\": null, \"configs\": null}",
    "[90.0, 15.0, 44.42, 0.0, 0.0, -3.42]",
  ),
  (
    true, "[[\"parts.insert\", {\"family\": \"countersunk_socket_screw\", \"size\": \"M6\", \"length\": 30, \"at\": [93.3, 15, 41]}]]",
    "[[\"parts.resize\", {\"component\": 60, \"size\": \"M5\", \"length\": 30}]]",
    "{\"component\": 60, \"name\": \"CSK M5x30\", \"size\": \"M5\", \"length\": 30}",
    "{\"components\": [\"CSK M5x30\"], \"occurrences\": [\"CSK M5x30:1\"], \"features\": [[1, \"Box1\", \"box\", null, null], [2, \"Box2\", \"box\", null, null], [3, \"Box3\", \"box\", null, null], [4, \"Cyl4\", \"cylinder\", null, null], [5, \"Cyl5\", \"cylinder\", null, null], [6, \"Cyl6\", \"cylinder\", null, null], [7, \"Cyl7\", \"cylinder\", null, null], [8, \"Cyl8\", \"cylinder\", null, null], [9, \"Cyl9\", \"cylinder\", null, null], [10, \"Cyl10\", \"cylinder\", null, null], [11, \"Cyl11\", \"cylinder\", null, null], [12, \"Cyl12\", \"cylinder\", null, null], [13, \"Cyl13\", \"cylinder\", null, null], [14, \"Cyl14\", \"cylinder\", null, null], [15, \"Cyl15\", \"cylinder\", null, null], [16, \"Cyl16\", \"cylinder\", null, null], [17, \"Sink\", \"chamfer\", null, null], [18, \"Cyl18\", \"cylinder\", null, null], [19, \"Cyl19\", \"cylinder\", null, null], [20, \"Cyl20\", \"cylinder\", null, null], [21, \"Cyl21\", \"cylinder\", null, null], [22, \"Cyl22\", \"cylinder\", null, null], [23, \"Cyl23\", \"cylinder\", null, null], [24, \"Cyl24\", \"cylinder\", null, null], [25, \"Cyl25\", \"cylinder\", null, null], [26, \"Cyl26\", \"cylinder\", null, null], [27, \"Cyl27\", \"cylinder\", null, null], [28, \"Cyl28\", \"cylinder\", null, null], [68, \"Sketch1\", \"sketch\", null, null], [69, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [70, \"Sketch2\", \"sketch\", null, null], [71, \"Extrude1\", \"extrude\", null, null], [72, \"Thread1\", \"thread\", null, null]], \"next_id\": 73, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"60\": {\"family\": \"countersunk_socket_screw\", \"size\": \"M5\", \"length\": 30.0}}, \"folders\": null, \"configs\": null}",
    "[90.0, 15.0, 43.3, 0.0, 0.0, -2.3]",
  ),
  (
    true, "[[\"parts.insert\", {\"family\": \"countersunk_socket_screw\", \"size\": \"M6\", \"length\": 30, \"at\": [93.3, 15, 41]}]]",
    "[[\"parts.resize\", {\"component\": 60, \"size\": \"M8\", \"length\": 30}]]",
    "{\"component\": 60, \"name\": \"CSK M8x30\", \"size\": \"M8\", \"length\": 30}",
    "{\"components\": [\"CSK M8x30\"], \"occurrences\": [\"CSK M8x30:1\"], \"features\": [[1, \"Box1\", \"box\", null, null], [2, \"Box2\", \"box\", null, null], [3, \"Box3\", \"box\", null, null], [4, \"Cyl4\", \"cylinder\", null, null], [5, \"Cyl5\", \"cylinder\", null, null], [6, \"Cyl6\", \"cylinder\", null, null], [7, \"Cyl7\", \"cylinder\", null, null], [8, \"Cyl8\", \"cylinder\", null, null], [9, \"Cyl9\", \"cylinder\", null, null], [10, \"Cyl10\", \"cylinder\", null, null], [11, \"Cyl11\", \"cylinder\", null, null], [12, \"Cyl12\", \"cylinder\", null, null], [13, \"Cyl13\", \"cylinder\", null, null], [14, \"Cyl14\", \"cylinder\", null, null], [15, \"Cyl15\", \"cylinder\", null, null], [16, \"Cyl16\", \"cylinder\", null, null], [17, \"Sink\", \"chamfer\", null, null], [18, \"Cyl18\", \"cylinder\", null, null], [19, \"Cyl19\", \"cylinder\", null, null], [20, \"Cyl20\", \"cylinder\", null, null], [21, \"Cyl21\", \"cylinder\", null, null], [22, \"Cyl22\", \"cylinder\", null, null], [23, \"Cyl23\", \"cylinder\", null, null], [24, \"Cyl24\", \"cylinder\", null, null], [25, \"Cyl25\", \"cylinder\", null, null], [26, \"Cyl26\", \"cylinder\", null, null], [27, \"Cyl27\", \"cylinder\", null, null], [28, \"Cyl28\", \"cylinder\", null, null], [68, \"Sketch1\", \"sketch\", null, null], [69, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [70, \"Sketch2\", \"sketch\", null, null], [71, \"Extrude1\", \"extrude\", null, null], [72, \"Thread1\", \"thread\", null, null]], \"next_id\": 73, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"60\": {\"family\": \"countersunk_socket_screw\", \"size\": \"M8\", \"length\": 30.0}}, \"folders\": null, \"configs\": null}",
    "[90.0, 15.0, 46.66, 0.0, 0.0, -5.66]",
  ),
  (
    true, "[[\"parts.insert\", {\"family\": \"countersunk_socket_screw\", \"size\": \"M6\", \"length\": 30, \"at\": [20, 5, 44]}]]",
    "[[\"parts.resize\", {\"component\": 60, \"size\": \"M8\", \"length\": 30}]]",
    "{\"component\": 60, \"name\": \"CSK M8x30\", \"size\": \"M8\", \"length\": 30}",
    "{\"components\": [\"CSK M8x30\"], \"occurrences\": [\"CSK M8x30:1\"], \"features\": [[1, \"Box1\", \"box\", null, null], [2, \"Box2\", \"box\", null, null], [3, \"Box3\", \"box\", null, null], [4, \"Cyl4\", \"cylinder\", null, null], [5, \"Cyl5\", \"cylinder\", null, null], [6, \"Cyl6\", \"cylinder\", null, null], [7, \"Cyl7\", \"cylinder\", null, null], [8, \"Cyl8\", \"cylinder\", null, null], [9, \"Cyl9\", \"cylinder\", null, null], [10, \"Cyl10\", \"cylinder\", null, null], [11, \"Cyl11\", \"cylinder\", null, null], [12, \"Cyl12\", \"cylinder\", null, null], [13, \"Cyl13\", \"cylinder\", null, null], [14, \"Cyl14\", \"cylinder\", null, null], [15, \"Cyl15\", \"cylinder\", null, null], [16, \"Cyl16\", \"cylinder\", null, null], [17, \"Sink\", \"chamfer\", null, null], [18, \"Cyl18\", \"cylinder\", null, null], [19, \"Cyl19\", \"cylinder\", null, null], [20, \"Cyl20\", \"cylinder\", null, null], [21, \"Cyl21\", \"cylinder\", null, null], [22, \"Cyl22\", \"cylinder\", null, null], [23, \"Cyl23\", \"cylinder\", null, null], [24, \"Cyl24\", \"cylinder\", null, null], [25, \"Cyl25\", \"cylinder\", null, null], [26, \"Cyl26\", \"cylinder\", null, null], [27, \"Cyl27\", \"cylinder\", null, null], [28, \"Cyl28\", \"cylinder\", null, null], [68, \"Sketch1\", \"sketch\", null, null], [69, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [70, \"Sketch2\", \"sketch\", null, null], [71, \"Extrude1\", \"extrude\", null, null], [72, \"Thread1\", \"thread\", null, null]], \"next_id\": 73, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"60\": {\"family\": \"countersunk_socket_screw\", \"size\": \"M8\", \"length\": 30.0}}, \"folders\": null, \"configs\": null}",
    "[20.0, 5.0, 48.96, 0.0, 0.0, -4.96]",
  ),
  (
    true, "[[\"parts.insert\", {\"family\": \"wood_screw\", \"size\": \"4\", \"length\": 30, \"at\": [93.3, 15, 41]}]]",
    "[[\"parts.resize\", {\"component\": 60, \"size\": \"3.5\", \"length\": 30}]]",
    "{\"component\": 60, \"name\": \"Wood Screw 3.5x30\", \"size\": \"3.5\", \"length\": 30}",
    "{\"components\": [\"Wood Screw 3.5x30\"], \"occurrences\": [\"Wood Screw 3.5x30:1\"], \"features\": [[1, \"Box1\", \"box\", null, null], [2, \"Box2\", \"box\", null, null], [3, \"Box3\", \"box\", null, null], [4, \"Cyl4\", \"cylinder\", null, null], [5, \"Cyl5\", \"cylinder\", null, null], [6, \"Cyl6\", \"cylinder\", null, null], [7, \"Cyl7\", \"cylinder\", null, null], [8, \"Cyl8\", \"cylinder\", null, null], [9, \"Cyl9\", \"cylinder\", null, null], [10, \"Cyl10\", \"cylinder\", null, null], [11, \"Cyl11\", \"cylinder\", null, null], [12, \"Cyl12\", \"cylinder\", null, null], [13, \"Cyl13\", \"cylinder\", null, null], [14, \"Cyl14\", \"cylinder\", null, null], [15, \"Cyl15\", \"cylinder\", null, null], [16, \"Cyl16\", \"cylinder\", null, null], [17, \"Sink\", \"chamfer\", null, null], [18, \"Cyl18\", \"cylinder\", null, null], [19, \"Cyl19\", \"cylinder\", null, null], [20, \"Cyl20\", \"cylinder\", null, null], [21, \"Cyl21\", \"cylinder\", null, null], [22, \"Cyl22\", \"cylinder\", null, null], [23, \"Cyl23\", \"cylinder\", null, null], [24, \"Cyl24\", \"cylinder\", null, null], [25, \"Cyl25\", \"cylinder\", null, null], [26, \"Cyl26\", \"cylinder\", null, null], [27, \"Cyl27\", \"cylinder\", null, null], [28, \"Cyl28\", \"cylinder\", null, null], [65, \"Sketch1\", \"sketch\", null, null], [66, \"Revolve1\", \"revolve\", null, [\"Body1\"]]], \"next_id\": 67, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"60\": {\"family\": \"wood_screw\", \"size\": \"3.5\", \"length\": 30.0}}, \"folders\": null, \"configs\": null}",
    "[90.0, 15.0, 41.38, 0.0, 0.0, -0.38]",
  ),
  (
    true, "[[\"parts.insert\", {\"family\": \"wood_screw\", \"size\": \"4\", \"length\": 30, \"at\": [93.3, 15, 41]}]]",
    "[[\"parts.resize\", {\"component\": 60, \"size\": \"5\", \"length\": 30}]]",
    "{\"component\": 60, \"name\": \"Wood Screw 5x30\", \"size\": \"5\", \"length\": 30}",
    "{\"components\": [\"Wood Screw 5x30\"], \"occurrences\": [\"Wood Screw 5x30:1\"], \"features\": [[1, \"Box1\", \"box\", null, null], [2, \"Box2\", \"box\", null, null], [3, \"Box3\", \"box\", null, null], [4, \"Cyl4\", \"cylinder\", null, null], [5, \"Cyl5\", \"cylinder\", null, null], [6, \"Cyl6\", \"cylinder\", null, null], [7, \"Cyl7\", \"cylinder\", null, null], [8, \"Cyl8\", \"cylinder\", null, null], [9, \"Cyl9\", \"cylinder\", null, null], [10, \"Cyl10\", \"cylinder\", null, null], [11, \"Cyl11\", \"cylinder\", null, null], [12, \"Cyl12\", \"cylinder\", null, null], [13, \"Cyl13\", \"cylinder\", null, null], [14, \"Cyl14\", \"cylinder\", null, null], [15, \"Cyl15\", \"cylinder\", null, null], [16, \"Cyl16\", \"cylinder\", null, null], [17, \"Sink\", \"chamfer\", null, null], [18, \"Cyl18\", \"cylinder\", null, null], [19, \"Cyl19\", \"cylinder\", null, null], [20, \"Cyl20\", \"cylinder\", null, null], [21, \"Cyl21\", \"cylinder\", null, null], [22, \"Cyl22\", \"cylinder\", null, null], [23, \"Cyl23\", \"cylinder\", null, null], [24, \"Cyl24\", \"cylinder\", null, null], [25, \"Cyl25\", \"cylinder\", null, null], [26, \"Cyl26\", \"cylinder\", null, null], [27, \"Cyl27\", \"cylinder\", null, null], [28, \"Cyl28\", \"cylinder\", null, null], [65, \"Sketch1\", \"sketch\", null, null], [66, \"Revolve1\", \"revolve\", null, [\"Body1\"]]], \"next_id\": 67, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"60\": {\"family\": \"wood_screw\", \"size\": \"5\", \"length\": 30.0}}, \"folders\": null, \"configs\": null}",
    "[90.0, 15.0, 42.7, 0.0, 0.0, -1.7]",
  ),
  (
    true, "[[\"parts.insert\", {\"family\": \"countersunk_socket_screw\", \"size\": \"M6\", \"length\": 30, \"at\": [93.3, 15, 41]}]]",
    "[[\"parts.resize\", {\"component\": 60, \"length\": 40}]]", "{\"component\": 60, \"name\": \"CSK M6x40\", \"size\": \"M6\", \"length\": 40}",
    "{\"components\": [\"CSK M6x40\"], \"occurrences\": [\"CSK M6x40:1\"], \"features\": [[1, \"Box1\", \"box\", null, null], [2, \"Box2\", \"box\", null, null], [3, \"Box3\", \"box\", null, null], [4, \"Cyl4\", \"cylinder\", null, null], [5, \"Cyl5\", \"cylinder\", null, null], [6, \"Cyl6\", \"cylinder\", null, null], [7, \"Cyl7\", \"cylinder\", null, null], [8, \"Cyl8\", \"cylinder\", null, null], [9, \"Cyl9\", \"cylinder\", null, null], [10, \"Cyl10\", \"cylinder\", null, null], [11, \"Cyl11\", \"cylinder\", null, null], [12, \"Cyl12\", \"cylinder\", null, null], [13, \"Cyl13\", \"cylinder\", null, null], [14, \"Cyl14\", \"cylinder\", null, null], [15, \"Cyl15\", \"cylinder\", null, null], [16, \"Cyl16\", \"cylinder\", null, null], [17, \"Sink\", \"chamfer\", null, null], [18, \"Cyl18\", \"cylinder\", null, null], [19, \"Cyl19\", \"cylinder\", null, null], [20, \"Cyl20\", \"cylinder\", null, null], [21, \"Cyl21\", \"cylinder\", null, null], [22, \"Cyl22\", \"cylinder\", null, null], [23, \"Cyl23\", \"cylinder\", null, null], [24, \"Cyl24\", \"cylinder\", null, null], [25, \"Cyl25\", \"cylinder\", null, null], [26, \"Cyl26\", \"cylinder\", null, null], [27, \"Cyl27\", \"cylinder\", null, null], [28, \"Cyl28\", \"cylinder\", null, null], [68, \"Sketch1\", \"sketch\", null, null], [69, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [70, \"Sketch2\", \"sketch\", null, null], [71, \"Extrude1\", \"extrude\", null, null], [72, \"Thread1\", \"thread\", null, null]], \"next_id\": 73, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"60\": {\"family\": \"countersunk_socket_screw\", \"size\": \"M6\", \"length\": 40.0}}, \"folders\": null, \"configs\": null}",
    "[90.0, 15.0, 44.42, 0.0, 0.0, -3.42]",
  ),
  (
    true, "[[\"parts.insert\", {\"family\": \"countersunk_socket_screw\", \"size\": \"M5\", \"length\": 30, \"at\": [93.3, 15, 41]}]]",
    "[[\"parts.resize\", {\"component\": 60, \"size\": \"M6\", \"length\": 30}], [\"parts.resize\", {\"component\": 60, \"size\": \"M5\", \"length\": 30}]]",
    "{\"component\": 60, \"name\": \"CSK M5x30\", \"size\": \"M5\", \"length\": 30}",
    "{\"components\": [\"CSK M5x30\"], \"occurrences\": [\"CSK M5x30:1\"], \"features\": [[1, \"Box1\", \"box\", null, null], [2, \"Box2\", \"box\", null, null], [3, \"Box3\", \"box\", null, null], [4, \"Cyl4\", \"cylinder\", null, null], [5, \"Cyl5\", \"cylinder\", null, null], [6, \"Cyl6\", \"cylinder\", null, null], [7, \"Cyl7\", \"cylinder\", null, null], [8, \"Cyl8\", \"cylinder\", null, null], [9, \"Cyl9\", \"cylinder\", null, null], [10, \"Cyl10\", \"cylinder\", null, null], [11, \"Cyl11\", \"cylinder\", null, null], [12, \"Cyl12\", \"cylinder\", null, null], [13, \"Cyl13\", \"cylinder\", null, null], [14, \"Cyl14\", \"cylinder\", null, null], [15, \"Cyl15\", \"cylinder\", null, null], [16, \"Cyl16\", \"cylinder\", null, null], [17, \"Sink\", \"chamfer\", null, null], [18, \"Cyl18\", \"cylinder\", null, null], [19, \"Cyl19\", \"cylinder\", null, null], [20, \"Cyl20\", \"cylinder\", null, null], [21, \"Cyl21\", \"cylinder\", null, null], [22, \"Cyl22\", \"cylinder\", null, null], [23, \"Cyl23\", \"cylinder\", null, null], [24, \"Cyl24\", \"cylinder\", null, null], [25, \"Cyl25\", \"cylinder\", null, null], [26, \"Cyl26\", \"cylinder\", null, null], [27, \"Cyl27\", \"cylinder\", null, null], [28, \"Cyl28\", \"cylinder\", null, null], [73, \"Sketch1\", \"sketch\", null, null], [74, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [75, \"Sketch2\", \"sketch\", null, null], [76, \"Extrude1\", \"extrude\", null, null], [77, \"Thread1\", \"thread\", null, null]], \"next_id\": 78, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"60\": {\"family\": \"countersunk_socket_screw\", \"size\": \"M5\", \"length\": 30.0}}, \"folders\": null, \"configs\": null}",
    "[90.0, 15.0, 43.3, 0.0, 0.0, -2.3]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"washer\", \"size\": \"M6\", \"hardness_class\": \"200 HV\"}], [\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20, \"property_class\": \"10.9\", \"point\": [0, 0, 1.6]}]]",
    "[[\"parts.resize\", {\"component\": 5, \"size\": \"M8\"}]]", "{\"component\": 5, \"name\": \"SHCS M8x20\", \"size\": \"M8\", \"length\": 20}",
    "{\"components\": [\"Washer M6\", \"SHCS M8x20\"], \"occurrences\": [\"Washer M6:1\", \"SHCS M8x20:1\"], \"features\": [[3, \"Sketch1\", \"sketch\", null, null], [4, \"Revolve1\", \"revolve\", null, null], [12, \"Sketch2\", \"sketch\", null, null], [13, \"Revolve2\", \"revolve\", null, [\"Body2\"]], [14, \"Sketch3\", \"sketch\", null, null], [15, \"Extrude1\", \"extrude\", null, null], [16, \"Thread1\", \"thread\", null, null]], \"next_id\": 17, \"materials\": {\"Body1\": \"Steel\", \"Body2\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"washer\", \"size\": \"M6\"}, \"5\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"length\": 20.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0, 0.0, 0.0, 1.6]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M10\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M12\"}]]", "{\"component\": 1, \"name\": \"SHCS M12x30\", \"size\": \"M12\", \"length\": 30}",
    "{\"components\": [\"SHCS M12x30\"], \"occurrences\": [\"SHCS M12x30:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Extrude1\", \"extrude\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M12\", \"length\": 30.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"button_head_cap_screw\", \"size\": \"M3\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M4\"}]]", "{\"component\": 1, \"name\": \"BHCS M4x10\", \"size\": \"M4\", \"length\": 10}",
    "{\"components\": [\"BHCS M4x10\"], \"occurrences\": [\"BHCS M4x10:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Extrude1\", \"extrude\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"button_head_cap_screw\", \"size\": \"M4\", \"length\": 10.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"countersunk_socket_screw\", \"size\": \"M3\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M4\"}]]", "{\"component\": 1, \"name\": \"CSK M4x10\", \"size\": \"M4\", \"length\": 10}",
    "{\"components\": [\"CSK M4x10\"], \"occurrences\": [\"CSK M4x10:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Extrude1\", \"extrude\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"countersunk_socket_screw\", \"size\": \"M4\", \"length\": 10.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"pan_head_screw\", \"size\": \"M4\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M5\"}]]", "{\"component\": 1, \"name\": \"Pan Head M5x16\", \"size\": \"M5\", \"length\": 16}",
    "{\"components\": [\"Pan Head M5x16\"], \"occurrences\": [\"Pan Head M5x16:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Extrude1\", \"extrude\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"pan_head_screw\", \"size\": \"M5\", \"length\": 16.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_bolt\", \"size\": \"M10\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M12\"}]]", "{\"component\": 1, \"name\": \"Hex Bolt M12x30\", \"size\": \"M12\", \"length\": 30}",
    "{\"components\": [\"Hex Bolt M12x30\"], \"occurrences\": [\"Hex Bolt M12x30:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Extrude1\", \"extrude\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Revolve1\", \"revolve\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_bolt\", \"size\": \"M12\", \"length\": 30.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_nut\", \"size\": \"M10\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M12\"}]]", "{\"component\": 1, \"name\": \"Hex Nut M12\", \"size\": \"M12\", \"length\": null}",
    "{\"components\": [\"Hex Nut M12\"], \"occurrences\": [\"Hex Nut M12:1\"], \"features\": [[9, \"Sketch1\", \"sketch\", null, null], [10, \"Extrude1\", \"extrude\", null, [\"Body1\"]], [11, \"Cylinder1\", \"cylinder\", null, null], [12, \"Sketch2\", \"sketch\", null, null], [13, \"Revolve1\", \"revolve\", null, null], [14, \"Thread1\", \"thread\", null, null]], \"next_id\": 15, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_nut\", \"size\": \"M12\"}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_nut_thin\", \"size\": \"M16\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M18\"}]]", "{\"component\": 1, \"name\": \"Thin Hex Nut M18\", \"size\": \"M18\", \"length\": null}",
    "{\"components\": [\"Thin Hex Nut M18\"], \"occurrences\": [\"Thin Hex Nut M18:1\"], \"features\": [[9, \"Sketch1\", \"sketch\", null, null], [10, \"Extrude1\", \"extrude\", null, [\"Body1\"]], [11, \"Cylinder1\", \"cylinder\", null, null], [12, \"Sketch2\", \"sketch\", null, null], [13, \"Revolve1\", \"revolve\", null, null], [14, \"Thread1\", \"thread\", null, null]], \"next_id\": 15, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_nut_thin\", \"size\": \"M18\"}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"washer\", \"size\": \"M10\"}]]", "[[\"parts.resize\", {\"component\": 1, \"size\": \"M12\"}]]",
    "{\"component\": 1, \"name\": \"Washer M12\", \"size\": \"M12\", \"length\": null}",
    "{\"components\": [\"Washer M12\"], \"occurrences\": [\"Washer M12:1\"], \"features\": [[5, \"Sketch1\", \"sketch\", null, null], [6, \"Revolve1\", \"revolve\", null, [\"Body1\"]]], \"next_id\": 7, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"washer\", \"size\": \"M12\"}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"washer_narrow\", \"size\": \"M10\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M12\"}]]", "{\"component\": 1, \"name\": \"Narrow Washer M12\", \"size\": \"M12\", \"length\": null}",
    "{\"components\": [\"Narrow Washer M12\"], \"occurrences\": [\"Narrow Washer M12:1\"], \"features\": [[5, \"Sketch1\", \"sketch\", null, null], [6, \"Revolve1\", \"revolve\", null, [\"Body1\"]]], \"next_id\": 7, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"washer_narrow\", \"size\": \"M12\"}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"set_screw\", \"size\": \"M3\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M4\"}]]", "{\"component\": 1, \"name\": \"Set Screw M4x4\", \"size\": \"M4\", \"length\": 4}",
    "{\"components\": [\"Set Screw M4x4\"], \"occurrences\": [\"Set Screw M4x4:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Extrude1\", \"extrude\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"set_screw\", \"size\": \"M4\", \"length\": 4.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"set_screw_cone\", \"size\": \"M6\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M8\"}]]", "{\"component\": 1, \"name\": \"Set Screw M8x8\", \"size\": \"M8\", \"length\": 8}",
    "{\"components\": [\"Set Screw M8x8\"], \"occurrences\": [\"Set Screw M8x8:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Extrude1\", \"extrude\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"set_screw_cone\", \"size\": \"M8\", \"length\": 8.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"set_screw_dog\", \"size\": \"M6\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M8\"}]]", "{\"component\": 1, \"name\": \"Set Screw M8x8\", \"size\": \"M8\", \"length\": 8}",
    "{\"components\": [\"Set Screw M8x8\"], \"occurrences\": [\"Set Screw M8x8:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Extrude1\", \"extrude\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"set_screw_dog\", \"size\": \"M8\", \"length\": 8.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"shoulder_screw\", \"size\": \"10\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"12\"}]]", "{\"component\": 1, \"name\": \"Shoulder Screw 12x30\", \"size\": \"12\", \"length\": 30}",
    "{\"components\": [\"Shoulder Screw 12x30\"], \"occurrences\": [\"Shoulder Screw 12x30:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Extrude1\", \"extrude\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"shoulder_screw\", \"size\": \"12\", \"length\": 30.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"dowel_pin\", \"size\": \"6\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"8\"}]]", "{\"component\": 1, \"name\": \"Dowel Pin 8x35\", \"size\": \"8\", \"length\": 35}",
    "{\"components\": [\"Dowel Pin 8x35\"], \"occurrences\": [\"Dowel Pin 8x35:1\"], \"features\": [[5, \"Sketch1\", \"sketch\", null, null], [6, \"Revolve1\", \"revolve\", null, [\"Body1\"]]], \"next_id\": 7, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"dowel_pin\", \"size\": \"8\", \"length\": 35.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"parallel_pin_unhardened\", \"size\": \"6\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"8\"}]]", "{\"component\": 1, \"name\": \"Dowel Pin 8x32\", \"size\": \"8\", \"length\": 32}",
    "{\"components\": [\"Dowel Pin 8x32\"], \"occurrences\": [\"Dowel Pin 8x32:1\"], \"features\": [[5, \"Sketch1\", \"sketch\", null, null], [6, \"Revolve1\", \"revolve\", null, [\"Body1\"]]], \"next_id\": 7, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"parallel_pin_unhardened\", \"size\": \"8\", \"length\": 32.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"bearing\", \"size\": \"688\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"689\"}]]", "{\"component\": 1, \"name\": \"Bearing 689\", \"size\": \"689\", \"length\": null}",
    "{\"components\": [\"Bearing 689\"], \"occurrences\": [\"Bearing 689:1\"], \"features\": [[5, \"Sketch1\", \"sketch\", null, null], [6, \"Revolve1\", \"revolve\", null, [\"Body1\"]]], \"next_id\": 7, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"bearing\", \"size\": \"689\"}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"wood_screw\", \"size\": \"4.5\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"5\"}]]", "{\"component\": 1, \"name\": \"Wood Screw 5x16\", \"size\": \"5\", \"length\": 16}",
    "{\"components\": [\"Wood Screw 5x16\"], \"occurrences\": [\"Wood Screw 5x16:1\"], \"features\": [[5, \"Sketch1\", \"sketch\", null, null], [6, \"Revolve1\", \"revolve\", null, [\"Body1\"]]], \"next_id\": 7, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"wood_screw\", \"size\": \"5\", \"length\": 16.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"tee_nut\", \"size\": \"M6\"}]]", "[[\"parts.resize\", {\"component\": 1, \"size\": \"M8\"}]]",
    "{\"component\": 1, \"name\": \"Tee Nut M8x12.75\", \"size\": \"M8\", \"length\": 12.75}",
    "{\"components\": [\"Tee Nut M8x12.75\"], \"occurrences\": [\"Tee Nut M8x12.75:1\"], \"features\": [[6, \"Sketch1\", \"sketch\", null, null], [7, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [8, \"Thread1\", \"thread\", null, null]], \"next_id\": 9, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"tee_nut\", \"size\": \"M8\", \"length\": 12.75}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_bolt_gost\", \"size\": \"M20\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M22\"}]]", "{\"component\": 1, \"name\": \"Hex Bolt M22x55\", \"size\": \"M22\", \"length\": 55}",
    "{\"components\": [\"Hex Bolt M22x55\"], \"occurrences\": [\"Hex Bolt M22x55:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Extrude1\", \"extrude\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Revolve1\", \"revolve\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_bolt_gost\", \"size\": \"M22\", \"length\": 55.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw_gost\", \"size\": \"M16\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M18\"}]]", "{\"component\": 1, \"name\": \"SHCS M18x45\", \"size\": \"M18\", \"length\": 45}",
    "{\"components\": [\"SHCS M18x45\"], \"occurrences\": [\"SHCS M18x45:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Extrude1\", \"extrude\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"socket_head_cap_screw_gost\", \"size\": \"M18\", \"length\": 45.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"set_screw_gost\", \"size\": \"M6\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M8\"}]]", "{\"component\": 1, \"name\": \"Set Screw M8x8\", \"size\": \"M8\", \"length\": 8}",
    "{\"components\": [\"Set Screw M8x8\"], \"occurrences\": [\"Set Screw M8x8:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Extrude1\", \"extrude\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"set_screw_gost\", \"size\": \"M8\", \"length\": 8.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_nut_gost\", \"size\": \"M14\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M16\"}]]", "{\"component\": 1, \"name\": \"Hex Nut M16\", \"size\": \"M16\", \"length\": null}",
    "{\"components\": [\"Hex Nut M16\"], \"occurrences\": [\"Hex Nut M16:1\"], \"features\": [[9, \"Sketch1\", \"sketch\", null, null], [10, \"Extrude1\", \"extrude\", null, [\"Body1\"]], [11, \"Cylinder1\", \"cylinder\", null, null], [12, \"Sketch2\", \"sketch\", null, null], [13, \"Revolve1\", \"revolve\", null, null], [14, \"Thread1\", \"thread\", null, null]], \"next_id\": 15, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_nut_gost\", \"size\": \"M16\"}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_nut_thin_gost\", \"size\": \"M12\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M14\"}]]", "{\"component\": 1, \"name\": \"Thin Hex Nut M14\", \"size\": \"M14\", \"length\": null}",
    "{\"components\": [\"Thin Hex Nut M14\"], \"occurrences\": [\"Thin Hex Nut M14:1\"], \"features\": [[9, \"Sketch1\", \"sketch\", null, null], [10, \"Extrude1\", \"extrude\", null, [\"Body1\"]], [11, \"Cylinder1\", \"cylinder\", null, null], [12, \"Sketch2\", \"sketch\", null, null], [13, \"Revolve1\", \"revolve\", null, null], [14, \"Thread1\", \"thread\", null, null]], \"next_id\": 15, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_nut_thin_gost\", \"size\": \"M14\"}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"washer_gost\", \"size\": \"M12\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M14\"}]]", "{\"component\": 1, \"name\": \"Washer M14\", \"size\": \"M14\", \"length\": null}",
    "{\"components\": [\"Washer M14\"], \"occurrences\": [\"Washer M14:1\"], \"features\": [[5, \"Sketch1\", \"sketch\", null, null], [6, \"Revolve1\", \"revolve\", null, [\"Body1\"]]], \"next_id\": 7, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"washer_gost\", \"size\": \"M14\"}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"washer_large_gost\", \"size\": \"M10\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M12\"}]]", "{\"component\": 1, \"name\": \"Large Washer M12\", \"size\": \"M12\", \"length\": null}",
    "{\"components\": [\"Large Washer M12\"], \"occurrences\": [\"Large Washer M12:1\"], \"features\": [[5, \"Sketch1\", \"sketch\", null, null], [6, \"Revolve1\", \"revolve\", null, [\"Body1\"]]], \"next_id\": 7, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"washer_large_gost\", \"size\": \"M12\"}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"dowel_pin_gost\", \"size\": \"6\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"8\"}]]", "{\"component\": 1, \"name\": \"Dowel Pin 8x32\", \"size\": \"8\", \"length\": 32}",
    "{\"components\": [\"Dowel Pin 8x32\"], \"occurrences\": [\"Dowel Pin 8x32:1\"], \"features\": [[5, \"Sketch1\", \"sketch\", null, null], [6, \"Revolve1\", \"revolve\", null, [\"Body1\"]]], \"next_id\": 7, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"dowel_pin_gost\", \"size\": \"8\", \"length\": 32.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_cap_screw_inch\", \"size\": \"1/2-20 UNF\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"5/8-11 UNC\"}]]", "{\"component\": 1, \"name\": \"Hex Cap Screw 5/8-11 UNC x 1-3/4\", \"size\": \"5/8-11 UNC\", \"length\": 44.449999999999996}",
    "{\"components\": [\"Hex Cap Screw 5/8-11 UNC x 1-3/4\"], \"occurrences\": [\"Hex Cap Screw 5/8-11 UNC x 1-3/4:1\"], \"features\": [[7, \"Sketch1\", \"sketch\", null, null], [8, \"Extrude1\", \"extrude\", null, [\"Body1\"]], [9, \"Sketch2\", \"sketch\", null, null], [10, \"Revolve1\", \"revolve\", null, null]], \"next_id\": 11, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_cap_screw_inch\", \"size\": \"5/8-11 UNC\", \"length\": 44.449999999999996}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"hex_nut_inch\", \"size\": \"1/2-20 UNF\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"5/8-11 UNC\"}]]", "{\"component\": 1, \"name\": \"Hex Nut 5/8-11 UNC\", \"size\": \"5/8-11 UNC\", \"length\": null}",
    "{\"components\": [\"Hex Nut 5/8-11 UNC\"], \"occurrences\": [\"Hex Nut 5/8-11 UNC:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Extrude1\", \"extrude\", null, [\"Body1\"]], [10, \"Cylinder1\", \"cylinder\", null, null], [11, \"Sketch2\", \"sketch\", null, null], [12, \"Revolve1\", \"revolve\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"hex_nut_inch\", \"size\": \"5/8-11 UNC\"}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"washer_sae\", \"size\": \"1/2\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"5/8\"}]]", "{\"component\": 1, \"name\": \"SAE Washer 5/8\", \"size\": \"5/8\", \"length\": null}",
    "{\"components\": [\"SAE Washer 5/8\"], \"occurrences\": [\"SAE Washer 5/8:1\"], \"features\": [[5, \"Sketch1\", \"sketch\", null, null], [6, \"Revolve1\", \"revolve\", null, [\"Body1\"]]], \"next_id\": 7, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"washer_sae\", \"size\": \"5/8\"}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"washer_uss\", \"size\": \"1/2\"}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"5/8\"}]]", "{\"component\": 1, \"name\": \"USS Washer 5/8\", \"size\": \"5/8\", \"length\": null}",
    "{\"components\": [\"USS Washer 5/8\"], \"occurrences\": [\"USS Washer 5/8:1\"], \"features\": [[5, \"Sketch1\", \"sketch\", null, null], [6, \"Revolve1\", \"revolve\", null, [\"Body1\"]]], \"next_id\": 7, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"washer_uss\", \"size\": \"5/8\"}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    false, "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20}]]",
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"m6\"}]]", "{\"component\": 1, \"name\": \"SHCS M6x20\", \"size\": \"M6\", \"length\": 20}",
    "{\"components\": [\"SHCS M6x20\"], \"occurrences\": [\"SHCS M6x20:1\"], \"features\": [[8, \"Sketch1\", \"sketch\", null, null], [9, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [10, \"Sketch2\", \"sketch\", null, null], [11, \"Extrude1\", \"extrude\", null, null], [12, \"Thread1\", \"thread\", null, null]], \"next_id\": 13, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
]

///|
fn changed(
  model : @build.Model,
  commands : String,
  reply : String,
  found : String,
  near : String,
) -> Unit raise {
  guard @json.parse(commands) is Array(commands) else { fail(commands) }
  let before = @utf8.decode(model.design.save())
  let mut last = None
  for command in commands {
    guard command is [_, Object(p)] else { fail(command.stringify()) }
    last = Some(@parts.resize(model, p)) catch {
      e => {
        assert_eq(@timeline.said(e), reply)
        assert_eq(@utf8.decode(model.design.save()), before)
        return
      }
    }
  }
  guard last is Some(last) else { fail("nothing to change") }
  @debug.assert_eq(
    Json::object({
      "component": Json::number(last.component.to_double()),
      "name": Json::string(last.name),
      "size": Json::string(last.size),
      "length": last.length.map_or(Json::null(), l => Json::number(l)),
    }),
    @json.parse(reply),
  )
  let (mine, places) = looked_at(model)
  guard (mine, @json.parse(found)) is (Object(mine), Object(found)) else {
    fail(reply)
  }
  for key, want in found {
    let have = mine.get(key).unwrap_or(Json::null())
    if have != want {
      fail("\{reply}: \{key} \{have.stringify()}, not \{want.stringify()}")
    }
  }
  guard @json.parse(near) is Array(near) else { fail(near) }
  assert_eq(places.length(), near.length())
  for i, x in near {
    guard x is Number(x, ..) && (x - places[i]).abs() < 1.0e-6 else {
      fail("\{reply}: \{places[i]}, not \{x.stringify()}")
    }
  }
}

///|
test "a part gets another size, length or thread in place, as in the app" {
  for row in changes {
    let (on_plate, steps, commands, reply, found, near) = row
    let model = begun(if on_plate { stacked } else { blank() }, steps) catch {
      e => fail("\{steps}: \{@timeline.said(e)}")
    }
    changed(model, commands, reply, found, near)
  }
}

///|
/// Whole designs of the app: a combine that names a copy, steps in a folder, a step that was added
/// to the part, the end marker among the steps, and configurations that suppress them.
let designs : ReadOnlyArray[(String, String, String, String, String)] = [
  (
    (
      #|{"format":"solidcraft/99","name":"combine copy","units":"mm","params":[],"features":[{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[-10.0,-10.0,0.0],"length":"20","width":"20","height":"10","operation":"new_body"},{"id":4,"name":"Sketch1","suppressed":false,"component":2,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"l1.start","pos":[0.0,20.0],"fixed":false},{"id":"l1.end","pos":[2.39,20.0],"fixed":false},{"id":"l2.end","pos":[3.0,19.39],"fixed":false},{"id":"l3.end","pos":[3.0,-0.0],"fixed":false},{"id":"l4.end","pos":[5.0,-0.0],"fixed":false},{"id":"l5.end","pos":[5.0,-5.4],"fixed":false},{"id":"a1.center","pos":[4.399999999999993,-5.400000000000004],"fixed":false},{"id":"a1.start","pos":[4.4,-6.0],"fixed":false},{"id":"l6.end","pos":[0.0,-6.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"a1","type":"arc","c":7,"a":8,"b":6,"construction":false,"reversed":true,"fixed":true},{"id":"l6","type":"line","a":8,"b":9,"construction":false,"fixed":true},{"id":"l7","type":"line","a":9,"b":1,"construction":false,"fixed":true}],"constraints":[{"id":"k1","type":"fix","p":1},{"id":"k2","type":"fix","p":2},{"id":"k3","type":"fix","p":3},{"id":"k4","type":"fix","p":4},{"id":"k5","type":"fix","p":5},{"id":"k6","type":"fix","p":6},{"id":"k7","type":"fix","p":7},{"id":"k8","type":"fix","p":8},{"id":"k9","type":"fix","p":9}],"counters":{"a":1,"k":9,"l":7}}},{"id":5,"name":"Revolve1","suppressed":false,"body_names":["Body2"],"param_names":["d4"],"component":2,"type":"revolve","sketch":4,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true},{"id":6,"name":"Sketch2","suppressed":false,"param_names":["d5"],"component":2,"type":"sketch","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"6 mm"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[-1.4433756729740637,2.5],"fixed":false},{"id":"p2","pos":[-2.8867513459481287,3.5352507957496894e-16],"fixed":false},{"id":"p3","pos":[-1.4433756729740657,-2.4999999999999996],"fixed":false},{"id":"p4","pos":[1.4433756729740623,-2.500000000000001],"fixed":false},{"id":"p5","pos":[2.8867513459481287,-7.070501591499379e-16],"fixed":false},{"id":"p6","pos":[1.4433756729740634,2.5000000000000004],"fixed":false},{"id":"c1.center","pos":[0.0,0.0],"fixed":false},{"id":"c2.center","pos":[0.0,0.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"l6","type":"line","a":6,"b":1,"construction":false,"fixed":true},{"id":"c1","type":"circle","c":7,"r":2.5,"construction":true,"fixed":true},{"id":"c2","type":"circle","c":8,"r":2.8867513459481287,"construction":true,"fixed":true}],"constraints":[{"id":"k1","type":"equal","a":0,"b":1},{"id":"k2","type":"equal","a":1,"b":2},{"id":"k3","type":"equal","a":2,"b":3},{"id":"k4","type":"equal","a":3,"b":4},{"id":"k5","type":"equal","a":4,"b":5},{"id":"k6","type":"concentric","a":6,"b":7},{"id":"k7","type":"point_on_curve","p":1,"c":7},{"id":"k8","type":"point_on_curve","p":2,"c":7},{"id":"k9","type":"point_on_curve","p":3,"c":7},{"id":"k10","type":"point_on_curve","p":4,"c":7},{"id":"k11","type":"point_on_curve","p":5,"c":7},{"id":"k12","type":"point_on_curve","p":6,"c":7},{"id":"k13","type":"tangent","a":0,"b":6},{"id":"k14","type":"coincident","p":0,"q":8},{"id":"k15","type":"coincident","p":0,"q":7},{"id":"k16","type":"fix","p":1},{"id":"k17","type":"fix","p":2},{"id":"k18","type":"fix","p":3},{"id":"k19","type":"fix","p":4},{"id":"k20","type":"fix","p":5},{"id":"k21","type":"fix","p":6},{"id":"k22","type":"fix","p":7},{"id":"k23","type":"fix","p":8}],"counters":{"c":2,"k":23,"l":6,"p":6}}},{"id":7,"name":"Extrude1","suppressed":false,"param_names":["d6"],"component":2,"name_kept_by":[],"type":"extrude","sketch":6,"profiles":{"type":"all"},"extent":{"distance":"3 mm","convention":"total_distance","direction":"negative"},"operation":"cut"},{"id":8,"name":"Thread1","suppressed":false,"component":2,"face_names":["F5:side:l3"],"type":"thread","face":[3.0,0.0,-10.0],"designation":"M6","continuous_flanks":true,"cone_tip":true,"start_on_face":true},{"id":10,"name":"Combine1","suppressed":false,"name_kept_by":[],"type":"combine","target":"Body1","tools":["Body2 (SHCS M6x20:2)"],"operation":"cut","keep_tools":true}],"next_id":11,"reserved_body_names":["Body1","Body2"],"components":[{"id":2,"identification_color_index":0,"name":"SHCS M6x20","parent":0,"metadata":{"description":"Socket head cap screw M6x20","part_number":"ISO 4762 M6x20"}}],"next_component_color_index":1,"occurrences":[{"id":3,"component":2,"parent":0,"name":"SHCS M6x20:1","transform":[[1.0,-0.0,-0.0,0.0],[-0.0,1.0,-0.0,0.0],[0.0,0.0,1.0,0.0],[0.0,0.0,10.0,1.0]],"grounded":false},{"id":9,"component":2,"parent":0,"name":"SHCS M6x20:2","transform":[[1.0,0.0,0.0,0.0],[0.0,1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[100.0,0.0,10.0,1.0]],"grounded":false}],"parts":{"2":{"family":"socket_head_cap_screw","size":"M6","length":20.0}},"materials":{"Body2":"Steel"}}
    ),
    "[[\"parts.resize\", {\"component\": 2, \"size\": \"M8\"}]]",
    "{\"component\": 2, \"name\": \"SHCS M8x20\", \"size\": \"M8\", \"length\": 20}",
    "{\"components\": [\"SHCS M8x20\"], \"occurrences\": [\"SHCS M8x20:1\", \"SHCS M8x20:2\"], \"features\": [[1, \"Box1\", \"box\", null, null], [11, \"Sketch1\", \"sketch\", null, null], [12, \"Revolve1\", \"revolve\", null, [\"Body2\"]], [13, \"Sketch2\", \"sketch\", null, null], [14, \"Extrude1\", \"extrude\", null, null], [15, \"Thread1\", \"thread\", null, null], [10, \"Combine1\", \"combine\", [\"Body2 (SHCS M8x20:2)\"], null]], \"next_id\": 16, \"materials\": {\"Body2\": \"Steel\"}, \"parts\": {\"2\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"length\": 20.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 10.0, 100.0, 0.0, 10.0]",
  ),
  (
    (
      #|{"format":"solidcraft/99","name":"later","units":"mm","params":[],"features":[{"id":3,"name":"Sketch1","suppressed":false,"component":1,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"l1.start","pos":[0.0,20.0],"fixed":false},{"id":"l1.end","pos":[2.39,20.0],"fixed":false},{"id":"l2.end","pos":[3.0,19.39],"fixed":false},{"id":"l3.end","pos":[3.0,-0.0],"fixed":false},{"id":"l4.end","pos":[5.0,-0.0],"fixed":false},{"id":"l5.end","pos":[5.0,-5.4],"fixed":false},{"id":"a1.center","pos":[4.399999999999993,-5.400000000000004],"fixed":false},{"id":"a1.start","pos":[4.4,-6.0],"fixed":false},{"id":"l6.end","pos":[0.0,-6.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"a1","type":"arc","c":7,"a":8,"b":6,"construction":false,"reversed":true,"fixed":true},{"id":"l6","type":"line","a":8,"b":9,"construction":false,"fixed":true},{"id":"l7","type":"line","a":9,"b":1,"construction":false,"fixed":true}],"constraints":[{"id":"k1","type":"fix","p":1},{"id":"k2","type":"fix","p":2},{"id":"k3","type":"fix","p":3},{"id":"k4","type":"fix","p":4},{"id":"k5","type":"fix","p":5},{"id":"k6","type":"fix","p":6},{"id":"k7","type":"fix","p":7},{"id":"k8","type":"fix","p":8},{"id":"k9","type":"fix","p":9}],"counters":{"a":1,"k":9,"l":7}}},{"id":4,"name":"Revolve1","suppressed":false,"body_names":["Body1"],"param_names":["d1"],"component":1,"type":"revolve","sketch":3,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true},{"id":5,"name":"Sketch2","suppressed":false,"param_names":["d2"],"component":1,"type":"sketch","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"6 mm"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[-1.4433756729740637,2.5],"fixed":false},{"id":"p2","pos":[-2.8867513459481287,3.5352507957496894e-16],"fixed":false},{"id":"p3","pos":[-1.4433756729740657,-2.4999999999999996],"fixed":false},{"id":"p4","pos":[1.4433756729740623,-2.500000000000001],"fixed":false},{"id":"p5","pos":[2.8867513459481287,-7.070501591499379e-16],"fixed":false},{"id":"p6","pos":[1.4433756729740634,2.5000000000000004],"fixed":false},{"id":"c1.center","pos":[0.0,0.0],"fixed":false},{"id":"c2.center","pos":[0.0,0.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"l6","type":"line","a":6,"b":1,"construction":false,"fixed":true},{"id":"c1","type":"circle","c":7,"r":2.5,"construction":true,"fixed":true},{"id":"c2","type":"circle","c":8,"r":2.8867513459481287,"construction":true,"fixed":true}],"constraints":[{"id":"k1","type":"equal","a":0,"b":1},{"id":"k2","type":"equal","a":1,"b":2},{"id":"k3","type":"equal","a":2,"b":3},{"id":"k4","type":"equal","a":3,"b":4},{"id":"k5","type":"equal","a":4,"b":5},{"id":"k6","type":"concentric","a":6,"b":7},{"id":"k7","type":"point_on_curve","p":1,"c":7},{"id":"k8","type":"point_on_curve","p":2,"c":7},{"id":"k9","type":"point_on_curve","p":3,"c":7},{"id":"k10","type":"point_on_curve","p":4,"c":7},{"id":"k11","type":"point_on_curve","p":5,"c":7},{"id":"k12","type":"point_on_curve","p":6,"c":7},{"id":"k13","type":"tangent","a":0,"b":6},{"id":"k14","type":"coincident","p":0,"q":8},{"id":"k15","type":"coincident","p":0,"q":7},{"id":"k16","type":"fix","p":1},{"id":"k17","type":"fix","p":2},{"id":"k18","type":"fix","p":3},{"id":"k19","type":"fix","p":4},{"id":"k20","type":"fix","p":5},{"id":"k21","type":"fix","p":6},{"id":"k22","type":"fix","p":7},{"id":"k23","type":"fix","p":8}],"counters":{"c":2,"k":23,"l":6,"p":6}}},{"id":6,"name":"Extrude1","suppressed":false,"param_names":["d3"],"component":1,"name_kept_by":[],"type":"extrude","sketch":5,"profiles":{"type":"all"},"extent":{"distance":"3 mm","convention":"total_distance","direction":"negative"},"operation":"cut"},{"id":7,"name":"Thread1","suppressed":false,"component":1,"face_names":["F4:side:l3"],"type":"thread","face":[3.0,0.0,-10.0],"designation":"M6","continuous_flanks":true,"cone_tip":true,"start_on_face":true},{"id":8,"name":"Cylinder1","suppressed":false,"param_names":["d4","d5"],"component":1,"name_kept_by":[],"type":"cylinder","base":[0.0,0.0,-25.0],"axis":[0.0,0.0,1.0],"radius":"1","height":"30","operation":"cut"}],"next_id":9,"reserved_body_names":["Body1"],"components":[{"id":1,"identification_color_index":0,"name":"SHCS M6x20","parent":0,"metadata":{"description":"Socket head cap screw M6x20","part_number":"ISO 4762 M6x20"}}],"next_component_color_index":1,"occurrences":[{"id":2,"component":1,"parent":0,"name":"SHCS M6x20:1","transform":[[1.0,0.0,0.0,0.0],[0.0,1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[0.0,0.0,0.0,1.0]],"grounded":false}],"parts":{"1":{"family":"socket_head_cap_screw","size":"M6","length":20.0}},"materials":{"Body1":"Steel"}}
    ),
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M8\"}]]",
    "{\"component\": 1, \"name\": \"SHCS M8x20\", \"size\": \"M8\", \"length\": 20}",
    "{\"components\": [\"SHCS M8x20\"], \"occurrences\": [\"SHCS M8x20:1\"], \"features\": [[9, \"Sketch1\", \"sketch\", null, null], [10, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [11, \"Sketch2\", \"sketch\", null, null], [12, \"Extrude1\", \"extrude\", null, null], [13, \"Thread1\", \"thread\", null, null]], \"next_id\": 14, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"length\": 20.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0]",
  ),
  (
    (
      #|{"format":"solidcraft/99","name":"rolled start","units":"mm","params":[],"features":[{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[-10.0,-10.0,0.0],"length":"20","width":"20","height":"10","operation":"new_body"},{"id":4,"name":"Sketch1","suppressed":false,"component":2,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"l1.start","pos":[0.0,20.0],"fixed":false},{"id":"l1.end","pos":[2.39,20.0],"fixed":false},{"id":"l2.end","pos":[3.0,19.39],"fixed":false},{"id":"l3.end","pos":[3.0,-0.0],"fixed":false},{"id":"l4.end","pos":[5.0,-0.0],"fixed":false},{"id":"l5.end","pos":[5.0,-5.4],"fixed":false},{"id":"a1.center","pos":[4.399999999999993,-5.400000000000004],"fixed":false},{"id":"a1.start","pos":[4.4,-6.0],"fixed":false},{"id":"l6.end","pos":[0.0,-6.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"a1","type":"arc","c":7,"a":8,"b":6,"construction":false,"reversed":true,"fixed":true},{"id":"l6","type":"line","a":8,"b":9,"construction":false,"fixed":true},{"id":"l7","type":"line","a":9,"b":1,"construction":false,"fixed":true}],"constraints":[{"id":"k1","type":"fix","p":1},{"id":"k2","type":"fix","p":2},{"id":"k3","type":"fix","p":3},{"id":"k4","type":"fix","p":4},{"id":"k5","type":"fix","p":5},{"id":"k6","type":"fix","p":6},{"id":"k7","type":"fix","p":7},{"id":"k8","type":"fix","p":8},{"id":"k9","type":"fix","p":9}],"counters":{"a":1,"k":9,"l":7}}},{"id":5,"name":"Revolve1","suppressed":false,"body_names":["Body2"],"param_names":["d4"],"component":2,"type":"revolve","sketch":4,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true},{"id":6,"name":"Sketch2","suppressed":false,"param_names":["d5"],"component":2,"type":"sketch","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"6 mm"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[-1.4433756729740637,2.5],"fixed":false},{"id":"p2","pos":[-2.8867513459481287,3.5352507957496894e-16],"fixed":false},{"id":"p3","pos":[-1.4433756729740657,-2.4999999999999996],"fixed":false},{"id":"p4","pos":[1.4433756729740623,-2.500000000000001],"fixed":false},{"id":"p5","pos":[2.8867513459481287,-7.070501591499379e-16],"fixed":false},{"id":"p6","pos":[1.4433756729740634,2.5000000000000004],"fixed":false},{"id":"c1.center","pos":[0.0,0.0],"fixed":false},{"id":"c2.center","pos":[0.0,0.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"l6","type":"line","a":6,"b":1,"construction":false,"fixed":true},{"id":"c1","type":"circle","c":7,"r":2.5,"construction":true,"fixed":true},{"id":"c2","type":"circle","c":8,"r":2.8867513459481287,"construction":true,"fixed":true}],"constraints":[{"id":"k1","type":"equal","a":0,"b":1},{"id":"k2","type":"equal","a":1,"b":2},{"id":"k3","type":"equal","a":2,"b":3},{"id":"k4","type":"equal","a":3,"b":4},{"id":"k5","type":"equal","a":4,"b":5},{"id":"k6","type":"concentric","a":6,"b":7},{"id":"k7","type":"point_on_curve","p":1,"c":7},{"id":"k8","type":"point_on_curve","p":2,"c":7},{"id":"k9","type":"point_on_curve","p":3,"c":7},{"id":"k10","type":"point_on_curve","p":4,"c":7},{"id":"k11","type":"point_on_curve","p":5,"c":7},{"id":"k12","type":"point_on_curve","p":6,"c":7},{"id":"k13","type":"tangent","a":0,"b":6},{"id":"k14","type":"coincident","p":0,"q":8},{"id":"k15","type":"coincident","p":0,"q":7},{"id":"k16","type":"fix","p":1},{"id":"k17","type":"fix","p":2},{"id":"k18","type":"fix","p":3},{"id":"k19","type":"fix","p":4},{"id":"k20","type":"fix","p":5},{"id":"k21","type":"fix","p":6},{"id":"k22","type":"fix","p":7},{"id":"k23","type":"fix","p":8}],"counters":{"c":2,"k":23,"l":6,"p":6}}},{"id":7,"name":"Extrude1","suppressed":false,"param_names":["d6"],"component":2,"name_kept_by":[],"type":"extrude","sketch":6,"profiles":{"type":"all"},"extent":{"distance":"3 mm","convention":"total_distance","direction":"negative"},"operation":"cut"},{"id":8,"name":"Thread1","suppressed":false,"component":2,"face_names":["F5:side:l3"],"type":"thread","face":[3.0,0.0,-10.0],"designation":"M6","continuous_flanks":true,"cone_tip":true,"start_on_face":true}],"marker":1,"next_id":9,"reserved_body_names":["Body1","Body2"],"components":[{"id":2,"identification_color_index":0,"name":"SHCS M6x20","parent":0,"metadata":{"description":"Socket head cap screw M6x20","part_number":"ISO 4762 M6x20"}}],"next_component_color_index":1,"occurrences":[{"id":3,"component":2,"parent":0,"name":"SHCS M6x20:1","transform":[[1.0,-0.0,-0.0,0.0],[-0.0,1.0,-0.0,0.0],[0.0,0.0,1.0,0.0],[0.0,0.0,10.0,1.0]],"grounded":false}],"parts":{"2":{"family":"socket_head_cap_screw","size":"M6","length":20.0}},"materials":{"Body2":"Steel"}}
    ),
    "[[\"parts.resize\", {\"component\": 2, \"size\": \"M8\"}]]",
    "{\"component\": 2, \"name\": \"SHCS M8x20\", \"size\": \"M8\", \"length\": 20}",
    "{\"components\": [\"SHCS M8x20\"], \"occurrences\": [\"SHCS M8x20:1\"], \"features\": [[1, \"Box1\", \"box\", null, null], [9, \"Sketch1\", \"sketch\", null, null], [10, \"Revolve1\", \"revolve\", null, [\"Body2\"]], [11, \"Sketch2\", \"sketch\", null, null], [12, \"Extrude1\", \"extrude\", null, null], [13, \"Thread1\", \"thread\", null, null]], \"next_id\": 14, \"materials\": {\"Body2\": \"Steel\"}, \"parts\": {\"2\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"length\": 20.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 10.0]",
  ),
  (
    (
      #|{"format":"solidcraft/99","name":"folder","units":"mm","params":[],"features":[{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[-10.0,-10.0,0.0],"length":"20","width":"20","height":"10","operation":"new_body"},{"id":4,"name":"Sketch1","suppressed":false,"component":2,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"l1.start","pos":[0.0,20.0],"fixed":false},{"id":"l1.end","pos":[2.39,20.0],"fixed":false},{"id":"l2.end","pos":[3.0,19.39],"fixed":false},{"id":"l3.end","pos":[3.0,-0.0],"fixed":false},{"id":"l4.end","pos":[5.0,-0.0],"fixed":false},{"id":"l5.end","pos":[5.0,-5.4],"fixed":false},{"id":"a1.center","pos":[4.399999999999993,-5.400000000000004],"fixed":false},{"id":"a1.start","pos":[4.4,-6.0],"fixed":false},{"id":"l6.end","pos":[0.0,-6.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"a1","type":"arc","c":7,"a":8,"b":6,"construction":false,"reversed":true,"fixed":true},{"id":"l6","type":"line","a":8,"b":9,"construction":false,"fixed":true},{"id":"l7","type":"line","a":9,"b":1,"construction":false,"fixed":true}],"constraints":[{"id":"k1","type":"fix","p":1},{"id":"k2","type":"fix","p":2},{"id":"k3","type":"fix","p":3},{"id":"k4","type":"fix","p":4},{"id":"k5","type":"fix","p":5},{"id":"k6","type":"fix","p":6},{"id":"k7","type":"fix","p":7},{"id":"k8","type":"fix","p":8},{"id":"k9","type":"fix","p":9}],"counters":{"a":1,"k":9,"l":7}}},{"id":5,"name":"Revolve1","suppressed":false,"body_names":["Body2"],"param_names":["d4"],"component":2,"type":"revolve","sketch":4,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true},{"id":6,"name":"Sketch2","suppressed":false,"param_names":["d5"],"component":2,"type":"sketch","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"6 mm"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[-1.4433756729740637,2.5],"fixed":false},{"id":"p2","pos":[-2.8867513459481287,3.5352507957496894e-16],"fixed":false},{"id":"p3","pos":[-1.4433756729740657,-2.4999999999999996],"fixed":false},{"id":"p4","pos":[1.4433756729740623,-2.500000000000001],"fixed":false},{"id":"p5","pos":[2.8867513459481287,-7.070501591499379e-16],"fixed":false},{"id":"p6","pos":[1.4433756729740634,2.5000000000000004],"fixed":false},{"id":"c1.center","pos":[0.0,0.0],"fixed":false},{"id":"c2.center","pos":[0.0,0.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"l6","type":"line","a":6,"b":1,"construction":false,"fixed":true},{"id":"c1","type":"circle","c":7,"r":2.5,"construction":true,"fixed":true},{"id":"c2","type":"circle","c":8,"r":2.8867513459481287,"construction":true,"fixed":true}],"constraints":[{"id":"k1","type":"equal","a":0,"b":1},{"id":"k2","type":"equal","a":1,"b":2},{"id":"k3","type":"equal","a":2,"b":3},{"id":"k4","type":"equal","a":3,"b":4},{"id":"k5","type":"equal","a":4,"b":5},{"id":"k6","type":"concentric","a":6,"b":7},{"id":"k7","type":"point_on_curve","p":1,"c":7},{"id":"k8","type":"point_on_curve","p":2,"c":7},{"id":"k9","type":"point_on_curve","p":3,"c":7},{"id":"k10","type":"point_on_curve","p":4,"c":7},{"id":"k11","type":"point_on_curve","p":5,"c":7},{"id":"k12","type":"point_on_curve","p":6,"c":7},{"id":"k13","type":"tangent","a":0,"b":6},{"id":"k14","type":"coincident","p":0,"q":8},{"id":"k15","type":"coincident","p":0,"q":7},{"id":"k16","type":"fix","p":1},{"id":"k17","type":"fix","p":2},{"id":"k18","type":"fix","p":3},{"id":"k19","type":"fix","p":4},{"id":"k20","type":"fix","p":5},{"id":"k21","type":"fix","p":6},{"id":"k22","type":"fix","p":7},{"id":"k23","type":"fix","p":8}],"counters":{"c":2,"k":23,"l":6,"p":6}}},{"id":7,"name":"Extrude1","suppressed":false,"param_names":["d6"],"component":2,"name_kept_by":[],"type":"extrude","sketch":6,"profiles":{"type":"all"},"extent":{"distance":"3 mm","convention":"total_distance","direction":"negative"},"operation":"cut"},{"id":8,"name":"Thread1","suppressed":false,"component":2,"face_names":["F5:side:l3"],"type":"thread","face":[3.0,0.0,-10.0],"designation":"M6","continuous_flanks":true,"cone_tip":true,"start_on_face":true}],"next_id":12,"reserved_body_names":["Body1","Body2"],"components":[{"id":2,"identification_color_index":0,"name":"SHCS M6x20","parent":0,"metadata":{"description":"Socket head cap screw M6x20","part_number":"ISO 4762 M6x20"}}],"next_component_color_index":1,"occurrences":[{"id":3,"component":2,"parent":0,"name":"SHCS M6x20:1","transform":[[1.0,-0.0,-0.0,0.0],[-0.0,1.0,-0.0,0.0],[0.0,0.0,1.0,0.0],[0.0,0.0,10.0,1.0]],"grounded":false}],"parts":{"2":{"family":"socket_head_cap_screw","size":"M6","length":20.0}},"materials":{"Body2":"Steel"},"timeline_groups":[{"id":9,"name":"Screw","parent":null,"features":[]},{"id":10,"name":"Screw","parent":null,"features":[4]},{"id":11,"name":"Screw","parent":null,"features":[5,6]}]}
    ),
    "[[\"parts.resize\", {\"component\": 2, \"size\": \"M8\"}]]",
    "{\"component\": 2, \"name\": \"SHCS M8x20\", \"size\": \"M8\", \"length\": 20}",
    "{\"components\": [\"SHCS M8x20\"], \"occurrences\": [\"SHCS M8x20:1\"], \"features\": [[1, \"Box1\", \"box\", null, null], [12, \"Sketch1\", \"sketch\", null, null], [13, \"Revolve1\", \"revolve\", null, [\"Body2\"]], [14, \"Sketch2\", \"sketch\", null, null], [15, \"Extrude1\", \"extrude\", null, null], [16, \"Thread1\", \"thread\", null, null]], \"next_id\": 17, \"materials\": {\"Body2\": \"Steel\"}, \"parts\": {\"2\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"length\": 20.0}}, \"folders\": [{\"id\": 9, \"name\": \"Screw\", \"parent\": null, \"features\": []}, {\"id\": 10, \"name\": \"Screw\", \"parent\": null, \"features\": [12]}, {\"id\": 11, \"name\": \"Screw\", \"parent\": null, \"features\": [13, 14]}], \"configs\": null}",
    "[0.0, 0.0, 10.0]",
  ),
  (
    (
      #|{"format":"solidcraft/99","name":"two","units":"mm","params":[],"features":[{"id":3,"name":"Sketch1","suppressed":false,"component":1,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"l1.start","pos":[0.0,20.0],"fixed":false},{"id":"l1.end","pos":[2.39,20.0],"fixed":false},{"id":"l2.end","pos":[3.0,19.39],"fixed":false},{"id":"l3.end","pos":[3.0,-0.0],"fixed":false},{"id":"l4.end","pos":[5.0,-0.0],"fixed":false},{"id":"l5.end","pos":[5.0,-5.4],"fixed":false},{"id":"a1.center","pos":[4.399999999999993,-5.400000000000004],"fixed":false},{"id":"a1.start","pos":[4.4,-6.0],"fixed":false},{"id":"l6.end","pos":[0.0,-6.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"a1","type":"arc","c":7,"a":8,"b":6,"construction":false,"reversed":true,"fixed":true},{"id":"l6","type":"line","a":8,"b":9,"construction":false,"fixed":true},{"id":"l7","type":"line","a":9,"b":1,"construction":false,"fixed":true}],"constraints":[{"id":"k1","type":"fix","p":1},{"id":"k2","type":"fix","p":2},{"id":"k3","type":"fix","p":3},{"id":"k4","type":"fix","p":4},{"id":"k5","type":"fix","p":5},{"id":"k6","type":"fix","p":6},{"id":"k7","type":"fix","p":7},{"id":"k8","type":"fix","p":8},{"id":"k9","type":"fix","p":9}],"counters":{"a":1,"k":9,"l":7}}},{"id":4,"name":"Revolve1","suppressed":false,"body_names":["Body1"],"param_names":["d1"],"component":1,"type":"revolve","sketch":3,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true},{"id":5,"name":"Sketch2","suppressed":false,"param_names":["d2"],"component":1,"type":"sketch","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"6 mm"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[-1.4433756729740637,2.5],"fixed":false},{"id":"p2","pos":[-2.8867513459481287,3.5352507957496894e-16],"fixed":false},{"id":"p3","pos":[-1.4433756729740657,-2.4999999999999996],"fixed":false},{"id":"p4","pos":[1.4433756729740623,-2.500000000000001],"fixed":false},{"id":"p5","pos":[2.8867513459481287,-7.070501591499379e-16],"fixed":false},{"id":"p6","pos":[1.4433756729740634,2.5000000000000004],"fixed":false},{"id":"c1.center","pos":[0.0,0.0],"fixed":false},{"id":"c2.center","pos":[0.0,0.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"l6","type":"line","a":6,"b":1,"construction":false,"fixed":true},{"id":"c1","type":"circle","c":7,"r":2.5,"construction":true,"fixed":true},{"id":"c2","type":"circle","c":8,"r":2.8867513459481287,"construction":true,"fixed":true}],"constraints":[{"id":"k1","type":"equal","a":0,"b":1},{"id":"k2","type":"equal","a":1,"b":2},{"id":"k3","type":"equal","a":2,"b":3},{"id":"k4","type":"equal","a":3,"b":4},{"id":"k5","type":"equal","a":4,"b":5},{"id":"k6","type":"concentric","a":6,"b":7},{"id":"k7","type":"point_on_curve","p":1,"c":7},{"id":"k8","type":"point_on_curve","p":2,"c":7},{"id":"k9","type":"point_on_curve","p":3,"c":7},{"id":"k10","type":"point_on_curve","p":4,"c":7},{"id":"k11","type":"point_on_curve","p":5,"c":7},{"id":"k12","type":"point_on_curve","p":6,"c":7},{"id":"k13","type":"tangent","a":0,"b":6},{"id":"k14","type":"coincident","p":0,"q":8},{"id":"k15","type":"coincident","p":0,"q":7},{"id":"k16","type":"fix","p":1},{"id":"k17","type":"fix","p":2},{"id":"k18","type":"fix","p":3},{"id":"k19","type":"fix","p":4},{"id":"k20","type":"fix","p":5},{"id":"k21","type":"fix","p":6},{"id":"k22","type":"fix","p":7},{"id":"k23","type":"fix","p":8}],"counters":{"c":2,"k":23,"l":6,"p":6}}},{"id":6,"name":"Extrude1","suppressed":false,"param_names":["d3"],"component":1,"name_kept_by":[],"type":"extrude","sketch":5,"profiles":{"type":"all"},"extent":{"distance":"3 mm","convention":"total_distance","direction":"negative"},"operation":"cut"},{"id":7,"name":"Thread1","suppressed":false,"component":1,"face_names":["F4:side:l3"],"type":"thread","face":[3.0,0.0,-10.0],"designation":"M6","continuous_flanks":true,"cone_tip":true,"start_on_face":true}],"next_id":9,"reserved_body_names":["Body1"],"components":[{"id":1,"identification_color_index":0,"name":"SHCS M6x20","parent":0,"metadata":{"description":"Socket head cap screw M6x20","part_number":"ISO 4762 M6x20"}}],"next_component_color_index":1,"occurrences":[{"id":2,"component":1,"parent":0,"name":"Left screw","transform":[[1.0,0.0,0.0,0.0],[0.0,1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[0.0,0.0,0.0,1.0]],"grounded":false},{"id":8,"component":1,"parent":0,"name":"SHCS M6x20:2","transform":[[1.0,0.0,0.0,0.0],[0.0,1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[40.0,0.0,0.0,1.0]],"grounded":false}],"parts":{"1":{"family":"socket_head_cap_screw","size":"M6","length":20.0}},"materials":{"Body1":"Steel"}}
    ),
    "[[\"parts.resize\", {\"component\": 1, \"size\": \"M8\"}]]",
    "{\"component\": 1, \"name\": \"SHCS M8x20\", \"size\": \"M8\", \"length\": 20}",
    "{\"components\": [\"SHCS M8x20\"], \"occurrences\": [\"Left screw\", \"SHCS M8x20:2\"], \"features\": [[9, \"Sketch1\", \"sketch\", null, null], [10, \"Revolve1\", \"revolve\", null, [\"Body1\"]], [11, \"Sketch2\", \"sketch\", null, null], [12, \"Extrude1\", \"extrude\", null, null], [13, \"Thread1\", \"thread\", null, null]], \"next_id\": 14, \"materials\": {\"Body1\": \"Steel\"}, \"parts\": {\"1\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"length\": 20.0}}, \"folders\": null, \"configs\": null}",
    "[0.0, 0.0, 0.0, 40.0, 0.0, 0.0]",
  ),
  (
    (
      #|{"format":"solidcraft/99","name":"folder","units":"mm","params":[],"features":[{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[-10.0,-10.0,0.0],"length":"20","width":"20","height":"10","operation":"new_body"},{"id":4,"name":"Sketch1","suppressed":false,"component":2,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"l1.start","pos":[0.0,20.0],"fixed":false},{"id":"l1.end","pos":[2.39,20.0],"fixed":false},{"id":"l2.end","pos":[3.0,19.39],"fixed":false},{"id":"l3.end","pos":[3.0,-0.0],"fixed":false},{"id":"l4.end","pos":[5.0,-0.0],"fixed":false},{"id":"l5.end","pos":[5.0,-5.4],"fixed":false},{"id":"a1.center","pos":[4.399999999999993,-5.400000000000004],"fixed":false},{"id":"a1.start","pos":[4.4,-6.0],"fixed":false},{"id":"l6.end","pos":[0.0,-6.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"a1","type":"arc","c":7,"a":8,"b":6,"construction":false,"reversed":true,"fixed":true},{"id":"l6","type":"line","a":8,"b":9,"construction":false,"fixed":true},{"id":"l7","type":"line","a":9,"b":1,"construction":false,"fixed":true}],"constraints":[{"id":"k1","type":"fix","p":1},{"id":"k2","type":"fix","p":2},{"id":"k3","type":"fix","p":3},{"id":"k4","type":"fix","p":4},{"id":"k5","type":"fix","p":5},{"id":"k6","type":"fix","p":6},{"id":"k7","type":"fix","p":7},{"id":"k8","type":"fix","p":8},{"id":"k9","type":"fix","p":9}],"counters":{"a":1,"k":9,"l":7}}},{"id":5,"name":"Revolve1","suppressed":false,"body_names":["Body2"],"param_names":["d4"],"component":2,"type":"revolve","sketch":4,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true},{"id":6,"name":"Sketch2","suppressed":false,"param_names":["d5"],"component":2,"type":"sketch","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"6 mm"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[-1.4433756729740637,2.5],"fixed":false},{"id":"p2","pos":[-2.8867513459481287,3.5352507957496894e-16],"fixed":false},{"id":"p3","pos":[-1.4433756729740657,-2.4999999999999996],"fixed":false},{"id":"p4","pos":[1.4433756729740623,-2.500000000000001],"fixed":false},{"id":"p5","pos":[2.8867513459481287,-7.070501591499379e-16],"fixed":false},{"id":"p6","pos":[1.4433756729740634,2.5000000000000004],"fixed":false},{"id":"c1.center","pos":[0.0,0.0],"fixed":false},{"id":"c2.center","pos":[0.0,0.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"l6","type":"line","a":6,"b":1,"construction":false,"fixed":true},{"id":"c1","type":"circle","c":7,"r":2.5,"construction":true,"fixed":true},{"id":"c2","type":"circle","c":8,"r":2.8867513459481287,"construction":true,"fixed":true}],"constraints":[{"id":"k1","type":"equal","a":0,"b":1},{"id":"k2","type":"equal","a":1,"b":2},{"id":"k3","type":"equal","a":2,"b":3},{"id":"k4","type":"equal","a":3,"b":4},{"id":"k5","type":"equal","a":4,"b":5},{"id":"k6","type":"concentric","a":6,"b":7},{"id":"k7","type":"point_on_curve","p":1,"c":7},{"id":"k8","type":"point_on_curve","p":2,"c":7},{"id":"k9","type":"point_on_curve","p":3,"c":7},{"id":"k10","type":"point_on_curve","p":4,"c":7},{"id":"k11","type":"point_on_curve","p":5,"c":7},{"id":"k12","type":"point_on_curve","p":6,"c":7},{"id":"k13","type":"tangent","a":0,"b":6},{"id":"k14","type":"coincident","p":0,"q":8},{"id":"k15","type":"coincident","p":0,"q":7},{"id":"k16","type":"fix","p":1},{"id":"k17","type":"fix","p":2},{"id":"k18","type":"fix","p":3},{"id":"k19","type":"fix","p":4},{"id":"k20","type":"fix","p":5},{"id":"k21","type":"fix","p":6},{"id":"k22","type":"fix","p":7},{"id":"k23","type":"fix","p":8}],"counters":{"c":2,"k":23,"l":6,"p":6}}},{"id":7,"name":"Extrude1","suppressed":false,"param_names":["d6"],"component":2,"name_kept_by":[],"type":"extrude","sketch":6,"profiles":{"type":"all"},"extent":{"distance":"3 mm","convention":"total_distance","direction":"negative"},"operation":"cut"},{"id":8,"name":"Thread1","suppressed":false,"component":2,"face_names":["F5:side:l3"],"type":"thread","face":[3.0,0.0,-10.0],"designation":"M6","continuous_flanks":true,"cone_tip":true,"start_on_face":true}],"next_id":40,"reserved_body_names":["Body1","Body2"],"components":[{"id":2,"identification_color_index":0,"name":"SHCS M6x20","parent":0,"metadata":{"description":"Socket head cap screw M6x20","part_number":"ISO 4762 M6x20"}}],"next_component_color_index":1,"occurrences":[{"id":3,"component":2,"parent":0,"name":"SHCS M6x20:1","transform":[[1.0,-0.0,-0.0,0.0],[-0.0,1.0,-0.0,0.0],[0.0,0.0,1.0,0.0],[0.0,0.0,10.0,1.0]],"grounded":false}],"parts":{"2":{"family":"socket_head_cap_screw","size":"M6","length":20.0}},"materials":{"Body2":"Steel"},"timeline_groups":[{"id":9,"name":"Screw","parent":null,"features":[]},{"id":10,"name":"Screw","parent":null,"features":[4]},{"id":11,"name":"Screw","parent":null,"features":[5,6]}],"configs":{"columns":[{"suppress":1},{"suppress":5},{"material":"Body2"},{"suppress":8}],"rows":[{"id":31,"name":"A","cells":["false","false","Steel","true"]},{"id":32,"name":"B","cells":["true","true","Brass","false"]}],"active":"A","rules":[{"id":"r1","name":"R1","enabled":true,"condition":{"type":"suppression","feature":1,"value":true},"effect":{"type":"drive_suppression","feature":8,"value":true}},{"id":"r2","name":"R2","enabled":true,"condition":{"type":"suppression","feature":1,"value":true},"effect":{"type":"drive_suppression","feature":1,"value":true}}]}}
    ),
    "[[\"parts.resize\", {\"component\": 2, \"size\": \"M8\"}]]",
    "{\"component\": 2, \"name\": \"SHCS M8x20\", \"size\": \"M8\", \"length\": 20}",
    "{\"components\": [\"SHCS M8x20\"], \"occurrences\": [\"SHCS M8x20:1\"], \"features\": [[1, \"Box1\", \"box\", null, null], [40, \"Sketch1\", \"sketch\", null, null], [41, \"Revolve1\", \"revolve\", null, [\"Body2\"]], [42, \"Sketch2\", \"sketch\", null, null], [43, \"Extrude1\", \"extrude\", null, null], [44, \"Thread1\", \"thread\", null, null]], \"next_id\": 45, \"materials\": {\"Body2\": \"Steel\"}, \"parts\": {\"2\": {\"family\": \"socket_head_cap_screw\", \"size\": \"M8\", \"length\": 20.0}}, \"folders\": [{\"id\": 9, \"name\": \"Screw\", \"parent\": null, \"features\": []}, {\"id\": 10, \"name\": \"Screw\", \"parent\": null, \"features\": [40]}, {\"id\": 11, \"name\": \"Screw\", \"parent\": null, \"features\": [41, 42]}], \"configs\": {\"columns\": [{\"suppress\": 1}, {\"suppress\": 41}, {\"material\": \"Body2\"}, {\"suppress\": 44}], \"rows\": [{\"id\": 31, \"name\": \"A\", \"cells\": [\"false\", \"false\", \"Steel\", \"true\"]}, {\"id\": 32, \"name\": \"B\", \"cells\": [\"true\", \"true\", \"Brass\", \"false\"]}], \"active\": \"A\", \"rules\": [{\"id\": \"r1\", \"name\": \"R1\", \"enabled\": true, \"condition\": {\"type\": \"suppression\", \"feature\": 1, \"value\": true}, \"effect\": {\"type\": \"drive_suppression\", \"feature\": 44, \"value\": true}}, {\"id\": \"r2\", \"name\": \"R2\", \"enabled\": true, \"condition\": {\"type\": \"suppression\", \"feature\": 1, \"value\": true}, \"effect\": {\"type\": \"drive_suppression\", \"feature\": 1, \"value\": true}}]}}",
    "[0.0, 0.0, 10.0]",
  ),
]

///|
test "what else a design says of the part follows its new steps" {
  for row in designs {
    let (design, commands, reply, found, near) = row
    let model = @build.Model::open(@utf8.encode(design))
    changed(model, commands, reply, found, near)
  }
}
