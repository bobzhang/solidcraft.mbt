// The tests of members in `crates/feature-frames/src/prism_tests.rs` and `tests/frame_trim.rs`, with
// their numbers.

///|
let half_root : Double = 0.7071067811865476

///|
let square_ends : MemberEnds = (None, None)

///|
/// The plane through `o` with unit normal `n`, as the original's tests make it.
fn plane_at(o : @values.Vec3, n : @values.Vec3) -> @values.Plane {
  let up = if n.y.abs() > 0.9 { axis_x } else { axis_y }
  let x = (up - n.scale(up.dot(n))).unit3().unwrap()
  { origin: o, x, y: n.cross(x), }
}

///|
fn close_to(a : Double, b : Double) -> Unit raise {
  if !((a - b).abs() < 1.0e-9) {
    fail("\{a} isn't \{b}")
  }
}

///|
/// A `w` × `w` bar centred on the line from `a` to `b` along +x, its section in y and z.
fn bar_along_x(a : Double, b : Double, w : Double) -> StraightMember raise {
  let h = w / 2.0
  StraightMember::along(
    { origin: v3(a, 0.0, 0.0), x: axis_y, y: axis_z, },
    v3(a, 0.0, 0.0),
    v3(b, 0.0, 0.0),
    v2(-h, -h),
    v2(h, h),
  )
}

///|
/// A 45 × 45 post along +y at x = 0 from y = −100 to 100 (its section's x is world −x, y up).
fn post_along_y() -> StraightMember raise {
  StraightMember::along(
    { origin: v3(0.0, -100.0, 0.0), x: v3(-1.0, 0.0, 0.0), y: axis_z, },
    v3(0.0, -100.0, 0.0),
    v3(0.0, 100.0, 0.0),
    v2(-22.5, -22.5),
    v2(22.5, 22.5),
  )
}

///|
fn[T] refused_as(
  run : () -> T raise MemberRefused,
  why : MemberRefusal,
) -> Unit raise {
  let said = try run() catch {
    MemberRefused(said) => said
  } noraise {
    _ => fail("not refused")
  }
  assert_true(said == why)
}

///|
test "a_line_without_length_or_a_section_without_area_is_degenerate" {
  let f : @values.Plane = { origin: v3(0.0, 0.0, 0.0), x: axis_y, y: axis_z, }
  let p = v3(0.0, 0.0, 0.0)
  refused_as(
    () => StraightMember::along(f, p, p, v2(-1.0, -1.0), v2(1.0, 1.0)),
    Degenerate,
  )
  refused_as(
    () => StraightMember::along(f, p, axis_x, v2(1.0, 1.0), v2(-1.0, -1.0)),
    Degenerate,
  )
}

///|
test "a_members_own_fields_make_it_again_and_others_are_degenerate" {
  let m = bar_along_x(-20.0, 80.0, 45.0)
  for m in [m, post_along_y()] {
    assert_true(
      StraightMember::from_parts(m.frame, m.dir, m.length, m.lo, m.hi) == m,
    )
  }
  let nan = @double.not_a_number
  let inf = @double.infinity
  for
    bad in [
      (m.dir.scale(2.0), m.length, m.lo),
      (v3(nan, 0.0, 0.0), m.length, m.lo),
      (m.dir, 0.0, m.lo),
      (m.dir, nan, m.lo),
      (m.dir, m.length, v2(30.0, 0.0)),
      (m.dir, inf, m.lo),
      (m.dir, m.length, v2(-inf, m.lo.y)),
    ] {
    refused_as(
      () => StraightMember::from_parts(m.frame, bad.0, bad.1, bad.2, m.hi),
      Degenerate,
    )
  }
  let zero = v3(0.0, 0.0, 0.0)
  let flat = { ..m.frame, x: zero, y: zero, }
  let far = { ..m.frame, origin: v3(-20.0, nan, 0.0), }
  let skew = { ..m.frame, y: v3(0.0, half_root, half_root), }
  let a = v3(-20.0, 0.0, 0.0)
  let b = v3(80.0, 0.0, 0.0)
  for frame in [flat, far] {
    refused_as(
      () => StraightMember::from_parts(frame, m.dir, m.length, m.lo, m.hi),
      Degenerate,
    )
  }
  for frame in [flat, skew] {
    refused_as(() => StraightMember::along(frame, a, b, m.lo, m.hi), Degenerate)
  }
  refused_as(
    () => StraightMember::along(m.frame, a, b, m.lo, v2(inf, m.hi.y)),
    Degenerate,
  )
}

///|
/// The plane x + z = 150 cuts a 10 × 10 bar along x: its middle line at 150, its corners at 145 and 155.
test "a_slanted_end_crosses_the_middle_line_where_the_plane_does" {
  let m = bar_along_x(0.0, 100.0, 10.0)
  let ends : MemberEnds = (
    None,
    Some(plane_at(v3(150.0, 0.0, 0.0), v3(half_root, 0.0, half_root))),
  )
  let a = m.axis(ends)
  close_to(a.t0, 0.0)
  close_to(a.t1, 150.0)
  close_to(a.length, 150.0)
  let e = m.extent(ends)
  close_to(e.from, 0.0)
  close_to(e.to, 155.0 + 10.0 + 1.0)
  assert_true(e.cut == (false, true))
  let e = m.extent(square_ends)
  close_to(e.from, 0.0)
  close_to(e.to, 100.0)
  assert_true(e.cut == (false, false))
}

///|
test "parallel_slanted_ends_leave_a_short_member_and_crossing_ends_are_refused" {
  let m = bar_along_x(0.0, 30.0, 45.0)
  let start = Some(plane_at(v3(0.0, 0.0, 0.0), v3(-half_root, -half_root, 0.0)))
  let parallel : MemberEnds = (
    start,
    Some(plane_at(v3(30.0, 0.0, 0.0), v3(half_root, half_root, 0.0))),
  )
  assert_true(m.extent(parallel).cut == (true, true))
  close_to(m.axis(parallel).length, 30.0)
  let crossing : MemberEnds = (
    start,
    Some(plane_at(v3(30.0, 0.0, 0.0), v3(half_root, -half_root, 0.0))),
  )
  refused_as(() => m.extent(crossing), EndsCross)
}

///|
test "end_planes_facing_into_the_member_running_along_it_or_too_far_are_refused" {
  let m = bar_along_x(0.0, 100.0, 10.0)
  let ends = (o, n) => {
    let made : MemberEnds = (None, Some(plane_at(o, n)))
    made
  }
  refused_as(
    () => m.extent(ends(v3(90.0, 0.0, 0.0), v3(-1.0, 0.0, 0.0))),
    WrongWay,
  )
  let along = ends(v3(0.0, 50.0, 0.0), axis_y)
  refused_as(() => m.extent(along), WrongWay)
  refused_as(() => m.axis(along), RunsAlong)
  refused_as(() => m.extent(ends(v3(2.0e6, 0.0, 0.0), axis_x)), TooFar)
}

///|
test "a_trim_to_a_plane_moves_the_nearer_end_short_of_it_by_the_gap" {
  let m = bar_along_x(0.0, 100.0, 10.0)
  let a = m.axis(square_ends)
  let target = plane_at(v3(150.0, 0.0, 0.0), v3(-1.0, 0.0, 0.0))
  let (which, cut) = m.to_plane(a, Nearer, target, 2.0).unwrap()
  assert_eq(which, 1)
  close_to(cut.origin.x, 148.0)
  close_to(cut.normal.x, 1.0)
  let (which, cut) = m.to_plane(a, Start, target, 0.0).unwrap()
  assert_eq(which, 0)
  close_to(cut.origin.x, 150.0)
  close_to(cut.normal.x, -1.0)
  assert_true(
    m.to_plane(a, Nearer, plane_at(v3(0.0, 30.0, 0.0), axis_y), 0.0) is None,
  )
}

///|
test "a_trim_to_a_point_or_a_line_cuts_square_or_through_the_line" {
  let m = bar_along_x(0.0, 100.0, 10.0)
  let a = m.axis(square_ends)
  let (which, cut) = m.to_point(a, Nearer, v3(150.0, 30.0, 7.0), 2.0).unwrap()
  assert_eq(which, 1)
  close_to(cut.origin.x, 148.0)
  close_to(cut.normal.x, 1.0)
  let (which, cut) = m
    .to_line(a, Nearer, v3(150.0, -50.0, 0.0), v3(1.0, 1.0, 0.0), 0.0)
    .unwrap()
  assert_eq(which, 1)
  let n = v3(half_root, -half_root, 0.0)
  close_to(cut.normal.dot(n), 1.0)
  close_to((v3(200.0, 0.0, 0.0) - cut.origin).dot(n), 0.0)
  let at = v3(0.0, 30.0, 0.0)
  refused_as(() => m.to_line(a, Nearer, at, v3(2.0, 0.0, 0.0), 0.0), RunsAlong)
  refused_as(() => m.to_line(a, Nearer, at, v3(0.0, 0.0, 0.0), 0.0), Degenerate)
}

///|
test "gap_moves_stand_off_each_flat_face_and_fill_the_corners_between_them" {
  let moves = cope_gap_moves(
    [axis_x, -axis_x, axis_y, -axis_y, axis_z, -axis_z, axis_x],
    2.0,
  )
  assert_eq(moves.length(), 6 + 12)
  assert_true(moves.contains(v3(2.0, 0.0, 0.0)))
  assert_true(moves.iter().any(m => m.dist(v3(0.0, -2.0, 2.0)) == 0.0))
  assert_true(!moves.iter().any(m => m.len() == 0.0))
  let s = 0.75.sqrt()
  let c = 0.5
  let m = cope_gap_moves([axis_x, v3(c, s, 0.0)], 2.0)[2]
  close_to(m.x, 2.0)
  close_to(m.x * c + m.y * s, 2.0)
  assert_eq(
    cope_gap_moves([v3(@double.not_a_number, 0.0, 0.0)], 2.0).length(),
    0,
  )
}

///|
test "a_run_on_goes_a_sections_reach_past_the_box" {
  let m = bar_along_x(0.0, 100.0, 10.0)
  let reach = 10.0 * 2.0.sqrt()
  let r = m.run_on(
    square_ends,
    Nearer,
    v3(200.0, -50.0, -50.0),
    v3(210.0, 50.0, 50.0),
    zero2,
  )
  assert_eq(r.which, 1)
  close_to(r.cut.origin.x, 210.0 + reach)
  close_to(r.cut.normal.x, 1.0)
  close_to(r.keep.x, reach)
  close_to(r.past.x, 210.0 + reach * 0.5)
  let r = m.run_on(
    square_ends,
    Nearer,
    v3(-60.0, -5.0, -5.0),
    v3(-50.0, 5.0, 5.0),
    zero2,
  )
  assert_eq(r.which, 0)
  close_to(r.cut.origin.x, -60.0 - reach)
  close_to(r.cut.normal.x, -1.0)
  close_to(r.keep.x, 100.0 - reach)
}

///|
test "a_butt_joint_cuts_the_nearer_end_on_the_targets_side_facing_it" {
  let post = post_along_y()
  let post_axis = post.axis(square_ends)
  let rail = bar_along_x(100.0, 300.0, 45.0)
  let rail_axis = rail.axis(square_ends)
  let met = rail.butt(rail_axis, Nearer, post, post_axis, None, 0.0)
  guard met is Some((which, cut)) else { fail("no butt") }
  assert_eq(which, 0)
  close_to(cut.origin.x, 22.5)
  close_to(cut.normal.x, -1.0)
  assert_true(
    rail.butt(rail_axis, Nearer, post, post_axis, Some(Left), 0.0) == met,
  )
  refused_as(
    () => rail.butt(rail_axis, Nearer, post, post_axis, Some(Right), 0.0),
    FacesAway,
  )
  let beside = StraightMember::along(
    { origin: v3(100.0, 200.0, 0.0), x: axis_y, y: axis_z, },
    v3(100.0, 200.0, 0.0),
    v3(300.0, 200.0, 0.0),
    v2(-22.5, -22.5),
    v2(22.5, 22.5),
  )
  let beside_axis = beside.axis(square_ends)
  assert_true(
    beside.butt(beside_axis, Nearer, post, post_axis, None, 0.0) is None,
  )
  assert_true(
    rail.butt(rail_axis, Nearer, beside, beside_axis, None, 0.0) is None,
  )
}

///|
fn across_x(x : Double) -> @values.Plane {
  { origin: v3(x, 0.0, 0.0), x: axis_y, y: axis_z, }
}

///|
/// The plane of a cut square to x, its x along world y.
fn cut_plane(c : EndPlane) -> @values.Plane {
  { origin: c.origin, x: axis_y, y: v3(-c.normal.z, 0.0, c.normal.x), }
}

///|
fn trim_refused(
  m : StraightMember,
  ends : MemberEnds,
  targets : Array[TrimTarget],
  why : TrimRefusal,
) -> Unit raise {
  let said = try m.trim(ends, Nearer, targets, 0.0) catch {
    TrimRefused(said) => said
  } noraise {
    _ => fail("not refused")
  }
  assert_true(said == why)
}

///|
test "a_rail_butted_to_a_post_and_cut_to_a_plane_moves_each_end_once" {
  let rail = bar_along_x(100.0, 300.0, 45.0)
  let cuts = rail.trim(
    square_ends,
    Nearer,
    [
      Side(target=post_along_y(), ends=square_ends, side=None),
      ToPlane(across_x(250.0)),
    ],
    0.0,
  )
  guard cuts is (Some(start), Some(end)) else { fail("an end isn't cut") }
  close_to(start.origin.x, 22.5)
  close_to(start.normal.x, -1.0)
  close_to(end.origin.x, 250.0)
  close_to(end.normal.x, 1.0)
  let ends : MemberEnds = (Some(cut_plane(start)), Some(cut_plane(end)))
  close_to(rail.axis(ends).length, 227.5)
  let e = rail.extent(ends)
  assert_true(e.cut == (false, false))
  close_to(e.from, 22.5 - 100.0)
  close_to(e.to, 150.0)
}

///|
test "two_targets_on_one_end_or_none_meeting_the_member_are_refused" {
  let rail = bar_along_x(100.0, 300.0, 45.0)
  trim_refused(
    rail,
    square_ends,
    [
      Side(target=post_along_y(), ends=square_ends, side=None),
      ToPlane(across_x(0.0)),
    ],
    SameEnd(first=0, second=1, end=0),
  )
  trim_refused(
    rail,
    square_ends,
    [ToPlane({ origin: v3(0.0, 50.0, 0.0), x: axis_x, y: axis_z, })],
    MeetsNone,
  )
}

///|
test "the_kernels_refusal_names_the_target_it_is_about" {
  let rail = bar_along_x(100.0, 300.0, 45.0)
  trim_refused(
    rail,
    square_ends,
    [Side(target=post_along_y(), ends=square_ends, side=Some(Right))],
    Member(target=Some(0), why=FacesAway),
  )
  let along : @values.Plane = {
    origin: v3(0.0, 0.0, 0.0),
    x: axis_x,
    y: axis_z,
  }
  trim_refused(
    rail,
    (None, Some(along)),
    [ToPlane(across_x(0.0))],
    Member(target=None, why=RunsAlong),
  )
}
