// The tests of solidcore/crates/solidcore-kernel/src/nurbs/network.rs on networks without
// conditions: patches, rings, points, lofts and the refusals.

///|
test "coons_patch_reproduces_a_hyperbolic_paraboloid_and_a_plane" {
  let p = (x : Double, y : Double) => v3(x, y, x * y)
  let s = built(
    [line(p(0.0, 0.0), p(4.0, 0.0)), line(p(0.0, 3.0), p(4.0, 3.0))],
    [line(p(0.0, 0.0), p(0.0, 3.0)), line(p(4.0, 3.0), p(4.0, 0.0))],
  )
  for q in grid(s, 20) {
    assert_true((q.z - q.x * q.y).abs() < 1.0e-9, msg="off z = xy")
  }
  assert_true(eval(s, 0.5, 0.5).dist(p(2.0, 1.5)) < 1.0e-9)
  let on = (x : Double, y : Double) => v3(x, y, 0.3 * x + 0.2 * y + 1.0)
  let arc = (y : Double, sign : Double) => {
    curve_of(t => on(10.0 * t, y + sign * 2.0 * @det.sin(T_PI * t)))
  }
  let s = built([arc(0.0, -1.0), arc(8.0, 1.0)], [
    line(on(0.0, 0.0), on(0.0, 8.0)),
    line(on(10.0, 0.0), on(10.0, 8.0)),
  ])
  for q in grid(s, 20) {
    assert_true(
      (q.z - (0.3 * q.x + 0.2 * q.y + 1.0)).abs() < 1.0e-9,
      msg="off the plane",
    )
  }
}

///|
fn saddle_height(x : Double, y : Double) -> Double {
  0.05 * x * x - 0.03 * y * y + 0.02 * x * y
}

///|
fn saddle_u(y : Double) -> (Double) -> @values.Vec3 {
  t => v3(10.0 * t, y, saddle_height(10.0 * t, y))
}

///|
fn saddle_v(x : Double) -> (Double) -> @values.Vec3 {
  t => v3(x, 8.0 * t, saddle_height(x, 8.0 * t))
}

///|
test "sixty_four_sections_one_way_build_and_a_65th_is_refused" {
  let sections = (n : Int32) => {
    Array::makei(n, j => curve_of(saddle_u(8.0 * share(j, n - 1))))
  }
  let sides = () => [curve_of(saddle_v(10.0)), curve_of(saddle_v(0.0))]
  assert_eq(MAX_NETWORK_CURVES, 64)
  let s = built(sections(64), sides())
  let mut worst = 0.0
  for q in grid(s, 20) {
    worst = fmax(worst, (q.z - saddle_height(q.x, q.y)).abs())
  }
  assert_true(worst < 1.0e-4, msg="leaves z(x, y) by \{worst}")
  assert_true(refused(sections(65), sides()) is TooManyCurves)
}

///|
test "rings_and_lines_on_a_cylinder_build_the_cylinder_closed_round" {
  let s = built(
    [ring(10.0, 0.0, 0.0, 1.0), ring(10.0, 20.0, 0.0, 1.0)],
    generators(10.0, 10.0, 20.0, [0.0, 90.0, 180.0, 270.0]),
  )
  assert_true(off_frustum(s, 10.0, 10.0, 20.0) < 2.0e-5)
  near_area(s, T_TAU * 10.0 * 20.0)
  closes_round_in_u(s)
  let s = built(
    [ring(10.0, 0.0, 0.785, 1.0), ring(10.0, 20.0, -1.745, -1.0)],
    generators(10.0, 10.0, 20.0, [90.0, 0.0, 180.0, 270.0]),
  )
  assert_true(off_frustum(s, 10.0, 10.0, 20.0) < 2.0e-5)
  assert_true(eval(s, domain(s).0.0, 0.5).dist(v3(0.0, 10.0, 10.0)) < 2.0e-5)
  closes_round_in_u(s)
}

///|
test "the_sides_are_the_curves_placed_there" {
  let sides = (u : Array[NetworkCurve], v : Array[NetworkCurve]) => {
    network_surface(u, v, test_tol).1
  }
  let rings = () => {
    [
      ring(10.0, 0.0, 0.0, 1.0),
      ring(10.0, 20.0, 0.0, 1.0),
      ring(10.0, 10.0, 0.0, 1.0),
    ]
  }
  let lines = () => generators(10.0, 10.0, 20.0, [0.0, 90.0, 180.0, 270.0])
  assert_true(
    sides(rings(), lines()) ==
    {
      closed: true,
      u_ends: (u_id(0), u_id(1)),
      v_ends: Some((v_id(0), v_id(0))),
    },
  )
  assert_true(
    sides(lines(), rings()) ==
    {
      closed: true,
      u_ends: (v_id(0), v_id(1)),
      v_ends: Some((u_id(0), u_id(0))),
    },
  )
  let two = () => {
    [
      line(nought, v3(10.0, 0.0, 0.0)),
      line(v3(0.0, 10.0, 0.0), v3(10.0, 10.0, 0.0)),
    ]
  }
  assert_true(
    sides(two(), [
      line(nought, v3(0.0, 10.0, 0.0)),
      line(v3(10.0, 0.0, 0.0), v3(10.0, 10.0, 0.0)),
    ]) ==
    {
      closed: false,
      u_ends: (u_id(0), u_id(1)),
      v_ends: Some((v_id(0), v_id(1))),
    },
  )
  for it in [(0.0, Some((v_id(0), v_id(0)))), (4.0, None)] {
    let (x, v_ends) = it
    assert_true(
      sides(two(), [line(v3(x, 0.0, 0.0), v3(x, 10.0, 0.0))]) ==
      { closed: false, u_ends: (u_id(0), u_id(1)), v_ends, },
      msg="across at x = \{x}",
    )
  }
  assert_true(
    sides([ring(10.0, 0.0, 0.0, 1.0), ring(10.0, 20.0, 0.0, 1.0)], []) ==
    { closed: true, u_ends: (u_id(0), u_id(1)), v_ends: None, },
  )
}

///|
test "rings_with_joints_at_crossings_and_a_plain_loft_build_at_the_app_tolerances" {
  let quarters = () => [quarter_ring(10.0, 0.0), quarter_ring(10.0, 20.0)]
  for
    net in [
      (quarters(), generators(10.0, 10.0, 20.0, [0.0, 90.0, 180.0, 270.0])),
      (quarters(), []),
      ([ring(10.0, 0.0, 0.0, 1.0), ring(10.0, 20.0, 0.0, 1.0)], []),
    ] {
    let s = built_at(net.0, net.1, app_tol, "rings")
    assert_true(off_frustum(s, 10.0, 10.0, 20.0) < 2.0e-4)
    near_area(s, T_TAU * 10.0 * 20.0)
    closes_round_in_u(s)
  }
}

///|
test "a_loft_of_rings_has_one_break_at_each_quarter_at_every_size" {
  for r in [10.0, 900.0, 1000.0, 1250.0, 2000.0, 5000.0] {
    for h in [20.0, 2.0 * r] {
      let note = "r \{r}, h \{h}"
      let s = built_at(
        [quarter_ring(r, 0.0), quarter_ring(r, h)],
        [],
        app_tol,
        note,
      )
      let nearest = narrowest(s.u_knots)
      assert_true(nearest > 0.999 / 2048.0, msg="\{note}: \{nearest}")
      let off = off_frustum(s, r, r, h)
      assert_true(off < 2.0e-4, msg="\{note}: \{off}")
      closes_round_in_u(s)
    }
  }
}

///|
test "a_line_crossing_a_ring_a_hair_from_its_start_crosses_it_once" {
  for across in [[0.0], [0.0, 90.0, 180.0, 270.0]] {
    for
      d in [1.0e-9, 1.0e-7, 3.0e-5, 9.0e-5, 1.0e-4, 6.0e-4, 6.0e-3, 1.0e-2, 0.1] {
      for d in [d, -d] {
        let note = "\{across.length()} across, \{d}"
        let s = built_at(
          [ring(10.0, 0.0, 0.0, 1.0), ring(10.0, 20.0, d / 10.0, 1.0)],
          generators(10.0, 10.0, 20.0, across),
          app_tol,
          note,
        )
        let off = off_frustum(s, 10.0, 10.0, 20.0)
        assert_true(off < 2.0e-4, msg="\{note}: \{off}")
        closes_round_in_u(s)
      }
    }
  }
}

///|
test "rings_given_across_lines_on_a_cone_build_the_frustum" {
  let s = built(generators(10.0, 5.0, 20.0, [0.0, 120.0, 240.0]), [
    ring(10.0, 0.0, 0.0, 1.0),
    ring(5.0, 20.0, 0.0, 1.0),
  ])
  assert_true(off_frustum(s, 10.0, 5.0, 20.0) < 2.0e-5)
  near_area(s, T_PI * 15.0 * 425.0.sqrt())
  closes_round_in_u(s)
}

///|
test "a_loft_of_rings_is_the_cylinder_closed_round" {
  let s = built([ring(10.0, 0.0, 0.0, 1.0), ring(10.0, 20.0, 1.0, -1.0)], [])
  assert_true(off_frustum(s, 10.0, 10.0, 20.0) < 2.0e-5)
  near_area(s, T_TAU * 10.0 * 20.0)
  closes_round_in_u(s)
  let s = built(
    [ring(10.0, 0.0, 0.0, 1.0), ring(10.0, 20.0, 0.0, -1.0)],
    generators(10.0, 10.0, 20.0, [30.0]),
  )
  assert_true(off_frustum(s, 10.0, 10.0, 20.0) < 2.0e-5)
  closes_round_in_u(s)
}

///|
test "a_ring_and_its_apex_build_a_cone" {
  let s = built(
    [ring(10.0, 0.0, 0.0, 1.0), apex(v3(0.0, 0.0, 10.0))],
    generators(10.0, 0.0, 10.0, [0.0, 90.0, 180.0, 270.0]),
  )
  assert_true(off_frustum(s, 10.0, 0.0, 10.0) < 2.0e-5)
  near_area(s, T_PI * 10.0 * 200.0.sqrt())
  closes_round_in_u(s)
}

///|
test "closed_networks_that_are_not_built_are_refused_by_name" {
  let meridian = curve_of(t => {
    let a = T_TAU * t
    v3(11.0 + @det.cos(a), 0.0, @det.sin(a))
  })
  assert_true(
    refused([ring(10.0, 0.0, 0.0, 1.0), ring(12.0, 0.0, 0.0, 1.0)], [meridian]) ==
    ClosedBothWays(u=u_id(0), v=v_id(0)),
  )
  assert_true(
    refused(
      [
        ring(10.0, 0.0, 0.0, 1.0),
        line(v3(10.0, 0.0, 20.0), v3(0.0, 10.0, 20.0)),
      ],
      [],
    ) ==
    ClosedAndOpen(closed=u_id(0), open=u_id(1)),
  )
  let g1_ring = conditioned_curve(
    ring_fn(10.0, 0.0, 0.0, 1.0),
    G1,
    1.0,
    flat_face,
  )
  assert_true(
    refused([g1_ring, ring(10.0, 20.0, 0.0, 1.0)], []) ==
    ClosedConditioned(curve=u_id(0)),
  )
  let across = generators(10.0, 10.0, 20.0, [0.0, 180.0])
  across[1] = {
    ..across[1],
    condition: Some({
      continuity: G1,
      face: (p, _) => flat_face(p),
      strength: 1.0,
    }),
  }
  assert_true(
    refused([ring(10.0, 0.0, 0.0, 1.0), ring(10.0, 20.0, 0.0, 1.0)], across) ==
    ConditionInside(curve=v_id(1)),
  )
}

///|
test "three_sides_collapse_one_to_a_point" {
  let a = v3(0.0, 0.0, 2.0)
  let b = v3(10.0, 0.0, 2.0)
  let c = v3(4.0, 8.0, 2.0)
  let s = built([line(a, b), apex(c)], [line(a, c), line(c, b)])
  for q in grid(s, 20) {
    assert_true((q.z - 2.0).abs() < 1.0e-9, msg="off the plane")
  }
  let (du, dv) = domain(s)
  let mut collapsed = 0
  for u in [du.0, du.1] {
    for w in [dv.0, dv.1] {
      if eval(s, u, w).dist(c) < 1.0e-12 {
        collapsed = collapsed + 1
      }
    }
  }
  assert_eq(collapsed, 2)
  let tri = area(s, 200)
  assert_true((tri - 40.0).abs() < 1.0e-3, msg="triangle area \{tri}")
  let r = 10.0
  let arc = (t : Double) => {
    v3(r * @det.cos(T_HALF_PI * t), r * @det.sin(T_HALF_PI * t), 0.0)
  }
  let spokes = () => {
    [line(nought, v3(r, 0.0, 0.0)), line(v3(0.0, r, 0.0), nought)]
  }
  let s = built([curve_of(arc), apex(nought)], spokes())
  for q in grid(s, 20) {
    assert_true(
      q.z.abs() < 1.0e-9 && q.len() <= r + 1.0e-4,
      msg="off the quarter disc",
    )
  }
  let quarter = area(s, 200)
  let want = T_PI * r * r / 4.0
  assert_true(
    (quarter - want).abs() < 2.0e-3 * want,
    msg="quarter disc area \{quarter} vs \{want}",
  )
  let s2 = built(spokes(), [curve_of(arc), apex(nought)])
  assert_true((area(s2, 200) - quarter).abs() < 1.0e-6)
}

///|
test "misplaced_points_are_refused" {
  let a = nought
  let b = v3(10.0, 0.0, 0.0)
  let c = v3(4.0, 8.0, 0.0)
  assert_true(refused([apex(a), apex(c)], []) == PointMisplaced)
  assert_true(
    refused([line(a, b), apex(c)], [apex(a), line(c, b)]) == PointMisplaced,
  )
  let _ = refused([apex(c)], [line(a, c), line(c, b)])
  assert_true(refused([line(a, b), apex(c)], [line(a, c)]) == PointMisplaced)
  assert_true(
    refused(
      [
        line(a, b),
        apex(v3(5.0, 4.0, 0.0)),
        line(v3(0.0, 8.0, 0.0), v3(10.0, 8.0, 0.0)),
      ],
      [],
    ) ==
    PointInside(curve=u_id(1)),
  )
  let moving : NetworkCurve = {
    curve: { ..NetCurve::plain(t => Some(v3(t, 0.0, 0.0))), is_point: true, },
    condition: None,
  }
  assert_true(refused([line(a, b), moving], []) == PointMoves(curve=u_id(1)))
  let with_g1 : NetworkCurve = {
    curve: NetCurve::of_point(c),
    condition: Some({
      continuity: G1,
      face: (p, _) => flat_face(p),
      strength: 1.0,
    }),
  }
  assert_true(
    refused([line(a, b), with_g1], []) == PointConditioned(curve=u_id(1)),
  )
}

///|
test "curves_one_way_are_lofted" {
  let ruled = built(
    [
      line(nought, v3(10.0, 0.0, 0.0)),
      line(v3(10.0, 5.0, 2.0), v3(0.0, 5.0, 2.0)),
    ],
    [],
  )
  assert_eq(ruled.v_degree, 1)
  for q in grid(ruled, 10) {
    assert_true(
      (q.z - 0.4 * q.y).abs() < 1.0e-9,
      msg="a flat strip, not twisted",
    )
  }
  let arc = (z : Double, r : Double) => {
    (t : Double) => v3(r * @det.cos(T_PI * t), r * @det.sin(T_PI * t), z)
  }
  let fs = [(0.0, 5.0), (4.0, 6.0), (8.0, 5.5), (12.0, 7.0)]
  let s = built(fs.map(f => curve_of(arc(f.0, f.1))), [])
  let pts = grid(s, 60)
  for it in fs {
    let f = arc(it.0, it.1)
    for k in 0..<=10 {
      let p = f(share(k, 10))
      let d = pts.fold(init=@double.infinity, (m, q) => fmin(m, q.dist(p)))
      assert_true(d < 0.3, msg="section at z = \{it.0} is \{d} off")
    }
  }
}

///|
test "curves_one_way_that_meet_end_to_end_are_refused_not_folded" {
  let a = v3(30.0, 0.0, 0.0)
  let b = v3(0.0, 30.0, 0.0)
  let c = v3(30.0, 15.0, 50.0)
  let arc = (t : Double) => {
    v3(30.0 * @det.cos(T_HALF_PI * t), 30.0 * @det.sin(T_HALF_PI * t), 0.0)
  }
  assert_true(
    refused([curve_of(arc), line(a, c), line(b, c)], []) ==
    MeetAtEnd(a=u_id(0), b=u_id(1)),
  )
  let s = built([curve_of(arc), line(a, c)], [])
  let m = test_tol.cross
  let pts = grid(s, 40)
  let within = (x : Double, hi : Double) => x >= -m && x <= hi + m
  for q in pts {
    assert_true(
      within(q.x, 30.0) && within(q.y, 30.0) && within(q.z, 50.0),
      msg="outside the curves' bounding box",
    )
  }
  for p in [b, c] {
    assert_true(pts.any(q => q.dist(p) < m), msg="not on the surface")
  }
}

///|
/// The control points along the four sides.
fn net_sides(s : NetSurface) -> Array[Array[@values.Vec3]] {
  let n = s.points.length() - 1
  let m = s.points[0].length() - 1
  [
    s.points[0].copy(),
    s.points[n].copy(),
    s.points.map(c => c[0]),
    s.points.map(c => c[m]),
  ]
}

///|
/// The normal never turns over between samples (the place of the kernel's own regularity tests,
/// `certify_regular` and `fails_net_fold_test`, which are not ported).
fn keeps_its_side(s : NetSurface, inside : Int32, note : String) -> Unit raise {
  let (du, dv) = domain(s)
  let n = 40
  let mut last : @values.Vec3? = None
  for i in inside..<=(n - inside) {
    for j in inside..<=(n - inside) {
      let j = if i % 2 == 0 { j } else { n - j }
      let d = derivs(s, part(du, share(i, n)), part(dv, share(j, n)), (1, 1))
      let m = d[1][0].cross(d[0][1])
      if last is Some(k) {
        assert_true(k.dot(m) > 0.0, msg="\{note}: turns over at \{i}, \{j}")
      }
      last = Some(m)
    }
  }
}

///|
test "curves_one_way_that_end_in_one_point_loft_to_a_side_that_is_that_point" {
  let a = v3(-90.0, -80.0, 140.0)
  let b = v3(90.0, -80.0, 140.0)
  let top = v3(0.0, -30.0, 0.0)
  let e = 2.8421709430404007e-14
  assert_true(140.0 + e > 140.0)
  let apart = v3(e, -30.0 - e, e)
  assert_true(top.dist(apart) > 0.0 && top.dist(apart) < 1.0e-13)
  let s = built([line(a, top), line(b, apart)], [])
  let one = net_sides(s).filter(side => side.iter().all(p => p == top))
  assert_eq(one.length(), 1)
  let ends = net_sides(s)
  let corners = [
    ends[0][0],
    ends[0].last().unwrap(),
    ends[1][0],
    ends[1].last().unwrap(),
  ]
  for p in [a, b] {
    assert_true(
      corners.any(q => q.dist(p) < test_tol.fit),
      msg="no corner of the net",
    )
  }
  keeps_its_side(s, 1, "the triangle")
}

///|
test "one_cross_curve_ending_on_a_curve_to_rounding_crosses_it_at_its_end" {
  let r = 1500.0
  let arc = (t : Double) => {
    let a = T_HALF_PI * (1.0 + t)
    v3(r * @det.cos(a), r * @det.sin(a), 0.0)
  }
  let corner = v3(-r, 0.0, 0.0)
  let top = v3(-3000.0, 1500.0, 5000.0)
  for dx in [0.0, 1.0e-9, -1.0e-12, -1.0e-9, -1.0e-6] {
    let s = built_at(
      [curve_of(arc), line(corner, top)],
      [line(top, v3(dx, r, 0.0))],
      test_tol,
      "dx \{dx}",
    )
    keeps_its_side(s, 1, "dx \{dx}")
    let one = net_sides(s).filter(side => {
      side.iter().all(p => p == side[0]) && side[0].dist(corner) < 1.0e-9
    })
    assert_eq(one.length(), 1)
    let (du, dv) = domain(s)
    let corners = [
      eval(s, du.0, dv.0),
      eval(s, du.1, dv.0),
      eval(s, du.0, dv.1),
      eval(s, du.1, dv.1),
    ]
    for p in [v3(0.0, r, 0.0), top] {
      assert_true(
        corners.any(q => q.dist(p) < test_tol.fit),
        msg="dx \{dx}: no corner",
      )
    }
  }
  let s = built([curve_of(arc), line(v3(-r, 0.0, 0.5), top)], [
    line(top, v3(0.0, r, 0.0)),
  ])
  for side in net_sides(s) {
    assert_true(side.any(p => p != side[0]))
  }
  assert_true(
    refused([curve_of(arc), line(corner, top)], [line(top, arc(0.3))]) ==
    CrossEndAndPartway,
  )
}

///|
test "one_curved_cross_curve_over_two_curves_that_meet_fills_the_patch" {
  let r = 10.0
  let arc = (t : Double) => {
    v3(r * @det.cos(T_HALF_PI * t), r * @det.sin(T_HALF_PI * t), 0.0)
  }
  let s = built(
    [line(nought, v3(r, 0.0, 0.0)), line(nought, v3(0.0, r, 0.0))],
    [curve_of(arc)],
  )
  for q in grid(s, 20) {
    assert_true(
      q.z.abs() < 1.0e-9 && q.len() <= r + 1.0e-4,
      msg="off the quarter disc",
    )
  }
  let quarter = area(s, 200)
  let want = T_PI * r * r / 4.0
  assert_true((quarter - want).abs() < 1.0e-3 * want, msg="\{quarter}")
}

///|
test "gordon_surface_passes_through_every_curve" {
  let ux = [0.0, 4.0, 10.0]
  let vy = [0.0, 3.0, 8.0]
  let s = built(
    vy.map(y => curve_of(saddle_u(y))),
    ux.rev().map(x => curve_of(saddle_v(x))),
  )
  let (du, dv) = domain(s)
  for y in vy {
    let f = saddle_u(y)
    let start = f(0.0)
    let off = (w : Double) => eval(s, du.0, w).dist(start)
    let mut w = dv.0
    for k in 1..<=1000 {
      let x = part(dv, share(k, 1000))
      if off(x) < off(w) {
        w = x
      }
    }
    let mut lo = fmax(w - 0.002, dv.0)
    let mut hi = fmin(w + 0.002, dv.1)
    for _ in 0..<100 {
      let a = lo + (hi - lo) / 3.0
      let b = hi - (hi - lo) / 3.0
      if off(a) < off(b) {
        hi = b
      } else {
        lo = a
      }
    }
    w = (lo + hi) / 2.0
    for k in 0..<=20 {
      let q = eval(s, part(du, share(k, 20)), w)
      let d = dist_to(q, f)
      assert_true(d < 1.0e-4, msg="y = \{y}: \{d} off")
    }
  }
  for q in grid(s, 10) {
    assert_true(
      (q.z - saddle_height(q.x, q.y)).abs() < 0.05,
      msg="strays from the network's surface",
    )
  }
}

///|
test "bad_networks_are_refused" {
  let l = (a : (Double, Double, Double), b : (Double, Double, Double)) => {
    line(v3(a.0, a.1, a.2), v3(b.0, b.1, b.2))
  }
  let miss = refused([l((0, 0, 0), (10, 0, 0)), l((0, 5, 0), (10, 5, 0))], [
    l((0, 0, 0), (0, 5, 0)),
    l((10, 0, 1), (10, 5, 1)),
  ])
  assert_true(
    miss is Miss(a~, b~, ..) && (a == u_id(0) || a == u_id(1)) && b == v_id(1),
  )
  let _ = refused([l((0, 0, 0), (1, 0, 0))], [])
  let _ = refused([], [])
  let circle = curve_of(t => {
    if t >= 1.0 {
      v3(1.0, 0.0, 0.0)
    } else {
      v3(@det.cos(6.3 * t), @det.sin(6.3 * t), 0.0)
    }
  })
  assert_true(
    refused([circle, l((0, 0, 1), (1, 0, 1))], []) ==
    ClosedAndOpen(closed=u_id(0), open=u_id(1)),
  )
  assert_true(
    refused([l((0, 0, 0), (0, 0, 0)), l((0, 0, 1), (1, 0, 1))], []) ==
    NoLength(curve=u_id(0)),
  )
  let _ = refused(
    [l((@double.not_a_number, 0, 0), (1, 0, 0)), l((0, 0, 1), (1, 0, 1))],
    [],
  )
  let wave = curve_of(t => {
    v3(10.0 * t, 4.0 * @det.powi(2.0 * t - 1.0, 2) - 1.0, 0.0)
  })
  assert_true(
    refused([l((0, 0, 0), (10, 0, 0)), l((0, 5, 0), (10, 5, 0))], [
      l((0, 0, 0), (0, 5, 0)),
      wave,
    ])
    is CrossTwice(..),
  )
  for
    first in [
      l((0, 0, 0), (10, 0, 0)),
      curve_of(t => v3(10.0 * t, -2.0 * @det.sin(T_PI * t), 0.0)),
    ] {
    assert_true(
      refused([first, l((-10, 10, 0), (0, 10, 0))], [
        curve_of(t => v3(0.0, 10.0 * t, 3.0 * @det.sin(T_PI * t))),
      ]) ==
      CrossOppositeEnds(curve=v_id(0)),
    )
  }
  for x in [0.0, 4.0] {
    let s = built([l((0, 0, 0), (10, 0, 0)), l((0, 10, 0), (10, 10, 0))], [
      curve_of(t => v3(x, 10.0 * t, 3.0 * @det.sin(T_PI * t))),
    ])
    let top = v3(x, 5.0, 3.0)
    let d = grid(s, 60).fold(init=@double.infinity, (m, q) => {
      fmin(m, q.dist(top))
    })
    assert_true(d < 0.3, msg="cross curve at x = \{x}: \{d}")
  }
  let cond = (b : @values.Vec3) => {
    conditioned_curve(t => b.scale(t), G2, 1.0, flat_face)
  }
  assert_true(
    refused([cond(v3(10.0, 0.0, 0.0)), l((0, 5, 0), (10, 5, 0))], [
      cond(v3(0.0, 5.0, 0.0)),
      l((10, 0, 0), (10, 5, 0)),
    ]) ==
    CurvatureBothWays,
  )
  let fault = try
    network_surface([l((0, 0, 0), (1, 0, 0)), l((0, 1, 0), (1, 1, 0))], [], {
      cross: @double.not_a_number,
      fit: 1.0,
    })
  catch {
    Fault(_) => true
    _ => false
  } noraise {
    _ => false
  }
  assert_true(fault)
}
