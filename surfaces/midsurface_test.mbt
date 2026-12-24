// Midsurfaces against numbers worked out by hand and those the released app (0.70.0) reports for
// the same walls.

///|
fn solid(region : @values.Region2, height : Double) -> @brep.Brep raise {
  @extrude.extrude_region(@values.plane_xy, region, 0.0, height).brep
}

///|
fn profile_of(points : Array[(Double, Double)]) -> @values.Region2 {
  {
    outer: @values.Loop2::polygon(points.map(p => @values.vec2(p.0, p.1))),
    holes: [],
  }
}

///|
fn spec(max : Double) -> @surfaces.MidSpec {
  {
    min_thickness: 0.0,
    max_thickness: max,
    carry_holes: true,
    suppress_holes_below: 0.0,
    stitch: true,
  }
}

///|
/// The midsurface of the walls between pairs of points.
fn mid(
  body : @brep.Brep,
  points : Array[(@values.Vec3, @values.Vec3)],
  spec : @surfaces.MidSpec,
) -> Array[@surfaces.Made] raise {
  let pairs = points.map(p => {
    guard @surfaces.face_on(body, p.0) is Some(f) &&
      @surfaces.face_on(body, p.1) is Some(g) else {
      fail("a point off the body")
    }
    (f, g)
  })
  @surfaces.midsurface(body, pairs, spec)
}

///|
fn why_not(
  body : @brep.Brep,
  points : Array[(@values.Vec3, @values.Vec3)],
  spec : @surfaces.MidSpec,
) -> String {
  try mid(body, points, spec) catch {
    e => e.to_string()
  } noraise {
    _ => "made"
  }
}

///|
test "a plate's sheet, with its hole or without" {
  let r = @values.Loop2::circle(@values.vec2(20.0, 20.0), 6.0)
  let plate = solid({ ..rect(0.0, 0.0, 60.0, 40.0), holes: [r], }, 4.0)
  let wall = [(p3(50.0, 20.0, 0.0), p3(50.0, 20.0, 4.0))]
  let hole = 36.0 * (@values.TAU / 2.0)
  guard mid(plate, wall, spec(6.0)) is [m] else { fail("one body") }
  let (_, area, seen, _) = tuple(m)
  assert_true(near(area, 2400.0 - hole))
  assert_eq(seen, [1, 2, 2])
  let (lo, hi) = corners(m.body)
  assert_true(near(lo.z, 2.0) && near(hi.z, 2.0))
  for
    s in [
      { ..spec(6.0), carry_holes: false, },
      { ..spec(6.0), suppress_holes_below: 12.5, },
    ] {
    guard mid(plate, wall, s) is [m] else { fail("one body") }
    check(m, None, 2400.0, [1, 1, 1], [1, 4, 4])
  }
  guard mid(plate, wall, { ..spec(6.0), suppress_holes_below: 11.5, }) is [m] else {
    fail("one body")
  }
  let (_, area, seen, _) = tuple(m)
  assert_true(near(area, 2400.0 - hole))
  assert_eq(seen, [1, 2, 2])
  assert_eq(
    why_not(plate, wall, { ..spec(6.0), suppress_holes_below: 12.0, }),
    "not supported yet: a hole just as wide as those to fill over",
  )
}

///|
test "two walls meet halfway into each other" {
  let l = solid(
    profile_of([
      (0.0, 0.0),
      (60.0, 0.0),
      (60.0, 4.0),
      (4.0, 4.0),
      (4.0, 30.0),
      (0.0, 30.0),
    ]),
    40.0,
  )
  let walls = [
    (p3(30.0, 0.0, 20.0), p3(30.0, 4.0, 20.0)),
    (p3(0.0, 15.0, 20.0), p3(4.0, 15.0, 20.0)),
  ]
  guard mid(l, walls, spec(6.0)) is [m] else { fail("one body") }
  // 58 and 28 long
  check(m, None, 3440.0, [2, 3, 2], [2, 7, 6])
  assert_eq(m.notes, [])
  assert_eq(mid(l, walls, { ..spec(6.0), stitch: false, }).length(), 2)
}

///|
test "limits, wrong pairs, points off the body" {
  let plate = solid(rect(0.0, 0.0, 60.0, 40.0), 4.0)
  let wall = [(p3(30.0, 20.0, 0.0), p3(30.0, 20.0, 4.0))]
  let apart = "no longer face each other within the thickness limits"
  assert_true(why_not(plate, wall, spec(3.0)).contains(apart))
  assert_true(
    why_not(plate, wall, { ..spec(6.0), min_thickness: 5.0, }).contains(apart),
  )
  assert_true(
    why_not(plate, [(p3(30.0, 20.0, 4.0), p3(60.0, 20.0, 2.0))], spec(6.0)).contains(
      apart,
    ),
  )
  assert_eq(@surfaces.face_on(plate, p3(30.0, 20.0, 9.0)), None)
  let nan = 0.0 / 0.0
  assert_true(why_not(plate, wall, spec(nan)) != "made")
  assert_true(
    why_not(plate, wall, { ..spec(6.0), suppress_holes_below: nan, }) != "made",
  )
}

///|
test "three walls at a line: only where the order of the faces can't matter" {
  let tee = solid(
    profile_of([
      (0.0, 0.0),
      (60.0, 0.0),
      (60.0, 4.0),
      (32.0, 4.0),
      (32.0, 30.0),
      (28.0, 30.0),
      (28.0, 4.0),
      (0.0, 4.0),
    ]),
    40.0,
  )
  let left = (p3(10.0, 0.0, 20.0), p3(10.0, 4.0, 20.0))
  let right = (p3(50.0, 0.0, 20.0), p3(50.0, 4.0, 20.0))
  let up = (p3(28.0, 15.0, 20.0), p3(32.0, 15.0, 20.0))
  // the upright first: two in every one of the app's answers; others as it numbers the faces
  guard mid(tee, [up, left, right], spec(6.0)) is [m] else { fail("one body") }
  check(m, None, 3520.0, [2, 4, 2], [3, 11, 8])
  for order in [[left, right, up], [left, up, right], [right, up, left]] {
    assert_eq(
      why_not(tee, order, spec(6.0)),
      "not supported yet: sewing more than two sheets along one edge, where the order of the body's faces decides which two",
    )
  }
}

///|
/// A blind pocket is named by a point, here at negative coordinates.
test "a pocket below zero is spoken of, not tripped over" {
  let plate = solid(rect(-30.0, -20.0, 0.0, 0.0), 4.0)
  let pocket = @extrude.extrude_region(
      @values.plane_xy,
      rect(-20.0, -15.0, -10.0, -5.0),
      2.0,
      9.0,
    ).brep
  guard @boolean.boolean(plate, pocket, Difference).body is Some(body) else {
    fail("a plate with a pocket")
  }
  guard mid(body, [(p3(-25.0, -10.0, 0.0), p3(-25.0, -10.0, 4.0))], spec(6.0))
    is [m] else {
    fail("one body")
  }
  assert_true(near(tuple(m).1, 600.0))
  assert_true(m.notes.length() > 0)
}
