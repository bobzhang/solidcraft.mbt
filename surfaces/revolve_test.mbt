// Revolved sheets against areas worked out by hand and those the released app reports.

///|
fn turned(
  chain : Array[@values.Seg2],
  sweep : Double,
  start~ : Double = 0.0,
) -> @surfaces.Made raise {
  @surfaces.revolve_sheet(
    @values.plane_xy,
    [chain],
    v(0.0, 0.0),
    v(1.0, 0.0),
    start,
    sweep,
    one_curve=(_, _) => true,
  )
}

///|
test "offset-revolved-spline-0.65.0: a spline turned 60 degrees" {
  // a clamped cubic with the control points (-10, 2) (-10, 4) (-5, 6) (5, 6) (10, 4) (10, 2):
  // its three Bezier spans
  let c = (p0, p1, p2, p3) => @values.Seg2::Cubic(p0~, p1~, p2~, p3~)
  let mid = (a : @values.Vec2, b : @values.Vec2, t : Double) => {
    v(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)
  }
  let p = [
    v(-10.0, 2.0),
    v(-10.0, 4.0),
    v(-5.0, 6.0),
    v(5.0, 6.0),
    v(10.0, 4.0),
    v(10.0, 2.0),
  ]
  // knots 0 0 0 0 1 2 3 3 3 3
  let a2 = mid(p[1], p[2], 0.5)
  let m1 = mid(p[2], p[3], 1.0 / 3.0)
  let m2 = mid(p[2], p[3], 2.0 / 3.0)
  let b1 = mid(p[3], p[4], 0.5)
  let j1 = mid(a2, m1, 0.5)
  let j2 = mid(m2, b1, 0.5)
  let chain = [c(p[0], p[1], a2, j1), c(j1, m1, m2, j2), c(j2, b1, p[4], p[5])]
  let m = turned(chain, HALF / 3.0)
  check(m, None, 117.947650652, [1, 1, 1], [1, 4, 4], slack=1.0e-8)
  assert_eq(m.faces, [
    {
      origins: [Profile(segment=0), Profile(segment=1), Profile(segment=2)],
      change: Generated,
    },
  ])
  // the other way, and from a start: the same area
  let m = turned(chain, -HALF / 3.0, start=1.0)
  check(m, None, 117.947650652, [1, 1, 1], [1, 4, 4], slack=1.0e-8)
}

///|
test "lines and arcs turned: a cylinder, a disc, a cone, a sphere" {
  let line = (a, b) => [@values.Seg2::Line(a~, b~)]
  let tube = turned(line(v(0.0, 5.0), v(10.0, 5.0)), HALF)
  check(tube, None, 50.0 * HALF, [1, 1, 1], [1, 4, 4])
  // the curve runs along x: the face looks to x crossed with z, to the axis
  let (lo, hi) = corners(tube.body)
  assert_true(near(lo.y, -5.0) && near(hi.y, 5.0))
  let thick = @surfaces.thicken(tube.body, 1.0, false)
  let (volume, _, _, _) = tuple(thick)
  assert_true(near(volume.unwrap(), HALF / 2.0 * (25.0 - 16.0) * 10.0))
  let whole = turned(line(v(0.0, 5.0), v(10.0, 5.0)), 2.0 * HALF)
  let (_, area, _, raw) = tuple(whole)
  assert_true(near(area, 100.0 * HALF))
  assert_eq(raw, [1, 3, 2])
  let cone = turned(line(v(0.0, 3.0), v(4.0, 6.0)), HALF)
  // half of pi (3 + 6) 5
  check(cone, None, HALF * 9.0 * 5.0 / 2.0, [1, 1, 1], [1, 4, 4])
  let disc = turned(line(v(0.0, 3.0), v(0.0, 6.0)), HALF)
  check(disc, None, HALF / 2.0 * 27.0, [1, 1, 1], [1, 4, 4])
  let ball = turned(
    [Arc(center=v(0.0, 0.0), radius=5.0, start=0.0, sweep=HALF)],
    2.0 * HALF,
  )
  let (volume, area, _, _) = tuple(ball)
  assert_true(near(area, 100.0 * HALF))
  assert_true(near(volume.unwrap(), 500.0 / 3.0 * HALF))
}

///|
test "a half circle on the axis turned whole either way, on any plane through it" {
  let arc : @values.Seg2 = Arc(
    center=v(0.0, 0.0),
    radius=5.0,
    start=-HALF / 2.0,
    sweep=HALF,
  )
  for angle in [0.0, 0.3, 2.0] {
    let (sin, cos) = @det.sin_cos(angle)
    for sweep in [2.0 * HALF, -2.0 * HALF] {
      let ball = @surfaces.revolve_sheet(
        {
          origin: p3(0.0, 0.0, 0.0),
          x: p3(cos, sin, 0.0),
          y: p3(0.0, 0.0, 1.0),
        },
        [[arc]],
        v(0.0, 0.0),
        v(0.0, 1.0),
        0.0,
        sweep,
      )
      let (volume, area, _, _) = tuple(ball)
      assert_true(near(area, 100.0 * HALF))
      assert_true(near(volume.unwrap(), 500.0 / 3.0 * HALF))
    }
  }
}

///|
test "revolves refused" {
  let line = [@values.Seg2::Line(a=v(0.0, -5.0), b=v(10.0, 5.0))]
  assert_eq(
    refusal(() => turned_(line, HALF)),
    "the curves cross the revolve axis",
  )
  assert_eq(refusal(() => turned_(line, 0.0)), "revolve angle is zero")
  let flat = [@values.Seg2::Line(a=v(0.0, 0.0), b=v(10.0, 0.0))]
  assert_eq(
    refusal(() => turned_(flat, HALF)),
    "the curves lie on the revolve axis",
  )
}

///|
fn turned_(
  chain : Array[@values.Seg2],
  sweep : Double,
) -> @surfaces.Made raise @surfaces.SurfacesError {
  @surfaces.revolve_sheet(
    @values.plane_xy,
    [chain],
    v(0.0, 0.0),
    v(1.0, 0.0),
    0.0,
    sweep,
  )
}
