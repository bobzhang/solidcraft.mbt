///|
/// Place parts as their mirror images, as `component` says.
fn mirror_parts(s : Session, asked : Map[String, Json]) -> Json raise {
  let sources = parts_asked(s, asked)
  let mut frame = 0UL
  let plane = match (asked.get("face"), asked.get("plane")) {
    (Some(face), _) => {
      let (body, _) = body_of(s, Some(face))
      guard face is Object({ "face": Number(index, ..), .. }) else {
        raise Unfit("Pick a flat face.")
      }
      frame = s.active.component
      s.model.plane_of_face(body, index.to_int(), frame~, path=s.active.path) catch {
        e => raise unjointed(e)
      }
    }
    (None, Some(String(name))) => {
      // XY, XZ and YZ are those of the active component.
      frame = s.active.component
      plane_choice(s, name)
    }
    (None, Some(plane)) => plane
    _ => raise Unfit("Pick a plane to mirror across.")
  }
  let along = match asked.get("along") {
    Some(String("X")) => Some(0)
    Some(String("Y")) => Some(1)
    Some(String("Z")) => Some(2)
    _ => None
  }
  let made = @components.mirror(
    s.model,
    sources,
    plane,
    frame~,
    opposite=asked.get("opposite") is Some(True),
    along?,
    follow=!(asked.get("follow") is Some(False)),
  )
  Json::object({
    "mirrored": Json::array(
      made.map(m => {
        Json::object({
          "source": Json::number(m.source.to_double()),
          "occurrence": Json::number(m.occurrence.to_double()),
          "component": Json::number(m.component.to_double()),
          "name": Json::string(m.name),
          "axis": Json::string(["X", "Y", "Z"][m.axis]),
          "doubtful": Json::boolean(m.doubtful),
        })
      }),
    ),
  })
}
