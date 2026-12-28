// New in this port, not ported: chamfers over earlier chamfers whose face they take off whole,
// with others in the same step. The volumes and areas are those of SolidCraft's app for the
// same designs.

///|
test "a chamfer over a chamfer beside one that doesn't touch it" {
  let block = block_of(52.0, 26.0, 11.0)
  let once = chamfer(block, at_points([(26.0, 0.0, 11.0)]), 1.0).body
  let twice = chamfer(
      once,
      at_points([(26.0, 1.0, 11.0), (52.0, 13.0, 0.0)]),
      2.0,
    ).body
  let made = chamfer(twice, at_points([(0.0, 26.0, 5.5)]), 5.0).body
  let made = chamfer(made, at_points([(25.0, 0.0, 0.0)]), 2.0)
  measures("two", made.body, 14484.24069307136, 4210.250152865283, 1.0e-10)
}

///|
test "a chamfer over a chamfer beside one that runs past its end" {
  let block = block_of(58.0, 20.0, 27.0)
  let made = chamfer(
      block,
      at_points([(0.0, 0.0, 13.5), (58.0, 20.0, 13.5), (0.0, 10.0, 27.0)]),
      2.0,
    ).body
  let made = chamfer(
      made,
      at_points([(58.0, 9.0, 27.0), (30.0, 0.0, 0.0)]),
      0.5,
    ).body
  let made = chamfer(
      made,
      at_points([(30.0, 0.0, 0.5), (57.0, 19.0, 0.0), (0.0, 20.0, 12.5)]),
      3.0,
    ).body
  let made = chamfer(
    made,
    at_points([(1.2751262658470837, 0.7248737341529163, 1.75)]),
    3.0,
  )
  measures("three", made.body, 30870.48523505307, 6286.36359646603, 1.0e-10)
}

///|
/// Its far side is cut short by the chamfers at its ends: the box 40 x 20 x 20 by half-spaces.
test "a chamfer over a chamfer between two others" {
  let made = chamfer(
      block_of(40.0, 20.0, 20.0),
      at_points([(20.0, 0.0, 0.0)]),
      1.0,
    ).body
  let made = chamfer(
      made,
      at_points([(0.0, 10.0, 20.0), (0.0, 10.0, 0.0)]),
      1.5,
    ).body
  let one = chamfer(made, at_points([(20.0, 0.0, 1.0)]), 2.0)
  assert_eq(one.body.faces.length(), 9)
  measures("one", one.body, 15881.606534417018, 3917.998539582712, 1.0e-10)
  let two = chamfer(made, at_points([(20.0, 0.0, 1.0), (0.0, 20.0, 10.0)]), 2.0)
  assert_eq(two.body.faces.length(), 10)
  measures("two", two.body, 15844.981534417018, 3894.081800703397, 1.0e-10)
}
