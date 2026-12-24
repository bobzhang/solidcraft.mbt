// Ported from solidcore-kernel: nurbs/crv_tool/p1.rs (`Curve::remove_knot`) and
// nurbs/basis_basic.rs (`find_global_max`).

///|
const REMOVAL_PARAM_TOL : Double = 1.0e-5

///|
const WEIGHT_MIN : Double = 1.0e-3

///|
const WEIGHT_MAX : Double = 100.0

///|
fn combine2(
  a : Double,
  p : @geom.HPoint,
  b : Double,
  q : @geom.HPoint,
) -> @geom.HPoint {
  {
    x: a * p.x + b * q.x,
    y: a * p.y + b * q.y,
    z: a * p.z + b * q.z,
    w: a * p.w + b * q.w,
  }
}

///|
/// The distance of two homogeneous points in their four coordinates.
fn homogeneous_dist(a : @geom.HPoint, b : @geom.HPoint) -> Double {
  let x = a.x - b.x
  let y = a.y - b.y
  let z = a.z - b.z
  let w = a.w - b.w
  (x * x + y * y + z * z + w * w).sqrt()
}

///|
/// `c` with the interior knot `u` removed as often as moves the curve by no more than `tol`.
fn remove_knot(
  c : SectionCurve,
  u : Double,
  tol : Double,
  rational : Bool,
) -> SectionCurve raise LoftError {
  let p = c.degree
  let n = c.points.length() - 1
  let m = c.knots.length() - 1
  let tol = if rational {
    let mut least = @double.infinity
    for h in c.points {
      least = fmin(least, h.w)
    }
    tol * least
  } else {
    tol
  }
  guard u > at(c.knots, 0) && u < at(c.knots, m) else {
    raise Failed("a knot at a curve's end cannot be removed")
  }
  let mut spn = -1
  let mut mlt = 0
  for i, k in c.knots {
    if k == u {
      spn = i
      mlt = mlt + 1
    }
  }
  if mlt == 0 {
    return c
  }
  let lto = REMOVAL_PARAM_TOL * (at(c.knots, m) - at(c.knots, 0)).abs()
  let nu = if mlt < p { mlt } else { p }
  let qw = c.points.copy()
  let uq = c.knots.copy()
  let rw = Array::make(2 * p + 1, hp(0.0, 0.0, 0.0, 0.0))
  let most = (i : Int32) => global_max(uq, m, i, p, lto) catch { _ => 1.0 }
  let fout = (2 * spn - mlt - p) / 2
  let mut first = spn - p
  let mut last = spn - mlt
  let mut k = 0
  while k < nu {
    let off = first - 1
    let mut i = first
    let mut j = last
    let mut ii = 1
    let mut jj = last - off
    guard off >= 0 && last + 1 <= n && last + 1 - off < rw.length() else {
      break
    }
    rw[0] = qw[off]
    rw[last + 1 - off] = qw[last + 1]
    let mut alf = 0.5
    let mut bet = 0.5
    while j - i > k {
      alf = (at(uq, i + p + 1) - at(uq, i)) / (u - at(uq, i))
      let top = at(uq, j + p - k + 1)
      bet = (top - at(uq, j - k)) / (top - u)
      rw[ii] = combine2(alf, at(qw, i), 1.0 - alf, at(rw, ii - 1))
      rw[jj] = combine2(bet, at(qw, j), 1.0 - bet, at(rw, jj + 1))
      i = i + 1
      j = j - 1
      ii = ii + 1
      jj = jj - 1
    }
    let del = (u - at(uq, i)) / (at(uq, i + p + 1) - at(uq, i))
    let omd = 1.0 - del
    if j - i < k {
      let lam = alf / (alf + bet)
      let oml = 1.0 - lam
      let dw = homogeneous_dist(at(rw, ii - 1), at(rw, jj + 1))
      let max = fmax(lam * alf * most(i - 1), oml * omd * most(i))
      if max * dw > tol {
        break
      }
      rw[jj + 1] = combine2(lam, at(rw, jj + 1), oml, at(rw, ii - 1))
    } else {
      let a = combine2(del, at(rw, jj + 1), omd, at(rw, ii - 1))
      let dw = homogeneous_dist(at(qw, i), a)
      if most(i) * dw > tol {
        break
      }
    }
    if rational {
      i = first
      j = last
      let mut allowed = true
      while j - i > k {
        for w in [at(rw, i - off).w, at(rw, j - off).w] {
          allowed = allowed && !(w < WEIGHT_MIN || w > WEIGHT_MAX)
        }
        i = i + 1
        j = j - 1
      }
      if !allowed {
        break
      }
    }
    i = first
    j = last
    while j - i > k {
      qw[i] = at(rw, i - off)
      qw[j] = at(rw, j - off)
      i = i + 1
      j = j - 1
    }
    for l in (spn - k)..<(m - k) {
      uq[l] = uq[l + 1]
    }
    first = first - 1
    last = last + 1
    k = k + 1
  }
  if k == 0 {
    return c
  }
  let mut j = fout
  let mut i = j
  for l in 1..<k {
    if l % 2 != 0 {
      i = i + 1
    } else {
      j = j - 1
    }
  }
  for l in (i + 1)..<=n {
    qw[j] = qw[l]
    j = j + 1
  }
  {
    degree: p,
    knots: Array::makei(m + 1 - k, i => uq[i]),
    points: Array::makei(n + 1 - k, i => qw[i]),
  }
}

///|
/// The basis function `N[i, p]` over `knots` and its first two derivatives at `u`.
fn one_basis(
  knots : Array[Double],
  i : Int32,
  p : Int32,
  u : Double,
) -> (Double, Double, Double) {
  // N[i + j, q] for j = 0..=p - q, from the span `u` ends (the kernel's left side)
  let mut rows : Array[Double] = Array::makei(p + 1, j => {
    let a = knots[i + j]
    let b = knots[i + j + 1]
    if (a < u && u <= b) || (u == knots[0] && a <= u && u < b) {
      1.0
    } else {
      0.0
    }
  })
  let per = (x : Double, d : Double) => if d > 0.0 { x / d } else { 0.0 }
  let slopes = (row : Array[Double], q : Int32) => {
    // the derivatives of the N[i + j, q] from the N[i + j, q - 1]
    Array::makei(row.length() - 1, j => {
      q.to_double() *
      (
        per(row[j], knots[i + j + q] - knots[i + j]) -
        per(row[j + 1], knots[i + j + q + 1] - knots[i + j + 1])
      )
    })
  }
  let raised = (row : Array[Double], q : Int32) => {
    Array::makei(row.length() - 1, j => {
      per(u - knots[i + j], knots[i + j + q] - knots[i + j]) * row[j] +
      per(knots[i + j + q + 1] - u, knots[i + j + q + 1] - knots[i + j + 1]) *
      row[j + 1]
    })
  }
  let mut d1 = 0.0
  let mut d2 = 0.0
  for q in 1..<=p {
    if q == p - 1 {
      let d = slopes(rows, q)
      d2 = slopes(d, p)[0]
    }
    if q == p {
      d1 = slopes(rows, p)[0]
    }
    rows = raised(rows, q)
  }
  (rows[0], d1, d2)
}

///|
/// The global maximum of the basis function `N[i, p]`.
fn global_max(
  uk : Array[Double],
  m : Int32,
  i : Int32,
  p : Int32,
  tol : Double,
) -> Double raise LoftError {
  guard i >= 0 && i + p + 1 <= m && m < uk.length() else {
    raise Failed("a basis function's index")
  }
  if p == 1 {
    return 1.0
  }
  let mut s = 1
  for k in (i + 1)..<(i + p) {
    if uk[k] == uk[k + 1] {
      s = s + 1
    }
  }
  if s == p {
    return 1.0
  }
  let ui = uk[i]
  let ue = uk[i + p + 1]
  let mut du = (ue - ui) / (p * 10).to_double()
  let mut ur = ui
  let mut ul = ui
  while ur < ue {
    ul = ur
    ur = ur + du
    if ur > ue {
      ur = ue
    }
    if one_basis(uk, i, p, ur).1 < 0.0 {
      break
    }
    guard ur != ul else { raise Failed("a basis function's maximum") }
  }
  for _ in 0..<20 {
    let mut u0 = 0.5 * (ul + ur)
    for _ in 0..<20 {
      let (n, d1, d2) = one_basis(uk, i, p, u0)
      if d1.abs() < tol && n > tol {
        return n
      }
      let step = d1 / d2
      guard step.is_finite() else { raise Failed("a basis function's maximum") }
      u0 = u0 - step
      if u0 <= ui || u0 >= ue {
        break
      }
    }
    du = (ur - ul) / 10.0
    ur = ul
    for _ in 0..<10 {
      ul = ur
      ur = ur + du
      if one_basis(uk, i, p, ur).1 < 0.0 {
        break
      }
    }
  }
  raise Failed("a basis function's maximum")
}
