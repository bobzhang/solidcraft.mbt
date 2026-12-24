///|
const PI : Double = 3.141592653589793

///|
/// The refusal `f` raises.
fn[T] refusal(f : () -> T raise SpaceRefusal) -> SpaceRefusal? {
  try {
    f() |> ignore
    None
  } catch {
    e => Some(e)
  }
}

///|
fn h4(x : Double, y : Double, z : Double, w : Double) -> @geom.HPoint {
  { x, y, z, w, }
}

///|
fn number(x : Double) -> @geom.HPoint {
  h4(x, 2.0 * x, -x, 1.0)
}

///|
/// Whether every component of `a` is within `by` of `b`'s.
fn near(a : @geom.HPoint, b : @geom.HPoint, by : Double) -> Bool {
  let d = a - b
  d.x.abs() <= by && d.y.abs() <= by && d.z.abs() <= by && d.w.abs() <= by
}

///|
/// The embedding's coefficients give the same curve: a cubic with uneven knots, refined
/// by breaks between and on its own, read at points across it; a space that does not hold
/// the other's knots is refused.
test "embedding gives the same curve in the finer space" {
  let from = Space::new(3, [0.0, 0.0, 0.0, 0.0, 0.3, 0.55, 1.0, 1.0, 1.0, 1.0])
  let to = from.refined([0.1, 0.3, 0.42, 0.8, 0.97])
  let points = Array::makei(from.count(), i => {
    let x = i.to_double()
    h4(x, x * x * 0.3 - 1.0, 0.2 * x * x * x - x, 1.0 + 0.1 * x)
  })
  let tie = embedding(from, to)
  assert_eq(tie.length(), to.count())
  let carried = tie.map(row => {
    row.fold(init=@geom.hpoint_zero, (s, mc) => s + points[mc.0].scale(mc.1))
  })
  for i in 0..<51 {
    let t = i.to_double() / 50.0
    assert_true(
      near(from.eval(points, t, 0), to.eval(carried, t, 0), 1.0e-12),
      msg="t \{t}",
    )
  }
  let other = Space::new(3, [0.0, 0.0, 0.0, 0.0, 0.5, 1.0, 1.0, 1.0, 1.0])
  assert_true(refused(() => embedding(from, other)))
}

///|
test "confluent cubic fit matches independently derived hermite controls" {
  // f(t)=2+3t-4t²+5t³; f(0)=2,f'(0)=3,f(1)=6,f'(1)=10.
  let conditions = [
    Cond::{ t: 1.0, der: 1, },
    { t: 0.0, der: 0, },
    { t: 1.0, der: 0, },
    { t: 0.0, der: 1, },
  ]
  let operator = Interpolant::new(Space::polynomial(3, 0.0, 1.0), conditions)
  let controls = operator.fit([
    number(10.0),
    number(2.0),
    number(6.0),
    number(3.0),
  ])
  for i, want in [2.0, 3.0, 8.0 / 3.0, 6.0] {
    assert_true((controls[i].x - want).abs() < 1.0e-12)
  }
  for t in [0.0, 0.125, 0.5, 0.875, 1.0] {
    let p = operator.space().eval(controls, t, 0)
    let expected = 2.0 + 3.0 * t - 4.0 * t * t + 5.0 * t * t * t
    assert_true((p.x - expected).abs() < 1.0e-12)
    assert_true((p.y - 2.0 * expected).abs() < 1.0e-12)
    assert_true((p.z + expected).abs() < 1.0e-12)
  }
}

///|
/// A bicubic polynomial lies in every tensor-product cubic space, so the complete
/// interpolants of its values and end derivatives give it back, with its derivatives.
test "tensor fit of complete interpolants reproduces a bicubic" {
  let f = (u : Double, v : Double) => {
    1.0 + 2.0 * u - v * v + 3.0 * u * u * u * v + u * v * v * v
  }
  let fu = (u : Double, v : Double) => 2.0 + 9.0 * u * u * v + v * v * v
  let fv = (u : Double, v : Double) => {
    -2.0 * v + 3.0 * u * u * u + 3.0 * u * v * v
  }
  let fuv = (u : Double, v : Double) => 9.0 * u * u + 3.0 * v * v
  let ub = [0.0, 0.25, 0.6, 1.0]
  let vb = [0.0, 0.5, 1.0]
  let iu = Interpolant::complete(Space::with_breaks(3, ub), ub)
  let iv = Interpolant::complete(Space::with_breaks(3, vb), vb)
  let cu = iu.conds()
  let cv = iv.conds()
  let net = tensor_fit(iu, iv, (k, l) => {
    let c = cu[k]
    let d = cv[l]
    match (c.der, d.der) {
      (0, 0) => f(c.t, d.t)
      (1, 0) => fu(c.t, d.t)
      (0, _) => fv(c.t, d.t)
      _ => fuv(c.t, d.t)
    }
  })
  for uv in [(0.1, 0.9), (0.5, 0.3), (0.95, 0.05)] {
    let (u, v) = uv
    let n0 = iu.space().basis(u, 0)
    let n1 = iu.space().basis(u, 1)
    let m0 = iv.space().basis(v, 0)
    let m1 = iv.space().basis(v, 1)
    assert_true((contract(net, n0, m0) - f(u, v)).abs() < 1.0e-12)
    assert_true((contract(net, n1, m0) - fu(u, v)).abs() < 1.0e-12)
    assert_true((contract(net, n0, m1) - fv(u, v)).abs() < 1.0e-12)
    assert_true((contract(net, n1, m1) - fuv(u, v)).abs() < 1.0e-12)
  }
}

///|
/// Periodic cubic interpolation at `n` uniform knots of `cos 2πt`. On uniform knots the
/// periodic spline is `Σ c_k B(t n − k)` with `c_k = λ cos(2πk/n)` (a Fourier mode stays a
/// mode): at a knot the cubic B-splines weigh `(1, 4, 1) / 6`, so the value there is `λ
/// cos(2πk/n) (4 + 2 cos 2δ) / 6` with `δ = π/n`, and interpolation gives `λ = 6 / (4 + 2
/// cos 2δ)`. Halfway between knots they weigh `(1, 23, 23, 1) / 48`, so with `θ` the angle
/// there, `c_k + c_{k+1} = 2λ cos θ cos δ` and `c_{k−1} + c_{k+2} = 2λ cos θ cos 3δ` give `S
/// = λ cos θ (2 cos 3δ + 46 cos δ) / 48`. The seam closes with its value, slope and
/// curvature, and the clamped form's end controls are the seam's value.
test "periodic cubic interpolation is the closed form fourier mode" {
  let cos = @det.cos
  let n = 8
  let breaks = Array::makei(n + 1, k => k.to_double() / n.to_double())
  let space = Space::with_breaks(3, breaks)
  let nodes = breaks[:n].to_owned()
  let operator = Interpolant::periodic(space, nodes)
  let data = nodes.map(t => cos(2.0 * PI * t))
  let c = operator.fit(data)
  let sp = operator.space()
  let d = PI / n.to_double()
  let lambda = 6.0 / (4.0 + 2.0 * cos(2.0 * d))
  for k in 0..<n {
    let t = (k.to_double() + 0.5) / n.to_double()
    let want = lambda *
      cos(2.0 * PI * t) *
      (2.0 * cos(3.0 * d) + 46.0 * cos(d)) /
      48.0
    assert_true((sp.eval(c, t, 0) - want).abs() < 1.0e-12, msg="\{t}")
    assert_true((sp.eval(c, nodes[k], 0) - data[k]).abs() < 1.0e-12)
  }
  for der in 0..<3 {
    let a = sp.eval(c, 0.0, der)
    let b = sp.eval(c, 1.0, der)
    assert_true(
      (a - b).abs() < 1.0e-9 * (1.0 + a.abs()),
      msg="order \{der}: \{a} \{b}",
    )
  }
  assert_true((c[0] - c[c.length() - 1]).abs() < 1.0e-12)
  // a constant stays itself; data of the wrong length and nodes past the seam are
  // refused
  let one = operator.fit(Array::make(n, 2.5))
  assert_true(one.all(x => (x - 2.5).abs() < 1.0e-12))
  assert_true(refusal(() => operator.fit([1.0])) is Some(CurveDefinition))
  let sp2 = Space::with_breaks(3, breaks)
  let past = nodes.copy()
  past[n - 1] = 1.0
  assert_true(
    refusal(() => Interpolant::periodic(sp2, past)) is Some(Parameter),
  )
  assert_true(
    refusal(() => Interpolant::periodic(sp2, nodes[1:]))
    is Some(CurveDefinition),
  )
}

///|
/// Periodic interpolation on a short domain is the unit domain's scaled: one cubic span
/// over `[0, 1e-6]` with its value at 0 given closes on itself only as a constant (its
/// value, slope and curvature equal at both ends leave `c₁ + c₂ + c₃ = 0`, `2c₂ + 3c₃ = 0`
/// and `6c₃ = 0` of its power form), so every control value is the given 2.5. Its seam rows,
/// unscaled, grow as `1e6^d` and the factorisation called the system singular.
test "periodic interpolation on a short domain is the unit domains" {
  for h in [1.0e-6, 1.0, 1.0e6] {
    let operator = Interpolant::periodic(Space::polynomial(3, 0.0, h), [0.0])
    let c = operator.fit([2.5])
    assert_true(c.all(x => (x - 2.5).abs() < 1.0e-12), msg="\{h}")
  }
}

///|
/// The periodic system as it was factored before its seam rows were equilibrated: the
/// seam row of order d scaled by `(b - a)^d` only. The rows take 0 as data, so where this
/// factorises its solution is the equilibrated system's.
fn periodic_lu_scaled_by_the_domain(
  space : Space,
  nodes : Array[Double],
) -> Lu raise SpaceRefusal {
  let n = space.count()
  let p = space.degree()
  let (a, b) = space.domain()
  let m = Array::make(n * n, 0.0)
  let put = (r : Int32, basis : (Int32, Array[Double]), sign : Double) => {
    for k, v in basis.1 {
      m[r * n + basis.0 + k] += sign * v
    }
  }
  for r, t in nodes {
    put(r, space.basis(t, 0), 1.0)
  }
  let mut scale = 1.0
  for der in 0..<p {
    put(nodes.length() + der, space.basis(b, der), scale)
    put(nodes.length() + der, space.basis(a, der), -scale)
    scale *= b - a
  }
  Lu::new(n, m)
}

///|
fn largest(v : Array[Double], from : Double) -> Double {
  v.fold(init=from, (m, x) => m.fmax(x.abs()))
}

///|
/// The largest weight a derivative of order `der` at the seam puts on a control value (of
/// the basis at `a` or `b`): rounding of the controls by `ε` moves that derivative by up to
/// this weight times `ε` times the controls' size, so a seam jump is judged against it.
fn seam_weight(space : Space, der : Int32) -> Double raise {
  let (a, b) = space.domain()
  largest(space.basis(b, der).1, largest(space.basis(a, der).1, 0.0))
}

///|
/// A span of 1e-8 beside the seam: with cubic breaks `[0, 1e-8, 0.5, 1]` the first
/// B-splines' second derivatives at 0 are of order `6 / h₁² = 6e16` (`h₁` = 1e-8), so the
/// curvature seam row scaled by the domain's length (1) alone set the pivot floor near 6000
/// and the system was refused as singular. Equilibrated, it is built. A constant is periodic,
/// so constant data gives every control value that constant (the interpolant is unique), to
/// the system's conditioning: the slope seam row's weights at `b` are `3 / 0.5 = 6` against
/// `3 / h₁ = 3e8` at `a`, so the controls next to `b` are fixed only through a coupling of
/// `2e-8` and carry rounding of `ε / 2e-8 ≈ 1.1e-8` of their size (bounded here by 1e-7, a
/// margin of ten). `cos 2πt` at the nodes is met at the nodes, and the seam closes: each seam
/// row's residual, divided by its largest weight, is at rounding level (the derivative of
/// order d at `a` is itself only known to that weight times `ε` times the controls' size).
test "periodic interpolation beside a very short span is built" {
  let breaks = [0.0, 1.0e-8, 0.5, 1.0]
  let nodes = breaks[:3].to_owned()
  let space = Space::with_breaks(3, breaks)
  assert_true(
    refusal(() => periodic_lu_scaled_by_the_domain(space, nodes))
    is Some(Singular),
  )
  let operator = Interpolant::periodic(space, nodes)
  let one = operator.fit([2.5, 2.5, 2.5])
  assert_true(one.all(x => (x - 2.5).abs() < 1.0e-7 * 2.5))
  let data = nodes.map(t => @det.cos(2.0 * PI * t))
  let c = operator.fit(data)
  let sp = operator.space()
  let size = largest(c, 1.0)
  for i, t in nodes {
    assert_true((sp.eval(c, t, 0) - data[i]).abs() < 1.0e-12 * size, msg="\{t}")
  }
  for der in 0..<3 {
    let jump = sp.eval(c, 1.0, der) - sp.eval(c, 0.0, der)
    let w = seam_weight(sp, der)
    assert_true(
      jump.abs() <= 1.0e-12 * w * size,
      msg="order \{der}: \{jump} (weight \{w})",
    )
  }
}

///|
/// On ordinary spacing the equilibrated seam rows change nothing: the rows take 0 as data,
/// so scaling one leaves the solution, and the controls agree with the system scaled by the
/// domain's length alone to rounding (1e-12 of their size), uniform and uneven breaks, on the
/// unit domain and a longer one, cubic and linear.
test "equilibrated seam rows leave ordinary periodic fits unchanged" {
  for
    case in [
      (3, Array::makei(9, k => k.to_double() / 8.0)),
      (3, [0.0, 0.2, 0.45, 0.7, 1.0]),
      (3, [0.0, 0.4, 1.9, 2.2, 3.0]),
      (1, [0.0, 0.3, 1.1, 2.0]),
    ] {
    let (degree, breaks) = case
    let l = breaks[breaks.length() - 1]
    let nodes = breaks[:breaks.length() - 1].to_owned()
    let space = Space::with_breaks(degree, breaks)
    let reference = periodic_lu_scaled_by_the_domain(space, nodes)
    let operator = Interpolant::periodic(space, nodes)
    let data = nodes.map(t => {
      @det.cos(2.0 * PI * t / l) + 0.3 * @det.sin(4.0 * PI * t / l)
    })
    let c = operator.fit(data)
    let rhs = data.copy()
    rhs.append(Array::make(c.length() - data.length(), 0.0))
    let want = reference.solve(rhs)
    let size = largest(want, 0.0)
    for i, x in c {
      assert_true((x - want[i]).abs() <= 1.0e-12 * size)
    }
  }
}

///|
test "ordered lu preserves first maximum pivot and known solution" {
  // A*[1,2,3]=[5,6,8]; the first-column maximum ties in rows1 and2.
  let factor = Lu::new(3, [0.0, 1.0, 1.0, 2.0, 2.0, 0.0, 2.0, 0.0, 2.0])
  assert_eq(factor.piv[0], 1)
  let four = (x : Double) => h4(x, x, x, x)
  let result = factor.solve([four(5.0), four(6.0), four(8.0)])
  assert_true(result == [four(1.0), four(2.0), four(3.0)])
  assert_true(refused(() => Lu::new(2, [1.0, 1.0, 1.0, 1.0])))
  assert_true(refused(() => factor.solve([four(1.0)])))
  assert_true(refused(() => factor.solve(Array::make(3, four(0.0 / 0.0)))))
}

///|
test "embedding preserves homogeneous values and direct difference factors" {
  let from = Space::polynomial(1, 0.0, 1.0)
  let to = Space::with_breaks(3, [0.0, 0.125, 0.5, 1.0])
  let values = [h4(2.0, 3.0, 4.0, 1.0), h4(5.0, -2.0, 8.0, 2.0)]
  let embedded = embed(from, values, to)
  for t in [0.0, 0.01, 0.125, 0.5, 0.99, 1.0] {
    let before = from.eval(values, t, 0)
    let after = to.eval(embedded, t, 0)
    assert_true(near(before, after, 1.0e-12))
  }
  assert_true(refused(() => embed(to, embedded, from)))
  let from = Space::polynomial(1, -1.0, 2.0)
  let tiny = 2.0 - EPSILON
  let target = Space::with_breaks(1, [-1.0, tiny, 2.0])
  let source = [h4(1.0, 0.0, 0.0, 1.0e12), h4(2.0, 0.0, 0.0, 1.0)]
  let split = embed(from, source, target)
  let alpha = (tiny + 1.0) / 3.0
  let beta = (2.0 - tiny) / 3.0
  assert_eq(split[1].w, source[1].w * alpha + source[0].w * beta)
  assert_true(split[1].w != source[1].w * alpha + source[0].w * (1.0 - alpha))
}

///|
test "hostile space and interpolation requests are bounded refusals" {
  let most = 0x7fff_ffff
  for degree in [most, -1, 0, -most - 1] {
    assert_true(refused(() => Space::polynomial(degree, 0.0, 1.0)))
    assert_true(refused(() => Space::with_breaks(degree, [0.0, 1.0])))
    assert_true(refused(() => Space::new(degree, [0.0, 0.0, 1.0, 1.0])))
  }
  assert_true(refused(() => Space::with_breaks(3, [])))
  assert_true(refused(() => Space::with_breaks(3, [1.0])))
  assert_true(refused(() => Space::new(1, [0.0, 0.0, 0.5, 0.5, 1.0, 1.0])))
  assert_true(refused(() => Space::new(1, [0.0, 0.0, 0.0 / 0.0, 1.0])))
  let space = Space::polynomial(3, 0.0, 1.0)
  assert_true(refused(() => space.basis(0.0 / 0.0, 0)))
  assert_true(refused(() => space.basis(0.5, -1)))
  assert_true(space.basis(0.5, most).1.all(x => x == 0.0))
  let half = Cond::{ t: 0.5, der: 0, }
  assert_true(refused(() => Interpolant::new(space, Array::make(4, half))))
  assert_true(
    refused(() => {
      Interpolant::lowest(Array::make(MAX_SPACE_DIMENSION + 1, half), 0.0, 1.0)
    }),
  )
  assert_true(
    refused(() => space.refined(Array::make(MAX_SPACE_DIMENSION + 1, 0.5))),
  )
}

///|
/// Not the original's (it has no test of these here): the lowest interpolant meets its
/// conditions, one, three or seven of them, and the basis from the left of a knot is the
/// left piece's.
test "the lowest interpolant and the basis from the left" {
  let f = (t : Double) => 2.0 + 3.0 * t
  for n in [1, 3, 7] {
    let conds = Array::makei(n, i => Cond::{
      t: (i + 1).to_double() / (n + 1).to_double(),
      der: 0,
    })
    let operator = Interpolant::lowest(conds, 0.0, 1.0)
    let data = conds.map(c => f(c.t))
    if n == 1 {
      data.push(0.0)
    }
    let c = operator.fit(data)
    for cond in conds {
      assert_true(
        (operator.space().eval(c, cond.t, 0) - f(cond.t)).abs() < 1.0e-12,
      )
    }
  }
  // Linear with a corner at 0.5: slope 2 on its left, -2 on its right.
  let space = Space::with_breaks(1, [0.0, 0.5, 1.0])
  let slope = (b : (Int32, Array[Double])) => {
    contract([[0.0], [1.0], [0.0]], b, (0, [1.0]))
  }
  assert_eq(slope(space.basis_left(0.5, 1)), 2.0)
  assert_eq(slope(space.basis(0.5, 1)), -2.0)
  assert_eq(slope(space.basis_left(0.0, 1)), 2.0)
  assert_eq(slope(space.basis_left(1.0, 1)), -2.0)
}
