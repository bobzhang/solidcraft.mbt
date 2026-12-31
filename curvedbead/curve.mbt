// An edge's curve as the bead builder reads it: its point and direction at a parameter.

///|
priv enum Shape {
  Line(Vec3, Vec3)
  /// The centre, the two axes and the radius along each.
  Conic(Vec3, Vec3, Vec3, Double, Double)
  Spline(Array[Double], Array[@geom.HPoint])
}

///|
priv struct EdgeCurve {
  shape : Shape
  interval : (Double, Double)
}

///|
fn weighted(p : Vec3, w : Double) -> @geom.HPoint {
  { x: p.x * w, y: p.y * w, z: p.z * w, w, }
}

///|
fn EdgeCurve::of(edge : @brep.Edge) -> EdgeCurve? {
  let shape = match edge.parameters() {
    Line(start~, end~) => Some(Shape::Line(start, end))
    Circle(frame~, radius~) =>
      Some(Conic(frame.origin, frame.x_axis, frame.y_axis, radius, radius))
    Ellipse(frame~, radii~) =>
      Some(Conic(frame.origin, frame.x_axis, frame.y_axis, radii.0, radii.1))
    Spline(knots~, points~) =>
      Some(Spline(knots, points.map(p => weighted(p, 1.0))))
    RationalSpline(knots~, homogeneous~) => Some(Spline(knots, homogeneous))
    _ => None
  }
  shape.map(shape => { shape, interval: edge.interval, })
}

///|
/// The point at `t` and how fast it moves there.
fn EdgeCurve::at(self : EdgeCurve, t : Double) -> (Vec3, Vec3)? {
  match self.shape {
    Line(a, b) => Some((a + (b - a).scale(t), b - a))
    Conic(o, x, y, rx, ry) => {
      let (s, c) = @det.sin_cos(t)
      Some(
        (
          o + x.scale(rx * c) + y.scale(ry * s),
          y.scale(ry * c) - x.scale(rx * s),
        ),
      )
    }
    Spline(knots, points) => {
      let degree = knots.length() - points.length() - 1
      let span = @nurbs.span_of(knots, degree, points.length(), t)
      guard @nurbs.basis_ders(knots, span, degree, t) is Some((n0, n1)) else {
        return None
      }
      let mut a = @geom.hpoint_zero
      let mut da = @geom.hpoint_zero
      for k in 0..<=degree {
        let c = points[span + k - degree]
        a = a + c.scale(n0[k])
        da = da + c.scale(n1[k])
      }
      if !(a.w.abs() > 1.0e-300) {
        return None
      }
      let p = a.xyz().scale(1.0 / a.w)
      Some((p, (da.xyz() - p.scale(da.w)).scale(1.0 / a.w)))
    }
  }
}

///|
fn EdgeCurve::point(self : EdgeCurve, t : Double) -> Vec3? {
  match self.at(t) {
    Some((p, _)) if p.is_finite() => Some(p)
    _ => None
  }
}

///|
/// The unit direction the curve runs at `t`.
fn EdgeCurve::tangent(self : EdgeCurve, t : Double) -> Vec3? {
  match self.at(t) {
    Some((_, d)) => d.normalized()
    None => None
  }
}

///|
/// The points at `n` even steps of the parameter between `a` and `b`.
fn EdgeCurve::points(
  self : EdgeCurve,
  a : Double,
  b : Double,
  n : Int32,
) -> Array[Vec3] {
  let out = []
  for k in 0..<=n {
    if self.point(a + (b - a) * (k.to_double() / n.to_double())) is Some(p) {
      out.push(p)
    }
  }
  out
}

///|
fn run_length(points : Array[Vec3]) -> Double {
  let mut long = 0.0
  for i in 1..<points.length() {
    long += (points[i] - points[i - 1]).len()
  }
  long
}
