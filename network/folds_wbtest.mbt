// The tests of solidcore/crates/solidcore-kernel/src/nurbs/network.rs on strengths that fold a
// surface, on curves inside strong sides, and on how the curves are fitted. (Cancelling is not
// ported, so `the_fold_check_is_bounded_and_cancellable` is only its bound here.)

///|
fn plane_edge(y : Double, toward : Double, strength : Double) -> NetworkCurve {
  let out = if toward > y { 1.0 } else { -1.0 }
  conditioned_curve(t => v3(10.0 * t, y, 0.0), G1, strength, _ => {
    flat_face_to(v3(0.0, out, 0.0))
  })
}

///|
/// The line y = `y`, z = `z` for x from 0 to 10.
fn row_at(y : Double, z : Double) -> NetworkCurve {
  line(v3(0.0, y, z), v3(10.0, y, z))
}

///|
/// The strength refused and the largest that fits, of a fold that names `curve`.
fn fold_of(r : Refusal, curve : CurveId) -> (Double, Double) raise {
  match r {
    StrengthFolds(curve=c, strength~, largest~) if c == curve =>
      (strength, largest)
    other => fail("not a fold of the curve: \{@debug.to_string(other)}")
  }
}

///|
fn least_on_segment(p0 : @values.Vec3, p1 : @values.Vec3) -> Double {
  let e = p1 - p0
  let w = clamp(-p0.dot(e) / e.dot(e), 0.0, 1.0)
  (p0 + e.scale(w)).len()
}

///|
test "a_strength_that_would_fold_a_loft_is_refused" {
  let loft = (sigma : Double) => {
    [plane_edge(0.0, 10.0, sigma), row_at(10.0, 0.0)]
  }
  let least = least_along_step(built(loft(1.9), []))
  assert_true((least - 1.0).abs() < 1.0e-6, msg="\{least}")
  for sigma in [2.0, 2.5, 3.0] {
    let (strength, largest) = fold_of(refused(loft(sigma), []), u_id(0))
    assert_true(
      strength == sigma && largest < 2.0 && largest > 2.0 - 2.0e-3,
      msg="\{largest}",
    )
  }
}

///|
test "a_section_that_overhangs_its_neighbour_builds" {
  let loft = (degrees : Double, sigma : Double) => {
    let h = 10.0 * @det.tan(deg(degrees))
    built([plane_edge(0.0, 10.0, sigma), row_at(10.0, h)], [])
  }
  let h = 10.0 * @det.tan(deg(5.0))
  let len = (100.0 + h * h).sqrt()
  let least = least_along_step(loft(5.0, 2.0))
  let want = len * (2.0 - 2.0 * 10.0 / len)
  assert_true((least - want).abs() < 1.0e-6, msg="\{least} vs \{want}")
  for it in [(5.0, 2.1), (5.0, 3.0), (30.0, 3.0)] {
    let (degrees, sigma) = it
    let h = 10.0 * @det.tan(deg(degrees))
    let l = (100.0 + h * h).sqrt()
    let want = least_on_segment(
      v3(0.0, sigma * l, 0.0),
      v3(0.0, 20.0 - sigma * l, 2.0 * h),
    )
    let s = loft(degrees, sigma)
    let (least, steady) = least_normal(s)
    assert_true(
      least > want * (1.0 - 1.0e-6) && least < want + 1.0e-3 && steady,
      msg="\{degrees}°, strength \{sigma}: \{least} vs \{want}",
    )
    if degrees == 30.0 {
      let (du, dv) = domain(s)
      let normal = (w : Double) => {
        let (su, sv, _) = partials_v(s, du.0, w)
        su.cross(sv)
      }
      assert_true(normal(dv.0).dot(normal(dv.1)) < 0.0, msg="past 90°")
    }
  }
}

///|
test "both_ends_and_three_curves_fold_at_three" {
  let both = (a : Double, b : Double) => {
    [plane_edge(0.0, 10.0, a), plane_edge(10.0, 0.0, b)]
  }
  let (_, largest) = fold_of(refused(both(3.0, 3.0), []), u_id(0))
  assert_true(largest < 3.0 && largest > 3.0 - 3.0e-3, msg="\{largest}")
  let least = least_along_step(built(both(3.0, 2.9), []))
  assert_true(least > 0.0, msg="3 and 2.9: \{least}")
  let three = (sigma : Double) => {
    [plane_edge(0.0, 10.0, sigma), row_at(5.0, 0.0), row_at(10.0, 0.0)]
  }
  let (_, largest) = fold_of(refused(three(3.0), []), u_id(0))
  assert_true(largest < 3.0 && largest > 3.0 - 3.0e-3, msg="\{largest}")
  let least = least_along_step(built(three(2.9), []))
  assert_true((least - 0.5).abs() < 1.0e-6, msg="\{least}")
}

///|
test "crossing_curves_carry_the_section_past_the_operator" {
  let sides = () => {
    [
      line(nought, v3(0.0, 10.0, 0.0)),
      line(v3(10.0, 0.0, 0.0), v3(10.0, 10.0, 0.0)),
    ]
  }
  let s = built([plane_edge(0.0, 10.0, 3.0), row_at(10.0, 0.0)], sides())
  let least = least_along_step(s)
  assert_true((least - 10.0 / 3.0).abs() < 1.0e-3, msg="\{least}")
  let (strength, largest) = fold_of(
    refused([plane_edge(0.0, 10.0, 3.0), plane_edge(10.0, 0.0, 3.0)], sides()),
    u_id(0),
  )
  assert_true(
    strength == 3.0 && largest < MAX_STRENGTH && largest > MAX_STRENGTH - 3.0e-3,
    msg="\{largest}",
  )
}

///|
test "crossing_curves_moved_onto_their_crossings_keep_moving_at_three" {
  let s = built_at(
    [plane_edge(0.0, 10.0, 3.0), plane_edge(10.0, 0.0, 3.0)],
    [
      line(v3(0.0, 0.008, 0.0), v3(0.0, 9.992, 0.0)),
      line(v3(10.0, 0.008, 0.0), v3(10.0, 9.992, 0.0)),
    ],
    { cross: 0.01, fit: 1.0e-5, },
    "moved crossings",
  )
  let (least, steady) = least_normal(s)
  assert_true((least - 0.008).abs() < 1.0e-6 && steady, msg="\{least}")
}

///|
test "a_fold_past_the_first_neighbour_is_refused" {
  let loft = (sigma : Double) => {
    [plane_edge(0.0, 10.0, sigma), row_at(2.5, 0.0), row_at(10.0, 0.0)]
  }
  let (strength, largest) = fold_of(refused(loft(2.0), []), u_id(0))
  let fold = 25.0 / 13.0
  assert_true(
    strength == 2.0 && largest < fold && largest > fold - 1.0e-3,
    msg="\{largest}",
  )
  let least = least_along_step(built(loft(1.9), []))
  assert_true(least > 0.25 && least < 0.25 + 1.0e-4, msg="\{least}")
}

///|
test "the_fold_check_is_bounded" {
  let loft = [plane_edge(0.0, 10.0, 3.0), row_at(10.0, 0.0)]
  let r = try surface_within(loft, [], test_tol, 0) catch {
    NoSurface(r) => Some(r)
    Fault(_) => None
  } noraise {
    _ => None
  }
  assert_true(
    r is Some(StrengthNotProved(curve~, strength=3.0, largest=1.0)) &&
    curve == u_id(0),
  )
}

///|
test "a_strength_on_the_far_curve" {
  let loft = (sigma : Double) => {
    [row_at(0.0, 5.0), plane_edge(10.0, 0.0, sigma)]
  }
  let l = 125.0.sqrt()
  for sigma in [0.5, 2.0, 3.0] {
    let s = built(loft(sigma), [])
    let (du, dv) = domain(s)
    for k in 0..<=10 {
      let d = partials_v(s, part(du, share(k, 10)), dv.1).1
      assert_true(
        d.dist(v3(0.0, sigma * l, 0.0)) < 1.0e-9,
        msg="strength \{sigma}",
      )
    }
  }
  let want = least_on_segment(
    v3(0.0, 20.0 - 3.0 * l, -10.0),
    v3(0.0, 3.0 * l, 0.0),
  )
  let (least, steady) = least_normal(built(loft(3.0), []))
  assert_true(
    least > want * (1.0 - 1.0e-6) && least < want + 1.0e-3 && steady,
    msg="\{least} vs \{want}",
  )
}

///|
test "a_strength_on_a_single_conditioned_curve" {
  let net = (sigma : Double) => {
    built([plane_edge(0.0, 10.0, sigma)], [
      line(nought, v3(0.0, 10.0, 0.0)),
      line(v3(10.0, 0.0, 0.0), v3(12.0, 10.0, 0.0)),
    ])
  }
  let one = net(1.0)
  let (du, dv) = domain(one)
  for sigma in [0.5, 2.0, 3.0] {
    let s = net(sigma)
    for k in 0..<=20 {
      let u = part(du, share(k, 20))
      let d = partials_v(s, u, dv.0).1
      let d1 = partials_v(one, u, dv.0).1
      let off = d.dist(d1.scale(sigma)) / (sigma * d1.len())
      assert_true(off < 1.0e-9, msg="strength \{sigma}: \{off}")
    }
  }
}

///|
/// How the normal (degrees) and the second derivative jump over a break.
fn jump(
  s : NetSurface,
  u : Double,
  w : Double,
  across_u : Bool,
) -> (Double, Double) raise {
  let piece = (left : Bool) => {
    let way = if across_u { (left, true) } else { (true, left) }
    let d = derivs_from(s, u, w, (2, 2), way)
    (d[1][0].cross(d[0][1]), if across_u { d[2][0] } else { d[0][2] })
  }
  let (n0, s0) = piece(true)
  let (n1, s1) = piece(false)
  let sin = n0.cross(n1).len() / (n0.len() * n1.len())
  (degrees(@det.asin(fmin(sin, 1.0))), s0.dist(s1))
}

///|
test "g2_with_three_nodes_and_a_strength" {
  let r = 10.0
  let at = (a : Double, x : Double) => v3(x, r * @det.cos(a), r * @det.sin(a))
  let arc_at = (x : Double) => (t : Double) => at(1.2 * t, x)
  let line_at = (a : Double) => (t : Double) => mix(at(a, 0.0), at(a, 10.0), t)
  for sigma in [0.5, 0.75, 1.25, 1.5, 2.0] {
    let note = "strength \{sigma}"
    let s = built(
      [
        conditioned_curve(
          t => v3(10.0 * t, r, 0.0),
          G2,
          sigma,
          cylinder_face(r),
        ),
        curve_of(line_at(0.6)),
        curve_of(line_at(1.2)),
      ],
      [curve_of(arc_at(0.0)), curve_of(arc_at(10.0))],
    )
    let (du, dv) = domain(s)
    for k in 0..<=8 {
      let (su, d1, d2) = partials_v(s, part(du, share(k, 8)), dv.0)
      let n = unit_of(su.cross(d1))
      let off = (d2.dot(n).abs() / d1.dot(d1) - 1.0 / r).abs() * r
      assert_true(off < 1.0e-6, msg="\{note}: \{off}")
    }
    let w6 = where_reaches(dv.0, dv.1, 0.6, w => {
      let p = eval(s, du.0, w)
      @det.atan2(p.z, p.y)
    })
    let off = worst_of([
      iso_off(s.v_knots, w => eval(s, du.0, w), arc_at(0.0)),
      iso_off(s.v_knots, w => eval(s, du.1, w), arc_at(10.0)),
      iso_off(s.u_knots, u => eval(s, u, dv.0), line_at(0.0)),
      iso_off(s.u_knots, u => eval(s, u, w6), line_at(0.6)),
      iso_off(s.u_knots, u => eval(s, u, dv.1), line_at(1.2)),
    ])
    assert_true(
      off.0 < test_tol.fit && off.1 < test_tol.fit * 16.0 / 9.0,
      msg="\{note}: curves off by \{off.0}, \{off.1}",
    )
    let knot = knot_near(s.v_knots, w6)
    assert_true((knot - w6).abs() < 1.0e-9, msg="\{note}: \{knot} vs \{w6}")
    for k in 0..<=40 {
      let u = part(du, share(k, 40))
      let tangent = normal_off(s, u, dv.0, v3(0.0, 1.0, 0.0))
      assert_true(tangent < 0.01, msg="\{note}: \{tangent}°")
      let (n, d2) = jump(s, u, knot, false)
      assert_true(n < 1.0e-9 && d2 < 1.0e-9, msg="\{note}: \{n}°, \{d2}")
    }
  }
}

///|
fn trough_side(x : Double) -> (Double) -> @values.Vec3 {
  t => v3(x, 10.0 * t, 2.5 * t * t)
}

///|
fn trough_row(y : Double) -> (Double) -> @values.Vec3 {
  t => v3(10.0 * t, y, y * y / 40.0)
}

///|
/// A trough over nine crossings, held to the plane along x and, with `sv`, to itself along y.
fn trough(su : Double, sv : Double?) -> NetSurface raise {
  let us = [
    flat_edge(G1, su),
    curve_of(trough_row(5.0)),
    curve_of(trough_row(10.0)),
  ]
  let first = match sv {
    Some(sv) =>
      conditioned_curve(trough_side(0.0), G1, sv, at => {
        let norm = (1.0 + @det.powi(at.y / 20.0, 2)).sqrt()
        Some({
          normal: v3(0.0, -at.y / 20.0, 1.0).over(norm),
          outward: v3(1.0, 0.0, 0.0),
          form: (0.0, 0.0, 0.0),
        })
      })
    None => curve_of(trough_side(0.0))
  }
  built(us, [first, curve_of(trough_side(5.0)), curve_of(trough_side(10.0))])
}

///|
fn trough_holds(s : NetSurface, both : Bool, note : String) -> Unit raise {
  let (du, dv) = domain(s)
  let w5 = where_reaches(dv.0, dv.1, 5.0, w => eval(s, du.0, w).y)
  let u5 = where_reaches(du.0, du.1, 5.0, u => eval(s, u, dv.0).x)
  let off = worst_of([
    iso_off(s.v_knots, w => eval(s, du.0, w), trough_side(0.0)),
    iso_off(s.v_knots, w => eval(s, u5, w), trough_side(5.0)),
    iso_off(s.v_knots, w => eval(s, du.1, w), trough_side(10.0)),
    iso_off(s.u_knots, u => eval(s, u, dv.0), trough_row(0.0)),
    iso_off(s.u_knots, u => eval(s, u, w5), trough_row(5.0)),
    iso_off(s.u_knots, u => eval(s, u, dv.1), trough_row(10.0)),
  ])
  assert_true(
    off.0 < test_tol.fit && off.1 < test_tol.fit * 16.0 / 9.0,
    msg="\{note}: curves off by \{off.0}, \{off.1}",
  )
  let kw = knot_near(s.v_knots, w5)
  let ku = knot_near(s.u_knots, u5)
  assert_true((kw - w5).abs() < 1.0e-9 && (ku - u5).abs() < 1.0e-9, msg=note)
  for k in 0..<=40 {
    let u = part(du, share(k, 40))
    let w = part(dv, share(k, 40))
    let off_u = normal_off(s, u, dv.0, v3(0.0, 0.0, 1.0))
    assert_true(off_u < 0.01, msg="\{note}: \{off_u}° off the plane")
    if both {
      let y = eval(s, du.0, w).y
      let off_v = normal_off(s, du.0, w, v3(0.0, -y / 20.0, 1.0))
      assert_true(off_v < 0.01, msg="\{note}: \{off_v}° off the trough")
    }
    for it in [jump(s, u, kw, false), jump(s, ku, w, true)] {
      assert_true(
        it.0 < 1.0e-9 && it.1 < 1.0e-9,
        msg="\{note}: \{it.0}°, \{it.1}",
      )
    }
  }
  assert_true(spans(s.v_knots) < MAX_SPANS, msg=note)
  assert_true(!both || spans(s.u_knots) < MAX_SPANS, msg=note)
}

///|
test "g1_with_curves_inside_and_a_strength" {
  for sigma in [0.25, 0.5, 1.0, 2.0, 3.0] {
    trough_holds(trough(sigma, None), false, "strength \{sigma}")
  }
}

///|
test "both_ways_with_curves_inside_and_strengths" {
  let cases = [(1.0, 1.0), (0.5, 2.0), (2.0, 0.5)]
  for s in [0.25, 0.5, 2.0, 3.0] {
    cases.push((s, 1.0))
    cases.push((1.0, s))
    cases.push((s, s))
  }
  for it in cases {
    trough_holds(trough(it.0, Some(it.1)), true, "\{it.0} \{it.1}")
  }
}

///|
fn bow(t : Double) -> @values.Vec3 {
  let s = 1.0 - t
  let w = [s * s * s, 3.0 * s * s * t, 3.0 * s * t * t, t * t * t]
  let mut y = 0.0
  let mut z = 0.0
  for i, q in [(73.47, 1200.0), (55.96, -59.92), (49.44, -160.0), (0.0, -160.0)] {
    y = y + q.0 * w[i]
    z = z + q.1 * w[i]
  }
  v3(0.0, y, z)
}

///|
fn hyperbola(
  z : Double,
  a : Double,
  b : Double,
  x0 : Double,
  rho : Double,
  c : Double,
) -> (Double) -> @values.Vec3 {
  let u0 = @det.asinh((a - x0) / c)
  let u1 = @det.asinh((b - x0) / c)
  t => {
    let x = c * @det.sinh(u0 + (u1 - u0) * t)
    v3(x0 + x, (x * x + rho * rho).sqrt(), z)
  }
}

///|
let fine_tol : Tolerances = { cross: 1.0e-3, fit: 1.0e-4, }

///|
test "curves_that_turn_tightly_near_their_ends_are_lofted" {
  let aft = (t : Double) => {
    let p = bow(t)
    v3(5000.0, p.y, 1040.0 - p.z)
  }
  let c0 = @det.hypot(677.78, 32.06)
  let c1 = @det.hypot(539.35, 169.74)
  let c2 = @det.hypot(432.87, 1596.47)
  let total = c0 + c1 + c2
  let s = built_at(
    [curve_of(bow), jointed(aft, [c0 / total, (c0 + c1) / total])],
    [],
    fine_tol,
    "#24604",
  )
  let count = spans(s.u_knots)
  assert_true(count < 116, msg="\{count} spans")
  lofted_within(s, bow, aft, fine_tol.fit, "#24604")
}

///|
test "a_tight_smooth_turn_is_split_past_the_last_equal_level" {
  let a = hyperbola(0.0, -400.0, 600.0, 0.0, 5.0, 100.0)
  let b = hyperbola(300.0, -400.0, 600.0, 0.0, 5.0, 100.0)
  let s = built([curve_of(a), curve_of(b)], [])
  let narrow = narrowest(s.u_knots)
  assert_true(narrow < 1.0 / 512.0, msg="\{narrow}")
  lofted_within(s, a, b, test_tol.fit, "a tight turn")
}

///|
/// Two lines of length `l` with a fillet of radius `r` between, at the height `z`.
fn fillet_fn(l : Double, r : Double, z : Double) -> (Double) -> @values.Vec3 {
  let arc = r * T_HALF_PI
  t => {
    let s = clamp(t, 0.0, 1.0) * (2.0 * l + arc)
    if s <= l {
      v3(s, 0.0, z)
    } else if s <= l + arc {
      let a = (s - l) / r
      v3(l + r * @det.sin(a), r * (1.0 - @det.cos(a)), z)
    } else {
      v3(l + r, r + s - l - arc, z)
    }
  }
}

///|
fn fillet_curve(l : Double, r : Double, z : Double) -> NetworkCurve {
  let arc = r * T_HALF_PI
  let total = 2.0 * l + arc
  jointed(fillet_fn(l, r, z), [l / total, (l + arc) / total])
}

///|
test "fillets_between_lines_are_lofted" {
  for it in [(17.0, 5.0), (500.0, 10.0)] {
    let (l, r) = it
    let note = "line \{l} + R\{r}"
    let s = built_at(
      [fillet_curve(l, r, 0.0), fillet_curve(l, r, 10.0)],
      [],
      fine_tol,
      note,
    )
    lofted_within(
      s,
      fillet_fn(l, r, 0.0),
      fillet_fn(l, r, 10.0),
      fine_tol.fit,
      note,
    )
  }
}

///|
test "a_joint_just_past_a_table_sample_is_placed_at_steady_speed" {
  let r = 5.0
  let cell = 1.0 / TABLE.to_double()
  for past in [2.0e-9, 2.0e-8] {
    let x = 104.0 * cell + past
    let l = r * T_HALF_PI * x / (1.0 - 2.0 * x)
    let t = Track::new(v_id(0), fillet_curve(l, r, 0.0))
    let joint = t.joints[0]
    let eta = 1.0e-7
    for i in -200..<=200 {
      let s = joint + cell * i.to_double() / 100.0
      let speed = t.at(s + eta).dist(t.at(s - eta)) / (2.0 * eta * t.length)
      assert_true(
        (speed - 1.0).abs() < 1.0e-3,
        msg="\{past} past: speed \{speed}",
      )
    }
    let s = built_at(
      [fillet_curve(l, r, 0.0), fillet_curve(l, r, 10.0)],
      [],
      fine_tol,
      "\{past} past",
    )
    lofted_within(
      s,
      fillet_fn(l, r, 0.0),
      fillet_fn(l, r, 10.0),
      fine_tol.fit,
      "\{past} past",
    )
  }
}

///|
/// Two lines, `long` and `short` long, that meet at `turn` degrees.
fn bent_fn(
  long : Double,
  short : Double,
  turn : Double,
  z : Double,
) -> (Double) -> @values.Vec3 {
  let sn = @det.sin(deg(turn))
  let cs = @det.cos(deg(turn))
  t => {
    let s = clamp(t, 0.0, 1.0) * (long + short)
    if s <= long {
      v3(s, 0.0, z)
    } else {
      v3(long + (s - long) * cs, (s - long) * sn, z)
    }
  }
}

///|
fn bent_curve(
  long : Double,
  short : Double,
  turn : Double,
  z : Double,
) -> NetworkCurve {
  let f = bent_fn(long, short, turn, z)
  {
    curve: {
      point: t => Some(f(t)),
      is_point: false,
      joints: [long / (long + short)],
      sharpest_joint: Some((v3(long, 0.0, z), deg(turn))),
    },
    condition: None,
  }
}

///|
test "a_corner_beside_a_short_piece_is_refused" {
  let bent = (z : Double) => bent_curve(100.0, 100.2 - 100.0, 2.0, z)
  assert_true(
    refused_at([bent(0.0), bent(10.0)], [], fine_tol)
    is NotFitted(what=Curve(_), joint=Some((p, angle)), ..) &&
    (p.x - 100.0).abs() < 1.0e-9 &&
    (angle - deg(2.0)).abs() < 1.0e-12,
  )
}

///|
test "a_corner_that_misses_only_at_a_midpoint_is_split" {
  let s = built_at(
    [bent_curve(18.6, 18.6, 1.01, 0.0), bent_curve(18.6, 18.6, 1.01, 10.0)],
    [],
    fine_tol,
    "a corner of 1.01°",
  )
  let (_, dv) = domain(s)
  let off = worst_of([
    iso_off_exact(
      s.u_knots,
      u => eval(s, u, dv.0),
      bent_fn(18.6, 18.6, 1.01, 0.0),
    ),
    iso_off_exact(
      s.u_knots,
      u => eval(s, u, dv.1),
      bent_fn(18.6, 18.6, 1.01, 10.0),
    ),
  ])
  assert_true(off.0 <= fine_tol.fit, msg="curves off by \{off.0}")
}

///|
test "the_start_mesh_is_not_graded_between_its_intervals" {
  let quarters = (ku : Array[Double]) => {
    let b = knot_near(ku, 0.1)
    for k, x in [0.0, b * 1.0 / 4.0, b * 2.0 / 4.0, b * 3.0 / 4.0, b] {
      assert_true(ku[k] == x, msg="\{ku[k]} vs \{x}")
    }
    b
  }
  let side = (p : @values.Vec3) => line(p, p + v3(0.0, 0.0, 5.0))
  let s = built(
    [row_at(0.0, 0.0), row_at(0.0, 5.0)],
    [0.0, 1.0, 10.0].map(x => side(v3(x, 0.0, 0.0))),
  )
  let ku = s.u_knots.copy()
  ku.dedup()
  let b = quarters(ku)
  assert_eq(spans(ku), 8)
  assert_true((b - 0.1).abs() < 1.0e-9, msg="\{b}")
  let rho = 2.0
  let along = (z : Double) => curve_of(hyperbola(z, 0.0, 10.0, 9.5, rho, rho))
  let at = (x : Double) => {
    v3(x, ((x - 9.5) * (x - 9.5) + rho * rho).sqrt(), 0.0)
  }
  let s = built(
    [along(0.0), along(5.0)],
    [0.0, 1.0, 10.0].map(x => side(at(x))),
  )
  let ku = s.u_knots.copy()
  ku.dedup()
  let b = quarters(ku)
  assert_true((b - 0.1).abs() < 0.03, msg="\{b}")
  assert_true(spans(ku) > 8, msg="the turn is refined")
  assert_true(ku[5] - b > 2.0 * (b / 4.0))
}

///|
test "a_g2_end_span_keeps_its_floor_for_every_target" {
  let ramp = (x : Double) => {
    let e = (y : Double) => if y > 0.0 { @det.exp(-1.0 / y) } else { 0.0 }
    e(x) / (e(x) + e(1.0 - x))
  }
  let target = (
    what : Fitted,
    value : (Double) -> @values.Vec3,
    first : Array[@values.Vec3],
  ) => Target::{
    what,
    value: x => value(x),
    ders: (first, []),
    tol: 1.0e-5,
    joint: None,
    joints: [],
    lean: (None, None),
  }
  let straight = () => {
    target(Curve(u_id(0)), x => v3(1000.0 * x, 0.0, 0.0), [
      v3(1000.0, 0.0, 0.0),
      nought,
    ])
  }
  let steep = target(
    CrossTangent(u_id(0)),
    x => v3(1.0e5 * x, 10.0 * ramp(x / 2.0e-5), 0.0),
    [],
  )
  let refusal = try
    fit_direction([0.0, 1.0], (2, 0), [straight(), steep], false)
  catch {
    Stop::Refused(r) => Some(r)
    e => raise e
  } noraise {
    _ => None
  }
  assert_true(refusal is Some(NotFitted(what=CrossTangent(_), ..)))
  let bump = target(
    CrossTangent(u_id(0)),
    x => {
      let y = (x - 3.375e-4) / 8.0e-6
      v3(1.0e5 * x, 2.0e-5 * @det.exp(-y * y), 0.0)
    },
    [],
  )
  let base = [0.0, 3.0e-4, 3.5e-4, 0.2, 0.4, 0.6, 0.8, 0.9, 1.0]
  let (space, _) = fit_direction(base, (2, 0), [straight(), bump], false)
  let k = space.knots().to_owned()
  k.dedup()
  assert_true(k[1] >= G2_END_FLOOR, msg="\{k[1]}")
}

///|
test "a_lean_is_named_only_where_it_accounts_for_the_misfit" {
  let lean : Lean = {
    boundary: u_id(0),
    slope: 10.0 * @det.sin(deg(0.5)),
    degrees: 0.5,
    strength: 1.0,
  }
  let rise = @det.tan(deg(0.5))
  let kink = @det.tan(deg(5.0))
  let fitted = (bend : Double, at : Double) => {
    let target : Target = {
      what: Curve(v_id(0)),
      value: x => {
        v3(0.0, 10.0 * x, 10.0 * (rise * x + bend * fmax(x - at, 0.0)))
      },
      ders: ([v3(0.0, 10.0, 0.0)], []),
      tol: test_tol.fit,
      joint: None,
      joints: [],
      lean: (Some(lean), None),
    }
    try fit_direction([0.0, 1.0], (1, 0), [target], false) catch {
      Stop::Refused(r) => Some(r)
      e => raise e
    } noraise {
      _ => None
    }
  }
  assert_true(fitted(0.0, 1.0e-3) is None)
  for at in [1.0e-3, 1.5e-3] {
    assert_true(
      fitted(kink, at) is Some(NotFitted(what=Curve(id), joint=None, ..)) &&
      id == v_id(0),
      msg="\{at}",
    )
  }
}

///|
test "a_failed_spline_space_fit_is_refused_with_its_reason" {
  let r = fit_failed(@nurbs.SpaceRefusal::Singular, Some(Curve(v_id(1))))
  assert_true(
    r is Stop::Refused(FitFailed(what=Some(Curve(id)), failure~)) &&
    id == v_id(1) &&
    failure == "the system of equations is singular",
  )
  let r = fit_failed(@nurbs.SpaceRefusal::Knots, None)
  assert_true(
    r is Stop::Refused(FitFailed(what=None, failure~)) &&
    failure == "the knot vector is not valid here",
  )
  let r = fit_failed(internal("not the spline space"), Some(Curve(v_id(1))))
  assert_true(r is Stop::Failed(_))
}

///|
test "a_failed_periodic_fit_is_refused_with_its_reason" {
  let space = @nurbs.Space::polynomial(3, 0.0, 1.0)
  let e : Error? = try @nurbs.Interpolant::periodic(space, [0.0, 0.5]) catch {
    e => Some(e)
  } noraise {
    _ => None
  }
  guard e is Some(e) else {
    fail("five conditions on four unknowns were solved")
  }
  let want = space_words(e)
  assert_true(
    fit_failed(e, Some(Curve(u_id(0))))
    is Stop::Refused(FitFailed(what=Some(Curve(id)), failure~)) &&
    id == u_id(0) &&
    Some(failure) == want,
  )
}

///|
test "a_failed_fit_at_strength_one_passes_through_the_fold_check" {
  let first : FoldCheck = {
    curve: u_id(0),
    strength: 2.5,
    along_u: true,
    end: 0,
    tol: 1.0e-6,
  }
  let failed = Stop::Refused(FitFailed(what=None, failure="singular"))
  assert_true(
    compared_with(failed, first)
    is Stop::Refused(FitFailed(what=None, failure="singular")),
  )
  let turns = Stop::Refused(TangentTurnsBack(curve=v_id(1)))
  assert_true(
    compared_with(turns, first)
    is Stop::Refused(StrengthNotProved(curve~, strength=2.5, largest=1.0)) &&
    curve == u_id(0),
  )
  assert_true(
    compared_with(internal("not the spline space"), first) is Stop::Failed(_),
  )
}
