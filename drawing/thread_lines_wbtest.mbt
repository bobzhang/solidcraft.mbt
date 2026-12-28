// The original's tests of crates/doc/src/drawing/thread_lines_tests.rs, with their numbers.

///|
/// An M8 tapped hole 12 mm deep from (20, 5, 0) down.
fn tapped() -> ViewThread {
  {
    origin: vec3(20.0, 5.0, 0.0),
    axis: vec3(0.0, 0.0, -1.0),
    start: 0.0,
    end: 12.0,
    crest: 3.4,
    root: 4.0,
    internal: true,
  }
}

///|
fn close_to(a : Vec2, b : Vec2) -> Bool {
  a.dist(b) < 1.0e-9
}

///|
test "a tapped hole seen from its end is a circle and three quarters of one" {
  for one in [(NamedView::Top, 5.0), (Bottom, -5.0)] {
    let (view, y) = one
    let lines = tapped().lines(view.basis(), (false, true)).unwrap()
    guard (lines.crest, lines.root, lines.limits)
      is (
        [Arc(center=c, radius=3.4, start=0.0, sweep=a)],
        [Arc(center=d, radius=4.0, start=b, sweep=e)],
        [],
      ) else {
      fail("a circle and an arc")
    }
    assert_eq((c, d), (vec2(20.0, y), vec2(20.0, y)))
    assert_eq((a, b, e), (TAU, PI / 2.0, 3.0 * (PI / 2.0)))
  }
}

///|
test "a tapped hole seen from the side has its sizes" {
  let front = NamedView::Front.basis()
  let lines = tapped().lines(front, (false, true)).unwrap()
  let apart = (pair : Array[Seg2]) => pair[0].start().dist(pair[1].start())
  assert_true((apart(lines.root) - 8.0).abs() < 1.0e-6)
  assert_true((apart(lines.crest) - 6.8).abs() < 1.0e-6)
  for seg in [..lines.root, ..lines.crest] {
    assert_true(seg.start().y.abs() < 1.0e-6)
    assert_true((seg.end().y + 12.0).abs() < 1.0e-6)
  }
  guard lines.limits is [limit] else { fail("one limit line") }
  assert_true((limit.length() - 8.0).abs() < 1.0e-6)
  assert_true(
    close_to((limit.start() + limit.end()).scale(0.5), vec2(20.0, -12.0)),
  )
}

///|
test "a thread at a slant, or that can't be, draws nothing" {
  let top = NamedView::Top.basis()
  let front = NamedView::Front.basis()
  let good = tapped()
  let turned = (x : Double, y : Double) => {
    ..good,
    axis: vec3(x, y, -1.0).normalized().unwrap(),
  }
  let drawn = (thread : ViewThread, basis : Plane) => {
    thread.lines(basis, (true, true)) is Some(_)
  }
  assert_true(drawn(turned(1.0e-10, 0.0), top))
  assert_false(drawn(turned(1.0e-8, 0.0), top))
  assert_true(drawn(turned(0.0, 1.0e-10), front))
  assert_false(drawn(turned(0.0, 1.0e-8), front))
  let nan = @double.not_a_number
  for
    bad in [
      { ..good, start: 12.0, },
      { ..good, crest: 0.0, },
      { ..good, root: -4.0, },
      { ..good, crest: 4.0, root: 3.4, },
      { ..good, crest: 4.0, root: 4.0, },
      { ..good, internal: false, },
      { ..good, end: nan, },
      { ..good, root: @double.infinity, },
      { ..good, origin: vec3(nan, 0.0, 0.0), },
      { ..good, start: -1.0000001e12, },
    ] {
    assert_false(drawn(bad, front))
  }
}

///|
fn at_one(view : NamedView) -> ViewFrame raise DrawingError {
  ViewFrame::new(
    view.basis(),
    Scale::parse("1:1"),
    vec2(0.0, 0.0),
    vec2(0.0, 0.0),
  )
}

///|
fn upright(x : Double, y0 : Double, y1 : Double, hidden : Bool) -> ViewPiece {
  { hidden, path: [Line(a=vec2(x, y0), b=vec2(x, y1))], accuracy: Analytic, }
}

///|
test "a root line is seen where its crest line is" {
  let chords : ViewPiece = {
    hidden: false,
    path: Array::makei(6, k => {
      let y = -k.to_double()
      Seg2::Line(a=vec2(16.6, y), b=vec2(16.6, y - 1.0))
    }),
    accuracy: Analytic,
  }
  let drawn = [
    chords,
    upright(16.6, -6.0, -16.0, true),
    upright(23.4, 0.0, -16.0, true),
    // No crest.
    upright(10.0, 0.0, -16.0, false),
  ]
  let got = tapped().on_paper(at_one(Front), drawn, 0.02)
  let round = (x : Double) => (x * 1.0e6).round() / 1.0e6 + 0.0
  let told = got.map(p => {
    let (a, b) = (p.2.start(), p.2.end())
    (p.0, p.1, round(a.x), round(a.y), round(b.x), round(b.y))
  })
  told.sort()
  assert_eq(told, [
    (false, false, 16.0, 0.0, 16.0, -6.0),
    (false, true, 16.0, -6.0, 16.0, -12.0),
    (false, true, 24.0, 0.0, 24.0, -12.0),
    // Both crests are hidden where the thread ends.
    (true, true, told[3].2, -12.0, told[3].4, -12.0),
  ])
  assert_eq((told[3].2 - told[3].4).abs(), 8.0)
}

///|
test "from its end the root's arc is seen as its circle is" {
  let center = vec2(20.0, 5.0)
  let half = (hidden : Bool, start : Double, sweep : Double) => ViewPiece::{
    hidden,
    path: [Arc(center~, radius=3.4, start~, sweep~)],
    accuracy: Analytic,
  }
  let drawn = [half(false, 0.0, PI), half(true, TAU, -PI)]
  let got = tapped().on_paper(at_one(Top), drawn, 0.02)
  guard got
    is [
      (false, false, Arc(start=s0, sweep=w0, radius=4.0, ..)),
      (false, true, Arc(start=s1, sweep=w1, ..)),
    ] else {
    fail("two arcs")
  }
  for pair in [(s0, PI / 2.0), (w0, PI / 2.0), (s1, PI), (w1, PI)] {
    assert_true((pair.0 - pair.1).abs() < 1.0e-9)
  }
}

///|
/// The strokes of the threads of a block of 60 × 30 × 30 mm with this M8 hole in its middle, from
/// above and from the front: the width, whether dashed, and the ends counted from the block's middle.
fn thread_strokes_of(hole : String) -> Array[Array[String]] raise {
  let model = hole_model([
    a_box(1, "0,0,0", (60.0, 30.0, 30.0), "new_body"),
    a_hole("30,15,30", "6.8", ",\"thread\":\"M8\"\{hole}"),
  ])
  let bodies = Bodies::of(model)
  let n = (x : Double) => ((x * 1.0e4).round() / 1.0e4 + 0.0).to_string()
  [NamedView::Top, Front].map(view => {
    let frame = ViewFrame::new(
      view.basis(),
      Scale::parse("1:1"),
      vec2(0.0, 0.0),
      vec2(0.0, 0.0),
    )
    let lines = view_lines(
      bodies.bodies,
      frame,
      hidden=true,
      tangent_edges=false,
    )
    lines
    .strokes(Mm0_5)
    .filter_map(one => {
      guard one is (Stroke(path=[seg], width~, pattern~, ..), None) else {
        return None
      }
      let (a, b) = (seg.start(), seg.end())
      let dashed = if pattern is Some(_) { " dashed" } else { "" }
      Some("\{n(width)}\{dashed} \{n(a.x)},\{n(a.y)} \{n(b.x)},\{n(b.y)}")
    })
  })
}

///|
test "a view shows the threads noted on its bodies" {
  assert_eq(thread_strokes_of(",\"depth\":\"20\",\"thread_depth\":\"12\""), [
    ["0.25 30,19 34,15"],
    [
      "0.25 dashed 34,18 34,30", "0.25 dashed 26,18 26,30", "0.25 dashed 34,18 26,18",
    ],
  ])
  // Along a hole that goes through there is no limit line.
  assert_eq(thread_strokes_of(""), [
    ["0.25 30,19 34,15"],
    ["0.25 dashed 34,0 34,30", "0.25 dashed 26,0 26,30"],
  ])
}

///|
test "each placement of a tapped part shows its thread" {
  let in_part = (step : String) => {
    step.replace(old="{\"id\":", new="{\"component\":20,\"id\":")
  }
  let steps = [
    in_part(a_box(1, "0,0,0", (40.0, 40.0, 10.0), "new_body")),
    in_part(a_hole("20,20,10", "6.8", ",\"thread\":\"M8\",\"depth\":\"8\"")),
  ]
  // The second is moved and turned by a quarter, the third laid on its side.
  let text =
    $|{"format":"solidcraft/99","name":"t","units":"mm","next_id":90,"params":[],"features":[\{steps.join(",")}],
    #|"components":[{"id":20,"name":"Plate","parent":0}],"occurrences":[
    #|{"id":21,"component":20,"parent":0,"name":"Plate:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]]},
    #|{"id":22,"component":20,"parent":0,"name":"Plate:2","transform":[[0,1,0,0],[-1,0,0,0],[0,0,1,0],[160,0,0,1]]},
    #|{"id":23,"component":20,"parent":0,"name":"Plate:3","transform":[[1,0,0,0],[0,0,1,0],[0,-1,0,0],[300,0,0,1]]}]}
  let (_, bodies) = bodies_of(text)
  assert_eq(bodies.bodies.length(), 3)
  let frame = ViewFrame::new(
    NamedView::Top.basis(),
    Scale::parse("1:1"),
    vec2(0.0, 0.0),
    vec2(0.0, 0.0),
  )
  let lines = view_lines(bodies.bodies, frame, hidden=true, tangent_edges=false)
  let arcs = lines.threads.filter_map(piece => {
    match piece.seg {
      Arc(center~, radius~, ..) =>
        Some((piece.body, center, radius, piece.hidden))
      _ => None
    }
  })
  assert_eq(arcs.length(), 2)
  assert_true(arcs.all(a => (a.2 - 4.0).abs() < 1.0e-9 && !a.3))
  assert_true(close_to(arcs[0].1, vec2(20.0, 20.0)))
  assert_true(close_to(arcs[1].1, vec2(140.0, 20.0)))
  // From the side: two root lines; along the whole wall there is no limit line.
  assert_eq(lines.threads.filter(p => p.body == 2).map(p => p.limit), [
    false, false,
  ])
}
