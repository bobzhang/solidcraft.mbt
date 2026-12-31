// New in this port, not ported: tests of crossed_holes.mbt.

///|
test "counterbored holes that cut into each other" {
  // a random design: the app's volume, area and counts
  let body = stepped_hole(
    block_of(60.0, 40.0, 19.78),
    (27.0, 20.0, 19.78),
    (7.428121, 5.149059),
    (4.201, 13.703355),
  )
  let body = stepped_hole(
    body,
    (24.181048, 24.34715, 19.78),
    (9.350062, 4.690505),
    (4.351, 9.594102),
  )
  let made = shell(body, FacePicks::at([v3(57.0, 37.0, 0.0)]), 1.903)
  measures("xe00", made.body, 11953.8005401, 12940.0142775, 3.0e-9)
  assert_eq(counted(made.body), (27, 63, 42))
  assert_eq(made.warning, "")
}

///|
test "a counterbored hole that cuts into a countersunk one" {
  // f150776: the volume by adding up slices (the app's own walls run through each other here, and
  // its volume is 14088.5863594)
  let body = stepped_hole(
    block_of(70.5, 40.0, 18.0),
    (21.3, 19.7, 18.0),
    (10.5, 3.25),
    (5.8, 10.8),
  )
  let body = less(
    body,
    cylinder(v3(39.3, 19.7, -1.0), v3(0.0, 0.0, 1.0), 7.25, 30.0),
  )
  let body = less(
    body,
    @primitives.make_cone(
      v3(39.3, 19.7, 19.0),
      v3(0.0, 0.0, -1.0),
      14.94,
      4.94,
      10.0,
    ).brep,
  )
  let made = shell(body, FacePicks::at([v3(5.0, 5.0, 0.0)]), 2.0)
  let (v, _) = measure(made.body)
  assert_true(close(v, 14089.402367702132, 1.0e-9))
  assert_eq(made.warning, WALLS_JOINED_NOTE)
}

///|
test "walls that meet where their holes do not are refused" {
  // three holes in a row, the outer two apart from each other by less than two walls
  let mut body = block_of(60.0, 40.0, 21.27)
  for p in [(27.0, 20.0), (29.966527, 15.737751), (24.033473, 24.262249)] {
    body = less(
      body,
      cylinder(v3(p.0, p.1, -1.0), v3(0.0, 0.0, 1.0), 4.2920855, 30.0),
    )
  }
  let refused = try {
    ignore(shell(body, FacePicks::at([]), 1.284))
    false
  } catch {
    NotCovered(_) => true
    _ => false
  }
  assert_true(refused)
}
