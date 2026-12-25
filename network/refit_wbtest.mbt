// The tests of srf_rebuild.rs and srf_deviation.rs. Left out: the cancel token's. A row whose degree rises
// is compared within rounding, not bit for bit.

///|
fn net_of(
  nu : Int32,
  nv : Int32,
  at : (Int32, Int32) -> (Double, Double, Double),
) -> Array[Array[@geom.HPoint]] {
  Array::makei(nu, i => {
    Array::makei(nv, j => {
      let (x, y, z) = at(i, j)
      @geom.HPoint::weighted(v3(x, y, z), 1.0)
    })
  })
}

///|
/// A bicubic Bézier patch on `[0, 2] x [1, 4]`, bent both ways.
fn bent() -> TensorNet {
  {
    degree: (3, 3),
    knots: (
      [0.0, 0.0, 0.0, 0.0, 2.0, 2.0, 2.0, 2.0],
      [1.0, 1.0, 1.0, 1.0, 4.0, 4.0, 4.0, 4.0],
    ),
    points: net_of(4, 4, (i, j) => {
      let (x, y) = (i.to_double(), j.to_double())
      let bump = if i == 1 && j == 2 { 0.5 } else { 0.0 }
      (x, y, (x - 1.5) * (y - 1.5) * 0.25 + bump)
    }),
    rational: false,
  }
}

///|
/// Knots inserted along v (or u).
fn with_knots(
  s : TensorNet,
  more : Array[Double],
  v~ : Bool,
) -> TensorNet raise {
  let (own, p) = if v {
    (s.knots.1, s.degree.1)
  } else {
    (s.knots.0, s.degree.0)
  }
  let refined = [..own, ..more]
  refined.sort()
  let from = @nurbs.Space::new(p, own)
  let to = @nurbs.Space::new(p, refined)
  if v {
    {
      ..s,
      knots: (s.knots.0, refined),
      points: s.points.map(r => @nurbs.embed(from, r, to)),
    }
  } else {
    let columns = @nurbs.transposed(s.points).map(c => @nurbs.embed(from, c, to))
    { ..s, knots: (refined, s.knots.1), points: @nurbs.transposed(columns), }
  }
}

///|
fn next_up(x : Double) -> Double {
  (x.reinterpret_as_int64() + 1L).reinterpret_as_double()
}

///|
fn near_row(
  a : Array[@geom.HPoint],
  b : Array[@geom.HPoint],
  tol : Double,
) -> Bool {
  a.length() == b.length() &&
  a.iter().zip(b.iter()).all(p => p.0.xyz().dist(p.1.xyz()) <= tol)
}

///|
fn refit_or(
  s : TensorNet,
  degree : (Int32, Int32),
  spans : (Int32, Int32),
) -> TensorNet raise {
  refit(s, degree, spans, 1L << 20)
}

///|
fn refused_with(f : () -> Unit raise) -> Bool {
  try f() catch {
    RefitInvalid(_) => true
    _ => false
  } noraise {
    _ => false
  }
}

///|
test "counts_samples_and_knots_on_the_domain" {
  assert_eq(refit_count(3, 4), Some(7))
  assert_eq(refit_count(1, 1), Some(2))
  assert_eq(refit_count(0, 4), None)
  assert_eq(refit_count(@nurbs.MAX_SPLINE_DEGREE + 1, 1), None)
  assert_eq(refit_count(3, 0), None)
  assert_eq(refit_count(3, MAX_REFIT_COUNT), None)
  assert_eq(refit_samples(7), 29)
  assert_eq(uniform_on(7, 3, 1.0, 5.0), [
    1.0, 1.0, 1.0, 1.0, 2.0, 3.0, 4.0, 5.0, 5.0, 5.0, 5.0,
  ])
  assert_true(refused_with(() => ignore(uniform_on(7, 3, 1.0, 1.0))))
  assert_true(
    refused_with(() => ignore(uniform_on(7, 3, @double.not_a_number, 1.0))),
  )
  assert_eq(refit_samples(MAX_REFIT_COUNT), MAX_PLACED)
  assert_eq(uniform_on(MAX_PLACED, 1, 0.0, 1.0).length(), MAX_PLACED + 2)
  assert_true(
    refused_with(() => ignore(uniform_on(MAX_PLACED + 1, 1, 0.0, 1.0))),
  )
  let up = next_up(1.0)
  assert_true(refused_with(() => ignore(uniform_on(3, 1, 1.0, up))))
  assert_eq(uniform_on(2, 1, 1.0, up).length(), 4)
}

///|
test "a_refit_s_certificate_is_counted_before_the_fit" {
  let s = bent()
  guard refit_knots(s, (2, 4), (4, 2)) is Some(knots) else { fail("no knots") }
  assert_eq(certificate_points(s, (2, 4), knots), 160L)
  assert_true(refit_knots(s, (3, 3), (0, 1)) is None)
}

///|
test "a_patch_refitted_into_its_own_space_is_itself_on_its_domain" {
  let s = bent()
  let r = refit_or(s, (3, 3), (1, 1))
  assert_eq((r.knots.0[0], r.knots.0[7]), (0.0, 2.0))
  assert_eq((r.knots.1[0], r.knots.1[7]), (1.0, 4.0))
  assert_true(certified_distance(s, r) < 1.0e-12)
  let finer = refit_or(s, (3, 4), (3, 2))
  assert_true(certified_distance(s, finer) < 1.0e-12)
}

///|
test "a_coarser_refit_keeps_the_corners_and_minds_the_budget" {
  let s = bent()
  let r = refit_or(s, (1, 1), (1, 1))
  assert_eq(r.count(), (2, 2))
  for c in [(0, 0, 0, 0), (3, 0, 1, 0), (0, 3, 0, 1), (3, 3, 1, 1)] {
    let (i, j, a, b) = c
    assert_true(s.points[i][j].xyz().dist(r.points[a][b].xyz()) < 1.0e-12)
  }
  assert_true(certified_distance(s, r) > 0.01)
  assert_true(refused_with(() => ignore(refit(s, (3, 3), (100, 100), 1000L))))
}

///|
test "a_pole_stays_one_point_and_a_row_a_hair_apart_is_none" {
  let s = bent()
  let apex = s.points[0][0]
  for j in 0..<4 {
    s.points[0][j] = apex
  }
  let r = refit_or(s, (2, 3), (3, 2))
  assert_true(r.points[0].all(p => p == apex))
  let last = r.points[r.points.length() - 1]
  assert_true(last[0] != last[last.length() - 1])
  s.points[0][3] = { ..apex, y: apex.y + 1.0e-170, }
  assert_true(s.points[0][3].y != apex.y)
  assert_true(exact_pole(s.points[0], false) is None)
}

///|
test "a_row_is_held_where_the_space_contains_it" {
  let s = bent()
  let knots = uniform_on(5, 3, 1.0, 4.0)
  guard held_row(s, Left, 3, knots) is Some(held) else { fail("not held") }
  assert_eq(held.points.length(), 5)
  assert_true(held.points[0] == s.points[0][0])
  assert_true(held.points[4] == s.points[0][3])
  assert_eq(held.knots, knots)
  assert_true(held_row(s, Left, 5, uniform_on(7, 5, 1.0, 4.0)) is Some(_))
  assert_true(held_row(s, Left, 2, uniform_on(4, 2, 1.0, 4.0)) is None)
  guard held_row(s, Bottom, 3, uniform_on(4, 3, 0.0, 2.0)) is Some(low) else {
    fail("not held")
  }
  assert_eq(low.points.length(), 4)
}

///|
test "a_held_row_comes_with_the_knots_it_is_on" {
  let own = next_up(2.5)
  let s = with_knots(bent(), [own], v=true)
  let four = uniform_on(7, 3, 1.0, 4.0)
  assert_eq(four[5], 2.5)
  guard held_row(s, Left, 3, four) is Some(held) else { fail("not held") }
  four[5] = own
  assert_eq(held.knots, four)
  let refined = with_knots(s, [1.75, 3.25], v=true)
  assert_eq(refined.knots.1, held.knots)
  assert_true(refined.points[0] == held.points)
}

///|
test "knots_carried_onto_a_domain_keep_their_places" {
  let own = [0.0, 0.0, 0.0, 0.25, 0.5, 1.0, 1.0, 1.0]
  assert_eq(knots_onto(own, own, false), Some(own))
  let onto = [2.0, 2.0, 2.0, 2.5, 3.0, 6.0, 6.0, 6.0]
  guard knots_onto(own, onto, false) is Some(carried) else { fail("none") }
  assert_eq((carried[0], carried[7]), (2.0, 6.0))
  assert_true((carried[3] - 3.0).abs() <= 1.0e-15)
  assert_true((carried[4] - 4.0).abs() <= 1.0e-14)
  assert_true(knots_match(carried, own, false))
  guard knots_onto(own, onto, true) is Some(back) else { fail("none") }
  assert_eq((back[0], back[7]), (2.0, 6.0))
  assert_true((back[3] - 4.0).abs() <= 1.0e-14)
  assert_true((back[4] - 5.0).abs() <= 1.0e-14)
  assert_true(knots_match(back, own, true))
  let moved = carried.copy()
  moved[3] += 1.0e-6
  assert_false(knots_match(moved, own, false))
  assert_true(
    refused_with(() => ignore(knots_onto(own, onto[1:].to_owned(), false))),
  )
}

///|
test "knots_a_domain_cannot_hold_are_not_carried" {
  let own = [0.0, 0.0, 0.25, 1.0, 1.0]
  let one = next_up(1.0)
  let two = next_up(one)
  let onto = [1.0, 1.0, one, two, two]
  assert_eq(knots_onto(own, onto, false), None)
  assert_eq(knots_onto(own, onto, true), None)
  assert_false(knots_match(onto, own, false))
  assert_eq(knots_onto(own, [0.0, 0.0, 0.5, 1.0, 1.0], false), Some(own))
}

///|
test "a_surface_not_clamped_across_a_side_is_refused" {
  let s : TensorNet = {
    degree: (2, 1),
    knots: ([-2.0, -1.0, 0.0, 1.0, 2.0, 3.0, 4.0], [0.0, 0.0, 1.0, 1.0]),
    points: net_of(4, 2, (i, j) => (2.0 * i.to_double(), j.to_double(), 0.0)),
    rational: false,
  }
  assert_true(
    refused_with(() => ignore(held_row(s, Left, 1, [0.0, 0.0, 1.0, 1.0]))),
  )
}

///|
test "own_knots_equal_to_the_target_s_are_matched_exactly_first" {
  let a = next_up(1.0)
  let b = next_up(a)
  let c = next_up(b)
  let v = [1.0, 1.0, a, b, c, c]
  let s : TensorNet = {
    degree: (1, 1),
    knots: ([0.0, 0.0, 1.0, 1.0], v),
    points: net_of(2, 4, (i, j) => {
      (i.to_double(), j.to_double(), (i * j).to_double())
    }),
    rational: false,
  }
  guard held_row(s, Left, 1, v) is Some(held) else { fail("not held") }
  assert_eq(held.knots, v)
  assert_true(held.points == s.points[0])
}

///|
/// Here the raised row is held against the surface's own boundary: the bound of a strip of both.
test "a_raised_held_row_is_the_boundary" {
  let s = with_knots(with_knots(bent(), [2.5], v=true), [1.0], v=false)
  for way in [(BoxSide::Left, 3.25), (Right, 3.25), (Bottom, 0.5), (Top, 0.5)] {
    let (side, extra) = way
    let (own, lo, hi) = if side.runs_along_v() {
      (2.5, 1.0, 4.0)
    } else {
      (1.0, 0.0, 2.0)
    }
    let knots = [
      ..Array::make(6, lo),
      ..Array::make(3, own),
      extra,
      ..Array::make(6, hi),
    ]
    knots.sort()
    guard held_row(s, side, 5, knots) is Some(held) else { fail("not held") }
    assert_eq(held.knots, knots)
    let strip = (row : Array[@geom.HPoint], degree : Int32, k : Array[Double]) => {
      let s : TensorNet = {
        degree: (1, degree),
        knots: ([0.0, 0.0, 1.0, 1.0], k),
        points: [row, row],
        rational: false,
      }
      s
    }
    let own_knots = if side.runs_along_v() { s.knots.1 } else { s.knots.0 }
    let gap = certified_distance(
      strip(s.row_along(side), 3, own_knots),
      strip(held.points, 5, knots),
    )
    assert_true(gap < 1.0e-12)
    let row = s.row_along(side)
    assert_true(held.points[0] == row[0])
    assert_true(held.points[held.points.length() - 1] == row[row.length() - 1])
  }
  // one knot fewer than the raised row has
  assert_true(
    held_row(
      s,
      Left,
      5,
      [..Array::make(6, 1.0), 2.5, 2.5, ..Array::make(6, 4.0)],
    )
    is None,
  )
}

///|
test "rounded_knots_take_their_slots_in_order" {
  let y2 = next_up(2.5)
  let x1 = next_up(y2)
  let x2 = next_up(x1)
  let held = (own : Array[Double], space : Array[Double]) => {
    let s = with_knots(bent(), own, v=true)
    let knots = [..Array::make(4, 1.0), ..space, ..Array::make(4, 4.0)]
    (s, held_row(s, Left, 3, knots))
  }
  for c in [([x1, x1], [2.5, y2, y2]), ([x1], [2.5, y2])] {
    guard held(c.0, c.1) is (s, Some(row)) else { fail("not held") }
    let refined = with_knots(s, [2.5], v=true)
    assert_eq(row.knots, refined.knots.1)
    assert_true(near_row(row.points, refined.points[0], 0.0))
  }
  guard held([x1, x2], [2.5, y2]) is (s, Some(row)) else { fail("not held") }
  assert_eq(row.knots, s.knots.1)
  assert_true(row.points == s.points[0])
  assert_true(held([y2, x1], [2.5, 3.25]).1 is None)
  assert_true(held([x1, x1], [2.5, y2]).1 is None)
}

///|
test "a_row_with_a_knot_the_space_lacks_is_not_held" {
  let s = with_knots(bent(), [2.5], v=true)
  assert_true(held_row(s, Right, 3, uniform_on(7, 3, 1.0, 4.0)) is Some(_))
  assert_true(held_row(s, Right, 3, uniform_on(6, 3, 1.0, 4.0)) is None)
}

///|
/// `bent()` made rational: weight 3 at its interior points.
fn bent_weighted() -> TensorNet {
  let s = bent()
  {
    ..s,
    rational: true,
    points: s.points.mapi((i, r) => {
      r.mapi((j, c) => {
        if i >= 1 && i <= 2 && j >= 1 && j <= 2 {
          c.scale(3.0)
        } else {
          c
        }
      })
    }),
  }
}

///|
fn sampled_gap(a : TensorNet, b : TensorNet, n : Int32) -> Double raise {
  let at = (s : TensorNet, f : Double, g : Double) => {
    let (u, v) = s.knots
    let along = (k : Array[Double], f : Double) => {
      k[0] + (k[k.length() - 1] - k[0]) * f
    }
    let q = @nurbs.contract(
      s.points,
      @nurbs.Space::new(s.degree.0, u).basis_left(along(u, f), 0),
      @nurbs.Space::new(s.degree.1, v).basis_left(along(v, g), 0),
    )
    v3(q.x / q.w, q.y / q.w, q.z / q.w)
  }
  let mut most = 0.0
  for i in 0..<=n {
    for j in 0..<=n {
      let (f, g) = (
        i.to_double() / n.to_double(),
        j.to_double() / n.to_double(),
      )
      most = fmax(most, at(a, f, g).dist(at(b, f, g)))
    }
  }
  most
}

///|
test "a_rational_surface_is_refitted_to_a_polynomial_net" {
  let s = bent_weighted()
  let r = refit_or(s, (3, 3), (4, 4))
  assert_false(r.rational)
  assert_true(r.points.all(row => row.all(c => c.w == 1.0)))
  assert_eq((r.knots.0[0], r.knots.0[r.knots.0.length() - 1]), (0.0, 2.0))
  let d = certified_rational_distance(s, r, 0.0)
  assert_true(sampled_gap(s, r, 20) <= d)
}

///|
test "a_rational_pole_stays_its_point" {
  let s = bent_weighted()
  let apex = bent().points[0][0]
  for j, w in [1.0, 2.0, 4.0, 1.0] {
    s.points[0][j] = apex.scale(w)
  }
  let r = refit_or(s, (2, 3), (3, 2))
  assert_true(r.points[0].all(p => p == apex))
}

///|
test "a_rational_row_is_held_only_where_its_weights_are_one" {
  let s = bent_weighted()
  let knots = uniform_on(5, 3, 1.0, 4.0)
  guard held_row(s, Left, 3, knots) is Some(held) else { fail("not held") }
  assert_true(held_row(bent(), Left, 3, knots) == Some(held))
  assert_true(held.points.all(c => c.w == 1.0))
  let u = uniform_on(4, 3, 0.0, 2.0)
  assert_true(held_row(s, Bottom, 3, u) == held_row(bent(), Bottom, 3, u))
  s.points[0][1] = s.points[0][1].scale(2.0)
  assert_true(held_row(s, Left, 3, knots) is None)
  assert_true(held_row(s, Right, 3, knots) is Some(_))
}

///|
/// A bicubic on a 5 x 4 net over the unit square, a gentle hill.
fn hill(off~ : Double = 0.0) -> TensorNet raise {
  {
    degree: (3, 3),
    knots: (uniform_on(5, 3, 0.0, 1.0), uniform_on(4, 3, 0.0, 1.0)),
    points: net_of(5, 4, (i, j) => {
      let z = (i * j % 3).to_double() - 0.5 * j.to_double()
      (off + i.to_double() * 2.0, j.to_double() * 3.0, z)
    }),
    rational: false,
  }
}

///|
fn weighted_all(s : TensorNet, w : Double) -> TensorNet {
  { ..s, points: s.points.map(r => r.map(c => c.scale(w))), rational: true, }
}

///|
fn unweighted_net(s : TensorNet) -> TensorNet {
  {
    ..s,
    points: s.points.map(r => {
      r.map(c => {
        @geom.HPoint::weighted(v3(c.x / c.w, c.y / c.w, c.z / c.w), 1.0)
      })
    }),
    rational: false,
  }
}

///|
test "a_surface_is_no_distance_from_itself_or_its_refinements" {
  let s = hill()
  assert_true(certified_distance(s, s) < 1.0e-12)
  let more = with_knots(s, [0.3, 0.7], v=false)
  assert_true(certified_distance(s, more) < 1.0e-12)
  assert_true(certified_distance(more, s) < 1.0e-12)
  let far = hill(off=1.0e9)
  assert_true(certified_distance(far, far) < 1.0e-9)
}

///|
test "surfaces_the_bound_does_not_take_are_refused" {
  let s = hill()
  let other = { ..s, knots: (s.knots.0.map(k => 2.0 * k), s.knots.1), }
  let nan = hill()
  nan.points[1][1] = { ..nan.points[1][1], y: @double.not_a_number, }
  for b in [other, weighted_all(s, 1.0), nan] {
    assert_true(refused_with(() => ignore(certified_distance(s, b))))
  }
}

///|
test "the_patch_points_are_those_the_bound_cuts_a_surface_into" {
  let s = hill()
  let more = with_knots(s, [0.3, 0.5, 0.5, 0.7], v=false)
  assert_eq(
    patch_points((s.knots.0, more.knots.0), (s.knots.1, more.knots.1), (3, 4)),
    80L,
  )
  let (u, v) = s.pieces(more, (3, 4))
  assert_eq((u.length(), v.length()), (4, 1))
}

///|
/// A quarter of a cylinder of radius `rho` about z, carried up 2.
fn quarter_cylinder(rho : Double) -> TensorNet {
  let h = 0.7071067811865476
  {
    degree: (2, 1),
    knots: ([0.0, 0.0, 0.0, 1.0, 1.0, 1.0], [0.0, 0.0, 1.0, 1.0]),
    points: [(rho, 0.0, 1.0), (rho, rho, h), (0.0, rho, 1.0)].map(a => {
      [0.0, 2.0].map(z => @geom.HPoint::weighted(v3(a.0, a.1, z), a.2))
    }),
    rational: true,
  }
}

///|
test "a_rational_surface_of_equal_weights_is_no_distance_from_its_net" {
  let s = hill()
  for want in [0.0, @double.infinity] {
    assert_true(
      certified_rational_distance(weighted_all(s, 2.0), s, want) < 1.0e-11,
    )
  }
  let far = hill(off=1.0e9)
  assert_true(
    certified_rational_distance(weighted_all(far, 1.0), far, 0.0) < 1.0e-11,
  )
}

///|
test "a_quarter_cylinder_is_bounded_from_its_parabola_and_refined_towards_the_gap" {
  let r = quarter_cylinder(10.0)
  let p = unweighted_net(r)
  let halfway = (3.0 * (2.0 : Double).sqrt() / 4.0 - 1.0) * 10.0
  let sampled = sampled_gap(r, p, 200)
  assert_true(sampled >= halfway - 1.0e-12)
  let whole = certified_rational_distance(r, p, @double.infinity)
  let refined = certified_rational_distance(r, p, 0.0)
  for d in [whole, refined] {
    assert_true(d >= sampled && d >= halfway)
  }
  assert_true(refined <= whole)
  assert_true(refined <= 1.1 * sampled)
  let small = quarter_cylinder(1.0e-310)
  let flat = unweighted_net(small)
  for want in [0.0, @double.infinity] {
    assert_true(
      certified_rational_distance(small, flat, want) >=
      halfway / 10.0 * 1.0e-310,
    )
  }
}

///|
test "far_apart_weights_are_bounded_soundly" {
  for w in [1.0e4, 1.0e-6] {
    let s = hill()
    let r = weighted_all(s, 1.0)
    r.points[2][1] = r.points[2][1].scale(w)
    for want in [0.0, 0.01, @double.infinity] {
      let d = certified_rational_distance(r, s, want)
      assert_true(d.is_finite() && d >= sampled_gap(r, s, 60))
    }
  }
}

///|
test "what_the_rational_bound_does_not_take_is_refused" {
  let s = hill()
  let r = weighted_all(s, 1.0)
  let refused = (r : TensorNet, p : TensorNet, want : Double) => {
    refused_with(() => ignore(certified_rational_distance(r, p, want)))
  }
  for bad in [0.0, -1.0, @double.not_a_number, @double.infinity] {
    let x = weighted_all(s, 1.0)
    x.points[1][1] = { ..x.points[1][1], w: bad, }
    assert_true(refused(x, s, 0.0))
  }
  assert_true(refused(s, s, 0.0) && refused(r, r, 0.0))
  assert_true(refused(r, s, -1.0) && refused(r, s, @double.not_a_number))
  let other = { ..s, knots: (s.knots.0.map(k => 2.0 * k), s.knots.1), }
  assert_true(refused(r, other, 0.0))
}

///|
test "weights_past_the_floating_range_are_refused_not_read" {
  let knots = [0.0, 0.0, 1.0, 1.0]
  let r : TensorNet = {
    degree: (1, 1),
    knots: (knots, knots),
    points: [(0.0, 1.0e308), (0.01, 9.0e307)].map(c => {
      [0.0, 1.0].map(y => @geom.HPoint::weighted(v3(c.0, y, 0.0), c.1))
    }),
    rational: true,
  }
  let p = unweighted_net(r)
  for want in [0.0, 1.0e-6, @double.infinity] {
    let found = Some(certified_rational_distance(r, p, want)) catch {
      BoundOverflows => None
      RefitInvalid(why) => fail(why)
    }
    if found is Some(d) {
      assert_true(d >= 2.6334e-4)
    }
  }
}

///|
test "a_quarter_without_a_bound_leaves_its_piece_s" {
  let exact = (c : Array[Double]) => {
    let b : Bounded = { f: Bernstein2::new(1, 0, c), err: 0.0, }
    b
  }
  let n = Array::makei(3, _ => exact([1.0, 1.0]))
  let w = exact([1.0, 1.0e-300])
  guard hull_bound(n, w) is Some(own) else { fail("no bound") }
  let splits = Ref(RATIONAL_SPLITS)
  assert_eq(piece_bound(n, w, 0.0, 0, splits), own)
  assert_true(splits.val < RATIONAL_SPLITS)
}
