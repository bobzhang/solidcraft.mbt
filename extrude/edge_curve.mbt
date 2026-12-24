// Ported from solidcore-kernel/src/curve/curve/p2.rs and nurbs/b_spline_curve/p2.rs
// (`calculate_bounding_box`): the curves under the edges, by kind.

///|
/// A curve an edge runs on.
priv enum EdgeCurve {
  Straight(LineCurve)
  Circular(Round)
  Free(Nurb)
}

///|
/// The curve's natural parameter interval, that of its NURBS form.
fn EdgeCurve::span(self : EdgeCurve) -> Span {
  match self {
    Straight(l) => l.knots
    Circular(c) => c.nurb.span()
    Free(c) => c.span()
  }
}

///|
fn EdgeCurve::eval(self : EdgeCurve, t : Double) -> Vec3 {
  match self {
    Straight(l) => l.eval(t)
    Circular(c) => c.nurb.eval(t)
    Free(c) => c.eval(t)
  }
}

///|
/// The two end points of the NURBS form.
fn EdgeCurve::ends(self : EdgeCurve) -> (Vec3, Vec3) {
  match self {
    Straight(l) => (l.start, l.end)
    Circular({ nurb, .. }) | Free(nurb) => (nurb.first(), nurb.last())
  }
}

///|
fn EdgeCurve::bounds(self : EdgeCurve) -> Bounds {
  match self {
    Straight(l) => {
      let start = l.eval(l.knots.lo)
      let out = Bounds::of([start])
      out.add(l.eval(l.knots.hi))
      out
    }
    Circular({ nurb, .. }) | Free(nurb) => nurb.bounds()
  }
}

///|
fn EdgeCurve::moved(self : EdgeCurve, t : Vec3) -> EdgeCurve {
  match self {
    Straight(l) => Straight(l.moved(t))
    Circular(c) => Circular(c.moved(t))
    Free(c) => Free(c.moved(t))
  }
}

///|
/// How many knots the NURBS form has.
fn EdgeCurve::knot_count(self : EdgeCurve) -> Int32 {
  match self {
    Straight(_) => 4
    Circular({ nurb, .. }) | Free(nurb) => nurb.knots.length()
  }
}

///|
/// The curve's first point and its derivative there.
fn EdgeCurve::start_speed(self : EdgeCurve) -> (Vec3, Vec3) {
  match self {
    Straight(l) =>
      (
        step_point(l.point, l.vector, l.scale, l.step(l.knots.lo)),
        l.vector.scale(l.scale).scale(l.domain.length() / l.knots.length()),
      )
    Circular({ nurb, .. }) | Free(nurb) => {
      let d = nurb.derivs(nurb.span().lo, 1)
      (d[0], d[1])
    }
  }
}

///|
/// The box of the control points, those of its two halves for a single quadratic or
/// cubic piece.
fn Nurb::bounds(self : Nurb) -> Bounds {
  let half = (a : HPoint, b : HPoint) => {
    (
      {
        x: (a.x + b.x) / 2.0,
        y: (a.y + b.y) / 2.0,
        z: (a.z + b.z) / 2.0,
        w: (a.w + b.w) / 2.0,
      } : HPoint)
  }
  let points = match self.points {
    [a, b, c] if self.degree == 2 => [a, half(a, b), half(b, c), c]
    [a, b, c, d] if self.degree == 3 => {
      let (p, m, q) = (half(a, b), half(b, c), half(c, d))
      [a, p, half(p, m), half(m, q), q, d]
    }
    points => points
  }
  Bounds::of(points.map(q => divided(q, self.rational)))
}
