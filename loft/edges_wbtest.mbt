// Paths along the edges of bodies, and where closed ones begin. Worked out by hand: the original
// tests these through whole designs (`crates/doc`), which `build` does.

///|
/// A block 10 by 10 by 4 on the ground, its corners at ±5.
fn block() -> @brep.Brep raise {
  loft([profile_on(up(0.0), sq(5.0)), profile_on(up(4.0), sq(5.0))]).brep
}

///|
fn same_point(a : @values.Vec3, b : @values.Vec3) -> Bool {
  distance(a, b) <= 1.0e-9
}

///|
/// Whether `path` is the lines between `points`.
fn runs_through(
  path : Array[@geom.PathSpan],
  points : Array[@values.Vec3],
) -> Bool {
  path.length() + 1 == points.length() &&
  path
  .mapi((i, s) => {
    s is Line(..) &&
    same_point(s.start(), points[i]) &&
    same_point(s.end(), points[i + 1])
  })
  .all(x => x)
}

///|
test "a path along two edges of a block runs from the end nearest its start" {
  let picks = [v3(0.0, -5.0, 0.0), v3(5.0, 1.0, 0.0)]
  let corners = [v3(-5.0, -5.0, 0.0), v3(5.0, -5.0, 0.0), v3(5.0, 5.0, 0.0)]
  assert_true(runs_through(edge_path(block(), picks, v3(-6.0, -5.0, 0.0)), corners))
  let back = edge_path(block(), picks.rev(), v3(5.0, 6.0, 0.0))
  assert_true(runs_through(back, corners.rev()))
}

///|
test "a path round a block begins in the profile's plane" {
  let picks = [
    v3(0.0, -5.0, 0.0),
    v3(5.0, 0.0, 0.0),
    v3(0.0, 5.0, 0.0),
    v3(-5.0, 0.0, 0.0),
  ]
  // the plane x = 2 crosses the first edge
  let start = v3(2.0, -5.5, 0.0)
  let path = edge_path(block(), picks, start, profile=across(2.0))
  assert_eq(path.length(), 5)
  let begin = v3(2.0, -5.0, 0.0)
  assert_true(distance(path[0].start(), begin) <= 1.0e-6)
  assert_true(distance(path[4].end(), begin) <= 1.0e-6)
  for i in 1..<5 {
    assert_true(distance(path[i - 1].end(), path[i].start()) <= 1.0e-6)
  }
  let length = path.fold(init=0.0, (sum, s) => sum + s.length().unwrap_or(0.0))
  assert_true((length - 40.0).abs() <= 1.0e-6)
  // a profile elsewhere leaves it begun at a corner, unsplit
  assert_eq(edge_path(block(), picks, start, profile=across(3.0)).length(), 4)
}

///|
test "a path round a cylinder's rim is its circle" {
  let can = loft([
    profile_on(up(0.0), ring_at(0.0, 0.0, 3.0)),
    profile_on(up(4.0), ring_at(0.0, 0.0, 3.0)),
  ]).brep
  let path = edge_path(can, [v3(0.0, 3.0, 4.0)], v3(0.0, -3.0, 4.0))
  let length = path.fold(init=0.0, (sum, s) => sum + s.length().unwrap_or(0.0))
  assert_true((length - 18.84955592153876).abs() <= 1.0e-9)
  assert_true(distance(path[0].start(), v3(0.0, -3.0, 4.0)) <= 1.0e-6)
}

///|
test "picks that make no path" {
  let why = (picks : Array[@values.Vec3]) => {
    let path = edge_path(block(), picks, v3(0.0, 0.0, 0.0)) catch {
      Invalid(why) => return why
      e => raise e
    }
    fail("a path of \{path.length()} pieces")
  }
  assert_eq(why([v3(0.0, -9.0, 0.0)]), "no edge near a picked point")
  assert_eq(
    why([v3(0.0, -5.0, 0.0), v3(0.0, 5.0, 4.0)]),
    "the picked edges do not run on from one another",
  )
  let few = "pick 1 to 10000 points on the edges of a chain"
  assert_eq(why([]), few)
  assert_eq(why([v3(@double.not_a_number, 0.0, 0.0)]), few)
  // as near to two edges
  let tie = try Ok(edge_path(block(), [v3(5.0, 5.0, 0.0)], v3(0.0, 0.0, 0.0))) catch {
    e => Err(e)
  }
  assert_true(tie is Err(Unsupported(_)))
}

///|
test "a closed sketch path begins in the profile's plane" {
  let ground = up(0.0)
  let path = sq(5.0).map(seg => ({ plane: ground, seg, } : @dress.PathPiece))
  let begun = begun_at_profile(path, across(1.0), v3(1.0, -5.0, 2.0))
  assert_eq(begun.length(), 5)
  let at_ = ground.to_world(seg_start(begun[0].seg))
  assert_true(distance(at_, v3(1.0, -5.0, 0.0)) <= 1.0e-6)
  // off the path, or an open one: as it was
  let segs = (path : Array[@dress.PathPiece]) => path.map(p => p.seg)
  let far = begun_at_profile(path, across(20.0), v3(20.0, 0.0, 0.0))
  assert_eq(segs(far), segs(path))
  let open = path[:3].to_owned()
  let same = begun_at_profile(open, across(1.0), v3(1.0, -5.0, 2.0))
  assert_eq(segs(same), segs(open))
}

///|
test "a rail through the middles is a centreline" {
  let sections = [
    profile_on(up(0.0), sq(5.0)),
    profile_on(up(10.0), sq(3.0)),
  ]
  assert_true(
    rail_through_middles(sections, [v3(0.0, 0.0, 0.0), v3(0.0, 0.0, 10.0)]),
  )
  assert_true(
    !rail_through_middles(sections, [v3(5.0, 0.0, 0.0), v3(3.0, 0.0, 10.0)]),
  )
  assert_true(
    !rail_through_middles(sections, [v3(0.0, 0.0, 0.0), v3(0.0, 0.0, 6.0)]),
  )
  assert_true(!rail_through_middles(sections, []))
}
