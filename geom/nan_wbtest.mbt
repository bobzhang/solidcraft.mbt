// Rust's `f64::min` and `max` give the operand that is a number; core's give
// NaN. The original's boxes and reaches rest on Rust's.

///|
test "min and max pass over a NaN like Rust's" {
  let nan = 0.0 / 0.0
  let v = @values.vec3(nan, 2.0, nan)
  let o = @values.vec3(1.0, nan, -3.0)
  assert_eq(v.min(o), @values.vec3(1.0, 2.0, -3.0))
  assert_eq(v.max(o), @values.vec3(1.0, 2.0, -3.0))
  assert_eq(o.min(v), @values.vec3(1.0, 2.0, -3.0))
  assert_eq(o.max(v), @values.vec3(1.0, 2.0, -3.0))
}
