// Cope templates as files. From `crates/engine/src/cmd/frame_tests.rs`; left out: undo, the saved cache, `path` and
// a seam as an expression, which are the caller's here.

///|
test "cope_export_labels_units_and_layers" {
  let made = coped_joint("40", @values.vec3(0.0, 1.0, 0.0)).cope_template(
    "Tube",
    false,
    tolerance=0.05,
  )
  for
    marker in [
      "$INSUNITS", "CUT_PROFILE", "SCALE_CHECK", "100 mm", "keep +Y", "Tube", "start end",
    ] {
    assert_true(made.dxf.contains(marker))
  }
  assert_eq(made.outer_diameter, 40.0)
  assert_true((made.circumference - @values.TAU * 20.0).abs() < 1.0e-9)
  // the cut's far point runs a tube's radius in, its near one nowhere (equal tubes, square)
  let mut far = 0.0
  for p in made.profile {
    far = fmax(far, p.1)
  }
  assert_true((far - 20.0).abs() < 1.0e-3)
}

///|
test "cope_export_refuses_what_the_original_refuses" {
  let model = coped_joint("60", @values.vec3(0.0, 1.0, 0.0))
  let why = (member_ : String, at_end : Bool, seam : Double, tolerance : Double) => {
    try model.cope_template(member_, at_end, seam~, tolerance~) catch {
      e => e.message()
    } noraise {
      _ => "made"
    }
  }
  let range = "seam must be a finite angle within +/-1e6 rad; tolerance must be 0.001..1 mm"
  assert_eq(
    why("Tube", true, 0.0, 0.05),
    "this member end has no retained cope",
  )
  assert_eq(why("Tube", false, 0.0, 0.0), range)
  assert_eq(why("Tube", false, 1.0e300, 0.05), range)
  assert_true(why("Tube", false, 0.0, 0.001).contains("increase tolerance"))
  assert_eq(why("Nope", false, 0.0, 0.05), "unknown member `Nope`")
  assert_eq(why("Tube", false, 0.0, 0.05), "made")
}
