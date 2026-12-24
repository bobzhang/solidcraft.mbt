// What the tests of the curve networks share: the helpers of the tests in
// solidcore/crates/solidcore-kernel/src/nurbs/network.rs.

///|
const T_PI : Double = 3.141592653589793

///|
const T_TAU : Double = 6.283185307179586

///|
const T_HALF_PI : Double = 1.5707963267948966

///|
let test_tol : Tolerances = { cross: 1.0e-3, fit: 1.0e-5, }

///|
let app_tol : Tolerances = { cross: 0.01, fit: 1.0e-4, }

///|
fn deg(x : Double) -> Double {
  x * (T_PI / 180.0)
}

///|
fn degrees(x : Double) -> Double {
  x * (180.0 / T_PI)
}

///|
fn curve_of(f : (Double) -> @values.Vec3) -> NetworkCurve {
  { curve: NetCurve::plain(t => Some(f(t))), condition: None, }
}

///|
fn conditioned_curve(
  f : (Double) -> @values.Vec3,
  continuity : Continuity,
  strength : Double,
  face : (@values.Vec3) -> FaceFrame?,
) -> NetworkCurve {
  {
    curve: NetCurve::plain(t => Some(f(t))),
    condition: Some({ continuity, face: (p, _) => face(p), strength, }),
  }
}

///|
fn jointed(
  f : (Double) -> @values.Vec3,
  joints : Array[Double],
) -> NetworkCurve {
  { curve: { ..NetCurve::plain(t => Some(f(t))), joints, }, condition: None, }
}

///|
fn mix(a : @values.Vec3, b : @values.Vec3, t : Double) -> @values.Vec3 {
  a + (b - a).scale(t)
}

///|
fn line(a : @values.Vec3, b : @values.Vec3) -> NetworkCurve {
  curve_of(t => mix(a, b, t))
}

///|
fn apex(p : @values.Vec3) -> NetworkCurve {
  { curve: NetCurve::of_point(p), condition: None, }
}

///|
fn u_id(index : Int32) -> CurveId {
  { family: U, index, }
}

///|
fn v_id(index : Int32) -> CurveId {
  { family: V, index, }
}

///|
fn built_at(
  u : Array[NetworkCurve],
  v : Array[NetworkCurve],
  tol : Tolerances,
  note : String,
) -> NetSurface raise {
  network_surface(u, v, tol).0 catch {
    e => fail("\{note}: refused, \{@debug.to_string(e)}")
  }
}

///|
fn built(u : Array[NetworkCurve], v : Array[NetworkCurve]) -> NetSurface raise {
  built_at(u, v, test_tol, "a network")
}

///|
fn refused_at(
  u : Array[NetworkCurve],
  v : Array[NetworkCurve],
  tol : Tolerances,
) -> Refusal raise {
  let r = try network_surface(u, v, tol) catch {
    NoSurface(r) => Some(r)
    Fault(why) => fail("a fault: \{why}")
  } noraise {
    _ => None
  }
  match r {
    Some(r) => r
    None => fail("the network was built")
  }
}

///|
fn refused(u : Array[NetworkCurve], v : Array[NetworkCurve]) -> Refusal raise {
  refused_at(u, v, test_tol)
}

///|
/// Which one-sided derivatives at a break of the two directions: from the right (or the left at
/// the end), or from the left.
fn derivs_from(
  s : NetSurface,
  u : Double,
  w : Double,
  orders : (Int32, Int32),
  left : (Bool, Bool),
) -> Array[Array[@values.Vec3]] raise {
  let su = @nurbs.Space::new(s.u_degree, s.u_knots)
  let sv = @nurbs.Space::new(s.v_degree, s.v_knots)
  let of = (space : @nurbs.Space, t : Double, k : Int32, left : Bool) => {
    if left {
      space.basis_left(t, k)
    } else {
      space.basis(t, k)
    }
  }
  Array::makei(orders.0 + 1, a => {
    let (i0, bu) = of(su, u, a, left.0)
    Array::makei(orders.1 + 1, b => {
      let (j0, bv) = of(sv, w, b, left.1)
      let mut out = nought
      for i, x in bu {
        for j, y in bv {
          out = out + s.points[i0 + i][j0 + j].scale(x * y)
        }
      }
      out
    })
  })
}

///|
fn derivs(
  s : NetSurface,
  u : Double,
  w : Double,
  orders : (Int32, Int32),
) -> Array[Array[@values.Vec3]] raise {
  derivs_from(s, u, w, orders, (true, true))
}

///|
fn eval(s : NetSurface, u : Double, w : Double) -> @values.Vec3 raise {
  derivs(s, u, w, (0, 0))[0][0]
}

///|
fn domain(s : NetSurface) -> ((Double, Double), (Double, Double)) {
  (
    (s.u_knots[0], s.u_knots[s.u_knots.length() - 1]),
    (s.v_knots[0], s.v_knots[s.v_knots.length() - 1]),
  )
}

///|
fn part(r : (Double, Double), f : Double) -> Double {
  r.0 + (r.1 - r.0) * f
}

///|
fn share(i : Int32, n : Int32) -> Double {
  i.to_double() / n.to_double()
}

///|
fn grid(s : NetSurface, n : Int32) -> Array[@values.Vec3] raise {
  let (du, dv) = domain(s)
  let out = []
  for i in 0..<=n {
    for j in 0..<=n {
      out.push(
        eval(
          s,
          du.0 + (du.1 - du.0) * i.to_double() / n.to_double(),
          dv.0 + (dv.1 - dv.0) * j.to_double() / n.to_double(),
        ),
      )
    }
  }
  out
}

///|
/// The farthest two surfaces are apart at the same shares of their parameters.
fn surfaces_gap(a : NetSurface, b : NetSurface, n : Int32) -> Double raise {
  let q = grid(b, n)
  let mut worst = 0.0
  for i, p in grid(a, n) {
    worst = fmax(worst, p.dist(q[i]))
  }
  worst
}

///|
fn dist_to(p : @values.Vec3, f : (Double) -> @values.Vec3) -> Double {
  let mut least = @double.infinity
  let mut a = f(0.0)
  for k in 0..<2000 {
    let b = f((k + 1).to_double() / 2000.0)
    least = fmin(least, dist_to_segment(p, a, b))
    a = b
  }
  least
}

///|
fn area(s : NetSurface, n : Int32) -> Double raise {
  let (du, dv) = domain(s)
  let hu = (du.1 - du.0) / n.to_double()
  let hv = (dv.1 - dv.0) / n.to_double()
  let mut a = 0.0
  for i in 0..<n {
    for j in 0..<n {
      let x = du.0 + hu * (i.to_double() + 0.5)
      let y = dv.0 + hv * (j.to_double() + 0.5)
      let su = (eval(s, x + hu * 0.25, y) - eval(s, x - hu * 0.25, y)).over(
        hu * 0.5,
      )
      let sv = (eval(s, x, y + hv * 0.25) - eval(s, x, y - hv * 0.25)).over(
        hv * 0.5,
      )
      a = a + su.cross(sv).len() * hu * hv
    }
  }
  a
}

///|
fn ring_fn(
  r : Double,
  z : Double,
  a0 : Double,
  turn : Double,
) -> (Double) -> @values.Vec3 {
  t => {
    let a = a0 + turn * T_TAU * t
    v3(r * @det.cos(a), r * @det.sin(a), z)
  }
}

///|
fn ring(r : Double, z : Double, a0 : Double, turn : Double) -> NetworkCurve {
  curve_of(ring_fn(r, z, a0, turn))
}

///|
fn quarter_ring(r : Double, z : Double) -> NetworkCurve {
  jointed(ring_fn(r, z, 0.0, 1.0), [0.25, 0.5, 0.75])
}

///|
fn generators(
  r0 : Double,
  r1 : Double,
  h : Double,
  at : Array[Double],
) -> Array[NetworkCurve] {
  at.map(d => {
    let a = deg(d)
    line(
      v3(r0 * @det.cos(a), r0 * @det.sin(a), 0.0),
      v3(r1 * @det.cos(a), r1 * @det.sin(a), h),
    )
  })
}

///|
fn off_frustum(
  s : NetSurface,
  r0 : Double,
  r1 : Double,
  h : Double,
) -> Double raise {
  let mut worst = 0.0
  for p in grid(s, 64) {
    let want = r0 + (r1 - r0) * p.z / h
    worst = fmax(worst, (@det.hypot(p.x, p.y) - want).abs())
    worst = fmax(worst, fmax(fmax(-p.z, p.z - h), 0.0))
  }
  worst
}

///|
fn closes_round_in_u(s : NetSurface) -> Unit raise {
  let (du, dv) = domain(s)
  for k in 0..<=10 {
    let w = part(dv, share(k, 10))
    let a = derivs(s, du.0, w, (2, 0))
    let b = derivs(s, du.1, w, (2, 0))
    for order in 0..<=2 {
      let x = a[order][0]
      let y = b[order][0]
      let scale = 1.0 + x.len()
      assert_true(
        x.dist(y) <= 1.0e-9 * scale,
        msg="order \{order} at v = \{w}: \{x.dist(y)}",
      )
    }
  }
}

///|
fn near_area(s : NetSurface, want : Double) -> Unit raise {
  let got = area(s, 128)
  assert_true((got - want).abs() < 1.0e-4 * want, msg="\{got} for \{want}")
}

///|
/// The plane z = 0 seen across y.
fn flat_face(_at : @values.Vec3) -> FaceFrame? {
  flat_face_to(v3(0.0, 1.0, 0.0))
}

///|
fn flat_face_to(outward : @values.Vec3) -> FaceFrame? {
  Some({ normal: v3(0.0, 0.0, 1.0), outward, form: (0.0, 0.0, 0.0), })
}

///|
/// The edge along x of the plane z = 0.
fn flat_edge(continuity : Continuity, strength : Double) -> NetworkCurve {
  conditioned_curve(
    t => v3(10.0 * t, 0.0, 0.0),
    continuity,
    strength,
    flat_face,
  )
}

///|
/// The cylinder of radius `r` round the x axis.
fn cylinder_face(r : Double) -> (@values.Vec3) -> FaceFrame? {
  p => {
    match unit(v3(0.0, p.y, p.z)) {
      Some(normal) =>
        Some({ normal, outward: v3(0.0, 0.0, 1.0), form: (0.0, 0.0, -1.0 / r), })
      None => None
    }
  }
}

///|
/// The first and second differences across the first side.
fn deriv_v(
  s : NetSurface,
  u : Double,
  h : Double,
) -> (@values.Vec3, @values.Vec3) raise {
  let f = Array::makei(4, k => eval(s, u, k.to_double() * h))
  (
    (f[0].scale(-3.0) + f[1].scale(4.0) - f[2]).over(2.0 * h),
    (f[0].scale(2.0) - f[1].scale(5.0) + f[2].scale(4.0) - f[3]).over(h * h),
  )
}

///|
/// The slope along u, and the slope and second derivative along v.
fn partials_v(
  s : NetSurface,
  u : Double,
  w : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise {
  let d = derivs(s, u, w, (1, 2))
  (d[1][0], d[0][1], d[0][2])
}

///|
/// The degrees between the surface's normal and `n`.
fn normal_off(
  s : NetSurface,
  u : Double,
  w : Double,
  n : @values.Vec3,
) -> Double raise {
  let d = derivs(s, u, w, (1, 1))
  let m = d[1][0].cross(d[0][1])
  degrees(@det.asin(m.cross(n).len() / (m.len() * n.len())))
}

///|
fn unit_of(v : @values.Vec3) -> @values.Vec3 {
  unit(v).unwrap()
}

///|
/// The least of |S_u x S_v| / |S_u|, and whether the normal never turns over between samples.
fn least_normal(s : NetSurface) -> (Double, Bool) raise {
  let (du, dv) = domain(s)
  let mut least = @double.infinity
  let mut steady = true
  for i in 0..<=20 {
    let u = part(du, share(i, 20))
    let mut last : @values.Vec3? = None
    for j in 0..<=800 {
      let (su, sv, _) = partials_v(s, u, part(dv, share(j, 800)))
      let n = su.cross(sv)
      least = fmin(least, n.len() / su.len())
      if last is Some(m) {
        steady = steady && m.dot(n) > 0.0
      }
      last = Some(n)
    }
  }
  (least, steady)
}

///|
/// The least slope across the surface along the step from its first side to its last.
fn least_along_step(s : NetSurface) -> Double raise {
  let (du, dv) = domain(s)
  let mut least = @double.infinity
  for i in 0..<=20 {
    let u = part(du, share(i, 20))
    let step = unit_of(eval(s, u, dv.1) - eval(s, u, dv.0))
    for j in 0..<=800 {
      least = fmin(least, partials_v(s, u, part(dv, share(j, 800))).1.dot(step))
    }
  }
  least
}

///|
fn spans(knots : Array[Double]) -> Int32 {
  let mut n = 0
  for i in 1..<knots.length() {
    if knots[i] > knots[i - 1] {
      n = n + 1
    }
  }
  n
}

///|
fn narrowest(knots : Array[Double]) -> Double {
  let mut least = @double.infinity
  for i in 1..<knots.length() {
    let d = knots[i] - knots[i - 1]
    if d > 0.0 {
      least = fmin(least, d)
    }
  }
  least
}

///|
fn knot_near(knots : Array[Double], x : Double) -> Double {
  let k = least_index(knots.length(), i => (knots[i] - x).abs()).unwrap()
  knots[k]
}

///|
fn where_reaches(
  lo : Double,
  hi : Double,
  target : Double,
  f : (Double) -> Double raise,
) -> Double raise {
  let mut lo = lo
  let mut hi = hi
  for _ in 0..<80 {
    let mid = (lo + hi) / 2.0
    if f(mid) < target {
      lo = mid
    } else {
      hi = mid
    }
  }
  (lo + hi) / 2.0
}

///|
/// How far a line of the surface strays by `off`: at the fit's own samples, and at 400 between.
fn iso_off_by(
  knots : Array[Double],
  at : (Double) -> @values.Vec3 raise,
  off : (@values.Vec3) -> Double,
) -> (Double, Double) raise {
  let mut samples = 0.0
  for i in 1..<knots.length() {
    if knots[i] > knots[i - 1] {
      for q in sample_at {
        samples = fmax(
          samples,
          off(at(knots[i - 1] + (knots[i] - knots[i - 1]) * q)),
        )
      }
    }
  }
  let lo = knots[0]
  let hi = knots[knots.length() - 1]
  let mut dense = 0.0
  for k in 0..<=400 {
    dense = fmax(dense, off(at(lo + (hi - lo) * share(k, 400))))
  }
  (samples, dense)
}

///|
fn iso_off(
  knots : Array[Double],
  at : (Double) -> @values.Vec3 raise,
  c : (Double) -> @values.Vec3,
) -> (Double, Double) raise {
  iso_off_by(knots, at, p => dist_to(p, c))
}

///|
fn off_curve(p : @values.Vec3, f : (Double) -> @values.Vec3) -> Double {
  let n = 4000
  let d = (t : Double) => f(t).dist(p)
  let k = least_index(n + 1, i => d(share(i, n))).unwrap()
  let mut lo = fmax(k.to_double() - 1.0, 0.0) / n.to_double()
  let mut hi = fmin(k.to_double() + 1.0, n.to_double()) / n.to_double()
  let g = (5.0.sqrt() - 1.0) / 2.0
  for _ in 0..<60 {
    let a = hi - g * (hi - lo)
    let b = lo + g * (hi - lo)
    if d(a) < d(b) {
      hi = b
    } else {
      lo = a
    }
  }
  d((lo + hi) / 2.0)
}

///|
fn iso_off_exact(
  knots : Array[Double],
  at : (Double) -> @values.Vec3 raise,
  c : (Double) -> @values.Vec3,
) -> (Double, Double) raise {
  iso_off_by(knots, at, p => off_curve(p, c))
}

///|
fn worst_of(offs : Array[(Double, Double)]) -> (Double, Double) {
  offs.fold(init=(0.0, 0.0), (w, o) => (fmax(w.0, o.0), fmax(w.1, o.1)))
}

///|
/// The curves `a` and `b` are the first and last sides across v, within the tolerance.
fn lofted_within(
  s : NetSurface,
  a : (Double) -> @values.Vec3,
  b : (Double) -> @values.Vec3,
  fit : Double,
  note : String,
) -> Unit raise {
  let (_, dv) = domain(s)
  let off = worst_of([
    iso_off_exact(s.u_knots, u => eval(s, u, dv.0), a),
    iso_off_exact(s.u_knots, u => eval(s, u, dv.1), b),
  ])
  assert_true(
    off.0 <= fit && off.1 <= fit * 16.0 / 9.0,
    msg="\{note}: curves off by \{off.0}, \{off.1}",
  )
}
