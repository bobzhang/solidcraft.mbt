// New in this port, not ported: a post's foot where the wall's seam is near an arm, with the
// numbers SolidCraft's own app gives for the same designs.

///|
test "a chamfer past a seam near the end of its edge" {
  let body = post_and_arm((9.6, 29.6), (45.8, 3.92, 18.0))
  let picks = at_points([(0.0, -9.6, 0.0)])
  let made = chamfer(body, picks, 3.9, tangent_chain=true)
  measures("a", made.body, 13382.8950289865, 4143.41895201809, 4.0e-9)
  assert_eq(counted(made.body), (8, 18, 12))
  assert_eq(made.faces.iter().filter(f => f is Blend(_)).count(), 1)
  let body = post_and_arm((9.8, 19.7), (30.2, 4.53, 9.3))
  let picks = at_points([(0.0, -9.8, 0.0)])
  let made = chamfer(body, picks, 3.1, tangent_chain=true).body
  measures("b", made, 7474.29766077603, 2493.22551695136, 4.0e-9)
  assert_eq(counted(made), (8, 18, 12))
}

///|
test "the widest gap between runs on a circle" {
  let gap = (runs : Array[(Double, Double)]) => widest_gap(runs, 4.0)
  assert_true(gap([(0.0, 1.0), (1.0, 3.0)]) is Some((3.0, 4.0)))
  assert_true(gap([(3.5, 5.0), (1.5, 2.0)]) is Some((2.0, 3.5)))
  assert_true(gap([(0.0, 4.0)]) is None)
}
