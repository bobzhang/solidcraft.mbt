// Trims and stitches against numbers worked out by hand and those the released app (0.70.0)
// reports for the designs named (tests/fixtures/*.sc).

///|
fn wall_plane(x : Double) -> @values.Plane {
  { origin: p3(x, 0.0, 0.0), x: p3(0.0, 1.0, 0.0), y: p3(0.0, 0.0, 1.0), }
}

///|
/// The rectangle over y and z at `x`.
fn upright(
  x : Double,
  y0 : Double,
  z0 : Double,
  y1 : Double,
  z1 : Double,
) -> @brep.Brep raise {
  @surfaces.patch(wall_plane(x), rect(y0, z0, y1, z1)).body
}

///|
fn floor(
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
) -> @brep.Brep raise {
  @surfaces.patch(@values.plane_xy, rect(x0, y0, x1, y1)).body
}

///|
test "a rectangle cut by a plane keeps the side of the point" {
  let f = floor(0.0, 0.0, 20.0, 10.0)
  let near_side = @surfaces.trim(
    f,
    Plane(wall_plane(5.0)),
    Side(p3(1.0, 1.0, 0.0)),
  )
  check(near_side, None, 50.0, [1, 1, 1], [1, 4, 4])
  assert_eq(near_side.faces, [
    { origins: [Face(operand=0, face=0)], change: Modified, },
  ])
  let far_side = @surfaces.trim(
    f,
    Plane(wall_plane(5.0)),
    Side(p3(9.0, 1.0, 4.0)),
  )
  check(far_side, None, 150.0, [1, 1, 1], [1, 4, 4])
  assert_eq(
    refusal(() => {
      @surfaces.trim(f, Plane(wall_plane(30.0)), Side(p3(0.0, 0.0, 0.0)))
    }),
    "the tool does not cross the selected faces",
  )
}

///|
test "trim-tool-moved-part-0.62.0: a floor cut by a wall as it is" {
  let f = floor(0.0, 0.0, 20.0, 10.0)
  let wall = upright(2.0, 0.0, -5.0, 10.0, 5.0)
  let m = @surfaces.trim(f, Sheet(wall), Side(p3(6.0, 5.0, 0.0)))
  check(m, None, 180.0, [1, 1, 1], [1, 4, 4])
  // a wall that ends inside the floor parts nothing
  let short = upright(2.0, 1.0, -5.0, 10.0, 5.0)
  assert_eq(
    refusal(() => @surfaces.trim(f, Sheet(short), Side(p3(6.0, 5.0, 0.0)))),
    "the cutting surface does not part this surface: it misses it, only touches it, or ends inside it",
  )
  // the same wall's surface, carried on, does
  let on = @surfaces.trim(f, Face(short, 0), Side(p3(6.0, 5.0, 0.0)))
  check(on, None, 180.0, [1, 1, 1], [1, 4, 4])
}

///|
test "large-patch-trimmed-0.64.0: a square cut by the cylinder that touches its sides" {
  let a = floor(0.0, 0.0, 2.0e4, 2.0e4)
  let c = @surfaces.extrude_sheet(
    @values.plane_xy,
    [[Arc(center=v(1.0e4, 1.0e4), radius=1.0e4, start=0.0, sweep=@values.TAU)]],
    0.0,
    4.0e4,
  )
  let m = @surfaces.trim(a, Face(c.body, 0), Side(p3(1.0e4, 1.0e4, 0.0)))
  check(m, None, 314159266.616, [1, 1, 1], [1, 8, 8], slack=1.0e-8)
}

///|
test "a round hole and a disc from one cylinder" {
  let a = floor(0.0, 0.0, 20.0, 20.0)
  let c = @surfaces.extrude_sheet(
    @values.plane_xy,
    [[Arc(center=v(8.0, 9.0), radius=5.0, start=0.0, sweep=@values.TAU)]],
    -1.0,
    1.0,
  )
  let disc = @surfaces.trim(a, Face(c.body, 0), Side(p3(8.0, 9.0, 0.0)))
  check(disc, None, 78.53981633974483, [1, 1, 1], [1, 1, 1])
  let rest = @surfaces.trim(a, Sheet(c.body), Side(p3(1.0, 1.0, 0.0)))
  let (_, area, _, raw) = tuple(rest)
  assert_true(near(area, 400.0 - 78.53981633974483))
  assert_eq(raw, [1, 5, 5])
}

///|
test "surface-extend-refused-0.62.0: half a cylinder cut level" {
  let h = @surfaces.extrude_sheet(
    @values.plane_xy,
    [[Arc(center=v(0.0, 0.0), radius=10.0, start=0.0, sweep=3.141592653589793)]],
    0.0,
    20.0,
  )
  let at = (z : Double) => { ..@values.plane_xy, origin: p3(0.0, 0.0, z), }
  let m = @surfaces.trim(h.body, Plane(at(15.0)), Side(p3(0.0, 10.0, 1.0)))
  check(m, None, 471.23889803846896, [1, 1, 1], [1, 4, 4])
  // and upright, in halves
  let q = @surfaces.trim(
    h.body,
    Plane(wall_plane(0.0)),
    Side(p3(10.0, 0.0, 1.0)),
  )
  check(q, None, 314.1592653589793, [1, 1, 1], [1, 4, 4])
}

///|
test "mutual-trim-moved-part-0.62.0: a floor and a wall, sewn" {
  let f = floor(-10.0, 0.0, 10.0, 10.0)
  let wall = upright(0.0, 0.0, -10.0, 10.0, 10.0)
  let (a, b) = @surfaces.mutual_trim(
    f,
    wall,
    Side(p3(5.0, 5.0, 0.0)),
    Side(p3(0.0, 5.0, 5.0)),
    false,
  )
  check(a, None, 100.0, [1, 1, 1], [1, 4, 4])
  check(b, None, 100.0, [1, 1, 1], [1, 4, 4])
  let s = @surfaces.stitch([a.body, b.body], 0.0)
  check(s, None, 200.0, [2, 3, 2], [2, 7, 6])
  assert_eq(s.faces.map(f => f.origins), [
    [Face(operand=0, face=0)],
    [Face(operand=1, face=0)],
  ])
  assert_eq(@surfaces.boundary_edges(s.body), 6)
  let high = upright(0.0, 0.0, 1.0, 10.0, 10.0)
  // one that stops short is refused without `extend`
  assert_eq(
    refusal(() => {
      let keep : @surfaces.Keep = Side(p3(5.0, 5.0, 0.0))
      @surfaces.mutual_trim(f, high, keep, keep, false).0
    }),
    "the second surface does not reach the other one: extend it to meet",
  )
}

///|
test "curvature-rounds-uneven-sheet-0.69.0: a bent wall standing on a floor" {
  let dy = 0.1745373558151758
  let w = @surfaces.extrude_sheet(
    @values.plane_xy,
    [[Line(a=v(20.0, dy), b=v(0.0, 0.0)), Line(a=v(0.0, 0.0), b=v(-20.0, dy))]],
    0.0,
    10.0,
  )
  let f = floor(-20.0, -15.0, 20.0, 15.0)
  let (a, b) = @surfaces.mutual_trim(
    w.body,
    f,
    Side(p3(-10.0, 0.0872686779075879, 5.0)),
    Side(p3(0.0, 10.0, 0.0)),
    false,
  )
  let s = @surfaces.stitch([a.body, b.body], 0.0)
  let wall = 20.0 * (400.0 + dy * dy).sqrt()
  check(s, None, wall + 600.0 - 20.0 * dy, [3, 6, 4], [3, 10, 8])
}

///|
test "stitch-moved-part-0.62.0: two squares side by side" {
  let a = floor(0.0, 0.0, 10.0, 10.0)
  let b = floor(10.0, 0.0, 20.0, 10.0)
  let s = @surfaces.stitch([a, b], 0.0)
  check(s, None, 200.0, [1, 1, 1], [2, 7, 6])
  assert_eq(@surfaces.boundary_edges(s.body), 6)
}

///|
test "six patches sewn close to a solid, whichever way they face" {
  let z = (h : Double) => {
    ({ ..@values.plane_xy, origin: p3(0.0, 0.0, h), } : @values.Plane)
  }
  let y = (d : Double) => {
    (
      { origin: p3(0.0, d, 0.0), x: p3(1.0, 0.0, 0.0), y: p3(0.0, 0.0, 1.0), } :
      @values.Plane)
  }
  let sheets = [
    @surfaces.patch(z(0.0), rect(0.0, 0.0, 4.0, 3.0)),
    @surfaces.patch(z(2.0), rect(0.0, 0.0, 4.0, 3.0)),
    @surfaces.patch(y(0.0), rect(0.0, 0.0, 4.0, 2.0)),
    @surfaces.patch(y(3.0), rect(0.0, 0.0, 4.0, 2.0)),
    @surfaces.patch(wall_plane(0.0), rect(0.0, 0.0, 3.0, 2.0)),
    @surfaces.patch(wall_plane(4.0), rect(0.0, 0.0, 3.0, 2.0)),
  ].map(m => m.body)
  let s = @surfaces.stitch(sheets, 0.0)
  check(s, Some(24.0), 52.0, [6, 12, 8], [6, 12, 8])
}

///|
fn through(points : Array[@values.Vec2]) -> Array[@values.Seg2] raise {
  @fit.fit_beziers(points)
}

///|
test "stitch-tee-on-a-spline-knot-0.67.0: three spline walls, a corner on a knot" {
  let curve = through([v(0.0, 0.0), v(30.0, 8.0), v(60.0, -6.0), v(100.0, 0.0)])
  let wall = (h : Double) => {
    @surfaces.extrude_sheet(@values.plane_xy, [curve], 0.0, h, one_curve=(_, _) => {
      true
    }).body
  }
  let a = wall(20.0)
  let b = wall(-20.0)
  let cut = @surfaces.TrimTool::Plane(wall_plane(30.0))
  let b1 = @surfaces.trim(b, cut, Side(p3(10.0, 2.0, -10.0)))
  let b2 = @surfaces.trim(b, cut, Side(p3(80.0, -4.0, -10.0)))
  let s = @surfaces.stitch([a, b1.body, b2.body], 0.0)
  check(s, None, 4238.80359404, [2, 3, 2], [3, 10, 8], slack=1.0e-9)
  assert_eq(@surfaces.boundary_edges(s.body), 7)
}

///|
test "round walls cut aslant all the way round are parted at the seam and where the cut starts" {
  // z = 10 + 0.6 x + 0.8 y over a cylinder of radius 5 along z: highest (15) toward (3, 4); app
  // 0.70.0: 4 edges and 3 vertices, for a cone's cut the same, and for a sphere's at the lowest
  // point along its axis
  let tilted : @values.Plane = {
    origin: p3(0.0, 0.0, 10.0),
    x: p3(-0.8, 0.6, 0.0),
    y: p3(0.6, 0.8, 1.0).scale(0.7071067811865476),
  }
  let tube = @surfaces.extrude_sheet(
    @values.plane_xy,
    [[Arc(center=v(0.0, 0.0), radius=5.0, start=0.0, sweep=6.283185307179586)]],
    0.0,
    30.0,
  )
  for keep in [1.0, 29.0] {
    let m = @surfaces.trim(tube.body, Plane(tilted), Side(p3(0.0, 5.0, keep)))
    assert_eq(m.body.edges.length(), 4)
    assert_eq(m.body.vertices.length(), 3)
    assert_true(
      m.body.vertices.iter().any(v => v.point.dist(p3(3.0, 4.0, 15.0)) < 1.0e-6),
    )
  }
  // square to the wall nothing is highest
  let level = @surfaces.trim(
    tube.body,
    Plane({ ..@values.plane_xy, origin: p3(0.0, 0.0, 10.0), }),
    Side(p3(0.0, 5.0, 1.0)),
  )
  assert_eq(level.body.edges.length(), 3)
}
