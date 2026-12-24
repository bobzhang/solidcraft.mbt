// What a patch meeting a face with G2 … G4 has to do: the face as a height over its tangent
// plane, and what that asks of the curves of the patch leaving the shared edge. Ported from
// solidcore/crates/solidcore-nurbs/src/form_fill/linkage.rs.

///|
/// The highest continuity order: G4.
const MAX_CONTINUITY : Int32 = 4

///|
/// Numbers a target is differentiated by: two components of each of `x1 … x3`.
const SEEDS : Int32 = 6

///|
/// A surface near a point as a height over its tangent plane, to order `order` (2 … 4), on the
/// frame `t = n × w`, `w` (`w` the direction the surface leaves the shared curve in):
/// `forms[m - 2][j]` is the coefficient of `x_t^(m-j) x_w^j` in the form of order m.
priv struct Jet {
  order : Int32
  forms : Array[Array[Double]]
}

///|
/// A number with its gradient by the `SEEDS` components.
priv struct Dual {
  value : Double
  grad : Array[Double]
}

///|
fn Dual::of(value : Double) -> Dual {
  { value, grad: Array::make(SEEDS, 0.0), }
}

///|
fn Dual::seed(value : Double, i : Int32) -> Dual {
  let d = Dual::of(value)
  if i >= 0 && i < SEEDS {
    d.grad[i] = 1.0
  }
  d
}

///|
fn Dual::scale(self : Dual, k : Double) -> Dual {
  { value: self.value * k, grad: self.grad.map(g => g * k), }
}

///|
fn Dual::plus(self : Dual, o : Dual) -> Dual {
  {
    value: self.value + o.value,
    grad: self.grad.mapi((i, g) => g + o.grad[i]),
  }
}

///|
fn Dual::times(self : Dual, o : Dual) -> Dual {
  {
    value: self.value * o.value,
    grad: self.grad.mapi((i, g) => g * o.value + self.value * o.grad[i]),
  }
}

///|
fn fill_factorial(k : Int32) -> Double {
  let mut x = 1.0
  for i in 1..<=k {
    x *= i.to_double()
  }
  x
}

///|
/// The product of two series cut at `top`.
fn dual_mul(a : Array[Dual], b : Array[Dual], top : Int32) -> Array[Dual] {
  let out = Array::makei(top + 1, _ => Dual::of(0.0))
  for i in 0..<a.length().min(top + 1) {
    for j in 0..<b.length().min(top + 1 - i) {
      out[i + j] = out[i + j].plus(a[i].times(b[j]))
    }
  }
  out
}

///|
fn dual_power(a : Array[Dual], e : Int32, top : Int32) -> Array[Dual] {
  let mut out = Array::makei(top + 1, i => {
    Dual::of(if i == 0 { 1.0 } else { 0.0 })
  })
  for _ in 0..<e {
    out = dual_mul(out, a, top)
  }
  out
}

///|
fn series_mul(
  a : Array[Double],
  b : Array[Double],
  top : Int32,
) -> Array[Double] {
  let out = Array::make(top + 1, 0.0)
  for i in 0..<a.length().min(top + 1) {
    for j in 0..<b.length().min(top + 1 - i) {
      out[i + j] += a[i] * b[j]
    }
  }
  out
}

///|
fn series_power(a : Array[Double], e : Int32, top : Int32) -> Array[Double] {
  let mut out = Array::makei(top + 1, i => if i == 0 { 1.0 } else { 0.0 })
  for _ in 0..<e {
    out = series_mul(out, a, top)
  }
  out
}

///|
/// The form of order `m` at a tangent vector's components `(a_t, a_w)`.
fn Jet::form(self : Jet, m : Int32, a : (Double, Double)) -> Double? {
  guard m >= 2 && m <= self.order && self.forms.get(m - 2) is Some(c) else {
    return None
  }
  let mut sum = 0.0
  for j in 0..<=m {
    sum += c.get(j).unwrap_or(0.0) * @det.powi(a.0, m - j) * @det.powi(a.1, j)
  }
  Some(sum)
}

///|
/// What orders `2 … order` ask of `n · c⁽ᵏ⁾` for a curve whose first derivatives have the
/// tangent plane components `x[j - 1] = (x_j · t, x_j · w)`: item `k - 2` is order k's value and
/// its derivative by each component of each `x_j`. Empty when too few are given.
fn Jet::linearised(self : Jet, x : Array[(Double, Double)]) -> Array[Dual] {
  let top = self.order
  if x.length() + 1 < top || top > MAX_CONTINUITY {
    return []
  }
  let st = Array::makei(top + 1, _ => Dual::of(0.0))
  let sw = Array::makei(top + 1, _ => Dual::of(0.0))
  for j in 0..<(top - 1) {
    let k = 1.0 / fill_factorial(j + 1)
    st[j + 1] = Dual::seed(x[j].0, 2 * j).scale(k)
    sw[j + 1] = Dual::seed(x[j].1, 2 * j + 1).scale(k)
  }
  let height = Array::makei(top + 1, _ => Dual::of(0.0))
  for m in 2..<=top {
    guard self.forms.get(m - 2) is Some(coefficients) else { return [] }
    for j in 0..<=m {
      let c = coefficients.get(j).unwrap_or(0.0)
      let monomial = dual_mul(
        dual_power(st, m - j, top),
        dual_power(sw, j, top),
        top,
      )
      for i in 0..<=top {
        height[i] = height[i].plus(monomial[i].scale(c / fill_factorial(m)))
      }
    }
  }
  let out = []
  for k in 2..<=top {
    out.push(height[k].scale(fill_factorial(k)))
  }
  out
}

///|
/// The height jet from the surface's exact partials (`fill_partials`), on the frame
/// `t = n × w`, `w`. `None` where the tangent plane degenerates.
fn jet_of(
  d : Array[@values.Vec3],
  n : @values.Vec3,
  w : @values.Vec3,
  order : Int32,
) -> Jet? {
  let nodes = [0.0, 1.0, -1.0, 2.0, -2.0]
  if order < 2 || order > MAX_CONTINUITY {
    return None
  }
  let t = n.cross(w)
  // The form of order m at `t + λ w` is a polynomial of degree m in λ: its coefficients are the
  // form's.
  let along = []
  for l in nodes {
    guard heights(d, n, t + w.scale(l), order) is Some(h) else { return None }
    along.push(h)
  }
  let forms = []
  for m in 2..<=order {
    let values = Array::makei(m + 1, i => along[i][m])
    guard polynomial_through(nodes[0:m + 1].to_owned(), values) is Some(c) else {
      return None
    }
    forms.push(c)
  }
  if forms.all(f => f.all(x => x.is_finite())) {
    Some({ order, forms, })
  } else {
    None
  }
}

///|
/// The forms of order `0 … order` at the tangent vector `a`: the curve on the surface whose foot
/// runs straight along `a`, its parameters' series solved order by order.
fn heights(
  d : Array[@values.Vec3],
  n : @values.Vec3,
  a : @values.Vec3,
  order : Int32,
) -> Array[Double]? {
  let size = FILL_MAX_ORDER + 1
  let su = d[size]
  let sv = d[1]
  let (e, f, g) = (su.dot(su), su.dot(sv), sv.dot(sv))
  let det = e * g - f * f
  // A pole: one way of the parameters collapses against the other, or the two run together.
  if !(fmin(e, g) > 1.0e-20 * fmax(e, g) && det > 1.0e-12 * e * g) {
    return None
  }
  let tangential = (x : @values.Vec3) => x - n.scale(x.dot(n))
  let du = Array::make(order + 1, 0.0)
  let dv = Array::make(order + 1, 0.0)
  for k in 1..<=order {
    // The coefficient with this order's rates still nought, then the rates that make its part
    // in the tangent plane `a` (k = 1) or nought.
    guard composed(d, du, dv, order) is Some(c) else { return None }
    let have = c[k]
    let want = if k == 1 { tangential(a) } else { v3(0.0, 0.0, 0.0) }
    let b = want - tangential(have)
    let (bu, bv) = (b.dot(su), b.dot(sv))
    du[k] = (g * bu - f * bv) / det
    dv[k] = (e * bv - f * bu) / det
  }
  guard composed(d, du, dv, order) is Some(c) else { return None }
  Some(c.mapi((k, x) => fill_factorial(k) * n.dot(x)))
}

///|
/// The series of `S(u + δu, v + δv) - S(u, v)` for the series `du` and `dv`.
fn composed(
  d : Array[@values.Vec3],
  du : Array[Double],
  dv : Array[Double],
  order : Int32,
) -> Array[@values.Vec3]? {
  let size = FILL_MAX_ORDER + 1
  let out = Array::make(order + 1, v3(0.0, 0.0, 0.0))
  for i in 0..<=order {
    for j in 0..<=(order - i) {
      if i + j == 0 {
        continue
      }
      let term = series_mul(
        series_power(du, i, order),
        series_power(dv, j, order),
        order,
      )
      let scale = 1.0 / (fill_factorial(i) * fill_factorial(j))
      for k in 0..<=order {
        out[k] = out[k] + d[i * size + j].scale(term[k] * scale)
      }
    }
  }
  if out.all(p => p.is_finite()) {
    Some(out)
  } else {
    None
  }
}

///|
/// The coefficients of the polynomial through `(nodes[i], values[i])`: Newton's divided
/// differences, expanded.
fn polynomial_through(
  nodes : Array[Double],
  values : Array[Double],
) -> Array[Double]? {
  let m = nodes.length()
  if values.length() != m || m == 0 {
    return None
  }
  let dd = values.copy()
  for level in 1..<m {
    for i = m - 1; i >= level; i = i - 1 {
      let span = nodes[i] - nodes[i - level]
      if span == 0.0 {
        return None
      }
      dd[i] = (dd[i] - dd[i - 1]) / span
    }
  }
  let mut c = Array::make(m, 0.0)
  for i = m - 1; i >= 0; i = i - 1 {
    let next = Array::make(m, 0.0)
    for k, ck in c {
      if k + 1 < m {
        next[k + 1] += ck
      }
      next[k] -= ck * nodes[i]
    }
    next[0] += dd[i]
    c = next
  }
  if c.all(x => x.is_finite()) {
    Some(c)
  } else {
    None
  }
}
