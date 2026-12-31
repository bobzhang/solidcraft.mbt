// New in this port, not ported: tests of foot_profile.mbt.

///|
test "a chamfer at a post's foot that is larger than the rounds beside it" {
  // f482095, with the app's volume, area and counts
  let post = @primitives.make_box(v3(10.0, 10.0, 5.0), v3(11.0, 13.0, 8.0)).brep
  let body = with_pin(block_of(36.0, 36.0, 6.0), post, Union)
  let round = fillet(
    body,
    at_points([(15.5, 23.0, 6.0), (15.5, 10.0, 6.0)]),
    1.7,
  )
  let made = chamfer(round.body, at_points([(10.0, 16.5, 6.0)]), 2.0)
  measures("f482095", made.body, 8818.654171022526, 3764.3841346576005, 2.0e-9)
  assert_eq(counted(made.body), (14, 33, 22))
}

///|
test "a chamfer at a post's foot that passes a round at one end only, or slantwise" {
  let post = @primitives.make_box(v3(10.0, 10.0, 5.0), v3(11.0, 13.0, 8.0)).brep
  let body = with_pin(block_of(36.0, 36.0, 6.0), post, Union)
  let foot = at_points([(10.0, 16.5, 6.0)])
  let one = fillet(body, at_points([(15.5, 23.0, 6.0)]), 1.7)
  refused_too_large(() => chamfer(one.body, foot, 2.0))
  let both = fillet(
    body,
    at_points([(15.5, 23.0, 6.0), (15.5, 10.0, 6.0)]),
    1.7,
  )
  refused_too_large(() => chamfer(both.body, foot, 2.0, side=Angle(PI / 3.0)))
}
