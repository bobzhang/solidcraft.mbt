///|
/// Copy a component with everything in it: `component`, or `bodies` picked (`[{key}]`) of one part;
/// `occurrence` with `path` says which placement of it. The copy goes beside it, or into `parent`,
/// moved by `translate` [x, y, z]; with `in_place` it stands where the source does, in the
/// placement `parent_path` of `parent`, the active one when it is the active component.
fn paste_new(s : Session, asked : Map[String, Json]) -> Json raise {
  let mut path = places_in(asked.get("path"))
  let mut source = id_of(asked.get("occurrence"))
  if bodies_asked(s, asked.get("bodies")) is [(_, Some(at)), ..] &&
    at.last() is Some(last) {
    path = Some(at)
    source = Some(last)
  }
  let component = id_of(asked.get("component"))
  if component is None && source is None {
    raise Unfit("Say which component.")
  }
  let by = match asked.get("translate") {
    None | Some(Null) => (0.0, 0.0, 0.0)
    Some([Number(x, ..), Number(y, ..), Number(z, ..)]) => (x, y, z)
    _ => raise Unfit("`translate` must be [x, y, z] in mm")
  }
  let parent = id_of(asked.get("parent"))
  let made = @components.paste_new(
    s.model,
    component?,
    source?,
    path?,
    parent?,
    parent_path?=match places_in(asked.get("parent_path")) {
      Some(path) => Some(path)
      None if parent == Some(s.active.component) => Some(s.active.path)
      None => None
    },
    in_place=asked.get("in_place") is Some(True),
    by~,
  )
  let ids = (ids : Array[UInt64]) => {
    Json::array(ids.map(id => Json::number(id.to_double())))
  }
  Json::object({
    "component": Json::number(made.component.to_double()),
    "occurrence": Json::number(made.occurrence.to_double()),
    "name": Json::string(made.name),
    "components": Json::number(made.components.to_double()),
    "features": ids(made.features),
    "bodies": texts(made.bodies),
    "notices": texts(made.notices),
  })
}
