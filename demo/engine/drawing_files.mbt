// A drawing in a file of its own (.scdwg), which names the design file it draws: `drawing.save_file`
// and `drawing.open_file` of SolidCraft. There the design's file leaves such a drawing out; here it
// stays in the design as well.

///|
/// The drawing with other fields at its top, read and checked anew.
fn drawing_with(
  d : @drawing.Drawing,
  change : (Map[String, Json]) -> Unit raise,
) -> @drawing.Drawing raise {
  guard d.to_json() is Object(fields) else {
    raise Unfit("The drawing can't be written.")
  }
  let fields = fields.copy()
  change(fields)
  let files = Map::from_array(d.files())
  @drawing.Drawing::read(Json::object(fields), files=part => files.get(part))
}

///|
/// Its sources, the design it is in given the path `file`; without one, that path taken away.
fn with_design_file(
  d : @drawing.Drawing,
  file : String?,
  from? : String,
) -> @drawing.Drawing raise {
  drawing_with(d, fields => {
    fields["sources"] = Json::array(
      list_of(fields.get("sources")).map(source => {
        guard source is Object(source) else { return source }
        let source = source.copy()
        match (file, source.get("path")) {
          (Some(file), None) => source["path"] = Json::string(file)
          (None, Some(String(path))) if from is Some(from) && path == from =>
            source.remove("path")
          _ => ()
        }
        Json::object(source)
      }),
    )
  })
}

///|
/// The design file a drawing's file draws: its first source with a path.
fn drawn_file(d : @drawing.Drawing) -> String? {
  guard d.to_json() is Object(fields) else { return None }
  list_of(fields.get("sources"))
  .iter()
  .filter_map(source => {
    match source {
      Object({ "path": String(path), .. }) => Some(path)
      _ => None
    }
  })
  .head()
}

///|
/// The name at the end of a path, without a design's ending.
fn design_name(path : String) -> String {
  let parts = path.split("/").map(x => x.to_owned()).to_array()
  let name = parts.last().unwrap_or(path)
  for ending in [".solidcraft", ".sc"] {
    if name.strip_suffix(ending) is Some(name) {
      return name.to_owned()
    }
  }
  name
}

///|
/// The drawing from a file, for the design with the file name `design`: refused when it draws
/// another one, unless `anyway`.
fn drawing_from_file(
  bytes : Bytes,
  design : String,
  anyway : Bool,
  all : Array[@drawing.Drawing],
  ids : @drawing.IdSource,
) -> @drawing.Drawing raise {
  let d = @drawing.Drawing::of_file(bytes)
  guard drawn_file(d) is Some(path) else {
    raise Unfit(
      "The file names no design it draws. A template is used under “Template”.",
    )
  }
  guard anyway || design_name(path) == design_name(design) else {
    raise Unfit(
      "The file is a drawing of \{design_name(path)}, not of \{design_name(design)}.",
    )
  }
  let d = with_design_file(d, None, from=path)
  let taken = Set::from_array(all.map(d => d.id))
  if !taken.contains(d.id) {
    return d
  }
  let id = ids.next(taken)
  drawing_with(d, fields => fields["id"] = id_text(id))
}
