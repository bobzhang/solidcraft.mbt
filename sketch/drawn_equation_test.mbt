///|
fn wave(height : String, end : String) -> @sketch.Formulas {
  {
    x: None,
    y: "\{height} * sin(x * 12)",
    z: None,
    start: "0",
    end,
    tolerance: 0.01,
    range_unit: false,
    radians_trig: false,
  }
}

///|
test "a curve drawn from formulas keeps them, and its ends when they change" {
  let sk = @sketch.Sketch::new()
  let first = wave("5", "30")
  let c = sk.add_equation_curve(first.fit(Map([])), first)
  let id = sk.curves[c].id
  guard sk.curves[c].kind.ends() is Some((from, to)) else { fail("no ends") }
  let ids = [sk.points[from].id, sk.points[to].id]
  let l = sk.add_line_pts(to, sk.add_point(@values.vec2(30, 20)))
  guard sk.equation_of(id) is Some(kept) else { fail("no formulas") }
  assert_eq(kept.formulas(), first)
  // Fewer turns, and so other points between the same two.
  let other = wave("2", "45")
  sk.replace_equation_curve(c, other.fit(Map([])), other)
  assert_eq(sk.curves[c].id, id)
  guard sk.curves[c].kind.ends() is Some((from, to)) else { fail("no ends") }
  assert_eq([sk.points[from].id, sk.points[to].id], ids)
  assert_true((sk.points[to].pos.x - 45.0).abs() < 1.0e-9)
  assert_true(sk.curves[l].kind.uses(to))
  assert_eq(sk.equation_of(id).map(e => e.formulas()), Some(other))
  assert_eq(sk.equations.length(), 1)
  // No point of the first curve is left behind: its points, the origin and the line's end.
  assert_eq(sk.points.length(), sk.curves[c].kind.point_ids().length() + 2)
}

///|
test "a curve that ends where it starts is closed" {
  let sk = @sketch.Sketch::new()
  let round : @sketch.Formulas = {
    ..wave("1", "360"),
    x: Some("20 * cos(t)"),
    y: "10 * sin(t)",
  }
  let c = sk.add_equation_curve(round.fit(Map([])), round)
  guard sk.curves[c].kind is Spline(pts~, periodic=true, ..) else {
    fail("not closed")
  }
  assert_eq(pts[0], pts[pts.length() - 1])
}
