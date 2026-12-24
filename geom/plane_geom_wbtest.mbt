///|
/// The part of "the farthest point is the highest off the plane on either side" that asks
/// the private `height_above`: the largest double apart on every axis, the normal
/// (1, 1, -1.2) made unit. The first two products alone pass the largest double, the third
/// brings the height back under it (2 M (2 - 1.2) / sqrt(3.44) = 0.8627 M).
test "a height is found where its partial sums would overflow" {
  let m = @double.max_value
  let v = @values.vec3
  let n = v(1.0, 1.0, -1.2).normalized().unwrap()
  let d = height_above(v(-m, -m, -m), n, v(m, m, m))
  assert_true((d / m - 1.6 / 3.44.sqrt()).abs() < 1.0e-12)
  let tilted = v(1.0, -0.5, 0.0).normalized().unwrap()
  assert_true(height_above(@values.vec3_zero, tilted, v(m, m, 0.0)).is_finite())
}

///|
test "rust's float helpers" {
  assert_eq(rem_euclid(-1.0, 3.0), 2.0)
  assert_eq(rem_euclid(7.5, 2.0), 1.5)
  assert_true(total_cmp(-0.0, 0.0) < 0 && total_cmp(1.0, 1.0) == 0)
  assert_true(total_cmp(-1.0, -2.0) > 0 && total_cmp(@double.infinity, 1.0) > 0)
  let nan = 0x7ff8000000000000UL.reinterpret_as_double()
  assert_true(total_cmp(nan, @double.infinity) > 0)
  assert_true(total_cmp(-0.0, nan) < 0)
}
