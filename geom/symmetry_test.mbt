// The tests of `symmetry.rs`.

///|
/// About z = 2, looked at from below: heights change sides, images do not.
test "a mirror reflects and projects" {
  let v = @values.vec3
  let plane = @geom.MirrorPlane::through(v(7.0, 0.0, 2.0), v(0.0, 0.0, -3.0)).unwrap()
  assert_eq((plane.normal(), plane.offset()), (-@values.vec3_z, -2.0))
  let p = v(1.0, 2.0, 5.0)
  assert_eq(
    (plane.height(p), plane.reflect(p), plane.project(p)),
    (-3.0, v(1.0, 2.0, -1.0), v(1.0, 2.0, 2.0)),
  )
  assert_eq(
    (plane.reflect_vector(p), plane.along(p)),
    (v(1.0, 2.0, -5.0), Some(v(1.0, 2.0, 0.0))),
  )
  for x in [@values.vec3_z, v(1.0e-10, 0.0, 4.0), @values.vec3_x.scale(nan)] {
    assert_eq(plane.along(x), None)
  }
  assert_eq(@geom.MirrorPlane::new(@values.vec3_zero, 0.0), None)
  assert_eq(@geom.MirrorPlane::new(@values.vec3_x, nan), None)
  assert_eq(@geom.MirrorPlane::through(v(inf, 0.0, 0.0), @values.vec3_x), None)
}

///|
/// x + y = 2 scaled by 3 is x + y = 6; x = 1 under (2x, y, -z) is x = 2, still facing +X.
test "a plane follows a linear map" {
  let mapped = (
    normal : @values.Vec3,
    offset : Double,
    map : (@values.Vec3) -> @values.Vec3,
  ) => {
    match @geom.MirrorPlane::new(normal, offset) {
      Some(plane) => plane.mapped(map).map(p => (p.normal(), p.offset()))
      None => None
    }
  }
  let root2 = (2.0 : Double).sqrt()
  let diagonal = @values.vec3(1.0 / root2, 1.0 / root2, 0.0)
  let (normal, offset) = mapped(diagonal, root2, v => v.scale(3.0)).unwrap()
  assert_true(normal.dist(diagonal) < 1.0e-15)
  assert_true((offset - (18.0 : Double).sqrt()).abs() < 1.0e-12)
  assert_eq(
    mapped(@values.vec3_x, 1.0, v => @values.vec3(2.0 * v.x, v.y, -v.z)),
    Some((@values.vec3_x, 2.0)),
  )
  assert_eq(mapped(@values.vec3_x, 1.0, v => @values.vec3(v.x, 0.0, v.z)), None)
}

///|
/// Quarter turns about the line x = 5, y = 0.
test "a circular axis turns and projects" {
  let v = @values.vec3
  let o = @values.vec3_zero
  let z = @values.vec3_z
  let axis = @geom.CircularAxis::new(v(5.0, 0.0, 7.0), v(0.0, 0.0, 2.0), 4).unwrap()
  assert_eq(
    (axis.point(), axis.direction(), axis.sectors()),
    (v(5.0, 0.0, 0.0), z, 4),
  )
  let map = @geom.SymmetryMap::Circular(axis)
  let p = v(6.0, 0.0, 1.0)
  for
    c in [(1, v(5.0, 1.0, 1.0)), (2, v(4.0, 0.0, 1.0)), (7, v(5.0, -1.0, 1.0))] {
    let (steps, turned) = c
    assert_true(map.point(p, steps).dist(turned) < 1.0e-14)
  }
  assert_eq((map.order(), map.point(p, 4)), (4, p))
  // (5, 1, 1) is one step on from p, (4, 0, 4) is two steps on from (6, 0, 4).
  let mean = map.mean([(1, v(5.0, 1.0, 1.0)), (2, v(4.0, 0.0, 4.0))]).unwrap()
  assert_true(mean.dist(v(6.0, 0.0, 2.5)) < 1.0e-14)
  assert_eq(map.mean([]), None)
  assert_true(map.vector(v(1.0, 0.0, 3.0), 3).dist(v(0.0, -1.0, 3.0)) < 1.0e-14)
  let q = v(8.0, 4.0, -2.0)
  assert_eq((map.project(q), map.distance(q)), (v(5.0, 0.0, -2.0), 5.0))
  assert_eq(
    (map.along(q), map.along(@values.vec3_x)),
    (Some(v(0.0, 0.0, -2.0)), None),
  )
  let beside = @geom.CircularAxis::new(q, z, 4).unwrap()
  assert_eq(axis.at(q), beside)
  // `rem_euclid(TAU)`
  let turn = axis.angle(map.point(p, 1)) - axis.angle(p)
  let quarter = if turn < 0.0 { turn + 2.0 * pi } else { turn }
  assert_true((quarter - pi / 2.0).abs() < 1.0e-14)
  assert_eq(@geom.CircularAxis::new(o, z, 1), None)
  assert_eq(@geom.CircularAxis::new(o, z, 65), None)
  assert_eq(@geom.CircularAxis::new(o, o, 4), None)
  assert_eq(@geom.CircularAxis::new(v(nan, 0.0, 0.0), z, 4), None)
  let doubled = @geom.CircularAxis::new(v(10.0, 0.0, 0.0), z, 4).map(a => {
    @geom.SymmetryMap::Circular(a)
  })
  assert_eq(map.mapped(v => v.scale(2.0)), doubled)
  assert_eq(map.mapped(p => v(p.x, p.y, 0.0)), None)
}

///|
/// x = 2: a mirror returns after two steps, for points and displacements.
test "a mirror is a map of order two" {
  let v = @values.vec3
  let plane = @geom.MirrorPlane::new(@values.vec3_x, 2.0).unwrap()
  let map = @geom.SymmetryMap::Mirror(plane)
  let p = v(5.0, 1.0, 0.0)
  assert_eq(
    (map.order(), map.distance(p), map.project(p)),
    (2, 3.0, v(2.0, 1.0, 0.0)),
  )
  assert_eq((map.point(p, 1), map.point(p, 2)), (v(-1.0, 1.0, 0.0), p))
  assert_eq((map.vector(p, 3), map.vector(p, 4)), (v(-5.0, 1.0, 0.0), p))
  assert_eq(
    map.mapped(v => v.scale(2.0)),
    @geom.MirrorPlane::new(@values.vec3_x, 4.0).map(p => {
      @geom.SymmetryMap::Mirror(p)
    }),
  )
}

///|
/// New: a negative count of steps, which the original's type rules out, steps back.
test "negative steps step back" {
  let v = @values.vec3
  let axis = @geom.CircularAxis::new(@values.vec3_zero, @values.vec3_z, 4).unwrap()
  let map = @geom.SymmetryMap::Circular(axis)
  let p = v(1.0, 2.0, 3.0)
  assert_eq(map.point(p, -1), map.point(p, 3))
  assert_eq(map.vector(p, -4), p)
  assert_eq(map.point(p, -2147483648), p)
  let mirror = @geom.SymmetryMap::Mirror(
    @geom.MirrorPlane::new(@values.vec3_x, 2.0).unwrap(),
  )
  assert_eq(mirror.point(p, -1), mirror.point(p, 1))
}
