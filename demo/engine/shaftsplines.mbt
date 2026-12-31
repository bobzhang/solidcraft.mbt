// The Shaft Spline: teeth on a shaft and in the hub that slides on it, new ones or cut into bodies there are.

///|
/// Its picks: the name in the tool, in files, and what to pick.
let spline_picks : Array[(String, String, String)] = [
  ("spline_shaft", "shaft", "the round outside of the shaft"),
  ("spline_shaft_start", "shaft_start", "the face the shaft's teeth start from"),
  ("spline_bore", "bore", "the round inside of the bore"),
  ("spline_bore_start", "bore_start", "the face the hub's teeth start from"),
]

///|
/// Its numbers, in the order files have them.
let spline_numbers : Array[String] = [
  "teeth", "length", "module", "pressure_angle", "addendum", "dedendum", "root_fillet",
  "profile_shift", "thinning", "hub_addendum", "tip_clearance", "form_clearance",
  "major_diameter", "minor_diameter", "tooth_width", "flank_angle", "root_round",
  "tip_size", "major_clearance", "minor_clearance", "hub_tip_round", "side_clearance",
  "hub_root_round", "hub_diameter", "master_angle", "cutter_diameter", "end_chamfer",
  "entry_chamfer", "end_chamfer_distance2", "end_chamfer_angle", "entry_chamfer_distance2",
  "entry_chamfer_angle",
]

///|
/// Fills in the fields of a Shaft Spline; how many numbers it has, and how many new bodies.
fn spline_fields(
  s : Session,
  given : Map[String, Json],
  fields : Map[String, Json],
) -> (Int32, Int32) raise Unfit {
  let names = []
  for at in [0, 2] {
    let (asked, own, what) = spline_picks[at]
    guard given.get(asked) is Some(Object(_) as picked) else { continue }
    let (_, point, name) = pick_on(s, Some(picked), what)
    guard point is Array([Number(x, ..), Number(y, ..), Number(z, ..)]) &&
      s.model.spline_pick(@values.vec3(x, y, z), bore=at == 2) is Some(found) else {
      raise Unfit("Pick \{what}: that face is not one.")
    }
    fields[own] = point
    names.push(name)
    let (asked, own, what) = spline_picks[at + 1]
    match given.get(asked) {
      Some(Object(_) as picked) => {
        let (_, point, name) = pick_on(s, Some(picked), what)
        fields[own] = point
        names.push(name)
      }
      _ =>
        // The end that is nearer to the click.
        if found.start is Some(p) {
          fields[own] = Json::array([p.x, p.y, p.z].map(v => Json::number(v)))
          names.push(Json::string(s.model.names_at([p])[0]))
        }
    }
  }
  if !names.is_empty() {
    fields["face_names"] = Json::array(names)
  }
  let form = typed(given, "form")
  let make = if names.is_empty() { typed(given, "make") } else { "shaft" }
  fields["form"] = Json::string(form)
  fields["make"] = Json::string(make)
  let corner = typed(given, "tip_corner")
  fields["tip_corner"] = Json::string(
    if corner == "" {
      "plain"
    } else {
      corner
    },
  )
  let master = typed(given, "master")
  fields["master"] = Json::string(if master == "" { "none" } else { master })
  let mut inputs = 0
  for name in spline_numbers {
    let value = typed(given, name)
    if value == "" ||
      (name is ("end_chamfer" | "entry_chamfer") && no_length(s, value)) {
      continue
    }
    fields[name] = Json::string(value)
    inputs += 1
  }
  // The second size of a chamfer goes with its first.
  for name in ["end_chamfer", "entry_chamfer"] {
    if !fields.contains(name) {
      for more in ["_distance2", "_angle"] {
        if fields.contains(name + more) {
          fields.remove(name + more)
          inputs -= 1
        }
      }
    }
  }
  if !names.is_empty() {
    return (inputs, 0)
  }
  let bodies = match make {
    "shaft" => ["Spline Shaft"]
    "hub" => ["Spline Hub"]
    _ => ["Spline Shaft", "Spline Hub"]
  }
  fields["body_names"] = Json::array(
    s.model.free_body_names(bodies).map(n => Json::string(n)),
  )
  (inputs, bodies.length())
}

///|
/// The tool as it would have been filled in to make a Shaft Spline.
fn spline_form(s : Session, fields : Map[String, Json], form : Form) -> Unit {
  let names = list_of(fields.get("face_names"))
  let mut at = 0
  for pick in spline_picks {
    let (asked, own, _) = pick
    guard fields.get(own) is Some(point) else { continue }
    match face_again(s, "", Some(point), text_of(names.get(at)), flat=false) {
      Some(found) => form.values[asked] = found
      None => {
        form.values[asked] = Json::null()
        form.lost.push(asked)
      }
    }
    at += 1
  }
  for name in ["form", "make", "tip_corner", "master"] {
    form.values[name] = Json::string(text_of(fields.get(name)))
  }
  for name in spline_numbers {
    if fields.contains(name) {
      form.values[name] = Json::string(text_of(fields.get(name)))
    }
  }
  let size = if text_of(fields.get("form")) == "involute" {
    "module"
  } else {
    "major_diameter"
  }
  form.values["fit"] = if fields.contains(size) { "no" } else { "yes" }
  for name in ["end_chamfer", "entry_chamfer"] {
    form.values[name + "_type"] = if fields.contains(name + "_distance2") {
      "two"
    } else if fields.contains(name + "_angle") {
      "angle"
    } else {
      "equal"
    }
  }
}

///|
/// The teeth the tool's numbers `text` make, `{error}` when they make none: the sizes in mm, how much
/// the hub can turn on the shaft, in how many places it goes on, and whether the teeth are cut free.
#export_name("spline_teeth")
pub fn spline_teeth(text : String) -> String {
  let out : Map[String, Json] = Map([])
  try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    guard @json.parse(text) is Object(given) else {
      raise Unfit("Nothing was asked.")
    }
    let asked : Map[String, Json] = Map([])
    for
      own in [("form", "type"), ("make", "make"), ("tip_corner", "tip_corner")] {
      if typed(given, own.0) != "" {
        asked[own.1] = Json::string(typed(given, own.0))
      }
    }
    if typed(given, "master") is ("tooth_out" | "wide_tooth" as master) {
      asked["master_spline"] = Json::string(master)
    }
    for name in spline_numbers {
      let value = typed(given, name)
      // Chamfers and the cutter don't change the teeth.
      if value == "" ||
        name == "cutter_diameter" ||
        name.has_prefix("end_") ||
        name.has_prefix("entry_") {
        continue
      }
      asked[name] = Json::number(
        if name.has_suffix("_angle") {
          value_as(s, value, Angle) * 180.0 / @math.PI
        } else if name
          is ("teeth"
          | "addendum"
          | "dedendum"
          | "root_fillet"
          | "profile_shift"
          | "hub_addendum") {
          value_as(s, value, Unitless)
        } else {
          value_as(s, value, Length)
        },
      )
    }
    let made = @gears.spline_preview(asked).made
    let put = (name : String, value : Double?) => out[name] = number(value)
    put("major", Some(made.shaft_major_diameter))
    put("minor", Some(made.shaft_minor_diameter))
    put("hub_major", Some(made.hub_major_diameter))
    put("hub_minor", Some(made.hub_minor_diameter))
    put("pitch", made.pitch_diameter)
    put("play", Some(made.turning_play))
    put("positions", Some(made.positions.to_double()))
    out["undercut"] = Json::boolean(made.undercut == Some(true))
  } catch {
    e => return Json::object({ "error": Json::string(reason(e)) }).stringify()
  }
  Json::object(out).stringify()
}

///|
/// The radius in mm of the shaft or, with `bore`, of the bore a face picked is of; words when it is not one.
/// `picked` is as in `add`.
#export_name("spline_radius")
pub fn spline_radius(picked : String, bore : Bool) -> String {
  try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    let (_, point, _) = pick_on(s, Some(@json.parse(picked)), "a round face")
    guard point is Array([Number(x, ..), Number(y, ..), Number(z, ..)]) &&
      s.model.spline_pick(@values.vec3(x, y, z), bore~) is Some(found) else {
      raise Unfit(
        if bore {
          "That is not the round inside of a bore."
        } else {
          "That is not the round outside of a shaft."
        },
      )
    }
    Json::object({ "radius": number(Some(found.radius)) }).stringify()
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) }).stringify()
  }
}
