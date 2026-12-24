// Sparse Cholesky factorisation for the solver's damped normal equations.
// Ported from `crates/sketch/src/sparse.rs`.
//
// LM solves `(JᵀJ + λW) s = -Jᵀr` every trial step. Each constraint reads a
// handful of unknowns, so `JᵀJ` has a few entries per row; a dense elimination
// spends almost all its work on zeros. Here the unknowns are ordered to keep
// the factor sparse (minimum degree), its structure is worked out once per LM
// run (`Pattern`) and every trial step factors and solves on that structure.
//
// The matrix is symmetric positive definite (`λ > 0`, `W > 0`), so no pivoting
// is needed. A pivot that loses nearly all of its diagonal to cancellation gets
// no answer here: the caller then solves densely.

///|
/// The structure of a symmetric matrix's Cholesky factor in a fill-reducing
/// order.
struct Pattern {
  /// `order[k]`: the unknown eliminated `k`-th.
  order : Array[Int32]
  /// Per eliminated column `k`: the later columns (in elimination order,
  /// ascending) where the factor has an entry below the diagonal.
  below : Array[Array[Int32]]
  /// Per column `k`: the earlier columns `j` whose `below` holds `k`, and where.
  left : Array[Array[(Int32, Int32)]]
  /// Per column `k`: where its entries below the diagonal start in the values.
  at : Array[Int32]
  fill : Int32
}

///|
/// Pivots smaller than this share of the diagonal they started from are
/// cancellation, not a value: the factorisation gives up.
const PIVOT_FLOOR : Double = 1.0e-15

///|
/// The factor's structure for a matrix whose off-diagonal entries are at most
/// where two unknowns share a group in `groups` (the unknowns one constraint
/// reads). Unknowns at or past `n` are ignored. Greedy minimum degree, ties to
/// the lower index.
pub fn Pattern::new(n : Int32, groups : Array[Array[Int32]]) -> Pattern {
  let adj : Array[@sorted_set.SortedSet[Int32]] = Array::makei(n, _ => {
    @sorted_set.SortedSet([])
  })
  for g in groups {
    for k, a in g {
      for i in (k + 1)..<g.length() {
        let b = g[i]
        if a != b && a >= 0 && b >= 0 && a < n && b < n {
          adj[a].insert(b)
          adj[b].insert(a)
        }
      }
    }
  }
  let done = Array::make(n, false)
  let order = []
  let neighbours : Array[Array[Int32]] = []
  // Unknowns by degree, for the minimum: (degree, unknown), stale ones skipped.
  let by_degree : @sorted_set.SortedSet[(Int32, Int32)] = @sorted_set.SortedSet([],
  )
  for v, s in adj {
    by_degree.insert((s.length(), v))
  }
  while by_degree.iter().next() is Some((d, v)) {
    by_degree.remove((d, v))
    if done[v] || adj[v].length() != d {
      continue
    }
    done[v] = true
    let nb = adj[v].to_array()
    adj[v] = @sorted_set.SortedSet([])
    // Eliminating v joins its neighbours to one another.
    for a in nb {
      let s = adj[a]
      let before = s.length()
      s.remove(v)
      for b in nb {
        if b != a {
          s.insert(b)
        }
      }
      if s.length() != before {
        by_degree.insert((s.length(), a))
      }
    }
    order.push(v)
    neighbours.push(nb)
  }
  let position = Array::make(n, 0)
  for k, v in order {
    position[v] = k
  }
  let below = neighbours.map(nb => {
    let b = nb.map(v => position[v])
    b.sort()
    b
  })
  let left : Array[Array[(Int32, Int32)]] = Array::makei(n, _ => [])
  for j, rows in below {
    for q, k in rows {
      left[k].push((j, q))
    }
  }
  let at = []
  let mut fill = 0
  for rows in below {
    at.push(fill)
    fill += rows.length()
  }
  { order, below, left, at, fill, }
}

///|
/// Multiply-adds one `solve_bound` does (Cholesky factorisation plus forward
/// and back substitution), for callers that hold a work budget.
pub fn Pattern::solve_ops(self : Pattern) -> Double {
  self.below.fold(init=self.order.length().to_double(), (ops, rows) => {
    let l = rows.length().to_double()
    ops + l * (l + 1.0) * 0.5 + 2.0 * l
  })
}

///|
/// Solve `(A + diag(shift)) x = b` for the symmetric `A` given by `entry(i, j)`
/// (read only where the pattern has the factor's entries). `None` when a pivot
/// is not clearly positive, when `stop` answers true (asked before each
/// column), or when the answer is not finite.
pub fn Pattern::solve(
  self : Pattern,
  entry : (Int32, Int32) -> Double,
  shift : Array[Double],
  b : Array[Double],
  stop~ : () -> Bool = () => false,
) -> Array[Double]? {
  self.factor_solve(
    (k, q) => {
      let vk = self.order[k]
      entry(if q < 0 { vk } else { self.order[self.below[k][q]] }, vk)
    },
    shift,
    b,
    stop,
  )
}

///|
/// Where the factorisation reads `normal`'s entries (`Pattern::solve_bound`).
pub fn Pattern::bind(self : Pattern, normal : Normal) -> Slots {
  {
    diag: self.order.map(v => normal.slot(v, v).unwrap_or(-1)),
    below: self.below.mapi((k, rows) => {
      rows.map(i => normal.slot(self.order[i], self.order[k]).unwrap_or(-1))
    }),
  }
}

///|
/// `Pattern::solve` of the matrix in `normal`, read at `slots`.
pub fn Pattern::solve_bound(
  self : Pattern,
  normal : Normal,
  slots : Slots,
  shift : Array[Double],
  b : Array[Double],
  stop~ : () -> Bool = () => false,
) -> Array[Double]? {
  self.factor_solve(
    (k, q) => {
      let s = if q < 0 { slots.diag[k] } else { slots.below[k][q] }
      if s < 0 {
        0.0
      } else {
        normal.vals[s]
      }
    },
    shift,
    b,
    stop,
  )
}

///|
/// The factorisation and solve, reading the matrix by eliminated column `k`:
/// its diagonal (`entry(k, -1)`) and the entry of its `q`-th row below it.
fn Pattern::factor_solve(
  self : Pattern,
  entry : (Int32, Int32) -> Double,
  shift : Array[Double],
  b : Array[Double],
  stop : () -> Bool,
) -> Array[Double]? {
  let n = self.order.length()
  if shift.length() != n || b.length() != n {
    return None
  }
  let diag = Array::make(n, 0.0)
  let vals = Array::make(self.fill, 0.0)
  let work = Array::make(n, 0.0)
  for k in 0..<n {
    if stop() {
      return None
    }
    let rows = self.below[k]
    let start = entry(k, -1) + shift[self.order[k]]
    let mut d = start
    for q, i in rows {
      work[i] = entry(k, q)
    }
    for jq in self.left[k] {
      let (j, q) = jq
      let from = self.at[j]
      let cols = self.below[j]
      let ljk = vals[from + q]
      d = d - ljk * ljk
      for p in (q + 1)..<cols.length() {
        let i = cols[p]
        work[i] = work[i] - vals[from + p] * ljk
      }
    }
    if !(d > PIVOT_FLOOR * start.abs()) || !finite(d) {
      return None
    }
    let root = d.sqrt()
    diag[k] = root
    let from = self.at[k]
    for q, i in rows {
      vals[from + q] = work[i] / root
    }
  }
  // L y = P b, then Lᵀ z = y, x = Pᵀ z.
  let y = self.order.map(v => b[v])
  for k in 0..<n {
    let yk = y[k] / diag[k]
    y[k] = yk
    let from = self.at[k]
    for q, i in self.below[k] {
      y[i] = y[i] - vals[from + q] * yk
    }
  }
  for k = n - 1; k >= 0; k = k - 1 {
    let mut s = y[k]
    let from = self.at[k]
    for q, i in self.below[k] {
      s = s - vals[from + q] * y[i]
    }
    y[k] = s / diag[k]
  }
  let x = Array::make(n, 0.0)
  for k, v in self.order {
    x[v] = y[k]
  }
  if x.iter().all(finite) {
    Some(x)
  } else {
    None
  }
}

///|
/// The damped normal equations' matrix `JᵀJ` of a large component, stored only
/// where it can have entries: per unknown, the unknowns it shares a constraint
/// with (and itself), flat, an entry found by its slot.
pub struct Normal {
  /// Per unknown `i`: its entries are slots `start[i]..start[i + 1]`.
  priv start : Array[Int32]
  /// Per slot: the column, ascending within an unknown's slots.
  priv cols : Array[Int32]
  vals : Array[Double]
}

///|
/// The structure for unknowns `0..n` and `groups` as `Pattern::new` takes them.
pub fn Normal::new(n : Int32, groups : Array[Array[Int32]]) -> Normal {
  let per = Array::makei(n, i => [i])
  for g in groups {
    for a in g {
      for b in g {
        if a >= 0 && b >= 0 && a < n && b < n && a != b {
          per[a].push(b)
        }
      }
    }
  }
  let start = []
  let cols = []
  for c in per {
    c.sort()
    c.dedup()
    start.push(cols.length())
    cols.append(c)
  }
  start.push(cols.length())
  { start, cols, vals: Array::make(cols.length(), 0.0), }
}

///|
/// The slot of entry `(i, k)`, if the structure has one.
pub fn Normal::slot(self : Normal, i : Int32, k : Int32) -> Int32? {
  if i < 0 || i + 1 >= self.start.length() {
    return None
  }
  let mut lo = self.start[i]
  let end = self.start[i + 1]
  let mut hi = end
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if self.cols[mid] < k {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  if lo < end && self.cols[lo] == k {
    Some(lo)
  } else {
    None
  }
}

///|
/// All entries zero again, for the next iteration.
pub fn Normal::clear(self : Normal) -> Unit {
  self.vals.fill(0.0)
}

///|
pub fn Normal::get(self : Normal, i : Int32, k : Int32) -> Double {
  match self.slot(i, k) {
    Some(s) => self.vals[s]
    None => 0.0
  }
}

///|
/// The same matrix, dense.
pub fn Normal::dense(self : Normal) -> Mat {
  let n = self.start.length() - 1
  let m = Mat::zeros(n, n)
  for i in 0..<n {
    for s in self.start[i]..<self.start[i + 1] {
      m.set(i, self.cols[s], self.vals[s])
    }
  }
  m
}

///|
/// Where a `Pattern`'s factorisation reads each entry in a `Normal`: the slots,
/// -1 where the factor fills in.
struct Slots {
  diag : Array[Int32]
  below : Array[Array[Int32]]
}
