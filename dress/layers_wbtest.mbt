// New in this port, not ported: rounds of the valleys beside a boss's own chamfer, with the
// numbers SolidCraft's own app gives for the same designs.

///|
/// The example round_pieces_swept_under_a_degree before its rounds: an arm as high as the
/// chamfer round the post's foot, its lower edges cut at 30 degrees.
fn round_pieces() -> @brep.Brep raise {
  let body = armed((22.5, 30.0), (110.0, 9.0, 7.5), 7.5)
  let edges = at_points([(61.0, -9.0, 0.0), (61.0, 9.0, 0.0)])
  chamfer(body, edges, 7.5, side=Angle(PI / 6.0)).body
}

///|
test "a cone that two chamfers run into stays one face" {
  let body = round_pieces()
  measures("chamfered", body, 53539.065837879, 10760.3862918, 4.0e-9)
  assert_eq(counted(body), (8, 16, 10))
  assert_eq(body.faces.iter().filter(f => f.surface is Cone(..)).count(), 1)
}

///|
test "rounds from a cone to the flats that cut it, wider than they are high" {
  let body = round_pieces()
  let one = at_points([(17.4522107625, -6.8297390306, 3.7409977353)])
  let made = fillet(body, one, 13.0).body
  measures("one", made, 53584.46019739, 10764.4105472, 4.0e-9)
  assert_eq(counted(made), (9, 19, 12))
  let other = at_points([(17.4522107625, 6.8297390306, 3.7409977353)])
  let made = fillet(made, other, 13.0).body
  measures("two", made, 53629.8545569, 10768.4348056, 4.0e-9)
  assert_eq(counted(made), (10, 22, 14))
}
