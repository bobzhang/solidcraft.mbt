// New in this port: the note on narrow chamfers with two distances beside a cone.

///|
/// What a boss of radius 6 with its rim chamfered by 1.1 says of a second chamfer on the edge of
/// the flat face, and what that takes off.
fn second_chamfer(first : Double, second : Double) -> (String, Double) raise {
  let body = @primitives.make_cylinder(
      @values.vec3(0.0, 0.0, 0.0),
      @values.vec3(0.0, 0.0, 1.0),
      6.0,
      10.0,
    ).brep
  let picks = @values.vec3
  let cone = chamfer(body, EdgePicks::at([picks(0.0, 6.0, 10.0)]), 1.1).body
  let made = chamfer(
    cone,
    EdgePicks::at([picks(0.0, 4.9, 10.0)]),
    first,
    side=Distance(second),
  )
  (made.warning, measure(cone).0 - measure(made.body).0)
}

///|
test "a narrow chamfer with two distances beside a cone says SolidCraft's may be wider" {
  // (the app takes off 0.055320; this is the section turned about the axis)
  let (said, off) = second_chamfer(0.09, 0.056)
  assert_eq(said, THIN_ON_A_CONE_NOTE)
  assert_true((off - 0.054673).abs() < 1.0e-6)
}

///|
test "wider ones and those with equal distances are as the app's, without a word" {
  for
    c in [(0.1, 0.098, 0.106451), (0.3, 0.1, 0.321458), (0.05, 0.05, 0.027186)] {
    let (said, off) = second_chamfer(c.0, c.1)
    assert_eq(said, "")
    assert_true((off - c.2).abs() < 1.0e-6)
  }
}
