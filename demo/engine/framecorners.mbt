// Members of a frame taken out, and one corner of a frame finished its own way. Both change the Frame Member
// there is. Ported from `remove_member` and `multi_trim` of `crates/engine/src/cmd/frame.rs`.

///|
/// The picked members' frame and their lines, in the order they were picked.
fn frame_picked(
  s : Session,
  picked : Json?,
  what : String,
) -> (UInt64, Array[String]) raise Unfit {
  let mut frame : UInt64? = None
  let lines = []
  for found in members_picked(s, picked, what) {
    guard found
      is Object({ "feature": Number(step, ..), "line": String(line), .. }) else {
      raise Unfit("Click \{what}.")
    }
    let id = step.to_uint64()
    if frame is Some(other) && other != id {
      raise Unfit("The members must all be of one Frame Member step.")
    }
    frame = Some(id)
    lines.push(line)
  }
  guard frame is Some(id) else { raise Unfit("Click \{what}.") }
  (id, lines)
}

///|
/// The lines of a frame that has no list of them: every straight line drawn in its sketch.
fn lines_drawn(s : Session, fields : Map[String, Json]) -> Array[String] {
  guard fields.get("path_sketch") is Some(Number(id, ..)) &&
    s.model.design.sketches.search_by(k => k.id == id.to_uint64()) is Some(k) else {
    return []
  }
  let sketch = s.model.design.sketch(k).sketch catch { _ => return [] }
  let out = []
  for i, c in sketch.curves {
    if !c.construction &&
      !c.centerline &&
      c.link is None &&
      c.kind is Line(..) &&
      @sketch.line_or_arc_seg(sketch, i) is Some(Line(a~, b~)) &&
      a.dist(b) > 1.0e-6 {
      out.push(c.id)
    }
  }
  for w in sketch.wires {
    if w.link is None {
      out.push(w.id)
    }
  }
  out
}

///|
/// The line that a piece `L>X`, cut where X crosses or overlaps, is of; `None` for a whole line.
fn line_cut(known : Array[String], id : String) -> String? {
  if known.contains(id) {
    return None
  }
  let mut out : String? = None
  for line in known {
    if id.has_prefix(line + ">") &&
      out.map(l => l.length() < line.length()).unwrap_or(true) {
      out = Some(line)
    }
  }
  out
}

///|
fn strings_of(value : Json?) -> Array[String] {
  list_of(value).filter_map(x => if x is String(x) { Some(x) } else { None })
}

///|
fn pair_id(entry : Json) -> String {
  text_of(object_of(Some(entry)).get("id"))
}

///|
/// The lines a corner override names.
fn lines_named(corner : Json) -> Array[String] {
  list_of(object_of(Some(corner)).get("members")).map(m => {
    match m {
      String(line) => line
      _ => text_of(object_of(Some(m)).get("line"))
    }
  })
}

///|
/// Put `fields` in the place of what the frame `id` has, and build it.
fn frame_becomes(
  s : Session,
  id : UInt64,
  fields : Map[String, Json],
) -> @design.NewFeature raise {
  let feature : @design.NewFeature = {
    kind: "frame_member",
    title: "",
    fields,
    inputs: 0,
    bodies: 0,
  }
  s.model.design.redefine_feature(id, feature, give=[
    "body_names", "param_names",
  ])
  s.model.update()
  match s.model.features().iter().find_first(f => f.id == id) {
    Some({ outcome: Failed(why), .. }) => raise Unfit(why)
    Some({ outcome: NotCovered(what), .. }) =>
      raise Unfit("This port can't do that yet: \{what}.")
    _ => ()
  }
  feature
}

///|
/// Take the picked members out of their frame; with its last member the step goes too.
fn remove_members(
  s : Session,
  given : Map[String, Json],
) -> @design.NewFeature raise {
  let (id, picked) = frame_picked(
    s,
    given.get("taken"),
    "the members to take out",
  )
  let fields = s.model.design.feature_fields(id)
  let whole : @design.NewFeature = {
    kind: "frame_member",
    title: "",
    fields,
    inputs: 0,
    bodies: 0,
  }
  if fields.get("continuous") is Some(True) {
    s.model.design.delete_feature(id) |> ignore
    s.model.update()
    return whole
  }
  if !list_of(fields.get("groups")).is_empty() {
    raise Unfit(
      "This port can't do that yet: taking a member out of a frame with groups of lines.",
    )
  }
  let now = s.model.frame_names(id)
  if fields.contains("body_names") && !now.is_empty() {
    fields["names"] = Json::object(
      Map::from_iter(now.iter().map(n => (n.0, Json::string(n.1)))),
    )
    fields.remove("body_names")
  }
  let pairs = list_of(fields.get("pairs"))
  let listed = strings_of(fields.get("lines"))
  let lines = if listed.is_empty() { lines_drawn(s, fields) } else { listed }
  let known = [..lines, ..pairs.map(pair_id)]
  let gone : Set[String] = Set([])
  for line in picked {
    gone.insert(line_cut(known, line).unwrap_or(line))
  }
  for line in gone {
    if !known.contains(line) {
      raise Unfit("`\{line}` is not a member of that frame.")
    }
  }
  // The rest of a sketch is listed from the moment one of its own lines goes.
  if !listed.is_empty() || lines.any(l => gone.contains(l)) {
    let left = lines.filter(l => !gone.contains(l))
    if left.is_empty() {
      fields.remove("lines")
      fields.remove("path_sketch")
    } else {
      fields["lines"] = Json::array(left.map(l => Json::string(l)))
    }
  }
  let put = (name : String, left : Array[Json]) => {
    if left.is_empty() {
      fields.remove(name)
    } else {
      fields[name] = Json::array(left)
    }
  }
  put("pairs", pairs.filter(p => !gone.contains(pair_id(p))))
  put(
    "corners",
    list_of(fields.get("corners")).filter(c => {
      !lines_named(c).any(l => gone.contains(l))
    }),
  )
  // A piece goes with its line, and with the line that cut it.
  let stays = (id : String) => {
    match line_cut(known, id) {
      None => !gone.contains(id)
      Some(line) =>
        !gone.contains(line) && !gone.iter().any(x => id == "\{line}>\{x}")
    }
  }
  for name in ["names", "turns"] {
    let left = Map([])
    for id, value in object_of(fields.get(name)) {
      if stays(id) {
        left[id] = value
      }
    }
    if left.is_empty() {
      fields.remove(name)
    } else {
      fields[name] = Json::object(left)
    }
  }
  if !fields.contains("path_sketch") && !fields.contains("pairs") {
    s.model.design.delete_feature(id) |> ignore
    s.model.update()
    return whole
  }
  frame_becomes(s, id, fields)
}

///|
/// Finish the corner, crossing or overlap of the picked members its own way: the first runs through, or stays
/// whole. With `finish` "frame" what it had of its own goes.
fn finish_corner(
  s : Session,
  given : Map[String, Json],
) -> @design.NewFeature raise {
  let (id, lines) = frame_picked(
    s,
    given.get("met"),
    "the members that meet, the one that runs through first",
  )
  if lines.length() < 2 {
    raise Unfit("Click the other member of the corner too.")
  }
  let fields = s.model.design.feature_fields(id)
  let drawn = strings_of(fields.get("lines"))
  let known = [
    ..if drawn.is_empty() {
      lines_drawn(s, fields)
    } else {
      drawn
    },
    ..list_of(fields.get("pairs")).map(pair_id),
  ]
  let whole = []
  for line in lines {
    let line = line_cut(known, line).unwrap_or(line)
    if !whole.contains(line) {
      whole.push(line)
    }
  }
  if whole.length() < 2 {
    raise Unfit("Those are pieces of one member: click another one.")
  }
  let same = (c : Json) => {
    let named = lines_named(c)
    named.length() == whole.length() && named.iter().all(l => whole.contains(l))
  }
  let corners = list_of(fields.get("corners")).copy()
  let at = corners.search_by(same)
  let finish = typed(given, "finish")
  if finish == "frame" {
    guard at is Some(at) else {
      raise Unfit("That corner is finished as its frame is already.")
    }
    corners.remove(at) |> ignore
  } else {
    let record : Map[String, Json] = Map([
      ("members", Json::array(whole.map(l => { "line": Json::string(l) }))),
      ("kind", Json::string(finish)),
    ])
    let gap = typed(given, "gap")
    if gap.trim() != "" {
      record["gap"] = Json::string(in_units(s, gap))
    }
    match typed(given, "cut_to") {
      "yes" => record["coped"] = true
      "no" => record["coped"] = false
      _ => ()
    }
    match at {
      Some(at) => corners[at] = Json::object(record)
      None => corners.push(Json::object(record))
    }
  }
  if corners.is_empty() {
    fields.remove("corners")
  } else {
    fields["corners"] = Json::array(corners)
  }
  frame_becomes(s, id, fields)
}
