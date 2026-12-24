// New in this port, not ported: points and first derivatives of the record's curves and
// surfaces, for this package's own checks and measures.

///|
/// Homogeneous coordinates `(x w, y w, z w, w)`.
priv struct H4 {
  x : Double
  y : Double
  z : Double
  w : Double
}

///|
let h4_zero : H4 = { x: 0.0, y: 0.0, z: 0.0, w: 0.0, }

///|
fn H4::plus(self : H4, o : H4, k : Double) -> H4 {
  {
    x: self.x + o.x * k,
    y: self.y + o.y * k,
    z: self.z + o.z * k,
    w: self.w + o.w * k,
  }
}

///|
/// The point, and its derivative given the homogeneous derivative.
fn H4::project(
  self : H4,
  d : H4,
) -> (@values.Vec3, @values.Vec3) raise DressError {
  guard self.w > 0.0 else { raise Broken("a spline weight of zero") }
  let p = v3(self.x / self.w, self.y / self.w, self.z / self.w)
  let q = v3(
    (d.x - d.w * p.x) / self.w,
    (d.y - d.w * p.y) / self.w,
    (d.z - d.w * p.z) / self.w,
  )
  (p, q)
}

///|
/// The B-splines that aren't zero at `t`: the first one's index, their values and derivatives.
fn basis(
  knots : Array[Double],
  count : Int32,
  t : Double,
) -> (Int32, Array[Double], Array[Double]) raise DressError {
  let degree = knots.length() - count - 1
  guard degree >= 1 && degree <= 25 && count > degree else {
    raise Broken("a spline's knots don't fit its points")
  }
  let lo = at(knots, degree)
  let hi = at(knots, count)
  let t = if t < lo { lo } else if t > hi { hi } else { t }
  // the span [knots[s], knots[s + 1]) holding t, the last one closed
  let mut a = degree
  let mut b = count - 1
  while a < b {
    let m = (a + b + 1) / 2
    if at(knots, m) <= t {
      a = m
    } else {
      b = m - 1
    }
  }
  while a > degree && at(knots, a) >= at(knots, a + 1) {
    a = a - 1
  }
  let s = a
  // in place, from one degree to the next
  let values = Array::make(degree + 1, 0.0)
  let slopes = Array::make(degree + 1, 0.0)
  values[0] = 1.0
  for p in 1..<=degree {
    let top = p == degree
    let mut left = 0.0
    let mut fall = 0.0
    for r in 0..<p {
      let k0 = at(knots, s - p + 1 + r)
      let k1 = at(knots, s + 1 + r)
      let width = k1 - k0
      if width > 0.0 {
        let v = values[r] / width
        values[r] = left + (k1 - t) * v
        left = 0.0 + (t - k0) * v
        if top {
          slopes[r] = fall - p.to_double() * v
          fall = 0.0 + p.to_double() * v
        }
      } else {
        values[r] = left
        left = 0.0
        if top {
          slopes[r] = fall
          fall = 0.0
        }
      }
    }
    values[p] = left
    if top {
      slopes[p] = fall
    }
  }
  (s - degree, values, slopes)
}

///|
fn[P] spline_at(
  knots : Array[Double],
  points : Array[P],
  read : (P) -> H4,
  t : Double,
) -> (H4, H4) raise DressError {
  let (first, n, d) = basis(knots, points.length(), t)
  let mut p = h4_zero
  let mut q = h4_zero
  for i, b in n {
    let c = read(at(points, first + i))
    p = p.plus(c, b)
    q = q.plus(c, at(d, i))
  }
  (p, q)
}

///|
fn h_of(p : @geom.HPoint) -> H4 {
  { x: p.x, y: p.y, z: p.z, w: p.w, }
}

///|
fn h_of_point(p : @values.Vec3) -> H4 {
  { x: p.x, y: p.y, z: p.z, w: 1.0, }
}

///|
/// `origin + a (cos t x + sin t y)`, with its derivative.
fn on_frame(
  frame : @brep.Frame,
  radii : (Double, Double),
  t : Double,
) -> (@values.Vec3, @values.Vec3) {
  let c = @det.cos(t)
  let s = @det.sin(t)
  (
    frame.origin +
    (frame.x_axis.scale(radii.0 * c) + frame.y_axis.scale(radii.1 * s)),
    frame.x_axis.scale(-radii.0 * s) + frame.y_axis.scale(radii.1 * c),
  )
}

///|
/// The point of `curve` at `t` and its derivative there.
fn curve_at(
  curve : @brep.Curve,
  t : Double,
) -> (@values.Vec3, @values.Vec3) raise DressError {
  match curve {
    Line(start~, end~) => {
      let d = end - start
      (start + d.scale(t), d)
    }
    Circle(frame~, radius~) => on_frame(frame, (radius, radius), t)
    Ellipse(frame~, radii~) => on_frame(frame, radii, t)
    Polyline(points~) => {
      guard points.length() >= 2 && t.is_finite() else {
        raise Broken("a polyline of one point")
      }
      let mut i = 0
      while i + 2 < points.length() && t >= (i + 1).to_double() {
        i = i + 1
      }
      let a = at(points, i)
      let d = at(points, i + 1) - a
      (a + d.scale(t - i.to_double()), d)
    }
    Spline(knots~, points~) => {
      let (p, q) = spline_at(knots, points, h_of_point, t)
      p.project(q)
    }
    RationalSpline(knots~, homogeneous~) => {
      let (p, q) = spline_at(knots, homogeneous, h_of, t)
      p.project(q)
    }
    SurfaceIntersection(leader~, ..) => curve_at(leader, t)
  }
}

///|
/// The point of a pcurve at `t` and its derivative there.
fn pcurve_at(
  curve : @brep.Curve2,
  t : Double,
) -> (@values.Vec2, @values.Vec2) raise DressError {
  let (p, q) = match curve {
    Spline(knots~, points~) =>
      spline_at(knots, points, p => { x: p.x, y: p.y, z: 0.0, w: 1.0, }, t)
    RationalSpline(knots~, homogeneous~) =>
      spline_at(knots, homogeneous, p => { x: p.x, y: p.y, z: 0.0, w: p.z, }, t)
  }
  let (p, q) = p.project(q)
  (v2(p.x, p.y), v2(q.x, q.y))
}

///|
/// The point of `surface` at `(u, v)` and its two partial derivatives.
fn surface_at(
  surface : @brep.Surface,
  u : Double,
  v : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise DressError {
  match surface {
    Plane(origin~, u_axis~, v_axis~) =>
      (origin + u_axis.scale(u) + v_axis.scale(v), u_axis, v_axis)
    PlaneThrough(origin~, u_point~, v_point~) => {
      let a = u_point - origin
      let b = v_point - origin
      (origin + a.scale(u) + b.scale(v), a, b)
    }
    Cylinder(frame~, radius~) => {
      let (p, d) = on_frame(frame, (radius, radius), u)
      let z = frame.x_axis.cross(frame.y_axis)
      (p + z.scale(v), d, z)
    }
    Cone(frame~, radius_at_origin~, half_angle~) => {
      let slope = @det.sin(half_angle) / @det.cos(half_angle)
      let r = radius_at_origin + v * slope
      let (p, d) = on_frame(frame, (r, r), u)
      let z = frame.x_axis.cross(frame.y_axis)
      let (q, _) = on_frame(
        { ..frame, origin: v3(0.0, 0.0, 0.0), },
        (1.0, 1.0),
        u,
      )
      (p + z.scale(v), d, z + q.scale(slope))
    }
    Spline(u_knots~, v_knots~, points~) =>
      net_at(u_knots, v_knots, points, h_of_point, u, v)
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      net_at(u_knots, v_knots, homogeneous, h_of, u, v)
    _ => raise NotCovered("a face on a surface this check doesn't read")
  }
}

///|
fn[P] net_at(
  u_knots : Array[Double],
  v_knots : Array[Double],
  net : Array[Array[P]],
  read : (P) -> H4,
  u : Double,
  v : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise DressError {
  let (fu, nu, du) = basis(u_knots, net.length(), u)
  let (fv, nv, dv) = basis(v_knots, at(net, 0).length(), v)
  // (in plain numbers: a body's measure asks for points by the million)
  let mut px = 0.0
  let mut py = 0.0
  let mut pz = 0.0
  let mut pw = 0.0
  let mut ux = 0.0
  let mut uy = 0.0
  let mut uz = 0.0
  let mut uw = 0.0
  let mut vx = 0.0
  let mut vy = 0.0
  let mut vz = 0.0
  let mut vw = 0.0
  for i, a in nu {
    let row = at(net, fu + i)
    let da = at(du, i)
    let mut qx = 0.0
    let mut qy = 0.0
    let mut qz = 0.0
    let mut qw = 0.0
    let mut rx = 0.0
    let mut ry = 0.0
    let mut rz = 0.0
    let mut rw = 0.0
    for j, b in nv {
      let c = read(at(row, fv + j))
      let db = at(dv, j)
      qx = qx + c.x * b
      qy = qy + c.y * b
      qz = qz + c.z * b
      qw = qw + c.w * b
      rx = rx + c.x * db
      ry = ry + c.y * db
      rz = rz + c.z * db
      rw = rw + c.w * db
    }
    px = px + qx * a
    py = py + qy * a
    pz = pz + qz * a
    pw = pw + qw * a
    ux = ux + qx * da
    uy = uy + qy * da
    uz = uz + qz * da
    uw = uw + qw * da
    vx = vx + rx * a
    vy = vy + ry * a
    vz = vz + rz * a
    vw = vw + rw * a
  }
  let p : H4 = { x: px, y: py, z: pz, w: pw, }
  let pu : H4 = { x: ux, y: uy, z: uz, w: uw, }
  let pv : H4 = { x: vx, y: vy, z: vz, w: vw, }
  let (point, su) = p.project(pu)
  let (_, sv) = p.project(pv)
  (point, su, sv)
}

///|
/// The distinct knots of a surface along each parameter, for integrals taken span by span.
fn surface_breaks(surface : @brep.Surface) -> (Array[Double], Array[Double]) {
  match surface {
    Spline(u_knots~, v_knots~, ..) | RationalSpline(u_knots~, v_knots~, ..) =>
      (distinct(u_knots), distinct(v_knots))
    _ => ([], [])
  }
}

///|
fn distinct(knots : Array[Double]) -> Array[Double] {
  let out : Array[Double] = []
  for k in knots {
    if out.last() != Some(k) {
      out.push(k)
    }
  }
  out
}

///|
fn pcurve_breaks(curve : @brep.Curve2) -> Array[Double] {
  match curve {
    Spline(knots~, ..) | RationalSpline(knots~, ..) => distinct(knots)
  }
}
