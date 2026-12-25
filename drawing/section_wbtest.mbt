// Section views: cutting lines, the cut bodies and their hatching. The numbers are those of
// crates/doc/src/drawing/cutting_line_tests.rs, crates/geom/src/paper/clip_tests.rs,
// crates/viewport/src/hatch_tests.rs and
// solidcore/crates/solidcore-kernel/src/prism/profile/line_family/clip_tests.rs.

///|
fn cut_line(
  kind : SectionKind,
  points : Array[(Double, Double)],
  left : Bool,
) -> CuttingLine raise DrawingError {
  CuttingLine::new(kind, points.map(p => vec2(p.0, p.1)), left)
}

///|
fn refusal(
  kind : SectionKind,
  points : Array[(Double, Double)],
  left~ : Bool = true,
) -> String {
  try cut_line(kind, points, left) catch {
    e => e.message()
  } noraise {
    _ => "taken"
  }
}

///|
test "a line along a paper axis gives the parent turned about it" {
  let front = NamedView::Front.basis()
  let turned = (
    a : (Double, Double),
    b : (Double, Double),
    left : Bool,
    parent : Plane,
  ) => cut_line(Full, [a, b], left).basis(parent)
  for
    row in (
      [
        ((-10.0, 5.0), (50.0, 5.0), false, Top),
        ((-10.0, 5.0), (50.0, 5.0), true, Bottom),
        ((50.0, 5.0), (-10.0, 5.0), true, Top),
        ((5.0, -10.0), (5.0, 50.0), false, Left),
        ((5.0, -10.0), (5.0, 50.0), true, Right),
      ] : Array[((Double, Double), (Double, Double), Bool, NamedView)]) {
    let (a, b, left, view) = row
    let got = turned(a, b, left, front)
    let wanted = view.basis()
    assert_true(got.x == wanted.x && got.y == wanted.y)
  }
  let half = cut_line(Half, [(-10.0, 5.0), (20.0, 5.0), (20.0, 20.0)], false).basis(
    front,
  )
  assert_true(
    half.x == NamedView::Top.basis().x && half.y == NamedView::Top.basis().y,
  )
  let below = turned((0.0, 5.0), (40.0, 5.0), true, NamedView::Top.basis())
  assert_true(below.x == front.x && below.y == front.y)
}

///|
test "a slanted line looks the arrows' way and its plane holds it" {
  let parent : Plane = {
    ..NamedView::IsoFrontRight.basis(),
    origin: vec3(3.0, -2.0, 7.0),
  }
  let turn = PI / 6.0
  let a = vec2(1.0, 2.0)
  let b = vec2(1.0 + @det.cos(turn) * 20.0, 2.0 + @det.sin(turn) * 20.0)
  let world = (v : Vec2) => parent.x.scale(v.x) + parent.y.scale(v.y)
  for left in [true, false] {
    let line = CuttingLine::new(Full, [a, b], left)
    let basis = line.basis(parent)
    let to_arrows = world(if left { (b - a).perp() } else { -(b - a).perp() })
      .normalized()
      .unwrap()
    let normal = basis.x.cross(basis.y)
    assert_true((normal + to_arrows).len() < 1.0e-12)
    assert_true(normal.dot(world(b - a).normalized().unwrap()).abs() < 1.0e-12)
    assert_true(basis.origin == parent.origin)
    let plane = line.first_plane(parent)
    let n = plane.x.cross(plane.y)
    for
      p in [
        parent.origin + world(a),
        parent.origin + world(b),
        parent.origin + world(a) + parent.x.cross(parent.y).scale(9.0),
      ] {
      assert_true((p - plane.origin).dot(n).abs() < 1.0e-12)
    }
    assert_true(n.dot(to_arrows) > 0.0)
  }
}

///|
test "hostile cutting lines are refused" {
  let count = "a cutting line has 2 to 32 points"
  assert_eq(refusal(Full, []), count)
  assert_eq(refusal(Full, [(0.0, 0.0)]), count)
  assert_eq(
    refusal(Offset, Array::makei(33, i => (i.to_double(), (i % 2).to_double()))),
    count,
  )
  for
    bad in [
      @double.not_a_number, @double.infinity, @double.neg_infinity, 1.0e300, 1.0000001e12,
    ] {
    assert_eq(
      refusal(Full, [(0.0, 0.0), (bad, 1.0)]),
      "a cutting line's points are finite and within 1e12 mm",
    )
  }
  assert_eq(refusal(Full, [(0.0, 0.0), (1.0e12, -1.0e12)]), "taken")
  let apart = "a cutting line's points are at least 0.000001 mm apart"
  assert_eq(refusal(Full, [(1.0, 1.0), (1.0, 1.0)]), apart)
  assert_eq(refusal(Full, [(0.0, 0.0), (9.0e-7, 0.0)]), apart)
  assert_eq(refusal(Full, [(0.0, 0.0), (1.0e-6, 0.0)]), "taken")
  assert_eq(
    refusal(Full, [(0.0, 0.0), (1.0, 0.0), (2.0, 0.0)]),
    "a full section's cutting line has 2 points",
  )
  assert_eq(
    refusal(Half, [(0.0, 0.0), (1.0, 0.0)]),
    "a half section's cutting line has 3 points",
  )
  let square = "a half section's cutting line turns a square corner"
  assert_eq(refusal(Half, [(-1.0, 0.0), (0.0, 0.0), (1.0e-9, -1.0)]), "taken")
  assert_eq(refusal(Half, [(-1.0, 0.0), (0.0, 0.0), (1.1e-9, -1.0)]), square)
  assert_eq(refusal(Half, [(0.0, 0.0), (1.0, 0.0), (0.5, 0.0)]), square)
  let away = "a half section's cutting line turns away from its arrows"
  assert_eq(refusal(Half, [(-5.0, 20.0), (20.0, 20.0), (20.0, 45.0)]), away)
  assert_eq(
    refusal(Half, [(-5.0, 20.0), (20.0, 20.0), (20.0, -5.0)], left=false),
    away,
  )
  let even = "an offset section's cutting line has an even number of points, 4 or more"
  assert_eq(refusal(Offset, [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0)]), even)
  assert_eq(refusal(Offset, [(0.0, 0.0), (1.0, 0.0)]), even)
  assert_eq(
    refusal(Offset, [(0.0, 0.0), (1.0, 0.0), (1.1, 1.0), (2.0, 1.0)]),
    "an offset section's cutting line turns only square corners",
  )
  assert_eq(
    refusal(Offset, [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]),
    "an offset section's legs all run the same way as its first",
  )
  assert_eq(
    refusal(Offset, [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (2.0, 1.0)]),
    "taken",
  )
  let aligned = "an aligned section's arms meet at an angle, not straight on or folded back"
  assert_eq(refusal(Aligned, [(0.0, 0.0), (1.0, 0.0), (2.0, 0.0)]), aligned)
  assert_eq(refusal(Aligned, [(0.0, 0.0), (1.0, 0.0), (0.0, 0.0)]), aligned)
  assert_eq(refusal(Aligned, [(0.0, 0.0), (1.0, 0.0), (1.0, 0.0)]), apart)
}

///|
fn ring(points : Array[(Double, Double)]) -> Array[Vec2] {
  points.map(p => vec2(p.0, p.1))
}

///|
fn block(x0 : Double, y0 : Double, x1 : Double, y1 : Double) -> Array[Vec2] {
  ring([(x0, y0), (x1, y0), (x1, y1), (x0, y1)])
}

///|
/// Checks lines against expected ends, whichever way round and in whichever order.
fn same_lines(
  got : Array[Seg2],
  wanted : Array[(Double, Double, Double, Double)],
) -> Unit raise {
  assert_eq(got.length(), wanted.length())
  for w in wanted {
    let (a, b) = (vec2(w.0, w.1), vec2(w.2, w.3))
    assert_true(
      got
      .iter()
      .any(s => {
        guard s is Line(a=p, b=q) else { return false }
        (p.dist(a) < 1.0e-9 && q.dist(b) < 1.0e-9) ||
        (p.dist(b) < 1.0e-9 && q.dist(a) < 1.0e-9)
      }),
    )
  }
}

///|
/// The lines along x at the height `y` alone: the spacing passes everything by.
fn along(
  loops : Array[Array[Vec2]],
  y : Double,
) -> Array[(Double, Double)] raise NoHatch {
  let out = []
  for s in hatch_lines(loops, 0.0, vec2(0.0, y), 1000.0) {
    if s is Line(a~, b~) {
      out.push((a.x, b.x))
    }
  }
  out
}

///|
test "hatch lines of a plate and round its hole are the ones found by hand" {
  let r = 2.0.sqrt()
  let plate = block(0.0, 0.0, 40.0, 20.0)
  same_lines(hatch_lines([plate], PI / 4.0, vec2(0.0, 0.0), 5.0), [
    (25.0 * r, 0.0, 40.0, 40.0 - 25.0 * r),
    (20.0 * r, 0.0, 40.0, 40.0 - 20.0 * r),
    (15.0 * r, 0.0, 40.0, 40.0 - 15.0 * r),
    (10.0 * r, 0.0, 20.0 + 10.0 * r, 20.0),
    (5.0 * r, 0.0, 20.0 + 5.0 * r, 20.0),
    (0.0, 0.0, 20.0, 20.0),
    (0.0, 5.0 * r, 20.0 - 5.0 * r, 20.0),
    (0.0, 10.0 * r, 20.0 - 10.0 * r, 20.0),
  ])
  let hole = ring([(10.0, 5.0), (10.0, 15.0), (20.0, 15.0), (20.0, 5.0)])
  let wanted = [
    (25.0 * r, 0.0, 40.0, 40.0 - 25.0 * r),
    (20.0 * r, 0.0, 40.0, 40.0 - 20.0 * r),
    (15.0 * r, 0.0, 40.0, 40.0 - 15.0 * r),
    (10.0 * r, 0.0, 5.0 + 10.0 * r, 5.0),
    (20.0, 20.0 - 10.0 * r, 20.0 + 10.0 * r, 20.0),
    (5.0 * r, 0.0, 5.0 + 5.0 * r, 5.0),
    (20.0, 20.0 - 5.0 * r, 20.0 + 5.0 * r, 20.0),
    (0.0, 0.0, 10.0, 10.0),
    (15.0, 15.0, 20.0, 20.0),
    (0.0, 5.0 * r, 20.0 - 5.0 * r, 20.0),
    (0.0, 10.0 * r, 20.0 - 10.0 * r, 20.0),
  ]
  same_lines(hatch_lines([plate, hole], PI / 4.0, vec2(0.0, 0.0), 5.0), wanted)
  // Whichever way round and wherever the loops start.
  let turned = (points : Array[Vec2]) => {
    Array::makei(points.length(), i => points[(6 - i) % points.length()])
  }
  same_lines(
    hatch_lines([turned(plate), turned(hole)], PI / 4.0, vec2(0.0, 0.0), 5.0),
    wanted,
  )
}

///|
test "a hatch line along or touching the outline has no ink there" {
  let plate = [block(0.0, 0.0, 40.0, 20.0)]
  for y in [0.0, 20.0, -1.0, 21.0] {
    assert_eq(along(plate, y), [])
  }
  assert_eq(along(plate, 10.0), [(0.0, 40.0)])
  assert_eq(along([ring([(0.0, 0.0), (8.0, 0.0), (4.0, 4.0)])], 4.0), [])
  // A shelf and a hole's edge on the line are left out.
  let shelf = ring([
    (0.0, 0.0),
    (12.0, 0.0),
    (12.0, 8.0),
    (8.0, 8.0),
    (8.0, 4.0),
    (4.0, 4.0),
    (4.0, 8.0),
    (0.0, 8.0),
  ])
  assert_eq(along([shelf, block(1.0, 2.0, 3.0, 4.0)], 4.0), [
    (0.0, 1.0),
    (3.0, 4.0),
    (8.0, 12.0),
  ])
  // A corner that only touches the line parts it.
  let notched = ring([
    (0.0, 0.0),
    (2.0, 0.0),
    (4.0, 4.0),
    (6.0, 0.0),
    (8.0, 0.0),
    (8.0, 6.0),
    (0.0, 6.0),
  ])
  assert_eq(along([notched], 4.0), [(0.0, 4.0), (4.0, 8.0)])
  // A hole far narrower than any tolerance still parts it.
  let width = 1.0 / 1_099_511_627_776.0
  assert_eq(
    along([block(0.0, 0.0, 8.0, 6.0), block(4.0, 2.0, 4.0 + width, 4.0)], 3.0),
    [(0.0, 4.0), (4.0 + width, 8.0)],
  )
}

///|
/// `v` moved by `n` units in the last place, for `v` above 0.
fn ulps(v : Double, n : Int32) -> Double {
  (v.reinterpret_as_int64() + n.to_int64()).reinterpret_as_double()
}

///|
test "lines through the corners of a square are told at every rounding" {
  // Lines x + y = 2, 22 and 42: two touch the square at a corner, one is its diagonal.
  let r = 2.0.sqrt()
  for code = 0; code < 6561; code = code + 7 {
    let at = (v : Double, place : Int32) => ulps(v, code / place % 3 - 1)
    let square = ring([
      (at(1.0, 1), at(1.0, 3)),
      (at(21.0, 9), at(1.0, 27)),
      (at(21.0, 81), at(21.0, 243)),
      (at(1.0, 729), at(21.0, 2187)),
    ])
    let drawn = hatch_lines(
      [square],
      3.0 * (PI / 4.0),
      vec2(1.0, 1.0),
      10.0 * r,
    )
    let long = drawn.filter(s => s.start().dist(s.end()) >= 1.0e-13)
    assert_true(drawn.length() - long.length() <= 2)
    same_lines(long, [(21.0, 1.0, 1.0, 21.0)])
  }
}

///|
test "upright lines along a side and through corners are told" {
  // As a drawing's fill has them: a quarter turn's cosine isn't quite nothing.
  let plate = block(100.0, 100.0, 160.0, 140.0)
  let lines = hatch_lines([plate], PI / 2.0, vec2(0.0, 0.0), 5.0)
  let inner = lines.filter(s => {
    s.start().x > 100.0 + 1.0e-9 && s.start().x < 160.0 - 1.0e-9
  })
  assert_eq(inner.length(), 11)
  assert_true(lines.length() <= 13)
  for s in lines {
    assert_true(s.start().dist(s.end()) <= 40.0 + 1.0e-9)
  }
  let corner = ring([(200.0, 90.0), (240.0, 90.0), (240.0, 130.0)])
  let lines = hatch_lines([corner], PI / 2.0, vec2(0.0, 0.0), 5.0)
  let inner = lines.filter(s => {
    s.start().x > 200.0 + 1.0e-9 && s.start().x < 240.0 - 1.0e-9
  })
  assert_eq(inner.length(), 7)
  for s in inner {
    assert_true(
      (s.start().dist(s.end()) - (s.start().x - 200.0)).abs() < 1.0e-9,
    )
  }
}

///|
test "outlines that cross themselves or each other aren't hatched" {
  let bad = (loops : Array[Array[Vec2]]) => {
    try hatch_lines(loops, 0.0, vec2(0.0, 0.0), 1.0) catch {
      NoHatch(_) => true
    } noraise {
      _ => false
    }
  }
  assert_true(bad([ring([(0.0, 0.0), (4.0, 4.0), (4.0, 0.0), (0.0, 4.0)])]))
  assert_true(bad([block(0.0, 0.0, 10.0, 10.0), block(5.0, 5.0, 15.0, 8.0)]))
  assert_true(bad([block(0.0, 0.0, 10.0, 10.0), block(20.0, 5.0, 25.0, 8.0)]))
  assert_true(bad([ring([(0.0, 0.0), (1.0, 0.0)])]))
  assert_true(bad([block(0.0, 0.0, @double.not_a_number, 1.0)]))
  assert_false(bad([block(0.0, 0.0, 10.0, 10.0)]))
}

///|
fn sides(points : Array[Vec2]) -> Array[(Vec2, Vec2)] {
  Array::makei(points.length(), i => {
    (points[i], points[(i + 1) % points.length()])
  })
}

///|
test "bodies whose cuts touch or overlap are hatched differently" {
  let shapes = [
    block(0.0, 0.0, 100.0, 100.0),
    block(40.0, 40.0, 60.0, 60.0),
    block(200.0, 0.0, 210.0, 10.0),
  ].map(sides)
  assert_eq(touching(shapes), [[1], [0], []])
  // Six side by side, all of one colour of their own: neighbours still differ.
  let row = Array::makei(6, i => {
    let x = i.to_double() * 10.0
    sides(block(x, 0.0, x + 10.0, 10.0))
  })
  let picked = choose_hatches(Array::make(6, 5UL), row)
  for i in 1..<6 {
    assert_true(picked[i] != picked[i - 1])
  }
  // Alone, each keeps its own.
  assert_eq(choose_hatches([5UL], [row[0]]), choose_hatches([5UL], [row[3]]))
  assert_eq(touching([[], [], []]), [[], [], []])
}

///|
test "a filled area is kept or dropped whole by a detail's window" {
  let square = (x0 : Double, y0 : Double, x1 : Double, y1 : Double) => {
    @values.Loop2::polygon(block(x0, y0, x1, y1)).segs
  }
  let kept = (window : Region, loops : Array[Array[Seg2]]) => {
    window.cut([Fill(loops)]).length() catch {
      _ => -1
    }
  }
  for window in [a_window(0.0, 0.0, 10.0, 10.0), a_disc(5.0, 5.0, 7.5)] {
    assert_eq(
      kept(window, [square(2.0, 2.0, 8.0, 8.0), square(4.0, 4.0, 6.0, 6.0)]),
      1,
    )
    assert_eq(kept(window, [square(20.0, 20.0, 30.0, 30.0)]), 0)
    assert_eq(
      kept(window, [
        square(-20.0, -20.0, 30.0, 30.0),
        square(-15.0, -15.0, 25.0, 25.0),
      ]),
      0,
    )
    let poking = @values.Loop2::polygon(
        ring([(8.0, 5.0), (30.0, 0.0), (30.0, 10.0)]),
      ).segs
    assert_eq(kept(window, [poking]), -1)
    assert_eq(kept(window, [square(-20.0, -20.0, 30.0, 30.0)]), -1)
  }
}

///|
test "a full section through a drilled box" {
  let (_, bodies) = bodies_of(drilled_box)
  let ids = IdSource::seeded(5UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let (d, top) = d.add_base(
    d.sheets[0].id,
    Top,
    Some(vec2(200.0, 150.0)),
    settings,
    bodies,
    ids,
  )
  // The box is 40 by 30 round the view's middle; the hole's middle is at (15, 12) of it.
  let at = (x : Double, y : Double) => vec2(180.0 + x, 135.0 + y)
  let cut = (y : Double, left : Bool) => {
    d.add_section(top, at(-5.0, y), at(45.0, y), left, None, bodies, ids)
  }
  let (with_cut, id) = cut(12.0, true)
  let view = with_cut.resolve(id)
  assert_true(view.basis.x == NamedView::Front.basis().x)
  assert_true(view.basis.y == NamedView::Front.basis().y)
  // Seen from the front, in line with its parent and below it.
  let place = with_cut.view_centre(id)
  assert_true((place.x - 200.0).abs() < 1.0e-9 && place.y < 135.0)
  let own = with_cut.source_bodies(view, () => Ok(bodies))
  // Of 0 to 30 what lies behind the cut at 12 is left.
  let reach = (bodies : Bodies) => {
    let points = bodies.bodies[0].shape.brep.vertices.map(v => v.point.y)
    let mut box = (points[0], points[0])
    for p in points {
      box = (fmin(box.0, p), fmax(box.1, p))
    }
    box
  }
  assert_eq(reach(own), (12.0, 30.0))
  // The cut's two faces: 0 to 10 and 20 to 40 across, 20 high, each hatched for itself.
  let frame = own.view_frame(view, place)
  let caps = own.caps[0]
  assert_eq(caps.length(), 2)
  let areas = caps.map(f => own.bodies[0].cap(f, frame).outer.signed_area())
  areas.sort()
  assert_true((areas[0] - 200.0).abs() < 1.0e-9)
  assert_true((areas[1] - 400.0).abs() < 1.0e-9)
  let marks = own.hatching(frame, Mm0_5)
  assert_true(marks.length() > 4)
  for m in marks {
    guard m is Stroke(path=[Line(a~, b~)], ..) else { fail("not a line") }
    for p in [a, b] {
      let x = p.x - place.x + 20.0
      assert_true(
        (x > -1.0e-9 && x < 10.0 + 1.0e-9) ||
        (x > 20.0 - 1.0e-9 && x < 40.0 + 1.0e-9),
      )
    }
  }
  // Off the body it cuts nothing.
  let said = try cut(200.0, true) catch {
    e => e.message()
  } noraise {
    _ => "made"
  }
  assert_eq(said, CUTS_NOTHING)
  // Along the hole's side, clear of it, one whole face.
  let (clear, id) = cut(25.0, false)
  let view = clear.resolve(id)
  let own = clear.source_bodies(view, () => Ok(bodies))
  assert_eq(own.caps[0].length(), 1)
  assert_eq(reach(own), (0.0, 25.0))
}

///|
test "an aligned section is refused by name" {
  let (_, bodies) = bodies_of(drilled_box)
  let ids = IdSource::seeded(5UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let sheet = d.sheets[0].id
  let (d, top) = d.add_base(sheet, Top, None, ViewSettings::none(), bodies, ids)
  let section = (line : CuttingLine) => {
    let kind : Json = {
      "section": { "parent": id_json(top), "line": line.to_json() },
    }
    try {
      let d = d.with_views([
        view_json(
          5UL,
          sheet,
          kind,
          At(vec2(100.0, 50.0)),
          Json::object(Map([])),
        ),
      ])
      d.source_bodies(d.resolve(5UL), () => Ok(bodies)) |> ignore
      "drawn"
    } catch {
      e => e.message()
    }
  }
  let aligned = cut_line(Aligned, [(-10.0, 0.0), (0.0, 0.0), (0.0, 10.0)], true)
  assert_eq(
    section(aligned),
    "This port can't do that yet: aligned section views",
  )
}

///|
test "a short run of doubt between hidden pieces is hidden" {
  // End to end along the x axis, at the lengths given; `closed` ends where it starts.
  let settled = (
    seen : Array[@hlr.Visibility?],
    lengths : Array[Double],
    closed : Bool,
  ) => {
    let at = [0.0]
    for l in lengths {
      at.push(at[at.length() - 1] + l)
    }
    let n = lengths.length()
    settled_hidden(seen, k => {
      let end = if closed && k + 1 == n { 0.0 } else { at[k + 1] }
      if closed && k + 1 == n {
        // Out and back, as short as asked.
        let turn = vec2(at[k] * 0.5, 0.0)
        [Line(a=vec2(at[k], 0.0), b=turn), Line(a=turn, b=vec2(end, 0.0))]
      } else {
        [Line(a=vec2(at[k], 0.0), b=vec2(end, 0.0))]
      }
    })
  }
  let hidden : @hlr.Visibility? = Some(Hidden)
  let doubt : @hlr.Visibility? = Some(Uncertain)
  let visible : @hlr.Visibility? = Some(Visible)
  assert_eq(
    settled([hidden, doubt, doubt, hidden], [5.0, 0.1, 0.1, 5.0], false),
    [false, true, true, false],
  )
  // Too long, beside a visible piece, or at the line's own end: still in doubt.
  assert_eq(settled([hidden, doubt, hidden], [5.0, 0.3, 5.0], false), [
    false, false, false,
  ])
  assert_eq(settled([hidden, doubt, visible], [5.0, 0.1, 5.0], false), [
    false, false, false,
  ])
  assert_eq(settled([doubt, hidden], [0.1, 5.0], false), [false, false])
  assert_eq(settled([hidden, doubt, hidden], [5.0, 0.0005, 5.0], false), [
    false, false, false,
  ])
  // Around the end of a closed line.
  assert_eq(settled([doubt, hidden], [0.1, 5.0], true), [true, false])
}
