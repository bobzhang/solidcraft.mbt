// The rules that SolidCraft's own tests hold the parts to, ported from crates/engine/src/cmd/
// parts.rs and fastener_stack.rs.

///|
/// What is under a screw at the top of layers given as (from, to, diameter), of threads of 6 mm
/// and 1 mm pitch, 1.5 diameters deep.
fn under(
  layers : Array[(Double, Double, Double)],
) -> (Fit, Result[Need, String]) {
  let reaches : Array[Reach] = layers.map(l => { from: l.0, to: l.1, d: l.2, })
  let fit = Fit::of(reaches, 6.0, None)
  let rules : LengthRules = { engagement: 1.5, washer: 0.0, through: false, }
  (fit, fit.need(0.0, 6.0, 1.0, None, rules))
}

///|
fn near(a : Double, b : Double) -> Bool {
  (a - b).abs() < 1.0e-9
}

///|
test "a thin tapped plate between plain ones holds over its own thickness" {
  let (fit, need) = under([(0.0, 5.0, 6.6), (5.0, 8.0, 5.0), (8.0, 13.0, 6.6)])
  assert_true(fit.tapped)
  assert_true(
    near(fit.grip, 5.0) && near(fit.tapped_end, 8.0) && near(fit.end, 13.0),
  )
  guard need is Ok(need) else { fail("no length") }
  assert_true(near(need.low, 8.0) && near(need.grip, 5.0))
}

///|
test "a thick tapped layer holds as deep as is asked" {
  let (fit, need) = under([(0.0, 5.0, 6.6), (5.0, 25.0, 5.0)])
  assert_true(near(fit.tapped_end, 25.0))
  guard need is Ok(need) else { fail("no length") }
  assert_true(near(need.low, 14.0))
}

///|
test "holes with no tapped layer end where the last one ends" {
  let (fit, need) = under([(0.0, 5.0, 6.6), (5.0, 9.0, 6.6)])
  assert_false(fit.tapped)
  assert_true(near(fit.tapped_end, 9.0) && near(fit.grip, 9.0))
  assert_true(need is Err(_))
}

///|
test "a hole gives the size it was drilled for" {
  let cases : Array[(String, Double, String?)] = [
    ("socket_head_cap_screw", 2.5, Some("M3")),
    ("socket_head_cap_screw", 6.8, Some("M8")),
    ("socket_head_cap_screw", 10.2, Some("M12")),
    ("socket_head_cap_screw", 6.6468, Some("M8")),
    ("socket_head_cap_screw", 1.6, Some("M2")),
    ("socket_head_cap_screw", 3.2, Some("M3")),
    ("socket_head_cap_screw", 3.4, Some("M3")),
    ("socket_head_cap_screw", 4.5, Some("M4")),
    ("socket_head_cap_screw", 5.3, Some("M5")),
    ("socket_head_cap_screw", 6.4, Some("M6")),
    ("socket_head_cap_screw", 8.4, Some("M8")),
    ("socket_head_cap_screw", 0.5, None),
    ("dowel_pin", 4.0, Some("4")),
    ("dowel_pin", 4.1, Some("4")),
    ("dowel_pin", 3.0, Some("3")),
    ("washer", 3.2, None),
    ("bearing", 8.0, None),
    ("tee_nut", 5.6, Some("M4")),
    ("tee_nut", 6.5, Some("M5")),
    ("tee_nut", 7.7, Some("M6")),
    ("tee_nut", 8.0, Some("M6")),
    ("tee_nut", 10.0, Some("M8")),
    ("tee_nut", 12.0, Some("M10")),
    ("tee_nut", 5.0, None),
    ("wood_screw", 3.0, Some("3")),
    ("wood_screw", 4.0, Some("4")),
    ("wood_screw", 4.2, Some("4")),
    ("wood_screw", 6.5, Some("6")),
    ("wood_screw", 2.5, None),
  ]
  for row in cases {
    let (family, hole, size) = row
    assert_eq(size_in_hole(family, hole, None), size, msg="\{family} \{hole}")
  }
}

///|
test "inch lengths are fractions" {
  let inch = "hex_cap_screw_inch"
  assert_eq(length_label(inch, 1.5 * 25.4), Some("1-1/2 in"))
  assert_eq(length_label(inch, 0.75 * 25.4), Some("3/4 in"))
  assert_eq(length_label(inch, 8.0 * 25.4), Some("8 in"))
  assert_eq(length_label(inch, 20.0), None)
  assert_eq(length_label("socket_head_cap_screw", 25.4), None)
  for bad in [@double.not_a_number, @double.infinity, -25.4, 0.0, 1.0e300] {
    assert_eq(length_label(inch, bad), None)
  }
}
