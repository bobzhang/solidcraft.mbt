// The frame tools of the page, as SolidCraft's commands save them (`cmd/frame.rs` and
// `cmd/frame_end_cap.rs` of `crates/engine/src`).

///|
/// The standard sections, by family.
#export_name("frame_sections")
pub fn frame_sections() -> String {
  let families : Map[String, Array[Json]] = Map([])
  for size in @frame.standard_sizes() {
    match families.get(size.family) {
      Some(names) => names.push(Json::string(size.name))
      None => families[size.family] = [Json::string(size.name)]
    }
  }
  Json::array(
    families
    .to_array()
    .map(f => {
      Json::object({ "family": Json::string(f.0), "names": Json::array(f.1) })
    }),
  ).stringify()
}

///|
/// The section as a design keeps it: a standard size with all its dimensions, or those typed.
fn section_of(given : Map[String, Json]) -> Json raise Unfit {
  let out : Map[String, Json] = Map([])
  if typed(given, "section") == "size" {
    let name = typed(given, "size")
    guard @frame.find_size(name) is Some(size) else {
      raise Unfit("There is no standard section \{name}.")
    }
    out["kind"] = Json::string(size.kind)
    out["size"] = Json::string(size.name)
    for name, value in dimensions_of(size.profile) {
      let value = (value * 1.0e4).round() / 1.0e4 + 0.0
      let unit = if name == "flange_slope" { "deg" } else { "mm" }
      out[name] = Json::string("\{value} \{unit}")
    }
  } else {
    let kind = typed(given, "section")
    guard @frame.profile_dimensions(kind) is Some((must, may)) else {
      raise Unfit("Choose a section.")
    }
    out["kind"] = Json::string(kind)
    for name in must {
      let text = typed(given, "s_" + name)
      if text == "" {
        raise Unfit("The section needs its \{name}.")
      }
      out[name] = Json::string(text)
    }
    for name in may {
      if typed(given, "s_" + name) is text && text != "" {
        out[name] = Json::string(text)
      }
    }
  }
  { "source": "library", "profile": Json::object(out) }
}

///|
/// The dimensions of a section that it has, in mm.
fn dimensions_of(profile : @frame.Profile) -> Map[String, Double] {
  let given : Array[(String, Double?)] = match profile {
    Bar(width~, height~, corner_radius~) =>
      [
        ("width", Some(width)),
        ("height", Some(height)),
        ("corner_radius", corner_radius),
      ]
    RoundBar(diameter~) => [("diameter", Some(diameter))]
    RectTube(width~, height~, wall~, outer_radius~, inner_radius~) =>
      [
        ("width", Some(width)),
        ("height", Some(height)),
        ("wall", Some(wall)),
        ("outer_radius", outer_radius),
        ("inner_radius", inner_radius),
      ]
    RoundTube(diameter~, wall~) =>
      [("diameter", Some(diameter)), ("wall", Some(wall))]
    Angle(width~, height~, thickness~, root_radius~, toe_radius~) =>
      [
        ("width", Some(width)),
        ("height", Some(height)),
        ("thickness", Some(thickness)),
        ("root_radius", root_radius),
        ("toe_radius", toe_radius),
      ]
    Channel(
      height~,
      width~,
      web~,
      flange~,
      root_radius~,
      toe_radius~,
      flange_slope~,
    ) =>
      [
        ("height", Some(height)),
        ("width", Some(width)),
        ("web", Some(web)),
        ("flange", Some(flange)),
        ("root_radius", root_radius),
        ("toe_radius", toe_radius),
        ("flange_slope", flange_slope),
      ]
    IBeam(height~, width~, web~, flange~, root_radius~) =>
      [
        ("height", Some(height)),
        ("width", Some(width)),
        ("web", Some(web)),
        ("flange", Some(flange)),
        ("root_radius", root_radius),
      ]
  }
  let out : Map[String, Double] = Map([])
  for d in given {
    if d.1 is Some(v) {
      out[d.0] = v
    }
  }
  out
}

///|
/// The frame member that a picked face belongs to, by its step and its line.
fn member_picked(s : Session, picked : Json) -> Json raise Unfit {
  let (b, _) = body_of(s, Some(picked))
  if b.component != 0 || s.active.component != 0 {
    raise Unfit(
      "This port can't do that in a component yet: \{b.title} belongs to one, or one is active.",
    )
  }
  guard s.model.frame_member_of(b.name) is Some((step, line)) else {
    raise Unfit("\{b.title} is not a member of a frame.")
  }
  { "feature": Json::number(step.to_double()), "line": Json::string(line) }
}

///|
/// The members that picked faces belong to, each once.
fn members_picked(
  s : Session,
  picked : Json?,
  what : String,
) -> Array[Json] raise Unfit {
  guard picked is Some(Array([_, ..] as all)) else {
    raise Unfit("Click \{what}.")
  }
  let out = []
  for one in all {
    let found = member_picked(s, one)
    if !out.contains(found) {
      out.push(found)
    }
  }
  out
}

///|
/// The ends that picks on frame members mean, each once. The wall of a tube is thin in the view, so
/// a side picked stands for the end of its member that is nearer.
fn ends_picked(s : Session, faces : Array[Json]) -> Array[Json] raise Unfit {
  let out = []
  let seen : Array[(String, Int32)] = []
  for face in faces {
    let end = end_picked(s, face)
    guard end is Object({ "body": String(key), "face": Number(index, ..), .. }) else {
      out.push(end)
      continue
    }
    if !seen.contains((key, index.to_int())) {
      seen.push((key, index.to_int()))
      out.push(end)
    }
  }
  out
}

///|
/// The square end of a straight member nearest to a pick on one of its sides; any other pick as it is.
fn end_picked(s : Session, picked : Json) -> Json raise Unfit {
  let (_, brep) = body_of(s, Some(picked))
  let member_ = member_picked(s, picked)
  guard picked
    is Object({ "body": body, "face": Number(index, ..), "point": at, .. }) &&
    vec(Some(at)) is Some(at) &&
    brep.faces.get(index.to_int()) is Some(face) &&
    member_line(s, member_) is Some((a, b)) else {
    return picked
  }
  let along = b - a
  let length = dot(along, along).sqrt()
  guard length > 0 else { return picked }
  let along = along.scale(1.0 / length)
  if flat_normal(face) is Some((_, n)) && dot(n, along).abs() > 0.000001 {
    return picked
  }
  let far = dot(at - a, along) > length / 2
  let mut best : (Double, Int32, Double)? = None
  for i, other in brep.faces {
    guard flat_normal(other) is Some((origin, n)) &&
      dot(n, along).abs() > 0.999999 else {
      continue
    }
    let place = dot(origin - a, along)
    if (place > length / 2) != far {
      continue
    }
    let off = place - dot(at - a, along)
    if best.map_or(true, b => off.abs() < b.0) {
      best = Some((off.abs(), i, off))
    }
  }
  guard best is Some((_, i, off)) else { return picked }
  {
    "body": body,
    "face": Json::number(i.to_double()),
    "point": point(at + along.scale(off)),
  }
}

///|
/// A point of a flat face and the direction square to it; none for a curved one.
fn flat_normal(face : @brep.Face) -> (@values.Vec3, @values.Vec3)? {
  let (origin, u, v) = match face.surface {
    Plane(origin~, u_axis~, v_axis~) => (origin, u_axis, v_axis)
    PlaneThrough(origin~, u_point~, v_point~) =>
      (origin, u_point - origin, v_point - origin)
    _ => return None
  }
  let n = cross(u, v)
  let length = dot(n, n).sqrt()
  if length > 0 {
    Some((origin, n.scale(1.0 / length)))
  } else {
    None
  }
}

///|
/// The ends of the sketch line a member was made on; none on a curve.
fn member_line(s : Session, found : Json) -> (@values.Vec3, @values.Vec3)? {
  guard found
    is Object({ "feature": Number(step, ..), "line": String(line), .. }) else {
    return None
  }
  let id = step.to_uint64()
  let fields = s.model.design.feature_fields(id) catch { _ => return None }
  guard fields.get("path_sketch") is Some(Number(path, ..)) else { return None }
  let path = path.to_uint64()
  guard s.model.sketch_now(path) is Some(drawn) &&
    s.model.features().iter().find_first(f => f.id == path)
    is Some({ outcome: Sketch(plane~, ..), .. }) &&
    drawn.curves.iter().find_first(c => c.id == line)
    is Some({ kind: Line(a~, b~), .. }) else {
    return None
  }
  let at = (p : @sketch.SPoint) => {
    plane.origin + plane.x.scale(p.pos.x) + plane.y.scale(p.pos.y)
  }
  Some((at(drawn.points[a]), at(drawn.points[b])))
}

///|
/// The fields of a frame step; none for another kind.
fn frame_fields(
  s : Session,
  kind : String,
  given : Map[String, Json],
  fields : Map[String, Json],
) -> Bool raise Unfit {
  let text = name => Json::string(typed(given, name))
  let filled = (name : String) => {
    if !no_length(s, typed(given, name)) && typed(given, name) != "" {
      fields[name] = Json::string(typed(given, name))
    }
  }
  match kind {
    "frame_member" => {
      let sketch = sketch_in(s, typed(given, "path_sketch"))
      fields["path_sketch"] = Json::number(sketch.id.to_double())
      if given.get("only") is Some(Array([_, ..] as lines)) {
        fields["lines"] = Json::array(lines)
      }
      fields["profile"] = section_of(given)
      fields["section_face_order"] = true
      if typed(given, "anchor") is anchor && !(anchor is ("" | "origin")) {
        fields["anchor"] = Json::string(anchor)
      }
      if typed(given, "corner") is ("auto" | "mitre" | "butt" as corner) {
        fields["corner"] = Json::string(corner)
        if corner == "butt" && typed(given, "flip") == "yes" {
          fields["flip"] = true
        }
        if typed(given, "fit_ends") == "yes" {
          fields["fit_ends"] = true
        }
        if typed(given, "coped") == "yes" {
          fields["coped"] = true
        }
        filled("gap")
      }
      if !(typed(given, "angle") is ("" | "0" | "0 deg")) {
        fields["angle"] = text("angle")
      }
      if typed(given, "mirror") == "yes" {
        fields["mirror"] = true
      }
      if typed(given, "up") is up && !(up is ("" | "Z")) {
        fields["up"] = Json::string(up)
      }
      if typed(given, "body_name") != "" {
        fields["body_name"] = text("body_name")
      }
    }
    "frame_trim" => {
      let members = members_picked(
        s,
        given.get("members"),
        "the members to shorten or lengthen",
      )
      fields["members"] = Json::array(members)
      let to : Array[Json] = match typed(given, "by") {
        "plane" => {
          let plane = plane_ref(s, given.get("cut_at"), centred=false)
          [{ "type": "plane", "plane": plane }]
        }
        "body" => {
          let (b, _) = body_of(s, given.get("until"))
          [{ "type": "body", "body": Json::string(b.name) }]
        }
        _ => {
          let others = members_picked(
            s,
            given.get("others"),
            "the member they go to",
          )
          if others.any(m => members.contains(m)) {
            raise Unfit("A member can't go to itself.")
          }
          others.map(found => {
            let to : Json = { "type": "member", "member": found }
            to
          })
        }
      }
      fields["to"] = Json::array(to)
      if typed(given, "end") is ("start" | "end" as end) {
        fields["end"] = Json::string(end)
      }
      if typed(given, "by") != "body" {
        filled("gap")
      }
    }
    "frame_cope" => {
      let picked = given.get("coped").unwrap_or(Json::null())
      let member_ = member_picked(s, picked)
      let (b, _) = body_of(s, Some(picked))
      members_picked(s, given.get("mates"), "the tubes it meets") |> ignore
      let mates = []
      for one in list_of(given.get("mates")) {
        let (mate, _) = body_of(s, Some(one))
        if mate.name == b.name {
          raise Unfit("A tube can't be cut to itself.")
        }
        if !mates.contains(Json::string(mate.name)) {
          mates.push(Json::string(mate.name))
        }
      }
      fields["member"] = Json::string(b.name)
      fields["tools"] = Json::array(mates)
      let end = match typed(given, "end") {
        "start" | "end" as end => end
        _ => {
          guard picked is Object({ "point": at, .. }) &&
            vec(Some(at)) is Some(at) &&
            member_line(s, member_) is Some((from, to)) else {
            raise Unfit("This tube is bent: say which of its ends to cut.")
          }
          if (at - from).len() <= (at - to).len() {
            "start"
          } else {
            "end"
          }
        }
      }
      fields["end"] = Json::string(end)
    }
    "frame_end_cap" => {
      guard given.get("cap_ends") is Some(Array([_, ..] as faces)) else {
        raise Unfit("Click the open ends to close.")
      }
      fields["ends"] = Json::array(
        ends_picked(s, faces).map(face => {
          let end : Json = {
            "plane": plane_ref(s, Some(face), centred=false, sure=true),
            "member": member_picked(s, face),
          }
          end
        }),
      )
      fields["thickness"] = text("thickness")
      filled("offset")
      fields["chamfer"] = if no_length(s, typed(given, "chamfer")) {
        "0 mm"
      } else {
        text("chamfer")
      }
      fields["direction"] = if typed(given, "direction") == "inward" {
        "inward"
      } else {
        "outward"
      }
    }
    "frame_member_turn" => {
      fields["member"] = member_picked(
        s,
        given.get("turned").unwrap_or(Json::null()),
      )
      fields["angle"] = text("angle")
    }
    "frame_plate" => plate_fields(s, given, fields)
    _ => return false
  }
  true
}

///|
/// The fields of a plate on a flat face, of a frame member or of another body.
fn plate_fields(
  s : Session,
  given : Map[String, Json],
  fields : Map[String, Json],
) -> Unit raise Unfit {
  let text = name => Json::string(typed(given, name))
  let or_none = (name : String, none : String) => {
    if typed(given, name) == "" {
      Json::string(none)
    } else {
      text(name)
    }
  }
  let picked = given.get("support")
  let (b, _) = body_of(s, picked)
  fields["plane"] = plane_ref(s, picked, centred=false, sure=true)
  if s.model.frame_member_of(b.name) is Some(_) {
    fields["member"] = member_picked(s, picked.unwrap_or(Json::null()))
  }
  fields["shape"] = if typed(given, "outline") == "round" {
    { "shape": "round", "diameter": text("diameter") }
  } else {
    { "shape": "rectangle", "width": text("width"), "height": text("height") }
  }
  fields["holes"] = match typed(given, "holes") {
    "rectangle" =>
      {
        "pattern": "rectangle",
        "diameter": text("bolt"),
        "pitch_x": text("pitch_x"),
        "pitch_y": text("pitch_y"),
      }
    "circle" => {
      let count = value_as(s, typed(given, "bolts"), Unitless) catch {
        e => raise Unfit(reason(e))
      }
      if !(count >= 2 && count <= 128 && count == count.round()) {
        raise Unfit("The number of bolts is a whole number from 2 to 128.")
      }
      {
        "pattern": "circle",
        "diameter": text("bolt"),
        "pitch_diameter": text("bolt_circle"),
        "count": Json::number(count),
        "angle": or_none("bolt_angle", "0 deg"),
      }
    }
    _ => { "pattern": "none" }
  }
  fields["thickness"] = text("thickness")
  fields["offset"] = or_none("offset", "0 mm")
  fields["x_offset"] = or_none("x_offset", "0 mm")
  fields["y_offset"] = or_none("y_offset", "0 mm")
  fields["angle"] = or_none("angle", "0 deg")
}

///|
/// How many inputs of a step get a parameter.
fn inputs_in(kind : String, fields : Map[String, Json]) -> Int32 raise Unfit {
  let whole = fields.copy()
  whole["type"] = Json::string(kind)
  let all = @inputs.inputs(Json::object(whole)) catch {
    e => raise Unfit(sentence(e.message()))
  }
  all.length()
}

///|
/// Keep the name each member of a new frame has with its line, so that it stays when lines come
/// and go.
fn name_members(
  s : Session,
  id : UInt64,
  feature : @design.NewFeature,
) -> Unit raise {
  let names = s.model.new_frame_names(id)
  if names.is_empty() {
    return
  }
  feature.fields["names"] = Json::object(
    Map::from_iter(names.iter().map(n => (n.0, Json::string(n.1)))),
  )
  s.model.design.redefine_feature(id, feature)
  s.model.update()
}

///|
/// Keep the names the caps of a new End Cap, or a new Mounting Plate, were given.
fn name_caps(s : Session, id : UInt64) -> Unit raise {
  guard s.model.features().iter().find_first(f => f.id == id) is Some(made) else {
    return
  }
  let names = made.after.filter(b => b.feature == id).map(b => b.name)
  if names.is_empty() {
    return
  }
  s.model.design.keep_body_names(Map::from_array([(id, names)]))
  s.model.update()
}

///|
/// A frame step as its tool is filled with it; false for another kind.
fn frame_form(
  s : Session,
  kind : String,
  fields : Map[String, Json],
  form : Form,
) -> Bool raise Unfit {
  let values = form.values
  let put = (name : String, text : String) => values[name] = Json::string(text)
  let given = name => put(name, text_of(fields.get(name)))
  let yes = (name : String) => {
    put(name, if fields.get(name) is Some(True) { "yes" } else { "no" })
  }
  // A place that is not found any more is to be picked again.
  let all = (name : String, kept : Array[Json], again : (Json) -> Json?) => {
    let found = kept.filter_map(again)
    values[name] = Json::array(found)
    if found.length() < kept.length() {
      form.lost.push(name)
    }
  }
  match kind {
    "frame_member" => {
      guard fields.get("path_sketch") is Some(Number(path, ..)) &&
        fields.get("profile")
        is Some(
          Object(
            { "source": String("library"), "profile": Object(profile), .. },
          ),
        ) else {
        raise not_here(
          "Its section or its lines are of a kind the tool can't show.",
        )
      }
      put("path_sketch", path.to_uint64().to_string())
      if fields.get("lines") is Some(Array(lines)) {
        values["only"] = Json::array(lines)
      }
      let size = text_of(profile.get("size"))
      match @frame.find_size(size) {
        Some(standard) if size != "" => {
          put("section", "size")
          put("family", standard.family)
          put("size", standard.name)
        }
        _ => {
          put("section", text_of(profile.get("kind")))
          for name, value in profile {
            if name != "kind" && name != "size" {
              put("s_" + name, text_of(Some(value)))
            }
          }
        }
      }
      put("anchor", text_or(fields.get("anchor"), "origin"))
      put("corner", text_or(fields.get("corner"), "none"))
      yes("flip")
      yes("fit_ends")
      yes("coped")
      yes("mirror")
      given("gap")
      put("angle", text_or(fields.get("angle"), "0 deg"))
      put("up", text_or(fields.get("up"), "Z"))
      given("body_name")
    }
    "frame_trim" => {
      all("members", list_of(fields.get("members")), m => member_again(s, m))
      let to = list_of(fields.get("to")).map(t => object_of(Some(t)))
      match to {
        [{ "type": String("plane"), "plane": plane, .. }] => {
          put("by", "plane")
          let found = ref_again(s, Some(plane))
          values["cut_at"] = found.unwrap_or(Json::null())
          if found is None {
            form.lost.push("cut_at")
          }
        }
        [{ "type": String("body"), "body": String(name), .. }] => {
          put("by", "body")
          let found = s.shown.iter().find_first(b => b.name == name)
          values["until"] = match found {
            Some(b) => a_face_of(b)
            None => {
              form.lost.push("until")
              Json::null()
            }
          }
        }
        _ => {
          if to.any(t => t.get("type") != Some(Json::string("member"))) {
            raise not_here("It goes to several things of different kinds.")
          }
          put("by", "member")
          all("others", to.map(t => t.get("member").unwrap_or(Json::null())), m => {
            member_again(s, m)
          })
        }
      }
      put("end", text_or(fields.get("end"), "auto"))
      given("gap")
    }
    "frame_cope" => {
      let body = (name : Json) => {
        s.shown
        .iter()
        .find_first(b => b.component == 0 && Json::string(b.name) == name)
        .map(a_face_of)
      }
      let found = body(fields.get("member").unwrap_or(Json::null()))
      values["coped"] = found.unwrap_or(Json::null())
      if found is None {
        form.lost.push("coped")
      }
      all("mates", list_of(fields.get("tools")), body)
      put("end", text_or(fields.get("end"), "start"))
    }
    "frame_end_cap" => {
      if fields.contains("ratio") {
        raise not_here("Its plates are set in by a share of the wall.")
      }
      all("cap_ends", list_of(fields.get("ends")), end => {
        ref_again(s, object_of(Some(end)).get("plane"))
      })
      given("thickness")
      given("offset")
      let chamfer = text_of(fields.get("chamfer"))
      put("chamfer", if chamfer == "0 mm" { "" } else { chamfer })
      put("direction", text_or(fields.get("direction"), "outward"))
    }
    "frame_member_turn" => {
      let found = member_again(s, fields.get("member").unwrap_or(Json::null()))
      values["turned"] = found.unwrap_or(Json::null())
      if found is None {
        form.lost.push("turned")
      }
      given("angle")
    }
    "frame_plate" => {
      let found = ref_again(s, fields.get("plane"))
      values["support"] = found.unwrap_or(Json::null())
      if found is None {
        form.lost.push("support")
      }
      let shape = object_of(fields.get("shape"))
      put("outline", text_of(shape.get("shape")))
      let holes = object_of(fields.get("holes"))
      put("holes", text_or(holes.get("pattern"), "none"))
      let some = (from : Map[String, Json], own : String, name : String) => {
        if from.contains(own) {
          put(name, text_of(from.get(own)))
        }
      }
      for name in ["width", "height", "diameter"] {
        some(shape, name, name)
      }
      some(holes, "diameter", "bolt")
      some(holes, "pitch_x", "pitch_x")
      some(holes, "pitch_y", "pitch_y")
      some(holes, "pitch_diameter", "bolt_circle")
      some(holes, "count", "bolts")
      some(holes, "angle", "bolt_angle")
      for name in ["thickness", "offset", "x_offset", "y_offset", "angle"] {
        given(name)
      }
    }
    _ => return false
  }
  true
}

///|
/// The member of a frame, as a pick on it.
fn member_again(s : Session, kept : Json) -> Json? {
  guard kept
    is Object({ "feature": Number(step, ..), "line": String(line), .. }) else {
    return None
  }
  let step = step.to_uint64()
  s.shown
  .iter()
  .find_first(b => {
    b.component == 0 && s.model.frame_member_of(b.name) == Some((step, line))
  })
  .map(a_face_of)
}

///|
/// A body, as a pick on one of its faces.
fn a_face_of(b : @build.Shown) -> Json {
  let at = b.face_middle(0).unwrap_or({ x: 0, y: 0, z: 0, })
  { "body": Json::string(b.key), "face": 0, "point": point(at) }
}

///|
/// Keep the names the members have now that a new step is on, each with its line, as files of
/// before had them by their order.
fn pin_members(s : Session, cap : @design.NewFeature) -> Unit raise {
  let done : Set[UInt64] = Set([])
  let mut changed = false
  let members = list_of(cap.fields.get("ends")).map(end => {
    object_of(Some(end)).get("member")
  })
  if cap.fields.get("member") is Some(Object(_) as found) {
    members.push(Some(found))
  }
  for found in members {
    guard object_of(found).get("feature") is Some(Number(step, ..)) else {
      continue
    }
    let id = step.to_uint64()
    guard !done.contains(id) else { continue }
    done.insert(id)
    let now = s.model.frame_names(id)
    let fields = s.model.design.feature_fields(id)
    let kept = object_of(fields.get("names"))
    guard !now.is_empty() &&
      (
        fields.contains("body_names") ||
        now.iter().any(n => kept.get(n.0) != Some(Json::string(n.1)))
      ) else {
      continue
    }
    let names = kept.copy()
    for line, name in now {
      names[line] = Json::string(name)
    }
    fields["names"] = Json::object(names)
    fields.remove("body_names")
    s.model.design.redefine_feature(
      id,
      { kind: "frame_member", title: "", fields, inputs: 0, bodies: 0, },
      give=["body_names"],
    )
    changed = true
  }
  if changed {
    s.model.update()
  }
}
