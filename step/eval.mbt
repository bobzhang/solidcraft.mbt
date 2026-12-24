// New in this port: points and derivatives of the record's curves and surfaces in their own
// parameters, on @nurbs's basis functions.

///|
/// The point of a rational function and its derivative.
fn rational(a : HPoint, da : HPoint) -> (Vec3, Vec3)? {
  if !(a.w.abs() > 1.0e-300) {
    return None
  }
  let p = a.xyz().scale(1.0 / a.w)
  let d = (da.xyz() - p.scale(da.w)).scale(1.0 / a.w)
  if p.is_finite() && d.is_finite() {
    Some((p, d))
  } else {
    None
  }
}

///|
/// The point and derivative at `t` of a spline of homogeneous points.
fn spline_derivs(
  knots : Array[Double],
  ctrl : Array[HPoint],
  t : Double,
) -> (Vec3, Vec3)? {
  let n = ctrl.length()
  let p = knots.length() - n - 1
  guard p >= 1 && p <= @nurbs.MAX_SPLINE_DEGREE && n > p && t.is_finite() else {
    return None
  }
  let span = @nurbs.span_of(knots, p, n, t)
  guard @nurbs.basis_ders(knots, span, p, t) is Some((values, slopes)) else {
    return None
  }
  let mut a = @geom.hpoint_zero
  let mut da = @geom.hpoint_zero
  for k in 0..<(p + 1) {
    let c = ctrl[span + k - p]
    a = a + c.scale(values[k])
    da = da + c.scale(slopes[k])
  }
  rational(a, da)
}

///|
fn spline_point(
  knots : Array[Double],
  ctrl : Array[HPoint],
  t : Double,
) -> Vec3? {
  match spline_derivs(knots, ctrl, t) {
    Some((p, _)) => Some(p)
    None => None
  }
}

///|
/// A curve ready to be asked for many points.
priv enum CurveEval {
  Line(Vec3, Vec3)
  /// Centre and the two radii as vectors.
  Conic(Vec3, Vec3, Vec3)
  Poly(Array[Vec3])
  Spline(Array[Double], Array[HPoint])
}

///|
fn CurveEval::of(c : @brep.Curve) -> CurveEval {
  match c {
    Line(start~, end~) => Line(start, end - start)
    Circle(frame~, radius~) =>
      Conic(
        frame.origin,
        frame.x_axis.scale(radius),
        frame.y_axis.scale(radius),
      )
    Ellipse(frame~, radii~) =>
      Conic(
        frame.origin,
        frame.x_axis.scale(radii.0),
        frame.y_axis.scale(radii.1),
      )
    Polyline(points~) => Poly(points)
    Spline(knots~, points~) => Spline(knots, points.map(p => hpoint(p, 1.0)))
    RationalSpline(knots~, homogeneous~) => Spline(knots, homogeneous)
    SurfaceIntersection(leader~, ..) =>
      // (a leader is a polyline or a spline)
      match leader {
        SurfaceIntersection(..) => Poly([])
        _ => CurveEval::of(leader)
      }
  }
}

///|
fn CurveEval::derivs(self : CurveEval, t : Double) -> (Vec3, Vec3)? {
  match self {
    Line(o, d) => Some((o + d.scale(t), d))
    Conic(o, x, y) => {
      let (s, c) = @det.sin_cos(t)
      Some((o + x.scale(c) + y.scale(s), y.scale(c) - x.scale(s)))
    }
    Poly(p) => {
      let n = p.length()
      if n < 2 || !t.is_finite() {
        return None
      }
      let i = fmax(0.0, fmin(t.floor(), (n - 2).to_double())).to_int()
      let d = p[i + 1] - p[i]
      Some((p[i] + d.scale(t - i.to_double()), d))
    }
    Spline(k, c) => spline_derivs(k, c, t)
  }
}

///|
fn CurveEval::point(self : CurveEval, t : Double) -> Vec3? {
  match self.derivs(t) {
    Some((p, _)) => Some(p)
    None => None
  }
}

///|
/// A tensor spline ready to be asked for many points.
priv struct Net {
  u_knots : Array[Double]
  v_knots : Array[Double]
  rows : Array[Array[HPoint]]
  degree : (Int32, Int32)
}

///|
/// The net of a spline surface, `None` for another surface or a net that doesn't fit its
/// knots.
fn Net::of(s : @brep.Surface) -> Net? {
  match s {
    Spline(u_knots~, v_knots~, points~) =>
      Net::new(u_knots, v_knots, points.map(r => r.map(p => hpoint(p, 1.0))))
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      Net::new(u_knots, v_knots, homogeneous)
    _ => None
  }
}

///|
fn Net::new(
  u_knots : Array[Double],
  v_knots : Array[Double],
  rows : Array[Array[HPoint]],
) -> Net? {
  let nu = rows.length()
  guard nu > 0 else { return None }
  let nv = rows[0].length()
  guard rows.iter().all(r => r.length() == nv) else { return None }
  let (p, q) = (u_knots.length() - nu - 1, v_knots.length() - nv - 1)
  guard p >= 1 &&
    q >= 1 &&
    p < nu &&
    q < nv &&
    p <= @nurbs.MAX_SPLINE_DEGREE &&
    q <= @nurbs.MAX_SPLINE_DEGREE else {
    return None
  }
  Some({ u_knots, v_knots, rows, degree: (p, q), })
}

///|
fn Net::domain(self : Net) -> ((Double, Double), (Double, Double)) {
  let (p, q) = self.degree
  (
    (self.u_knots[p], self.u_knots[self.rows.length()]),
    (self.v_knots[q], self.v_knots[self.rows[0].length()]),
  )
}

///|
/// The point at (u, v) and the two first partial derivatives.
fn Net::derivs(self : Net, u : Double, v : Double) -> (Vec3, Vec3, Vec3)? {
  if !(u.is_finite() && v.is_finite()) {
    return None
  }
  let (p, q) = self.degree
  let (nu, nv) = (self.rows.length(), self.rows[0].length())
  let su = @nurbs.span_of(self.u_knots, p, nu, u)
  let sv = @nurbs.span_of(self.v_knots, q, nv, v)
  guard @nurbs.basis_ders(self.u_knots, su, p, u) is Some((bu, dbu)) &&
    @nurbs.basis_ders(self.v_knots, sv, q, v) is Some((bv, dbv)) else {
    return None
  }
  let mut s = @geom.hpoint_zero
  let mut s_u = @geom.hpoint_zero
  let mut s_v = @geom.hpoint_zero
  for i in 0..<(p + 1) {
    let row = self.rows[su + i - p]
    let mut a = @geom.hpoint_zero
    let mut da = @geom.hpoint_zero
    for j in 0..<(q + 1) {
      let c = row[sv + j - q]
      a = a + c.scale(bv[j])
      da = da + c.scale(dbv[j])
    }
    s = s + a.scale(bu[i])
    s_u = s_u + a.scale(dbu[i])
    s_v = s_v + da.scale(bu[i])
  }
  guard rational(s, s_u) is Some((point, du)) &&
    rational(s, s_v) is Some((_, dv)) else {
    return None
  }
  Some((point, du, dv))
}

///|
fn Net::point(self : Net, u : Double, v : Double) -> Vec3? {
  match self.derivs(u, v) {
    Some((p, _, _)) => Some(p)
    None => None
  }
}

///|
/// A pcurve's knots and homogeneous points, flat at z = 0.
fn pcurve_points(c : @brep.Curve2) -> (Array[Double], Array[HPoint]) {
  match c {
    Spline(knots~, points~) =>
      (knots, points.map(p => { x: p.x, y: p.y, z: 0.0, w: 1.0, }))
    RationalSpline(knots~, homogeneous~) =>
      (knots, homogeneous.map(p => { x: p.x, y: p.y, z: 0.0, w: p.z, }))
  }
}
