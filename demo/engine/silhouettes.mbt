///|
/// The outline asked for with `view` (front, back, left, right, top, bottom or iso; front) or
/// `camera` (`{"target": [x, y, z], "yaw", "pitch", "distance", "fov"}`, in radians), `bodies`
/// (titles; the visible ones) and `rows` (240); how many bodies it is of, and those whose
/// perforations are not seen through.
fn outlined(
  s : Session,
  fields : Map[String, Json],
) -> (@inspect.Silhouette, Int32, Array[Json]) raise {
  let view = fields.get("view")
  let camera = fields.get("camera")
  if view is Some(_) && camera is Some(_) {
    raise Unfit("give `view` or `camera`, not both")
  }
  let eye : @inspect.Eye = match (view, camera) {
    (_, Some(Object(c))) => {
      guard c.get("target")
        is Some(Array([Number(x, ..), Number(y, ..), Number(z, ..)])) else {
        raise Unfit("the camera's `target` must be a point")
      }
      let needed = (key : String) => {
        guard c.get(key) is Some(Number(n, ..)) else {
          raise Unfit("the camera needs a number `\{key}`")
        }
        n
      }
      {
        target: @values.vec3(x, y, z),
        yaw: needed("yaw"),
        pitch: needed("pitch"),
        distance: needed("distance"),
        fov: number_or(c, "fov", 0.0),
      }
    }
    (_, Some(_)) => raise Unfit("`camera` must be an object")
    (None, _) | (Some(String(_)), _) => {
      let name = if view is Some(String(name)) { name } else { "front" }
      guard @inspect.Eye::named(name) is Some(eye) else {
        raise Unfit("there is no such view: \{name}")
      }
      eye
    }
    _ => raise Unfit("`view` must be the name of a view")
  }
  let names = titles(fields, "bodies")
  for name in names.unwrap_or([]) {
    if !s.shown.iter().any(b => b.title == name) {
      raise Unfit("there is no body \{name}")
    }
  }
  let meshes = []
  let plain = []
  for b in s.shown {
    let wanted = match names {
      Some(names) => names.contains(b.title)
      None => b.visible
    }
    if wanted {
      guard b.brep is Some(brep) else {
        raise Unfit("\{b.title} has no shape here")
      }
      meshes.push(@tess.tessellate(brep, quality))
      if b.holes is Some(_) {
        plain.push(Json::string(b.title))
      }
    }
  }
  let rows = number_or(fields, "rows", 240.0)
  if rows != rows.floor() {
    raise Unfit("`rows` must be a whole number")
  }
  let found = @inspect.silhouette(
    meshes,
    eye,
    rows=rows.clamp(min=16.0, max=1024.0).to_int(),
  )
  (found, meshes.length(), plain)
}

///|
/// What bodies cover in a view; see `outlined` for what it takes. The answer has the names the
/// original's has; `mask` lists for each row from the top the covered stretches `[from, to]`, and
/// `perforations_left_out` the bodies whose perforations are not seen through.
fn silhouette(s : Session, fields : Map[String, Json]) -> Json raise {
  let (found, bodies, plain) = outlined(s, fields)
  let short = (x : Double) => {
    Json::number(
      if x.abs() < 1.0e12 {
        (x * 10000.0).round() / 10000.0
      } else {
        x
      },
    )
  }
  let clean = (p : @values.Vec3) => {
    Json::array(
      [p.x, p.y, p.z].map(x => {
        Json::number(if x.abs() < 1.0e-12 { 0.0 } else { x })
      }),
    )
  }
  let whole = (n : Int32) => Json::number(n.to_double())
  let out : Map[String, Json] = {
    "width": whole(found.width),
    "height": whole(found.height),
    "mm_per_px": short(found.mm_per_px),
    "box_mm": [
      [short(found.lo.0), short(found.lo.1)],
      [short(found.hi.0), short(found.hi.1)],
    ],
    "right": clean(found.right),
    "up": clean(found.up),
    "projection": Json::string(
      if found.perspective {
        "perspective"
      } else {
        "parallel"
      },
    ),
    "bodies": whole(bodies),
    "triangles": whole(found.triangles),
    "mask": Json::array(
      found.rows.map(row => {
        Json::array(
          row.map(span => Json::array([whole(span.0), whole(span.1)])),
        )
      }),
    ),
  }
  if !plain.is_empty() {
    out["perforations_left_out"] = Json::array(plain)
  }
  Json::object(out)
}
