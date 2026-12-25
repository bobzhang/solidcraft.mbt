// Ported from solidcore-kernel (nurbs/net_check.rs, nurbs/srf_tool/p3.rs).

///|
fn clamped_knots(count : Int32, degree : Int32) -> Array[Double] {
  let spans = count - degree
  Array::makei(count + degree + 1, i => {
    (i - degree).to_double().fmax(0.0).fmin(spans.to_double()) /
    spans.to_double()
  })
}

///|
fn cubic_net(points : Array[Array[@values.Vec3]]) -> ControlNet {
  {
    degree: (3, 3),
    knots: (
      clamped_knots(points.length(), 3),
      clamped_knots(points[0].length(), 3),
    ),
    points,
    weights: None,
    domain: ((0.0, 1.0), (0.0, 1.0)),
    clamped: (true, true),
    trimmed: false,
    forward: Some(true),
    ties: [],
  }
}

///|
/// A gently curved net of points 10 apart.
fn even_net(rows : Int32, cols : Int32) -> Array[Array[@values.Vec3]] {
  Array::makei(rows, i => {
    Array::makei(cols, j => {
      let (x, y) = (10.0 * i.to_double(), 10.0 * j.to_double())
      @values.vec3(x, y, 0.01 * (x - 20.0) * (y - 30.0) / 10.0)
    })
  })
}

///|
/// Its rows 2 and 3 with these gaps between them.
fn creased_net(gaps : Array[Double]) -> Array[Array[@values.Vec3]] {
  let net = even_net(6, gaps.length())
  for j, g in gaps {
    net[3][j] = net[2][j] + @values.vec3(g, 0.0, 0.0)
  }
  net
}

///|
fn found(points : Array[Array[@values.Vec3]]) -> NetCheck {
  findings(cubic_net(points), 1.0e-9, NoneRemovable)
}

///|
fn same_number(a : Double, b : Double) -> Bool {
  (a - b).abs() < 1.0e-9
}

///|
test "an even net has no findings" {
  let f = found(even_net(6, 7))
  assert_true((f.spacing - 10.0).abs() < 0.1)
  assert_true(f.near.is_empty() && f.creases.is_empty() && !f.near_truncated)
}

///|
test "two points 0.02 apart nearly coincide and join within half of that" {
  let points = even_net(6, 7)
  points[2][4] = points[2][3] + @values.vec3(0.0, 0.02, 0.0)
  let f = found(points)
  guard f.near is [pair] else { fail("\{f.near.length()} pairs") }
  assert_eq((pair.a, pair.b), ((2, 3), (2, 4)))
  assert_true(same_number(pair.distance, 0.02) && f.creases.is_empty())
  assert_true(pair.join_bound is Some(b) && b == 0.5 * pair.distance)
  assert_true(same_number(pair.midpoint.y, points[2][3].y + 0.01))
  let net = cubic_net(points)
  let tied = findings(
    { ..net, ties: [[(2, 3), (2, 4)]], },
    1.0e-9,
    NoneRemovable,
  )
  assert_true(tied.near.is_empty())
  assert_true(findings(net, 0.05, NoneRemovable).near.is_empty())
}

///|
test "a slipped point is found in a crease that fades evenly" {
  let points = creased_net(Array::makei(8, j => 0.8 - 0.1 * j.to_double()))
  assert_true(found(points).creases.is_empty())
  points[3][4] = points[3][4] + @values.vec3(0.0, 1.5, 0.0)
  let f = found(points)
  guard f.creases is [c] else { fail("\{f.creases.length()} creases") }
  assert_eq((c.across_u, c.lines, c.run), (true, (2, 3), (0, 7)))
  assert_eq(c.law.trend, GapTrend::Falling)
  assert_true(same_number(c.law.start, 0.8) && same_number(c.law.end, 0.1))
  assert_eq(c.law.hard, Some((6, 7)))
  guard c.outliers is [o] else { fail("\{c.outliers.length()} slips") }
  assert_eq((o.index, o.point, o.along_run()), (4, (3, 4), true))
  assert_true(same_number(o.along, 1.5) && same_number(o.across, 0.0))
  assert_true(
    same_number(o.law_gap, 0.4) && same_number(o.off, o.gap - o.law_gap),
  )
  assert_true(same_number(o.gap, (0.4 * 0.4 + 1.5 * 1.5).sqrt()))
  assert_eq((c.turns, c.multiplicity), (0, 3))
  assert_true(c.parameter > 0.0 && c.parameter < 1.0 && f.near.is_empty())
}

///|
test "a hard crease that fades is a design, and a slip in it is found" {
  let fading = [0.0, 0.0, 0.0, 0.05, 0.2, 0.45, 0.8, 1.25]
  for gaps in [fading, Array::makei(8, j => 0.015 * (1 << j).to_double())] {
    let f = found(creased_net(gaps))
    assert_true(f.creases.is_empty() && f.near.is_empty())
  }
  let points = creased_net(fading)
  points[3][5] = points[3][5] + @values.vec3(0.0, 1.5, 0.0)
  guard found(points).creases is [c] else { fail("no crease") }
  assert_eq((c.lines, c.run, c.turns), ((2, 3), (0, 7), 0))
  assert_eq((c.law.trend, c.law.hard), (GapTrend::Rising, Some((0, 4))))
  assert_true(same_number(c.law.start, 0.0) && same_number(c.law.end, 1.25))
  guard c.outliers is [o] else { fail("\{c.outliers.length()} slips") }
  assert_eq((o.index, o.point, o.along_run()), (5, (3, 5), true))
  assert_true(same_number(o.along, 1.5) && same_number(o.across, 0.05))
  assert_true(same_number(o.law_gap, 0.5))
}

///|
test "gaps that come and go turn" {
  let points = even_net(7, 6)
  let gaps = [0.8, 0.5, 0.2, 0.5, 0.8, 0.5, 0.2]
  for i, g in gaps {
    points[i][2] = points[i][1] + @values.vec3(0.0, g, 0.0)
  }
  guard found(points).creases is [c] else { fail("no crease") }
  assert_eq((c.across_u, c.lines, c.run), (false, (1, 2), (0, 6)))
  assert_eq((c.turns, c.outliers.length()), (2, 0))
  assert_eq(c.law.trend, GapTrend::Turning)
  for i, g in gaps {
    assert_true(same_number(c.gaps[i].2, g))
  }
  // Slowly, every step too small to count alone.
  guard found(creased_net([0.8, 0.7, 0.6, 0.5, 0.4, 0.5, 0.6, 0.7])).creases
    is [c] else {
    fail("no crease")
  }
  assert_eq((c.turns, c.outliers.length()), (1, 0))
  assert_eq(c.law.trend, GapTrend::Turning)
}

///|
test "nets that are a point or run far away find nothing" {
  let one = Array::makei(4, _ => Array::make(4, @values.vec3(1.0, 2.0, 3.0)))
  let f = found(one)
  assert_eq((f.spacing, f.near.length(), f.creases.length()), (0.0, 0, 0))
  let far = even_net(5, 5)
  far[0][0] = @values.vec3(1.0e+300, -1.0e+300, 1.0e+300)
  ignore(found(far))
  assert_true(knot_check(cubic_net(far), 0.1) is Skipped("failed"))
}

///|
/// The net with a knot put in along u and along v.
fn with_knots(net : ControlNet, u : Double, v : Double) -> ControlNet raise {
  let line = (ps : Array[@values.Vec3]) => {
    ps.map(p => @geom.HPoint::{ x: p.x, y: p.y, z: p.z, w: 1.0, })
  }
  let back = (hs : Array[@geom.HPoint]) => {
    hs.map(h => @values.vec3(h.x, h.y, h.z))
  }
  let mut ku : Array[Double] = []
  let mut kv : Array[Double] = []
  let rows : Array[Array[@values.Vec3]] = []
  for row in net.points {
    let (k, r) = @nurbs.insert_knot(3, net.knots.1, line(row), v)
    kv = k
    rows.push(back(r))
  }
  let columns : Array[Array[@values.Vec3]] = []
  for j in 0..<rows[0].length() {
    let (k, c) = @nurbs.insert_knot(
      3,
      net.knots.0,
      line(rows.map(r => r[j])),
      u,
    )
    ku = k
    columns.push(back(c))
  }
  let points = Array::makei(columns[0].length(), i => columns.map(c => c[i]))
  { ..net, knots: (ku, kv), points, }
}

///|
/// The point of a net's surface.
fn point_on(net : ControlNet, u : Double, v : Double) -> @values.Vec3 raise {
  let points : Array[@values.Vec3] = []
  for j in 0..<net.points[0].length() {
    points.append(net.points.map(row => row[j]))
  }
  let surface = @nurbs.NurbsSurface::new(
    net.degree,
    (net.knots.0[:], net.knots.1[:]),
    points,
    points.map(_ => 1.0),
  )
  surface.eval(u, v)
}

///|
test "knots that were put in can go again" {
  let hill = even_net(5, 5)
  hill[2][2] = hill[2][2] + @values.vec3(0.0, 0.0, 8.0)
  hill[1][3] = hill[1][3] + @values.vec3(0.0, 0.0, -5.0)
  let net = cubic_net(hill)
  assert_true(knot_check(net, 1.0e-6) is NoneRemovable)
  let more = with_knots(with_knots(net, 0.3, 0.7), 0.3, 0.2)
  guard knot_check(more, 1.0e-6) is Removable(u, v, count, bound) else {
    fail("nothing to remove")
  }
  assert_eq((u, v, count), ([(0.3, 2)], [(0.2, 1), (0.7, 1)], (5, 5)))
  assert_true(bound < 1.0e-9)
  for tolerance in [0.0, -1.0, 0.0 / 0.0] {
    assert_true(knot_check(more, tolerance) is Skipped("tolerance"))
  }
  assert_true(
    knot_check({ ..more, clamped: (true, false), }, 1.0) is Skipped("unclamped"),
  )
}

///|
test "the bound of removed knots holds everywhere" {
  let points = even_net(9, 8)
  for i, row in points {
    for j, p in row {
      let lift = ((i * 7 + j * 5) % 11).to_double() * 0.01
      points[i][j] = p + @values.vec3(0.0, 0.0, lift)
    }
  }
  let net = cubic_net(points)
  for tolerance in [0.03, 0.1, 40.0] {
    let (u, v, left) = without_knots(net, tolerance)
    let thin = { ..net, knots: (u, v), points: left, }
    let bound = greatest_distance(net, u, v, left)
    assert_true(bound <= tolerance)
    let mut most = 0.0
    for i in 0..<=20 {
      for j in 0..<=20 {
        let (s, t) = (i.to_double() / 20.0, j.to_double() / 20.0)
        let apart = (point_on(net, s, t) - point_on(thin, s, t)).len()
        most = most.fmax(apart)
      }
    }
    assert_true(most <= bound)
    if tolerance == 40.0 {
      assert_eq((left.length(), left[0].length()), (4, 4))
      assert_true(most > 0.01)
    }
  }
}
