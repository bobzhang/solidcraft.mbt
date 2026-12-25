///|
/// `a` and `b` (none: the only two bodies), by number or title, `tolerance` (0.01), `spacing`
/// (0.5), `max_points`, `max_regions` (50) and `measure_regions` (true). The answer has the names
/// the original's has; `show_a` and `show_b` of a region are the faces to colour for it.
fn compare(s : Session, fields : Map[String, Json]) -> Json raise {
  let given = (key : String) => {
    match fields.get(key) {
      Some(Null) => None
      body => body
    }
  }
  let (one, two) = match (given("a"), given("b")) {
    (None, None) if s.shown.length() == 2 =>
      (Json::number(0.0), Json::number(1.0))
    (Some(a), Some(b)) => (a, b)
    _ => raise Unfit("say which two bodies")
  }
  let (i, a, first) = s.body_meant(Some(one))
  let (j, b, second) = s.body_meant(Some(two))
  if i == j {
    raise Unfit("these must be two different bodies")
  }
  for body in [a, b] {
    if body.holes is Some(_) {
      raise Unfit(
        "the perforations of \{body.title} are not in the shape it has here",
      )
    }
  }
  let usual = @inspect.CompareRules::usual()
  let tolerance = number_or(fields, "tolerance", usual.tolerance)
  let found = @inspect.compare(first, second, rules={
    tolerance,
    spacing: number_or(fields, "spacing", usual.spacing),
    points: whole_or(fields, "max_points", usual.points),
    regions: whole_or(fields, "max_regions", usual.regions),
    exact: fields.get("measure_regions") != Some(Json::boolean(false)),
  })
  let far = (d : @inspect.Deviation) => {
    Json::object({
      "max_mm": Json::number(d.most),
      "mean_mm": Json::number(d.mean),
      "at": point_json(d.at),
      "area_beyond_mm2": Json::number(d.beyond),
      "area_mm2": Json::number(d.area),
      "points": Json::number(d.points.to_double()),
    })
  }
  let size = (m : @tess.Measures?) => {
    match m {
      Some(m) =>
        Json::object({
          "volume_mm3": Json::number(m.volume),
          "area_mm2": Json::number(m.area),
          "center_of_mass": point_json(m.centre),
          "bbox": { "min": point_json(m.min), "max": point_json(m.max) },
        })
      None => Json::null()
    }
  }
  let numbers = (list : Array[Int32]) => {
    Json::array(list.map(n => Json::number(n.to_double())))
  }
  let regions = found.regions.map(r => {
    let (show_a, show_b) = found.faces_to_show(r)
    let item : Map[String, Json] = {
      "side": Json::string(if r.in_first { "only_in_a" } else { "only_in_b" }),
      "area_a_mm2": Json::number(r.areas.0),
      "area_b_mm2": Json::number(r.areas.1),
      "max_deviation_mm": Json::number(r.most),
      "at": point_json(r.at),
      "bbox": { "min": point_json(r.lo), "max": point_json(r.hi) },
      "faces_a": numbers(r.faces.0.map(f => f.0)),
      "faces_b": numbers(r.faces.1.map(f => f.0)),
      "show_a": numbers(show_a),
      "show_b": numbers(show_b),
    }
    if r.by is Not(why) {
      item["measured_by"] = Json::string("not measured")
      item["not_measured"] = Json::string(why)
    } else {
      item["measured_by"] = Json::string(
        if r.by is Cut {
          "boolean"
        } else {
          "sampled"
        },
      )
      item["volume_mm3"] = Json::number(r.volume)
      item["center"] = point_json(r.centre)
    }
    Json::object(item)
  })
  Json::object({
    "a": size(found.sizes.0),
    "b": size(found.sizes.1),
    "deviation": {
      "a_to_b": far(found.from_first),
      "b_to_a": far(found.from_second),
    },
    "regions": Json::array(regions),
    "unlisted_regions": Json::number(found.unlisted.to_double()),
    "identical": Json::boolean(found.regions.is_empty()),
    "verdict": Json::string(found.verdict((a.title, b.title), tolerance)),
    "warnings": Json::array(found.warnings.map(w => Json::string(w))),
    "spacing_mm": Json::number(found.spacing),
  })
}
