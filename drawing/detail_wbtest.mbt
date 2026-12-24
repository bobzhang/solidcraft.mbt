// Ported from crates/geom/src/paper/clip_tests.rs and crates/geom/src/drawing_detail_tests.rs.

///|
fn a_line(x0 : Double, y0 : Double, x1 : Double, y1 : Double) -> Seg2 {
  Line(a=vec2(x0, y0), b=vec2(x1, y1))
}

///|
fn an_arc(start : Double, sweep : Double) -> Seg2 {
  Arc(center=vec2(0.0, 0.0), radius=10.0, start~, sweep~)
}

///|
fn a_stroke(path : Array[Seg2], closed : Bool, pattern? : Dashes) -> Item {
  Stroke(path~, closed~, width=0.35, pattern~)
}

///|
fn a_window(x0 : Double, y0 : Double, x1 : Double, y1 : Double) -> Region {
  Rectangle(min=vec2(x0, y0), max=vec2(x1, y1))
}

///|
fn a_disc(x : Double, y : Double, radius : Double) -> Region {
  Circle(centre=vec2(x, y), radius~)
}

///|
fn item_numbers(item : Item) -> Array[Double] {
  guard item is Stroke(path~, closed~, pattern~, ..) else { return [] }
  let out = [if closed { 1.0 } else { 0.0 }]
  for seg in path {
    match seg {
      Line(a~, b~) => out.append([a.x, a.y, b.x, b.y])
      Arc(center~, radius~, start~, sweep~) =>
        out.append([center.x, center.y, radius, start, sweep])
      _ => ()
    }
  }
  if pattern is Some(d) {
    out.append(d.lengths)
    out.push(d.phase)
  }
  out
}

///|
fn cuts_to(window : Region, item : Item, wanted : Array[Item]) -> Unit raise {
  let got = window.cut([item]).map(item_numbers)
  let wanted = wanted.map(item_numbers)
  assert_eq(got.length(), wanted.length())
  for i, numbers in got {
    assert_eq(numbers.length(), wanted[i].length())
    for k, v in numbers {
      assert_true((v - wanted[i][k]).abs() < 1.0e-9)
    }
  }
}

///|
test "a line keeps what lies inside" {
  let rule = (x0 : Double, y0 : Double, x1 : Double, y1 : Double) => {
    a_stroke([a_line(x0, y0, x1, y1)], false)
  }
  let window = a_window(5.0, -1.0, 30.0, 1.0)
  cuts_to(window, rule(0.0, 0.0, 20.0, 0.0), [rule(5.0, 0.0, 20.0, 0.0)])
  cuts_to(window, rule(-10.0, 0.0, 40.0, 0.0), [rule(5.0, 0.0, 30.0, 0.0)])
  cuts_to(window, rule(0.0, 1.0, 20.0, 1.0), [rule(5.0, 1.0, 20.0, 1.0)])
  let disc = a_disc(10.0, 0.0, 4.0)
  cuts_to(disc, rule(0.0, 0.0, 20.0, 0.0), [rule(6.0, 0.0, 14.0, 0.0)])
  // One that only touches, or reaches in by less than EPS, is dropped.
  cuts_to(disc, rule(0.0, 4.0, 20.0, 4.0), [])
  cuts_to(disc, rule(0.0, 4.0 - 5.0e-10, 20.0, 4.0 - 5.0e-10), [])
}

///|
let round_the_seam : ReadOnlyArray[(Double, Double, Double, Double)] = [
  (10.0, 5.0, 10.0, 10.0),
  (10.0, 10.0, 0.0, 10.0),
  (0.0, 10.0, 0.0, 0.0),
  (0.0, 0.0, 10.0, 0.0),
  (10.0, 0.0, 10.0, 5.0),
]

///|
fn seam_square() -> Array[Seg2] {
  [..round_the_seam.iter()].map(s => a_line(s.0, s.1, s.2, s.3))
}

///|
test "a closed line cut open rejoins across its seam" {
  let window = a_window(5.0, -5.0, 20.0, 20.0)
  let from_origin = [
    a_line(0.0, 0.0, 10.0, 0.0),
    a_line(10.0, 0.0, 10.0, 10.0),
    a_line(10.0, 10.0, 0.0, 10.0),
    a_line(0.0, 10.0, 0.0, 0.0),
  ]
  cuts_to(window, a_stroke(from_origin, true), [
    a_stroke(
      [
        a_line(5.0, 0.0, 10.0, 0.0),
        a_line(10.0, 0.0, 10.0, 10.0),
        a_line(10.0, 10.0, 5.0, 10.0),
      ],
      false,
    ),
  ])
  cuts_to(window, a_stroke(seam_square(), true), [
    a_stroke(
      [
        a_line(5.0, 0.0, 10.0, 0.0),
        a_line(10.0, 0.0, 10.0, 5.0),
        a_line(10.0, 5.0, 10.0, 10.0),
        a_line(10.0, 10.0, 5.0, 10.0),
      ],
      false,
    ),
  ])
}

///|
test "arcs are cut where they cross the edge" {
  let circle = a_stroke([an_arc(0.0, PI), an_arc(PI, PI)], true)
  cuts_to(a_window(0.0, -20.0, 20.0, 20.0), circle, [
    a_stroke([an_arc(1.5 * PI, PI / 2.0), an_arc(0.0, PI / 2.0)], false),
  ])
  cuts_to(a_disc(10.0, 0.0, 10.0), circle, [
    a_stroke([an_arc(5.0 * PI / 3.0, PI / 3.0), an_arc(0.0, PI / 3.0)], false),
  ])
  cuts_to(
    a_window(-20.0, 0.0, 20.0, 20.0),
    a_stroke([an_arc(PI / 2.0, -PI)], false),
    [a_stroke([an_arc(PI / 2.0, -PI / 2.0)], false)],
  )
}

///|
test "a dashed line keeps its dashes where they were" {
  let dashes = (on : Double, off : Double, phase : Double) => {
    lengths: [on, off],
    phase,
  }
  cuts_to(
    a_window(4.25, -1.0, 30.0, 1.0),
    a_stroke(
      [a_line(0.0, 0.0, 20.0, 0.0)],
      false,
      pattern=dashes(2.0, 1.0, 0.5),
    ),
    [
      a_stroke(
        [a_line(4.25, 0.0, 20.0, 0.0)],
        false,
        pattern=dashes(2.0, 1.0, 1.75),
      ),
    ],
  )
  let window = a_window(5.0, -5.0, 20.0, 20.0)
  let first = [a_line(10.0, 5.0, 10.0, 10.0), a_line(10.0, 10.0, 5.0, 10.0)]
  let second = [a_line(5.0, 0.0, 10.0, 0.0), a_line(10.0, 0.0, 10.0, 5.0)]
  cuts_to(
    window,
    a_stroke(seam_square(), true, pattern=dashes(2.0, 2.0, 1.0)),
    [a_stroke([..second, ..first], false, pattern=dashes(2.0, 2.0, 3.0))],
  )
  // 40 mm is no whole number of these patterns: the parts stay apart.
  cuts_to(
    window,
    a_stroke(seam_square(), true, pattern=dashes(2.0, 1.0, 1.0)),
    [
      a_stroke(first, false, pattern=dashes(2.0, 1.0, 1.0)),
      a_stroke(second, false, pattern=dashes(2.0, 1.0, 1.0)),
    ],
  )
}

///|
test "a curve along the edge is refused" {
  let y = 5.0 + EPS
  let along : Seg2 = Cubic(
    p0=vec2(2.0, y),
    p1=vec2(4.0, y),
    p2=vec2(6.0, y),
    p3=vec2(8.0, y),
  )
  assert_true(
    fails(() => a_window(0.0, 0.0, 10.0, 5.0).cut([a_stroke([along], false)])),
  )
}

///|
test "a detail's outline and window land where worked by hand" {
  let parent = ViewFrame::new(
    NamedView::Front.basis(),
    Scale::parse("1:2"),
    vec2(0.0, 0.0),
    vec2(100.0, 150.0),
  )
  let near = (a : Vec2, x : Double, y : Double) => a.dist(vec2(x, y)) < 1.0e-9
  guard detail_mark(parent, a_disc(40.0, 10.0, 5.0), Scale::parse("2:1"))
    is Some((Circle(centre~, radius~), anchor)) else {
    fail("no mark")
  }
  assert_true(near(centre, 120.0, 155.0) && (radius - 2.5).abs() < 1.0e-9)
  // 2 mm past the outline, up and to the right.
  let out = 4.5 * 0.5.sqrt()
  assert_true(near(anchor, 120.0 + out, 155.0 + out))
  // Corners in either order are the same rectangle.
  let region = a_window(30.0, -8.0, -10.0, 4.0).checked()
  assert_true(region == a_window(-10.0, -8.0, 30.0, 4.0))
  let frame = ViewFrame::new(
    parent.basis,
    Scale::parse("5:1"),
    region.centre(),
    vec2(50.0, 60.0),
  )
  guard region.mapped(frame.map) is Rectangle(min~, max~) else { fail("") }
  assert_true(near(min, -50.0, 30.0) && near(max, 150.0, 90.0))
  assert_true(fails(() => a_window(1.0, 0.0, 1.0, 4.0).checked()))
  assert_true(fails(() => a_disc(0.0, 0.0, 0.0).checked()))
  // Too small to see.
  assert_true(
    detail_mark(parent, a_disc(0.0, 0.0, 1.0e-3), Scale::parse("1:1")) is None,
  )
}
