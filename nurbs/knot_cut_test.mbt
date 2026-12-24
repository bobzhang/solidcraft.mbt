///|
/// The curve at `t`, by the basis recurrence on the span that holds `t`.
fn curve_at(
  degree : Int32,
  knots : Array[Double],
  points : Array[Double],
  t : Double,
) -> Double {
  guard! @nurbs.find_span(knots, degree, points.length(), t) is Some(span)
  let d = Array::makei(degree + 1, j => points[span - degree + j])
  for r in 1..<(degree + 1) {
    for j = degree; j >= r; j = j - 1 {
      let lo = knots[span - degree + j]
      let hi = knots[span + 1 + j - r]
      let a = (t - lo) / (hi - lo)
      d[j] = (1.0 - a) * d[j - 1] + a * d[j]
    }
  }
  d[degree]
}

///|
test "a run past degree plus one goes and the curve stays" {
  let cases = [
    // At the start, inside and at the end.
    (1, [0.0, 0.0, 0.0, 1.0, 2.0, 2.0]),
    (1, [0.0, 0.0, 1.0, 1.0, 1.0, 2.0, 2.0]),
    (1, [0.0, 0.0, 1.0, 2.0, 2.0, 2.0]),
    (3, [0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0]),
    (3, [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0, 1.0, 2.0, 2.0, 2.0, 2.0]),
  ]
  for case in cases {
    let (degree, knots) = case
    let points = Array::makei(knots.length() - degree - 1, i => {
      (i * i).to_double() - 3.0 * i.to_double()
    })
    let k = knots.copy()
    let p = points.copy()
    assert_true(@nurbs.drop_unsupported_knots(degree, k, p))
    assert_eq(k.length(), p.length() + degree + 1)
    for i in 0..<p.length() {
      assert_true(k[i] < k[i + degree + 1])
    }
    for s in 0..<65 {
      let t = s.to_double() / 32.0
      let was = curve_at(degree, knots, points, t)
      let now = curve_at(degree, k, p, t)
      assert_true((was - now).abs() <= 1.0e-12, msg="\{t}: \{was} \{now}")
    }
  }
}

///|
test "a vector within degree plus one is untouched" {
  let knots = [0.0, 0.0, 1.0, 1.0, 2.0, 2.0]
  let points = [1, 2, 3, 4]
  assert_true(!@nurbs.drop_unsupported_knots(1, knots, points))
  assert_eq((knots.length(), points.length()), (6, 4))
}

///|
/// Not the original's (it has no test of the cut here): the piece of a rational
/// quadratic is the curve on its stretch, by either pair of factors, and what a
/// cut refuses it refuses with the original's words.
test "a cut is the curve's piece" {
  let knots = [0.0, 0.0, 0.0, 0.4, 1.0, 1.0, 1.0]
  let h = (x, y, w) => @geom.HPoint::weighted(@values.vec3(x, y, x * y), w)
  let ctrl = [
    h(0.0, 0.0, 1.0),
    h(1.0, 3.0, 2.0),
    h(4.0, 1.0, 0.5),
    h(5.0, 5.0, 1.0),
  ]
  let flat = (k : Array[Double], c : Array[@geom.HPoint], t) => {
    let of = (f : (@geom.HPoint) -> Double) => curve_at(2, k, c.map(f), t)
    let w = of(q => q.w)
    @values.vec3(of(q => q.x) / w, of(q => q.y) / w, of(q => q.z) / w)
  }
  for cut in [@nurbs.segment_data, @nurbs.segment_guide_data] {
    let (k, c) = cut(2, knots, ctrl, 0.1, 0.9)
    assert_eq(k, [0.1, 0.1, 0.1, 0.4, 0.9, 0.9, 0.9])
    for i in 0..<17 {
      let t = 0.1 + 0.8 * i.to_double() / 16.0
      let d = flat(knots, ctrl, t) - flat(k, c, t)
      assert_true(d.x.abs() + d.y.abs() + d.z.abs() < 1.0e-12)
    }
  }
  let said = (p, k : Array[Double], a, b) => {
    try {
      @nurbs.segment_data(p, k, ctrl, a, b) |> ignore
      ""
    } catch {
      e => e.to_string()
    }
  }
  assert_eq(
    said(2, knots, -1.0e-10, 2.5e22),
    "[-0.0000000001, 25000000000000000000000] is not a piece of the domain [0, 1]",
  )
  assert_eq(
    said(2, knots, 0.0 / 0.0, 1.0 / 0.0),
    "[NaN, inf] is not a piece of the domain [0, 1]",
  )
  assert_eq(
    said(-3, knots, 0.0, 1.0),
    "knot and control point counts do not match the degree",
  )
  assert_eq(
    said(2, [0.0, 0.0, 0.0, 2.0, 1.0, 1.0, 1.0], 0.5, 1.0),
    "knots must be finite and not decrease",
  )
  let outside = try {
    @nurbs.insert_guide_knot(2, knots, ctrl, 1.23e-7 + 1.0) |> ignore
    None
  } catch {
    e => Some(e)
  }
  guard! outside is Some(e)
  assert_eq(e.to_string(), "knot 1.000000123 is outside the domain")
  assert_eq(e.kernel_reason().1, "knot outside the spline domain")
}
