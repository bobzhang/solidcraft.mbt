// Levenberg–Marquardt steps with the values kept within bounds. Ported from
// `crates/doc/src/joints.rs`.

///|
/// What a solve brings to zero: `None` where it can't be worked out.
type Gaps = (Array[Double]) -> Array[Double]?

///|
fn largest(r : ArrayView[Double]) -> Double {
  let mut most = 0.0
  for v in r {
    most = fmax(most, v.abs())
  }
  most
}

///|
fn sum_of_squares(r : Array[Double]) -> Double {
  let mut sum = -0.0
  for v in r {
    sum += v * v
  }
  sum
}

///|
/// The derivatives of `f` (`m` values) at `x` by central differences, a row for each value.
fn jacobian(f : Gaps, x : Array[Double], m : Int32) -> Array[Double]? {
  let h = 1.0e-6
  let n = x.length()
  let jac = Array::make(m * n, 0.0)
  for k in 0..<n {
    let up = x.copy()
    let down = x.copy()
    up[k] += h
    down[k] -= h
    guard f(up) is Some(rp) else { return None }
    guard f(down) is Some(rm) else { return None }
    for i in 0..<m {
      jac[i * n + k] = (rp[i] - rm[i]) / (2.0 * h)
    }
  }
  Some(jac)
}

///|
/// A step that leaves more than this share of the squared gaps has hardly got closer;
/// `MAX_STALLED` such steps in a row end the solve.
const STALLED : Double = 0.99

///|
const MAX_STALLED : Int32 = 3

///|
/// Moves `x`, in place and within `bounds`, until every value of `f` is within `tol` of zero;
/// false when it can't get there.
fn least_squares(
  f : Gaps,
  x : Array[Double],
  bounds : Array[(Double, Double)],
  tol : Double,
) -> Bool {
  let n = x.length()
  guard f(x) is Some(r) else { return false }
  let mut r = r
  if n == 0 {
    return largest(r) <= tol
  }
  let mut lambda = 1.0e-3
  let mut stalled = 0
  for _ in 0..<50 {
    if largest(r) <= tol {
      return true
    }
    guard jacobian(f, x, r.length()) is Some(jac) else { return false }
    let jtj = @linalg.Mat::zeros(n, n)
    let g = Array::make(n, 0.0)
    for i, ri in r {
      for p in 0..<n {
        let a = jac[i * n + p]
        if a == 0.0 {
          continue
        }
        g[p] -= a * ri
        for q in p..<n {
          jtj.data[p * n + q] += a * jac[i * n + q]
        }
      }
    }
    for p in 0..<n {
      for q in 0..<p {
        jtj.data[p * n + q] = jtj.data[q * n + p]
      }
    }
    let mut stepped = false
    while lambda < 1.0e12 {
      let damped = jtj.copy()
      for p in 0..<n {
        damped.data[p * n + p] += lambda * (1.0 + jtj.data[p * n + p])
      }
      if bounded_step(damped, g, x, bounds) is Some(d) {
        let next = Array::makei(n, i => {
          fmin(fmax(x[i] + d[i], bounds[i].0), bounds[i].1)
        })
        if f(next) is Some(rn) {
          let (now, was) = (sum_of_squares(rn), sum_of_squares(r))
          if now < was {
            stalled = if now > STALLED * was { stalled + 1 } else { 0 }
            for i, v in next {
              x[i] = v
            }
            r = rn
            lambda = fmax(lambda / 3.0, 1.0e-9)
            stepped = true
            break
          }
        }
      }
      lambda *= 4.0
    }
    if !stepped || (stalled >= MAX_STALLED && largest(r) > tol) {
      return largest(r) <= tol
    }
  }
  largest(r) <= tol
}

///|
/// One step from `x` that stays within `bounds`: a value it would take past a bound is held
/// there and the step solved again for the others.
fn bounded_step(
  damped : @linalg.Mat,
  g : Array[Double],
  x : Array[Double],
  bounds : Array[(Double, Double)],
) -> Array[Double]? {
  let n = x.length()
  // The values held at a bound: the move that takes each there, and whether it is the lower.
  let held : Array[(Double, Bool)?] = Array::make(n, None)
  let mut last = None
  for _ in 0..<(3 * n + 3) {
    let a = damped.copy()
    let rhs = g.copy()
    for p, h in held {
      guard h is Some((d, _)) else { continue }
      for q in 0..<n {
        if q != p {
          rhs[q] -= a.get(q, p) * d
          a.set(q, p, 0.0)
          a.set(p, q, 0.0)
        }
      }
      a.set(p, p, 1.0)
      rhs[p] = d
    }
    guard @linalg.solve(a, rhs) is Some(d) else { return None }
    let mut changed = false
    for p in 0..<n {
      if held[p] is Some(_) {
        continue
      }
      let (lo, hi) = bounds[p]
      if x[p] + d[p] < lo {
        held[p] = Some((lo - x[p], true))
        changed = true
      } else if x[p] + d[p] > hi {
        held[p] = Some((hi - x[p], false))
        changed = true
      }
    }
    if !changed {
      // Held values that do better moving back inside are let go.
      for p in 0..<n {
        guard held[p] is Some((_, lower)) else { continue }
        let mut slope = -0.0
        for q in 0..<n {
          slope += damped.get(p, q) * d[q]
        }
        slope -= g[p]
        if (lower && slope < 0.0) || (!lower && slope > 0.0) {
          held[p] = None
          changed = true
        }
      }
    }
    if !changed {
      return Some(d)
    }
    last = Some(d)
  }
  last
}
