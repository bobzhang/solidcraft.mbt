// Offsets against numbers worked out by hand and those the released app (0.70.0) reports for
// the designs named.

///|
fn chain(points : Array[@values.Vec2]) -> Array[@values.Seg2] {
  let out = []
  for i in 1..<points.length() {
    out.push(@values.Seg2::Line(a=points[i - 1], b=points[i]))
  }
  out
}

///|
fn l_sheet(corner : @values.Vec2) -> @brep.Brep raise {
  @surfaces.extrude_sheet(
    @values.plane_xy,
    [chain([corner, v(0.0, 0.0), v(80.0, 0.0)])],
    0.0,
    40.0,
  ).body
}

///|
test "an L's offsets meet at the mitre, or come apart" {
  let l = l_sheet(v(0.0, 50.0))
  for d, area in { 5.0: 5600.0, -5.0: 4800.0, 2.0: 5360.0 } {
    let m = @surfaces.offset_surface(l, [0, 1], d, corners=Extended)
    check(m, None, area, [2, 3, 2], [2, 7, 6])
    assert_eq(m.faces, [
      { origins: [Offset(operand=0, face=0)], change: Generated, },
      { origins: [Offset(operand=0, face=1)], change: Generated, },
    ])
  }
  let m = @surfaces.offset_surface(l, [0, 1], 5.0)
  check(m, None, 5200.0, [2, 2, 2], [2, 8, 8])
  let (lo, _) = corners(m.body)
  assert_true(near(lo.x, -5.0) && near(lo.y, -5.0))
}

///|
test "surface-offset-welded-l-0.69.0: a leg that closes to nothing" {
  let l = l_sheet(v(35.35533905932738, 35.35533905932738))
  let m = @surfaces.offset_surface(l, [0, 1], -20.7107, corners=Extended)
  check(m, None, 5200.0, [2, 2, 2], [2, 8, 8])
  assert_eq(m.notes, [
    "faces 0, 1 kept apart: the joined offset could not be closed: a face closes to nothing there",
  ])
  let m = @surfaces.offset_surface(l, [0, 1], -21.0, corners=Extended)
  assert_eq(m.notes, [
    "faces 0, 1 kept apart: joined, nothing of face 0's offset would be left",
  ])
  let m = @surfaces.offset_surface(l, [0, 1], -20.7107)
  check(m, None, 5200.0, [2, 2, 2], [2, 8, 8])
  assert_eq(m.notes, [])
}

///|
test "a block's faces: one, two, all" {
  let b = @extrude.extrude_region(
      @values.plane_xy,
      rect(0.0, 0.0, 100.0, 60.0),
      0.0,
      20.0,
    ).brep
  let all = Array::makei(6, i => i)
  let m = @surfaces.offset_surface(b, all, 1.0, corners=Extended)
  check(
    m,
    Some(102.0 * 62.0 * 22.0),
    2.0 * (102.0 * 62.0 + 102.0 * 22.0 + 62.0 * 22.0),
    [6, 12, 8],
    [6, 12, 8],
  )
  let m = @surfaces.offset_surface(b, all, 0.0)
  check(m, Some(120000.0), 18400.0, [6, 12, 8], [6, 12, 8])
  let m = @surfaces.offset_surface(b, all, 1.0)
  check(m, None, 18400.0, [6, 6, 6], [6, 24, 24])
}

///|
test "a cylinder's wall changes radius, a smooth neighbour stays joined" {
  let q = arc_sheet(QUARTER, 20.0)
  let m = @surfaces.offset_surface(q, [0], 2.0)
  check(m, None, 120.0 * HALF, [1, 1, 1], [1, 4, 4])
  let m = @surfaces.offset_surface(q, [0], -2.0)
  check(m, None, 80.0 * HALF, [1, 1, 1], [1, 4, 4])
  let s = @surfaces.extrude_sheet(
      @values.plane_xy,
      [
        [
          Line(a=v(-20.0, 0.0), b=v(0.0, 0.0)),
          Arc(center=v(0.0, -10.0), radius=10.0, start=QUARTER, sweep=-QUARTER),
        ],
      ],
      0.0,
      10.0,
    ).body
  for corners in ([Extended, Apart] : Array[@surfaces.OffsetCorners]) {
    let m = @surfaces.offset_surface(s, [0, 1], -2.0, corners~)
    check(m, None, 200.0 + 60.0 * HALF, [2, 3, 2], [2, 7, 6])
  }
  assert_eq(
    refusal(() => @surfaces.offset_surface(q, [], 2.0)),
    "pick the faces to offset",
  )
  assert_eq(
    refusal(() => @surfaces.offset_surface(q, [3], 2.0)),
    "no such face",
  )
}

///|
test "a thickened quarter cylinder, a tube and a bent strip" {
  let q = arc_sheet(QUARTER, 20.0)
  let m = @surfaces.thicken(q, 2.0, false)
  check(
    m,
    Some(HALF / 4.0 * 44.0 * 20.0),
    10.0 * HALF * 22.0 + HALF / 2.0 * 44.0 + 80.0,
    [6, 12, 8],
    [6, 12, 8],
  )
  let m = @surfaces.thicken(q, 2.0, true)
  check(
    m,
    Some(HALF / 4.0 * 40.0 * 20.0),
    10.0 * HALF * 20.0 + HALF / 2.0 * 40.0 + 80.0,
    [6, 12, 8],
    [6, 12, 8],
  )
  let m = @surfaces.thicken(arc_sheet(2.0 * HALF, 20.0), -2.0, false)
  let (volume, area, _, raw) = tuple(m)
  assert_true(near(volume.unwrap(), HALF * 36.0 * 20.0))
  assert_true(near(area, 2.0 * HALF * 18.0 * 20.0 + 2.0 * HALF * 36.0))
  assert_eq(raw, [4, 6, 4])
  let s = @surfaces.extrude_sheet(
      @values.plane_xy,
      [
        [
          Line(a=v(-20.0, 0.0), b=v(0.0, 0.0)),
          Arc(center=v(0.0, -10.0), radius=10.0, start=QUARTER, sweep=-QUARTER),
        ],
      ],
      0.0,
      10.0,
    ).body
  for d in [2.0, -2.0] {
    let m = @surfaces.thicken(s, d, false)
    let (volume, _, _, raw) = tuple(m)
    // facing the axis, a positive thickness goes in
    let ring = HALF / 4.0 * ((10.0 - d) * (10.0 - d) - 100.0).abs() * 10.0
    assert_true(near(volume.unwrap(), 400.0 + ring))
    assert_eq(raw, [10, 20, 12])
  }
  let l = l_sheet(v(0.0, 50.0))
  // 40 high, the skin 51 and 81 long, the mitre between two walls in one plane
  check(
    @surfaces.thicken(l, 1.0, false),
    Some(40.0 * 131.0),
    40.0 * (130.0 + 132.0 + 2.0) + 2.0 * 131.0,
    [8, 18, 12],
    [10, 20, 12],
  )
}
