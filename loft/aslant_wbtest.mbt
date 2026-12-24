// The numbers with twelve digits are the original's app's (0.70.0) for the same profiles and
// paths.

///|
/// The ground tilted by `angle` about the y axis, or with `over` about the x axis.
fn tilted(angle : Double, over : Bool) -> @values.Plane {
  let (c, s) = (@det.cos(angle), @det.sin(angle))
  if over {
    { origin: v3(0.0, 0.0, 0.0), x: v3(1.0, 0.0, 0.0), y: v3(0.0, c, s), }
  } else {
    { origin: v3(0.0, 0.0, 0.0), x: v3(c, 0.0, s), y: v3(0.0, 1.0, 0.0), }
  }
}

///|
fn risen_and_leaning() -> Array[@geom.PathSpan] {
  [..rising(20.0), leaning(20.0)]
}

///|
fn risen_and_bent() -> Array[@geom.PathSpan] {
  [..rising(30.0), Line(a=v3(0.0, 0.0, 30.0), b=v3(20.0, 0.0, 50.0))]
}

///|
test "a profile aslant to a bent path is carried as it stands" {
  let r = box_loop(8.0, 5.0)
  let c = ring_loop(0.0, 2.0)
  let lean = PI / 9.0
  let along = (region, path, over) => {
    sweep_along(tilted(lean, over), region, path)
  }
  // the flat walls of a line and an arc are one each in the count of merged faces
  let arc = risen_and_leaning()
  assert_is(along(r, arc, false), 1342.18038345, 974.332210184, (10, 20, 12))
  assert_is(along(r, arc, true), 1342.18038345, 986.925531996, (10, 20, 12))
  assert_is(along(c, arc, false), 421.658403243, 460.47183383, (4, 5, 3))
  assert_is(along(c, arc, true), 421.658403243, 460.440908818, (4, 5, 3))
  let bend = risen_and_bent()
  assert_is(along(r, bend, false), 2190.77198396, 1539.15150606, (8, 18, 12))
  assert_is(along(r, bend, true), 2190.77198396, 1560.24133595, (8, 18, 12))
  assert_is(along(c, bend, false), 688.251317051, 735.640951252, (4, 5, 3))
  assert_is(along(c, bend, true), 688.251317051, 735.64095095, (4, 5, 3))
}

///|
test "aslant profiles that are refused" {
  let r = box_loop(8.0, 5.0)
  // `leaning_disc` of crates/engine/src/tests/sweep_into_itself.rs: 60 degrees aslant, and its
  // path comes back past its start
  let disc : @values.Plane = {
    origin: v3(0.0, 0.0, 0.0),
    x: v3(0.0, 0.0, 1.0),
    y: v3(0.5, -0.8660254037844386, 0.0),
  }
  let back = v3(0.0, 0.0, -1.0)
  let path : Array[@geom.PathSpan] = [
    Line(a=v3(0.0, 0.0, 0.0), b=v3(0.0, 10.0, 0.0)),
    Arc(a=v3(0.0, 10.0, 0.0), center=v3(5.0, 10.0, 0.0), axis=back, angle=PI),
    Line(a=v3(10.0, 10.0, 0.0), b=v3(10.0, 3.9, 0.0)),
    Arc(
      a=v3(10.0, 3.9, 0.0),
      center=v3(5.0, 3.9, 0.0),
      axis=back,
      angle=PI / 2.0,
    ),
    Line(a=v3(5.0, -1.1, 0.0), b=v3(-10.0, -1.1, 0.0)),
  ]
  assert_true(
    words_of(() => sweep_along(disc, ring_loop(0.0, 1.0), path)) != "made",
  )
  // with less of a lean it still runs into itself
  let less = { ..disc, y: v3(0.9, 0.0, 0.0) + v3(0.0, -@det.sqrt(0.19), 0.0), }
  assert_true(
    words_of(() => sweep_along(less, ring_loop(0.0, 1.0), path)).contains(
      "comes back so near itself",
    ),
  )
  // a tight bend that folds the walls: the middle is 5 from its centre, the outline 4 away
  let tight : Array[@geom.PathSpan] = [
    ..rising(20.0),
    Arc(
      a=v3(0.0, 0.0, 20.0),
      center=v3(5.0, 0.0, 20.0),
      axis=v3(0.0, 1.0, 0.0),
      angle=1.0,
    ),
  ]
  assert_true(
    words_of(() => sweep_along(tilted(0.7, false), r, tight)).contains("fold"),
  )
}

///|
test "a controlled sweep round a corner comes in runs to join" {
  let r = box_loop(8.0, 5.0)
  let runs = (path, control) => sweep_cornered(up(0.0), r, path, control)
  let twist = { ..still, twist: PI / 4.0, scale: 0.5, }
  guard runs(risen_and_bent(), twist) is Some([a, b]) else {
    fail("two runs are due")
  }
  for run in [a, b] {
    // sewn to its straight end, with the mitre's cut to come
    assert_true(run.steps is [Cut(_)])
    run.body.brep.validate_built()
    edges_on_faces(run.body.brep)
    assert_eq(run.body.brep.faces.length(), 10)
    // of the eight walls the four along the run are the profile's sides
    let known = run.body.origins.filter(o => o is Side(segments=[[_]], ..))
    assert_eq(known.length(), 4)
  }
  // in one run, and with nothing to control, the path is swept whole
  assert_true(runs(risen_and_leaning(), twist) is None)
  assert_true(runs(risen_and_bent(), still) is None)
}

///|
test "controlled sweeps round corners that are refused" {
  let r = box_loop(8.0, 5.0)
  let words = (path, control) => {
    try sweep_cornered(up(0.0), r, path, control) catch {
      e => e.to_string()
    } noraise {
      _ => "made"
    }
  }
  let ring : Array[@geom.PathSpan] = [
    Line(a=v3(0.0, 0.0, 0.0), b=v3(0.0, 0.0, 30.0)),
    Line(a=v3(0.0, 0.0, 30.0), b=v3(30.0, 0.0, 30.0)),
    Line(a=v3(30.0, 0.0, 30.0), b=v3(30.0, 0.0, 0.0)),
    Line(a=v3(30.0, 0.0, 0.0), b=v3(0.0, 0.0, 0.0)),
  ]
  assert_true(
    words(ring, { ..still, scale: 0.5, }).contains(
      "can't go round a closed path",
    ),
  )
  assert_true(
    words(ring, { ..still, twist: 1.0, }).contains(
      "must return to its starting profile",
    ),
  )
  let back : Array[@geom.PathSpan] = [
    ..rising(30.0),
    Line(a=v3(0.0, 0.0, 30.0), b=v3(0.0, 0.0, 10.0)),
  ]
  assert_true(
    words(back, { ..still, twist: 1.0, }).contains("turns back on itself"),
  )
  // a rail without a corner of its own
  let rail = [v3(4.0, 0.0, 0.0), v3(4.0, 0.0, 60.0)]
  assert_true(
    words(risen_and_bent(), { ..still, rails: [rail], }).contains(
      "at corner 1 of the path the guide rails have to turn with it",
    ),
  )
}
