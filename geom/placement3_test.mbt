// The tests of `placement3.rs`.

///|
let up3 : @values.Vec3 = @values.vec3_z

///|
test "an arc is bounded by its extent, not by its three points" {
  let v = @values.vec3
  let (a, m, b) = @geom.arc_three_points(
    v(0.0, 0.0, 5.0),
    10.0,
    0.0,
    270.0,
    up3,
  )
  assert_true(@geom.is_arc(a, m, b))
  let (lo, hi) = @geom.xy_bounds(@geom.arc_extremes(a, m, b)).unwrap()
  for c in [(lo.x, -10.0), (lo.y, -10.0), (hi.x, 10.0), (hi.y, 10.0)] {
    assert_true((c.0 - c.1).abs() < 1.0e-9)
  }
  // The three points alone give a narrower box.
  let (lo, hi) = @geom.xy_bounds([a, m, b]).unwrap()
  assert_true(hi.x - lo.x < 19.0)
  // A quarter arc has no extreme inside it beyond its ends.
  let (a, m, b) = @geom.arc_three_points(
    v(0.0, 0.0, 0.0),
    10.0,
    10.0,
    80.0,
    up3,
  )
  let (lo, hi) = @geom.xy_bounds(@geom.arc_extremes(a, m, b)).unwrap()
  assert_true(hi.y < 10.0 && lo.x > 0.0)
}

///|
test "a nearly straight run is not an arc and a full turn is two halves" {
  let v = @values.vec3
  // 100 mm with a bulge of 1e-8: a radius of about 2.5e9, outside what a sketch
  // accepts.
  let (a, b) = (v(0.0, 0.0, 0.0), v(100.0, 0.0, 0.0))
  let m = @geom.bulge_midpoint(a, b, 1.0e-8, up3).unwrap()
  assert_false(@geom.is_arc(a, m, b))
  let m = @geom.bulge_midpoint(a, b, 0.5, up3).unwrap()
  assert_true(@geom.is_arc(a, m, b))
  // 0 to 360, equal angles and a CIRCLE (0, 0) are all full turns; 0 to 359 is one arc.
  let c = v(1.0, 2.0, 3.0)
  for turn in [(0.0, 360.0), (30.0, 30.0), (0.0, 0.0)] {
    let halves = @geom.dxf_arc_pieces(c, 5.0, turn.0, turn.1, up3)
    assert_eq(halves.length(), 2)
    assert_true(halves.all(h => @geom.is_arc(h.0, h.1, h.2)))
  }
  assert_eq(@geom.dxf_arc_pieces(c, 5.0, 0.0, 359.0, up3).length(), 1)
}

///|
test "three collinear or equal points are not an arc" {
  let v = @values.vec3
  let (a, b) = (v(0.0, 0.0, 0.0), v(2.0, 0.0, 0.0))
  assert_false(@geom.is_arc(a, v(1.0, 0.0, 0.0), b))
  assert_false(@geom.is_arc(a, a, b))
  assert_true(@geom.is_arc(a, v(1.0, 1.0, 0.0), b))
}

///|
test "the default extrusion leaves a point and a flipped one mirrors it" {
  let v = @values.vec3
  let p = v(1.0, 2.0, 5.0)
  assert_eq(@geom.ocs_to_world(p, v(0.0, 0.0, 1.0)), p)
  let w = @geom.ocs_to_world(p, v(0.0, 0.0, -1.0))
  assert_true(within(w, v(-1.0, 2.0, -5.0), 1.0e-12))
  assert_eq(
    @geom.ocs_to_world(p, v(0.0, 0.0, 0.0)),
    p,
    msg="no direction is the default",
  )
}

///|
/// Normal along +X: the arbitrary axis algorithm gives Ax = Z x N = (0, 1, 0),
/// Ay = N x Ax = (0, 0, 1).
test "a sideways extrusion uses world z for the x axis" {
  let v = @values.vec3
  let w = @geom.ocs_to_world(v(1.0, 2.0, 3.0), v(1.0, 0.0, 0.0))
  assert_true(within(w, v(3.0, 1.0, 2.0), 1.0e-12))
}

///|
test "an arc and a bulge give their middle points" {
  let v = @values.vec3
  // Quarter circle of radius 2 about (1, 1, 5), from 0 to 90 degrees.
  let (a, m, b) = @geom.arc_three_points(v(1.0, 1.0, 5.0), 2.0, 0.0, 90.0, up3)
  let r2 = 2.0.sqrt()
  assert_true((a.x - 3.0).abs() < 1.0e-9 && (a.y - 1.0).abs() < 1.0e-9)
  assert_true((a.z - 5.0).abs() < 1.0e-12)
  assert_true((m.x - (1.0 + r2)).abs() < 1.0e-9)
  assert_true((m.y - (1.0 + r2)).abs() < 1.0e-9)
  assert_true((b.x - 1.0).abs() < 1.0e-9 && (b.y - 3.0).abs() < 1.0e-9)
  // An end angle below the start sweeps through zero: 270 to 90 goes through 0.
  let o = v(0.0, 0.0, 0.0)
  let (_, m, _) = @geom.arc_three_points(o, 1.0, 270.0, 90.0, up3)
  assert_true((m.x - 1.0).abs() < 1.0e-9 && m.y.abs() < 1.0e-9)
  // A semicircle (bulge 1) from (0,0) to (2,0) counter-clockwise passes below the chord.
  let m = @geom.bulge_midpoint(o, v(2.0, 0.0, 0.0), 1.0, up3).unwrap()
  assert_true((m.x - 1.0).abs() < 1.0e-9 && (m.y + 1.0).abs() < 1.0e-9)
  let p = v(1.0, 1.0, 0.0)
  assert_eq(@geom.bulge_midpoint(p, p, 1.0, up3), None)
}

///|
test "points are scaled, boxed and placed about a pivot" {
  let v = @values.vec3
  let p = @values.vec2
  let pts = [v(100.0, 0.0, 1.0), v(110.0, 4.0, 3.0)]
  assert_eq(@geom.xy_bounds(pts), Some((p(100.0, 0.0), p(110.0, 4.0))))
  @geom.place_points(pts, v(105.0, 2.0, 0.0), 2.0, 0.0, v(0.0, 0.0, 0.0))
  assert_eq(pts, [v(-10.0, -4.0, 2.0), v(10.0, 4.0, 6.0)])
  @geom.scale_points(pts, 0.5)
  assert_eq(pts, [v(-5.0, -2.0, 1.0), v(5.0, 2.0, 3.0)])
  assert_eq(@geom.xy_bounds([]), None)
  assert_eq(@geom.points_bounds([]), None)
}
