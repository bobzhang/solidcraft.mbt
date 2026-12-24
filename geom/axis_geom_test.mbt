// The tests of `axis_geom.rs`.

///|
/// Directions within the slack of square are square; (1, 0, 0) and
/// (1, 1e-6, 0)/|..| are not.
test "directions are square within the slack" {
  let v = @values.vec3
  let x = v(1.0, 0.0, 0.0)
  assert_true(@geom.is_square_to(x, v(0.0, 1.0, 0.0), 0.0))
  assert_true(@geom.is_square_to(x, v(1.0e-10, 1.0, 0.0), 1.0e-9))
  assert_false(@geom.is_square_to(x, v(1.0e-8, 1.0, 0.0), 1.0e-9))
  assert_false(@geom.is_square_to(x, x, 1.0e-9))
}

///|
/// A direction slanted out of the xy plane runs along its shadow there; one along the
/// normal runs nowhere.
test "a direction runs in a plane along its shadow" {
  let plane = @geom.plane_from_normal(@values.vec3_zero, @values.vec3_z).unwrap()
  let d = plane.dir_to_world(@values.vec2(3.0, 4.0)) + plane.normal().scale(7.0)
  let run = @geom.direction_in_plane(plane, d).unwrap()
  assert_true((run.x - 0.6).abs() < 1.0e-15 && (run.y - 0.8).abs() < 1.0e-15)
  assert_eq(@geom.direction_in_plane(plane, plane.normal().scale(5.0)), None)
}

///|
/// Points round a circle about the z axis turn by a full turn each way they go,
/// whatever the axis's height or the circle's radius; half a circle by half a turn;
/// and points that go out and back across a quarter by nothing.
test "a run of points turns round an axis" {
  let v = @values.vec3
  let tau = 2.0 * pi
  let turn = (points : ArrayView[@values.Vec3]) => {
    @geom.winding_turn(
      points,
      v(1.0, 2.0, -5.0),
      v(0.0, 0.0, 1.0),
      v(1.0, 0.0, 0.0),
    )
  }
  let round = (from : Double, to : Double, n : Int32) => {
    Array::makei(n + 1, k => {
      let a = from + (to - from) * k.to_double() / n.to_double()
      v(1.0 + 3.0 * @det.cos(a), 2.0 + 3.0 * @det.sin(a), 7.0)
    })
  }
  assert_true((turn(round(0.0, tau, 16)) - tau).abs() < 1.0e-12)
  assert_true((turn(round(tau, 0.0, 16)) + tau).abs() < 1.0e-12)
  assert_true((turn(round(1.0, 1.0 + pi, 8)) - pi).abs() < 1.0e-12)
  let there_and_back = round(0.0, 1.5, 4)
  there_and_back.append(round(1.5, 0.0, 4))
  assert_true(turn(there_and_back).abs() < 1.0e-12)
  assert_eq(turn(round(0.0, 1.0, 1)[:1]), 0.0)
}

///|
/// Points reach along an axis by their offsets along its unit direction, however long
/// the axis is given.
test "points reach along an axis" {
  let v = @values.vec3
  let points = [v(4.0, 9.0, 1.0), v(-2.0, 0.0, 3.0), v(0.0, -1.0, 2.5)]
  let span = (points : Array[@values.Vec3], axis) => {
    @geom.span_along_axis(points, v(0.0, 0.0, 2.0), axis)
  }
  assert_eq(span(points, v(0.0, 0.0, 10.0)), Some((-1.0, 1.0)))
  assert_eq(span(points, v(-2.0, 0.0, 0.0)), Some((-4.0, 2.0)))
  assert_eq(span([], v(0.0, 0.0, 1.0)), None)
  assert_eq(span(points, @values.vec3_zero), None)
}

///|
/// On a hole's wall about the z axis the normal out of the material points to the
/// axis; on a boss's, away from it; a direction along the axis, or a point on it,
/// points to it nowhere.
test "a direction at a point points to an axis" {
  let v = @values.vec3
  let axis = v(0.0, 0.0, 1.0)
  let wall = v(4.0, 1.0, 6.0)
  let inward = v(-1.0, 0.0, 0.0)
  let points = (direction, point, slack) => {
    @geom.points_to_axis(direction, point, v(1.0, 1.0, 0.0), axis, slack)
  }
  assert_true(points(inward, wall, 1.0e-6))
  assert_false(points(-inward, wall, 1.0e-6))
  assert_false(points(axis, wall, 1.0e-6))
  // Barely past square: below the slack's cosine, not past it.
  let slanted = v(-1.0e-7, 1.0, 0.0)
  assert_false(points(slanted, wall, 1.0e-6))
  assert_true(points(slanted, wall, 1.0e-8))
  assert_false(points(inward, v(1.0, 1.0, 9.0), 1.0e-6))
}

///|
/// A cone of half angle 45° with its apex at the origin about z, in the box -1..1 by
/// -1..1 by -2..3: 3 wide on the half above the apex, 2 on the half below; a box all
/// below the apex has none of the half above.
test "a cone is as wide as the box reaches along its half" {
  let v = @values.vec3
  let apex = @values.vec3_zero
  let axis = v(0.0, 0.0, 1.0)
  let half = pi / 4.0
  let (min, max) = (v(-1.0, -1.0, -2.0), v(1.0, 1.0, 3.0))
  let within = @geom.cone_radius_within
  let up = within(apex, axis, half, v(0.5, 0.0, 0.5), min, max)
  assert_true((up - 3.0).abs() < 1.0e-15)
  let down = within(apex, axis, half, v(0.5, 0.0, -0.5), min, max)
  assert_true((down - 2.0).abs() < 1.0e-15)
  let below = v(1.0, 1.0, -1.0)
  assert_eq(within(apex, axis, half, v(0.0, 0.5, 1.0), min, below), 0.0)
}

///|
/// The cone's width is the most over the box's corners of how far each is along the
/// half, bit for bit, as a caller that took the corners one by one had it.
test "a cone is as wide as its farthest box corner" {
  let v = @values.vec3
  let apex = v(0.3, -1.7, 2.9)
  let axis = v(0.6, 0.0, 0.8)
  let (min, max) = (v(-3.1, -2.2, 0.4), v(5.3, 1.9, 7.7))
  for on in [v(4.0, 0.0, 6.0), v(-4.0, 0.0, -6.0)] {
    let way = if (on - apex).dot(axis) >= 0.0 { axis } else { -axis }
    let mut far = 0.0
    for x in [min.x, max.x] {
      for y in [min.y, max.y] {
        for z in [min.z, max.z] {
          far = @geom.cmax(far, (v(x, y, z) - apex).dot(way))
        }
      }
    }
    let width = @geom.cone_radius_within(apex, axis, 0.3, on, min, max)
    assert_eq(
      width.reinterpret_as_uint64(),
      (far * @det.tan(0.3)).reinterpret_as_uint64(),
    )
  }
}
