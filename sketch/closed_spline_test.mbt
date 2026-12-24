// Closed splines and splines with knots and weights of their own: the tests in
// `crates/sketch/src/periodic.rs`, and those of `crates/sketch/src/tests.rs`.
// Left out: links and saving.

///|
fn cubic(s : @values.Seg2) -> FixedArray[@values.Vec2] {
  guard! s is Cubic(p0~, p1~, p2~, p3~)
  [p0, p1, p2, p3]
}

///|
fn point_at(s : @values.Seg2, t : Double) -> @values.Vec2 {
  @profile.Seg2Geom::point_at(s, t)
}

///|
fn uneven_loop() -> Array[@values.Vec2] {
  [v(0.0, 0.0), v(4.0, 0.0), v(3.0, 2.0), v(-1.0, 1.0), v(0.0, 0.0)]
}

///|
test "a closed fit spline is smooth all round, and the natural one is not" {
  let p = uneven_loop()
  let curves = @sketch.periodic_beziers(p).map(cubic)
  for i, a in curves {
    let j = (i + 1) % curves.length()
    let b = curves[j]
    let (ha, hb) = (dist(p[i], p[i + 1]), dist(p[j], p[j + 1]))
    assert_eq(a[3], b[0])
    near2((a[3] - a[2]).scale(3.0 / ha), (b[1] - b[0]).scale(3.0 / hb), 1.0e-12)
    near2(
      (a[3] - a[2].scale(2.0) + a[1]).scale(6.0 / (ha * ha)),
      (b[2] - b[1].scale(2.0) + b[0]).scale(6.0 / (hb * hb)),
      1.0e-12,
    )
  }
  let natural = @sketch.fit_beziers_mode(p, false).map(cubic)
  let last = natural[natural.length() - 1]
  assert_true(
    dist(unit(natural[0][1] - natural[0][0]), unit(last[3] - last[2])) > 0.01,
  )
}

///|
test "a closed fit spline refuses two places and hostile points" {
  let (a, b) = (v(0.0, 0.0), v(1.0, 0.0))
  for
    p in [
      [a, b, a, b, a],
      [a, b, v(0.0, 1.0), b],
      [a, b, v(@double.infinity, 1.0), a],
      Array::make(501, a),
    ] {
    assert_true(refuses(() => @sketch.periodic_beziers(p) |> ignore))
  }
}

///|
/// Two closed splines that share a point close through it, wherever one of their
/// ends is dragged. Ends held apart, or a spline collapsed, are refused, and the
/// sketch stays as it was.
test "the solver closes shared points and refuses held or collapsed ones" {
  let sk = @sketch.Sketch::new()
  let p = add_points(sk, [
    v(0.0, 0.0),
    v(4.0, 0.0),
    v(3.0, 2.0),
    v(0.0, 0.0),
    v(-4.0, 0.0),
    v(-3.0, -2.0),
    v(0.0, 0.0),
  ])
  let (first, seam, last) = (p[0], p[3], p[6])
  for pts in [[first, p[1], p[2], seam], [seam, p[4], p[5], last]] {
    sk.add_curve(@sketch.CurveKind::spline(pts, periodic=true)) |> ignore
  }
  sk.points[first].pos = v(0.2, 0.1)
  assert_true(sk.solve_with(hold={ points: [first], radii: [], }).ok())
  assert_eq(at(sk, first), at(sk, seam))
  assert_eq(at(sk, first), at(sk, last))
  sk.validate_periodic_splines()
  let fixed = sk.copy()
  fixed.points[first].fixed = true
  fixed.points[seam].fixed = true
  fixed.points[seam].pos = at(fixed, seam) + v(1.0e-8, 0.0)
  let before = @debug.to_string(fixed)
  assert_true(!fixed.solve().ok())
  assert_eq(@debug.to_string(fixed), before)
  sk.points[p[1]].pos = at(sk, first)
  let before = @debug.to_string(sk)
  let hold : @sketch.Hold = { points: [first, p[1]], radii: [], }
  assert_true(!sk.solve_with(hold~).ok())
  assert_eq(@debug.to_string(sk), before)
}

///|
/// Six control points around a lopsided loop.
fn closed_control_points() -> Array[@values.Vec2] {
  [
    v(0.0, 0.0),
    v(12.0, -2.0),
    v(20.0, 8.0),
    v(10.0, 16.0),
    v(-3.0, 12.0),
    v(-6.0, 3.0),
  ]
}

///|
fn closed_control_curve(
  cv : Array[@values.Vec2],
  degree : Int32,
) -> (@sketch.Sketch, Int32) raise {
  let sk = @sketch.Sketch::new()
  let pts = add_points(sk, cv)
  let c = sk.add_curve(
    @sketch.CurveKind::spline(pts, control=true, degree~, periodic=true),
  )
  (sk, c)
}

///|
/// The textbook's piece `i` of the closed uniform cubic spline (Piegl & Tiller,
/// eq. 3.3), without knots.
fn cyclic_cubic(
  cv : Array[@values.Vec2],
  i : Int32,
  t : Double,
) -> @values.Vec2 {
  let n = cv.length()
  fn p(k : Int32) {
    cv[(k + n) % n]
  }

  p(i - 1).scale((-t * t * t + 3.0 * t * t - 3.0 * t + 1.0) / 6.0) +
  p(i).scale((3.0 * t * t * t - 6.0 * t * t + 4.0) / 6.0) +
  p(i + 1).scale((-3.0 * t * t * t + 3.0 * t * t + 3.0 * t + 1.0) / 6.0) +
  p(i + 2).scale(t * t * t / 6.0)
}

///|
fn shoelace(p : Array[@values.Vec2]) -> Double {
  let mut sum = 0.0
  for i, a in p {
    sum += cross(a, p[(i + 1) % p.length()])
  }
  sum.abs() / 2.0
}

///|
test "a closed control spline is C2 across its closing point" {
  let cv = closed_control_points()
  let (sk, c) = closed_control_curve(cv, 3)
  let segs = sk.exact_pieces(c).map(cubic)
  assert_eq(segs.length(), cv.length())
  for i, a in segs {
    let b = segs[(i + 1) % segs.length()]
    near2(a[3], b[0], 1.0e-9)
    near2(a[3] - a[2], b[1] - b[0], 1.0e-9)
    near2(a[3] - a[2].scale(2.0) + a[1], b[2] - b[1].scale(2.0) + b[0], 1.0e-9)
  }
}

///|
test "a closed control spline is the closed cubic spline of its points" {
  let cv = closed_control_points()
  let n = cv.length()
  let (sk, c) = closed_control_curve(cv, 3)
  for k, s in sk.exact_pieces(c) {
    for step in 0..<=20 {
      let t = step.to_double() / 20.0
      near2(point_at(s, t), cyclic_cubic(cv, (k + 1) % n, t), 1.0e-9)
    }
  }
  let reference = []
  for i in 0..<n {
    for k in 0..<200 {
      reference.push(cyclic_cubic(cv, i, k.to_double() / 200.0))
    }
  }
  let mut perimeter = 0.0
  for i, a in reference {
    perimeter += dist(a, reference[(i + 1) % reference.length()])
  }
  // Chords within a thousandth of the curve enclose its area to within that much
  // along its length.
  near(shoelace(sk.polyline(c)), shoelace(reference), perimeter * 1.0e-3)
  let before = positions(sk)
  solved(sk) |> ignore
  assert_eq(positions(sk), before)
  sk.validate_periodic_splines()
}

///|
test "a closed control spline needs one point more than its degree" {
  let cv = closed_control_points()
  for n in 0..<=3 {
    assert_true(
      refuses(() => closed_control_curve(cv[:n].to_owned(), 3) |> ignore),
    )
  }
  closed_control_curve(cv[:4].to_owned(), 3).0.validate_periodic_splines()
  assert_true(
    refuses(() => closed_control_curve(cv[:5].to_owned(), 5) |> ignore),
  )
}

///|
/// The weighted cubic from its definition: the unit tangent where it is nearest
/// to `q`, and the distance to there.
fn rational_tangent_nearest(
  ctrl : Array[@values.Vec2],
  w : Array[Double],
  q : @values.Vec2,
) -> (@values.Vec2, Double) {
  fn at(t : Double) {
    let u = 1.0 - t
    let b = [u * u * u, 3.0 * t * u * u, 3.0 * t * t * u, t * t * t]
    let mut den = 0.0
    let mut sum = v(0.0, 0.0)
    for i in 0..<4 {
      den += b[i] * w[i]
      sum = sum + ctrl[i].scale(b[i] * w[i])
    }
    sum.scale(1.0 / den)
  }

  fn gap(t : Double) {
    dist(q, at(t))
  }

  let n = 10000
  let mut i = 0
  for k in 1..<=n {
    if gap(k.to_double() / n.to_double()) < gap(i.to_double() / n.to_double()) {
      i = k
    }
  }
  let mut lo = (i.to_double() - 1.0) / n.to_double()
  let mut hi = (i.to_double() + 1.0) / n.to_double()
  for _ in 0..<100 {
    let third = (hi - lo) / 3.0
    if gap(lo + third) < gap(hi - third) {
      hi = hi - third
    } else {
      lo = lo + third
    }
  }
  let t = 0.5 * (lo + hi)
  (unit(at(t + 1.0e-6) - at(t - 1.0e-6)), gap(t))
}

///|
/// The rest of the kinds: see "a line end held on a spline, conic or ellipse is
/// tangent there".
test "a line end held on a closed or weighted spline is tangent there" {
  for weighted in [false, true] {
    let what = if weighted { "weighted" } else { "closed" }
    let sk = @sketch.Sketch::new()
    let ctrl = [v(0.0, 0.0), v(5.0, 15.0), v(15.0, 15.0), v(20.0, 0.0)]
    let weights = [1.0, 2.0, 1.0, 1.0]
    let kind = if weighted {
      @sketch.CurveKind::spline(add_points(sk, ctrl), control=true, nurbs={
        knots: [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0],
        weights,
      })
    } else {
      @sketch.CurveKind::spline(
        add_points(sk, [..ctrl, v(10.0, -8.0)]),
        control=true,
        periodic=true,
      )
    }
    let c = sk.add_curve(kind)
    for p in sk.points {
      p.fixed = true
    }
    let l = sk.add_line(v(-5.0, 25.0), v(8.0, 9.5))
    let (_, end) = ends(sk, l)
    sk.add_constraint(PointOnCurve(p=end, c~)) |> ignore
    let on = solved(sk, what~)
    sk.add_constraint(Tangent(a=l, b=c)) |> ignore
    let rep = solved(sk, what~)
    assert_eq(rep.dof + 1, on.dof, msg=what)
    let (a, b) = line_pts(sk, l)
    let (along, off) = if weighted {
      rational_tangent_nearest(ctrl, weights, b)
    } else {
      tangent_nearest(sk, c, b)
    }
    assert_true(off < 1.0e-6, msg="\{what}: the end is \{off} off the curve")
    let sine = cross(unit(b - a), along)
    assert_true(sine.abs() < 1.0e-6, msg="\{what}: sine \{sine}")
  }
}

///|
test "points on closed splines and on ones with a corner solve accurately" {
  let sk = @sketch.Sketch::new()
  let pts = Array::makei(10, i => {
    let a = @values.TAU * i.to_double() / 10.0
    let r = 20.0 + 3.0 * @det.cos(2.0 * a)
    v(r * @det.cos(a), r * @det.sin(a))
  })
  let c = sk.add_curve(
    @sketch.CurveKind::spline(
      add_points(sk, pts),
      control=true,
      degree=5,
      periodic=true,
    ),
  )
  let q = sk.add_point(v(24.0, 2.0))
  sk.add_constraint(PointOnCurve(p=q, c~)) |> ignore
  assert_true(sk.solve().status is Solved)
  assert_true(tangent_nearest(sk, c, at(sk, q)).1 < 1.0e-6)
  // A corner in the middle, and a point beyond the open end.
  let sk = @sketch.Sketch::new()
  let pts = add_points(sk, [
    v(0.0, 0.0),
    v(4.0, 6.0),
    v(8.0, 6.0),
    v(12.0, 0.0),
    v(16.0, 6.0),
    v(20.0, 6.0),
    v(24.0, 0.0),
  ])
  for p in pts {
    sk.points[p].fixed = true
  }
  let c = sk.add_curve(
    @sketch.CurveKind::spline(pts, control=true, nurbs={
      knots: [0.0, 0.0, 0.0, 0.0, 0.5, 0.5, 0.5, 1.0, 1.0, 1.0, 1.0],
      weights: Array::make(7, 1.0),
    }),
  )
  let on = add_points(sk, [v(12.0, -1.0), v(-1.0, 0.5), v(6.0, 3.0)])
  for p in on {
    sk.add_constraint(PointOnCurve(p~, c~)) |> ignore
  }
  assert_true(sk.solve().status is Solved)
  for p in on {
    assert_true(tangent_nearest(sk, c, at(sk, p)).1 < 1.0e-6)
  }
}

///|
test "reversing a spline keeps a narrow knot at its end" {
  let sk = @sketch.Sketch::new()
  let controls = [v(0.0, 0.0), v(1.0, 2.0), v(2.0, -1.0), v(3.0, 0.0)]
  let nurbs : @sketch.Nurbs = {
    knots: [0.0, 0.0, 0.0, 1.0e-18, 1.0, 1.0, 1.0],
    weights: [1.0, 2.0, 3.0, 1.0],
  }
  nurbs.check(4, 2)
  let c = sk.add_curve(
    @sketch.CurveKind::spline(
      add_points(sk, controls),
      control=true,
      degree=2,
      nurbs~,
    ),
  )
  sk.reverse_spline(c)
  guard! sk.curves[c].kind is Spline(pts~, nurbs=Some(back), ..)
  back.check(4, 2)
  let reversed = pts.map(p => at(sk, p))
  for t in [0.0, 0.1, 0.5, 0.9, 1.0] {
    guard! nurbs.point(controls, 2, t) is Some(a) &&
      back.point(reversed, 2, 1.0 - t) is Some(b)
    near2(a, b, 1.0e-12)
  }
  guard! nurbs.segs(controls, 2) is Some(source) &&
    back.segs(reversed, 2) is Some(spans)
  assert_eq(source.length(), 2)
  for i, a in source {
    let b = spans[spans.length() - 1 - i]
    for t in [0.0, 0.1, 0.5, 0.9, 1.0] {
      near2(point_at(a, t), point_at(b, 1.0 - t), 1.0e-12)
    }
  }
  sk.reverse_spline(c)
  guard! sk.curves[c].kind is Spline(nurbs=Some(twice), ..)
  assert_eq(twice, nurbs)
}

///|
test "reversing a spline with huge knots keeps its geometry" {
  let nurbs : @sketch.Nurbs = {
    knots: [8.0e307, 8.0e307, 9.0e307, 1.0e308, 1.0e308],
    weights: [1.0, 2.0, 1.0],
  }
  let points = [v(0.0, 0.0), v(1.0, 1.0), v(2.0, 0.0)]
  nurbs.check(3, 1)
  let back = nurbs.reversed()
  back.check(3, 1)
  let twice = back.reversed()
  assert_eq(twice.knots[0], nurbs.knots[0])
  assert_eq(twice.knots[4], nurbs.knots[4])
  for i in 0..<=20 {
    let t = i.to_double() / 20.0
    guard! nurbs.point(points, 1, t) is Some(a) &&
      back.point(points.rev(), 1, 1.0 - t) is Some(b) &&
      twice.point(points, 1, t) is Some(c)
    near2(a, b, 1.0e-12)
    near2(a, c, 1.0e-12)
  }
}

///|
test "the extent of a straight spline ignores the scale of its weights" {
  let controls = [v(0.0, 0.0), v(90.0, 0.0), v(17.0, 0.0), v(0.0, 0.0)]
  let t = (978.0 - (978.0 * 978.0 - 4.0 * 657.0 * 270.0).sqrt()) / (2.0 * 657.0)
  let maximum = 270.0 * t - 489.0 * t * t + 219.0 * t * t * t
  for scale in [1.0e-320, 1.0, 1.0e300] {
    let nurbs : @sketch.Nurbs = {
      knots: [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0],
      weights: Array::make(4, scale),
    }
    guard! nurbs.linear_image(controls, 3, 1.0e-12) is Some((a, b)) &&
      nurbs.point(controls, 3, t) is Some(top)
    assert_true(a.x <= 0.0 && a.x > -1.0e-8)
    assert_true(b.x >= maximum && b.x - maximum < 1.0e-8)
    near(top.x, maximum, 1.0e-12)
  }
  let nurbs : @sketch.Nurbs = {
    knots: [0.0, 0.0, 1.0, 1.0],
    weights: [1.0e-320, 1.0e-320],
  }
  guard! nurbs.linear_image([v(0.0, 0.0), v(1.0e-4, 0.0)], 1, 1.0e-14)
    is Some((a, b))
  assert_true(a.x <= 0.0 && b.x >= 1.0e-4 && b.x - a.x < 1.00001e-4)
}

///|
test "fit splines keep their spans as control splines" {
  for periodic in [false, true] {
    for count in [4, 8, 168, 498, 500] {
      let points = Array::makei(count, i => {
        let x = i.to_double()
        if periodic {
          let a = @values.TAU * x / (count - 1).to_double()
          v(10.0 * @det.cos(a), 7.0 * @det.sin(a))
        } else {
          v(0.01 * (x * x) + x * 0.1, @det.sin(x * 0.37) * 3.0)
        }
      })
      if periodic {
        points[count - 1] = points[0]
      }
      let expected = @sketch.fit_beziers_mode(points, periodic)
      let curves = @sketch.Nurbs::from_fit_points(points, periodic)
      if count == 168 {
        assert_eq(curves.length(), 1)
        assert_eq(curves[0].0.length(), count + 2)
      }
      let actual = []
      for curve in curves {
        let (controls, nurbs) = curve
        assert_true(controls.length() <= 500)
        guard! nurbs.segs(controls, 3) is Some(segs)
        actual.append(segs)
      }
      assert_eq(actual.length(), expected.length())
      for i, a in actual {
        for k in 0..<=16 {
          let t = k.to_double() / 16.0
          near2(
            @profile.Seg2Geom::derivative(a, t),
            @profile.Seg2Geom::derivative(expected[i], t),
            1.0e-8,
          )
          near2(point_at(a, t), point_at(expected[i], t), 1.0e-8)
        }
      }
    }
  }
}

///|
test "a spline with its own knots is its spans exactly" {
  let sk = @sketch.Sketch::new()
  // Two cubics end to end, the second twice as long in its parameter.
  let ctrl = [
    v(0.0, 0.0),
    v(1.0, 2.0),
    v(2.0, 2.0),
    v(3.0, 0.0),
    v(4.0, -2.0),
    v(5.0, -2.0),
    v(6.0, 0.0),
  ]
  let nurbs : @sketch.Nurbs = {
    knots: [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 3.0, 3.0, 3.0, 3.0],
    weights: [],
  }
  let pts = add_points(sk, ctrl)
  let s = sk.add_curve(@sketch.CurveKind::spline(pts, control=true, nurbs~))
  let pieces = sk.exact_pieces(s)
  assert_eq(pieces.length(), 2)
  for i, p in cubic(pieces[1]) {
    near2(p, ctrl[3 + i], 1.0e-12)
  }
  // A third of the way is the joint.
  guard! nurbs.point(ctrl, 3, 1.0 / 3.0) is Some(joint)
  near2(joint, ctrl[3], 1.0e-12)
  let back = nurbs.reversed()
  for k in 0..<=12 {
    let t = k.to_double() / 12.0
    guard! nurbs.point(ctrl, 3, t) is Some(a) &&
      back.point(ctrl.rev(), 3, 1.0 - t) is Some(b)
    near2(a, b, 1.0e-12)
  }
  let poly = sk.polyline(s)
  near2(poly[0], ctrl[0], 1.0e-12)
  near2(poly[poly.length() - 1], ctrl[6], 1.0e-12)
  // A quarter circle of radius 2 is one conic.
  let w = 0.5.sqrt()
  let quarter : @sketch.Nurbs = {
    knots: [0.0, 0.0, 0.0, 1.0, 1.0, 1.0],
    weights: [1.0, w, 1.0],
  }
  let arc = [v(2.0, 0.0), v(2.0, 2.0), v(0.0, 2.0)]
  guard! quarter.segs(arc, 2) is Some([Conic(w=cw, ..)]) &&
    quarter.point(arc, 2, 0.5) is Some(mid)
  near(cw, w, 1.0e-12)
  near(len(mid), 2.0, 1.0e-12)
  // The wrong count, not clamped, falling, not finite, too often inside, and a
  // weight that is not positive.
  let nan = @double.not_a_number
  let bad : Array[@sketch.Nurbs] = [
    { knots: [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0], weights: [], },
    {
      knots: [0.0, 0.0, 0.0, 0.5, 1.0, 1.0, 1.0, 3.0, 3.0, 3.0, 3.0],
      weights: [],
    },
    {
      knots: [0.0, 0.0, 0.0, 0.0, 2.0, 1.0, 1.0, 3.0, 3.0, 3.0, 3.0],
      weights: [],
    },
    {
      knots: [0.0, 0.0, 0.0, 0.0, nan, 1.0, 1.0, 3.0, 3.0, 3.0, 3.0],
      weights: [],
    },
    {
      knots: [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0, 3.0, 3.0, 3.0, 3.0],
      weights: [],
    },
    { knots: nurbs.knots, weights: [1.0, 1.0, 0.0, 1.0, 1.0, 1.0, 1.0], },
  ]
  for k in bad {
    assert_true(refuses(() => k.check(ctrl.length(), 3)))
    assert_true(
      refuses(() => {
        sk.add_curve(@sketch.CurveKind::spline(pts, control=true, nurbs=k))
        |> ignore
      }),
    )
    assert_true(k.point(ctrl, 3, 0.5) is None)
    assert_true(k.segs(ctrl, 3) is None)
    assert_true(k.polyline(ctrl, 3).is_empty())
  }
  assert_true(refuses(() => bad[4].check(8, 3)))
  assert_true(
    refuses(() => sk.add_curve(@sketch.CurveKind::spline(pts, nurbs~)) |> ignore),
  )
}

///|
/// Two quarters of an ellipse, raised from conics to a weighted cubic with the
/// joint's knot three times, are those two conics again.
test "a weighted cubic raised from conics is its conics" {
  let sk = @sketch.Sketch::new()
  let w = 0.5.sqrt()
  let (c, a, b) = (v(9.0, 1.0), v(5.0, 0.0), v(0.0, 2.0))
  let quarters = [[c + a, c + a + b, c + b], [c + b, c + b - a, c - a]]
  fn blend(
    p : (@values.Vec2, Double),
    q : (@values.Vec2, Double),
    t : Double,
  ) -> (@values.Vec2, Double) {
    let (wp, wq) = (p.1 * (1.0 - t), q.1 * t)
    ((p.0.scale(wp) + q.0.scale(wq)).scale(1.0 / (wp + wq)), wp + wq)
  }

  let ctrl = []
  let weights = []
  for k, q in quarters {
    let h = [(q[0], 1.0), (q[1], w), (q[2], 1.0)]
    let raised = [
      h[0],
      blend(h[0], h[1], 2.0 / 3.0),
      blend(h[1], h[2], 1.0 / 3.0),
      h[2],
    ]
    for i, e in raised {
      if k == 0 || i > 0 {
        ctrl.push(e.0)
        weights.push(e.1)
      }
    }
  }
  let nurbs : @sketch.Nurbs = {
    knots: [0.0, 0.0, 0.0, 0.0, 0.5, 0.5, 0.5, 1.0, 1.0, 1.0, 1.0],
    weights,
  }
  let s = sk.add_curve(
    @sketch.CurveKind::spline(add_points(sk, ctrl), control=true, nurbs~),
  )
  let pieces = sk.exact_pieces(s)
  assert_eq(pieces.length(), 2)
  for i, piece in pieces {
    guard! piece is Conic(a~, apex~, b~, w=cw)
    near2(a, quarters[i][0], 1.0e-12)
    near2(apex, quarters[i][1], 1.0e-12)
    near2(b, quarters[i][2], 1.0e-12)
    near(cw, w, 1.0e-12)
  }
  for k in 0..<=40 {
    guard! nurbs.point(ctrl, 3, k.to_double() / 40.0) is Some(q)
    let q = q - c
    near(q.x / 5.0 * (q.x / 5.0) + q.y / 2.0 * (q.y / 2.0), 1.0, 1.0e-12)
  }
  let bent = weights.copy()
  bent[1] = bent[1] * 1.01
  assert_true({ ..nurbs, weights: bent, }.segs(ctrl, 3) is None)
}

///|
/// The spline's point at `u` by the recursion of Cox and de Boor, `u` in [0, 1).
fn cox_de_boor(
  knots : Array[Double],
  pts : Array[@values.Vec2],
  degree : Int32,
  u : Double,
) -> @values.Vec2 {
  fn basis(i : Int32, p : Int32) -> Double {
    if p == 0 {
      return if knots[i] <= u && u < knots[i + 1] { 1.0 } else { 0.0 }
    }
    let left = if knots[i + p] > knots[i] {
      (u - knots[i]) / (knots[i + p] - knots[i]) * basis(i, p - 1)
    } else {
      0.0
    }
    let right = if knots[i + p + 1] > knots[i + 1] {
      (knots[i + p + 1] - u) /
      (knots[i + p + 1] - knots[i + 1]) *
      basis(i + 1, p - 1)
    } else {
      0.0
    }
    left + right
  }

  let mut sum = v(0.0, 0.0)
  for i, q in pts {
    sum = sum + q.scale(basis(i, degree))
  }
  sum
}

///|
test "a spline with uneven knots is the sum of Cox and de Boor" {
  let ctrl = Array::makei(33, i => {
    let x = i.to_double()
    v(x * 0.7, @det.sin(x * 0.9) * 3.0)
  })
  let knots = [0.0, 0.0, 0.0, 0.0]
  let mut at = 0.0
  for i in 0..<29 {
    at += if i < 28 { 1.0 / 64.0 } else { 0.5 }
    knots.push(at)
  }
  knots.append([1.0, 1.0, 1.0, 1.0])
  let nurbs : @sketch.Nurbs = { knots, weights: [], }
  for k in 0..<512 {
    let t = k.to_double() / 512.0
    guard! nurbs.point(ctrl, 3, t) is Some(got)
    near2(got, cox_de_boor(knots, ctrl, 3, t), 1.0e-12)
  }
  guard! nurbs.point(ctrl, 3, 1.0) is Some(end)
  near2(end, ctrl[32], 1.0e-12)
  let sk = @sketch.Sketch::new()
  let c = sk.add_curve(
    @sketch.CurveKind::spline(add_points(sk, ctrl), control=true, nurbs~),
  )
  assert_eq(sk.exact_pieces(c).length(), 30)
}

///|
test "an arc is a weighted spline exactly" {
  let o = v(3.0, -2.0)
  for sweep in [0.3, 1.5, 3.0, 5.0, 6.2] {
    let (from, to) = (from_angle(0.7), from_angle(0.7 + sweep))
    let (pts, nurbs) = @sketch.arc_nurbs(
      o,
      o + from.scale(4.0),
      o + to.scale(9.0),
    )
    nurbs.check(pts.length(), 2)
    for i in 0..<=50 {
      guard! nurbs.point(pts, 2, i.to_double() / 50.0) is Some(p)
      near(dist(p, o), 4.0, 1.0e-12)
    }
    guard! nurbs.point(pts, 2, 1.0) is Some(end) &&
      @sketch.arc_middle(o, o + from.scale(4.0), end) is Some(mid)
    near2(end, o + to.scale(4.0), 1.0e-12)
    near2(mid, o + from_angle(0.7 + sweep / 2.0).scale(4.0), 1.0e-12)
  }
}

///|
test "the axes of a stretched circle and the rho of a point on a conic" {
  // The circle of radius 1 under a shear, against the matrix's singular values.
  let (u, w) = (v(3.0, 0.0), v(2.0, 1.0))
  let (major, minor) = @sketch.ellipse_axes(u, w, w)
  near(dot(major, minor), 0.0, 1.0e-12)
  near(len(major) * len(minor), 3.0, 1.0e-12)
  near(dot(major, major) + dot(minor, minor), 14.0, 1.0e-12)
  assert_true(dot(major, u) > 0.0 && dot(minor, w) > 0.0)
  let (a, apex, b) = (v(0.0, 0.0), v(4.0, 6.0), v(10.0, 0.0))
  let mid = v(5.0, 0.0)
  for rho in [0.2, 0.5, 0.8] {
    let on = mid + (apex - mid).scale(rho)
    near(@sketch.conic_rho_from_point(a, apex, b, on), rho, 1.0e-12)
  }
  assert_eq(@sketch.conic_rho_from_point(a, mid, b, apex), 0.5)
}

///|
test "points on a long weighted spline that moves with them" {
  let n = 100
  let ctrl = Array::makei(n, i => {
    let x = i.to_double()
    v(x, 3.0 * @det.sin(0.3 * x))
  })
  let knots = Array::makei(n + 4, i => {
    let k = if i < 3 { 0 } else if i > n { n - 3 } else { i - 3 }
    k.to_double()
  })
  let weights = Array::makei(n, i => if i % 2 == 0 { 1.0 } else { 1.5 })
  let sk = @sketch.Sketch::new()
  let c = sk.add_curve(
    @sketch.CurveKind::spline(add_points(sk, ctrl), control=true, nurbs={
      knots,
      weights,
    }),
  )
  let on = add_points(sk, [v(30.2, 5.0), v(70.4, -5.0)])
  for p in on {
    sk.add_constraint(PointOnCurve(p~, c~)) |> ignore
  }
  solved(sk) |> ignore
  let now = ctrl.mapi((i, _) => at(sk, i + 1))
  for p in on {
    guard! @fit.rational_closest(now, 3, knots, weights, at(sk, p))
      is Some((q, _))
    near2(at(sk, p), q, 1.0e-6)
  }
}
