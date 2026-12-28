// Fair Surface as a step: the refusals of crates/engine/tests/unit/schema/surface_tests.rs that a
// design can hold, and the note of crates/doc/src/eval_surface.rs.

///|
fn fair_step(body : String, more : String) -> String {
  "{\"id\":50,\"name\":\"Fair\",\"type\":\"surface_fair\",\"body\":\"\{body}\"\{more}}"
}

///|
fn fair_shell(step : String) -> Array[String] {
  [
    spline_sketch(1, level(0.0), [
      (0.0, 0.0),
      (6.0, 4.0),
      (11.0, -3.0),
      (17.0, 4.0),
      (24.0, 0.0),
      (30.0, 3.0),
    ]),
    spline_sketch(2, level(20.0), [
      (0.0, 0.0),
      (6.0, 1.0),
      (12.0, 2.0),
      (17.0, -4.0),
      (24.0, 3.0),
      (30.0, 0.0),
    ]),
    lofted(3, 1, 2, "Shell"),
    step,
  ]
}

///|
test "fairing a step moves no edge and says how much it did" {
  let steps = [
    ..lens_steps(),
    fair_step(
      "Lens", ",\"faces\":[[70,8,10]],\"tolerance\":\"5\",\"iterations\":4,\"keep_edges\":false",
    ),
  ]
  let before = rebuilt_design(lens_steps())
  let model = rebuilt_design(steps)
  all_made(model)
  let features = model.features()
  let notes = features[features.length() - 1].notes
  assert_true(notes is [note] && note.has_prefix("faired 1 face(s): energy "))
  guard body_named(model, "Lens").shape.brep is Some(after) else {
    fail("no record")
  }
  guard body_named(before, "Lens").shape.brep is Some(old) else {
    fail("no record")
  }
  assert_true(after.edges == old.edges)
  assert_eq(body_face_names(model, "Lens"), body_face_names(before, "Lens"))
}

///|
test "what a fairing refuses" {
  let why = more => why_refused(fair_shell(fair_step("Shell", more)))
  assert_eq(
    why(",\"tolerance\":\"0\""),
    "invalid input: the fairing tolerance 0 must be a positive number of mm",
  )
  assert_true(why(",\"tolerance\":\"1\",\"strength\":2").contains("strength"))
  assert_true(why(",\"tolerance\":\"1\",\"strength\":0").contains("strength"))
  assert_true(
    why(",\"tolerance\":\"1\",\"iterations\":0").contains("iteration"),
  )
  assert_true(
    why(",\"tolerance\":\"1\",\"iterations\":1001").contains("iteration"),
  )
  assert_eq(
    why(",\"tolerance\":\"1\",\"faces\":[[99,99,99]]"),
    "Fair: no face of Shell at [99, 99, 99]",
  )
  assert_true(
    why_refused([
      "{\"id\":1,\"name\":\"B\",\"type\":\"box\",\"length\":\"10\",\"width\":\"10\",\"height\":\"10\",\"corner\":[0,0,0],\"operation\":\"new_body\",\"body_names\":[\"B\"]}",
      fair_step("B", ",\"tolerance\":\"1\""),
    ]).contains("is not a B-spline face"),
  )
}
