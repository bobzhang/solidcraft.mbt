// The original's tests of where a weld's symbol stands
// (`crates/feature-weld/src/weld_symbol_place_tests.rs`), with their numbers.

///|
fn close_to(a : Vec3, b : Array[Double]) -> Bool {
  near(a.x, b[0], 1.0e-6) && near(a.y, b[1], 1.0e-6) && near(a.z, b[2], 1.0e-6)
}

///|
fn list(v : Vec3) -> Array[Double] {
  [v.x, v.y, v.z]
}

///|
/// A plate 8 thick standing on a base, and a fillet on its right.
fn standing_plate(
  side : String,
) -> (Array[(String, @brep.Brep)], @weld.Settings) raise {
  let base = block([-30.0, -30.0, -5.0], [30.0, 30.0, 0.0])
  let plate = block([-4.0, -20.0, 0.0], [4.0, 20.0, 40.0])
  let line = [
    face("base", base, [0.0, 0.0, 1.0], [10.0, 0.0, 0.0]),
    face("plate", plate, [1.0, 0.0, 0.0], [4.0, 0.0, 10.0]),
  ]
  (
    [("base", base), ("plate", plate)],
    {
      ..@weld.Settings::default(),
      weld_type: "fillet",
      side,
      picks: { "line": line },
    },
  )
}

///|
fn tie_of(
  s : @weld.Settings,
  parts : Array[(String, @brep.Brep)],
) -> @beads.Tie? raise {
  @beads.weld_tie(s, parts_of(parts))
}

///|
test "the arrow lands along the joint and the elbow sits in the joint's frame" {
  let tie = @beads.Tie::new(
    (at([0.0, 0.0, 0.0]), at([40.0, 0.0, 0.0])),
    at([0.0, 3.0, 4.0]),
  ).unwrap()
  assert_true(close_to(tie.side, [0.0, 0.6, 0.8]))
  let (u, s, w) = tie.frame()
  assert_true(
    close_to(u, [1.0, 0.0, 0.0]) &&
    close_to(s, [0.0, 0.6, 0.8]) &&
    close_to(w, [0.0, -0.8, 0.6]),
  )
  let middle = tie.resolve({ offset: None, along: None, })
  assert_eq(list(middle.arrow), [20.0, 0.0, 0.0])
  assert_true(middle.elbow is None)
  let placed = tie.resolve({
    offset: Some(at([1.0, 10.0, 0.0])),
    along: Some(0.25),
  })
  assert_true(close_to(placed.arrow, [10.0, 0.0, 0.0]))
  assert_true(close_to(placed.elbow.unwrap(), [11.0, 6.0, 8.0]))
  // a point has a frame too, and its arrow stays on it
  let here = at([1.0, 2.0, 3.0])
  let point = @beads.Tie::new((here, here), at([0.0, 0.0, 1.0])).unwrap()
  let (u, s, _) = point.frame()
  assert_true(close_to(s, [0.0, 0.0, 1.0]) && near(u.z, 0.0, 1.0e-12))
  assert_eq(list(point.resolve({ along: Some(0.9), offset: None, }).arrow), [
    1.0, 2.0, 3.0,
  ])
}

///|
test "a run or a side that is no such thing has no tie" {
  let o = at([0.0, 0.0, 0.0])
  let up = at([0.0, 0.0, 1.0])
  let side = at([0.0, 1.0, 0.0])
  let far = x => at([x, 0.0, 0.0])
  assert_true(@beads.Tie::new((o, o), o) is None)
  assert_true(@beads.Tie::new((far(@double.not_a_number), o), up) is None)
  assert_true(@beads.Tie::new((far(-1.0e308), far(1.0e308)), side) is None)
  let wide = @beads.Tie::new((far(-1.0e307), far(1.0e307)), side).unwrap()
  assert_eq([wide.at(0.0).x, wide.at(1.0).x], [-1.0e307, 1.0e307])
}

///|
test "a fillet's symbol is tied to its joint, its leader out of the weld's corner" {
  let (parts, s) = standing_plate("arrow")
  let tie = tie_of(s, parts).unwrap()
  assert_true(close_to(tie.at(0.5), [4.0, 0.0, 0.0]))
  assert_true(near((tie.run.1.y - tie.run.0.y).abs(), 40.0, 1.0e-6))
  let side = tie.side
  assert_true(side.x > 0.1 && side.z > 0.1 && side.y.abs() < 1.0e-9)
  let both = tie_of({ ..s, both_sides: true, }, parts).unwrap()
  assert_eq(list(both.side), list(side))
  // the other side's leader comes from across the joint
  let other = tie_of({ ..s, side: "other", }, parts).unwrap()
  assert_true(other.run == tie.run && close_to(other.side, list(-side)))
}

///|
test "a symbol and its place turn with the parts" {
  let (parts, s) = standing_plate("arrow")
  let place : @weld.Placement = {
    offset: Some(at([5.0, 30.0, -8.0])),
    along: Some(0.25),
  }
  let before = tie_of(s, parts).unwrap().resolve(place)
  let (about, axis) = (
    [7.0, -3.0, 11.0],
    [1.0, 2.0, 3.0].map(x => x / 14.0.sqrt()),
  )
  let turn = (p : Vec3) => {
    @geom.rotate_about(p, at(about), at(axis), 37.0 * PI / 180.0)
  }
  let moved = [
    ("base", turned([-30.0, -30.0, -5.0], [30.0, 30.0, 0.0], about, axis, 37.0)),
    ("plate", turned([-4.0, -20.0, 0.0], [4.0, 20.0, 40.0], about, axis, 37.0)),
  ]
  let o = turn(at([0.0, 0.0, 0.0]))
  let line = [
    face(
      "base",
      moved[0].1,
      list(turn(at([0.0, 0.0, 1.0])) - o),
      list(turn(at([10.0, 0.0, 0.0]))),
    ),
    face(
      "plate",
      moved[1].1,
      list(turn(at([1.0, 0.0, 0.0])) - o),
      list(turn(at([4.0, 0.0, 10.0]))),
    ),
  ]
  let after = tie_of({ ..s, picks: { "line": line }, }, moved)
    .unwrap()
    .resolve(place)
  assert_true(close_to(after.arrow, list(turn(before.arrow))))
  assert_true(close_to(after.elbow.unwrap(), list(turn(before.elbow.unwrap()))))
}

///|
test "a joint no longer found has no tie" {
  let (parts, s) = standing_plate("arrow")
  let lifted = block([-4.0, -20.0, 50.0], [4.0, 20.0, 90.0])
  assert_true(tie_of(s, [parts[0], ("plate", lifted)]) is None)
  assert_true(tie_of(s, [parts[0]]) is None)
}

///|
test "a groove picked on its walls, or on one of them, is tied to its seam" {
  let parts = plates(2.0)
  let both = walls(parts, 2.0)
  let s = {
    ..@weld.Settings::default(),
    weld_type: "butt",
    groove: "square",
    picks: { "groove": both },
  }
  let tie = tie_of(s, parts).unwrap()
  for end in [tie.run.0, tie.run.1] {
    assert_true(near(end.x, 0.0, 1.0e-6) && near(end.y, 0.0, 1.0e-6))
  }
  assert_true((tie.run.0.z - tie.run.1.z).abs() > 119.0)
  assert_true(close_to(tie.side, [0.0, 1.0, 0.0]))
  let across = tie_of({ ..s, side: "other", }, parts).unwrap()
  assert_true(across.run == tie.run && close_to(across.side, [0.0, -1.0, 0.0]))
  let one = tie_of({ ..s, picks: { "groove": [both[0]] }, }, parts).unwrap()
  assert_true(one.run == tie.run && close_to(one.side, list(tie.side)))
}

///|
test "a butt weld on a backing strip open past 5 mm keeps its symbol" {
  let parts = plates(12.0)
  let s = root => {
    ..@weld.Settings::default(),
    weld_type: "butt",
    groove: "v",
    root,
    picks: { "groove": tops(parts) },
  }
  assert_true(tie_of(s("backing_permanent"), parts) is Some(_))
  assert_true(tie_of(s("as_welded"), parts) is None)
}

///|
test "a broken arrow line points at the plate cut alone" {
  for
    one in [
      ("bevel", true),
      ("k", true),
      ("j", true),
      ("v", false),
      ("square", false),
    ] {
    let parts = grooved(one.0)
    let line = [
      face("left", parts[0].1, [0.0, 1.0, 0.0], [-30.0, 0.0, 30.0]),
      face("right", parts[1].1, [0.0, 1.0, 0.0], [30.0, 0.0, 30.0]),
    ]
    let s = {
      ..@weld.Settings::default(),
      weld_type: "butt",
      groove: one.0,
      picks: { "groove": line },
    }
    match tie_of(s, parts).unwrap().prepared {
      Some(way) => assert_true(one.1 && close_to(way, [1.0, 0.0, 0.0]))
      None => assert_false(one.1)
    }
  }
}

///|
test "a spot's symbol sits at its saved point, each spot has one" {
  let point = { ..no_pick(), point: Some(at([1.0, 2.0, 3.0])), }
  let spot = picks => {
    ..@weld.Settings::default(),
    weld_type: "spot",
    picks: Map::from_array(picks),
  }
  let sheet = {
    ..no_pick(),
    face: Some(at([0.0, 0.0, 0.0])),
    body: Some("lower"),
    index: Some(0),
  }
  let tie = tie_of(spot([("point", [point])]), []).unwrap()
  assert_eq([list(tie.run.0), list(tie.run.1), list(tie.side)], [
    [1.0, 2.0, 3.0],
    [1.0, 2.0, 3.0],
    [0.0, 0.0, 1.0],
  ])
  let both = tie_of(spot([("area", [sheet]), ("point", [point])]), []).unwrap()
  assert_eq(list(both.run.0), [1.0, 2.0, 3.0])
  let area = tie_of(spot([("area", [sheet])]), []).unwrap()
  assert_eq(list(area.run.0), [0.0, 0.0, 0.0])
  assert_true(tie_of(@weld.Settings::default(), []) is None)
  let row = [20.0, 45.0, 70.0, 95.0, 120.0].map(x => {
    ..no_pick(),
    point: Some(at([x, 0.0, 1.5])),
  })
  assert_eq(@beads.spot_ties(spot([("point", row)])).length(), 5)
  // a click on the other sheet names that sheet and is no spot
  let clicks = (on : Array[String]) => {
    let picks = on.map(b => {
      ..no_pick(),
      face: Some(at([1.0, 2.0, 3.0])),
      body: Some(b),
      index: Some(0),
    })
    @beads.spot_ties(spot([("point", picks)])).length()
  }
  assert_eq([clicks(["upper", "lower"]), clicks(["upper", "lower", "upper"])], [
    1, 2,
  ])
  assert_eq(
    @beads.spot_ties({ ..spot([("point", row)]), weld_type: "fillet", }).length(),
    0,
  )
}
