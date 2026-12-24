///|
/// A square tube 6 × 8 across and 24 long, closed on a seam along z: its four
/// corners lie on the seam and say only that it is 24 long, but the control point
/// across the square's diagonal at the far end is `√(6² + 8² + 24²) = 26` from the
/// first. Weights move no control point: with the homogeneous points scaled by
/// them, the reach is the same. A surface shrunk to a point reaches 0.
test "a surfaces reach is the farthest control point from its first" {
  let ring = [(1.0, 2.0), (7.0, 2.0), (7.0, 10.0), (1.0, 10.0), (1.0, 2.0)]
  let points = []
  for z in [3.0, 27.0] {
    for q in ring {
      points.push(@values.vec3(q.0, q.1, z))
    }
  }
  let ku = [0.0, 0.0, 1.0, 2.0, 3.0, 4.0, 4.0]
  let kv = [0.0, 0.0, 1.0, 1.0]
  for
    weights in [
      Array::make(10, 1.0),
      [1.0, 2.0, 0.5, 4.0, 1.0, 0.25, 1.0, 2.0, 8.0, 1.0],
    ] {
    let tube = NurbsSurface::new((1, 1), (ku, kv), points, weights)
    assert_true((tube.reach() - 26.0).abs() < 1.0e-12)
  }
  let point = NurbsSurface::new(
    (1, 1),
    (ku, kv),
    Array::make(10, @values.vec3(5.0, 5.0, 5.0)),
    Array::make(10, 1.0),
  )
  assert_eq(point.reach(), 0.0)
}

///|
test "basis partition of unity non negative compact support" {
  let p = 3
  for u in samples() {
    let side = if u >= 1.0 { Left } else { Right }
    let mut sum = 0.0
    for i in 0..<(test_knots.length() - p - 1) {
      let own = test_knots[i:i + p + 2]
      let b = local_basis(own, u, side, 0)[0]
      assert_true(b >= -1.0e-15, msg="N\{i}(\{u}) = \{b}")
      if u < own[0] || u > own[p + 1] {
        assert_eq(b, 0.0)
      }
      sum += b
    }
    assert_true((sum - 1.0).abs() < 1.0e-14, msg="Σ N(\{u}) = \{sum}")
  }
}

///|
test "basis derivatives match finite differences" {
  let p = 3
  let h = 1.0e-6
  let mut worst = 0.0
  for i in 0..<(test_knots.length() - p - 1) {
    let own = test_knots[i:i + p + 2]
    for u in samples() {
      if test_knots.any(k => (k - u).abs() < 2.0 * h) {
        continue
      }
      let d = local_basis(own, u, Right, 2)
      let f = (x : Double) => local_basis(own, x, Right, 0)[0]
      let fd1 = (f(u + h) - f(u - h)) / (2.0 * h)
      let df = (x : Double) => local_basis(own, x, Right, 1)[1]
      let fd2 = (df(u + h) - df(u - h)) / (2.0 * h)
      worst = worst.fmax((d[1] - fd1).abs()).fmax((d[2] - fd2).abs() / 100.0)
    }
  }
  assert_true(worst < 1.0e-5, msg="derivative error \{worst}")
}

///|
/// A cubic with as many knots as a spline may have, its control points at y 1 up to
/// its middle and at y -1 past it, over [0, 1]. A stretch from inside one half to
/// inside the other cannot take the knots its two cuts add to the whole curve's,
/// but it strays by 1 from the axis and is told so; within 1.5 of the axis
/// everywhere, it does not stray by that. The whole curve, clamped already, is cut
/// nowhere.
test "a stretch of a spline at the knot limit is still judged" {
  let n = MAX_KNOTS - 4
  let spans = (n - 3).to_double()
  let knots = Array::make(3, 0.0)
  for i in 0..<(n - 2) {
    knots.push(i.to_double() / spans)
  }
  knots.append(Array::make(3, 1.0))
  assert_eq(knots.length(), MAX_KNOTS)
  let at = (x : Double, y : Double) => @values.vec3(x, y, 0.0)
  let ctrl = Array::makei(n, i => {
    @geom.HPoint::weighted(
      at(
        i.to_double() / (n - 1).to_double(),
        if i < n / 2 {
          1.0
        } else {
          -1.0
        },
      ),
      1.0,
    )
  })
  assert_true(refused(() => segment(3, knots, ctrl, 0.3, 0.7)))
  for range in [(0.3, 0.7), (0.0, 1.0)] {
    let from = at(range.0, 0.0)
    let to = at(range.1, 0.0)
    assert_true(strays(knots, ctrl, range, from, to, 0.5))
    assert_true(!strays(knots, ctrl, range, from, to, 1.5))
  }
}

///|
test "span search finds the last non empty span at or before u" {
  let p = 3
  let knots = [
    0.0, 0.0, 0.0, 0.0, 0.3, 0.3, 0.5, 0.9, 0.9, 0.9, 1.0, 1.0, 1.0, 1.0,
  ]
  let n = knots.length() - p - 1
  for k in 0..<1001 {
    let u = k.to_double() / 1000.0
    // The plain search: the last span [knots[i], knots[i+1]) with knots[i] ≤ u.
    let mut want = -1
    for i in p..<n {
      if knots[i] <= u && knots[i] < knots[i + 1] {
        want = i
      }
    }
    assert_eq(find_span(knots, p, n, u), Some(want))
  }
  assert_eq(find_span(knots, p, n, 1.5), None)
  assert_eq(find_span(knots, p, n, 0.0 / 0.0), None)
}

///|
test "a parameter a rounding past the domain end is the end" {
  // Poppy Humanoid's interval: the last even step, t0 + (t1 − t0)·1, rounds one ulp
  // past t1.
  let t0 = 0.013209624271103393
  let t1 = 1.2985843833752286
  let past = t0 + (t1 - t0) * 1.0
  assert_true(past > t1)
  let knots = [t0, t0, t0, t1, t1, t1]
  assert_eq(find_span(knots, 2, 3, past), find_span(knots, 2, 3, t1))
  assert_eq(find_span(knots, 2, 3, t0 - EPSILON), find_span(knots, 2, 3, t0))
  // A parameter outside the domain by more than rounding is still none.
  assert_eq(find_span(knots, 2, 3, t1 + 1.0e-9), None)
}

///|
test "a domain whose ends cross by rounding has a span and does not panic" {
  // knots[p] one ulp above knots[n]: the domain's ends cross by less than the
  // rounding allowed; the search clamps with max/min and answers.
  let knots = [0.0, 1.0 + EPSILON, 1.0, 2.0]
  assert_eq(find_span(knots, 1, 2, 1.0), Some(1))
}

///|
/// A segment reads only the knots of the spans it cuts (and p past each end): a bad
/// knot there is refused, one far from the cut is not read. So cutting a curve into
/// its spans costs the same per cut however long the curve is.
test "a segment checks the knots it cuts" {
  let p = 3
  let knots = Array::make(p + 1, 0.0)
  for i in 1..<40 {
    knots.push(i.to_double() / 40.0)
  }
  knots.append(Array::make(4, 1.0))
  let ctrl = Array::makei(knots.length() - p - 1, i => {
    @geom.HPoint::weighted(@values.vec3(i.to_double(), 0.0, 0.0), 1.0)
  })
  let a = 0.1 + 0.01
  let b = 0.2 - 0.01
  let far = knots.copy()
  far[30] = 0.71 // out of order, far from [a, b]
  segment(p, far, ctrl, a, b) |> ignore
  let near = knots.copy()
  near[6] = 0.12 // out of order, inside the cut
  assert_true(refused(() => segment(p, near, ctrl, a, b)))
  // Also when the cut needs no insertion (both ends already have multiplicity p).
  assert_true(refused(() => segment(p, near, ctrl, 0.0, 1.0)))
}

///|
fn curve_point(
  p : Int32,
  knots : Array[Double],
  ctrl : Array[@geom.HPoint],
  u : Double,
) -> @values.Vec3 {
  let side = if u >= knots[ctrl.length()] { Left } else { Right }
  let mut acc = @geom.hpoint_zero
  for i, c in ctrl {
    acc = acc + c.scale(local_basis(knots[i:i + p + 2], u, side, 0)[0])
  }
  acc.project().unwrap()
}

///|
test "arbitrary parameter lines retain rational surface positions in both directions" {
  let surface = random_surface(117UL, test_knots, test_knots, (3, 3))
  for
    line in [
      ((0.0, 0.0), (1.0, 1.0)),
      ((0.0, 4.0e-14), (1.0, 1.0 - 4.0e-14)),
      ((0.0, 0.0), (1.0, 1.0 - 4.0e-13)),
      ((0.11, 0.17), (0.93, 0.81)),
      ((0.9, 0.13), (0.07, 0.87)),
      ((0.7, 1.0), (0.7, 0.0)),
      ((1.0, 0.2), (0.0, 0.2)),
    ] {
    for way in [line, (line.1, line.0)] {
      let (a, b) = way
      let (knots, ctrl) = surface.parameter_line(a, b)
      let degree = knots.length() - ctrl.length() - 1
      for i in 0..<101 {
        let t = i.to_double() / 100.0
        let want = surface.eval(a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t)
        assert_true(
          curve_point(degree, knots, ctrl, t).dist(want) < 1.0e-9,
          msg="from (\{a.0}, \{a.1}), \{t}",
        )
      }
    }
  }
  for
    line in [
      ((0.5, 0.5), (0.5, 0.5)),
      ((0.0 / 0.0, 0.0), (1.0, 1.0)),
      ((-0.1, 0.0), (1.0, 1.0)),
    ] {
    assert_true(refused(() => surface.parameter_line(line.0, line.1)))
  }
}

///|
test "parameter line budget accounts for the varying directions" {
  let surface = random_surface(117UL, test_knots, test_knots, (3, 3))
  for line in [((0.0, 0.27), (1.0, 0.27)), ((1.0, 0.27), (0.0, 0.27))] {
    let (a, b) = line
    let remaining = Ref(700L)
    let expected = surface.parameter_line(a, b)
    assert_true(surface.parameter_line_bounded(a, b, remaining) == expected)
    assert_true(remaining.val >= 0L && remaining.val < 700L)
    assert_true(refused(() => surface.parameter_line_bounded(a, b, Ref(1L))))
  }
  assert_true(
    refused(() => {
      surface.parameter_line_bounded((0.0, 0.0), (1.0, 1.0), Ref(700L))
    }),
  )
}

///|
test "parameter line keeps distinct coordinates in a tiny knot domain" {
  let width = 1.0e-15
  let points = [
    @values.vec3_zero,
    @values.vec3_x,
    @values.vec3_y,
    @values.vec3_x + @values.vec3_y,
  ]
  let surface = NurbsSurface::new(
    (1, 1),
    ([0.0, 0.0, width, width], [0.0, 0.0, 1.0, 1.0]),
    points,
    Array::make(4, 1.0),
  )
  let a = (width / 4.0, 0.1)
  let b = (3.0 * width / 4.0, 0.9)
  let (_, ctrl) = surface.parameter_line(a, b)
  let first = ctrl[0].project().unwrap()
  let last = ctrl[ctrl.length() - 1].project().unwrap()
  assert_true(first.dist(@values.vec3(0.25, 0.1, 0.0)) < 1.0e-14)
  assert_true(last.dist(@values.vec3(0.75, 0.9, 0.0)) < 1.0e-14)
  assert_true(
    surface.eval(@numerics.next_up(width), @numerics.next_up(1.0)) == points[3],
  )
}

///|
/// A bilinear strip of these x at y 0 and 1, broken where its middle two meet.
fn broken_strip(xs : Array[Double]) -> NurbsSurface raise {
  let points = []
  for y in [0.0, 1.0] {
    for x in xs {
      points.push(@values.vec3(x, y, 0.0))
    }
  }
  NurbsSurface::new(
    (1, 1),
    ([0.0, 0.0, 0.5, 0.5, 1.0, 1.0], [0.0, 0.0, 1.0, 1.0]),
    points,
    Array::make(8, 1.0),
  )
}

///|
fn refused_as_discontinuous(
  surface : NurbsSurface,
  a : (Double, Double),
  b : (Double, Double),
) -> Bool {
  try {
    surface.parameter_line(a, b) |> ignore
    false
  } catch {
    Unsupported(message) => message.contains("discontinuous")
    _ => false
  }
}

///|
test "a translated parameter line refuses a discontinuous knot" {
  let surface = broken_strip([0.0, 1.0, 1.125, 2.0].map(x => 1.0e9 + x))
  assert_true(refused_as_discontinuous(surface, (0.0, 0.0), (1.0, 1.0)))
}

///|
test "a parameter line refuses a small nonzero jump between independent pieces" {
  let surface = broken_strip([0.0, 1.0, 1.0 + 5.0e-10, 2.0])
  for line in [((0.0, 0.5), (1.0, 0.5)), ((1.0, 0.5), (0.0, 0.5))] {
    assert_true(refused_as_discontinuous(surface, line.0, line.1))
  }
}

///|
/// The second derivatives of one direction's basis functions with their values and
/// slopes (`plan/differential.rs`, `basis_jet`).
fn basis_jet(
  knots : ArrayView[Double],
  span : Int32,
  p : Int32,
  t : Double,
) -> Array[FixedArray[Double]] {
  guard! basis_ders(knots, span, p, t) is Some((value, first))
  let second = FixedArray::make(W, 0.0)
  if p > 1 {
    guard! basis_ders(knots, span, p - 1, t) is Some((_, lower))
    for j in 0..<(p + 1) {
      let i = span - p + j
      let left = knots[i + p] - knots[i]
      let right = knots[i + p + 1] - knots[i + 1]
      let a = if j > 0 && left > 0.0 { lower[j - 1] / left } else { 0.0 }
      let b = if j < p && right > 0.0 { lower[j] / right } else { 0.0 }
      second[j] = p.to_double() * (a - b)
    }
  }
  [value, first, second]
}

///|
priv struct SurfaceJet {
  point : @values.Vec3
  du : @values.Vec3
  dv : @values.Vec3
  duu : @values.Vec3
  duv : @values.Vec3
  dvv : @values.Vec3
}

///|
/// A surface's point and first and second partials (`plan/differential.rs`,
/// `nurbs_jet`).
fn nurbs_jet(s : NurbsSurface, u : Double, v : Double) -> SurfaceJet {
  let (pu, pv) = s.degree()
  let (nu, nv) = s.count()
  let su = span_of(s.knots.0, pu, nu, u)
  let sv = span_of(s.knots.1, pv, nv, v)
  let bu = basis_jet(s.knots.0, su, pu, u)
  let bv = basis_jet(s.knots.1, sv, pv, v)
  let h = Array::make(6, @geom.hpoint_zero)
  for j in 0..<(pv + 1) {
    for i in 0..<(pu + 1) {
      let c = s.point(su - pu + i, sv - pv + j)
      let orders = [(0, 0), (1, 0), (0, 1), (2, 0), (1, 1), (0, 2)]
      for k, order in orders {
        h[k] = h[k] + c.scale(bu[order.0][i] * bv[order.1][j])
      }
    }
  }
  guard! rational(h[0], h[1]) is Some((point, du))
  guard! rational(h[0], h[2]) is Some((_, dv))
  let w = h[0].w
  let duu = (h[3].xyz() - du.scale(2.0 * h[1].w) - point.scale(h[3].w)).over(w)
  let duv = (h[4].xyz() -
  du.scale(h[2].w) -
  dv.scale(h[1].w) -
  point.scale(h[4].w)).over(w)
  let dvv = (h[5].xyz() - dv.scale(2.0 * h[2].w) - point.scale(h[5].w)).over(w)
  { point, du, dv, duu, duv, dvv, }
}

///|
test "restricted tensor charts keep rational positions and two derivatives through rotations" {
  let points = []
  for v in 0..<5 {
    for u in 0..<4 {
      let u = u.to_double()
      let v = v.to_double()
      points.push(
        @values.vec3(
          u + 0.04 * v * v,
          v,
          0.1 * u * u - 0.05 * v * v + 0.02 * u * v,
        ),
      )
    }
  }
  let weights = Array::makei(20, i => 1.0 + (i * 3 % 7).to_double() * 0.13)
  let source = NurbsSurface::new(
    (2, 3),
    (
      [0.0, 0.0, 0.0, 0.375, 1.0, 1.0, 1.0],
      [0.0, 0.0, 0.0, 0.0, 0.625, 1.0, 1.0, 1.0, 1.0],
    ),
    points,
    weights,
  )
  let rectangle = [(0.125, 0.25), (0.875, 0.25), (0.875, 0.75), (0.125, 0.75)]
  for rotation in 0..<4 {
    let chart = Array::makei(4, i => rectangle[(rotation + i) % 4])
    let child = source.restricted_chart(
      (chart[0], chart[1], chart[2], chart[3]),
    )
    assert_eq(child.domain(), ((0.0, 1.0), (0.0, 1.0)))
    let along = (k : Int32) => {
      (chart[k].0 - chart[0].0, chart[k].1 - chart[0].1)
    }
    let u = along(1)
    let v = along(3)
    for ab in [(0.02, 0.03), (0.3, 0.65), (0.5, 0.52), (0.98, 0.91)] {
      let (a, b) = ab
      let before = nurbs_jet(
        source,
        chart[0].0 + a * u.0 + b * v.0,
        chart[0].1 + a * u.1 + b * v.1,
      )
      let after = nurbs_jet(child, a, b)
      let first = (d : (Double, Double)) => {
        before.du.scale(d.0) + before.dv.scale(d.1)
      }
      let second = (a : (Double, Double), b : (Double, Double)) => {
        before.duu.scale(a.0 * b.0) +
        before.duv.scale(a.0 * b.1 + a.1 * b.0) +
        before.dvv.scale(a.1 * b.1)
      }
      assert_true(before.point.dist(after.point) < 1.0e-12)
      assert_true(after.du.dist(first(u)) < 1.0e-11)
      assert_true(after.dv.dist(first(v)) < 1.0e-11)
      assert_true(after.duu.dist(second(u, u)) < 1.0e-10)
      assert_true(after.duv.dist(second(u, v)) < 1.0e-10)
      assert_true(after.dvv.dist(second(v, v)) < 1.0e-10)
    }
  }
  assert_true(
    refused(() => {
      source.restricted_chart(
        (rectangle[0], rectangle[1], (0.9, 0.75), rectangle[3]),
      )
    }),
  )
}

///|
test "trimmed isocurves retain rational surface positions" {
  let surface = random_surface(91UL, test_knots, test_knots, (3, 3))
  for dir in [S, T] {
    for fixed in [0.0, 0.17, 0.5, 1.0] {
      for range in [(0.0, 1.0), (0.125, 0.7), (0.3, 0.9)] {
        let (knots, ctrl) = surface.iso_curve_segment(dir, fixed, range)
        assert_true(knots[:4].all(k => k == range.0))
        assert_true(knots[knots.length() - 4:].all(k => k == range.1))
        for i in 0..<21 {
          let t = if i == 20 {
            range.1
          } else {
            range.0 + (range.1 - range.0) * i.to_double() / 20.0
          }
          let (u, v) = dir.pick((t, fixed), (fixed, t))
          assert_true(
            curve_point(3, knots, ctrl, t).dist(surface.eval(u, v)) < 1.0e-11,
          )
        }
      }
    }
  }
  for range in [(0.8, 0.2), (-0.1, 1.0), (0.0, 0.0 / 0.0)] {
    assert_true(refused(() => surface.iso_curve_segment(S, 0.5, range)))
  }
  assert_true(
    refused(() => surface.iso_curve_segment(S, @double.infinity, (0.0, 1.0))),
  )
}

///|
/// One `insert_knot` per missing repeat.
fn repeated(
  p : Int32,
  knots : Array[Double],
  ctrl : Array[@geom.HPoint],
  us : Array[Double],
  times : Int32,
) -> (Array[Double], Array[@geom.HPoint]) raise SplineError {
  let mut k = knots.copy()
  let mut c = ctrl.copy()
  for u in us {
    while k.count(u) < times {
      let (nk, nc) = insert_knot(p, k, c, u)
      k = nk
      c = nc
    }
  }
  (k, c)
}

///|
/// What `f` gives, to the bit: the numbers' bits, or the error's text.
fn bits(
  f : () -> (Array[Double], Array[@geom.HPoint]) raise SplineError,
) -> (Array[Int64], String) {
  let (k, c) = f() catch { e => return ([], e.to_string()) }
  let out = k.map(x => x.reinterpret_as_int64())
  for q in c {
    for x in [q.x, q.y, q.z, q.w] {
      out.push(x.reinterpret_as_int64())
    }
  }
  (out, "")
}

///|
/// T-5058: inserting every knot to a multiplicity in one pass gives exactly what one
/// `insert_knot` per repeat gives, bit for bit, on clamped, open, rational and long
/// curves, and input it cannot take in one pass (knots out of order, `us`
/// decreasing or outside the domain) gives what the repeated insertion gives,
/// errors too.
test "insertion to a multiplicity is repeated boehm insertion" {
  let rng = Lcg::{ state: 5058UL, }
  let cases = []
  for size in [(1, 6), (2, 9), (3, 12), (3, 500), (5, 40)] {
    let (p, n) = size
    let ctrl = Array::makei(n, _ => {
      let q = rng.vec3(50.0)
      @geom.HPoint::weighted(q, 0.25 + rng.unit())
    })
    // Clamped, with uneven interior knots, some already repeated.
    let interior = Array::makei(n - p - 1, _ => {
      (rng.unit() * 8.0).round() / 8.0 * 0.98 + 0.01
    })
    interior.sort_by(total_cmp)
    let clamped = Array::make(p + 1, 0.0)
    clamped.append(interior)
    clamped.append(Array::make(p + 1, 1.0))
    cases.push((p, clamped, ctrl))
    // Open and uniform: its domain ends repeat once.
    cases.push((p, Array::makei(n + p + 1, i => i.to_double() * 0.5), ctrl))
  }
  let same = (
    p,
    knots : Array[Double],
    ctrl : Array[@geom.HPoint],
    us : Array[Double],
    times,
  ) => {
    bits(() => insert_to_multiplicity(p, knots, ctrl, us, times)) ==
    bits(() => repeated(p, knots, ctrl, us, times))
  }
  for case in cases {
    let (p, knots, ctrl) = case
    let lo = knots[p]
    let hi = knots[ctrl.length()]
    let domain = knots.filter(x => x >= lo && x <= hi)
    domain.dedup()
    for times in [1, p, p + 1] {
      repeated(p, knots, ctrl, domain, times) |> ignore
      assert_true(
        same(p, knots, ctrl, domain, times),
        msg="degree \{p}, times \{times}",
      )
    }
    // New knots between the old ones, and the domain's ends.
    let fresh = [lo, lo + (hi - lo) * 0.123, lo + (hi - lo) * 0.5, hi]
    assert_true(same(p, knots, ctrl, fresh, p))
    // What one pass cannot take: decreasing, past the domain, not a number.
    for us in [[hi, lo], [lo - 1.0], [hi + 1.0e-15], [0.0 / 0.0]] {
      assert_true(same(p, knots, ctrl, us, p), msg="from \{us[0]}")
    }
  }
  let (p, knots, ctrl) = cases[2]
  let shuffled = knots.copy()
  shuffled.swap(5, 9)
  assert_true(same(p, shuffled, ctrl, [0.5], p))
  assert_true(
    refused(() => insert_to_multiplicity(p, knots[1:], ctrl, [0.5], p)),
  )
}

///|
test "boehm insertion keeps the curve" {
  let p = 3
  let rng = Lcg::{ state: 3UL, }
  let ctrl = Array::makei(8, _ => {
    let q = rng.vec3(10.0)
    @geom.HPoint::weighted(q, 0.5 + rng.unit())
  })
  let mut kn = test_knots
  let mut pts = ctrl
  for u in [0.0, 0.1, 0.3, 0.3, 0.77, 1.0, 1.0] {
    let (k, c) = insert_knot(p, kn, pts, u)
    kn = k
    pts = c
  }
  let mut worst = 0.0
  for u in samples() {
    worst = worst.fmax(
      curve_point(p, test_knots, ctrl, u).dist(curve_point(p, kn, pts, u)),
    )
  }
  assert_true(worst < 1.0e-13, msg="deviation \{worst}")
  assert_true(refused(() => insert_knot(p, test_knots, ctrl, 1.5)))
  assert_true(refused(() => insert_knot(p, test_knots, ctrl, 0.0 / 0.0)))
  // Beside a weight of 10¹², α = (1.5 − 2⁻⁵²)/1.5 is so near 1 that `1 − α` keeps a
  // quarter of the other factor wrong; from knot differences it stays on the curve.
  let ub = 1.5 - @det.powi(2.0, -52)
  let heavy = [
    @geom.HPoint::weighted(@values.vec3(0.0, 0.0, 0.0), 1.0),
    @geom.HPoint::weighted(@values.vec3(10.0, 20.0, 0.0), 1.0e12),
    @geom.HPoint::weighted(@values.vec3(20.0, 0.0, 0.0), 1.0),
  ]
  let open = [0.0, 0.0, 0.0, 1.5, 1.5, 1.5]
  let (kn, pts) = insert_knot(2, open, heavy, ub)
  for u in [0.75, 1.4, ub, 1.5] {
    let off = curve_point(2, open, heavy, u).dist(curve_point(2, kn, pts, u))
    assert_true(off < 1.0e-9, msg="\{off} off the curve at \{u}")
  }
}

///|
fn random_surface(
  seed : UInt64,
  ku : Array[Double],
  kv : Array[Double],
  degree : (Int32, Int32),
) -> NurbsSurface raise {
  let rng = Lcg::{ state: seed, }
  let n = (ku.length() - degree.0 - 1) * (kv.length() - degree.1 - 1)
  let pts = Array::makei(n, _ => rng.vec3(10.0))
  let w = Array::makei(n, _ => 0.5 + rng.unit())
  NurbsSurface::new(degree, (ku, kv), pts, w)
}

///|
fn max_deviation(a : NurbsSurface, b : NurbsSurface) -> Double raise {
  let (du, dv) = a.domain()
  let mut worst = 0.0
  for i in 0..<31 {
    for j in 0..<31 {
      let u = du.0 + (du.1 - du.0) * i.to_double() / 30.0
      let v = dv.0 + (dv.1 - dv.0) * j.to_double() / 30.0
      worst = worst.fmax(a.eval(u, v).dist(b.eval(u, v)))
    }
  }
  worst
}

///|
test "surface knot insertion and clamping keep the surface" {
  let s = random_surface(
    11UL,
    Array::makei(10, k => k.to_double()),
    Array::makei(9, k => k.to_double() * 0.5),
    (3, 3),
  )
  let r = s.insert_knot(S, 4.5).insert_knot(T, 2.25)
  assert_true(max_deviation(s, r) < 1.0e-12)
  let c = s.clamped()
  assert_eq(c.domain(), s.domain())
  assert_eq(c.knots.0[:4].to_owned(), [3.0, 3.0, 3.0, 3.0])
  assert_eq(c.knots.1[c.knots.1.length() - 4:].to_owned(), [2.5, 2.5, 2.5, 2.5])
  let dev = max_deviation(s, c)
  assert_true(dev < 1.0e-12, msg="clamping moved the surface by \{dev}")
  // A clamped surface interpolates its corner control points.
  let corner = c.eval(3.0, 1.5)
  assert_true(corner.dist(c.point(0, 0).project().unwrap()) < 1.0e-12)
}

///|
test "bezier segments lie on the curve" {
  let rng = Lcg::{ state: 5UL, }
  let ctrl = Array::makei(4, _ => {
    let x = rng.unit()
    let y = rng.unit()
    @geom.HPoint::weighted(@values.vec3(x, y, 0.0), 0.5 + rng.unit())
  })
  let seg = bezier_segment(ctrl, 0.2, 0.7)
  for k in 0..<11 {
    let x = k.to_double() / 10.0
    let want = @geom.bezier_point(ctrl, 0.2 + 0.5 * x).project().unwrap()
    assert_true(
      @geom.bezier_point(seg, x).project().unwrap().dist(want) < 1.0e-14,
    )
  }
  assert_true(refused(() => bezier_segment(ctrl, 0.7, 0.2)))
}

///|
test "hostile spline input is refused" {
  let pts = Array::make(16, @values.vec3_zero)
  let w = Array::make(16, 1.0)
  let k = [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0]
  let nan = 0.0 / 0.0
  let bad = (degree, ku : Array[Double], pts : ArrayView[_], w : ArrayView[_]) => {
    refused(() => NurbsSurface::new(degree, (ku, k), pts, w))
  }
  assert_true(!bad((3, 3), k, pts, w))
  assert_true(bad((3, 3), [0.0, nan, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0], pts, w))
  assert_true(bad((3, 3), k, pts, Array::make(16, 0.0)))
  assert_true(bad((3, 3), k, pts[:15], w[:15]))
  assert_true(bad((0, 3), k, pts, w))
  assert_true(bad((9, 3), k, pts, w))
  assert_true(bad((3, 3), [1.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0], pts, w))
  assert_true(refused(() => check_knots(Array::make(MAX_KNOTS + 1, 0.0))))
  let s = NurbsSurface::new((3, 3), (k, k), pts, w)
  assert_true(refused(() => s.eval(2.0, 0.5)))
  assert_true(refused(() => s.eval(nan, 0.5)))
  assert_eq(local_basis([], 0.5, Right, 1), [0.0, 0.0])
}

///|
/// Not the original's: what its unsigned numbers rule out is refused too.
test "negative degrees are refused" {
  let k = [0.0, 0.0, 1.0, 1.0]
  let c = Array::make(2, @geom.HPoint::weighted(@values.vec3_x, 1.0))
  for p in [-1, -0x7fff_ffff - 1, 0x7fff_ffff] {
    assert_true(refused(() => insert_knot(p, k, c, 0.5)))
    assert_true(refused(() => insert_to_multiplicity(p, k, c, [0.5], 2)))
    assert_true(refused(() => segment(p, k, c, 0.2, 0.5)))
    assert_true(refused(() => NurbsCurve::from_homogeneous(p, k, c)))
    assert_true(
      refused(() => NurbsSurface::from_homogeneous((p, 1), (k, k), c)),
    )
    assert_true(
      nurbs_derivs((1, p), (k, k), (2, 2), [..c, ..c], (0.5, 0.5)) is None,
    )
    assert_true(
      tensor_point((p, 1), (k, k), (2, 2), [..c, ..c], (0.5, 0.5)) is None,
    )
  }
}
