// The cuts a design keeps by name, for the page's Section Analysis.

///|
/// `[{"name", "planes": [{"id", "origin", "normal", "hidden", "slice"}], "hatch", "fault"}]`:
/// `fault` says why a cut from a file can't be shown. Or `{"error"}`.
#export_name("saved_sections")
pub fn saved_sections() -> String {
  let answer = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    Json::array(s.model.design.saved_sections().map(section_json))
  } catch {
    e => { "error": Json::string(reason(e)) }
  }
  answer.stringify()
}

///|
fn section_json(section : @design.SavedSection) -> Json {
  let planes = section.planes.map(p => {
    let plane : Map[String, Json] = {
      "id": Json::number(p.id.to_double()),
      "origin": point_json(p.origin),
      "normal": point_json(p.normal),
      "hidden": Json::boolean(p.hidden),
    }
    if p.slice is Some(t) {
      plane["slice"] = Json::number(t)
    }
    Json::object(plane)
  })
  let item : Map[String, Json] = {
    "name": Json::string(section.name),
    "planes": Json::array(planes),
    "hatch": Json::boolean(section.hatch),
  }
  if section.fault() is Some(why) {
    item["fault"] = Json::string(why)
  }
  Json::object(item)
}

///|
/// `{"act": "save", "name", "planes", "hatch"}`, `{"act": "rename", "name", "to"}` or
/// `{"act": "delete", "name"}`; what went wrong, or nothing.
#export_name("section")
pub fn section(text : String) -> String {
  changed(solve=false, s => {
    let design = s.model.design
    match @json.parse(text) {
      { "act": "save", "name": String(name), "planes": Array(planes), .. } as given =>
        design.save_section({
          name,
          planes: planes.map(read_plane),
          hatch: !(given is { "hatch": False, .. }),
        })
      { "act": "rename", "name": String(name), "to": String(to), .. } =>
        design.rename_section(name, to)
      { "act": "delete", "name": String(name), .. } =>
        design.delete_section(name)
      _ => raise Unfit("This is no change of the sections.")
    }
  })
}

///|
fn read_plane(json : Json) -> @design.SectionPlane raise Unfit {
  let point = (p : Json?) => {
    guard p is Some([Number(x, ..), Number(y, ..), Number(z, ..)]) else {
      raise Unfit("a plane needs its `origin` and its `normal`")
    }
    @values.vec3(x, y, z)
  }
  guard json is Object({ "id": Number(id, ..), .. } as fields) &&
    id >= 1.0 &&
    id <= 6.0 &&
    id == id.floor() else {
    raise Unfit("each plane needs an `id` from 1 to 6")
  }
  {
    id: id.to_uint64(),
    origin: point(fields.get("origin")),
    normal: point(fields.get("normal")),
    hidden: fields.get("hidden") == Some(Json::boolean(true)),
    slice: match fields.get("slice") {
      None | Some(Null) => None
      Some(Number(t, ..)) => Some(t)
      _ => raise Unfit("`slice` must be a thickness")
    },
  }
}
