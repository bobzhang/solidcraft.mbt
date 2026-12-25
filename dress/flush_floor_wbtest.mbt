// New in this port, not ported: shells round stepped, countersunk and ball-ended holes, and of
// pockets whose floor is just a wall from the opened face. The volumes, areas and counts are
// SolidCraft's.

///|
test "a drill's hole in the floor of a bore" {
  let body = block_of(54.599527, 42.606725, 14.153757)
  let body = less(
    body,
    cylinder(
      v3(36.108844, 24.598947, 9.199942),
      v3(0.0, 0.0, 1.0),
      5.125107,
      14.153757,
    ),
  )
  let body = hole(body, {
      position: v3(36.108844, 24.598947, 9.199942),
      direction: v3(0.0, 0.0, -1.0),
      diameter: 5.394849,
      depth: Some(2.002121),
      kind: Drilled(tip_angle=60.0 * PI / 180.0),
    }).body
  let made = shell(
    body,
    FacePicks::at([v3(0.0, 14.202242, 4.717919)]),
    1.959342,
  )
  measures("tv", made.body, 12581.4287495, 13041.1830261, 1.0e-9)
  assert_eq(counted(made.body), (19, 40, 27))
}

///|
test "a countersunk hole whose rim lies in two pieces" {
  let body = block_of(53.206101, 45.049792, 18.863753)
  let body = hole(body, {
      position: v3(32.118493, 14.757424, 18.863753),
      direction: v3(0.0, 0.0, -1.0),
      diameter: 4.39589,
      depth: Some(15.989156),
      kind: Drilled(tip_angle=118.0 * PI / 180.0),
    }).body
  let body = less(
    body,
    @primitives.make_cone(
      v3(32.118493, 14.757424, 16.046931),
      v3(0.0, 0.0, 1.0),
      2.197945,
      5.014767,
      2.816822,
    ).brep,
  )
  let made = shell(
    body,
    FacePicks::at([v3(0.0, 15.016597, 6.287918)]),
    1.877881,
  )
  measures("tv", made.body, 13696.8232391, 14762.3120291, 1.0e-9)
  assert_eq(counted(made.body), (16, 38, 26))
}

///|
test "a hole that ends in a ball" {
  let body = block_of(60.0, 36.0, 12.0)
  let body = less(body, @primitives.make_sphere(v3(17.0, 19.0, 8.5), 6.0).brep)
  let body = less(
    body,
    cylinder(v3(17.0, 19.0, 8.5), v3(0.0, 0.0, 1.0), 6.0, 60.0),
  )
  let made = shell(body, FacePicks::at([v3(57.0, 33.0, 0.0)]), 2.5)
  measures("tw", made.body, 10387.470445, 8783.43137131, 1.0e-9)
  assert_eq(counted(made.body), (15, 34, 24))
}

///|
test "a slot whose floor is a wall from the opened face" {
  let body = block_of(60.0, 40.0, 20.0)
  let body = less(
    body,
    @primitives.make_box(v3(16.0, -1.0, 1.5), v3(10.0, 99.0, 40.0)).brep,
  )
  let made = shell(body, FacePicks::at([v3(57.0, 37.0, 0.0)]), 1.5)
  measures("tw", made.body, 10482.0, 14276.0, 1.0e-9)
  assert_eq(counted(made.body), (20, 48, 32))
}

///|
test "a pocket beside the opened face of a step, a wall from it" {
  let body = block_of(50.0, 40.0, 20.0)
  let body = less(
    body,
    @primitives.make_box(v3(25.0, -1.0, -1.0), v3(99.0, 99.0, 5.0)).brep,
  )
  let body = less(
    body,
    @primitives.make_box(v3(31.0, 12.0, 6.5), v3(10.0, 12.0, 40.0)).brep,
  )
  let made = shell(body, FacePicks::at([v3(48.5, 37.0, 4.0)]), 2.5)
  measures("tw", made.body, 15510.0, 12758.0, 1.0e-9)
  assert_eq(counted(made.body), (26, 64, 42))
}
