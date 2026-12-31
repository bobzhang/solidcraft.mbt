// Ported from `crates/engine/src/cmd/shaft_spline_tests.rs`.

///|
/// 6 straight teeth, 28 over 23 mm, 6 mm wide, 20 mm long.
fn straight(changes : Map[String, Json]) -> Map[String, Json] {
  let asked : Map[String, Json] = {
    "type": "straight",
    "teeth": 6,
    "length": 20,
    "major_diameter": 28,
    "minor_diameter": 23,
    "tooth_width": 6,
    "side_clearance": 0.05,
    "major_clearance": 0.3,
    "minor_clearance": 0.2,
  }
  for key, value in changes {
    asked[key] = value
  }
  asked
}

///|
fn opened(features : String) -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"m\",\"units\":\"mm\",\"next_id\":20,\"params\":[],\"components\":[],\"occurrences\":[],\"features\":[\{features}]}",
    ),
  )
}

///|
fn cylinder(
  id : Int32,
  radius : String,
  height : String,
  more : String,
) -> String {
  "{\"id\":\{id},\"name\":\"Cylinder\{id}\",\"type\":\"cylinder\",\"base\":[0,0,0],\"axis\":[0,0,1],\"radius\":\"\{radius}\",\"height\":\"\{height}\",\{more}}"
}

///|
let new_shaft = "\"operation\":\"new_body\",\"body_names\":[\"Shaft\"]"

///|
fn shaft(radius : Double, height : Double) -> @build.Model raise {
  opened(cylinder(1, "\{radius}", "\{height}", new_shaft))
}

///|
/// A ring about Z from z = 0 with a round bore.
fn ring(outer : Double, bore : Double, thick : Double) -> @build.Model raise {
  opened(
    [
      cylinder(
        1,
        "\{outer}",
        "\{thick}",
        "\"operation\":\"new_body\",\"body_names\":[\"Hub\"]",
      ),
      cylinder(
        2,
        "\{bore}",
        "\{thick}",
        "\"operation\":\"cut\",\"body_names\":[\"Hub\"]",
      ),
    ].join(","),
  )
}

///|
/// 15 mm round up to z = 40, then a neck of 10 mm up to 55.
fn stepped() -> @build.Model raise {
  opened(
    [
      cylinder(1, "15", "40", new_shaft),
      "{\"id\":2,\"name\":\"Cylinder2\",\"type\":\"cylinder\",\"base\":[0,0,40],\"axis\":[0,0,1],\"radius\":\"10\",\"height\":\"15\",\"operation\":\"join\",\"body_names\":[\"Shaft\"]}",
    ].join(","),
  )
}

///|
fn close(got : Double, want : Double) -> Unit raise {
  if !((got - want).abs() <=
    1.0e-6 * (if want.abs() > 1.0 { want.abs() } else { 1.0 })) {
    fail("\{got}, expected \{want}")
  }
}

///|
fn inserted(
  model : @build.Model,
  asked : Map[String, Json],
) -> @gears.Spline raise {
  let made = @gears.insert_spline(model, root(), asked)
  debug_inspect(
    model.features().iter().filter(f => f.outcome is Failed(_)).count(),
    content="0",
  )
  made
}

///|
/// The area inside an outline of the plan: that of a new part of it.
fn shaft_area(asked : Map[String, Json]) -> Double raise {
  let model = empty()
  let asked = asked.copy()
  for key in ["shaft_face", "shaft_start", "cutter_diameter", "end_chamfer"] {
    asked.remove(key)
  }
  asked["length"] = 1
  inserted(model, asked) |> ignore
  volumes(model)[0]
}

///|
fn opening(asked : Map[String, Json]) -> Double raise {
  let model = empty()
  let asked = asked.copy()
  for key in ["bore_face", "bore_start", "entry_chamfer"] {
    asked.remove(key)
  }
  asked["length"] = 1
  asked["make"] = "hub"
  asked["hub_diameter"] = 60
  inserted(model, asked) |> ignore
  PI * 900.0 - volumes(model)[0]
}

///|
/// Whether each point at a radius, at a height and at each angle (degrees from +X) is in the
/// material of the only body.
fn material(
  model : @build.Model,
  radius : Double,
  z : Double,
  angles : Array[Double],
  body~ : Int32 = 0,
) -> Array[Bool] raise {
  guard model.bodies()[body].brep is Some(brep) else { fail("no body") }
  let points = angles.map(a => {
    let a = a * PI / 180.0
    @values.vec3(radius * @math.cos(a), radius * @math.sin(a), z)
  })
  @inspect.place_points(brep, points).map(p => p.class is Inside)
}

///|
/// The names of the faces, each without what tells the pieces of one apart.
fn stems(model : @build.Model, body~ : Int32 = 0) -> Array[String] raise {
  let names = model.bodies()[body].faces.map(f => f.name)
  assert_eq(Set::from_iter(names.iter()).length(), names.length())
  assert_true(names.all(n => n != "" && !n.contains(":face:")))
  names.map(n => n.split("#").to_array()[0].to_owned())
}

///|
fn chamfers(names : Array[String]) -> (Int32, Int32) {
  let own = names.filter(n => n.contains("chamfer"))
  let far = own.filter(n => n.has_suffix(":far")).length()
  (own.length() - far, far)
}

///|
fn cut_shaft(
  radius : Double,
  height : Double,
  area : Double,
  length : Double,
) -> Double {
  PI * radius * radius * height - (PI * radius * radius - area) * length
}

///|
/// The words of a refusal, which leaves the design as it was.
fn refused_spline(
  model : @build.Model,
  asked : Map[String, Json],
) -> String raise {
  let had = model.design.save()
  try @gears.insert_spline(model, root(), asked) |> ignore catch {
    @timeline.Refused(why) => {
      assert_eq(model.design.save(), had)
      return why
    }
  }
  fail("\{Json::object(asked).stringify()} was not refused")
}

///|
test "a new straight shaft is its outline extruded, with the volume worked out by hand" {
  let model = empty()
  let made = inserted(model, straight({}))
  assert_eq(made.bodies, ["Spline Shaft"])
  assert_eq(made.warning, None)
  // A tooth is the part of a strip between the two circles.
  let strip = (r : Double) => {
    3.0 * (r * r - 9.0).sqrt() + r * r * @math.asin(3.0 / r)
  }
  close(
    volumes(model)[0],
    (PI * 11.5 * 11.5 + 6.0 * (strip(14.0) - strip(11.5))) * 20.0,
  )
  let names = stems(model)
  assert_eq(names.length(), 26)
  for k in 0..<6 {
    for
      part in [
        "tip\{k}",
        "space\{k}:flank:0",
        "space\{k}:flank:1",
        "space\{k}:root",
      ] {
      assert_true(names.contains("F\{made.feature}:\{part}"))
    }
  }
  guard made.plan is Some(plan) else { fail("no plan") }
  close(plan.made.hub_major_diameter, 28.6)
  close(plan.made.hub_minor_diameter, 23.4)
  assert_eq(plan.made.positions, 6)
}

///|
test "a new hub fits on its shaft with the clearance asked for" {
  let model = empty()
  let made = inserted(model, straight({ "make": "both", "hub_diameter": 40 }))
  assert_eq(made.bodies, ["Spline Shaft", "Spline Hub"])
  assert_eq(model.features().length(), 1)
  close(volumes(model)[1], (PI * 400.0 - opening(straight({}))) * 20.0)
  let fit = @inspect.clearance(model, gap=1.0)
  guard fit.near is [near] else { fail("one gap") }
  assert_true((near.distance - 0.05).abs() < 1.0e-6)
}

///|
test "involute teeth and serrations are made" {
  let model = empty()
  let made = inserted(model, {
    "type": "involute",
    "teeth": 20,
    "length": 5,
    "module": 1.5,
    "side_clearance": 0.06,
    "tip_clearance": 0.2,
  })
  let names = stems(model)
  for
    part in [
      "space0:flank:0", "space0:flank:1", "space0:fillet:0", "space0:fillet:1", "space0:root",
      "tip0", "space19:root",
    ] {
    assert_true(names.contains("F\{made.feature}:\{part}"))
  }
  let model = empty()
  let made = inserted(model, {
    "type": "serration",
    "teeth": 36,
    "length": 10,
    "major_diameter": 20,
    "minor_diameter": 18.8,
    "flank_angle": 90,
    "root_round": 0.03,
    "tip_corner": "rounded",
    "tip_size": 0.1,
    "side_clearance": 0.02,
    "major_clearance": 0.05,
    "minor_clearance": 0.05,
    "hub_root_round": 0.03,
    "hub_tip_round": 0.05,
    "make": "both",
    "hub_diameter": 30,
    "master_spline": "wide_tooth",
    "master_angle": 90,
  })
  assert_eq(made.bodies, ["Spline Shaft", "Spline Hub"])
  assert_true(@inspect.interference(model).overlaps.is_empty())
}

///|
test "a new part has its own chamfer on every tooth at both ends" {
  let plain = shaft_area(straight({})) * 20.0
  let model = empty()
  inserted(
    model,
    straight({
      "make": "both",
      "hub_diameter": 50,
      "end_chamfer": 0.8,
      "entry_chamfer": 0.8,
    }),
  )
  |> ignore
  for body in 0..<2 {
    assert_eq(chamfers(stems(model, body~)), (6, 6))
  }
  assert_true(volumes(model)[0] < plain - 1.0e-3)
  assert_true(@inspect.interference(model).overlaps.is_empty())
}

///|
test "the teeth and the master spline are where the angles say" {
  let flank = (w : Double) => @math.asin(w / 26.0) * 180.0 / PI
  for
    row in [
      (6, 6.0, "tooth_out", 0.0),
      (6, 6.0, "tooth_out", -150.0),
      (6, 6.0, "wide_tooth", -45.0),
      (3, 4.0, "wide_tooth", 90.0),
      (2, 4.0, "tooth_out", 45.0),
    ] {
    let (teeth, width, form, angle) = row
    let model = empty()
    let made = inserted(
      model,
      straight({
        "make": "both",
        "hub_diameter": 40,
        "teeth": Json::number(teeth.to_double()),
        "tooth_width": Json::number(width),
        "master_spline": Json::string(form),
        "master_angle": Json::number(angle),
      }),
    )
    guard made.plan is Some(plan) else { fail("no plan") }
    assert_eq(plan.made.positions, 1)
    let pitch = 360.0 / teeth.to_double()
    let wide = form == "wide_tooth"
    let reach = if wide {
      pitch / 2.0 + flank(width)
    } else {
      pitch - flank(width)
    }
    let angles = [
      angle,
      angle + reach - 1.5,
      angle - reach + 1.5,
      angle + reach + 1.5,
      angle - reach - 1.5,
    ]
    let own = material(model, 13.0, 10.0, angles)
    assert_eq(own, [wide, wide, wide, !wide, !wide])
    assert_eq(material(model, 13.0, 10.0, angles, body=1), own.map(m => !m))
  }
}

///|
test "a picked shaft is cut from its nearer end, or from the start face" {
  let area = shaft_area(straight({}))
  let rows : Array[(Json, Json?, Double, Double)] = [
    ([14, 0, 55], None, 50.0, 30.0),
    ([14, 0, 5], None, 10.0, 30.0),
    ([14, 0, 55], Some([5, 0, 0]), 10.0, 50.0),
    ([14, 0, 55], Some([5, 0, 60]), 50.0, 10.0),
  ]
  for row in rows {
    let model = shaft(14.0, 60.0)
    let asked = straight({ "shaft_face": row.0 })
    if row.1 is Some(start) {
      asked["shaft_start"] = start
    }
    let made = inserted(model, asked)
    assert_eq((made.bodies, made.warning), (["Shaft"], None))
    close(volumes(model)[0], cut_shaft(14.0, 60.0, area, 20.0))
    assert_eq(material(model, 13.0, row.2, [0.0, 30.0, 60.0]), [
      true, false, true,
    ])
    assert_eq(material(model, 13.0, row.3, [30.0]), [true])
  }
}

///|
test "a spline without a start face saves its end" {
  let model = shaft(14.0, 60.0)
  inserted(model, straight({ "shaft_face": [14, 0, 50] })) |> ignore
  guard model.design.root().get("features") is Some(Array([.., Object(own)])) else {
    fail("no step")
  }
  guard own.get("shaft_start") is Some(Array([Number(x, ..), _, Number(z, ..)])) else {
    fail("no start")
  }
  close(z, 60.0)
  close(x, 7.0)
  debug_inspect(
    own.get("face_names"),
    content=(
      #|Some(Array([String("F1:side"), String("F1:top")]))
    ),
  )
}

///|
test "the shaft is turned down or built up to the spline and keeps its name" {
  let want = cut_shaft(14.0, 60.0, shaft_area(straight({})), 20.0)
  for radius in [12.0, 14.0, 16.0] {
    let model = shaft(radius, 60.0)
    let made = inserted(
      model,
      straight({ "shaft_face": [Json::number(radius), 0, 55] }),
    )
    assert_eq(made.warning, None)
    close(volumes(model)[0], want)
    let names = stems(model)
    for name in ["F1:side", "F1:top", "F1:bottom"] {
      assert_true(names.contains(name))
    }
  }
}

///|
test "a size left out or given to its last places is the shaft's own" {
  let asked = straight({ "shaft_face": [15, 0, 55] })
  let want = cut_shaft(
    15.0,
    60.0,
    shaft_area(straight({ "major_diameter": 30 })),
    20.0,
  )
  let sizes : Array[Json?] = [None, Some(30), Some(30.02)]
  for size in sizes {
    match size {
      Some(size) => asked["major_diameter"] = size
      None => asked.remove("major_diameter")
    }
    let model = shaft(15.0, 60.0)
    let made = inserted(model, asked)
    guard made.plan is Some(plan) else { fail("no plan") }
    close(plan.made.shaft_major_diameter, 30.0)
    close(volumes(model)[0], want)
  }
}

///|
test "involute teeth of one size grow the shaft with their count" {
  let modul = 30.0 / 21.0
  for teeth in [24, 16] {
    let asked : Map[String, Json] = {
      "type": "involute",
      "teeth": Json::number(teeth.to_double()),
      "length": 10,
      "side_clearance": 0.06,
      "tip_clearance": 0.2,
      "module": Json::number(modul),
      "shaft_face": [15, 0, 55],
    }
    let model = shaft(15.0, 60.0)
    inserted(model, asked) |> ignore
    let top = modul * (teeth + 1).to_double() / 2.0
    close(volumes(model)[0], cut_shaft(top, 60.0, shaft_area(asked), 10.0))
  }
}

///|
test "spaces cut with a cutter end in its curve" {
  let area = shaft_area(straight({}))
  let model = shaft(14.0, 60.0)
  let made = inserted(
    model,
    straight({ "shaft_face": [14, 0, 55], "cutter_diameter": 40 }),
  )
  let got = volumes(model)[0]
  assert_true(got < cut_shaft(14.0, 60.0, area, 20.0) - 1.0)
  let past = (400.0 - 17.5 * 17.5).sqrt()
  assert_true(got > cut_shaft(14.0, 60.0, area, 20.0 + past))
  let names = stems(model)
  for k in 0..<6 {
    for
      part in [
        "flank:0", "flank:1", "root", "end:flank:0", "end:flank:1", "end:root",
      ] {
      assert_true(names.contains("F\{made.feature}:space\{k}:\{part}"))
    }
  }
  let model = shaft(14.0, 30.0)
  inserted(
    model,
    straight({ "shaft_face": [14, 0, 25], "length": 30, "cutter_diameter": 40 }),
  )
  |> ignore
  assert_true(!stems(model).any(n => n.contains(":end:")))
  close(volumes(model)[0], cut_shaft(14.0, 30.0, area, 30.0))
}

///|
test "a space too wide for the cutter ends square and the step says so" {
  let wide = straight({
    "teeth": 2,
    "tooth_width": 1.5,
    "shaft_face": [14, 0, 55],
  })
  let plain = shaft(14.0, 60.0)
  inserted(plain, wide) |> ignore
  wide["cutter_diameter"] = 40
  let model = shaft(14.0, 60.0)
  let made = inserted(model, wide)
  debug_inspect(
    made.warning,
    content=(
      #|Some("2 of the 2 tooth spaces end square, not in the cutter's curve: a space this wide is more than one cutter's curve reaches round")
    ),
  )
  close(volumes(model)[0], volumes(plain)[0])
  assert_true(stems(model).contains("F\{made.feature}:space1:root"))
}

///|
fn neck(cutter : Double) -> Map[String, Json] {
  {
    "type": "straight",
    "teeth": 6,
    "length": 15,
    "minor_diameter": 17,
    "tooth_width": 4,
    "side_clearance": 0.05,
    "major_clearance": 0.3,
    "minor_clearance": 0.2,
    "shaft_face": [10, 0, 54],
    "shaft_start": [3, 0, 55],
    "cutter_diameter": Json::number(cutter),
  }
}

///|
test "the cutter runs out through a larger step as an open slot" {
  let model = stepped()
  assert_eq(inserted(model, neck(30.0)).warning, None)
  assert_eq(material(model, 9.5, 47.0, [0.0, 30.0]), [true, false])
  for row in [(12.5, 39.0, 28.5), (12.5, 31.0, 28.5), (14.5, 29.0, 27.0)] {
    let (radius, cut, whole) = row
    assert_eq(material(model, radius, cut, [30.0, 0.0]), [false, true])
    assert_eq(material(model, radius, whole, [30.0]), [true])
  }
  assert_eq(material(model, 9.0, 35.0, [30.0]), [true])
  assert_eq(material(model, 9.7, 35.0, [30.0]), [false])
  debug_inspect(
    refused_spline(stepped(), neck(12.0)),
    content=(
      #|"`cutter_diameter` must be more than 13.6 mm to run out through the step past the end of the teeth, which stands 5 mm above them: use a larger cutter, end the teeth further from the step, or leave `cutter_diameter` out (the spaces then end square)"
    ),
  )
  assert_eq(inserted(stepped(), neck(14.0)).warning, None)
}

///|
test "a picked bore gets the hub's spaces from its nearer end" {
  let area = opening(straight({}))
  let bore = PI * 121.0
  let blank = (PI * 400.0 - bore) * 30.0
  let model = ring(20.0, 11.0, 30.0)
  let made = inserted(model, straight({ "bore_face": [11, 0, 25] }))
  assert_eq((made.bodies, made.warning), (["Hub"], None))
  close(volumes(model)[0], blank - (area - bore) * 20.0)
  let model = ring(20.0, 11.0, 30.0)
  inserted(
    model,
    straight({ "bore_face": [11, 0, 25], "bore_start": [15, 0, 0] }),
  )
  |> ignore
  assert_eq(material(model, 12.5, 10.0, [0.0, 30.0]), [false, true])
  assert_eq(material(model, 12.5, 25.0, [0.0]), [true])
  // A wider bore is filled in to the tips of the teeth over their length.
  let model = ring(20.0, 13.0, 30.0)
  inserted(model, straight({ "bore_face": [13, 0, 25] })) |> ignore
  close(
    volumes(model)[0],
    PI * (400.0 - 169.0) * 10.0 + (PI * 400.0 - area) * 20.0,
  )
}

///|
test "a chamfered blank and the spline's own chamfer make the same shaft" {
  for radius in [14, 15] {
    let r = radius.to_double()
    let first = opened(
      [
        cylinder(1, "\{radius}", "60", new_shaft),
        "{\"id\":2,\"name\":\"Chamfer1\",\"type\":\"chamfer\",\"body\":\"Shaft\",\"edges\":[[\{radius},0,60]],\"distance\":\"1\",\"tangent_chain\":false,\"body_names\":[\"Shaft\"]}",
      ].join(","),
    )
    let face : Json = [Json::number(r), 0, 50]
    assert_eq(inserted(first, straight({ "shaft_face": face })).warning, None)
    let own = shaft(r, 60.0)
    inserted(
      own,
      straight({ "shaft_face": face, "end_chamfer": 1, "length": 21 }),
    )
    |> ignore
    assert_true((volumes(first)[0] - volumes(own)[0]).abs() < 0.02)
    assert_eq(chamfers(stems(own)), (6, 0))
  }
}

///|
test "teeth the whole length have the end chamfer at both ends and follow the count" {
  let model = shaft(14.0, 30.0)
  let asked = straight({
    "shaft_face": [14, 0, 25],
    "length": 30,
    "end_chamfer": 1,
  })
  let made = inserted(model, asked)
  assert_eq(chamfers(stems(model)), (6, 6))
  asked["teeth"] = 8
  asked["tooth_width"] = 4
  let again = @gears.redefine_spline(model, made.feature, asked)
  assert_eq((again.feature, again.warning), (made.feature, None))
  assert_eq(chamfers(stems(model)), (8, 8))
}

///|
test "at a shoulder no end chamfer is cut, and nothing of the shoulder" {
  let blank = PI * 225.0 * 40.0 + PI * 100.0 * 15.0
  let asked = neck(40.0)
  asked["length"] = 8
  asked["shaft_face"] = [10, 0, 41]
  asked.remove("shaft_start")
  asked["end_chamfer"] = 0.5
  debug_inspect(
    inserted(stepped(), asked).warning,
    content=(
      #|Some("the end chamfer was not cut: the teeth run out at no open end of the shaft (a shoulder stands at the end they start from)")
    ),
  )
  asked.remove("end_chamfer")
  asked.remove("cutter_diameter")
  let model = stepped()
  assert_eq(inserted(model, asked).warning, None)
  asked["major_diameter"] = 20
  close(volumes(model)[0], blank - (PI * 100.0 - shaft_area(asked)) * 8.0)
  assert_eq(material(model, 9.5, 39.5, [30.0]), [true])
  // At the step down to the neck there is one on each tooth.
  let model = stepped()
  let asked = straight({
    "shaft_face": [15, 0, 38],
    "cutter_diameter": 60,
    "end_chamfer": 1,
  })
  asked.remove("major_diameter")
  assert_eq(inserted(model, asked).warning, None)
  assert_eq(chamfers(stems(model)), (6, 0))
}

///|
test "numbers given as expressions stay parameters of the step" {
  let model = shaft(14.0, 60.0)
  model.design.set_parameter("n", "3 + 3", unit="") |> ignore
  model.update()
  inserted(
    model,
    straight({
      "shaft_face": [14, 0, 55],
      "teeth": "n",
      "length": "25 mm",
      "tooth_width": "2 * 3 mm",
    }),
  )
  |> ignore
  close(
    volumes(model)[0],
    cut_shaft(14.0, 60.0, shaft_area(straight({})), 25.0),
  )
  model.set_parameter("n", "8") |> ignore
  close(
    volumes(model)[0],
    cut_shaft(14.0, 60.0, shaft_area(straight({ "teeth": 8 })), 25.0),
  )
}

///|
test "refusals name the parameter in plain words" {
  let serration : Map[String, Json] = {
    "type": "serration",
    "teeth": 36,
    "length": 10,
    "major_diameter": 20,
    "minor_diameter": 18.8,
    "side_clearance": 0.02,
    "major_clearance": 0.05,
    "minor_clearance": 0.05,
    "tooth_width": 3,
  }
  let asked : Array[Map[String, Json]] = [
    { "teeth": 6, "length": 20, "side_clearance": 0.1 },
    straight({ "type": "helical" }),
    straight({ "teeth": 2.5 }),
    straight({ "teeth": 1 }),
    straight({ "teeth": 5000 }),
    straight({ "length": 0 }),
    straight({ "length": 1.0e-5 }),
    straight({ "length": 1.0e-9 }),
    straight({ "make": "pulley" }),
    straight({ "module": 2 }),
    straight({ "flank_angle": 60 }),
    serration,
    straight({ "tooth_width": null }),
    straight({ "minor_diameter": 30 }),
    straight({ "tooth_width": 20 }),
    straight({ "tip_corner": "chamfered" }),
    straight({ "side_clearance": -0.1 }),
    straight({ "minor_clearance": 3 }),
    straight({ "make": "both" }),
    straight({ "make": "hub", "hub_diameter": 30 }),
    straight({ "make": "hub", "hub_diameter": 1.0e6 }),
    straight({ "hub_diameter": 40 }),
    straight({ "bore_face": [11, 0, 25], "hub_diameter": 40 }),
    straight({ "master_angle": 60 }),
    straight({ "master_spline": "tooth_out", "master_angle": 400 }),
    straight({ "master_spline": "sideways" }),
    straight({ "end_chamfer": -1 }),
    straight({ "shaft_face": [14, 0] }),
    straight({ "cutter_diameter": 40 }),
    straight({ "entry_chamfer": 1 }),
    straight({ "make": "hub", "hub_diameter": 40, "end_chamfer_angle": 30 }),
    straight({ "entry_chamfer_distance2": 0.5 }),
    straight({ "end_chamfer_distance2": 0.5 }),
    straight({ "end_chamfer": 1, "end_chamfer_angle": 90 }),
    straight({ "shaft_start": [0, 0, 0] }),
    straight({ "length": "wide" }),
  ]
  let said = asked.map(asked => refused_spline(empty(), asked))
  debug_inspect(
    said,
    content=(
      #|[
      #|  "`type` is required: involute, straight or serration",
      #|  "`type` must be involute, straight or serration",
      #|  "`teeth` must be a whole number",
      #|  "`teeth` must be more than 1, not 1",
      #|  "`teeth` must be at most 2000, not 5000",
      #|  "`length` must be from 0.001 to 100000 mm, not 0",
      #|  "`length` must be from 0.001 to 100000 mm, not 0.00001",
      #|  "`length` must be from 0.001 to 100000 mm, not 1e-9",
      #|  "`make` must be shaft, hub or both",
      #|  "`module` does not apply to straight-sided teeth (it is for involute teeth)",
      #|  "`flank_angle` does not apply to straight-sided teeth (it is for serrations)",
      #|  "`tooth_width` does not apply to serrations (it is for straight-sided teeth)",
      #|  "`tooth_width` is required (mm)",
      #|  "`minor_diameter`: the minor diameter must be smaller than the major diameter",
      #|  "`tooth_width`: neighbouring teeth would meet at the root: no space is left between them",
      #|  "`tip_size` is required (mm, the chamfer's length down the flank)",
      #|  "`side_clearance` cannot be negative, not -0.1",
      #|  "`minor_clearance`: the minor clearance would take the hub's teeth out beyond the shaft's tips: nothing would drive",
      #|  "`hub_diameter` is required to make the hub (mm, its outside diameter)",
      #|  "`hub_diameter` leaves no rim around the hub's teeth: it must be more than 31.4 mm",
      #|  "`hub_diameter` must be at most 100000 mm, not 1000000",
      #|  "`hub_diameter` is the hub's outside diameter: give it only when `make` is hub or both",
      #|  "`hub_diameter` is the outside diameter of a new hub: leave it out when a shaft or bore face is picked",
      #|  "`master_angle` is where the master spline sits: give it only with `master_spline` tooth_out or wide_tooth",
      #|  "`master_angle` must be from -360 to 360 (degrees), not 400",
      #|  "`master_spline` must be none, tooth_out or wide_tooth",
      #|  "`end_chamfer` must be from 0 to 100000 mm, not -1",
      #|  "`shaft_face` must be a point [x, y, z]",
      #|  "`cutter_diameter` is the cutter that ends the tooth spaces cut into a picked shaft: give it only with `shaft_face`",
      #|  "`entry_chamfer` is the chamfer where the teeth run out of the hub's bore: give it only when a hub is cut or made",
      #|  "`end_chamfer_angle` is the angle of the chamfer on the ends of the shaft's teeth: give it only when a shaft is cut or made",
      #|  "`entry_chamfer_distance2` is the distance out from the tops of the hub's teeth of the chamfer where the teeth run out of the hub's bore: give it only when a hub is cut or made",
      #|  "`end_chamfer_distance2` shapes the chamfer `end_chamfer` sets: give it only with `end_chamfer`",
      #|  "`end_chamfer_angle` must be more than 0 and less than 90 (degrees), not 90",
      #|  "`shaft_start` is the face the teeth of a picked shaft start from: give it only with `shaft_face`",
      #|  "length: unknown parameter `wide`",
      #|]
    ),
  )
}

///|
test "a pick the spline can't be cut into is refused" {
  let on_shaft = (radius : Double, asked) => {
    refused_spline(shaft(radius, 60.0), straight(asked))
  }
  let said : Array[String] = [
    on_shaft(14.0, { "shaft_face": [80, 0, 55] }),
    on_shaft(14.0, { "bore_face": [14, 0, 55] }),
    refused_spline(
      ring(20.0, 11.0, 30.0),
      straight({ "shaft_face": [11, 0, 25] }),
    ),
    on_shaft(14.0, { "shaft_face": [14, 0, 55], "length": 70 }),
    on_shaft(14.0, { "shaft_face": [14, 0, 55], "cutter_diameter": 2 }),
    on_shaft(15.0, { "shaft_face": [15, 0, 55], "end_chamfer": 20 }),
    on_shaft(14.0, { "shaft_face": [3, 0, 60] }),
  ]
  debug_inspect(
    said,
    content=(
      #|[
      #|  "no round face where the shaft was picked: pick the outside of a round shaft",
      #|  "the face picked as the bore is the outside of a shaft: pick the inside of a bore",
      #|  "the face picked as the shaft is the inside of a bore: pick the outside of a shaft",
      #|  "`length` is longer than the shaft's round face (60 mm): make it at most that",
      #|  "`cutter_diameter` must be more than 6 mm: the cutter's radius must reach past the depth of the teeth",
      #|  "`end_chamfer` must be less than 13.75 mm: the chamfer would reach the axis",
      #|  "no round face where the shaft was picked: pick the outside of a round shaft",
      #|]
    ),
  )
}

///|
/// A ring with a hole of 2 mm across it at z = 25.
fn pierced(bore : Double) -> @build.Model raise {
  opened(
    [
      cylinder(
        1, "20", "30", "\"operation\":\"new_body\",\"body_names\":[\"Hub\"]",
      ),
      cylinder(
        2,
        "\{bore}",
        "30",
        "\"operation\":\"cut\",\"body_names\":[\"Hub\"]",
      ),
      "{\"id\":3,\"name\":\"Cylinder3\",\"type\":\"cylinder\",\"base\":[-50,0,25],\"axis\":[1,0,0],\"radius\":\"1\",\"height\":\"100\",\"operation\":\"cut\",\"body_names\":[\"Hub\"]}",
    ].join(","),
  )
}

///|
test "a bore with a hole in it moves in where it was picked, and the hole stays open" {
  // The tips of the hub's teeth.
  let r = 11.7
  // The same part bored that small to begin with.
  let small = pierced(r)
  inserted(small, straight({ "bore_face": [r, 0, 5], "length": 30 })) |> ignore
  let wide = pierced(13.0)
  inserted(wide, straight({ "bore_face": [13, 0, 5], "length": 30 })) |> ignore
  close(volumes(wide)[0], volumes(small)[0])
  // A point in the mouth of the hole is on no face.
  let why = refused_spline(
    pierced(13.0),
    straight({ "bore_face": [13, 0, 25], "length": 30 }),
  )
  assert_true(
    why.contains(
      "could not be moved in that far (invalid input: no face at [13, 0, 25]): give the bore that diameter where it is made",
    ),
  )
}
