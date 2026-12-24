// Spline walls carried on in their own surface, against the curve's own polynomial past its end:
// `hump` at t outside 0 to 1, as far as its length asks.

///|
fn hump_at(t : Double) -> (@values.Vec2, @values.Vec2) {
  let s = 1.0 - t
  (
    v(
      15.0 * s * s * t + 36.0 * s * t * t + 18.0 * t * t * t,
      12.0 * s * s * t + 12.0 * s * t * t,
    ),
    v(3.0 * (s * s * 5.0 + 2.0 * s * t * 7.0 + t * t * 6.0), 12.0 * (s - t)),
  )
}

///|
/// The integral over the length of `hump` from `a` to `b` of one, and of the height over -7.
fn hump_run(a : Double, b : Double) -> (Double, Double) {
  let n = 400
  let mut long = 0.0
  let mut high = 0.0
  for i in 0..<=n {
    let (p, d) = hump_at(a + (b - a) * i.to_double() / n.to_double())
    let w = if i == 0 || i == n { 1.0 } else if i % 2 == 1 { 4.0 } else { 2.0 }
    let speed = (d.x * d.x + d.y * d.y).sqrt()
    long = long + w * speed
    high = high + w * speed * (p.y + 7.0)
  }
  let step = (b - a).abs() / (3.0 * n.to_double())
  (long * step, high * step)
}

///|
/// Where `hump` is `d` longer than from 0 to 1, past its end or before its start.
fn hump_on(d : Double, last : Bool) -> Double {
  let mut lo = 0.0
  let mut hi = 2.0
  for _ in 0..<60 {
    let e = (lo + hi) / 2.0
    let run = if last { hump_run(1.0, 1.0 + e) } else { hump_run(-e, 0.0) }
    if run.0 < d {
      lo = e
    } else {
      hi = e
    }
  }
  if last {
    1.0 + lo
  } else {
    -lo
  }
}

///|
fn size_of(d : @values.Vec3) -> Double {
  (d.x * d.x + d.y * d.y + d.z * d.z).sqrt()
}

///|
fn has_corner(m : @surfaces.Made, p : @values.Vec3) -> Bool {
  m.body.vertices.iter().any(q => size_of(q.point - p) <= 1.0e-8)
}

///|
test "a free-form wall carried on in its own surface" {
  let (long, _) = hump_run(0.0, 1.0)
  for x in [(1.0, true), (5.0, true), (1.0, false), (4.0, false)] {
    let (d, last) = x
    let (end, _) = hump_at(if last { 1.0 } else { 0.0 })
    let m = @surfaces.extend_sheet(
      wall(),
      [p3(end.x, end.y, 5.0)],
      Natural,
      Distance(d),
    )
    check(m, None, 10.0 * (long + d), [1, 1, 1], [1, 4, 4])
    let (far, _) = hump_at(hump_on(d, last))
    assert_true(has_corner(m, p3(far.x, far.y, 0.0)))
    assert_true(has_corner(m, p3(far.x, far.y, 10.0)))
  }
}

///|
test "a free-form wall carried on with its curvature" {
  let (long, _) = hump_run(0.0, 1.0)
  // once, and past the wall's own length
  for d in [2.0, 9.0] {
    let m = @surfaces.extend_sheet(
      wall(),
      [p3(18.0, 0.0, 5.0)],
      Curvature,
      Distance(d),
    )
    check(m, None, 10.0 * (long + d), [1, 1, 1], [1, 4, 4])
    guard m.body.faces[0].parameters() is Spline(u_knots~, v_knots~, points~) else {
      fail("not a net")
    }
    // the second derivatives of both pieces at the joint, degree 3 over one span each
    let along_u = points.length() > 2
    let knots = if along_u { u_knots } else { v_knots }
    let row = if along_u { points.map(r => r[0]) } else { points[0] }
    let e = knots[7] - knots[4]
    let old = (row[3] - row[2].scale(2.0) + row[1]).scale(6.0)
    let new_ = (row[5] - row[4].scale(2.0) + row[3]).scale(6.0 / (e * e))
    assert_true(size_of(old - new_) <= 1.0e-8 * size_of(old))
    let slope = (row[3] - row[2]).scale(3.0)
    assert_true(
      size_of(slope - (row[4] - row[3]).scale(3.0 / e)) <=
      1.0e-9 * size_of(slope),
    )
  }
}

///|
test "a turned free-form wall carried on along its profile" {
  let half = (@det.cos(1.0), @det.sin(1.0))
  let (_, moment) = hump_run(0.0, 1.0)
  for x in [(2.0, true), (3.0, false)] {
    let (d, last) = x
    let (end, _) = hump_at(if last { 1.0 } else { 0.0 })
    let t = hump_on(d, last)
    let (_, more) = if last { hump_run(1.0, t) } else { hump_run(t, 0.0) }
    let m = @surfaces.extend_sheet(
      turned_wall(),
      [p3(end.x, -7.0 + 7.0 * half.0, 7.0 * half.1)],
      Natural,
      Distance(d),
    )
    check(m, None, 2.0 * (moment + more), [1, 1, 1], [1, 4, 4])
    let (far, _) = hump_at(t)
    assert_true(has_corner(m, p3(far.x, far.y, 0.0)))
  }
}

///|
test "free-form walls that aren't carried on" {
  let sheet = turned_wall()
  let end = p3(18.0, -7.0 + 7.0 * @det.cos(1.0), 7.0 * @det.sin(1.0))
  for mode in [@surfaces.ExtendMode::Tangent, Curvature] {
    assert_eq(
      refusal(() => @surfaces.extend_sheet(sheet, [end], mode, Distance(1.0))),
      "not supported yet: extending a turned wall out of its own surface",
    )
  }
  // round the axis, where a length isn't one angle
  assert_eq(
    refusal(() => {
      @surfaces.extend_sheet(
        sheet,
        [p3(8.625, 3.0, 0.0)],
        Natural,
        Distance(1.0),
      )
    }),
    "not supported yet: extending a turned wall round its axis",
  )
  // the profile comes down to the axis, 7 below its ends
  assert_eq(
    refusal(() => @surfaces.extend_sheet(sheet, [end], Natural, Distance(12.0))),
    "not supported yet: extending a turned wall to its axis",
  )
}
