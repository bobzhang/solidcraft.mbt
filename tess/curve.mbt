// `solidcore-kernel/src/eval/curve.rs` (`CurveEval`) and `solidcore-nurbs/src/plan.rs`
// (`EvalCurve`): a point and derivative on an edge's curve and on a pcurve.
//
// Reference: Piegl & Tiller, *The NURBS Book* (2nd ed.), A2.3 and §4.3.

///|
/// A rational B-spline: homogeneous control points `(x·w, y·w, z·w, w)`.
priv struct EvalSpline {
  degree : Int32
  knots : Array[Double]
  ctrl : Array[@geom.HPoint]
}

///|
/// A curve in the form it is evaluated in.
priv enum CurveEval {
  Line(@values.Vec3, @values.Vec3)
  /// The centre, the two axes and the radius along each.
  Conic(@values.Vec3, @values.Vec3, @values.Vec3, Double, Double)
  Spline(EvalSpline)
}

///|
/// The spline of `knots` and `ctrl`, checked: `None` where they don't fit
/// together, aren't finite, or the knots go back.
fn EvalSpline::checked(
  knots : Array[Double],
  ctrl : Array[@geom.HPoint],
) -> EvalSpline? {
  let n = ctrl.length()
  let degree = knots.length() - n - 1
  if degree < 1 || degree > @nurbs.MAX_SPLINE_DEGREE || n <= degree {
    return None
  }
  for i, k in knots {
    if !k.is_finite() || (i > 0 && !(knots[i - 1] <= k)) {
      return None
    }
  }
  if !(knots[degree] < knots[n]) {
    return None
  }
  for c in ctrl {
    if !(c.x.is_finite() &&
      c.y.is_finite() &&
      c.z.is_finite() &&
      c.w.is_finite()) {
      return None
    }
  }
  Some({ degree, knots, ctrl, })
}

///|
/// Where the spline starts and ends.
fn EvalSpline::interval(self : EvalSpline) -> (Double, Double) {
  (self.knots[self.degree], self.knots[self.ctrl.length()])
}

///|
/// The point and derivative of a rational function from its homogeneous value
/// and derivative.
fn rational(
  a : @geom.HPoint,
  da : @geom.HPoint,
) -> (@values.Vec3, @values.Vec3)? {
  let w = a.w
  if !(w.abs() > 1.0e-300) {
    return None
  }
  let p = @values.vec3(a.x / w, a.y / w, a.z / w)
  let d = (da.xyz() - p.scale(da.w)).scale(1.0 / w)
  if p.is_finite() && d.is_finite() {
    Some((p, d))
  } else {
    None
  }
}

///|
/// Point and first derivative at `t`. Outside its domain the spline continues as
/// the polynomial of its end span. `None` where its weight vanishes.
fn EvalSpline::derivs(
  self : EvalSpline,
  t : Double,
) -> (@values.Vec3, @values.Vec3)? {
  if !t.is_finite() {
    return None
  }
  let p = self.degree
  let span = @nurbs.span_of(self.knots, p, self.ctrl.length(), t)
  guard @nurbs.basis_ders(self.knots, span, p, t) is Some((n0, n1)) else {
    return None
  }
  let mut a = @geom.hpoint_zero
  let mut da = @geom.hpoint_zero
  for k in 0..<(p + 1) {
    // (a span is `p` or more and below the count)
    let c = self.ctrl[span + k - p]
    a = a + c.scale(n0[k])
    da = da + c.scale(n1[k])
  }
  rational(a, da)
}

///|
/// The evaluator of `c`; the word for what it is where there is none.
fn CurveEval::of(c : @brep.Curve) -> Result[CurveEval, String] {
  match c {
    Line(start~, end~) => Ok(Line(start, end))
    Circle(frame~, radius~) =>
      Ok(Conic(frame.origin, frame.x_axis, frame.y_axis, radius, radius))
    Ellipse(frame~, radii~) =>
      Ok(Conic(frame.origin, frame.x_axis, frame.y_axis, radii.0, radii.1))
    Spline(knots~, points~) =>
      match EvalSpline::checked(knots, points.map(p => hpoint(p, 1.0))) {
        Some(s) => Ok(Spline(s))
        None => Err("a malformed spline")
      }
    RationalSpline(knots~, homogeneous~) =>
      match EvalSpline::checked(knots, homogeneous) {
        Some(s) => Ok(Spline(s))
        None => Err("a malformed rational spline")
      }
    Polyline(..) => Err("a polyline curve")
    SurfaceIntersection(..) => Err("a traced surface intersection")
  }
}

///|
/// `p` with weight `w`, homogeneous.
fn hpoint(p : @values.Vec3, w : Double) -> @geom.HPoint {
  { x: p.x * w, y: p.y * w, z: p.z * w, w, }
}

///|
/// Point and first derivative at `t`.
fn CurveEval::derivs(
  self : CurveEval,
  t : Double,
) -> (@values.Vec3, @values.Vec3)? {
  if !t.is_finite() {
    return None
  }
  match self {
    Line(start, end) => Some((start + (end - start).scale(t), end - start))
    Conic(o, x, y, rx, ry) => {
      let (s, c) = @det.sin_cos(t)
      Some(
        (
          o + x.scale(rx * c) + y.scale(ry * s),
          y.scale(ry * c) - x.scale(rx * s),
        ),
      )
    }
    Spline(s) => s.derivs(t)
  }
}

///|
/// The point at `t`, where the curve evaluates to a finite one.
fn CurveEval::point(self : CurveEval, t : Double) -> @values.Vec3? {
  match self.derivs(t) {
    Some((p, _)) if p.is_finite() => Some(p)
    _ => None
  }
}

///|
/// A pcurve in the form it is evaluated in: a spline with u and v as x and y.
fn pcurve_of(c : @brep.Curve2) -> EvalSpline? {
  match c {
    Spline(knots~, points~) =>
      EvalSpline::checked(
        knots,
        points.map(p => { x: p.x, y: p.y, z: 0.0, w: 1.0, }),
      )
    RationalSpline(knots~, homogeneous~) =>
      EvalSpline::checked(
        knots,
        homogeneous.map(p => { x: p.x, y: p.y, z: 0.0, w: p.z, }),
      )
  }
}
