// Ported from the test modules `turned_to_axis_tests` and `intersection_snap_tests` of
// `crates/sketch/src/shape.rs`.

///|
/// A vertical, a steep and a reversed segment turned to horizontal, and the mirror cases
/// turned to vertical: the length and the way along the axis stay, about the middle, or about
/// the end that may not move.
test "a_segment_turns_to_the_axis_keeping_its_length" {
  for
    one in [
      (v(10.0, 10.0), v(10.0, 40.0), true),
      (v(10.0, 10.0), v(13.0, 40.0), true),
      (v(13.0, 40.0), v(10.0, 10.0), true),
      (v(10.0, 10.0), v(40.0, 10.0), false),
      (v(10.0, 10.0), v(40.0, 13.0), false),
    ] {
    let (a, b, horizontal) = one
    let length = dist(a, b)
    for moves in [(true, true), (false, true), (true, false)] {
      let (a_moves, b_moves) = moves
      guard! @regions.turned_to_axis(a, b, horizontal~, a_moves~, b_moves~)
        is Some((na, nb))
      let d = nb - na
      assert_near(dist(na, nb), length, 1.0e-9)
      let (across, along, was) = if horizontal {
        (d.y, d.x, (b - a).x)
      } else {
        (d.x, d.y, (b - a).y)
      }
      // `was` is never -0.0 here, whose sign the original would take as negative.
      let sign = if was < 0.0 { -1.0 } else { 1.0 }
      assert_true(across.abs() < 1.0e-12 && along * sign > 0.0)
      if !a_moves {
        assert_eq(na, a)
      } else if !b_moves {
        assert_eq(nb, b)
      } else {
        assert_true(dist((na + nb).scale(0.5), (a + b).scale(0.5)) < 1.0e-9)
      }
    }
  }
  let turned = (a, b, moves) => {
    @regions.turned_to_axis(a, b, horizontal=true, a_moves=moves, b_moves=moves)
  }
  assert_true(turned(v(0.0, 0.0), v(0.0, 5.0), false) is None)
  assert_true(turned(v(1.0, 1.0), v(1.0, 1.0), true) is None)
  assert_true(turned(v(@double.not_a_number, 0.0), v(0.0, 5.0), true) is None)
}

///|
test "nearest_curve_intersection_finds_crossing_lines" {
  let sk = @sketch.Sketch::new()
  let a = sk.add_line(v(0.0, 0.0), v(20.0, 20.0))
  let b = sk.add_line(v(0.0, 20.0), v(20.0, 0.0))
  guard! @regions.nearest_curve_intersection(sk, v(10.2, 9.8), 1.0)
    is Some((p, i, j))
  assert_true(dist(p, v(10.0, 10.0)) < 1.0e-9)
  assert_true((i, j) == (a, b) || (i, j) == (b, a))
}

///|
test "infinite_line_crossing_snaps_beyond_both_defining_segments" {
  for reverse in [false, true] {
    let sk = @sketch.Sketch::new()
    let lines = [(v(20.0, 40.0), v(20.0, 50.0)), (v(40.0, 15.0), v(50.0, 15.0))]
    for line in (if reverse { lines.rev() } else { lines }) {
      let i = sk.add_line(line.0, line.1)
      sk.curves[i].construction = true
    }
    let near = v(20.4, 15.4)
    // Finite construction segments do not cross.
    assert_true(@regions.nearest_curve_intersection(sk, near, 1.0) is None)
    for curve in sk.curves {
      curve.infinite = true
    }
    guard! @regions.nearest_curve_intersection(sk, near, 1.0)
      is Some((at, a, b))
    assert_true(dist(at, v(20.0, 15.0)) < 1.0e-9)
    assert_true(a != b)
  }
}

///|
test "a_segment_starting_on_a_construction_line_snaps_square_to_it" {
  let sk = @sketch.Sketch::new()
  let i = sk.add_line(v(0.0, 0.0), v(20.0, 10.0))
  sk.curves[i].construction = true
  let on = v(10.0, 5.0)
  let square = v(-1.0, 2.0)
  guard! @regions.infer_line_direction(
      sk,
      on,
      on + square.scale(4.0) + v(0.1, 0.0),
      0.5,
    )
    is Some(found)
  assert_eq(found.kind, Perpendicular)
  let d = found.at - on
  assert_true((d.x * 2.0 + d.y * 1.0).abs() < 1.0e-9)
  // Not parallel to it, and nothing from a start off the line or past the segment's end.
  assert_true(
    @regions.infer_line_direction(sk, on, on + v(8.0, 4.1), 0.5) is None,
  )
  let square_from = (p : @values.Vec2) => {
    @regions.infer_line_direction(sk, p, p + square.scale(4.0), 0.5)
  }
  for off in [v(10.0, 7.0), v(30.0, 15.0)] {
    assert_true(square_from(off) is None)
  }
  // An infinite line has no end.
  sk.curves[i].infinite = true
  assert_true(square_from(v(30.0, 15.0)) is Some(_))
}

///|
test "infinite_line_crossing_keeps_the_other_curves_bounds" {
  let sk = @sketch.Sketch::new()
  let line = sk.add_line(v(-6.0, 30.0), v(-6.0, 40.0))
  sk.curves[line].infinite = true
  sk.curves[line].construction = true
  ignore(sk.add_arc(v(0.0, 0.0), v(10.0, 0.0), v(0.0, 10.0)))
  // The missing part of the arc is not a crossing.
  assert_true(
    @regions.nearest_curve_intersection(sk, v(-6.0, 8.0), 1.0) is None,
  )
  let (a, b) = ends_of(sk, line)
  sk.points[a].pos = v(6.0, sk.points[a].pos.y)
  sk.points[b].pos = v(6.0, sk.points[b].pos.y)
  guard! @regions.nearest_curve_intersection(sk, v(6.2, 8.2), 1.0)
    is Some((at, _, _))
  assert_true(dist(at, v(6.0, 8.0)) < 1.0e-9)
  let sk = @sketch.Sketch::new()
  let vertical = sk.add_line(v(20.0, 40.0), v(20.0, 50.0))
  sk.curves[vertical].infinite = true
  sk.curves[vertical].construction = true
  ignore(sk.add_line(v(40.0, 15.0), v(50.0, 15.0)))
  // The finite line must not extend.
  assert_true(
    @regions.nearest_curve_intersection(sk, v(20.4, 15.4), 1.0) is None,
  )
}

///|
test "nearest_curve_intersection_skips_a_crossing_that_already_has_a_point" {
  let sk = @sketch.Sketch::new()
  ignore(sk.add_line(v(0.0, 0.0), v(20.0, 20.0)))
  ignore(sk.add_line(v(0.0, 20.0), v(20.0, 0.0)))
  ignore(sk.add_point(v(10.0, 10.0)))
  assert_true(
    @regions.nearest_curve_intersection(sk, v(10.1, 10.0), 1.0) is None,
  )
}

///|
test "nearest_curve_intersection_ignores_parallel_lines_and_extensions" {
  let sk = @sketch.Sketch::new()
  ignore(sk.add_line(v(0.0, 0.0), v(10.0, 0.0)))
  ignore(sk.add_line(v(0.0, 5.0), v(10.0, 5.0)))
  assert_true(@regions.nearest_curve_intersection(sk, v(5.0, 2.5), 3.0) is None)
  let far = @sketch.Sketch::new()
  ignore(far.add_line(v(0.0, 0.0), v(10.0, 0.0)))
  ignore(far.add_line(v(0.0, 10.0), v(0.0, 20.0)))
  // The unbounded lines meet at an endpoint off the second segment.
  assert_true(
    @regions.nearest_curve_intersection(far, v(0.0, 0.0), 1.0) is None,
  )
}

///|
test "nearest_curve_intersection_picks_the_nearer_circle_crossing" {
  let sk = @sketch.Sketch::new()
  ignore(sk.add_circle(v(0.0, 0.0), 10.0))
  ignore(sk.add_circle(v(10.0, 0.0), 10.0))
  guard! @regions.nearest_curve_intersection(sk, v(5.0, 8.0), 2.0)
    is Some((p, _, _))
  assert_true(dist(p, v(5.0, 5.0 * 3.0.sqrt())) < 1.0e-6)
}

///|
test "nearest_curve_intersection_uses_an_arc_s_bounded_sweep" {
  let sk = @sketch.Sketch::new()
  ignore(sk.add_arc(v(0.0, 0.0), v(10.0, 0.0), v(0.0, 10.0)))
  ignore(sk.add_line(v(-15.0, 0.0), v(-5.0, 0.0)))
  // The missing half of the circle is not a snap.
  assert_true(
    @regions.nearest_curve_intersection(sk, v(-10.0, 0.0), 1.0) is None,
  )
  let on = @sketch.Sketch::new()
  ignore(on.add_arc(v(0.0, 0.0), v(10.0, 0.0), v(0.0, 10.0)))
  ignore(on.add_line(v(0.0, 0.0), v(20.0, 20.0)))
  guard! @regions.nearest_curve_intersection(on, v(7.0, 7.0), 2.0)
    is Some((p, _, _))
  assert_near(dist(p, v(0.0, 0.0)), 10.0, 1.0e-6)
  assert_true(p.x > 0.0 && p.y > 0.0)
}

///|
test "nearest_curve_intersection_refuses_hostile_cursor_and_tolerance" {
  let sk = @sketch.Sketch::new()
  ignore(sk.add_line(v(0.0, 0.0), v(10.0, 0.0)))
  ignore(sk.add_line(v(0.0, 0.0), v(0.0, 10.0)))
  let nearest = (p, tol) => @regions.nearest_curve_intersection(sk, p, tol)
  assert_true(nearest(v(@double.not_a_number, 0.0), 1.0) is None)
  assert_true(nearest(v(0.0, 0.0), 0.0) is None)
  assert_true(nearest(v(0.0, 0.0), @double.infinity) is None)
}

///|
test "snap_line_intersection_and_direction_helpers_work" {
  assert_eq(@regions.axis_mode_between(v(0.0, 0.0), v(10.0, 3.0)), "horizontal")
  assert_eq(@regions.axis_mode_between(v(0.0, 0.0), v(2.0, 10.0)), "vertical")
  assert_true(@regions.unit_direction(v(1.0, 1.0), v(1.0, 1.0)) is None)
  guard! @regions.unit_direction(v(0.0, 0.0), v(3.0, 4.0)) is Some(dir)
  assert_true((dir.x - 0.6).abs() < 1.0e-9 && (dir.y - 0.8).abs() < 1.0e-9)
  let meet = @regions.intersect_infinite_lines
  guard! meet(v(0.0, 10.0), v(1.0, 0.0), v(25.0, 0.0), v(0.0, 1.0)) is Some(hit)
  assert_true(dist(hit, v(25.0, 10.0)) < 1.0e-9)
  assert_true(meet(v(0.0, 0.0), v(1.0, 0.0), v(0.0, 5.0), v(2.0, 0.0)) is None)
  let ray = (from : @values.Vec2) => {
    @regions.intersect_extension_ray(
      v(0.0, 10.0),
      v(1.0, 0.0),
      from,
      v(0.0, 1.0),
      v(25.0, 10.0),
      1.0,
    )
  }
  assert_true(ray(v(25.0, 0.0)) is Some(_))
  assert_true(ray(v(25.0, 20.0)) is None)
  let sk = @sketch.Sketch::new()
  let ci = sk.add_circle(v(0.0, 0.0), 10.0)
  let id = sk.curves[ci].id
  assert_true(@regions.is_on_circle_rim(sk, id, v(10.0, 0.0)))
  assert_true(!@regions.is_on_circle_rim(sk, id, v(5.0, 0.0)))
  guard! @regions.intersect_curve_with_line(
      sk,
      ci,
      v(0.0, 0.0),
      v(1.0, 0.0),
      v(9.5, 0.2),
      2.0,
    )
    is Some(q)
  assert_true(dist(q, v(10.0, 0.0)) < 1.0e-6)
}

///|
/// Not from the original: the free-form branch of `intersect_curve_with_line`, which its tests
/// do not reach. The vertical line through the middle of an ellipse, an arch and a conic.
test "a_line_meets_free_form_curves_on_their_samples" {
  let sk = @sketch.Sketch::new()
  let p = (x, y) => sk.add_point(v(x, y))
  let curves : Array[(@sketch.CurveKind, Double)] = [
    (Ellipse(c=p(0.0, 0.0), m=p(10.0, 0.0), r=4.0), 4.0),
    // Middle of a cubic arch: 3/4 of its controls' height.
    (
      @sketch.CurveKind::spline(
        [p(-10.0, 20.0), p(-5.0, 28.0), p(5.0, 28.0), p(10.0, 20.0)],
        control=true,
        degree=3,
      ),
      26.0,
    ),
    // A conic of rho 0.5 reaches half its apex height.
    (Conic(a=p(-10.0, 40.0), b=p(10.0, 40.0), apex=p(0.0, 50.0), rho=0.5), 45.0),
  ]
  for one in curves {
    let (kind, y) = one
    let ci = sk.add_curve(kind)
    let hit = (near : @values.Vec2) => {
      @regions.intersect_curve_with_line(
        sk,
        ci,
        v(0.0, -100.0),
        v(0.0, 2.0),
        near,
        1.0,
      )
    }
    guard! hit(v(0.3, y + 0.2)) is Some(q)
    // The samples run within the curve's chord tolerance of it.
    assert_true(dist(q, v(0.0, y)) < 1.0e-2)
    assert_true(hit(v(0.3, y + 3.0)) is None)
  }
}

///|
test "tangent_drag_and_tangency_check_helpers_work" {
  let within = @regions.point_on_segment_within
  assert_true(within(v(0.0, 0.0), v(10.0, 0.0), v(5.0, 2.0), 0.5))
  assert_true(!within(v(0.0, 0.0), v(10.0, 0.0), v(12.0, 0.0), 0.5))
  assert_true(!within(v(0.0, 0.0), v(0.0, 0.0), v(0.0, 0.0), 0.5))
  let drag = (sk, id, cursor, delta) => {
    @regions.find_tangent_drag(
      sk,
      id,
      cursor,
      delta,
      [],
      curve_tol=0.6,
      cursor_tol=2.4,
    )
  }
  let sk = @sketch.Sketch::new()
  ignore(sk.add_line(v(0.0, 10.0), v(40.0, 10.0), id="l1"))
  ignore(sk.add_circle(v(20.0, 0.0), 10.0, id="c1"))
  assert_true(@regions.curves_tangent_within(sk, "l1", "c1", 1.0e-6))
  guard! drag(sk, "l1", v(20.0, 10.3), v(0.0, 0.3)) is Some(hit)
  assert_eq(hit.target, "c1")
  assert_true(dist(hit.at, v(20.0, 10.0)) < 1.0e-6)
  assert_true((hit.offset.y + 0.3).abs() < 1.0e-6)
  assert_true(drag(sk, "l1", v(35.0, 10.3), v(0.0, 0.3)) is None)
  let sk = @sketch.Sketch::new()
  ignore(sk.add_circle(v(0.0, 0.0), 8.0, id="c1"))
  ignore(sk.add_circle(v(20.0, 0.0), 10.0, id="c2"))
  assert_true(!@regions.curves_tangent_within(sk, "c1", "c2", 1.0e-3))
  guard! drag(sk, "c1", v(9.8, 0.0), v(0.0, 0.0)) is Some(hit)
  assert_eq(hit.target, "c2")
  assert_true(dist(hit.at, v(10.0, 0.0)) < 1.0e-6)
  assert_true((hit.offset.x - 0.2).abs() < 1.0e-6)
}

///|
test "line_direction_and_extension_inference_helpers_work" {
  let sk = @sketch.Sketch::new()
  ignore(sk.add_line(v(0.0, 0.0), v(10.0, 10.0), id="l1"))
  let direction = @regions.infer_line_direction
  let extension = @regions.infer_line_extension
  guard! direction(sk, v(0.0, 20.0), v(10.2, 29.9), 0.5) is Some(par)
  assert_eq(par.kind, Parallel)
  assert_eq(par.curve, "l1")
  assert_true(cross(par.at - v(0.0, 20.0), v(1.0, 1.0)).abs() < 1.0e-9)
  guard! direction(sk, v(0.0, 20.0), v(10.1, 10.0), 0.5) is Some(perp)
  assert_eq(perp.kind, Perpendicular)
  guard! extension(sk, v(30.0, 15.0), v(20.1, 19.9), 0.5) is Some(ext)
  assert_eq(ext.kind, Extension)
  assert_true((ext.at.x - ext.at.y).abs() < 1.0e-9 && ext.at.x > 10.0)
  assert_true(
    direction(sk, v(@double.not_a_number, 0.0), v(10.0, 10.0), 0.5) is None,
  )
  assert_true(extension(sk, v(0.0, 0.0), v(20.0, 20.0), 0.0) is None)
}
