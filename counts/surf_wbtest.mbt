// The tests of solidcore/crates/cad-geom/src/surf.rs that touch what is ported, and that of
// `same_revolution` in solidcore-kernel/src/query/same_surface.rs.

///|
fn frame(o : Vec3, x : Vec3, y : Vec3) -> @brep.Frame {
  { origin: o, x_axis: x, y_axis: y, }
}

///|
let at_123 : @brep.Frame = {
  origin: { x: 1.0, y: 2.0, z: 3.0, },
  x_axis: @values.vec3_x,
  y_axis: @values.vec3_y,
}

///|
fn surf(s : @brep.Surface, out : Bool) -> Surf {
  guard! Surf::from(s, out) is Some(found)
  found
}

///|
test "planes_face_out_of_the_material" {
  let o = vec3(0.0, 0.0, 5.0)
  guard! surf(
      Plane(origin=o, u_axis=vec3(2.0, 0.0, 0.0), v_axis=vec3(0.0, 3.0, 0.0)),
      false,
    )
    is Plane(n~, d~)
  assert_eq((n, d), (vec3(0.0, 0.0, -1.0), -5.0))
  let through = surf(
    PlaneThrough(
      origin=o,
      u_point=vec3(1.0, 0.0, 5.0),
      v_point=vec3(0.0, 1.0, 5.0),
    ),
    true,
  )
  let axes = surf(
    Plane(
      origin=vec3(7.0, 8.0, 5.0),
      u_axis=@values.vec3_x,
      v_axis=@values.vec3_y,
    ),
    true,
  )
  assert_true(through.same(axes, 1.0e-12))
  let none = Surf::from(
    Plane(
      origin=@values.vec3_zero,
      u_axis=@values.vec3_x,
      v_axis=vec3(2.0, 0.0, 0.0),
    ),
    true,
  )
  assert_true(none is None)
}

///|
test "a_cone_has_its_apex_where_the_radius_runs_out" {
  let cone = (half_angle : Double) => {
    surf(Cone(frame=at_123, radius_at_origin=1.0, half_angle~), true)
  }
  guard! cone(PI / 4.0) is Cone(v~, a~, half~, ..)
  assert_true(v.dist(vec3(1.0, 2.0, 2.0)) < 1.0e-12)
  assert_eq((a, half), (@values.vec3_z, PI / 4.0))
  guard! cone(-PI / 4.0) is Cone(a~, half~, ..)
  assert_true(a.dist(vec3(0.0, 0.0, -1.0)) == 0.0)
  assert_eq(half, PI / 4.0)
}

///|
test "same_surfaces_need_the_same_outward_side" {
  let c = surf(Cylinder(frame=at_123, radius=2.0), true)
  // The same axis, from another point on it and running the other way.
  let turned = frame(vec3(1.0, 2.0, -7.0), @values.vec3_y, @values.vec3_x)
  assert_true(c.same(surf(Cylinder(frame=turned, radius=2.0), true), 1.0e-9))
  assert_true(!c.same(surf(Cylinder(frame=at_123, radius=2.0), false), 1.0e-9))
  let ball = (radius : Double) => {
    surf(BallPatch(center=@values.vec3_zero, radius~), true)
  }
  assert_true(ball(1.0).same(ball(1.0 + 1.0e-12), 1.0e-9))
  assert_true(!ball(1.0).same(c, 1.0e-9))
  let torus = (major_radius : Double) => {
    surf(
      Torus(frame=at_123, major_radius~, minor_radius=1.0, tube_start=0.0),
      true,
    )
  }
  assert_true(torus(5.0).same(torus(5.0), 1.0e-9))
  assert_true(!torus(5.0).same(torus(5.0 + 1.0e-3), 1.0e-9))
}

///|
let no_move : Array[HPoint] = [
  { x: 1.0, y: 0.0, z: 0.0, w: 0.0, },
  { x: 0.0, y: 1.0, z: 0.0, w: 0.0, },
  { x: 0.0, y: 0.0, z: 1.0, w: 0.0, },
  { x: 0.0, y: 0.0, z: 0.0, w: 1.0, },
]

///|
fn turned(
  points : Array[Vec3],
  axis~ : Vec3 = @values.vec3_z,
  origin~ : Vec3 = @values.vec3_zero,
  forward~ : Bool = false,
) -> @brep.Surface {
  PlacedRevolution(
    profile=Spline(knots=[0.0, 0.0, 0.0, 1.0, 1.0, 1.0], points~),
    origin~,
    axis~,
    matrix=no_move,
    forward~,
  )
}

///|
test "same_revolution_matches_rotated_and_reversed_halves_and_rejects_opposite_sides" {
  let half_pos = turned([
    vec3(20.0, 0.0, 0.0),
    vec3(24.0, 0.0, 15.0),
    vec3(20.0, 0.0, 30.0),
  ])
  // Second 180-degree half in the -X half-plane.
  let half_neg = turned([
    vec3(-20.0, 0.0, 0.0),
    vec3(-24.0, 0.0, 15.0),
    vec3(-20.0, 0.0, 30.0),
  ])
  // Same wall with reversed v parameterization and flipped forward flag.
  let half_rev_v = turned(
    [vec3(0.0, 20.0, 30.0), vec3(0.0, 24.0, 15.0), vec3(0.0, 20.0, 0.0)],
    forward=true,
  )
  let thicker = turned([
    vec3(20.0, 0.0, 0.0),
    vec3(25.0, 0.0, 15.0),
    vec3(20.0, 0.0, 30.0),
  ])
  assert_true(same_revolution(half_pos, true, half_neg, true, 1.0e-6))
  assert_true(same_revolution(half_pos, true, half_rev_v, true, 1.0e-6))
  // Opposite outward side must not merge.
  assert_true(!same_revolution(half_pos, true, half_neg, false, 1.0e-6))
  // Distinct profile bulge must not merge.
  assert_true(!same_revolution(half_pos, true, thicker, true, 1.0e-6))
  // Axis-gap check must be symmetric when origins sit far apart along the axis.
  let tilt = 1.0e-6
  let tilted = vec3(tilt, 0.0, (1.0 - tilt * tilt).sqrt())
  let line = (z0 : Double, z1 : Double, z2 : Double) => {
    [vec3(20.0, 0.0, z0), vec3(20.0, 0.0, z1), vec3(20.0, 0.0, z2)]
  }
  let high = line(1000.0, 1000.5, 1001.0)
  let high_a = turned(high)
  let high_b = turned(high, origin=vec3(0.0, 0.0, 1000.0), axis=tilted)
  assert_eq(
    same_revolution(high_a, true, high_b, true, 1.0e-4),
    same_revolution(high_b, true, high_a, true, 1.0e-4),
  )
  // Parallel axes offset by 0.75 * tol sharing a world-space line differ by 1.5 * tol on the
  // opposite side and must not merge.
  let tol = 1.0e-3
  let low = line(0.0, 15.0, 30.0)
  let off_b = turned(low, origin=vec3(0.75 * tol, 0.0, 0.0))
  assert_true(!same_revolution(turned(low), true, off_b, true, tol))
  // Profiles far from the origin with a small axis tilt drift by ~1.0 at z = 1e6 and must not
  // merge at tol = 1e-3.
  let far = line(1.0e6, 1.0e6 + 15.0, 1.0e6 + 30.0)
  assert_true(
    !same_revolution(turned(far), true, turned(far, axis=tilted), true, 1.0e-3),
  )
  // A small middle-weight perturbation shifts the barrel's midpoint past tol = 1e-12.
  let w1 = 1.0 + 4.656612873077393e-10 // 1 + 2^-31
  let rat_b : @brep.Surface = PlacedRevolution(
    profile=RationalSpline(knots=[0.0, 0.0, 0.0, 1.0, 1.0, 1.0], homogeneous=[
      { x: 20.0, y: 0.0, z: 0.0, w: 1.0, },
      { x: 24.0 * w1, y: 0.0, z: 15.0 * w1, w: w1, },
      { x: 20.0, y: 0.0, z: 30.0, w: 1.0, },
    ]),
    origin=@values.vec3_zero,
    axis=@values.vec3_z,
    matrix=no_move,
    forward=false,
  )
  assert_true(!same_revolution(half_pos, true, rat_b, true, 1.0e-12))
}

///|
/// The barrel of `half_pos` above as a rational net over a quarter turn from `from`, its sweep
/// along u or v.
fn barrel(from : Double, bulge : Double, along_u : Bool) -> @brep.Surface {
  let w = 0.5.sqrt()
  let turn = [0.0, PI / 4.0, PI / 2.0].map(a => from + a)
  let rows = [(20.0, 0.0), (bulge, 15.0), (20.0, 30.0)].map(p => {
    turn.mapi((i, a) => {
      // The middle control point lies r / w out, its weight w.
      let r = p.0
      let wi = if i == 1 { w } else { 1.0 }
      HPoint::{ x: r * @det.cos(a), y: r * @det.sin(a), z: p.1 * wi, w: wi, }
    })
  })
  let knots = [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]
  let net = if along_u {
    Array::makei(3, i => rows.map(r => r[i]))
  } else {
    rows
  }
  RationalSpline(u_knots=knots, v_knots=knots.copy(), homogeneous=net)
}

///|
/// New in this port: rational nets read as revolutions.
test "rational quarters of one barrel are one surface" {
  let same = (a, a_out, b, b_out) => same_revolution(a, a_out, b, b_out, 1.0e-6)
  let first = barrel(0.0, 24.0, true)
  let next = barrel(PI / 2.0, 24.0, true)
  assert_true(same(first, true, next, true))
  assert_true(!same(first, true, next, false))
  assert_true(!same(first, true, barrel(PI / 2.0, 24.1, true), true))
  // Its sweep along v, its own normal is the other way round.
  let across = barrel(PI / 2.0, 24.0, false)
  assert_true(same(first, true, across, false))
  assert_true(!same(first, true, across, true))
  // And the revolution itself: angle × profile points outward, as u × v of the first does.
  let whole = turned([
    vec3(20.0, 0.0, 0.0),
    vec3(24.0, 0.0, 15.0),
    vec3(20.0, 0.0, 30.0),
  ])
  assert_true(same(first, true, whole, true))
  // A net that is no revolution.
  guard! first is RationalSpline(u_knots~, v_knots~, homogeneous~)
  let bent = homogeneous.map(r => r.copy())
  bent[2][1] = { ..bent[2][1], x: bent[2][1].x + 0.01, }
  let bent : @brep.Surface = RationalSpline(
    u_knots~,
    v_knots~,
    homogeneous=bent,
  )
  assert_true(!same(bent, true, next, true))
}

///|
/// Meridians of the same shape with other controls: one of degree 3.
test "meridians that run together by other controls" {
  let q = [vec3(20.0, 0.0, 0.0), vec3(24.0, 0.0, 15.0), vec3(20.0, 0.0, 30.0)]
  let raised = [
    q[0],
    q[0].scale(1.0 / 3.0) + q[1].scale(2.0 / 3.0),
    q[2].scale(1.0 / 3.0) + q[1].scale(2.0 / 3.0),
    q[2],
  ]
  let cubic = (points : Array[Vec3]) => {
    @brep.Surface::PlacedRevolution(
      profile=Spline(knots=[0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0], points~),
      origin=@values.vec3_zero,
      axis=@values.vec3_z,
      matrix=no_move,
      forward=false,
    )
  }
  assert_true(same_revolution(turned(q), true, cubic(raised), true, 1.0e-6))
  raised[1] = raised[1] + vec3(1.0e-3, 0.0, 0.0)
  assert_true(!same_revolution(turned(q), true, cubic(raised), true, 1.0e-6))
}
