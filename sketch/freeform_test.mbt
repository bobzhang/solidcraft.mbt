// The solver's tests of ellipses, conics and splines, from
// `crates/sketch/src/tests.rs`. Closed splines and those with weights and knots
// of their own are in `closed_spline_test.mbt`, tangent handles in
// `spline_points_test.mbt`. Left out: what needs regions.

///|
fn add_points(
  sk : @sketch.Sketch,
  at : Array[@values.Vec2],
) -> Array[Int32] raise {
  at.map(p => sk.add_point(p))
}

///|
fn spline(
  sk : @sketch.Sketch,
  pts : Array[Int32],
  control~ : Bool,
  degree~ : Int32 = 3,
) -> Int32 raise {
  sk.add_curve(@sketch.CurveKind::spline(pts, control~, degree~))
}

///|
fn ellipse(
  sk : @sketch.Sketch,
  center : @values.Vec2,
  major : @values.Vec2,
  r : Double,
) -> (Int32, Int32, Int32) raise {
  let (c, m) = (sk.add_point(center), sk.add_point(major))
  (sk.add_curve(Ellipse(c~, m~, r~)), c, m)
}

///|
/// The major and minor radii.
fn axes(sk : @sketch.Sketch, e : Int32) -> (Double, Double) {
  guard! sk.curves[e].kind is Ellipse(c~, m~, r~)
  (dist(at(sk, c), at(sk, m)), r)
}

///|
fn unit(a : @values.Vec2) -> @values.Vec2 {
  a.scale(1.0 / @det.hypot(a.x, a.y))
}

///|
/// Equal on two ellipses gives them one size, both radii, and takes two degrees
/// of freedom.
test "equal ellipses take one size" {
  let sk = @sketch.Sketch::new()
  let (e1, _, _) = ellipse(sk, v(0.0, 0.0), v(30.0, 0.0), 15.0)
  let (e2, _, _) = ellipse(sk, v(60.0, 0.0), v(80.0, 5.0), 8.0)
  sk.add_constraint(Radius(c=e1, value=12.0)) |> ignore
  let free = sk.solve().dof
  sk.add_constraint(Equal(a=e1, b=e2)) |> ignore
  let rep = solved(sk)
  assert_eq(rep.dof + 2, free)
  let ((major1, minor1), (major2, minor2)) = (axes(sk, e1), axes(sk, e2))
  near(minor1, 12.0, 1.0e-7)
  near(minor2, 12.0, 1.0e-7)
  near(major1, major2, 1.0e-7)
}

///|
test "a saved equal between two splines still solves and changes nothing" {
  let sk = @sketch.Sketch::new()
  fn arch(y : Double) -> Int32 raise {
    let pts = add_points(sk, [v(0.0, y), v(10.0, y + 5.0), v(20.0, y)])
    spline(sk, pts, control=false)
  }

  let (s1, s2) = (arch(0.0), arch(30.0))
  let before = sk.points.map(p => p.pos)
  sk.add_constraint(Equal(a=s1, b=s2)) |> ignore
  solved(sk) |> ignore
  for i, p in before {
    near2(at(sk, i), p, 1.0e-9)
  }
}

///|
/// The least and greatest of `side` over many points along an ellipse or conic,
/// read from its own definition.
fn gap_range(
  sk : @sketch.Sketch,
  c : Int32,
  side : (@values.Vec2) -> Double,
) -> (Double, Double) raise {
  let point : (Double) -> @values.Vec2 = match sk.curves[c].kind {
    Ellipse(c~, m~, r~) => {
      let (c, m) = (at(sk, c), at(sk, m))
      let u = m - c
      let n = unit(u)
      t => {
        let angle = t * @values.TAU
        c + u.scale(@det.cos(angle)) + v(-n.y, n.x).scale(r * @det.sin(angle))
      }
    }
    Conic(a~, b~, apex~, rho~) => {
      let (a, b, apex) = (at(sk, a), at(sk, b), at(sk, apex))
      let w = rho / (1.0 - rho)
      t => {
        let (b0, b1, b2) = (
          (1.0 - t) * (1.0 - t),
          2.0 * t * (1.0 - t) * w,
          t * t,
        )
        (a.scale(b0) + apex.scale(b1) + b.scale(b2)).scale(1.0 / (b0 + b1 + b2))
      }
    }
    _ => fail("not an ellipse or a conic")
  }
  let n = 20_000
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for i in 0..<=n {
    let g = side(point(i.to_double() / n.to_double()))
    if g < lo {
      lo = g
    }
    if g > hi {
      hi = g
    }
  }
  (lo, hi)
}

///|
/// Touching means the gap reaches zero on one side only.
fn assert_touches(what : String, range : (Double, Double)) -> Unit raise {
  let (lo, hi) = range
  let nearest = if lo.abs() < hi.abs() { lo } else { hi }
  assert_true(
    nearest.abs() < 1.0e-3 && (lo > -1.0e-3 || hi < 1.0e-3),
    msg="\{what}: the gap runs from \{lo} to \{hi}",
  )
}

///|
/// Which side of a line a point is on, and how far.
fn beside(sk : @sketch.Sketch, l : Int32) -> ((@values.Vec2) -> Double) raise {
  let (a, b) = line_pts(sk, l)
  q => cross(b - a, q - a) / dist(a, b)
}

///|
test "a tangent to an ellipse or a conic touches and never crosses" {
  // A line on an ellipse, then the line's end dragged.
  let sk = @sketch.Sketch::new()
  let (e, ec, em) = ellipse(sk, v(0.0, 0.0), v(30.0, 0.0), 15.0)
  let l = sk.add_line(v(-20.0, 25.0), v(40.0, 20.0))
  sk.add_constraint(Tangent(a=l, b=e)) |> ignore
  solved(sk) |> ignore
  assert_touches("the line", gap_range(sk, e, beside(sk, l)))
  let (_, end) = ends(sk, l)
  sk.points[end].pos = v(38.0, 6.0)
  let rep = sk.solve_with(hold={ points: [ec, em, end], radii: [e], })
  assert_true(rep.ok())
  assert_touches("the line dragged", gap_range(sk, e, beside(sk, l)))

  // A circle on the same ellipse, then the end of the major axis dragged.
  let sk = @sketch.Sketch::new()
  let (e, ec, em) = ellipse(sk, v(0.0, 0.0), v(30.0, 0.0), 15.0)
  let c = sk.add_circle(v(45.0, 12.0), 10.0)
  hold_all(sk, [Radius(c~, value=10.0), Tangent(a=e, b=c)]) |> ignore
  solved(sk) |> ignore
  fn round() -> (@values.Vec2) -> Double {
    let (centre, r) = (sk.center(c).unwrap(), sk.radius(c).unwrap())
    q => dist(q, centre) - r
  }

  assert_touches("the circle", gap_range(sk, e, round()))
  sk.points[em].pos = v(36.0, 0.0)
  assert_true(sk.solve_with(hold={ points: [ec, em], radii: [e], }).ok())
  assert_touches("the circle on the longer ellipse", gap_range(sk, e, round()))

  // A line on a conic arch, then the line's end dragged down.
  let sk = @sketch.Sketch::new()
  let pts = add_points(sk, [v(0.0, 0.0), v(40.0, 0.0), v(20.0, 20.0)])
  let k = sk.add_curve(Conic(a=pts[0], b=pts[1], apex=pts[2], rho=0.5))
  let l = sk.add_line(v(-10.0, 15.0), v(50.0, 12.0))
  sk.add_constraint(Tangent(a=l, b=k)) |> ignore
  solved(sk) |> ignore
  assert_touches("the line on the conic", gap_range(sk, k, beside(sk, l)))
  let (_, end) = ends(sk, l)
  sk.points[end].pos = v(45.0, 2.0)
  assert_true(sk.solve_with(hold={ points: [..pts, end], radii: [], }).ok())
  assert_touches("the line dragged on it", gap_range(sk, k, beside(sk, l)))

  // A line across the arch: the crossing is never called a touch.
  let sk = @sketch.Sketch::new()
  let pts = add_points(sk, [v(0.0, 0.0), v(40.0, 0.0), v(20.0, 20.0)])
  let k = sk.add_curve(Conic(a=pts[0], b=pts[1], apex=pts[2], rho=0.5))
  let l = sk.add_line(v(20.0, -10.0), v(20.0, 40.0))
  sk.add_constraint(Tangent(a=l, b=k)) |> ignore
  if sk.solve().ok() {
    assert_touches("the line across", gap_range(sk, k, beside(sk, l)))
  }
}

///|
/// The unit tangent of a curve where its exact pieces pass nearest `q`, and the
/// distance to there.
fn tangent_nearest(
  sk : @sketch.Sketch,
  c : Int32,
  q : @values.Vec2,
) -> (@values.Vec2, Double) {
  let mut best = (v(1.0, 0.0), @double.infinity)
  for seg in sk.exact_pieces(c) {
    let t = @profile.Seg2Geom::closest_param(seg, q)
    let d = dist(q, @profile.Seg2Geom::point_at(seg, t))
    if d < best.1 {
      best = (unit(@profile.Seg2Geom::derivative(seg, t)), d)
    }
  }
  best
}

///|
/// A line's end held partway along a fixed curve: a Tangent then turns the line
/// along the curve at that end.
test "a line end held on a spline, conic or ellipse is tangent there" {
  for kind in ["fit spline", "control spline", "conic", "ellipse"] {
    let sk = @sketch.Sketch::new()
    let c = match kind {
      "conic" => {
        let p = add_points(sk, [v(0.0, 0.0), v(10.0, 20.0), v(20.0, 0.0)])
        sk.add_curve(Conic(a=p[0], b=p[2], apex=p[1], rho=0.5))
      }
      "ellipse" => ellipse(sk, v(10.0, 0.0), v(22.0, 0.0), 10.0).0
      "fit spline" =>
        spline(
          sk,
          add_points(sk, [v(0.0, 0.0), v(10.0, 10.0), v(20.0, 0.0)]),
          control=false,
        )
      _ =>
        spline(
          sk,
          add_points(sk, [
            v(0.0, 0.0),
            v(5.0, 15.0),
            v(15.0, 15.0),
            v(20.0, 0.0),
          ]),
          control=true,
        )
    }
    for p in sk.points {
      p.fixed = true
    }
    let l = sk.add_line(v(-5.0, 25.0), v(8.0, 9.5))
    let (_, end) = ends(sk, l)
    sk.add_constraint(PointOnCurve(p=end, c~)) |> ignore
    let on = solved(sk)
    sk.add_constraint(Tangent(a=l, b=c)) |> ignore
    let rep = solved(sk)
    assert_eq(rep.dof + 1, on.dof, msg=kind)
    let (a, b) = line_pts(sk, l)
    let (along, off) = tangent_nearest(sk, c, b)
    assert_true(off < 1.0e-6, msg="\{kind}: the end is \{off} off the curve")
    let sine = cross(unit(b - a), along)
    assert_true(sine.abs() < 1.0e-6, msg="\{kind}: sine \{sine}")
  }
}

///|
test "splines joined by coincident ends are tangent at the joint" {
  for reversed in [false, true] {
    let sk = @sketch.Sketch::new()
    let first = add_points(sk, [v(0.0, 0.0), v(10.0, 8.0), v(20.0, 0.0)])
    let a = spline(sk, first, control=false)
    for p in sk.points {
      p.fixed = true
    }
    let second = [v(20.5, 0.5), v(30.0, 10.0), v(40.0, -5.0)]
    let second = add_points(sk, if reversed { second.rev() } else { second })
    let b = spline(sk, second, control=false)
    hold_all(sk, [
      Coincident(p=first[2], q=second[if reversed { 2 } else { 0 }]),
      Tangent(a~, b~),
    ])
    |> ignore
    solved(sk) |> ignore
    let joint = at(sk, first[2])
    let sine = cross(
      tangent_nearest(sk, a, joint).0,
      tangent_nearest(sk, b, joint).0,
    )
    assert_true(sine.abs() < 1.0e-6, msg="reversed \{reversed}: sine \{sine}")
  }
}

///|
test "curvature continuity between two control splines solves at any size" {
  let user = [
    v(0.0, 0.0),
    v(13.5, -10.0),
    v(42.5, -2.0),
    v(51.0, 9.5),
    v(58.5, 19.0),
    v(61.0, 28.0),
    v(61.0, 41.0),
  ]
  let tangent = user.copy()
  let l = @det.hypot(7.5, 9.5) / @det.hypot(8.5, 11.5)
  tangent[4] = v(51.0 + 8.5 * l, 9.5 + 11.5 * l)
  for
    case in [
      ("as drawn", 1.0, user),
      ("a tenth", 0.1, user),
      ("ten times", 10.0, user),
      ("tangent", 1.0, tangent),
    ] {
    let (what, scale, pts) = case
    let sk = @sketch.Sketch::new()
    let ids = add_points(sk, pts.map(p => p.scale(scale)))
    let a = spline(sk, ids[:4].to_owned(), control=true)
    let b = spline(sk, ids[3:].to_owned(), control=true)
    for i in ids[:4] {
      sk.add_constraint(Fix(p=i)) |> ignore
    }
    sk.add_constraint(Smooth(a~, b~)) |> ignore
    assert_true(sk.solve().status is Solved, msg=what)
    // The tangent along the end legs; the signed curvature 2/3 of the next
    // leg's reach across the end leg over the end leg squared.
    fn p(i : Int32) -> @values.Vec2 {
      at(sk, ids[i])
    }

    let (ta, tb) = (unit(p(3) - p(2)), unit(p(4) - p(3)))
    assert_true(cross(ta, tb).abs() < 1.0e-9, msg=what)
    assert_true(ta.x * tb.x + ta.y * tb.y > 0.0, msg=what)
    let (la, lb) = (dist(p(3), p(2)), dist(p(4), p(3)))
    let ka = 2.0 / 3.0 * cross(ta, p(1) - p(2)) / (la * la)
    let kb = 2.0 / 3.0 * cross(tb, p(5) - p(4)) / (lb * lb)
    let big = if ka.abs() > kb.abs() { ka.abs() } else { kb.abs() }
    assert_true(
      (ka - kb).abs() < 1.0e-5 * big,
      msg="\{what}: curvature \{ka} vs \{kb}",
    )
    for i in 0..<4 {
      near2(p(i), pts[i].scale(scale), 1.0e-9)
    }
  }
}

///|
/// Both end legs have no length, so there is no tangent to measure across: the
/// curvatures, which point opposite ways, are compared all the same.
test "curvature continuity without a tangent at the joint still compares the curvatures" {
  let sk = @sketch.Sketch::new()
  let ids = add_points(sk, [
    v(-2.0, 1.0),
    v(-1.0, 0.0),
    v(0.0, 0.0),
    v(0.0, 0.0),
    v(0.0, 0.0),
    v(1.0, 0.0),
    v(2.0, -1.0),
  ])
  let a = spline(sk, ids[:4].to_owned(), control=true)
  let b = spline(sk, ids[3:].to_owned(), control=true)
  assert_true(sk.kind_residual(Smooth(a~, b~)) > 1.0e-6)
}

///|
test "points on a control spline of high degree solve accurately" {
  let sk = @sketch.Sketch::new()
  let ctrl = add_points(
    sk,
    Array::makei(28, i => {
      v(i.to_double() * 4.0, 12.0 * @det.sin(i.to_double() * 0.45))
    }),
  )
  let s = spline(sk, ctrl, control=true, degree=5)
  let held = []
  for j in 0..<10 {
    let x = 8.0 + j.to_double() * 10.0
    let y = 12.0 * @det.sin(x / 4.0 * 0.45) +
      (if j % 2 == 0 { 1.5 } else { -1.5 })
    let p = sk.add_point(v(x, y))
    sk.add_constraint(PointOnCurve(p~, c=s)) |> ignore
    held.push(p)
  }
  let free = add_points(
    sk,
    Array::makei(10, j => v(5.0 + j.to_double() * 9.0, 40.0 + j.to_double())),
  )
  let starts = free.map(p => sk.points[p].pos)
  let rep = sk.solve()
  assert_true(rep.status is Solved)
  assert_true(rep.max_residual < 1.0e-6)
  for p in held {
    assert_true(tangent_nearest(sk, s, at(sk, p)).1 < 1.0e-6)
  }
  for i, p in free {
    near2(at(sk, p), starts[i], 1.0e-12)
  }
}

///|
/// Only one far control point can move, and the point on the spline does not
/// depend on it: a derivative that is zero throughout.
test "a point held on a fixed part of a spline" {
  let sk = @sketch.Sketch::new()
  let ctrl = add_points(sk, Array::makei(12, i => v(i.to_double() * 10.0, 0.0)))
  let s = spline(sk, ctrl, control=true)
  let p = sk.add_point(v(15.0, 0.0))
  for i in 0..<sk.points.length() {
    sk.points[i].fixed = i != ctrl[11]
  }
  sk.add_constraint(PointOnCurve(p~, c=s)) |> ignore
  let rep = solved(sk)
  assert_eq(rep.dof, 2)
}

///|
test "a control spline of degree nine stays exact" {
  let sk = @sketch.Sketch::new()
  let bump = [
    v(0.0, 0.0),
    v(1.5, 4.0),
    v(3.0, 7.0),
    v(5.0, 9.5),
    v(7.5, 11.0),
    v(12.5, 11.0),
    v(15.0, 9.5),
    v(17.0, 7.0),
    v(18.5, 4.0),
    v(20.0, 0.0),
  ]
  let pts = add_points(sk, bump)
  let s = spline(sk, pts, control=true, degree=9)
  guard! sk.exact_pieces(s) is [Bezier(p) as piece]
  assert_eq(p.length(), 10)
  for i, q in bump {
    near2(p[i], q, 1.0e-12)
  }
  // Its polyline has a sample at each 24th.
  let line = sk.polyline(s)
  assert_eq(line.length(), 25)
  for i, q in line {
    near2(q, @profile.Seg2Geom::point_at(piece, i.to_double() / 24.0), 1.0e-9)
  }
  let l = sk.add_line(v(-5.0, 0.0), v(-2.0, 1.0))
  assert_true(sk.exact_pieces(l) is [Line(..)])
  // A degree above the highest is refused.
  let high = [..pts, sk.add_point(v(21.0, -2.0))]
  assert_true(
    refuses(() => spline(sk, high, control=true, degree=10) |> ignore),
  )
}

///|
fn refuses(f : () -> Unit raise) -> Bool {
  try f() catch {
    _ => true
  } noraise {
    _ => false
  }
}

///|
test "curves that are none are refused" {
  let sk = @sketch.Sketch::new()
  let p = add_points(sk, [v(0.0, 0.0), v(10.0, 0.0), v(5.0, 5.0)])
  let nan = @double.not_a_number
  let bad : Array[@sketch.CurveKind] = [
    Line(a=0, b=99),
    Circle(c=0, r=nan),
    Ellipse(c=p[0], m=p[0], r=1.0),
    Ellipse(c=p[0], m=p[1], r=0.0),
    Ellipse(c=p[0], m=-1, r=1.0),
    @sketch.CurveKind::spline([p[0]], control=false, degree=3),
    @sketch.CurveKind::spline([], control=true, degree=3),
    @sketch.CurveKind::spline(p, control=true, degree=0),
    @sketch.CurveKind::spline(Array::make(501, p[0]), control=false, degree=3),
    Conic(a=p[0], b=p[1], apex=p[2], rho=0.0),
    Conic(a=p[0], b=p[1], apex=p[2], rho=1.0),
    Conic(a=p[0], b=p[1], apex=p[2], rho=nan),
  ]
  for kind in bad {
    assert_true(
      refuses(() => sk.add_curve(kind) |> ignore),
      msg=@debug.to_string(kind),
    )
  }
  assert_true(sk.curves.is_empty())
}

///|
/// Points on top of each other and collapsed shapes never stop the solver.
test "degenerate free-form curves solve or fail, and never panic" {
  let o = v(1.0, 1.0)
  for kind in 0..<4 {
    let sk = @sketch.Sketch::new()
    let p = add_points(sk, [o, o, o, o])
    let c = match kind {
      0 => spline(sk, p, control=false)
      1 => spline(sk, p, control=true)
      2 => sk.add_curve(Conic(a=p[0], b=p[1], apex=p[2], rho=0.5))
      _ => sk.add_curve(Ellipse(c=p[0], m=p[1], r=1.0))
    }
    let l = sk.add_line(v(5.0, 0.0), v(9.0, 3.0))
    let q = sk.add_point(v(3.0, 3.0))
    hold_all(sk, [
      PointOnCurve(p=q, c~),
      PointAlong(p=ends(sk, l).0, c~, at=0.4),
      Tangent(a=l, b=c),
    ])
    |> ignore
    let rep = sk.solve()
    assert_true(sk.points.all(p => @values.is_finite(p.pos.x + p.pos.y)))
    assert_true(rep.max_residual >= 0.0)
  }
}

///|
/// From `the_dimensions_need_circles_or_arcs` in
/// `crates/sketch/src/circle_edge_tests.rs`.
test "distances to an edge refuse an ellipse" {
  let sk = @sketch.Sketch::new()
  let c = sk.add_circle(v(20.0, 20.0), 5.0)
  let (e, _, _) = ellipse(sk, v(60.0, 20.0), v(70.0, 20.0), 4.0)
  let p = sk.add_point(v(0.0, 30.0))
  let bad : Array[@sketch.ConstraintKind] = [
    PointCircleDistance(
      p~,
      c=e,
      value=1.0,
      inside=false,
      far=false,
      axis=Aligned,
    ),
    CircleCircleDistance(a=c, b=e, value=1.0, circles=Apart, axis=Aligned),
    Diameter(c=e, value=3.0),
    Smooth(a=c, b=e),
  ]
  for k in bad {
    assert_true(
      refuses(() => sk.add_constraint(k) |> ignore),
      msg=@debug.to_string(k),
    )
  }
}

///|
/// A share of the length of an ellipse and of a spline, by symmetry.
test "a point along a free-form curve" {
  let sk = @sketch.Sketch::new()
  let (e, _, _) = ellipse(sk, v(0.0, 0.0), v(30.0, 0.0), 15.0)
  let s = spline(
    sk,
    add_points(sk, [v(50.0, 0.0), v(60.0, 10.0), v(70.0, 0.0)]),
    control=false,
  )
  for p in sk.points {
    p.fixed = true
  }
  sk.curves[e].fixed = true
  let (p, q) = (sk.add_point(v(1.0, 9.0)), sk.add_point(v(55.0, 9.0)))
  hold_all(sk, [PointAlong(p~, c=e, at=0.25), PointAlong(p=q, c=s, at=0.5)])
  |> ignore
  solved(sk) |> ignore
  near2(at(sk, p), v(0.0, 15.0), 1.0e-9)
  near2(at(sk, q), v(60.0, 10.0), 1.0e-9)
}
