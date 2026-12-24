// The original's tests of cyclic fits, compact forms and extents, in
// `solidcore/crates/solidcore-kernel/src/curve/fit_projection.rs`, and tests of
// `rational_closest`, which is the port's own.

///|
fn apart(a : @values.Vec2, b : @values.Vec2) -> Double {
  @det.hypot(a.x - b.x, a.y - b.y)
}

///|
fn cubic(s : @values.Seg2) -> Array[@values.Vec2] {
  match s {
    Cubic(p0~, p1~, p2~, p3~) => [p0, p1, p2, p3]
    _ => []
  }
}

///|
fn weighted(x : Double, w : Double) -> @geom.HPoint {
  { x, y: 0.0, z: 0.0, w, }
}

///|
test "scalar range encloses interior and rational extrema" {
  let ctrl = [0.0, 90.0, 17.0, 0.0].map(x => weighted(x, 1.0))
  let (lo, hi) = @fit.bezier_scalar_range(ctrl, 1.0e-10, Ref(100000))
  let exact = 44.05262897859362
  assert_true(lo <= 0.0 && lo > -1.0e-10)
  assert_true(hi >= exact && hi - exact < 1.0e-10)
  for ratio in [1.0, 1.0e6, 1.0e12] {
    let ctrl = [weighted(0.0, 1.0), weighted(ratio, ratio), weighted(0.0, 1.0)]
    let exact = ratio / (ratio + 1.0)
    let (lo, hi) = @fit.bezier_scalar_range(ctrl, 1.0e-10, Ref(100000))
    assert_true(lo <= 0.0 && lo > -1.0e-10)
    assert_true(hi >= exact && hi - exact < 1.0e-10)
  }
  fn refused(ctrl : Array[@geom.HPoint], work : Int32) -> Bool {
    try @fit.bezier_scalar_range(ctrl, 1.0e-10, Ref(work)) catch {
      _ => true
    } noraise {
      _ => false
    }
  }

  assert_true(refused(ctrl, 0))
  assert_true(refused(Array::make(4, weighted(0.0, 0.0)), 100))
}

///|
test "compact fit reconstructs whole Bezier coefficients" {
  for periodic in [false, true] {
    for count in [4, 8, 168, 498, 499, 500] {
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
      let expected = @fit.fit_beziers(points, periodic~).map(cubic)
      let curves = @fit.fit_splines(points, periodic, 500)
      if count <= 498 {
        assert_eq(curves.length(), 1)
        assert_eq(curves[0].points.length(), count + 2)
      }
      let actual = []
      for c in curves {
        assert_true(c.points.length() <= 500)
        let h = @fit.homogeneous_controls(c.points, c.weights)
        let hi = c.knots[c.knots.length() - 1]
        guard! @fit.bezier_spans(c.knots, h, 3, 0.0, hi) is Some(spans)
        actual.append(spans)
      }
      assert_eq(actual.length(), expected.length())
      for i, span in actual {
        for k, p in span {
          assert_true(apart(v(p.x / p.w, p.y / p.w), expected[i][k]) < 1.0e-8)
        }
      }
    }
  }
}

///|
test "cyclic fit is C2 on unequal chords" {
  let p = [v(0.0, 0.0), v(4.0, 0.0), v(3.0, 2.0), v(-1.0, 1.0), v(0.0, 0.0)]
  let curves = @fit.fit_beziers(p, periodic=true).map(cubic)
  for i, a in curves {
    let j = (i + 1) % curves.length()
    let b = curves[j]
    let (ha, hb) = (apart(p[i], p[i + 1]), apart(p[j], p[j + 1]))
    assert_eq(a[3], b[0])
    assert_true(
      apart((a[3] - a[2]).scale(3.0 / ha), (b[1] - b[0]).scale(3.0 / hb)) <
      1.0e-12,
    )
    assert_true(
      apart(
        (a[3] - a[2].scale(2.0) + a[1]).scale(6.0 / (ha * ha)),
        (b[2] - b[1].scale(2.0) + b[0]).scale(6.0 / (hb * hb)),
      ) <
      1.0e-12,
    )
  }
}

///|
test "line extent ignores shared weight scale and refuses planar controls" {
  let controls = [v(0.0, 0.0), v(90.0, 0.0), v(17.0, 0.0), v(0.0, 0.0)]
  let knots = [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0]
  for scale in [1.0e-320, 1.0, 1.0e300] {
    guard! @fit.linear_image(controls, 3, knots, Array::make(4, scale), 1.0e-12)
      is Some((a, b))
    assert_true(a.x <= 0.0 && a.x > -1.0e-8)
    assert_true(b.x >= 44.05262897859362 && b.x - 44.05262897859362 < 1.0e-8)
  }
  let p = [v(0.0, 0.0), v(90.0, 1.0), v(17.0, 0.0), v(0.0, 0.0)]
  assert_true(@fit.linear_image(p, 3, knots, [], 1.0e-12) is None)
  let p = Array::make(4, v(5.0, 0.0))
  assert_eq(@fit.linear_image(p, 3, knots, [], 1.0e-12), Some((p[0], p[0])))
}

///|
test "fits and control budgets out of range are refused" {
  fn refused(p : Array[@values.Vec2], periodic : Bool, limit : Int32) -> Bool {
    try @fit.fit_splines(p, periodic, limit) catch {
      _ => true
    } noraise {
      _ => false
    }
  }

  assert_true(refused(Array::make(4, v(0.0, 0.0)), true, 500))
  assert_true(refused([v(0.0, 0.0), v(1.0, 0.0)], false, 3))
  assert_true(!refused([v(0.0, 0.0), v(1.0, 0.0)], false, 4))
}

///|
test "the closest point on a weighted spline: a circle's quarter" {
  // Raised to a cubic, so that its weights are not a conic's.
  let w = 0.5.sqrt()
  let mid = (1.0 + 2.0 * w) / 3.0
  let k = 2.0 * w / 3.0 / mid
  let ctrl = [v(10.0, 0.0), v(10.0, 10.0 * k), v(10.0 * k, 10.0), v(0.0, 10.0)]
  let knots = [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0]
  let weights = [1.0, mid, mid, 1.0]
  for
    q in [
      v(3.0, 4.0),
      v(12.0, 5.0),
      v(0.5, 0.1),
      v(10.0 * 0.6, 10.0 * 0.8),
      v(1000.0, 1.0),
    ] {
    guard! @fit.rational_closest(ctrl, 3, knots, weights, q) is Some((p, d))
    let r = @det.hypot(q.x, q.y)
    assert_true(apart(p, q.scale(10.0 / r)) < 1.0e-12)
    // It runs counter-clockwise, square to the radius.
    let len = @det.hypot(d.x, d.y)
    assert_true((d.x * p.x + d.y * p.y).abs() < 1.0e-10 * len)
    assert_true(p.x * d.y - p.y * d.x > 0.0)
  }
  // Beyond its ends the nearest is the end.
  guard! @fit.rational_closest(ctrl, 3, knots, weights, v(3.0, -5.0))
    is Some((p, _))
  assert_eq(p, v(10.0, 0.0))
  assert_true(@fit.rational_closest(ctrl, 3, knots, [], v(0.0, 0.0)) is Some(_))
  let bad = [1.0, 0.0, 1.0, 1.0]
  assert_true(@fit.rational_closest(ctrl, 3, knots, bad, v(0.0, 0.0)) is None)
}

///|
test "the closest point on a weighted spline is as near as any sample" {
  let ctrl = Array::makei(9, i => {
    let x = i.to_double()
    v(x * 3.0, 6.0 * @det.sin(x * 1.7))
  })
  let weights = Array::makei(9, i => if i % 2 == 0 { 1.0 } else { 7.5 })
  let knots = [0.0, 0.0, 0.0, 0.0, 1.0, 1.5, 1.5, 2.5, 4.0, 5.0, 5.0, 5.0, 5.0]
  let h = @fit.homogeneous_controls(ctrl, weights)
  guard! @fit.bezier_spans(knots, h, 3, 0.0, 5.0) is Some(spans)
  let samples = []
  for span in spans {
    for i in 0..<=8000 {
      let p = @geom.bezier_point(span, i.to_double() / 8000.0)
      samples.push(v(p.x / p.w, p.y / p.w))
    }
  }
  for i in 0..<60 {
    let x = i.to_double()
    let q = v(x * 0.45 - 1.0, 7.0 * @det.cos(x * 2.3))
    guard! @fit.rational_closest(ctrl, 3, knots, weights, q) is Some((p, _))
    let mut least = @double.infinity
    let mut off = @double.infinity
    for s in samples {
      if apart(s, q) < least {
        least = apart(s, q)
      }
      if apart(s, p) < off {
        off = apart(s, p)
      }
    }
    let d = apart(p, q)
    assert_true(d <= least + 1.0e-12)
    assert_true(d > least - 0.01)
    // And it is on the curve.
    assert_true(off < 0.02)
  }
}
