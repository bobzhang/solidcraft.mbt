// Ported from solidcore-kernel/src/curve/line.rs: the bounded line.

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
    (vec_x, { lo: domain.lo, hi: domain.lo, })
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
    vector: @geom.unit_or_z(v),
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

///|
fn LineCurve::carried(self : LineCurve, by : Placement) -> LineCurve {
  let start = by.point(self.point)
  let end = by.point(step_point(self.point, self.vector, self.scale, 1.0))
  let v = end - start
  {
    ..self,
    point: start,
    vector: @geom.unit_or_z(v),
    scale: @geom.vector_length(v),
    start: by.matrix_point(self.start),
    end: by.matrix_point(self.end),
  }
}
