// Whether bodies can be milled, for the page.

///|
/// `machinability`: `{"bodies": [names], "machine": "3axis" | "3plus2" | "5axis", "setups": [[x, y, z]],
/// "min_internal_radius_mm", "max_ld_ratio", "min_wall_mm", "tool_diameters_mm": [mm]}`, all of them
/// optional. Without `setups` the cutter comes from above, or from all six sides for the machines that turn the
/// part. Faces and edges are by their numbers in `mesh`; `setup` by its place in `setups`.
fn machinability(
  model : @build.Model,
  fields : Map[String, Json],
) -> Json raise {
  let list = (key : String) => {
    match fields.get(key) {
      None | Some(Null) => []
      Some(Array(list)) => list
      _ => raise Unfit("`\{key}` must be a list")
    }
  }
  let all_sides = match fields.get("machine") {
    None | Some(Null) | Some(String("3axis")) => false
    Some(String("3plus2" | "5axis")) => true
    _ => raise Unfit("`machine` must be 3axis, 3plus2 or 5axis")
  }
  let usual = @inspect.MillRules::usual(all_sides~)
  let setups = list("setups").map(x => {
    guard x is [Number(x, ..), Number(y, ..), Number(z, ..)] else {
      raise Unfit("a setup must be three numbers")
    }
    @values.vec3(x, y, z)
  })
  let found = @inspect.machinability(
    model,
    bodies=list("bodies").map(x => {
      guard x is String(name) else { raise Unfit("`bodies` must be names") }
      name
    }),
    rules={
      setups: if fields.get("setups") is (None | Some(Null)) {
        usual.setups
      } else {
        setups
      },
      least_radius: number_or(
        fields,
        "min_internal_radius_mm",
        usual.least_radius,
      ),
      most_ratio: number_or(fields, "max_ld_ratio", usual.most_ratio),
      least_wall: number_or(fields, "min_wall_mm", usual.least_wall),
      cutters: list("tool_diameters_mm").map(x => {
        guard x is Number(d, ..) else {
          raise Unfit("`tool_diameters_mm` must be numbers")
        }
        d
      }),
    },
  )
  let faces = (list : Array[(String, Int32)]) => {
    Json::array(
      list.map(f => {
        "body": Json::string(f.0),
        "face": Json::number(f.1.to_double()),
      }),
    )
  }
  let findings = found.findings.map(f => {
    let kind = match f.fault {
      SharpCorner => "sharp_internal_corner"
      SmallRadius => "small_internal_radius"
      DeepRadius => "high_ld_ratio"
      Undercut => "undercut"
      ThinWall => "thin_wall"
      NarrowGap => "narrow_gap"
      NoCutter => "no_matching_tool"
    }
    let out : Map[String, Json] = {
      "kind": Json::string(kind),
      "severity": Json::string(if f.error { "error" } else { "warning" }),
      "body": Json::string(f.body),
      "faces": Json::array(f.faces.map(i => Json::number(i.to_double()))),
      "location": point_json(f.at),
      "message": Json::string(f.text),
    }
    for
      x in [
        ("edge", f.edge.map(i => i.to_double())),
        ("measured_mm", f.measured),
        ("limit", f.limit),
        ("ratio", f.ratio),
        ("setup", f.setup.map(i => i.to_double())),
      ] {
      if x.1 is Some(v) {
        out[x.0] = Json::number(v)
      }
    }
    Json::object(out)
  })
  let answer : Map[String, Json] = {
    "setups": Json::array(found.setups.map(point_json)),
    "bodies": Json::array(found.bodies.map(b => Json::string(b))),
    "shadows_checked": Json::boolean(found.shadows),
    "thin_walls_checked": Json::boolean(found.walls_checked),
    "narrow_gaps_checked": Json::boolean(found.gaps_checked),
    "issues": Json::array(findings),
    "machinable": Json::boolean(found.count(Undercut) == 0),
    "unjudged_faces": Json::array(
      found.unjudged.map(u => {
        let out : Map[String, Json] = {
          "body": Json::string(u.0),
          "face": Json::number(u.1.to_double()),
          "surface": Json::string(u.2),
        }
        if u.3 is Some(at) {
          out["location"] = point_json(at)
        }
        Json::object(out)
      }),
    ),
    "internal_radii": Json::array(
      found.radii.map(g => {
        let out : Map[String, Json] = {
          "radius_mm": Json::number(g.radius),
          "count": Json::number(g.count.to_double()),
          "max_depth_mm": Json::number(g.depth),
          "faces": faces(g.faces),
        }
        if g.cutter is Some(d) {
          out["tool_mm"] = Json::number(d)
        }
        Json::object(out)
      }),
    ),
    "required_tools_mm": Json::array(found.needed.map(d => Json::number(d))),
    "orphan_radii": Json::array(
      found.lone.map(o => {
        "radius_mm": Json::number(o.group.radius),
        "count": Json::number(o.group.count.to_double()),
        "tool_mm": Json::number(o.cutter),
        "next_tool_mm": Json::number(o.next),
        "suggested_radius_mm": Json::number(0.5 * o.next),
        "faces": faces(o.group.faces),
      }),
    ),
  }
  if found.warning() is Some(why) {
    answer["note"] = Json::string(why)
  }
  Json::object(answer)
}
