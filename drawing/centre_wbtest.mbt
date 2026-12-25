// Ported from the tests of crates/feature-drawing/src/drawing_centre_mark.rs, paper_gaps.rs and
// round_axes.rs, and of crates/feature-holes/src/hole_spacing.rs.

///|
fn line(a : (Double, Double), b : (Double, Double)) -> Seg2 {
  Line(a=vec2(a.0, a.1), b=vec2(b.0, b.1))
}

///|
fn[T] refused(f : () -> T raise DrawingError) -> Bool {
  try {
    ignore(f())
    false
  } catch {
    _ => true
  }
}

///|
test "a mark reaches past its circle at both scales" {
  let centre = vec2(30.0, 40.0)
  for size in [(10.0, 12.0), (5.0, 7.0)] {
    let (radius, half) = size
    let lines = centre_cross(centre, (radius, radius), [2.0, 2.0, 2.0, 2.0])
    assert_true(lines[0] == line((30.0 - half, 40.0), (30.0 + half, 40.0)))
    assert_true(lines[1] == line((30.0, 40.0 - half), (30.0, 40.0 + half)))
  }
}

///|
test "each arm and each end has its own overshoot" {
  let centre = vec2(30.0, 40.0)
  let lines = centre_cross(centre, (5.0, 5.0), [9.0, 1.0, 2.0, 0.0])
  assert_true(lines[0] == line((23.0, 40.0), (44.0, 40.0)))
  assert_true(lines[1] == line((30.0, 35.0), (30.0, 46.0)))
  assert_true(
    centre_line(vec2(0.0, 0.0), vec2(3.0, 4.0), (5.0, 10.0)) ==
    line((-3.0, -4.0), (9.0, 12.0)),
  )
  for bad in [-1.0, @double.not_a_number, @double.infinity, MAX_SIDE_MM + 1.0] {
    for slot in 0..<4 {
      let over = [2.0, 2.0, 2.0, 2.0]
      over[slot] = bad
      assert_true(refused(() => centre_cross(centre, (5.0, 5.0), over)))
    }
    let x = vec2(1.0, 0.0)
    assert_true(refused(() => centre_line(vec2(0.0, 0.0), x, (bad, 2.0))))
    assert_true(refused(() => centre_line(vec2(0.0, 0.0), x, (2.0, bad))))
  }
}

///|
test "marks with no size or off the paper are refused" {
  let over = [2.0, 2.0, 2.0, 2.0]
  let zero = vec2(0.0, 0.0)
  for
    r in [0.0, -1.0, @double.not_a_number, @double.infinity, @double.max_value] {
    assert_true(refused(() => centre_cross(zero, (r, r), over)))
  }
  for
    centre in [
      vec2(@double.not_a_number, 0.0),
      vec2(0.0, @double.infinity),
      vec2(MAX_COORDINATE_MM, 0.0),
    ] {
    assert_true(refused(() => centre_cross(centre, (10.0, 10.0), over)))
  }
  assert_true(refused(() => centre_line(zero, zero, (2.0, 2.0))))
  // An arm is checked where it ends: a long one that points inward fits.
  let far = vec2(99000.0, 0.0)
  assert_true(
    centre_cross(far, (500.0, 500.0), [0.0, 0.0, 2000.0, 0.0])[0] ==
    line((96500.0, 0.0), (99500.0, 0.0)),
  )
  assert_true(
    refused(() => centre_cross(far, (500.0, 500.0), [2000.0, 0.0, 0.0, 0.0])),
  )
}

///|
test "a pitch circle splits round its first hole and crosses every hole" {
  let centre = vec2(50.0, 40.0)
  let holes = [
    (vec2(50.0, 60.0), 3.0),
    (vec2(70.0, 40.0), 3.0),
    (vec2(50.0, 20.0), 3.0),
    (vec2(30.0, 40.0), 3.0),
  ]
  let (halves, lines) = pitch_circle(centre, 20.0, holes, 2.0)
  guard halves
    is [Arc(start=first, sweep=a, ..), Arc(start=second, sweep=b, ..)] else {
    fail("two arcs")
  }
  assert_true(first.abs() < 1.0e-9 && (second - PI).abs() < 1.0e-9)
  assert_true(a == PI && b == PI)
  assert_true(lines.length() == 4)
  assert_true(lines[0] == line((50.0, 55.0), (50.0, 65.0)))
  assert_true(lines[1] == line((65.0, 40.0), (75.0, 40.0)))
  assert_true(refused(() => pitch_circle(centre, 20.0, [], 2.0)))
  assert_true(refused(() => pitch_circle(centre, 20.0, [(centre, 3.0)], 2.0)))
  assert_true(refused(() => pitch_circle(centre, 0.0, holes, 2.0)))
  assert_true(refused(() => pitch_circle(centre, 20.0, holes, -1.0)))
}

///|
test "gaps round lines and texts merge and keep the distances of their pieces" {
  let near : GapObstacles = {
    lines: [
      (vec2(8.0, -4.0), vec2(8.0, 4.0)),
      (vec2(10.0, -4.0), vec2(10.0, 4.0)),
    ],
    boxes: [
      (vec2(14.0, -2.0), vec2(16.0, -2.0), vec2(16.0, 2.0), vec2(14.0, 2.0)),
    ],
  }
  let zero = vec2(0.0, 0.0)
  let end = vec2(20.0, 0.0)
  let pieces = near.cut(zero, end)
  let wanted = [(0.0, 7.0), (11.0, 13.0), (17.0, 20.0)]
  assert_true(pieces.length() == wanted.length())
  for i, want in wanted {
    let (seg, distance) = pieces[i]
    assert_true((distance - want.0).abs() < 1.0e-12)
    assert_true((seg.start().x - want.0).abs() < 1.0e-12)
    assert_true((seg.end().x - want.1).abs() < 1.0e-12)
  }
  let none : GapObstacles = { lines: [], boxes: [], }
  assert_true(none.cut(zero, end) == [(line((0.0, 0.0), (20.0, 0.0)), 0.0)])
  let along : GapObstacles = { lines: [(zero, end)], boxes: [], }
  assert_true(along.cut(zero, end).is_empty())
  let twisted : GapObstacles = {
    lines: [],
    boxes: [(zero, vec2(1.0, 1.0), vec2(0.0, 1.0), vec2(1.0, 0.0))],
  }
  assert_true(refused(() => twisted.cut(zero, end)))
}

///|
test "an arc is cut round a line and a text it crosses" {
  let near : GapObstacles = {
    lines: [(vec2(0.0, 5.0), vec2(0.0, 15.0))],
    boxes: [
      (vec2(-11.0, -1.0), vec2(-9.0, -1.0), vec2(-9.0, 1.0), vec2(-11.0, 1.0)),
    ],
  }
  let pieces = near.cut_arc(vec2(0.0, 0.0), 10.0, 0.0, PI)
  assert_true(pieces.length() == 2)
  // One millimetre along the arc each side of the line.
  guard pieces[0].0 is Arc(start~, sweep~, ..) else { fail("an arc") }
  assert_true(start == 0.0 && (sweep - (PI / 2.0 - 0.1)).abs() < 1.0e-12)
  assert_true((pieces[1].1 - (5.0 * PI + 1.0)).abs() < 1.0e-9)
  // The text's box, a millimetre wider, starts at a height of 2.
  assert_true((pieces[1].0.end().y - 2.0).abs() < 1.0e-9)
}

///|
test "holes evenly round a circle" {
  let z = vec3(0.0, 0.0, 1.0)
  let hole = (deg : Double) => {
    let t = deg * PI / 180.0
    vec3(10.0 + 40.0 * @det.cos(t), -5.0 + 40.0 * @det.sin(t), 3.0)
  }
  let round = [0.0, 3.0, 1.0, 5.0, 2.0, 4.0].map(k => hole(k * 60.0 + 15.0))
  guard hole_circle(round, z) is (Some((centre, diameter)), even) else {
    fail("a circle")
  }
  assert_true(even && (diameter - 80.0).abs() < 1.0e-9)
  assert_true(centre.dist(vec3(10.0, -5.0, 3.0)) < 1.0e-9)
  assert_true(
    hole_circle([0.0, 60.0, 120.0, 180.0].map(hole), z) is (Some(_), false),
  )
  let row = [0.0, 1.0, 2.0e6].map(x => vec3(x, 0.0, 0.0))
  assert_true(hole_circle(row, z) is (None, false))
  assert_true(
    refused(() => {
      hole_circle(
        [vec3(0.0, 0.0, 0.0), vec3(5.0, 0.0, 0.0), vec3(5.0, 0.0, 9.0)],
        z,
      )
    }),
  )
}

///|
/// The centres of a pitch circle's holes, and why they aren't on one.
test "a pitch circle needs its holes on one circle" {
  let name = (i : Int32) => "h\{i}"
  let holes = [
    vec2(20.0, 0.0),
    vec2(0.0, 20.0),
    vec2(-20.0, 0.0),
    vec2(0.0, -20.0),
  ]
  let (centre, radius) = circle_through(holes, 1.0e-6, name)
  assert_true(centre.len() < 1.0e-12 && (radius - 20.0).abs() < 1.0e-12)
  let why = (points : Array[Vec2]) => {
    try {
      ignore(circle_through(points, 1.0e-6, name))
      ""
    } catch {
      e => e.message()
    }
  }
  inspect(
    why([vec2(0.0, 0.0), vec2(5.0, 0.0), vec2(9.0, 0.0)]),
    content="the hole centres lie on one line, not a circle",
  )
  inspect(
    why([..holes, vec2(14.0, 14.0)]),
    content="the hole centres don't lie on one circle: hole `h4` is 0.201 mm off it",
  )
}

///|
/// Adds a cylinder's wall on the X axis, `sweep` round from +Y, to `b`.
fn add_round(
  b : @brep.Brep,
  x0 : Double,
  x1 : Double,
  r : Double,
  sweep : Double,
) -> Unit {
  let v = b.vertices.length()
  let e = b.edges.length()
  let frame = (x : Double) => {
    (
      {
        origin: vec3(x, 0.0, 0.0),
        x_axis: vec3(0.0, 1.0, 0.0),
        y_axis: vec3(0.0, 0.0, 1.0),
      } : @brep.Frame)
  }
  let at = (x : Double, t : Double) => {
    (
      { point: vec3(x, r * @det.cos(t), r * @det.sin(t)), tolerance: 1.0e-7, } :
      @brep.Vertex)
  }
  for one in [at(x0, 0.0), at(x0, sweep), at(x1, 0.0), at(x1, sweep)] {
    b.vertices.push(one)
  }
  let whole = sweep >= TAU
  let edge = (curve : @brep.Curve, to : Double, from : Int32, end : Int32) => {
    b.edges.push({
      curve,
      nurbs: None,
      interval: (0.0, to),
      vertices: (from, end),
      tolerance: 1.0e-7,
      uses: [],
    })
  }
  let side = (from : Int32, end : Int32) => {
    edge(
      Line(start=b.vertices[from].point, end=b.vertices[end].point),
      1.0,
      from,
      end,
    )
  }
  let rim = (x : Double, from : Int32) => {
    edge(
      Circle(frame=frame(x), radius=r),
      fmin(sweep, TAU),
      from,
      if whole {
        from
      } else {
        from + 1
      },
    )
  }
  rim(x0, v)
  rim(x1, v + 2)
  side(v, v + 2)
  let ring = if whole {
    [e, e + 2, e + 1, e + 2]
  } else {
    side(v + 1, v + 3)
    [e, e + 3, e + 1, e + 2]
  }
  b.faces.push({
    surface: Cylinder(frame=frame(x0), radius=r),
    nurbs: None,
    domain: ((0.0, sweep), (0.0, x1 - x0)),
    loops: [
      Edges(
        edges=ring.map(edge => {
          edge,
          forward: true,
          pcurve: Spline(knots=[], points=[]),
        }),
      ),
    ],
  })
}

///|
fn a_round(sweep : Double) -> @brep.Brep {
  let b : @brep.Brep = {
    version: 1,
    tolerance: 1.0e-7,
    regions: [],
    shells: [],
    faces: [],
    edges: [],
    vertices: [],
  }
  add_round(b, 0.0, 80.0, 10.0, sweep)
  b
}

///|
test "a round feature's axis is seen square to it alone" {
  let b = a_round(TAU)
  let front = vec3(0.0, 1.0, 0.0)
  guard side_on_axes(b, front) is [one] else { fail("one axis") }
  assert_true(one.ends.0.len() < 1.0e-9)
  assert_true(one.ends.1.dist(vec3(80.0, 0.0, 0.0)) < 1.0e-9)
  assert_true(one.rims == [0, 1])
  for n in [vec3(0.0, 0.0, -1.0), vec3(0.0, 0.6, 0.8), vec3(0.0, 1.0e-3, 0.0)] {
    assert_true(side_on_axes(b, n).length() == 1)
  }
  for n in [vec3(1.0, 0.0, 0.0), vec3(1.0, 1.0, 0.0), vec3(1.0e-5, 1.0, 0.0)] {
    assert_true(side_on_axes(b, n).is_empty())
  }
  for n in [vec3(0.0, 0.0, 0.0), vec3(@double.not_a_number, 1.0, 0.0)] {
    assert_true(refused(() => side_on_axes(b, n)))
  }
}

///|
test "only more than half a turn is a round feature" {
  let front = vec3(0.0, 1.0, 0.0)
  for sweep in [PI / 2.0, PI, PI - 0.1] {
    assert_true(side_on_axes(a_round(sweep), front).is_empty())
  }
  for sweep in [PI + 0.01, 1.5 * PI, TAU - 0.3] {
    assert_true(side_on_axes(a_round(sweep), front).length() == 1)
  }
}

///|
test "faces on one axis share its line" {
  let b = a_round(TAU)
  add_round(b, 80.0, 110.0, 6.0, TAU)
  add_round(b, -5.0, 20.0, 3.0, TAU)
  guard side_on_axes(b, vec3(0.0, 1.0, 0.0)) is [one] else { fail("one axis") }
  assert_true(one.ends.0.dist(vec3(-5.0, 0.0, 0.0)) < 1.0e-9)
  assert_true(one.ends.1.dist(vec3(110.0, 0.0, 0.0)) < 1.0e-9)
}

///|
test "arcs that go all round a circle make a rim" {
  assert_true(full_rim([(0.3, TAU)]))
  assert_true(full_rim([(0.0, PI), (PI, PI)]))
  assert_true(full_rim([(1.0, -PI), (1.0, PI)]))
  assert_true(!full_rim([(0.0, PI), (PI, PI - 0.01)]))
  assert_true(!full_rim([(0.0, 0.0)]))
}
