// The curves the edges of a body run on: solidcore-kernel/src/curve/curve.

///|
/// A curve an edge runs on.
priv enum EdgeCurve {
  Straight(LineCurve)
  Round(Ring)
  Free(Nurb)
}

///|
/// The curve's natural parameter interval, that of its NURBS form.
fn EdgeCurve::span(self : EdgeCurve) -> Span {
  match self {
    Straight(l) => l.knots
    Round(r) => r.nurb.span()
    Free(c) => c.span()
  }
}

///|
fn EdgeCurve::eval(self : EdgeCurve, t : Double) -> Vec3 {
  match self {
    Straight(l) => l.eval(t)
    Round(r) => r.nurb.evaluate(t)
    Free(c) => c.evaluate(t)
  }
}

///|
/// The curve's points at the ends of its interval.
fn EdgeCurve::ends(self : EdgeCurve) -> (Vec3, Vec3) {
  match self {
    Straight(l) => (l.eval(l.knots.lo), l.eval(l.knots.hi))
    Round(r) => (r.nurb.first(), r.nurb.last())
    Free(c) => (c.first(), c.last())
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
    Round(r) => Bounds::of(r.nurb.polygon())
    Free(c) => Bounds::of(c.polygon())
  }
}

///|
fn EdgeCurve::moved(self : EdgeCurve, t : Vec3) -> EdgeCurve {
  match self {
    Straight(l) => Straight(l.moved(t))
    Round(r) => Round({ ..r, frame: r.frame.moved(t), nurb: r.nurb.moved(t), })
    Free(c) => Free(c.moved(t))
  }
}

///|
/// How many knots the NURBS form has, repeats counted (`number_natural_knots`).
fn EdgeCurve::knot_count(self : EdgeCurve) -> Int32 {
  match self {
    Straight(_) => 4
    Round(r) => r.nurb.knots.length()
    Free(c) => c.knots.length()
  }
}

///|
/// The curve carried by a motion (`Curve::transform`).
fn EdgeCurve::carried(self : EdgeCurve, by : Placement) -> EdgeCurve {
  match self {
    Straight(l) => Straight(l.carried(by))
    Round(r) => {
      let { origin, x, y, } = r.frame
      Round({
        ..r,
        frame: Placement::new(origin, x, y).carried(by),
        nurb: r.nurb.carried(by),
      })
    }
    Free(c) => Free(c.carried(by))
  }
}
