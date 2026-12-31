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
  changed(s => {
    let before = s.model.design.copy()
    let known = s.shown.map(b => b.name)
    let (step, text) = add_decided(s, text)
    // The design keeps the names of all the bodies a step makes, so that they stay as they are
    // when an earlier step changes. How many there are shows only once it is built.
    s.model.set_marker(s.model.features().length())
    let made = s.model
      .bodies()
      .filter(b => {
        (b.component == 0 || b.component == s.active.component) &&
        !known.contains(b.name)
      })
      .map(b => b.name)
    if (
        made.length() > 1 ||
        (step.kind is ("pattern" | "mirror") && !made.is_empty())
      ) &&
      names_made(step) is Some(kept) &&
      kept < made.length() {
      s.model.design.restore(before)
      let (_, values, picks) = asked_of(text)
      add_step(s, text, names=in_slots(made, values, picks)) |> ignore
    }
  })
}

///|
/// How many bodies the last step names, when it is one that lists its new bodies in the order
/// it makes them.
fn names_made(step : @design.NewFeature) -> Int32? {
  guard step.kind
    is ("extrude"
    | "revolve"
    | "sweep"
    | "solid_sweep"
    | "loft"
    | "pipe"
    | "cell_grid"
    | "thicken"
    | "split"
    | "sheet_base"
    | "mirror"
    | "pattern"
    | "boundary_fill"
    | "unstitch"
    | "patch"
    | "surface_sweep"
    | "surface_loft") else {
    return None
  }
  Some(
    match step.fields.get("body_names") {
      Some(Array(names)) => names.length()
      _ => step.bodies
    },
  )
}

///|
/// Build the design with the feature `text` describes, as `add` does, but only for the
/// page to show it: `untry` takes it out again.
#export_name("try_step")
pub fn try_step(text : String) -> String {
  tried(s => add_decided(s, text) |> ignore)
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
/// Where the history stood before what is being tried.
let stood : Ref[Int32] = Ref(0)

///|
/// Make a change to be taken back; `to` is how much of the history shows with it.
fn tried(
  change : (Session) -> Unit raise,
  to? : Int32,
  solve~ : Bool = true,
  shapes~ : Bool = true,
) -> String {
  untry()
  guard session.val is Some(s) else { return "No design is open." }
  stood.val = s.model.marker()
  let before = s.model.design.copy() catch { e => return reason(e) }
  s.tried = Some(before)
  let unsettled = s.unsettled
  try {
    change(s)
    if shapes {
      may_assemble(before, s.model.design) |> ignore
    }
    // Up to a step in the middle of the history the parts stay where they are.
    if solve && to is None {
      settle_joints(s)
      s.unsettled = unsettled
    }
  } catch {
    e => {
      let why = reason(e)
      untry()
      return why
    }
  }
  s.model.set_marker(to.unwrap_or(present(s)))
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
    s.model.set_marker(stood.val)
    s.shown = s.model.bodies()
  } catch {
    _ => ()
  }
}

///|
/// Which side of its line stays for a new fold or jog, kept in the step where it can be told now.
fn settle_side(s : Session, feature : @design.NewFeature) -> Unit raise Unfit {
  let component = id_of(feature.fields.get("component")).unwrap_or(0)
  match s.model.side_that_stays(feature.kind, feature.fields, component~) {
    Ok(Some(side)) => {
      feature.fields["stays"] = Json::string(side)
      feature.fields.remove("fixed")
    }
    Ok(None) => ()
    Err(why) => raise Unfit(why)
  }
}

///|
fn add_step(
  s : Session,
  text : String,
  names~ : Array[String] = [],
) -> @design.NewFeature raise {
  // Two tools change a step there is.
  match @json.parse(text) {
    Object({ "kind": "frame_remove", "fields": Object(given), .. }) =>
      return remove_members(s, given)
    Object({ "kind": "frame_corner", "fields": Object(given), .. }) =>
      return finish_corner(s, given)
    _ => ()
  }
  let feature = step_for(s, text, names~)
  if feature.fields.get("contents") != Some(true) {
    step_in_active(s, text, feature.fields)
  }
  settle_side(s, feature)
  put_step(s, feature)
  feature
}

///|
/// The feature `text` describes, for the design as it is built.
fn step_for(
  s : Session,
  text : String,
  names~ : Array[String] = [],
) -> @design.NewFeature raise {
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
  step_in_units(s, feature)
  placed_step(s, kind, asked, feature.fields)
  if !names.is_empty() {
    feature.fields["body_names"] = Json::array(names.map(n => Json::string(n)))
  }
  feature
}

///|
/// Add `feature` to the design and build it.
fn put_step(s : Session, feature : @design.NewFeature) -> Unit raise {
  if feature.kind
    is ("frame_end_cap"
    | "frame_plate"
    | "frame_end_plate"
    | "frame_gusset"
    | "frame_member_turn") {
    pin_members(s, feature)
  }
  let id = s.model.design.add_feature(feature)
  s.model.update()
  // A feature that does not work is not kept: the tool says why.
  if s.model.features().iter().find_first(f => f.id == id) is Some(made) {
    match made.outcome {
      Failed(why) =>
        if feature.kind == "combine" && why.to_lower().contains("unknown body") {
          raise Unfit(
            "This port can't combine with a further place of the same part yet.",
          )
        } else {
          raise Unfit(why)
        }
      NotCovered(what) => raise Unfit("This port can't do that yet: \{what}.")
      _ => ()
    }
  }
  match feature.kind {
    "frame_member" => name_members(s, id, feature)
    "frame_end_cap"
    | "frame_plate"
    | "frame_gusset"
    | "frame_joint_plate"
    | "parting_draft" => name_caps(s, id)
    _ => ()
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
  // The kind of the step in files.
  let mut saved = kind
  let mut more = 0
  match kind {
    "box" => {
      take(["length", "width", "height", "corner"])
      inputs = 3
    }
    "cylinder" => {
      take(["height", "base"])
      fields["radius"] = radius_of(s, given, "radius", "diameter")
      inputs = 2
    }
    "cone" => {
      take(["height", "base"])
      fields["radius"] = radius_of(s, given, "radius", "diameter")
      fields["top_radius"] = radius_of(s, given, "top_radius", "top_diameter")
      inputs = 3
    }
    "sphere" => {
      take(["center"])
      fields["radius"] = radius_of(s, given, "radius", "diameter")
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
      fields["profiles"] = regions_taken(s, sketch, given, "drawn_material")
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
        if typed(given, "extent") == "to" {
          let (_, at, name) = pick_on(
            s,
            given.get("up_to"),
            "the face to stop at",
          )
          extent["distance"] = "0"
          extent["to"] = at
          fields["face_names"] = Json::array([name])
          if !no_length(s, typed(given, "to_offset")) {
            extent["to_offset"] = Json::string(typed(given, "to_offset"))
            more += 1
          }
          if typed(given, "beyond") == "yes" {
            extent["extend_to_face"] = true
          }
          if typed(given, "operation") == "join" {
            extent["to_body_apart"] = true
          }
        } else if typed(given, "extent") == "through_all" {
          extent["through_all"] = true
          extent["through_all_to_corner"] = true
          extent["distance"] = "0"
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
          "x" | "y" as axis =>
            { "type": "sketch_axis", "axis": Json::string(axis) }
          axis =>
            if axis.strip_prefix("c:") is Some(id) {
              { "type": "construction", "feature": construction_named(s, id).0 }
            } else {
              { "type": "world", "axis": Json::string(axis) }
            }
        }
        fields["angle"] = Json::string(typed(given, "angle"))
        fields["convention"] = "sketch_normal"
        fields["join_profile_arcs"] = true
        fields["join_profile_curves"] = true
      }
      inputs = 1 + more
    }
    "shaft_spline" => {
      let counted = spline_fields(s, given, fields)
      inputs = counted.0
      bodies = counted.1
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
      fields["profiles"] = regions_taken(s, sketch, given, "drawn_material")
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
        Some(Array([_, ..])) =>
          fields["profiles"] = regions_taken(s, sketch, given, "all")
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
          "x" | "y" as axis =>
            { "type": "sketch_axis", "axis": Json::string(axis) }
          axis =>
            if axis.strip_prefix("c:") is Some(id) {
              { "type": "construction", "feature": construction_named(s, id).0 }
            } else {
              { "type": "world", "axis": Json::string(axis) }
            }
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
    "construction_plane" | "construction_axis" | "construction_point" => {
      construction_fields(s, kind, given, fields)
      if construction_input(kind, given) != "" {
        inputs = 1
      }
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
        fields["tolerance"] = Json::string(
          match typed(given, "tolerance") {
            "" => "0"
            tolerance => tolerance
          },
        )
      }
      inputs = 1
    }
    "sheet_base" => {
      let sketch = sketch_in(s, typed(given, "sketch"))
      fields["sketch"] = Json::number(sketch.id.to_double())
      fields["profiles"] = regions_taken(s, sketch, given, "all")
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
      fields["profiles"] = regions_taken(s, sketch, given, "all")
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
      if typed(given, "where") == "points" {
        hole_at_points(s, given, fields)
      } else {
        let (at, normal, name) = picked_face(s, asked)
        fields["position"] = point(at)
        fields["direction"] = point({
          x: -normal.x,
          y: -normal.y,
          z: -normal.z,
        })
        fields["face_names"] = Json::array([Json::string(name)])
      }
      let made = for_screw(given)
      let given = made.given
      for name, value in made.noted {
        fields[name] = value
      }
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
        "drilled" => { "type": "drilled", "tip_angle": text("tip_angle") }
        _ => { "type": "simple" }
      }
      fields["diameter"] = text("diameter")
      inputs = match typed(given, "shape") {
        "" | "simple" => 1
        "drilled" => 2
        _ => 3
      }
      if typed(given, "depth") != "" {
        fields["depth"] = text("depth")
        inputs += 1
      }
      if fields.contains("thread_depth") {
        inputs += 1
      }
    }
    "shell" => {
      let (at, _, name) = picked_face(s, asked)
      fields["body"] = Json::string(body_of(s, asked.get("face")).0.name)
      fields["faces"] = Json::array([point(at)])
      fields["face_names"] = Json::array([Json::string(name)])
      fields["thickness"] = Json::string(typed(given, "thickness"))
      inputs = 1
    }
    "dome" => {
      let (at, _, name) = picked_face(s, asked)
      fields["face"] = point(at)
      fields["face_names"] = Json::array([Json::string(name)])
      if s.shown.length() > 1 {
        fields["body"] = Json::string(body_of(s, asked.get("face")).0.name)
      }
      take(["height"])
      inputs = 1
      if typed(given, "shape") == "spherical" {
        fields["shape"] = "spherical"
      }
      if typed(given, "way") == "in" {
        fields["reverse"] = true
      }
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
        if typed(given, "gap") != "" {
          take(["gap"])
          inputs = 3
        }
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
      for name in ["count", "tab_width", "clearance"] {
        if typed(given, name) != "" {
          take([name])
          inputs += 1
        }
      }
    }
    "cell_grid" => {
      let sketch = sketch_in(s, typed(given, "sketch"))
      fields["sketch"] = Json::number(sketch.id.to_double())
      fields["profiles"] = regions_taken(s, sketch, given, "drawn_material")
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
      // With nothing to stand on, the cells are a body of their own.
      if typed(given, "mode") == "raised" && own_bodies(s).is_empty() {
        bodies = 1
      }
    }
    "living_hinge" => {
      let sketch = sketch_in(s, typed(given, "sketch"))
      fields["sketch"] = Json::number(sketch.id.to_double())
      fields["profiles"] = regions_taken(s, sketch, given, "drawn_material")
      let points = match given.get("points") {
        Some(Array(points)) => points
        _ => []
      }
      let (plane, area) = hinge_area(s, sketch, points)
      take([
        "slot_length", "bridge", "row_spacing", "slot_width", "clip", "margin",
      ])
      fields["angle"] = match typed(given, "axis") {
        "x" => "0 deg"
        "y" => "90 deg"
        "angle" => Json::string(typed(given, "angle"))
        // Along the longer side, so that the plate bends across it.
        _ => {
          let boxes = area.map(r => @profile.Region2Geom::bounds(r))
          let whole = @geom.Aabb2::from_iter(
            [..boxes.map(b => b.min), ..boxes.map(b => b.max)].iter(),
          )
          if whole.max.y - whole.min.y > whole.max.x - whole.min.x {
            "90 deg"
          } else {
            "0 deg"
          }
        }
      }
      let plate = match typed(given, "plate") {
        "" => plate_under(s, plane, area)
        key => body_of(s, Some({ "body": Json::string(key) })).0.name
      }
      fields["targets"] = Json::array([Json::string(plate)])
      inputs = 6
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
    "vertex_chamfer" => {
      let spots = picked_spots(asked)
      guard spots is [first, ..] else { raise Unfit("Click the corners.") }
      let (b, brep) = body_of(s, Some(first))
      fields["vertices"] = Json::array(
        spots.map(spot => point(corner_at(brep, spot))),
      )
      fields["body"] = Json::string(b.name)
      for name in ["distance", "distance2", "distance3"] {
        if typed(given, name) != "" {
          take([name])
          inputs += 1
        }
      }
    }
    "bounding_solid" => {
      let component = match given.get("component") {
        Some(String("")) => None
        Some(String(id)) => Some(@string.parse_uint64(id)) catch { _ => None }
        other => id_of(other)
      }
      if component is Some(component) {
        make_envelope(s, component, fields)
      }
      fields["bodies"] = Json::array(
        match asked.get("bodies") {
          Some(Array([_, ..])) =>
            picked_bodies(s, asked).map(n => Json::string(n))
          _ => []
        },
      )
      take(["margin"])
      inputs = 1
      let mut name = "Bounding"
      let mut n = 2
      while s.shown.any(b => b.name == name) {
        name = "Bounding (\{n})"
        n += 1
      }
      fields["body_names"] = [Json::string(name)]
    }
    "replace_face" => {
      let spots = picked_spots(asked)
      guard spots is [first, ..] else { raise Unfit("Click the face to move.") }
      let (b, _) = body_of(s, Some(first))
      let (at, _, name) = picked_face(s, { "face": first })
      fields["body"] = Json::string(b.name)
      fields["faces"] = Json::array([point(at)])
      fields["face_names"] = Json::array([Json::string(name)])
      fields["target"] = match (typed(given, "onto"), spots) {
        ("XY" | "XZ" | "YZ" as plane, _) =>
          { "type": "origin", "name": Json::string(plane) }
        (_, [_, onto, ..]) => {
          let (at, normal, _) = picked_face(s, { "face": onto })
          facing_plane(at, normal)
        }
        _ => raise Unfit("Click the face to move it onto.")
      }
    }
    "align" => inputs = align_step(s, given, asked, fields)
    "boundary_fill" => {
      let tools = fill_tools(s, asked)
      guard given.get("cells") is Some(Array([_, ..] as cells)) else {
        raise Unfit("Tick the cells to fill.")
      }
      fields["tools"] = Json::array(tools.map(b => Json::string(b.name)))
      let planes = named_planes(given)
      if !planes.is_empty() {
        fields["planes"] = Json::array(
          planes.map(plane => {
            "type": "origin",
            "name": Json::string(plane.0),
          }),
        )
      }
      // The points are kept where the first tool is.
      fields["cells"] = match Inward::of(tools[0]) {
        Some(inward) => Json::array(cells.map(p => inward.json(p, 1.0)))
        None => Json::array(cells)
      }
      if typed(given, "tools") == "remove" {
        fields["remove_tools"] = true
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
          let plane = plane_choice(s, typed(given, "plane"))
          fields["neutral"] = plane
          fields["pull"] = match typed(given, "plane") {
            "YZ" => [1, 0, 0]
            "XZ" => [0, 1, 0]
            "XY" => [0, 0, 1]
            _ =>
              match constructed(s, Some({ "construct": id_in(plane) })) {
                Some((_, Plane(own))) => point(tidy(own.normal()))
                _ => raise Unfit("That plane is not there any more.")
              }
          }
        }
      }
      inputs = if kind == "delete_face" { 0 } else { 1 }
    }
    "fillet" | "chamfer" => {
      let (points, names) = picked_edges(s, asked, several=true)
      fields["edges"] = points
      fields["edge_names"] = names
      if one_body(s, asked.get("edges")) is Some(name) {
        fields["body"] = Json::string(name)
      }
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
    "mirror" | "pattern" if typed(given, "what") == "steps" =>
      inputs = body_step(s, kind, given, [], [], fields)
    "move" | "mirror" | "pattern" | "scale" | "remove" | "combine" | "split" => {
      let picked = picked_bodies(s, asked)
      inputs = body_step(s, kind, given, picked, picked_shown(s, asked), fields)
    }
    "wedge"
    | "parting_draft"
    | "solid_sweep"
    | "surface_midsurface"
    | "sheet_jog"
    | "frame_joint_plate" =>
      if shaping_fields(s, kind, given, asked, fields) is Some((asked, made)) {
        inputs = asked
        bodies = made
      }
    _ =>
      match surface_fields(s, kind, given, fields) {
        Some((asked, made)) => {
          inputs = asked
          bodies = made
        }
        None =>
          match fitting_fields(s, kind, given, asked, fields) {
            Some((as_kind, asked, made)) => {
              saved = as_kind
              inputs = asked
              bodies = made
            }
            None => {
              guard frame_fields(s, kind, given, fields) else {
                raise Unfit("There is no tool \{kind}.")
              }
              inputs = inputs_in(kind, fields)
            }
          }
      }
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
  { kind: saved, title, fields, inputs, bodies, }
}

///|
/// A radius as the dialogs of SolidCraft keep it: half of the diameter as typed.
fn radius_of(
  s : Session,
  given : Map[String, Json],
  radius : String,
  diameter : String,
) -> Json {
  let typed_ = typed(given, diameter)
  if typed_ == "" {
    return Json::string(typed(given, radius))
  }
  let text = in_units(s, @expr.without_formula_marker(typed_)).trim()
  let text = if @expr.is_bare_number(text.to_owned()) {
    "\{text} \{s.units()}"
  } else {
    text.to_owned()
  }
  Json::string("(\{text}) / 2")
}

///|
/// Nothing typed, or nought, bare or in the design's unit.
fn no_length(s : Session, text : String) -> Bool {
  let text = text.trim().to_owned()
  text is ("" | "0") || text == "0 \{s.units()}"
}

///|
fn sheet_rule(s : Session, given : Map[String, Json]) -> String raise Unfit {
  let thickness = in_units(s, typed(given, "thickness"))
  s.model.design.sheet_rule(thickness, in_units(s, typed(given, "bend_radius"))) catch {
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
    .to_array() +
    space_paths(drawn),
  )
}

///|
/// The curves of the sketch that leave its plane, without lone points.
fn space_paths(drawn : @sketch.Sketch) -> Array[Json] raise Unfit {
  let all = drawn.drawn_wires() catch { e => raise Unfit(reason(e)) }
  all.filter_map(w => {
    if w.2.length() > 1 {
      Some(Json::string(w.0))
    } else {
      None
    }
  })
}

///|
/// The plane of a sketch, and its regions: those that hold the points, or all.
fn hinge_area(
  s : Session,
  sketch : @design.SavedSketch,
  points : ArrayView[Json],
) -> (@values.Plane, Array[@values.Region2]) raise Unfit {
  guard s.model.features().iter().find_first(f => f.id == sketch.id)
    is Some({ outcome: Sketch(plane~, ..), .. }) else {
    raise Unfit("The sketch is not built.")
  }
  let index = s.model.design.sketches.search_by(k => k.id == sketch.id)
  let drawn = s.model.design.sketch(index.unwrap_or(0)).sketch catch {
      e => raise Unfit(reason(e))
    }
  let profiles = @regions.find_profiles(drawn)
  let area = if points.is_empty() {
    profiles.map(p => p.region)
  } else {
    let area = []
    for p in points {
      guard p is Array([Number(x, ..), Number(y, ..)]) &&
        @regions.profile_at_point(profiles, { x, y, }) is Some(i) else {
        raise Unfit("A picked region is no longer there. Pick it again.")
      }
      area.push(profiles[i].region)
    }
    area
  }
  if area.is_empty() {
    raise Unfit("The sketch has no closed region.")
  }
  (plane, area)
}

///|
/// The one body under an area of a sketch: the only one whose box, seen along the sketch's
/// normal, holds every region, or the only one of those with a flat face in the sketch's plane.
fn plate_under(
  s : Session,
  plane : @values.Plane,
  area : Array[@values.Region2],
) -> String raise Unfit {
  let points = area.map(r => @profile.Region2Geom::interior_point(r))
  let under = []
  let flush = []
  // The bodies of the active component come first: others count when it has none.
  let own = !own_bodies(s).is_empty()
  for b in s.shown {
    guard (!own || b.component == s.active.component) &&
      b.brep is Some(brep) &&
      (Some(@tess.tessellate(brep, quality)) catch { _ => None }) is Some(mesh) &&
      @geom.points_bounds(mesh.positions) is Some((least, most)) else {
      continue
    }
    let seen = @geom.Aabb2::from_iter(
      Array::makei(8, k => {
        let corner : @values.Vec3 = {
          x: if (k & 1) == 0 {
            least.x
          } else {
            most.x
          },
          y: if (k & 2) == 0 {
            least.y
          } else {
            most.y
          },
          z: if (k & 4) == 0 {
            least.z
          } else {
            most.z
          },
        }
        @geom.PlaneGeom::to_local(plane, corner)
      }).iter(),
    )
    if points.any(p => {
        p.x < seen.min.x - 1.0e-6 ||
        p.x > seen.max.x + 1.0e-6 ||
        p.y < seen.min.y - 1.0e-6 ||
        p.y > seen.max.y + 1.0e-6
      }) {
      continue
    }
    under.push(b.name)
    let level = (k : Int32) => {
      @geom.PlaneGeom::height(plane, mesh.positions[k]).abs() < 1.0e-6
    }
    if mesh.triangles.any(t => level(t.0) && level(t.1) && level(t.2)) {
      flush.push(b.name)
    }
  }
  if under is [one] {
    return one
  }
  match flush {
    [one] => one
    [] =>
      raise Unfit(
        "No plate has a flat face in the sketch's plane under the area. Draw the area on the plate's face, or choose the plate.",
      )
    several =>
      raise Unfit(
        "The area lies over \{several.join(" and ")}. Choose the plate.",
      )
  }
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
fn cross(a : @values.Vec3, b : @values.Vec3) -> @values.Vec3 {
  {
    x: a.y * b.z - a.z * b.y,
    y: a.z * b.x - a.x * b.z,
    z: a.x * b.y - a.y * b.x,
  }
}

///|
fn vec(value : Json?) -> @values.Vec3? {
  guard value is Some(Array([Number(x, ..), Number(y, ..), Number(z, ..)])) else {
    return None
  }
  Some({ x, y, z, })
}

///|
/// The places a tool was clicked at, in order: each a `face`, an `edge` or a `corner` of a body.
fn picked_spots(asked : Map[String, Json]) -> Array[Json] {
  match asked.get("spots") {
    Some(Array(spots)) => spots
    _ => []
  }
}

///|
/// The corner of a body nearest the one clicked, exactly.
fn corner_at(brep : @brep.Brep, spot : Json) -> @values.Vec3 raise Unfit {
  guard spot is Object({ "corner": at, .. }) && vec(Some(at)) is Some(at) else {
    raise Unfit("Click a corner.")
  }
  let mut best : (Double, @values.Vec3)? = None
  for v in brep.vertices {
    let away = v.point - at
    let far = dot(away, away)
    if best is None || (best is Some((least, _)) && far < least) {
      best = Some((far, v.point))
    }
  }
  guard best is Some((_, corner)) else {
    raise Unfit("The picked corner is not there any more.")
  }
  corner
}

///|
/// The plane of a flat face as a step stores it, its origin at the point picked.
fn facing_plane(at : @values.Vec3, normal : @values.Vec3) -> Json raise Unfit {
  guard @geom.plane_from_normal(at, normal) is Some(plane) else {
    raise Unfit("Pick a flat face.")
  }
  {
    "type": "custom",
    "plane": {
      "origin": point(plane.origin),
      "x_dir": point(plane.x),
      "y_dir": point(plane.y),
    },
  }
}

///|
/// The middle of a flat face: the centre of gravity of its area.
fn middle_of(
  brep : @brep.Brep,
  face : Int32,
  at : @values.Vec3,
) -> @values.Vec3 {
  let mesh = @tess.tessellate(brep, quality) catch { _ => return at }
  let mut area = 0.0
  let mut sum : @values.Vec3 = { x: 0, y: 0, z: 0, }
  for i, corners in mesh.triangles {
    if mesh.face_of_triangle[i] == face {
      let a = mesh.positions[corners.0]
      let b = mesh.positions[corners.1]
      let c = mesh.positions[corners.2]
      let n = cross(b - a, c - a)
      let size = dot(n, n).sqrt()
      area += size
      sum = sum + (a + b + c).scale(size / 3.0)
    }
  }
  if area > 0 {
    sum.scale(1.0 / area)
  } else {
    at
  }
}

///|
/// A round pick of an Align: the centre of a circle and the way its rim faces out of the body,
/// and whether it was the wall that was picked. A flat end is round when all its edges are
/// circles about one centre.
fn round_spot(
  s : Session,
  spot : Json,
) -> (@values.Vec3, @values.Vec3, Bool)? raise Unfit {
  let (_, brep) = body_of(s, Some(spot))
  let circle = (edge : @brep.Edge) => {
    match edge.curve {
      Circle(frame~, ..) => Some(frame.origin)
      _ => None
    }
  }
  let rim = (edge : @brep.Edge, wall : Bool) => {
    guard circle(edge) is Some(centre) else { return None }
    // Out of the body is the way of the flat face at the rim.
    for used in edge.uses {
      if brep.faces.get(used.face) is Some({ surface: Plane(..), .. }) ||
        brep.faces.get(used.face) is Some({ surface: PlaneThrough(..), .. }) {
        let flat : Json = {
          "body": match spot {
            Object({ "body": key, .. }) => key
            _ => Json::null()
          },
          "face": Json::number(used.face.to_double()),
          "point": point(centre),
        }
        let (_, normal, _) = picked_face(s, { "face": flat })
        return Some((centre, normal, wall))
      }
    }
    raise Unfit(
      "That circle lies between two round faces: click one at a flat end.",
    )
  }
  if spot is Object({ "edge": Number(index, ..), .. }) {
    guard brep.edges.get(index.to_int()) is Some(edge) else { return None }
    return rim(edge, false)
  }
  guard spot is Object({ "face": Number(index, ..), "point": at, .. }) &&
    vec(Some(at)) is Some(at) &&
    brep.faces.get(index.to_int()) is Some(face) else {
    return None
  }
  let edges = brep.edges
    .iter()
    .filter(edge => edge.uses.iter().any(u => u.face == index.to_int()))
    .to_array()
  match face.surface {
    Cylinder(frame~, ..) => {
      // The rim nearest the click, along the axis.
      let axis = cross(frame.x_axis, frame.y_axis)
      let mut best : (Double, @brep.Edge)? = None
      for edge in edges {
        if circle(edge) is Some(centre) {
          let far = dot(centre - at, axis).abs()
          if best is None || (best is Some((least, _)) && far < least) {
            best = Some((far, edge))
          }
        }
      }
      guard best is Some((_, edge)) else { return None }
      rim(edge, true)
    }
    Plane(..) | PlaneThrough(..) => {
      let centres = edges.filter_map(circle)
      guard centres is [first, ..] &&
        centres.length() == edges.length() &&
        centres.all(c => dot(c - first, c - first) < 1.0e-10) else {
        return None
      }
      rim(edges[0], false)
    }
    _ => None
  }
}

///|
/// The fields of an Align from its two picks, as SolidCraft's `solid.align` saves them, and how
/// many inputs it has.
fn align_step(
  s : Session,
  given : Map[String, Json],
  asked : Map[String, Json],
  fields : Map[String, Json],
) -> Int32 raise Unfit {
  let spots = picked_spots(asked)
  let ground = typed(given, "onto")
  guard spots is [start, .. rest] else {
    raise Unfit("Click the place on the body that moves.")
  }
  let (moved, brep) = body_of(s, Some(start))
  fields["bodies"] = [Json::string(moved.name)]
  // A place: its point, and the way it faces when it faces one.
  let place = (spot : Json, brep : @brep.Brep) => {
    match spot {
      Object({ "corner": _, .. }) => (corner_at(brep, spot), None)
      Object({ "edge": Number(index, ..), .. }) => {
        guard brep.edges.get(index.to_int()) is Some(edge) else {
          raise Unfit("The picked edge is not there any more.")
        }
        guard edge.curve is Line(..) else {
          raise Unfit(
            "Click a straight edge, a round one, a corner or a flat face.",
          )
        }
        let (from, to) = edge.vertices
        ((brep.vertices[from].point + brep.vertices[to].point).scale(0.5), None)
      }
      Object({ "face": Number(index, ..), .. }) => {
        let (at, normal, _) = picked_face(s, { "face": spot })
        (middle_of(brep, index.to_int(), at), Some(normal))
      }
      _ => raise Unfit("Click a face, an edge or a corner.")
    }
  }
  let is_round = (spot : Json) => {
    match spot {
      Object({ "corner": _, .. }) => None
      _ => round_spot(s, spot)
    }
  }
  let first = is_round(start)
  let mut plane : Json? = None
  let mut to : @values.Vec3 = { x: 0, y: 0, z: 0, }
  let mut to_way : @values.Vec3? = None
  let mut second = None
  if ground is ("XY" | "XZ" | "YZ") {
    plane = Some({ "type": "origin", "name": Json::string(ground) })
  } else {
    guard rest is [onto, ..] else {
      raise Unfit("Click the place on another body to bring it to.")
    }
    let (still, still_brep) = body_of(s, Some(onto))
    guard still.key != moved.key else {
      raise Unfit(
        "Both places are on \{moved.name}. Click the second one on another body.",
      )
    }
    second = is_round(onto)
    let flat = onto is Object({ "face": Number(index, ..), .. }) &&
      still_brep.faces.get(index.to_int())
      is Some({ surface: Plane(..) | PlaneThrough(..), .. })
    match second {
      Some((centre, way, _)) if first is Some(_) || !flat => {
        to = centre
        to_way = Some(way)
      }
      _ =>
        if flat {
          let (at, normal, _) = picked_face(s, { "face": onto })
          to = at
          plane = Some(facing_plane(at, normal))
        } else {
          let (at, _) = place(onto, still_brep)
          to = at
        }
    }
  }
  let (from, from_way) = match first {
    Some((centre, way, _)) => (centre, Some(way))
    None => place(start, brep)
  }
  fields["from"] = point(from)
  fields["to"] = point(to)
  // A place that faces no way takes the opposite of the other's, so the body keeps its turn.
  let other = (own : @values.Vec3?, way : @values.Vec3?) => {
    match (own, way) {
      (None, Some(way)) => Some(way.scale(-1.0))
      _ => own
    }
  }
  if other(from_way, to_way) is Some(way) {
    fields["from_normal"] = point(tidy(way))
  }
  match plane {
    Some(plane) => fields["to_plane"] = plane
    None =>
      if other(to_way, from_way) is Some(way) {
        fields["to_normal"] = point(tidy(way))
      }
  }
  if (first, second) is (Some((_, _, a)), Some((_, _, b))) && (a || b) {
    fields["coaxial"] = true
  }
  let faces_a_way = from_way is Some(_) || to_way is Some(_) || plane is Some(_)
  if typed(given, "way") == "same" && faces_a_way {
    fields["flip"] = true
  }
  let turn = typed(given, "angle")
  if turn is ("" | "0" | "0 deg") {
    return 0
  }
  guard to_way is Some(_) || plane is Some(_) else {
    raise Unfit(
      "A turn needs a flat face, a round edge or a plane as the second place.",
    )
  }
  fields["angle"] = Json::string(turn)
  1
}

///|
/// A direction without the noise of its last digits, nor the minus of a zero.
fn tidy(v : @values.Vec3) -> @values.Vec3 {
  let near = (x : Double) => {
    let whole = x.round()
    if (x - whole).abs() < 1.0e-12 {
      whole + 0.0
    } else {
      x
    }
  }
  { x: near(v.x), y: near(v.y), z: near(v.z), }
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
/// The points of the picked edges, and their names: those of the two faces that meet, numbered
/// where they meet in several edges.
fn picked_edges(
  s : Session,
  asked : Map[String, Json],
  several~ : Bool = false,
) -> (Json, Json) raise Unfit {
  guard asked.get("edges") is Some(Array([first, ..] as picked)) else {
    raise Unfit("Pick an edge.")
  }
  let points = []
  let names = []
  let known : Map[String, Array[String]] = Map([])
  let (first, _) = body_of(s, Some(first))
  for one in picked {
    let (b, brep) = body_of(s, Some(one))
    guard several || b.key == first.key else {
      raise Unfit("Pick edges of one body.")
    }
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
    let own = match known.get(b.key) {
      Some(own) => own
      None => {
        let own = b.edge_names()
        known[b.key] = own
        own
      }
    }
    names.push(Json::string(own.get(index.to_int()).unwrap_or("")))
  }
  (Json::array(points), Json::array(names))
}

///|
/// The body all the picked edges are on.
fn one_body(s : Session, picked : Json?) -> String? raise Unfit {
  let mut name : String? = None
  for one in list_of(picked) {
    let (b, _) = body_of(s, Some(one))
    if name is Some(other) && other != b.name {
      return None
    }
    name = Some(b.name)
  }
  name
}

///|
/// The names of the picked bodies, in the order they were picked.
fn picked_bodies(
  s : Session,
  asked : Map[String, Json],
) -> Array[String] raise Unfit {
  picked_shown(s, asked).map(b => b.name)
}

///|
fn picked_shown(
  s : Session,
  asked : Map[String, Json],
) -> Array[@build.Shown] raise Unfit {
  guard asked.get("bodies") is Some(Array([_, ..] as keys)) else {
    raise Unfit("Pick a body.")
  }
  keys.map(key => {
    match s.shown.iter().find_first(b => Json::string(b.key) == key) {
      Some(b) => b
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
/// The steps of the history a mirror or pattern repeats, when it is not for bodies.
fn steps_given(s : Session, given : Map[String, Json]) -> Json raise Unfit {
  if typed(given, "what") != "steps" {
    return []
  }
  guard given.get("steps") is Some(Array([_, ..] as ids)) else {
    raise Unfit("Tick the steps to repeat.")
  }
  let known = s.model.features()
  Json::array(
    ids.map(id => {
      let id = text_of(Some(id))
      guard known.iter().find_first(f => f.id.to_string() == id) is Some(step) else {
        raise Unfit("A step to repeat is not there any more.")
      }
      Json::number(step.id.to_double())
    }),
  )
}

///|
/// The fields of a step on whole bodies, and how many inputs it has.
fn body_step(
  s : Session,
  kind : String,
  given : Map[String, Json],
  picked : Array[String],
  bodies : Array[@build.Shown],
  fields : Map[String, Json],
) -> Int32 raise Unfit {
  let frames = bodies.map(b => b.place)
  let text = name => Json::string(typed(given, name))
  let axis = name => {
    match typed(given, name) {
      "X" => Json::array([1, 0, 0])
      "Y" => Json::array([0, 1, 0])
      _ => Json::array([0, 0, 1])
    }
  }
  if kind == "combine" {
    guard bodies is [target, _, ..] else {
      raise Unfit("Pick the body to keep, then those to combine with it.")
    }
    let shared = (b : @build.Shown) => {
      b.component != 0 &&
      s.shown
      .iter()
      .filter(o => o.component == b.component && o.name == b.name)
      .count() >
      1
    }
    for i, b in bodies {
      let stays = i > 0 &&
        (
          typed(given, "keep") == "yes" ||
          b.component == target.component ||
          (typed(given, "operation") != "join" && b.title != b.name)
        )
      if shared(b) && !stays {
        raise Unfit(
          "\{b.title} is one of several places of the same part. SolidCraft makes that place a part of its own first, which can't be done here yet.",
        )
      }
    }
    // A further place of a body is called as the page lists it: `Drill (Hinge:2)`.
    fields["target"] = Json::string(target.title)
    fields["tools"] = Json::array(
      bodies[1:].iter().map(b => Json::string(b.title)).to_array(),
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
    match typed(given, "along") {
      "face" => {
        let (tool, at, name) = pick_on(
          s,
          given.get("tool"),
          "the face to split along",
        )
        fields["plane"] = { "type": "origin", "name": "XY" }
        fields["tool"] = { "body": Json::string(tool.name), "point": at }
        fields["face_names"] = Json::array([name])
        return 0
      }
      "line" => {
        let along = sketch_in(s, typed(given, "path_sketch"))
        let (line, _, _) = bend_line(s, along)
        fields["plane"] = { "type": "origin", "name": "XY" }
        fields["sketch"] = Json::number(along.id.to_double())
        fields["line"] = Json::string(line)
        fields["whole_curves"] = true
        return 0
      }
      _ => ()
    }
    let plane : Json = plane_choice(s, typed(given, "plane"))
    let offset = typed(given, "offset").trim().to_owned()
    fields["plane"] = if no_length(s, offset) {
      plane
    } else {
      { "type": "offset", "base": plane, "distance": Json::string(offset) }
    }
    return if no_length(s, offset) { 0 } else { 1 }
  }
  if !picked.is_empty() {
    fields["bodies"] = Json::array(picked.map(n => Json::string(n)))
  }
  match kind {
    "remove" => 0
    "scale" => {
      fields["factor"] = text("factor")
      fields["origin"] = [0, 0, 0]
      if typed(given, "about") == "centre" {
        fields["about"] = { "type": "centre" }
      }
      1
    }
    "mirror" => {
      fields["features"] = steps_given(s, given)
      fields["plane"] = plane_choice(s, typed(given, "plane"))
      if !picked.is_empty() {
        fields["body_names"] = copy_names(s, picked)
      }
      0
    }
    "move" => {
      fields["translate"] = given.get("by").unwrap_or(["0", "0", "0"])
      fields["rotate_axis"] = axis("axis")
      fields["angle"] = text("angle")
      if typed(given, "copy") == "yes" {
        fields["copy"] = true
        fields["copy_frames"] = Json::array(
          frames.map(m => {
            Json::array(
              m.columns.map(c => Json::array(c.map(x => Json::number(x)))),
            )
          }),
        )
        fields["body_names"] = copy_names(s, picked)
      }
      4
    }
    _ => {
      fields["features"] = steps_given(s, given)
      fields["blend_copies_together"] = true
      if typed(given, "shape") == "path" {
        let along = sketch_in(s, typed(given, "path_sketch"))
        let pattern : Map[String, Json] = {
          "type": "path",
          "path_sketch": Json::number(along.id.to_double()),
          "path": path_in(s, along),
          "count": text("count"),
          "spacing": text("spacing"),
        }
        if typed(given, "over") == "whole" {
          pattern["extent"] = true
        }
        if typed(given, "way") == "other" {
          pattern["flip"] = true
        }
        if typed(given, "turning") == "path" {
          pattern["orient"] = true
        }
        pattern["follow_frame"] = true
        pattern["from_seed"] = true
        fields["pattern"] = Json::object(pattern)
        return 2
      }
      if typed(given, "shape") == "circular" {
        return round_pattern(s, given, fields)
      }
      row_pattern(s, given, fields)
    }
  }
}
