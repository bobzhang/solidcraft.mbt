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

///|
test "the same on a tilted cylinder's rim, where it is narrower still, and not on an upright one's" {
  let said = (axis : @values.Vec3, second : Double) => {
    let axis = axis.scale(1.0 / axis.len())
    let base = @values.vec3(1.0, 2.0, 3.0)
    let body = @primitives.make_cylinder(base, axis, 6.0, 10.0).brep
    let across = axis.cross(@values.vec3(0.3, 0.5, 0.81))
    let picked = base + axis.scale(10.0) + across.scale(6.0 / across.len())
    chamfer(body, EdgePicks::at([picked]), 0.02, side=Distance(second)).warning
  }
  assert_eq(said(@values.vec3(0.3, 0.5, 0.9), 0.01), THIN_ON_A_CONE_NOTE)
  assert_eq(said(@values.vec3(0.3, 0.5, 0.9), 0.015), "")
  assert_eq(said(@values.vec3(0.0, 0.0, 1.0), 0.01), "")
}
