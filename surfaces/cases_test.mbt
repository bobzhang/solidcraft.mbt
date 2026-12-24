// Cases of no design: cuts through corners, across holes and walls, sheets that don't fit.

///|
fn slanted(angle : Double, x : Double) -> @values.Plane {
  let (c, s) = (@det.cos(angle), @det.sin(angle))
  { origin: p3(x, 0.0, 0.0), x: p3(c, s, 0.0), y: p3(0.0, 0.0, 1.0), }
}

///|
test "a square cut corner to corner, and across a round hole" {
  let sq = floor(0.0, 0.0, 10.0, 10.0)
  let m = @surfaces.trim(
    sq,
    Plane(slanted(HALF / 4.0, 0.0)),
    Side(p3(9.0, 1.0, 0.0)),
  )
  check(m, None, 50.0, [1, 1, 1], [1, 3, 3])
  // a plate with a round hole, cut through the hole's middle: one piece keeps half the hole
  let hole : @values.Loop2 = {
    segs: [Arc(center=v(10.0, 5.0), radius=2.0, start=0.0, sweep=-@values.TAU)],
  }
  let plate = @surfaces.patch(
    @values.plane_xy,
    region(rect(0.0, 0.0, 20.0, 10.0).outer, [hole]),
  )
  let m = @surfaces.trim(
    plate.body,
    Plane(wall_plane(10.0)),
    Side(p3(1.0, 1.0, 0.0)),
  )
  let (_, area, _, _) = tuple(m)
  assert_true(near(area, 100.0 - 2.0 * HALF))
  // beside the hole: the hole stays whole
  let m = @surfaces.trim(
    plate.body,
    Plane(wall_plane(5.0)),
    Side(p3(10.0, 1.0, 0.0)),
  )
  let (_, area, _, raw) = tuple(m)
  assert_true(near(area, 150.0 - 4.0 * HALF))
  assert_eq(raw, [1, 5, 5])
  // along a side, or past a corner only: nothing is cut
  for plane in [wall_plane(0.0), slanted(3.0 * HALF / 4.0, 0.0)] {
    assert_eq(
      refusal(() => @surfaces.trim(sq, Plane(plane), Side(p3(5.0, 5.0, 0.0)))),
      "the tool does not cross the selected faces",
    )
  }
}

///|
test "two sheets that cross, each cut by the other" {
  let f = floor(-10.0, 0.0, 10.0, 10.0)
  let bent = @surfaces.extrude_sheet(
    { origin: p3(0.0, 0.0, 0.0), x: p3(1.0, 0.0, 0.0), y: p3(0.0, 0.0, 1.0), },
    [chain([v(-3.0, -5.0), v(-3.0, 5.0), v(8.0, 5.0)])],
    -10.0,
    0.0,
  )
  // the wall at x = -3 parts the floor; the floor parts the wall
  let (a, b) = @surfaces.mutual_trim(
    f,
    bent.body,
    Side(p3(5.0, 5.0, 0.0)),
    Side(p3(5.0, 5.0, 5.0)),
    false,
  )
  check(a, None, 130.0, [1, 1, 1], [1, 4, 4])
  let (_, area, _, _) = tuple(b)
  assert_true(near(area, 50.0 + 110.0))
  let s = @surfaces.stitch([a.body, b.body], 0.0)
  let (_, area, _, raw) = tuple(s)
  assert_true(near(area, 290.0))
  assert_eq(raw, [3, 10, 8])
}

///|
test "a wall cut by a round wall, a round wall by a wall" {
  let flat = upright(0.0, -20.0, 0.0, 20.0, 10.0)
  let round = @surfaces.extrude_sheet(
    @values.plane_xy,
    [[Arc(center=v(0.0, 0.0), radius=10.0, start=0.0, sweep=@values.TAU)]],
    0.0,
    10.0,
  )
  let m = @surfaces.trim(flat, Sheet(round.body), Side(p3(0.0, 0.0, 5.0)))
  check(m, None, 200.0, [1, 1, 1], [1, 4, 4])
  let m = @surfaces.trim(flat, Sheet(round.body), Side(p3(0.0, 15.0, 5.0)))
  check(m, None, 100.0, [1, 1, 1], [1, 4, 4])
  let m = @surfaces.trim(round.body, Sheet(flat), Side(p3(-10.0, 0.0, 5.0)))
  let (_, area, _, _) = tuple(m)
  assert_true(near(area, 100.0 * HALF))
  let m = @surfaces.trim(round.body, Sheet(flat), Side(p3(10.0, 0.0, 5.0)))
  let (_, area, _, _) = tuple(m)
  assert_true(near(area, 100.0 * HALF))
}

///|
test "what sewing makes of sheets that don't fit" {
  let a = floor(0.0, 0.0, 10.0, 10.0)
  // apart: two shells side by side
  let far = floor(20.0, 0.0, 30.0, 10.0)
  check(@surfaces.stitch([a, far], 0.0), None, 200.0, [2, 2, 2], [2, 8, 8])
  // half as long a side: the longer one is split
  let half = floor(10.0, 0.0, 20.0, 5.0)
  let s = @surfaces.stitch([a, half], 0.0)
  let (_, area, _, raw) = tuple(s)
  assert_true(near(area, 150.0))
  assert_eq(raw, [2, 8, 7])
  // three at one edge: two are sewn, which two by their order (as the released app counts them)
  let up = upright(10.0, 0.0, 0.0, 10.0, 10.0)
  let b = floor(10.0, 0.0, 20.0, 10.0)
  for
    order in [
      ([a, b, up], 2),
      ([a, up, b], 2),
      ([up, a, b], 2),
      ([b, up, a], 3),
    ] {
    let m = @surfaces.stitch(order.0, 0.0)
    check(m, None, 300.0, [order.1, 4, 2], [3, 11, 8])
  }
  // where rounding would decide, and one twice: refused in words
  let third = 10.0 / 3.0
  let c = floor(0.0, 0.0, third, 10.0)
  let d = floor(third, 0.0, 20.0, 10.0)
  let up = upright(third, 0.0, 0.0, 10.0, 10.0)
  assert_eq(
    refusal(() => @surfaces.stitch([c, d, up], 0.0)),
    "not supported yet: sewing more than two sheets along one edge, where rounding decides which two",
  )
  assert_eq(
    refusal(() => @surfaces.stitch([a, a], 0.0)),
    "not supported yet: sheets that lie on one another",
  )
}

///|
test "an extension up to a flat face, one that never gets there" {
  let sheet = floor(0.0, 0.0, 10.0, 10.0)
  let stop = upright(14.0, 0.0, -5.0, 2.0, 5.0)
  let m = @surfaces.extend_sheet(
    sheet,
    [p3(10.0, 5.0, 0.0)],
    Natural,
    UpToFace(stop, 0),
  )
  check(m, None, 140.0, [1, 1, 1], [1, 4, 4])
  let m = @surfaces.extend_sheet(
    sheet,
    [p3(10.0, 5.0, 0.0)],
    Tangent,
    UpToPlane(slanted(HALF / 4.0, 12.0)),
  )
  // the side runs from (12, 0) to (22, 10)
  check(m, None, 170.0, [1, 1, 1], [1, 4, 4])
  assert_eq(
    refusal(() => {
      @surfaces.extend_sheet(
        sheet,
        [p3(0.0, 5.0, 0.0)],
        Natural,
        UpToFace(stop, 0),
      )
    }),
    "not supported yet: an extension that never reaches the face it extends up to all along the edge",
  )
}

///|
test "a prong pushed out: free of its neighbours, or into them" {
  let outline = (points : Array[@values.Vec2]) => {
    @surfaces.patch(
      @values.plane_xy,
      region(@values.Loop2::polygon(points), []),
    ).body
  }
  // a comb of two prongs level with one another
  let comb = outline([
    v(0.0, 0.0),
    v(30.0, 0.0),
    v(30.0, 10.0),
    v(20.0, 10.0),
    v(20.0, 5.0),
    v(10.0, 5.0),
    v(10.0, 10.0),
    v(0.0, 10.0),
  ])
  let (_, area, _, _) = tuple(
    @surfaces.extend_sheet(comb, [p3(25.0, 10.0, 0.0)], Tangent, Distance(3.0)),
  )
  assert_true(near(area, 280.0))
  // a prong with a bar across its way
  let hook = outline([
    v(0.0, 0.0),
    v(30.0, 0.0),
    v(30.0, 20.0),
    v(0.0, 20.0),
    v(0.0, 15.0),
    v(25.0, 15.0),
    v(25.0, 5.0),
    v(10.0, 5.0),
    v(10.0, 8.0),
    v(0.0, 8.0),
  ])
  let push = (d : Double) => {
    @surfaces.extend_sheet(hook, [p3(5.0, 8.0, 0.0)], Tangent, Distance(d))
  }
  let (_, area, _, _) = tuple(push(5.0))
  let (_, before, _, _) = tuple(
    @surfaces.trim(
      hook,
      Plane(wall_plane(29.0)),
      Regions([p3(5.0, 1.0, 0.0), p3(29.5, 1.0, 0.0)]),
    ),
  )
  assert_true(near(area, before + 50.0))
  assert_eq(
    refusal(() => push(7.5)),
    "not supported yet: an extension that crosses the face's own outline",
  )
}

///|
test "two lines in line turned are two faces" {
  let m = turned(chain([v(0.0, 5.0), v(4.0, 5.0), v(10.0, 5.0)]), HALF)
  let (_, area, _, raw) = tuple(m)
  assert_true(near(area, 50.0 * HALF))
  assert_eq(raw, [2, 7, 6])
}

///|
test "the same in a frame turned every way" {
  let (c, s) = (@det.cos(0.7), @det.sin(0.7))
  let (e, f) = (@det.cos(0.4), @det.sin(0.4))
  let tilt : @values.Plane = {
    origin: p3(3.0, -7.0, 11.0),
    x: p3(c, s, 0.0),
    y: p3(-s * e, c * e, f),
  }
  let n = p3(s * f, -c * f, e)
  let at = (x : Double, y : Double, z : Double) => {
    tilt.origin + tilt.x.scale(x) + tilt.y.scale(y) + n.scale(z)
  }
  let half = @surfaces.extrude_sheet(
      tilt,
      [[Arc(center=v(0.0, 0.0), radius=10.0, start=0.0, sweep=HALF)]],
      0.0,
      20.0,
    ).body
  let level = @surfaces.trim(
    half,
    Plane({ ..tilt, origin: at(0.0, 0.0, 15.0), }),
    Side(at(0.0, 10.0, 1.0)),
  )
  check(level, None, 150.0 * HALF, [1, 1, 1], [1, 4, 4])
  let more = @surfaces.extend_sheet(
    level.body,
    [at(0.0, 10.0, 15.0)],
    Natural,
    Distance(5.0),
  )
  check(more, None, 200.0 * HALF, [1, 1, 1], [1, 4, 4])
  let flat = @surfaces.patch(tilt, rect(-20.0, -20.0, 20.0, 20.0)).body
  let whole = @surfaces.extrude_sheet(
      tilt,
      [[Arc(center=v(0.0, 0.0), radius=10.0, start=0.0, sweep=@values.TAU)]],
      -5.0,
      5.0,
    ).body
  let disc = @surfaces.trim(flat, Sheet(whole), Side(at(0.0, 0.0, 0.0)))
  check(disc, None, 100.0 * HALF, [1, 1, 1], [1, 1, 1])
  // the round wall cut by the flat one, then both sewn: a cup
  let cup = @surfaces.trim(whole, Sheet(flat), Side(at(10.0, 0.0, 3.0)))
  let sewn = @surfaces.stitch([cup.body, disc.body], 0.0)
  let (_, area, _, _) = tuple(sewn)
  assert_true(near(area, 200.0 * HALF))
  assert_eq(@surfaces.boundary_edges(sewn.body), 1)
  let off = @surfaces.offset_surface(half, [0], 1.0)
  check(off, None, 220.0 * HALF, [1, 1, 1], [1, 4, 4])
}
