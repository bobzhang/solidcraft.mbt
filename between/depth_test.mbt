// Ported from crates/engine/src/cmd/contact_sweep_tests.rs, with its numbers, and depths known by
// formula.

///|
fn deep(
  a : @between.Solid,
  b : @between.Solid,
  expected : Double,
) -> Unit raise {
  for pair in [(a, b), (b, a)] {
    let (depth, _) = pair.0.depth(pair.1, 1.0e-3)
    if (depth - expected).abs() > 1.3e-4 {
      fail("\{depth}, not \{expected}")
    }
    // Nothing deeper than what is known already.
    assert_eq(pair.0.depth(pair.1, 1.0e-3, over=expected + 1).0, expected + 1)
  }
}

///|
test "how deep bodies are in each other" {
  let cube = solid(@primitives.make_box(v(0, 0, 0), v(10, 10, 10)))
  // Its near face has a point 2 mm inside, and the whole face is no deeper.
  deep(cube, solid(@primitives.make_box(v(8, 2, 2), v(10, 10, 10))), 2)
  // Between flat faces it is sure.
  assert_true(
    cube.depth(solid(@primitives.make_box(v(8, 2, 2), v(10, 10, 10))), 1.0e-6).1,
  )
  // Touching, or apart.
  deep(cube, solid(@primitives.make_box(v(10, 2, 2), v(10, 10, 10))), 0)
  deep(cube, solid(@primitives.make_box(v(11, 2, 2), v(10, 10, 10))), 0)
  // The end of a post halfway through a plate; and a post all the way through, in which the
  // middle of the plate's faces is 10 mm from the nearest side.
  let plate = solid(@primitives.make_box(v(0, 0, 0), v(100, 100, 10)))
  deep(plate, solid(@primitives.make_box(v(40, 40, 5), v(20, 20, 60))), 5)
  deep(plate, solid(@primitives.make_box(v(40, 40, -20), v(20, 20, 60))), 10)
  // One inside the other: its nearest side to the other's.
  deep(plate, solid(@primitives.make_box(v(40, 40, 2), v(20, 20, 3))), 5)
  // Balls.
  let ball = solid(@primitives.make_sphere(v(0, 0, 0), 10))
  deep(ball, solid(@primitives.make_sphere(v(0, 0, 0), 9)), 1)
  deep(ball, solid(@primitives.make_sphere(v(0.5, 0, 0), 9)), 1.5)
  // A ball pressed into a block, and a pin's end in one.
  let block = solid(@primitives.make_box(v(-20, -20, -20), v(40, 40, 20)))
  deep(
    block,
    solid(@primitives.make_cylinder(v(3, 4, -6), v(0, 0, 1), 5, 30)),
    6,
  )
  deep(solid(@primitives.make_box(v(-30, -30, 7), v(60, 60, 50))), ball, 3)
}
