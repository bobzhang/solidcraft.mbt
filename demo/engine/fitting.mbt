// Tools of the page that change a face, a panel or a corner, and the parts for plastic, as
// SolidCraft's commands save them (`cmd/features.rs`, `cmd/dogbone.rs`, `cmd/plastic.rs`,
// `cmd/sheet.rs` and `cmd/browser.rs` of `crates/engine/src`).

///|
/// A direction across a flat face whose normal is `n`: along the first of X, Y and Z that is not
/// square to it, or the one that `way` names of that, its opposite, the next and its opposite.
fn hook_way(n : @values.Vec3, way : String) -> @values.Vec3 {
  let axes : Array[@values.Vec3] = [
    { x: 1, y: 0, z: 0, },
    { x: 0, y: 1, z: 0, },
    { x: 0, y: 0, z: 1, },
  ]
  let mut u = axes[0]
  for axis in axes {
    let flat = axis - n.scale(dot(axis, n))
    if flat.len() > 1.0e-6 {
      u = flat.scale(1.0 / flat.len())
      break
    }
  }
  match way {
    "back" => u.scale(-1.0)
    "left" => cross(n, u)
    "right" => cross(n, u).scale(-1.0)
    _ => u
  }
}

///|
/// The line of the sketch that a bend runs along, and its ends in space.
fn bend_line(
  s : Session,
  sketch : @design.SavedSketch,
) -> (String, @values.Vec3, @values.Vec3) raise Unfit {
  guard s.model.sketch_now(sketch.id) is Some(drawn) else {
    raise Unfit("The sketch is not built.")
  }
  let lines = drawn.curves.filter(c => !c.construction)
  guard lines is [{ id, kind: Line(a~, b~), .. }] else {
    raise Unfit(
      "The sheet bends along one straight line: this sketch has \{lines.length()} curves.",
    )
  }
  guard s.model.features().iter().find_first(f => f.id == sketch.id)
    is Some({ outcome: Sketch(plane~, ..), .. }) else {
    raise Unfit("The sketch is not built.")
  }
  let at = (p : @sketch.SPoint) => {
    plane.origin + plane.x.scale(p.pos.x) + plane.y.scale(p.pos.y)
  }
  (id, at(drawn.points[a]), at(drawn.points[b]))
}

///|
/// The edge of the sheet that the wall under a picked face was bent up from.
fn wall_source(
  s : Session,
  picked : Json?,
  what : String,
) -> (String, String) raise Unfit {
  let (b, _, name) = pick_on(s, picked, what)
  guard name is String(name) &&
    name.split(":").map(p => p.to_owned()).to_array() is [step, role, .. from] &&
    !from.is_empty() else {
    raise Unfit("Pick \{what}: a face of a wall that was bent up.")
  }
  ignore(role)
  let from = from.join(":")
  for edge in b.edge_names() {
    if edge.has_prefix("\{step}:bend.inner:\{from}|") &&
      edge.has_suffix(":\{from}") {
      return (b.name, edge)
    }
  }
  raise Unfit("Pick \{what}: a face of a wall that was bent up.")
}

///|
/// The fields of a step of these tools: its kind in files, how many of its inputs get a
/// parameter and how many new bodies it makes; none for another tool.
fn fitting_fields(
  s : Session,
  kind : String,
  given : Map[String, Json],
  asked : Map[String, Json],
  fields : Map[String, Json],
) -> (String, Int32, Int32)? raise Unfit {
  let fill = (names : Array[String]) => {
    let mut n = 0
    for name in names {
      n += take_filled(given, fields, name)
    }
    n
  }
  let text = name => Json::string(typed(given, name))
  let seat = () => {
    let (b, _, _) = pick_on(s, asked.get("face"), "a flat face")
    let (at, normal, name) = picked_face(s, asked)
    fields["position"] = point(at)
    fields["direction"] = point(tidy(normal))
    fields["face_names"] = [Json::string(name)]
    fields["body"] = Json::string(b.name)
    normal
  }
  match kind {
    "split_face" => {
      let faces = picks_on(s, given.get("on_faces"), "faces to split")
      fields["body"] = Json::string(faces.body)
      fields["faces"] = Json::array(faces.points)
      if some_names(faces.names) is Some(names) {
        fields["face_names"] = names
      }
      fields["plane"] = { "type": "origin", "name": "XY" }
      if typed(given, "by") == "lines" {
        let sketch = sketch_in(s, typed(given, "sketch"))
        fields["sketch"] = Json::number(sketch.id.to_double())
        fields["loops"] = true
      } else {
        match given.get("tool") {
          Some(Object({ "body": _, .. })) as picked => {
            let (b, at, _) = pick_on(s, picked, "a plane or a face")
            fields["tool"] = on_face(b, at)
          }
          picked => fields["plane"] = plane_ref(s, picked, centred=false)
        }
      }
      Some((kind, 0, 0))
    }
    "transform_face" => {
      let (b, at, name) = pick_on(s, asked.get("face"), "a face")
      fields["face"] = at
      fields["face_names"] = [name]
      fields["body"] = Json::string(b.name)
      fields["translate"] = given.get("by").unwrap_or(["0", "0", "0"])
      fields["rotate_axis"] = match typed(given, "axis") {
        "X" => [1, 0, 0]
        "Y" => [0, 1, 0]
        _ => [0, 0, 1]
      }
      let turned = !(typed(given, "angle") is ("" | "0" | "0 deg"))
      if turned {
        fields["angle"] = text("angle")
      }
      Some((kind, if turned { 4 } else { 3 }, 0))
    }
    "dogbone" => {
      let edges = picks_on(s, given.get("on_edges"), "inside corners")
      fields["edges"] = Json::array(edges.points)
      if some_names(edges.names) is Some(names) {
        fields["edge_names"] = names
      }
      fields["body"] = Json::string(edges.body)
      fields["diameter"] = text("diameter")
      let mut inputs = 1
      match typed(given, "style") {
        "minimal" => {
          fields["style"] = "minimal"
          inputs += fill(["gap"])
        }
        "t_bone" => {
          fields["style"] = "t_bone"
          if typed(given, "side") == "shorter" {
            fields["side"] = "shorter"
          }
        }
        _ => ()
      }
      Some((kind, inputs + fill(["max_angle"]), 0))
    }
    "web" => {
      let along = sketch_in(s, typed(given, "path_sketch"))
      fields["sketch"] = Json::number(along.id.to_double())
      fields["curves"] = path_in(s, along)
      fields["thickness"] = text("thickness")
      let inputs = 1 + fill(["depth"])
      if typed(given, "way") == "other" {
        fields["flip"] = true
      }
      fields["web"] = true
      if typed(given, "stands") == "normal" {
        fields["normal"] = true
      }
      if typed(given, "ends") == "extend" {
        fields["extend"] = true
      }
      fields["whole_curves"] = true
      Some(("rib", inputs, 0))
    }
    "repair" => {
      let picked = picked_bodies(s, asked)
      fields["body"] = Json::string(picked[0])
      fields["gap"] = text("gap")
      if typed(given, "holes") == "yes" {
        fields["patch_holes"] = true
      }
      Some((kind, 1, 0))
    }
    "boss" => {
      seat() |> ignore
      let mut inputs = fill([
        "diameter", "height", "hole_diameter", "hole_depth", "draft", "fillet",
      ])
      if !(typed(given, "ribs") is ("" | "0")) {
        inputs += fill(["ribs", "rib_thickness", "rib_length", "rib_offset"])
      }
      Some((kind, inputs, 0))
    }
    "rest" => {
      seat() |> ignore
      let inputs = if typed(given, "shape") == "round" {
        fields["width"] = text("diameter")
        1
      } else {
        fill(["width", "length"])
      }
      Some((kind, inputs + fill(["height", "draft", "thickness"]), 0))
    }
    "snap_fit" => {
      let normal = seat()
      fields["hook"] = point(tidy(hook_way(normal, typed(given, "hook"))))
      let inputs = fill([
        "length", "thickness", "width", "catch_depth", "catch_length", "base_height",
      ])
      let apart = typed(given, "result") == "new"
      if apart {
        fields["new_body"] = true
      }
      Some((kind, inputs, if apart { 1 } else { 0 }))
    }
    "sheet_tab" => {
      let sketch = sketch_in(s, typed(given, "sketch"))
      fields["sketch"] = Json::number(sketch.id.to_double())
      fields["profiles"] = regions_taken(s, sketch, given, "all")
      Some((kind, 0, 0))
    }
    "sheet_perforate" => {
      let picked = picked_bodies(s, asked)
      fields["body"] = Json::string(picked[0])
      let inputs = fill(["diameter", "pitch", "margin"])
      fields["pattern"] = text("pattern")
      if typed(given, "cut") == "model" {
        fields["cut"] = "model"
      }
      Some((kind, inputs, 0))
    }
    "sheet_recognize" => {
      let picked = picked_bodies(s, asked)
      fields["body"] = Json::string(picked[0])
      Some((kind, 0, 0))
    }
    "sheet_bead" => {
      let along = sketch_in(s, typed(given, "path_sketch"))
      fields["sketch"] = Json::number(along.id.to_double())
      fields["curves"] = path_in(s, along)
      let inputs = fill(["depth", "width", "angle", "base_radius", "end_length"])
      if typed(given, "way") == "other" {
        fields["flip"] = true
      }
      Some((kind, inputs, 0))
    }
    "sheet_path" => {
      let (_, at, _) = pick_on(s, given.get("edge"), "an edge of the sheet")
      let along = sketch_in(s, typed(given, "path_sketch"))
      fields["edge"] = at
      fields["sketch"] = Json::number(along.id.to_double())
      fields["curves"] = path_in(s, along)
      Some((kind, fill(["radius"]), 0))
    }
    "sheet_fold" => {
      let sketch = sketch_in(s, typed(given, "path_sketch"))
      let (line, a, b) = bend_line(s, sketch)
      fields["sketch"] = Json::number(sketch.id.to_double())
      fields["curve"] = Json::string(line)
      fields["a"] = point(tidy(a))
      fields["b"] = point(tidy(b))
      let inputs = fill(["angle", "radius"])
      fields["position"] = text("position")
      if typed(given, "way") == "other" {
        fields["flip"] = true
      }
      if typed(given, "stays") is ("left" | "right" as side) {
        fields["stays"] = Json::string(side)
      }
      Some((kind, inputs, 0))
    }
    "sheet_corner_join" => {
      let (body, over) = wall_source(
        s,
        given.get("over"),
        "the wall that covers",
      )
      let (other, under) = wall_source(
        s,
        given.get("under"),
        "the wall that is covered",
      )
      guard body == other && over != under else {
        raise Unfit("Pick two walls of one sheet that meet at a corner.")
      }
      fields["body"] = Json::string(body)
      fields["covering"] = Json::string(over)
      fields["covered"] = Json::string(under)
      fields["kind"] = text("way")
      let mut inputs = 0
      if typed(given, "way") == "partial_overlap" {
        inputs += fill(["overlap"])
      }
      Some((kind, inputs + fill(["gap"]), 0))
    }
    _ => None
  }
}

///|
/// The way of `hook_way` that a direction across a flat face is; none for one between them.
fn hook_said(n : @values.Vec3, way : @values.Vec3) -> String? {
  for name in ["front", "back", "left", "right"] {
    if (hook_way(n, name) - way).len() < 1.0e-6 {
      return Some(name)
    }
  }
  None
}

///|
/// Put into `form` what a step of these tools is made on; false for another kind of step.
fn fitting_form(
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
  let body = text_of(fields.get("body"))
  let names = key => list_of(fields.get(key)).map(n => text_of(Some(n)))
  let place = (name : String, found : Json?) => {
    values[name] = found.unwrap_or(Json::null())
    if found is None {
      form.lost.push(name)
    }
  }
  let sketch = (name : String) => {
    guard fields.get("sketch") is Some(Number(id, ..)) else {
      raise not_here("It is made on something the tool has no place for.")
    }
    put(name, id.to_uint64().to_string())
  }
  let whole = () => {
    match body_again(s, body) {
      Some(key) => form.picks["bodies"] = Json::array([key])
      None => {
        form.picks["bodies"] = []
        form.lost.push("bodies")
      }
    }
  }
  let seat = (at : String) => {
    match
      face_again(
        s,
        body,
        fields.get(at),
        names("face_names").get(0).unwrap_or(""),
        flat=at == "position",
      ) {
      Some(found) => form.picks["face"] = found
      None => form.lost.push("face")
    }
  }
  let way = () => {
    put("way", if fields.get("flip") is Some(True) { "other" } else { "one" })
  }
  match kind {
    "split_face" => {
      let named = names("face_names")
      let points = list_of(fields.get("faces"))
      let found = []
      for i, at in points {
        if face_again(s, body, Some(at), named.get(i).unwrap_or(""))
          is Some(one) {
          found.push(one)
        }
      }
      values["on_faces"] = Json::array(found)
      if found.length() < points.length() {
        form.lost.push("on_faces")
      }
      if fields.get("sketch") is Some(Number(_, ..)) {
        if fields.get("curves") is Some(Array([_, ..])) ||
          !(fields.get("loops") is Some(True)) {
          raise not_here("It is split by some lines of a sketch.")
        }
        put("by", "lines")
        sketch("sketch")
      } else {
        put("by", "one")
        if fields.get("tool") is Some(tool) {
          let tool = object_of(Some(tool))
          place(
            "tool",
            face_again(s, text_of(tool.get("body")), tool.get("point"), ""),
          )
        } else {
          place("tool", ref_again(s, fields.get("plane")))
        }
      }
    }
    "transform_face" => {
      seat("face")
      values["by"] = Json::array(
        list_of(fields.get("translate")).map(x => Json::string(text_of(Some(x)))),
      )
      put(
        "axis",
        match vec(fields.get("rotate_axis")) {
          Some({ x: 1, y: 0, z: 0, }) => "X"
          Some({ x: 0, y: 1, z: 0, }) => "Y"
          Some({ x: 0, y: 0, z: 1, }) | None => "Z"
          _ => raise not_here("It turns about a slanted axis.")
        },
      )
      put("angle", text_or(fields.get("angle"), "0 deg"))
    }
    "dogbone" => {
      if list_of(fields.get("faces")) is [_, ..] {
        raise not_here("It takes all the corners of a face.")
      }
      let named = names("edge_names")
      let points = list_of(fields.get("edges"))
      let found = []
      for i, at in points {
        if edge_again(s, Some(at), named.get(i).unwrap_or("")) is Some(one) {
          found.push(one)
        }
      }
      values["on_edges"] = Json::array(found)
      if found.length() < points.length() {
        form.lost.push("on_edges")
      }
      take(["diameter", "gap"])
      put("style", text_or(fields.get("style"), "normal"))
      put("side", text_or(fields.get("side"), "longer"))
      put("max_angle", text_or(fields.get("max_angle"), "90 deg"))
    }
    "repair" => {
      whole()
      take(["gap"])
      put(
        "holes",
        if fields.get("patch_holes") is Some(True) {
          "yes"
        } else {
          "no"
        },
      )
    }
    "boss" => {
      seat("position")
      take([
        "diameter", "height", "hole_diameter", "hole_depth", "draft", "fillet",
      ])
      put("ribs", text_or(fields.get("ribs"), "0"))
      for
        more in [
          ("rib_thickness", "1 mm"),
          ("rib_length", "3 mm"),
          ("rib_offset", "1 mm"),
        ] {
        put(more.0, text_or(fields.get(more.0), more.1))
      }
    }
    "rest" => {
      seat("position")
      if fields.get("length") is Some(_) {
        put("shape", "long")
        take(["width", "length"])
      } else {
        put("shape", "round")
        put("diameter", text_of(fields.get("width")))
      }
      take(["height", "draft", "thickness"])
    }
    "snap_fit" => {
      seat("position")
      take([
        "length", "thickness", "width", "catch_depth", "catch_length", "base_height",
      ])
      guard vec(fields.get("direction")) is Some(n) &&
        vec(fields.get("hook")) is Some(hook) &&
        hook_said(n, hook) is Some(said) else {
        raise not_here("Its catch points in a direction of its own.")
      }
      put("hook", said)
      put(
        "result",
        if fields.get("new_body") is Some(True) {
          "new"
        } else {
          "join"
        },
      )
    }
    "sheet_corner_join" => {
      // A wall is saved by the edge between its bend and its outside.
      for wall in [("over", "covering"), ("under", "covered")] {
        let edge = text_of(fields.get(wall.1))
        let outside = match edge.find("|") {
          Some(i) => edge[i + 1:].to_owned()
          None => edge
        }
        place(wall.0, face_called(s, outside))
      }
      put("way", text_or(fields.get("kind"), "butt"))
      put("overlap", text_or(fields.get("overlap"), "1 mm"))
      take(["gap"])
    }
    "sheet_perforate" => {
      whole()
      take(["diameter", "pitch", "margin"])
      put("pattern", text_or(fields.get("pattern"), "staggered"))
      put("cut", text_or(fields.get("cut"), "flat"))
    }
    "sheet_recognize" => {
      if list_of(fields.get("skip")) is [_, ..] {
        raise not_here("It leaves some bends out.")
      }
      whole()
    }
    "sheet_bead" => {
      sketch("path_sketch")
      take(["depth", "width", "angle", "base_radius", "end_length"])
      way()
    }
    "sheet_path" => {
      place("edge", edge_again(s, fields.get("edge"), ""))
      sketch("path_sketch")
      take(["radius"])
    }
    "sheet_fold" => {
      sketch("path_sketch")
      take(["angle", "radius"])
      put("position", text_or(fields.get("position"), "centerline"))
      put("stays", text_or(fields.get("stays"), "auto"))
      way()
    }
    _ => return false
  }
  true
}

///|
/// The face with this name as a pick, by the middle of one of its triangles.
fn face_called(s : Session, name : String) -> Json? {
  for b in s.shown {
    guard b.brep is Some(brep) &&
      (Some(@tess.tessellate(brep, quality)) catch { _ => None }) is Some(mesh) else {
      continue
    }
    for t, (i, j, k) in mesh.triangles {
      let face = mesh.face_of_triangle[t]
      if b.faces.get(face) is Some(own) && called(own, name) {
        let middle = (mesh.positions[i] + mesh.positions[j] + mesh.positions[k]).scale(
          1.0 / 3.0,
        )
        return Some({
          "body": Json::string(b.key),
          "face": whole(face),
          "point": point(b.place.point(middle)),
        })
      }
    }
  }
  None
}
