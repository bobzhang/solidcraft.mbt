// The tests of `arc_plane.rs`.

///|
const TOL : Double = 1.0e-5

///|
/// 1e-9 rad in degrees.
const ANG : Double = 5.729577951308232e-8

///|
test "samples span arc needs both ends" {
  let v = @values.vec3
  let s = v(1.0, 0.0, 0.0)
  let e = v(0.0, 1.0, 0.0)
  let spans = (a, b) => @geom.samples_span_arc(a, b, s, e, TOL)
  assert_true(spans(s, e))
  assert_true(spans(v(1.0, 5.0e-6, 0.0), e))
  assert_false(spans(v(1.0, 2.0e-5, 0.0), e))
  assert_false(spans(s, v(0.0, 1.0, 1.0e-3)))
  // Reversed samples do not span it.
  assert_false(spans(e, s))
}

///|
test "arc in plane with its sense" {
  let v = @values.vec3
  let n = v(0.0, 0.0, 1.0)
  let c = v(3.0, 4.0, 2.0)
  let sense = @geom.arc_sense_in_plane
  assert_eq(sense(c, n, 1.0, n, 2.0, TOL, ANG), Some(false))
  assert_eq(sense(c, -n, 1.0, n, 2.0, TOL, ANG), Some(true))
  // A tilted plane.
  let t = v(0.0, 0.6, 0.8)
  let on = v(1.0, 0.0, 5.0)
  let off = t.dot(on)
  assert_eq(sense(on, t, 2.0, t, off, TOL, ANG), Some(false))
  assert_eq(sense(on, -t, 2.0, t, off, TOL, ANG), Some(true))
}

///|
test "arc off the plane is none" {
  let v = @values.vec3
  let n = v(0.0, 0.0, 1.0)
  let c = @values.vec3_zero
  let sense = (normal, radius, off) => {
    @geom.arc_sense_in_plane(c, normal, radius, n, off, TOL, ANG)
  }
  // Centre off the plane.
  assert_eq(sense(n, 1.0, 1.0e-3), None)
  // Normal tilted past the tolerance.
  assert_eq(sense(v(0.0, 1.0e-6, 1.0), 1.0, 0.0), None)
  assert_eq(sense(v(1.0, 0.0, 0.0), 1.0, 0.0), None)
  // Radius too small or not finite.
  assert_eq(sense(n, 1.0e-6, 0.0), None)
  assert_eq(sense(n, nan, 0.0), None)
  assert_eq(sense(n, inf, 0.0), None)
  // No normal.
  assert_eq(sense(@values.vec3_zero, 1.0, 0.0), None)
}
