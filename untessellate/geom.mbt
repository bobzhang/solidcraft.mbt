// Ported from untessellator-rs v0.4.0 (commit 5934bc11), geom.rs, as it is in SolidCraft's
// crates/feature-mesh-fit. MIT: see LICENSE-MIT and LICENSE-UNTESSELLATOR in this folder.
//
// Small vector and dense linear algebra.

///|
using @values {type Vec3, vec3, vec3_x, vec3_y, vec3_z, vec3_zero}

///|
fn dot(a : Vec3, b : Vec3) -> Double {
  a.x * b.x + a.y * b.y + a.z * b.z
}

///|
fn cross(a : Vec3, b : Vec3) -> Vec3 {
  vec3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
}

///|
fn norm(a : Vec3) -> Double {
  dot(a, a).sqrt()
}

///|
/// The unit vector along `v`; z for one of next to no length.
fn normalize(v : Vec3) -> Vec3 {
  let n = norm(v)
  if n > 1.0e-14 {
    vec3(v.x / n, v.y / n, v.z / n)
  } else {
    vec3_z
  }
}

///|
/// A unit vector across `v`: its product with the axis it is smallest along.
fn perp(v : Vec3) -> Vec3 {
  let (x, y, z) = (v.x.abs(), v.y.abs(), v.z.abs())
  let mut least = x
  let mut e = vec3_x
  if y < least {
    least = y
    e = vec3_y
  }
  if z < least {
    e = vec3_z
  }
  normalize(cross(v, e))
}

///|
/// The eigenvalues of the symmetric matrix [m00, m01, m02, m11, m12, m22], the least first, and
/// their vectors (Jacobi's method).
fn eigen3(m : FixedArray[Double]) -> (FixedArray[Double], FixedArray[Vec3]) {
  let a : FixedArray[FixedArray[Double]] = [
    [m[0], m[1], m[2]],
    [m[1], m[3], m[4]],
    [m[2], m[4], m[5]],
  ]
  let v : FixedArray[FixedArray[Double]] = [
    [1.0, 0.0, 0.0],
    [0.0, 1.0, 0.0],
    [0.0, 0.0, 1.0],
  ]
  for _ in 0..<100 {
    let mut off = 0.0
    let mut p = 0
    let mut q = 1
    for i in 0..<3 {
      for j in (i + 1)..<3 {
        if a[i][j].abs() > off {
          off = a[i][j].abs()
          p = i
          q = j
        }
      }
    }
    if off < 1.0e-15 {
      break
    }
    let theta = (a[q][q] - a[p][p]) / (2.0 * a[p][q])
    let sign = if theta >= 0.0 { 1.0 } else { -1.0 }
    let t = sign / (theta.abs() + (1.0 + theta * theta).sqrt())
    let c = 1.0 / (1.0 + t * t).sqrt()
    let s = t * c
    let apq = a[p][q]
    a[p][p] -= t * apq
    a[q][q] += t * apq
    a[p][q] = 0.0
    a[q][p] = 0.0
    for r in 0..<3 {
      if r == p || r == q {
        continue
      }
      let apr = a[p][r]
      let aqr = a[q][r]
      a[p][r] = c * apr - s * aqr
      a[r][p] = a[p][r]
      a[q][r] = s * apr + c * aqr
      a[r][q] = a[q][r]
    }
    for r in 0..<3 {
      let vp = v[r][p]
      let vq = v[r][q]
      v[r][p] = c * vp - s * vq
      v[r][q] = s * vp + c * vq
    }
  }
  // In order; equal ones, and those that are no numbers, stay as they come.
  let order : FixedArray[Int32] = [0, 1, 2]
  for i in 1..<3 {
    let mut k = i
    while k > 0 && a[order[k]][order[k]] < a[order[k - 1]][order[k - 1]] {
      let swapped = order[k]
      order[k] = order[k - 1]
      order[k - 1] = swapped
      k -= 1
    }
  }
  (order.map(k => a[k][k]), order.map(k => vec3(v[0][k], v[1][k], v[2][k])))
}

///|
/// The solution of three equations by elimination with the largest pivots; none for a singular
/// matrix. Both are written over.
fn solve3(a : FixedArray[FixedArray[Double]], b : FixedArray[Double]) -> Vec3? {
  let m = FixedArray::makei(3, i => {
    let row : FixedArray[Double] = [a[i][0], a[i][1], a[i][2], b[i]]
    row
  })
  for col in 0..<3 {
    let mut piv = col
    for r in (col + 1)..<3 {
      if m[r][col].abs() > m[piv][col].abs() {
        piv = r
      }
    }
    let row = m[col]
    m[col] = m[piv]
    m[piv] = row
    if m[col][col].abs() < 1.0e-13 {
      return None
    }
    for r in (col + 1)..<3 {
      let f = m[r][col] / m[col][col]
      for c in col..<4 {
        m[r][c] -= f * m[col][c]
      }
    }
  }
  let z = m[2][3] / m[2][2]
  let y = (m[1][3] - m[1][2] * z) / m[1][1]
  let x = (m[0][3] - m[0][1] * y - m[0][2] * z) / m[0][0]
  Some(vec3(x, y, z))
}

///|
/// The solution of `n` equations, rows of `n + 1` numbers with the right side last, which are
/// written over; none for a singular matrix or a solution that isn't finite.
fn solve_rows(
  m : FixedArray[FixedArray[Double]],
  n : Int32,
) -> FixedArray[Double]? {
  for c in 0..<n {
    let mut p = c
    for r in (c + 1)..<n {
      if m[r][c].abs() > m[p][c].abs() {
        p = r
      }
    }
    if !(m[p][c].abs() > 1.0e-300) {
      return None
    }
    let row = m[c]
    m[c] = m[p]
    m[p] = row
    for r in (c + 1)..<n {
      let f = m[r][c] / m[c][c]
      if f == 0.0 {
        continue
      }
      for j in c..<=n {
        m[r][j] -= f * m[c][j]
      }
    }
  }
  let x = FixedArray::make(n, 0.0)
  for i = n - 1; i >= 0; i = i - 1 {
    let mut s = m[i][n]
    for j in (i + 1)..<n {
      s -= m[i][j] * x[j]
    }
    x[i] = s / m[i][i]
    if !@values.is_finite(x[i]) {
      return None
    }
  }
  Some(x)
}

///|
/// The same, with pivots compared to the matrix's scale and all of a column cleared.
fn solve_scaled(
  m : FixedArray[FixedArray[Double]],
  n : Int32,
) -> FixedArray[Double]? {
  let mut scale = 0.0
  for i in 0..<n {
    for j in 0..<n {
      scale = Double::max(scale, m[i][j].abs())
    }
  }
  if !(scale > 0.0) {
    return None
  }
  for i in 0..<n {
    let mut piv = i
    for r in (i + 1)..<n {
      if m[r][i].abs() > m[piv][i].abs() {
        piv = r
      }
    }
    if m[piv][i].abs() < 1.0e-14 * scale {
      return None
    }
    let row = m[i]
    m[i] = m[piv]
    m[piv] = row
    for r in 0..<n {
      if r == i {
        continue
      }
      let f = m[r][i] / m[i][i]
      for c in i..<=n {
        m[r][c] -= f * m[i][c]
      }
    }
  }
  Some(FixedArray::makei(n, i => m[i][n] / m[i][i]))
}

///|
/// The order of two numbers, both zeros alike, and one that is no number after the others.
fn compare_numbers(a : Double, b : Double) -> Int32 {
  if a < b {
    -1
  } else if a > b {
    1
  } else if a == b {
    0
  } else if a.is_nan() {
    if b.is_nan() {
      0
    } else {
      1
    }
  } else {
    -1
  }
}

///|
/// The weighted mean of the points `q(0)`, `q(1)` … one for each weight.
fn mean_of(q : (Int32) -> Vec3, w : Array[Double], sum : Double) -> Vec3 {
  let mut x = 0.0
  let mut y = 0.0
  let mut z = 0.0
  for i, wi in w {
    let p = q(i)
    x += wi * p.x
    y += wi * p.y
    z += wi * p.z
  }
  vec3(x / sum, y / sum, z / sum)
}

///|
/// Their weighted covariance about `mean`: [c00, c01, c02, c11, c12, c22].
fn spread_of(
  q : (Int32) -> Vec3,
  w : Array[Double],
  sum : Double,
  mean : Vec3,
) -> FixedArray[Double] {
  let mut xx = 0.0
  let mut xy = 0.0
  let mut xz = 0.0
  let mut yy = 0.0
  let mut yz = 0.0
  let mut zz = 0.0
  for i, wi in w {
    let p = q(i)
    let x = p.x - mean.x
    let y = p.y - mean.y
    let z = p.z - mean.z
    xx += wi * x * x
    xy += wi * x * y
    xz += wi * x * z
    yy += wi * y * y
    yz += wi * y * z
    zz += wi * z * z
  }
  let s = 1.0 / sum
  [xx * s, xy * s, xz * s, yy * s, yz * s, zz * s]
}

///|
/// The larger of two numbers; the other one when one of them is no number.
fn most(a : Double, b : Double) -> Double {
  if a > b || b.is_nan() {
    a
  } else {
    b
  }
}

///|
fn least(a : Double, b : Double) -> Double {
  if a < b || b.is_nan() {
    a
  } else {
    b
  }
}

///|
fn within(x : Double, lo : Double, hi : Double) -> Double {
  if x < lo {
    lo
  } else if x > hi {
    hi
  } else {
    x
  }
}

///|
fn squared(x : Double) -> Double {
  x * x
}

///|
/// The `k`-th smallest of the numbers, from 0, which are moved about; what is no number counts
/// as endless.
fn nth(a : FixedArray[Double], k : Int32) -> Double {
  for i, x in a {
    if x.is_nan() {
      a[i] = @double.infinity
    }
  }
  let mut lo = 0
  let mut hi = a.length() - 1
  while lo < hi {
    let pivot = a[lo + (hi - lo) / 2]
    let mut i = lo
    let mut j = hi
    while i <= j {
      while a[i] < pivot {
        i += 1
      }
      while a[j] > pivot {
        j -= 1
      }
      if i <= j {
        let x = a[i]
        a[i] = a[j]
        a[j] = x
        i += 1
        j -= 1
      }
    }
    if k <= j {
      hi = j
    } else if k >= i {
      lo = i
    } else {
      break
    }
  }
  a[k]
}
