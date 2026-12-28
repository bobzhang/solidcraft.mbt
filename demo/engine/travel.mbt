///|
/// The placed component an id or a name means, as the original looks it up.
fn placement_meant(
  setting : @joints.Setting,
  item : Json,
) -> UInt64 raise Unfit {
  let parts = setting.parts
  let found = match item {
    Number(id, ..) => parts.iter().find_first(p => p.id.to_double() == id)
    String(name) =>
      match parts.iter().find_first(p => p.name == name) {
        Some(p) => Some(p)
        None =>
          parts
          .iter()
          .find_first(p => {
            setting.names.get(p.component) is Some(own) && own == name
          })
      }
    _ => None
  }
  guard found is Some(p) else {
    raise Unfit("there is no placed component \{item.stringify()}")
  }
  p.id
}

///|
/// `sweep_clearance`: `{"occurrence", "direction": [x, y, z] or "joint", "from", "to", "step", "bodies",
/// "against", "clearance", "contact_tolerance", "ignore_after_contact"}`. Bodies are named by
/// themselves or by the component they are in. The answer has the names the original's has, and
/// `unread`: the bodies whose shape isn't known, and `surfaces` with `surfaces_note`: those that are
/// open, which the original refuses.
fn sweep_clearance(
  model : @build.Model,
  fields : Map[String, Json],
) -> Json raise {
  let setting = model.joint_setting()
  let shown = model.bodies()
  // The bodies one name means.
  let meant = (item : Json) => {
    if item is String(title) && shown.any(b => b.title == title) {
      return [title]
    }
    guard item is String(_) else {
      raise Unfit("bodies are given by their names or that of their component")
    }
    let id = placement_meant(setting, item)
    let own = shown.filter(b => b.path.contains(id)).map(b => b.title)
    if own.is_empty() {
      raise Unfit("\{item.stringify()} holds no body")
    }
    own
  }
  let listed = (key : String) => {
    let list = match fields.get(key) {
      None | Some(Null) => return None
      Some(Array(list)) => list
      Some(one) => [one]
    }
    let out = []
    for item in list {
      for title in meant(item) {
        if !out.contains(title) {
          out.push(title)
        }
      }
    }
    Some(out)
  }
  let needed = (key : String) => {
    guard fields.get(key) is Some(Number(x, ..)) else {
      raise Unfit("`\{key}` must be a number")
    }
    x
  }
  let occurrence = placement_meant(
    setting,
    fields.get("occurrence").unwrap_or(Json::null()),
  )
  let mut angle = false
  let travel : @inspect.Travel = match
    (fields.get("direction"), fields.get("joint")) {
    (Some(Array([Number(x, ..), Number(y, ..), Number(z, ..)])), None) =>
      Slide(@values.vec3(x, y, z))
    (None, Some(wanted)) => {
      let joint = model.joints().joints
        .iter()
        .find_first(j => {
          match wanted {
            Number(id, ..) => j.id.to_double() == id
            String(name) => j.name == name
            _ => false
          }
        })
      guard joint is Some(joint) else {
        raise Unfit("there is no joint \{wanted.stringify()}")
      }
      angle = joint.kind.is_angle(0)
      Drive(joint.id)
    }
    _ => raise Unfit("give either a `direction` [x, y, z] or a `joint`")
  }
  let bodies = match listed("bodies") {
    None => []
    Some(list) => {
      let own = list.filter(t => {
        shown.any(b => b.title == t && b.path.contains(occurrence))
      })
      if own.is_empty() {
        raise Unfit("`bodies` must be of the component that moves")
      }
      own
    }
  }
  let against = listed("against").map(list => {
    list.filter(t => {
      !shown.any(b => b.title == t && b.path.contains(occurrence))
    })
  })
  let let_go = []
  match fields.get("ignore_after_contact") {
    None | Some(Null) => ()
    Some(given) => {
      let list = match given {
        Array(list) => list
        one => [one]
      }
      for item in list {
        let_go.push(
          match item {
            Array([a, b]) => @inspect.LetGo::Between(meant(a), meant(b))
            _ => Bodies(meant(item))
          },
        )
      }
    }
  }
  let step = needed("step")
  let found = @inspect.travel(model, {
    occurrence,
    travel,
    from: needed("from"),
    to: needed("to"),
    step,
    bodies,
    against,
    gap: number_or(fields, "clearance", 0.0),
    tolerance: match fields.get("contact_tolerance") {
      None | Some(Null) => None
      Some(_) => Some(number_or(fields, "contact_tolerance", 0.0))
    },
    let_go,
  })
  let number = (x : Double) => Json::number(x + 0.0)
  let maybe = (x : Double?) => {
    match x {
      Some(x) => number(x)
      None => Json::null()
    }
  }
  let pairs = found.pairs.map(p => {
    let item : Map[String, Json] = {
      "a": Json::string(p.a),
      "b": Json::string(p.b),
      "min_clearance": maybe(p.least.map(l => l.0)),
      "at": maybe(p.least.map(l => l.1)),
      "overlap_intervals": Json::array(
        p.runs.map(r => Json::array([number(r.0), number(r.1)])),
      ),
      "first_contact": maybe(p.first),
      "unchecked_steps": whole(p.unchecked),
    }
    if p.points is Some((on_a, on_b)) {
      item["from"] = point_json(on_a)
      item["to"] = point_json(on_b)
    }
    Json::object(item)
  })
  let unit = if angle { "degrees" } else { "mm" }
  let answer : Map[String, Json] = {
    "pairs": Json::array(pairs),
    "intended": Json::array(
      found.intended.map(i => {
        "a": Json::string(i.0),
        "b": Json::string(i.1),
        "reason": Json::string(i.2),
      }),
    ),
    "steps": whole(found.places),
    "pairs_tested": whole(found.pairs.length()),
    "pairs_culled": whole(found.apart),
    "measurements": whole(found.measured),
    "unread": reasons(found.unread),
    "sampling": Json::string(
      "Measured only at the \{found.places} places tried, at most \{step} \{unit} apart: a closer pass between two of them is not ruled out.",
    ),
  }
  if !found.surfaces.is_empty() {
    answer["surfaces"] = Json::array(found.surfaces.map(t => Json::string(t)))
    let named = found.surfaces.map(t => "`\{t}`").join(", ")
    answer["surfaces_note"] = Json::string(
      "\{named} \{if found.surfaces.length() == 1 { "is an open surface" } else { "are open surfaces" }}, not solid. This port measures distances to open surfaces; SolidCraft refuses to.",
    )
  }
  if !found.not_checked.is_empty() {
    answer["not_checked"] = Json::array(
      found.not_checked.map(t => Json::string(t)),
    )
  }
  if found.cut_short {
    answer["refinement_truncated"] = Json::boolean(true)
  }
  Json::object(answer)
}
