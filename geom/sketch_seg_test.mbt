// The tests of `sketch.rs` on what `sketch_seg.mbt` has.

///|
/// Every point `seg_point_at` computes, at 0…1 in 1/1000 steps, lies in
/// `segs_reach` grown by 0, for each kind of segment, a partial arc of a huge start
/// angle and coordinates near 1e12; a pad keeps that distance from the sides; no
/// box for a point not finite, a conic of negative weight, no segment or an
/// overflow.
test "segs reach holds every point of the segments" {
  let v = @values.vec2
  let o = v(1.0e12, -3.0e11)
  let segs : Array[@values.Seg2] = [
    Line(a=v(0.1, 0.2), b=v(4.3, -0.7)),
    Line(a=o, b=o + v(0.3, 0.1)),
    Arc(center=v(2.0, 2.0), radius=2.0, start=0.3, sweep=1.0),
    Arc(center=v(-5.0, 1.0), radius=-1.5, start=1.0e15, sweep=-0.4),
    Cubic(p0=v(4.0, 0.0), p1=v(5.0, 3.0), p2=v(-1.0, 3.0), p3=v(0.0, 0.0)),
    Conic(a=v(4.0, 0.0), apex=v(2.0, 3.0), b=v(0.0, 0.0), w=0.7),
    Conic(a=o, apex=o + v(1.0, 9.0), b=o + v(2.0, 0.0), w=30.0),
    Bezier([v(4.0, 0.0), v(5.0, 2.0), v(2.0, 4.0), v(-1.0, 2.0), v(0.0, 0.0)]),
  ]
  for s in segs {
    let (low, high) = @geom.segs_reach([s], 0.0).unwrap()
    for i in 0..<=1000 {
      let q = @geom.seg_point_at(s, i.to_double() / 1000.0)
      assert_true(
        q.x >= low.x && q.y >= low.y && q.x <= high.x && q.y <= high.y,
        msg="\{i}",
      )
    }
  }
  let (low, high) = @geom.segs_reach(segs[:1], 0.5).unwrap()
  assert_true(low.x <= 0.1 - 0.5 && high.y >= 0.2 + 0.5)
  let not_finite : @values.Seg2 = Line(a=v(nan, 0.0), b=v(1.0, 0.0))
  let negative : @values.Seg2 = Conic(
    a=v(4.0, 0.0),
    apex=v(2.0, 3.0),
    b=v(0.0, 0.0),
    w=-0.5,
  )
  let huge : @values.Seg2 = Line(a=v(@double.max_value, 0.0), b=v(1.0, 0.0))
  assert_eq(@geom.segs_reach([segs[0], not_finite], 0.0), None)
  assert_eq(@geom.segs_reach([negative], 0.0), None)
  assert_eq(@geom.segs_reach([], 0.0), None)
  assert_eq(@geom.segs_reach([huge], 0.0), None)
  assert_eq(@geom.segs_reach(segs[:1], nan), None)
}

///|
/// A zigzag cubic span from (0, -10) to (10, 10) reaches only 0 <= x <= 10: a short
/// line at x = 1000 inside its height cannot meet it, nor one far above it; a line
/// across it can, so can one 0.5 past its hull's corner within 1, and a piece
/// without a box rules nothing out.
test "segs may meet rules out only pieces whose boxes are apart" {
  let v = @values.vec2
  let span : @values.Seg2 = Cubic(
    p0=v(0.0, -10.0),
    p1=v(3.0, -10.0),
    p2=v(7.0, 10.0),
    p3=v(10.0, 10.0),
  )
  let line = (a, b) => @values.Seg2::Line(a~, b~)
  let meets = @geom.segs_may_meet
  let far = line(v(1000.0, 3.0), v(1002.0, 3.0))
  assert_false(meets(span, far, 1.0e-6))
  assert_false(meets(span, line(v(5.0, 100.0), v(7.0, 100.0)), 1.0e-6))
  assert_true(meets(span, line(v(5.0, -30.0), v(5.0, 30.0)), 1.0e-6))
  assert_true(meets(span, line(v(10.5, 10.5), v(12.0, 12.0)), 1.0))
  assert_false(meets(span, line(v(10.5, 10.5), v(12.0, 12.0)), 0.1))
  let circle : @values.Seg2 = Arc(
    center=v(20.0, 0.0),
    radius=9.0,
    start=0.0,
    sweep=1.0,
  )
  assert_true(meets(span, circle, 1.5))
  assert_false(meets(span, circle, 0.5))
  let not_finite = line(v(nan, 0.0), v(1.0, 0.0))
  assert_true(meets(span, not_finite, 1.0e-6))
  assert_true(meets(not_finite, span, 1.0e-6))
  assert_true(meets(span, far, nan))
}

///|
/// New: each kind of segment begins, ends, leaves and arrives where its reverse
/// does the other way, and its polyline runs between its ends within the tolerance.
test "a segment and its reverse agree" {
  let v = @values.vec2
  let p = [v(0.0, 0.0), v(1.0, 2.0), v(3.0, 3.0), v(5.0, 1.0), v(6.0, -1.0)]
  let segs : Array[@values.Seg2] = [
    Line(a=p[0], b=p[1]),
    Arc(center=p[1], radius=2.0, start=0.3, sweep=-1.25),
    Cubic(p0=p[0], p1=p[1], p2=p[2], p3=p[3]),
    Conic(a=p[0], apex=p[1], b=p[3], w=0.7),
    Bezier(p),
  ]
  for s in segs {
    let back = @geom.seg_reversed(s)
    let close = (a : @values.Vec2, b) => a.dist(b) < 1.0e-14
    assert_true(close(@geom.seg_start(s), @geom.seg_end(back)))
    assert_true(close(@geom.seg_end(s), @geom.seg_start(back)))
    assert_true(close(@geom.seg_start_tangent(s), -@geom.seg_end_tangent(back)))
    assert_true(close(@geom.seg_end_tangent(s), -@geom.seg_start_tangent(back)))
    assert_true(close(@geom.seg_point_at(s, 0.0), @geom.seg_start(s)))
    assert_true(close(@geom.seg_point_at(s, 1.0), @geom.seg_end(s)))
    assert_true(
      close(@geom.seg_point_at(s, 0.375), @geom.seg_point_at(back, 0.625)),
    )
    let line = @geom.seg_polyline(s, 0.01)
    for i in 0..<=1000 {
      let q = @geom.seg_point_at(s, i.to_double() / 1000.0)
      let foot = @geom.nearest_on_polylines([line], q).unwrap()
      assert_true(foot.dist(q) <= 0.01)
    }
  }
  // The conic's middle: (a + 2 w apex + b) / (2 + 2 w), w = 0.7.
  let mid = @geom.seg_point_at(segs[3], 0.5)
  assert_true(mid.dist(v(6.4 / 3.4, 3.8 / 3.4)) < 1.0e-15)
}

///|
/// New: de Casteljau's two parts end where it splits, and lists of control points
/// no Bézier segment has give an answer all the same.
test "casteljau splits, and hostile control lists do not panic" {
  let v = @values.vec2
  let (at, left, right) = @geom.casteljau(
    [v(0.0, 0.0), v(2.0, 4.0), v(4.0, 0.0)],
    0.5,
  )
  assert_eq(at, v(2.0, 2.0))
  assert_eq(left, [v(0.0, 0.0), v(1.0, 2.0), v(2.0, 2.0)])
  assert_eq(right, [v(2.0, 2.0), v(3.0, 2.0), v(4.0, 0.0)])
  let long = Array::makei(12, i => v(i.to_double(), 0.0))
  assert_eq(@geom.seg_end(Bezier(long)), v(9.0, 0.0))
  for p in [[], [v(3.0, 4.0)], long] {
    let s : @values.Seg2 = Bezier(p)
    for t in [0.5, nan, inf] {
      @geom.seg_point_at(s, t) |> ignore
      @geom.seg_polyline(s, t) |> ignore
    }
    assert_eq(@geom.seg_start_tangent(s), v(1.0, 0.0))
    assert_eq(@geom.seg_end_tangent(s), v(1.0, 0.0))
    assert_true(@geom.seg_hull(@geom.seg_reversed(s)) is Some(_))
  }
}

///|
/// A plane at (1, 2, 3) with x along world y and y along world z: sketch (2, 5) is
/// (1, 2 + 2, 3 + 5) = (1, 4, 8), and at weight 0.5 its homogeneous form is
/// (0.5, 2, 4, 0.5).
test "a weighted sketch point is the world point scaled with its weight" {
  let p : @values.Plane = {
    origin: @values.vec3(1.0, 2.0, 3.0),
    x: @values.vec3_y,
    y: @values.vec3_z,
  }
  let q = @values.vec2(2.0, 5.0)
  assert_eq(p.to_world(q), @values.vec3(1.0, 4.0, 8.0))
  assert_eq(@geom.plane_to_world_weighted(p, q, 0.5), {
    x: 0.5,
    y: 2.0,
    z: 4.0,
    w: 0.5,
  })
}
