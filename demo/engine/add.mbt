// New features from the page's tools, as SolidCraft's own commands save them.

///|
priv suberror Unfit {
  Unfit(String)
}

///|
impl Show for Unfit with fn output(self, logger) {
  let Unfit(why) = self
  logger.write_string(why)
}

///|
/// Add the feature `text` describes: `kind`, `title`, `fields` as typed, and the
/// `edges` or the `face` picked, by the key of their body and their index there.
#export_name("add")
pub fn add(text : String) -> String {
  changed(s => add_step(s, text))
}

///|
/// Build the design with the feature `text` describes, as `add` does, but only for the
/// page to show it: `untry` takes it out again.
#export_name("try_step")
pub fn try_step(text : String) -> String {
  tried(s => add_step(s, text))
}

///|
/// As `try_step`, with another expression for a parameter.
#export_name("try_set")
pub fn try_set(name : String, expression : String) -> String {
  tried(s => {
    s.model.design.set_parameter(name, expression) |> ignore
    s.model.update()
  })
}

///|
fn tried(change : (Session) -> Unit raise) -> String {
  untry()
  guard session.val is Some(s) else { return "No design is open." }
  let before = s.model.design.copy() catch { e => return reason(e) }
  s.tried = Some(before)
  change(s) catch {
    e => {
      let why = reason(e)
      untry()
      return why
    }
  }
  s.model.set_marker(s.model.features().length())
  ""
}

///|
#export_name("untry")
pub fn untry() -> Unit {
  guard session.val is Some(s) && s.tried is Some(before) else { return }
  s.tried = None
  try {
    s.model.design.restore(before)
    s.model.update()
    s.model.set_marker(s.model.features().length())
    s.shown = s.model.bodies()
  } catch {
    _ => ()
  }
}

///|
fn add_step(s : Session, text : String) -> Unit raise {
  guard @json.parse(text)
    is Object(
      {
        "kind": String(kind),
        "title": String(title),
        "fields": Object(given),
        ..
      } as asked,
    ) else {
    raise Unfit("The tool gave no feature.")
  }
  let feature = new_feature(s, kind, title, given, asked)
  let before = s.model.features().length()
  s.model.design.add_feature(feature) |> ignore
  s.model.update()
  // A feature that does not work is not kept: the tool says why.
  if s.model.features().get(before) is Some(made) {
    match made.outcome {
      Failed(why) => raise Unfit(why)
      NotCovered(what) => raise Unfit("This port can't do that yet: \{what}.")
      _ => ()
    }
  }
}

///|
fn typed(given : Map[String, Json], name : String) -> String {
  match given.get(name) {
    Some(String(s)) => s
    _ => ""
  }
}

///|
fn new_feature(
  s : Session,
  kind : String,
  title : String,
  given : Map[String, Json],
  asked : Map[String, Json],
) -> @design.NewFeature raise Unfit {
  let fields : Map[String, Json] = Map([])
  let take = (names : Array[String]) => {
    for name in names {
      if given.get(name) is Some(value) {
        fields[name] = value
      }
    }
  }
  let mut inputs = 0
  let mut bodies = 0
  let mut more = 0
  match kind {
    "box" => {
      take(["length", "width", "height", "corner"])
      inputs = 3
    }
    "cylinder" => {
      take(["radius", "height", "base"])
      inputs = 2
    }
    "cone" => {
      take(["radius", "top_radius", "height", "base"])
      inputs = 3
    }
    "sphere" => {
      take(["radius", "center"])
      inputs = 1
    }
    "torus" => {
      take(["major", "minor", "center"])
      inputs = 2
    }
    "extrude" | "revolve" => {
      guard typed(given, "sketch") is id &&
        s.model.design.sketches.iter().find_first(k => k.id.to_string() == id)
        is Some(sketch) else {
        raise Unfit("The design has no such sketch.")
      }
      fields["sketch"] = Json::number(sketch.id.to_double())
      fields["profiles"] = match given.get("points") {
        Some(Array([_, ..]) as points) => { "type": "points", "points": points }
        _ => { "type": "drawn_material" }
      }
      if kind == "extrude" {
        fields["extent"] = {
          "convention": "total_distance",
          "direction": match typed(given, "direction") {
            "negative" => "negative"
            "symmetric" => "symmetric"
            _ => "positive"
          },
          "distance": typed(given, "distance"),
        }
        guard fields["extent"] is Object(extent) else { abort("an object") }
        if typed(given, "extent") == "through_all" {
          extent["through_all"] = true
        } else {
          let names = if typed(given, "direction") == "two_sides" {
            extent["distance2"] = Json::string(typed(given, "distance2"))
            more += 1
            ["taper", "taper2"]
          } else {
            ["taper"]
          }
          for name in names {
            if !(typed(given, name) is ("" | "0" | "0 deg")) {
              extent[name] = Json::string(typed(given, name))
              more += 1
            }
          }
        }
        if typed(given, "wall") is ("center" | "inside" | "outside" as side) {
          let wall : Map[String, Json] = Map([
            ("thickness", Json::string(typed(given, "thickness"))),
            ("whole_curves", true),
          ])
          if side != "center" {
            wall["side"] = Json::string(side)
          }
          match given.get("points") {
            Some(Array([_, ..] as points)) => {
              wall["curves"] = outline_of(s, sketch, points)
              wall["outline"] = true
            }
            _ => {
              wall["curves"] = path_in(s, sketch)
              fields["profiles"] = { "type": "all" }
            }
          }
          fields["thin"] = Json::object(wall)
          more += 1
        }
      } else {
        fields["axis"] = match typed(given, "axis") {
          "line" =>
            {
              "type": "sketch_line",
              "curve": Json::string(typed(given, "line")),
            }
          axis => { "type": "world", "axis": Json::string(axis) }
        }
        fields["angle"] = Json::string(typed(given, "angle"))
        fields["convention"] = "sketch_normal"
        fields["join_profile_arcs"] = true
        fields["join_profile_curves"] = true
      }
      inputs = 1 + more
    }
    "rib" => {
      let along = sketch_in(s, typed(given, "path_sketch"))
      fields["sketch"] = Json::number(along.id.to_double())
      fields["curves"] = path_in(s, along)
      fields["thickness"] = Json::string(typed(given, "thickness"))
      inputs = 1
      if typed(given, "depth") != "" {
        fields["depth"] = Json::string(typed(given, "depth"))
        inputs = 2
      }
      for
        flag in [
          ("flip", "way", "other"),
          ("normal", "stands", "normal"),
          ("extend", "ends", "extend"),
        ] {
        if typed(given, flag.1) == flag.2 {
          fields[flag.0] = true
        }
      }
      fields["whole_curves"] = true
    }
    "emboss" => {
      let sketch = sketch_in(s, typed(given, "sketch"))
      fields["sketch"] = Json::number(sketch.id.to_double())
      fields["profiles"] = match given.get("points") {
        Some(Array([_, ..]) as points) => { "type": "points", "points": points }
        _ => { "type": "drawn_material" }
      }
      fields["depth"] = Json::string(typed(given, "depth"))
      inputs = 1
      if typed(given, "way") == "sunk" {
        fields["deboss"] = true
      }
      if typed(given, "onto") == "face" {
        let (b, _) = body_of(s, asked.get("face"))
        let (at, name) = picked_any_face(s, asked)
        fields["face"] = { "body": Json::string(b.name), "at": point(at) }
        fields["face_names"] = Json::array([Json::string(name)])
      }
      if typed(given, "angle") is turn && !(turn is ("" | "0" | "0 deg")) {
        fields["angle"] = Json::string(turn)
        inputs = 2
      }
    }
    "surface_extrude" | "surface_revolve" => {
      let sketch = sketch_in(s, typed(given, "sketch"))
      fields["sketch"] = Json::number(sketch.id.to_double())
      match given.get("points") {
        Some(Array([_, ..]) as points) =>
          fields["profiles"] = { "type": "points", "points": points }
        _ => fields["curves"] = path_in(s, sketch)
      }
      fields["whole_curves"] = true
      if kind == "surface_extrude" {
        fields["extent"] = {
          "convention": "total_distance",
          "direction": match typed(given, "direction") {
            "negative" => "negative"
            "symmetric" => "symmetric"
            _ => "positive"
          },
          "distance": typed(given, "distance"),
        }
      } else {
        fields["axis"] = match typed(given, "axis") {
          "line" =>
            {
              "type": "sketch_line",
              "curve": Json::string(typed(given, "line")),
            }
          axis => { "type": "world", "axis": Json::string(axis) }
        }
        fields["angle"] = Json::string(typed(given, "angle"))
        fields["faced"] = true
        fields["stays_surface"] = true
      }
      inputs = 1
      bodies = 1
    }
    "surface_offset" => {
      let (b, _) = body_of(s, asked.get("face"))
      let (at, name) = picked_any_face(s, asked)
      fields["body"] = Json::string(b.name)
      fields["faces"] = Json::array([point(at)])
      fields["face_names"] = Json::array([Json::string(name)])
      fields["distance"] = Json::string(typed(given, "distance"))
      fields["stays_surface"] = true
      fields["corners"] = "extended"
      inputs = 1
      bodies = 1
    }
    "thicken" | "stitch" => {
      let picked = picked_bodies(s, asked)
      fields["bodies"] = Json::array(picked.map(n => Json::string(n)))
      if kind == "thicken" {
        fields["thickness"] = Json::string(typed(given, "thickness"))
        fields["symmetric"] = Json::boolean(typed(given, "sides") == "both")
        fields["operation"] = "new_body"
        bodies = picked.length()
      } else {
        fields["tolerance"] = Json::string(typed(given, "tolerance"))
      }
      inputs = 1
    }
    "sheet_base" => {
      let sketch = sketch_in(s, typed(given, "sketch"))
      fields["sketch"] = Json::number(sketch.id.to_double())
      fields["profiles"] = match given.get("points") {
        Some(Array([_, ..]) as points) => { "type": "points", "points": points }
        _ => { "type": "all" }
      }
      fields["rule"] = Json::string(sheet_rule(s, given))
      bodies = 1
    }
    "sheet_convert" => {
      let (b, _) = body_of(s, asked.get("face"))
      let (at, _, name) = picked_face(s, asked)
      fields["body"] = Json::string(b.name)
      fields["face"] = point(at)
      fields["face_names"] = Json::array([Json::string(name)])
      fields["body_names"] = Json::array([Json::string(b.name)])
      fields["rule"] = Json::string(sheet_rule(s, given))
    }
    "sheet_flange" | "sheet_hem" => {
      let (points, names) = picked_edges(s, asked)
      fields["edges"] = points
      fields["edge_names"] = names
      if typed(given, "side") == "other" {
        fields["flip"] = true
      }
      if kind == "sheet_flange" {
        take(["height", "angle", "position"])
        inputs = 2
      } else {
        take(["length"])
        inputs = 1
      }
    }
    "sheet_unfold" => {
      let picked = picked_bodies(s, asked)
      fields["body"] = Json::string(picked[0])
      if typed(given, "way") == "fold" {
        fields["refold"] = true
      }
    }
    "coil" => {
      take(["diameter", "turns", "pitch", "section_size", "section", "base"])
      inputs = 4
    }
    "sweep" => {
      let sketch = sketch_in(s, typed(given, "sketch"))
      let along = sketch_in(s, typed(given, "path_sketch"))
      guard sketch.id != along.id else {
        raise Unfit("The section and the path need a sketch each.")
      }
      fields["sketch"] = Json::number(sketch.id.to_double())
      fields["profiles"] = match given.get("points") {
        Some(Array([_, ..]) as points) => { "type": "points", "points": points }
        _ => { "type": "all" }
      }
      fields["path_sketch"] = Json::number(along.id.to_double())
      fields["path"] = path_in(s, along)
      fields["whole_curves"] = true
      if typed(given, "orientation") == "parallel" {
        fields["orientation"] = "parallel"
      } else {
        if !(typed(given, "twist") is ("" | "0" | "0 deg")) {
          fields["twist"] = Json::string(typed(given, "twist"))
          inputs += 1
        }
        if !(typed(given, "scale") is ("" | "1")) {
          fields["scale"] = Json::string(typed(given, "scale"))
          inputs += 1
        }
      }
    }
    "pipe" => {
      let along = sketch_in(s, typed(given, "path_sketch"))
      fields["path_sketch"] = Json::number(along.id.to_double())
      fields["path"] = path_in(s, along)
      fields["diameter"] = Json::string(typed(given, "diameter"))
      inputs = 1
      if typed(given, "wall") != "" {
        fields["wall"] = Json::string(typed(given, "wall"))
        inputs = 2
      }
    }
    "loft" => {
      guard given.get("sections") is Some(Array([_, _, ..] as ids)) else {
        raise Unfit("A loft needs the outlines of at least two sketches.")
      }
      fields["sections"] = Json::array(
        ids.map(id => {
          let sketch = sketch_in(s, if id is String(id) { id } else { "" })
          {
            "sketch": Json::number(sketch.id.to_double()),
            "profiles": { "type": "all" },
          }
        }),
      )
      fields["measured_spacing"] = true
    }
    "hole" => {
      let (at, normal, name) = picked_face(s, asked)
      fields["position"] = point(at)
      fields["direction"] = point({ x: -normal.x, y: -normal.y, z: -normal.z, })
      fields["face_names"] = Json::array([Json::string(name)])
      let text = name => Json::string(typed(given, name))
      fields["hole"] = match typed(given, "shape") {
        "counterbore" =>
          {
            "type": "counterbore",
            "cb_diameter": text("cb_diameter"),
            "cb_depth": text("cb_depth"),
          }
        "countersink" =>
          {
            "type": "countersink",
            "cs_diameter": text("cs_diameter"),
            "cs_angle": text("cs_angle"),
          }
        _ => { "type": "simple" }
      }
      fields["diameter"] = text("diameter")
      inputs = if typed(given, "shape") is ("" | "simple") { 1 } else { 3 }
      if typed(given, "depth") != "" {
        fields["depth"] = text("depth")
        inputs += 1
      }
    }
    "shell" => {
      let (at, _, name) = picked_face(s, asked)
      fields["faces"] = Json::array([point(at)])
      fields["face_names"] = Json::array([Json::string(name)])
      fields["thickness"] = Json::string(typed(given, "thickness"))
      inputs = 1
    }
    "lip" => {
      let (b, _) = body_of(s, asked.get("face"))
      let (at, _, name) = picked_face(s, asked)
      fields["face"] = point(at)
      fields["face_names"] = Json::array([Json::string(name)])
      fields["body"] = Json::string(b.name)
      take(["width", "height"])
      inputs = 2
      if typed(given, "what") == "groove" {
        fields["groove"] = true
        fields["gap"] = Json::string(typed(given, "gap"))
        inputs = 3
      }
      if typed(given, "side") == "outside" {
        fields["outside"] = true
      }
    }
    "thread" => {
      let (at, name) = picked_wall(s, asked)
      fields["face"] = point(at)
      fields["face_names"] = Json::array([Json::string(name)])
      // What these say is how new threads are made; without them it is as in older designs.
      for rule in ["start_on_face", "cone_tip", "continuous_flanks"] {
        fields[rule] = true
      }
      fields["modeled"] = Json::boolean(typed(given, "groove") != "noted")
      let size = typed(given, "designation")
      if size != "" {
        fields["designation"] = Json::string(size)
        let family = size.to_upper()
        for unified in ["UNC", "UNF", "UNEF"] {
          if family.has_suffix(" " + unified) {
            fields["series"] = Json::string(unified.to_lower())
          }
        }
      }
      if typed(given, "hand") == "left" {
        fields["hand"] = "left"
      }
      let tip = typed(given, "tip")
      if tip is ("start" | "end" | "both") {
        fields["tip"] = Json::string(tip)
      }
    }
    "tab_slot" => {
      guard picked_bodies(s, asked) is [tab, .. slots] && slots.length() > 0 else {
        raise Unfit(
          "Pick the plate that gets the tabs, then the plates that get the slots.",
        )
      }
      let plate = (key : Int32, name : String) => {
        let key = Json::number(key.to_double())
        ({ "key": key, "body": Json::string(name) } : Json)
      }
      fields["tab_plates"] = Json::array([plate(1, tab)])
      fields["slot_plates"] = Json::array(slots.mapi((i, b) => plate(i + 2, b)))
      fields["next_plate_key"] = Json::number((slots.length() + 2).to_double())
      fields["plate_face_history"] = true
      take(["count", "tab_width", "clearance"])
      inputs = 3
    }
    "cell_grid" => {
      let sketch = sketch_in(s, typed(given, "sketch"))
      fields["sketch"] = Json::number(sketch.id.to_double())
      fields["profiles"] = match given.get("points") {
        Some(Array([_, ..]) as points) => { "type": "points", "points": points }
        _ => { "type": "drawn_material" }
      }
      take(["mode", "shape", "size", "web", "angle", "clip", "direction"])
      inputs = 3
      let own = match typed(given, "shape") {
        "polygon" => ["sides"]
        "voronoi" => ["seed", "irregularity", "corner_radius"]
        _ => []
      }
      take(own)
      inputs += own.length()
      fields["dot_grid"] = match typed(given, "dot_grid") {
        "square" => "square"
        _ => "hexagonal"
      }
      if typed(given, "clip") == "whole" {
        take(["margin"])
        inputs += 1
      }
      if typed(given, "extent") == "through_all" &&
        typed(given, "mode") != "raised" {
        fields["through_all"] = true
      } else {
        take(["depth"])
        inputs += 1
      }
    }
    "finger_joint" => {
      guard picked_bodies(s, asked) is ([_, _, ..] as plates) else {
        raise Unfit("Pick the first plate, then those to join to it.")
      }
      fields["bodies"] = Json::array(plates.map(n => Json::string(n)))
      // The count is a plain number, not an expression.
      let mut count = 0
      for c in typed(given, "count") {
        count = if c is ('0'..<='9') && count is (0..<100) {
          count * 10 + (c.to_int() - '0')
        } else {
          -1
        }
      }
      guard count is (1..<=64) else {
        raise Unfit("The number of fingers is a whole number from 1 to 64.")
      }
      fields["count"] = Json::number(count.to_double())
      take(["clearance"])
      inputs = 1
      if typed(given, "edge_offset") != "" {
        take(["edge_offset"])
        inputs = 2
      }
      if typed(given, "starts") == "second" {
        fields["inverted"] = true
      }
    }
    "offset_face" | "delete_face" | "draft" => {
      let (b, _) = body_of(s, asked.get("face"))
      let (at, name) = if kind == "draft" {
        let (at, _, name) = picked_face(s, asked)
        (at, name)
      } else {
        picked_any_face(s, asked)
      }
      fields["body"] = Json::string(b.name)
      fields["faces"] = Json::array([point(at)])
      fields["face_names"] = Json::array([Json::string(name)])
      match kind {
        "offset_face" =>
          fields["distance"] = Json::string(typed(given, "distance"))
        "delete_face" => fields["grow"] = true
        _ => {
          fields["angle"] = Json::string(typed(given, "angle"))
          fields["neutral"] = {
            "type": "origin",
            "name": Json::string(typed(given, "plane")),
          }
          fields["pull"] = match typed(given, "plane") {
            "YZ" => [1, 0, 0]
            "XZ" => [0, 1, 0]
            _ => [0, 0, 1]
          }
        }
      }
      inputs = if kind == "delete_face" { 0 } else { 1 }
    }
    "fillet" | "chamfer" => {
      let (points, names) = picked_edges(s, asked)
      fields["edges"] = points
      fields["edge_names"] = names
      if kind == "fillet" {
        fields["radius"] = Json::string(typed(given, "radius"))
        fields["overflow"] = "keep_edges"
        fields["turn"] = "auto"
      } else {
        fields["distance"] = Json::string(typed(given, "distance"))
        fields["measure"] = "exact"
      }
      inputs = 1
    }
    "move" | "mirror" | "pattern" | "scale" | "remove" | "combine" | "split" => {
      let picked = picked_bodies(s, asked)
      inputs = body_step(s, kind, given, picked, fields)
    }
    _ => raise Unfit("There is no tool \{kind}.")
  }
  if kind is ("cylinder" | "cone" | "coil") {
    fields["axis"] = match typed(given, "axis") {
      "X" => [1, 0, 0]
      "Y" => [0, 1, 0]
      _ => [0, 0, 1]
    }
  }
  if given.get("operation") is Some(String(operation)) {
    fields["operation"] = Json::string(operation)
    if operation == "new_body" {
      bodies = 1
    } else if kind != "combine" || operation != "join" {
      fields["name_kept_by"] = []
    }
  }
  { kind, title, fields, inputs, bodies, }
}

///|
fn sheet_rule(s : Session, given : Map[String, Json]) -> String raise Unfit {
  let thickness = typed(given, "thickness")
  s.model.design.sheet_rule(thickness, typed(given, "bend_radius")) catch {
    e => raise Unfit(reason(e))
  }
}

///|
fn sketch_in(s : Session, id : String) -> @design.SavedSketch raise Unfit {
  match s.model.design.sketches.iter().find_first(k => k.id.to_string() == id) {
    Some(sketch) => sketch
    None => raise Unfit("The design has no such sketch.")
  }
}

///|
/// The curves of a sketch that is a path: all but its helper lines.
fn path_in(s : Session, along : @design.SavedSketch) -> Json raise Unfit {
  let index = s.model.design.sketches.search_by(k => k.id == along.id)
  let drawn = s.model.design.sketch(index.unwrap_or(0)).sketch catch {
      e => raise Unfit(reason(e))
    }
  Json::array(
    drawn.curves
    .iter()
    .filter(curve => !curve.construction)
    .map(curve => Json::string(curve.id))
    .to_array(),
  )
}

///|
/// The curves round the regions of a sketch that hold the points.
fn outline_of(
  s : Session,
  sketch : @design.SavedSketch,
  points : ArrayView[Json],
) -> Json raise Unfit {
  let index = s.model.design.sketches.search_by(k => k.id == sketch.id)
  let drawn = s.model.design.sketch(index.unwrap_or(0)).sketch catch {
      e => raise Unfit(reason(e))
    }
  let profiles = @regions.find_profiles(drawn)
  let ids = []
  for p in points {
    guard p is Array([Number(x, ..), Number(y, ..)]) &&
      @regions.profile_at_point(profiles, { x, y, }) is Some(i) else {
      raise Unfit("A picked region is no longer there. Pick it again.")
    }
    for id in profiles[i].curve_ids() {
      if !ids.contains(id) {
        ids.push(id)
      }
    }
  }
  Json::array(ids.map(id => Json::string(id)))
}

///|
fn point(v : @values.Vec3) -> Json {
  Json::array([Json::number(v.x), Json::number(v.y), Json::number(v.z)])
}

///|
fn body_of(
  s : Session,
  picked : Json?,
) -> (@build.Shown, @brep.Brep) raise Unfit {
  guard picked is Some(Object({ "body": String(key), .. })) &&
    s.shown.iter().find_first(b => b.key == key) is Some(b) &&
    b.brep is Some(brep) else {
    raise Unfit("The picked body is not there any more.")
  }
  (b, brep)
}

///|
fn dot(a : @values.Vec3, b : @values.Vec3) -> Double {
  a.x * b.x + a.y * b.y + a.z * b.z
}

///|
fn vec(value : Json?) -> @values.Vec3? {
  guard value is Some(Array([Number(x, ..), Number(y, ..), Number(z, ..)])) else {
    return None
  }
  Some({ x, y, z, })
}

///|
/// The point picked on a flat face, its outward normal and its name.
fn picked_face(
  s : Session,
  asked : Map[String, Json],
) -> (@values.Vec3, @values.Vec3, String) raise Unfit {
  let picked = asked.get("face")
  let (b, brep) = body_of(s, picked)
  guard picked is Some(Object({ "face": Number(index, ..), "point": at, .. })) &&
    vec(Some(at)) is Some(at) &&
    brep.faces.get(index.to_int()) is Some(face) else {
    raise Unfit("The picked face is not there any more.")
  }
  let (origin, u, v) = match face.surface {
    Plane(origin~, u_axis~, v_axis~) => (origin, u_axis, v_axis)
    PlaneThrough(origin~, u_point~, v_point~) =>
      (origin, u_point - origin, v_point - origin)
    _ => raise Unfit("Pick a flat face.")
  }
  let n : @values.Vec3 = {
    x: u.y * v.z - u.z * v.y,
    y: u.z * v.x - u.x * v.z,
    z: u.x * v.y - u.y * v.x,
  }
  let length = dot(n, n).sqrt()
  guard length > 0 else { raise Unfit("Pick a flat face.") }
  let n = n.scale(1.0 / length)
  // Out of the body is as the shell that has the face says.
  let mut out = true
  for shell in brep.shells {
    if shell is Faces(faces~, ..) {
      for used in faces {
        if used.face == index.to_int() {
          out = used.forward
        }
      }
    }
  }
  let normal = if out { n } else { n.scale(-1.0) }
  // The point comes from a mesh: to a thousandth, and exactly on the face.
  let near : @values.Vec3 = {
    x: (at.x * 1000.0).round() / 1000.0,
    y: (at.y * 1000.0).round() / 1000.0,
    z: (at.z * 1000.0).round() / 1000.0,
  }
  let at = near - n.scale(dot(near - origin, n))
  let name = b.faces.get(index.to_int()).map_or("", f => f.name)
  (at, normal, name)
}

///|
/// The picked face, flat or curved: a point of it, and its name.
fn picked_any_face(
  s : Session,
  asked : Map[String, Json],
) -> (@values.Vec3, String) raise Unfit {
  let picked = asked.get("face")
  let (b, brep) = body_of(s, picked)
  guard picked is Some(Object({ "face": Number(index, ..), "point": at, .. })) &&
    vec(Some(at)) is Some(at) &&
    brep.faces.get(index.to_int()) is Some(face) else {
    raise Unfit("The picked face is not there any more.")
  }
  if face.surface is (Plane(..) | PlaneThrough(..)) {
    let (at, _, name) = picked_face(s, asked)
    return (at, name)
  }
  (at, b.faces.get(index.to_int()).map_or("", f => f.name))
}

///|
/// The picked round wall: a point of it halfway along, and its name.
fn picked_wall(
  s : Session,
  asked : Map[String, Json],
) -> (@values.Vec3, String) raise Unfit {
  let (at, name) = picked_any_face(s, asked)
  let (_, brep) = body_of(s, asked.get("face"))
  guard asked.get("face") is Some(Object({ "face": Number(index, ..), .. })) &&
    brep.faces.get(index.to_int())
    is Some({ surface: Cylinder(frame~, ..), .. }) else {
    raise Unfit("Pick the round wall of a shaft or a hole.")
  }
  let (u, v) = (frame.x_axis, frame.y_axis)
  let axis : @values.Vec3 = {
    x: u.y * v.z - u.z * v.y,
    y: u.z * v.x - u.x * v.z,
    z: u.x * v.y - u.y * v.x,
  }
  let axis = axis.scale(1.0 / dot(axis, axis).sqrt())
  let along = (p : @values.Vec3) => dot(p - frame.origin, axis)
  let ends = []
  for edge in brep.edges {
    if edge.uses.iter().any(used => used.face == index.to_int()) {
      ends.push(along(brep.vertices[edge.vertices.0].point))
      ends.push(along(brep.vertices[edge.vertices.1].point))
    }
  }
  guard ends is [first, .. rest] else { return (at, name) }
  let mut from = first
  let mut to = first
  for t in rest {
    from = if t < from { t } else { from }
    to = if t > to { t } else { to }
  }
  guard from < to else { return (at, name) }
  (at + axis.scale((from + to) / 2.0 - along(at)), name)
}

///|
/// The points of the picked edges, and their names: those of the two faces that meet.
fn picked_edges(
  s : Session,
  asked : Map[String, Json],
) -> (Json, Json) raise Unfit {
  guard asked.get("edges") is Some(Array([first, ..] as picked)) else {
    raise Unfit("Pick an edge.")
  }
  let (b, brep) = body_of(s, Some(first))
  let points = []
  let names = []
  for one in picked {
    guard one is Object({ "edge": Number(index, ..), "point": at, .. }) &&
      vec(Some(at)) is Some(at) &&
      brep.edges.get(index.to_int()) is Some(edge) else {
      raise Unfit("The picked edge is not there any more.")
    }
    let at = match (edge.curve, edge.vertices) {
      (Line(..), (from, to)) =>
        // The middle of a straight edge, exactly.
        (brep.vertices[from].point + brep.vertices[to].point).scale(0.5)
      _ => at
    }
    points.push(point(at))
    let faces = edge.uses
      .map(used => b.faces.get(used.face).map_or("", f => f.name))
      .filter(name => name != "")
    faces.sort()
    names.push(
      Json::string(if faces.length() == 2 { faces.join("|") } else { "" }),
    )
  }
  (Json::array(points), Json::array(names))
}

///|
/// The names of the picked bodies, in the order they were picked.
fn picked_bodies(
  s : Session,
  asked : Map[String, Json],
) -> Array[String] raise Unfit {
  guard asked.get("bodies") is Some(Array([_, ..] as keys)) else {
    raise Unfit("Pick a body.")
  }
  keys.map(key => {
    match s.shown.iter().find_first(b => Json::string(b.key) == key) {
      Some(b) => b.name
      None => raise Unfit("The picked body is not there any more.")
    }
  })
}

///|
/// The names SolidCraft gives a copy of each body: `Block (2)`, or `Block (3)` when that is taken.
fn copy_names(s : Session, bodies : Array[String]) -> Json {
  let taken = Map([])
  for b in s.shown {
    taken[b.name] = true
  }
  let names = []
  for body in bodies {
    let mut n = 2
    while taken.contains("\{body} (\{n})") {
      n += 1
    }
    let name = "\{body} (\{n})"
    taken[name] = true
    names.push(Json::string(name))
  }
  Json::array(names)
}

///|
/// The fields of a step on whole bodies, and how many inputs it has.
fn body_step(
  s : Session,
  kind : String,
  given : Map[String, Json],
  picked : Array[String],
  fields : Map[String, Json],
) -> Int32 raise Unfit {
  let text = name => Json::string(typed(given, name))
  let axis = name => {
    match typed(given, name) {
      "X" => Json::array([1, 0, 0])
      "Y" => Json::array([0, 1, 0])
      _ => Json::array([0, 0, 1])
    }
  }
  if kind == "combine" {
    guard picked is [target, _, ..] else {
      raise Unfit("Pick the body to keep, then those to combine with it.")
    }
    fields["target"] = Json::string(target)
    fields["tools"] = Json::array(
      picked[1:].iter().map(n => Json::string(n)).to_array(),
    )
    fields["keep_tools"] = Json::boolean(typed(given, "keep") == "yes")
    return 0
  }
  if kind == "split" {
    guard picked is [body] else { raise Unfit("Pick one body to split.") }
    fields["body"] = Json::string(body)
    let mut n = 1
    while s.shown.any(b => b.name == "\{body} (\{n})") {
      n += 1
    }
    fields["body_names"] = [Json::string("\{body} (\{n})")]
    let plane : Json = { "type": "origin", "name": text("plane") }
    let offset = typed(given, "offset").trim().to_owned()
    fields["plane"] = if offset is ("" | "0") {
      plane
    } else {
      { "type": "offset", "base": plane, "distance": Json::string(offset) }
    }
    return if offset is ("" | "0") { 0 } else { 1 }
  }
  fields["bodies"] = Json::array(picked.map(n => Json::string(n)))
  match kind {
    "remove" => 0
    "scale" => {
      fields["factor"] = text("factor")
      fields["origin"] = [0, 0, 0]
      1
    }
    "mirror" => {
      fields["features"] = []
      fields["plane"] = { "type": "origin", "name": text("plane") }
      fields["body_names"] = copy_names(s, picked)
      0
    }
    "move" => {
      fields["translate"] = given.get("by").unwrap_or(["0", "0", "0"])
      fields["rotate_axis"] = axis("axis")
      fields["angle"] = text("angle")
      if typed(given, "copy") == "yes" {
        fields["copy"] = true
        let still : Json = [
          [1, 0, 0, 0],
          [0, 1, 0, 0],
          [0, 0, 1, 0],
          [0, 0, 0, 1],
        ]
        fields["copy_frames"] = Json::array(picked.map(_ => still))
        fields["body_names"] = copy_names(s, picked)
      }
      4
    }
    _ => {
      fields["features"] = []
      fields["blend_copies_together"] = true
      if typed(given, "shape") == "circular" {
        fields["pattern"] = {
          "type": "circular",
          "axis": axis("axis"),
          "origin": [0, 0, 0],
          "count": text("count"),
          "angle": text("angle"),
        }
        return 2
      }
      let pattern : Map[String, Json] = Map([
        ("type", Json::string("rectangular")),
        ("dir1", axis("axis")),
        ("count1", text("count")),
        ("spacing1", text("spacing")),
      ])
      if typed(given, "count2") is ("" | "1") {
        fields["pattern"] = Json::object(pattern)
        return 2
      }
      if typed(given, "axis2") == typed(given, "axis") {
        raise Unfit("The two directions must differ.")
      }
      pattern["dir2"] = axis("axis2")
      pattern["count2"] = text("count2")
      pattern["spacing2"] = text("spacing2")
      fields["pattern"] = Json::object(pattern)
      4
    }
  }
}
