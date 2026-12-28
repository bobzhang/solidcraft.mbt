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

///|
test "a chamfer round nearly all of a post, past a seam beside its bar" {
  let body = post_and_arm((23.9, 25.7), (70.6, 7.6, 11.8))
  let picks = at_points([(-23.9, 0.0, 0.0)])
  // by formula
  let made = chamfer(body, picks, 10.7, tangent_chain=true).body
  assert_eq(counted(made), (8, 18, 12))
  let (volume, _) = Draft::of(made).measure()
  assert_true((volume / 48148.06679466366 - 1.0).abs() < 1.0e-11)
  // f481116: as high as the bar, with the app's volume and counts, and the area by formula (the
  // app's is 2.2e-9 larger)
  let made = chamfer(body, picks, 11.8, tangent_chain=true).body
  measures("f481116", made, 46922.24592795121, 9046.660228846806, 1.0e-9)
  assert_eq(counted(made), (8, 16, 10))
}

///|
test "a chamfer that leaves a fifth of a post's foot" {
  // xj-cham-15 of the random designs, with the app's volume, area and counts
  let body = with_pin(
    pin(17.46, 21.2, 0.0, 0.0, 0.0),
    @primitives.make_box(v3(-41.5, -1.86, 0.0), v3(41.5, 3.72, 17.2)).brep,
    Union,
  )
  let made = chamfer(
      body,
      at_points([(17.46, 0.0, 0.0)]),
      14.27,
      tangent_chain=true,
    ).body
  measures("sharp", made, 14097.9262675, 4306.31320436, 1.0e-8)
  assert_eq(@counts.merged(made).edges, 18)
}
