// `eigen.rs`: eigenvalues and eigenvectors of a symmetric 3×3 matrix by cyclic
// Jacobi rotations (Numerical Recipes `jacobi`, SMLib's `EigenSystemJacobiSolver`).
// A matrix is given and returned as its three rows.

///|
/// The sweeps the solver makes before it gives up.
pub const JACOBI_MAX_SWEEPS : Int32 = 50

///|
/// An off-diagonal sum below this has converged, and two entries within it are equal.
const EFF_ZERO : Double = 1.0e-12

///|
fn is_eff_zero(a : Double) -> Bool {
  a.abs() <= EFF_ZERO
}

///|
/// Why `symmetric3` gives no answer. Its words are the kernel's for the same failure.
#derive(Eq, Debug)
pub(all) suberror EigenRefused {
  /// A pair of entries across the diagonal differs by more than `1e-12` (or is not a
  /// number).
  NotSymmetric
  /// The off-diagonal sum was not below `1e-12` after every sweep: the sweeps made,
  /// and the sum the last one began with.
  NotConverged(sweeps~ : Int32, off_diagonal~ : Double)
}

///|
pub impl Show for EigenRefused with fn output(self, logger) {
  match self {
    NotSymmetric => logger.write_string("the matrix is not symmetric")
    NotConverged(sweeps~, off_diagonal~) =>
      logger.write_string(
        "the Jacobi sweeps did not converge after \{sweeps} sweeps (off-diagonal sum \{lower_exp(off_diagonal)})",
      )
  }
}

///|
pub extend EigenRefused with Show::{to_string}

///|
/// A number as Rust's `{:e}` prints it: its shortest digits, one of them before the
/// point, and the power of ten (`1.5e-3`, `2e0`).
fn lower_exp(x : Double) -> String {
  if x.is_nan() {
    return "NaN"
  }
  let sign = if signum(x) < 0.0 { "-" } else { "" }
  if x.is_inf() {
    return "\{sign}inf"
  }
  if x == 0.0 {
    return "\{sign}0e0"
  }
  // The digits, with where the point stands among them.
  let digits : Array[Char] = []
  let mut point : Int32? = None
  let mut power = 0
  let mut power_sign = 0
  for c in x.abs().to_string() {
    match c {
      '.' => point = Some(digits.length())
      'e' | 'E' => power_sign = 1
      '-' => power_sign = -1
      '+' => ()
      _ =>
        if power_sign == 0 {
          digits.push(c)
        } else {
          power = power * 10 + (c.to_int() - '0'.to_int())
        }
    }
  }
  let point = point.unwrap_or(digits.length())
  let lead = digits.search_by(c => c != '0').unwrap_or(0)
  while digits.last() is Some('0') {
    digits.pop() |> ignore
  }
  let out = StringBuilder()
  out.write_string(sign)
  for i in lead..<digits.length() {
    if i == lead + 1 {
      out.write_char('.')
    }
    out.write_char(digits[i])
  }
  out.write_string("e\{power_sign * power + point - 1 - lead}")
  out.to_string()
}

///|
/// A symmetric 3×3 matrix's eigen system.
#derive(Eq, Debug)
pub(all) struct Eigen3 {
  /// The eigenvalues, ascending.
  values : (Double, Double, Double)
  /// The matrix's rows; column `c` is the eigenvector of the `c`th value.
  vectors : (@values.Vec3, @values.Vec3, @values.Vec3)
  /// The Jacobi rotations made.
  rotations : Int32
}

///|
/// `ROTATE(a, i, j, k, l)`, for indices below 3.
fn jacobi_rotate(
  a : FixedArray[FixedArray[Double]],
  s : Double,
  tau : Double,
  ij : (Int32, Int32),
  kl : (Int32, Int32),
) -> Unit {
  let (i, j) = ij
  let (k, l) = kl
  let g = a[i][j]
  let h = a[k][l]
  a[i][j] = g - s * (h + g * tau)
  a[k][l] = h + s * (g - h * tau)
}

///|
/// Sorts the eigenvalues ascending (a selection sort), swapping the matching
/// eigenvector columns.
fn sort_eigen(
  d : FixedArray[Double],
  v : FixedArray[FixedArray[Double]],
) -> Unit {
  for i in 0..<2 {
    let d_i = d[i]
    let mut d_min = d_i
    let mut j_min = i
    for j in (i + 1)..<3 {
      if d[j] < d_min {
        d_min = d[j]
        j_min = j
      }
    }
    if d_min != d_i {
      d.swap(i, j_min)
      for row in v {
        row.swap(i, j_min)
      }
    }
  }
}

///|
/// The eigenvalues (ascending) and eigenvectors of the symmetric matrix whose rows
/// are given.
///
/// Raises `NotSymmetric` when an entry and its mirror differ by more than `1e-12`,
/// and `NotConverged` when the off-diagonal sum is not below `1e-12` after
/// `JACOBI_MAX_SWEEPS` sweeps.
pub fn symmetric3(
  rows : (@values.Vec3, @values.Vec3, @values.Vec3),
) -> Eigen3 raise EigenRefused {
  // Every index is below 3; the loops keep the solver's own index order.
  let row = (r : @values.Vec3) => {
    let out : FixedArray[Double] = [r.x, r.y, r.z]
    out
  }
  let a : FixedArray[FixedArray[Double]] = [
    row(rows.0),
    row(rows.1),
    row(rows.2),
  ]
  // Row by row, stopping at the first pair that differs (NaN differs).
  for ii in 0..<3 {
    for jj in (ii + 1)..<3 {
      if !is_eff_zero(a[ii][jj] - a[jj][ii]) {
        raise NotSymmetric
      }
    }
  }
  let v : FixedArray[FixedArray[Double]] = [
    [1.0, 0.0, 0.0],
    [0.0, 1.0, 0.0],
    [0.0, 0.0, 1.0],
  ]
  let mut rotations = 0
  let d : FixedArray[Double] = [a[0][0], a[1][1], a[2][2]]
  let b = d.copy()
  let z : FixedArray[Double] = [0.0, 0.0, 0.0]
  let mut off_diagonal = 0.0
  for i in 0..<JACOBI_MAX_SWEEPS {
    // The sum of the upper off-diagonal magnitudes.
    let mut sm = 0.0
    for ip in 0..<2 {
      for iq in (ip + 1)..<3 {
        sm += a[ip][iq].abs()
      }
    }
    off_diagonal = sm
    // The normal exit, relying on quadratic convergence.
    if sm < EFF_ZERO {
      sort_eigen(d, v)
      let row = (r : FixedArray[Double]) => @values.vec3(r[0], r[1], r[2])
      return {
        values: (d[0], d[1], d[2]),
        vectors: (row(v[0]), row(v[1]), row(v[2])),
        rotations,
      }
    }
    let tresh = if i < 3 { 0.2 * sm / 9.0 } else { 0.0 }
    for ip in 0..<3 {
      for iq in (ip + 1)..<3 {
        let a_pq = a[ip][iq]
        let g = 100.0 * a_pq.abs()
        let d_p = d[ip]
        let d_q = d[iq]
        // After the first sweeps, skip the rotation if the off-diagonal element is
        // small.
        if i >= 3 &&
          is_eff_zero(d_p.abs() + g - d_p.abs()) &&
          is_eff_zero(d_q.abs() + g - d_q.abs()) {
          a[ip][iq] = 0.0
        } else if a_pq.abs() > tresh {
          let h = d_q - d_p
          let t = if is_eff_zero(h.abs() + g - h.abs()) {
            a_pq / h
          } else {
            let theta = h / 2.0 / a_pq
            let t = 1.0 / (theta.abs() + non_negative_sqrt(1.0 + theta * theta))
            if theta < 0.0 {
              -t
            } else {
              t
            }
          }
          let c = 1.0 / non_negative_sqrt(1.0 + t * t)
          let s = t * c
          let tau = s / (1.0 + c)
          let h = t * a_pq
          z[ip] -= h
          z[iq] += h
          d[ip] -= h
          d[iq] += h
          a[ip][iq] = 0.0
          for j in 0..<ip {
            jacobi_rotate(a, s, tau, (j, ip), (j, iq))
          }
          for j in (ip + 1)..<iq {
            jacobi_rotate(a, s, tau, (ip, j), (j, iq))
          }
          for j in (iq + 1)..<3 {
            jacobi_rotate(a, s, tau, (ip, j), (iq, j))
          }
          for row in 0..<3 {
            jacobi_rotate(v, s, tau, (row, ip), (row, iq))
          }
          rotations += 1
        }
      }
    }
    // Update d with the sum of t*a[p][q] and start z again.
    for k in 0..<3 {
      b[k] += z[k]
      d[k] = b[k]
      z[k] = 0.0
    }
  }
  raise NotConverged(sweeps=JACOBI_MAX_SWEEPS, off_diagonal~)
}
