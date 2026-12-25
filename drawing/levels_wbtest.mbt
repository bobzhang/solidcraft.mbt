// The tests of solidcore-kernel's geom/extended_levels.rs, and a cone met on its other half.

///|
test "a line meets each surface where its equation says" {
  let on = vec3(3.0, 0.0, 0.0)
  let (y, z) = (vec3(0.0, 1.0, 0.0), vec3(0.0, 0.0, 1.0))
  let at = (s : HoleSurface) => {
    let out = s.levels(on, z)
    out.sort()
    out
  }
  let zero = vec3(0.0, 0.0, 0.0)
  assert_eq(at(Flat(vec3(0.0, 0.0, 7.0), z)), [7.0])
  assert_eq(at(Round(zero, y, 5.0)), [-4.0, 4.0])
  assert_eq(at(Ball(zero, 5.0)), [-4.0, 4.0])
  // Both halves of a cone of 90 degrees with its apex 1 up.
  let cone = at(Cone(vec3(0.0, 0.0, 1.0), z, PI / 4.0))
  assert_eq(cone.length(), 2)
  assert_true(
    (cone[0] + 2.0).abs() < 1.0e-12 && (cone[1] - 4.0).abs() < 1.0e-12,
  )
  // A tube of radius 1 about a ring of radius 3: over its middle at -1 and 1.
  let ring = at(Ring(zero, z, 3.0, 1.0))
  assert_eq(ring.length(), 2)
  assert_true((ring[0] + 1.0).abs() < 1.0e-9 && (ring[1] - 1.0).abs() < 1.0e-9)
  // Along a line across the ring, four times.
  let four = HoleSurface::Ring(zero, z, 6.0, 1.0).levels(
    zero,
    vec3(1.0, 0.0, 0.0),
  )
  assert_eq(four.length(), 4)
  for i, x in [-7.0, -5.0, 5.0, 7.0] {
    assert_true((four[i] - x).abs() < 1.0e-9)
  }
}
