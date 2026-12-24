// The plane geometry behind a line symmetry. The original checks it only through
// its engine command, which is not here.

///|
test "an axis mirrors one line onto the other" {
  let a = (v(1.0, 2.0), v(6.0, 3.0))
  let b = (v(-2.0, 5.0), v(-4.0, 11.0))
  guard @sketch.axis_supports(a.0, a.1, b.0, b.1, v(0.0, 0.0))
    is Some((o, (Some(first), Some(second)))) else {
    fail("no axis")
  }
  near(dot(first, second), 0.0, 1.0e-12)
  for d in [first, second] {
    guard @sketch.mirror_target(a.0, a.1, o, o + d) is Some((on, along)) else {
      fail("no mirror image")
    }
    let across = perp(along)
    near(dot(b.0 - on, across), 0.0, 1.0e-9)
    near(dot(b.1 - on, across), 0.0, 1.0e-9)
  }
}

///|
test "parallel lines have a midline and coincident ones a second axis" {
  let mid = v(3.0, 9.0)
  let (a0, a1) = (v(0.0, 0.0), v(10.0, 0.0))
  assert_eq(
    @sketch.axis_supports(a0, a1, v(0.0, 4.0), v(5.0, 4.0), mid),
    Some((v(3.0, 2.0), (Some(v(1.0, 0.0)), None))),
  )
  assert_eq(
    @sketch.axis_supports(a0, a1, v(20.0, 0.0), v(25.0, 0.0), mid),
    Some((v(3.0, 0.0), (Some(v(1.0, 0.0)), Some(v(0.0, 1.0))))),
  )
  assert_eq(@sketch.axis_supports(a0, a0, a0, a1, mid), None)
  near(@sketch.seed_distance(v(3.0, 0.0), v(10.0, 4.0), a0, a1), 5.0, 1.0e-12)
}
