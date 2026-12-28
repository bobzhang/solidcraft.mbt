///|
/// The skin of a closed body holds something in.
test "which volumes are fair" {
  let of = [(1000.0, 600.0), (1.0e-3, 20000.0), (0.0, 600.0), (-1000.0, 600.0)]
  assert_eq(of.map(b => fair(b.0, b.1)), [true, true, false, false])
  assert_false(fair(0.0 / 0.0, 600.0))
  assert_false(fair(1.0 / 0.0, 600.0))
  assert_false(fair(0.0, 0.0))
}
