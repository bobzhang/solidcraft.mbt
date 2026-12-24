///|
test "interpolates its points and their slope" {
  // A helix with a fourth coordinate rising linearly: the cubic passes through
  // every point and follows the curve between them.
  let at = (t : Double) => [@det.cos(t), @det.sin(t), 0.3 * t, 2.0 * t]
  let params = Array::makei(25, k => k.to_double() * 0.25)
  let points = params.map(at)
  let c = CurveN::interpolate(params, points, 3)
  for i, t in params {
    guard! c.eval(t) is Some((q, _))
    for k, a in q {
      assert_true((a - points[i][k]).abs() < 1.0e-9, msg="\{t}")
    }
  }
  guard! c.eval(2.6) is Some((q, d))
  let w = at(2.6)
  for k, a in q {
    assert_true((a - w[k]).abs() < 1.0e-3, msg="coordinate \{k}")
  }
  assert_true((d[3] - 2.0).abs() < 1.0e-6 && (d[2] - 0.3).abs() < 1.0e-3)
  // repeated parameter
  assert_true(
    refused(() => CurveN::interpolate([0.0, 0.0, 1.0, 2.0], points[:4], 3)),
  )
}

///|
/// The plan evaluator (`nurbs_derivs`) against `NurbsSurface::eval` on a weighted
/// patch.
test "cubic nurbs matches the geom surface" {
  let ku = [0.0, 0.0, 0.0, 0.0, 0.4, 1.0, 1.0, 1.0, 1.0]
  let kv = [0.0, 0.0, 0.0, 1.0, 2.0, 2.0, 2.0]
  let nu = 5
  let nv = 4
  let pts = []
  let wts = []
  for j in 0..<nv {
    for i in 0..<nu {
      pts.push(
        @values.vec3(
          i.to_double(),
          j.to_double(),
          ((i * 7 + j * 3) % 5).to_double() * 0.3,
        ),
      )
      wts.push(1.0 + ((i + 2 * j) % 3).to_double() * 0.25)
    }
  }
  let reference = NurbsSurface::new((3, 2), (ku, kv), pts, wts)
  let ctrl = reference.homogeneous()
  let derivs = (u : Double, v : Double) => {
    nurbs_derivs((3, 2), (ku, kv), (nu, nv), ctrl, (u, v)).unwrap()
  }
  for i in 0..<9 {
    for j in 0..<9 {
      let u = i.to_double() / 8.0
      let v = j.to_double() / 4.0
      let want = reference.eval(u, v)
      let (p, du, dv) = derivs(u, v)
      assert_true(p.dist(want) <= 1.0e-12, msg="(\{u}, \{v})")
      // Derivatives against central differences (one-sided at the domain ends).
      let h = 1.0e-6
      let fd = (a : (Double, Double), b : (Double, Double)) => {
        let pa = derivs(a.0, a.1).0
        let pb = derivs(b.0, b.1).0
        (pb - pa).scale(1.0 / (b.0 - a.0 + b.1 - a.1))
      }
      let fu = fd((u.fmax(h) - h, v), ((u + h).fmin(1.0), v))
      let fv = fd((u, v.fmax(h) - h), (u, (v + h).fmin(2.0)))
      assert_true(du.dist(fu) <= 1.0e-4 * (1.0 + length3(du)))
      assert_true(dv.dist(fv) <= 1.0e-4 * (1.0 + length3(dv)))
    }
  }
}

///|
test "hostile curve n and span of bounds return none without panicking" {
  let nan = 0.0 / 0.0
  for
    knots in [[0.0, nan, 1.0, 1.0], [0.0, 0.0, nan, 1.0], [0.0, 1.0, 0.0, 1.0]] {
    let c = CurveN::{
      degree: 1,
      knots,
      ctrl: [[0.0, 0.0, 0.0], [1.0, 1.0, 1.0]],
    }
    assert_true(c.eval(0.5) is None)
  }
  let nan_knots = [0.0, nan, 1.0, 1.0]
  assert_eq(span_read(4, i => nan_knots[i], 1, 2, 0.5), None)
  let slightly_inverted = [0.0, 1.0, 1.0 - EPSILON, 1.0]
  assert_eq(span_read(4, i => slightly_inverted[i], 1, 2, 1.0), None)
  let zeros = (n : Int32) => Array::makei(n, _ => [0.0, 0.0, 0.0])
  for
    case in [
      // A NaN inside, a decrease inside, and both far from the parameter.
      (2, [0.0, 0.0, 0.0, nan, 1.0, 1.0, 1.0], 4, 0.5),
      (2, [0.0, 0.0, 0.0, 0.8, 0.2, 1.0, 1.0, 1.0], 5, 0.5),
      (1, [0.0, 0.0, 0.2, 0.3, 0.4, 0.5, 0.6, nan, 0.8, 0.9, 1.0, 1.0], 10, 0.1),
      (1, [0.0, 0.0, 0.2, 0.3, 0.4, 0.5, 0.7, 0.6, 0.8, 0.9, 1.0, 1.0], 10, 0.1),
    ] {
    let (degree, knots, n, t) = case
    let c = CurveN::{ degree, knots, ctrl: zeros(n), }
    assert_true(c.eval(t) is None)
    assert_true(ArcLength::of(c) is None)
  }
  let valid = CurveN::{
    degree: 2,
    knots: [0.0, 0.0, 0.0, 0.5, 1.0, 1.0, 1.0],
    ctrl: [[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [2.0, 0.0, 0.0], [3.0, 0.0, 0.0]],
  }
  assert_true(valid.eval(0.5) is Some(_))
  assert_true(ArcLength::of(valid) is Some(_))
}

///|
/// Not the original's (it has no test of `param_at` here): the parameters at even
/// lengths along a curve cut it into pieces of that length, and controls of unlike
/// sizes are no curve.
test "a parameter at a length has that length before it" {
  let c = CurveN::{
    degree: 2,
    knots: [0.0, 0.0, 0.0, 0.5, 1.0, 1.0, 1.0],
    ctrl: [[0.0, 0.0, 0.0], [1.0, 4.0, 0.0], [2.0, 0.0, 1.0], [9.0, 0.0, 0.0]],
  }
  guard! ArcLength::of(c) is Some(table)
  assert_eq(table.param_at(c, -1.0), Some(0.0))
  assert_eq(table.param_at(c, 0.0 / 0.0), None)
  // The length from the start to `u`, in 64 steps on each side of the knot (the
  // speed has a corner there).
  let length_to = (u : Double) => {
    let mut length = 0.0
    for range in [(0.0, u.fmin(0.5)), (0.5, u.fmax(0.5))] {
      let (from, to) = range
      for k in 0..<64 {
        let a = from + (to - from) * k.to_double() / 64.0
        let b = from + (to - from) * (k + 1).to_double() / 64.0
        length += c.length_between(a, b).unwrap()
      }
    }
    length
  }
  for i in 0..<11 {
    let s = table.total() * i.to_double() / 10.0
    guard! table.param_at(c, s) is Some(u)
    assert_true((length_to(u) - s).abs() < 1.0e-11, msg="\{i}")
  }
  let ragged = CurveN::{ ..c, ctrl: [[0.0], [1.0, 4.0], [2.0], []], }
  assert_true(ragged.eval(0.5) is None && ArcLength::of(ragged) is None)
}
