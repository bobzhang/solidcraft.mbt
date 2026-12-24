// The tests of `eigen.rs`.

///|
test "a diagonal matrix sorts its values and columns" {
  let v = @values.vec3
  let e = symmetric3((v(3.0, 0.0, 0.0), v(0.0, 1.0, 0.0), v(0.0, 0.0, 2.0)))
  assert_eq(e.values, (1.0, 2.0, 3.0))
  assert_eq(e.vectors, (v(0.0, 0.0, 1.0), v(1.0, 0.0, 0.0), v(0.0, 1.0, 0.0)))
  assert_eq(e.rotations, 0)
}

///|
test "a rotation diagonalises and an asymmetric matrix is refused" {
  let v = @values.vec3
  let e = symmetric3((v(2.0, 1.0, 0.0), v(1.0, 2.0, 0.0), v(0.0, 0.0, 5.0)))
  assert_true(
    (e.values.0 - 1.0).abs() < 1.0e-14 && (e.values.1 - 3.0).abs() < 1.0e-14,
  )
  assert_eq(e.values.2, 5.0)
  let refused = m => {
    try symmetric3(m) catch {
      e => Some(e)
    } noraise {
      _ => None
    }
  }
  let nan = @double.not_a_number
  assert_eq(
    refused((v(1.0, 2.0, 0.0), v(0.0, 1.0, 0.0), v(0.0, 0.0, 1.0))),
    Some(NotSymmetric),
  )
  assert_eq(
    refused((v(1.0, nan, 0.0), v(nan, 1.0, 0.0), v(0.0, 0.0, 1.0))),
    Some(NotSymmetric),
  )
  // New: off-diagonal entries that overflow never converge.
  let m = @double.max_value
  assert_true(
    refused((v(1.0, m, m), v(m, 1.0, m), v(m, m, 1.0)))
    is Some(NotConverged(sweeps=50, ..)),
  )
}

///|
/// New: a full matrix's columns are unit, and its eigenvectors for its values.
test "a full matrix's eigen system" {
  let v = @values.vec3
  let m = (v(4.0, 1.0, -2.0), v(1.0, 2.0, 0.5), v(-2.0, 0.5, 3.0))
  let e = symmetric3(m)
  let (r0, r1, r2) = e.vectors
  assert_true(e.values.0 <= e.values.1 && e.values.1 <= e.values.2)
  for
    c in [
      (e.values.0, v(r0.x, r1.x, r2.x)),
      (e.values.1, v(r0.y, r1.y, r2.y)),
      (e.values.2, v(r0.z, r1.z, r2.z)),
    ] {
    let (value, vector) = c
    let image = v(m.0.dot(vector), m.1.dot(vector), m.2.dot(vector))
    assert_true(image.dist(vector.scale(value)) < 1.0e-13)
    assert_true((vector.len() - 1.0).abs() < 1.0e-14)
  }
}

///|
/// New: the words of a refusal, its number written as Rust's `{:e}`.
test "a refusal's words" {
  let cases = [
    (1.0, "1e0"),
    (1.5e-3, "1.5e-3"),
    (0.25, "2.5e-1"),
    (120.0, "1.2e2"),
    (1.0e21, "1e21"),
    (-1.25e-7, "-1.25e-7"),
    (1.7976931348623157e308, "1.7976931348623157e308"),
    (5.0e-324, "5e-324"),
    (100200.5, "1.002005e5"),
    (0.0, "0e0"),
    (@double.infinity, "inf"),
    (@double.not_a_number, "NaN"),
  ]
  for c in cases {
    assert_eq(lower_exp(c.0), c.1)
  }
  assert_eq(
    EigenRefused::NotConverged(sweeps=50, off_diagonal=0.5).to_string(),
    "the Jacobi sweeps did not converge after 50 sweeps (off-diagonal sum 5e-1)",
  )
  assert_eq(
    EigenRefused::NotSymmetric.to_string(),
    "the matrix is not symmetric",
  )
}
