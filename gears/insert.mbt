// A gear or a pulley put into a design as a component of its own, made of ordinary steps: sketches,
// extrusions, cylinders. Ported from `insert` and `build` of `crates/engine/src/cmd/gears.rs` and
// of `pulleys.rs` beside it.

///|
/// What a gear needs besides its teeth; lengths in mm.
#derive(Eq, Debug)
pub(all) struct Extent {
  width : Double
  /// The thickness of a ring outside the roots of its teeth.
  rim : Double
  /// The diameter of the axle hole, 0 for none.
  bore : Double
  /// How far the middle of the hole is from the gear's along +x.
  bore_offset : Double
  /// The angle of the teeth on the pitch circle in degrees, positive for a right-hand helix.
  helix : Double
  /// Two mirrored halves.
  double : Bool
}

///|
/// A gear put into a design, or changed.
#derive(Eq, Debug)
pub struct Gear {
  component : UInt64
  occurrence : UInt64
  name : String
  pitch_diameter : Double
  base_diameter : Double
  tip_diameter : Double
  root_diameter : Double
}

///|
/// A pulley put into a design.
#derive(Eq, Debug)
pub struct InsertedPulley {
  component : UInt64
  occurrence : UInt64
  name : String
  pitch_diameter : Double
  outside_diameter : Double
  /// Along the axis, with the flanges.
  width : Double
}

///|
/// How far the outline of a helical gear turns over `length` along its axis (degrees).
fn twist_over(teeth : Teeth, helix : Double, length : Double) -> Double {
  degrees(length * @det.tan(radians(helix)) / teeth.pitch_radius())
}

///|
/// The gear a request describes, with the names `gear.insert` has for its values.
pub fn gear_of(
  asked : Map[String, Json],
) -> (Teeth, Extent) raise @timeline.Refused {
  guard number(asked.get("module")) is Some(modul) else {
    refuse("`module` is required (a positive number of mm)")
  }
  guard whole(asked.get("teeth")) is Some(count) else {
    refuse("`teeth` is required (a whole number, 6 to 1000)")
  }
  let plain = Teeth::new(
    modul,
    count,
    optional(asked, "pressure_angle").unwrap_or(20.0),
  )
  let shift = optional(asked, "profile_shift").unwrap_or(0.0)
  let backlash = optional(asked, "backlash").unwrap_or(0.0)
  let clearance = optional(asked, "clearance").unwrap_or(0.25)
  let thicker = match asked.get("backlash_direction") {
    None | Some(Null) | Some(String("thinner")) => false
    Some(String("thicker")) => true
    _ => refuse("`backlash_direction` must be `thinner` or `thicker`")
  }
  let flank_points = match asked.get("flank_points") {
    None | Some(Null) => plain.flank_points
    given =>
      match whole(given) {
        Some(n) => n
        None => refuse("`flank_points` must be a whole number")
      }
  }
  let internal = flag(asked, "internal")
  let teeth = {
    ..plain,
    shift,
    backlash,
    clearance,
    thicker,
    flank_points,
    internal,
  }
  let width = optional(asked, "face_width").unwrap_or(modul * 10.0)
  if !(width > 0.0) {
    refuse("`face_width` must be above 0")
  }
  // 0 means none: a gear that isn't internal, or has no axle hole, saves it.
  let rim = optional(asked, "rim_thickness").filter(r => r != 0.0)
  let bore = optional(asked, "bore_diameter").unwrap_or(0.0)
  if internal && bore != 0.0 {
    refuse("`bore_diameter` is for external gears")
  }
  if !internal && rim is Some(_) {
    refuse("`rim_thickness` is for internal gears")
  }
  let rim = if internal { rim.unwrap_or(modul * 2.0) } else { 0.0 }
  if internal && !(rim > 0.0) {
    refuse("`rim_thickness` must be above 0")
  }
  let bore_offset = optional(asked, "bore_offset").unwrap_or(0.0)
  // The hole must leave a rim of material inside the root circle.
  let (root, base) = (teeth.root_radius(), teeth.base_radius())
  let room = 0.9 * (if base < root { base } else { root })
  if bore < 0.0 || (bore > 0.0 && bore / 2.0 + bore_offset.abs() >= room) {
    let limit = if base < root { "base" } else { "root" }
    refuse(
      "the axle hole, with its offset, must stay inside 90% of the gear's \{limit} circle (a radius of \{thousandths(room)} mm from the gear's centre)",
    )
  }
  if bore == 0.0 && bore_offset != 0.0 {
    refuse("`bore_offset` needs a `bore_diameter`")
  }
  let helix = optional(asked, "helix_angle").unwrap_or(0.0)
  if helix.abs() > 45.0 {
    refuse("`helix_angle` must be from -45 to 45 degrees")
  }
  let double = flag(asked, "double_helical")
  if double && helix == 0.0 {
    refuse("`double_helical` needs a `helix_angle`")
  }
  if double && internal {
    refuse("`double_helical` is for external gears")
  }
  // The sweep that twists the teeth turns at most four times.
  if twist_over(teeth, helix, width).abs() > 1440.0 {
    refuse(
      "the teeth would turn more than four times over the face width: use a smaller helix angle or a thinner gear",
    )
  }
  (teeth, { width, rim, bore, bore_offset, helix, double, })
}

///|
fn gear_name(teeth : Teeth) -> String {
  let kind = if teeth.internal { "Internal" } else { "Spur" }
  "\{kind} Gear M\{shown(teeth.modul)} Z\{teeth.count}"
}

///|
fn Gear::new(
  teeth : Teeth,
  component : UInt64,
  occurrence : UInt64,
  name : String,
) -> Gear {
  {
    component,
    occurrence,
    name,
    pitch_diameter: 2.0 * teeth.pitch_radius(),
    base_diameter: 2.0 * teeth.base_radius(),
    tip_diameter: 2.0 * teeth.tip_radius(),
    root_diameter: 2.0 * teeth.root_radius(),
  }
}

///|
/// The pitch, base, tip and root diameters (mm) of the values a form holds, None when they make no
/// gear. The pressure angle is in degrees.
pub fn diameters(
  modul : Double,
  count : Int32,
  pressure_angle : Double,
  shift~ : Double = 0.0,
  clearance~ : Double = 0.25,
  internal~ : Bool = false,
) -> (Double, Double, Double, Double)? {
  let teeth = {
    ..Teeth::new(modul, count, pressure_angle),
    clearance,
    internal,
    shift: if internal {
      0.0
    } else {
      shift
    },
  }
  let d = [
    2.0 * teeth.pitch_radius(),
    2.0 * teeth.base_radius(),
    2.0 * teeth.tip_radius(),
    2.0 * teeth.root_radius(),
  ]
  if d.all(x => @values.is_finite(x) && x > 0.0) {
    Some((d[0], d[1], d[2], d[3]))
  } else {
    None
  }
}

///|
/// Put a gear into the active component as a component of its own. `asked` has `module`, `teeth`
/// and, when wanted, `pressure_angle`, `face_width`, `profile_shift`, `backlash`,
/// `backlash_direction`, `clearance`, `flank_points`, `internal`, `rim_thickness`,
/// `bore_diameter`, `bore_offset`, `helix_angle`, `double_helical` and `name`. A design where the
/// gear can't be built stays as it was.
pub fn insert_gear(
  model : @build.Model,
  active : @components.Active,
  asked : Map[String, Json],
) -> Gear raise @timeline.Refused {
  let (teeth, extent) = gear_of(asked)
  teeth.outline() |> ignore
  let name = match asked.get("name") {
    Some(String(name)) => name
    _ => gear_name(teeth)
  }
  @timeline.changing(model, () => {
    let (component, occurrence) = @components.create(
      model,
      active,
      name~,
      grounded=false,
    )
    let work : Work = { model, component, made: [], }
    work.gear(teeth, extent)
    let root = model.design.root()
    record(root, component, teeth, extent)
    model.design.take_root(root)
    work.finish()
    Gear::new(teeth, component, occurrence, name_of(model, component))
  })
}

///|
/// Put a timing-belt pulley into the active component as a component of its own. `asked` has
/// `profile` and `teeth` and, when wanted, `belt_width`, `flanges`, `bore_diameter`, `bore_offset`
/// and `name`.
pub fn insert_pulley(
  model : @build.Model,
  active : @components.Active,
  asked : Map[String, Json],
) -> InsertedPulley raise @timeline.Refused {
  let pulley = Pulley::of(asked)
  let name = match asked.get("name") {
    Some(String(name)) if name.trim() != "" => name.trim().to_owned()
    _ => pulley.name()
  }
  @timeline.changing(model, () => {
    let (component, occurrence) = @components.create(
      model,
      active,
      name~,
      grounded=false,
    )
    let work : Work = { model, component, made: [], }
    work.pulley(pulley)
    work.finish()
    {
      component,
      occurrence,
      name,
      pitch_diameter: pulley.pitch_diameter(),
      outside_diameter: 2.0 * pulley.outside_radius(),
      width: pulley.width(),
    }
  })
}

///|
fn name_of(
  model : @build.Model,
  component : UInt64,
) -> String raise @timeline.Refused {
  match model.components().iter().find_first(c => c.id == component) {
    Some(c) => c.name
    None => refuse("no component \{component}")
  }
}

///|
/// Steps being added to a component.
priv struct Work {
  model : @build.Model
  component : UInt64
  made : Array[UInt64]
}

///|
fn id_json(id : UInt64) -> Json {
  Json::number(id.to_double(), repr=id.to_string())
}

///|
/// A number that is written with a point, as designs have lengths outside of expressions.
fn real(x : Double) -> Json {
  Json::number(x, repr=@jsontext.number(x))
}

///|
fn Work::add(
  self : Work,
  kind : String,
  title : String,
  fields : Map[String, Json],
  inputs~ : Int32 = 0,
) -> UInt64 raise {
  fields["component"] = id_json(self.component)
  let bodies = if fields.get("operation") is Some(String("new_body")) {
    1
  } else {
    0
  }
  if fields.get("operation") is Some(String("cut")) {
    fields["name_kept_by"] = Json::array([])
  }
  let id = self.model.design.add_feature({
    kind,
    title,
    fields,
    inputs,
    bodies,
  })
  self.made.push(id)
  id
}

///|
/// A new sketch with what `draw` puts in it.
fn Work::sketch(
  self : Work,
  plane : Json,
  draw : (@sketch.Sketch) -> Unit raise,
) -> UInt64 raise {
  let design = self.model.design
  let id = design.add_sketch(plane, among={
    "component": id_json(self.component),
  })
  self.made.push(id)
  let sketch = @sketch.Sketch::new()
  draw(sketch)
  guard design.sketches.search_by(k => k.id == id) is Some(index) else {
    refuse("no sketch \{id}")
  }
  design.write_sketch(index, sketch, Map([])) |> ignore
  id
}

///|
/// Build what was added, and refuse when a step doesn't work.
fn Work::finish(self : Work) -> Unit raise {
  build_up(self.model)
  for f in self.model.features() {
    if self.made.contains(f.id) {
      match f.outcome {
        Failed(why) => refuse(why)
        NotCovered(what) => refuse("This port can't do that yet: \{what}.")
        _ => ()
      }
    }
  }
}

///|
/// Work the design out again, and stay at the end of the timeline when it is shown to its end.
fn build_up(model : @build.Model) -> Unit raise {
  let at_end = model.marker() == model.features().length()
  model.update()
  if at_end {
    model.set_marker(model.features().length())
  }
}

///|
let flat : Json = { "type": "origin", "name": "XY" }

///|
/// A sketch of the outline of the teeth: each flank one spline through its points, each tip and
/// root one line.
fn Work::teeth(self : Work, teeth : Teeth) -> UInt64 raise {
  let points = teeth.outline()
  let flank = points.length() / (teeth.count * 2)
  self.sketch(flat, sketch => {
    let ids = points.map(p => sketch.add_point(p))
    for i in 0..<(teeth.count * 2) {
      let own = ids[i * flank:(i + 1) * flank].to_owned()
      sketch.add_curve(@sketch.CurveKind::spline(own)) |> ignore
      // After a right flank comes the tip; after a left one, the root.
      sketch.add_line_pts(own[flank - 1], ids[(i + 1) * flank % ids.length()])
      |> ignore
    }
  })
}

///|
fn Work::circle(self : Work, radius : Double, x : Double) -> UInt64 raise {
  self.sketch(flat, sketch => {
    sketch.add_circle(@values.vec2(x, 0.0), radius) |> ignore
  })
}

///|
/// Make a body of a sketch, or cut with it, for `width` along the axis.
fn Work::straight(
  self : Work,
  sketch : UInt64,
  width : Double,
  operation : String,
) -> Unit raise {
  self.add(
    "extrude",
    "Extrude",
    {
      "sketch": id_json(sketch),
      "profiles": { "type": "all" },
      "extent": {
        "distance": Json::string("\{shown(width)} mm"),
        "convention": "total_distance",
        "direction": "positive",
      },
      "operation": Json::string(operation),
    },
    inputs=1,
  )
  |> ignore
}

///|
/// The same with teeth that turn on their way: a sweep along the axis, and for a double helical
/// gear one half and its mirror.
fn Work::turned(
  self : Work,
  sketch : UInt64,
  teeth : Teeth,
  extent : Extent,
  operation : String,
) -> Unit raise {
  if extent.helix == 0.0 {
    self.straight(sketch, extent.width, operation)
    return
  }
  let length = if extent.double { extent.width / 2.0 } else { extent.width }
  // The path runs up +z from the middle of the outline.
  let path = self.sketch({ "type": "origin", "name": "YZ" }, sketch => {
    sketch.add_line(@values.vec2(0.0, 0.0), @values.vec2(0.0, length)) |> ignore
    sketch.add_constraint(Coincident(p=0, q=1)) |> ignore
  })
  let swept = self.add(
    "sweep",
    "Sweep",
    {
      "sketch": id_json(sketch),
      "profiles": { "type": "all" },
      "path_sketch": id_json(path),
      "path": ["l1"],
      "twist": Json::string(
        "\{shown(twist_over(teeth, extent.helix, length))} deg",
      ),
      "operation": Json::string(operation),
      "whole_curves": true,
    },
    inputs=1,
  )
  if extent.double {
    let half = self.made_body(swept)
    let v = (x : Double, y : Double, z : Double) => {
      Json::array([real(x), real(y), real(z)])
    }
    self.add("mirror", "Mirror", {
      "features": [],
      "plane": {
        "type": "custom",
        "plane": {
          "origin": v(0.0, 0.0, length),
          "x_dir": v(1.0, 0.0, 0.0),
          "y_dir": v(0.0, 1.0, 0.0),
        },
      },
      "bodies": [Json::string(half)],
      "combine": true,
    })
    |> ignore
  }
}

///|
/// The name of the body that a step makes.
fn Work::made_body(self : Work, step : UInt64) -> String raise {
  if self.model.design.root().get("features") is Some(Array(features)) {
    for f in features {
      if f
        is Object(
          { "id": Number(id, ..), "body_names": Array([String(name), ..]), .. },
        ) &&
        id == step.to_double() {
        return name
      }
    }
  }
  refuse(
    "the double helical gear's half should be one new body, the sweep made none",
  )
}

///|
/// The steps of a gear. An external one is the outline of its teeth, with an axle hole cut through
/// it; an internal one is a disc with the outline of the teeth cut through it.
fn Work::gear(self : Work, teeth : Teeth, extent : Extent) -> Unit raise {
  if teeth.internal {
    let disc = self.circle(teeth.root_radius() + extent.rim, 0.0)
    self.straight(disc, extent.width, "new_body")
    self.turned(self.teeth(teeth), teeth, extent, "cut")
  } else {
    self.turned(self.teeth(teeth), teeth, extent, "new_body")
    if extent.bore > 0.0 {
      let hole = self.circle(extent.bore / 2.0, extent.bore_offset)
      self.straight(hole, extent.width, "cut")
    }
  }
}

///|
/// A cylinder along the axis, moved `x` along +x, from `from` to `to`.
fn Work::cylinder(
  self : Work,
  diameter : Double,
  x : Double,
  from : Double,
  to : Double,
  operation : String,
) -> Unit raise {
  let v = (x : Double, y : Double, z : Double) => {
    Json::array([real(x), real(y), real(z)])
  }
  self.add(
    "cylinder",
    "Cylinder",
    {
      "base": v(x, 0.0, from),
      "axis": v(0.0, 0.0, 1.0),
      "radius": Json::string("(\{shown(diameter)} mm) / 2"),
      "height": Json::string("\{shown(to - from)} mm"),
      "operation": Json::string(operation),
    },
    inputs=2,
  )
  |> ignore
}

///|
fn Work::pulley(self : Work, pulley : Pulley) -> Unit raise {
  let (flange, width) = (pulley.flange_thickness(), pulley.toothed_width())
  let outline = pulley.outline()
  let sketch = self.sketch(
    {
      "type": "offset",
      "base": flat,
      "distance": Json::string("\{shown(flange)} mm"),
    },
    sketch => grooves(sketch, outline),
  )
  self.straight(sketch, width, "new_body")
  if pulley.flanges {
    let across = pulley.flange_diameter()
    self.cylinder(across, 0.0, 0.0, flange, "join")
    self.cylinder(across, 0.0, flange + width, 2.0 * flange + width, "join")
  }
  if pulley.bore is Some((across, x)) {
    self.cylinder(across, x, -1.0, pulley.width() + 1.0, "cut")
  }
}

///|
/// Draw arcs that share the ends they meet at, and fix all of it.
fn grooves(sketch : @sketch.Sketch, outline : Array[Arc]) -> Unit raise {
  @sketchedit.edit(sketch, sketch => {
    try {
      let ends : Map[(Int64, Int64), Int32] = Map([])
      let end = (p : @values.Vec2) => {
        // -0.0 is the same place as 0.0.
        let key = (
          (p.x + 0.0).reinterpret_as_int64(),
          (p.y + 0.0).reinterpret_as_int64(),
        )
        match ends.get(key) {
          Some(i) => i
          None => {
            let i = sketch.add_point(p)
            ends[key] = i
            i
          }
        }
      }
      for arc in outline {
        let c = sketch.add_point(arc.c)
        let a = end(arc.a)
        let b = end(arc.b)
        sketch.add_curve(Arc(c~, a~, b~)) |> ignore
      }
    } catch {
      e => raise @sketchedit.Refused(@timeline.said(e))
    }
  })
  |> ignore
  @sketchedit.edit(sketch, sketch => {
    try {
      for p in 1..<sketch.points.length() {
        sketch.add_constraint(Fix(p~)) |> ignore
      }
    } catch {
      e => raise @sketchedit.Refused(@timeline.said(e))
    }
    for curve in sketch.curves {
      curve.fixed = true
    }
  })
  |> ignore
}
