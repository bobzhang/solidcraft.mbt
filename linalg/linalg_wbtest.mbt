///|
test "solves and detects singular" {
  let a = Mat::zeros(2, 2)
  a.set(0, 0, 2.0)
  a.set(0, 1, 1.0)
  a.set(1, 0, 1.0)
  a.set(1, 1, 3.0)
  guard! solve(a, [3.0, 5.0]) is Some(x)
  assert_true((x[0] - 0.8).abs() < 1.0e-12 && (x[1] - 1.4).abs() < 1.0e-12)
  assert_true(solve(Mat::zeros(2, 2), [1.0, 1.0]) is None)
}

///|
/// The elimination element by element, as `solve` did before it worked on rows.
fn solve_by_elements(a : Mat, b : Array[Double]) -> Array[Double]? {
  let a = a.copy()
  let b = b.copy()
  let n = a.rows
  for k in 0..<n {
    let mut piv = k
    let mut best = a.get(k, k).abs()
    for r in (k + 1)..<n {
      if a.get(r, k).abs() > best {
        best = a.get(r, k).abs()
        piv = r
      }
    }
    if !(best > 1.0e-300) || !finite(best) {
      return None
    }
    a.swap_rows(k, piv)
    let t = b[k]
    b[k] = b[piv]
    b[piv] = t
    let d = a.get(k, k)
    for r in (k + 1)..<n {
      let f = a.get(r, k) / d
      if f == 0.0 {
        continue
      }
      for c in k..<n {
        a.add_at(r, c, -f * a.get(k, c))
      }
      b[r] -= f * b[k]
    }
  }
  let x = Array::make(n, 0.0)
  for k = n - 1; k >= 0; k = k - 1 {
    let mut s = b[k]
    for c in (k + 1)..<n {
      s -= a.get(k, c) * x[c]
    }
    x[k] = s / a.get(k, k)
  }
  Some(x)
}

///|
fn noise(seed : UInt64) -> () -> Double {
  let mut seed = seed
  () => {
    seed = seed ^ (seed << 13)
    seed = seed ^ (seed >> 7)
    seed = seed ^ (seed << 17)
    (seed >> 11).to_double() / (1UL << 53).to_double() - 0.5
  }
}

///|
fn bits(a : Array[Double]) -> Array[UInt64] {
  a.map(x => x.reinterpret_as_uint64())
}

///|
/// As `bits`, every NaN alike: wasm doesn't fix a NaN's payload.
fn bits_nan(a : Array[Double]) -> Array[UInt64] {
  a.map(x => {
    if x.is_nan() {
      0x7ff8_0000_0000_0000UL
    } else {
      x.reinterpret_as_uint64()
    }
  })
}

///|
test "solves bit for bit as elements did" {
  let next = noise(0x2545_f491_4f6c_dd1dUL)
  for n in [1, 2, 3, 7, 16, 41, 120] {
    for sparse in [false, true] {
      let a = Mat::zeros(n, n)
      for r in 0..<n {
        for c in 0..<n {
          let v = next()
          // Sparse rows (as a sketch's Jacobian has) skip most updates: f == 0.
          if !sparse || r == c || v.abs() < 0.1 {
            a.set(r, c, if r == c { v + 4.0 } else { v })
          }
        }
      }
      let b = Array::makei(n, _ => next())
      guard! solve(a, b) is Some(new)
      guard! solve_by_elements(a, b) is Some(old)
      assert_eq(bits(new), bits(old))
    }
  }
  // Wrong shapes are refused, not read past.
  assert_true(
    solve({ rows: 2, cols: 2, data: [1.0, 1.0, 1.0], }, [1.0, 1.0]) is None,
  )
  assert_true(solve(Mat::zeros(2, 3), [1.0, 1.0]) is None)
}

///|
test "rank and determined" {
  // x0 + x1 = .., x2 = .. ; x0 and x1 not individually determined.
  let j = Mat::zeros(2, 3)
  j.set(0, 0, 1.0)
  j.set(0, 1, 1.0)
  j.set(1, 2, 1.0)
  let (det, r) = determined_vars(j, 1.0e-9)
  assert_eq(r, 2)
  assert_eq(det, [false, false, true])
  assert_true(rank(j, 1.0e-9) == Some(2))
  // The one freedom moves x0 against x1 and leaves x2.
  assert_true(Reduced::of(j, 1.0e-9).null_on([0, 1, 2]) == [[-1.0, 1.0, 0.0]])
  assert_true(null_mix(j, 1.0e-9, _ => 2.0) == ([-2.0, 2.0, 0.0], 2))
}

///|
/// `reduce` reading and updating every column of every row; `seen` counts the
/// entries as `touched` does.
fn reduce_dense(
  a : Mat,
  tol : Double,
  ops : Ref[Double],
  budget : Double,
  strongest : Bool,
  seen : Ref[Int64],
) -> Array[Int32]? {
  let pivots = []
  let mut row = 0
  for next in 0..<a.cols {
    if row >= a.rows {
      break
    }
    let (first, end) = if strongest { (0, a.cols) } else { (next, next + 1) }
    let mut piv = row
    let mut col = first
    let mut best = if strongest { 0.0 } else { a.get(row, first).abs() }
    for r in row..<a.rows {
      for c in first..<end {
        seen.val += 1L
        if a.get(r, c).abs() > best {
          best = a.get(r, c).abs()
          piv = r
          col = c
        }
      }
    }
    if !(best > tol) {
      if strongest {
        break
      }
      continue
    }
    a.swap_rows(row, piv)
    let d = a.get(row, col)
    for c in 0..<a.cols {
      a.set(row, c, a.get(row, c) / d)
    }
    for r in 0..<a.rows {
      if r == row {
        continue
      }
      let f = a.get(r, col)
      if f == 0.0 {
        continue
      }
      ops.val += a.cols.to_double()
      if ops.val > budget {
        return None
      }
      seen.val += a.cols.to_int64()
      for c in 0..<a.cols {
        a.add_at(r, c, -f * a.get(row, c))
      }
    }
    pivots.push(col)
    row += 1
  }
  Some(pivots)
}

///|
/// `reduce` and `reduce_dense` on copies of `a`: the same pivots (or `None`),
/// the same matrix and `ops` to the bit. The entries each touched.
fn assert_reduces_as_dense(
  a : Mat,
  tol : Double,
  budget : Double,
  strongest : Bool,
) -> (Int64, Int64) raise {
  let new = a.copy()
  let old = a.copy()
  let new_ops = Ref(0.0)
  let old_ops = Ref(0.0)
  let seen = Ref(0L)
  touched.val = 0L
  let got = reduce(new, tol, new_ops, budget, strongest)
  let want = reduce_dense(old, tol, old_ops, budget, strongest, seen)
  assert_true(got == want)
  assert_eq(new_ops.val, old_ops.val)
  assert_true(bits_nan(new.data) == bits_nan(old.data))
  (touched.val, seen.val)
}

///|
/// A staircase of `n` segments, each horizontal or vertical: one row per segment
/// reading the y (or x) of its two ends.
fn stairs(n : Int32) -> Mat {
  let j = Mat::zeros(n, 2 * (n + 1))
  for i in 0..<n {
    let axis = if i % 2 == 0 { 1 } else { 0 }
    j.set(i, 2 * i + axis, -1.0)
    j.set(i, 2 * (i + 1) + axis, 1.0)
  }
  j
}

///|
test "sparse reduce matches dense bit for bit" {
  let next = noise(0x9e37_79b9_7f4a_7c15UL)
  let inf = @double.infinity
  let nan = @double.not_a_number
  let specials = [nan, inf, -inf, 1.0e300, -1.0e300, -0.0, 5.0e-324]
  let ties = [1.0, -1.0, 0.5, 0.0, -0.0]
  let shapes = [(1, 1), (3, 5), (7, 4), (12, 30), (20, 130), (33, 70)]
  for shape in shapes {
    let (rows, cols) = shape
    for kind in 0..<6 {
      let a = Mat::zeros(rows, cols)
      for r in 0..<rows {
        for c in 0..<cols {
          let u = next()
          let v = match kind {
            0 => u
            // Sparse, with -0.0 among the zeros and pivots of either sign.
            1 =>
              if u.abs() >= 0.2 {
                0.0
              } else if u.abs() >= 0.05 {
                -0.0
              } else {
                u * 20.0
              }
            // Ties everywhere, and entries exactly at the tolerances below.
            2 => ties[((u + 0.5) * 5.0).to_int() % 5]
            // Non-finite, huge and subnormal entries in a sparse matrix.
            3 =>
              if u.abs() < 0.02 {
                specials[((u + 0.02) * 175.0).to_int() % specials.length()]
              } else if u.abs() >= 0.1 {
                0.0
              } else {
                u
              }
            // Repeated rows: dependent constraints.
            4 =>
              a.get(r / 2, c) +
              (if r % 2 == 0 && u.abs() < 0.1 { u } else { 0.0 })
            _ => if (r + c) % 3 != 0 { -0.0 } else { u }
          }
          a.set(r, c, v)
        }
      }
      for strongest in [true, false] {
        for tol in [1.0e-9, 0.0, 0.5, 1.0, -1.0, nan] {
          assert_reduces_as_dense(a, tol, inf, strongest) |> ignore
        }
        // The work budget runs out at the same update.
        let full = Ref(0.0)
        reduce_dense(a.copy(), 1.0e-9, full, inf, strongest, Ref(0L)) |> ignore
        let full = full.val
        for budget in [0.0, cols.to_double(), full / 2.0, full - 1.0, full] {
          assert_reduces_as_dense(a, 1.0e-9, budget, strongest) |> ignore
        }
      }
    }
  }
}

///|
test "sparse reduce touches a fraction of the entries" {
  let inf = @double.infinity
  let (new, old) = assert_reduces_as_dense(stairs(200), 1.0e-7, inf, true)
  assert_true(new * 100L < old)
  // In column order the search reads one column; the eliminations of a chain
  // update the three entries of the pivot rows above, not every column.
  let chain = Mat::zeros(200, 201)
  for i in 0..<200 {
    chain.set(i, i, 1.0)
    chain.set(i, i + 1, -1.0)
  }
  let (new, old) = assert_reduces_as_dense(chain, 1.0e-8, inf, false)
  assert_true(new * 2L < old)
  // A dense matrix touches no more than before.
  let next = noise(7UL)
  let d = Mat::zeros(40, 60)
  for i in 0..<d.data.length() {
    d.data[i] = next()
  }
  let (new, old) = assert_reduces_as_dense(d, 1.0e-7, inf, true)
  assert_true(new <= old)
}
