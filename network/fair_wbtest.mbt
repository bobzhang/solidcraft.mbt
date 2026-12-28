// The tests of crates/kernel-solidcore/src/fair.rs; those of a body's faces are with the step.

///|
fn even_knots(spans : Int32, degree : Int32) -> Array[Double] {
  Array::makei(spans + 2 * degree + 1, i => {
    Int32::min(Int32::max(i - degree, 0), spans).to_double()
  })
}

///|
fn knot_average(knots : Array[Double], degree : Int32, i : Int32) -> Double {
  let mut sum = 0.0
  for r in 1..<=degree {
    sum += knots[i + r]
  }
  sum / degree.to_double()
}

///|
fn affine_curve(
  knots : Array[Double],
  degree : Int32,
  a : Array[Double],
  b : Array[Double],
) -> Array[Array[Double]] {
  Array::makei(knots.length() - degree - 1, i => {
    Array::makei(a.length(), c => a[c] + b[c] * knot_average(knots, degree, i))
  })
}

///|
/// `points[i][j]` of the plane `a + b u + c v`.
fn planar_net(
  ku : Array[Double],
  kv : Array[Double],
  degree : (Int32, Int32),
  a : (Double, Double, Double),
  b : (Double, Double, Double),
  c : (Double, Double, Double),
) -> Array[Array[@geom.HPoint]] {
  Array::makei(ku.length() - degree.0 - 1, i => {
    Array::makei(kv.length() - degree.1 - 1, j => {
      let (x, y) = (
        knot_average(ku, degree.0, i),
        knot_average(kv, degree.1, j),
      )
      (
        {
          x: a.0 + b.0 * x + c.0 * y,
          y: a.1 + b.1 * x + c.1 * y,
          z: a.2 + b.2 * x + c.2 * y,
          w: 1.0,
        } : @geom.HPoint)
    })
  })
}

///|
fn raised_by(
  net : Array[Array[@geom.HPoint]],
  bumps : Array[(Int32, Int32, Double)],
) -> Array[Array[@geom.HPoint]] {
  let out = net.map(r => r.copy())
  for b in bumps {
    let p = out[b.0][b.1]
    out[b.0][b.1] = { ..p, z: p.z + b.2 * p.w, }
  }
  out
}

///|
fn apart_flat(a : Array[Double], b : Array[Double]) -> Double {
  fair_dist(a, 0, b, 0, a.length())
}

///|
fn apart_net(
  a : Array[Array[@geom.HPoint]],
  b : Array[Array[@geom.HPoint]],
) -> Double {
  let mut most = 0.0
  for i, r in a {
    for j, p in r {
      let q = b[i][j]
      most = fmax(
        most,
        apart_flat([p.x / p.w, p.y / p.w, p.z / p.w], [
          q.x / q.w,
          q.y / q.w,
          q.z / q.w,
        ]),
      )
    }
  }
  most
}

///|
fn curve_point(
  degree : Int32,
  knots : Array[Double],
  ctrl : Array[Array[Double]],
  t : Double,
) -> Array[Double] {
  let n = ctrl.length()
  let side : @nurbs.Side = if t >= knots[n] { Left } else { Right }
  let out = Array::make(ctrl[0].length(), 0.0)
  for i, c in ctrl {
    let b = @nurbs.local_basis(knots[i:i + degree + 2], t, side, 0)[0]
    for k in 0..<out.length() {
      out[k] += b * c[k]
    }
  }
  out
}

///|
let uneven : Array[Double] = [
  0.0, 0.0, 0.0, 0.0, 1.0, 3.0, 5.0, 9.0, 9.0, 9.0, 9.0,
]

///|
fn falls(trace : Array[Double]) -> Bool {
  Array::makei(Int32::max(trace.length() - 1, 0), i => i).all(i => {
    trace[i + 1] < trace[i]
  })
}

///|
test "a_perturbed_curve_is_faired_back_to_its_smooth_shape_and_its_ends_stay_put" {
  let (a, b) = ([-20.0, 5.0, 1.5], [4.0, -2.5, 3.0])
  let smooth = affine_curve(uneven, 3, a, b)
  let rough = smooth.map(p => p.copy())
  rough[2] = [rough[2][0] + 1.5, rough[2][1] - 2.0, rough[2][2] + 3.0]
  rough[3][2] += 2.5
  rough[4][0] -= 1.25
  rough[5][1] += 1.75
  let mut far = 0.0
  for i in 0..<smooth.length() {
    far = fmax(far, apart_flat(rough[i], smooth[i]))
  }
  let (ctrl, report) = fair_curve(
    3,
    uneven,
    rough,
    FairOptions::new(1.0, 8L, false, 100.0),
  )
  assert_eq(ctrl[0], rough[0])
  assert_eq(ctrl[6], rough[6])
  let mut near = 0.0
  for i in 1..<6 {
    near = fmax(near, apart_flat(ctrl[i], smooth[i]))
  }
  assert_true(near < 1.0e-6 && near < far * 1.0e-6)
  assert_true(report.energy_before > 1.0e-3)
  assert_true(report.energy_after < 1.0e-9 * report.energy_before)
  assert_true(falls(report.energy_trace))
  assert_true(
    report.movement <= 100.0 && (report.movement - far).abs() < 1.0e-9,
  )
  for k in 0..<=32 {
    let t = 9.0 * k.to_double() / 32.0
    let want = Array::makei(3, c => a[c] + b[c] * t)
    assert_true(apart_flat(curve_point(3, uneven, ctrl, t), want) < 1.0e-6)
  }
}

///|
test "a_half_strength_run_walks_to_the_same_shape_over_its_iterations" {
  let smooth = affine_curve(uneven, 3, [-20.0, 5.0, 1.5], [4.0, -2.5, 3.0])
  let rough = smooth.map(p => p.copy())
  rough[2][2] += 4.0
  rough[3][0] += 2.0
  let (ctrl, report) = fair_curve(
    3,
    uneven,
    rough,
    FairOptions::new(0.5, 40L, false, 100.0),
  )
  assert_true(report.energy_trace.length() > 4)
  assert_true(falls(report.energy_trace))
  assert_true(report.energy_after < 1.0e-9 * report.energy_before)
  assert_eq(ctrl[0], rough[0])
  assert_eq(ctrl[6], rough[6])
  assert_true(apart_flat(ctrl[3], smooth[3]) < 1.0e-6)
}

///|
test "the_faired_curve_stays_within_the_tolerance_of_the_design" {
  let knots = even_knots(3, 3)
  let smooth = affine_curve(knots, 3, [0.0, 0.0, 0.0], [30.0, 8.0, 0.0])
  let rough = smooth.map(p => p.copy())
  for
    x in [
      (1, [1.0, -2.0, 4.0]),
      (2, [-3.0, 2.0, -6.0]),
      (3, [2.0, -1.0, 5.0]),
      (4, [-2.0, 3.0, -4.0]),
    ] {
    for c in 0..<3 {
      rough[x.0][c] += x.1[c]
    }
  }
  let tolerance = 0.75
  let (ctrl, report) = fair_curve(
    3,
    knots,
    rough,
    FairOptions::new(1.0, 12L, false, tolerance),
  )
  for k in 0..<=64 {
    let t = 3.0 * k.to_double() / 64.0
    let off = apart_flat(
      curve_point(3, knots, ctrl, t),
      curve_point(3, knots, rough, t),
    )
    assert_true(off <= tolerance * (1.0 + 1.0e-9))
  }
  assert_true(report.movement <= tolerance)
  assert_true(report.energy_after < report.energy_before)
  let mut before = 0.0
  let mut after = 0.0
  for i in 0..<6 {
    before = fmax(before, apart_flat(rough[i], smooth[i]))
    after = fmax(after, apart_flat(ctrl[i], smooth[i]))
  }
  assert_true(after < before)
  assert_eq(ctrl[0], rough[0])
  assert_eq(ctrl[5], rough[5])
}

///|
test "a_sketch_curve_of_two_dimensions_fairs_the_same_way" {
  let knots = even_knots(4, 2)
  let smooth = affine_curve(knots, 2, [0.0, 0.0], [10.0, 2.0])
  let rough = smooth.map(p => p.copy())
  rough[2] = [rough[2][0] + 1.0, rough[2][1] - 2.0]
  rough[3][1] += 1.5
  let (ctrl, report) = fair_curve(
    2,
    knots,
    rough,
    FairOptions::new(1.0, 10L, false, 50.0),
  )
  assert_eq(ctrl[0], rough[0])
  assert_eq(ctrl[5], rough[5])
  assert_true(
    report.energy_after >= 0.0 &&
    report.energy_after < 1.0e-9 * report.energy_before,
  )
  for i in 1..<5 {
    assert_true(apart_flat(ctrl[i], smooth[i]) < 1.0e-6)
  }
}

///|
/// Whether every point of the `keep` outer layers is the same bits in both nets.
fn layers_held(
  a : Array[Array[@geom.HPoint]],
  b : Array[Array[@geom.HPoint]],
  keep : Int32,
) -> Bool {
  let (cu, cv) = (a.length(), a[0].length())
  for i in 0..<cu {
    for j in 0..<cv {
      if i < keep || i + keep >= cu || j < keep || j + keep >= cv {
        let (p, q) = (a[i][j], b[i][j])
        if p.x != q.x || p.y != q.y || p.z != q.z || p.w != q.w {
          return false
        }
      }
    }
  }
  true
}

///|
test "a_perturbed_net_is_faired_back_to_its_plane_with_its_boundary_rows_held" {
  let (ku, kv) = (even_knots(3, 3), even_knots(4, 3))
  let smooth = planar_net(
    ku,
    kv,
    (3, 3),
    (1.0, -2.0, 4.0),
    (2.0, 0.5, -0.25),
    (-0.5, 1.5, 0.75),
  )
  let rough = raised_by(smooth, [
    (2, 2, 3.0),
    (3, 3, -2.5),
    (1, 4, 1.5),
    (4, 5, -1.0),
  ])
  let (net, report) = fair_net(
    (3, 3),
    (ku, kv),
    rough,
    FairOptions::new(1.0, 6L, false, 100.0),
  )
  assert_true(layers_held(net, rough, 1))
  assert_true(apart_net(net, smooth) < 1.0e-6)
  assert_true(report.energy_after < 1.0e-9 * report.energy_before)
  assert_true(falls(report.energy_trace))
  let inner = raised_by(smooth, [
    (2, 2, 3.0),
    (3, 3, -2.5),
    (2, 3, 1.5),
    (3, 2, -1.0),
  ])
  let (net, report) = fair_net(
    (3, 3),
    (ku, kv),
    inner,
    FairOptions::new(1.0, 6L, true, 100.0),
  )
  assert_true(layers_held(net, inner, 2))
  assert_true(
    apart_net(net, smooth) < 1.0e-6 &&
    report.energy_after < report.energy_before,
  )
}

///|
/// The point of a rational surface.
fn net_point(
  degree : (Int32, Int32),
  knots : (Array[Double], Array[Double]),
  net : Array[Array[@geom.HPoint]],
  u : Double,
  v : Double,
) -> Array[Double] {
  let (cu, cv) = (net.length(), net[0].length())
  let basis = (k : Array[Double], p : Int32, n : Int32, t : Double) => {
    let side : @nurbs.Side = if t >= k[n] { Left } else { Right }
    Array::makei(n, i => @nurbs.local_basis(k[i:i + p + 2], t, side, 0)[0])
  }
  let (bu, bv) = (
    basis(knots.0, degree.0, cu, u),
    basis(knots.1, degree.1, cv, v),
  )
  let sum = [0.0, 0.0, 0.0, 0.0]
  for i in 0..<cu {
    for j in 0..<cv {
      let (b, p) = (bu[i] * bv[j], net[i][j])
      sum[0] += b * p.x
      sum[1] += b * p.y
      sum[2] += b * p.z
      sum[3] += b * p.w
    }
  }
  [sum[0] / sum[3], sum[1] / sum[3], sum[2] / sum[3]]
}

///|
fn weighted(
  net : Array[Array[@geom.HPoint]],
  w : (Int32) -> Double,
) -> Array[Array[@geom.HPoint]] {
  net.mapi((i, r) => {
    r.mapi((j, p) => {
      let w = w(j * net.length() + i)
      ({ x: p.x * w, y: p.y * w, z: p.z * w, w, } : @geom.HPoint)
    })
  })
}

///|
test "a_faired_geom_surface_stays_within_the_tolerance_of_the_design_and_keeps_its_weights" {
  let k = even_knots(3, 3)
  let smooth = planar_net(
    k,
    k,
    (3, 3),
    (0.0, 0.0, 0.0),
    (20.0, 0.0, 0.0),
    (0.0, 15.0, 0.0),
  )
  let w = (i : Int32) => 0.5 + (i % 5).to_double() * 0.25
  let rough = weighted(
    raised_by(smooth, [(2, 2, 4.0), (3, 3, -3.0), (1, 2, 2.0)]),
    w,
  )
  let tolerance = 0.5
  let (net, report) = fair_net(
    (3, 3),
    (k, k),
    rough,
    FairOptions::new(1.0, 8L, false, tolerance),
  )
  for i in 0..<net.length() {
    for j in 0..<net[0].length() {
      assert_eq(net[i][j].w, rough[i][j].w)
    }
  }
  assert_true(layers_held(net, rough, 1))
  for a in 0..<=24 {
    for b in 0..<=24 {
      let (u, v) = (a.to_double() / 8.0, b.to_double() / 8.0)
      let off = apart_flat(
        net_point((3, 3), (k, k), rough, u, v),
        net_point((3, 3), (k, k), net, u, v),
      )
      assert_true(off <= tolerance * (1.0 + 1.0e-9))
    }
  }
  assert_true(report.movement <= tolerance)
  assert_true(report.energy_after < report.energy_before)
  assert_true(apart_net(net, smooth) < apart_net(rough, smooth))
}

///|
test "a_rational_surface_fairs_with_its_boundary_and_tolerance_intact" {
  let k = even_knots(3, 3)
  let smooth = planar_net(
    k,
    k,
    (3, 3),
    (0.0, 0.0, 0.0),
    (20.0, 0.0, 0.0),
    (0.0, 15.0, 0.0),
  )
  let rough = weighted(raised_by(smooth, [(3, 2, 6.0)]), i => {
    0.75 + (i % 3).to_double() * 0.5
  })
  let (net, report) = fair_net(
    (3, 3),
    (k, k),
    rough,
    FairOptions::new(1.0, 6L, false, 0.5),
  )
  assert_true(
    report.movement <= 0.5 && report.energy_after < report.energy_before,
  )
  assert_true(layers_held(net, rough, 1))
  for i in 0..<net.length() {
    for j in 0..<net[0].length() {
      assert_eq(net[i][j].w, rough[i][j].w)
    }
  }
}

///|
/// What a run refuses with: its text, and whether it is for size.
fn fair_refusal(run : () -> Unit raise FairError) -> (String, Bool) raise {
  try run() catch {
    FairInvalid(m) => (m, false)
    FairTooLarge(m) => (m, true)
  } noraise {
    _ => fail("not refused")
  }
}

///|
test "hostile_fairing_inputs_are_refused" {
  let knots = even_knots(3, 3)
  let ctrl = affine_curve(knots, 3, [0.0, 0.0, 0.0], [10.0, 4.0, 2.0])
  let ok = FairOptions::new(1.0, 4L, false, 10.0)
  let nan = @double.not_a_number
  let inf = @double.infinity
  for s in [0.0, -0.25, 1.000001, nan, inf] {
    ignore(fair_refusal(() => ignore(FairOptions::new(s, 4L, false, 10.0))))
  }
  for n in [0L, MAX_FAIR_ITERATIONS + 1L, 9223372036854775807L] {
    ignore(fair_refusal(() => ignore(FairOptions::new(1.0, n, false, 10.0))))
  }
  for t in [0.0, -1.0, nan, inf] {
    ignore(fair_refusal(() => ignore(FairOptions::new(1.0, 4L, false, t))))
  }
  let refused = (
    degree : Int32,
    knots : Array[Double],
    ctrl : Array[Array[Double]],
  ) => fair_refusal(() => ignore(fair_curve(degree, knots, ctrl, ok)))
  for bad in [nan, inf, -inf] {
    let c = ctrl.map(p => p.copy())
    c[2][1] = bad
    ignore(refused(3, knots, c))
  }
  ignore(refused(3, knots[:9].to_owned(), ctrl))
  ignore(refused(3, [0.0, 0.0, 0.0, 0.0, 2.0, 1.0, 3.0, 4.0, 4.0, 4.0], ctrl))
  ignore(refused(3, Array::make(knots.length(), nan), ctrl))
  ignore(refused(9, knots, ctrl))
  let triangle = [[0.0, 0.0, 0.0], [5.0, 2.0, 0.0], [10.0, 0.0, 1.0]]
  assert_true(
    refused(2, [0.0, 0.0, 0.0, 1.0, 1.0, 1.0], triangle).0.contains(
      "at least two interior",
    ),
  )
  let point : @geom.HPoint = { x: 0.0, y: 0.0, z: 0.0, w: 1.0, }
  let line = [0.0, 0.0, 1.0, 1.0]
  let huge = Array::make(129, Array::make(129, point))
  assert_true(
    fair_refusal(() => ignore(fair_net((1, 1), (line, line), huge, ok))).1,
  )
  let odd = [0.0, 0.0, 0.0, 0.0, 0.5, 0.5, 0.5, 1.0, 1.0, 1.0]
  let six = Array::makei(6, i => [i.to_double(), 0.0, 1.0])
  assert_true(refused(3, odd, six).0.contains("singular"))
}

///|
/// The original's `fair_net` refuses a net all of whose points are held, and its faces' caller
/// leaves such a net alone (`held_face`), as this one does itself.
test "a_face_whose_edges_hold_its_whole_net_is_left_as_it_is" {
  let k = even_knots(1, 3)
  let net = raised_by(
    planar_net(
      k,
      k,
      (3, 3),
      (0.0, 0.0, 0.0),
      (20.0, 0.0, 0.0),
      (0.0, 15.0, 0.0),
    ),
    [(1, 1, 2.0)],
  )
  let (same, report) = fair_net(
    (3, 3),
    (k, k),
    net,
    FairOptions::new(1.0, 10L, true, 1.0),
  )
  assert_true(layers_held(same, net, 2))
  assert_true(report.steps == 0 && report.movement == 0.0)
  assert_true(
    report.energy_before > 0.0 && report.energy_after == report.energy_before,
  )
}

///|
test "a_small_quadratic_net_and_a_quintic_curve_fair_the_same_way" {
  let k = even_knots(3, 2)
  let smooth = planar_net(
    k,
    k,
    (2, 2),
    (0.0, 0.0, 0.0),
    (12.0, 1.0, 0.0),
    (-2.0, 9.0, 0.0),
  )
  let rough = raised_by(smooth, [
    (1, 2, 2.5),
    (2, 2, -1.5),
    (3, 3, 3.0),
    (2, 1, -2.0),
  ])
  let (net, report) = fair_net(
    (2, 2),
    (k, k),
    rough,
    FairOptions::new(1.0, 8L, false, 100.0),
  )
  assert_true(
    apart_net(net, smooth) < 1.0e-6 &&
    report.energy_after < 1.0e-9 * report.energy_before,
  )
  assert_true(layers_held(net, rough, 1))
  let knots = even_knots(3, 5)
  let smooth = affine_curve(knots, 5, [-10.0, 0.0, 2.0], [6.0, 4.0, -1.0])
  let rough = smooth.map(p => p.copy())
  rough[3][1] += 3.0
  rough[4][2] -= 2.0
  let (ctrl, report) = fair_curve(
    5,
    knots,
    rough,
    FairOptions::new(1.0, 8L, false, 100.0),
  )
  for i in 1..<(smooth.length() - 1) {
    assert_true(apart_flat(ctrl[i], smooth[i]) < 1.0e-6)
  }
  assert_true(report.energy_after < 1.0e-9 * report.energy_before)
  assert_eq(ctrl[0], rough[0])
  assert_eq(ctrl[rough.length() - 1], rough[rough.length() - 1])
}

///|
test "a_net_of_degree_one_across_fairs_along_its_curved_direction_only" {
  let (ku, kv) = (even_knots(3, 3), [0.0, 0.0, 1.0, 2.0, 2.0])
  let smooth = planar_net(
    ku,
    kv,
    (3, 1),
    (0.0, 0.0, 0.0),
    (30.0, 0.0, 0.0),
    (0.0, 20.0, 4.0),
  )
  let rough = raised_by(smooth, [(2, 1, 2.0), (3, 1, -1.0)])
  let (net, report) = fair_net(
    (3, 1),
    (ku, kv),
    rough,
    FairOptions::new(1.0, 8L, false, 100.0),
  )
  assert_true(
    apart_net(net, smooth) < 1.0e-6 &&
    report.energy_after < 1.0e-9 * report.energy_before,
  )
  assert_true(layers_held(net, rough, 1))
}

///|
test "an_already_fair_curve_is_left_where_it_is" {
  let knots = even_knots(4, 3)
  let smooth = affine_curve(knots, 3, [1.0, 2.0, 3.0], [5.0, -1.0, 0.5])
  let (ctrl, report) = fair_curve(
    3,
    knots,
    smooth,
    FairOptions::new(1.0, 20L, false, 10.0),
  )
  assert_true(report.energy_after <= report.energy_before)
  assert_true(report.energy_after >= 0.0)
  assert_true(report.movement < 1.0e-9)
  for i, p in smooth {
    assert_true(apart_flat(ctrl[i], p) < 1.0e-9)
  }
}
