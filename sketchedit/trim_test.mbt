// Trim, ported from `crates/engine/src/cmd/sketch_modify_tests.rs`.

///|
/// The first part of `trim_extend_break`.
test "trim_extend_break: trim" {
  let sk = @sketch.Sketch::new()
  let h = line(sk, v(0.0, 0.0), v(20.0, 0.0))
  let u = line(sk, v(10.0, -5.0), v(10.0, 5.0))
  ignore(hold(sk, Horizontal(l=h)))
  ignore(hold(sk, Vertical(l=u)))
  assert_true(!trim(sk, h, v(15.0, 0.0)))
  let (a, b) = places(sk, h)
  assert_true(a.dist(v(0.0, 0.0)) < 1.0e-9 && b.dist(v(10.0, 0.0)) < 1.0e-9)
  // The original id survives on the upper piece.
  let id = sk.curves[u].id
  assert_true(!trim(sk, u, v(10.0, -3.0)))
  assert_eq(sk.curves.length(), 2)
  let (a, b) = places(sk, index(sk, id))
  assert_true(near(a, v(10.0, 0.0)) && near(b, v(10.0, 5.0)))
  // Nothing crosses it inside.
  assert_eq(
    why(sk, sk => {
      ignore(@sketchedit.break_around(sk, index(sk, "l1"), v(5.0, 0.0)))
    }),
    "nothing to break at there",
  )
  // A lone curve trims away entirely.
  let lone = line(sk, v(50.0, 50.0), v(60.0, 50.0))
  assert_true(trim(sk, lone, v(55.0, 50.0)))
  assert_eq(sk.curves.length(), 2)
}

///|
test "trimming_a_line_that_ends_on_an_arc_leaves_no_piece_of_no_length" {
  let sk = @sketch.Sketch::new()
  let end = v(-6.10565359059288, -8.884522872474289)
  let l = line(sk, v(30.0, 20.0), end)
  // The arc through three points: its circle's centre.
  let a = v(-8.972171771153333, -9.973571767012182)
  let m = v(-7.4533649085502365, -9.654220170934645)
  let d = 2.0 * (a - end).cross(m - end)
  let (p, q) = (a - end, m - end)
  let centre = end +
    v(
      (q.y * p.dot(p) - p.y * q.dot(q)) / d,
      (p.x * q.dot(q) - q.x * p.dot(p)) / d,
    )
  let shared = ends(sk, l).1
  ignore(sk.add_arc(centre, a, end, b=shared))
  ignore(trim(sk, l, v(30.001, 19.999)))
  for i, c in sk.curves {
    if c.kind.ends() is Some(_) {
      let (a, b) = places(sk, i)
      assert_true(a.dist(b) > 1.0e-6)
    }
  }
}

///|
test "trim_circle_makes_an_arc_and_a_profile" {
  let sk = @sketch.Sketch::new()
  let c = sk.add_circle(v(0.0, 0.0), 10.0)
  ignore(line(sk, v(-20.0, 0.0), v(20.0, 0.0)))
  ignore(trim(sk, c, v(0.0, -10.0)))
  assert_true(sk.curves[c].kind is Arc(..))
  let a = areas(sk)
  assert_eq(a.length(), 1)
  assert_true(close(a[0], PI * 50.0))
}

///|
test "two_crossing_lines_trimmed_to_a_corner_keep_one_constraint_there" {
  let sk = @sketch.Sketch::new()
  let a = line(sk, v(-5.0, 0.0), v(10.0, 0.0))
  let b = line(sk, v(0.0, -5.0), v(0.0, 10.0))
  let at_corner = () => {
    let near = p => sk.point(p) is Some(q) && q.len() < 1.0e-6
    sk.constraints
    .filter(k => {
      match k.kind {
        Coincident(p~, q~) => near(p) || near(q)
        PointOnCurve(p~, ..) => near(p)
        _ => false
      }
    })
    .map(k => k.kind)
  }
  ignore(trim(sk, a, v(-3.0, 0.0)))
  assert_true(at_corner() is [PointOnCurve(..)])
  ignore(trim(sk, b, v(0.0, -3.0)))
  assert_true(at_corner() is [Coincident(..)])
  // Two free lines have 8 degrees of freedom; the corner takes 2.
  assert_eq(dof(sk), 6)
}

///|
test "trim_dropping_a_corner_point_on_curve_keeps_a_later_end_tangent" {
  let sk = @sketch.Sketch::new()
  let arc = sk.add_arc(v(5.0, 10.0), v(10.0, 10.0), v(0.0, 10.0))
  let low = sk.add_point(v(0.0, -5.0))
  let u = sk.add_line_pts(low, ends(sk, arc).1)
  let h = line(sk, v(-5.0, 0.0), v(10.0, 0.0))
  ignore(line(sk, v(-5.0, 5.0), v(5.0, 5.0)))
  ignore(trim(sk, h, v(-3.0, 0.0)))
  let tangent = hold(sk, Tangent(a=u, b=arc))
  // The middle of the vertical line goes; its top piece keeps the end on the arc.
  ignore(trim(sk, u, v(0.0, 2.5)))
  let is_at = (p, q) => at(sk, p).dist(q) < 1.0e-6
  let mut top = -1
  for i, c in sk.curves {
    if c.kind is Line(a~, b~) &&
      (is_at(a, v(0.0, 10.0)) || is_at(b, v(0.0, 10.0))) {
      top = i
    }
  }
  assert_true(
    sk.constraints.any(k => {
      k.id == tangent &&
      k.kind is Tangent(a~, b~) &&
      ((a == top && b == arc) || (a == arc && b == top))
    }),
  )
  assert_true(
    !sk.constraints.any(k => {
      k.kind is PointOnCurve(p~, ..) && is_at(p, v(0.0, 0.0))
    }),
  )
}

///|
test "trim_keeps_endpoint_tangency_on_its_arc_piece" {
  for separate in [false, true] {
    for at_start in [false, true] {
      for reverse in [false, true] {
        let sk = @sketch.Sketch::new()
        let arc = sk.add_arc(v(0.0, 0.0), v(50.0, 0.0), v(-50.0, 0.0), c=0)
        let a1 = sk.curves[arc].id
        let (s, e) = ends(sk, arc)
        let end = if at_start { s } else { e }
        let x = if at_start { 50.0 } else { -50.0 }
        let start = if separate { sk.add_point(v(x, 0.0)) } else { end }
        let l = sk.add_line_pts(start, sk.add_point(v(x, -30.0)))
        if separate {
          ignore(hold(sk, Coincident(p=start, q=end)))
        }
        let tangent = hold(
          sk,
          if reverse {
            Tangent(a=arc, b=l)
          } else {
            Tangent(a=l, b=arc)
          },
        )
        ignore(hold(sk, Radius(c=arc, value=50.0)))
        ignore(hold(sk, Length(l~, value=30.0)))
        ignore(hold(sk, HorizontalPoints(p=0, q=s)))
        for x in [-10.0, 10.0] {
          let cut = line(sk, v(x, 40.0), v(x, 60.0))
          let (p, q) = ends(sk, cut)
          ignore(hold(sk, Fix(p~)))
          ignore(hold(sk, Fix(p=q)))
        }
        assert_eq(dof(sk), 1)
        ignore(trim(sk, arc, v(0.0, 50.0)))
        assert_eq(dof(sk), 1)
        let ci = if at_start { index(sk, a1) } else { index(sk, "a3") }
        assert_true(
          sk.constraints.any(k => {
            k.id == tangent &&
            k.kind is Tangent(a~, b~) &&
            ((a == ci && b == l) || (a == l && b == ci))
          }),
        )
        assert_true(at(sk, end).dist(at(sk, start)) < 1.0e-8)
        let radius = at(sk, start) - at(sk, 0)
        let (p, q) = places(sk, l)
        assert_true(radius.dot(q - p).abs() < 1.0e-6)
      }
    }
  }
}

///|
test "trim_keeps_or_removes_tangency_with_the_original_end" {
  for remove in [false, true] {
    let sk = @sketch.Sketch::new()
    let arc = sk.add_arc(v(0.0, 0.0), v(50.0, 0.0), v(-50.0, 0.0))
    let id = sk.curves[arc].id
    let low = sk.add_point(v(-50.0, -30.0))
    let l = sk.add_line_pts(ends(sk, arc).1, low)
    let tangent = hold(sk, Tangent(a=l, b=arc))
    ignore(line(sk, v(0.0, 40.0), v(0.0, 60.0)))
    ignore(trim(sk, arc, v(if remove { -40.0 } else { 40.0 }, 30.0)))
    assert_true(sk.curve_index(id) is Some(_))
    let kept = sk.constraints.filter(k => k.id == tangent)
    if remove {
      assert_true(kept is [])
    } else {
      assert_true(kept is [{ kind: Tangent(a~, b~), .. }] && a == l && b == arc)
    }
  }
}

///|
test "trimming_half_a_center_rectangle_diagonal_keeps_one_centre" {
  for i, pick in [v(7.5, 4.25), v(7.5, -0.25)] {
    let sk = @sketch.Sketch::new()
    let (sides, diagonals, _) = center_rectangle(sk, v(3.0, 2.0), v(12.0, 6.5))
    let (cut, other) = (diagonals[i], diagonals[1 - i])
    ignore(trim(sk, cut, pick))
    assert_eq(count_at(sk, v(3.0, 2.0)), 1)
    let report = sk.copy().solve()
    assert_eq(report.dof, 4)
    assert_eq(report.redundant.length(), 0)
    // Move a corner: the trimmed half still ends where the diagonals cross.
    pull(sk, ends(sk, sides[1]).1, v(16.0, 9.0))
    let (o0, o1) = places(sk, other)
    let centre = (o0 + o1).scale(0.5)
    let (c0, c1) = places(sk, cut)
    assert_true(near(c0, centre) || near(c1, centre))
  }
}

///|
test "trimming_the_start_half_of_a_center_rectangle_diagonal_keeps_its_parallel_distance_on_the_centre" {
  let sk = @sketch.Sketch::new()
  let (_, diagonals, _) = center_rectangle(sk, v(3.0, 2.0), v(12.0, 6.5))
  let diagonal = diagonals[0]
  let l = line(sk, v(-6.0, -12.5), v(12.0, -3.5))
  ignore(hold(sk, Parallel(a=diagonal, b=l)))
  // 10 mm lower, seen square to lines that rise 1 in 2.
  let d = 10.0 * 2.0 / (5.0 : Double).sqrt()
  ignore(hold(sk, PointLineDistance(p=ends(sk, diagonal).0, l~, value=d)))
  ignore(trim(sk, diagonal, v(-1.5, -0.25)))
  let kept = sk.constraints.filter(c => c.kind is PointLineDistance(..))
  guard! kept is [{ kind: PointLineDistance(p~, value~, ..), .. }]
  assert_true(at(sk, p).dist(v(3.0, 2.0)) < 1.0e-7)
  assert_true((value - d).abs() < 1.0e-9)
}

///|
test "trimming_a_diagonal_of_a_center_rectangle_held_by_other_constraints_keeps_one_centre" {
  let sk = @sketch.Sketch::new()
  let (sides, diagonals, _) = center_rectangle(sk, v(3.0, 2.0), v(12.0, 6.5))
  sk.constraints.retain(k => !(k.kind is Horizontal(l~) && l == sides[0]))
  ignore(hold(sk, Perpendicular(a=sides[0], b=sides[1])))
  let free = dof(sk)
  ignore(trim(sk, diagonals[0], v(7.5, 4.25)))
  assert_eq(count_at(sk, v(3.0, 2.0)), 1)
  assert_eq(dof(sk), free)
}

///|
test "trimming_at_a_held_midpoint_on_an_unrelated_line_adds_no_hold_to_that_line" {
  let sk = @sketch.Sketch::new()
  let l = line(sk, v(0.0, 0.0), v(10.0, 0.0))
  let crossing = line(sk, v(5.0, -3.0), v(5.0, 3.0))
  let mid = sk.add_point(v(5.0, 0.0))
  ignore(hold(sk, Midpoint(p=mid, l~)))
  let id = sk.points[mid].id
  ignore(trim(sk, l, v(8.0, 0.0)))
  let mid = sk.resolve_point(id).unwrap_or(-1)
  assert_true(
    !sk.constraints.any(c => c.kind is Midpoint(l~, ..) && l == crossing),
  )
  assert_true(
    sk.constraints.any(c => c.kind == PointOnCurve(p=mid, c=crossing)),
  )
  assert_eq(count_at(sk, v(5.0, 0.0)), 1)
}

///|
test "ends_tied_through_a_trimmed_away_end_stay_tied" {
  let sk = @sketch.Sketch::new()
  let l1 = line(sk, v(0.0, 0.0), v(10.0, 0.0))
  let l2 = line(sk, v(10.0, 0.0), v(10.0, 10.0))
  let l3 = line(sk, v(10.0, 0.0), v(20.0, 5.0))
  ignore(hold(sk, Coincident(p=ends(sk, l1).1, q=ends(sk, l3).0)))
  ignore(hold(sk, Coincident(p=ends(sk, l2).0, q=ends(sk, l3).0)))
  assert_true(trim(sk, l3, v(15.0, 2.5)))
  pull(sk, ends(sk, l1).1, v(12.0, 1.0))
  assert_true(places(sk, l1).1.dist(places(sk, l2).0) < 1.0e-9)
}

///|
test "an_end_held_on_a_trimmed_away_line_at_its_end_stays_tied" {
  let sk = @sketch.Sketch::new()
  let ls = chain(sk, [v(0.0, 0.0), v(10.0, 0.0), v(10.0, 10.0)])
  let l3 = line(sk, v(20.0, 5.0), v(10.0, 0.0))
  let id = sk.curves[l3].id
  ignore(hold(sk, PointOnCurve(p=ends(sk, l3).1, c=ls[1])))
  assert_true(trim(sk, ls[1], v(10.0, 5.0)))
  pull(sk, ends(sk, ls[0]).1, v(12.0, 1.0))
  assert_true(places(sk, ls[0]).1.dist(places(sk, index(sk, id)).1) < 1.0e-9)
}

///|
test "trim_keeps_the_rest_of_a_dimensioned_line_where_it_was" {
  let sk = @sketch.Sketch::new()
  let sq = rectangle(sk, v(0.0, 0.0), v(40.0, 40.0))
  let (right, top) = (sk.curves[sq[1]].id, sk.curves[sq[2]].id)
  ignore(hold(sk, Length(l=sq[1], value=40.0)))
  let step = chain(sk, [v(23.0, 40.0), v(23.0, 23.0), v(40.0, 23.0)])
  ignore(hold(sk, Vertical(l=step[0])))
  ignore(hold(sk, Horizontal(l=step[1])))
  ignore(hold(sk, PointOnCurve(p=ends(sk, step[0]).0, c=sq[2])))
  let corner = ends(sk, step[1]).1
  ignore(hold(sk, PointOnCurve(p=corner, c=sq[1])))
  let forty = () => {
    sk.constraints.filter(c => c.kind.value() is Some(x) && close(x, 40.0))
  }
  // The 40 stays between the square's corners instead of stretching what is left.
  ignore(trim(sk, index(sk, right), v(40.0, 30.0)))
  let id = sk.points[corner].id
  assert_true(near(named(sk, id), v(40.0, 23.0)))
  let (a, b) = places(sk, index(sk, right))
  assert_true(close(a.dist(b), 23.0))
  assert_true(forty() is [{ kind: Distance(..), .. }])
  // The corner the 40 measured to goes, and the 40 with it.
  ignore(trim(sk, index(sk, top), v(30.0, 40.0)))
  assert_true(near(named(sk, id), v(40.0, 23.0)))
  assert_true(forty() is [])
}

///|
test "trim_piece_is_what_a_trim_there_takes_away" {
  let crossed_line = () => {
    let sk = @sketch.Sketch::new()
    let l = line(sk, v(0.0, 0.0), v(30.0, 0.0))
    ignore(line(sk, v(10.0, -5.0), v(10.0, 5.0)))
    ignore(line(sk, v(20.0, -5.0), v(20.0, 5.0)))
    (sk, l)
  }
  let crossed_circle = () => {
    let sk = @sketch.Sketch::new()
    let c = sk.add_circle(v(0.0, 0.0), 10.0)
    ignore(line(sk, v(-20.0, 0.0), v(20.0, 0.0)))
    (sk, c)
  }
  let (r, l) = (v(10.0, 0.0), v(-10.0, 0.0))
  for
    case in [
      (true, v(15.0, 0.0), v(10.0, 0.0), v(20.0, 0.0), v(15.0, 0.0)),
      (true, v(4.0, 0.0), v(0.0, 0.0), v(10.0, 0.0), v(5.0, 0.0)),
      (false, v(0.0, 10.0), r, l, v(0.0, 10.0)),
      (false, v(0.0, -10.0), r, l, v(0.0, -10.0)),
    ] {
    let (straight, pick, e0, e1, inside) = case
    let (sk, curve) = if straight { crossed_line() } else { crossed_circle() }
    guard! @sketchedit.trim_piece(sk, curve, pick) is Some(piece)
    let (first, last) = (piece[0], piece[piece.length() - 1])
    assert_true(
      (near(first, e0) && near(last, e1)) || (near(first, e1) && near(last, e0)),
    )
    let mid = if piece.length() > 2 {
      piece[piece.length() / 2]
    } else {
      (first + last).scale(0.5)
    }
    assert_true(near(mid, inside))
    ignore(trim(sk, curve, pick))
    for i in 0..<sk.curves.length() {
      assert_true(shape(sk, i).dist(mid) > 1.0e-6)
    }
  }
  let sk = @sketch.Sketch::new()
  let lone = line(sk, v(0.0, 0.0), v(8.0, 0.0))
  guard! @sketchedit.trim_piece(sk, lone, v(3.0, 0.0)) is Some([a, .., b])
  assert_true(near(a, v(0.0, 0.0)) && near(b, v(8.0, 0.0)))
}

///|
test "trim_cuts_a_line_at_its_tangent_point_on_a_circle" {
  let belt = [
    (v(30.0, 0.0), v(-8.0, 12.0), v(-7.0, 12.5)),
    (v(30.0, 0.0), v(-8.0, -12.0), v(-7.0, -12.5)),
  ]
  let parallel = [
    (v(-20.0, 11.0), v(20.0, 11.0), v(-15.0, 10.0)),
    (v(-20.0, -11.0), v(20.0, -11.0), v(-15.0, -10.0)),
  ]
  for lines in [belt, parallel] {
    let sk = @sketch.Sketch::new()
    let c = sk.add_circle(v(0.0, 0.0), 10.0)
    let ls = []
    for l in lines {
      ls.push(line(sk, l.0, l.1))
    }
    for l in ls {
      ignore(hold(sk, Tangent(a=l, b=c)))
    }
    assert_true(sk.solve().ok())
    for i, l in ls {
      assert_true(!trim(sk, l, lines[i].2))
      guard! sk.radius(c) is Some(radius)
      let centre = named(sk, "c1.center")
      let (a, b) = places(sk, l)
      assert_true(
        close(a.dist(centre), radius) || close(b.dist(centre), radius),
      )
    }
    assert_eq(sk.curves.length(), 3)
  }
}

///|
test "trimmed_touching_circles_stay_joined_where_they_touch" {
  let lines = [
    ("l4", v(0.0, 10.0)),
    ("l4", v(0.0, 40.0)),
    ("l2", v(100.0, 10.0)),
    ("l2", v(100.0, 40.0)),
  ]
  let rest = [
    ("l1", v(10.0, 0.0)),
    ("l1", v(90.0, 0.0)),
    ("l3", v(10.0, 50.0)),
    ("l3", v(90.0, 50.0)),
  ]
  let circles = [
    ("c1", v(17.68, 17.68)),
    ("c2", v(82.32, 17.68)),
    ("c3", v(82.32, 32.32)),
    ("c4", v(17.68, 32.32)),
  ]
  for trims in [[..lines, ..rest, ..circles], [..circles, ..lines, ..rest]] {
    let sk = @sketch.Sketch::new()
    ignore(rectangle(sk, v(0.0, 0.0), v(100.0, 50.0)))
    for c in [v(0.0, 0.0), v(100.0, 0.0), v(100.0, 50.0), v(0.0, 50.0)] {
      ignore(sk.add_circle(c, 25.0))
    }
    for t in trims {
      ignore(trim(sk, index(sk, t.0), t.1))
    }
    // One outline: the rectangle and the three quarters of each disc outside it.
    let a = areas(sk)
    assert_eq(a.length(), 1)
    assert_true(close(a[0], 5000.0 + 3.0 * PI * 625.0))
    // Moving one circle's centre keeps the outline closed.
    guard! sk.resolve_point("c4.center") is Some(p)
    pull(sk, p, v(-3.0, 52.0))
    assert_eq(loose_ends(sk), 0)
  }
}

///|
/// The part of `analytic_trim_and_break_use_freeform_cutters` on a spline that cuts a line,
/// and an ellipse that cuts a circle.
test "analytic_trim_and_break_use_freeform_cutters" {
  let sk = @sketch.Sketch::new()
  let l = line(sk, v(-5.0, 5.0), v(25.0, 5.0))
  let ps = []
  for p in [v(0.0, 0.0), v(0.0, 10.0), v(20.0, 10.0), v(20.0, 0.0)] {
    ps.push(sk.add_point(p))
  }
  ignore(sk.add_curve(@sketch.CurveKind::spline(ps, control=true, degree=3)))
  let pieces = split(sk, l, v(10.0, 5.0))
  assert_eq(pieces.length(), 3)
  for i in pieces {
    let (a, b) = places(sk, i)
    assert_true((a.y - 5.0).abs() < 1.0e-6 && (b.y - 5.0).abs() < 1.0e-6)
  }
  let sk = @sketch.Sketch::new()
  let circle = sk.add_circle(v(0.0, 0.0), 5.0)
  let c = sk.add_point(v(0.0, 0.0))
  let m = sk.add_point(v(8.0, 0.0))
  ignore(sk.add_curve(Ellipse(c~, m~, r=3.0)))
  // Its long axis, which cuts the circle too.
  let axis = sk.add_line_pts(sk.add_point(v(-8.0, 0.0)), m)
  sk.curves[axis].construction = true
  ignore(trim(sk, circle, v(4.8296, 1.2941)))
  let crossing = v((25.0 - 351.0 / 55.0).sqrt(), (351.0 / 55.0).sqrt())
  let (a, b) = places(sk, circle)
  let (low, high) = if a.y < b.y { (a, b) } else { (b, a) }
  assert_true(near(low, v(5.0, 0.0)) && near(high, crossing))
  let sh = shape(sk, circle)
  assert_true(sh.dist(v(-5.0, 0.0)) < 1.0e-6)
  assert_true(sh.dist(v(4.8296, -1.2941)) < 1.0e-3)
  assert_true(sh.dist(v(4.8296, 1.2941)) > 0.5)
}

///|
test "trim refuses what it cannot cut rightly" {
  let sk = @sketch.Sketch::new()
  let endless = line(sk, v(0.0, 0.0), v(10.0, 0.0))
  sk.curves[endless].infinite = true
  let c = sk.add_point(v(0.0, 0.0))
  let m = sk.add_point(v(8.0, 0.0))
  let e = sk.add_curve(Ellipse(c~, m~, r=3.0))
  assert_eq(
    why(sk, sk => ignore(@sketchedit.trim(sk, endless, v(1.0, 0.0)))),
    "an infinite line has no ends to trim back to: make it a normal line first",
  )
  assert_eq(
    why(sk, sk => ignore(@sketchedit.trim(sk, e, v(1.0, 3.0)))),
    "splines, ellipses and conics cannot be trimmed here yet",
  )
  assert_true(@sketchedit.trim_piece(sk, endless, v(1.0, 0.0)) is None)
  assert_true(@sketchedit.trim_piece(sk, e, v(1.0, 3.0)) is None)
}
