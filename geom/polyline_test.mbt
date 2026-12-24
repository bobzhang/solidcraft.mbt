// The tests of `polyline.rs`.

///|
/// A drawing leader on an edge's polyline: the fraction of its length nearest a
/// picked point, and the point a fraction along it, are each other's inverse and
/// measure by length.
test "polyline fraction and point measure by length" {
  let v = @values.vec3
  let line = [v(0.0, 0.0, 0.0), v(10.0, 0.0, 0.0), v(10.0, 30.0, 0.0)]
  let f = @geom.polyline_fraction_at(line, v(12.0, 10.0, 5.0)).unwrap()
  assert_true((f - 0.5).abs() < 1.0e-12)
  let p = @geom.polyline_point_at(line, f).unwrap()
  assert_true(p.dist(v(10.0, 10.0, 0.0)) < 1.0e-12)
  assert_eq(@geom.polyline_fraction_at(line, v(-5.0, 1.0, 0.0)), Some(0.0))
  assert_eq(@geom.polyline_point_at(line, 2.0), Some(line[2]))
  let still = [v(1.0, 1.0, 1.0), v(1.0, 1.0, 1.0)]
  assert_eq(@geom.polyline_fraction_at(still, v(0.0, 0.0, 0.0)), None)
  assert_eq(@geom.polyline_point_at(still, 0.5), None)
  assert_eq(@geom.polyline_point_at(line, nan), None)
}

///|
/// A point between two samples' planes is read linearly between them; one before the
/// first plane, or past the last, has no stop.
test "a point between two stations stops between them" {
  let v = @values.vec3
  let line = Array::makei(11, k => v(k.to_double() * 10.0, 0.0, 0.0))
  let tangents = Array::make(11, v(1.0, 0.0, 0.0))
  let between = @geom.polyline_stop_between
  let (total, stop, reached) = between(line, tangents, 10, v(99.9, 5.0, 0.0))
  assert_true((total - 100.0).abs() < 1.0e-12)
  assert_true((reached - 90.0).abs() < 1.0e-12)
  assert_true((stop.unwrap() - 99.9).abs() < 1.0e-9)
  assert_eq(between(line, tangents, 10, v(85.0, 0.0, 0.0)).1, None)
  assert_eq(between(line, tangents, 0, v(5.0, 0.0, 0.0)), (100.0, None, 0.0))
  // New: indices no sample has.
  assert_eq(between(line, tangents, -3, line[0]), (100.0, None, 0.0))
  assert_eq(between(line, tangents, 11, line[0]), (100.0, None, 100.0))
  assert_eq(between(line, tangents, 12, line[0]), (100.0, None, 0.0))
}
