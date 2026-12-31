// The number of steps that a drag is split into. Ported from
// `crates/engine/src/cmd/sketch_ux_tests.rs`.

///|
fn steps_of(
  sk : @sketch.Sketch,
  grab : Grab,
  from : (Double, Double),
  to : (Double, Double),
) -> Int32 raise {
  let place = (p : (Double, Double)) => @values.vec2(p.0, p.1)
  guard plan(sk, grab, place(from), place(to)) is Some((path, hold)) else {
    fail("no plan")
  }
  step_count(sk, hold, path.length(), STEP_FRACTION)
}

///|
fn a_line(
  sk : @sketch.Sketch,
  a : (Double, Double),
  b : (Double, Double),
) -> (Int32, Int32, Int32) raise {
  let p = sk.add_point(@values.vec2(a.0, a.1))
  let q = sk.add_point(@values.vec2(b.0, b.1))
  (sk.add_line_pts(p, q), p, q)
}

///|
test "a short drag is one step" {
  let sk = @sketch.Sketch::new()
  let (l, a, b) = a_line(sk, (100, 0), (120, 0))
  let (m, c, d) = a_line(sk, (120, 10), (100, 10))
  let sides = [l, sk.add_line_pts(b, c), m, sk.add_line_pts(d, a)]
  for i, l in sides {
    sk.add_constraint(if i % 2 == 0 { Horizontal(l~) } else { Vertical(l~) })
    |> ignore
  }
  sk.add_constraint(Length(l=sides[0], value=20)) |> ignore
  sk.add_constraint(Length(l=sides[1], value=10)) |> ignore
  assert_eq(steps_of(sk, Point(b), (120, 0), (120.5, 0.3)), 1)
  assert_eq(steps_of(sk, Curve(l), (110, 0), (110.5, 0.5)), 1)
  assert_true(steps_of(sk, Point(b), (120.5, 0.3), (140, -20)) > 1)
}

///|
test "what is only beyond a fixed point doesn't shorten the steps" {
  let sk = @sketch.Sketch::new()
  let (l, a, b) = a_line(sk, (100, 100), (120, 100))
  sk.points[a].fixed = true
  sk.add_constraint(Length(l~, value=20)) |> ignore
  assert_eq(steps_of(sk, Point(b), (120, 100), (120, 101)), 1)
  let near = sk.add_point(@values.vec2(100.01, 100))
  let short = sk.add_line_pts(a, near)
  sk.add_constraint(Length(l=short, value=0.01)) |> ignore
  assert_eq(steps_of(sk, Point(b), (120, 100), (120, 101)), 1)
  // A free radius goes with the line that touches it.
  let sk = @sketch.Sketch::new()
  let c = sk.add_circle(@values.vec2(100, 100), 2)
  guard sk.curves[c].kind is Circle(c=centre, ..) else { fail("a circle") }
  sk.points[centre].fixed = true
  let (l, _, b) = a_line(sk, (90, 102), (110, 102))
  sk.add_constraint(Tangent(a=c, b=l)) |> ignore
  assert_eq(steps_of(sk, Point(b), (110, 102), (110, 105)), 6)
}

///|
test "every held size counts but one that the drag carries" {
  let sk = @sketch.Sketch::new()
  let (l, _, _) = a_line(sk, (100, 100), (100.5, 100))
  sk.add_constraint(Length(l~, value=0.5)) |> ignore
  assert_eq(steps_of(sk, Curve(l), (100.25, 100), (105.25, 100)), 1)
  let sk = @sketch.Sketch::new()
  let (_, a, _) = a_line(sk, (100, 100), (100, 110))
  let (_, b, _) = a_line(sk, (100.05, 120), (110, 120))
  sk.add_constraint(DistanceX(p=a, q=b, value=0.05)) |> ignore
  assert_true(steps_of(sk, Point(a), (100, 100), (101, 100)) > 1)
  drag(sk, Point(a), @values.vec2(100, 100), @values.vec2(101, 100)) |> ignore
  let (p, q) = (sk.points[a].pos, sk.points[b].pos)
  assert_true((p.x - 101.0).abs() < 1.0e-9 && (q.x - p.x - 0.05).abs() < 1.0e-6)
}

///|
test "a circle about the dragged end doesn't shorten the steps" {
  let sk = @sketch.Sketch::new()
  let (l, a, b) = a_line(sk, (100, 100), (120, 100))
  sk.points[a].fixed = true
  sk.add_constraint(Length(l~, value=20)) |> ignore
  sk.add_curve(Circle(c=b, r=0.01)) |> ignore
  assert_eq(steps_of(sk, Point(b), (120, 100), (120, 101)), 1)
}
