///|
/// `bodies` (none: all but standard parts), `diameters` (`[[from, to], …]`), `slots`, `touching`
/// and `axis_tolerance`. The answer has the names the original's has, and `broken`: what hole steps
/// left that is in no list, being open to the side by half a turn or more.
fn hole_stacks(model : @build.Model, fields : Map[String, Json]) -> Json raise {
  let usual = @inspect.StackRules::usual()
  let length = (key : String, usual : Double, most : Double) => {
    let x = number_or(fields, key, usual)
    if !(x >= 0.0 && x <= most) {
      raise Unfit("`\{key}` must be a number from 0 to \{most}")
    }
    x
  }
  let diameters = match fields.get("diameters") {
    None | Some(Null) => []
    Some(Array(list)) if list.length() <= 64 =>
      list.map(range => {
        guard range is [Number(a, ..), Number(b, ..)] && a <= b else {
          raise Unfit("each of `diameters` must be a smallest and a largest")
        }
        (a, b)
      })
    _ => raise Unfit("`diameters` must be a list of at most 64")
  }
  let found = @inspect.stacks_among(
    model,
    names=titles(fields, "bodies").unwrap_or([]),
    rules={
      touching: length("touching", usual.touching, 10.0),
      offset: length("axis_tolerance", usual.offset, 10.0),
      slots: match fields.get("slots") {
        None | Some(Null) | Some(True) => true
        Some(False) => false
        _ => raise Unfit("`slots` must be true or false")
      },
      diameters,
    },
  )
  // To a nanometre.
  let round = (x : Double) => Json::number((x * 1.0e6).round() / 1.0e6 + 0.0)
  let at = (p : @values.Vec3) => Json::array([p.x, p.y, p.z].map(round))
  let with_slot = (item : Map[String, Json], slot : @inspect.Slot?) => {
    if slot is Some(slot) {
      item["slot"] = {
        "length_mm": round(slot.length),
        "along": at(slot.along),
      }
    }
    Json::object(item)
  }
  let stacks = found.stacks.map(s => {
    let layers = s.layers.map(l => {
      with_slot(
        {
          "body": Json::string(found.titles[l.body]),
          "d_mm": round(l.d),
          "t": [round(l.t.0), round(l.t.1)],
        },
        l.slot,
      )
    })
    let item : Map[String, Json] = {
      "axis": at(s.axis),
      "start": at(s.start),
      "end": at(s.end),
      "grip_mm": round(s.grip),
      "layers": Json::array(layers),
    }
    Json::object(item)
  })
  let lone = found.lone.map(h => {
    with_slot(
      {
        "body": Json::string(found.titles[h.body]),
        "d_mm": round(h.d),
        "at": at(h.at),
        "axis": at(h.axis),
        "depth_mm": round(h.depth),
      },
      h.slot,
    )
  })
  Json::object({
    "stacks": Json::array(stacks),
    "lone": Json::array(lone),
    // The original's answer says nothing of these.
    "broken": Json::array(
      found.broken.map(h => {
        "body": Json::string(h.body),
        "feature": Json::number(h.source.0.to_double()),
        "name": Json::string(h.source.1),
        "at": at(h.at),
        "axis": at(h.axis),
        "d_mm": round(h.diameter),
      }),
    ),
    "unchecked": reasons(found.unchecked),
  })
}
