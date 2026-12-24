// Points and derivatives of the record's curves and surfaces in their own parameters: what
// solidcore-kernel/src/eval/{curve,surface}.rs (`CurveEval`, `SurfaceEval`) give, on this
// module's spline basis (`nurbs`).

///|
/// The point of a rational function, and its derivative, from its homogeneous value and
/// derivative.
fn rational(a : HPoint, da : HPoint) -> (Vec3, Vec3)? {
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
/// Whether `knots` and `count` control points make a spline this evaluates.
fn spline_degree(knots : Array[Double], count : Int32) -> Int32? {
  let p = knots.length() - count - 1
  if p >= 1 && p <= @nurbs.MAX_SPLINE_DEGREE && count > p {
    Some(p)
  } else {
    None
  }
}

///|
/// The point and derivative at `t` of the spline of `knots` and `ctrl`, read by `read`.
fn[P] spline_derivs(
  knots : Array[Double],
  ctrl : Array[P],
  read : (P) -> HPoint,
  t : Double,
) -> (Vec3, Vec3)? {
  guard spline_degree(knots, ctrl.length()) is Some(p) else { return None }
  let span = @nurbs.span_of(knots, p, ctrl.length(), t)
  guard @nurbs.basis_ders(knots, span, p, t) is Some((values, slopes)) else {
    return None
  }
  let mut a = @geom.hpoint_zero
  let mut da = @geom.hpoint_zero
  for k in 0..<(p + 1) {
    // (a span is `p` or more and below the count)
    let c = read(ctrl[span + k - p])
    a = a + c.scale(values[k])
    da = da + c.scale(slopes[k])
  }
  rational(a, da)
}

///|
fn unweighted(p : Vec3) -> HPoint {
  { x: p.x, y: p.y, z: p.z, w: 1.0, }
}

///|
/// The point of `curve` at `t` and its derivative there. A traced intersection of two surfaces
/// is read on its leader, which runs within the edge's tolerance of it.
fn curve_derivs(curve : @brep.Curve, t : Double) -> (Vec3, Vec3)? {
  if !t.is_finite() {
    return None
  }
  let conic = (frame : @brep.Frame, rx : Double, ry : Double) => {
    let (s, c) = @det.sin_cos(t)
    let (x, y) = (frame.x_axis, frame.y_axis)
    Some(
      (
        frame.origin + x.scale(rx * c) + y.scale(ry * s),
        y.scale(ry * c) - x.scale(rx * s),
      ),
    )
  }
  match curve {
    Line(start~, end~) => {
      let d = end - start
      Some((start + d.scale(t), d))
    }
    Circle(frame~, radius~) => conic(frame, radius, radius)
    Ellipse(frame~, radii~) => conic(frame, radii.0, radii.1)
    Polyline(points~) => {
      let n = points.length()
      if n < 2 {
        return None
      }
      if t <= 0.0 {
        return Some((points[0], points[1] - points[0]))
      }
      if t + 1.0 >= n.to_double() {
        return Some((points[n - 1], points[n - 1] - points[n - 2]))
      }
      let i = t.to_int()
      let d = points[i + 1] - points[i]
      Some((points[i] + d.scale(t - i.to_double()), d))
    }
    Spline(knots~, points~) => spline_derivs(knots, points, unweighted, t)
    RationalSpline(knots~, homogeneous~) =>
      spline_derivs(knots, homogeneous, p => p, t)
    SurfaceIntersection(leader~, ..) =>
      // (a leader is a polyline or a spline, never another intersection)
      match leader {
        SurfaceIntersection(..) => None
        _ => curve_derivs(leader, t)
      }
  }
}

///|
fn curve_point(curve : @brep.Curve, t : Double) -> Vec3? {
  match curve_derivs(curve, t) {
    Some((p, _)) => Some(p)
    None => None
  }
}

///|
/// Points along `edge`: its ends and three inside, evenly in its parameter (heal.rs's
/// `edge_points`).
fn edge_points(edge : @brep.Edge) -> Array[Vec3] {
  let curve = edge.parameters()
  let out = []
  for k in 0..<5 {
    if curve_point(curve, quarter(edge, k)) is Some(p) {
      out.push(p)
    }
  }
  out
}

///|
/// The edge's parameter `k` quarters along it.
fn quarter(edge : @brep.Edge, k : Int32) -> Double {
  let (t0, t1) = edge.interval
  t0 + (t1 - t0) * k.to_double() / 4.0
}

///|
/// The middle one of `edge_points`.
fn edge_middle(edge : @brep.Edge) -> Vec3 {
  match curve_point(edge.parameters(), quarter(edge, 2)) {
    Some(p) => p
    None => edge_points(edge).get(2).unwrap_or(@values.vec3_zero)
  }
}

///|
/// The point and first derivatives of a net of control points `read` gives weights.
fn[P] net_derivs(
  u_knots : Array[Double],
  v_knots : Array[Double],
  net : Array[Array[P]],
  read : (P) -> HPoint,
  u : Double,
  v : Double,
) -> (Vec3, Vec3, Vec3)? {
  guard net.get(0) is Some(first) &&
    spline_degree(u_knots, net.length()) is Some(p) &&
    spline_degree(v_knots, first.length()) is Some(q) else {
    return None
  }
  let su = @nurbs.span_of(u_knots, p, net.length(), u)
  let sv = @nurbs.span_of(v_knots, q, first.length(), v)
  guard @nurbs.basis_ders(u_knots, su, p, u) is Some((bu, dbu)) &&
    @nurbs.basis_ders(v_knots, sv, q, v) is Some((bv, dbv)) else {
    return None
  }
  let mut s = @geom.hpoint_zero
  let mut s_u = @geom.hpoint_zero
  let mut s_v = @geom.hpoint_zero
  for i in 0..<(p + 1) {
    let row = net[su + i - p]
    if row.length() != first.length() {
      return None
    }
    let mut a = @geom.hpoint_zero
    let mut da = @geom.hpoint_zero
    for j in 0..<(q + 1) {
      let c = read(row[sv + j - q])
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
/// The point of `surface` at (u, v) and its two partial derivatives. `None` for a surface with
/// no parameters of its own (a ball patch, a blend, a sweep: their faces hold a form).
fn surface_derivs(
  surface : @brep.Surface,
  u : Double,
  v : Double,
) -> (Vec3, Vec3, Vec3)? {
  if !(u.is_finite() && v.is_finite()) {
    return None
  }
  // The unit direction out from the axis at angle u, its derivative, and the axis.
  let turned = (f : @brep.Frame) => {
    let (s, c) = @det.sin_cos(u)
    (
      f.x_axis.scale(c) + f.y_axis.scale(s),
      f.y_axis.scale(c) - f.x_axis.scale(s),
      f.x_axis.cross(f.y_axis),
    )
  }
  match surface {
    Plane(origin~, u_axis~, v_axis~) =>
      Some((origin + u_axis.scale(u) + v_axis.scale(v), u_axis, v_axis))
    PlaneThrough(origin~, u_point~, v_point~) => {
      let (du, dv) = (u_point - origin, v_point - origin)
      Some((origin + du.scale(u) + dv.scale(v), du, dv))
    }
    Cylinder(frame~, radius~) => {
      let (r, dr, z) = turned(frame)
      Some((frame.origin + z.scale(v) + r.scale(radius), dr.scale(radius), z))
    }
    Cone(frame~, radius_at_origin~, half_angle~) => {
      let (r, dr, z) = turned(frame)
      let slope = @det.tan(half_angle)
      let radius = radius_at_origin + v * slope
      Some(
        (
          frame.origin + z.scale(v) + r.scale(radius),
          dr.scale(radius),
          z + r.scale(slope),
        ),
      )
    }
    Sphere(frame~, radius~) => {
      let (r, dr, z) = turned(frame)
      let (s, c) = @det.sin_cos(v)
      Some(
        (
          frame.origin + (r.scale(c) + z.scale(s)).scale(radius),
          dr.scale(c * radius),
          (z.scale(c) - r.scale(s)).scale(radius),
        ),
      )
    }
    Torus(frame~, major_radius~, minor_radius~, tube_start~) => {
      let (r, dr, z) = turned(frame)
      let (s, c) = @det.sin_cos(v + tube_start)
      let ring = major_radius + minor_radius * c
      Some(
        (
          frame.origin + r.scale(ring) + z.scale(minor_radius * s),
          dr.scale(ring),
          (z.scale(c) - r.scale(s)).scale(minor_radius),
        ),
      )
    }
    Spline(u_knots~, v_knots~, points~) =>
      net_derivs(u_knots, v_knots, points, unweighted, u, v)
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      net_derivs(u_knots, v_knots, homogeneous, p => p, u, v)
    PlacedRevolution(profile~, origin~, axis~, forward~, ..) => {
      // Before its placement, which is rigid: only lengths and senses are read of this.
      guard profile is (Line(..) | Spline(..) | RationalSpline(..)) &&
        axis.normalized() is Some(k) else {
        return None
      }
      let (angle, along) = if forward { (v, u) } else { (u, v) }
      guard curve_derivs(profile, along) is Some((p, d)) else { return None }
      let (s, c) = @det.sin_cos(angle)
      let turn = (x : Vec3) => {
        x.scale(c) + k.cross(x).scale(s) + k.scale(k.dot(x) * (1.0 - c))
      }
      let arm = turn(p - origin)
      let (point, round, across) = (origin + arm, k.cross(arm), turn(d))
      Some(
        if forward {
          (point, across, round)
        } else {
          (point, round, across)
        },
      )
    }
    BallPatch(..) | Blend(..) | Sweep(..) => None
  }
}
