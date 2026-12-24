// The tests of solidcore/crates/solidcore-kernel/src/query/section_corners.rs about how far an end
// runs on through the bars it lies in (`exit_through_round` itself isn't ported: only
// `reach_through_rounds` is used), and of the outlines.

///|
fn flat(
  corners : Array[(Double, Double, Double)],
) -> Array[Array[@values.Vec3]] {
  [corners.map(c => v3(c.0, c.1, c.2))]
}

///|
test "an end reaches past the bars it lies in by its farthest point" {
  // An end at the X axis heading up, its section the rectangle 10 across X and Y (z = -3 to 2 on a
  // slant); the bar of radius 10 about the X axis is left where y² + z² = 100, the bar about a line
  // 100 off is not met.
  let end = v3(50.0, 0.0, 0.0)
  let rect = flat([
    (45.0, -5.0, -3.0),
    (55.0, -5.0, -3.0),
    (55.0, 5.0, 2.0),
    (45.0, 5.0, 2.0),
  ])
  let near = (v3(0.0, 0.0, 0.0), v3(100.0, 0.0, 0.0), 10.0)
  let far = (v3(0.0, 100.0, 0.0), v3(100.0, 100.0, 0.0), 10.0)
  let up = v3(0.0, 0.0, 1.0)
  // Along the slanted edge z = -0.5 + 0.5y the exit is √(100 − y²) + 0.5 − 0.5y, greatest at
  // y = −√20: 5√5 + 0.5, just past the lowest corners' √75 + 3.
  close(
    @frame.reach_through_rounds(end, up, rect, [near, far], 1000.0),
    5.0 * 5.0.sqrt() + 0.5,
    "reach",
  )
  assert_eq(@frame.reach_through_rounds(end, up, rect, [far], 1000.0), 0.0)
  assert_eq(@frame.reach_through_rounds(end, up, rect, [near], 4.0), 4.0)
  let nan = 0.0 / 0.0
  let refused = (toward, rect, most) => {
    message(() => {
      ignore(@frame.reach_through_rounds(end, toward, rect, [near], most))
    }) !=
    "no error"
  }
  assert_true(refused(up, rect, nan))
  assert_true(refused(v3(0.0, 0.0, 0.0), rect, 1.0))
  assert_true(refused(up, [[v3(nan, 0.0, 0.0)]], 1.0))
}

///|
test "a point along an edge can leave a bar later than every corner" {
  // The bar of radius 10 about the X axis, an end at the origin heading (1, 0, 1)/√2 and a section
  // 10 across along u = (1, 0, -1)/√2 and 4 along Y: the edge's middle leaves later than its ends.
  let r2 = 0.7071067811865476
  let toward = v3(r2, 0.0, r2)
  let corner = (a : Double, b : Double) => v3(r2 * a, b, -r2 * a)
  let rect = [
    [corner(-5.0, -2.0), corner(5.0, -2.0), corner(5.0, 2.0), corner(-5.0, 2.0)],
  ]
  let bar = (v3(-100.0, 0.0, 0.0), v3(100.0, 0.0, 0.0), 10.0)
  let reach = @frame.reach_through_rounds(
    v3(0.0, 0.0, 0.0),
    toward,
    rect,
    [bar],
    1000.0,
  )
  // A point (a, b)'s exit: (−a r2 + s r2)² + b² = 100 on the far side.
  let exit = (a : Double, b : Double) => a + (100.0 - b * b).sqrt() / r2
  let mut swept = 0.0
  for i in 0..<=400 {
    for j in 0..<=400 {
      swept = @cmp.maximum(
        swept,
        exit(
          -5.0 + 10.0 * i.to_double() / 400.0,
          -2.0 + 4.0 * j.to_double() / 400.0,
        ),
      )
    }
  }
  assert_true(reach > exit(5.0, 2.0) + 0.1)
  assert_true(reach >= swept - 1.0e-9 && reach - swept < 1.0e-3)
}

///|
test "an edge whose middle leaves a bar last reaches its full radius" {
  // The bar of radius 10 about the line y = 0.5, z = 0, an end at the origin heading +Z and a
  // section x in [-1, 1], y in [-9.4, 2.1]: the points at y = 0.5 leave at z = 10. Along the x = ±1
  // edges the exit's turning point is a double root, whose discriminant rounds below 0.
  let reach = @frame.reach_through_rounds(
    v3(0.0, 0.0, 0.0),
    v3(0.0, 0.0, 1.0),
    flat([
      (-1.0, -9.4, 0.0),
      (1.0, -9.4, 0.0),
      (1.0, 2.1, 0.0),
      (-1.0, 2.1, 0.0),
    ]),
    [(v3(-100.0, 0.5, 0.0), v3(100.0, 0.5, 0.0), 10.0)],
    1000.0,
  )
  assert_true((reach - 10.0).abs() < 1.0e-12)
}

///|
test "a tube is closed, an angle, a channel and a beam are open" {
  assert_false(@frame.is_open([tube(40.0, 40.0, 3.0).region()]))
  // A circle of one arc from angle 0 ends a rounding below where it starts, which the original's
  // measure takes for a turn against the winding: a round section counts as open.
  assert_true(
    @frame.is_open([@frame.Profile::RoundBar(diameter=40.0).region()]),
  )
  for
    p in [
      angle(40.0, 40.0, 4.0),
      angle(40.0, 40.0, 4.0, root=0.0, toe=0.0),
      channel(80.0, 40.0, 5.0, 6.0),
      beam(80.0, 40.0, 5.0, 6.0),
    ] {
    assert_true(@frame.is_open([p.region()]))
  }
}

///|
test "squared and sharpened outlines meet at their corners" {
  let area = (l : @values.Loop2) => l.signed_area()
  // A tube's outside corners become the rectangle's; its hole is dropped.
  let squared = @frame.squared_outline([tube(60.0, 40.0, 3.0).region()])
  assert_true(squared[0].holes.is_empty())
  assert_eq(squared[0].outer.segs.length(), 4)
  close(area(squared[0].outer), 2400.0, "squared tube")
  // An angle's toes are squared, its root's fillet kept.
  let r = angle(50.0, 50.0, 5.0).region()
  close(
    area(@frame.squared_outline([r])[0].outer),
    5.0 * 95.0 + SPANDREL * 25.0,
    "squared angle",
  )
  // Sharpened by at least the root's radius: the fillet goes, the toes stay.
  let toes = 2.0 * SPANDREL * 6.25
  close(area(@frame.sharpened(r.outer, 5.0)), 5.0 * 95.0 - toes, "sharpened")
  close(area(@frame.sharpened(r.outer, 4.0)), area(r.outer), "kept")
}
