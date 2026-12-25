///|
/// The fields of a wedge, a parting draft, a swept body, a midsurface, a jog and a joint plate.
/// Gives how many inputs get a parameter and how many bodies are named; `None` for other kinds.
fn shaping_fields(
  s : Session,
  kind : String,
  given : Map[String, Json],
  asked : Map[String, Json],
  fields : Map[String, Json],
) -> (Int32, Int32)? raise Unfit {
  let text = name => Json::string(typed(given, name))
  let filled = (names : Array[String]) => {
    for name in names {
      take_filled(given, fields, name) |> ignore
    }
  }
  let one_body = (what : String) => {
    match picked_bodies(s, asked) {
      [name] => name
      _ => raise Unfit("Pick \{what}.")
    }
  }
  let mut bodies = 0
  match kind {
    "wedge" => {
      for
        name in [
          "length", "width", "height", "top_x_min", "top_x_max", "top_z_min", "top_z_max",
        ] {
        fields[name] = text(name)
      }
      if given.get("corner") is Some(at) {
        fields["corner"] = at
      }
    }
    "parting_draft" => {
      let plane = plane_choice(s, typed(given, "plane"))
      let (body, _, _) = pick_on(s, given.get("whole"), "the body to slope")
      fields["body"] = Json::string(body.name)
      fields["plane"] = plane
      fields["angle"] = text("angle")
      if typed(given, "method") == "shrink" {
        fields["method"] = "shrink"
      }
      if typed(given, "split") == "yes" {
        fields["split"] = true
      }
      fields["normal"] = match typed(given, "plane") {
        "YZ" => [1, 0, 0]
        "XZ" => [0, -1, 0]
        "XY" => [0, 0, 1]
        _ =>
          match constructed(s, Some({ "construct": id_in(plane) })) {
            Some((_, Plane(own))) => point(tidy(own.normal()))
            _ => raise Unfit("That plane is not there any more.")
          }
      }
      if given.get("kept") is Some(Array([_, ..])) {
        let kept = picks_on(s, given.get("kept"), "the faces to leave")
        guard kept.body == body.name else {
          raise Unfit("The faces to leave must be of the body that is sloped.")
        }
        fields["exclude"] = Json::array(kept.points)
        if some_names(kept.names) is Some(names) {
          fields["face_names"] = names
        }
      }
    }
    "solid_sweep" => {
      fields["tool"] = Json::string(one_body("the one body to carry"))
      let motion = typed(given, "motion")
      fields["motion"] = Json::string(motion)
      fields["axis"] = [0, 0, 1]
      fields["origin"] = [0, 0, 0]
      if motion == "path" {
        let along = sketch_in(s, typed(given, "path_sketch"))
        fields["path_sketch"] = Json::number(along.id.to_double())
        fields["path"] = path_in(s, along)
      } else {
        fields["axis"] = match typed(given, "axis") {
          "X" => [1, 0, 0]
          "Y" => [0, 1, 0]
          _ => [0, 0, 1]
        }
        if motion == "slide" {
          fields["distance"] = text("distance")
        } else {
          if given.get("origin") is Some(at) {
            fields["origin"] = at
          }
          fields["angle"] = text("angle")
          if motion == "screw" {
            fields["pitch"] = text("pitch")
          }
        }
      }
    }
    "surface_midsurface" => {
      let (both, thickest) = walls_of(s, given.get("walls"))
      let picks = picks_on(s, Some(both), "faces of walls")
      fields["body"] = Json::string(picks.body)
      fields["faces"] = Json::array(picks.points)
      if some_names(picks.names) is Some(names) {
        fields["face_names"] = names
      }
      if typed(given, "max_thickness") == "" {
        fields["max_thickness"] = Json::string(
          "\{(thickest * 1500.0).ceil() / 1000.0} mm",
        )
      } else {
        fields["max_thickness"] = text("max_thickness")
      }
      filled(["suppress_holes_below"])
      if typed(given, "holes") == "fill" {
        fields["carry_holes"] = false
      }
      if typed(given, "original") == "take" {
        fields["keep_original"] = false
      }
      bodies = 1
    }
    "sheet_jog" => {
      let sketch = sketch_in(s, typed(given, "path_sketch"))
      let (line, a, b) = bend_line(s, sketch)
      fields["sketch"] = Json::number(sketch.id.to_double())
      fields["curve"] = Json::string(line)
      fields["a"] = point(tidy(a))
      fields["b"] = point(tidy(b))
      for name in ["offset", "measure", "angle", "position"] {
        fields[name] = text(name)
      }
      filled(["radius"])
      if typed(given, "way") == "other" {
        fields["flip"] = true
      }
      if typed(given, "stays") is ("left" | "right" as side) {
        fields["stays"] = Json::string(side)
      }
    }
    "frame_joint_plate" => {
      let members = members_picked(
        s,
        given.get("met"),
        "the members that meet at the joint",
      )
      guard members.length() >= 2 else {
        raise Unfit("A joint has two members or more: click the others too.")
      }
      let plane = plane_ref(s, given.get("on_face"), centred=false, sure=true)
      fields["joints"] = [
        {
          "plane": plane,
          "members": Json::array(members.map(m => ({ "member": m } : Json))),
        },
      ]
      for name in ["reach", "edges", "thickness", "sides", "lines"] {
        fields[name] = text(name)
      }
      // What the tool does not ask for without holes is saved as the original has it.
      for
        rest in [
          ("cutback", "0 mm"),
          ("setback", "0 mm"),
          ("pattern", "opposite"),
          ("hole_diameter", "22 mm"),
          ("edge_distance", "30 mm"),
          ("pitch", "60 mm"),
          ("gauge", "55 mm"),
          ("end_clearance", "30 mm"),
        ] {
        let value = typed(given, rest.0)
        fields[rest.0] = Json::string(if value == "" { rest.1 } else { value })
      }
    }
    _ => return None
  }
  Some((inputs_in(kind, fields), bodies))
}

///|
/// Both faces of each wall of which a face was picked, one after the other, and how thick the
/// thickest is: the other face is the one met first straight through the material.
fn walls_of(s : Session, picked : Json?) -> (Json, Double) raise Unfit {
  guard picked is Some(Array([_, ..] as all)) else {
    raise Unfit("Click a face of each wall.")
  }
  let out = []
  let seen = []
  let mut most = 0.0
  for one in all {
    let (b, brep) = body_of(s, Some(one))
    guard one is Object({ "face": Number(index, ..), "point": at, .. }) &&
      vec(Some(at)) is Some(at) else {
      raise Unfit("Click a face of each wall.")
    }
    if seen.contains(index.to_int()) {
      continue
    }
    let mesh = @tess.tessellate(brep, quality) catch {
      e => raise Unfit(reason(e))
    }
    let corners = (t : Int32) => {
      let (i, j, k) = mesh.triangles[t]
      (mesh.positions[i], mesh.positions[j], mesh.positions[k])
    }
    // The way in, from the triangle that was clicked.
    let mut start = at
    let mut inward : @values.Vec3 = { x: 0, y: 0, z: 0, }
    let mut nearest = 1.0e300
    for t in 0..<mesh.triangles.length() {
      guard mesh.face_of_triangle[t] == index.to_int() else { continue }
      let (a, b, c) = corners(t)
      let middle = (a + b + c).scale(1.0 / 3.0)
      let n = cross(b - a, c - a)
      let size = dot(n, n).sqrt()
      guard size > 0.0 else { continue }
      let way = n.scale(-1.0 / size)
      let off = middle - at
      let far = if through(at - way, way, (a, b, c)) is Some(_) {
        0.0
      } else {
        dot(off, off)
      }
      if far < nearest {
        nearest = far
        inward = way
        start = if far == 0.0 { at } else { middle }
      }
    }
    let mut found : (Double, Int32)? = None
    for t in 0..<mesh.triangles.length() {
      let face = mesh.face_of_triangle[t]
      guard face != index.to_int() else { continue }
      if through(start, inward, corners(t)) is Some(depth) &&
        depth > 1.0e-6 &&
        found.map_or(true, f => depth < f.0) {
        found = Some((depth, face))
      }
    }
    guard found is Some((depth, face)) else {
      raise Unfit("There is no other side behind one of these faces.")
    }
    if seen.contains(face) {
      continue
    }
    seen.push(index.to_int())
    seen.push(face)
    out.push(one)
    out.push({
      "body": Json::string(b.key),
      "face": whole(face),
      "point": point(start + inward.scale(depth)),
    })
    if depth > most {
      most = depth
    }
  }
  (Json::array(out), most)
}

///|
/// How far from `from` along `way` a triangle is met.
fn through(
  from : @values.Vec3,
  way : @values.Vec3,
  corners : (@values.Vec3, @values.Vec3, @values.Vec3),
) -> Double? {
  let (a, b, c) = corners
  let u = b - a
  let v = c - a
  let p = cross(way, v)
  let size = dot(u, p)
  guard size.abs() > 1.0e-14 else { return None }
  let off = from - a
  let along = dot(off, p) / size
  let q = cross(off, u)
  let across = dot(way, q) / size
  guard along >= -1.0e-9 && across >= -1.0e-9 && along + across <= 1.0 + 1.0e-9 else {
    return None
  }
  Some(dot(v, q) / size)
}

///|
/// Fill the form of a step that `shaping_fields` makes; false for other kinds.
fn shaping_form(
  s : Session,
  kind : String,
  fields : Map[String, Json],
  form : Form,
) -> Bool raise Unfit {
  let values = form.values
  let put = (name : String, text : String) => values[name] = Json::string(text)
  let take = (names : Array[String]) => {
    for name in names {
      put(name, text_of(fields.get(name)))
    }
  }
  let is_on = (name : String) => fields.get(name) is Some(True)
  let the_body = (key : String) => {
    match body_again(s, text_of(fields.get(key))) {
      Some(found) => form.picks["bodies"] = Json::array([found])
      None => {
        form.picks["bodies"] = []
        form.lost.push("bodies")
      }
    }
  }
  // The faces kept by `key`; what is not found any more is to be picked again.
  let faces = (name : String, key : String) => {
    let names = list_of(fields.get("face_names"))
    let kept = list_of(fields.get(key))
    let found = []
    for i, at in kept {
      if face_again(
          s,
          text_of(fields.get("body")),
          Some(at),
          text_of(names.get(i)),
        )
        is Some(pick) {
        found.push(pick)
      }
    }
    values[name] = Json::array(found)
    if found.length() < kept.length() {
      form.lost.push(name)
    }
  }
  match kind {
    "wedge" => {
      take([
        "length", "width", "height", "top_x_min", "top_x_max", "top_z_min", "top_z_max",
      ])
      values["corner"] = fields.get("corner").unwrap_or([0, 0, 0])
    }
    "parting_draft" => {
      let name = text_of(fields.get("body"))
      match s.shown.iter().find_first(b => b.name == name) {
        Some(b) => values["whole"] = a_face_of(b)
        None => {
          values["whole"] = Json::null()
          form.lost.push("whole")
        }
      }
      take(["angle"])
      let plane = plane_name(fields.get("plane"))
      if plane == "" {
        raise not_here("Its plane is one the tool has no place for.")
      }
      put("plane", plane)
      put("method", text_or(fields.get("method"), "enlarge"))
      put("split", if is_on("split") { "yes" } else { "no" })
      faces("kept", "exclude")
    }
    "solid_sweep" => {
      the_body("tool")
      let motion = text_of(fields.get("motion"))
      put("motion", motion)
      if motion == "path" {
        put("path_sketch", id_said(fields.get("path_sketch")))
      } else {
        let axis = axis_name(fields.get("axis"))
        if axis == "" {
          raise not_here("Its axis is one the tool has no place for.")
        }
        put("axis", axis)
        for name in ["distance", "angle", "pitch"] {
          if fields.contains(name) {
            take([name])
          }
        }
        values["origin"] = fields.get("origin").unwrap_or([0, 0, 0])
      }
    }
    "surface_midsurface" => {
      faces("walls", "faces")
      take(["max_thickness", "suppress_holes_below"])
      put(
        "holes",
        if fields.get("carry_holes") is Some(False) {
          "fill"
        } else {
          "keep"
        },
      )
      put(
        "original",
        if fields.get("keep_original") is Some(False) {
          "take"
        } else {
          "keep"
        },
      )
    }
    "sheet_jog" => {
      guard fields.get("sketch") is Some(Number(id, ..)) else {
        raise not_here("It is made on something the tool has no place for.")
      }
      put("path_sketch", id.to_uint64().to_string())
      take(["offset", "measure", "angle", "radius", "position"])
      put("way", if is_on("flip") { "other" } else { "one" })
      put("stays", text_or(fields.get("stays"), "auto"))
    }
    "frame_joint_plate" => {
      guard list_of(fields.get("joints")) is [joint] else {
        raise not_here("It has several joints, and the tool takes one.")
      }
      let joint = object_of(Some(joint))
      let members = list_of(joint.get("members")).map(m => object_of(Some(m)))
      if fields.contains("fit_holes") ||
        members.iter().any(m => m.contains("reach")) {
        raise not_here("Its members are covered by lengths of their own.")
      }
      let found = members.filter_map(m => {
        member_again(s, m.get("member").unwrap_or(Json::null()))
      })
      values["met"] = Json::array(found)
      if found.length() < members.length() {
        form.lost.push("met")
      }
      match ref_again(s, joint.get("plane")) {
        Some(pick) => values["on_face"] = pick
        None => {
          values["on_face"] = Json::null()
          form.lost.push("on_face")
        }
      }
      take([
        "reach", "edges", "thickness", "sides", "lines", "pattern", "hole_diameter",
        "edge_distance", "pitch", "gauge", "end_clearance", "cutback", "setback",
      ])
    }
    _ => return false
  }
  true
}
