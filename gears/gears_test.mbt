// Ported from `crates/engine/src/cmd/gear_profile.rs`, `crates/engine/tests/unit/cmd/gears_tests.rs`
// and `crates/engine/src/cmd/pulleys_tests.rs`.

///|
const PI : Double = 3.141592653589793

///|
fn empty() -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"m","units":"mm","next_id":1,"params":[],"components":[],"occurrences":[],"features":[]}
      ),
    ),
  )
}

///|
fn volumes(model : @build.Model) -> Array[Double] raise {
  model
  .bodies()
  .map(b => {
    guard b.brep is Some(brep) else { fail("\{b.name} is not there") }
    @boolean.measure(brep).0
  })
}

///|
fn root() -> @components.Active {
  @components.Active::design()
}

///|
fn refused(asked : Map[String, Json], pulley~ : Bool = false) -> String raise {
  let model = empty()
  let had = model.design.save()
  try {
    if pulley {
      @gears.insert_pulley(model, root(), asked) |> ignore
    } else {
      @gears.insert_gear(model, root(), asked) |> ignore
    }
  } catch {
    @timeline.Refused(why) => {
      assert_eq(model.design.save(), had)
      return why
    }
  }
  fail("\{Json::object(asked).stringify()} was not refused")
}

///|
test "a standard gear has the textbook circles" {
  let g = @gears.Teeth::new(2.0, 20, 20.0)
  assert_true((g.pitch_radius() - 20.0).abs() < 1.0e-12)
  assert_true((g.base_radius() - 18.793852415718167).abs() < 1.0e-12)
  assert_true((g.tip_radius() - 22.0).abs() < 1.0e-12)
  assert_true((g.root_radius() - 17.5).abs() < 1.0e-12)
  let ring = { ..@gears.Teeth::new(2.0, 40, 20.0), internal: true, }
  assert_true((ring.tip_radius() - 38.0).abs() < 1.0e-12)
  assert_true((ring.root_radius() - 42.5).abs() < 1.0e-12)
}

///|
test "every point lies between the root and tip circles and repeats at every tooth" {
  let g = @gears.Teeth::new(1.5, 18, 20.0)
  let points = g.outline()
  let far = points.map(p => @math.hypot(p.x, p.y))
  let low = if g.root_radius() < g.base_radius() {
    g.root_radius()
  } else {
    g.base_radius()
  }
  assert_true(far.all(r => r > low - 1.0e-9 && r < g.tip_radius() + 1.0e-9))
  assert_true(far.any(r => (r - g.tip_radius()).abs() < 1.0e-9))
  let each = points.length() / 18
  let (c, s) = (0.9396926207859084, 0.3420201433256687)
  for i in each..<points.length() {
    let q = points[i - each]
    let p = points[i]
    assert_true(
      (q.x * c - q.y * s - p.x).abs() < 1.0e-9 &&
      (q.x * s + q.y * c - p.y).abs() < 1.0e-9,
    )
  }
}

///|
test "a gear is solid between its root and tip circles" {
  let model = empty()
  let g = @gears.insert_gear(model, root(), {
    "module": 2,
    "teeth": 20,
    "face_width": 10,
  })
  assert_true((g.pitch_diameter - 40.0).abs() < 1.0e-9)
  assert_eq(g.name, "Spur Gear M2 Z20")
  guard volumes(model) is [v] else { fail("one body") }
  assert_true(v > PI * 17.5 * 17.5 * 10.0 && v < PI * 22.0 * 22.0 * 10.0)
  // The pitch circle cuts a tooth and a gap equally.
  assert_true((v / 10.0 - PI * 400.0).abs() < 0.06 * PI * 400.0)
}

///|
test "gears that can't be made are refused and leave the design alone" {
  let base : Map[String, Json] = { "module": 2, "teeth": 20 }
  let with_ = (name : String, value : Json) => {
    let asked = base.copy()
    asked[name] = value
    asked
  }
  let said = [
    with_("module", 0),
    with_("module", -2),
    with_("module", 1.0e300),
    with_("teeth", 3),
    with_("teeth", 100000),
    with_("pressure_angle", 90),
    with_("face_width", 0),
    with_("flank_points", 100000),
    with_("flank_points", 2.5),
    with_("profile_shift", 1.0e9),
    with_("backlash", 4),
    with_("rim_thickness", 3),
    with_("bore_diameter", 34),
    with_("bore_offset", 1),
    with_("helix_angle", 46),
    with_("double_helical", true),
  ].map(asked => refused(asked))
  debug_inspect(
    said,
    content=(
      #|[
      #|  "`face_width` must be above 0",
      #|  "`face_width` must be above 0",
      #|  "`module` is required (a positive number of mm)",
      #|  "the tooth count must be between 6 and 1000",
      #|  "the tooth count must be between 6 and 1000",
      #|  "the pressure angle must be above 0 and at most 35 degrees",
      #|  "`face_width` must be above 0",
      #|  "a flank needs between 2 and 64 points",
      #|  "`flank_points` must be a whole number",
      #|  "`profile_shift` must be a finite number below 1e9",
      #|  "the backlash must be at least 0 and less than half of the circular pitch",
      #|  "`rim_thickness` is for internal gears",
      #|  "the axle hole, with its offset, must stay inside 90% of the gear's root circle (a radius of 15.750 mm from the gear's centre)",
      #|  "`bore_offset` needs a `bore_diameter`",
      #|  "`helix_angle` must be from -45 to 45 degrees",
      #|  "`double_helical` needs a `helix_angle`",
      #|]
    ),
  )
}

///|
test "an internal gear is a ring with its teeth inside" {
  let model = empty()
  let g = @gears.insert_gear(model, root(), {
    "module": 2,
    "teeth": 40,
    "face_width": 8,
    "internal": true,
  })
  assert_eq(g.name, "Internal Gear M2 Z40")
  assert_true((g.tip_diameter - 76.0).abs() < 1.0e-9)
  assert_true((g.root_diameter - 85.0).abs() < 1.0e-9)
  // The ring is two modules thick outside the roots: 42.5 + 4.
  guard volumes(model) is [v] else { fail("one body") }
  let area = PI * (46.5 * 46.5 - 40.0 * 40.0)
  assert_true((v / 8.0 - area).abs() < 0.06 * PI * 46.5 * 46.5)
}

///|
test "an axle hole takes a cylinder out of the gear" {
  let volume = (bore : Double, offset : Double) => {
    let model = empty()
    @gears.insert_gear(model, root(), {
      "module": 2,
      "teeth": 20,
      "face_width": 10,
      "bore_diameter": Json::number(bore),
      "bore_offset": Json::number(offset),
    })
    |> ignore
    guard volumes(model) is [v] else { fail("one body") }
    v
  }
  let solid = volume(0.0, 0.0)
  assert_true((solid - volume(10.0, 0.0) - PI * 250.0).abs() < 1.0e-6)
  assert_true((solid - volume(6.0, 4.0) - PI * 90.0).abs() < 1.0e-6)
}

///|
/// The area two circles share, their middles `d` apart.
fn lens(r1 : Double, r2 : Double, d : Double) -> Double {
  let a1 = @math.acos((d * d + r1 * r1 - r2 * r2) / (2.0 * d * r1))
  let a2 = @math.acos((d * d + r2 * r2 - r1 * r1) / (2.0 * d * r2))
  let k = ((r1 + r2 - d) * (d + r1 - r2) * (d - r1 + r2) * (d + r1 + r2)).sqrt()
  r1 * r1 * a1 + r2 * r2 * a2 - 0.5 * k
}

///|
/// The grooved outline's area: the outside circle less each groove's circle inside it.
fn grooved(
  outside : Double,
  grooves : Double,
  depth : Double,
  radius : Double,
) -> Double {
  PI * outside * outside -
  grooves * lens(outside, radius, outside - depth + radius)
}

///|
test "a pulley with flanges and a bore has the volume worked out by hand" {
  let model = empty()
  let p = @gears.insert_pulley(model, root(), {
    "profile": "gt2",
    "teeth": 20,
    "bore_diameter": 5,
  })
  assert_eq(p.name, "GT2 Pulley 20T 6mm")
  assert_true((p.pitch_diameter - 40.0 / PI).abs() < 1.0e-12)
  assert_true((p.outside_diameter - (40.0 / PI - 0.508)).abs() < 1.0e-12)
  assert_true((p.width - 9.0).abs() < 1.0e-12)
  let outside = p.outside_diameter / 2.0
  let flange = outside + 1.5 * 0.75 + 0.5
  let expected = grooved(outside, 20.0, 0.75, 0.555) * 7.0 +
    2.0 * PI * flange * flange -
    PI * 2.5 * 2.5 * 9.0
  guard volumes(model) is [v] else { fail("one body") }
  assert_true((v - expected).abs() < 1.0e-6)
}

///|
test "without flanges or a bore it is the grooved outline extruded" {
  let model = empty()
  let p = @gears.insert_pulley(model, root(), {
    "profile": " HTD3M ",
    "teeth": 24,
    "belt_width": 6,
    "flanges": false,
    "name": "Idler",
  })
  assert_eq(p.name, "Idler")
  guard volumes(model) is [v] else { fail("one body") }
  let expected = grooved(p.outside_diameter / 2.0, 24.0, 1.14, 0.86) * 7.0
  assert_true((v - expected).abs() < 1.0e-6)
}

///|
test "pulleys that can't be made are refused" {
  let base : Map[String, Json] = { "profile": "gt2", "teeth": 20 }
  let with_ = (more : Map[String, Json]) => {
    let asked = base.copy()
    for name, value in more {
      asked[name] = value
    }
    asked
  }
  let said = [
    with_({ "profile": Json::null() }),
    with_({ "teeth": Json::null() }),
    with_({ "profile": "t5" }),
    with_({ "profile": 7 }),
    with_({ "teeth": 9 }),
    with_({ "teeth": 201 }),
    with_({ "teeth": -20 }),
    with_({ "teeth": 20.5 }),
    with_({ "belt_width": 0 }),
    with_({ "belt_width": 1.0e308 }),
    with_({ "belt_width": "wide" }),
    with_({ "flanges": "yes" }),
    with_({ "bore_diameter": 0 }),
    with_({ "bore_diameter": 12 }),
    with_({ "bore_diameter": 3, "bore_offset": 4 }),
    with_({ "bore_diameter": 3, "bore_offset": "x" }),
  ].map(asked => refused(asked, pulley=true))
  debug_inspect(
    said,
    content=(
      #|[
      #|  "`profile` is required: gt2, htd3m or htd5m",
      #|  "`teeth` must be a whole number 10..200",
      #|  "unknown `profile` `t5`: gt2, htd3m or htd5m",
      #|  "`profile` is required: gt2, htd3m or htd5m",
      #|  "`teeth` must be a whole number 10..200",
      #|  "`teeth` must be a whole number 10..200",
      #|  "`teeth` must be a whole number 10..200",
      #|  "`teeth` must be a whole number 10..200",
      #|  "`belt_width` must be 1..100 mm",
      #|  "`belt_width` must be 1..100 mm",
      #|  "`belt_width` must be 1..100 mm",
      #|  "`flanges` must be true or false",
      #|  "`bore_diameter` must be more than 0 mm",
      #|  "the 12 mm hole reaches the grooves: it must stay within 4.86 mm of the axis",
      #|  "the 3 mm hole so far off the axis reaches the grooves: it must stay within 4.86 mm of the axis",
      #|  "`bore_offset` must be a number (mm)",
      #|]
    ),
  )
}

///|
fn volume(model : @build.Model) -> Double raise {
  let mut sum = 0.0
  for v in volumes(model) {
    sum += v
  }
  sum
}

///|
test "editing a gear changes it in place" {
  let model = empty()
  let g = @gears.insert_gear(model, root(), {
    "module": 2,
    "teeth": 20,
    "face_width": 10,
  })
  let e = @gears.edit_gear(model, g.component, {
    "teeth": 30,
    "bore_diameter": 8,
  })
  assert_eq((e.component, e.occurrence), (g.component, g.occurrence))
  assert_eq(e.name, "Spur Gear M2 Z30")
  assert_true((e.pitch_diameter - 60.0).abs() < 1.0e-9)
  let fresh = empty()
  @gears.insert_gear(fresh, root(), {
    "module": 2,
    "teeth": 30,
    "face_width": 10,
    "bore_diameter": 8,
  })
  |> ignore
  assert_eq(model.bodies().length(), 1)
  assert_true((volume(model) - volume(fresh)).abs() < 1.0e-9)
  // The number of the old body isn't given again.
  assert_eq(model.bodies()[0].name, "Body2")
  // Turned inside out it loses the hole.
  let ring = @gears.edit_gear(model, g.component, { "internal": true })
  assert_eq(ring.name, "Internal Gear M2 Z30")
  // The values it has are no edit.
  let had = model.design.save()
  @gears.edit_gear(model, g.component, { "internal": true, "teeth": 30 })
  |> ignore
  assert_eq(model.design.save(), had)
}

///|
test "an edit that can't be made leaves the gear as it was" {
  let model = empty()
  let g = @gears.insert_gear(model, root(), { "module": 2, "teeth": 20 })
  let had = model.design.save()
  let said = []
  for
    asked in (
      [
        { "teeth": 3 },
        { "module": 0 },
        { "bore_diameter": 60 },
        { "rim_thickness": 3 },
        { "helix_angle": "x" },
      ] : Array[Map[String, Json]]) {
    try @gears.edit_gear(model, g.component, asked) |> ignore catch {
      @timeline.Refused(why) => said.push(why)
    } noraise {
      _ => fail("not refused")
    }
    assert_eq(model.design.save(), had)
  }
  try @gears.edit_gear(model, 99, {}) |> ignore catch {
    @timeline.Refused(why) => said.push(why)
  } noraise {
    _ => fail("not refused")
  }
  debug_inspect(
    said,
    content=(
      #|[
      #|  "the tooth count must be between 6 and 1000",
      #|  "the backlash must be at least 0 and less than half of the circular pitch",
      #|  "the axle hole, with its offset, must stay inside 90% of the gear's root circle (a radius of 15.750 mm from the gear's centre)",
      #|  "`rim_thickness` is for internal gears",
      #|  "`helix_angle` must be a finite number below 1e9",
      #|  "that component is not a gear",
      #|]
    ),
  )
}

///|
test "clearance sets how deep the roots lie" {
  let root_diameter = (more : Map[String, Json]) => {
    let model = empty()
    let asked : Map[String, Json] = {
      "module": 2,
      "teeth": 20,
      "face_width": 10,
    }
    for name, value in more {
      asked[name] = value
    }
    @gears.insert_gear(model, root(), asked).root_diameter
  }
  assert_true((root_diameter({}) - 35.0).abs() < 1.0e-9)
  assert_true((root_diameter({ "clearance": 0.4 }) - 34.4).abs() < 1.0e-9)
}

///|
test "the backlash thins or thickens the teeth" {
  let v = (more : Map[String, Json]) => {
    let model = empty()
    let asked : Map[String, Json] = {
      "module": 2,
      "teeth": 24,
      "face_width": 10,
    }
    for name, value in more {
      asked[name] = value
    }
    @gears.insert_gear(model, root(), asked) |> ignore
    volume(model)
  }
  let none = v({})
  let thin = v({ "backlash": 0.2 })
  let thick = v({ "backlash": 0.2, "backlash_direction": "thicker" })
  assert_eq(thin, v({ "backlash": 0.2, "backlash_direction": "thinner" }))
  assert_true(thin < none && none < thick)
  // The two are as far from the plain gear as each other.
  assert_true((none - thin - (thick - none)).abs() < 0.05 * (none - thin))
}

///|
test "a gear is named as the design names a component" {
  let model = empty()
  let name = (given : String) => {
    @gears.insert_gear(model, root(), {
      "module": 2,
      "teeth": 12,
      "name": Json::string(given),
    }).name
  }
  assert_eq(name("  Drive  "), "Drive")
  assert_eq(name("   "), "Component2")
}

///|
test "the diameters of a form's values" {
  guard @gears.diameters(2.0, 40, 20.0, internal=true, shift=3.0)
    is Some((pitch, _, tip, root)) else {
    fail("a gear")
  }
  assert_true((pitch - 80.0).abs() < 1.0e-12)
  assert_true((tip - 76.0).abs() < 1.0e-12)
  assert_true((root - 85.0).abs() < 1.0e-12)
  assert_true(@gears.diameters(2.0, 1, 20.0) is None)
}
