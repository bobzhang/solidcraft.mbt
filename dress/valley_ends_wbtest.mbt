// New in this port, not ported: tests of valley_ends.mbt.

///|
/// A wall `thick` along x with a window whose outline is `points` in the plane of x and y, from
/// z = 15 to 45.
fn window_with_facets(
  thick : Double,
  points : Array[(Double, Double)],
) -> @brep.Brep raise {
  let wall = @primitives.make_box(v3(0.0, -30.0, 0.0), v3(thick, 60.0, 60.0)).brep
  let window = @extrude.extrude_region(
      {
        origin: v3(0.0, 0.0, 15.0),
        x: v3(1.0, 0.0, 0.0),
        y: v3(0.0, 1.0, 0.0),
      },
      {
        outer: @values.Loop2::polygon(points.map(p => v2(p.0, p.1))),
        holes: [],
      },
      0.0,
      30.0,
    ).brep
  less(wall, window)
}

///|
test "a chamfer at the top of a window whose sides end in facets" {
  // f471008 and f471009, with the app's volumes, areas and counts
  let body = window_with_facets(3.0, [
    (-1.0, -14.8),
    (2.6, -15.52),
    (3.5, -14.575),
    (3.5, 14.575),
    (2.6, 15.52),
    (-1.0, 14.8),
  ])
  let edge = at_points([(0.0, 0.0, 45.0)])
  let made = chamfer(body, edge, 2.8)
  measures("f471008", made.body, 7932.9365333333335, 6450.628097526549, 1.0e-9)
  assert_eq(counted(made.body), (15, 37, 24))
  let made = chamfer(body, edge, 2.95)
  measures("f471009", made.body, 7919.751008333334, 6449.149341262832, 1.0e-9)
  assert_eq(counted(made.body), (15, 37, 24))
}

///|
test "a chamfer at the top of a window that a side goes on outwards from" {
  // the app refuses both: one side straight, and one bending each way
  for
    points in [
      [(-1.0, -14.8), (2.0, -15.4), (3.5, -17.3), (3.5, 15.7), (-1.0, 14.8)],
      [
        (-1.0, -14.8),
        (2.6, -15.52),
        (3.5, -14.575),
        (3.5, 16.465),
        (2.6, 15.52),
        (-1.0, 14.8),
      ],
    ] {
    let body = window_with_facets(3.0, points)
    refused_too_large(() => chamfer(body, at_points([(0.0, 0.0, 45.0)]), 2.8))
  }
}
