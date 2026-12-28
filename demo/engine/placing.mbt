///|
/// `body` (number or title), `points` (1 to 256, `[x, y, z]`) and maybe `face`, the face whose
/// normal is wanted where a point is on several. For each point its `class` (inside, outside or
/// on), `distance_mm` from the body's skin, negative inside, the `closest` point there, its
/// `face` by number, and `normal`, which way is out there.
fn place_points(s : Session, fields : Map[String, Json]) -> Json raise {
  let (_, body, brep) = s.body_meant(fields.get("body"))
  if body.holes is Some(_) {
    raise Unfit(
      "the perforations of \{body.title} are not in the shape it has here",
    )
  }
  guard fields.get("points") is Some(Array(list)) else {
    raise Unfit("`points` must be a list of points")
  }
  let points = list.map(p => {
    guard p is [Number(x, ..), Number(y, ..), Number(z, ..)] else {
      raise Unfit("each of `points` must be a point [x, y, z]")
    }
    @values.vec3(x, y, z)
  })
  let face = match fields.get("face") {
    None | Some(Null) => None
    Some(_) => Some(whole_or(fields, "face", 0))
  }
  let placed = @inspect.place_points(brep, points, face?)
  {
    "body": Json::string(body.title),
    "results": Json::array(
      placed.map(p => {
        let item : Map[String, Json] = {
          "class": Json::string(
            match p.class {
              Inside => "inside"
              Outside => "outside"
              On => "on"
            },
          ),
          "distance_mm": Json::number(
            match p.class {
              Inside => -p.distance
              Outside => p.distance
              On => 0.0
            },
          ),
          "closest": point_json(p.nearest),
          "face": Json::number(p.face.to_double()),
        }
        if body.faces.get(p.face) is Some(named) {
          item["face_name"] = Json::string(named.name)
        }
        if p.normal is Some(n) {
          item["normal"] = point_json(n)
        }
        Json::object(item)
      }),
    ),
  }
}
