// Ported from `solidcore/crates/solidcore-kernel/src/query/tangent_edge.rs`.

///|
fn roots_of(c : Array[Double]) -> (Bool, Array[Double]) {
  let out = []
  let isolated = bernstein_roots(c, 0.0, 1.0, 64, { left: 4096, }, out)
  (isolated, out)
}

///|
test "bernstein roots are isolated and exact" {
  let (isolated, roots) = roots_of([0.1875, 0.1875 - 0.5, 0.1875])
  assert_true(isolated)
  assert_eq(roots.length(), 2)
  assert_true((roots[0] - 0.25).abs() < 1.0e-15)
  assert_true((roots[1] - 0.75).abs() < 1.0e-15)
  assert_eq(roots_of([1.0, 0.5, 2.0]), (true, []))
  assert_true(roots_of([0.25, -0.25, 0.25]).1.all(x => x == 0.5))
}

///|
test "a bernstein root on a split point is given once" {
  assert_eq(roots_of([0.375, -0.25, 0.125]), (true, [0.5, 0.75]))
  assert_eq(
    roots_of([0.0, 1.0 / 6.0, -1.0 / 6.0, 0.0]),
    (true, [0.0, 0.5, 1.0]),
  )
  assert_eq(roots_of([0.1875, 0.1875 - 0.5, 0.1875]), (true, [0.25, 0.75]))
  assert_eq(roots_of([0.25, -0.25, 0.25]).1, [0.5])
}
