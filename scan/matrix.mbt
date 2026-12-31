// A placement given as a matrix. Ported from `crates/engine/src/cmd/component_matrix.rs`.

///|
/// How far a matrix may be from a rotation unless told otherwise: each entry of |RᵀR − I|.
pub const MATRIX_TOLERANCE : Double = 1.0e-9

///|
/// A matrix given row by row, 12 or 16 numbers, flat or as rows, as a rigid move. A rotation that is
/// one but for rounding becomes an exact one.
pub fn placement(
  value : Json,
  tolerance~ : Double = MATRIX_TOLERANCE,
) -> @joints.Mat raise Refused {
  let refuse = why => raise Refused(why)
  if !(tolerance > 0.0 && tolerance <= 0.001) {
    refuse("tolerance must be a number above 0 and at most 0.001")
  }
  let wrong = "matrix must be 12 numbers (3x4, row by row) or 16 (4x4), flat or as rows"
  let numbers = []
  guard value is Array(items) else { raise Refused(wrong) }
  let rows = !items.is_empty() && items.iter().all(r => r is Array(_))
  for item in items {
    let cells = match item {
      Array(cells) if rows => {
        if cells.length() != 4 {
          refuse(wrong)
        }
        cells
      }
      cell => [cell]
    }
    for cell in cells {
      guard cell is Number(n, ..) else { raise Refused(wrong) }
      numbers.push(n)
    }
  }
  if !(numbers.length() is (12 | 16)) {
    refuse(wrong)
  }
  if !numbers.iter().all(n => @values.is_finite(n)) {
    refuse("matrix must contain finite numbers")
  }
  let at = (r : Int32, c : Int32) => numbers.get(r * 4 + c).unwrap_or(0.0)
  if numbers.length() == 16 &&
    [at(3, 0), at(3, 1), at(3, 2), at(3, 3) - 1.0].any(v => v.abs() > tolerance) {
    if [at(0, 3), at(1, 3), at(2, 3), at(3, 3) - 1.0].all(v => {
        v.abs() <= tolerance
      }) {
      refuse(
        "matrix is column-major (its translation is in the fourth row): a matrix here is row-major, its translation in the last entry of each of the first three rows",
      )
    }
    refuse(
      "matrix is not affine: its fourth row must be 0, 0, 0, 1 (a projective transform is not a placement)",
    )
  }
  if (0).until(3).any(r => at(r, 3).abs() > 1.0e9) {
    refuse("matrix translation exceeds supported numeric range")
  }
  let mut off = 0.0
  for i in 0..<3 {
    for j in 0..<3 {
      let mut dot = 0.0
      for k in 0..<3 {
        dot += at(k, i) * at(k, j)
      }
      let far = (dot - (if i == j { 1.0 } else { 0.0 })).abs()
      if !(far <= off) {
        off = far
      }
    }
  }
  let det = at(0, 0) * (at(1, 1) * at(2, 2) - at(1, 2) * at(2, 1)) -
    at(0, 1) * (at(1, 0) * at(2, 2) - at(1, 2) * at(2, 0)) +
    at(0, 2) * (at(1, 0) * at(2, 1) - at(1, 1) * at(2, 0))
  if det < 0.0 {
    refuse(
      "matrix mirrors (its determinant is negative): a placement only turns and moves",
    )
  }
  if !(off <= tolerance) {
    refuse("matrix is not rigid: it scales or shears")
  }
  let columns = Array::makei(4, c => {
    Array::makei(4, r => {
      if r < 3 {
        at(r, c)
      } else if c == 3 {
        1.0
      } else {
        0.0
      }
    })
  })
  match @joints.Mat::from_columns(columns) {
    Some(m) => m.exact().unwrap_or(m)
    None => raise Refused(wrong)
  }
}
