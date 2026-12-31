// Ported from the drag tests of `crates/engine/src/cmd/sketch_ux_tests.rs`.

///|
test "a line slides, and its end leaves the other end" {
  let sk = @sketch.Sketch::new()
  let l = chain(sk, [v(10, 10), v(40, 20)])[0]
  let (a, b) = ends(sk, l)
  assert_eq(pull(sk, Curve(l), v(25, 15), v(30, 25)), 1.0)
  assert_true(at(sk, a).dist(v(15, 20)) < 1.0e-9)
  assert_true(at(sk, b).dist(v(45, 30)) < 1.0e-9)
  assert_eq(pull(sk, Point(b), v(45, 30), v(50, 0)), 1.0)
  assert_true(at(sk, b).dist(v(50, 0)) < 1.0e-9)
  assert_true(at(sk, a).dist(v(15, 20)) < 1.0e-9)
}

///|
test "a side of a rectangle moves alone" {
  let sk = @sketch.Sketch::new()
  let sides = chain(
    sk,
    [v(10, 10), v(40, 10), v(40, 30), v(10, 30)],
    closed=true,
  )
  for i, l in sides {
    sk.add_constraint(if i % 2 == 0 { Horizontal(l~) } else { Vertical(l~) })
    |> ignore
  }
  let (c, d) = ends(sk, sides[3])
  let left = (at(sk, c), at(sk, d))
  pull(sk, Curve(sides[1]), v(40, 20), v(50, 20)) |> ignore
  assert_true(
    at(sk, c).dist(left.0) < 1.0e-9 && at(sk, d).dist(left.1) < 1.0e-9,
  )
  let (a, b) = ends(sk, sides[1])
  assert_true((at(sk, a).x - 50.0).abs() < 1.0e-6)
  assert_true((at(sk, b).x - 50.0).abs() < 1.0e-6)
}

///|
test "circles and arcs change their radius, their centres move them" {
  let sk = @sketch.Sketch::new()
  let c = sk.add_circle(v(0, 0), 5)
  guard sk.curves[c].kind is Circle(c=centre, ..) else { fail("a circle") }
  pull(sk, Curve(c), v(5, 0), v(0, 8)) |> ignore
  assert_true((sk.radius(c).unwrap() - 8.0).abs() < 1.0e-9)
  assert_true(at(sk, centre).len() < 1.0e-9)
  pull(sk, Point(centre), v(0, 0), v(20, 5)) |> ignore
  assert_true(at(sk, centre).dist(v(20, 5)) < 1.0e-9)
  assert_true((sk.radius(c).unwrap() - 8.0).abs() < 1.0e-9)
  let a = sk.add_arc(v(50, 0), v(60, 0), v(50, 10))
  guard sk.curves[a].kind is Arc(c=o, a=start, ..) else { fail("an arc") }
  let r = 200.0.sqrt()
  pull(sk, Curve(a), v(57.07, 7.07), v(50.0 + r, r)) |> ignore
  assert_true(at(sk, o).dist(v(50, 0)) < 1.0e-9)
  assert_true((sk.radius(a).unwrap() - 20.0).abs() < 1.0e-9)
  assert_true(at(sk, start).dist(v(70, 0)) < 1.0e-9)
}

///|
test "a conic takes its fullness from the pointer" {
  let sk = @sketch.Sketch::new()
  let a = sk.add_point(v(0, 0))
  let b = sk.add_point(v(40, 0))
  let apex = sk.add_point(v(20, 20))
  let c = sk.add_curve(Conic(a~, b~, apex~, rho=0.5))
  let rho = () => {
    guard sk.curves[c].kind is Conic(rho~, ..) else { return 0.0 }
    rho
  }
  pull(sk, Curve(c), v(20, 10), v(20, 14)) |> ignore
  assert_true((rho() - 0.7).abs() < 1.0e-6)
  assert_true(at(sk, a).len() < 1.0e-9 && at(sk, apex).dist(v(20, 20)) < 1.0e-9)
  pull(sk, Point(apex), v(20, 20), v(10, 30)) |> ignore
  assert_true(at(sk, apex).dist(v(10, 30)) < 1.0e-9)
  assert_true((rho() - 0.7).abs() < 1.0e-6)
}

///|
test "what is held resists" {
  let sk = @sketch.Sketch::new()
  let l = chain(sk, [v(10, 10), v(40, 10)])[0]
  let (a, b) = ends(sk, l)
  fix(sk, [a, b])
  let before = spots(sk)
  pull(sk, Curve(l), v(25, 10), v(25, 30)) |> ignore
  assert_true(spots(sk) == before)
  let sk = @sketch.Sketch::new()
  let l = chain(sk, [v(10, 10), v(40, 10)])[0]
  let (a, b) = ends(sk, l)
  sk.add_constraint(Horizontal(l~)) |> ignore
  sk.add_constraint(Length(l~, value=30)) |> ignore
  pull(sk, Point(b), v(40, 10), v(45, 20)) |> ignore
  assert_true((at(sk, a).y - at(sk, b).y).abs() < 1.0e-6)
  assert_true((at(sk, a).dist(at(sk, b)) - 30.0).abs() < 1.0e-6)
}

///|
/// The hand of an arm dragged in one call, from and to random places that keep clear of the
/// arm stretched or folded. The drags after which the elbow is on its other side, and those
/// that stopped short. `equal`: the links are as long as two fixed lines, without dimensions.
fn arm_drags(count : Int32, equal : Bool) -> (Int32, Int32) raise {
  let (lo, hi) = (13.0, 47.0)
  let o = v(200, 100)
  let sk = @sketch.Sketch::new()
  let lines = chain(sk, [o, o + v(30, 0), o + v(30, 20)])
  let (p1, p2) = ends(sk, lines[0])
  let p3 = ends(sk, lines[1]).1
  fix(sk, [p1])
  if equal {
    let r1 = chain(sk, [o + v(0, -100), o + v(30, -100)])[0]
    let r2 = chain(sk, [o + v(0, -120), o + v(20, -120)])[0]
    let (a, b) = ends(sk, r1)
    let (c, d) = ends(sk, r2)
    fix(sk, [a, b, c, d])
    sk.add_constraint(Equal(a=r1, b=lines[0])) |> ignore
    sk.add_constraint(Equal(a=r2, b=lines[1])) |> ignore
  } else {
    sk.add_constraint(Length(l=lines[0], value=30)) |> ignore
    sk.add_constraint(Length(l=lines[1], value=20)) |> ignore
  }
  let rnd = Lcg::{ seed: 11UL, }
  let mut kept = 0
  let mut flips = 0
  let mut short = 0
  while kept < count {
    let th1 = rnd.next() * TAU
    let bend = 0.4 + rnd.next() * 2.2
    let bend = if rnd.next() < 0.5 { bend } else { -bend }
    let v2 = o + polar(th1, 30)
    let v3 = v2 + polar(th1 + bend, 20)
    let tr = lo + rnd.next() * (hi - lo)
    let to = o + polar(rnd.next() * TAU, tr)
    let mut clear = true
    for i in 0..<=100 {
      let d = (v3 + (to - v3).scale(i.to_double() / 100.0)).dist(o)
      clear = clear && d >= lo && d <= hi
    }
    if !clear {
      continue
    }
    kept += 1
    sk.points[p2].pos = v2
    sk.points[p3].pos = v3
    let before = side(sk, p1, p3, p2)
    pull(sk, Point(p3), v3, to) |> ignore
    if side(sk, p1, p3, p2) != before {
      flips += 1
    }
    if at(sk, p3).dist(to) > 1.0e-6 {
      short += 1
    }
  }
  (flips, short)
}

///|
test "an arm keeps the side of its elbow" {
  assert_true(arm_drags(300, false) == (0, 0))
  assert_true(arm_drags(300, true) == (0, 0))
}

///|
/// A thin triangle of 3.9, 2 and 2 that hangs on the point `on`, its first side toward `along`
/// and its third corner on one side of that.
fn triangle(
  sk : @sketch.Sketch,
  on : Int32,
  along : @values.Vec2,
  across : @values.Vec2,
) -> (Int32, Int32) raise {
  let h = at(sk, on)
  let q = sk.add_point(h + along.scale(3.9))
  let r = sk.add_point(
    h + along.scale(1.95) + across.scale((4.0 - 1.95 * 1.95).sqrt()),
  )
  for side in [(on, q, 3.9), (q, r, 2.0), (r, on, 2.0)] {
    let l = sk.add_line_pts(side.0, side.1)
    sk.add_constraint(Length(l~, value=side.2)) |> ignore
  }
  (q, r)
}

///|
test "a triangle hanging on the hand never turns over" {
  let (lo, hi) = (13.0, 47.0)
  let o = v(200, 100)
  let sk = @sketch.Sketch::new()
  let (p1, p2, p3) = arm(sk, o, o + v(30, 0), o + v(30, 20))
  let (q, r) = triangle(sk, p3, v(1, 0), v(0, 1))
  let rnd = Lcg::{ seed: 23UL, }
  let mut kept = 0
  while kept < 60 {
    let th1 = rnd.next() * TAU
    let bend = 0.4 + rnd.next() * 2.2
    let bend = if rnd.next() < 0.5 { bend } else { -bend }
    let v2 = o + polar(th1, 30)
    let v3 = v2 + polar(th1 + bend, 20)
    let tr = lo + rnd.next() * (hi - lo)
    let to = o + polar(rnd.next() * TAU, tr)
    let mut clear = true
    for i in 0..<=100 {
      let d = (v3 + (to - v3).scale(i.to_double() / 100.0)).dist(o)
      clear = clear && d >= lo && d <= hi
    }
    if !clear {
      continue
    }
    kept += 1
    let u = polar(rnd.next() * TAU, 1)
    let n = if rnd.next() < 0.5 { u.perp() } else { -u.perp() }
    sk.points[p1].pos = o
    sk.points[p2].pos = v2
    sk.points[p3].pos = v3
    sk.points[q].pos = v3 + u.scale(3.9)
    sk.points[r].pos = v3 + u.scale(1.95) + n.scale((4.0 - 1.95 * 1.95).sqrt())
    let before = side(sk, p3, q, r)
    pull(sk, Point(p3), v3, to) |> ignore
    assert_true(at(sk, p3).dist(to) < 1.0e-6)
    assert_true(side(sk, p3, q, r) == before)
  }
}

///|
test "an elbow held at both ends of its arm stays on its side" {
  let o = v(200, 100)
  for i in 0..<50 {
    let sk = @sketch.Sketch::new()
    let lines = chain(sk, [o, o + v(30, 10), o + v(40, 0)])
    let (a, e) = ends(sk, lines[0])
    let b = ends(sk, lines[1]).1
    fix(sk, [a, b])
    sk.add_constraint(Length(l=lines[0], value=30)) |> ignore
    sk.add_constraint(Length(l=lines[1], value=20)) |> ignore
    sk.solve() |> ignore
    let before = side(sk, a, b, e)
    let to = o +
      v(
        -10.0 + 60.0 * i.to_double() / 50.0,
        -2.0 - 20.0 * (i * 7 % 50).to_double() / 50.0,
      )
    pull(sk, Point(e), at(sk, e), to) |> ignore
    assert_true(side(sk, a, b, e) == before)
    @drags.move_points(sk, [(Index(e), to)]) |> ignore
    assert_true(side(sk, a, b, e) == before)
  }
}

///|
test "past its reach an arm goes as far as it can" {
  let o = v(200, 100)
  let c = (900.0 + 49.0 * 49.0 - 400.0) / (2.0 * 30.0 * 49.0)
  let sk = @sketch.Sketch::new()
  let (_, _, hand) = arm(
    sk,
    o,
    o + v(30.0 * c, 30.0 * (1.0 - c * c).sqrt()),
    o + v(49, 0),
  )
  let reached = pull(sk, Point(hand), o + v(49, 0), o + v(50.5, 0))
  assert_true(
    reached >= 1.0 / 1.5 - 1.0 / 16.0 && reached <= 1.0 / 1.5 + 1.0e-9,
  )
}

///|
test "a way through what can't be reached ends at the pointer" {
  let o = v(200, 100)
  let sk = @sketch.Sketch::new()
  let (_, _, hand) = arm(sk, o, o + v(30, 0), o + v(30, 20))
  let to = o + v(-30, -20)
  assert_eq(pull(sk, Point(hand), o + v(30, 20), to), 1.0)
  assert_true(at(sk, hand).dist(to) < 1.0e-6)
  // A thin triangle on the hand keeps its side on such a way.
  let sk = @sketch.Sketch::new()
  let start = o + v(39.654744430607906, 21.245840103473398)
  let to = o + v(-28.82686238241851, -31.24580379872583)
  let (_, _, hand) = arm(
    sk,
    o,
    o + v(19.702247520273062, 22.62347105662377),
    start,
  )
  let (q, r) = triangle(sk, hand, v(1, 0), v(0, 1))
  let before = side(sk, hand, q, r)
  assert_eq(pull(sk, Point(hand), start, to), 1.0)
  assert_true(at(sk, hand).dist(to) < 1.0e-6)
  assert_true(side(sk, hand, q, r) == before)
}

///|
fn sweep_of(sk : @sketch.Sketch, arc : Int32) -> Double {
  guard sk.curves[arc].kind is Arc(c~, a~, b~) else { return -1.0 }
  let r = ((at(sk, b) - at(sk, c)).angle() - (at(sk, a) - at(sk, c)).angle()) %
    TAU
  (if r < 0.0 { r + TAU } else { r }) * 360.0 / TAU
}

///|
fn on_arc(degrees : Double) -> @values.Vec2 {
  v(50, 50) + polar(degrees * TAU / 360.0, 10)
}

///|
/// A free arc of radius 10 about the fixed centre (50, 50), from 0: the arc and its end.
fn free_arc(degrees : Double) -> (@sketch.Sketch, Int32, Int32) raise {
  let sk = @sketch.Sketch::new()
  let arc = sk.add_arc(v(50, 50), v(60, 50), on_arc(degrees))
  guard sk.curves[arc].kind is Arc(c~, b~, ..) else { fail("an arc") }
  fix(sk, [c])
  (sk, arc, b)
}

///|
test "an arc's end never goes through its start" {
  let (sk, arc, end) = free_arc(90)
  pull(sk, Point(end), on_arc(90), on_arc(-60)) |> ignore
  let s = sweep_of(sk, arc)
  assert_true(s > 0.0 && s < 30.0)
  let (sk, arc, end) = free_arc(330)
  pull(sk, Point(end), on_arc(330), on_arc(390)) |> ignore
  let s = sweep_of(sk, arc)
  assert_true(s > 330.0 && s < 360.0)
  let (sk, arc, end) = free_arc(90)
  let mut last = 90.0
  let mut was = 90.0
  for d in [60.0, 30.0, 0.0, -30.0, -60.0] {
    pull(sk, Point(end), on_arc(last), on_arc(d)) |> ignore
    last = d
    let s = sweep_of(sk, arc)
    assert_true(s <= was + 1.0e-9 && s > 0.0)
    was = s
  }
  let (sk, arc, end) = free_arc(90)
  last = 90.0
  was = 90.0
  for i in 4..<=15 {
    let d = 30.0 * i.to_double()
    pull(sk, Point(end), on_arc(last), on_arc(d)) |> ignore
    last = d
    let s = sweep_of(sk, arc)
    assert_true(s >= was - 1.0e-9 && s < 360.0)
    was = s
  }
  assert_true(was > 330.0)
}

///|
test "an arc of nearly nothing or a full turn can still be dragged" {
  for entry in [(359.99999, -5.0e-7), (1.0e-7 * 360.0 / TAU, 5.0e-7)] {
    let (degrees, nudge) = entry
    let (sk, arc, end) = free_arc(degrees)
    let from = at(sk, end)
    let to = v(50, 50) + polar((from - v(50, 50)).angle() + nudge, 10)
    pull(sk, Point(end), from, to) |> ignore
    assert_true(at(sk, end).dist(to) < 1.0e-9)
    assert_true((sweep_of(sk, arc) - degrees).abs() < 1.0)
  }
}

///|
test "places that are no places are refused and change nothing" {
  let sk = @sketch.Sketch::new()
  let l = chain(sk, [v(10, 10), v(40, 20)])[0]
  let (_, b) = ends(sk, l)
  let before = spots(sk)
  let refused = (f : () -> Unit raise @drags.Refused) => {
    try f() catch {
      _ => true
    } noraise {
      _ => false
    }
  }
  for bad in [@double.not_a_number, @double.infinity, 1.0e300, -1.0e300] {
    for grab in ([Curve(l), Point(b)] : Array[@drags.Grab]) {
      assert_true(
        refused(() => @drags.drag(sk, grab, v(10, 10), v(bad, 0)) |> ignore),
      )
      assert_true(
        refused(() => @drags.drag(sk, grab, v(bad, 0), v(10, 10)) |> ignore),
      )
    }
    assert_true(
      refused(() => @drags.move_points(sk, [(Index(b), v(bad, 0))]) |> ignore),
    )
  }
  for grab in ([Curve(-1), Curve(9), Point(-1), Point(99)] : Array[@drags.Grab]) {
    assert_true(
      refused(() => @drags.drag(sk, grab, v(0, 0), v(1, 1)) |> ignore),
    )
  }
  assert_true(spots(sk) == before)
  pull(sk, Curve(l), v(20, 10), v(20, 10)) |> ignore
  pull(sk, Point(b), v(40, 20), v(40, 20)) |> ignore
  assert_true(spots(sk) == before)
  // As far as a place may be.
  sk.add_constraint(Length(l~, value=30)) |> ignore
  @drags.drag(sk, Point(b), v(40, 20), v(9.0e8, -9.0e8)) |> ignore
  assert_true(sk.points.all(p => p.pos.is_finite()))
}

///|
test "the end of a line that touches a circle leaves its other end still" {
  let sk = @sketch.Sketch::new()
  let c = sk.add_circle(v(0, 0), 10, c=0)
  let l = chain(sk, [v(-20, 10), v(20, 10)])[0]
  let (a, b) = ends(sk, l)
  sk.add_constraint(Tangent(a=l, b=c)) |> ignore
  pull(sk, Point(b), v(20, 10), v(5, 12)) |> ignore
  assert_true(at(sk, a).dist(v(-20, 10)) < 1.0e-7)
  assert_true(at(sk, b).dist(v(5, 12)) < 1.0e-6)
}

///|
test "a selection goes as one" {
  let sk = @sketch.Sketch::new()
  let l = chain(sk, [v(10, 10), v(40, 20)])[0]
  let m = chain(sk, [v(0, 50), v(30, 50)])[0]
  let c = sk.add_circle(v(60, 60), 5)
  let before = spots(sk)
  let (d, _) = @drags.drag(sk, Curve(l), v(25, 15), v(30, 5), others=[
    Curve(m),
    Curve(c),
  ])
  assert_true(d.at(sk, v(25, 15), v(30, 5)).dist(v(30, 5)) < 1.0e-9)
  for i in 1..<before.length() {
    assert_true(at(sk, i).dist(before[i] + v(5, -10)) < 1.0e-9)
  }
  assert_true((sk.radius(c).unwrap() - 5.0).abs() < 1.0e-9)
}

///|
test "several points go each to its own place" {
  let sk = @sketch.Sketch::new()
  let lines = chain(sk, [v(0, 0), v(10, 0), v(20, 0), v(30, 0)])
  let p = ends(sk, lines[0]).1
  let q = ends(sk, lines[1]).1
  let r = ends(sk, lines[2]).1
  let (moved, report) = @drags.move_points(sk, [
    (Index(p), v(10, 5)),
    (Near(v(20.05, 0)), v(20, -5)),
  ])
  assert_true(report is Some(s) && s.ok())
  assert_true(moved.length() == 2 && moved.all(m => m.reached))
  assert_true(moved[1].to == v(20, -5))
  assert_true(at(sk, p).dist(v(10, 5)) < 1.0e-9)
  assert_true(at(sk, q).dist(v(20, -5)) < 1.0e-9)
  assert_true(at(sk, r).dist(v(30, 0)) < 1.0e-9)
  let before = spots(sk)
  let said = (moves, tolerance) => {
    try @drags.move_points(sk, moves, tolerance~) |> ignore catch {
      @drags.Refused(why) => why
    } noraise {
      _ => "moved"
    }
  }
  inspect(
    said([(Near(v(100, 100)), v(0, 0))], 0.1),
    content="moves[0]: no sketch point within 0.1 mm of `near` [100, 100]",
  )
  inspect(said([], 0.1), content="`moves` must be a list of {point | near, to}")
  inspect(
    said([(Index(p), v(1, 1))], -1),
    content="`tolerance` must be a positive length (mm)",
  )
  assert_true(spots(sk) == before)
  // A fixed point says that it stayed.
  fix(sk, [r])
  let (moved, _) = @drags.move_points(sk, [(Index(r), v(40, 0))])
  assert_true(!moved[0].reached && moved[0].at == v(30, 0))
  // Two points at one place can't be told apart.
  sk.add_point(v(30, 0)) |> ignore
  inspect(
    said([(Near(v(30, 0)), v(12, 0))], 0.1),
    content="moves[0]: two sketch points are as close to `near` [30, 0]; name the point",
  )
}

///|
test "a frame has a bounded amount of work, and goes on in the next" {
  let o = v(200, 100)
  let sk = @sketch.Sketch::new()
  let (_, _, hand) = arm(sk, o, o + v(30, 0), o + v(30, 20))
  let report = sk.solve()
  let (d, solved) = @drags.drag(
    sk,
    Point(hand),
    o + v(30, 20),
    o + v(10, 30),
    live=true,
    report~,
  )
  assert_true(solved is None)
  assert_eq(d.reached, 1.0)
  assert_true(at(sk, hand).dist(o + v(10, 30)) < 1.0e-6)
}
