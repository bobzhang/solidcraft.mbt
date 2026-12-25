// Curves as arcs, with the shapes of the tests of crates/geom/src/arcfit.rs.

///|
/// How far 401 points of the curve get from the pieces.
fn furthest(seg : Seg2, pieces : Array[Seg2]) -> Double {
  let mut most = 0.0
  for i in 0..<=400 {
    let p = seg.point_at(i.to_double() / 400.0)
    let near = pieces.fold(init=@double.infinity, (m, s) => {
      fmin(m, dist_to(s, p))
    })
    most = fmax(most, near)
  }
  most
}

///|
/// The curve's pieces: lines and arcs from its start to its end, each going on from the last.
fn chain(seg : Seg2, tol : Double, certify : Bool) -> Array[Seg2] raise {
  guard fit_arcs(seg, tol, certify~) is Some(pieces) else { fail("no fit") }
  assert_true(pieces[0].start().dist(seg.start()) < 1.0e-9)
  assert_true(pieces[pieces.length() - 1].end().dist(seg.end()) < 1.0e-9)
  for i, s in pieces {
    assert_true(s is (Line(..) | Arc(..)))
    if i > 0 {
      assert_true(pieces[i - 1].end().dist(s.start()) < 1.0e-9)
    }
  }
  assert_true(furthest(seg, pieces) <= tol * 1.01)
  pieces
}

///|
fn quarter(c : Vec2, a : Double, b : Double) -> Seg2 {
  Conic(
    a=c + vec2(a, 0.0),
    apex=c + vec2(a, b),
    b=c + vec2(0.0, b),
    w=HALF_ROOT_2,
  )
}

///|
test "a round conic comes back as arcs of its circle" {
  let c = vec2(5.0, -3.0)
  for certify in [false, true] {
    let arcs = chain(quarter(c, 10.0, 10.0), 1.0e-6, certify)
    assert_eq(arcs.length(), 2)
    let mut total = 0.0
    for s in arcs {
      guard s is Arc(center~, radius~, sweep~, ..) else { fail("a line") }
      assert_true(center.dist(c) < 1.0e-9 && (radius - 10.0).abs() < 1.0e-9)
      total += sweep
    }
    assert_true((total - PI / 2.0).abs() < 1.0e-9)
  }
}

///|
test "curves of all kinds stay within the tolerance" {
  let bezier = (points : Array[(Double, Double)]) => {
    Seg2::Bezier(points.map(p => vec2(p.0, p.1)))
  }
  let cubic = (a, b, c, d) => {
    let v = (p : (Double, Double)) => vec2(p.0, p.1)
    Seg2::Cubic(p0=v(a), p1=v(b), p2=v(c), p3=v(d))
  }
  let segs : Array[Seg2] = [
    quarter(vec2(200.0, 150.0), 30.0, 12.0),
    Conic(a=vec2(0.0, 0.0), apex=vec2(1.0, 2.0), b=vec2(3.0, 0.5), w=1.0),
    Conic(a=vec2(0.0, 0.0), apex=vec2(5.0, 5.0), b=vec2(10.0, 0.0), w=3.0),
    cubic((0.0, 0.0), (1.0, 3.0), (2.0, -3.0), (3.0, 0.0)),
    // Nearly a cusp, and one that starts with two controls in one place.
    cubic((0.0, 0.0), (4.0, 2.0), (-1.0, 2.0), (3.0, 0.0)),
    cubic((0.0, 0.0), (0.0, 0.0), (2.0, 1.0), (3.0, 0.0)),
    bezier([(0.0, 0.0), (1.0, 2.0), (2.0, -1.0), (3.0, 2.0), (4.0, 0.0)]),
  ]
  for seg in segs {
    for certify in [false, true] {
      chain(seg, 1.0e-3, certify) |> ignore
    }
  }
  assert_true(chain(segs[0], 1.0e-3, false).length() <= 32)
  // More than eight pieces, and refused where eight are the most.
  assert_true(chain(segs[3], 1.0e-6, true).length() > 8)
  assert_true(fit_arcs(segs[3], 1.0e-6, certify=true, most=8) is None)
}

///|
test "lines and arcs stay, and what is no curve is refused" {
  let o = vec2(0.0, 0.0)
  let flat : Seg2 = Cubic(
    p0=o,
    p1=vec2(1.0, 0.0),
    p2=vec2(2.0, 0.0),
    p3=vec2(3.0, 0.0),
  )
  assert_true(
    fit_arcs(flat, 1.0e-3, certify=true) == Some([Line(a=o, b=vec2(3.0, 0.0))]),
  )
  let arc : Seg2 = Arc(center=o, radius=2.0, start=0.0, sweep=1.0)
  assert_true(fit_arcs(arc, 1.0e-3, certify=true) == Some([arc]))
  let nan = @double.not_a_number
  let bad : Seg2 = Conic(a=vec2(nan, 0.0), apex=o, b=vec2(1.0, 0.0), w=1.0)
  assert_true(fit_arcs(bad, 1.0e-3, certify=false) is None)
  for tol in [0.0, nan, @double.infinity, -1.0] {
    assert_true(fit_arcs(flat, tol, certify=false) is None)
  }
  for v in [@double.infinity, 1.0e300, -1.0e300] {
    for certify in [false, true] {
      fit_arcs(
        Conic(a=o, apex=vec2(v, 1.0), b=vec2(1.0, v), w=v),
        1.0e-3,
        certify~,
      )
      |> ignore
      fit_arcs(Bezier([o, vec2(v, 1.0), vec2(1.0, v), o]), 1.0e-3, certify~)
      |> ignore
    }
  }
  fit_arcs(Bezier([]), 1.0e-3, certify=true) |> ignore
}

///|
test "the proof takes an arc on the curve and refuses one off it" {
  let c = vec2(5.0, -3.0)
  guard homogeneous(quarter(c, 10.0, 10.0)) is Some(h) else { fail("a line") }
  let arc = (radius : Double, start : Double, sweep : Double) => {
    Seg2::Arc(center=c, radius~, start~, sweep~)
  }
  let half = PI / 2.0
  assert_true(proved(h, [arc(10.0, 0.0, half)], 1.0e-9, None))
  // On a short cell the bound is the distance itself, to a hundredth.
  let cell = restricted(h, 0.4, 0.41)
  guard bound(cell, arc(10.0005, 0.0, half)) is Some(near) &&
    bound(cell, arc(10.002, 0.0, half)) is Some(far) else {
    fail("no bound")
  }
  assert_true(near >= 0.0005 && near < 0.000505)
  assert_true(far >= 0.002 && far < 0.00202)
  // Off its start, short of its end, and past it.
  assert_false(proved(h, [arc(10.0005, 0.0, half)], 1.0e-3, None))
  assert_false(proved(h, [arc(10.0, 0.0, 1.2)], 1.0e-3, None))
  assert_false(proved(h, [arc(10.0, 0.0, half + 0.3)], 1.0e-3, None))
  let (first, second) = (
    arc(10.0, 0.0, half / 2.0),
    arc(10.0, half / 2.0, half / 2.0),
  )
  for cut in [None, Some(0.5)] {
    assert_true(proved(h, [first, second], 1.0e-9, cut))
    assert_false(proved(h, [second, first], 1.0e-9, cut))
  }
}

///|
test "a path of arcs only has no other shape in it" {
  let c = vec2(0.0, 0.0)
  let segs = [quarter(c, 15.0, 8.0), Line(a=vec2(0.0, 8.0), b=c)]
  let shapes = path_shapes(
    segs,
    closed=false,
    Arcs(tolerance=1.0e-3, certify=true),
  )
  assert_true(shapes.length() > 3)
  assert_true(shapes.all(s => s is (Line(_, _) | Arc(..))))
}
