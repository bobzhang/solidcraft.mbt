// `solidcore-hlr/src/hlr/spline.rs`: the spline work hidden lines need. A curve's part between
// two parameters and its Bézier pieces, the binomials of Bernstein products, and a rational
// spline surface's points.

///|
/// `C(n, k)`.
fn binomial(n : Int32, k : Int32) -> Double {
  if k > n || k < 0 {
    return 0.0
  }
  for i in 0..<k; c = 1.0 {
    continue c * (n - i).to_double() / (i + 1).to_double()
  } nobreak {
    c
  }
}

///|
/// The part of the degree-`p` spline on `knots` and `ctrl` over `[a, b]`, within its domain: its
/// knots and control points.
fn segment(
  p : Int32,
  knots : ArrayView[Double],
  ctrl : ArrayView[HPoint],
  a : Double,
  b : Double,
) -> (Array[Double], Array[HPoint])? {
  Some(@nurbs.segment_data(p, knots, ctrl, a, b)) catch {
    _ => None
  }
}

///|
/// The control points of the part of the Bézier curve `ctrl` over `[a, b]` in `[0, 1]`.
fn bezier_segment(
  ctrl : Array[HPoint],
  a : Double,
  b : Double,
) -> Array[HPoint]? {
  if !(a.is_finite() && b.is_finite() && 0.0 <= a && a < b && b <= 1.0) {
    return None
  }
  let p = ctrl.length() - 1
  if p <= 0 {
    return None
  }
  if a == 0.0 && b == 1.0 {
    return Some(ctrl)
  }
  // de Casteljau at both ends.
  let cut = (net : Array[HPoint], t : Double) => {
    let row = net.copy()
    let left = [row[0]]
    let right = [row[p]]
    for n = p; n > 0; n = n - 1 {
      for i in 0..<n {
        row[i] = row[i].scale(1.0 - t) + row[i + 1].scale(t)
      }
      left.push(row[0])
      right.push(row[n - 1])
    }
    right.rev_in_place()
    (left, right)
  }
  let head = if b == 1.0 { ctrl } else { cut(ctrl, b).0 }
  if a == 0.0 {
    Some(head)
  } else {
    Some(cut(head, a / b).1)
  }
}

///|
/// One Bézier piece of a curve: the span of the parameter it covers and its control points.
priv struct Piece3 {
  span : Pair
  ctrl : Array[HPoint]
}

///|
/// The Bézier pieces of the spline on `knots` and `ctrl` over its whole domain; empty when it
/// isn't a curve.
fn pieces(knots : ArrayView[Double], ctrl : ArrayView[HPoint]) -> Array[Piece3] {
  let degree = knots.length() - ctrl.length() - 1
  let out = @nurbs.NurbsCurve::from_homogeneous(degree, knots, ctrl)
    .pieces()
    .map(p => { span: p.span(), ctrl: p.ctrl(), }) catch {
      _ => return []
    }
  for p in out {
    for h in p.ctrl {
      if !(h.is_finite() && h.w > 0.0) {
        return []
      }
    }
  }
  out
}

///|
/// A rational spline surface: its control net (u fastest), degrees, counts and knots.
priv struct Net {
  ctrl : Array[HPoint]
  degree : (Int32, Int32)
  count : (Int32, Int32)
  knots : (Array[Double], Array[Double])
}

///|
/// The surface of `rows` (`rows[i][j]`, i along u) on knots `u` and `v`; `None` when it isn't one.
fn Net::new(
  u : Array[Double],
  v : Array[Double],
  rows : Array[Array[HPoint]],
) -> Net? {
  let nu = rows.length()
  guard rows.get(0) is Some(first) else { return None }
  let nv = first.length()
  let pu = u.length() - nu - 1
  let pv = v.length() - nv - 1
  if pu <= 0 || pv <= 0 || rows.any(r => r.length() != nv) {
    return None
  }
  if rows.any(r => r.any(h => !h.is_finite() || !(h.w > 0.0))) {
    return None
  }
  let ctrl = []
  for j in 0..<nv {
    for row in rows {
      ctrl.push(row[j])
    }
  }
  ignore(@nurbs.tensor_dimensions((pu, pv), (u, v), ctrl.length())) catch {
    _ => return None
  }
  Some({ ctrl, degree: (pu, pv), count: (nu, nv), knots: (u, v), })
}

///|
/// `((u0, u1), (v0, v1))`: from the degree's knot to the count's.
fn Net::domain(self : Net) -> (Pair, Pair) {
  (
    (self.knots.0[self.degree.0], self.knots.0[self.count.0]),
    (self.knots.1[self.degree.1], self.knots.1[self.count.1]),
  )
}

///|
/// The non-zero basis functions of degree `p` on `knots` at `t`, for `n` control points, into
/// `out`; the index of the first (The NURBS Book, A2.2).
fn basis_at(
  p : Int32,
  knots : Array[Double],
  n : Int32,
  t : Double,
  out : FixedArray[Double],
) -> Int32 {
  let k = p + partition_point(knots[p + 1:n], u => u <= t)
  out[0] = 1.0
  for j in 1..<(p + 1) {
    let mut saved = 0.0
    for r in 0..<j {
      let right = knots[k + r + 1] - t
      let left = t - knots[k + 1 - j + r]
      let sum = right + left
      let temp = if sum == 0.0 { 0.0 } else { out[r] / sum }
      out[r] = saved + right * temp
      saved = left * temp
    }
    out[j] = saved
  }
  k - p
}

///|
/// The point at `(u, v)`.
fn Net::eval(self : Net, u : Double, v : Double) -> Vec3? {
  if !(u.is_finite() && v.is_finite()) {
    return None
  }
  let (du, dv) = self.domain()
  let (pu, pv) = self.degree
  let (nu, nv) = self.count
  let bu = FixedArray::make(pu + 1, 0.0)
  let bv = FixedArray::make(pv + 1, 0.0)
  let i0 = basis_at(pu, self.knots.0, nu, clamp_to(u, du.0, du.1), bu)
  let j0 = basis_at(pv, self.knots.1, nv, clamp_to(v, dv.0, dv.1), bv)
  let mut x = 0.0
  let mut y = 0.0
  let mut z = 0.0
  let mut w = 0.0
  for b in 0..<(pv + 1) {
    let row = (j0 + b) * nu + i0
    for a in 0..<(pu + 1) {
      let h = self.ctrl[row + a]
      let k = bu[a] * bv[b]
      x += h.x * k
      y += h.y * k
      z += h.z * k
      w += h.w * k
    }
  }
  let p = vec3(x / w, y / w, z / w)
  if p.is_finite() {
    Some(p)
  } else {
    None
  }
}

///|
/// Whether the whole patch lies at a height of at least `-allowance` over the plane through
/// `origin` with `normal`, by its control hull, halved along the longer way until it tells.
/// A patch whose hull never tells is taken not to.
fn Net::above_plane(
  self : Net,
  origin : Vec3,
  normal : Vec3,
  allowance : Double,
) -> Bool {
  // The rounding of a height's own arithmetic, charged against the claim.
  let height = (h : HPoint) => {
    let d = (h.x - origin.x * h.w) * normal.x +
      (h.y - origin.y * h.w) * normal.y +
      (h.z - origin.z * h.w) * normal.z
    let reach = h.x.abs() +
      h.y.abs() +
      h.z.abs() +
      (origin.x.abs() + origin.y.abs() + origin.z.abs()) * h.w
    d + allowance * h.w - 16.0 * EPSILON * reach
  }
  let (nu, nv) = self.count
  let mut rows = Array::makei(nv, j => {
    Array::makei(nu, i => height(self.ctrl[j * nu + i]))
  })
  let mut knots = (self.knots.0.copy(), self.knots.1.copy())
  let (pu, pv) = self.degree
  // Rows along u; the other way is done on the transposed net.
  let across = (net : Array[Array[Double]]) => {
    if net.is_empty() {
      []
    } else {
      Array::makei(net[0].length(), i => net.map(r => r[i]))
    }
  }
  for _ in 0..<12 {
    if rows.all(r => r.all(x => x >= 0.0)) {
      return true
    }
    let (ku, ru) = halved(pu, knots.0, rows)
    let (kv, rv) = halved(pv, knots.1, across(ru))
    knots = (ku, kv)
    rows = across(rv)
    if rows.length() * rows.get(0).unwrap_or([]).length() > 65536 {
      return false
    }
  }
  false
}

///|
/// The rows of a scalar net with a knot put in the middle of every span.
fn halved(
  p : Int32,
  knots : Array[Double],
  rows : Array[Array[Double]],
) -> (Array[Double], Array[Array[Double]]) {
  let mut k = knots
  let mut net = rows
  let n = knots.length() - p - 1
  let mids = []
  for i in p..<n {
    let mid = 0.5 * (knots[i] + knots[i + 1])
    if knots[i] < mid && mid < knots[i + 1] {
      mids.push(mid)
    }
  }
  for t in mids {
    let count = k.length() - p - 1
    let at = p + partition_point(k[p + 1:count], u => u <= t)
    let old = k
    net = net.map(row => {
      Array::makei(count + 1, i => {
        if i <= at - p {
          row[i]
        } else if i > at {
          row[i - 1]
        } else {
          let a = (t - old[i]) / (old[i + p] - old[i])
          (1.0 - a) * row[i - 1] + a * row[i]
        }
      })
    })
    let next = old.copy()
    next.insert(at + 1, t)
    k = next
  }
  (k, net)
}
