// Extensions against numbers worked out by hand and those the released app (0.70.0) reports for
// the designs named.

///|
fn arc_sheet(sweep : Double, height : Double) -> @brep.Brep raise {
  @surfaces.extrude_sheet(
    @values.plane_xy,
    [[Arc(center=v(0.0, 0.0), radius=10.0, start=0.0, sweep~)]],
    0.0,
    height,
  ).body
}

///|
const HALF : Double = 3.141592653589793

///|
const QUARTER : Double = 1.5707963267948966

///|
test "surface-extend-grown-0.62.0: half a cylinder 5 taller" {
  let h = arc_sheet(HALF, 20.0)
  let m = @surfaces.extend_sheet(
    h,
    [p3(0.0, 10.0, 20.0)],
    Natural,
    Distance(5.0),
  )
  check(m, None, 785.398163397, [1, 1, 1], [1, 4, 4], slack=1.0e-9)
  assert_eq(m.faces, [{ origins: [Face(operand=0, face=0)], change: Modified, }])
  // down past the other rim too
  let m = @surfaces.extend_sheet(
    m.body,
    [p3(0.0, 10.0, 0.0)],
    Tangent,
    Distance(5.0),
  )
  check(m, None, 300.0 * HALF, [1, 1, 1], [1, 4, 4])
}

///|
test "surface-extend-refused-0.62.0: a cylinder cut level grows from the cut" {
  let h = arc_sheet(HALF, 20.0)
  let cut = @surfaces.trim(
    h,
    Plane({ ..@values.plane_xy, origin: p3(0.0, 0.0, 15.0), }),
    Side(p3(0.0, 10.0, 1.0)),
  )
  let m = @surfaces.extend_sheet(
    cut.body,
    [p3(0.0, 10.0, 15.0)],
    Natural,
    Distance(5.0),
  )
  check(m, None, 628.318530718, [1, 1, 1], [1, 4, 4], slack=1.0e-9)
}

///|
test "surface-extend-tangent 0.58.0 and 0.67.1: a quarter cylinder runs off flat" {
  let q = arc_sheet(QUARTER, 20.0)
  for
    d, area in { 5.0: 414.159265359, 15.0: 614.159265359, 26.0: 834.159265359 } {
    let m = @surfaces.extend_sheet(
      q,
      [p3(0.0, 10.0, 10.0)],
      Tangent,
      Distance(d),
    )
    check(m, None, area, [1, 1, 1], [1, 4, 4], slack=1.0e-9)
    let (lo, _) = corners(m.body)
    assert_true(near(lo.x, -d))
  }
  // round the axis, in its own surface; and past the arc's start
  let n = @surfaces.extend_sheet(
    q,
    [p3(0.0, 10.0, 10.0)],
    Natural,
    Distance(15.0),
  )
  check(n, None, 100.0 * HALF + 300.0, [1, 1, 1], [1, 4, 4])
  let n = @surfaces.extend_sheet(
    n.body,
    [p3(10.0, 0.0, 10.0)],
    Natural,
    Distance(4.0),
  )
  check(n, None, 100.0 * HALF + 380.0, [1, 1, 1], [1, 4, 4])
  let n = @surfaces.extend_sheet(
    q,
    [p3(10.0, 0.0, 10.0)],
    Tangent,
    Distance(4.0),
  )
  check(n, None, 100.0 * HALF + 80.0, [1, 1, 1], [1, 4, 4])
}

///|
test "surface-extend-tangent-two-faces-0.67.1" {
  let c = @surfaces.extrude_sheet(
    @values.plane_xy,
    [
      [
        Line(a=v(20.0, 0.0), b=v(10.0, 0.0)),
        Arc(center=v(0.0, 0.0), radius=10.0, start=0.0, sweep=QUARTER),
      ],
    ],
    0.0,
    20.0,
  )
  for d, area in { 15.0: 814.159265359, 26.0: 1034.15926536 } {
    let m = @surfaces.extend_sheet(
      c.body,
      [p3(0.0, 10.0, 10.0)],
      Tangent,
      Distance(d),
    )
    check(m, None, area, [2, 3, 2], [2, 7, 6], slack=1.0e-9)
    let both = @surfaces.extend_sheet(
      c.body,
      [p3(0.0, 10.0, 10.0), p3(20.0, 0.0, 10.0)],
      Tangent,
      Distance(d),
    )
    check(both, None, area + d * 20.0, [2, 3, 2], [2, 7, 6])
  }
}

///|
test "surface-extend-hook: a run-off back through its own face is refused" {
  let hook : @values.Seg2 = Cubic(
    p0=v(0.0, 0.0),
    p1=v(15.0, 0.0),
    p2=v(4.0, 12.0),
    p3=v(4.0, 6.0),
  )
  let one = @surfaces.extrude_sheet(@values.plane_xy, [[hook]], 0.0, 20.0)
  let (_, area, _, _) = tuple(one)
  assert_true(near(area, 340.71679444))
  let two = @surfaces.extrude_sheet(
    @values.plane_xy,
    [[Line(a=v(-10.0, 0.0), b=v(0.0, 0.0)), hook]],
    0.0,
    20.0,
  )
  for body in [one.body, two.body] {
    assert_eq(
      refusal(() => {
        @surfaces.extend_sheet(
          body,
          [p3(4.0, 6.0, 10.0)],
          Tangent,
          Distance(10.0),
        )
      }),
      "the extension would run back through the face it extends: extend it a shorter distance, or in another mode",
    )
  }
  let short = @surfaces.extend_sheet(
    one.body,
    [p3(4.0, 6.0, 10.0)],
    Tangent,
    Distance(3.0),
  )
  check(short, None, 400.71679444, [1, 1, 1], [1, 4, 4], slack=1.0e-9)
  let short = @surfaces.extend_sheet(
    two.body,
    [p3(4.0, 6.0, 10.0)],
    Tangent,
    Distance(3.0),
  )
  check(short, None, 600.71679444, [2, 3, 2], [2, 7, 6], slack=1.0e-9)
}

///|
test "extend-up-to-tangent-quarter-cylinder-0.67.0" {
  let q = arc_sheet(QUARTER, 10.0)
  let m = @surfaces.extend_sheet(
    q,
    [p3(0.0, 10.0, 5.0)],
    Tangent,
    UpToPlane(wall_plane(-3.0)),
  )
  check(m, None, 187.079632679, [1, 1, 1], [1, 4, 4], slack=1.0e-9)
}

///|
test "surface-extend-moved-part-0.62.0: a square up to a block and to its face" {
  let sheet = floor(0.0, 0.0, 10.0, 10.0)
  let region : @values.Region2 = {
    outer: rect(20.0, 0.0, 30.0, 10.0).outer,
    holes: [],
  }
  let stop = @extrude.extrude_region(
    { ..@values.plane_xy, origin: p3(0.0, 0.0, -5.0), },
    region,
    0.0,
    10.0,
  )
  let m = @surfaces.extend_sheet(
    sheet,
    [p3(10.0, 5.0, 0.0)],
    Natural,
    UpToBody(stop.brep),
  )
  check(m, None, 200.0, [1, 1, 1], [1, 4, 4])
  let small = @extrude.extrude_region(
    { ..@values.plane_xy, origin: p3(0.0, 0.0, 1.0), },
    region,
    0.0,
    10.0,
  )
  assert_true(
    refusal(() => {
      @surfaces.extend_sheet(
        sheet,
        [p3(10.0, 5.0, 0.0)],
        Natural,
        UpToBody(small.brep),
      )
    }).has_prefix("not supported yet"),
  )
}

///|
test "a flat face pushed out keeps its corners sharp" {
  let sheet = floor(0.0, 0.0, 10.0, 10.0)
  let m = @surfaces.extend_sheet(
    sheet,
    [p3(10.0, 5.0, 0.0), p3(5.0, 10.0, 0.0)],
    Natural,
    Distance(2.0),
  )
  check(m, None, 144.0, [1, 1, 1], [1, 4, 4])
  assert_eq(
    refusal(() => {
      @surfaces.extend_sheet(
        sheet,
        [p3(10.0, 5.0, 0.0)],
        Natural,
        Distance(0.0),
      )
    }),
    "the extension distance must be positive",
  )
}

///|
fn corners(b : @brep.Brep) -> (@values.Vec3, @values.Vec3) {
  let mut lo = p3(1.0e9, 1.0e9, 1.0e9)
  let mut hi = p3(-1.0e9, -1.0e9, -1.0e9)
  for x in b.vertices {
    let p = x.point
    lo = p3(
      @cmp.minimum(lo.x, p.x),
      @cmp.minimum(lo.y, p.y),
      @cmp.minimum(lo.z, p.z),
    )
    hi = p3(
      @cmp.maximum(hi.x, p.x),
      @cmp.maximum(hi.y, p.y),
      @cmp.maximum(hi.z, p.z),
    )
  }
  (lo, hi)
}

///|
test "extend-moved-part-up-to-a-body-0.67.1: a block wider than the sheets" {
  // the block 10 by 80 by 10, put as the design's parts stand to one another: 10 mm past the
  // first sheet and 20 past the second
  let stop = @extrude.extrude_region(
      { ..@values.plane_xy, origin: p3(0.0, 0.0, -5.0), },
      rect(110.0, -10.0, 120.0, 70.0),
      0.0,
      10.0,
    ).brep
  let m = @surfaces.extend_sheet(
    floor(0.0, 0.0, 100.0, 60.0),
    [p3(100.0, 30.0, 0.0)],
    Natural,
    UpToBody(stop),
  )
  check(m, None, 6600.0, [1, 1, 1], [1, 4, 4])
  // the block's near face, by a point on it
  let mut near_face = -1
  for i, f in stop.faces {
    let on = f.loops.all(l => {
      guard l is Edges(edges~) else { return false }
      edges.all(u => {
        let (a, b) = stop.edges[u.edge].vertices
        near(stop.vertices[a].point.x, 110.0) &&
        near(stop.vertices[b].point.x, 110.0)
      })
    })
    if on {
      near_face = i
    }
  }
  let m = @surfaces.extend_sheet(
    floor(0.0, 0.0, 90.0, 40.0),
    [p3(90.0, 20.0, 0.0)],
    Natural,
    UpToFace(stop, near_face),
  )
  check(m, None, 4400.0, [1, 1, 1], [1, 4, 4])
}
