// Ported from the tests in `crates/feature-route/src/lib.rs`.

///|
const PI : Double = 3.141592653589793

///|
fn at(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
fn near(a : Double, b : Double, by~ : Double = 1.0e-12) -> Unit raise {
  if !((a - b).abs() < by) {
    fail("\{a} is not \{b}")
  }
}

///|
/// The outcome at a pose.
fn round_at(
  pose : Array[@values.Vec3],
  corners : Array[(Int32, Double)],
) -> @cables.Rounded raise {
  guard @cables.rounded([pose, pose], corners) is Some([a, b]) && a == b else {
    fail("not two alike")
  }
  a
}

///|
test "equal poses keep the first bend and slack loop" {
  let pose = [at(0, 0, 0), at(2, 0, 0), at(2, 2, 0)]
  // 2 mm of chord take a half circle π long, 1 mm deep.
  guard @cables.measure(
      [pose, pose],
      [None, Some(2.0), None],
      cut_length=2.0 + PI,
    )
    is Some(got) else {
    fail("nothing")
  }
  assert_eq(got.lengths, [4.0, 4.0])
  assert_eq((got.shortest_sample, got.longest_sample), (0, 1))
  let bend = got.turns[0]
  assert_eq((bend.anchor, bend.at_sample, bend.degrees), (1, 0, 90.0))
  near(bend.arc.unwrap(), PI)
  near(bend.bulge.unwrap(), 2.0 - 2.0.sqrt())
  let slack = got.slack_loop.unwrap()
  assert_eq((slack.span, slack.at_sample), (0, 0))
  near(slack.depth, 1.0)
}

///|
test "a tube has two rings and two caps for a span" {
  let (positions, triangles) = @cables.tube([at(0, 0, 0), at(10, 0, 0)], 2.0, 4).unwrap()
  assert_eq((positions.length(), triangles.length()), (10, 16))
  for p in positions[:4] {
    near((p.y * p.y + p.z * p.z).sqrt(), 2.0)
  }
  // It is closed: each edge is walked once each way.
  let edges = Set([])
  for t in triangles {
    for e in [(t.0, t.1), (t.1, t.2), (t.2, t.0)] {
      assert_true(edges.insert_and_check(e))
    }
  }
  for e in edges {
    assert_true(edges.contains((e.1, e.0)))
  }
  let joined = @cables.tube([at(0, 0, 0), at(0, 0, 0), at(10, 0, 0)], 2.0, 4).unwrap()
  assert_eq(joined.0.length(), 10)
  assert_true(@cables.tube([at(0, 0, 0), at(1, 0, 0)], 0.0, 8) is None)
  assert_true(@cables.tube([at(0, 0, 0), at(1, 0, 0)], 2.0, 2) is None)
}

///|
test "a right angle rounds to its arc and straights" {
  guard round_at([at(0, 0, 0), at(10, 0, 0), at(10, 10, 0)], [(1, 5.0)])
    is Fits(length) else {
    fail("does not fit")
  }
  near(length, 10.0 + 5.0 * PI / 2.0)
  // A corner that isn't rounded stays.
  guard round_at([at(0, 0, 0), at(10, 0, 0), at(10, 10, 0), at(20, 10, 0)], [
      (1, 5.0),
    ])
    is Fits(length) else {
    fail("does not fit")
  }
  near(length, 20.0 + 5.0 * PI / 2.0)
}

///|
test "two bends share the straight between them" {
  let shared = (y : Double) => {
    round_at([at(0, 0, 0), at(10, 0, 0), at(10, y, 0), at(10, y, 10)], [
      (1, 4.0),
      (2, 4.0),
    ])
  }
  guard shared(7.0) is Short(span=1, by~) else { fail("7 fits") }
  near(by, 1.0)
  guard shared(8.0) is SpanUnclear(span=1, within~) else { fail("8 is clear") }
  assert_true(within > 0.0 && within < 1.0e-9)
  guard shared(7.999999999999999) is SpanUnclear(span=1, ..) else {
    fail("just below 8 is clear")
  }
  guard shared(9.0) is Fits(length) else { fail("9 does not fit") }
  near(length, 13.0 + 4.0 * PI)
}

///|
test "each pose is judged on its own spans" {
  guard @cables.rounded(
      [
        [at(-10.6, -10.8, 0), at(-10.6, -0.8, 0), at(0, 10, 0)],
        [at(-10.6, -10.8, 0), at(-10.6, -0.8, 0), at(-10, 0, 0)],
      ],
      [(1, 5.0)],
    )
    is Some([Fits(_), Short(span=1, by~)]) else {
    fail("other")
  }
  near(by, 2.0 / 3.0, by=1.0e-9)
}

///|
test "corners that can't be rounded, or can't be told" {
  let corner = (
    a : @values.Vec3,
    b : @values.Vec3,
    c : @values.Vec3,
    r : Double,
  ) => round_at([a, b, c], [(1, r)])
  let o = at(0, 0, 0)
  assert_eq(corner(o, at(10, 0, 0), o, 5.0), FoldBack(1))
  assert_eq(corner(o, o, at(10, 0, 0), 5.0), Coincident(1))
  assert_eq(
    corner(
      o,
      at(3, 4, 0),
      at(0, 4.440892098500626e-16, 0),
      1.3722356584366935e-16,
    ),
    NearFoldBack(1),
  )
  // The error of the setback itself is over 100 mm here.
  let n = 1000013.0
  let l = (n * n + (n - 1.0) * (n - 1.0)).sqrt()
  let r = l *
    (1.0 + 1.0e-8) /
    ((4.0 * n * n * n * n + 1.0).sqrt() + 2.0 * n * n)
  guard corner(at(-n, 1.0 - n, 0), o, at(-n - 1.0, -n, 0), r)
    is SpanUnclear(within~, ..) &&
    within > 100.0 else {
    fail("told")
  }
  guard corner(at(-14.25390529679106, 0, 0), o, at(-15, 12, 0), 5.0)
    is SpanUnclear(span=0, within~) &&
    within < 1.0e-9 else {
    fail("told")
  }
  guard corner(o, at(1.0e-90, 0, 0), at(1.0e-90, 1.0e-90, 0), 5.0)
    is Short(span=0, by~) else {
    fail("fits")
  }
  near(by, 5.0, by=1.0e-6)
  assert_true(
    corner(o, at(1.0e-10, 0, 0), at(1.0e-10, 1.0e-10, 0), 1.0e-12) is Fits(_),
  )
  assert_eq(
    corner(
      at(1.0e7, 0, 0),
      at(1.0e7, 1.0e-10, 0),
      at(1.0e7, 1.0e-10, 1.0e-10),
      1.0e-12,
    ),
    NearCoincident(1),
  )
}

///|
test "the centreline to draw" {
  let pose = [at(0, 0, 0), at(10, 0, 0), at(10, 10, 0)]
  let line = @cables.centreline(pose, [(1, 5.0)], 16).unwrap()
  assert_eq((line.length(), line[0], line[18]), (19, pose[0], pose[2]))
  near(line[1].x, 5.0, by=1.0e-9)
  near(line[9].x, 5.0 + 5.0 / 2.0.sqrt(), by=1.0e-9)
  near(line[9].y, 5.0 - 5.0 / 2.0.sqrt(), by=1.0e-9)
  // None where the arcs don't fit; an anchor passed straight stays a point.
  let two = (y : Double) => {
    @cables.centreline(
      [at(0, 0, 0), at(10, 0, 0), at(10, y, 0), at(10, y, 10)],
      [(1, 4.0), (2, 4.0)],
      16,
    )
  }
  assert_true(two(7.0) is None && two(9.0) is Some(_))
  let straight = [at(0, 0, 0), at(10, 0, 0), at(20, 0, 0)]
  assert_eq(@cables.centreline(straight, [(1, 5.0)], 16), Some(straight))
  // Corners that are no corners.
  let nan = 0.0 / 0.0
  for
    corners in [
      [(0, 0.5)],
      [(2, 0.5)],
      [(2147483647, 0.5)],
      [(1, 0.5), (1, 0.25)],
      [(1, nan)],
      [(1, 0.0)],
    ] {
    assert_true(@cables.centreline(pose, corners, 16) is None)
    assert_true(@cables.rounded([pose], corners) is None)
  }
  assert_true(@cables.centreline([], [], 16) is None)
  assert_true(@cables.centreline(pose, [(1, 0.5)], 1000) is None)
  assert_true(@cables.rounded([], [(1, 1.0)]) is None)
  assert_true(@cables.rounded([pose, [at(0, 0, 0), at(1, 0, 0)]], []) is None)
}

///|
fn laid(
  pose : Array[@values.Vec3],
  corners : Array[(Int32, Double)],
) -> (Array[@geom.PathSpan], @cables.LaidError?) {
  (@cables.laid_arcs(pose, corners), None) catch {
    e => ([], Some(e))
  }
}

///|
test "a route is laid as exact lines and arcs" {
  let pose = [at(0, 0, 0), at(10, 0, 0), at(10, 10, 0)]
  guard laid(pose, [(1, 5.0)])
    is ([Line(a=a0, b=b0), Arc(a~, center~, axis~, angle~), Line(a=a1, b=b1)], _
    ) else {
    fail("other pieces")
  }
  assert_eq((a0, b0, b1), (pose[0], at(5, 0, 0), pose[2]))
  assert_eq((a, a1), (b0, at(10, 5, 0)))
  near(center.x, 5.0, by=1.0e-9)
  near(center.y, 5.0, by=1.0e-9)
  near(axis.z, 1.0)
  near(angle, PI / 2.0)
  guard laid([at(0, 0, 0), at(10, 0, 0), at(10, 0, 0), at(20, 0, 0)], [])
    is ([Line(b~, ..)], _) else {
    fail("not one line")
  }
  assert_eq(b, at(20, 0, 0))
  assert_true(laid(pose, []) is (_, Some(Sharp(1))))
  assert_true(
    laid([at(0, 0, 0), at(5, 0, 0), at(5, 5, 0)], [(1, 10.0)])
    is (_, Some(Rounding(Short(..)))),
  )
  assert_true(laid([at(0, 0, 0)], []) is (_, Some(NoRoute)))
}

///|
test "a corner radius for the body rounds what the route leaves sharp" {
  let corners_of = (
    pose : Array[@values.Vec3],
    own : Array[(Int32, Double)],
    r : Double,
  ) => {
    let (corners, smaller) = @cables.body_corners(pose, own, r).unwrap()
    assert_true(laid(pose, corners) is (_, None))
    (corners, smaller)
  }
  let zigzag = [at(0, 0, 0), at(10, 0, 0), at(10, 4, 0), at(20, 4, 0)]
  let (corners, smaller) = corners_of(zigzag, [], 5.0)
  assert_eq(corners.map(c => c.0), [1, 2])
  assert_eq(smaller, corners)
  assert_true(corners.all(c => c.1 < 2.0 && c.1 > 2.0 - 1.0e-5))
  assert_eq(corners_of(zigzag, [], 1.5), ([(1, 1.5), (2, 1.5)], []))
  let step = [at(0, 0, 0), at(10, 0, 0), at(10, 10, 0), at(20, 10, 0)]
  let (corners, smaller) = corners_of(step, [(1, 3.0)], 8.0)
  assert_eq((corners[0], smaller), ((1, 3.0), [corners[1]]))
  near(corners[1].1, 7.0, by=1.0e-4)
  let hook = [at(0, 0, 0), at(2, 0, 0), at(2, 10, 0), at(24, 10, 0)]
  let (corners, smaller) = corners_of(hook, [], 7.0)
  near(corners[0].1, 2.0, by=1.0e-4)
  assert_eq((corners[1], smaller), ((2, 7.0), [corners[0]]))
  let (corners, smaller) = corners_of(hook, [], 8.0)
  assert_true(corners[1].1 < 8.0 && corners[1].1 > 8.0 - 1.0e-4)
  assert_eq(smaller.length(), 2)
  let straight = [at(0, 0, 0), at(10, 0, 0), at(20, 0, 0)]
  assert_eq(corners_of(straight, [], 5.0), ([], []))
  let fold = [at(0, 0, 0), at(10, 0, 0), at(5, 0, 0)]
  let (corners, _) = @cables.body_corners(fold, [], 5.0).unwrap()
  assert_eq(corners, [(1, 5.0)])
  assert_true(laid(fold, corners) is (_, Some(Rounding(FoldBack(1)))))
  assert_true(@cables.body_corners(zigzag, [], 0.0) is None)
}
