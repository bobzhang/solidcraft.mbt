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

///|
/// `body`, `within` (`{min, max}`) and `angle_tolerance_deg`: the holes of the bodies and the lines
/// of a hole table. The answer has the names the original's has, `broken` and `closed` for what is in
/// no line of the table, and `unsure` for the bodies whose threads aren't all known.
fn hole_table(model : @build.Model, fields : Map[String, Json]) -> Json raise {
  let most = number_or(fields, "angle_tolerance_deg", @inspect.USUAL_LEAN)
  if !(most >= 0.0 && most <= 90.0) {
    raise Unfit(
      "`angle_tolerance_deg` must be a number of degrees from 0 to 90",
    )
  }
  let names = match fields.get("body") {
    None | Some(Null) => []
    Some(String(name)) => [name]
    _ => raise Unfit("`body` must be the name of a body")
  }
  let corner = (list : Json?) => {
    guard list is Some(Array([Number(x, ..), Number(y, ..), Number(z, ..)])) else {
      raise Unfit("`within` must be {min: [x, y, z], max: [x, y, z]}")
    }
    @values.vec3(x, y, z)
  }
  let found = match fields.get("within") {
    None => @inspect.holes_of(model, names~)
    Some(box) => {
      guard box is Object(box) else {
        raise Unfit("`within` must be {min: [x, y, z], max: [x, y, z]}")
      }
      let within = (corner(box.get("min")), corner(box.get("max")))
      @inspect.holes_of(model, names~, within~)
    }
  }
  // To a nanometre.
  let round = (x : Double) => Json::number((x * 1.0e6).round() / 1.0e6 + 0.0)
  let at = (p : @values.Vec3) => Json::array([p.x, p.y, p.z].map(round))
  let seats = (item : Map[String, Json], h : @inspect.Hole) => {
    if h.counterbore is Some(c) {
      item["counterbore"] = {
        "diameter": round(c.diameter),
        "depth": round(c.depth),
      }
    }
    if h.countersink is Some(c) {
      item["countersink"] = {
        "diameter": round(c.diameter),
        "angle_deg": round(c.angle),
      }
    }
  }
  let holes = found.holes.map(h => {
    let item : Map[String, Json] = {
      "body": Json::string(h.body),
      "center": at(h.center),
      "axis": at(h.axis),
      "diameter": round(h.diameter),
      "depth": round(h.depth),
      "through": Json::boolean(h.through),
    }
    if h.thread is Some(t) {
      let thread : Map[String, Json] = {
        "designation": Json::string(t.designation),
        "hand": hand_json(t.hand),
        "modeled": Json::boolean(t.modeled),
      }
      if t.class is Some(class) {
        thread["class"] = Json::string(class)
      }
      item["thread"] = Json::object(thread)
    }
    seats(item, h)
    if h.source is Some((id, name)) {
      item["source_feature"] = {
        "id": Json::number(id.to_double()),
        "name": Json::string(name),
      }
    }
    if h.lean is Some(lean) {
      item["normal_deviation_deg"] = Json::number(
        (lean * 1.0e4).round() / 1.0e4 + 0.0,
      )
    }
    item["off_normal"] = Json::boolean(h.lean is Some(lean) && lean > most)
    Json::object(item)
  })
  let groups = found.groups.map(g => {
    let item : Map[String, Json] = {
      "diameter": round(g.like.diameter),
      "depth": round(g.like.depth),
      "through": Json::boolean(g.like.through),
    }
    if g.like.thread is Some(t) {
      item["thread"] = Json::string(t.designation)
    }
    seats(item, g.like)
    item["quantity"] = Json::number(g.holes.length().to_double())
    item["holes"] = Json::array(g.holes.map(i => Json::number(i.to_double())))
    Json::object(item)
  })
  let out : Map[String, Json] = {
    "holes": Json::array(holes),
    "groups": Json::array(groups),
    "angle_tolerance_deg": Json::number(most),
    // The original's answer says nothing of these.
    "broken": Json::array(
      found.broken.map(h => {
        "body": Json::string(h.body),
        "source_feature": {
          "id": Json::number(h.source.0.to_double()),
          "name": Json::string(h.source.1),
        },
        "at": at(h.at),
        "axis": at(h.axis),
        "diameter": round(h.diameter),
      }),
    ),
    "closed": Json::array(
      found.closed.map(h => {
        let item : Map[String, Json] = {
          "body": Json::string(h.body),
          "at": at(h.at),
          "axis": at(h.axis),
          "diameter": round(h.diameter),
        }
        if h.source is Some((id, name)) {
          item["source_feature"] = {
            "id": Json::number(id.to_double()),
            "name": Json::string(name),
          }
        }
        Json::object(item)
      }),
    ),
    "unchecked": reasons(found.unchecked),
    "unsure": reasons(found.unsure),
  }
  if fields.contains("within") {
    out["outside_within"] = Json::number(found.outside.to_double())
  }
  Json::object(out)
}
