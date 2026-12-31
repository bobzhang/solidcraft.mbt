// A splined shaft, or the hub that goes on it: cut into a picked face, or made new. Ported from
// `crates/engine/src/cmd/shaft_spline.rs`.

///|
/// A Shaft Spline step that was added or changed.
#derive(Eq, Debug)
pub struct Spline {
  feature : UInt64
  name : String
  /// The bodies the step made or changed.
  bodies : Array[String]
  /// What the original warns of.
  warning : String?
  /// The diameters, clearances and positions, None where the picked shaft wasn't found.
  plan : @shaftspline.Plan?
}

///|
let involute_keys : Array[String] = [
  "module", "pressure_angle", "addendum", "dedendum", "root_fillet", "profile_shift",
  "thinning", "hub_addendum", "tip_clearance", "form_clearance",
]

///|
let straight_keys : Array[String] = [
  "major_diameter", "minor_diameter", "tooth_width", "flank_angle", "root_round",
  "tip_corner", "tip_size", "major_clearance", "minor_clearance", "hub_tip_round",
]

///|
fn kind_of_key(key : String) -> String {
  match key {
    "tooth_width" => "straight-sided teeth"
    "flank_angle" => "serrations"
    k if involute_keys.contains(k) => "involute teeth"
    _ => "straight-sided teeth and serrations"
  }
}

///|
fn given(asked : Map[String, Json], key : String) -> Bool {
  !(asked.get(key) is (None | Some(Null)))
}

///|
/// One of a few words, None where it is left out.
fn word(
  asked : Map[String, Json],
  key : String,
  words : Array[String],
  said : String,
) -> String? raise @timeline.Refused {
  match asked.get(key) {
    None | Some(Null) => None
    Some(String(word)) if words.contains(word) => Some(word)
    _ => refuse("`\{key}` must be \{said}")
  }
}

///|
/// The values of a request: each worked out, and its expression kept for the step.
priv struct Reader {
  asked : Map[String, Json]
  /// The parameters' values, and the unit of a bare length where it isn't the millimetre.
  parameters : Map[String, @expr.Value]
  unit : String?
  kept : Map[String, String]
}

///|
fn Reader::new(
  design : @design.Design?,
  asked : Map[String, Json],
) -> Reader raise {
  let parameters : Map[String, @expr.Value] = Map([])
  let mut unit = None
  if design is Some(design) {
    let units = design.units().trim().to_owned()
    if units != "mm" {
      unit = Some(units)
    }
    for p in design.parameters() {
      guard p.value is Some(value) else { continue }
      parameters[p.name] = match @expr.Kind::from_unit(p.unit) {
        Unitless => @expr.Value::num(value)
        Angle => @expr.Value::angle(value)
        Length => @expr.Value::length(value)
        _ => continue
      }
    }
  }
  { asked, parameters, unit, kept: Map([]), }
}

///|
/// The expression at `key`; an angle comes in degrees.
fn Reader::read(
  self : Reader,
  key : String,
  kind : @expr.Kind,
) -> Double? raise @timeline.Refused {
  let text = match self.asked.get(key) {
    None | Some(Null) => return None
    Some(Number(x, ..)) if @values.is_finite(x) && x.abs() <= 1.0e9 => shown(x)
    Some(Number(x, ..)) if @values.is_finite(x) =>
      refuse("`\{key}` must be a number between -1e9 and 1e9")
    Some(String(text)) if @utf8.encode(text).length() > 4096 =>
      refuse("`\{key}` must be an expression of at most 4096 characters")
    Some(String(text)) if !text.trim().is_empty() => text.trim().to_owned()
    _ => refuse("`\{key}` must be a number or an expression")
  }
  let bare = @expr.is_bare_number(text)
  let text = match self.unit {
    Some(unit) if kind is Length && bare => "\{text} \{unit}"
    _ => text
  }
  let value = @expr.eval_with(text, name => {
    match self.parameters.get(name) {
      Some(value) => value
      None => raise @expr.ExprError("unknown parameter `\{name}`")
    }
  }).to_kind(if kind is Angle && bare { Unitless } else { kind }) catch {
    e => refuse("\{key}: \{e.message()}")
  }
  self.kept[key] = text
  Some(if kind is Angle && !bare { degrees(value) } else { value })
}

///|
/// What a request asks for.
priv struct AskedSpline {
  kind : String
  make : String
  corner : String
  master : String
  numbers : @shaftspline.Numbers
}

///|
let shaft_chamfer = "of the chamfer on the ends of the shaft's teeth: give it only when a shaft is cut or made"

///|
let hub_chamfer = "of the chamfer where the teeth run out of the hub's bore: give it only when a hub is cut or made"

///|
/// The numbers of a request, checked as far as it can be without the design.
fn asked_spline(
  r : Reader,
  shaft : Bool,
  bore : Bool,
) -> AskedSpline raise @timeline.Refused {
  let asked = r.asked
  let has = key => given(asked, key)
  let types = "involute, straight or serration"
  guard word(asked, "type", ["involute", "straight", "serration"], types)
    is Some(kind) else {
    refuse("`type` is required: \{types}")
  }
  let teeth = match r.read("teeth", Unitless) {
    Some(t) if t >= 0.0 && t.floor() == t && t <= 4294967295.0 =>
      (if t > 1.0e9 { 1.0e9 } else { t }).to_int()
    _ => refuse("`teeth` must be a whole number")
  }
  guard r.read("length", Length) is Some(length) else {
    refuse("`length` is required (mm)")
  }
  let make = word(asked, "make", ["shaft", "hub", "both"], "shaft, hub or both").unwrap_or(
    "shaft",
  )
  let (others, own) = match kind {
    "involute" => (straight_keys, "involute teeth")
    "straight" => ([..involute_keys, "flank_angle"], "straight-sided teeth")
    _ => ([..involute_keys, "tooth_width"], "serrations")
  }
  if others.iter().find_first(has) is Some(key) {
    refuse("`\{key}` does not apply to \{own} (it is for \{kind_of_key(key)})")
  }
  let picked = shaft || bore
  let new_hub = !picked && make != "shaft"
  if !new_hub && has("hub_diameter") {
    refuse(
      if picked {
        "`hub_diameter` is the outside diameter of a new hub: leave it out when a shaft or bore face is picked"
      } else {
        "`hub_diameter` is the hub's outside diameter: give it only when `make` is hub or both"
      },
    )
  }
  let hub_diameter = r.read("hub_diameter", Length)
  if new_hub && hub_diameter is None {
    refuse(
      "`hub_diameter` is required to make the hub (mm, its outside diameter)",
    )
  }
  // A number for a part that is neither cut nor made would be ignored, so it is refused.
  let with_shaft = if picked { shaft } else { make != "hub" }
  let with_hub = if picked { bore } else { make != "shaft" }
  for
    line in [
      (
        shaft, "shaft_start", "is the face the teeth of a picked shaft start from: give it only with `shaft_face`",
      ),
      (
        bore, "bore_start", "is the face the teeth of a picked bore start from: give it only with `bore_face`",
      ),
      (
        shaft, "cutter_diameter", "is the cutter that ends the tooth spaces cut into a picked shaft: give it only with `shaft_face`",
      ),
      (
        with_shaft, "end_chamfer", "is the chamfer on the ends of the shaft's teeth: give it only when a shaft is cut or made",
      ),
      (
        with_hub, "entry_chamfer", "is the chamfer where the teeth run out of the hub's bore: give it only when a hub is cut or made",
      ),
      (
        with_shaft,
        "end_chamfer_distance2",
        "is the distance in from the major diameter \{shaft_chamfer}",
      ),
      (with_shaft, "end_chamfer_angle", "is the angle \{shaft_chamfer}"),
      (
        with_hub,
        "entry_chamfer_distance2",
        "is the distance out from the tops of the hub's teeth \{hub_chamfer}",
      ),
      (with_hub, "entry_chamfer_angle", "is the angle \{hub_chamfer}"),
    ] {
    if !line.0 && has(line.1) {
      refuse("`\{line.1}` \{line.2}")
    }
  }
  let master = word(
    asked,
    "master_spline",
    ["none", "tooth_out", "wide_tooth"],
    "none, tooth_out or wide_tooth",
  ).unwrap_or("none")
  if master == "none" && has("master_angle") {
    refuse(
      "`master_angle` is where the master spline sits: give it only with `master_spline` tooth_out or wide_tooth",
    )
  }
  let master_angle = if master == "none" {
    None
  } else {
    Some(r.read("master_angle", Angle).unwrap_or(0.0))
  }
  let corner = if kind == "involute" {
    "plain"
  } else {
    word(
      asked,
      "tip_corner",
      ["plain", "chamfered", "rounded"],
      "plain, chamfered or rounded",
    ).unwrap_or("plain")
  }
  let numbers : @shaftspline.Numbers = {
    kind: match kind {
      "involute" => Involute
      "straight" => Straight
      _ => Serration
    },
    // With a face picked nothing new is made.
    make: match make {
      _ if picked => Shaft
      "hub" => Hub
      "both" => Both
      _ => Shaft
    },
    teeth,
    length,
    modul: r.read("module", Length),
    pressure_angle: r.read("pressure_angle", Angle),
    addendum: r.read("addendum", Unitless),
    dedendum: r.read("dedendum", Unitless),
    root_fillet: r.read("root_fillet", Unitless),
    profile_shift: r.read("profile_shift", Unitless),
    thinning: r.read("thinning", Length),
    hub_addendum: r.read("hub_addendum", Unitless),
    tip_clearance: r.read("tip_clearance", Length),
    form_clearance: r.read("form_clearance", Length),
    major_diameter: r.read("major_diameter", Length),
    minor_diameter: r.read("minor_diameter", Length),
    tooth_width: r.read("tooth_width", Length),
    flank_angle: r.read("flank_angle", Angle),
    root_round: r.read("root_round", Length),
    tip_corner: match corner {
      "chamfered" => Chamfered
      "rounded" => Rounded
      _ => Plain
    },
    tip_size: r.read("tip_size", Length),
    major_clearance: r.read("major_clearance", Length),
    minor_clearance: r.read("minor_clearance", Length),
    hub_tip_round: r.read("hub_tip_round", Length),
    side_clearance: r.read("side_clearance", Length),
    hub_root_round: r.read("hub_root_round", Length),
    hub_diameter,
    master: match master {
      "tooth_out" => Some(ToothLeftOut)
      "wide_tooth" => Some(WideTooth)
      _ => None
    },
    master_angle,
    cutter_diameter: r.read("cutter_diameter", Length),
    end_chamfer: r.read("end_chamfer", Length),
    entry_chamfer: r.read("entry_chamfer", Length),
    end_chamfer_distance2: r.read("end_chamfer_distance2", Length),
    end_chamfer_angle: r.read("end_chamfer_angle", Angle),
    entry_chamfer_distance2: r.read("entry_chamfer_distance2", Length),
    entry_chamfer_angle: r.read("entry_chamfer_angle", Angle),
  }
  { kind, make, corner, master, numbers, }
}

///|
/// A point [x, y, z] that may be left out.
fn point_at(
  asked : Map[String, Json],
  key : String,
) -> @values.Vec3? raise @timeline.Refused {
  match asked.get(key) {
    None | Some(Null) => None
    Some(Array([Number(x, ..), Number(y, ..), Number(z, ..)])) if [x, y, z].all(c => {
          @values.is_finite(c) && c.abs() <= 1.0e9
        },
      ) => Some(@values.vec3(x, y, z))
    _ => refuse("`\{key}` must be a point [x, y, z]")
  }
}

///|
fn planned(
  n : @shaftspline.Numbers,
) -> @shaftspline.Plan raise @timeline.Refused {
  n.plan() catch {
    e => refuse(e.words())
  }
}

///|
/// The teeth a request describes, without a design: its numbers are numbers, and with a picked
/// shaft its size is given. For the drawing in a form.
pub fn spline_preview(
  asked : Map[String, Json],
) -> @shaftspline.Plan raise @timeline.Refused {
  let r = Reader::new(None, asked) catch { e => refuse(@timeline.said(e)) }
  for key, value in asked {
    if value is String(_) &&
      !["type", "make", "tip_corner", "master_spline", "name"].contains(key) &&
      !["shaft_face", "bore_face", "shaft_start", "bore_start"].contains(key) {
      refuse("`\{key}` must be a number")
    }
  }
  planned(
    asked_spline(r, given(asked, "shaft_face"), given(asked, "bore_face")).numbers,
  )
}

///|
/// The expressions a step has, in the order it saves them.
let spline_values : Array[String] = [
  "teeth", "length", "module", "pressure_angle", "addendum", "dedendum", "root_fillet",
  "profile_shift", "thinning", "hub_addendum", "tip_clearance", "form_clearance",
  "major_diameter", "minor_diameter", "tooth_width", "flank_angle", "root_round",
  "tip_size", "major_clearance", "minor_clearance", "hub_tip_round", "side_clearance",
  "hub_root_round", "hub_diameter", "master_angle", "cutter_diameter", "end_chamfer",
  "entry_chamfer", "end_chamfer_distance2", "end_chamfer_angle", "entry_chamfer_distance2",
  "entry_chamfer_angle",
]

///|
/// The step a request describes, for the bodies a model has now.
fn spline_step(
  model : @build.Model,
  component : UInt64,
  asked : Map[String, Json],
) -> (@design.NewFeature, @shaftspline.Plan?) raise {
  let shaft = point_at(asked, "shaft_face")
  let bore = point_at(asked, "bore_face")
  let shaft_start = point_at(asked, "shaft_start")
  let bore_start = point_at(asked, "bore_start")
  let r = Reader::new(Some(model.design), asked)
  let what = asked_spline(r, shaft is Some(_), bore is Some(_))
  let on_shaft = shaft.bind(p => model.spline_pick(p, bore=false))
  let on_bore = bore.bind(p => model.spline_pick(p, bore=true))
  // A size left out with a shaft picked is the shaft's own.
  let own_size = if what.kind == "involute" {
    what.numbers.modul is None
  } else {
    what.numbers.major_diameter is None
  }
  let plan = match (shaft, on_shaft) {
    (Some(_), Some(at)) => Some(planned(what.numbers.fit_to_shaft(at.radius)))
    // The step says what is wrong with the pick.
    (Some(_), None) if own_size => None
    _ => Some(planned(what.numbers))
  }
  guard r.kept.contains("side_clearance") else {
    refuse("`side_clearance` is required (mm)")
  }
  let shaft_start = match shaft_start {
    None => on_shaft.bind(at => at.start)
    start => start
  }
  let bore_start = match bore_start {
    None => on_bore.bind(at => at.start)
    start => start
  }
  let fields : Map[String, Json] = Map([])
  if component != 0 {
    fields["component"] = id_json(component)
  }
  let points = []
  for
    pick in [
      ("shaft", shaft),
      ("shaft_start", shaft_start),
      ("bore", bore),
      ("bore_start", bore_start),
    ] {
    if pick.1 is Some(p) {
      fields[pick.0] = Json::array([real(p.x), real(p.y), real(p.z)])
      points.push(p)
    }
  }
  if !points.is_empty() {
    fields["face_names"] = Json::array(
      model.names_at(points).map(n => Json::string(n)),
    )
  }
  fields["form"] = Json::string(what.kind)
  fields["make"] = Json::string(what.make)
  fields["tip_corner"] = Json::string(what.corner)
  fields["master"] = Json::string(what.master)
  let mut inputs = 0
  for key in spline_values {
    if r.kept.get(key) is Some(text) {
      fields[key] = Json::string(text)
      inputs += 1
    }
  }
  let bodies = if points.is_empty() {
    match what.make {
      "shaft" => ["Spline Shaft"]
      "hub" => ["Spline Hub"]
      _ => ["Spline Shaft", "Spline Hub"]
    }
  } else {
    []
  }
  (
    {
      kind: "shaft_spline",
      title: "Shaft Spline",
      fields,
      inputs,
      bodies: bodies.length(),
    },
    plan,
  )
}

///|
/// Add a Shaft Spline to the active component. `asked` has the names and values of
/// `shaft_spline.insert`: numbers or expressions, points [x, y, z] in the component's frame.
/// A design where it can't be built stays as it was.
pub fn insert_spline(
  model : @build.Model,
  active : @components.Active,
  asked : Map[String, Json],
) -> Spline raise @timeline.Refused {
  @timeline.changing(model, () => {
    let (step, plan) = spline_step(model, active.component, asked)
    if step.bodies > 0 {
      step.fields["body_names"] = Json::array(
        model.free_body_names(new_parts(step)).map(name => Json::string(name)),
      )
    }
    let id = model.design.add_feature(step)
    if asked.get("name") is Some(String(name)) && !name.trim().is_empty() {
      model.design.rename_feature(id, name.trim().to_owned())
    }
    spline_built(model, id, plan)
  })
}

///|
fn new_parts(step : @design.NewFeature) -> Array[String] {
  match step.fields.get("make") {
    Some(String("shaft")) => ["Spline Shaft"]
    Some(String("hub")) => ["Spline Hub"]
    _ => ["Spline Shaft", "Spline Hub"]
  }
}

///|
/// Give a Shaft Spline other values: `asked` has all of them, as for a new one. Its picks are
/// points of the bodies as they are before the step.
pub fn redefine_spline(
  model : @build.Model,
  feature : UInt64,
  asked : Map[String, Json],
) -> Spline raise @timeline.Refused {
  @timeline.changing(model, () => {
    let at = model.marker()
    guard model.features().iter().find_first(f => f.id == feature) is Some(own) else {
      refuse("no feature \{feature}")
    }
    model.set_marker(own.index)
    let made = Ok(spline_step(model, own.component, asked)) catch {
      e => Err(e)
    }
    model.set_marker(at)
    let (step, plan) = match made {
      Ok(made) => made
      Err(e) => raise e
    }
    model.design.redefine_feature(feature, step, give=[
      "face_names", "param_names",
    ])
    spline_built(model, feature, plan)
  })
}

///|
fn spline_built(
  model : @build.Model,
  id : UInt64,
  plan : @shaftspline.Plan?,
) -> Spline raise {
  let work : Work = { model, component: 0, made: [id], }
  work.finish()
  guard model.features().iter().find_first(f => f.id == id) is Some(own) else {
    refuse("no feature \{id}")
  }
  {
    feature: id,
    name: own.name,
    bodies: own.bodies.map(b => b.name),
    warning: if own.notes.is_empty() {
      None
    } else {
      Some(own.notes.join("; "))
    },
    plan,
  }
}
