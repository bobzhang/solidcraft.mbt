// Ported from solidcore/crates/cad-geom/src/cage_profile/tests.rs.

///|
fn sampled(curve : Sampled?) -> Sampled raise {
  match curve {
    Some(curve) => curve
    None => fail("the curve isn't sampled")
  }
}

///|
/// How far the middle of a chord lies from the ellipse with half axes `a` and `b`, to first order: what
/// the ellipse's equation misses 1 by over its gradient there.
fn off_ellipse(at : @values.Vec3, a : Double, b : Double) -> Double {
  let square = (v : Double) => v * v
  let gradient = 2.0 *
    @det.sqrt(square(at.x / (a * a)) + square(at.y / (b * b)))
  (square(at.x / a) + square(at.y / b) - 1.0).abs() / gradient
}

///|
fn chords(curve : Sampled) -> Array[(@values.Vec3, @values.Vec3)] {
  Array::makei(curve.points.length() - 1, i => {
    (curve.points[i], curve.points[i + 1])
  })
}

///|
fn bezier(ctrl : Array[(Double, Double, Double)]) -> @geom.PathSpan raise {
  let points = ctrl.map(c => @geom.HPoint::weighted(p(c.0, c.1), c.2))
  match @geom.SpaceBezier::new(points) {
    Some(span) => Bezier(span)
    None => fail("no span")
  }
}

///|
test "a sketch curve is sampled piece by piece within the tolerance" {
  // On a plane through (1, 2, 3) whose x is +X and whose y is +Z: a line from (0, 0) to (10, 0), then a
  // quarter circle of radius 10 about (10, 10) up to (20, 10).
  let (x, z) = (xyz(1, 0, 0), xyz(0, 0, 1))
  let plane : @values.Plane = { origin: xyz(1, 2, 3), x, y: z, }
  let line : @values.Seg2 = Line(a=@values.vec2(0, 0), b=@values.vec2(10, 0))
  let quarter : @values.Seg2 = Arc(
    center=@values.vec2(10, 10),
    radius=10,
    start=-PI / 2.0,
    sweep=PI / 2.0,
  )
  let curve = sampled(Sampled::on_plane([line, quarter], plane, 0.001, 58))
  // A chord within 0.001 mm of a circle of radius 10 spans 2 acos(1 - 0.0001) = 0.0282845: a quarter
  // turn is 55.5 of them, so 56 chords, each 0.00098 mm from the arc at most.
  assert_eq(curve.points.length(), 2 + 56)
  // One point fewer than that is refused, before the arc is sampled.
  assert_true(Sampled::on_plane([line, quarter], plane, 0.001, 57) is None)
  // The chords of the arc lie up to the tolerance from it, and those of a line on it.
  assert_eq(curve.tolerance, 0.001)
  let straight = sampled(Sampled::on_plane([line], plane, 0.001, 2))
  assert_eq((straight.points.length(), straight.tolerance), (2, 0.0))
  assert_eq(curve.pieces.map(piece => piece.last), [1, 57])
  for index, arrives in [x, z] {
    assert_true(near(curve.pieces[index].leaves, x))
    assert_true(near(curve.pieces[index].arrives, arrives))
  }
  // Half way round, at 45 degrees below the centre's level.
  let half = 10.0 * @det.sqrt(0.5)
  for
    at in [
      (0, xyz(1, 2, 3)),
      (1, xyz(11, 2, 3)),
      (57, xyz(21, 2, 13)),
      (29, xyz(11.0 + half, 2, 13.0 - half)),
    ] {
    assert_true(near(curve.points[at.0], at.1))
  }
  for sample in curve.points[1:] {
    assert_true((sample.dist(xyz(11, 2, 13)) - 10.0).abs() < 1.0e-9)
  }
  // A quarter of an ellipse of 400 x 240 mm and of one of 50 x 3 mm, each a conic of weight cos 45
  // degrees: the middle of every chord lies within the tolerance of the ellipse.
  let xy : @values.Plane = { origin: p(0, 0), x, y: p(0, 1), }
  for axes in [(200.0, 120.0), (25, 1.5)] {
    let (a, b) = axes
    let quarter : @values.Seg2 = Conic(
      a=@values.vec2(a, 0),
      apex=@values.vec2(a, b),
      b=@values.vec2(0, b),
      w=@det.sqrt(0.5),
    )
    let curve = sampled(
      Sampled::on_plane([quarter], xy, 0.001, MAX_SOURCE_POINTS),
    )
    for chord in chords(curve) {
      assert_true(off_ellipse((chord.0 + chord.1).scale(0.5), a, b) < 0.001)
    }
  }
  // A full circle of radius 10 km takes 6.2832 / (2 sqrt(2 * 1e-10)) = 222144 chords, more than a
  // profile has points.
  let huge : @values.Seg2 = Arc(
    center=@values.vec2(0, 0),
    radius=1.0e7,
    start=0,
    sweep=@values.TAU,
  )
  assert_true(
    Sampled::on_plane([huge], plane, 0.001, MAX_SOURCE_POINTS) is None,
  )
  // A repeated sample is dropped, and a piece without length is none.
  let curve = Sampled::polyline([])
  curve.push([p(0, 0), p(0, 0), p(1, 0)], x, x)
  curve.push([p(1, 0), p(1, 0)], z, z)
  curve.push([p(1, 0), p(1, 2)], z, z)
  assert_eq(curve.points, [p(0, 0), p(1, 0), p(1, 2)])
  assert_eq(curve.pieces.map(piece => piece.last), [1, 2])
}

///|
test "a curve in space is sampled span by span within the tolerance" {
  let along = (spans, limit) => Sampled::along(spans, 0.001, limit)
  // The parabola y = x2 from 0 to 1 as a span of degree 2. Over a step h of x its middle control lies
  // h2 / 2 below the chord, which rises by the sum s of its ends' x: that is h2 / 2 / sqrt(1 + s2) from
  // it. Halved to h = 1/16 that is 0.00195 / sqrt(1 + s2), within 0.001 from s = 27/16 on, so for the
  // last three steps; the first 13 are halved once more, to 0.00049 below the chord. 3 + 26 chords.
  let parabola = bezier([(0, 0, 1), (0.5, 0, 1), (1, 1, 1)])
  let curve = sampled(along([parabola], 30))
  assert_eq(curve.points.length(), 30)
  for index, point in curve.points {
    let x = if index < 26 {
      index.to_double() / 32.0
    } else {
      (index - 13).to_double() / 16.0
    }
    assert_true(near(point, p(x, x * x)))
  }
  // It leaves along +X and arrives along (1, 2).
  assert_true(near(curve.pieces[0].leaves, p(1, 0)))
  assert_true(near(curve.pieces[0].arrives, p(@det.sqrt(0.2), @det.sqrt(0.8))))
  assert_true(along([parabola], 29) is None)
  // A line, a quarter circle of radius 10 about (10, 10) in 56 chords (as in a sketch), and a span of
  // an edge with a corner at each end: a piece each, with its own directions.
  let line : @geom.PathSpan = Line(a=p(0, 0), b=p(10, 0))
  let quarter : @geom.PathSpan = Arc(
    a=p(10, 0),
    center=p(10, 10),
    axis=xyz(0, 0, 2),
    angle=PI / 2.0,
  )
  let bent = bezier([(20, 10, 1), (14, 10, 1), (14, 16, 1)])
  // The line and the arc take 2 + 56 points and no fewer; a line's chord lies on it.
  let arc = sampled(along([line, quarter], 58))
  assert_eq((arc.points.length(), arc.tolerance), (58, 0.001))
  assert_true(along([line, quarter], 57) is None)
  assert_eq(sampled(along([line], 2)).tolerance, 0)
  let curve = sampled(along([line, quarter, bent], MAX_SOURCE_POINTS))
  assert_eq(curve.pieces.length(), 3)
  assert_eq((curve.pieces[0].last, curve.pieces[1].last), (1, 57))
  let half = 10.0 * @det.sqrt(0.5)
  assert_true(near(curve.points[29], p(10.0 + half, 10.0 - half)))
  assert_true(near(curve.points[57], p(20, 10)))
  let (right, up, left) = (p(1, 0), p(0, 1), p(-1, 0))
  for index, expected in [(right, right), (right, up), (left, up)] {
    assert_true(near(curve.pieces[index].leaves, expected.0))
    assert_true(near(curve.pieces[index].arrives, expected.1))
  }
  // A quarter of the ellipse of 400 x 240 mm as an edge has it: a span of degree 2 whose middle control
  // weighs cos 45 degrees. Its samples lie on the ellipse, and the middle of every chord within the
  // tolerance of it.
  let quarter = bezier([(200, 0, 1), (200, 120, @det.sqrt(0.5)), (0, 120, 1)])
  let curve = sampled(along([quarter], MAX_SOURCE_POINTS))
  assert_true(curve.points.length() > 64)
  for chord in chords(curve) {
    let (a, b) = chord
    assert_true(off_ellipse(a, 200, 120) < 1.0e-9)
    assert_true(off_ellipse(b, 200, 120) < 1.0e-9)
    assert_true(off_ellipse((a + b).scale(0.5), 200, 120) < 0.001)
  }
  // A full circle smaller than the tolerance is the two chords of its halves.
  let dot : @geom.PathSpan = Arc(
    a=p(1.0e-4, 0),
    center=p(0, 0),
    axis=xyz(0, 0, 1),
    angle=@values.TAU,
  )
  let curve = sampled(along([dot], MAX_SOURCE_POINTS))
  assert_eq(curve.points.length(), 3)
  assert_true(near(curve.points[1], p(-1.0e-4, 0)))
  // An arc about no axis does not evaluate.
  let flat : @geom.PathSpan = Arc(
    a=p(1, 0),
    center=p(0, 0),
    axis=p(0, 0),
    angle=1,
  )
  assert_true(along([flat], MAX_SOURCE_POINTS) is None)
}

///|
test "an arc turning by a negative angle leaves and arrives the way it runs" {
  // A line from (0, 0) to (10, 0), then the half circle of radius 5 about (10, -5) down to (10, -10),
  // clockwise seen from +Z: a turn of -pi about +Z, or of +pi about -Z. Either way it leaves (10, 0)
  // heading right, as the line arrives there, and arrives heading left.
  let line : @geom.PathSpan = Line(a=p(0, 0), b=p(10, 0))
  // The outline is closed through (0, -10): its corners are there and at (0, 0), of 90 degrees each.
  // From (0, 0) round to (0, -10) it is 10 + 5 pi + 10 = 35.7 mm, and back 10 mm: of sixteen segments
  // 12 of 2.98 mm and 4 of 2.5 mm, so the columns of the first ring that stay sharp are its controls 0
  // and 12, over two layers.
  let back = path([p(10, -10), p(0, -10), p(0, 0)])
  for turned in [(1.0, -PI), (-1, PI)] {
    let half : @geom.PathSpan = Arc(
      a=p(10, 0),
      center=p(10, -5),
      axis=xyz(0, 0, turned.0),
      angle=turned.1,
    )
    let curve = sampled(Sampled::along([line, half], 0.001, MAX_SOURCE_POINTS))
    // It is the right-hand half of the circle, down to (10, -10).
    for sample in curve.points[1:] {
      assert_true(
        sample.x > 10.0 - 1.0e-9 &&
        (sample.dist(p(10, -5)) - 5.0).abs() < 1.0e-9,
      )
    }
    assert_true(near(curve.points[curve.points.length() - 1], p(10, -10)))
    assert_true(near(curve.pieces[1].leaves, p(1, 0)))
    assert_true(near(curve.pieces[1].arrives, p(-1, 0)))
    let front = path(
      curve.points,
      pieces=curve.pieces,
      tolerance=curve.tolerance,
    )
    let cage = extruded([front, back], None, settings(16, 30, false))
    assert_eq(cage.creases, [(0, 16), (12, 28), (16, 32), (28, 44)])
  }
}

///|
test "a source curve is measured for its reach, its length and the ends it shares" {
  // 60000 and 80000 mm along two axes are 100000 mm from the origin, which is in reach; a millimetre
  // along the third is beyond it, and so is what is no point.
  assert_false(out_of_reach([p(0, 0), p(60000, 80000)]))
  assert_false(out_of_reach([]))
  assert_true(out_of_reach([p(0, 0), xyz(60000, 80000, 1)]))
  assert_true(out_of_reach([p(100000.1, 0)]))
  assert_true(out_of_reach([p(@double.not_a_number, 0)]))
  assert_true(out_of_reach([p(0, @double.infinity)]))
  // Two chords of 4e-8 mm are shorter than two curves that join may be apart, 1e-7 mm. Two of 6e-8 mm
  // are not, though their ends are 8.5e-8 mm apart.
  let curve = Sampled::polyline
  assert_true(curve([p(0, 0), p(4.0e-8, 0), p(4.0e-8, 4.0e-8)]).is_short())
  assert_false(curve([p(0, 0), p(6.0e-8, 0), p(6.0e-8, 6.0e-8)]).is_short())
  assert_true(curve([]).is_short())
  assert_false(curve([p(0, 0), p(1, 0)]).is_short())
  // The four sides of a rectangle meet two by two, and so do the two ends of one closed curve. A fifth
  // curve from a corner is a third end there, and a sixth that stops 5e-8 mm from that corner a fourth;
  // one that stops 2e-7 mm from it is not.
  let branching = rectangle().map(side => curve(side.points))
  assert_eq(ends_meeting(branching), 2)
  assert_eq(ends_meeting([curve([p(0, 0), p(1, 0), p(0, 0)])]), 2)
  assert_eq(ends_meeting([]), 0)
  assert_eq(ends_meeting([curve([p(0, 0), p(1, 0)])]), 1)
  branching.push(curve([p(40, 30), p(50, 40)]))
  assert_eq(ends_meeting(branching), 3)
  branching.push(curve([p(60, 30), p(40.0 + 5.0e-8, 30)]))
  assert_eq(ends_meeting(branching), 4)
  branching.push(curve([p(60, 50), p(40, 30.0 + 2.0e-7)]))
  assert_eq(ends_meeting(branching), 4)
}
