// The tests of groups in `crates/sketch/src/tests.rs`. Left out: saving and
// reading (`groups_save_and_load_with_the_sketch` keeps its check of a length
// that is no number, `an_unknown_group_scale_reads_as_fixed` is not here), the
// counts of searches by id, and what only the constructive seed is asked.

///|
test "a group keeps its shape with three freedoms, or four when free" {
  for entry in [(GroupScale::Fixed, 3), (Free, 4)] {
    let (scale, dof) = entry
    let sk = Sketch::new()
    let (l, c) = group_profile(sk)
    solves(sk, dof=4) |> ignore
    let ids = curve_ids(sk, l + [c])
    let made = sk.make_group(ids, scale, name="Plate")
    assert_eq(made.held.length(), 7)
    // Half the box diagonal, 22.4, made tidy.
    assert_eq(sk.groups[0].length, 20.0)
    is_at(sk.points[point_named(sk, made.origin)].pos, vec(30.0, 15.0), 1.0e-12)
    let rep = solves(sk, dof~)
    assert_eq(rep.redundant, [])
    let (members, released) = sk.ungroup(made.group)
    assert_eq(members, ids)
    assert_eq(released, { restored: made.held, dropped: [], })
    assert_true(sk.curves[curve_named(sk, made.axis)].construction)
    // The profile's own freedoms, and the axis' four.
    solves(sk, dof=8) |> ignore
  }
}

///|
test "a rigid group placed by its origin and axis is fully constrained" {
  let (sk, l, c, made) = profile_group(Fixed, on_corner=true)
  let (corner, _) = line_ends(sk, l[0])
  let o = point_named(sk, made.origin)
  is_at(sk.points[o].pos, vec(10.0, 5.0), 1.0e-12)
  sk.add_constraint(Coincident(p=o, q=0)) |> ignore
  sk.add_constraint(Horizontal(l=curve_named(sk, made.axis))) |> ignore
  let rep = solves(sk, dof=0)
  assert_true(rep.point_determined.all(d => d))
  assert_true(rep.curve_determined.all(d => d))
  is_at(sk.points[corner].pos, vec(0.0, 0.0), 1.0e-9)
  is_at(line_at(sk, l[1]).1, vec(40.0, 20.0), 1.0e-9)
  is_near(radius_now(sk, c), 5.0, 1.0e-9)
}

///|
test "a free group takes its size from one length" {
  let (sk, l, c, _) = profile_group(Free)
  let size = sk.add_constraint(Length(l=l[0], value=80.0))
  solves(sk, dof=3) |> ignore
  is_near(line_length(sk, l[1]), 40.0, 1.0e-9)
  is_near(radius_now(sk, c), 10.0, 1.0e-9)
  let agrees = sk.copy()
  let second = agrees.add_constraint(Length(l=l[1], value=40.0))
  assert_eq(solves(agrees, dof=3).redundant, [second])
  let conflicts = sk.copy()
  conflicts.add_constraint(Length(l=l[1], value=30.0)) |> ignore
  let rep = solve_group(conflicts)
  assert_false(rep.ok())
  assert_true(!rep.failing.contains(size) || rep.failing.length() > 1)
}

///|
test "a length inside a rigid group is redundant or conflicts" {
  let (sk, l, _, made) = profile_group(Fixed)
  let agrees = sk.copy()
  let same = agrees.add_constraint(Length(l=l[2], value=40.0))
  assert_eq(solves(agrees, dof=3).redundant, [same])
  guard! agrees.constraint_index(same) is Some(ci)
  assert_true(
    agrees
    .determined_by(ci)
    .all(k => !made.held.contains(agrees.constraints[k].id)),
  )
  let conflicts = sk.copy()
  conflicts.add_constraint(Length(l=l[2], value=41.0)) |> ignore
  assert_false(solve_group(conflicts).ok())
}

///|
test "holding one member elsewhere moves the whole group rigidly" {
  let (sk, l, c, _) = profile_group(Fixed)
  solves(sk) |> ignore
  let members = member_points(sk)
  let before = spans(sk, members)
  let (corner, _) = line_ends(sk, l[0])
  let reference = sk.points.map(p => p.pos)
  sk.points[corner].pos = vec(-20.0, 40.0)
  let rep = solve_group(
    sk,
    hold={ points: [corner], radii: [], },
    reference~,
    analysis=StatusOnly,
  )
  assert_true(rep.ok(), msg=@debug.to_string(rep))
  for i, d in spans(sk, members) {
    is_near(d, before[i], 1.0e-9)
  }
  is_near(radius_now(sk, c), 5.0, 1.0e-9)
  is_at(sk.points[corner].pos, vec(-20.0, 40.0), 1.0e-12)
}

///|
test "removing members prunes the group, and its axis goes with the last" {
  let sk = Sketch::new()
  let (l, c) = group_profile(sk)
  let ids = curve_ids(sk, [l[0], l[1], c])
  let made = sk.make_group(ids, Fixed)
  sk.remove_curves([c])
  assert_eq(sk.groups[0].curves, [ids[0], ids[1]])
  assert_eq(sk.groups[0].points.length(), 3)
  assert_true(sk.groups[0].radii.is_empty())
  sk.remove_curves([curve_named(sk, ids[0]), curve_named(sk, ids[1])])
  assert_true(sk.groups.is_empty())
  assert_true(sk.curve_index(made.axis) is None)
  // No axis, no group.
  let sk = Sketch::new()
  let (l, _) = group_profile(sk)
  let made = sk.make_group(curve_ids(sk, l), Fixed)
  sk.remove_curves([curve_named(sk, made.axis)])
  assert_true(sk.groups.is_empty())
  assert_eq(sk.curves.length(), 5)
  assert_true(sk.held_mask() is None)
}

///|
test "a group refuses what cannot be a member" {
  let sk = Sketch::new()
  let (l, _) = group_profile(sk)
  let ids = curve_ids(sk, l)
  fn refused(ids : Array[String]) -> String raise {
    why(() => sk.copy().make_group(ids, Fixed) |> ignore)
  }

  assert_true(refused([]).contains("name the curves"))
  assert_true(refused(["nope"]).contains("nope"))
  let made = sk.make_group([ids[0], ids[1]], Fixed)
  assert_true(refused([ids[1], ids[2]]).contains("already part of group"))
  assert_true(refused([made.axis]).contains("axis"))
}

///|
/// The profile as a rigid group on the sketch's origin, and a line outside whose
/// end is coincident with the rectangle's top right corner.
fn placed_group() -> (Sketch, Array[Int32], Int32, GroupMade, Int32) raise {
  let (sk, l, c, made) = profile_group(Fixed, on_corner=true, name="Plate")
  let o = point_named(sk, made.origin)
  sk.add_constraint(Coincident(p=o, q=0)) |> ignore
  sk.add_constraint(Horizontal(l=curve_named(sk, made.axis))) |> ignore
  let outside = sk.add_line(vec(80.0, 40.0), vec(60.0, 30.0))
  let (_, end) = line_ends(sk, outside)
  let (top_right, _) = line_ends(sk, l[2])
  sk.add_constraint(Coincident(p=end, q=top_right)) |> ignore
  // Only the outside line's start is free.
  solves(sk, dof=2) |> ignore
  (sk, l, c, made, outside)
}

///|
test "a group opened for its contents keeps its place and closes into itself" {
  let (sk, l, c, made, outside) = placed_group()
  let axis = curve_named(sk, made.axis)
  fn still() -> Array[@values.Vec2] raise {
    let (o, x) = line_at(sk, axis)
    let (a, b) = line_at(sk, outside)
    [o, x, a, b]
  }

  let before = still()
  let placing = sk.constraints.map(k => k.id).filter(id => !sk.is_held(id))
  let l0 = sk.groups[0].length
  assert_true(sk.group_refusal(sk.curves[l[0]].id) is Some(_))
  let (released, closed) = sk.open_group(made.group)
  assert_true(closed is None)
  assert_eq(released.restored, made.held)
  assert_true(sk.groups[0].is_open() && sk.groups[0].held.is_empty())
  assert_true(sk.frame_rows().is_empty())
  assert_true(sk.group_refusal(sk.curves[l[0]].id) is None)
  guard! sk.constraints.iter().find_first(k => k.kind is Length(value=40.0, ..))
    is Some(length)
  length.set_value(30.0)
  solves(sk) |> ignore
  assert_eq(still(), before)
  is_near(line_length(sk, l[0]), 30.0, 1.0e-9)
  let shut = sk.close_group(made.group)
  guard! shut.made is Some(again)
  assert_eq((again.group, again.axis), (made.group, made.axis))
  assert_eq(sorted_ids(again.held), sorted_ids(made.held))
  assert_true(shut.added.is_empty() && shut.left_out.is_empty())
  assert_true(!sk.groups[0].is_open())
  assert_eq(sk.groups[0].length, l0)
  assert_true(
    placing.all(id => sk.constraint_index(id) is Some(_) && !sk.is_held(id)),
  )
  solves(sk, dof=2) |> ignore
  assert_eq(still(), before)
  is_near(line_length(sk, l[0]), 30.0, 1.0e-9)
  is_near(radius_now(sk, c), 5.0, 1.0e-9)
  assert_true(
    why(() => sk.close_group(made.group) |> ignore).contains("not open"),
  )
}

///|
test "curves drawn while a group is open join it, deleted ones leave it" {
  let (sk, l, c, made, outside) = placed_group()
  sk.open_group(made.group) |> ignore
  let (_, top_right) = line_ends(sk, l[1])
  let drawn = sk.add_line(vec(0.0, 0.0), vec(20.0, 30.0), a=top_right)
  let drawn = sk.curves[drawn].id
  let circle = sk.curves[c].id
  let outside = sk.curves[outside].id
  sk.remove_curves([c])
  solves(sk) |> ignore
  // The open state is saved, and a design opened closes the group.
  let back = Sketch::from_json(@json.parse(sk.save()))
  assert_true(back == sk && back.groups[0].is_open())
  assert_false(Sketch::open(sk.save()).sketch.groups[0].is_open())
  let as_saved = back.copy()
  as_saved.close_open_groups_as_saved()
  assert_true(!as_saved.groups[0].is_open())
  assert_false(as_saved.groups[0].curves.contains(drawn))
  back.close_open_groups()
  let shut = sk.close_group(made.group)
  assert_eq(shut.added, [drawn])
  assert_true(sk.groups[0].curves.contains(drawn))
  assert_false(sk.groups[0].curves.contains(circle))
  assert_true(sk.groups[0].radii.is_empty())
  assert_eq(back.groups, sk.groups)
  assert_false(sk.groups[0].curves.contains(outside))
  solves(sk) |> ignore
}

///|
test "an open group that lost every member goes when it closes" {
  let (sk, l, c, made, _) = placed_group()
  sk.open_group(made.group) |> ignore
  sk.remove_curves(l + [c])
  assert_true(sk.groups[0].is_open() && sk.groups[0].curves.is_empty())
  assert_true(sk.close_group(made.group).made is None)
  assert_true(sk.groups.is_empty() && sk.curve_index(made.axis) is None)
}

///|
test "a free group's driving size keeps driving through an edit" {
  let (sk, l, _, made) = profile_group(Free)
  let size = sk.add_constraint(Length(l=l[0], value=80.0))
  solves(sk, dof=3) |> ignore
  let (released, _) = sk.open_group(made.group)
  assert_eq(released.dropped, [])
  guard! sk.groups[0].open is Some(open)
  assert_eq(open.driving, [size])
  solves(sk) |> ignore
  guard! sk.close_group(made.group).made is Some(again)
  assert_false(again.held.contains(size))
  solves(sk, dof=3) |> ignore
  is_near(sk.groups[0].length, 40.0, 1.0e-9)
}

///|
test "opening a group closes the open one" {
  let sk = Sketch::new()
  let (l, c) = group_profile(sk)
  let first = sk.make_group(curve_ids(sk, [l[0], l[1]]), Fixed)
  let second = sk.make_group(curve_ids(sk, [l[2], l[3], c]), Fixed)
  sk.open_group(first.group) |> ignore
  let (_, closed) = sk.open_group(second.group)
  assert_eq(closed, Some(first.group))
  assert_true(!sk.groups[0].is_open() && sk.groups[1].is_open())
  assert_eq(sk.open_group_now().map(b => b.id), Some(second.group))
}

///|
test "groups check out unless a length is no number" {
  let (sk, _, _, _) = profile_group(Free, name="Plate")
  sk.validate_groups()
  sk.groups[0].length = @double.not_a_number
  assert_true(why(() => sk.validate_groups()).contains("has an invalid length"))
}

///|
test "a group of three hundred points solves" {
  let sk = Sketch::new()
  let ids = []
  for i in 0..<150 {
    let x = i.to_double() * 3.0
    let l = sk.add_line(vec(x, 0.0), vec(x + 2.0, 1.0 + (i % 7).to_double()))
    ids.push(sk.curves[l].id)
  }
  let made = sk.make_group(ids, Fixed)
  let o = sk.points[point_named(sk, made.origin)]
  o.pos = o.pos + vec(0.5, -0.25)
  solves(sk, dof=3) |> ignore
}

///|
test "a group made at a point and angle keeps its members where they were" {
  let sk = Sketch::new()
  let ids = []
  let n = 900
  for i in 0..<n {
    let x = i.to_double() * 0.1
    let l = sk.add_line(vec(x, 0.0), vec(x + 0.05, 1.0 + (i % 3).to_double()))
    ids.push(sk.curves[l].id)
  }
  for bad in [@double.not_a_number, @double.infinity] {
    why(() => {
      sk.copy().make_group_at([ids[0]], Fixed, vec(0.0, 0.0), bad) |> ignore
    })
    |> ignore
    why(() => {
      sk.copy().make_group_at([ids[0]], Fixed, vec(bad, 0.0), 0.0) |> ignore
    })
    |> ignore
  }
  let before = sk.points.map(p => p.pos)
  let made = sk.make_group_at(ids, Fixed, vec(-20.0, 5.0), radians(40.0))
  assert_eq(sk.groups[0].curves.length(), n)
  for i, p in before {
    assert_eq(sk.points[i].pos, p)
  }
  assert_eq(sk.points[point_named(sk, made.origin)].pos, vec(-20.0, 5.0))
  let (a, b) = line_at(sk, curve_named(sk, made.axis))
  is_at(a, vec(-20.0, 5.0), 1.0e-12)
  is_near((b - a).angle(), radians(40.0), 1.0e-12)
  is_near(a.dist(b), sk.groups[0].length, 1.0e-9)
  solves(sk, dof=3) |> ignore
}

///|
test "a profile group of three hundred points is placed, dragged and moved" {
  let (sk, made, pts) = polyline_group(300, Fixed)
  let o = point_named(sk, made.origin)
  let axis = curve_named(sk, made.axis)
  let probe = Array::makei(20, i => pts[i * 15])
  let shape = spans(sk, probe)
  fn same_shape(sk : Sketch) -> Unit raise {
    for i, d in spans(sk, probe) {
      is_near(d, shape[i], 1.0e-9)
    }
  }

  let placed = sk.copy()
  placed.add_constraint(Coincident(p=o, q=0)) |> ignore
  placed.add_constraint(LineAngle(l=axis, value=radians(40.0))) |> ignore
  solves(placed.copy(), dof=0) |> ignore
  let rep = constructed_whole(placed)
  assert_true(rep.ok() && rep.dof == 0)
  assert_true(rep.point_determined.all(d => d))
  same_shape(placed)
  is_at(placed.points[o].pos, vec(0.0, 0.0), 1.0e-12)

  let free = sk.copy()
  solves(free) |> ignore
  let grip = pts[0]
  let start = free.points[grip].pos
  for f in 1..<21 {
    let reference = free.points.map(p => p.pos)
    free.points[grip].pos = start +
      vec(f.to_double() * 0.5, f.to_double() * 0.3)
    let frame = solve_group(
      free,
      hold={ points: [grip], radii: [], },
      reference~,
      analysis=StatusOnly,
    )
    assert_true(frame.ok(), msg="frame \{f}")
  }
  same_shape(free)
  is_at(free.points[grip].pos, start + vec(10.0, 6.0), 1.0e-12)

  let moved = free.copy()
  let (turn, shift) = (unit_at(radians(30.0)), vec(15.0, -4.0))
  for p in pts + [o, line_ends(moved, axis).1] {
    let q = moved.points[p]
    q.pos = turn.scale(q.pos.x) + turn.perp().scale(q.pos.y) + shift
  }
  let put = moved.points.map(p => p.pos)
  solves(moved, dof=3) |> ignore
  same_shape(moved)
  for i, p in moved.points {
    is_at(p.pos, put[i], 1.0e-9)
  }
}

///|
test "a group's members held by other constraints can make it too large" {
  let (sk, made, pts) = polyline_group(2100, Fixed)
  for p in pts {
    let q = sk.add_point(sk.points[p].pos + vec(1.0, 0.0))
    sk.add_constraint(DistanceX(p~, q~, value=1.0)) |> ignore
  }
  let rep = sk.solve()
  assert_true(!rep.ok() && rep.oversized is Some(_) && rep.oversized_group)
  let why = rep.failure(f => f)
  assert_true(why.contains("a sketch group joins to its axis"))
  assert_true(why.contains("fix both ends of its axis"))
  let (o, x) = line_ends(sk, curve_named(sk, made.axis))
  sk.add_constraint(Fix(p=o)) |> ignore
  sk.add_constraint(Fix(p=x)) |> ignore
  let rep = sk.solve()
  assert_true(rep.ok() && rep.oversized is None && !rep.oversized_group)
}

///|
test "ungrouping a resized free group keeps its dimensions at the new size" {
  let (sk, l, _, made) = profile_group(Free)
  sk.add_constraint(Length(l=l[0], value=80.0)) |> ignore
  solves(sk) |> ignore
  let (_, released) = sk.ungroup(made.group)
  assert_eq(released.restored, made.held)
  solves(sk) |> ignore
  guard! sk.constraints.iter().find_first(k => k.kind is Radius(..))
    is Some({ kind: Radius(value~, ..), .. })
  is_near(value, 10.0, 1.0e-9)
  is_near(line_length(sk, l[1]), 40.0, 1.0e-9)
}

///|
/// A fixed line at 30°.
fn add_slope(sk : Sketch) -> Int32 raise SketchError {
  let slope = sk.add_line(
    vec(-50.0, 0.0),
    vec(-50.0, 0.0) + unit_at(radians(30.0)).scale(20.0),
  )
  sk.curves[slope].fixed = true
  slope
}

///|
test "ungrouping a turned group drops the relations that no longer hold" {
  let (sk, l, _, made) = profile_group(Fixed)
  let slope = add_slope(sk)
  sk.add_constraint(Parallel(a=l[0], b=slope)) |> ignore
  solves(sk) |> ignore
  let (_, released) = sk.ungroup(made.group)
  // The horizontals and verticals; the lengths and the radius stay.
  assert_eq(released.dropped.length(), 4)
  assert_eq(released.restored.length(), 3)
  solves(sk) |> ignore
}

///|
/// Of the engine's tests: a direction becomes one relative to the axis.
test "opening a turned group puts its directions onto its axis" {
  let (sk, l, _, made) = profile_group(Fixed)
  let slope = add_slope(sk)
  let axis = curve_named(sk, made.axis)
  sk.add_constraint(Parallel(a=axis, b=slope)) |> ignore
  sk.add_constraint(Coincident(p=point_named(sk, made.origin), q=0)) |> ignore
  solves(sk) |> ignore
  let (released, _) = sk.open_group(made.group)
  assert_eq(released.dropped, [])
  assert_eq(released.restored, made.held)
  let mut parallel = 0
  let mut square = 0
  for c in sk.constraints {
    match c.kind {
      Parallel(b~, ..) if b == axis && made.held.contains(c.id) => parallel += 1
      Perpendicular(b~, ..) if b == axis => square += 1
      _ => ()
    }
  }
  assert_eq((parallel, square), (2, 2))
  guard! sk.constraints.iter().find_first(k => k.kind is Length(value=40.0, ..))
    is Some(length)
  length.set_value(30.0)
  solves(sk) |> ignore
  let (a, b) = line_at(sk, l[0])
  is_near((b - a).angle(), radians(30.0), 1.0e-9)
  is_near(a.dist(b), 30.0, 1.0e-9)
}

///|
test "a group far from its origin checks out" {
  let sk = Sketch::new()
  let l = sk.add_line(vec(5000.0, 0.0), vec(5000.002, 0.0))
  sk.make_group(curve_ids(sk, [l]), Fixed, origin=0) |> ignore
  sk.validate_groups()
  assert_eq(sk.groups[0].length, 5000.0)
  let free = curve_ids(sk, [sk.add_line(vec(0.0, 0.0), vec(10.0, 0.0))])
  sk.copy().make_group(free, Fixed, name="x".repeat(MAX_GROUP_NAME)) |> ignore
  let err = why(() => {
    sk.copy().make_group(free, Fixed, name="x".repeat(MAX_GROUP_NAME + 1))
    |> ignore
  })
  assert_true(err.contains("name"))
}

///|
test "a removed member's own points leave the group" {
  let sk = Sketch::new()
  let (l, _) = group_profile(sk)
  sk.make_group(curve_ids(sk, [l[0], l[1]]), Fixed) |> ignore
  let corner = sk.points[line_ends(sk, l[0]).0].id
  sk.remove_curves([l[0]])
  // The left side still uses it.
  assert_true(sk.point_index(corner) is Some(_))
  assert_true(sk.groups[0].points.all(p => p.0 != corner))
  assert_eq(sk.groups[0].points.length(), 2)
}

///|
test "a group's axis gets a tidy length" {
  assert_eq(tidy(7.07), 5.0)
  assert_eq(tidy(8.0), 10.0)
  assert_eq(tidy(1.4), 1.0)
  assert_eq(tidy(0.03), 0.02)
  assert_eq(tidy(160.0), 200.0)
}

///|
test "a held constraint leaving the group drives again" {
  let sk = Sketch::new()
  let a = sk.add_line(vec(0.0, 0.0), vec(10.0, 0.0))
  let b = sk.add_line(vec(20.0, 0.0), vec(30.0, 0.0))
  let (_, a_end) = line_ends(sk, a)
  let (b_start, _) = line_ends(sk, b)
  sk.add_line(vec(20.0, 0.0), vec(20.0, 10.0), a=b_start) |> ignore
  let d = sk.add_constraint(Distance(p=a_end, q=b_start, value=10.0))
  let made = sk.make_group(curve_ids(sk, [a, b]), Fixed)
  assert_true(made.held.contains(d))
  sk.remove_curves([b])
  sk.prune_groups_and_axes()
  assert_false(sk.groups[0].held.contains(d))
  assert_true(sk.constraint_index(d) is Some(_))
  sk.validate_groups()
}

///|
test "a group holding an outside constraint is refused" {
  let sk = Sketch::new()
  let a = sk.add_line(vec(0.0, 0.0), vec(10.0, 0.0))
  let c = sk.add_line(vec(0.0, 5.0), vec(10.0, 5.0))
  let outside = sk.add_constraint(Horizontal(l=c))
  sk.make_group(curve_ids(sk, [a]), Fixed) |> ignore
  sk.validate_groups()
  sk.groups[0].held.push(outside)
  assert_true(why(() => sk.validate_groups()).contains(outside))
}

///|
test "an out of range group scale changes nothing" {
  let sk = Sketch::new()
  let a = sk.add_line(vec(0.0, 0.0), vec(10.0, 0.0))
  let b = sk.add_line(vec(0.0, 50.0), vec(10.0, 50.0))
  let first = sk.make_group(curve_ids(sk, [a]), Fixed).group
  let second = sk.make_group(curve_ids(sk, [b]), Fixed).group
  sk.groups[1].length = 20000.0
  let before = sk.groups.map(b => b.length)
  why(() => sk.scale_group_lengths([first, second], 100000.0)) |> ignore
  assert_eq(sk.groups.map(b => b.length), before)
  sk.scale_group_lengths([first], 2.0)
  assert_eq(sk.groups.map(b => b.length), [2.0 * before[0], before[1]])
}

///|
/// Not among the original's tests of this crate: the queries its commands ask.
test "what an edit of an open group changed outside it is named" {
  let (sk, l, _, made, outside) = placed_group()
  let line = sk.curves[l[0]].id
  assert_eq(
    sk.loose_inside_closed([Constraint::of("new", Horizontal(l=l[0]))]),
    Some(("new", "Plate")),
  )
  assert_true(sk.locks_a_closed_group(Horizontal(l=l[0])))
  assert_false(sk.locks_a_closed_group(Horizontal(l=outside)))
  assert_true(sk.inside_a_group(Horizontal(l=l[0])))
  assert_eq(
    sk.closed_group_with("mid:\{line}").map(b => b.id),
    Some(made.group),
  )
  assert_eq(sk.groups_touching([l[1]], []), [made.group])
  assert_eq(sk.groups_touching([outside], []), [])
  sk.open_group(made.group) |> ignore
  assert_true(sk.closed_group_with(line) is None)
  assert_eq(sorted_ids(sk.would_hold(sk.groups[0])), sorted_ids(made.held))
  let before = sk.copy()
  sk.points[line_ends(sk, l[0]).1].pos = vec(41.0, 0.0)
  sk.add_constraint(Horizontal(l=l[0])) |> ignore
  assert_eq(sk.outside_change(before), None)
  let moved = sk.copy()
  let start = moved.points[line_ends(moved, outside).0]
  start.pos = vec(81.0, 40.0)
  assert_eq(moved.outside_change(before), Some(start.id))
  let tied = sk.copy()
  let id = tied.add_constraint(Horizontal(l=outside))
  assert_eq(tied.outside_change(before), Some(id))
  let gone = sk.copy()
  let id = gone.curves[outside].id
  gone.remove_curves([outside])
  assert_eq(gone.outside_change(before), Some(id))
}

///|
/// Members come and go by `edit_group`, and a group is made on a given line.
test "a group is edited, and made on a line of the sketch" {
  let sk = Sketch::new()
  let (l, c) = group_profile(sk)
  let ids = curve_ids(sk, l + [c])
  let base = sk.add_line(vec(0.0, 0.0), vec(10.0, 0.0))
  let axis = sk.curves[base].id
  let made = sk.make_group_on(ids[:4].to_owned(), axis, Fixed, name="Plate")
  assert_eq((made.axis, sk.groups[0].length), (axis, 10.0))
  assert_eq(made.held.length(), 6)
  let (again, released) = sk.edit_group(
    made.group,
    scale=Free,
    name="",
    add=[ids[4]],
    remove=[ids[0]],
  )
  assert_eq(sk.groups[0].name, None)
  assert_eq(sk.groups[0].curves, [ids[1], ids[2], ids[3], ids[4]])
  // The radius joins; the bottom side's horizontal and length drive again.
  assert_eq(again.held.length(), 5)
  assert_eq(released.restored.length(), 2)
  assert_eq(released.dropped, [])
  solves(sk) |> ignore
  assert_true(
    why(() => sk.edit_group(made.group, remove=[ids[0]]) |> ignore).contains(
      "is not a member",
    ),
  )
}
