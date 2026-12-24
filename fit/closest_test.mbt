// From the tests in
// `solidcore/crates/solidcore-kernel/src/curve/fit_projection.rs`.

///|
fn v(x : Double, y : Double) -> @values.Vec2 {
  @values.vec2(x, y)
}

///|
fn closest(
  ctrl : Array[@values.Vec2],
  degree : Int32,
  q : @values.Vec2,
  periodic? : Bool,
  knots? : ArrayView[Double],
  weights? : ArrayView[Double],
) -> @fit.Closest raise {
  @fit.bspline_closest(ctrl, degree, q, periodic?, knots?, weights?).unwrap_or_error(
    Failure("no closest point"),
  )
}

///|
test "closest gives the side of a corner by the way the spline turns" {
  let ctrl = [
    v(-5.575, -4.112),
    v(-1.388, -9.244),
    v(9.693, -2.215),
    v(-0.232, -3.410),
    v(9.615, -6.526),
    v(-7.991, 4.233),
    v(5.294, 0.515),
    v(-6.714, 7.122),
  ]
  let q = v(7.351, 1.229)
  let d = @det.hypot(q.x - 5.294, q.y - 0.515)
  assert_true((d - 2.177394).abs() < 1.0e-6)
  fn side(
    ctrl : Array[@values.Vec2],
    periodic : Bool,
    q : @values.Vec2,
  ) -> Bool raise {
    let hit = closest(ctrl, 1, q, periodic~)
    assert_true((hit.signed_dist.abs() - d).abs() < 1.0e-12)
    assert_false(hit.analytic_grad_ok)
    hit.signed_dist > 0.0
  }

  assert_false(side(ctrl, false, q))
  assert_true(side(ctrl.rev(), false, q))
  fn mirror(p : @values.Vec2) {
    v(p.x, -p.y)
  }

  assert_true(side(ctrl.map(mirror), false, mirror(q)))
  // Closed, with the corner where the line closes: the vertex first, then last.
  for turn in [6, 7] {
    let closed = [..ctrl[turn:], ..ctrl[:turn]]
    assert_false(side(closed, true, q))
    assert_true(side(closed.rev(), true, q))
  }
  // A corner 5e-8 of the way along the knots is a corner all the same.
  let hit = closest(
    [v(-1.0, -1.0), v(0.0, 0.0), v(-2.0, 0.0)],
    1,
    v(1.0, 2.0),
    knots=[0.0, 0.0, 5.0e-8, 1.0, 1.0],
  )
  assert_true((hit.signed_dist + 5.0.sqrt()).abs() < 1.0e-12)
  // A foot inside a span, very near the corner, keeps that span's side.
  let big = 1048576.0
  let hit = closest(
    [v(-big, 0.0), v(0.0, 0.0), v(-big, big)],
    1,
    v(-0.015625, 0.0009765625),
  )
  assert_eq(hit.signed_dist, 0.0009765625)
}

///|
test "closest retains narrow spans and all subspan minima" {
  let hit = closest(
    [v(0.0, 0.0), v(10.0, 0.0), v(10.0, 10.0)],
    1,
    v(5.0, 0.0),
    knots=[0.0, 0.0, 5.0e-16, 1.0, 1.0],
    weights=[1.0, 1.0, 1.0],
  )
  assert_true(hit.signed_dist.abs() < 1.0e-12)
  // Two close minima, at 0.035 (on the curve) and near 0.055.
  let hit = closest(
    [v(1.925, -0.035), v(-43.075, 0.465), v(911.925, 0.965)],
    2,
    v(0.0, 0.0),
  )
  assert_true(hit.signed_dist.abs() < 1.0e-12)
  assert_true(hit.analytic_grad_ok)
}

///|
test "the gradient of the closest distance matches differences" {
  for
    shape in [
      (1, 5, false),
      (2, 7, false),
      (3, 10, false),
      (5, 16, false),
      (7, 12, false),
      (9, 10, false),
      (5, 10, true),
    ] {
    let (degree, count, periodic) = shape
    let ctrl = Array::makei(count, i => {
      if periodic {
        let a = @values.TAU * i.to_double() / count.to_double()
        let r = 20.0 + 3.0 * @det.cos(2.0 * a)
        v(r * @det.cos(a), r * @det.sin(a))
      } else {
        v(i.to_double() * 4.0, 8.0 * @det.sin(i.to_double() * 0.55))
      }
    })
    let q = if periodic {
      v(22.5, 4.0)
    } else {
      v(count.to_double() * 2.0 + 0.3, 2.5)
    }
    let hit = closest(ctrl, degree, q, periodic~)
    assert_true(hit.analytic_grad_ok, msg="degree \{degree}")
    let h = 1.0e-6
    fn dist(q : @values.Vec2) -> Double raise {
      closest(ctrl, degree, q, periodic~).signed_dist
    }

    let dx = (dist(v(q.x + h, q.y)) - dist(v(q.x - h, q.y))) / (2.0 * h)
    let dy = (dist(v(q.x, q.y + h)) - dist(v(q.x, q.y - h))) / (2.0 * h)
    assert_true((dx - hit.normal.x).abs() < 1.0e-6)
    assert_true((dy - hit.normal.y).abs() < 1.0e-6)
    for j in 0..<count {
      let plus = ctrl.copy()
      let minus = ctrl.copy()
      plus[j] = v(ctrl[j].x, ctrl[j].y + h)
      minus[j] = v(ctrl[j].x, ctrl[j].y - h)
      let slope = (
          closest(plus, degree, q, periodic~).signed_dist -
          closest(minus, degree, q, periodic~).signed_dist
        ) /
        (2.0 * h)
      let mut share = 0.0
      for r, i in hit.cp_indices {
        if i == j {
          share -= hit.basis[r] * hit.normal.y
        }
      }
      assert_true((slope - share).abs() < 1.0e-6, msg="degree \{degree} \{j}")
    }
  }
}

///|
test "no closest point for what is no spline" {
  let nan = @double.not_a_number
  let q = v(1.0, 1.0)
  let line = [v(0.0, 0.0), v(1.0, 0.0), v(2.0, 1.0)]
  assert_true(@fit.bspline_closest([], 3, q) is None)
  assert_true(@fit.bspline_closest([q], 3, q) is None)
  assert_true(@fit.bspline_closest([q, v(nan, 0.0)], 3, q) is None)
  assert_true(@fit.bspline_closest(line, 3, v(nan, 0.0)) is None)
  assert_true(@fit.bspline_closest(line, 3, q, periodic=true) is None)
  assert_true(@fit.bspline_closest(line, 1, q, knots=[0.0, 1.0]) is None)
  let knots = [0.0, 0.0, 0.5, 1.0, 1.0]
  assert_true(
    @fit.bspline_closest(line, 1, q, knots~, weights=[1.0, 2.0, 1.0]) is None,
  )
  // A degree out of range is the nearest one that is possible.
  assert_eq(closest(line, 99, q).degree, 2)
  assert_eq(closest(line, -5, q).degree, 1)
}

///|
test "control metadata rejects hostile values and limits effective degree" {
  assert_eq(@fit.uniform_knots(3, 9), (2, [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]))
  let knots = [0.0, 0.0, 0.5, 1.0, 1.0]
  @fit.check_control(3, 1, knots, [])
  let nan = @double.not_a_number
  let bad = [
    ([0.0, 0.0, nan, 1.0, 1.0], []),
    ([0.0, 0.0, 2.0, 1.0, 1.0], []),
    ([0.0, 0.0, 0.0, 1.0, 1.0], []),
    (knots, [1.0, 0.0, 1.0]),
    (knots, [1.0, 1.0]),
    (knots, [1.0, 1.0e13, 1.0]),
  ]
  for case in bad {
    let refused = try @fit.check_control(3, 1, case.0, case.1) catch {
      _ => true
    } noraise {
      _ => false
    }
    assert_true(refused, msg=@debug.to_string(case))
  }
}

///|
/// Through its points, with matching first and second derivatives at the inner
/// ones and none of the second at the ends.
test "a natural fit is smooth and straight at its ends" {
  let p = [v(0.0, 0.0), v(3.0, 4.0), v(4.0, 4.5), v(12.0, -2.0), v(20.0, 0.0)]
  let spans = @fit.natural_spans(p)
  assert_eq(spans.length(), 4)
  fn chord(i : Int32) {
    @det.hypot(p[i + 1].x - p[i].x, p[i + 1].y - p[i].y)
  }

  // The second derivative by chord length, at the start or end of a span.
  fn bend(i : Int32, at_end : Bool) {
    let s = spans[i]
    let d = (s.b - s.a).scale(6.0)
    let second = if at_end {
      s.da.scale(2.0) + s.db.scale(4.0) - d
    } else {
      d - s.da.scale(4.0) - s.db.scale(2.0)
    }
    second.scale(1.0 / (chord(i) * chord(i)))
  }

  fn close(a : @values.Vec2, b : @values.Vec2) {
    (a.x - b.x).abs() < 1.0e-12 && (a.y - b.y).abs() < 1.0e-12
  }

  assert_true(close(bend(0, false), v(0.0, 0.0)))
  assert_true(close(bend(3, true), v(0.0, 0.0)))
  for i in 0..<3 {
    assert_true(close(bend(i, true), bend(i + 1, false)))
    assert_true(
      close(
        spans[i].db.scale(1.0 / chord(i)),
        spans[i + 1].da.scale(1.0 / chord(i + 1)),
      ),
    )
  }
  guard! @fit.fit_beziers(p)[0] is Cubic(p0~, p3~, ..)
  assert_eq((p0, p3), (p[0], p[1]))
  assert_true(@fit.natural_spans([v(1.0, 1.0)]).is_empty())
}

///|
/// Every control point in one place, or a whole span of them.
test "the closest point on a collapsed spline is found at once" {
  let o = v(1.0, 1.0)
  for degree in 1..<=9 {
    let hit = closest(Array::make(40, o), degree, v(4.0, 5.0))
    assert_eq(hit.signed_dist.abs(), 5.0)
    assert_false(hit.analytic_grad_ok)
    let half = Array::makei(20, i => {
      if i < 12 {
        o
      } else {
        v(i.to_double(), 1.0)
      }
    })
    let hit = closest(half, degree, v(1.0, 6.0))
    assert_true((hit.signed_dist.abs() - 5.0).abs() < 1.0e-12)
  }
}
