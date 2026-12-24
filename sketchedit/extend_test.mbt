// Extend, ported from `crates/engine/src/cmd/sketch_modify_tests.rs`.

///|
fn grow(sk : @sketch.Sketch, ci : Int32, p : @values.Vec2) -> String raise {
  let (out, report) = @sketchedit.edit(
    sk,
    sk => @sketchedit.extend_curve(sk, ci, p),
    strict=true,
  )
  assert_true(report.ok())
  out
}

///|
fn join(
  sk : @sketch.Sketch,
  a : Int32,
  b : Int32,
  ats? : (@values.Vec2, @values.Vec2),
) -> String raise {
  let (out, report) = @sketchedit.edit(
    sk,
    sk => @sketchedit.extend_pair(sk, a, b, ats?),
    strict=true,
  )
  assert_true(report.ok())
  out
}

///|
fn preview(
  sk : @sketch.Sketch,
  ci : Int32,
  p : @values.Vec2,
) -> (@values.Vec2, @values.Vec2) {
  guard! @sketchedit.extend_piece(sk, ci, p) is Some([a, .., b])
  (a, b)
}

///|
fn sweep(sk : @sketch.Sketch, ci : Int32) -> Double {
  guard! shape(sk, ci) is Round(sweep~, ..)
  sweep
}

///|
fn sizes(sk : @sketch.Sketch) -> (Int32, Int32) {
  (sk.curves.length(), sk.points.length())
}

///|
fn quarter(sk : @sketch.Sketch) -> Int32 raise {
  sk.add_arc(v(0.0, 0.0), v(10.0, 0.0), v(0.0, 10.0))
}

///|
fn coincidents(sk : @sketch.Sketch) -> Int32 {
  sk.constraints.filter(c => c.kind is Coincident(..)).length()
}

///|
fn held_on(sk : @sketch.Sketch, p : Int32) -> Array[Int32] {
  let out = []
  for c in sk.constraints {
    if c.kind is PointOnCurve(p=q, c~) && q == p {
      out.push(c)
    }
  }
  out
}

///|
fn tied(sk : @sketch.Sketch, a : Int32, b : Int32) -> Bool {
  sk.constraints.any(c => {
    c.kind is Coincident(p~, q~) && ((p == a && q == b) || (p == b && q == a))
  })
}

///|
test "trim_extend_break: extend" {
  let sk = @sketch.Sketch::new()
  let u = line(sk, v(10.0, 0.0), v(10.0, 5.0))
  let e = line(sk, v(0.0, 3.0), v(4.0, 3.0))
  ignore(hold(sk, Vertical(l=u)))
  ignore(hold(sk, Horizontal(l=e)))
  ignore(grow(sk, e, v(4.0, 3.0)))
  assert_true(places(sk, e).1.dist(v(10.0, 3.0)) < 1.0e-7)
  // Break the vertical at the extended line: two pieces.
  assert_eq(split(sk, u, v(10.0, 1.0)).length(), 2)
}

///|
test "exact_extend_arc_closes_round_a_cutter_inside_its_own_sweep" {
  let sk = @sketch.Sketch::new()
  let arc = quarter(sk)
  let x = (50.0 : Double).sqrt()
  let cutter = line(sk, v(x, 5.0), v(x, 9.0))
  ignore(hold(sk, Fix(p=ends(sk, cutter).0)))
  ignore(hold(sk, Fix(p=ends(sk, cutter).1)))
  let before = sk.curves.length()
  ignore(grow(sk, arc, v(10.0, 0.0)))
  // Nothing stops the extension, so the arc keeps its quarter and a new arc runs from its far
  // end back round to close the circle.
  assert_true((sweep(sk, arc) - PI / 2.0).abs() < 1.0e-9)
  assert_eq(sk.curves.length(), before + 1)
  let sh = shape(sk, before)
  assert_true((sweep(sk, before) - 3.0 * PI / 2.0).abs() < 1.0e-9)
  assert_true(sh.dist(v(10.0, 0.0)) < 1.0e-6 && sh.dist(v(0.0, 10.0)) < 1.0e-6)
}

///|
test "arc_extend_with_nothing_in_the_way_closes_into_a_full_circle" {
  let sk = @sketch.Sketch::new()
  let arc = quarter(sk)
  assert_true(areas(sk) is [])
  let (a, b) = preview(sk, arc, v(10.0, 0.0))
  assert_true(near(a, v(10.0, 0.0)) && near(b, v(0.0, 10.0)))
  let (curves, points) = sizes(sk)
  ignore(grow(sk, arc, v(10.0, 0.0)))
  assert_eq(sizes(sk), (curves + 1, points))
  let area = areas(sk)
  assert_eq(area.length(), 1)
  assert_true((area[0] - PI * 100.0).abs() < 1.0e-3)
}

///|
test "arc_extend_grows_a_free_end_in_place_to_the_first_geometry" {
  let sk = @sketch.Sketch::new()
  let arc = quarter(sk)
  let cut = (deg : Double) => {
    let u = @geom.from_angle(deg * PI / 180.0)
    ignore(line(sk, u.scale(8.0), u.scale(12.0)))
  }
  // Past the arc's end there are two: the extension stops at the nearer one.
  cut(200.0)
  cut(260.0)
  let before = sizes(sk)
  ignore(grow(sk, arc, v(0.0, 10.0)))
  assert_eq(sizes(sk), before)
  guard! shape(sk, arc) is Round(start~, sweep~, ..)
  assert_true(start.abs() < 1.0e-8)
  assert_true((sweep * 180.0 / PI - 200.0).abs() < 1.0e-6)
  // The other way round: clockwise from the arc's start to the 300° cutter.
  cut(300.0)
  let before = sizes(sk)
  ignore(grow(sk, arc, v(10.0, 0.0)))
  assert_eq(sizes(sk), before)
  guard! shape(sk, arc) is Round(start~, sweep~, ..)
  assert_true((start * 180.0 / PI + 60.0).abs() < 1.0e-6)
  assert_true((sweep * 180.0 / PI - 260.0).abs() < 1.0e-6)
}

///|
test "arc_extend_joins_an_end_that_already_carries_geometry_with_a_new_arc" {
  let sk = @sketch.Sketch::new()
  let arc = quarter(sk)
  ignore(sk.add_line_pts(ends(sk, arc).1, sk.add_point(v(0.0, 20.0))))
  ignore(sk.add_circle(v(12.0, 0.0), 10.0))
  let (curves, points) = sizes(sk)
  ignore(grow(sk, arc, v(0.0, 10.0)))
  assert_true((sweep(sk, arc) - PI / 2.0).abs() < 1.0e-9)
  assert_eq(sizes(sk), (curves + 1, points + 1))
  assert_true(sk.curves[curves].kind is Arc(..))
  let sh = shape(sk, curves)
  assert_true(sh.dist(v(0.0, 10.0)) < 1.0e-6 && sh.dist(v(6.0, -8.0)) < 1.0e-6)
}

///|
test "arc_extend_closes_the_gap_onto_the_arcs_own_far_end" {
  let sk = @sketch.Sketch::new()
  let arc = quarter(sk)
  // A line touching the circle at the arc's far end: the only geometry on the way round.
  ignore(line(sk, v(-3.0, 10.0), v(3.0, 10.0)))
  let (curves, points) = sizes(sk)
  ignore(grow(sk, arc, v(10.0, 0.0)))
  assert_true((sweep(sk, arc) - PI / 2.0).abs() < 1.0e-9)
  assert_eq(sizes(sk), (curves + 1, points))
  let sh = shape(sk, curves)
  assert_true(sh.dist(v(0.0, 10.0)) < 1.0e-6 && sh.dist(v(10.0, 0.0)) < 1.0e-6)
  assert_true((sweep(sk, curves) - 3.0 * PI / 2.0).abs() < 1.0e-9)
}

///|
test "arc_extend_stops_on_another_circle_or_arc" {
  let sk = @sketch.Sketch::new()
  let arc = quarter(sk)
  ignore(sk.add_circle(v(12.0, 0.0), 10.0))
  let before = sizes(sk)
  ignore(grow(sk, arc, v(0.0, 10.0)))
  assert_eq(sizes(sk), before)
  let sh = shape(sk, arc)
  assert_true(near(places(sk, arc).1, v(6.0, -8.0)))
  assert_true(sh.dist(v(0.0, 10.0)) < 1.0e-6)
  let grown = PI / 2.0 + 216.869897 * PI / 180.0
  assert_true((sweep(sk, arc) - grown).abs() < 1.0e-6)
  // Another arc ends exactly on the crossing: the arc grows onto that point.
  let sk = @sketch.Sketch::new()
  let arc = quarter(sk)
  let other = sk.add_arc(v(12.0, 0.0), v(2.0, 0.0), v(6.0, -8.0))
  let before = sizes(sk)
  ignore(grow(sk, arc, v(0.0, 10.0)))
  assert_eq(sizes(sk), before)
  let (end, other_end) = (ends(sk, arc).1, ends(sk, other).1)
  assert_true(at(sk, end).dist(at(sk, other_end)) < 1.0e-9)
  assert_true(tied(sk, end, other_end))
  assert_true(shape(sk, arc).dist(v(6.0, -8.0)) < 1.0e-6)
}

///|
test "extend_with_nothing_in_the_way_adds_the_line_the_preview_shows" {
  let sk = @sketch.Sketch::new()
  let l = line(sk, v(0.0, 0.0), v(10.0, 0.0))
  assert_true(preview(sk, l, v(10.0, 0.0)).1.dist(v(60.0, 0.0)) < 1.0e-9)
  ignore(grow(sk, l, v(10.0, 0.0)))
  assert_eq(sk.curves.length(), 1)
  assert_true(near(places(sk, l).1, v(60.0, 0.0)))
  // An end shared with the next line moves with it.
  let sk = @sketch.Sketch::new()
  let ls = chain(sk, [v(0.0, 0.0), v(10.0, 0.0), v(10.0, 10.0)])
  assert_true(preview(sk, ls[0], v(10.0, 0.0)).1.dist(v(60.0, 0.0)) < 1.0e-9)
  ignore(grow(sk, ls[0], v(10.0, 0.0)))
  assert_eq(sk.curves.length(), 2)
  assert_true(near(places(sk, ls[0]).1, v(60.0, 0.0)))
  assert_eq(ends(sk, ls[0]).1, ends(sk, ls[1]).0)
}

///|
test "extend_continues_past_a_previous_stop_and_from_a_joined_corner" {
  let sk = @sketch.Sketch::new()
  let l = line(sk, v(0.0, 30.0), v(30.0, 30.0))
  ignore(hold(sk, Horizontal(l~)))
  for x in [40.0, 60.0] {
    let wall = line(sk, v(x, 20.0), v(x, 40.0))
    ignore(hold(sk, Vertical(l=wall)))
  }
  for step in [(30.0, 40.0), (40.0, 60.0)] {
    ignore(grow(sk, l, v(step.0, 30.0)))
    assert_true(places(sk, l).1.dist(v(step.1, 30.0)) < 1.0e-7)
  }
  let sk = @sketch.Sketch::new()
  let ls = chain(sk, [v(0.0, 0.0), v(30.0, 0.0), v(30.0, 20.0)])
  ignore(hold(sk, Horizontal(l=ls[0])))
  let wall = line(sk, v(50.0, -10.0), v(50.0, 10.0))
  ignore(hold(sk, Vertical(l=wall)))
  ignore(grow(sk, ls[0], v(30.0, 0.0)))
  assert_eq(ends(sk, ls[0]).1, ends(sk, ls[1]).0)
  assert_true(places(sk, ls[0]).1.dist(v(50.0, 0.0)) < 1.0e-7)
}

///|
test "line_extend_joins_a_stop_that_is_another_curves_end" {
  for shared in [true, false] {
    let sk = @sketch.Sketch::new()
    let u = if shared {
      chain(sk, [v(0.0, 0.0), v(0.0, 45.0), v(15.0, 45.0)])[0]
    } else {
      line(sk, v(0.0, 0.0), v(0.0, 45.0))
    }
    let top = line(sk, v(0.0, 47.0), v(10.0, 47.0))
    let before = sizes(sk)
    assert_true(near(preview(sk, u, v(0.0, 45.0)).1, v(0.0, 47.0)))
    ignore(grow(sk, u, v(0.0, 45.0)))
    assert_eq(sizes(sk), before)
    assert_true(near(places(sk, u).1, v(0.0, 47.0)))
    assert_true(tied(sk, ends(sk, u).1, ends(sk, top).0))
  }
}

///|
test "extending_a_line_to_a_center_rectangle_centre_ends_it_on_the_centre" {
  let sk = @sketch.Sketch::new()
  let (_, _, centre) = center_rectangle(sk, v(0.0, 0.0), v(10.0, 5.0))
  let l = line(sk, v(0.0, 4.0), v(0.0, 2.0))
  ignore(grow(sk, l, v(0.0, 2.0)))
  assert_true(near(places(sk, l).1, at(sk, centre)))
  assert_true(tied(sk, ends(sk, l).1, centre))
}

///|
test "exact_extend_takes_one_of_two_stops_at_the_same_distance" {
  let sk = @sketch.Sketch::new()
  let l = line(sk, v(0.0, 0.0), v(5.0, 0.0))
  ignore(line(sk, v(10.0, -5.0), v(10.0, 5.0)))
  ignore(line(sk, v(8.0, -2.0), v(12.0, 2.0)))
  assert_true(preview(sk, l, v(5.0, 0.0)).1.dist(v(10.0, 0.0)) < 1.0e-9)
  ignore(grow(sk, l, v(5.0, 0.0)))
  assert_true(near(places(sk, l).1, v(10.0, 0.0)))
}

///|
test "extend_does_not_treat_a_line_end_inside_a_circle_as_lying_on_it" {
  for
    case in [(v(5.0, 5.0), 60.0), (v(100.0, 100.0), 200.0), (v(5.0, 5.0), 5.0)] {
    let sk = @sketch.Sketch::new()
    let l = line(sk, v(0.0, 5.0), v(10.0, 5.0))
    let wall = line(sk, v(20.0, -10.0), v(20.0, 20.0))
    ignore(sk.add_circle(case.0, case.1))
    ignore(grow(sk, l, v(9.0, 5.0)))
    if case.1 == 5.0 {
      // An end on the circle stays put and gains a new line.
      assert_eq(sk.curves.length(), 4)
      assert_true(near(places(sk, l).1, v(10.0, 5.0)))
    } else {
      assert_eq(sk.curves.length(), 3)
      assert_true(near(places(sk, l).1, v(20.0, 5.0)))
      assert_eq(held_on(sk, ends(sk, l).1), [wall])
    }
  }
}

///|
test "extend_lengthens_a_line_whose_end_is_only_held_on_a_circle" {
  let sk = @sketch.Sketch::new()
  let inner = sk.add_circle(v(0.0, 0.0), 10.0)
  let outer = sk.add_circle(v(0.0, 0.0), 20.0)
  let l = line(sk, v(0.0, 0.0), v(10.0, 0.0))
  ignore(hold(sk, PointOnCurve(p=ends(sk, l).1, c=inner)))
  ignore(grow(sk, l, v(9.0, 0.0)))
  assert_eq(sk.curves.length(), 3)
  assert_true((places(sk, l).1.len() - 20.0).abs() < 1.0e-6)
  assert_eq(held_on(sk, ends(sk, l).1), [outer])
}

///|
test "extend_lengthens_a_line_whose_end_is_coincident_with_another_curves_end" {
  for fixed in [false, true] {
    let sk = @sketch.Sketch::new()
    let wall = line(sk, v(20.0, -10.0), v(20.0, 10.0))
    let l1 = line(sk, v(0.0, 0.0), v(10.0, 0.0))
    let l2 = line(sk, v(10.0, 0.0), v(10.0, 10.0))
    let other = ends(sk, l2).0
    ignore(hold(sk, Coincident(p=ends(sk, l1).1, q=other)))
    if fixed {
      // `extend_leaves_a_fixed_point_that_a_free_end_is_coincident_with`
      ignore(hold(sk, Fix(p=other)))
    }
    ignore(grow(sk, l1, v(9.0, 0.0)))
    assert_eq(sk.curves.length(), 3)
    let end = ends(sk, l1).1
    assert_true(near(at(sk, end), v(20.0, 0.0)))
    if fixed {
      assert_true(end != other && near(at(sk, other), v(10.0, 0.0)))
      assert_true(sk.constraints.any(c => c.kind == Fix(p=other)))
    } else {
      assert_true(near(at(sk, other), v(20.0, 0.0)))
      assert_eq(held_on(sk, end), [wall])
    }
  }
}

///|
test "extend_lengthens_a_line_off_a_fixed_corner_another_curve_keeps" {
  // Also `extend_lengthens_a_line_ending_on_a_fixed_point_and_leaves_the_point`.
  for alone in [false, true] {
    let sk = @sketch.Sketch::new()
    ignore(line(sk, v(20.0, -10.0), v(20.0, 10.0)))
    let ls = if alone {
      [line(sk, v(0.0, 0.0), v(10.0, 0.0))]
    } else {
      chain(sk, [v(0.0, 0.0), v(10.0, 0.0), v(10.0, 10.0)])
    }
    let old = ends(sk, ls[0]).1
    ignore(hold(sk, Fix(p=old)))
    let before = sk.curves.length()
    ignore(grow(sk, ls[0], v(9.0, 0.0)))
    assert_eq(sk.curves.length(), before)
    assert_true(near(places(sk, ls[0]).1, v(20.0, 0.0)))
    assert_true(near(at(sk, old), v(10.0, 0.0)) && old != ends(sk, ls[0]).1)
    assert_true(sk.constraints.any(c => c.kind == Fix(p=old)))
    if !alone {
      assert_eq(ends(sk, ls[1]).0, old)
    }
  }
}

///|
test "extend_names_the_length_dimension_that_holds_a_shared_end" {
  let sk = @sketch.Sketch::new()
  ignore(line(sk, v(20.0, -10.0), v(20.0, 10.0)))
  let ls = chain(sk, [v(0.0, 0.0), v(10.0, 0.0), v(10.0, 10.0)])
  ignore(hold(sk, Length(l=ls[0], value=10.0)))
  assert_eq(
    why(sk, sk => ignore(@sketchedit.extend_curve(sk, ls[0], v(9.0, 0.0)))),
    "a length dimension holds this end, so the line cannot extend",
  )
}

///|
test "extend_from_a_held_end_is_pinned_to_the_curve_it_stops_on" {
  let sk = @sketch.Sketch::new()
  let ls = chain(sk, [v(0.0, 0.0), v(10.0, 0.0), v(10.0, 10.0)])
  let wall = line(sk, v(20.0, -10.0), v(20.0, 10.0))
  ignore(grow(sk, ls[0], v(10.0, 0.0)))
  assert_eq(sk.curves.length(), 3)
  assert_true(near(places(sk, ls[0]).1, v(20.0, 0.0)))
  assert_eq(held_on(sk, ends(sk, ls[0]).1), [wall])
}

///|
/// The two lines of the tests on pairs: along y = 0 to (8, 0), and down x = 12 to (12, 2).
fn open_l(sk : @sketch.Sketch) -> (Int32, Int32) raise {
  (line(sk, v(0.0, 0.0), v(8.0, 0.0)), line(sk, v(12.0, 6.0), v(12.0, 2.0)))
}

///|
test "extend_two_lines_meet_in_an_open_l_and_close_into_one_profile" {
  let sk = @sketch.Sketch::new()
  let (a, b) = open_l(sk)
  let before = sizes(sk)
  let meet = join(sk, a, b)
  assert_eq(sizes(sk), before)
  assert_eq(coincidents(sk), 1)
  assert_true(near(places(sk, a).1, v(12.0, 0.0)))
  assert_true(near(places(sk, b).1, v(12.0, 0.0)))
  assert_true(near(named(sk, meet), v(12.0, 0.0)))
  // A closing line makes the L a triangle of area 12 * 6 / 2 = 36.
  ignore(line(sk, v(12.0, 6.0), v(0.0, 0.0)))
  assert_true(areas(sk).any(a => (a - 36.0).abs() < 1.0e-6))
}

///|
test "extend_a_line_and_an_arc_meet_at_the_point_both_reach" {
  let sk = @sketch.Sketch::new()
  let arc = sk.add_arc(v(0.0, 0.0), v(0.0, 5.0), v(-5.0, 0.0))
  let l = line(sk, v(-3.0, -1.0), v(-3.0, -2.0))
  ignore(join(sk, arc, l, ats=(v(-5.0, 0.0), v(-3.0, -2.0))))
  assert_true(near(places(sk, arc).1, v(-3.0, -4.0)))
  assert_true(near(places(sk, l).1, v(-3.0, -4.0)))
  assert_eq(coincidents(sk), 1)
  assert_true(shape(sk, arc).dist(v(-3.0, -4.0)) < 1.0e-6)
}

///|
test "extend_two_lines_grows_only_the_one_that_does_not_reach" {
  let sk = @sketch.Sketch::new()
  let a = line(sk, v(0.0, 0.0), v(12.0, 0.0))
  let b = line(sk, v(12.0, 6.0), v(12.0, 2.0))
  let (end, before) = (ends(sk, a).1, sizes(sk))
  ignore(join(sk, a, b))
  assert_eq(ends(sk, a).1, end)
  assert_true(near(places(sk, b).1, v(12.0, 0.0)))
  assert_eq(sizes(sk), before)
  assert_eq(coincidents(sk), 1)
}

///|
test "extend_two_lines_moves_an_end_shared_with_other_geometry" {
  let sk = @sketch.Sketch::new()
  let a = line(sk, v(0.0, 0.0), v(8.0, 0.0))
  let bc = chain(sk, [v(12.0, 6.0), v(12.0, 2.0), v(14.0, 2.0)])
  let before = sizes(sk)
  ignore(join(sk, a, bc[0]))
  assert_eq(sizes(sk), before)
  for p in [places(sk, a).1, places(sk, bc[0]).1, places(sk, bc[1]).0] {
    assert_true(near(p, v(12.0, 0.0)))
  }
}

///|
test "extend_two_curves_refuses_what_cannot_meet_and_changes_nothing" {
  let sk = @sketch.Sketch::new()
  let (a, b) = open_l(sk)
  let p = line(sk, v(0.0, 5.0), v(8.0, 5.0))
  let c = line(sk, v(12.0, 0.0), v(16.0, 0.0))
  let endless = line(sk, v(0.0, -5.0), v(8.0, -5.0))
  sk.curves[endless].infinite = true
  let ps = []
  for q in [v(12.0, -6.0), v(14.0, -2.0), v(16.0, 0.0)] {
    ps.push(sk.add_point(q))
  }
  let spline = sk.add_curve(@sketch.CurveKind::spline(ps))
  let refused = (x, y) => {
    why(sk, sk => ignore(@sketchedit.extend_pair(sk, x, y)))
  }
  assert_eq(refused(a, p), "these lines are parallel: they never meet")
  assert_true(refused(a, a).contains("twice"))
  assert_true(refused(a, 99).contains("unknown curve"))
  assert_true(refused(a, c).contains("collinear"))
  assert_true(refused(a, spline).contains("only lines and arcs"))
  assert_true(refused(a, endless).contains("infinite"))
  assert_true(
    why(sk, sk => {
      let ats = (v(0.0, 0.0), v(12.0, 6.0))
      ignore(@sketchedit.extend_pair(sk, a, b, ats~))
    }).contains("shorten"),
  )
}

///|
test "extend_two_curves_meeting_at_the_origin_returns_the_joined_end" {
  let sk = @sketch.Sketch::new()
  let a = line(sk, v(-8.0, 0.0), v(-4.0, 0.0))
  let b = line(sk, v(0.0, 4.0), v(0.0, 2.0))
  let moved = join(sk, a, b)
  assert_true(moved != "origin")
  let joined = sk.point_index(moved).unwrap_or(-1)
  assert_true(joined == ends(sk, a).1 || joined == ends(sk, b).1)
  assert_true(near(named(sk, moved), v(0.0, 0.0)))
}

///|
test "extend_two_arcs_meet_at_the_one_point_both_reach" {
  let sk = @sketch.Sketch::new()
  let a1 = sk.add_arc(v(0.0, 0.0), v(5.0, 0.0), v(0.0, 5.0))
  let a2 = sk.add_arc(v(6.0, 0.0), v(11.0, 0.0), v(6.0, 5.0))
  ignore(join(sk, a1, a2))
  assert_true(near(places(sk, a1).0, v(3.0, -4.0)))
  assert_true(near(places(sk, a2).0, v(3.0, -4.0)))
  assert_eq(coincidents(sk), 1)
  assert_true(shape(sk, a1).dist(v(3.0, -4.0)) < 1.0e-6)
}

///|
test "extend_two_arcs_take_the_meeting_point_with_the_least_growth" {
  let sk = @sketch.Sketch::new()
  let a1 = sk.add_arc(v(0.0, 0.0), v(4.330127, -2.5), v(4.698463, 1.710101))
  let a2 = sk.add_arc(v(6.0, 0.0), v(1.669873, 2.5), v(1.669873, -2.5))
  let end = places(sk, a1).1
  ignore(join(sk, a1, a2))
  assert_true(places(sk, a1).0.dist(v(3.0, -4.0)) < 1.0e-5)
  assert_true(places(sk, a2).1.dist(v(3.0, -4.0)) < 1.0e-5)
  assert_true(places(sk, a1).1.dist(end) < 1.0e-9)
  assert_eq(coincidents(sk), 1)
}

///|
test "extend_two_arcs_with_two_equal_meeting_points_is_refused" {
  let sk = @sketch.Sketch::new()
  let a1 = sk.add_arc(v(0.0, 0.0), v(4.330127, -2.5), v(4.330127, 2.5))
  let a2 = sk.add_arc(v(6.0, 0.0), v(1.669873, 2.5), v(1.669873, -2.5))
  assert_true(
    why(sk, sk => ignore(@sketchedit.extend_pair(sk, a1, a2))).contains(
      "same growth",
    ),
  )
}

///|
test "extend_a_held_arc_end_adds_a_new_arc_and_the_line_joins_it" {
  let sk = @sketch.Sketch::new()
  let arc = sk.add_arc(v(0.0, 0.0), v(0.0, 5.0), v(-5.0, 0.0))
  ignore(sk.add_line_pts(ends(sk, arc).1, sk.add_point(v(-5.0, -3.0))))
  let l = line(sk, v(-3.0, -1.0), v(-3.0, -2.0))
  let curves = sk.curves.length()
  ignore(join(sk, arc, l, ats=(v(-5.0, 0.0), v(-3.0, -2.0))))
  assert_eq(sk.curves.length(), curves + 1)
  assert_true(places(sk, arc).1.dist(v(-5.0, 0.0)) < 1.0e-9)
  assert_true(near(places(sk, l).1, v(-3.0, -4.0)))
  assert_eq(coincidents(sk), 1)
  assert_true(sk.curves[curves].kind is Arc(..))
  assert_true(shape(sk, curves).dist(v(-3.0, -4.0)) < 1.0e-6)
}

///|
test "extend stops on a spline" {
  // The arch of `analytic_trim_and_break_use_freeform_cutters`: at y = 5 its left leg is where
  // 30 t (1 - t) = 5, and x = 20 t² (3 - 2t).
  let sk = @sketch.Sketch::new()
  let ps = []
  for p in [v(0.0, 0.0), v(0.0, 10.0), v(20.0, 10.0), v(20.0, 0.0)] {
    ps.push(sk.add_point(p))
  }
  ignore(sk.add_curve(@sketch.CurveKind::spline(ps, control=true, degree=3)))
  let l = line(sk, v(-9.0, 5.0), v(-5.0, 5.0))
  ignore(grow(sk, l, v(-5.0, 5.0)))
  let t = (1.0 - (1.0 - 4.0 / 6.0 : Double).sqrt()) / 2.0
  assert_true(near(places(sk, l).1, v(20.0 * t * t * (3.0 - 2.0 * t), 5.0)))
}
