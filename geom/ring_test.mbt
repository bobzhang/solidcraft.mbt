///|
test "a ring closes and a path does not" {
  let ring = @geom.Ring::new([1, 2, 3])
  let path = @geom.Path::new([1, 2, 3])
  assert_eq(ring.edges().to_array(), [(1, 2), (2, 3), (3, 1)])
  assert_eq(path.edges().to_array(), [(1, 2), (2, 3)])
  assert_eq(path.close().edges().count(), 3)
  assert_eq(@geom.Ring::new([7]).edges().to_array(), [(7, 7)])
  assert_eq(@geom.Path::new([7]).edges().count(), 0)
  let no_ring : @geom.Ring[Byte] = @geom.Ring::new([])
  let no_path : @geom.Path[Byte] = @geom.Path::new([])
  assert_eq(no_ring.edges().count(), 0)
  assert_eq(no_path.edges().count(), 0)
  assert_eq(ring.corners().to_array(), [(3, 1, 2), (1, 2, 3), (2, 3, 1)])
  assert_eq(no_ring.corners().count(), 0)
}

///|
test "a square encloses its area and its inside" {
  let p = @values.vec2
  let corners = [p(0.0, 0.0), p(2.0, 0.0), p(2.0, 2.0), p(0.0, 2.0)]
  let square = @geom.Ring::new(corners)
  assert_eq(square.signed_area(), 4.0)
  assert_eq(@geom.Ring::new(corners.rev()).signed_area(), -4.0)
  assert_true(square.contains(p(1.0, 1.0)))
  assert_false(square.contains(p(3.0, 1.0)))
  let uv = @geom.Ring::new([(0.0, 0.0), (2.0, 0.0), (2.0, 2.0), (0.0, 2.0)])
  assert_eq(uv.signed_area(), 4.0)
  let tilted = @geom.Ring::new(corners.map(q => q.with_z(1.0)))
  assert_eq(tilted.area_vector(), @values.vec3(0.0, 0.0, 4.0))
  assert_true(uv.contains((1.0, 1.0)) && !uv.contains((3.0, 1.0)))
  assert_eq(square.bounds(), { min: p(0.0, 0.0), max: p(2.0, 2.0), })
  assert_true(@geom.Path::new([]).bounds().is_empty())
}

///|
/// A small ring far from the origin keeps its area: the sums run about its first
/// point.
test "a ring far from the origin keeps its area" {
  for far in [1.0e3, 1.0e5, 1.0e7] {
    let corners = [(0.0, 0.0), (0.01, 0.0), (0.01, 0.01), (0.0, 0.01)]
    let flat = corners.map(c => @values.vec2(far + c.0, 0.7 * far + c.1))
    let area = @geom.Ring::new(flat).signed_area()
    assert_true((area - 1.0e-4).abs() < 1.0e-10)
    let n = @geom.Ring::new(flat.map(q => q.with_z(far))).area_vector()
    assert_true(
      @geom.Vec3Geom::dist(n, @values.vec3(0.0, 0.0, 1.0e-4)) < 1.0e-10,
    )
  }
}
