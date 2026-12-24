// The tests of `crates/sketch/src/tests.rs` on what the constructive seed makes
// of groups.

///|
/// Solve with and without the seed: the seed leaves the iteration nothing to do,
/// and both solves agree.
fn constructed_whole(sk : Sketch) -> SolveReport raise {
  let plain = sk.copy()
  lm_vars.val = 0
  let rep = seeded(true, () => sk.solve())
  assert_eq(lm_vars.val, 0)
  let without = seeded(false, () => plain.solve())
  assert_eq((without.status, without.dof), (rep.status, rep.dof))
  assert_eq(without.point_determined, rep.point_determined)
  for i, p in sk.points {
    is_at(p.pos, plain.points[i].pos, 1.0e-9, what="point \{i} unseeded")
  }
  for i, c in sk.curves {
    if c.kind is Circle(..) {
      is_near(radius_now(sk, i), radius_now(plain, i), 1.0e-9)
    }
  }
  rep
}

///|
fn placed_by(seed : Seed, p : Int32) -> String {
  match seed.placed_by[p] {
    Some(TwoLoci(a~, b~, transversal~)) =>
      "\{a} \{b}" + (if transversal { "" } else { " touching" })
    Some(Given) => "given"
    Some(Clustered) => "cluster"
    Some(Float) => "float"
    None => "none"
  }
}

///|
fn assert_same_spans(
  sk : Sketch,
  members : Array[Int32],
  shape : Array[Double],
) -> Unit raise {
  for i, d in spans(sk, members) {
    is_near(d, shape[i], 1.0e-9)
  }
}

///|
/// The axis' end comes from its length and direction, every member from the
/// frame, the circle's radius from the group's length.
test "the seed constructs a rigid group from its origin and axis angle" {
  let (sk, l, c, made) = profile_group(Fixed)
  let (o, axis) = (point_named(sk, made.origin), curve_named(sk, made.axis))
  let (_, x) = line_ends(sk, axis)
  sk.add_constraint(Coincident(p=o, q=0)) |> ignore
  sk.add_constraint(LineAngle(l=axis, value=radians(25.0))) |> ignore
  let members = member_points(sk)
  let shape = spans(sk, members)
  let seed = seed_of(sk)
  assert_eq(placed_by(seed, o), "0 0")
  for p in [x, ..members] {
    assert_eq(placed_by(seed, p), "\{o} \{o}", msg="point \{p}")
  }
  assert_eq(seed.radius[c], Some(5.0))
  let rows = sk.frame_rows()[0]
  let from = seed.pos[o].unwrap()
  let d = seed.pos[x].unwrap() - from
  is_near(d.len(), rows.length, 1.0e-12)
  is_near(d.angle(), radians(25.0), 1.0e-12)
  for entry in rows.points {
    let (p, at) = entry
    is_at(
      seed.pos[p].unwrap(),
      from + d.scale(at.x) + d.perp().scale(at.y),
      1.0e-12,
    )
  }
  let rep = constructed_whole(sk)
  assert_true(rep.ok())
  assert_eq((rep.dof, rep.iterations), (0, 0))
  assert_same_spans(sk, members, shape)
  let (a, b) = line_at(sk, l[0])
  is_near((b - a).angle(), radians(25.0), 1.0e-9)
}

///|
/// Two corners coincident with fixed points: the group is a cluster, its axis
/// grown by the frame, that lands on them exactly.
test "the seed lands a rigid group on two fixed points" {
  let (sk, l, c, made) = profile_group(Fixed)
  let (o, axis) = (point_named(sk, made.origin), curve_named(sk, made.axis))
  let (_, x) = line_ends(sk, axis)
  let (corner, _) = line_ends(sk, l[0])
  let (_, far) = line_ends(sk, l[1])
  let diagonal = sk.points[far].pos - sk.points[corner].pos
  let at = vec(100.0, -30.0)
  let turn = unit_at(radians(25.0))
  let g1 = sk.add_point(at)
  let g2 = sk.add_point(
    at + turn.scale(diagonal.x) + turn.perp().scale(diagonal.y),
  )
  for pair in [(g1, corner), (g2, far)] {
    sk.add_constraint(Fix(p=pair.0)) |> ignore
    sk.add_constraint(Coincident(p=pair.0, q=pair.1)) |> ignore
  }
  let members = member_points(sk)
  let shape = spans(sk, members)
  let seed = seed_of(sk)
  for p in [..members, o, x] {
    if p != corner && p != far {
      assert_eq(placed_by(seed, p), "cluster", msg="point \{p}")
    }
  }
  let rep = constructed_whole(sk)
  assert_true(rep.ok())
  assert_eq((rep.dof, rep.iterations), (0, 0))
  assert_same_spans(sk, members, shape)
  is_at(sk.points[corner].pos, at, 1.0e-12)
  is_near(radius_now(sk, c), 5.0, 1.0e-12)
}

///|
/// A free group sized by a length between members has no rigid pair to construct
/// from. With its origin and a member pinned, the frame gives the axis' end.
test "a free group is iterated unless two of its points are placed" {
  let (sk, l, c, made) = profile_group(Free)
  let (o, axis) = (point_named(sk, made.origin), curve_named(sk, made.axis))
  let (_, x) = line_ends(sk, axis)
  let sized = sk.copy()
  sized.add_constraint(Coincident(p=o, q=0)) |> ignore
  sized.add_constraint(Horizontal(l=axis)) |> ignore
  sized.add_constraint(Length(l=l[0], value=80.0)) |> ignore
  let seed = seed_of(sized)
  for p in [x, ..member_points(sized)] {
    assert_eq(placed_by(seed, p), "none", msg="point \{p}")
  }
  assert_true(seed.radius[c] is None)
  lm_vars.val = 0
  let rep = sized.solve()
  assert_true(lm_vars.val > 0)
  assert_true(rep.ok() && rep.dof == 0)
  is_near(line_length(sized, l[1]), 40.0, 1.0e-9)
  is_near(radius_now(sized, c), 10.0, 1.0e-9)

  let pinned = sk.copy()
  let (corner, _) = line_ends(pinned, l[0])
  let g = pinned.add_point(vec(-50.0, -12.0))
  pinned.add_constraint(Fix(p=g)) |> ignore
  pinned.add_constraint(Coincident(p=o, q=0)) |> ignore
  pinned.add_constraint(Coincident(p=corner, q=g)) |> ignore
  let seed = seed_of(pinned)
  assert_eq(placed_by(seed, x), "\{corner} \{corner}")
  let grown = vec(-50.0, -12.0).len() / vec(10.0, 5.0).dist(vec(30.0, 15.0))
  is_near(seed.radius[c].unwrap(), 5.0 * grown, 1.0e-9)
  let rep = constructed_whole(pinned)
  assert_true(rep.ok())
  assert_eq((rep.dof, rep.iterations), (0, 0))
}

///|
/// A group turned off its horizontals is constructed from its frame alone.
test "the seed reads no constraint a group holds" {
  let (sk, l, _, made) = profile_group(Fixed)
  let (o, axis) = (point_named(sk, made.origin), curve_named(sk, made.axis))
  let slope = add_slope(sk)
  sk.add_constraint(Parallel(a=axis, b=slope)) |> ignore
  sk.add_constraint(Coincident(p=o, q=0)) |> ignore
  let seed = seed_of(sk)
  for p in member_points(sk) {
    assert_true(seed.placed_by[p] is Some(_), msg="point \{p}")
  }
  let rep = constructed_whole(sk)
  assert_true(rep.ok() && rep.dof == 0)
  let (a, b) = line_at(sk, l[0])
  is_near((b - a).angle(), radians(30.0), 1.0e-9)
}
