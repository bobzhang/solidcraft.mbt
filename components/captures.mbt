// Positions captured in the timeline: a part moves from one step on, and stands where it was made
// before it. Ported from `capture` of `crates/engine/src/cmd/component.rs`.

///|
/// One move to capture. Its texts may name parameters, which it then follows.
pub(all) struct Captured {
  occurrence : UInt64
  /// Along the parent's axes, or with `world` those of the design.
  by : FixedArray[String]
  /// The turn, about `axis` through `origin`.
  origin : FixedArray[String]?
  axis : (Double, Double, Double)?
  angle : String?
  world : Bool
  /// Through which placements, for a part of a component placed more than once.
  path : Array[UInt64]?
}

///|
/// What a joint is put at: mm or radians for each way it moves, and texts in their place, which
/// drive it when they name a parameter.
pub(all) struct CapturedJoint {
  joint : UInt64
  values : Array[Double]
  exprs : Array[String?]
}

///|
/// Checks the captured joints and gives each the values it starts from. What the step says of them.
fn Tree::capture_joints(
  self : Tree,
  joints : Array[CapturedJoint],
) -> Array[Json] raise @timeline.Refused {
  let all = match self.root.get("assembly") {
    Some(Object(assembly)) => objects(assembly, "joints")
    _ => []
  }
  joints.map(captured => {
    guard all.iter().find_first(j => id_at(j, "id") == captured.joint)
      is Some(j) else {
      refuse("no joint `\{captured.joint}`")
    }
    if text_at(j, "kind") == "rigid" {
      refuse("joint `\{text_at(j, "name")}` is rigid")
    }
    if captured.values.length() > 64 || captured.exprs.length() > 64 {
      refuse("joint values exceed supported DOF count")
    }
    if !captured.values.all(v => @values.is_finite(v) && v.abs() < 1.0e9) {
      refuse("joint values must be finite and within range")
    }
    if captured.exprs.any(e => {
        e is Some(e) && (e.trim().is_empty() || e.length() > 4096)
      }) {
      refuse("joint expressions must be non-empty and at most 4096 characters")
    }
    let step : Map[String, Json] = {
      "joint": id_json(captured.joint),
      "values": Json::array(captured.values.map(v => Json::number(v))),
    }
    if !captured.exprs.is_empty() {
      step["exprs"] = Json::array(
        captured.exprs.map(e => e.map_or(null, e => Json::string(e))),
      )
    }
    Json::object(step)
  })
}

///|
/// Add a step that moves the parts and joints, all as it says or none. Its id.
pub fn capture_position(
  model : @build.Model,
  active : Active,
  moves : Array[Captured],
  joints~ : Array[CapturedJoint] = [],
  name? : String,
) -> UInt64 raise @timeline.Refused {
  @timeline.changing(model, () => {
    let name = name.unwrap_or("").trim().to_owned()
    if name.length() > 256 {
      refuse("feature name is too long")
    }
    if moves.is_empty() && joints.is_empty() {
      refuse("explicit capture requires at least one move or joint")
    }
    if moves.length() > 10000 {
      refuse("too many moves (at most 10000)")
    }
    let tree = { root: model.design.root(), }
    if joints.length() > 10000 {
      refuse("too many joints (at most 10000)")
    }
    // A plain number of a point is written as one.
    let point = (list : FixedArray[String]) => {
      Json::array(
        list
        .iter()
        .map(t => {
          let t = t.trim().to_owned()
          match (Some(@string.parse_double(t)) catch { _ => None }) {
            Some(v) if @values.is_finite(v) => Json::number(v)
            _ => Json::string(t)
          }
        })
        .collect(),
      )
    }
    let texts = (list : FixedArray[String]) => {
      Json::array(
        list.iter().map(t => Json::string(t.trim().to_owned())).collect(),
      )
    }
    let mut inputs = 0
    let steps = moves.map(m => {
      let o = tree.need_occurrence(m.occurrence)
      let step : Map[String, Json] = { "occurrence": id_json(m.occurrence) }
      if m.world {
        step["space"] = "world"
      }
      step["translate"] = texts(m.by)
      inputs += 3
      if m.origin is Some(origin) {
        step["origin"] = point(origin)
      }
      if m.axis is Some((x, y, z)) {
        step["rotate_axis"] = Json::array([x, y, z].map(v => Json::number(v)))
      }
      if m.angle is Some(angle) {
        step["angle"] = Json::string(angle.trim().to_owned())
        inputs += 1
      }
      if m.path is Some(_) {
        let path = tree.path_to(o, m.path)
        step["path"] = Json::array(path.map(id => id_json(id)))
      }
      Json::object(step)
    })
    let held = tree.capture_joints(joints)
    for m in moves {
      if tree.occurrence(m.occurrence) is Some(o) &&
        !o.contains("base_transform") {
        o["base_transform"] = matrix_json(place_of(o))
      }
    }
    model.design.take_root(tree.root)
    let fields : Map[String, Json] = Map([])
    if !steps.is_empty() {
      fields["moves"] = Json::array(steps)
    }
    if !held.is_empty() {
      fields["joints"] = Json::array(held)
    }
    if active.component != 0 {
      fields["component"] = id_json(active.component)
    }
    let id = model.design.add_feature({
      kind: "capture_position",
      title: "CapturePosition",
      fields,
      inputs,
      bodies: 0,
    })
    if name != "" {
      let root = model.design.root()
      if objects(root, "features").any(f => {
          text_at(f, "type") == "construction_plane" &&
          text_at(f, "name") == name &&
          id_at(f, "component") == active.component
        }) {
        refuse("another feature is called `\{name}`")
      }
      for f in objects(root, "features") {
        if id_at(f, "id") == id {
          f["name"] = Json::string(name)
        }
      }
      model.design.take_root(root)
    }
    model.update()
    for i, result in model.features() {
      if result.id == id {
        if result.outcome is Failed(why) {
          refuse(why)
        }
        model.set_marker(Int32::max(model.marker(), i + 1))
      }
    }
    if !model.parts_known() {
      refuse(
        "the design's joints can't be worked out here with the position captured",
      )
    }
    id
  })
}
