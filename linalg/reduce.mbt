///|
/// Entries `reduce` read in its pivot searches and updated in its
/// eliminations: read by the tests that hold it to the sparse work.
let touched : Ref[Int64] = Ref(0L)

///|
/// Reduce to row echelon form in place, taking pivots in column order: the
/// pivot column of each pivot row. `ops` counts the multiply-adds; `None` (the
/// matrix part reduced) once it passes `budget`.
pub fn rref(
  a : Mat,
  tol : Double,
  ops~ : Ref[Double] = Ref(0.0),
  budget~ : Double = @double.infinity,
) -> Array[Int32]? {
  reduce(a, tol, ops, budget, false)
}

///|
/// Reduce using the strongest remaining pivot, for sketch diagnostics. Taking a
/// small pivot solely because its column comes first can amplify
/// finite-difference noise and make a dependent constraint look independent.
/// The original column indices are kept.
fn reduce_for_analysis(a : Mat, tol : Double) -> Array[Int32] {
  reduce(a, tol, Ref(0.0), @double.infinity, true).unwrap_or([])
}

///|
fn reduce(
  a : Mat,
  tol : Double,
  ops : Ref[Double],
  budget : Double,
  strongest : Bool,
) -> Array[Int32]? {
  let pivots = []
  let mut row = 0
  let cols = a.cols
  let m = a.data
  let support = Support::of(a)
  let words = support.words
  // The columns not pivoted on yet, where the strongest pivot is looked for.
  let open = Array::make(words, 0UL)
  for c in 0..<cols {
    set_bit(open, 0, c)
  }
  for next in 0..<cols {
    if row >= a.rows {
      break
    }
    let mut piv = row
    let mut col = if strongest { 0 } else { next }
    let mut best = if strongest { 0.0 } else { m[row * cols + next].abs() }
    if strongest {
      // Neither a row's zero nor an earlier pivot column, all zeros or NaN
      // below its pivot row, beats `best` (at least 0).
      for r in row..<a.rows {
        for w in 0..<words {
          let mut bits = support.word(r, w) & open[w]
          touched.val += bits.popcnt().to_int64()
          while bits != 0UL {
            let c = w * 64 + bits.ctz()
            bits = bits & (bits - 1UL)
            let v = m[r * cols + c].abs()
            if v > best {
              best = v
              piv = r
              col = c
            }
          }
        }
      }
    } else {
      touched.val += (a.rows - row).to_int64()
      for r in row..<a.rows {
        let v = m[r * cols + next].abs()
        if v > best {
          best = v
          piv = r
          col = next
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
    support.swap(row, piv)
    let pivot = row * cols
    let d = m[pivot + col]
    for c in 0..<cols {
      m[pivot + c] = m[pivot + c] / d
    }
    support.reset(a, row, support.zero[row] / d)
    for r in 0..<a.rows {
      if r == row {
        continue
      }
      let target = r * cols
      let f = m[target + col]
      if f == 0.0 {
        continue
      }
      ops.val += cols.to_double()
      if ops.val > budget {
        return None
      }
      // Outside both rows' supports the update adds -f times the pivot row's
      // zero to the target's zero. When that leaves the target's zero bit for
      // bit, only the supports need the update; otherwise (a -0.0 turned +0.0,
      // a NaN) every column gets it.
      let zero = support.zero[r] + -f * support.zero[row]
      let zero_bits = zero.reinterpret_as_uint64()
      if zero == 0.0 && zero_bits == support.zero[r].reinterpret_as_uint64() {
        for w in 0..<words {
          let mut bits = support.word(r, w) | support.word(row, w)
          let mut left = 0UL
          touched.val += bits.popcnt().to_int64()
          while bits != 0UL {
            let i = bits.ctz()
            let c = w * 64 + i
            bits = bits & (bits - 1UL)
            let x = m[target + c] + -f * m[pivot + c]
            m[target + c] = x
            if x.reinterpret_as_uint64() != zero_bits {
              left = left | (1UL << i)
            }
          }
          support.bits[r * words + w] = left
        }
      } else {
        touched.val += cols.to_int64()
        for c in 0..<cols {
          m[target + c] = m[target + c] + -f * m[pivot + c]
        }
        support.reset(a, r, zero)
      }
    }
    open[col / 64] = open[col / 64] & (1UL << (col % 64)).lnot()
    pivots.push(col)
    row += 1
  }
  Some(pivots)
}

///|
/// Which entries of each row `reduce` reads and updates: a bit per column whose
/// entry may differ from the row's zero (+0.0 or -0.0); every other entry is
/// that zero, bit for bit.
priv struct Support {
  words : Int32
  bits : Array[UInt64]
  zero : Array[Double]
}

///|
/// Every entry of `a` but +0.0, each row's zero being +0.0.
fn Support::of(a : Mat) -> Support {
  let words = (a.cols + 63) / 64
  let s = {
    words,
    bits: Array::make(a.rows * words, 0UL),
    zero: Array::make(a.rows, 0.0),
  }
  for r in 0..<a.rows {
    s.reset(a, r, 0.0)
  }
  s
}

///|
/// Row `r` of `a` was rewritten: its bits are where it differs from `zero`, or
/// every column when `zero` is not a zero.
fn Support::reset(self : Support, a : Mat, r : Int32, zero : Double) -> Unit {
  self.zero[r] = zero
  let from = r * self.words
  for w in 0..<self.words {
    self.bits[from + w] = 0UL
  }
  let zero_bits = zero.reinterpret_as_uint64()
  // `!=` is true of a NaN, as in the original.
  let all = zero != 0.0
  for c in 0..<a.cols {
    if all || a.data[r * a.cols + c].reinterpret_as_uint64() != zero_bits {
      set_bit(self.bits, from, c)
    }
  }
}

///|
fn Support::word(self : Support, r : Int32, w : Int32) -> UInt64 {
  self.bits[r * self.words + w]
}

///|
fn Support::swap(self : Support, a : Int32, b : Int32) -> Unit {
  if a == b {
    return
  }
  for w in 0..<self.words {
    let i = a * self.words + w
    let j = b * self.words + w
    let t = self.bits[i]
    self.bits[i] = self.bits[j]
    self.bits[j] = t
  }
  let t = self.zero[a]
  self.zero[a] = self.zero[b]
  self.zero[b] = t
}

///|
fn set_bit(bits : Array[UInt64], from : Int32, c : Int32) -> Unit {
  bits[from + c / 64] = bits[from + c / 64] | (1UL << (c % 64))
}

///|
/// For each column of `j`: is that variable fixed by the constraints (zero in
/// every null-space vector)? Also the rank.
pub fn determined_vars(j : Mat, tol : Double) -> (Array[Bool], Int32) {
  Reduced::of(j, tol).determined()
}

///|
/// A matrix reduced once for analysis (strongest pivot first), read for what
/// its null space fixes and moves.
struct Reduced {
  a : Mat
  pivots : Array[Int32]
  tol : Double
}

///|
/// `j` reduced with pivot tolerance `tol`.
pub fn Reduced::of(j : Mat, tol : Double) -> Reduced {
  let a = j.copy()
  let pivots = reduce_for_analysis(a, tol)
  { a, pivots, tol, }
}

///|
/// The row each column is the pivot of, or -1.
fn pivot_rows(cols : Int32, pivots : Array[Int32]) -> Array[Int32] {
  let row_of = Array::make(cols, -1)
  for r, c in pivots {
    row_of[c] = r
  }
  row_of
}

///|
/// `determined_vars` of the matrix.
pub fn Reduced::determined(self : Reduced) -> (Array[Bool], Int32) {
  let a = self.a
  let row_of = pivot_rows(a.cols, self.pivots)
  let det = row_of.map(r => r >= 0)
  // Null vector for free column f: x_f = 1, x_pivot(r) = -a[r][f].
  for r, pc in self.pivots {
    for f in 0..<a.cols {
      if row_of[f] < 0 && a.get(r, f).abs() > self.tol {
        det[pc] = false
        break
      }
    }
  }
  (det, self.pivots.length())
}

///|
/// The null space read on the columns `cols`: per free column, the entries on
/// `cols` of the null vector that is 1 there, leaving out those that are zero
/// on all of `cols`.
pub fn Reduced::null_on(
  self : Reduced,
  cols : Array[Int32],
) -> Array[Array[Double]] {
  let row_of = pivot_rows(self.a.cols, self.pivots)
  let out = []
  for f in 0..<self.a.cols {
    if row_of[f] >= 0 {
      continue
    }
    let v = cols.map(c => {
      if c == f {
        1.0
      } else {
        match row_of.get(c) {
          Some(r) if r >= 0 => -self.a.get(r, f)
          _ => 0.0
        }
      }
    })
    if v.iter().any(e => e != 0.0) {
      out.push(v)
    }
  }
  out
}

///|
/// Rust's `f64::max`: the other operand when one is NaN.
fn fmax(a : Double, b : Double) -> Double {
  if a.is_nan() || a < b {
    b
  } else {
    a
  }
}

///|
/// One vector of `j`'s null space that mixes all of it: the sum of the
/// null-space basis vectors of the free columns, each scaled to a largest entry
/// of `weight(k)` for the k-th free column, so that no freedom is drowned by
/// another's larger entries. Also the rank. All zero at full column rank.
pub fn null_mix(
  j : Mat,
  tol : Double,
  weight : (Int32) -> Double,
) -> (Array[Double], Int32) {
  let a = j.copy()
  let pivots = reduce_for_analysis(a, tol)
  let row_of = pivot_rows(a.cols, pivots)
  let n = Array::make(a.cols, 0.0)
  let mut k = 0
  for f in 0..<a.cols {
    if row_of[f] >= 0 {
      continue
    }
    // A pivot row reads x_pivot + a[r][f]·x_f = 0 for this basis vector.
    let mut peak = 1.0
    for r in 0..<pivots.length() {
      peak = fmax(peak, a.get(r, f).abs())
    }
    let w = weight(k) / peak
    k += 1
    n[f] += w
    for r, pc in pivots {
      n[pc] = n[pc] - a.get(r, f) * w
    }
  }
  (n, pivots.length())
}

///|
/// The rank of `j`, its row reduction's multiply-adds added to `ops`; `None`
/// once they pass `budget`.
pub fn rank(
  j : Mat,
  tol : Double,
  ops~ : Ref[Double] = Ref(0.0),
  budget~ : Double = @double.infinity,
) -> Int32? {
  rref(j.copy(), tol, ops~, budget~).map(p => p.length())
}
