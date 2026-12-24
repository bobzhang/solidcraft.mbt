///|
/// The Z line through (1, 2, 3), seen by a ray along -Y from (5, 10, 7): the
/// nearest point of the line is level with the ray, (1, 2, 7). Held to a reach
/// of 2 it stops at (1, 2, 5). A ray along Z sees the line end on; so does one
/// within the cosine limit of it.
test "an axis line meets the ray where the two pass nearest" {
  let v = @values.vec3
  let through = v(1.0, 2.0, 3.0)
  let z = v(0.0, 0.0, 2.0)
  let near = (o, d, reach) => {
    @geom.axis_line_nearest_ray(through, z, o, d, 0.999, reach)
  }
  let from = v(5.0, 10.0, 7.0)
  assert_eq(near(from, v(0.0, -3.0, 0.0), 1.0e6), Some(v(1.0, 2.0, 7.0)))
  assert_eq(near(from, v(0.0, -3.0, 0.0), 2.0), Some(v(1.0, 2.0, 5.0)))
  assert_eq(near(from, v(0.0, 0.0, -1.0), 1.0e6), None)
  assert_eq(near(from, v(0.01, 0.0, 1.0), 1.0e6), None)
  assert_eq(near(from, v(0.0, 0.0, 0.0), 1.0e6), None)
  assert_eq(near(v(nan, 10.0, 7.0), v(0.0, -1.0, 0.0), 1.0e6), None)
}

///|
test "a polyline breaks only where it enters the padded rectangle" {
  let p = @values.vec2
  let (a, b, c, d) = (p(-2.0, -1.0), p(2.0, -1.0), p(2.0, 1.0), p(-2.0, 1.0))
  let outside = (line : Array[@values.Vec2]) => {
    @geom.polyline_outside_rect(line, (a, b, c, d), 1.0)
  }
  assert_eq(outside([p(-6.0, 0.0), p(-5.0, 0.0), p(5.0, 0.0), p(6.0, 0.0)]), [
    [p(-6.0, 0.0), p(-5.0, 0.0), p(-3.0, 0.0)],
    [p(3.0, 0.0), p(5.0, 0.0), p(6.0, 0.0)],
  ])
  let along = [p(-4.0, 2.0), p(4.0, 2.0)]
  assert_eq(outside(along), [along])
  assert_true(outside([p(0.0, 0.0), p(2.0, 1.0)]).is_empty())
  // Rotate the sides into a 3-4-5 frame. Each end lies within the
  // axis-aligned bounds of the padded rectangle, but clear of its sides.
  let u = p(0.6, 0.8)
  let v = u.perp()
  let tilt = (q : @values.Vec2) => u.scale(q.x) + v.scale(q.y)
  let runs = @geom.polyline_outside_rect(
    [v.scale(3.0), @values.vec2_zero, (-v).scale(3.0)],
    (tilt(a), tilt(b), tilt(c), tilt(d)),
    1.0,
  )
  assert_eq(runs.length(), 2)
  assert_true(
    runs[0][1].dist(v.scale(2.0)) < 1.0e-12 &&
    runs[1][0].dist((-v).scale(2.0)) < 1.0e-12,
  )
}

///|
/// A point 3 off the z axis is 3 from it whatever the direction's length, and a
/// direction of no length leaves the start as the foot.
test "a point is as far from a line as its foot" {
  let o = @values.vec3_zero
  let z = @values.vec3_z
  let p = @values.vec3(3.0, 0.0, 7.0)
  assert_eq(@geom.line_point_distance(o, z, p), 3.0)
  assert_eq(@geom.line_point_distance(o, z.scale(5.0), p), 3.0)
  assert_eq(@geom.line_point_distance(o, o, p), p.distance(o))
  assert_eq(
    @geom.line_point_distance(o, @values.vec3(0.0, 0.0, 1.0e-13), p),
    p.distance(o),
  )
  assert_true(
    @geom.line_point_distance(o, z, @values.vec3(nan, 0.0, 0.0)).is_nan(),
  )
}

///|
/// The box 1..3 by -1..1 by 0..2 reaches from 0 to 6 along (1, 1, 1) from the
/// origin (x: 1..3, y: -1..1, z: 0..2), and along (-1, 0, 0) from -3 to -1.
test "a box reaches along a direction" {
  let v = @values.vec3
  let min = v(1.0, -1.0, 0.0)
  let max = v(3.0, 1.0, 2.0)
  let o = @values.vec3_zero
  assert_eq(@geom.span_along(min, max, o, v(1.0, 1.0, 1.0)), (0.0, 6.0))
  assert_eq(@geom.span_along(min, max, o, v(-1.0, 0.0, 0.0)), (-3.0, -1.0))
  assert_eq(
    @geom.span_along(min, max, v(1.0, 0.0, 0.0), v(1.0, 0.0, 0.0)),
    (0.0, 2.0),
  )
}

///|
/// A direction is taken from a length above the given minimum only, by dividing
/// each component.
test "a direction needs a length above the minimum" {
  let p = @values.vec2
  let tiny = p(0.0, 1.0e-10)
  assert_eq(tiny.unit_above(1.0e-12), Some(p(0.0, 1.0)))
  assert_eq(tiny.unit_above(@geom.EPS), None)
  assert_eq(p(3.0, 4.0).unit_above(0.0), Some(p(0.6, 0.8)))
  assert_eq(p(0.0, 0.0).unit_above(0.0), None)
  assert_eq(p(nan, 1.0).unit_above(0.0), None)
  assert_eq(p(inf, 1.0).unit_above(0.0), None)
}

///|
/// The reciprocal form rounds as `3 * (1 / 5)`, one bit from the divide
/// `3 / 5`; zero and numbers that are not finite have no direction.
test "a reciprocal direction scales by one over the length" {
  let u = @values.vec3(3.0, 4.0, 0.0).unit_by_reciprocal()
  assert_eq(u, Some(@values.vec3(3.0 * (1.0 / 5.0), 4.0 * (1.0 / 5.0), 0.0)))
  assert_not_eq(u.map(v => v.x), Some(3.0 / 5.0))
  assert_eq(@values.vec3_zero.unit_by_reciprocal(), None)
  assert_eq(@values.vec3(nan, 0.0, 0.0).unit_by_reciprocal(), None)
}

///|
/// The angle between two directions is the same whichever way round they are
/// given.
test "the angle between directions has no sign" {
  let p = @values.vec2
  let a = p(1.0, 0.0)
  let b = p(0.0, -2.0)
  assert_eq(a.angle_between(b), pi / 2.0)
  assert_eq(b.angle_between(a), pi / 2.0)
  assert_eq(a.angle_between(p(-3.0, 0.0)), pi)
  assert_eq(a.angle_between(p(5.0, 0.0)), 0.0)
}

///|
/// Text along a line reads from below or from the right whichever end the line
/// starts at: rightwards, upwards, and a (3, 4) slant as (0.6, 0.8); a line of
/// no length has no way.
test "text along a line reads from below or from the right" {
  let p = @values.vec2
  let o = p(0.0, 0.0)
  let right = p(10.0, 0.0)
  let up = p(0.0, 10.0)
  assert_eq(@geom.reading_way(o, right), Some(p(1.0, 0.0)))
  assert_eq(
    @geom.reading_way(right, o),
    Some(p(1.0, 0.0)),
    msg="a line drawn leftwards reads left to right",
  )
  assert_eq(@geom.reading_way(o, up), Some(p(0.0, 1.0)))
  assert_eq(
    @geom.reading_way(up, o),
    Some(p(0.0, 1.0)),
    msg="a line drawn downwards reads upwards",
  )
  let slanted = @geom.reading_way(p(3.0, 4.0), o)
  assert_true(slanted is Some(w) && (w - p(0.6, 0.8)).length() < 1.0e-12)
  assert_eq(
    @geom.reading_way(p(1.0, 1.0), p(1.0, 1.0)),
    None,
    msg="no length, no direction",
  )
}

///|
/// The nearest point is on the nearest piece of the nearest run, an end where
/// the point is past it; runs without length and points that are not numbers
/// give none.
test "the nearest point of runs of points is on the nearest piece" {
  let p = @values.vec2
  let lines = [
    [p(0.0, 0.0), p(10.0, 0.0), p(10.0, 5.0)],
    [p(0.0, 20.0), p(10.0, 20.0)],
  ]
  let near = (x, y) => @geom.nearest_on_polylines(lines, p(x, y))
  assert_eq(near(4.0, 3.0), Some(p(4.0, 0.0)))
  assert_eq(near(14.0, 3.0), Some(p(10.0, 3.0)), msg="a later piece of a run")
  assert_eq(near(4.0, 16.0), Some(p(4.0, 20.0)), msg="the nearer run")
  assert_eq(near(-6.0, 1.0), Some(p(0.0, 0.0)), msg="past an end, the end")
  assert_eq(near(nan, 7.0), None)
  let point = p(3.0, 3.0)
  let no_length = [[point, point], [point], []]
  assert_eq(@geom.nearest_on_polylines(no_length, p(4.0, 7.0)), None)
  assert_eq(@geom.nearest_on_polylines([], p(4.0, 7.0)), None)
}

///|
/// `toward` keeps a direction that points from one point to the other, reverses
/// one that points away, and keeps it for points level along it (within EPS).
test "a direction turns toward the other point" {
  let v = @values.vec3
  let o = @values.vec3_zero
  let dir = v(0.0, 1.0, 0.0)
  assert_eq(@geom.toward(dir, o, v(5.0, 3.0, 0.0)), dir)
  assert_eq(@geom.toward(dir, o, v(5.0, -3.0, 0.0)), v(0.0, -1.0, 0.0))
  assert_eq(
    @geom.toward(dir, o, v(5.0, -1.0e-10, 0.0)),
    dir,
    msg="level within EPS",
  )
  assert_eq(@geom.toward(dir, v(0.0, 2.0, 0.0), v(9.0, 2.0, 4.0)), dir)
}

///|
/// A face is side on along a view square to its normal, and within the
/// tolerance either way; one tipped past it, or facing the view, is not.
test "a face square to the view is side on" {
  let v = @values.vec3
  let view = v(0.0, 0.0, 1.0)
  assert_true(@geom.side_on(v(1.0, 0.0, 0.0), view, 1.0e-6))
  assert_true(@geom.side_on(v(1.0, 0.0, 1.0e-7), view, 1.0e-6))
  assert_true(@geom.side_on(v(1.0, 0.0, -1.0e-7), view, 1.0e-6))
  assert_false(@geom.side_on(v(1.0, 0.0, 1.0e-5), view, 1.0e-6))
  assert_false(@geom.side_on(v(0.0, 0.0, -1.0), view, 1.0e-6))
}

///|
/// Points run along a stretch only as far as the stretch reaches: a span inside
/// it, one past each end, one that misses it (negative), and none for no points
/// or a stretch of no length.
test "points run along a stretch only inside it" {
  let v = @values.vec3
  let a = v(0.0, 0.0, 0.0)
  let b = v(10.0, 0.0, 0.0)
  assert_eq(
    @geom.run_along(a, b, [v(2.0, 5.0, 0.0), v(6.0, -1.0, 3.0)]),
    Some(4.0),
  )
  assert_eq(
    @geom.run_along(a, b, [v(-3.0, 0.0, 0.0), v(14.0, 0.0, 0.0)]),
    Some(10.0),
  )
  assert_eq(
    @geom.run_along(b, a, [v(8.0, 0.0, 0.0), v(20.0, 0.0, 0.0)]),
    Some(2.0),
    msg="measured from start",
  )
  assert_eq(
    @geom.run_along(a, b, [v(12.0, 0.0, 0.0), v(15.0, 0.0, 0.0)]),
    Some(-2.0),
  )
  assert_eq(@geom.run_along(a, b, []), None)
  assert_eq(@geom.run_along(a, a, [v(1.0, 0.0, 0.0)]), None)
}

///|
/// A 100 by 60 rectangle: a vertical line through (40, 20) leaves it at y 0 and
/// y 60, the stretch between them; a point outside reaches back to the far
/// side; a horizontal line meets the two upright sides only, not the sides it
/// runs along.
test "a line through a point spans the lines it meets" {
  let p = @values.vec2
  let rectangle = [
    (p(0.0, 0.0), p(100.0, 0.0)),
    (p(100.0, 0.0), p(100.0, 60.0)),
    (p(100.0, 60.0), p(0.0, 60.0)),
    (p(0.0, 60.0), p(0.0, 0.0)),
  ]
  let span = (at, dir) => @geom.span_through(rectangle, at, dir)
  assert_eq(
    span(p(40.0, 20.0), p(0.0, 3.0)),
    Some((p(40.0, 0.0), p(40.0, 60.0))),
  )
  assert_eq(
    span(p(40.0, 80.0), p(0.0, -1.0)),
    Some((p(40.0, 80.0), p(40.0, 0.0))),
  )
  assert_eq(
    span(p(40.0, 20.0), p(1.0, 0.0)),
    Some((p(0.0, 20.0), p(100.0, 20.0))),
  )
  assert_eq(
    span(p(140.0, 20.0), p(0.0, 1.0)),
    Some((p(140.0, 20.0), p(140.0, 20.0))),
    msg="it meets nothing",
  )
  assert_eq(span(p(40.0, 20.0), p(0.0, 0.0)), None)
  assert_eq(span(p(nan, 20.0), p(0.0, 1.0)), None)
}

///|
/// From the middle of (0, 10) and (0, 30), points reach 20 below and 40 above
/// along y; along x, 5 either way, scaled to a unit direction whatever the
/// direction's length.
test "points reach from the middle each way" {
  let p = @values.vec2
  let points = [p(-5.0, 0.0), p(5.0, 60.0), p(0.0, 20.0)]
  let a = p(0.0, 10.0)
  let b = p(0.0, 30.0)
  assert_eq(
    @geom.reach_from_middle(points, a, b, p(0.0, 2.0)),
    Some((-20.0, 40.0)),
  )
  assert_eq(
    @geom.reach_from_middle(points, a, b, p(-1.0, 0.0)),
    Some((-5.0, 5.0)),
  )
  assert_eq(@geom.reach_from_middle([], a, b, p(0.0, 1.0)), Some((0.0, 0.0)))
  assert_eq(@geom.reach_from_middle(points, a, b, p(0.0, 0.0)), None)
}

///|
test "nearest_point takes the first of the nearest and skips what is not finite" {
  let pts = [
    (0, @values.vec3(3.0, 0.0, 0.0)),
    (1, @values.vec3(nan, 0.0, 0.0)),
    (2, @values.vec3(0.0, 1.0, 0.0)),
    (3, @values.vec3(0.0, -1.0, 0.0)),
  ]
  assert_eq(@geom.nearest_point(pts.iter(), @values.vec3_zero), Some(2))
  let none : Array[(Int32, @values.Vec3)] = []
  assert_eq(@geom.nearest_point(none.iter(), @values.vec3_zero), None)
}

///|
/// A helix is straight on the unrolled cylinder; a point 1e-4 rad off it on a
/// cylinder of radius 150 lies about 0.015 mm off the line (less by the line's
/// slant).
test "a helix is straight and a point off it is measured in mm" {
  let helix = Array::makei(17, i => {
    let i = i.to_double()
    @values.vec2(10.0 + 9.0 * i, 0.038 * i)
  })
  assert_true(@geom.off_unrolled_chord(helix, 150.0).unwrap() < 1.0e-9)
  let bent = helix.copy()
  bent[8] = { ..bent[8], y: bent[8].y + 1.0e-4, }
  let off = @geom.off_unrolled_chord(bent, 150.0).unwrap()
  assert_true(
    (off - 0.015 * 144.0 / @det.hypot(144.0, 0.608 * 150.0)).abs() < 1.0e-6,
  )
  assert_eq(@geom.off_unrolled_chord(helix[:1], 150.0), None)
  assert_eq(@geom.off_unrolled_chord([helix[0], helix[0]], 150.0), None)
}
