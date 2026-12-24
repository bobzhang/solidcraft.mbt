// The unit tests of `crates/engine/src/cmd/sketch_support.rs`.

///|
fn v(x : Double, y : Double) -> @values.Vec2 {
  @values.vec2(x, y)
}

///|
fn level(y : Double) -> @sketch.Shape {
  Line(a=v(0.0, y), b=v(1.0, y))
}

///|
test "exact_extend_negative_arc_target" {
  let target = @values.Seg2::Arc(
    center=v(0.0, 0.0),
    radius=1.0,
    start=PI,
    sweep=-PI / 2.0,
  )
  let found = hits(Line(a=v(-2.0, 0.5), b=v(-1.5, 0.5)), target, { left: 1000, })
  assert_true(found is [p] && p.dist(v(-(0.75 : Double).sqrt(), 0.5)) < 1.0e-10)
}

///|
test "exact_extend_degree_seven_retains_tangent_and_crossing" {
  // Degree elevation of y = (2t - 1)² keeps its double root at t = 1/2.
  let mut y = [1.0, -1.0, 1.0]
  while y.length() < 8 {
    let n = y.length()
    let from = y
    y = Array::makei(n + 1, i => {
      if i == 0 {
        from[0]
      } else if i == n {
        from[n - 1]
      } else {
        let a = i.to_double() / n.to_double()
        a * from[i - 1] + (1.0 - a) * from[i]
      }
    })
  }
  let target = @values.Seg2::Bezier(
    y.mapi((i, y) => v(10.0 + i.to_double() * 20.0 / 7.0, y)),
  )
  let found = hits(level(0.0), target, { left: 10000, })
  assert_true(found is [p] && p.dist(v(20.0, 0.0)) < 1.0e-7)
  let found = hits(level(0.25), target, { left: 10000, })
  assert_true(
    found is [p, q] &&
    p.dist(v(15.0, 0.25)) < 1.0e-7 &&
    q.dist(v(25.0, 0.25)) < 1.0e-7,
  )
  assert_true(refuses(level(0.25), target))
  let circle = @sketch.Shape::Round(
    c=v(20.0, -1.0),
    r=1.0,
    start=0.0,
    sweep=TAU,
  )
  let found = hits(circle, target, { left: 10000, })
  assert_true(found is [p] && p.dist(v(20.0, 0.0)) < 1.0e-7)
}

///|
/// Whether the search needs work it is not given.
fn refuses(support : @sketch.Shape, target : @values.Seg2) -> Bool {
  ignore(hits(support, target, { left: 0, })) catch {
    _ => return true
  }
  false
}

///|
test "a_piece_clear_of_the_line_spends_no_work" {
  let target = @values.Seg2::Cubic(
    p0=v(0.0, -10.0),
    p1=v(3.0, 30.0),
    p2=v(7.0, -30.0),
    p3=v(10.0, 10.0),
  )
  let at = y => @sketch.Shape::Line(a=v(1000.0, y), b=v(1002.0, y))
  assert_eq(hits(at(100.0), target, { left: 0, }), [])
  assert_true(refuses(at(0.0), target))
  assert_eq(hits(at(0.0), target, { left: 10000, }).length(), 3)
}

///|
test "exact_extend_rational_quarter_hits_analytic_eight_six_point" {
  let target = @values.Seg2::Conic(
    a=v(10.0, 0.0),
    apex=v(10.0, 10.0),
    b=v(0.0, 10.0),
    w=(0.5 : Double).sqrt(),
  )
  let found = hits(level(6.0), target, { left: 10000, })
  assert_true(found is [p] && p.dist(v(8.0, 6.0)) < 1.0e-7)
}
