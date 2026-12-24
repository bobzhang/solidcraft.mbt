// Break, ported from `crates/engine/src/cmd/sketch_modify_tests.rs`.

///|
test "break_at_a_shared_point_separates_the_curves_that_meet_there" {
  for by_points in [false, true] {
    let sk = @sketch.Sketch::new()
    let ls = chain(sk, [v(0.0, 0.0), v(20.0, 0.0), v(20.0, 10.0)])
    let (first, second) = (ls[0], ls[1])
    let shared = ends(sk, first).1
    let points = sk.points.length()
    let out = if by_points {
      split_at(sk, second, [v(20.0, 0.0)])
    } else {
      split(sk, second, v(20.0, 0.0))
    }
    assert_eq(out, [second])
    assert_eq(ends(sk, first).1, shared)
    let own = ends(sk, second).0
    assert_true(own != shared)
    assert_eq(sk.points.length(), points + 1)
    let (a, b) = places(sk, second)
    assert_true(a.dist(v(20.0, 0.0)) < 1.0e-9 && b.dist(v(20.0, 10.0)) < 1.0e-9)
    assert_eq(sk.points[own].id, "\{sk.curves[second].id}.start")
    // Moving the second line's new end leaves the first line where it was.
    pull(sk, own, v(25.0, 0.0))
    let (a, b) = places(sk, first)
    assert_true(a.dist(v(0.0, 0.0)) < 1.0e-9 && b.dist(v(20.0, 0.0)) < 1.0e-9)
    // A point only one curve ends at has nothing to separate.
    ignore(
      why(sk, sk => ignore(@sketchedit.break_around(sk, second, v(20.0, 10.0)))),
    )
  }
}

///|
test "breaking_a_center_rectangle_diagonal_at_its_centre_keeps_one_centre" {
  let centre = v(3.0, 2.0)
  for
    case in [
      (0, v(7.5, 4.25), false),
      (1, v(7.5, -0.25), false),
      (0, centre, false),
      (1, centre, false),
      (0, centre, true),
      (1, centre, true),
    ] {
    let (i, pick, by_points) = case
    let sk = @sketch.Sketch::new()
    let (sides, diagonals, _) = center_rectangle(sk, centre, v(12.0, 6.5))
    let (cut, other) = (diagonals[i], diagonals[1 - i])
    let pieces = if by_points {
      split_at(sk, cut, [pick])
    } else {
      split(sk, cut, pick)
    }
    assert_eq(pieces.length(), 2)
    assert_eq(count_at(sk, centre), 1)
    assert_eq(dof(sk), 4)
    pull(sk, ends(sk, sides[1]).1, v(16.0, 9.0))
    let (o0, o1) = places(sk, other)
    let centre = (o0 + o1).scale(0.5)
    for piece in pieces {
      let (a, b) = places(sk, piece)
      assert_true(near(a, centre) || near(b, centre))
    }
  }
}

///|
test "two_break_points_either_side_of_a_held_point_make_one_cut" {
  let sk = @sketch.Sketch::new()
  let l = line(sk, v(0.0, 0.0), v(10.0, 0.0))
  let mid = sk.add_point(v(5.0, 0.0))
  ignore(hold(sk, Midpoint(p=mid, l~)))
  let pieces = split_at(sk, l, [v(4.9999991, 0.0), v(5.0000009, 0.0)])
  assert_eq(pieces.length(), 2)
  assert_eq(sk.points.filter(p => p.pos.dist(v(5.0, 0.0)) < 1.0e-5).length(), 1)
  for i in pieces {
    let (a, b) = ends(sk, i)
    assert_true(a != b)
  }
  assert_eq(sk.copy().solve().redundant.length(), 0)
}

///|
test "break_points_keep_a_held_point_and_add_one_at_a_plain_crossing" {
  let sk = @sketch.Sketch::new()
  let l = line(sk, v(0.0, 0.0), v(10.0, 0.0))
  let crossing = line(sk, v(7.0, -3.0), v(7.0, 3.0))
  let held = sk.add_point(v(3.0, 0.0))
  ignore(hold(sk, PointOnCurve(p=held, c=l)))
  let before = sk.points.length()
  let pieces = split_at(sk, l, [v(3.0, 0.0), v(7.0, 0.0)])
  assert_eq(pieces.length(), 3)
  assert_eq(sk.points.length(), before + 1)
  assert_eq(count_at(sk, v(3.0, 0.0)), 1)
  let ending = p => {
    pieces.filter(i => ends(sk, i).0 == p || ends(sk, i).1 == p).length()
  }
  assert_eq(ending(held), 2)
  let new = sk.points.length() - 1
  assert_true(at(sk, new).dist(v(7.0, 0.0)) < 1.0e-7)
  assert_eq(ending(new), 2)
  assert_true(
    !sk.constraints.any(c => c.kind == PointOnCurve(p=new, c=crossing)),
  )
}

///|
test "a_midpoint_boundary_stays_halfway_along_the_broken_line" {
  let sk = @sketch.Sketch::new()
  let l = line(sk, v(0.0, 0.0), v(10.0, 0.0))
  ignore(hold(sk, Fix(p=ends(sk, l).0)))
  let mid = sk.add_point(v(5.0, 0.0))
  ignore(hold(sk, Midpoint(p=mid, l~)))
  let points = sk.points.length()
  let pieces = split(sk, l, v(7.0, 0.0))
  assert_eq(pieces.length(), 2)
  let (start, left_end) = ends(sk, pieces[0])
  let (right_start, end) = ends(sk, pieces[1])
  assert_eq(left_end, mid)
  assert_eq(right_start, mid)
  assert_eq(sk.points.length(), points)
  pull(sk, end, v(14.0, 4.0))
  assert_true(
    at(sk, mid).dist((at(sk, start) + at(sk, end)).scale(0.5)) < 1.0e-6,
  )
}

///|
test "trim_and_break_use_the_same_constrained_point_and_crossing" {
  for breaks in [true, false] {
    for kind in 0..<3 {
      let sk = @sketch.Sketch::new()
      let o = v(0.0, 0.0)
      let (curve, held, crossing, pick, a, b) = match kind {
        0 =>
          (
            line(sk, o, v(100.0, 0.0)),
            v(40.0, 0.0),
            v(70.0, 0.0),
            v(51.0, 0.0),
            v(70.0, -5.0),
            v(70.0, 5.0),
          )
        1 =>
          (
            sk.add_arc(o, v(10.0, 0.0), v(-10.0, 0.0)),
            v(8.0, 6.0),
            v(6.0, 8.0),
            v(7.0, 7.0),
            v(-12.0, 8.0),
            v(12.0, 8.0),
          )
        // Across the circle's parameter seam.
        _ =>
          (
            sk.add_circle(o, 10.0),
            v(8.0, -6.0),
            v(8.0, 6.0),
            v(10.0, 0.0),
            v(0.0, 6.0),
            v(12.0, 6.0),
          )
      }
      let point = sk.add_point(held)
      ignore(hold(sk, PointOnCurve(p=point, c=curve)))
      ignore(line(sk, a, b))
      // A free point is no boundary.
      ignore(sk.add_point(pick))
      let mid = shape(sk, curve).project(pick)
      guard! @sketchedit.trim_piece(sk, curve, pick) is Some([first, .., last])
      for want in [held, crossing] {
        assert_true(near(first, want) || near(last, want))
      }
      if breaks {
        ignore(split(sk, curve, pick))
      } else {
        ignore(trim(sk, curve, pick))
      }
      let mut at_held = 0
      let mut on_a_piece = false
      for i, c in sk.curves {
        if c.kind.ends() is Some((a, b)) && (a == point || b == point) {
          at_held += 1
        }
        if shape(sk, i).dist(mid) < 1.0e-6 {
          on_a_piece = true
        }
      }
      assert_eq(at_held, if breaks { 2 } else { 1 })
      assert_eq(on_a_piece, breaks)
    }
  }
}

///|
test "breaking_again_where_a_curve_was_broken_adds_nothing" {
  let sk = @sketch.Sketch::new()
  let l = line(sk, v(0.0, 0.0), v(20.0, 0.0))
  ignore(hold(sk, Horizontal(l~)))
  // A tangent touch is a double root, found as two cuts a hair apart.
  let x = 20.0 / 3.0 + 0.123456789
  ignore(sk.add_circle(v(x, 3.0), 3.0))
  ignore(hold(sk, Length(l~, value=20.0)))
  ignore(split(sk, l, v(5.0, 0.0)))
  let count = () => (sk.curves.length(), sk.constraints.length())
  let first = count()
  for _ in 0..<5 {
    let mut left = -1
    for i, c in sk.curves {
      if c.kind is Line(..) &&
        left < 0 &&
        shape(sk, i).dist(v(5.0, 0.0)) < 1.0e-9 {
        left = i
      }
    }
    assert_true(left >= 0)
    for q in [v(5.0, 0.0), v(x - 1.0e-7, 0.0)] {
      try
        @sketchedit.edit(sk, sk => @sketchedit.break_around(sk, left, q))
        |> ignore
      catch {
        _ => ()
      }
    }
  }
  assert_eq(count(), first)
  for i, c in sk.curves {
    if c.kind is Line(..) {
      let (a, b) = places(sk, i)
      assert_true(a.y.abs() < 1.0e-9 && b.y.abs() < 1.0e-9)
      assert_true(a.dist(b) > 1.0e-3)
    }
  }
  assert_true(
    sk.constraints.any(c => c.kind is Distance(value~, ..) && close(value, 20.0)),
  )
}
