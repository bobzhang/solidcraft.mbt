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
/// The most B-splines of one knot row that aren't zero at one place.
const MOST : Int32 = 26

///|
/// Room for the evaluators' sums, used within one call and never across two: a body's check asks
/// for points by the million.
let room_nu : FixedArray[Double] = FixedArray::make(MOST, 0.0)

///|
let room_du : FixedArray[Double] = FixedArray::make(MOST, 0.0)

///|
let room_nv : FixedArray[Double] = FixedArray::make(MOST, 0.0)

///|
let room_dv : FixedArray[Double] = FixedArray::make(MOST, 0.0)

///|
/// A control point's homogeneous coordinates, read one by one.
priv trait Control {
  fn cx(Self) -> Double
  fn cy(Self) -> Double
  fn cz(Self) -> Double
  fn cw(Self) -> Double
}

///|
impl Control for @geom.HPoint with fn cx(self) {
  self.x
}

///|
impl Control for @geom.HPoint with fn cy(self) {
  self.y
}

///|
impl Control for @geom.HPoint with fn cz(self) {
  self.z
}

///|
impl Control for @geom.HPoint with fn cw(self) {
  self.w
}

///|
impl Control for @values.Vec3 with fn cx(self) {
  self.x
}

///|
impl Control for @values.Vec3 with fn cy(self) {
  self.y
}

///|
impl Control for @values.Vec3 with fn cz(self) {
  self.z
}

///|
impl Control for @values.Vec3 with fn cw(self) {
  ignore(self)
  1.0
}

///|
/// The B-splines that aren't zero at `t`: the first one's index, and their values and derivatives
/// written to `values` and `slopes`, which hold `MOST` numbers each.
fn basis_into(
  knots : Array[Double],
  count : Int32,
  t : Double,
  values : FixedArray[Double],
  slopes : FixedArray[Double],
) -> Int32 raise DressError {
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
  for i in 0..<=degree {
    values[i] = 0.0
    slopes[i] = 0.0
  }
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
  s - degree
}

///|
/// `basis_into` in arrays of its own.
fn basis(
  knots : Array[Double],
  count : Int32,
  t : Double,
) -> (Int32, Array[Double], Array[Double]) raise DressError {
  let values = FixedArray::make(MOST, 0.0)
  let slopes = FixedArray::make(MOST, 0.0)
  let first = basis_into(knots, count, t, values, slopes)
  let n = knots.length() - count
  (first, Array::makei(n, i => values[i]), Array::makei(n, i => slopes[i]))
}

///|
fn[P] spline_at(
  knots : Array[Double],
  points : Array[P],
  read : (P) -> H4,
  t : Double,
) -> (H4, H4) raise DressError {
  let first = basis_into(knots, points.length(), t, room_nu, room_du)
  let mut p = h4_zero
  let mut q = h4_zero
  for i in 0..<(knots.length() - points.length()) {
    let c = read(at(points, first + i))
    p = p.plus(c, room_nu[i])
    q = q.plus(c, room_du[i])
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
      net_at(u_knots, v_knots, points, u, v)
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      net_at(u_knots, v_knots, homogeneous, u, v)
    _ => raise NotCovered("a face on a surface this check doesn't read")
  }
}

///|
fn[P : Control] net_at(
  u_knots : Array[Double],
  v_knots : Array[Double],
  net : Array[Array[P]],
  u : Double,
  v : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise DressError {
  let across = at(net, 0).length()
  let fu = basis_into(u_knots, net.length(), u, room_nu, room_du)
  let fv = basis_into(v_knots, across, v, room_nv, room_dv)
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
  for i in 0..<(u_knots.length() - net.length()) {
    let row = at(net, fu + i)
    let a = room_nu[i]
    let da = room_du[i]
    let mut qx = 0.0
    let mut qy = 0.0
    let mut qz = 0.0
    let mut qw = 0.0
    let mut rx = 0.0
    let mut ry = 0.0
    let mut rz = 0.0
    let mut rw = 0.0
    for j in 0..<(v_knots.length() - across) {
      let c = at(row, fv + j)
      let b = room_nv[j]
      let db = room_dv[j]
      qx = qx + c.cx() * b
      qy = qy + c.cy() * b
      qz = qz + c.cz() * b
      qw = qw + c.cw() * b
      rx = rx + c.cx() * db
      ry = ry + c.cy() * db
      rz = rz + c.cz() * db
      rw = rw + c.cw() * db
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
/// A net's points along lines of constant `v`: what each row comes to at that `v` is summed once.
priv struct Across {
  u_knots : Array[Double]
  v_knots : Array[Double]
  /// By row: the sums for the value and the slope, eight numbers.
  sums : FixedArray[Double]
  /// By row: the line they were summed for.
  line : FixedArray[Int32]
  mut now : Int32
  mut first : Int32
  nv : FixedArray[Double]
  dv : FixedArray[Double]
}

///|
fn[P] Across::of(
  u_knots : Array[Double],
  v_knots : Array[Double],
  net : Array[Array[P]],
) -> Across {
  {
    u_knots,
    v_knots,
    sums: FixedArray::make(8 * net.length(), 0.0),
    line: FixedArray::make(net.length(), 0),
    now: 0,
    first: 0,
    nv: FixedArray::make(MOST, 0.0),
    dv: FixedArray::make(MOST, 0.0),
  }
}

///|
/// Goes to the line at `v`.
fn[P] Across::go(
  self : Across,
  net : Array[Array[P]],
  v : Double,
) -> Unit raise DressError {
  self.first = basis_into(
    self.v_knots,
    at(net, 0).length(),
    v,
    self.nv,
    self.dv,
  )
  self.now += 1
}

///|
/// `net_at` on that line: the same sums in the same order.
fn[P : Control] Across::at_u(
  self : Across,
  net : Array[Array[P]],
  u : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise DressError {
  let fu = basis_into(self.u_knots, net.length(), u, room_nu, room_du)
  self.at_basis(net, fu, room_nu, room_du)
}

///|
/// That, the B-splines along `u` known.
fn[P : Control] Across::at_basis(
  self : Across,
  net : Array[Array[P]],
  fu : Int32,
  nu : FixedArray[Double],
  du : FixedArray[Double],
) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise DressError {
  let sums = self.sums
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
  for i in 0..<(self.u_knots.length() - net.length()) {
    let row = at(net, fu + i)
    let o = 8 * (fu + i)
    if self.line[fu + i] != self.now {
      let mut qx = 0.0
      let mut qy = 0.0
      let mut qz = 0.0
      let mut qw = 0.0
      let mut rx = 0.0
      let mut ry = 0.0
      let mut rz = 0.0
      let mut rw = 0.0
      for j in 0..<(self.v_knots.length() - at(net, 0).length()) {
        let c = at(row, self.first + j)
        let b = self.nv[j]
        let db = self.dv[j]
        qx = qx + c.cx() * b
        qy = qy + c.cy() * b
        qz = qz + c.cz() * b
        qw = qw + c.cw() * b
        rx = rx + c.cx() * db
        ry = ry + c.cy() * db
        rz = rz + c.cz() * db
        rw = rw + c.cw() * db
      }
      sums[o] = qx
      sums[o + 1] = qy
      sums[o + 2] = qz
      sums[o + 3] = qw
      sums[o + 4] = rx
      sums[o + 5] = ry
      sums[o + 6] = rz
      sums[o + 7] = rw
      self.line[fu + i] = self.now
    }
    let a = nu[i]
    let da = du[i]
    px = px + sums[o] * a
    py = py + sums[o + 1] * a
    pz = pz + sums[o + 2] * a
    pw = pw + sums[o + 3] * a
    ux = ux + sums[o] * da
    uy = uy + sums[o + 1] * da
    uz = uz + sums[o + 2] * da
    uw = uw + sums[o + 3] * da
    vx = vx + sums[o + 4] * a
    vy = vy + sums[o + 5] * a
    vz = vz + sums[o + 6] * a
    vw = vw + sums[o + 7] * a
  }
  let p : H4 = { x: px, y: py, z: pz, w: pw, }
  let pu : H4 = { x: ux, y: uy, z: uz, w: uw, }
  let pv : H4 = { x: vx, y: vy, z: vz, w: vw, }
  let (point, su) = p.project(pu)
  let (_, sv) = p.project(pv)
  (point, su, sv)
}

///|
/// `surface_at` for many places that share their `v`: `go(v)`, then the places along it.
fn along_u(
  surface : @brep.Surface,
) -> (
  (Double) -> Unit raise DressError,
  (Double) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise DressError,
) {
  match surface {
    Spline(u_knots~, v_knots~, points~) => net_along_u(u_knots, v_knots, points)
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      net_along_u(u_knots, v_knots, homogeneous)
    _ => {
      let mut line = 0.0
      (v => line = v, u => surface_at(surface, u, line))
    }
  }
}

///|
/// `surface_at` for many places that share their `u`, line after line with mostly the same `v` in
/// the same order: `go(u)`, then the places along it. What the rows come to at each of those `v`
/// is kept from line to line.
fn lines_of_v(
  surface : @brep.Surface,
) -> (
  (Double) -> Unit raise DressError,
  (Double) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise DressError,
) {
  match surface {
    Spline(u_knots~, v_knots~, points~) => net_along_v(u_knots, v_knots, points)
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      net_along_v(u_knots, v_knots, homogeneous)
    _ => {
      let mut line = 0.0
      (u => line = u, v => surface_at(surface, line, v))
    }
  }
}

///|
/// Most places of a line whose B-splines are kept.
const KEPT_PLACES : Int32 = 8192

///|
/// The lines mostly have the same `u` in the same order: from the second on the B-splines at each
/// are kept.
fn[P : Control] net_along_u(
  u_knots : Array[Double],
  v_knots : Array[Double],
  net : Array[Array[P]],
) -> (
  (Double) -> Unit raise DressError,
  (Double) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise DressError,
) {
  let c = Across::of(u_knots, v_knots, net)
  let size = u_knots.length() - net.length()
  let mut place : Int32 = 0
  let kept : Array[(Int32, FixedArray[Double], FixedArray[Double])] = []
  let at_u : Array[Double] = []
  (
    v => {
      c.go(net, v)
      place = 0
    },
    u => {
      let k = place
      place += 1
      guard c.now > 1 && k < KEPT_PLACES && k <= kept.length() && size > 0 else {
        return c.at_u(net, u)
      }
      if k == kept.length() {
        let nu = FixedArray::make(size, 0.0)
        let du = FixedArray::make(size, 0.0)
        kept.push((basis_into(u_knots, net.length(), u, nu, du), nu, du))
        at_u.push(u)
      } else if at(at_u, k) != u {
        let (_, nu, du) = at(kept, k)
        kept[k] = (basis_into(u_knots, net.length(), u, nu, du), nu, du)
        at_u[k] = u
      }
      let (fu, nu, du) = at(kept, k)
      c.at_basis(net, fu, nu, du)
    },
  )
}

///|
/// Most places of a line whose sums are kept.
const KEPT_LINES : Int32 = 96

///|
fn[P : Control] net_along_v(
  u_knots : Array[Double],
  v_knots : Array[Double],
  net : Array[Array[P]],
) -> (
  (Double) -> Unit raise DressError,
  (Double) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise DressError,
) {
  let nu = FixedArray::make(MOST, 0.0)
  let du = FixedArray::make(MOST, 0.0)
  let mut fu : Int32 = 0
  let mut line = 0.0
  let mut place : Int32 = 0
  let kept : Array[Across] = []
  let at_v : Array[Double] = []
  (
    u => {
      fu = basis_into(u_knots, net.length(), u, nu, du)
      line = u
      place = 0
    },
    v => {
      let k = place
      place += 1
      if k >= KEPT_LINES {
        return net_at(u_knots, v_knots, net, line, v)
      }
      if k == kept.length() {
        let c = Across::of(u_knots, v_knots, net)
        c.go(net, v)
        kept.push(c)
        at_v.push(v)
      } else if at(at_v, k) != v {
        at(kept, k).go(net, v)
        at_v[k] = v
      }
      at(kept, k).at_basis(net, fu, nu, du)
    },
  )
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
