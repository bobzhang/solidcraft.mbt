///|
/// Not in the original: a check of each kind's rule, and the derivative rules
/// against each other.
test "check refuses what evaluation could not take" {
  let refused = (s : @values.Seg2) => {
    try {
      @profile.Seg2Geom::check(s, 1.0e6)
      ""
    } catch {
      SegmentRefused(why) => why
    }
  }
  assert_eq(refused(line(zero, v(1.0, 0.0))), "")
  assert_eq(refused(line(zero, zero)), "collapsed curve")
  assert_eq(
    refused(line(zero, v(1.0e7, 0.0))),
    "non-finite or excessive coordinate",
  )
  assert_eq(refused(arc(zero, 1.0, 0.0, TAU)), "")
  assert_eq(refused(arc(zero, 0.0, 0.0, 1.0)), "arc radius")
  assert_eq(refused(arc(zero, 1.0, 2.0e6, 1.0)), "arc start angle")
  assert_eq(refused(arc(zero, 1.0, 0.0, 7.0)), "arc sweep")
  assert_eq(
    refused(Conic(a=zero, apex=v(1.0, 1.0), b=v(2.0, 0.0), w=-1.0)),
    "conic weight",
  )
}

///|
/// Not in the original: a disc's edge as two half circles about (3, 4) in a plane
/// at z = 2, and a square of lines, give their areas and three probes inside and
/// above.
test "a planar boundary's area and probes" {
  let w = @values.vec3
  let plane : @values.Plane = {
    origin: w(0.0, 0.0, 2.0),
    x: @values.vec3_x,
    y: @values.vec3_y,
  }
  let half = (start : Double) => {
    @profile.BoundaryCurve::Circle(
      centre=w(3.0, 4.0, 2.0),
      x=@values.vec3_x,
      y=@values.vec3_y,
      radius=2.0,
      interval=(start, start + PI),
    )
  }
  let (area, probes) = @profile.boundary_area_and_probes(
    [half(0.0), half(PI)],
    plane,
    1.0e-3,
  )
  assert_true(close(area, 4.0 * PI, 1.0e-9))
  assert_eq(probes.length(), 2)
  for p in probes {
    assert_true(
      v(p.x, p.y).dist(v(3.0, 4.0)) < 2.0 && close(p.z, 2.001, 1.0e-12),
    )
  }
  let corners = [
    w(0.0, 0.0, 2.0),
    w(0.0, 5.0, 2.0),
    w(5.0, 5.0, 2.0),
    w(5.0, 0.0, 2.0),
  ]
  let edges = Array::makei(4, i => {
    @profile.BoundaryCurve::Line(corners[i], corners[(i + 1) % 4])
  })
  let (area, probes) = @profile.boundary_area_and_probes(edges, plane, 1.0e-3)
  assert_true(close(area, 25.0, 1.0e-12))
  assert_eq(probes.length(), 3)
  for p in probes {
    assert_true(p.x > 0.0 && p.x < 5.0 && p.y > 0.0 && p.y < 5.0 && p.z > 2.0)
  }
}
