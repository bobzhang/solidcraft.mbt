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
/// Add a step that moves the parts, all as it says or none. Its id.
pub fn capture_position(
  model : @build.Model,
  active : Active,
  moves : Array[Captured],
  name? : String,
) -> UInt64 raise @timeline.Refused {
  @timeline.changing(model, () => {
    let name = name.unwrap_or("").trim().to_owned()
    if name.length() > 256 {
      refuse("feature name is too long")
    }
    if moves.is_empty() {
      refuse("explicit capture requires at least one move or joint")
    }
    if moves.length() > 10000 {
      refuse("too many moves (at most 10000)")
    }
    let tree = { root: model.design.root(), }
    if tree.has_joints() {
      refuse(
        "the design has joints, which a captured position goes with: it can't be captured here yet",
      )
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
    for m in moves {
      if tree.occurrence(m.occurrence) is Some(o) &&
        !o.contains("base_transform") {
        o["base_transform"] = matrix_json(place_of(o))
      }
    }
    model.design.take_root(tree.root)
    let fields : Map[String, Json] = { "moves": Json::array(steps) }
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
    id
  })
}
