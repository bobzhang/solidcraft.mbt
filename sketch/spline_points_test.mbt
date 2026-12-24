// Points put into splines and taken out, tangent handles, control polygons and
// contours within a tolerance: from `crates/sketch/src/tests.rs`.

///|
/// How far apart two curves run.
fn curves_apart(a : Array[@values.Vec2], b : Array[@values.Vec2]) -> Double {
  fn one_way(from : Array[@values.Vec2], to : Array[@values.Vec2]) {
    let mut worst = 0.0
    for q in from {
      let mut best = @double.infinity
      for i in 1..<to.length() {
        let (p, d) = (to[i - 1], to[i] - to[i - 1])
        let t = @cmp.minimum(@cmp.maximum(dot(q - p, d) / dot(d, d), 0.0), 1.0)
        best = @cmp.minimum(best, dist(q, p + d.scale(t)))
      }
      worst = @cmp.maximum(worst, best)
    }
    worst
  }

  @cmp.maximum(one_way(a, b), one_way(b, a))
}

///|
/// A fit spline through five points.
fn wave_spline(
  sk : @sketch.Sketch,
  periodic : Bool,
) -> (Array[Int32], Int32) raise {
  let pts = add_points(sk, [
    v(0.0, 0.0),
    v(10.0, 12.0),
    v(25.0, 4.0),
    v(38.0, 15.0),
    v(50.0, 0.0),
  ])
  if periodic {
    pts.push(pts[0])
  }
  (pts, sk.add_curve(@sketch.CurveKind::spline(pts, periodic~)))
}

///|
fn off_curve(sk : @sketch.Sketch, c : Int32, q : @values.Vec2) -> Double {
  tangent_nearest(sk, c, q).1
}

///|
fn spline_pts(sk : @sketch.Sketch, s : Int32) -> Array[Int32] {
  guard! sk.curves[s].kind is Spline(pts~, ..)
  pts
}

///|
fn spline_places(sk : @sketch.Sketch, s : Int32) -> Array[@values.Vec2] {
  spline_pts(sk, s).map(p => at(sk, p))
}

///|
/// Raises, and leaves the sketch as it was.
fn refused_whole(sk : @sketch.Sketch, f : () -> Unit raise) -> Unit raise {
  let before = @debug.to_string(sk)
  assert_true(refuses(f))
  assert_eq(@debug.to_string(sk), before)
}

///|
test "a fit point inserted into a spline keeps the curve through its points" {
  let sk = @sketch.Sketch::new()
  let (pts, s) = wave_spline(sk, false)
  let before = sk.polyline(s)
  let old = pts.map(p => at(sk, p))
  for
    case in [
      (v(18.0, 9.0), 2, 0.05),
      (v(31.0, 9.0), 3, 0.05),
      (v(44.0, 9.0), 4, 1.0),
    ] {
    let (spot, slot, apart) = case
    let k = sk.copy()
    let p = k.insert_spline_point(s, spot)
    let new = at(k, p)
    assert_true(off_curve(sk, s, new) < 1.0e-9)
    assert_true(dist(new, spot) < 2.0)
    guard! k.curves[s].kind
      is Spline(pts=now, control=false, periodic=false, ..)
    assert_eq(now.length(), pts.length() + 1)
    assert_eq(now[slot], p)
    assert_eq(now.filter(i => i != p), pts)
    for q in [..old, new] {
      assert_true(off_curve(k, s, q) < 1.0e-9)
    }
    let moved = curves_apart(before, k.polyline(s))
    assert_true(moved < apart, msg="moved \{moved}")
  }
  refused_whole(sk, () => sk.insert_spline_point(s, old[2]) |> ignore)
  let cv = add_points(sk, old.map(q => q + v(0.0, 30.0)))
  let c = sk.add_curve(@sketch.CurveKind::spline(cv, control=true))
  refused_whole(sk, () => sk.insert_spline_point(c, v(20.0, 38.0)) |> ignore)
  let l = sk.add_line(v(0.0, -10.0), v(50.0, -10.0))
  refused_whole(sk, () => sk.insert_spline_point(l, v(20.0, -10.0)) |> ignore)
  let nan = @double.not_a_number
  refused_whole(sk, () => sk.insert_spline_point(s, v(nan, 0.0)) |> ignore)
}

///|
test "a fit point inserted into a closed spline keeps it closed" {
  let sk = @sketch.Sketch::new()
  let (pts, s) = wave_spline(sk, true)
  let p = sk.insert_spline_point(s, v(25.0, -8.0))
  guard! sk.curves[s].kind is Spline(pts=now, periodic=true, ..)
  assert_eq(now.length(), pts.length() + 1)
  assert_eq(now[now.length() - 2], p)
  assert_eq(now[0], pts[0])
  assert_eq(now[now.length() - 1], pts[0])
  assert_true(off_curve(sk, s, at(sk, p)) < 1.0e-9)
  assert_true(refuses(() => sk.extend_spline(s, v(60.0, 0.0), false) |> ignore))
}

///|
test "a spline extends to a new end unless the end is joined" {
  let sk = @sketch.Sketch::new()
  let (pts, s) = wave_spline(sk, false)
  let end = sk.extend_spline(s, v(60.0, 10.0), false)
  let start = sk.extend_spline(s, v(-10.0, 5.0), true)
  assert_eq(spline_pts(sk, s), [start, ..pts, end])
  assert_eq(sk.curves[s].kind.ends(), Some((start, end)))
  sk.add_line(v(60.0, 10.0), v(70.0, 10.0), a=end) |> ignore
  refused_whole(sk, () => sk.extend_spline(s, v(65.0, 20.0), false) |> ignore)
  refused_whole(sk, () => sk.extend_spline(s, v(-10.0, 5.0), true) |> ignore)
}

///|
test "a point removed from a spline goes and the curve keeps the others" {
  let sk = @sketch.Sketch::new()
  let (pts, s) = wave_spline(sk, false)
  let others = spline_places(sk, s)
  // A free point tied to the one that goes stays, untied.
  let free = sk.add_point(others.remove(2))
  sk.add_constraint(Coincident(p=pts[2], q=free)) |> ignore
  let count = sk.points.length()
  assert_true(sk.remove_spline_point(s, pts[2]))
  assert_eq(spline_places(sk, s), others)
  for q in others {
    assert_true(off_curve(sk, s, q) < 1.0e-9)
  }
  assert_eq(sk.points.length(), count - 1)
  assert_true(sk.constraints.is_empty())
  // A free end goes too.
  assert_true(sk.remove_spline_point(s, spline_pts(sk, s)[0]))
  others.remove(0) |> ignore
  assert_eq(spline_places(sk, s), others)
  // One a line ends at stays, for the line.
  let p = spline_pts(sk, s)[1]
  let line = sk.add_line(others[1], v(40.0, 30.0), a=p)
  assert_true(!sk.remove_spline_point(s, p))
  assert_true(sk.curves[line].kind.uses(p) && !sk.curves[s].kind.uses(p))
  others.remove(1) |> ignore
  assert_eq(spline_places(sk, s), others)
  assert_eq(others.length(), 2)
  let last = spline_pts(sk, s)[1]
  refused_whole(sk, () => sk.remove_spline_point(s, last) |> ignore)
}

///|
test "a spline keeps its joined ends and closing point" {
  let sk = @sketch.Sketch::new()
  let (pts, s) = wave_spline(sk, false)
  let line = sk.add_line(at(sk, pts[4]), v(60.0, 0.0), a=pts[4])
  let tied = sk.add_point(at(sk, pts[0]))
  sk.add_constraint(Coincident(p=pts[0], q=tied)) |> ignore
  for case in [(s, pts[4]), (s, pts[0]), (s, tied), (line, pts[4])] {
    refused_whole(sk, () => sk.remove_spline_point(case.0, case.1) |> ignore)
  }
  let sk = @sketch.Sketch::new()
  let (pts, s) = wave_spline(sk, true)
  refused_whole(sk, () => sk.remove_spline_point(s, pts[0]) |> ignore)
  assert_true(sk.remove_spline_point(s, pts[2]))
  assert_true(sk.remove_spline_point(s, pts[1]))
  guard! sk.curves[s].kind is Spline(pts=now, periodic=true, ..)
  assert_eq(now.length(), 4)
  refused_whole(sk, () => sk.remove_spline_point(s, now[1]) |> ignore)
  sk.validate_periodic_splines()
  let sk = @sketch.Sketch::new()
  let places = [v(0.0, 0.0), v(10.0, 10.0), v(20.0, -10.0), v(30.0, 0.0)]
  let cv = add_points(sk, places)
  let c = sk.add_curve(@sketch.CurveKind::spline(cv, control=true))
  assert_true(sk.remove_spline_point(c, cv[1]))
  assert_true(sk.curves[c].kind is Spline(control=true, ..))
  assert_eq(spline_places(sk, c), [places[0], places[2], places[3]])
}

///|
/// The sides of the control polygon of `c`, by where they start.
fn polygon(
  sk : @sketch.Sketch,
  c : Int32,
) -> Array[(@values.Vec2, @values.Vec2)] raise {
  let out = []
  for i, l in sk.curves {
    if l.spline_control_polygon_of == Some(sk.curves[c].id) {
      out.push(line_pts(sk, i))
    }
  }
  out.sort_by((a, b) => a.0.x.compare(b.0.x))
  out
}

///|
test "a point removed from a control spline rebuilds its control polygon" {
  let sk = @sketch.Sketch::new()
  let p = [
    v(0.0, 0.0),
    v(10.0, 10.0),
    v(20.0, -10.0),
    v(30.0, 0.0),
    v(40.0, 0.0),
  ]
  let cv = add_points(sk, p)
  let c = sk.add_curve(@sketch.CurveKind::spline(cv, control=true))
  let sides = sk.add_spline_control_polygon(c)
  let last = sk.curves[sides[3]].id
  sk.add_constraint(Horizontal(l=sides[3])) |> ignore
  assert_true(sk.remove_spline_point(c, cv[1]))
  assert_eq(spline_places(sk, c), [p[0], p[2], p[3], p[4]])
  assert_eq(polygon(sk, c), [(p[0], p[2]), (p[2], p[3]), (p[3], p[4])])
  sk.validate_spline_handles()
  guard! sk.curve_index(last) is Some(kept)
  assert_true(sk.constraints.any(k => k.kind == Horizontal(l=kept)))
  assert_true(sk.remove_spline_point(c, spline_pts(sk, c)[0]))
  assert_eq(polygon(sk, c), [(p[2], p[3]), (p[3], p[4])])
  sk.validate_spline_handles()
  // Without b, a would follow itself.
  let sk = @sketch.Sketch::new()
  let q = add_points(sk, [v(0.0, 0.0), v(10.0, 10.0), v(20.0, 0.0)])
  let pts = [q[0], q[1], q[0], q[2]]
  let s = sk.add_curve(@sketch.CurveKind::spline(pts, control=true, degree=2))
  sk.add_spline_control_polygon(s) |> ignore
  refused_whole(sk, () => sk.remove_spline_point(s, q[1]) |> ignore)
}

///|
test "a closed control polygon shares points, including the closing side" {
  let sk = @sketch.Sketch::new()
  let pts = add_points(sk, [
    v(10.0, 10.0),
    v(30.0, 10.0),
    v(30.0, 30.0),
    v(10.0, 30.0),
  ])
  let s = sk.add_curve(
    @sketch.CurveKind::spline(pts, control=true, periodic=true),
  )
  let sides = sk.add_spline_control_polygon(s)
  assert_eq(sides.length(), 4)
  assert_eq(sk.points.length(), 5)
  assert_eq(ends(sk, sides[3]), (pts[3], pts[0]))
  sk.validate_spline_handles()
  refused_whole(sk, () => sk.add_spline_control_polygon(s) |> ignore)
  sk.add_constraint(Horizontal(l=sides[0])) |> ignore
  sk.add_constraint(Length(l=sides[0], value=26.0)) |> ignore
  solved(sk) |> ignore
  let (a, b) = (at(sk, pts[0]), at(sk, pts[1]))
  near(dist(a, b), 26.0, 1.0e-6)
  near(a.y, b.y, 1.0e-6)
  sk.remove_points([pts[0]])
  assert_true(sk.curves.is_empty())
  sk.validate_spline_handles()
}

///|
test "a point of a spline with its own knots is not removed" {
  let sk = @sketch.Sketch::new()
  let pts = add_points(sk, [
    v(0.0, 0.0),
    v(1.0, 2.0),
    v(2.0, 2.0),
    v(3.0, 0.0),
    v(4.0, -2.0),
    v(5.0, -2.0),
    v(6.0, 0.0),
  ])
  let c = sk.add_curve(
    @sketch.CurveKind::spline(pts, control=true, nurbs={
      knots: [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 3.0, 3.0, 3.0, 3.0],
      weights: [],
    }),
  )
  refused_whole(sk, () => sk.remove_spline_point(c, pts[3]) |> ignore)
}

///|
fn four_points() -> Array[@values.Vec2] {
  [v(0.0, 0.0), v(8.0, 6.0), v(17.0, 2.0), v(25.0, 10.0)]
}

///|
test "scaling a spline with handles scales its curve" {
  let p = four_points()
  let handles = @sketch.fit_tangent_handles(p, false)
  // A turned one, so that the curve is not the natural one.
  handles[1] = handles[1] + v(1.5, -2.0)
  let before = @sketch.fit_beziers_with_handles(p, handles, false).map(cubic)
  for f in [0.1, 3.0] {
    let after = @sketch.fit_beziers_with_handles(
      p.map(q => q.scale(f)),
      handles.map(q => q.scale(f)),
      false,
    ).map(cubic)
    for i, a in after {
      for k, q in a {
        near2(
          q,
          before[i][k].scale(f),
          1.0e-9 * (if f > 1.0 { f } else { 1.0 }),
        )
      }
    }
  }
}

///|
test "deleting a fit point takes the spline's tangent lines" {
  let sk = @sketch.Sketch::new()
  let pts = add_points(sk, four_points())
  let s = sk.add_curve(@sketch.CurveKind::spline(pts))
  sk.add_spline_handles(s)
  let before = sk.points.length()
  sk.remove_points([pts[1]])
  assert_true(sk.curves.is_empty())
  assert_eq(sk.points.length(), before - 1 - 4)
  sk.validate_spline_handles()
}

///|
test "the preview of a spline's handles is where they are stored" {
  let sk = @sketch.Sketch::new()
  let fit = [v(-40.0, 0.0), v(-15.0, 20.0), v(15.0, -10.0), v(40.0, 10.0)]
  let s = sk.add_curve(@sketch.CurveKind::spline(add_points(sk, fit)))
  guard! sk.spline_handle_preview(s) is Some(preview)
  assert_eq(preview.length(), fit.length())
  sk.add_spline_handles(s)
  guard! sk.curves[s].kind is Spline(handles~, ..)
  for i, h in handles {
    near2(at(sk, h), preview[i], 1.0e-12)
  }
  assert_true(sk.spline_handle_preview(s) is None)
  let cv = add_points(sk, fit.map(p => p + v(0.0, 50.0)))
  let c = sk.add_curve(@sketch.CurveKind::spline(cv, control=true))
  assert_true(sk.spline_handle_preview(c) is None)
}

///|
/// The port's own: handles change no curve, open or closed, until one is turned;
/// then the solver and every edit keep them.
test "handles leave the curve alone and stay with it" {
  for periodic in [false, true] {
    let sk = @sketch.Sketch::new()
    let (_, s) = wave_spline(sk, periodic)
    let before = sk.exact_pieces(s)
    sk.add_missing_spline_handles()
    sk.validate_spline_handles()
    for i, seg in sk.exact_pieces(s) {
      for k, q in cubic(seg) {
        near2(q, cubic(before[i])[k], 1.0e-9)
      }
    }
    assert_eq(sk.natural_handle_splines(), [s])
    guard! sk.curves[s].kind is Spline(handles~, ..)
    let turned = handles[1]
    sk.points[turned].pos = at(sk, turned) + v(0.0, 3.0)
    assert_true(sk.natural_handle_splines().is_empty())
    let shape = sk.polyline(s)
    solved(sk) |> ignore
    assert_true(curves_apart(shape, sk.polyline(s)) < 1.0e-9)
    // Run the other way it is the same curve.
    sk.reverse_spline(s)
    sk.validate_spline_handles()
    assert_true(curves_apart(shape, sk.polyline(s)) < 0.02)
    sk.reverse_spline(s)
    assert_eq(sk.polyline(s), shape)
    let p = sk.insert_spline_point(s, v(18.0, 9.0))
    sk.validate_spline_handles()
    assert_true(off_curve(sk, s, at(sk, p)) < 1.0e-9)
    assert_true(sk.remove_spline_point(s, p))
    sk.validate_spline_handles()
    assert_true(curves_apart(shape, sk.polyline(s)) < 1.0e-9)
    // As in the original, the handle line at an end counts as joined to it.
    if !periodic {
      refused_whole(sk, () => {
        sk.extend_spline(s, v(60.0, 10.0), false) |> ignore
      })
    }
    // Without one of its handle lines it has no handles.
    guard! sk.curves.search_by(c => c.spline_handle_of is Some(_)) is Some(line)
    sk.remove_curves([line])
    assert_eq(sk.curves.length(), 1)
    guard! sk.curves[0].kind is Spline(handles=[], ..)
    sk.validate_spline_handles()
  }
}

///|
fn line_piece(a : @values.Vec2, b : @values.Vec2) -> @values.Seg2 {
  let third = (b - a).scale(1.0 / 3.0)
  Cubic(p0=a, p1=a + third, p2=b - third, p3=b)
}

///|
test "the distance to a cubic is to the curve, not its chords" {
  let line = line_piece(v(0.0, 0.0), v(30.0, 0.0))
  near(@sketch.bezier_distance(line, v(5.0, 3.0)), 3.0, 1.0e-9)
  near(@sketch.bezier_distance(line, v(17.0, 0.0)), 0.0, 1.0e-9)
  near(@sketch.bezier_distance(line, v(40.0, 0.0)), 10.0, 1.0e-9)
  let parabola : @values.Seg2 = Cubic(
    p0=v(0.0, 0.0),
    p1=v(32.0 / 3.0, 0.0),
    p2=v(64.0 / 3.0, 1024.0 / 3.0),
    p3=v(32.0, 1024.0),
  )
  near(@sketch.bezier_distance(parabola, v(0.5, 0.5)), 0.16589, 1.0e-3)
  near(@sketch.bezier_distance(parabola, v(0.0, 0.0)), 0.0, 1.0e-9)
}

///|
test "a smooth contour fits within the tolerance through few points" {
  let given = Array::makei(800, i => {
    let x = 80.0 * i.to_double() / 799.0
    v(x, 10.0 * @det.sin(x / 10.0))
  })
  let fit = @sketch.fit_within_tolerance(given, 0.01, false)
  assert_true(fit.deviation <= 0.01)
  assert_true(fit.chosen.length() <= 150 && fit.chosen.length() >= 2)
  assert_eq(fit.chosen[0], given[0])
  assert_eq(fit.chosen.last(), given.last())
  let mut next = 0
  for p in fit.chosen {
    while given[next] != p {
      next += 1
    }
    next += 1
  }
}

///|
test "a corner is fitted with points beside it" {
  let given = []
  for i in 0..<=100 {
    let x = i.to_double() * 0.2
    given.push(v(x, if x <= 10.0 { x } else { 20.0 - x }))
  }
  let fit = @sketch.fit_within_tolerance(given, 0.01, false)
  assert_true(fit.deviation <= 0.01)
  assert_true(fit.chosen.length() <= 30)
  assert_eq(fit.chosen[0], given[0])
  assert_eq(fit.chosen.last(), given.last())
  assert_true(fit.chosen.any(p => dist(p, v(10.0, 10.0)) < 1.0))
}

///|
test "a straight contour fits through its two ends alone" {
  let given = Array::makei(100, i => v(0.1 * i.to_double(), 0.0))
  let fit = @sketch.fit_within_tolerance(given, 0.01, false)
  assert_eq(fit.chosen, [given[0], given[99]])
  assert_true(fit.deviation < 1.0e-6)
}

///|
test "zigzag points beyond the tolerance are refused" {
  let given = Array::makei(1000, i => {
    v(0.1 * i.to_double(), 0.5 * (i % 2).to_double())
  })
  let words = try @sketch.fit_within_tolerance(given, 0.0001, false) catch {
    Invalid(why) => why
    _ => ""
  } noraise {
    _ => ""
  }
  assert_true(words.contains("do not reach the tolerance"))
}

///|
test "a closed contour drops its closing repeat and fits" {
  let given = Array::makei(100, i => {
    from_angle(@values.TAU * i.to_double() / 99.0).scale(10.0)
  })
  given.push(given[0])
  let fit = @sketch.fit_within_tolerance(given, 0.01, true)
  let n = fit.chosen.length()
  assert_true(fit.deviation <= 0.01)
  assert_true(n <= 60 && n >= 6)
  assert_true(fit.chosen[0] != fit.chosen[n - 1])
  // One that comes back to where an end is.
  let given = [v(0.0, 0.0), v(1.0, 0.0), v(5.0, 5.0), v(1.0, 0.1), v(5.0, 5.0)]
  let fit = @sketch.fit_within_tolerance(given, 0.01, true)
  assert_true(fit.deviation <= 0.01 && fit.chosen.length() >= 3)
}

///|
test "points nearly doubled are within the tolerance too" {
  let given = [v(1.0e6, 0.0), v(1.0e6, 0.0005), v(1.00001e6, 0.0)]
  let fit = @sketch.fit_within_tolerance(given, 0.0001, false)
  assert_eq(fit.chosen.length(), 3)
  assert_true(fit.deviation <= 0.0001)
  let given = [
    v(0.0, 0.0),
    v(5.0, 0.000099999),
    v(5.0, 0.000100004),
    v(10.0, 0.0),
  ]
  let fit = @sketch.fit_within_tolerance(given, 0.0001, false)
  assert_true(fit.deviation <= 0.0001)
}
