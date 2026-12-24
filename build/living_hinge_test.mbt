// Living hinges in designs. Ported from `crates/engine/tests/unit/cmd/living_hinge_tests.rs` and
// `crates/doc/src/living_hinge_tests.rs`, as the features their commands save.

///|
/// A plate 120 x 80 x 3 with a hinge over the area, its slots 20 long.
fn hinged(
  area : (Double, Double, Double, Double),
  rest : String,
) -> @build.Model raise {
  opened([
    boxed(1, "Wall", "0,0,0", "120 80 3"),
    rectangles(2, "3", [area]),
    step_of(
      3,
      "living_hinge",
      "\"sketch\":2,\"profiles\":{\"type\":\"all\"}," +
      with_rest(
        [("slot_length", "20"), ("bridge", "3"), ("row_spacing", "1.5")],
        rest,
      ),
    ),
  ])
}

///|
test "a living hinge cuts what the original says" {
  let band = (40.0, 0.0, 80.0, 80.0)
  let model = hinged(band, "\"angle\":\"90 deg\",\"targets\":[\"Wall\"]")
  made(model, 2)
  assert_eq(model.features()[2].notes, [])
  let got = volume(body(model, "Wall"))
  assert_true((got - 27737.685930).abs() < 1.0e-5)
  // 95 slots: 67 whole ones of four walls and 28 of three that run out.
  assert_eq(
    body(model, "Wall").shape.faces.length() >= 6 + 67 * 4 + 28 * 3,
    true,
  )
}

///|
test "a living hinge says what keeps its plate from bending" {
  let band = (40.0, 0.0, 80.0, 80.0)
  let turned = "\"angle\":\"90 deg\""
  let told = (area : (Double, Double, Double, Double), rest : String) => {
    let model = hinged(area, rest)
    made(model, 2)
    model.features()[2].notes.join(" ")
  }
  for clip in ["whole", "shorten"] {
    let said = told(band, turned + ",\"clip\":\"\{clip}\"")
    assert_true(said.contains("stop short of the plate's edge where 28 would"))
  }
  assert_eq(told((40.0, 10.0, 80.0, 70.0), turned + ",\"clip\":\"whole\""), "")
  let said = told(band, turned + ",\"bridge\":\"20\"")
  assert_true(said.contains("no longer than the bridges"))
}

///|
test "living hinges that cannot be are refused with the reason" {
  let band = (40.0, 0.0, 80.0, 80.0)
  for
    case in [
      ("\"slot_length\":\"0.1\"", "slot_length must exceed slot_width"),
      ("\"row_spacing\":\"0.2\"", "row_spacing must exceed slot_width"),
      ("\"bridge\":\"0\"", "bridge must be at least 0.001 mm"),
      ("\"slot_width\":\"0\"", "slot_width must be at least 0.001 mm"),
      ("\"margin\":\"-1\"", "margin must not be negative"),
      (
        "\"slot_length\":\"2\",\"bridge\":\"1\",\"row_spacing\":\"0.5\"", "slots, more than the 500 a living hinge cuts",
      ),
    ] {
    let text = reason(hinged(band, case.0), 2)
    assert_true(text.contains(case.1), msg="\{case.0}: \{text}")
  }
  let beside = reason(hinged((200.0, 0.0, 240.0, 20.0), "\"margin\":\"0\""), 2)
  assert_true(beside.to_lower().contains("no slot fits in the area"))
}

///|
/// How many faces a hinge leaves on the plate `Wall` with other plates about.
fn hinge_faces(others : Array[String]) -> Int32 raise {
  let n = others.length() + 2
  let model = opened(
    [
      boxed(1, "Wall", "0,0,-3", "100 60 3"),
      ..others,
      rectangles(n, "0", [(30, 20, 70, 40)]),
      step_of(
        n + 1,
        "living_hinge",
        "\"sketch\":\{n},\"profiles\":{\"type\":\"all\"},\"slot_length\":\"10\",\"bridge\":\"3\",\"row_spacing\":\"2\"",
      ),
    ],
  )
  made(model, n)
  assert_eq(model.own_bodies().length(), n - 1)
  body(model, "Wall").shape.faces.length()
}

///|
test "plates under one another or apart are cut as one alone is" {
  let one = hinge_faces([])
  assert_true(one > 6)
  assert_eq(hinge_faces([boxed(2, "Under", "0,0,-6", "100 60 3")]), one)
  assert_eq(hinge_faces([boxed(2, "Far", "200,0,0", "100 60 3")]), one)
}

///|
test "a hinge on a chamfered plate reads its flat faces and says so" {
  let model = opened([
    boxed(1, "Wall", "0,0,-3", "100 60 3"),
    step_of(2, "chamfer", "\"edges\":[[50,0,0]],\"distance\":\"1\""),
    rectangles(3, "0", [(30, 20, 70, 40)]),
    step_of(
      4, "living_hinge", "\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"slot_length\":\"10\",\"bridge\":\"3\",\"row_spacing\":\"2\"",
    ),
  ])
  made(model, 3)
  assert_true(
    model.features()[3].notes.any(n => {
      n.contains("neither flat nor square to the sketch")
    }),
  )
}
