// Ported from solidcore-kernel/src/nurbs/{knots,nurbs_crv,math}.rs (evaluation of a
// NURBS curve) and curve/line.rs: the curves the edges of an extrusion run on.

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
/// The point of a control point, divided by its weight (`polygon`, the boxes).
fn divided(q : HPoint, rational : Bool) -> Vec3 {
  if rational {
    { x: q.x / q.w, y: q.y / q.w, z: q.z / q.w, }
  } else {
    { x: q.x, y: q.y, z: q.z, }
  }
}

///|
fn at(a : Array[Double], i : Int32) -> Double {
  a.get(i).unwrap_or(@double.not_a_number)
}

///|
fn Nurb::span(self : Nurb) -> Span {
  { lo: at(self.knots, 0), hi: at(self.knots, self.knots.length() - 1), }
}

///|
fn Nurb::point(self : Nurb, i : Int32) -> HPoint {
  self.points.get(i).unwrap_or({ x: 0.0, y: 0.0, z: 0.0, w: 1.0, })
}

///|
fn Nurb::first(self : Nurb) -> Vec3 {
  euclid(self.point(0), self.rational)
}

///|
fn Nurb::last(self : Nurb) -> Vec3 {
  euclid(self.point(self.points.length() - 1), self.rational)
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
/// The span of `u` and the basis functions that do not vanish on it.
fn basis(
  knots : Array[Double],
  p : Int32,
  u : Double,
) -> (Int32, Array[Double]) {
  let n = Array::make(p + 1, 0.0)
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
  let left = Array::make(p + 1, 0.0)
  let right = Array::make(p + 1, 0.0)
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
/// The point at `u` (`evaluate_point`): the end control points at the ends, else the basis
/// functions times the control points, divided by the weight.
fn Nurb::eval(self : Nurb, u : Double) -> Vec3 {
  let ends = self.span()
  let u = ends.clamp(u)
  if u == ends.lo {
    return self.first()
  }
  if u == ends.hi {
    return self.last()
  }
  let (span, n) = basis(self.knots, self.degree, u)
  let mut x = 0.0
  let mut y = 0.0
  let mut z = 0.0
  let mut w = 0.0
  for i, alpha in n {
    if alpha == 0.0 {
      continue
    }
    let q = self.point(span - self.degree + i)
    x += alpha * q.x
    y += alpha * q.y
    z += alpha * q.z
    w += alpha * q.w
  }
  if self.rational {
    { x: x / w, y: y / w, z: z / w, }
  } else {
    { x, y, z, }
  }
}

///|
/// The curve moved by `t`; a weighted point is divided by its weight, moved, and
/// weighted again (`N_CrvTransform`).
fn Nurb::moved(self : Nurb, t : Vec3) -> Nurb {
  let points = self.points.map(q => {
    if self.rational {
      let p : Vec3 = {
        x: q.x / q.w + t.x,
        y: q.y / q.w + t.y,
        z: q.z / q.w + t.z,
      }
      ({ x: p.x * q.w, y: p.y * q.w, z: p.z * q.w, w: q.w, } : HPoint)
    } else {
      { x: q.x + t.x, y: q.y + t.y, z: q.z + t.z, w: q.w, }
    }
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
/// A bounded line: `point + t * scale * vector` for `t` in `domain`, with the knots and the
/// end points of its NURBS form.
priv struct LineCurve {
  point : Vec3
  vector : Vec3
  scale : Double
  domain : Span
  knots : Span
  start : Vec3
  end : Vec3
}

///|
/// `evaluate_step_point`: scaled last.
fn step_point(point : Vec3, vector : Vec3, scale : Double, t : Double) -> Vec3 {
  {
    x: point.x + t * vector.x * scale,
    y: point.y + t * vector.y * scale,
    z: point.z + t * vector.z * scale,
  }
}

///|
/// `Line::bounded`.
fn LineCurve::new(
  point : Vec3,
  vector : Vec3,
  scale : Double,
  domain : Span,
) -> LineCurve {
  let len = @geom.vector_length(vector)
  let (vector, domain) : (Vec3, Span) = if len > EFF_ZERO {
    (vector.over(len), domain)
  } else {
    (axis_x, { lo: domain.lo, hi: domain.lo, })
  }
  {
    point,
    vector,
    scale,
    domain,
    knots: domain,
    start: step_point(point, vector, scale, domain.lo),
    end: step_point(point, vector, scale, domain.hi),
  }
}

///|
let unit_span : Span = { lo: 0.0, hi: 1.0, }

///|
/// `create_line_segment`; `None` for ends at one place.
fn LineCurve::segment(start : Vec3, end : Vec3) -> LineCurve? {
  let v = end - start
  guard @geom.vector_unit(v) is Some(unit) else { return None }
  Some(LineCurve::new(start, unit, @geom.vector_length(v), unit_span))
}

///|
/// The line's own parameter at the parameter `t` of its NURBS form.
fn LineCurve::step(self : LineCurve, t : Double) -> Double {
  let len = self.knots.length()
  if len.abs() <= 0.0 {
    t
  } else {
    self.domain.lo + (t - self.knots.lo) / len * self.domain.length()
  }
}

///|
/// `Line::evaluate_point`: the parameter scaled first.
fn LineCurve::eval(self : LineCurve, t : Double) -> Vec3 {
  let a = self.step(t) * self.scale
  along(self.point, a, self.vector)
}

///|
fn LineCurve::moved(self : LineCurve, t : Vec3) -> LineCurve {
  let place = (p : Vec3) => {
    ({ x: t.x + p.x, y: t.y + p.y, z: t.z + p.z, } : Vec3)
  }
  let start = place(self.point)
  let end = place(step_point(self.point, self.vector, self.scale, 1.0))
  let v = end - start
  {
    ..self,
    point: start,
    vector: unit_or_z(v),
    scale: @geom.vector_length(v),
    start: self.start + t,
    end: self.end + t,
  }
}

///|
/// The line as the NURBS curve the (u, v) curves are kept as.
fn LineCurve::nurb(self : LineCurve) -> Nurb {
  let { lo, hi, } = self.knots
  {
    degree: 1,
    knots: [lo, lo, hi, hi],
    points: [weighted(self.start, 1.0), weighted(self.end, 1.0)],
    rational: false,
  }
}
