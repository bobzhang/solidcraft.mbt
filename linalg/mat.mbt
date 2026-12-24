// Small dense linear algebra for the solver: row-major matrices, Gaussian
// elimination with partial pivoting, and reduced row echelon form for rank and
// null-space analysis. Ported from `crates/sketch/src/linalg.rs`.

///|
/// Row-major dense matrix.
#derive(Debug)
pub(all) struct Mat {
  rows : Int32
  cols : Int32
  data : Array[Double]
}

///|
pub fn Mat::zeros(rows : Int32, cols : Int32) -> Mat {
  { rows, cols, data: Array::make(rows * cols, 0.0), }
}

///|
/// The entry, or zero outside the data.
pub fn Mat::get(self : Mat, r : Int32, c : Int32) -> Double {
  let i = r * self.cols + c
  if i >= 0 && i < self.data.length() {
    self.data[i]
  } else {
    0.0
  }
}

///|
pub fn Mat::set(self : Mat, r : Int32, c : Int32, v : Double) -> Unit {
  let i = r * self.cols + c
  if i >= 0 && i < self.data.length() {
    self.data[i] = v
  }
}

///|
pub fn Mat::add_at(self : Mat, r : Int32, c : Int32, v : Double) -> Unit {
  let i = r * self.cols + c
  if i >= 0 && i < self.data.length() {
    self.data[i] += v
  }
}

///|
pub fn Mat::copy(self : Mat) -> Mat {
  { ..self, data: self.data.copy(), }
}

///|
fn Mat::swap_rows(self : Mat, a : Int32, b : Int32) -> Unit {
  if a == b {
    return
  }
  for c in 0..<self.cols {
    let i = a * self.cols + c
    let j = b * self.cols + c
    let t = self.data[i]
    self.data[i] = self.data[j]
    self.data[j] = t
  }
}

///|
fn finite(x : Double) -> Bool {
  !(x.is_nan() || x.is_inf())
}

///|
/// Solve `A x = b` (A square). `None` when singular, when the shapes don't fit,
/// or once `stop` answers true: it is asked before each pivot column, so a
/// large system stops part way through. `ops` counts the multiply-adds done
/// (rows skipped cost nothing), for callers that hold a work budget.
/// `a` and `b` are left as they are.
pub fn solve(
  a : Mat,
  b : Array[Double],
  ops~ : Ref[Double] = Ref(0.0),
  stop~ : () -> Bool = () => false,
) -> Array[Double]? {
  let n = a.rows
  if a.cols != n ||
    b.length() != n ||
    n.to_int64() * n.to_int64() != a.data.length().to_int64() {
    return None
  }
  let a = a.copy()
  let b = b.copy()
  let m = a.data
  for k in 0..<n {
    if stop() {
      return None
    }
    let mut piv = k
    let mut best = m[k * n + k].abs()
    for r in (k + 1)..<n {
      let v = m[r * n + k].abs()
      if v > best {
        best = v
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
    let pivot = k * n
    let d = m[pivot + k]
    let bk = b[k]
    for r in (k + 1)..<n {
      let row = r * n
      let f = m[row + k] / d
      if f == 0.0 {
        continue
      }
      ops.val += (n - k).to_double()
      for c in k..<n {
        m[row + c] = m[row + c] + -f * m[pivot + c]
      }
      b[r] = b[r] - f * bk
    }
  }
  let x = Array::make(n, 0.0)
  for k = n - 1; k >= 0; k = k - 1 {
    let mut s = b[k]
    for c in (k + 1)..<n {
      s = s - m[k * n + c] * x[c]
    }
    x[k] = s / m[k * n + k]
  }
  if x.iter().all(finite) {
    Some(x)
  } else {
    None
  }
}
