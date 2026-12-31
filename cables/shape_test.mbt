// Ported from the tests in `crates/feature-route/src/shape.rs` and `shape_contact_tests.rs`.

///|
fn tie(p : @values.Vec3) -> @cables.Anchor {
  { point: p, slides: false, direction: None, }
}

///|
fn clip(p : @values.Vec3, way : @values.Vec3) -> @cables.Anchor {
  { point: p, slides: false, direction: Some(way), }
}

///|
fn ring(p : @values.Vec3) -> @cables.Anchor {
  { point: p, slides: true, direction: None, }
}

///|
fn dist(a : @values.Vec3, b : @values.Vec3) -> Double {
  let d = a - b
  (d.x * d.x + d.y * d.y + d.z * d.z).sqrt()
}

///|
/// Each span holds its length between its anchors, in pieces all alike.
fn closes(
  sh : @cables.Shape,
  anchors : Array[@cables.Anchor],
  length : Double,
) -> Unit raise {
  for s, span in sh.spans {
    let n = span.points.length() - 1
    assert_eq(
      (span.points[0], span.points[n]),
      (anchors[s].point, anchors[s + 1].point),
    )
    for i in 0..<n {
      near(
        dist(span.points[i], span.points[i + 1]),
        span.length / n.to_double(),
        by=1.0e-7,
      )
    }
  }
  near(sh.length(), length, by=1.0e-9 * length)
}

///|
fn refusal(f : () -> Unit raise @cables.ShapeError) -> String {
  f() catch {
    e => return @debug.to_string(e)
  }
  "done"
}

///|
/// A cable of a quarter circle of radius 20 between two clips.
fn quarter() -> (Array[@cables.Anchor], Array[Double]) {
  (
    [clip(at(-10, 10, 12), at(1, 0, 0)), clip(at(10, 30, 12), at(0, 1, 0))],
    [10.0 * PI],
  )
}

///|
/// A plane so far past the line between its anchors, towards the bulge of 5.86 mm.
fn chord_wall(by : Double) -> @cables.Wall {
  let k = 1.0 / 2.0.sqrt()
  Plane(point=at(k * by, 20.0 - k * by, 12), normal=at(-k, k, 0))
}

///|
/// How deep the cable is in a wall between its anchors.
fn lowest(sh : @cables.Shape, wall : @cables.Wall) -> Double {
  let mut out = 1.0e9
  for s in sh.spans {
    for p in s.points[1:s.points.length() - 1] {
      let c = wall.clearance(p)
      if c < out {
        out = c
      }
    }
  }
  out
}

///|
test "a cable bent round a wall touches it once" {
  let (anchors, lengths) = quarter()
  let free = @cables.shape(anchors, lengths)
  let wall = chord_wall(5.5)
  assert_true(lowest(free, wall) > -0.5 && lowest(free, wall) < -0.2)
  let (leaned, touch) = @cables.shape_on_wall(anchors, lengths, wall)
  near(wall.clearance(touch.unwrap().at), 0.0, by=1.0e-6)
  assert_true(lowest(leaned, wall) > -1.0e-6)
  assert_true(leaned.energy >= free.energy)
  // Deeper it would lie on the wall along a stretch.
  inspect(
    refusal(() => {
      ignore(@cables.shape_on_wall(anchors, lengths, chord_wall(1.0)))
    }),
    content=(
      #|Wall("the cable would take the wall along a stretch (a contact interval): one touch cannot hold it")
    ),
  )
  // Past the bulge it isn't touched, and moving there the cable leaves it.
  let (clear, touch) = @cables.shape_on_wall(anchors, lengths, chord_wall(7.0))
  assert_true(touch is None && clear.energy == free.energy)
  let mut seed = leaned
  let mut last = true
  for by in [5.7, 5.9, 6.1, 7.0] {
    let (next, touch) = @cables.shape_on_wall(
      anchors,
      lengths,
      chord_wall(by),
      seed~,
    )
    assert_true(lowest(next, chord_wall(by)) > -1.0e-6)
    last = touch is Some(_)
    seed = next
  }
  assert_false(last)
}

///|
test "a rounded wall props the bend open" {
  let (anchors, lengths) = quarter()
  let free = @cables.shape(anchors, lengths)
  // Its axis so placed that the middle of the arc is `dip` inside.
  let prop = (dip : Double) => {
    let k = (15.0 - dip) / 2.0.sqrt()
    @cables.Wall::Cylinder(
      origin=at(4.142 - k, 15.858 + k, 12),
      axis=at(0, 0, 1),
      radius=15.0,
    )
  }
  let wall = prop(0.05)
  assert_true(lowest(free, wall) > -0.1 && lowest(free, wall) < -0.02)
  let (leaned, touch) = @cables.shape_on_wall(anchors, lengths, wall)
  let touch = touch.unwrap()
  near(wall.clearance(touch.at), 0.0, by=1.0e-6)
  assert_true(lowest(leaned, wall) > -1.0e-6 && leaned.energy >= free.energy)
  let bend = leaned
    .bends()
    .iter()
    .find_first(b => b.span == touch.span && b.node == touch.node)
    .unwrap()
  assert_true(bend.radius >= 15.0 * 0.95)
  assert_true(@cables.shape_on_wall(anchors, lengths, prop(-3.0)).1 is None)
  assert_true(
    wall.outward(at(4.142 - 14.95 / 2.0.sqrt(), 15.858 + 14.95 / 2.0.sqrt(), 5))
    is None,
  )
}

///|
test "a wall with a sliding anchor" {
  let anchors = [tie(at(-10, 10, 0)), ring(at(0, 16, 0)), tie(at(10, 10, 0))]
  let wall = (y : Double) => {
    @cables.Wall::Plane(point=at(0, y, 0), normal=at(0, -1, 0))
  }
  let free = @cables.shape(anchors, [13.0, 13.0])
  let (clear, touch) = @cables.shape_on_wall(anchors, [13.0, 13.0], wall(30.0))
  assert_true(touch is None && clear.energy == free.energy)
  inspect(
    refusal(() => {
      ignore(@cables.shape_on_wall(anchors, [13.0, 13.0], wall(16.4)))
    }),
    content=(
      #|Wall("a wall across a sliding anchor's spans is not solved yet: the sliding share and the lean are one problem")
    ),
  )
  inspect(
    refusal(() => {
      ignore(@cables.shape_on_wall(anchors, [13.0, 13.0], wall(5.0)))
    }),
    content=(
      #|Wall("the wall passes through an anchor: the clamp is not the cable's to move")
    ),
  )
}

///|
test "a cable as long as its anchors are apart is straight, then slack" {
  let line = (x : Double) => [tie(at(0, 0, 0)), tie(at(x, 0, 0))]
  let taut = @cables.shape(line(100.0), [100.0])
  assert_eq(
    (taut.taut, taut.energy, taut.tightest() is None),
    (true, 0.0, true),
  )
  let slack = @cables.shape(line(90.0), [100.0], seed=taut)
  closes(slack, line(90.0), 100.0)
  assert_true(slack.tightest() is Some(_))
  // Its clip must be along it.
  let clipped = (way : @values.Vec3) => {
    refusal(() => {
      ignore(@cables.shape([clip(at(0, 0, 0), way), tie(at(50, 0, 0))], [50.0]))
    })
  }
  json_inspect([clipped(at(1, 0, 0)), clipped(at(0, 1, 0))], content=[
    "done", "Straightened(span=0, anchor=0)",
  ])
}

///|
test "a cable cut just over its ties' distances settles" {
  let points = [
    at(46.45, -12.05, 388.1467026603861),
    at(48, -22.2, 390),
    at(51, -22.2, 378),
    at(60, -22.2, 372),
  ]
  let anchors = points.map(tie)
  let chords = Array::makei(3, i => dist(points[i], points[i + 1]))
  let cuts = [[10.45, 12.38, 10.83]]
  for spare in [1.0e-5, 1.0e-4, 1.0e-3, 1.0e-2, 0.1] {
    cuts.push(chords.map(c => c + spare))
  }
  for lengths in cuts {
    let solved = @cables.shape(anchors, lengths)
    closes(solved, anchors, lengths[0] + lengths[1] + lengths[2])
  }
}

///|
test "a cable too short is refused with how much" {
  json_inspect(
    [
      refusal(() => {
        ignore(
          @cables.shape(
            [tie(at(0, 0, 0)), tie(at(30, 40, 0)), tie(at(30, 40, 10))],
            [48.0, 12.0],
          ),
        )
      }),
      refusal(() => {
        ignore(
          @cables.shape(
            [tie(at(0, 0, 0)), ring(at(30, 40, 0)), tie(at(30, 40, 10))],
            [48.0, 11.0],
          ),
        )
      }),
      refusal(() => {
        ignore(
          @cables.shape([tie(at(1.0e9, 0, 0)), tie(at(1.0e9 + 50.0, 0, 0))], [
            49.5,
          ]),
        )
      }),
    ],
    content=[
      "TooShort(first=0, last=0, by=2)", "TooShort(first=0, last=1, by=1)", "TooShort(first=0, last=0, by=0.5)",
    ],
  )
}

///|
test "a pinned cable takes Euler's elastica" {
  // Its ends leave the chord at 60°: the chord is 2E/K − 1 of the length, k = sin 30°.
  let chord = 74.10196060763588
  let anchors = [tie(at(0, 0, 0)), tie(at(chord, 0, 0))]
  let sh = @cables.shape(anchors, [100.0], segments=400)
  closes(sh, anchors, 100.0)
  let points = sh.spans[0].points
  let n = points.length() - 1
  let first = points[1] - points[0]
  let side = (first.y * first.y + first.z * first.z).sqrt()
  near(@det.atan2(side, first.x) * 180.0 / PI, 60.0, by=0.05)
  for i in 0..<=n {
    let (a, b) = (points[i], points[n - i])
    near(a.x, chord - b.x, by=1.0e-5)
    near(a.y, b.y, by=1.0e-5)
    near(a.z, b.z, by=1.0e-5)
  }
  let bends = sh.bends()
  assert_true(bends[0].radius > 20.0 * bends[n / 2 - 1].radius)
}

///|
test "a loop back to its anchor along its direction is a circle" {
  let o = clip(at(5, 5, 5), at(1, 0, 0))
  let sh = @cables.shape([o, o], [60.0])
  closes(sh, [o, o], 60.0)
  let points = sh.points()
  let mut sum = at(0, 0, 0)
  for p in points {
    sum = sum + p
  }
  let centre = sum.over(points.length().to_double())
  let radius = 60.0 / (2.0 * PI)
  for p in points {
    near(dist(p, centre), radius, by=0.03 * radius)
  }
  near(sh.tightest().unwrap().radius, radius, by=0.03 * radius)
}

///|
test "an anchor's direction is kept" {
  let anchors = [
    clip(at(0, 0, 0), at(0, 0, 3)),
    clip(at(40, 0, 0), at(0, 0, -1)),
  ]
  let sh = @cables.shape(anchors, [70.0])
  closes(sh, anchors, 70.0)
  let points = sh.points()
  near(points[1].x, 0.0)
  near(points[points.length() - 2].x, 40.0)
  assert_true(points.all(p => p.z >= -1.0e-9))
}

///|
test "length moves through a ring and not through a tie" {
  let route = (mid : @cables.Anchor) => {
    [tie(at(0, 0, 0)), mid, tie(at(100, 0, 0))]
  }
  let held = @cables.shape(route(tie(at(50, 0, 0))), [62.0, 54.0])
  assert_eq(held.spans.map(s => s.length), [62.0, 54.0])
  let ring = route(ring(at(50, 0, 0)))
  let free = @cables.shape(ring, [62.0, 54.0])
  closes(free, ring, 116.0)
  assert_true((free.spans[0].length - 62.0).abs() > 1.0e-3)
  assert_true(free.energy < held.energy)
}

///|
test "a solve from the pose before follows the motion" {
  let pose = (x : Double) => {
    [tie(at(0, 0, 0)), tie(at(x, 10, 0)), tie(at(x + 20.0, 10, 15))]
  }
  let mut previous = @cables.shape(pose(40.0), [70.0, 40.0])
  for step in 1..<=10 {
    let anchors = pose(40.0 + step.to_double())
    let next = @cables.shape(anchors, [70.0, 40.0], seed=previous)
    closes(next, anchors, 110.0)
    assert_true(next.steps <= 12)
    let old = previous.points()
    for i, p in next.points() {
      assert_true(dist(p, old[i]) < 5.0)
    }
    previous = next
  }
  // Kept points seed a solve just as well.
  let kept = previous.spans.map(s => {
    @cables.SpanShape::through(s.length, s.points).unwrap()
  })
  let again = @cables.shape(
    pose(50.0),
    [70.0, 40.0],
    seed=@cables.Shape::of_spans(kept),
  )
  near(again.energy, previous.energy, by=1.0e-9)
  assert_true(
    @cables.SpanShape::through(1.0, [at(0, 0, 0), at(0, 0, 0)]) is None,
  )
}

///|
test "a hairpin touches itself" {
  let anchors = [
    clip(at(0, 0, 0), at(1, 0, 0)),
    clip(at(0, 4, 0), at(-1, 0, 0)),
  ]
  let sh = @cables.shape(anchors, [120.0])
  closes(sh, anchors, 120.0)
  assert_true(sh.closest_contact(6.0).unwrap().distance < 6.0)
  assert_true(sh.closest_contact(1.0) is None)
  assert_true(sh.closest_contact(0.0) is None)
}

///|
test "the nearest contact is that of all pairs of pieces" {
  let mut state = 7UL
  let next = () => {
    state = state * 6364136223846793005UL + 1442695040888963407UL
    (state >> 11).to_double() / 9007199254740992.0
  }
  let cable = (points : Array[@values.Vec3]) => {
    let mut length = 0.0
    for i in 1..<points.length() {
      length += dist(points[i], points[i - 1])
    }
    @cables.Shape::of_spans([
      @cables.SpanShape::through(length, points).unwrap(),
    ])
  }
  let mut touching = 0
  for _ in 0..<60 {
    let mut p = at(0, 0, 0)
    let points = [p]
    let size = 1.0 + 5.0 * next()
    for _ in 0..<60 {
      p = p +
        at((next() - 0.5) * size, (next() - 0.5) * size, (next() - 0.5) * size)
      points.push(p)
    }
    let sh = cable(points)
    let diameter = 0.5 + 5.5 * next()
    // No point of one part is nearer to a point of another than the contact tells.
    let found = sh.closest_contact(diameter)
    let h = sh.length() / 60.0
    let least = match found {
      Some(c) => c.distance
      None => diameter
    }
    if found is Some(_) {
      touching += 1
    }
    for i in 0..<points.length() {
      for j in (i + 1)..<points.length() {
        if (j - i - 1).to_double() * h > 2.0 * diameter {
          assert_true(dist(points[i], points[j]) >= least - 1.0e-12)
        }
      }
    }
  }
  assert_true(touching > 10)
  // Legs 4 mm apart touch below that and not at it.
  let legs = Array::makei(11, i => at(5.0 * i.to_double(), 0, 0))
  for i in 0..<11 {
    legs.push(at(50.0 - 5.0 * i.to_double(), 4, 0))
  }
  assert_true(cable(legs).closest_contact(4.0) is None)
  assert_true(cable(legs).closest_contact(4.000000001) is Some(_))
}

///|
test "a clip that folds the cable back bends it tighter than slack opens" {
  let hinge = (p : @values.Vec3, degrees : Double) => {
    let (s, c) = @det.sin_cos(degrees * PI / 180.0)
    at(p.x, p.y * c - p.z * s, p.y * s + p.z * c)
  }
  let sweep = (
    lid : (@values.Vec3, @values.Vec3),
    base : (@values.Vec3, @values.Vec3),
    slack : Double,
  ) => {
    let angles = Array::makei(25, k => 5.0 * k.to_double())
    let mut longest = 0.0
    for a in angles {
      let d = dist(base.0, hinge(lid.0, a))
      if d > longest {
        longest = d
      }
    }
    let mut seed : @cables.Shape? = None
    let mut tightest = 1.0e9
    for a in angles {
      let anchors = [
        clip(hinge(lid.0, a), hinge(lid.1, a)),
        clip(base.0, base.1),
      ]
      let sh = @cables.shape(anchors, [longest + slack], seed?, segments=80)
      closes(sh, anchors, longest + slack)
      assert_true(sh.closest_contact(4.0) is None && sh.steps <= 40)
      if sh.tightest() is Some(b) && b.radius < tightest {
        tightest = b.radius
      }
      seed = Some(sh)
    }
    tightest
  }
  let lid = (at(0, 30, 6), at(0, -1, 0))
  for slack in [5.0, 30.0] {
    assert_true(sweep(lid, (at(10, -25, -6), at(0, 1, 0)), slack) < 9.5)
  }
  let along = sweep(
    (at(-25, 4, 3), at(1, 0, 0)),
    (at(25, -4, -3), at(1, 0, 0)),
    5.0,
  )
  assert_true(along > 12.0)
}

///|
test "the lengths of a cut share what is spare by distance" {
  let points = [at(0, 0, 0), at(30, 0, 0), at(30, 10, 0)]
  assert_eq(@cables.lengths_for_cut(points, 48.0), Some([36.0, 12.0]))
  assert_eq(@cables.lengths_for_cut(points, 39.0), None)
  assert_eq(
    @cables.lengths_for_cut([points[0], points[0], points[0]], 6.0),
    Some([3.0, 3.0]),
  )
}

///|
test "hostile input is refused" {
  let a = [tie(at(0, 0, 0)), tie(at(1, 0, 0))]
  let why = (
    anchors : Array[@cables.Anchor],
    lengths : Array[Double],
    segments : Int32,
  ) => refusal(() => ignore(@cables.shape(anchors, lengths, segments~)))
  let chain = Array::makei(401, i => tie(at(i.to_double(), 0, 0)))
  let far = [tie(at(1.0e308, 0, 0)), tie(at(-1.0e308, 0, 0))]
  json_inspect(
    [
      why([a[0]], [], 160),
      why([], [], 160),
      why(a, [1.0, 2.0], 160),
      why(a, [0.0 / 0.0], 160),
      why([clip(at(0, 0, 0), at(0, 0, 0)), a[1]], [2.0], 160),
      why(far, [1.0], 160),
      why(a, [2.0], 0),
      why(a, [2.0], 1025),
      why(chain, Array::make(400, 1.0), 160),
      why(chain[:64].to_owned(), Array::make(63, 1.0), 160),
      why(chain[:4].to_owned(), [2.0e306, 2.0e306, 1.0], 160),
    ],
    content=[
      "Invalid(\"a route needs two anchors and one length a span\")", "Invalid(\"a route needs two anchors and one length a span\")",
      "Invalid(\"a route needs two anchors and one length a span\")", "Invalid(\"anchors and lengths must be finite, lengths not below 0\")",
      "Invalid(\"an anchor direction has no length\")", "Invalid(\"anchors too far apart to measure\")",
      "Invalid(\"segments 1…1024 and iterations 1…10000\")", "Invalid(\"segments 1…1024 and iterations 1…10000\")",
      "Invalid(\"the route's spans take more than 1024 segments between them, at least 4 each\")",
      "done", "Invalid(\"the route's spans take more than 1024 segments between them, at least 4 each\")",
    ],
  )
}

///|
test "a solved cable as arcs keeps its length and bends" {
  let anchors = [clip(at(0, 0, 0), at(0, 1, 0)), tie(at(30, 0, 0))]
  let solved = @cables.shape(anchors, [50.0])
  let arcs = solved.arcs(@cables.SWEEP_ARC_TURN).unwrap()
  let mut length = 0.0
  let mut tightest = 1.0e9
  for i, piece in arcs {
    length += piece.length().unwrap()
    if piece is Arc(a~, center~, ..) && dist(a, center) < tightest {
      tightest = dist(a, center)
    }
    if i > 0 {
      // Each starts where and as the one before ends.
      near(dist(arcs[i - 1].end(), piece.start()), 0.0, by=1.0e-9)
      let before = arcs[i - 1].tangents().unwrap().1
      near(dist(before, piece.tangents().unwrap().0), 0.0, by=1.0e-9)
    }
  }
  near(length, 50.0, by=0.05)
  let bend = solved.tightest().unwrap().radius
  near(tightest, bend, by=0.1 * bend)
  near(dist(arcs[arcs.length() - 1].end(), at(30, 0, 0)), 0.0, by=1.0e-9)
}

///|
test "arcs into an anchor bend the way that the cable does" {
  let points = Array::makei(9, i => {
    let (s, c) = @det.sin_cos(0.12 * i.to_double())
    at(3.0 * c, 3.0 * s, 0)
  })
  let span = @cables.SpanShape::through(
    8.0 * dist(points[0], points[1]),
    points,
  ).unwrap()
  let cable = @cables.Shape::of_spans([span])
  near(cable.tightest().unwrap().radius, 3.0, by=1.0e-9)
  let turns = cable
    .arcs(0.2)
    .unwrap()
    .map(piece => {
      guard! piece is Arc(a~, center~, axis~, angle~)
      (dist(a, center), axis.z * angle)
    })
  let n = turns.length()
  for i, t in turns {
    assert_true(t.1 > 0.0)
    near(t.0, turns[n - 1 - i].0, by=1.0e-9)
    near(t.1, turns[n - 1 - i].1, by=1.0e-9)
  }
}

///|
test "two anchors at one place change nothing" {
  let straight = @cables.shape(
    [tie(at(0, 0, 0)), tie(at(0, 0, 0)), tie(at(0, 10, 0))],
    [0.0, 10.0],
  )
  assert_true(straight.tightest() is None)
  assert_true(straight.arcs(0.2).unwrap() is [Line(a~, b~), ..] && a != b)
  for turned in [false, true] {
    let at = (y : Double) => if turned { at(-y, 0, 0) } else { at(0, y, 0) }
    let once = @cables.shape([tie(at(0)), tie(at(10)), tie(at(20))], [
      12.0, 12.0,
    ])
    let twice = @cables.shape(
      [tie(at(0)), tie(at(10)), tie(at(10)), tie(at(20))],
      [12.0, 0.0, 12.0],
    )
    near(twice.energy, once.energy, by=1.0e-9 * once.energy)
    near(
      twice.tightest().unwrap().radius,
      once.tightest().unwrap().radius,
      by=1.0e-5,
    )
    assert_eq(
      twice.arcs(0.2).unwrap().length(),
      once.arcs(0.2).unwrap().length(),
    )
  }
}
