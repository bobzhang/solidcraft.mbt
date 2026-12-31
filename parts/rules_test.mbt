// The rules that SolidCraft's own tests hold the parts to, ported from crates/engine/src/cmd/
// parts.rs.

///|
fn put(model : @build.Model, text : String) -> @parts.Inserted raise {
  @parts.insert(model, @components.Active::design(), asked(text))
}

///|
fn refused(model : @build.Model, text : String) -> String {
  try put(model, text) catch {
    e => @timeline.said(e)
  } noraise {
    _ => ""
  }
}

///|
test "a soft washer under a high class screw is told of, whichever comes last" {
  for class in ["10.9", "12.9"] {
    let model = @build.Model::open(@utf8.encode(blank()))
    let washer = put(
      model, "{\"family\":\"washer_narrow\",\"size\":\"M6\",\"hardness_class\":\"200 HV\",\"point\":[0,0,0]}",
    )
    assert_eq(washer.warnings, [])
    let screw = put(
      model,
      "{\"family\":\"socket_head_cap_screw\",\"size\":\"M6\",\"length\":20,\"property_class\":\"\{class}\",\"point\":[0,0,1.6]}",
    )
    assert_eq(screw.property_class, Some(class))
    guard screw.warnings is [text] else { fail("no warning") }
    for word in ["Narrow Washer M6", "200 HV", class, "300 HV"] {
      assert_true(text.contains(word), msg=text)
    }
    let model = @build.Model::open(@utf8.encode(blank()))
    put(
      model,
      "{\"family\":\"hex_bolt\",\"size\":\"M6\",\"length\":20,\"property_class\":\"\{class}\",\"point\":[0,0,2]}",
    )
    |> ignore
    let washer = put(
      model, "{\"family\":\"washer\",\"size\":\"M6\",\"hardness_class\":\"200 HV\",\"point\":[0,0,0.4]}",
    )
    assert_eq(washer.warnings.length(), 1)
    assert_eq(washer.hardness_class, Some("200 HV"))
  }
}

///|
test "no warning for a hard washer, a lower class, or a washer elsewhere" {
  let screw = (class : String) => {
    "{\"family\":\"socket_head_cap_screw\",\"size\":\"M6\",\"length\":20\{class},\"point\":[0,0,1.6]}"
  }
  let high = ",\"property_class\":\"12.9\""
  let soft = ",\"hardness_class\":\"200 HV\""
  let cases : Array[(String, String, String)] = [
    (",\"hardness_class\":\"300 HV\"", "[0,0,0]", high),
    (",\"hardness_class\":\"380 HV\"", "[0,0,0]", high),
    ("", "[0,0,0]", high),
    (soft, "[0,0,0]", ",\"property_class\":\"8.8\""),
    (soft, "[0,0,0]", ""),
    (soft, "[30,0,0]", high),
    (soft, "[0,0,-30]", high),
  ]
  for row in cases {
    let (hardness, point, class) = row
    let model = @build.Model::open(@utf8.encode(blank()))
    put(
      model,
      "{\"family\":\"washer\",\"size\":\"M6\"\{hardness},\"point\":\{point}}",
    )
    |> ignore
    assert_eq(put(model, screw(class)).warnings, [], msg="\{hardness} \{point}")
  }
}

///|
test "classes and materials that a family does not come in are refused" {
  let model = @build.Model::open(@utf8.encode(blank()))
  let before = @utf8.decode(model.design.save())
  for
    text in [
      "{\"family\":\"washer\",\"size\":\"M6\",\"hardness_class\":\"250 HV\"}", "{\"family\":\"washer\",\"size\":\"M6\",\"hardness_class\":300}",
      "{\"family\":\"washer_gost\",\"size\":\"M6\",\"hardness_class\":\"300 HV\"}",
      "{\"family\":\"hex_nut\",\"size\":\"M6\",\"hardness_class\":\"300 HV\"}", "{\"family\":\"washer\",\"size\":\"M6\",\"property_class\":\"10.9\"}",
      "{\"family\":\"hex_bolt\",\"size\":\"M6\",\"property_class\":\"11.9\"}", "{\"family\":\"socket_head_cap_screw\",\"size\":\"M3\",\"grade\":\"Titanium\"}",
      "{\"family\":\"dowel_pin\",\"size\":\"4\",\"grade\":\"8.8\"}", "{\"family\":\"bearing\",\"size\":\"608\",\"grade\":\"A2\"}",
      "{\"family\":\"hex_nut\",\"size\":\"M6\",\"grade\":8.8}", "{\"family\":\"hex_nut\",\"size\":\"M7\"}",
    ] {
    assert_true(refused(model, text) != "", msg=text)
  }
  let why = refused(
    model, "{\"family\":\"hex_cap_screw_inch\",\"size\":\"1/2-13 UNC\",\"property_class\":\"8.8\"}",
  )
  assert_true(why.contains("ISO 898-1") && why.contains("inch parts have none"))
  assert_eq(@utf8.decode(model.design.save()), before)
}

///|
test "placements that can't be are refused, and which one" {
  let model = @build.Model::open(@utf8.encode(blank()))
  let before = @utf8.decode(model.design.save())
  let one = "\"placements\":[{\"point\":[0,0,0]}]"
  let many = Array::make(1001, "{\"point\":[0,0,0]}").join(",")
  let cases : Array[(String, String)] = [
    ("\{one},\"at\":[0,0,0]", "not both"),
    ("\{one},\"point\":[0,0,0]", "not both"),
    ("\{one},\"direction\":[1,0,0]", "its own direction"),
    ("\"placements\":[]", "placements"),
    ("\"placements\":[\{many}]", "1000"),
    (
      "\"placements\":[{\"point\":[0,0,0]},{\"direction\":[0,0,1]}]", "placements[1]",
    ),
    ("\"placements\":[{\"point\":[0,0,0],\"roll\":1}]", "roll"),
    (
      "\"placements\":[{\"point\":[0,0,0],\"matrix\":[1,0,0,0,0,1,0,0,0,0,1,0]}]",
      "matrix",
    ),
    ("\"placements\":[{\"point\":[0,0,0],\"direction\":[0,0,0]}]", "direction"),
    (
      "\"placements\":[{\"point\":[0,0,0],\"direction\":[0,0,1],\"x_axis\":[0,0,-3]}]",
      "x_axis",
    ),
    ("\"placements\":[{\"matrix\":[2,0,0,0,0,1,0,0,0,0,1,0]}]", "placements[0]"),
    ("\{one},\"parent\":\"Nowhere\"", "Nowhere"),
  ]
  for row in cases {
    let (extra, says) = row
    let why = refused(
      model,
      "{\"family\":\"socket_head_cap_screw\",\"size\":\"M6\",\"length\":20,\{extra}}",
    )
    assert_true(why.contains(says), msg="\{says}: \{why}")
  }
  assert_eq(@utf8.decode(model.design.save()), before)
}

///|
/// A plate with a countersunk hole in the middle.
fn sunk(bore : String, wide : String) -> String {
  let plate = "{\"id\":1,\"name\":\"Box1\",\"type\":\"box\",\"corner\":[0,0,0],\"length\":\"40\",\"width\":\"30\",\"height\":\"10\",\"operation\":\"new_body\",\"body_names\":[\"Plate\"]}"
  let hole = "{\"id\":2,\"name\":\"Hole1\",\"type\":\"hole\",\"suppressed\":false,\"position\":[20,15,10],\"direction\":[0,0,-1],\"diameter\":\"\{bore}\",\"hole\":{\"type\":\"countersink\",\"cs_diameter\":\"\{wide}\",\"cs_angle\":\"90 deg\"},\"participants\":[\"Plate\"]}"
  "{\"format\":\"solidcraft/99\",\"name\":\"T\",\"units\":\"mm\",\"next_id\":3,\"params\":[],\"features\":[\{plate},\{hole}]}"
}

///|
/// The bottom and the top of the last part.
fn span(model : @build.Model) -> (Double, Double) raise {
  guard model.bodies().last() is Some(body) &&
    body.bounds() is Some((low, high)) else {
    fail("no part")
  }
  (low.z, high.z)
}

///|
test "a resized countersunk screw sits as one put in at its new size" {
  let cases : Array[
    (String, String, String, String, String, Double, Double, String),
  ] = [
    (
      "countersunk_socket_screw", "6.6", "13.44", "[23.3,15,6.4]", "M5", 8.88, 10.0,
      "M6",
    ),
    (
      "countersunk_socket_screw", "6.8", "17.92", "[23.4,15,4.3]", "M6", @double.not_a_number,
      10.0, "M8",
    ),
    ("wood_screw", "4.5", "9", "[23.5,15,9]", "4", 9.70, 9.18, "3.5"),
  ]
  for row in cases {
    let (family, bore, wide, at, first, first_top, second_top, second) = row
    let seated = (size : String) => {
      let model = @build.Model::open(@utf8.encode(sunk(bore, wide)))
      let r = put(
        model,
        "{\"family\":\"\{family}\",\"size\":\"\{size}\",\"length\":30,\"at\":\{at}}",
      )
      assert_eq(r.joints.length(), 1)
      (model, r.component)
    }
    let close = (a : (Double, Double), b : (Double, Double)) => {
      (a.0 - b.0).abs() < 1.0e-6 && (a.1 - b.1).abs() < 1.0e-6
    }
    let (model, part) = seated(first)
    let had = span(model)
    let want = span(seated(second).0)
    assert_true(first_top.is_nan() || (had.1 - first_top).abs() < 0.02)
    assert_true((want.1 - second_top).abs() < 0.02, msg="\{family} \{want.1}")
    let to = (size : String, length : Int32) => {
      @parts.resize(
        model,
        asked(
          "{\"component\":\{part},\"size\":\"\{size}\",\"length\":\{length}}",
        ),
      )
      |> ignore
      span(model)
    }
    assert_true(close(to(second, 30), want))
    assert_true(close(to(first, 30), had))
    assert_true(close(to(first, 25), (had.1 - 25.0, had.1)))
  }
}

///|
test "what a change of size leaves out is told" {
  let model = @build.Model::open(@utf8.encode(blank()))
  let part = put(
      model, "{\"family\":\"socket_head_cap_screw\",\"size\":\"M6\",\"length\":20}",
    ).component
  let to = (text : String) => {
    @parts.resize(model, asked("{\"component\":\{part},\{text}}"))
  }
  // A size that isn't text is no size, as in SolidCraft.
  let r = to("\"size\":8")
  assert_eq((r.size, r.name, r.length), ("M6", "SHCS M6x20", Some(20.0)))
  assert_eq(r.warnings, ["`size` must be text: the size stays M6"])
  assert_eq(to("\"size\":\"M8\"").warnings, [])
  // A shank shorter than its chamfer has no wall for a thread to be noted on.
  let r = to("\"size\":\"M6\",\"length\":0.001")
  guard r.warnings is [why] else { fail("no word on the thread") }
  assert_eq(why, "the part has no thread: no cylindrical face there")
}
