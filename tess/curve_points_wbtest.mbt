// The tests of `solidcore-tess/src/curve.rs`.

///|
fn only_chord(chord : Double) -> @mesh.MeshTolerance {
  { chord, angle: None, }
}

///|
test "a_curves_points_stay_within_the_tolerance_and_end_on_its_ends" {
  // The quarter circle of radius 10 about the origin in z = 0 as a rational quadratic.
  let quarter : @brep.Curve = RationalSpline(knots=quadratic, homogeneous=[
    { x: 10.0, y: 0.0, z: 0.0, w: 1.0, },
    { x: 10.0 * MID, y: 10.0 * MID, z: 0.0, w: MID, },
    { x: 0.0, y: 10.0, z: 0.0, w: 1.0, },
  ])
  for chord in [0.1, 0.01, 0.001] {
    let pts = curve_points(quarter, (0.0, 1.0), only_chord(chord))
    let n = pts.length()
    assert_true(n >= 3)
    assert_eq(pts[0], v3(10.0, 0.0, 0.0))
    assert_true(
      pts[n - 1].x.abs() < 1.0e-12 && (pts[n - 1].y - 10.0).abs() < 1.0e-12,
    )
    for p in pts {
      assert_true((@det.hypot(p.x, p.y) - 10.0).abs() < 1.0e-9)
    }
    for i in 1..<n {
      let m = (pts[i - 1] + pts[i]).scale(0.5)
      assert_true(10.0 - @det.hypot(m.x, m.y) <= chord * 1.0001)
    }
  }
}

///|
test "a_straight_spline_is_one_chord_and_a_bad_interval_is_refused" {
  let line : @brep.Curve = Spline(knots=quadratic, points=[
    v3(0.0, 0.0, 0.0),
    v3(5.0, 0.0, 0.0),
    v3(10.0, 0.0, 0.0),
  ])
  let display : @mesh.MeshTolerance = {
    chord: 0.01,
    angle: Some(DisplayQuality::Normal.angle()),
  }
  assert_eq(curve_points(line, (0.0, 1.0), display), [
    v3(0.0, 0.0, 0.0),
    v3(10.0, 0.0, 0.0),
  ])
  for interval in [(1.0, 0.0), (0.0, @double.not_a_number)] {
    let invalid = try {
      curve_points(line, interval, only_chord(0.01)) |> ignore
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(invalid)
  }
}

///|
test "a_closed_curve_starts_from_four_segments" {
  // A full circle of radius 10 from four rational quadratic quarters; one coarse chord.
  let circle : @brep.Curve = RationalSpline(
    knots=[0.0, 0.0, 0.0, 1.0, 1.0, 2.0, 2.0, 3.0, 3.0, 4.0, 4.0, 4.0],
    homogeneous=Array::makei(9, k => {
      let a = circle_control(k)
      { x: 10.0 * a.x * a.z, y: 10.0 * a.y * a.z, z: 0.0, w: a.z, }
    }),
  )
  assert_eq(curve_points(circle, (0.0, 4.0), only_chord(100.0)).length(), 5)
}

///|
test "a_closed_curves_points_close_on_themselves_and_sag_within_tolerance_across_the_seam" {
  let hexagon = [
    v3(10.0, 0.0, 0.0),
    v3(5.0, 8.0, 1.0),
    v3(-5.0, 8.0, 0.0),
    v3(-10.0, 0.0, -1.0),
    v3(-5.0, -8.0, 0.0),
    v3(5.0, -8.0, 2.0),
  ]
  for degree in [2, 3, 5] {
    // The polygon repeating its first `degree` points after its last, on unclamped uniform
    // knots whose domain is [0, 1].
    let curve : @brep.Curve = Spline(
      knots=Array::makei(6 + 2 * degree + 1, i => (i - degree).to_double() / 6.0),
      points=Array::makei(6 + degree, i => hexagon[i % 6]),
    )
    guard! CurveEval::of(curve) is Ok(eval)
    let at = (t : Double) => {
      match eval.point(t) {
        Some(p) => p
        None => raise TessError::Failed("no point at \{t}")
      }
    }
    for
      tolerance in [
        only_chord(0.01),
        { chord: 0.05, angle: Some(DisplayQuality::Normal.angle()), },
      ] {
      let pts = curve_points(curve, (0.0, 1.0), tolerance)
      // The ends are one point: the polyline closes on itself.
      assert_true(pts[0].dist(pts[pts.length() - 1]) < 1.0e-12)
      assert_true(pts.length() >= 5)
      // The edge sampling the mesher uses for a closed edge gives the same points.
      let (tol, turn) = tolerance_rules(tolerance, 0.0)
      let nodes = bisect_at(
        at,
        t => eval.derivs(t).map(d => d.1),
        (0.0, 1.0),
        (at(0.0), at(1.0)),
        4,
        { tol, max_len: inf, turn, },
        (_, _) => inf,
      )
      assert_eq(nodes.points, pts)
      assert_true(nodes.capped is None)
      // Every chord, the first and last at the seam among them, within the tolerance of its
      // arc at the points the sampling checks.
      let off = (q : @values.Vec3, i : Int32) => {
        q.dist_to_segment(pts[i - 1], pts[i])
      }
      for i in 1..<pts.length() {
        let t = nodes.params[i - 1]
        for f in [0.25, 0.5, 0.75] {
          assert_true(off(at(t + f * (nodes.params[i] - t)), i) <= tol)
        }
      }
      // Across the wrap, read as a loop: the curve on either side of the seam stays near the
      // chords that meet there.
      for i in 0..<101 {
        let t = i.to_double() / 1000.0
        for u in [t, 1.0 - t] {
          let q = at(u)
          let mut near = inf
          for k in 1..<pts.length() {
            near = near.fmin(off(q, k))
          }
          assert_true(near <= 1.5 * tol)
        }
      }
    }
  }
}

///|
/// An edge drawn on its own is the polyline the body's mesh has where nothing asks for more.
test "an edge's points are the body's own" {
  let b = record(f_cylinder_r10_h5)
  let size = body_size(b)
  let spec = Spec::Display(Normal)
  let m = tessellate(b, spec)
  for ei in 0..<b.edges.length() {
    let pts = edge_curve_points(b, ei, spec.tolerance(size), size)
    let n = pts.length()
    assert_eq(pts[0], m.edges[ei][0])
    assert_eq(pts[n - 1], m.edges[ei][m.edges[ei].length() - 1])
    assert_true(n <= m.edges[ei].length())
  }
}

///|
/// The mesh is the same bits on every target: a hash of every coordinate and triangle of a pin
/// with a cross hole, a torus and a cone, as wasm-gc makes them.
test "meshes are the same bits on every target" {
  let mut hash = 0xcbf29ce484222325UL
  let add = (x : UInt64) => hash = (hash ^ x) * 0x100000001b3UL
  for packed in [f_cylinder_with_cross_hole, f_torus_6_1_5, s_own2_p_cone] {
    let b = record(packed)
    let m = tessellate(b, Display(Normal))
    for list in [m.positions, m.normals] {
      for p in list {
        add(p.x.reinterpret_as_uint64())
        add(p.y.reinterpret_as_uint64())
        add(p.z.reinterpret_as_uint64())
      }
    }
    for t in m.triangles {
      add(t.0.to_uint64())
      add(t.1.to_uint64())
      add(t.2.to_uint64())
    }
    let q = measure(b)
    add(q.volume.reinterpret_as_uint64())
    add(q.area.reinterpret_as_uint64())
  }
  assert_eq(hash, 17077911406551350344UL)
}
