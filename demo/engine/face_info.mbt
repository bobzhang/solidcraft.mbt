///|
/// `face_kernel_info`: `body` and `face`, its number. The answer has the names the original's has,
/// but for how long the steps took to build, which isn't kept here.
fn face_kernel_info(s : Session, fields : Map[String, Json]) -> Json raise {
  let (_, body, brep) = s.body_meant(fields.get("body"))
  guard fields.get("face") is Some(Number(at, ..)) &&
    at == at.floor() &&
    at >= 0.0 &&
    at < brep.faces.length().to_double() &&
    @inspect.FaceInfo::of(brep, at.to_int()) is Some(info) else {
    raise Unfit(
      "\{body.title} has \{brep.faces.length()} faces, numbered from 0: say which `face`",
    )
  }
  let pair = (p : (Int32, Int32)) => Json::array([whole(p.0), whole(p.1)])
  let span = (p : (Double, Double)) => {
    Json::array([Json::number(p.0), Json::number(p.1)])
  }
  let out : Map[String, Json] = {
    "body": Json::string(body.title),
    "face": whole(at.to_int()),
    "name": Json::null(),
    "exact": false,
    "kind": Json::string(info.kind.id()),
    "nurbs_form": Json::boolean(info.nurbs_form),
    "forward": match info.forward {
      Some(forward) => Json::boolean(forward)
      None => Json::null()
    },
    "loops": whole(info.loops),
    "edges": whole(info.edges),
    "seam_edges": whole(info.seams),
    "vertices": whole(info.vertices),
    "edge_curves": Json::array(
      info.curves.map(c => { "curve": Json::string(c.0), "count": whole(c.1) }),
    ),
    "domain": Json::array([span(info.domain.0), span(info.domain.1)]),
  }
  if body.faces.get(at.to_int()) is Some(named) && named.name != "" {
    out["name"] = Json::string(named.name)
    out["exact"] = Json::boolean(named.verified)
    if named.name.strip_prefix("F") is Some(rest) &&
      rest.split_once(":") is Some((id, _)) &&
      s.model.features().iter().find_first(f => f.id.to_string()[:] == id)
      is Some(made) {
      out["made_by"] = {
        "id": Json::number(made.id.to_double()),
        "name": Json::string(made.name),
      }
    }
  }
  if info.blend is Some(id) {
    out["blend"] = Json::string(id)
  }
  if info.profile is Some(id) {
    out["profile"] = Json::string(id)
  }
  if info.net is Some(net) {
    out["net"] = {
      "degree": pair(net.degree),
      "points": pair(net.points),
      "knots": pair(net.knots),
      "rational": Json::boolean(net.rational),
    }
  }
  if info.tolerance is Some(t) {
    out["tolerance"] = Json::number(t)
  }
  if info.area is Some(area) {
    out["area"] = Json::number(area)
  }
  match info.shape {
    Some(Round(origin, axis, radius)) =>
      out["cylinder"] = {
        "origin": point_json(origin),
        "axis": point_json(axis),
        "radius": Json::number(radius),
      }
    Some(Tapered(apex, axis, angle)) =>
      out["cone"] = {
        "apex": point_json(apex),
        "axis": point_json(axis),
        "half_angle_deg": Json::number(angle),
      }
    Some(Ball(center, radius)) =>
      out["sphere"] = {
        "center": point_json(center),
        "radius": Json::number(radius),
      }
    Some(Ring(center, axis, major, minor)) =>
      out["torus"] = {
        "center": point_json(center),
        "axis": point_json(axis),
        "major": Json::number(major),
        "minor": Json::number(minor),
      }
    None => ()
  }
  Json::object(out)
}

///|
/// `surface_types`: the kind of every face of the bodies shown, for the view that colours them by
/// it. `kinds` are those there are with their colours, in the original's order; `bodies` has for
/// each body the place of each face's kind among them. A body whose shape isn't known has none.
fn surface_types(s : Session) -> Json {
  let kinds = s.shown.map(b => {
    match b.brep {
      Some(brep) => brep.faces.map(@inspect.FaceKind::of)
      None => []
    }
  })
  let there = @inspect.face_kinds.filter(k => {
    kinds.any(faces => faces.contains(k))
  })
  {
    "kinds": Json::array(
      there.map(k => {
        "kind": Json::string(k.id()),
        "color": match k.color() {
          Some((r, g, b)) => [whole(r), whole(g), whole(b)]
          None => Json::null()
        },
      }),
    ),
    "bodies": Json::array(
      kinds.map(faces => {
        Json::array(faces.map(k => whole(there.search(k).unwrap_or(0))))
      }),
    ),
  }
}
