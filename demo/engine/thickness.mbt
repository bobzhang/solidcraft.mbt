///|
fn thick_place(p : @inspect.ThickPlace) -> Map[String, Json] {
  let place : Map[String, Json] = {
    "thickness": Json::number(p.thickness),
    "at": point_json(p.at),
    "face": Json::number(p.face.to_double()),
  }
  if p.centre is Some(centre) {
    place["centre"] = point_json(centre)
  }
  place
}

///|
/// The thickness of every shown body behind its faces. `method` is `ray`, straight in to where
/// the material ends, or `ball`, the largest ball that fits; `min` (1 mm) and `max` (none) are
/// the limits to count by. Points within `edge_margin` of a sharp edge are left out. With
/// `places` each body lists that many of its faces with points under `min`, and with `mesh` the
/// corners and triangles to colour, null where a corner has no thickness.
fn thickness(model : @build.Model, fields : Map[String, Json]) -> Json raise {
  let gauge : @inspect.Gauge = match fields.get("method") {
    None | Some(Null | String("ray")) => Ray
    Some(String("ball")) => Ball
    _ => raise Unfit("`method` must be \"ray\" or \"ball\"")
  }
  let least = number_or(fields, "min", 1.0)
  let most = match fields.get("max") {
    None | Some(Null) => None
    _ => Some(number_or(fields, "max", 0.0))
  }
  guard least > 0.0 && least < 1.0e6 else {
    raise Unfit("`min` must be more than 0 and less than 1000000 mm")
  }
  if most is Some(most) && !(most > least && most < 1.0e6) {
    raise Unfit("`max` must be more than `min` and less than 1000000 mm")
  }
  let listed = number_or(fields, "places", 0.0)
  guard listed == 0.0 ||
    (listed >= 1.0 && listed <= 256.0 && listed == listed.floor()) else {
    raise Unfit("`places` must be a whole number from 1 to 256")
  }
  let (bodies, past) = @inspect.thicknesses(
    model,
    gauge~,
    margin=number_or(fields, "edge_margin", 0.0),
  )
  let count = (n : Int32) => Json::number(n.to_double())
  let list = bodies.map(b => {
    let item : Map[String, Json] = { "body": Json::string(b.title) }
    if b.why is Some(why) {
      item["why"] = Json::string(why)
    }
    guard b.found is Some(found) else { return Json::object(item) }
    item["measured"] = count(found.measured())
    item["near_edge"] = count(found.near_edge.filter(x => x).length())
    if found.not_measured() is Some(why) {
      item["not_measured"] = Json::string(why)
    }
    if found.thinnest() is Some(place) {
      item["thinnest"] = Json::object(thick_place(place))
    }
    if found.thickest() is Some(place) {
      item["thickest"] = Json::object(thick_place(place))
    }
    item["below_min"] = count(found.below(least))
    if most is Some(most) {
      item["above_max"] = count(found.above(most))
    }
    if listed > 0.0 {
      let faces = found.thin_faces(least)
      item["thin_faces"] = count(faces.length())
      item["thin_places"] = Json::array(
        faces[:Int32::min(faces.length(), listed.to_int())]
        .to_owned()
        .map(f => {
          let place = thick_place(f.0)
          place["points"] = count(f.1)
          Json::object(place)
        }),
      )
    }
    if fields.get("mesh") is Some(True) {
      item["positions"] = Json::array(found.places.map(p => point_json(p.0)))
      item["triangles"] = Json::array(
        found.triangles.map(t => [count(t.0), count(t.1), count(t.2)]),
      )
      item["shades"] = Json::array(
        found
        .shades()
        .map(t => {
          match t {
            Some(t) => Json::number(t)
            None => Json::null()
          }
        }),
      )
    }
    Json::object(item)
  })
  {
    "bodies": Json::array(list),
    // Bodies past the most one call measures.
    "left_out": Json::array(past.map(title => Json::string(title))),
  }
}
