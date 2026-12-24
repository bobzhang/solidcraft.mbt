// `solidcore-nurbs/src/interpolation.rs`: clamped global interpolation using
// averaged knots and a pivoted linear solve, and its closed form, which continues
// itself across its seam. The same operator fits curve coordinates and tensor
// rows. See Piegl and Tiller, The NURBS Book, algorithm A9.1.
//
// A point is an array of coordinates, as many for every point of a fit.

///|
/// Why an interpolation is refused: the reason, in the words the kernel's error
/// gave. (`interpolation::Invalid`)
#derive(Eq, Debug)
pub(all) suberror InterpolationInvalid {
  InterpolationInvalid(String)
}

///|
/// What was wrong with the input.
pub fn InterpolationInvalid::reason(self : InterpolationInvalid) -> String {
  let InterpolationInvalid(reason) = self
  reason
}

///|
/// The kernel's words for it.
pub impl Show for InterpolationInvalid with fn output(self, logger) {
  logger.write_string("spline interpolation: invalid input: \{self.reason()}")
}

///|
pub extend InterpolationInvalid with Show::{to_string}

///|
/// Knot vector and fitted spline controls, in parameter order.
#derive(Eq, Debug)
pub(all) struct Interpolated {
  /// Clamped knot vector.
  knots : Array[Double]
  /// Interpolating controls.
  controls : Array[Array[Double]]
}

///|
/// Whether every parameter is finite and above the one before.
fn finite_increasing(parameters : ArrayView[Double]) -> Bool {
  for i, t in parameters {
    if !t.is_finite() || (i > 0 && parameters[i - 1] >= t) {
      return false
    }
  }
  true
}

///|
/// Interpolate finite samples at strictly increasing parameters. The dense solve
/// is limited to 1,024 stations and at most 4,096 values per station.
/// (`interpolation::curve`)
pub fn interpolate_curve(
  parameters : ArrayView[Double],
  points : ArrayView[Array[Double]],
  degree : Int32,
) -> Interpolated raise InterpolationInvalid {
  let system = FitSystem::new(parameters, degree)
  let controls = system.solve(points)
  { knots: system.knots, controls, }
}

///|
/// Interpolate a closed sequence: `points[i]` at `parameters[i]`, and `points[0]`
/// again at the last parameter (one parameter more than points), by a clamped
/// spline of odd `degree` with its interior knots at the inner parameters, its
/// first and last control points both exactly `points[0]`, and its first `degree -
/// 1` derivatives equal at its two ends. It continues itself across the seam as
/// across each inner knot: the periodic spline through the points (de Boor, A
/// Practical Guide to Splines, periodic spline interpolation), which an open fit
/// of the same points (free at both ends) is not, its two ends then meeting at an
/// angle. An even degree is refused: on evenly spaced parameters its periodic
/// system is singular for an even count of points. (`interpolation::closed_curve`)
pub fn interpolate_closed_curve(
  parameters : ArrayView[Double],
  points : ArrayView[Array[Double]],
  degree : Int32,
) -> Interpolated raise InterpolationInvalid {
  let m = points.length()
  if degree < 1 ||
    degree > MAX_SPLINE_DEGREE ||
    degree % 2 == 0 ||
    m < 2 ||
    m > 1023 ||
    parameters.length() != m + 1 ||
    !finite_increasing(parameters) ||
    points.any(p => p.any(x => !x.is_finite())) {
    raise InterpolationInvalid(
      "a closed fit needs an odd bounded degree, 2 to 1,023 finite points and one finite increasing parameter more",
    )
  }
  let seam = points[0]
  let width = seam.length()
  if points.any(p => p.length() != width) {
    raise InterpolationInvalid(UNBOUNDED_DATA)
  }
  let first = parameters[0]
  let last = parameters[m]
  let count = m + degree
  let knots = Array::make(degree + 1, first)
  knots.append(parameters[1:m])
  knots.append(Array::make(degree + 1, last))
  // Every row is over all `count` controls. The value rows at the inner
  // parameters.
  let rows : Array[Array[Double]] = []
  for t in parameters[1:m] {
    guard basis_row(knots, degree, count, t) is Some(row) else {
      raise InterpolationInvalid("cannot evaluate closed interpolation basis")
    }
    rows.push(row)
  }
  // The k-th derivative at each end, k = 1 .. degree - 1: the first and last
  // control points of the k-th derivative curve (The NURBS Book eq. 3.8), which a
  // clamped spline takes at its ends, built from the `degree` controls at that
  // end. Each row is scaled by the mean parameter step to the k (its right-hand
  // side is zero), so its size is that of a value row whatever the parameters'
  // scale.
  let step = (last - first) / m.to_double()
  fn ends(
    from : Int32,
  ) -> Array[Array[Array[Double]]] raise InterpolationInvalid {
    let mut q = Array::makei(degree, j => {
      Array::makei(count, i => if i == from + j { 1.0 } else { 0.0 })
    })
    let out = []
    for k in 1..<degree {
      let next = []
      for j in 0..<(q.length() - 1) {
        let i = from + j
        // (`i + degree + 1` is at most `count + degree`, the last knot)
        let width = knots[i + degree + 1] - knots[i + k]
        if width <= 0.0 {
          raise InterpolationInvalid(
            "closed interpolation knots do not advance",
          )
        }
        // `q` already carries step^(k - 1): one more step makes level k step^k
        let f = (degree - k + 1).to_double() / width * step
        let lower = q[j]
        next.push(q[j + 1].mapi((c, u) => f * (u - lower[c])))
      }
      q = next
      out.push(q)
    }
    out
  }

  let start = ends(0)
  let end = ends(count - degree)
  for k, at_start in start {
    let at_end = end[k]
    if at_start.get(0) is Some(a) && at_end.last() is Some(b) {
      rows.push(a.mapi((c, x) => x - b[c]))
    }
  }
  // The end controls are `seam` itself: their columns go to the right-hand side,
  // and the inner controls are solved for.
  let inner = []
  let values = rows.mapi((r, row) => {
    // (the points after the first, then a zero per derivative row)
    let value = match points.get(r + 1) {
      Some(p) => p
      None => Array::make(width, 0.0)
    }
    let known = row[0] + row[count - 1]
    inner.push(row[1:count - 1].to_owned())
    value.mapi((c, v) => v - known * seam[c])
  })
  let solved = FitSystem::{ knots: [], rows: inner, }.solve(values)
  let controls = [seam.copy()]
  controls.append(solved)
  controls.push(seam.copy())
  { knots, controls, }
}

///|
/// Cubic interpolation of a complete square grid with the same knots on both
/// axes. Samples are V-fast; the returned controls are U-fast. `coordinates`
/// reads a sample's three coordinates. (`interpolation::cubic_tensor`)
pub fn[S] interpolate_cubic_tensor(
  samples : ArrayView[S],
  parameters : ArrayView[Double],
  coordinates : (S) -> @values.Vec3,
) -> Interpolated raise InterpolationInvalid {
  let n = parameters.length()
  if n < 4 || n > 65 || samples.length() != n * n {
    raise InterpolationInvalid(
      "a cubic tensor fit requires a complete bounded grid",
    )
  }
  let system = FitSystem::new(parameters, 3)
  // `first[v][u]`: each line of samples along u fitted.
  let first = Array::makei(n, v => {
    system.solve(
      Array::makei(n, u => {
        let p = coordinates(samples[u * n + v])
        [p.x, p.y, p.z]
      }),
    )
  })
  let controls = Array::make(n * n, [])
  for u in 0..<n {
    for v, point in system.solve(Array::makei(n, v => first[v][u])) {
      controls[v * n + u] = point
    }
  }
  { knots: system.knots, controls, }
}

///|
const UNBOUNDED_DATA : String = "interpolation requires bounded finite data at each parameter"

///|
/// A square collocation system and the knots it is of.
priv struct FitSystem {
  knots : Array[Double]
  rows : Array[Array[Double]]
}

///|
/// The values at `t` of all `count` basis functions.
fn basis_row(
  knots : ArrayView[Double],
  degree : Int32,
  count : Int32,
  t : Double,
) -> Array[Double]? {
  let span = span_of(knots, degree, count, t)
  guard basis_ders(knots, span, degree, t) is Some((basis, _)) else {
    return None
  }
  let from = (span - degree).max(0)
  Some(
    Array::makei(count, i => {
      if i >= from && i - from <= degree {
        basis[i - from]
      } else {
        0.0
      }
    }),
  )
}

///|
fn FitSystem::new(
  parameters : ArrayView[Double],
  degree : Int32,
) -> FitSystem raise InterpolationInvalid {
  let n = parameters.length()
  if degree < 1 ||
    degree > MAX_SPLINE_DEGREE ||
    n <= degree ||
    n > 1024 ||
    !finite_increasing(parameters) {
    raise InterpolationInvalid(
      "the parameters must be finite and increasing with a bounded spline degree and count",
    )
  }
  let knots = Array::make(degree + 1, parameters[0])
  for j in 1..<(n - degree) {
    // (Rust's float sum starts at -0)
    let sum = parameters[j:j + degree].fold(init=-0.0, (s, t) => s + t)
    knots.push(sum / degree.to_double())
  }
  knots.append(Array::make(degree + 1, parameters[n - 1]))
  if knots.any(v => !v.is_finite()) {
    raise InterpolationInvalid("averaging interpolation knots overflowed")
  }
  let rows = Array::makei(n, r => {
    guard basis_row(knots, degree, n, parameters[r]) is Some(row) else {
      raise InterpolationInvalid("cannot evaluate interpolation basis")
    }
    row
  })
  { knots, rows, }
}

///|
/// Gaussian elimination with partial pivoting: one control per row.
fn FitSystem::solve(
  self : FitSystem,
  points : ArrayView[Array[Double]],
) -> Array[Array[Double]] raise InterpolationInvalid {
  let n = self.rows.length()
  let width = match points {
    [first, ..] => first.length()
    [] => 0
  }
  if points.length() != n ||
    width < 1 ||
    width > 4096 ||
    n * width > 1_048_576 ||
    points.any(p => p.length() != width || p.any(x => !x.is_finite())) {
    raise InterpolationInvalid(UNBOUNDED_DATA)
  }
  let a = self.rows.map(row => row.copy())
  let q = points.map(p => p.copy())
  for col in 0..<n {
    // The largest size in the column, the last of equals.
    let mut pivot = col
    let mut size = a[col][col].abs()
    for i in (col + 1)..<n {
      let x = a[i][col].abs()
      if total_cmp(x, size) >= 0 {
        pivot = i
        size = x
      }
    }
    if !(size > 1.0e-14) {
      raise InterpolationInvalid("singular interpolation system")
    }
    a.swap(col, pivot)
    q.swap(col, pivot)
    let row = a[col]
    let rhs = q[col]
    let divisor = row[col]
    for i in (col + 1)..<n {
      let target = a[i]
      let factor = target[col] / divisor
      if factor != 0.0 {
        for j in col..<n {
          target[j] = target[j] - factor * row[j]
        }
        let sample = q[i]
        for j in 0..<width {
          sample[j] = sample[j] - factor * rhs[j]
        }
      }
    }
  }
  for r = n - 1; r >= 0; r = r - 1 {
    // (`q[r + 1:]` holds the controls after this one)
    let row = a[r]
    let value = q[r]
    for c in (r + 1)..<n {
      let coefficient = row[c]
      let point = q[c]
      for j in 0..<width {
        value[j] = value[j] - coefficient * point[j]
      }
    }
    let divisor = row[r]
    for j in 0..<width {
      value[j] = value[j] / divisor
    }
  }
  if q.any(p => p.any(x => !x.is_finite())) {
    raise InterpolationInvalid(
      "interpolation did not give finite control points",
    )
  }
  q
}
