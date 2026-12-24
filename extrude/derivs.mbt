// Ported from solidcore-kernel/src/nurbs/{nurbs_crv,crv_nurb,crv_geom}.rs and
// nurbs/crv_adv/p2.rs (`reparam_mult_knots`): derivatives of a NURBS curve and the
// parameter by arc length of a circle.

///|
/// The span of `u` and the basis functions' derivatives up to `order`, row by order.
/// `whole` divides by a knot difference before the product (`N_CrvDerivs`), else after it.
fn basis_derivs(
  knots : Array[Double],
  p : Int32,
  u : Double,
  order : Int32,
  whole : Bool,
) -> (Int32, Array[Array[Double]]) {
  let span = span_of(knots, p, u)
  let ndu = Array::makei(p + 1, _ => Array::make(p + 1, 0.0))
  let left = Array::make(p + 1, 0.0)
  let right = Array::make(p + 1, 0.0)
  ndu[0][0] = 1.0
  for j in 1..<(p + 1) {
    left[j] = u - at(knots, span + 1 - j)
    right[j] = at(knots, span + j) - u
    let mut saved = 0.0
    for r in 0..<j {
      let (rr, ll) = (right[r + 1], left[j - r])
      let den = rr + ll
      ndu[j][r] = den
      let prev = ndu[r][j - 1]
      if whole {
        let temp = prev / den
        ndu[r][j] = saved + rr * temp
        saved = ll * temp
      } else {
        ndu[r][j] = saved + prev * (rr / den)
        saved = prev * (ll / den)
      }
    }
    ndu[j][j] = saved
  }
  let out = Array::makei(order + 1, _ => Array::make(p + 1, 0.0))
  for j in 0..<(p + 1) {
    out[0][j] = ndu[j][p]
  }
  let top = if p < order { p } else { order }
  for r in 0..<(p + 1) {
    let mut a = Array::make(order + 2, 0.0)
    let mut b = Array::make(order + 2, 0.0)
    a[0] = 1.0
    for k in 1..<(top + 1) {
      let mut d = 0.0
      let (rk, pk) = (r - k, p - k)
      if r >= k {
        b[0] = a[0] / ndu[pk + 1][rk]
        d = b[0] * ndu[rk][pk]
      }
      let j1 = if rk >= -1 { 1 } else { -rk }
      let j2 = if r - 1 <= pk { k - 1 } else { p - r }
      for j in j1..<(j2 + 1) {
        b[j] = (a[j] - a[j - 1]) / ndu[pk + 1][rk + j]
        d += b[j] * ndu[rk + j][pk]
      }
      if r <= pk {
        b[k] = -a[k - 1] / ndu[pk + 1][r]
        d += b[k] * ndu[r][pk]
      }
      out[k][r] = d
      let t = a
      a = b
      b = t
    }
  }
  let mut r = p
  for k in 1..<(top + 1) {
    for j in 0..<(p + 1) {
      out[k][j] = out[k][j] * r.to_double()
    }
    r = r * (p - k)
  }
  (span, out)
}

///|
fn choose(n : Int32, k : Int32) -> Double {
  match (n, k) {
    (2, 1) => 2.0
    (3, 1 | 2) => 3.0
    _ => 1.0
  }
}

///|
/// The point and derivatives at `u`, up to the second (`derivs`).
fn Nurb::derivs(
  self : Nurb,
  u : Double,
  order : Int32,
  whole~ : Bool = false,
) -> Array[Vec3] {
  let p = self.degree
  let (span, rows) = basis_derivs(self.knots, p, u, order, whole)
  let first = span - p
  if self.rational {
    let w = Array::make(order + 1, 0.0)
    for k in 0..<(order + 1) {
      for i in 0..<(p + 1) {
        w[k] += self.point(first + i).w * rows[k][i]
      }
    }
    for i in 0..<(p + 1) {
      let wi = self.point(first + i).w
      for k in 0..<(order + 1) {
        let mut d = wi * rows[k][i]
        for j in 1..<(k + 1) {
          d -= choose(k, j) * w[j] * rows[k - j][i]
        }
        rows[k][i] = d / w[0]
      }
    }
  }
  let out = []
  for k in 0..<(order + 1) {
    let mut c : Vec3 = { x: 0.0, y: 0.0, z: 0.0, }
    for i in 0..<(p + 1) {
      let q = euclid(self.point(first + i), self.rational)
      let b = rows[k][i]
      c = { x: c.x + b * q.x, y: c.y + b * q.y, z: c.z + b * q.z, }
    }
    out.push(c)
  }
  out
}

///|
/// The length of a circular arc given as a quadratic NURBS curve: its radius and angle
/// measured at samples (`arc_length` with `get_type`).
fn Nurb::circle_length(self : Nurb) -> Double {
  let p = self.degree
  let m = self.knots.length() - 1
  let (a, b) = (self.first(), self.last())
  let mut size : Bounds? = None
  for q in self.points {
    let e = euclid(q, self.rational)
    match size {
      None => size = Some(Bounds::of([e]))
      Some(s) => s.add(e)
    }
  }
  let tol = match size {
    Some(s) => distance(s.min, s.max) * 1.0e-9
    None => 0.0
  }
  let closed = distance(a, b) < tol
  let kh = 2 * p
  let points = []
  let mut centre : Vec3 = { x: 0.0, y: 0.0, z: 0.0, }
  let mut normal : Vec3 = { x: 0.0, y: 0.0, z: 0.0, }
  let mut tl = at(self.knots, p)
  let mut i = p + 1
  while i < m {
    let kl = if i != p + 1 { 1 } else { 0 }
    while i < m && at(self.knots, i) == at(self.knots, i + 1) {
      i += 1
    }
    let kr = if closed && i == m { kh - 1 } else { kh }
    let tr = at(self.knots, i)
    let ti = (tr - tl) / kh.to_double()
    for k in kl..<(kr + 1) {
      let t = if k == kh { tr } else { tl + k.to_double() * ti }
      let d = self.derivs(t, 2, whole=true)
      let (d1, d2) = (d[1], d[2])
      let num = @geom.vector_length(d1.cross(d2))
      let den = @geom.vector_length(d1)
      let kap = num / (den * den * den)
      let tangent = unit_by_product(d1)
      let binormal = unit_by_product(d1.cross(d2))
      let across = binormal.cross(tangent)
      points.push(d[0])
      centre = centre + along(d[0], 1.0 / kap, across)
      normal = normal + binormal
    }
    tl = tr
    i += 1
  }
  let fac = 1.0 / points.length().to_double()
  let scaled = (v : Vec3) => {
    ({ x: fac * v.x, y: fac * v.y, z: fac * v.z, } : Vec3)
  }
  let centre = scaled(centre)
  let normal = scaled(normal)
  let mut radius = 0.0
  for q in points {
    radius += distance(q, centre)
  }
  radius *= fac
  let xx = unit_by_product(a - centre)
  let yy = normal.cross(xx)
  let angle = if closed {
    360.0
  } else {
    let t = b - centre
    let c = xx.dot(t) / (@geom.vector_length(xx) * @geom.vector_length(t))
    let ang = 180.0 * (@det.acos(fmax(-1.0, fmin(1.0, c))) / PI)
    if yy.dot(t) < 0.0 {
      360.0 - ang
    } else {
      ang
    }
  }
  angle / 180.0 * PI * radius
}

///|
/// The knots of a chain of quadratic arcs by their lengths (`reparam_mult_knots`).
fn Nurb::length_knots(self : Nurb) -> Array[Double] {
  let len = self.circle_length()
  let arcs = (self.points.length() - 1) / 2
  let out = [0.0, 0.0, 0.0]
  let mut u = 0.0
  for i in 0..<(arcs - 1) {
    let (lo, hi) = (at(self.knots, 2 * i + 2), at(self.knots, 2 * i + 3))
    let part : Nurb = {
      ..self,
      knots: [lo, lo, lo, hi, hi, hi],
      points: Array::makei(3, k => self.point(2 * i + k)),
    }
    u += part.circle_length()
    out.push(u)
    out.push(u)
  }
  out.append([len, len, len])
  out
}
