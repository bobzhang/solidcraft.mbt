// The tests of solidcore/crates/solidcore-kernel/src/nurbs/network.rs on sides with conditions:
// G1 and G2, tangent strengths, conditions on both ways and their corners.

///|
fn edge_to(
  a : @values.Vec3,
  b : @values.Vec3,
  outward : @values.Vec3,
) -> NetworkCurve {
  conditioned_curve(t => mix(a, b, t), G1, 1.0, _ => flat_face_to(outward))
}

///|
fn strong(c : NetworkCurve, strength : Double) -> NetworkCurve {
  match c.condition {
    Some(k) => { ..c, condition: Some({ ..k, strength, }), }
    None => c
  }
}

///|
/// The degrees the slope across the first side leaves the plane z = 0 by.
fn off_plane(d : @values.Vec3) -> Double {
  degrees(@det.asin(d.z / d.len())).abs()
}

///|
test "a_face_normal_below_the_unit_floor_is_refused" {
  let faint = conditioned_curve(t => v3(10.0 * t, 0.0, 0.0), G1, 1.0, _ => {
    Some({
      normal: v3(0.0, 0.0, 5.0e-10),
      outward: v3(0.0, 1.0, 0.0),
      form: (0.0, 0.0, 0.0),
    })
  })
  assert_true(
    refused([faint, line(v3(0.0, 5.0, 0.0), v3(10.0, 5.0, 0.0))], []) ==
    FaceNoNormal(curve=u_id(0)),
  )
  assert_true(unit(v3(2.0e-9, 0.0, 0.0)) is Some(_))
  assert_true(unit(v3(1.0e-9, 0.0, 0.0)) is None)
}

///|
test "g1_and_g2_conditions_meet_the_face" {
  let s = built(
    [flat_edge(G1, 1.0), line(v3(0.0, 10.0, 5.0), v3(10.0, 10.0, 5.0))],
    [],
  )
  for k in 0..<=10 {
    let (d1, _) = deriv_v(s, share(k, 10), 1.0e-5)
    assert_true(off_plane(d1) < 1.0e-3 && d1.y > 0.0, msg="leaves the plane")
  }
  let r = 10.0
  let cyl = (g : Continuity) => {
    built(
      [
        conditioned_curve(t => v3(10.0 * t, r, 0.0), g, 1.0, cylinder_face(r)),
        line(v3(0.0, 3.0, 12.0), v3(10.0, 3.0, 12.0)),
      ],
      [],
    )
  }
  let curvature = (s : NetSurface, u : Double) => {
    let (d1, d2) = deriv_v(s, u, 1.0e-4)
    d1.cross(d2).len() / @det.powi(d1.len(), 3)
  }
  let g2 = cyl(G2)
  for k in 0..<=4 {
    let kappa = curvature(g2, share(k, 4))
    assert_true((kappa - 1.0 / r).abs() < 1.0e-3 / r, msg="G2: \{kappa}")
  }
  let kappa = curvature(cyl(G1), 0.5)
  assert_true((kappa - 1.0 / r).abs() > 0.1 / r, msg="G1 alone: \{kappa}")
}

///|
/// An arc from the plane's edge at `x`, `from` radians past its tangent point.
fn rising_arc(x : Double, from : Double) -> NetworkCurve {
  curve_of(t => {
    let a = -T_HALF_PI + from + t * (0.9272952180016122 - from)
    v3(x, 12.5 * @det.cos(a), 12.5 + 12.5 * @det.sin(a))
  })
}

///|
test "crossing_curves_must_agree_with_a_g1_face" {
  let far = () => line(v3(0.0, 10.0, 5.0), v3(10.0, 10.0, 5.0))
  let s = built([flat_edge(G1, 1.0), far()], [
    rising_arc(0.0, 0.0),
    rising_arc(10.0, 0.0),
  ])
  for k in 0..<=10 {
    let (d1, _) = deriv_v(s, share(k, 10), 1.0e-5)
    assert_true(off_plane(d1) < 0.01, msg="leaves the plane")
  }
  let r = refused([flat_edge(G1, 1.0), far()], [
    line(nought, v3(0.0, 10.0, 5.0)),
    rising_arc(10.0, 0.0),
  ])
  assert_true(r is LeavesFace(v~, u~, ..) && v == v_id(0) && u == u_id(0))
}

///|
fn two_lines(
  a : @values.Vec3,
  b : @values.Vec3,
  c : @values.Vec3,
) -> NetworkCurve {
  let j = a.dist(b) / (a.dist(b) + b.dist(c))
  jointed(
    t => if t <= j { mix(a, b, t / j) } else { mix(b, c, (t - j) / (1.0 - j)) },
    [j],
  )
}

///|
test "a_cross_curve_with_a_corner_on_a_g1_edge_takes_the_tangent_of_its_piece_inside" {
  let s = built(
    [flat_edge(G1, 1.0), line(v3(0.0, 10.0, 0.0), v3(10.0, 10.0, 0.0))],
    [
      two_lines(v3(0.0, -10.0, 5.0), nought, v3(0.0, 10.0, 0.0)),
      line(v3(10.0, 0.0, 0.0), v3(10.0, 10.0, 0.0)),
    ],
  )
  for q in grid(s, 20) {
    assert_true(q.z.abs() < 1.0e-6, msg="off the flat square")
  }
  let net = (from : Double) => {
    built([flat_edge(G1, 1.0), line(v3(0.0, 10.0, 5.0), v3(10.0, 10.0, 5.0))], [
      rising_arc(0.0, from),
      rising_arc(10.0, 0.0),
    ])
  }
  let on = net(0.0)
  let past = net(-0.4)
  for k in 0..<=10 {
    let (d1, _) = deriv_v(past, share(k, 10), 1.0e-5)
    assert_true(off_plane(d1) < 0.01, msg="run on past the edge")
  }
  let gap = surfaces_gap(on, past, 20)
  assert_true(gap < test_tol.fit, msg="run on past the edge: \{gap}")
  let t = Track::new(
    v_id(0),
    two_lines(nought, v3(0.0, 10.0, 0.0), v3(0.0, 8010.0, 6000.0)),
  )
  let joint = 10.0 / 10010.0
  assert_true(t.step > joint / 2.0, msg="step \{t.step} vs kept \{joint}")
  for s in [0.0, joint] {
    let (d1, _) = t.ders(s, (0.0, joint))
    assert_true(
      d1.y > 0.0 && d1.z.abs() < 1.0e-9 * d1.len(),
      msg="at \{s}: leaves the kept piece",
    )
  }
}

///|
fn arcs_patch(strength : Double) -> NetSurface raise {
  let side = (x : Double, h : Double) => {
    let r = (100.0 + h * h) / (2.0 * h)
    let start = -T_HALF_PI
    let sweep = @det.atan2(h - r, 10.0) - start
    curve_of(t => {
      let a = start + t * sweep
      v3(x, r * @det.cos(a), r + r * @det.sin(a))
    })
  }
  built(
    [
      flat_edge(G1, strength),
      curve_of(t => v3(10.0 * t, 10.0, 5.0 + 2.0 * t * t)),
    ],
    [side(0.0, 5.0), side(10.0, 7.0)],
  )
}

///|
test "tangent_strength_scales_the_cross_derivative_one_way" {
  let one = arcs_patch(1.0)
  let (du, dv) = domain(one)
  for sigma in [0.25, 0.5, 2.0, 3.0] {
    let s = arcs_patch(sigma)
    assert_true(domain(s) == (du, dv))
    let mut size = 0.0
    for k in 0..<=40 {
      size = fmax(size, partials_v(one, part(du, share(k, 40)), dv.0).1.len())
    }
    for k in 0..<=40 {
      let u = part(du, share(k, 40))
      let d = partials_v(s, u, dv.0).1
      assert_true(off_plane(d) < 0.01 && d.y > 0.0, msg="strength \{sigma}")
      let off = d.dist(partials_v(one, u, dv.0).1.scale(sigma)) / (sigma * size)
      assert_true(off < 1.0e-9, msg="strength \{sigma}: \{off}")
    }
  }
}

///|
test "a_weaker_tangent_rises_less_above_a_neighbour_beside_a_wall" {
  let mut last = @double.infinity
  for sigma in [3.0, 2.0, 1.0, 0.5, 0.25, 0.1] {
    let edge = conditioned_curve(t => v3(10.0 * t, 0.0, 0.0), G1, sigma, _ => {
      Some({
        normal: v3(0.0, 1.0, 0.0),
        outward: v3(0.0, 0.0, 1.0),
        form: (0.0, 0.0, 0.0),
      })
    })
    let s = built([edge, line(v3(0.0, 10.0, 0.0), v3(10.0, 10.0, 0.0))], [])
    let (du, dv) = domain(s)
    let mut top = @double.neg_infinity
    for k in 0..<=200 {
      top = fmax(top, eval(s, (du.0 + du.1) / 2.0, part(dv, share(k, 200))).z)
    }
    assert_true(
      (top - 2.5 * sigma).abs() < 1.0e-9,
      msg="strength \{sigma}: \{top}",
    )
    assert_true(top < last)
    last = top
  }
}

///|
test "g2_with_a_tangent_strength_keeps_the_face_curvature" {
  let r = 10.0
  let edge = (sigma : Double) => {
    conditioned_curve(t => v3(10.0 * t, r, 0.0), G2, sigma, cylinder_face(r))
  }
  let arc = (x : Double) => {
    curve_of(t => v3(x, r * @det.cos(1.2 * t), r * @det.sin(1.2 * t)))
  }
  let sn = @det.sin(1.2)
  let cs = @det.cos(1.2)
  let far = () => line(v3(0.0, 3.0, 12.0), v3(10.0, 3.0, 12.0))
  let a = 193.0.sqrt()
  let sigma = 2.0
  let mut closed = @double.infinity
  for j in 0..<=800 {
    let w = share(j, 800)
    let y = -19.3 * sigma * sigma * w +
      3.0 * (9.65 * sigma * sigma - 7.0) * w * w
    let z = sigma * a + 3.0 * (12.0 - sigma * a) * w * w
    closed = fmin(closed, (y * y + z * z).sqrt())
  }
  let (least, steady) = least_normal(built([edge(sigma), far()], []))
  assert_true(
    (least - closed).abs() < 1.0e-6 && steady,
    msg="\{least} vs \{closed}",
  )
  for sigma in [0.5, 1.3, 2.0] {
    let coons = built(
      [edge(sigma), line(v3(0.0, r * cs, r * sn), v3(10.0, r * cs, r * sn))],
      [arc(0.0), arc(10.0)],
    )
    for s in [coons, built([edge(sigma), far()], [])] {
      let (du, dv) = domain(s)
      for k in 0..<=8 {
        let (su, d1, d2) = partials_v(s, part(du, share(k, 8)), dv.0)
        let kappa = d2.dot(unit_of(su.cross(d1))) / d1.dot(d1)
        assert_true(
          (kappa.abs() - 1.0 / r).abs() < 1.0e-6 / r,
          msg="strength \{sigma}: normal curvature \{kappa}",
        )
      }
    }
  }
}

///|
/// A plane along x and a saddle along y, both met with G1.
fn both_ways(c : Double, su : Double, sv : Double) -> NetSurface raise {
  let saddle = (at : @values.Vec3) => {
    let norm = (1.0 + @det.powi(c * at.y, 2)).sqrt()
    let frame : FaceFrame = {
      normal: v3(-c * at.y, 0.0, 1.0).over(norm),
      outward: v3(1.0, 0.0, c * at.y).over(norm),
      form: (0.0, c / (norm * norm), 0.0),
    }
    Some(frame)
  }
  built(
    [
      flat_edge(G1, su),
      curve_of(t => v3(10.0 * t, 10.0, 100.0 * c * t + 2.0 * t * t)),
    ],
    [
      conditioned_curve(t => v3(0.0, 10.0 * t, 0.0), G1, sv, saddle),
      curve_of(t => v3(10.0, 10.0 * t, (2.0 + 100.0 * c) * t * t)),
    ],
  )
}

///|
/// Both faces of `both_ways` are met along their sides.
fn meets_both(s : NetSurface, c : Double, note : String) -> Unit raise {
  let (du, dv) = domain(s)
  for k in 0..<=40 {
    let f = share(k, 40)
    let off_u = normal_off(s, part(du, f), dv.0, v3(0.0, 0.0, 1.0))
    let w = part(dv, f)
    let q = eval(s, du.0, w)
    let off_v = normal_off(s, du.0, w, v3(-c * q.y, 0.0, 1.0))
    assert_true(
      off_u < 0.01 && off_v < 0.01,
      msg="\{note}: \{off_u}° off the plane, \{off_v}° off the saddle",
    )
  }
}

///|
test "tangent_strength_both_ways_leaves_both_faces_tangent" {
  let cases = [(0.5, 2.0), (2.0, 0.5)]
  for s in [0.25, 0.5, 2.0, 3.0] {
    cases.push((s, 1.0))
    cases.push((1.0, s))
    cases.push((s, s))
  }
  for c in [0.0, 0.01] {
    let one = both_ways(c, 1.0, 1.0)
    let (du, dv) = domain(one)
    let far1 = partials_v(one, du.1, dv.0).1
    for it in cases {
      let note = "c = \{c}, \{it.0} \{it.1}"
      let s = both_ways(c, it.0, it.1)
      assert_true(domain(s) == (du, dv))
      meets_both(s, c, note)
      let far = partials_v(s, du.1, dv.0).1
      let off = far.dist(far1.scale(it.0)) / (it.0 * far1.len())
      assert_true(off < 1.0e-9, msg="\{note}: \{off}")
    }
  }
}

///|
test "strength_one_is_the_construction_without_it" {
  let near = 1.0 + @det.powi(2.0, -40)
  let one_way = surfaces_gap(arcs_patch(1.0), arcs_patch(near), 20)
  let both = surfaces_gap(
    both_ways(0.01, 1.0, 1.0),
    both_ways(0.01, near, near),
    20,
  )
  assert_true(one_way < 1.0e-9 && both < 1.0e-9, msg="\{one_way} \{both}")
}

///|
test "strengths_out_of_range_are_refused" {
  let far = () => line(v3(0.0, 10.0, 5.0), v3(10.0, 10.0, 5.0))
  for
    sigma in [
      0.0, 0.099, -1.0, 3.001, @double.not_a_number, @double.infinity, @double.neg_infinity,
    ] {
    let r = refused([far(), flat_edge(G1, sigma)], [])
    assert_true(
      r is StrengthOutOfRange(curve~, strength~) &&
      curve == u_id(1) &&
      strength.reinterpret_as_uint64() == sigma.reinterpret_as_uint64(),
    )
    let r = refused([line(v3(0.0, -1.0, 0.0), v3(0.0, 11.0, 0.0))], [
      flat_edge(G1, sigma),
    ])
    assert_true(r is StrengthOutOfRange(curve~, ..) && curve == v_id(0))
  }
  for sigma in [MIN_STRENGTH, MAX_STRENGTH] {
    let _ = built(
      [flat_edge(G1, sigma), line(v3(0.0, 10.0, 20.0), v3(10.0, 10.0, 20.0))],
      [],
    )
  }
}

///|
test "conditions_on_both_ways_leave_both_faces_tangent" {
  for c in [0.0, 0.01] {
    meets_both(both_ways(c, 1.0, 1.0), c, "c = \{c}")
  }
}

///|
test "conditions_on_both_ways_with_curves_inside" {
  let us = [flat_edge(G1, 1.0)]
  for y in [2.5, 5.0, 7.5, 10.0] {
    us.push(line(v3(0.0, y, 0.0), v3(10.0, y, 0.0)))
  }
  let s = built(us, [
    edge_to(nought, v3(0.0, 10.0, 0.0), v3(1.0, 0.0, 0.0)),
    line(v3(10.0, 0.0, 0.0), v3(10.0, 10.0, 0.0)),
  ])
  for p in grid(s, 10) {
    assert_true(p.z.abs() < 1.0e-9, msg="off the plane")
  }
}

///|
fn sharp_face(c : Double, r : Double, y : Double) -> (Double, Double) {
  let g = @det.exp(-y * y / (r * r))
  (c * y * g, c * g * (1.0 - 2.0 * y * y / (r * r)))
}

///|
/// A plane along x beside a face along y that bends sharply near the corner; the far sides are
/// met with G1 on the plane where `far` says so.
fn sharp_net(c : Double, r : Double, far : (Bool, Bool)) -> NetSurface raise {
  let bump = (at : @values.Vec3) => {
    let (fx, fxy) = sharp_face(c, r, at.y)
    let norm = (1.0 + fx * fx).sqrt()
    let frame : FaceFrame = {
      normal: v3(-fx, 0.0, 1.0).over(norm),
      outward: v3(1.0, 0.0, fx).over(norm),
      form: (0.0, fxy / (norm * norm), 0.0),
    }
    Some(frame)
  }
  let side = (
    a : @values.Vec3,
    b : @values.Vec3,
    held : Bool,
    outward : @values.Vec3,
  ) => if held { edge_to(a, b, outward) } else { line(a, b) }
  let end = v3(10.0, 10.0, 0.0)
  built(
    [
      flat_edge(G1, 1.0),
      side(v3(0.0, 10.0, 0.0), end, far.0, v3(0.0, -1.0, 0.0)),
    ],
    [
      conditioned_curve(t => v3(0.0, 10.0 * t, 0.0), G1, 1.0, bump),
      side(v3(10.0, 0.0, 0.0), end, far.1, v3(-1.0, 0.0, 0.0)),
    ],
  )
}

///|
fn sharp_inside_bounds(
  c : Double,
  r : Double,
  f : Double,
  d : Double,
) -> (Double, Double) {
  let big_d = 100.0 * c
  let beta = f * (1.0 - f)
  let zv = 3.0 * beta * big_d * d * d / (f * f)
  let zu = ((1.0 - 2.0 * f).abs() + 2.0 * beta / f) *
    big_d *
    d *
    d *
    d /
    (f * f)
  let angle = (slope : Double) => degrees(1.25 * @det.atan(slope)) + 0.01
  let (fx, fxy) = sharp_face(c, r, 10.0 * f)
  let across = fx.abs() * (2.0 * d + 3.0 * d * d / (f * f))
  let along = d *
    d *
    (10.0 * fxy.abs() * (1.0 + d / (f * f)) + 2.0 * fx.abs() * d / (f * f * f))
  (angle(@det.hypot(zu, zv) / 10.0), angle(@det.hypot(across, along)))
}

///|
/// The shares the sharp corners are looked at along a side.
fn sharp_shares() -> Array[Double] {
  let out = Array::makei(81, k => @det.powi(share(k, 80), 2))
  for k in 2..<=7 {
    out.push(@det.powi(10.0, -k))
  }
  out
}

///|
test "a_face_bending_sharply_at_a_corner_is_local" {
  let up = v3(0.0, 0.0, 1.0)
  for c in [0.3, 1.0, 3.0, 10.0, 30.0] {
    for r in [0.5, 1.0, 2.0] {
      let note = "c = \{c}, r = \{r}"
      let s = sharp_net(c, r, (false, false))
      let (du, dv) = domain(s)
      for f in sharp_shares() {
        let off = normal_off(s, part(du, f), dv.0, up)
        assert_true(off < 0.01, msg="\{note}: \{off}° off the plane at \{f}")
        let w = part(dv, f)
        let q = eval(s, du.0, w)
        let slope = sharp_face(c, r, q.y).0
        let off = normal_off(s, du.0, w, v3(-slope, 0.0, 1.0))
        assert_true(off < 0.01, msg="\{note}: \{off}° off the face at \{f}")
      }
      for k in 20..<=40 {
        let f = share(k, 40)
        for d in [0.005, 0.02] {
          let (plane_bound, bend_bound) = sharp_inside_bounds(c, r, f, d)
          let off = normal_off(s, part(du, f), part(dv, d), up)
          assert_true(
            off < plane_bound,
            msg="\{note}: \{off}° off the plane \{d} in at \{f}",
          )
          let u = part(du, d)
          let w = part(dv, f)
          let q = eval(s, u, w)
          let (fx, fxy) = sharp_face(c, r, q.y)
          let off = normal_off(s, u, w, v3(-fx, -q.x * fxy, 1.0))
          assert_true(
            off < bend_bound,
            msg="\{note}: \{off}° off the bending face \{d} in at \{f}",
          )
        }
      }
      for p in grid(s, 20) {
        assert_true(
          p.y < 5.0 * r || p.z.abs() < 1.0e-6,
          msg="\{note}: off the plane",
        )
      }
    }
  }
}

///|
test "conditions_on_three_and_four_sides_where_the_faces_disagree" {
  let flat = 0.25 * (16.0 / 9.0 * 1.0e-3 + 1.0e-8) + test_tol.fit
  let up = v3(0.0, 0.0, 1.0)
  for far in [(true, false), (true, true)] {
    for c in [1.0, 10.0] {
      for r in [0.5, 1.0, 2.0] {
        let note = "\{far.1} c = \{c}, r = \{r}"
        let s = sharp_net(c, r, far)
        let (du, dv) = domain(s)
        for f in sharp_shares() {
          for f in [f, 1.0 - f] {
            let edges = [(part(du, f), dv.0), (part(du, f), dv.1)]
            if far.1 {
              edges.push((du.1, part(dv, f)))
            }
            for i, e in edges {
              let off = normal_off(s, e.0, e.1, up)
              assert_true(
                off < 0.01,
                msg="\{note}: \{off}° off the plane, side \{i} at \{f}",
              )
            }
            let w = part(dv, f)
            let q = eval(s, du.0, w)
            let slope = sharp_face(c, r, q.y).0
            let off = normal_off(s, du.0, w, v3(-slope, 0.0, 1.0))
            assert_true(
              off < 0.01,
              msg="\{note}: \{off}° off the bending face at \{f}",
            )
          }
        }
        for p in grid(s, 20) {
          assert_true(
            p.y < 5.0 * r || p.z.abs() < flat,
            msg="\{note}: off the plane",
          )
        }
      }
    }
  }
}

///|
/// A surface known in closed form: its points, its slopes, the parameters of a point, and the
/// distance and normal nearest a point.
priv struct Known {
  k : (Double, Double) -> @values.Vec3
  dk : (Double, Double) -> (@values.Vec3, @values.Vec3)
  inv : (@values.Vec3) -> (Double, Double)
  near : (@values.Vec3) -> (Double, @values.Vec3)
}

///|
fn bilinear(shear : Double) -> Known {
  let h = 10.0 * @det.sin(T_PI / 3.0)
  let dk = (p : Double, q : Double) => {
    (v3(10.0, 0.0, 3.0 * q), v3(shear, h, 3.0 * p))
  }
  let inv = (x : @values.Vec3) => {
    let q = x.y / h
    ((x.x - shear * q) / 10.0, q)
  }
  {
    k: (p, q) => v3(10.0 * p + shear * q, h * q, 3.0 * p * q),
    dk,
    inv,
    near: x => {
      let (p, q) = inv(x)
      let (a, b) = dk(p, q)
      ((x.z - 3.0 * p * q).abs(), unit_of(a.cross(b)))
    },
  }
}

///|
fn sphere_cap() -> Known {
  let c = v3(5.0, 5.0, -15.0)
  let r = 20.0
  let z = (x : Double, y : Double) => {
    (r * r - (x - 5.0) * (x - 5.0) - (y - 5.0) * (y - 5.0)).sqrt()
  }
  {
    k: (p, q) => v3(10.0 * p, 10.0 * q, z(10.0 * p, 10.0 * q) - 15.0),
    dk: (p, q) => {
      let x = 10.0 * p
      let y = 10.0 * q
      let h = z(x, y)
      (
        v3(10.0, 0.0, -10.0 * (x - 5.0) / h),
        v3(0.0, 10.0, -10.0 * (y - 5.0) / h),
      )
    },
    inv: x => (x.x / 10.0, x.y / 10.0),
    near: x => ((x.dist(c) - r).abs(), unit_of(x - c)),
  }
}

///|
fn torus_patch() -> Known {
  let big = 20.0
  let small = 8.0
  let at = (p : Double, q : Double) => {
    (@det.sin(0.5 * p), @det.cos(0.5 * p), @det.sin(q - 0.3), @det.cos(q - 0.3))
  }
  {
    k: (p, q) => {
      let (st, ct, sf, cf) = at(p, q)
      let w = big + small * cf
      v3(w * ct, w * st, small * sf)
    },
    dk: (p, q) => {
      let (st, ct, sf, cf) = at(p, q)
      let w = big + small * cf
      (
        v3(-w * st, w * ct, 0.0).scale(0.5),
        v3(-small * sf * ct, -small * sf * st, small * cf),
      )
    },
    inv: x => {
      let theta = @det.atan2(x.y, x.x)
      let phi = @det.atan2(x.z, @det.hypot(x.x, x.y) - big)
      (theta / 0.5, phi + 0.3)
    },
    near: x => {
      let ring = unit_of(v3(x.x, x.y, 0.0)).scale(big)
      ((x.dist(ring) - small).abs(), unit_of(x - ring))
    },
  }
}

///|
fn known_face(kn : Known, side : Int32) -> (@values.Vec3) -> FaceFrame? {
  at => {
    let (p, q) = (kn.inv)(at)
    let (kp, kq) = (kn.dk)(p, q)
    let outward = match side {
      0 => kq
      1 => -kq
      2 => kp
      _ => -kp
    }
    Some({ normal: unit_of(kp.cross(kq)), outward, form: (0.0, 0.0, 0.0), })
  }
}

///|
fn known_curves(
  kn : Known,
  qs : Array[Double],
  ps : Array[Double],
  g1 : Array[Bool],
  speed : (Double) -> Double,
) -> (Array[NetworkCurve], Array[NetworkCurve]) {
  let one = (f : (Double) -> @values.Vec3, i : Int32, n : Int32, first : Int32) => {
    let side = if i == 0 {
      Some(first)
    } else if i + 1 == n {
      Some(first + 1)
    } else {
      None
    }
    match side {
      Some(side) if g1[side] =>
        conditioned_curve(f, G1, 1.0, known_face(kn, side))
      _ => curve_of(f)
    }
  }
  (
    qs.mapi((i, q) => one(t => (kn.k)(speed(t), q), i, qs.length(), 0)),
    ps.mapi((j, p) => one(t => (kn.k)(p, speed(t)), j, ps.length(), 2)),
  )
}

///|
fn even(t : Double) -> Double {
  t
}

///|
/// The degrees off the known surface's normal along the held sides, 0.005 and 0.02 in from
/// them, and the farthest the surface is from the known one.
fn known_report(
  s : NetSurface,
  kn : Known,
  g1 : Array[Bool],
) -> (Array[Double], Double) raise {
  let (du, dv) = domain(s)
  let worst = [0.0, 0.0, 0.0]
  let place = (side : Int32, f : Double, g : Double) => {
    match side {
      0 => (part(du, f), part(dv, g))
      1 => (part(du, f), part(dv, 1.0 - g))
      2 => (part(du, g), part(dv, f))
      _ => (part(du, 1.0 - g), part(dv, f))
    }
  }
  for side in 0..<4 {
    let (a, b) = place(side, 0.5, 0.0)
    let (p, q) = (kn.inv)(eval(s, a, b))
    let on = [
      q.abs() < 1.0e-6,
      (q - 1.0).abs() < 1.0e-6,
      p.abs() < 1.0e-6,
      (p - 1.0).abs() < 1.0e-6,
    ]
    let mut held = false
    for i in 0..<4 {
      held = held || (on[i] && g1[i])
    }
    if !held {
      continue
    }
    for i, g in [0.0, 0.005, 0.02] {
      for k in 0..<=40 {
        let (a, b) = place(side, share(k, 40), g)
        let (_, n) = (kn.near)(eval(s, a, b))
        worst[i] = fmax(worst[i], normal_off(s, a, b, n))
      }
    }
  }
  let mut far = 0.0
  for p in grid(s, 20) {
    far = fmax(far, (kn.near)(p).0)
  }
  (worst, far)
}

///|
test "tangent_strength_at_known_corners_stays_tangent" {
  let g1 = [true, false, true, false]
  for kn in [bilinear(0.0), sphere_cap(), torus_patch()] {
    for
      it in [
        (0.5, 1.0),
        (1.0, 0.5),
        (0.5, 0.5),
        (2.0, 1.0),
        (1.0, 2.0),
        (2.0, 2.0),
      ] {
      let (us, vs) = known_curves(kn, [0.0, 1.0], [0.0, 1.0], g1, even)
      let s = built(us.map(c => strong(c, it.0)), vs.map(c => strong(c, it.1)))
      let angles = known_report(s, kn, g1).0
      assert_true(angles[0] < 0.01, msg="\{it.0} \{it.1}: \{angles[0]}°")
    }
  }
}

///|
test "conditions_both_ways_with_curves_reversed_and_out_of_order" {
  let flip = (cs : Array[NetworkCurve]) => {
    cs
    .rev()
    .map(c => {
      let f = c.curve.point
      { ..c, curve: NetCurve::plain(t => f(1.0 - t)), }
    })
  }
  let kn = sphere_cap()
  let (us, vs) = known_curves(
    kn,
    [0.0, 0.4, 1.0],
    [0.0, 0.25, 0.6, 1.0],
    [true, false, true, false],
    even,
  )
  let plain = built(us, vs)
  let turned = flip(us)
  turned.swap(0, 1)
  let other = built(turned, flip(vs))
  let (du, dv) = domain(plain)
  let (eu, ev) = domain(other)
  let mut gap = @double.infinity
  for way in [(false, false), (false, true), (true, false), (true, true)] {
    let mut worst = 0.0
    for i in 0..<=20 {
      for j in 0..<=20 {
        let a = share(i, 20)
        let b = share(j, 20)
        let p = eval(plain, part(du, a), part(dv, b))
        let a = if way.0 { 1.0 - a } else { a }
        let b = if way.1 { 1.0 - b } else { b }
        worst = fmax(worst, p.dist(eval(other, part(eu, a), part(ev, b))))
      }
    }
    gap = fmin(gap, worst)
  }
  assert_true(gap < 1.0e-9, msg="\{gap}")
}

///|
test "conditions_both_ways_on_known_surfaces" {
  let g1 = [true, false, true, false]
  let kn = bilinear(0.0)
  let (us, vs) = known_curves(kn, [0.0, 1.0], [0.0, 1.0], g1, even)
  let (angles, far) = known_report(built(us, vs), kn, g1)
  assert_true(
    angles.iter().all(a => a < 0.01) && far < 1.0e-5,
    msg="\{angles[0]} \{angles[1]} \{angles[2]} \{far}",
  )
  for it in [(sphere_cap(), 0.286), (torus_patch(), 1.0)] {
    let (kn, bend) = it
    let (us, vs) = known_curves(kn, [0.0, 1.0], [0.0, 1.0], g1, even)
    let (angles, _) = known_report(built(us, vs), kn, g1)
    assert_true(angles[0] < 0.01, msg="\{angles[0]}")
    for i, d in [0.0, 0.005, 0.02] {
      if i > 0 {
        let bound = 0.01 + degrees(1.5 * bend * d / 3.0)
        assert_true(angles[i] < bound, msg="\{angles[i]}° at \{d} in")
      }
    }
  }
}

///|
fn planes_height(u : Double, w : Double) -> (Double, Double, Double) raise {
  let len = (t : Double) => {
    t / 2.0 * (100.0 + 16.0 * t * t).sqrt() + 12.5 * @det.asinh(0.4 * t)
  }
  let total = len(1.0)
  let z1 = (x : Double) => {
    let t = where_reaches(0.0, 1.0, x, m => len(m) / total)
    (2.0 * t * t, 4.0 * t * total / (100.0 + 16.0 * t * t).sqrt())
  }
  let (zu, dzu) = z1(u)
  let (zw, dzw) = z1(w)
  (
    zu * w * w + zw * u * u - 2.0 * u * u * w * w,
    dzu * w * w + 2.0 * zw * u - 4.0 * u * w * w,
    2.0 * zu * w + dzw * u * u - 4.0 * u * u * w,
  )
}

///|
test "planes_with_rising_far_curves_keep_the_coarse_height" {
  let s = both_ways(0.0, 1.0, 1.0)
  let (du, dv) = domain(s)
  let centre = eval(s, part(du, 0.5), part(dv, 0.5)).z
  let want = planes_height(0.5, 0.5).0
  assert_true(
    (centre - want).abs() < 2.0 * test_tol.fit,
    msg="centre \{centre} vs \{want}",
  )
  for k in 0..<=40 {
    let f = share(k, 40)
    for g in [0.0, 0.005, 0.02] {
      for it in [(f, g), (g, f)] {
        let (a, b) = it
        let d = derivs(s, part(du, a), part(dv, b), (1, 1))
        let (z, zu, zw) = planes_height(a, b)
        let off = fmax(
          fmax((d[0][0].z - z).abs(), (d[1][0].z - zu).abs()),
          (d[0][1].z - zw).abs(),
        )
        assert_true(off < 1.0e-3, msg="\{off} at \{a}, \{b}")
      }
    }
  }
}

///|
test "conditions_both_ways_at_far_corners_and_on_all_sides" {
  let kn = bilinear(0.0)
  let all = [true, true, true, true]
  for
    it in [
      ([false, true, false, true], [0.0, 1.0], [0.0, 1.0]),
      ([true, false, false, true], [0.0, 1.0], [0.0, 1.0]),
      (all, [0.0, 1.0], [0.0, 1.0]),
      (all, [0.0, 0.3, 0.7, 1.0], [0.0, 0.5, 1.0]),
      ([true, false, true, false], [0.0, 0.4, 1.0], [0.0, 0.25, 0.6, 1.0]),
    ] {
    let (g1, qs, ps) = it
    let (us, vs) = known_curves(kn, qs, ps, g1, even)
    let (angles, far) = known_report(built(us, vs), kn, g1)
    assert_true(
      angles.iter().all(a => a < 0.01) && far < 0.0025,
      msg="\{qs.length()} by \{ps.length()}: \{angles[0]} \{far}",
    )
  }
  let kn = sphere_cap()
  let (us, vs) = known_curves(kn, [0.0, 1.0], [0.0, 1.0], all, even)
  let (angles, _) = known_report(built(us, vs), kn, all)
  assert_true(angles[0] < 0.01, msg="\{angles[0]}")
}

///|
test "conditions_both_ways_with_uneven_curves_and_a_small_first_cell" {
  let uneven = (t : Double) => (t + t * t) / 2.0
  let g1 = [true, false, true, false]
  let two = [0.0, 1.0]
  let three = [0.0, 0.01, 1.0]
  for
    it in [
      (0.0, two, uneven, 1.0e-5),
      (0.0, three, even, 1.0e-5),
      (5.0, two, uneven, 0.0038),
      (5.0, three, even, 0.0038),
    ] {
    let (shear, at, speed, near) = it
    let kn = bilinear(shear)
    let (us, vs) = known_curves(kn, at, at, g1, speed)
    let (angles, far) = known_report(built(us, vs), kn, g1)
    assert_true(
      angles.iter().all(a => a < 0.01) && far < near,
      msg="shear \{shear}: \{angles[0]} \{angles[1]} \{angles[2]} \{far}",
    )
  }
}

///|
test "faces_creased_at_a_corner_are_refused" {
  let net = (alpha : Double) => {
    let s = @det.sin(deg(alpha))
    let c = @det.cos(deg(alpha))
    let tilted = conditioned_curve(t => v3(0.0, 10.0 * t, 0.0), G1, 1.0, _ => {
      Some({
        normal: v3(-s, 0.0, c),
        outward: v3(c, 0.0, s),
        form: (0.0, 0.0, 0.0),
      })
    })
    (
      [flat_edge(G1, 1.0), line(v3(0.0, 10.0, 0.0), v3(10.0, 10.0, 0.0))],
      [tilted, line(v3(10.0, 0.0, 0.0), v3(10.0, 10.0, 0.0))],
      v3(-s, 0.0, c),
    )
  }
  let (us, vs, n) = net(0.05)
  let s = built(us, vs)
  let (du, dv) = domain(s)
  assert_true(eval(s, du.0, dv.0).len() < 1.0e-9)
  assert_true(eval(s, du.1, dv.0).dist(v3(10.0, 0.0, 0.0)) < 1.0e-9)
  for f in [0.0, 1.0e-4, 1.0e-3, 0.005, 0.01, 0.02, 0.05, 0.1, 0.25, 0.5, 1.0] {
    let off_u = normal_off(s, part(du, f), dv.0, v3(0.0, 0.0, 1.0))
    if f == 0.0 {
      assert_true((off_u - 0.05).abs() < 0.01, msg="\{off_u}")
    }
    assert_true(off_u < 0.05 + 0.01, msg="\{off_u} at \{f}")
    assert_true(f < 0.005 || off_u < 0.01, msg="\{off_u} at \{f}")
    let off_v = normal_off(s, du.0, part(dv, f), n)
    assert_true(off_v < 0.01, msg="\{off_v} at \{f}")
  }
  let (us, vs, _) = net(0.5)
  let _ = built(us, vs)
  let (us, vs, _) = net(5.0)
  assert_true(
    refused(us, vs) is CreasedCorner(u~, v~, degrees~) &&
    u == u_id(0) &&
    v == v_id(0) &&
    (degrees - 5.0).abs() < 1.0e-6,
  )
}

///|
test "a_curve_leaning_out_of_a_face_is_fitted_by_grading" {
  let net = (theta : Double, kink : Double) => {
    let rise = 10.0 * @det.tan(deg(theta))
    let top = rise + 0.7 * kink
    (
      [flat_edge(G1, 1.0), line(v3(0.0, 10.0, top), v3(10.0, 10.0, 0.0))],
      [
        curve_of(t => v3(0.0, 10.0 * t, rise * t + kink * fmax(t - 0.3, 0.0))),
        line(v3(10.0, 0.0, 0.0), v3(10.0, 10.0, 0.0)),
      ],
    )
  }
  for theta in [0.05, 0.2, 0.5, 0.9] {
    let (us, vs) = net(theta, 0.0)
    let _ = built(us, vs)
  }
  let (us, vs) = net(0.0, 6.0)
  assert_true(refused(us, vs) is NotFitted(what=Curve(id), ..) && id == v_id(0))
}

///|
test "the_g2_check_does_not_depend_on_the_strength" {
  for theta in [0.01, 0.05, 0.1] {
    let h = 10.0 * @det.tan(deg(theta))
    for sigma in [1.0, 0.5, 0.25, 0.1] {
      let _ = built(
        [flat_edge(G2, sigma), line(v3(0.0, 10.0, h), v3(10.0, 10.0, h))],
        [
          line(nought, v3(0.0, 10.0, h)),
          line(v3(10.0, 0.0, 0.0), v3(10.0, 10.0, h)),
        ],
      )
    }
  }
}

///|
test "a_lean_builds_independently_of_tangent_strength" {
  for continuity in [Continuity::G1, G2] {
    for theta in [0.1, 0.15, 0.5] {
      let rise = 10.0 * @det.tan(deg(theta))
      for step in 1..<=30 {
        let _ = built(
          [
            flat_edge(continuity, step.to_double() / 10.0),
            line(v3(0.0, 10.0, rise), v3(10.0, 10.0, 0.0)),
          ],
          [
            curve_of(t => v3(0.0, 10.0 * t, rise * t)),
            line(v3(10.0, 0.0, 0.0), v3(10.0, 10.0, 0.0)),
          ],
        )
      }
    }
  }
}
