// The rank analysis against the plain dense one the original keeps as its
// reference, from `crates/sketch/src/redundancy_tests.rs`. The port has only one
// of the two, so what is checked here is each case's outcome.

///|
fn row_matrix(rows : Array[Array[Double]]) -> @linalg.Mat {
  let cols = if rows.is_empty() { 0 } else { rows[0].length() }
  let j = @linalg.Mat::zeros(rows.length(), cols)
  for r, row in rows {
    for c, x in row {
      j.set(r, c, x)
    }
  }
  j
}

///|
/// A repeated row is dependent on what it repeats, at any scale, and the
/// threshold is a share of the row's own length.
test "dependent rows and what implies them at the threshold" {
  for scale in [1.0e-150, 1.0e-6, 1.0, 1.0e6, 1.0e150] {
    for epsilon in [0.0, DEPENDENT * 0.5, DEPENDENT * 2.0, 1.0e-5] {
      let j = row_matrix([
        [scale, 0.0, 0.0, -0.0, 0.0, 0.0],
        [scale, scale * epsilon, 0.0, 0.0, 0.0, 0.0],
        [0.0, 0.0, scale, 0.0, 0.0, 0.0],
        [scale, scale * epsilon, 0.0, 0.0, 0.0, 0.0],
        [0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
      ])
      // The block 1 has two rows, of which the second always adds rank.
      let owner = [0, 1, 1, 2, 3]
      let (dependent, by) = classify_rows(j, owner, 5, 2)
      assert_eq(dependent, [false, false, true, true, false])
      if scale == 1.0 {
        let own = epsilon > DEPENDENT
        // At or below the threshold block 2 repeats block 0; above it, block 1.
        assert_eq(by, if own { [1] } else { [0] })
      }
      assert_true(classify_rows(j, owner, 5, 0).1.is_empty())
    }
  }
}

///|
test "hostile rows classify without a panic" {
  for
    hostile in [
      @double.not_a_number, @double.infinity, @double.neg_infinity, @double.max_value,
      @double.min_positive, 5.0e-324,
    ] {
    let j = row_matrix([
      [1.0, 0.0, 0.0, 0.0],
      [0.0, hostile, 0.0, 0.0],
      [1.0, 1.0, 0.0, 0.0],
    ])
    for support in -1..<4 {
      let (dependent, _) = classify_rows(j, [0, 1, 2], 3, support)
      assert_false(dependent[0])
    }
  }
  assert_eq(classify_rows(row_matrix([]), [], 2, 0), ([false, false], []))
}
