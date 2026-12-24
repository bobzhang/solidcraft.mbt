// The tests of `crates/sketch/src/tests.rs` that compare a solve leaving group
// members out with one that keeps them in, both from the plain start: without the
// constructive seed.

///|
/// Solve with group members left out and kept in: the same report, and the same
/// place, to `1e-8` where everything is determined and to `1e-2` where freedoms
/// are left, which the two iterations settle on their own ways. The solved sketch
/// and its report.
fn same_as_kept_in(sk : Sketch) -> (Sketch, SolveReport) raise {
  let out = sk.copy()
  let rep = seeded(false, () => out.solve())
  let kept = sk.copy()
  let whole = members_kept_in(() => seeded(false, () => kept.solve()))
  assert_eq(rep.status, whole.status)
  assert_eq(rep.dof, whole.dof)
  assert_eq(rep.point_determined, whole.point_determined)
  assert_eq(rep.curve_determined, whole.curve_determined)
  assert_eq(rep.redundant, whole.redundant)
  let tol = if rep.dof == 0 { 1.0e-8 } else { 1.0e-2 }
  for i, p in out.points {
    is_at(p.pos, kept.points[i].pos, tol, what="point \{i} kept in")
  }
  for i, c in out.curves {
    if c.kind is Circle(..) {
      is_near(radius_now(out, i), radius_now(kept, i), tol)
    }
  }
  (out, rep)
}

///|
test "leaving group members out of the solve changes no result" {
  for scale in [GroupScale::Fixed, Free] {
    let freedoms = if scale is Fixed { 3 } else { 4 }
    let (sk, l, c, made) = profile_group(scale)
    let (o, axis) = (point_named(sk, made.origin), curve_named(sk, made.axis))
    let members = member_points(sk)
    let (corner, _) = line_ends(sk, l[0])
    guard! sk.curves[c].kind is Circle(c=center, ..)
    let (_, rep) = same_as_kept_in(sk)
    assert_true(rep.ok())
    assert_eq(rep.dof, freedoms)
    members.sort()
    assert_eq(left_out_points(sk), members)

    // Dragged by a member: the others still weigh on the axis.
    let reference = sk.points.map(p => p.pos)
    let out = sk.copy()
    let kept = sk.copy()
    for d in [out, kept] {
      d.points[corner].pos = d.points[corner].pos + vec(3.0, -2.0)
    }
    let hold : Hold = { points: [corner], radii: [], }
    fn frame(d : Sketch) {
      seeded(false, () => d.solve_with(hold~, reference~, analysis=StatusOnly))
    }

    let rep = frame(out)
    let whole = members_kept_in(() => frame(kept))
    assert_true(rep.ok() && whole.ok())
    for i, p in out.points {
      is_at(p.pos, kept.points[i].pos, 1.0e-3, what="dragged point \{i}")
    }

    let placed = sk.copy()
    placed.add_constraint(Coincident(p=o, q=0)) |> ignore
    placed.add_constraint(LineAngle(l=axis, value=radians(25.0))) |> ignore
    if scale is Free {
      placed.add_constraint(Length(l=l[0], value=80.0)) |> ignore
    }
    let (solved, rep) = same_as_kept_in(placed)
    assert_true(rep.ok() && rep.dof == 0)
    if scale is Free {
      is_near(radius_now(solved, c), 10.0, 1.0e-9)
      // A member that a length reads stays in.
      assert_false(left_out_points(placed).contains(corner))
    }

    // A member tied to a fixed point outside stays in; the rest follow.
    let tied = sk.copy()
    let far = vec(-50.0, -12.0)
    let g = tied.add_point(far)
    tied.add_constraint(Fix(p=g)) |> ignore
    tied.add_constraint(Coincident(p=o, q=0)) |> ignore
    let tie : ConstraintKind = if scale is Fixed {
      let reach = sk.points[corner].pos.dist(sk.points[o].pos)
      Distance(p=corner, q=g, value=(far.len() - reach).abs() + 5.0)
    } else {
      Coincident(p=corner, q=g)
    }
    tied.add_constraint(tie) |> ignore
    let left_out = left_out_points(tied)
    assert_false(left_out.contains(corner))
    assert_true(left_out.contains(center))
    assert_eq(left_out.length(), members.length() - 1)
    let (_, rep) = same_as_kept_in(tied)
    assert_true(rep.ok() && rep.dof == 0)

    // Turning about its origin, a member there stays, and it alone.
    let (turning, tl, _, made) = profile_group(scale, on_corner=true)
    let (on_origin, _) = line_ends(turning, tl[0])
    let to = point_named(turning, made.origin)
    turning.add_constraint(Coincident(p=to, q=0)) |> ignore
    assert_true(left_out_points(turning).contains(on_origin))
    let (_, rep) = same_as_kept_in(turning)
    assert_true(rep.ok())
    assert_eq(rep.dof, freedoms - 2)
    assert_eq(member_points(turning).filter(p => rep.point_determined[p]), [
      on_origin,
    ])

    // Two groups of one rectangle: the corners they share stay in.
    let two = Sketch::new()
    let r = corners_rect(two, [
      vec(10.0, 5.0),
      vec(50.0, 5.0),
      vec(50.0, 25.0),
      vec(10.0, 25.0),
    ])
    let first = two.make_group(curve_ids(two, [r[0], r[1]]), scale)
    two.make_group(curve_ids(two, [r[2], r[3]]), scale) |> ignore
    let (_, b) = line_ends(two, r[0])
    let (_, d) = line_ends(two, r[2])
    assert_eq(left_out_points(two), [b, d])
    let (_, rep) = same_as_kept_in(two)
    assert_true(rep.ok())
    assert_eq(rep.dof, freedoms)
    let axis = curve_named(two, first.axis)
    two.add_constraint(Coincident(p=point_named(two, first.origin), q=0))
    |> ignore
    two.add_constraint(LineAngle(l=axis, value=radians(10.0))) |> ignore
    if scale is Free {
      two.add_constraint(Length(l=axis, value=30.0)) |> ignore
    }
    let (_, rep) = same_as_kept_in(two)
    assert_true(rep.ok() && rep.dof == 0)
  }
}

///|
/// An arc's own relation goes with its points, unless its centre is fixed.
test "an arc among left-out points is left out with them" {
  let sk = Sketch::new()
  let arc = sk.add_arc(vec(10.0, 10.0), vec(20.0, 10.0), vec(10.0, 20.0))
  let line = sk.add_line(vec(20.0, 10.0), vec(30.0, 0.0))
  let made = sk.make_group(curve_ids(sk, [arc, line]), Free)
  guard! sk.curves[arc].kind is Arc(c~, ..)
  assert_eq(left_out_points(sk).length(), 5)
  let (_, rep) = same_as_kept_in(sk)
  assert_true(rep.ok() && rep.dof == 4)
  let turning = sk.copy()
  let axis = curve_named(turning, made.axis)
  turning.add_constraint(Coincident(p=point_named(turning, made.origin), q=0))
  |> ignore
  turning.add_constraint(Length(l=axis, value=33.0)) |> ignore
  let (_, rep) = same_as_kept_in(turning)
  assert_true(rep.ok() && rep.dof == 1)
  sk.add_constraint(Fix(p=c)) |> ignore
  let (_, rep) = same_as_kept_in(sk)
  assert_true(rep.ok() && rep.dof == 2)
}

///|
test "an unfixed group of five thousand points is placed, dragged and moved" {
  for scale in [GroupScale::Fixed, Free] {
    let freedoms = if scale is Fixed { 3 } else { 4 }
    let (sk, made, pts) = polyline_group(5000, scale)
    let o = point_named(sk, made.origin)
    let axis = curve_named(sk, made.axis)
    let (_, x) = line_ends(sk, axis)
    let l0 = sk.groups[0].length
    let probe = Array::makei(20, i => pts[i * 250])
    let shape = spans(sk, probe)
    fn shaped(sk : Sketch, size : Double) -> Unit raise {
      for i, d in spans(sk, probe) {
        is_near(d, shape[i] * size, 1.0e-7 * fmax(shape[i], 1.0))
      }
    }

    assert_eq(left_out_points(sk), pts)

    let unplaced = sk.copy()
    let rep = unplaced.solve()
    assert_true(rep.ok() && rep.oversized is None)
    assert_eq(rep.dof, freedoms)
    assert_true(pts.all(p => !rep.point_determined[p]))
    for i, p in unplaced.points {
      is_at(p.pos, sk.points[i].pos, 1.0e-9)
    }

    let placed = sk.copy()
    placed.add_constraint(Coincident(p=o, q=0)) |> ignore
    placed.add_constraint(LineAngle(l=axis, value=radians(40.0))) |> ignore
    let grown = if scale is Free { 1.5 } else { 1.0 }
    if scale is Free {
      placed.add_constraint(Length(l=axis, value=1.5 * l0)) |> ignore
    }
    let rep = placed.solve()
    assert_true(rep.ok() && rep.dof == 0)
    assert_true(rep.point_determined.all(d => d))
    assert_true(rep.curve_determined.all(d => d))
    is_at(placed.points[o].pos, vec(0.0, 0.0), 1.0e-12)
    shaped(placed, grown)
    let (a, b) = line_at(placed, axis)
    let d = b - a
    is_near(d.angle(), radians(40.0), 1.0e-12)
    is_near(d.len(), grown * l0, 1.0e-9)
    for entry in placed.frame_rows()[0].points {
      let (p, at) = entry
      is_at(
        placed.points[p].pos,
        a + d.scale(at.x) + d.perp().scale(at.y),
        1.0e-9,
      )
    }

    let dragged = sk.copy()
    let grip = pts[0]
    let start = dragged.points[grip].pos
    for f in 1..<6 {
      let reference = dragged.points.map(p => p.pos)
      dragged.points[grip].pos = start +
        vec(f.to_double() * 2.0, f.to_double() * -1.5)
      let frame = dragged.solve_with(
        hold={ points: [grip], radii: [], },
        reference~,
        analysis=StatusOnly,
        budget=Budget::frame(),
      )
      assert_true(frame.ok())
    }
    is_at(dragged.points[grip].pos, start + vec(10.0, -7.5), 1.0e-12)
    let size = dragged.points[o].pos.dist(dragged.points[x].pos) / l0
    shaped(dragged, size)
    if scale is Fixed {
      is_near(size, 1.0, 1.0e-9)
      // It moves without turning.
      let moved = dragged.points[pts[2500]].pos - sk.points[pts[2500]].pos
      is_at(moved, vec(10.0, -7.5), 1.0e-6)
    }

    let moved = sk.copy()
    let (turn, shift) = (unit_at(radians(30.0)), vec(15.0, -4.0))
    for p in pts + [o, x] {
      let q = moved.points[p]
      q.pos = turn.scale(q.pos.x) + turn.perp().scale(q.pos.y) + shift
    }
    let put = moved.points.map(p => p.pos)
    let rep = moved.solve()
    assert_true(rep.ok())
    assert_eq(rep.dof, freedoms)
    for i, p in moved.points {
      is_at(p.pos, put[i], 1.0e-9)
    }
    shaped(moved, 1.0)
  }
}

///|
test "a redundant constraint on a large group is found and explained" {
  for n in [100, 300] {
    let (sk, made, _) = polyline_group(n, Fixed)
    let axis = curve_named(sk, made.axis)
    sk.add_constraint(Coincident(p=point_named(sk, made.origin), q=0)) |> ignore
    let angle = sk.add_constraint(LineAngle(l=axis, value=0.0))
    let level = sk.add_constraint(Horizontal(l=axis))
    let out = sk.copy()
    let rep = seeded(false, () => out.solve())
    let kept = sk.copy()
    let whole = members_kept_in(() => seeded(false, () => kept.solve()))
    assert_eq((rep.status, rep.dof), (whole.status, whole.dof))
    assert_eq(rep.point_determined, whole.point_determined)
    // What is redundant only where the solve that keeps them in looks.
    let skips = kept_in_skips_checks(sk, Hold::none())
    assert_eq(skips, n == 300)
    if skips {
      assert_true(whole.redundant.all(c => rep.redundant.contains(c)))
    } else {
      assert_eq(rep.redundant, whole.redundant)
    }
    for i, p in out.points {
      is_at(p.pos, kept.points[i].pos, 1.0e-8)
    }
    assert_true(rep.ok() && rep.dof == 0)
    assert_eq(rep.redundant, [level])
    guard! sk.constraint_index(level) is Some(ci)
    assert_eq(sk.determined_by(ci).map(k => sk.constraints[k].id), [angle])
  }
}
