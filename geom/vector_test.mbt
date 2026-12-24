///|
fn near(a : Double, b : Double) -> Bool {
  (a - b).abs() < 1.0e-12
}

///|
test "direction_between is the unit from one point to the other" {
  let v = @values.vec3
  let o = @values.vec3_zero
  assert_eq(
    @geom.direction_between(v(1.0, 2.0, 3.0), v(1.0, 2.0, 7.0)),
    Some(v(0.0, 0.0, 1.0)),
  )
  let d = @geom.direction_between(o, v(-3.0, 4.0, 0.0)).unwrap()
  assert_true(
    (d.x + 0.6).abs() < 1.0e-15 && (d.y - 0.8).abs() < 1.0e-15 && d.z == 0.0,
  )
  assert_eq(@geom.direction_between(v(5.0, 5.0, 5.0), v(5.0, 5.0, 5.0)), None)
  assert_eq(@geom.direction_between(o, v(nan, 0.0, 1.0)), None)
}

///|
test "reach_along is the least and greatest projection" {
  let v = @values.vec3
  let x = @values.vec3_x
  let pts = [v(0.0, 0.0, 8.0), v(100.0, 60.0, 8.0), v(10.0, -5.0, 2.0)]
  assert_eq(
    @geom.reach_along(pts, @values.vec3_z),
    Some({ near: 2.0, far: 8.0, at_far: v(0.0, 0.0, 8.0), }),
  )
  let r = @geom.reach_along(pts, v(0.0, 0.0, -1.0)).unwrap()
  assert_eq((r.near, r.far), (-8.0, -2.0))
  assert_eq(@geom.reach_along(pts, x).unwrap().at_far, v(100.0, 60.0, 8.0))
  assert_eq(@geom.reach_along([], x), None)
  assert_eq(@geom.reach_along([v(inf, 0.0, 0.0)], x), None)
}

///|
/// A whole circle of radius 10 about +Z at the origin reaches 10 along X wherever its
/// seam is, at (10, 0, 0); tilted 60° off its axis it reaches 10 sin 60°.
test "a whole circle reaches its radius wherever its seam lies" {
  let v = @values.vec3
  let z = @values.vec3_z
  let tau = 2.0 * pi
  for seam in [v(10.0, 0.0, 0.0), v(0.0, -10.0, 0.0), v(-6.0, 8.0, 0.0)] {
    let r = @geom.arc_reach_along(
      @values.vec3_zero,
      z,
      10.0,
      tau,
      (seam, seam),
      seam,
      @values.vec3_x,
      1.0e-9,
    ).unwrap()
    assert_true(near(r.far, 10.0) && near(r.near, -10.0))
    assert_true(near(r.at_far.x, 10.0) && r.at_far.y.abs() < 1.0e-12)
  }
  let seam = v(0.0, 10.0, 4.0)
  let raised = d => {
    @geom.arc_reach_along(
      v(0.0, 0.0, 4.0),
      z,
      10.0,
      tau,
      (seam, seam),
      v(0.0, -10.0, 4.0),
      d,
      1.0e-9,
    ).unwrap()
  }
  let r = raised(v(3.0.sqrt() / 2.0, 0.0, 0.5))
  assert_true(near(r.far, 2.0 + 10.0 * 3.0.sqrt() / 2.0))
  // Along the axis every point is level: centre's height.
  let r = raised(z)
  assert_true(near(r.far, 4.0) && near(r.near, 4.0))
}

///|
/// A quarter arc from (10, 0) to (0, 10) about +Z holds its extreme along (1, 1) at
/// 45°, but not the one along -X, which is its end at x = 0; given its ends either way
/// round, the same.
test "an arc keeps only the extremes on it" {
  let v = @values.vec3
  let reach = (span, a, b, mid, d) => {
    @geom.arc_reach_along(
      @values.vec3_zero,
      @values.vec3_z,
      10.0,
      span,
      (a, b),
      mid,
      d,
      1.0e-9,
    )
  }
  let quarter = pi / 2.0
  let a = v(10.0, 0.0, 0.0)
  let b = v(0.0, 10.0, 0.0)
  let half = 10.0 * 0.5.sqrt()
  let mid = v(half, half, 0.0)
  let d = v(0.5.sqrt(), 0.5.sqrt(), 0.0)
  for e in [(a, b), (b, a)] {
    let r = reach(quarter, e.0, e.1, mid, d).unwrap()
    assert_true(near(r.far, 10.0) && near(r.near, half))
    let r = reach(quarter, e.0, e.1, mid, v(-1.0, 0.0, 0.0)).unwrap()
    assert_true(near(r.far, 0.0) && near(r.near, -10.0))
  }
  // A half circle from (10, 0) to (-10, 0): its middle says which half. Through
  // (0, 10) it reaches 10 along +Y; through (0, -10) (the arc from (-10, 0) round to
  // (10, 0)) only 0.
  let c = v(-10.0, 0.0, 0.0)
  let y = @values.vec3_y
  let upper = reach(pi, a, c, v(0.0, 10.0, 0.0), y).unwrap()
  assert_true(near(upper.far, 10.0) && near(upper.near, 0.0))
  let lower = reach(pi, a, c, v(0.0, -10.0, 0.0), y).unwrap()
  assert_true(near(lower.far, 0.0) && near(lower.near, -10.0))
  // Ends that no turn of `span` joins: refused.
  assert_eq(reach(quarter, a, c, mid, @values.vec3_x), None)
}

///|
/// A direction along a panel's normal, against it or square to it is aligned; one in
/// between is not, nor one a little past the tolerance; a direction aligned with any one
/// normal of several is.
test "a direction is aligned when parallel or square to a normal and not when slanted" {
  let v = @values.vec3
  let x = @values.vec3_x
  let z = @values.vec3_z
  let aligned = (d, ns : Array[@values.Vec3]) => {
    @geom.square_or_parallel_to_any(d, ns, 1.0e-4)
  }
  assert_true(aligned(v(0.0, 0.0, 3.0), [z]), msg="parallel")
  assert_true(aligned(v(0.0, 0.0, -3.0), [z]), msg="against it")
  assert_true(aligned(v(2.0, -5.0, 0.0), [z]), msg="square to it")
  assert_true(aligned(v(1.0, 0.0, 5.0e-5), [z]), msg="within the tolerance")
  assert_false(aligned(v(1.0, 0.0, 2.0e-4), [z]), msg="past it")
  assert_false(aligned(v(1.0, 0.0, 1.0), [z]), msg="slanted")
  assert_false(aligned(v(1.0, 1.0, 1.0), [z, x]), msg="slanted to both")
  assert_true(aligned(v(1.0, 0.0, 0.0), [z, x]), msg="aligned with one")
}

///|
/// No normal, or a direction with no length, is not aligned.
test "nothing is aligned with no normal or no direction" {
  let z = @values.vec3_z
  assert_false(@geom.square_or_parallel_to_any(z, [], 1.0e-4))
  assert_false(@geom.square_or_parallel_to_any(@values.vec3_zero, [z], 1.0e-4))
}

///|
/// Not in the original here (solidcore's tests pin these to the kernel): the functions
/// no other test reaches.
test "vector odds and ends" {
  let v = @values.vec3
  let (x, y, z) = (@values.vec3_x, @values.vec3_y, @values.vec3_z)
  let o = @values.vec3_zero
  assert_eq(@geom.triple_product(x, y, z), 1.0)
  assert_eq(@geom.triple_product(y, x, z), -1.0)
  assert_eq(@geom.max_dimension(v(-1.0, 2.0, -3.0)), 3.0)
  assert_eq(@geom.vector_unit(v(0.0, 3.0, 4.0)), Some(v(0.0, 0.6, 0.8)))
  assert_eq(@geom.vector_unit(v(1.0e-13, 0.0, 0.0)), None)
  // Scaled first, so a length whose square overflows or vanishes still has a unit.
  assert_eq(
    @geom.vector_length_and_unit(v(0.0, 0.0, -1.0e300)),
    Some((1.0e300, v(0.0, 0.0, -1.0))),
  )
  assert_eq(
    @geom.vector_length_and_unit(v(1.0e-300, 0.0, 0.0)),
    Some((1.0e-300, x)),
  )
  assert_eq(@geom.vector_length_and_unit(o), None)
  assert_eq(@geom.vector_direction_cosine(x.scale(3.0), -x, 0.0), Some(-1.0))
  assert_eq(@geom.vector_direction_cosine(x, y, -1.0), None)
  assert_true(@geom.directions_aligned(x, -x, 0.9, true))
  assert_false(@geom.directions_aligned(x, -x, 0.9, false))
  let far = @geom.box_max_distance_to_point(
    v(3.0, 0.0, 0.0),
    v(0.0, 4.0, 0.0),
    o,
  )
  assert_eq(far, Some(5.0))
  assert_eq(@geom.box_max_distance_to_point(v(nan, 0.0, 0.0), o, o), None)
  assert_eq(@geom.signed_unit_angle(z, x, y), Some(pi / 2.0))
  assert_eq(@geom.signed_unit_angle(z, y, x), Some(-pi / 2.0))
  assert_eq(@geom.signed_unit_angle(z, x, -x), Some(pi))
  assert_eq(@geom.signed_unit_angle(z, x, z), None)
  assert_eq(@geom.vector_angle_between(x, -x, 1.0e-24), Some(pi))
  assert_eq(@geom.vector_angle_between(x, y, 1.0e-24), Some(pi / 2.0))
  assert_eq(@geom.vector_angle_between(x, o, 1.0e-24), None)
  assert_eq(@geom.parallel_sense(x, -x, 1.0, 1.0e-24), (true, Some(true)))
  assert_eq(@geom.parallel_sense(x, y, 1.0, 1.0e-24), (false, Some(false)))
  assert_eq(@geom.parallel_sense(x, o, 1.0, 1.0e-24), (false, None))
  let d = v(1.0e200, 0.0, 0.0)
  assert_eq(@geom.with_sense_of(x, -x, 1.0e-24), Some(-x))
  assert_eq(@geom.with_sense_of(d, x, 1.0e-24), Some(d))
  assert_eq(@geom.with_sense_of(o, x, 1.0e-24), None)
  assert_eq(@geom.unit_ortho_vectors(x, None), (x, y, z))
  assert_eq(@geom.unit_ortho_vectors(y, None), (y, z, x))
  assert_eq(@geom.unit_ortho_vectors(x, Some(v(5.0, 0.0, 2.0))), (x, z, -y))
  let refused = try {
    @geom.unit_ortho_vectors(o, None) |> ignore
    None
  } catch {
    e => Some(e)
  }
  assert_eq(refused, Some(@geom.OrthoRefused::NoLength))
}
