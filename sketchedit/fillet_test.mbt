// Fillets, ported from `crates/engine/src/cmd/sketch_modify_tests.rs` and
// `sketch_corner_tests.rs`.

///|
fn round_all(
  sk : @sketch.Sketch,
  corners : Array[@sketchedit.Corner],
  r : Double,
  far_end~ : Bool = false,
  at? : @values.Vec2,
) -> @sketchedit.Cornered raise {
  let (out, report) = @sketchedit.edit(sk, sk => {
    @sketchedit.fillet(sk, corners, r, far_end~, at?)
  })
  assert_true(report.ok())
  out
}

///|
fn between(sk : @sketch.Sketch, a : Int32, b : Int32) -> @sketchedit.Corner {
  Between(sk.curves[a].id, sk.curves[b].id)
}

///|
fn round_pair(
  sk : @sketch.Sketch,
  a : Int32,
  b : Int32,
  r : Double,
) -> @sketchedit.Cornered raise {
  round_all(sk, [between(sk, a, b)], r)
}

///|
fn refused_round(
  sk : @sketch.Sketch,
  corner : @sketchedit.Corner,
  r : Double,
) -> String raise {
  why(sk, sk => ignore(@sketchedit.fillet(sk, [corner], r)))
}

///|
/// The centre, radius and sweep of a round.
fn round_of(sk : @sketch.Sketch, id : String) -> (@values.Vec2, Double, Double) {
  guard! shape(sk, index(sk, id)) is Round(c~, r~, sweep~, ..)
  (c, r, sweep)
}

///|
/// Give dimensions a new value, as changing their parameter does.
fn drive(
  sk : @sketch.Sketch,
  ids : Array[String],
  value : Double,
) -> Unit raise {
  let before = sk.driving_values()
  for c in sk.constraints {
    if ids.contains(c.id) {
      c.set_value(value)
    }
  }
  assert_true(@sketchedit.resolve(sk, before~).ok())
}

///|
fn drawn(sk : @sketch.Sketch) -> (Int32, Int32) {
  let count = f => sk.curves.filter(c => !c.construction && f(c.kind)).length()
  (count(k => k is Line(..)), count(k => k is Arc(..)))
}

///|
fn lengths(sk : @sketch.Sketch) -> Array[Double] {
  let out = []
  for i, c in sk.curves {
    if !c.construction && c.kind is Line(..) {
      let (a, b) = places(sk, i)
      out.push(a.dist(b))
    }
  }
  out.sort()
  out
}

///|
fn how_many(sk : @sketch.Sketch, f : (@sketch.ConstraintKind) -> Bool) -> Int32 {
  sk.constraints.filter(c => f(c.kind)).length()
}

///|
/// What a round of radius `r` takes off a square corner.
fn cut_off(r : Double) -> Double {
  r * r * (1.0 - PI / 4.0)
}

///|
test "fillet_and_chamfers" {
  let sk = @sketch.Sketch::new()
  let l = rectangle(sk, v(0.0, 0.0), v(40.0, 30.0))
  for i in [2, 3] {
    ignore(hold(sk, Fix(p=ends(sk, l[i]).0)))
  }
  ignore(hold(sk, Fix(p=ends(sk, l[3]).1)))
  let f = round_pair(sk, l[0], l[1], 5.0)
  assert_true(close(areas(sk)[0], 1200.0 - cut_off(5.0)))
  drive(sk, f.dimensions, 8.0)
  assert_true(close(areas(sk)[0], 1200.0 - cut_off(8.0)))
  let mut left = 1200.0 - cut_off(8.0)
  for
    case in (
      [
        (2, 3, 4.0, Equal, 8.0),
        (1, 2, 2.0, Distance(6.0), 6.0),
        (3, 0, 3.0, Angle(45.0), 4.5),
      ] : Array[(Int32, Int32, Double, @sketchedit.Second, Double)]) {
    ignore(cut_all(sk, [between(sk, l[case.0], l[case.1])], case.2, case.3))
    left -= case.4
    assert_true(close(areas(sk)[0], left))
  }
  // The two parallel sides could be joined by a half circle, but their ends are held.
  assert_true(
    refused_round(sk, between(sk, l[0], l[2]), 1.0).contains(
      "is held by other geometry",
    ),
  )
}

///|
test "fillet_and_chamfer_corners: fillets" {
  let sk = @sketch.Sketch::new()
  let l = rectangle(sk, v(0.0, 0.0), v(40.0, 20.0))
  ignore(round_pair(sk, l[0], l[1], 5.0))
  assert_true(close(areas(sk)[0], 800.0 - cut_off(5.0)))
  let f = round_all(sk, [At("l2.end"), At("l3.end"), At("l1.start")], 5.0)
  assert_eq(f.curves.length(), 3)
  assert_true(close(areas(sk)[0], 800.0 - 4.0 * cut_off(5.0)))
  let sk = @sketch.Sketch::new()
  let l = rectangle(sk, v(0.0, 0.0), v(40.0, 20.0))
  assert_true(
    refused_round(sk, between(sk, l[0], l[1]), 30.0).contains("too large"),
  )
  assert_eq(
    refused_round(sk, between(sk, l[0], l[1]), 0.0),
    "radius must be positive",
  )
  // A line meeting an arc, and two arcs.
  let sk = @sketch.Sketch::new()
  let l = line(sk, v(0.0, 20.0), v(0.0, 10.0))
  let a = sk.add_arc(v(0.0, 0.0), v(10.0, 0.0), v(0.0, 10.0), b=ends(sk, l).1)
  let f = round_pair(sk, l, a, 2.0)
  assert_true(close(round_of(sk, f.curves[0]).1, 2.0))
}

///|
test "fillets_of_half_a_side_meet_and_the_side_goes" {
  for size in [(20.0, 10.0), (10.0, 10.0)] {
    let (w, h) = size
    let sk = @sketch.Sketch::new()
    let l = rectangle(sk, v(0.0, 0.0), v(w, h)).map(i => sk.curves[i].id)
    for k in 0..<4 {
      ignore(round_all(sk, [Between(l[k], l[(k + 1) % 4])], 5.0))
    }
    assert_eq(drawn(sk), (if w > h { 2 } else { 0 }, 4))
    let a = areas(sk)
    assert_eq(a.length(), 1)
    assert_true(close(a[0], (w - 10.0) * 10.0 + PI * 25.0))
  }
  let sk = @sketch.Sketch::new()
  ignore(rectangle(sk, v(0.0, 0.0), v(20.0, 10.0)))
  // Also `a_slot_made_by_filleting_names_both_ends_it_uses_up`.
  let ends = sk.constraints.filter(c => c.kind is Vertical(..)).map(c => c.id)
  let corners : Array[@sketchedit.Corner] = [
    At("l1.start"),
    At("l1.end"),
    At("l2.end"),
    At("l3.end"),
  ]
  let f = round_all(sk, corners, 5.0)
  assert_eq(f.curves.length(), 4)
  let a = areas(sk)
  assert_true(a.length() == 1 && close(a[0], 100.0 + PI * 25.0))
  assert_true(how_many(sk, k => k is Equal(..)) >= 3)
  assert_eq(f.used_up, [("l2", None), ("l4", None)])
  assert_eq(f.dropped, ends)
  let sk = @sketch.Sketch::new()
  let l = rectangle(sk, v(0.0, 0.0), v(20.0, 10.0))
  ignore(round_pair(sk, l[0], l[1], 5.0))
  assert_true(
    refused_round(sk, between(sk, l[1], l[2]), 5.1).contains("too large"),
  )
}

///|
test "a_fillet_radius_equal_to_both_sides_of_a_square_corner_leaves_a_quarter_disc" {
  // Also `a_spent_side_leaves_only_construction_copies_that_hold_the_arc_tangent`,
  // `a_fillet_radius_within_rounding_of_a_side_is_still_the_quarter_disc` and
  // `a_fillet_radius_within_the_join_tolerance_of_a_side_spends_it`.
  for
    r in [
      40.0, 39.99999999, 40.000000001, 39.99991, 39.99995, 40.00001, 40.00005, 40.00009,
    ] {
    for
      corner in ([At("l1.end"), Between("l1", "l2")] : Array[@sketchedit.Corner]) {
      let sk = @sketch.Sketch::new()
      ignore(rectangle(sk, v(0.0, 0.0), v(40.0, 40.0)))
      let f = round_all(sk, [corner], r)
      assert_eq(drawn(sk), (2, 1))
      let (_, radius, sweep) = round_of(sk, f.curves[0])
      assert_true((sweep.abs() - PI / 2.0).abs() < 1.0e-5)
      assert_true((radius - r).abs() < 1.0e-6)
      let a = areas(sk)
      assert_eq(a.length(), 1)
      assert_true((a[0] - PI * 400.0).abs() <= PI / 2.0 * 40.0 * 1.0e-4)
      assert_eq((sk.points.length(), sk.curves.length()), (6, 5))
      assert_eq(sk.curves.filter(c => c.construction).length(), 2)
      assert_true(!sk.points.any(p => p.id.has_prefix("corner")))
    }
  }
  let sk = @sketch.Sketch::new()
  ignore(rectangle(sk, v(0.0, 0.0), v(40.0, 40.0)))
  ignore(round_all(sk, [At("l1.end")], 40.0 - 2.0e-4))
  assert_eq(drawn(sk), (4, 1))
  let sk = @sketch.Sketch::new()
  ignore(rectangle(sk, v(0.0, 0.0), v(40.0, 40.0)))
  assert_true(refused_round(sk, At("l1.end"), 40.0002).contains("too large"))
  // `a_fillet_just_past_a_side_names_the_largest_radius`
  assert_eq(
    refused_round(sk, At("l1.end"), 40.001),
    "the radius is too large for that corner (it needs 40.001 mm of each line; the largest radius is 40 mm)",
  )
}

///|
test "a_fillet_radius_equal_to_the_short_side_removes_only_that_side" {
  let sk = @sketch.Sketch::new()
  ignore(rectangle(sk, v(0.0, 0.0), v(40.0, 60.0)))
  ignore(round_all(sk, [At("l1.end")], 40.0))
  assert_eq(drawn(sk), (3, 1))
  let l = lengths(sk)
  assert_true(close(l[0], 20.0) && close(l[1], 40.0) && close(l[2], 60.0))
  let a = areas(sk)
  assert_true(a.length() == 1 && close(a[0], 2400.0 - cut_off(40.0)))
}

///|
test "a_fillet_spending_a_side_of_an_obtuse_corner_keeps_the_profile_closed" {
  // And `…_of_an_acute_corner_…`: half the corner angle, the radius, the direction of side b.
  let h = (3.0 : Double).sqrt() / 2.0
  for case in [(PI / 3.0, 30.0, -0.5, 1.0 / 3.0), (PI / 6.0, 10.0, 0.5, 3.0)] {
    let (half, r, ux, tan2) = case
    // d = r / tan(half), with tan² = 3 at 60° and 1/3 at 30°.
    let d = r * tan2.sqrt()
    let sk = @sketch.Sketch::new()
    let l = chain(
      sk,
      [v(d, 0.0), v(0.0, 0.0), v(50.0 * ux, 50.0 * h)],
      closed=true,
    )
    let before = areas(sk)[0]
    ignore(round_pair(sk, l[0], l[1], r))
    assert_eq(drawn(sk), (2, 1))
    let a = areas(sk)
    let want = before - (r * d - 0.5 * r * r * (PI - 2.0 * half))
    assert_true(a.length() == 1 && (a[0] - want).abs() <= 1.0e-6 * want)
  }
}

///|
/// The original's `outline_with_a_short_wall`: a 5 mm wall at x = 30 between a 30 mm bottom and a
/// step, of area 450.
fn short_wall(sk : @sketch.Sketch) -> Array[String] raise {
  chain(
    sk,
    [
      v(0.0, 0.0),
      v(30.0, 0.0),
      v(30.0, 5.0),
      v(20.0, 5.0),
      v(20.0, 20.0),
      v(0.0, 20.0),
    ],
    closed=true,
  ).map(i => sk.curves[i].id)
}

///|
test "a_fillet_names_the_line_its_radius_uses_up" {
  for case in [(4.9, 6), (5.0, 5)] {
    let (r, lines) = case
    let sk = @sketch.Sketch::new()
    let l = short_wall(sk)
    let f = round_all(sk, [Between(l[0], l[1])], r)
    assert_eq(drawn(sk), (lines, 1))
    let (a, b) = places(sk, index(sk, f.curves[0]))
    assert_true(near(a, v(30.0 - r, 0.0)) && near(b, v(30.0, r)))
    let area = areas(sk)
    assert_true(area.length() == 1 && close(area[0], 450.0 - cut_off(r)))
    let construction = sk.curves.filter(c => c.construction)
    if lines == 6 {
      assert_true(construction.is_empty() && f.used_up.is_empty())
      assert_true(f.warning() is None)
      continue
    }
    guard! construction is [wall]
    let (a, b) = places(sk, index(sk, wall.id))
    assert_true(near(a, v(30.0, 0.0)) && near(b, v(30.0, 5.0)))
    assert_eq(f.used_up, [(l[1], Some(wall.id))])
    assert_true(f.dropped.is_empty())
    assert_true(f.warning().unwrap_or("").contains("whole length of `\{l[1]}`"))
  }
  let sk = @sketch.Sketch::new()
  let l = short_wall(sk)
  assert_true(
    refused_round(sk, Between(l[0], l[1]), 5.1).contains(
      "the largest radius is 5 mm",
    ),
  )
}

///|
test "a_fillet_names_the_constraints_that_go_with_a_line_it_uses_up" {
  let sk = @sketch.Sketch::new()
  let l = short_wall(sk)
  let wall = index(sk, l[1])
  let vertical = hold(sk, Vertical(l=wall))
  let held = hold(sk, PointOnCurve(p=sk.add_point(v(30.0, 2.0)), c=wall))
  let f = round_all(sk, [Between(l[0], l[1])], 5.0)
  assert_eq(f.dropped, [held])
  guard! f.used_up is [(_, Some(copy))]
  let on = sk.constraints.filter(c => c.id == vertical)
  assert_true(on is [c] && c.kind == Vertical(l=index(sk, copy)))
}

///|
test "a_used_up_lines_construction_line_is_one_the_sketch_has" {
  let sk = @sketch.Sketch::new()
  let l = short_wall(sk)
  let f = round_all(sk, [Between(l[0], l[1])], 5.0)
  guard! f.used_up is [(_, Some(first))]
  let sk = @sketch.Sketch::new()
  let l = short_wall(sk)
  let f = round_all(sk, [Between(l[0], l[1]), Between(first, l[2])], 5.0)
  assert_eq(index(sk, first), -1)
  guard! f.used_up is [(line, Some(left))]
  assert_eq(line, l[1])
  assert_true(sk.curves[index(sk, left)].construction)
}

///|
test "fillet_a_corner_a_construction_diagonal_ends_in" {
  let sk = @sketch.Sketch::new()
  let l = chain(
    sk,
    [v(0.0, 0.0), v(50.0, 0.0), v(50.0, 30.0), v(0.0, 30.0)],
    closed=true,
  )
  let d = sk.add_line_pts(ends(sk, l[2]).1, ends(sk, l[0]).1)
  sk.curves[d].construction = true
  let f = round_all(sk, [At("l1.end")], 2.0)
  let (c, r, _) = round_of(sk, f.curves[0])
  assert_true(close(r, 2.0) && near(c, v(48.0, 2.0)))
  let (a, b) = places(sk, d)
  assert_true(near(a, v(0.0, 30.0)) && near(b, v(50.0, 0.0)))
  // Three drawn lines at a corner stay ambiguous.
  let sk = @sketch.Sketch::new()
  let l = chain(sk, [v(0.0, 0.0), v(50.0, 0.0), v(50.0, 30.0)])
  ignore(sk.add_line_pts(ends(sk, l[0]).1, sk.add_point(v(80.0, 20.0))))
  assert_eq(
    refused_round(sk, At("l1.end"), 2.0),
    "the corner must join exactly two lines (or give the two lines as `a` and `b`)",
  )
  // `a_fillet_refusal_names_the_construction_lines_it_left_out`
  let sk = @sketch.Sketch::new()
  let a = line(sk, v(0.0, 0.0), v(50.0, 0.0))
  for to in [v(50.0, 30.0), v(80.0, 30.0)] {
    let c = sk.add_line_pts(ends(sk, a).1, sk.add_point(to))
    sk.curves[c].construction = true
  }
  assert_true(
    refused_round(sk, At("l1.end"), 3.0).contains(
      "exactly two lines (or give the two lines as `a` and `b`); construction `l2`, `l3` not counted",
    ),
  )
}

///|
test "fillet_circle_and_radial_line" {
  let sk = @sketch.Sketch::new()
  let circle = sk.add_circle(v(0.0, 0.0), 10.0)
  let l = line(sk, v(5.0, 0.0), v(20.0, 0.0))
  let f = round_pair(sk, circle, l, 2.0)
  let x = (140.0 : Double).sqrt()
  let (c, r, _) = round_of(sk, f.curves[0])
  assert_true(near(c, v(x, 2.0)) && close(r, 2.0))
  let on_circle = v(x * 10.0 / 12.0, 20.0 / 12.0)
  let on_line = v(x, 0.0)
  let arc = index(sk, f.curves[0])
  for
    case in [
      (circle, on_circle),
      (l, on_line),
      (arc, on_circle),
      (arc, on_line),
    ] {
    let (a, b) = places(sk, case.0)
    assert_true(near(a, case.1) || near(b, case.1))
  }
  // `fillet_circle_and_non_meeting_line_is_refused`, `…_tangent_line_…`, `…_and_arc_…`
  let sk = @sketch.Sketch::new()
  let circle = sk.add_circle(v(0.0, 0.0), 10.0)
  let clear = line(sk, v(15.0, 0.0), v(20.0, 0.0))
  let touching = line(sk, v(-20.0, 10.0), v(20.0, 10.0))
  let arc = sk.add_arc(v(10.0, 0.0), v(15.0, 0.0), v(5.0, 0.0))
  for
    case in [
      (clear, "do not meet"),
      (touching, "line is tangent"),
      (arc, "a circle and an arc"),
    ] {
    for corner in [between(sk, circle, case.0), between(sk, case.0, circle)] {
      assert_true(refused_round(sk, corner, 2.0).contains(case.1))
    }
  }
}

///|
test "fillet_circle_and_radial_line_keeps_picked_side" {
  let x = (140.0 : Double).sqrt()
  // asin(1/6), as the angle whose tangent is 1/√35.
  let alpha = @geom.Vec2Geom::angle(v((35.0 : Double).sqrt(), 1.0))
  let apart = (a : Double) => {
    let r = (a % (2.0 * PI)).abs()
    r.min(2.0 * PI - r)
  }
  for sign in [1.0, -1.0] {
    for reverse in [false, true] {
      for case in [(false, 5.0), (true, 10.0)] {
        let sk = @sketch.Sketch::new()
        let circle = sk.add_circle(v(0.0, 0.0), 10.0)
        let l = line(sk, v(case.1, 0.0), v(20.0, 0.0))
        let corner = if reverse {
          between(sk, l, circle)
        } else {
          between(sk, circle, l)
        }
        let f = round_all(
          sk,
          [corner],
          2.0,
          far_end=case.0,
          at=v(0.0, sign * 10.0),
        )
        let (c, _, turn) = round_of(sk, f.curves[0])
        assert_true(near(c, v(x, sign * 2.0)))
        guard! shape(sk, circle) is Round(start~, sweep~, ..)
        let from = if sign > 0.0 { alpha } else { 0.0 }
        assert_true(apart(start - from) < 1.0e-6)
        assert_true(close(sweep, 2.0 * PI - alpha))
        assert_true(close(turn, PI / 2.0 - alpha))
      }
    }
  }
}

///|
/// A line to (40, 0) and an R10 arc about (50, 0) from (60, 0) to there, their ends held together.
fn line_and_arc(sk : @sketch.Sketch) -> (Int32, Int32) raise {
  let l = line(sk, v(0.0, 0.0), v(40.0, 0.0))
  let a = sk.add_arc(v(50.0, 0.0), v(60.0, 0.0), v(40.0, 0.0))
  ignore(hold(sk, Coincident(p=ends(sk, a).1, q=ends(sk, l).1)))
  (l, a)
}

///|
test "fillet_a_line_and_an_arc_drawn_to_meet_at_a_point" {
  let want = v(50.0 - (160.0 : Double).sqrt(), 3.0)
  for
    corner in (
      [At("l1.end"), Between("l1", "a1"), Between("a1", "l1")] :
      Array[@sketchedit.Corner]) {
    let sk = @sketch.Sketch::new()
    let (l, a) = line_and_arc(sk)
    let f = round_all(sk, [corner], 3.0)
    let (c, r, _) = round_of(sk, f.curves[0])
    assert_true(close(r, 3.0) && near(c, want))
    assert_true(near(places(sk, l).1, v(want.x, 0.0)))
    let on_arc = v(50.0, 0.0) + (want - v(50.0, 0.0)).scale(10.0 / 13.0)
    assert_true(near(places(sk, a).1, on_arc))
    assert_eq(how_many(sk, k => k is Coincident(..)), 0)
  }
  // `fillet_coincident_line_and_arc_selection_order`: the sharp corner is held where it is.
  for on_line in [true, false] {
    for
      corner in (
        [Between("l1", "a1"), Between("a1", "l1")] : Array[@sketchedit.Corner]) {
      let sk = @sketch.Sketch::new()
      let (l, a) = line_and_arc(sk)
      ignore(hold(sk, Fix(p=ends(sk, if on_line { l } else { a }).1)))
      let f = round_all(sk, [corner], 3.0)
      let (c, r, _) = round_of(sk, f.curves[0])
      assert_true(close(r, 3.0) && near(c, want))
      let mut fixed = -1
      for c in sk.constraints {
        if c.kind is Fix(p~) {
          fixed = p
        }
      }
      assert_true(near(at(sk, fixed), v(40.0, 0.0)))
    }
  }
}

///|
test "fillet_a_coincident_corner_that_a_dimension_measures_to" {
  for
    corner in ([At("l1.end"), Between("l1", "l2")] : Array[@sketchedit.Corner]) {
    let sk = @sketch.Sketch::new()
    let a = line(sk, v(0.0, 0.0), v(40.0, 0.0))
    let b = line(sk, v(40.0, 0.0), v(100.0, -30.0))
    ignore(hold(sk, Coincident(p=ends(sk, a).0, q=0)))
    ignore(hold(sk, Coincident(p=ends(sk, b).0, q=ends(sk, a).1)))
    ignore(hold(sk, DistanceX(p=0, q=ends(sk, b).0, value=40.0)))
    let f = round_all(sk, [corner], 5.0)
    let (c, r, _) = round_of(sk, f.curves[0])
    let along = v(60.0, -30.0).scale(1.0 / v(60.0, -30.0).len())
    assert_true(close(r, 5.0) && close(c.y, -5.0))
    assert_true(close((c - v(40.0, 0.0)).cross(along).abs(), 5.0))
    let mut measured = false
    for c in sk.constraints {
      if c.kind is DistanceX(q~, ..) {
        measured = near(at(sk, q), v(40.0, 0.0))
      }
    }
    assert_true(measured)
  }
}

///|
test "fully_defined_rectangles_keep_their_size_when_all_corners_are_filleted" {
  for center in [false, true] {
    for square in [false, true] {
      let sk = @sketch.Sketch::new()
      let height = if square { 40.0 } else { 20.0 }
      let l = if center {
        let (l, _, c) = center_rectangle(sk, v(0.0, 0.0), v(20.0, height / 2.0))
        ignore(hold(sk, Coincident(p=c, q=0)))
        l
      } else {
        let l = rectangle(sk, v(0.0, 0.0), v(40.0, height))
        ignore(hold(sk, Coincident(p=ends(sk, l[0]).0, q=0)))
        l
      }
      let width = hold(sk, Length(l=l[0], value=40.0))
      ignore(
        hold(
          sk,
          if square {
            Equal(a=l[0], b=l[1])
          } else {
            Length(l=l[1], value=height)
          },
        ),
      )
      assert_eq(dof(sk), 0)
      let corners = l.map(i => sk.points[ends(sk, i).0].id)
      for i, corner in corners {
        ignore(round_all(sk, [At(corner)], 3.0))
        assert_eq(dof(sk), 0)
        let want = 40.0 * height - (i + 1).to_double() * cut_off(3.0)
        assert_true((areas(sk)[0] - want).abs() < 1.0e-5)
      }
      drive(sk, [width], 50.0)
      let want = 50.0 * (if square { 50.0 } else { height }) -
        4.0 * cut_off(3.0)
      assert_true((areas(sk)[0] - want).abs() < 1.0e-5)
    }
  }
}

///|
test "filleting_a_side_keeps_its_original_midpoint" {
  let sk = @sketch.Sketch::new()
  let l = rectangle(sk, v(-20.0, 0.0), v(20.0, 30.0))
  ignore(hold(sk, Midpoint(p=0, l=l[0])))
  ignore(hold(sk, Length(l=l[0], value=40.0)))
  ignore(hold(sk, Length(l=l[1], value=30.0)))
  for corner in ["p1", "p2"] {
    ignore(round_all(sk, [At(corner)], 3.0))
    assert_eq(dof(sk), 0)
    let (top, _) = places(sk, l[2])
    assert_true(close(top.x, 20.0) && close(top.y, 30.0))
  }
}

///|
test "a_fillet_keeps_the_dimensions_of_its_corner_on_a_virtual_sharp" {
  let sk = @sketch.Sketch::new()
  let ls = chain(sk, [v(0.0, 0.0), v(0.0, 100.0), v(-80.0, 100.0)])
  ignore(hold(sk, Coincident(p=ends(sk, ls[0]).0, q=0)))
  ignore(hold(sk, Vertical(l=ls[0])))
  ignore(hold(sk, Horizontal(l=ls[1])))
  let height = hold(sk, DistanceY(p=0, q=ends(sk, ls[0]).1, value=100.0))
  let len = hold(sk, Length(l=ls[1], value=80.0))
  let f = round_all(sk, [At("l1.end")], 20.0)
  guard! f.virtual_corners is [corner]
  assert_true(f.moved.contains(height) && f.moved.contains(len))
  assert_true(near(named(sk, corner), v(0.0, 100.0)))
  assert_true(near(places(sk, ls[1]).1, v(-80.0, 100.0)))
  drive(sk, [len], 90.0)
  drive(sk, [height], 120.0)
  assert_true(near(places(sk, ls[1]).1, v(-90.0, 120.0)))
  // Nothing measuring to the corner: no virtual corner, and two points more.
  let sk = @sketch.Sketch::new()
  ignore(chain(sk, [v(10.0, 10.0), v(10.0, 100.0), v(-80.0, 100.0)]))
  let n = sk.points.length()
  assert_true(round_all(sk, [At("l1.end")], 20.0).virtual_corners is [])
  assert_eq(sk.points.length(), n + 2)
}

///|
test "a_fillet_of_a_nearly_straight_or_folded_corner_with_dimensions_does_not_panic" {
  for
    case in [
      (100.0, 0.05),
      (100.0, -0.05),
      (100.0, 1.0e-9),
      (-100.0, 0.05),
      (-100.0, 1.0e-9),
    ] {
    let sk = @sketch.Sketch::new()
    let l = chain(sk, [v(0.0, 0.0), v(100.0, 0.0), v(100.0 + case.0, case.1)])
    ignore(hold(sk, Length(l=l[0], value=100.0)))
    for r in [0.01, 1.0, 50.0] {
      ignore(
        @sketchedit.edit(sk, sk => @sketchedit.fillet(sk, [At("l1.end")], r)),
      ) catch {
        _ => ()
      }
      ignore(
        @sketchedit.edit(sk, sk => @sketchedit.chamfer(sk, [At("l1.end")], r)),
      ) catch {
        _ => ()
      }
    }
    assert_true(
      sk.points.all(p => p.pos.x.abs() < 1.0e9 && p.pos.y.abs() < 1.0e9),
    )
  }
}

///|
test "a_fillet_or_chamfer_brings_two_separate_lines_to_where_they_meet" {
  for
    case in [
      ([v(0.0, 0.0), v(10.0, 0.0)], [v(20.0, 5.0), v(20.0, 20.0)]),
      ([v(0.0, 0.0), v(24.0, 0.0)], [v(20.0, -4.0), v(20.0, 20.0)]),
    ] {
    let sk = @sketch.Sketch::new()
    let a = line(sk, case.0[0], case.0[1])
    let b = line(sk, case.1[0], case.1[1])
    let f = round_pair(sk, a, b, 3.0)
    assert_true(near(round_of(sk, f.curves[0]).0, v(17.0, 3.0)))
    let ((a0, a1), (b0, b1)) = (places(sk, a), places(sk, b))
    assert_true(near(a0, v(0.0, 0.0)) && near(a1, v(17.0, 0.0)))
    assert_true(near(b0, v(20.0, 3.0)) && near(b1, v(20.0, 20.0)))
    assert_eq(sk.curves.length(), 3)
    for gone in [v(24.0, 0.0), v(20.0, -4.0), v(20.0, 0.0)] {
      assert_eq(count_at(sk, gone), 0)
    }
  }
  let sk = @sketch.Sketch::new()
  let a = line(sk, v(0.0, 20.0), v(10.0, 20.0))
  let b = line(sk, v(20.0, 25.0), v(20.0, 40.0))
  ignore(sk.add_line_pts(ends(sk, a).1, sk.add_point(v(10.0, 30.0))))
  let c = line(sk, v(0.0, 50.0), v(10.0, 50.0))
  let d = line(sk, v(20.0, 55.0), v(20.0, 70.0))
  ignore(hold(sk, Length(l=c, value=10.0)))
  assert_true(
    refused_round(sk, between(sk, a, b), 2.0).contains("held by other geometry"),
  )
  assert_true(
    refused_round(sk, between(sk, c, d), 2.0).contains("length is held"),
  )
}

///|
test "fillet_of_lines_that_already_meet_needs_no_end_to_move" {
  for how in ["fixed", "length", "both"] {
    let sk = @sketch.Sketch::new()
    let a = line(sk, v(0.0, 0.0), v(40.0, 0.0))
    let b = line(sk, v(40.0, 0.0), v(40.0, 50.0))
    if how != "length" {
      ignore(hold(sk, Fix(p=ends(sk, a).1)))
    }
    if how != "fixed" {
      ignore(hold(sk, Length(l=a, value=40.0)))
      ignore(hold(sk, Length(l=b, value=50.0)))
    }
    let f = round_pair(sk, a, b, 5.0)
    assert_eq(
      how_many(sk, k => k is (Length(..) | Distance(..))),
      if how == "fixed" {
        0
      } else {
        2
      },
    )
    assert_eq(
      how_many(sk, k => k is Fix(..)),
      if how == "length" {
        0
      } else {
        1
      },
    )
    let (p, q) = places(sk, index(sk, f.curves[0]))
    assert_true(near(p, v(35.0, 0.0)) && near(q, v(40.0, 5.0)))
  }
}

///|
test "fillet_meeting_at_the_origin_keeps_the_origin_shared" {
  let sk = @sketch.Sketch::new()
  let a = line(sk, v(20.0, 0.0), v(5.0, 0.0))
  let b = sk.add_line_pts(0, sk.add_point(v(0.0, 30.0)))
  let c = sk.add_line_pts(0, sk.add_point(v(-20.0, -20.0)))
  ignore(round_pair(sk, a, b, 2.0))
  assert_eq(ends(sk, c).0, 0)
  assert_eq(count_at(sk, v(0.0, 0.0)), 1)
}

///|
test "a_fillet_rounds_a_corner_standing_a_hair_off_an_edge_that_runs_past_it" {
  let off = 5.0e-6
  for broken in [false, true] {
    let sk = @sketch.Sketch::new()
    let (square, _, _) = center_rectangle(sk, v(0.0, 0.0), v(17.0, 17.0))
    let plate = rectangle(sk, v(-45.0, -21.0), v(35.0, -17.0 - off))
    let (left, top) = (square[3], plate[2])
    if broken {
      ignore(split_at(sk, top, [v(-17.0, -17.0 - off)]))
    }
    let f = round_pair(sk, top, left, 2.0)
    let (c, r, _) = round_of(sk, f.curves[0])
    assert_true(close(r, 2.0) && c.dist(v(-15.0, -15.0)) < 1.0e-4)
    let mut reaches = false
    for i, curve in sk.curves {
      if curve.kind is Line(..) {
        let (a, b) = places(sk, i)
        let there = (p : @values.Vec2) => {
          a.dist(p) < 1.0e-4 || b.dist(p) < 1.0e-4
        }
        if there(v(-45.0, -17.0)) && there(v(-17.0, -17.0)) {
          reaches = true
        }
      }
    }
    assert_true(reaches)
  }
  let sk = @sketch.Sketch::new()
  let bar = sk.add_line_pts(0, sk.add_point(v(10.0, 0.0)))
  let stem = line(sk, v(5.0e-6, 0.0), v(5.0e-6, 10.0))
  ignore(round_all(sk, [between(sk, bar, stem)], 0.1, far_end=true))
}

///|
test "a_fillet_of_two_parallel_lines_is_a_half_circle" {
  for case in [(false, 5.0, -1.0), (true, 20.0, 1.0)] {
    let (far_end, cx, bulge) = case
    let sk = @sketch.Sketch::new()
    let a = line(sk, v(0.0, 0.0), v(25.0, 0.0))
    let b = line(sk, v(5.0, 10.0), v(20.0, 10.0))
    let f = round_all(sk, [between(sk, a, b)], 2.0, far_end~)
    assert_eq(sk.curves.length(), 3)
    let arc = index(sk, f.curves[0])
    guard! shape(sk, arc) is Round(c~, r~, sweep~, ..)
    assert_true(near(c, v(cx, 5.0)) && close(r, 5.0) && close(sweep, PI))
    assert_true(shape(sk, arc).dist(v(cx + 5.0 * bulge, 5.0)) < 1.0e-6)
    let ((a0, a1), (b0, b1)) = (places(sk, a), places(sk, b))
    assert_true(near(b0, v(5.0, 10.0)) && near(b1, v(20.0, 10.0)))
    if far_end {
      assert_true(near(a0, v(0.0, 0.0)) && near(a1, v(20.0, 0.0)))
    } else {
      assert_true(near(a0, v(5.0, 0.0)) && near(a1, v(25.0, 0.0)))
    }
    assert_eq(how_many(sk, k => k is Tangent(..)), 2)
  }
  let sk = @sketch.Sketch::new()
  let a = line(sk, v(0.0, 0.0), v(10.0, 0.0))
  let on = line(sk, v(20.0, 0.0), v(30.0, 0.0))
  let apart = line(sk, v(20.0, 10.0), v(30.0, 10.0))
  assert_true(refused_round(sk, between(sk, a, on), 2.0).contains("parallel"))
  assert_true(
    refused_round(sk, between(sk, a, apart), 2.0).contains("do not overlap"),
  )
}

///|
test "a_fillet_that_would_use_up_an_arc_is_refused" {
  let sk = @sketch.Sketch::new()
  let a = sk.add_arc(v(15.0, 5.0), v(10.0, 5.0), v(15.0, 0.0))
  let l = sk.add_line_pts(ends(sk, a).1, sk.add_point(v(-35.0, 0.0)))
  assert_eq(
    refused_round(sk, between(sk, a, l), 5.0),
    "that radius does not fit the corner",
  )
  // `a_fillet_where_a_line_runs_on_smoothly_from_an_arc_is_refused`
  let sk = @sketch.Sketch::new()
  let a = sk.add_arc(v(0.0, 0.0), v(1.0, 0.0), v(0.0, 1.0))
  let l = sk.add_line_pts(ends(sk, a).1, sk.add_point(v(-10.0, 1.000001)))
  let e = refused_round(sk, between(sk, a, l), 5.0)
  assert_true(e.contains("smoothly") || e.contains("does not fit"))
}

///|
test "a_fillet_of_two_crossing_circles_rounds_both_crossings" {
  let sk = @sketch.Sketch::new()
  let a = sk.add_circle(v(0.0, 0.0), 30.0)
  let b = sk.add_circle(v(40.0, 0.0), 30.0)
  let before = dof(sk)
  let f = round_pair(sk, a, b, 10.0)
  assert_eq(dof(sk), before)
  assert_eq(sk.curves.length(), 4)
  let h = (1200.0 : Double).sqrt()
  let (c0, r0, _) = round_of(sk, f.curves[0])
  let (c1, r1, _) = round_of(sk, f.curves[1])
  assert_true(close(r0, 10.0) && close(r1, 10.0))
  assert_true(close(c0.x, 20.0) && close(c1.x, 20.0))
  assert_true(close(c0.y.abs(), h) && close(c0.y, -c1.y))
  // Both discs, less their lens, and the two webs the rounds fill. acos(2/3) is the angle whose
  // tangent is √5/2.
  let acos = @geom.Vec2Geom::angle(v(2.0, (5.0 : Double).sqrt()))
  let lens = 2.0 * 900.0 * acos - 20.0 * (2000.0 : Double).sqrt()
  let web = 0.5 * 40.0 * h - (900.0 * PI / 3.0 - lens / 2.0) - 100.0 * PI / 6.0
  let want = 2.0 * PI * 900.0 - lens + 2.0 * web
  let got = areas(sk).fold(init=0.0, (s, a) => s + a)
  assert_true((got - want).abs() < 1.0e-6 * want)
  for
    case in [
      (v(40.0, 0.0), 10.0, 10.0, "the circles don't cross"),
      (v(5.0, 0.0), 30.0, 10.0, "the circles don't cross"),
      (v(20.0, 0.0), 10.0, 10.0, "the circles only touch"),
    ] {
    let sk = @sketch.Sketch::new()
    let a = sk.add_circle(v(0.0, 0.0), case.1)
    let b = sk.add_circle(case.0, case.2)
    assert_true(refused_round(sk, between(sk, a, b), 5.0).contains(case.3))
  }
  let sk = @sketch.Sketch::new()
  let a = sk.add_circle(v(0.0, 0.0), 30.0)
  let b = sk.add_circle(v(40.0, 0.0), 30.0)
  ignore(line(sk, v(25.0, -40.0), v(25.0, 40.0)))
  assert_true(
    refused_round(sk, between(sk, a, b), 5.0).contains(
      "another curve crosses the piece of",
    ),
  )
  // `a_fillet_of_a_circle_mostly_inside_another_notches_the_large_one`: 27² - x² = 13² - (x - 25)²
  // gives x = 23.7.
  let sk = @sketch.Sketch::new()
  let a = sk.add_circle(v(0.0, 0.0), 30.0)
  let b = sk.add_circle(v(25.0, 0.0), 10.0)
  let f = round_pair(sk, a, b, 3.0)
  let h = (27.0 * 27.0 - 23.7 * 23.7 : Double).sqrt()
  for id in f.curves {
    let (c, _, _) = round_of(sk, id)
    assert_true(close(c.x, 23.7) && close(c.y.abs(), h))
  }
  let sk = @sketch.Sketch::new()
  let a = sk.add_circle(v(0.0, 0.0), 30.0)
  let b = sk.add_circle(v(25.0, 0.0), 10.0)
  assert_eq(
    refused_round(sk, between(sk, a, b), 50.0),
    "that radius does not fit the corner",
  )
}

///|
test "fillet_rounds_arcs_and_lines_meeting_at_a_t_junction_or_crossing" {
  // 1. A rounded plate with a large arc ending partway along one of its rounds.
  let build = () => {
    let sk = @sketch.Sketch::new()
    ignore(rectangle(sk, v(-78.5, -67.5), v(78.5, 67.5)))
    let br = round_all(sk, [Between("l1", "l2")], 10.0).curves[0]
    ignore(round_all(sk, [Between("l2", "l3")], 10.0))
    let r = v(76.29814021182153, -63.76011255783569).dist(v(188.9, 0.0))
    let big = sk.add_circle(v(188.9, 0.0), r)
    ignore(trim(sk, big, v(188.9 + r, 0.0)))
    let big = "c1"
    let (p, q) = ends(sk, index(sk, big))
    let low = if at(sk, p).y < 0.0 { p } else { q }
    (sk, big, br, sk.points[low].id)
  }
  for
    case in [
      (0, v(73.8384, -63.4583)),
      (1, v(73.8384, -63.4583)),
      (2, v(76.2463, -59.4986)),
    ] {
    let (sk, big, br, low) = build()
    let corner : @sketchedit.Corner = if case.0 == 1 {
      At(low)
    } else {
      Between(big, br)
    }
    let f = round_all(sk, [corner], 2.0, far_end=case.0 == 2)
    let (c, r, _) = round_of(sk, f.curves[0])
    assert_true(close(r, 2.0) && c.dist(case.1) < 1.0e-3)
  }
  // 2. A free overhang goes.
  let sk = @sketch.Sketch::new()
  let bar = sk.add_arc(v(0.0, 0.0), v(10.0, 0.0), v(-10.0, 0.0))
  let stem = line(sk, v(0.0, 10.0), v(0.0, 25.0))
  let f = round_pair(sk, stem, bar, 2.0)
  assert_eq(sk.curves.length(), 3)
  assert_true(close(round_of(sk, f.curves[0]).1, 2.0))
  // 3. Crossing line and arc, crossing arcs.
  let sk = @sketch.Sketch::new()
  let arc = quarter(sk)
  let l = line(sk, v(-5.0, 6.0), v(15.0, 6.0))
  let f = round_pair(sk, l, arc, 1.5)
  assert_eq(sk.curves.length(), 3)
  assert_true(close(round_of(sk, f.curves[0]).1, 1.5))
  let sk = @sketch.Sketch::new()
  let a = quarter(sk)
  let b = sk.add_arc(v(12.0, 0.0), v(12.0, 10.0), v(2.0, 0.0))
  let f = round_pair(sk, a, b, 2.0)
  assert_eq(sk.curves.length(), 3)
  assert_true(close(round_of(sk, f.curves[0]).1, 2.0))
  // 4. A stem on a rectangle's side: the longer part of the side makes the corner.
  let sk = @sketch.Sketch::new()
  let l = rectangle(sk, v(0.0, 0.0), v(40.0, 20.0))
  let stem = line(sk, v(25.0, 0.0), v(25.0, 15.0))
  let f = round_pair(sk, stem, l[0], 3.0)
  let (c, r, _) = round_of(sk, f.curves[0])
  assert_true(close(r, 3.0) && near(c, v(22.0, 3.0)))
  // 4b. Midpoint and Equal stay on a construction line along the whole side.
  let sk = @sketch.Sketch::new()
  let l = rectangle(sk, v(-20.0, 0.0), v(20.0, 30.0))
  ignore(hold(sk, Midpoint(p=0, l=l[0])))
  ignore(hold(sk, Equal(a=l[0], b=l[2])))
  let stem = line(sk, v(5.0, 0.0), v(5.0, 15.0))
  ignore(round_pair(sk, stem, l[0], 2.0))
  let mut whole = -1
  for c in sk.constraints {
    if c.kind is Midpoint(p=0, l~) {
      whole = l
    }
  }
  assert_true(sk.curves[whole].construction)
  let (a, b) = places(sk, whole)
  assert_true(close(a.dist(b), 40.0))
  assert_true(
    sk.constraints.any(c => {
      c.kind is Equal(a~, b~) && (a == whole || b == whole)
    }),
  )
  // 5. Arcs that neither touch nor cross.
  let sk = @sketch.Sketch::new()
  let a = quarter(sk)
  let b = sk.add_arc(v(50.0, 0.0), v(60.0, 0.0), v(50.0, 10.0))
  assert_eq(
    refused_round(sk, between(sk, a, b), 2.0),
    "the curves must share a corner point",
  )
}

///|
/// A 40 × 20 rectangle about the y axis, its two lower corners held symmetric about it. (The
/// original's symmetry line is the sketch's own y axis; here it is a construction line on it.)
fn symmetric_plate(sk : @sketch.Sketch) -> Array[Int32] raise {
  let l = chain(
    sk,
    [v(-20.0, 0.0), v(20.0, 0.0), v(20.0, 20.0), v(-20.0, 20.0)],
    closed=true,
  )
  let y = sk.add_line_pts(0, sk.add_point(v(0.0, 50.0), id="y"))
  sk.curves[y].construction = true
  ignore(hold(sk, Vertical(l=y)))
  let (a, b) = ends(sk, l[0])
  ignore(hold(sk, Symmetric(p=a, q=b, l=y)))
  l
}

///|
test "a_fillet_reaches_the_corner_symmetric_to_the_one_it_rounds" {
  let sk = @sketch.Sketch::new()
  let l = symmetric_plate(sk)
  let f = round_all(sk, [At("l1.start")], 5.0)
  assert_eq(f.curves.length(), 2)
  assert_eq(f.virtual_corners.length(), 2)
  let (p, q) = (
    named(sk, f.virtual_corners[0]),
    named(sk, f.virtual_corners[1]),
  )
  assert_true(near(p, v(-20.0, 0.0)) && near(q, v(20.0, 0.0)))
  assert_eq(how_many(sk, k => k is Equal(..)), 1)
  let (a, b) = places(sk, l[0])
  assert_true(near(a, v(-15.0, 0.0)) && near(b, v(15.0, 0.0)))
  assert_true(near(places(sk, l[1]).0, v(20.0, 5.0)))
  assert_true(near(places(sk, l[3]).1, v(-20.0, 5.0)))
  let area = areas(sk)
  assert_true(area.length() == 1 && close(area[0], 800.0 - 2.0 * cut_off(5.0)))
}
