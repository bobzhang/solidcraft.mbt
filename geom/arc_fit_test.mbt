// The tests of `arc_fit.rs` (the one of its private proof is in arc_fit_wbtest.mbt).

///|
/// A right angle sets back one radius (tan 45°), 60° a third of √3, 120° √3; straight on
/// and an anchor on its neighbour give none, a fold-back an infinite setback.
test "a corner sets back tan half its turn" {
  let v = @values.vec3
  let o = @values.vec3_zero
  let at = v(10.0, 0.0, 0.0)
  let root = (x : Double) => x.sqrt()
  let right = @geom.corner_setback(o, at, v(10.0, 5.0, 0.0)).unwrap()
  assert_true((right - 1.0).abs() < 1.0e-15)
  let sixty = @geom.corner_setback(o, at, at + v(0.5, root(0.75), 0.0)).unwrap()
  assert_true((sixty - root(3.0) / 3.0).abs() < 1.0e-15)
  let wide = @geom.corner_setback(o, at, at + v(-0.5, root(0.75), 0.0)).unwrap()
  assert_true((wide - root(3.0)).abs() < 1.0e-14)
  assert_eq(@geom.corner_setback(o, at, v(20.0, 0.0, 0.0)), None)
  assert_eq(@geom.corner_setback(o, at, at), None)
  assert_eq(@geom.corner_setback(o, at, v(5.0, 0.0, 0.0)), Some(inf))
}

///|
fn fit_close(a : @values.Vec3, b : @values.Vec3) -> Bool {
  a.dist(b) < 1.0e-9
}

///|
/// Each biarc starts at its point along its direction, ends at the next along that one,
/// and its two spans meet tangent: checked by the spans' own ends and tangents.
test "a biarc joins tangent and ends where and as asked" {
  let v = @values.vec3
  let s = (0.5 : Double).sqrt()
  let cases = [
    (v(0.0, 0.0, 0.0), v(1.0, 0.0, 0.0), v(10.0, 4.0, 1.0), v(s, s, 0.0)),
    (v(10.0, 4.0, 1.0), v(s, s, 0.0), v(12.0, 15.0, -3.0), v(0.0, 1.0, 0.0)),
    (
      v(12.0, 15.0, -3.0),
      v(0.0, 1.0, 0.0),
      v(0.0, 20.0, 0.0),
      v(-1.0, 0.0, 0.0),
    ),
    // Alike directions across the chord: an S.
    (v(0.0, 0.0, 0.0), v(0.0, 1.0, 0.0), v(10.0, 0.0, 0.0), v(0.0, 1.0, 0.0)),
  ]
  for c in cases {
    let (p0, t0, p1, t1) = c
    let (first, second) = @geom.biarc(p0, t0, p1, t1).unwrap()
    let (leaving, at_joint) = first.tangents().unwrap()
    let (from_joint, arriving) = second.tangents().unwrap()
    assert_true(fit_close(first.start(), p0) && fit_close(leaving, t0))
    assert_true(fit_close(first.end(), second.start()))
    assert_true(fit_close(at_joint, from_joint))
    assert_true(fit_close(second.end(), p1) && fit_close(arriving, t1))
  }
}

///|
/// Points on one circle, each along it: every arc of their biarcs lies on that circle.
test "biarcs through points on a circle are that circle" {
  let o = @values.vec3_zero
  let on = angle => {
    @geom.PathSpan::Arc(
      a=@values.vec3(7.0, 0.0, 0.0),
      center=o,
      axis=@values.vec3_z,
      angle~,
    )
    .along(1.0)
    .unwrap()
  }
  for c in [(0.0, 0.7), (0.7, 1.5), (1.5, 2.6)] {
    let (from, to) = c
    let (p0, t0) = on(from)
    let (p1, t1) = on(to)
    let (first, second) = @geom.biarc(p0, t0, p1, t1).unwrap()
    for span in [first, second] {
      guard! span is Arc(a~, center~, ..)
      assert_true((a.dist(center) - 7.0).abs() < 1.0e-9)
      assert_true(center.dist(o) < 1.0e-9)
    }
  }
}

///|
/// Straight ahead is two lines; alike directions leading back, or coincident points,
/// have no biarc; a point straight behind is a line.
test "straight backward and coincident cases" {
  let v = @values.vec3
  let o = @values.vec3_zero
  let e = v(10.0, 0.0, 0.0)
  let x = @values.vec3_x
  let half = v(5.0, 0.0, 0.0)
  assert_eq(
    @geom.biarc(o, x, e, x),
    Some((Line(a=o, b=half), Line(a=half, b=e))),
  )
  assert_eq(@geom.biarc(o, x.scale(-1.0), e, x.scale(-1.0)), None)
  assert_eq(@geom.biarc(o, x, o, x), None)
  assert_eq(@geom.biarc(o, x, v(nan, 0.0, 0.0), x), None)
  assert_eq(@geom.arc_leaving(e, x, o), Line(a=e, b=o))
  // A quarter circle: leaving along x, through (5, 5) from the origin.
  guard! @geom.arc_leaving(o, x, v(5.0, 5.0, 0.0))
    is Arc(center~, axis~, angle~, ..)
  assert_true(fit_close(center, v(0.0, 5.0, 0.0)))
  assert_true(fit_close(axis, v(0.0, 0.0, 1.0)))
  assert_true((angle - pi / 2.0).abs() < 1.0e-12)
}

///|
/// When the joint collapses onto an endpoint (collinear opposing tangents along the
/// chord, both head-on and tail-on, near-collinear opposing tangents, or orthogonal
/// tangents whose equal-tangent joint falls on an endpoint) `biarc` returns `None`
/// instead of a zero-length line with a reversed tangent. Non-collinear opposing tangents
/// (a semicircle) still build a valid tangent-continuous biarc.
test "biarc refuses collapsed joint and keeps semicircle" {
  let v = @values.vec3
  let o = @values.vec3_zero
  let e = v(10.0, 0.0, 0.0)
  let x = @values.vec3_x
  let y = @values.vec3_y
  // Collinear anti-parallel tangents: joint collapses onto p1 or p0.
  assert_eq(@geom.biarc(o, x, e, x.scale(-1.0)), None)
  assert_eq(@geom.biarc(o, x.scale(-1.0), e, x), None)
  // Near-collinear anti-parallel tangents within the collapse tolerance.
  let nearly_neg_x = v(-1.0, 1.0e-12, 0.0).normalized().unwrap()
  assert_eq(@geom.biarc(o, x, e, nearly_neg_x), None)
  assert_eq(@geom.biarc(o, nearly_neg_x, e, x), None)
  // Non-antiparallel tangents whose equal-tangent joint still collapses onto p0 or p1.
  assert_eq(@geom.biarc(o, y, v(10.0, -10.0, 0.0), x), None)
  assert_eq(@geom.biarc(o, y, v(-10.0, 10.0, 0.0), x), None)
  // Control: perpendicular anti-parallel tangents form a valid semicircle biarc.
  let (first, second) = @geom.biarc(o, y, e, y.scale(-1.0)).unwrap()
  let (leaving, at_joint) = first.tangents().unwrap()
  let (from_joint, arriving) = second.tangents().unwrap()
  assert_true(fit_close(first.start(), o) && fit_close(leaving, y))
  assert_true(fit_close(first.end(), second.start()))
  assert_true(fit_close(at_joint, from_joint))
  assert_true(fit_close(second.end(), e))
  assert_true(fit_close(arriving, y.scale(-1.0)))
}

///|
/// The cubic that leaves and arrives as the helix of radius `r` and `pitch` about z does
/// at `from` and `to` (radians).
fn helix_span(
  r : Double,
  pitch : Double,
  from : Double,
  to : Double,
) -> @geom.SpaceBezier {
  let rise = pitch / (2.0 * pi)
  let at = s => @values.vec3(r * @det.cos(s), r * @det.sin(s), rise * s)
  let way = s => @values.vec3(-r * @det.sin(s), r * @det.cos(s), rise)
  let third = (to - from) / 3.0
  @geom.SpaceBezier::cubic(
    at(from),
    at(from) + way(from).scale(third),
    at(to) - way(to).scale(third),
    at(to),
  ).unwrap()
}

///|
/// How far `p` is from the nearest of `points`' chords.
fn off_chords(points : Array[@values.Vec3], p : @values.Vec3) -> Double {
  let mut least = inf
  for i in 1..<points.length() {
    let d = p.dist_to_segment(points[i - 1], points[i])
    if d < least {
      least = d
    }
  }
  least
}

///|
/// A helix's turn, a twisted cubic, a rational quintic and a cubic with a doubled control
/// point are each followed by arcs end to end, tangent, from the curve's start to its
/// end, and within the tolerance both ways: here by dense samples, which the proof does
/// not use. Ten times closer takes more pieces, about the cube root of ten times as many.
test "a curve in space is followed by tangent arcs both ways" {
  let v = @values.vec3
  let h = (x, y, z, w) => @geom.HPoint::weighted(v(x, y, z), w)
  let rational = @geom.SpaceBezier::new([
    h(0.0, 0.0, 0.0, 1.0),
    h(20.0, 5.0, 0.0, 2.0),
    h(40.0, 40.0, 10.0, 0.7),
    h(60.0, 40.0, 30.0, 1.5),
    h(80.0, 10.0, 40.0, 1.0),
    h(120.0, 0.0, 30.0, 0.5),
  ]).unwrap()
  let twisted = p1 => {
    @geom.SpaceBezier::cubic(
      v(0.0, 0.0, 0.0),
      p1,
      v(40.0, -20.0, 30.0),
      v(60.0, 0.0, 0.0),
    ).unwrap()
  }
  let curves = [
    helix_span(50.0, 80.0, 0.0, 1.5),
    twisted(v(20.0, 20.0, 10.0)),
    twisted(@values.vec3_zero),
    rational,
  ]
  for span in curves {
    let counts = []
    for tol in [1.0e-2, 1.0e-3] {
      let pieces = @geom.fit_arcs(span, tol).unwrap()
      counts.push(pieces.length())
      assert_true(fit_close(pieces[0].start(), span.start()))
      assert_true(fit_close(pieces.last().unwrap().end(), span.end()))
      for i in 1..<pieces.length() {
        let (_, ends) = pieces[i - 1].tangents().unwrap()
        let (starts, _) = pieces[i].tangents().unwrap()
        assert_true(fit_close(pieces[i - 1].end(), pieces[i].start()))
        assert_true(ends.dist(starts) < 1.0e-6)
      }
      let curve = Array::makei(20001, i => {
        span.point(i.to_double() / 20000.0).unwrap()
      })
      let arcs = [span.start()]
      for piece in pieces {
        for i in 1..<=400 {
          arcs.push(piece.along(i.to_double() / 400.0).unwrap().0)
        }
      }
      // (a hundredth of the tolerance for the chords between the samples)
      for i = 0; i < arcs.length(); i = i + 41 {
        assert_true(off_chords(curve, arcs[i]) <= 1.01 * tol)
      }
      for i = 0; i < curve.length(); i = i + 97 {
        assert_true(off_chords(arcs, curve[i]) <= 1.01 * tol)
      }
    }
    assert_true(counts[1] > counts[0] && counts[1] < 5 * counts[0])
  }
}

///|
/// The rational quadratic that is a quarter circle of radius 50 in a tilted plane is
/// followed by arcs of that circle; a straight cubic by one line.
test "a circle and a line are followed by themselves" {
  let v = @values.vec3
  let o = @values.vec3_zero
  let x = v(0.6, 0.0, 0.8)
  let y = v(0.0, 1.0, 0.0)
  let at = (a, b, w) => @geom.HPoint::weighted(x.scale(a) + y.scale(b), w)
  let quarter = @geom.SpaceBezier::new([
    at(50.0, 0.0, 1.0),
    at(50.0, 50.0, 0.7071067811865476),
    at(0.0, 50.0, 1.0),
  ]).unwrap()
  let mut turned = 0.0
  for piece in @geom.fit_arcs(quarter, 1.0e-3).unwrap() {
    guard! piece is Arc(a~, center~, angle~, ..)
    assert_true(center.dist(o) < 1.0e-9)
    assert_true((a.dist(o) - 50.0).abs() < 1.0e-9)
    turned += angle
  }
  assert_true((turned - pi / 2.0).abs() < 1.0e-9)
  let a = v(1.0, 2.0, 3.0)
  let b = v(10.0, -7.0, 21.0)
  let straight = @geom.SpaceBezier::cubic(a, a.lerp(b, 0.2), a.lerp(b, 0.7), b).unwrap()
  let line = @geom.fit_arcs(straight, 1.0e-3).unwrap()
  assert_eq(line, [Line(a~, b~)])
}

///|
/// A tolerance of none, and a span of no length, have no fit; a curve with a cusp is
/// followed up to it and back.
test "a cusp is followed and nothing is refused" {
  let v = @values.vec3
  let span = helix_span(50.0, 80.0, 0.0, 1.5)
  for tol in [0.0, -1.0, nan, inf] {
    assert_eq(@geom.fit_arcs(span, tol), None)
  }
  let p = v(1.0, 2.0, 3.0)
  let point = @geom.SpaceBezier::cubic(p, p, p, p).unwrap()
  assert_eq(@geom.fit_arcs(point, 1.0e-3), None)
  // x = t^2, y = t^3 on -1..1, a cusp at its middle: controls from its polar form.
  let cusp = @geom.SpaceBezier::cubic(
    v(10.0, -10.0, 0.0),
    v(-10.0 / 3.0, 10.0, 0.0),
    v(-10.0 / 3.0, -10.0, 0.0),
    v(10.0, 10.0, 0.0),
  ).unwrap()
  let pieces = @geom.fit_arcs(cusp, 1.0e-3).unwrap()
  assert_true(fit_close(pieces[0].start(), cusp.start()))
  assert_true(fit_close(pieces.last().unwrap().end(), cusp.end()))
  let mut nearest = 1.0
  for p in pieces {
    let d = p.end().dist(@values.vec3_zero)
    if d < nearest {
      nearest = d
    }
  }
  assert_true(nearest < 1.0e-3)
}
