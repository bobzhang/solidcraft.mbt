// Rotate steps of frame members. The tests are `crates/engine/src/cmd/frame_tests.rs`'s, by their
// names and with their numbers; its brace is a member between two points here, since its sketch in space
// makes the same one.

///|
/// A tube 40 × 40 × 3 on the sloped line (0, 0, 0)–(300, 0, 300), the features around it given.
fn brace(
  before~ : Array[String] = [],
  after~ : Array[String] = [],
  anchor~ : String = "origin",
  marker? : Int32,
  params~ : String = "",
) -> Model raise {
  let frame = "{\"id\":2,\"name\":\"Brace member\",\"type\":\"frame_member\",\"suppressed\":false,\"profile\":{\"source\":\"library\",\"profile\":\{frame_square}},\"section_face_order\":true,\"anchor\":\"\{anchor}\",\"body_name\":\"Brace\",\"pairs\":[{\"id\":\"pair1\",\"a\":{\"type\":\"point\",\"p\":[0,0,0]},\"b\":{\"type\":\"point\",\"p\":[300,0,300]}}],\"next_pair\":2}"
  let features = [..before, frame, ..after].join(",")
  let rolled = match marker {
    Some(n) => ",\"marker\":\{n}"
    None => ""
  }
  Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":9\{rolled},\"params\":[\{params}],\"features\":[\{features}]}",
    ),
  )
}

///|
fn turn_of(
  id : Int32,
  angle : String,
  line~ : String = "pair1",
  suppressed~ : Bool = false,
) -> String {
  "{\"id\":\{id},\"name\":\"Rotate\{id}\",\"type\":\"frame_member_turn\",\"suppressed\":\{suppressed},\"member\":{\"feature\":2,\"line\":\"\{line}\"},\"angle\":\"\{angle}\"}"
}

///|
fn brace_measured(model : Model) -> (Double, Box, @values.Vec3) raise {
  guard model.own_bodies() is [b] else { fail("not one body") }
  let (volume, box) = fit_measure(b.shape)
  (volume, box, stock_mass(brep_of(b.shape)).1)
}

///|
fn same_box(a : Box, b : Box) -> Bool {
  close3(a.lo, b.lo.x, b.lo.y, b.lo.z) && close3(a.hi, b.hi.x, b.hi.y, b.hi.z)
}

///|
fn step_fails(model : Model, at : Int32, why : String) -> Unit raise {
  match model.features()[at].outcome {
    Failed(said) => if !said.contains(why) { fail(said) }
    _ => fail("not refused with \{why}")
  }
}

///|
test "a_rotate_step_turns_its_member_about_the_profile_centre" {
  for anchor in ["origin", "bottom_left"] {
    let flat = brace_measured(brace(anchor~))
    let model = brace(anchor~, after=[turn_of(3, "45 deg")])
    assert_true(model.features()[1].outcome is Made)
    let turned = brace_measured(model)
    fit_same(flat.1.hi.y - flat.1.lo.y, 40.0)
    fit_same(turned.1.hi.y - turned.1.lo.y, 40.0 * 2.0.sqrt())
    fit_same(turned.0, flat.0)
    assert_true(close3(turned.2, flat.2.x, flat.2.y, flat.2.z))
  }
}

///|
test "rotate_follows_suppress_marker_and_later_steps" {
  let flat = brace_measured(brace()).1
  let at = (angle : String) => {
    brace_measured(brace(after=[turn_of(3, angle)])).1
  }
  let turned = at("45 deg")
  assert_true(!same_box(turned, flat))
  assert_true(same_box(at("0 deg"), flat))
  // suppressed, and rolled back before the step
  assert_true(
    same_box(
      brace_measured(brace(after=[turn_of(3, "45 deg", suppressed=true)])).1,
      flat,
    ),
  )
  assert_true(
    same_box(
      brace_measured(brace(after=[turn_of(3, "45 deg")], marker=1)).1,
      flat,
    ),
  )
  // the later step wins; one whose angle fails leaves the earlier one standing
  assert_true(
    same_box(
      brace_measured(brace(after=[turn_of(3, "20 deg"), turn_of(4, "45 deg")])).1,
      turned,
    ),
  )
  let broken = brace(after=[turn_of(3, "20 deg"), turn_of(4, "nope")])
  assert_true(same_box(brace_measured(broken).1, at("20 deg")))
  step_fails(broken, 2, "unknown parameter `nope`")
}

///|
test "a_rotate_angle_parameter_drives_the_turn" {
  let params = "{\"name\":\"tilt\",\"expr\":\"20 deg\",\"unit\":\"deg\",\"model\":false}"
  let model = brace(after=[turn_of(3, "tilt")], params~)
  assert_true(
    same_box(
      brace_measured(model).1,
      brace_measured(brace(after=[turn_of(3, "20 deg")])).1,
    ),
  )
  model.set_parameter("tilt", "40 deg") |> ignore
  assert_true(
    same_box(
      brace_measured(model).1,
      brace_measured(brace(after=[turn_of(3, "40 deg")])).1,
    ),
  )
}

///|
test "a_rotate_step_reports_what_is_wrong_and_the_frame_builds" {
  let flat = brace_measured(brace()).1
  let early = brace(before=[turn_of(3, "45 deg")])
  step_fails(early, 0, "Its frame member must come earlier in the timeline")
  assert_true(same_box(brace_measured(early).1, flat))
  let lost = brace(after=[turn_of(3, "45 deg", line="nope")])
  step_fails(lost, 1, "Line `nope` of its frame member is gone")
  for bad in ["1 / 0 * 1 deg", "45 mm", "nope"] {
    let model = brace(after=[turn_of(3, bad)])
    step_fails(model, 1, "")
    assert_true(model.features()[0].outcome is Made)
    assert_true(same_box(brace_measured(model).1, flat))
  }
}
