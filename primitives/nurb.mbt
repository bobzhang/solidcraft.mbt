// Ported from solidcore-kernel/src/nurbs/{knots,crv_nurb,crv_common,crv_geom,crv_adv/p2,
// crv_tool/p1,geom}.rs: evaluation of a NURBS curve, the arc as quadratic pieces, and its
// parameters by arc length.

///|
/// A NURBS curve in space or, with `z` zero, in a surface's (u, v). Control points are
/// weighted; the weights are all one, and never divided by, unless `rational`.
priv struct Nurb {
  degree : Int32
  knots : Array[Double]
  points : Array[HPoint]
  rational : Bool
}

///|
fn weighted(p : Vec3, w : Double) -> HPoint {
  { x: w * p.x, y: w * p.y, z: w * p.z, w, }
}

///|
/// The point of a control point, by the weight's reciprocal (`to_euclid`).
fn euclid(q : HPoint, rational : Bool) -> Vec3 {
  if rational {
    let r = 1.0 / q.w
    { x: q.x * r, y: q.y * r, z: q.z * r, }
  } else {
    { x: q.x, y: q.y, z: q.z, }
  }
}

///|
/// The point of a control point, divided by the weight (`TO_EUCLID`).
fn divided(q : HPoint, rational : Bool) -> Vec3 {
  if rational {
    { x: q.x / q.w, y: q.y / q.w, z: q.z / q.w, }
  } else {
    { x: q.x, y: q.y, z: q.z, }
  }
}

///|
fn at(a : ArrayView[Double], i : Int32) -> Double {
  a.get(i).unwrap_or(@double.not_a_number)
}

///|
fn Nurb::point(self : Nurb, i : Int32) -> HPoint {
  self.points.get(i).unwrap_or({ x: 0.0, y: 0.0, z: 0.0, w: 1.0, })
}

///|
fn Nurb::lo(self : Nurb) -> Double {
  at(self.knots, 0)
}

///|
fn Nurb::hi(self : Nurb) -> Double {
  at(self.knots, self.knots.length() - 1)
}

///|
fn Nurb::first(self : Nurb) -> Vec3 {
  divided(self.point(0), self.rational)
}

///|
fn Nurb::last(self : Nurb) -> Vec3 {
  divided(self.point(self.points.length() - 1), self.rational)
}

///|
/// The control points without their weights (`Polygon`).
fn Nurb::polygon(self : Nurb) -> Array[Vec3] {
  self.points.map(q => divided(q, self.rational))
}

///|
/// The control points without their weights (`GetControlPolygon`).
fn Nurb::control_polygon(self : Nurb) -> Array[Vec3] {
  self.points.map(q => euclid(q, self.rational))
}

///|
/// The knot span of `u` (`find_span`, the left side).
fn span_of(knots : Array[Double], p : Int32, u : Double) -> Int32 {
  let m = knots.length() - 1
  if u >= at(knots, m - p) {
    let mut i = m - p - 1
    while at(knots, i + 1) < at(knots, i) + 1.0e-12 && i > p {
      i -= 1
    }
    return i
  }
  if u <= at(knots, p) {
    let mut i = p
    while at(knots, i + 1) < at(knots, i) + 1.0e-12 && i < m - p - 1 {
      i += 1
    }
    return i
  }
  let mut low = p
  let mut high = m - p
  let mut mid = (low + high) / 2
  let mut last = mid
  while u < at(knots, mid) || u >= at(knots, mid + 1) {
    if u < at(knots, mid) {
      high = mid
    } else {
      low = mid
    }
    mid = (low + high) / 2
    if mid == last {
      break
    }
    last = mid
  }
  mid
}

///|
/// The span of `u` and the basis functions that do not vanish on it (`basis_eval_into`).
fn basis(
  knots : Array[Double],
  p : Int32,
  u : Double,
) -> (Int32, FixedArray[Double]) {
  let n = FixedArray::make(p + 1, 0.0)
  let m = knots.length() - 1
  if u == at(knots, p) && u == at(knots, 0) {
    n[0] = 1.0
    return (p, n)
  }
  if u == at(knots, m - p) && u == at(knots, m) {
    n[p] = 1.0
    return (m - p - 1, n)
  }
  let i = span_of(knots, p, u)
  let left = FixedArray::make(p + 1, 0.0)
  let right = FixedArray::make(p + 1, 0.0)
  n[0] = 1.0
  for k in 1..<(p + 1) {
    left[k] = u - at(knots, i + 1 - k)
    right[k] = at(knots, i + k) - u
    let mut saved = 0.0
    for l in 0..<k {
      let (r, f) = (right[l + 1], left[k - l])
      let delta = r + f
      let temp = n[l]
      n[l] = saved + temp * (r / delta)
      saved = temp * (f / delta)
    }
    n[k] = saved
  }
  (i, n)
}

///|
/// The point at `u` (`crv_eval`): the basis functions times the control points, divided by
/// the weight.
fn Nurb::eval(self : Nurb, u : Double) -> Vec3 {
  let (span, n) = basis(self.knots, self.degree, u)
  let mut c : HPoint = { x: 0.0, y: 0.0, z: 0.0, w: 0.0, }
  for i, alpha in n {
    let q = self.point(span - self.degree + i)
    c = {
      x: c.x + alpha * q.x,
      y: c.y + alpha * q.y,
      z: c.z + alpha * q.z,
      w: c.w + alpha * q.w,
    }
  }
  divided(c, self.rational)
}

///|
/// The point and the first two derivatives at `u` (`derivs`), of a curve of degree two or
/// more.
fn Nurb::derivs2(self : Nurb, u : Double) -> (Vec3, Vec3, Vec3) {
  let p = self.degree
  let size = (if p > 2 { p } else { 2 }) + 1
  let table = () => FixedArray::makei(size, _ => FixedArray::make(size, 0.0))
  let ndu = table()
  let bd = table()
  let nsp = span_of(self.knots, p, u)
  let left = FixedArray::make(size, 0.0)
  let right = FixedArray::make(size, 0.0)
  ndu[0][0] = 1.0
  for j in 1..<(p + 1) {
    left[j] = u - at(self.knots, nsp + 1 - j)
    right[j] = at(self.knots, nsp + j) - u
    let mut saved = 0.0
    for r in 0..<j {
      ndu[j][r] = right[r + 1] + left[j - r]
      let temp = ndu[r][j - 1] / ndu[j][r]
      ndu[r][j] = saved + right[r + 1] * temp
      saved = left[j - r] * temp
    }
    ndu[j][j] = saved
  }
  for j in 0..<(p + 1) {
    bd[0][j] = ndu[j][p]
  }
  let der = 2
  let mder = if p < der { p } else { der }
  for r in 0..<(p + 1) {
    let a = table()
    let mut s1 = 0
    let mut s2 = 1
    a[0][0] = 1.0
    for k in 1..<(mder + 1) {
      let mut d = 0.0
      let rk = r - k
      let pk = p - k
      if r >= k {
        a[s2][0] = a[s1][0] / ndu[pk + 1][rk]
        d = a[s2][0] * ndu[rk][pk]
      }
      let j1 = if rk >= -1 { 1 } else { -rk }
      let j2 = if r - 1 <= pk { k - 1 } else { p - r }
      for j in j1..<(j2 + 1) {
        a[s2][j] = (a[s1][j] - a[s1][j - 1]) / ndu[pk + 1][rk + j]
        d += a[s2][j] * ndu[rk + j][pk]
      }
      if r <= pk {
        a[s2][k] = -a[s1][k - 1] / ndu[pk + 1][r]
        d += a[s2][k] * ndu[r][pk]
      }
      bd[k][r] = d
      let t = s1
      s1 = s2
      s2 = t
    }
  }
  let mut r = p
  for k in 1..<(mder + 1) {
    for j in 0..<(p + 1) {
      bd[k][j] = bd[k][j] * r.to_double()
    }
    r *= p - k
  }
  if self.rational {
    let dd = FixedArray::make(3, 0.0)
    for k in 0..<(der + 1) {
      for j in 0..<(p + 1) {
        dd[k] = dd[k] + self.point(nsp - p + j).w * bd[k][j]
      }
    }
    let tri = [[1.0, 0.0, 0.0], [1.0, 1.0, 0.0], [1.0, 2.0, 1.0]]
    for i in 0..<(p + 1) {
      let w = self.point(nsp - p + i).w
      for k in 0..<(der + 1) {
        let mut d = w * bd[k][i]
        for j in 1..<(k + 1) {
          d -= tri[k][j] * dd[j] * bd[k - j][i]
        }
        bd[k][i] = d / dd[0]
      }
    }
  }
  let sum = (k : Int32) => {
    let mut c = vec_zero
    for i in 0..<(p + 1) {
      let q = euclid(self.point(nsp - p + i), self.rational)
      let d = bd[k][i]
      c = { x: c.x + d * q.x, y: c.y + d * q.y, z: c.z + d * q.z, }
    }
    c
  }
  (sum(0), sum(1), sum(2))
}

///|
/// `vectors_angle`, in degrees.
fn vectors_angle_deg(a : Vec3, b : Vec3) -> Double {
  let arg = a.dot(b) / (@geom.vector_length(a) * @geom.vector_length(b))
  let arg = if arg < -1.0 { -1.0 } else if arg > 1.0 { 1.0 } else { arg }
  180.0 * (@det.acos(arg) / PI)
}

///|
/// The length of a circular curve: the angle it turns times its radius, averaged over the
/// curve as `get_type` samples it. The curve's inner knots have full multiplicity.
fn Nurb::circle_length(self : Nurb) -> Double {
  let p = self.degree
  let m = self.knots.length() - 1
  let first = euclid(self.point(0), self.rational)
  let last = euclid(self.point(self.points.length() - 1), self.rational)
  let mut lo = first
  let mut hi = first
  for q in self.polygon() {
    lo = { x: fmin(lo.x, q.x), y: fmin(lo.y, q.y), z: fmin(lo.z, q.z), }
    hi = { x: fmax(hi.x, q.x), y: fmax(hi.y, q.y), z: fmax(hi.z, q.z), }
  }
  let closed = dist(first, last) < dist(lo, hi) * 1.0e-9
  let samples : Array[Vec3] = []
  let mut ca = vec_zero
  let mut na = vec_zero
  let kh = 2 * p
  let mut tl = at(self.knots, p)
  let mut i = p + 1
  while i < m {
    let kl = if i == p + 1 { 0 } else { 1 }
    while i < m && at(self.knots, i) == at(self.knots, i + 1) {
      i += 1
    }
    let kr = if closed && i == m { kh - 1 } else { kh }
    let tr = at(self.knots, i)
    let ti = (tr - tl) / kh.to_double()
    for k in kl..<(kr + 1) {
      let t = if k == kh { tr } else { tl + k.to_double() * ti }
      let (d0, d1, d2) = self.derivs2(t)
      let cross = d1.cross(d2)
      let den = @geom.vector_length(d1)
      let kappa = @geom.vector_length(cross) / (den * den * den)
      let tangent = normalize(d1)
      let binormal = normalize(cross)
      let c = along(d0, 1.0 / kappa, binormal.cross(tangent))
      samples.push(d0)
      ca = ca + c
      na = na + binormal
    }
    tl = tr
    i += 1
  }
  let fac = 1.0 / samples.length().to_double()
  let ca = vec(fac * ca.x, fac * ca.y, fac * ca.z)
  let na = vec(fac * na.x, fac * na.y, fac * na.z)
  let mut ra = 0.0
  for q in samples {
    ra += dist(q, ca)
  }
  ra *= fac
  let angle = if closed {
    360.0
  } else {
    let x = normalize(first - ca)
    let y = na.cross(x)
    let t = last - ca
    let turn = vectors_angle_deg(x, t)
    if y.dot(t) < 0.0 {
      360.0 - turn
    } else {
      turn
    }
  }
  angle / 180.0 * PI * ra
}

///|
/// The arc's parameters made its arc length (`reparam_mult_knots`).
fn Nurb::by_arc_length(self : Nurb) -> Nurb {
  let p = self.degree
  let total = self.circle_length()
  let knots = self.knots.copy()
  let pieces = (self.points.length() - 1) / p
  let mut length = 0.0
  for i in 0..<(p + 1) {
    knots[i] = 0.0
  }
  for piece in 0..<pieces {
    let from = at(self.knots, piece * p + 1)
    let to = at(self.knots, (piece + 1) * p + 1)
    let ends = Array::makei(2 * (p + 1), i => if i <= p { from } else { to })
    let segment : Nurb = {
      degree: p,
      knots: ends,
      points: Array::makei(p + 1, i => self.point(piece * p + i)),
      rational: self.rational,
    }
    length += segment.circle_length()
    if piece == pieces - 1 {
      length = total
    }
    for i in 0..<p {
      knots[(piece + 1) * p + 1 + i] = length
    }
  }
  if knots.length() > 0 {
    knots[knots.length() - 1] = length
  }
  { ..self, knots, }
}

///|
/// How many quadratic pieces an arc of `degrees` takes (`conic_data`).
fn arc_pieces(degrees : Double) -> Int32 {
  if degrees < 91.0 {
    1
  } else if degrees < 181.0 {
    2
  } else if degrees < 271.0 {
    3
  } else {
    4
  }
}

///|
/// The crossing of the tangents at the two ends of an arc piece (`isect_line_line`).
fn tangents_meet(p1 : Vec3, v1 : Vec3, p2 : Vec3, v2 : Vec3) -> Vec3 {
  let v1 = normalize(v1)
  let v2 = normalize(v2)
  let p21 = p2 - p1
  let a00 = v1.dot(v1)
  let a01 = v1.dot(v2)
  let a11 = v2.dot(v2)
  let b0 = v1.dot(p21)
  let b1 = v2.dot(p21)
  let den = a00 * a11 - a01 * a01
  if den.abs() < 1.0e-12 {
    return combine(0.5, p1, 0.5, p2)
  }
  let alpha = (b0 * a11 - b1 * a01) / den
  let beta = (b0 * a01 - b1 * a00) / den
  combine(0.5, along(p1, alpha, v1), 0.5, along(p2, beta, v2))
}

///|
/// An arc from `start` to `end` degrees in the frame, as quadratic pieces
/// (`quadratic_arc_tol`); one within `closing` degrees of a full turn ends where it starts.
fn arc_nurb(
  frame : Placement,
  radius : Double,
  start : Double,
  end : Double,
  closing : Double,
) -> Nurb {
  let theta = end - start
  let pieces = arc_pieces(theta)
  let dtheta = theta / pieces.to_double()
  let x = normalize(frame.x)
  let y = normalize(frame.y)
  let w1 = @det.cos(PI * dtheta / 360.0)
  let on_circle = (angle : Double) => {
    let c = @det.cos(angle)
    let s = @det.sin(angle)
    let a = radius * c
    let b = radius * s
    let o = frame.origin
    let p = vec(
      o.x + a * x.x + b * y.x,
      o.y + a * x.y + b * y.y,
      o.z + a * x.z + b * y.z,
    )
    (p, combine(-s, x, c, y))
  }
  let mut angle = PI * start / 180.0
  let (p0, t0) = on_circle(angle)
  let points = [weighted(p0, 1.0)]
  let step = PI * dtheta / 180.0
  for _ in 0..<pieces; from = (p0, t0) {
    angle += step
    let (p2, t2) = on_circle(angle)
    points.push(weighted(tangents_meet(from.0, from.1, p2, t2), w1))
    points.push(weighted(p2, 1.0))
    continue (p2, t2)
  }
  if theta > 360.0 - closing {
    points[points.length() - 1] = points[0]
  }
  let inner : Array[Double] = match pieces {
    2 => [0.5, 0.5]
    3 => [1.0 / 3.0, 1.0 / 3.0, 2.0 / 3.0, 2.0 / 3.0]
    4 => [0.25, 0.25, 0.5, 0.5, 0.75, 0.75]
    _ => []
  }
  {
    degree: 2,
    knots: [0.0, 0.0, 0.0, ..inner, 1.0, 1.0, 1.0],
    points,
    rational: true,
  }
}

///|
fn Nurb::span(self : Nurb) -> Span {
  { lo: self.lo(), hi: self.hi(), }
}

///|
/// The point at `u` (`evaluate_point`): the end control points at the ends.
fn Nurb::evaluate(self : Nurb, u : Double) -> Vec3 {
  let ends = self.span()
  let u = ends.clamp(u)
  if u == ends.lo {
    self.first()
  } else if u == ends.hi {
    self.last()
  } else {
    self.eval(u)
  }
}

///|
/// The curve moved by `t`; a weighted point is divided by its weight, moved, and
/// weighted again (`N_CrvTransform`).
fn Nurb::moved(self : Nurb, t : Vec3) -> Nurb {
  let points = self.points.map(q => {
    if self.rational {
      weighted(vec(q.x / q.w + t.x, q.y / q.w + t.y, q.z / q.w + t.z), q.w)
    } else {
      ({ x: q.x + t.x, y: q.y + t.y, z: q.z + t.z, w: q.w, } : HPoint)
    }
  })
  { ..self, points, }
}

///|
/// The curve carried by a motion; a weighted point is divided by its weight first.
fn Nurb::carried(self : Nurb, by : Placement) -> Nurb {
  let points = self.points.map(q => {
    let w = if self.rational { q.w } else { 1.0 }
    weighted(by.matrix_point(divided(q, self.rational)), w)
  })
  { ..self, points, }
}

///|
/// The curve with its first two coordinates exchanged.
fn Nurb::swapped(self : Nurb) -> Nurb {
  {
    ..self,
    points: self.points.map(q => ({ x: q.y, y: q.x, z: q.z, w: q.w, } : HPoint)),
  }
}

///|
/// How many different knots a knot vector has.
fn distinct(knots : Array[Double]) -> Int32 {
  let mut n = 0
  for i, t in knots {
    if i == 0 || t != at(knots, i - 1) {
      n += 1
    }
  }
  n
}

///|
/// `NL_PTOL`: an angle this near 0 degrees is 0.
const SNAP_ANGLE : Double = 1.0e-12

///|
/// A circle's or an arc's NURBS form over its angles in the frame, degrees
/// (`elliptical_arc_tol`).
fn circle_nurb(frame : Placement, radius : Double, arc : Span) -> Nurb {
  let { lo, hi, } = arc
  let mut hi = if hi <= lo { hi + 360.0 } else { hi }
  if hi - lo > 360.0 {
    hi = lo + 360.0
  }
  let polar = (degrees : Double) => {
    let a = PI * degrees / 180.0
    let e = 180.0 *
      @det.atan2(radius * @det.sin(a) / radius, radius * @det.cos(a) / radius) /
      PI
    let e = if e.abs() <= SNAP_ANGLE { 0.0 } else { e }
    if e < 0.0 {
      e + 360.0
    } else {
      e
    }
  }
  let (start, end) = (polar(lo), polar(hi))
  // the end taken into the turn after the start (`conic_data`)
  let end = if end < start + 1.0e-6 { end + 360.0 } else { end }
  let end = if end - start > 360.0 - 1.0e-6 { end - 360.0 } else { end }
  let end = if end - start < 1.0e-6 { start + 360.0 } else { end }
  let x = normalize(frame.x)
  let c = arc_nurb(
    { ..frame, x, y: normalize(frame.y), },
    radius,
    start,
    end,
    0.01,
  )
  { ..c, points: c.points.map(q => weighted(euclid(q, true), q.w)), }
}
