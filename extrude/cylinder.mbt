// Ported from solidcore-kernel/src/surface/cone/p1.rs,
// surface/surf_of_revolution/{p1,p3}.rs, geom/geom_utility/p1.rs
// (`transform_point_to_start_plane`), nurbs/b_spline_surface/p2.rs (the revolved surface),
// nurbs/srf_nurb.rs (first derivatives) and intersect/surface_drop_lib/{p1,p3}.rs
// (`drop_iso_curve`): the round walls.

///|
/// A cylinder over an arc from 0 to `sweep` degrees. Its u runs along the arc by length,
/// its v up the axis from 0 to the height.
priv struct Cylinder {
  at : Place
  radius : Double
  sweep : Double
  u_knots : Array[Double]
  v : Span
  /// The control points along u of the arcs at the bottom and at the top.
  low : Array[HPoint]
  high : Array[HPoint]
  /// The bottom arc, which u is turned to angles by, and its knots' angles.
  arc : Round
  angles : Array[Double]
  /// The line up from the arc's start.
  line : LineCurve
  /// Seen from inside: u and v exchanged in the record.
  swapped : Bool
}

///|
fn Cylinder::new(
  at : Place,
  radius : Double,
  sweep : Double,
  height : Double,
) -> Cylinder {
  let at = Place::new(at.origin, at.x, at.y)
  let axis = unit_or_z(at.x.cross(at.y))
  let v : Span = { lo: 0.0, hi: height, }
  let line = LineCurve::new(along(at.origin, radius, at.x), axis, 1.0, v)
  let z = unit_or_z(at.z())
  let ring = (p : Vec3, measure : Bool) => {
    let t = (p - at.origin).dot(z)
    let center = along(at.origin, t, z)
    let out = p - center
    let r = @geom.vector_length(out)
    let x = out.over(r)
    let y = z.cross(x)
    let y = if measure { y } else { unit_or_z(y) }
    let place = Place::new(center, x, y)
    circle_nurb(center, place.x, place.y, r, 0.0, sweep, 1.0e-6)
  }
  let u_knots = ring(line.start, true).length_knots()
  let row = p => ring(p, false).points.map(q => weighted(divided(q, true), q.w))
  let (low, high) = (row(line.start), row(line.end))
  let arc : Round = {
    at,
    radius,
    sweep,
    nurb: { degree: 2, knots: u_knots, points: low, rational: true, },
  }
  let made : Cylinder = {
    at,
    radius,
    sweep,
    u_knots,
    v,
    low,
    high,
    arc,
    angles: [],
    line,
    swapped: false,
  }
  let arc = made.ring_at(low)
  let arc = { ..arc, sweep, }
  let last = u_knots.length() - 1
  let angles = [0.0]
  for i = 3; i < last - 2; i = i + 2 {
    angles.push(
      arc.angle_of(
        arc.nurb.eval(u_knots.get(i).unwrap_or(@double.not_a_number)),
      ),
    )
  }
  angles.push(sweep)
  { ..made, arc, angles, }
}

///|
fn Cylinder::u(self : Cylinder) -> Span {
  { lo: at(self.u_knots, 0), hi: at(self.u_knots, self.u_knots.length() - 1), }
}

///|
fn Cylinder::closed(self : Cylinder) -> Bool {
  self.arc.same_angle(self.sweep, 360.0)
}

///|
/// The circle measured on the surface's own points along u (`cone_iso_curve`).
fn Cylinder::ring_at(self : Cylinder, points : Array[HPoint]) -> Round {
  let nurb : Nurb = { degree: 2, knots: self.u_knots, points, rational: true, }
  let span = nurb.span()
  let (first, last) = (nurb.eval(span.lo), nurb.eval(span.hi))
  let mid = nurb.eval(span.mid())
  let { origin, x, y, } = self.at
  let z = self.at.z()
  let up = (p : Vec3) => (p - origin).dot(z)
  let offset = (up(mid) + up(first) + up(last)) / 3.0
  let center = along(origin, offset, z)
  let r = (p : Vec3) => @geom.vector_length(p - center)
  let radius = (r(first) + r(mid) + r(last)) / 3.0
  { at: Place::new(center, x, y), radius, sweep: self.sweep, nurb, }
}

///|
/// The line up the surface at its first or last u (`cone_iso_curve`).
fn Cylinder::side(self : Cylinder, last : Bool) -> LineCurve {
  let i = if last { self.low.length() - 1 } else { 0 }
  let nurb : Nurb = {
    degree: 1,
    knots: [self.v.lo, self.v.lo, self.v.hi, self.v.hi],
    points: [self.low[i], self.high[i]],
    rational: true,
  }
  let (a, b) = (nurb.first(), nurb.last())
  let z = self.at.z()
  let v = b - a
  let length = @geom.vector_length(v)
  let scale = length / v.dot(z)
  let v = v.over(length)
  let (lo, hi) = ((a - self.at.origin).dot(z), (b - self.at.origin).dot(z))
  let start = a - v.scale(scale * lo)
  {
    ..LineCurve::new(start, v, scale, { lo, hi, }),
    knots: self.v,
    start: a,
    end: b,
  }
}

///|
/// The distance from the axis of a point, its turned place on the plane of the arc's start
/// and its angles, two near the seam of a whole turn (`transform_point_to_start_plane`).
fn Cylinder::to_start(
  self : Cylinder,
  p : Vec3,
  tol : Double,
) -> (Vec3, Array[Double]) {
  let { origin, x, .. } = self.at
  let z = self.at.z()
  let v = p - origin
  let foot = along(origin, v.dot(z) / @geom.vector_length_squared(z), z)
  let away = distance(foot, p)
  if away < EFF_ZERO * (1.0 + max_dimension(p)) {
    return (p, [0.0, self.sweep])
  }
  let turn = ccw_angle(z, x, v)
  let turn = if turn < EFF_ZERO {
    if turn > -EFF_ZERO {
      0.0
    } else {
      turn + 2.0 * PI
    }
  } else {
    turn
  }
  let angle = turn * (180.0 / PI)
  let angle = if angle > self.sweep + EFF_ZERO_DEG &&
    (angle - 360.0).abs() <= EFF_ZERO_DEG {
    angle - 360.0
  } else {
    angle
  }
  let near = tol / away * (180.0 / PI)
  let angles = if (self.sweep - 360.0).abs() <= 361.0e-10 &&
    (angle.abs() < near || (angle - self.sweep).abs() < near) {
    if angle.abs() < (self.sweep - angle).abs() {
      [angle, self.sweep]
    } else {
      [0.0, angle]
    }
  } else {
    [angle]
  }
  let flat = v - z.scale(v.dot(z))
  let point = origin + z.scale(z.dot(v)) + x.scale(@geom.vector_length(flat))
  (point, angles)
}

///|
/// The angle from `a` to `b` about `axis`, seen across it (`ccw_angle_between`).
fn ccw_angle(axis : Vec3, a : Vec3, b : Vec3) -> Double {
  let across = (v : Vec3) => axis.cross(v).cross(axis)
  let (p, q) = (across(a), across(b))
  let (pp, qq) = (p.dot(p), q.dot(q))
  if pp < 1.0e-22 || qq < 1.0e-22 {
    return 0.0
  }
  let dot = p.dot(q)
  let squared = dot * dot / pp / qq
  let cosine = (if dot < 0.0 { -1.0 } else { 1.0 }) * fmax(squared, 0.0).sqrt()
  let angle = if squared < 0.81 {
    @det.acos(fmax(-1.0, fmin(1.0, cosine)))
  } else {
    let c = p.cross(q)
    let s = fmax(c.dot(c) / pp / qq, 0.0).sqrt()
    let s = @det.asin(fmin(1.0, s))
    if cosine < 0.0 {
      PI - s
    } else {
      s
    }
  }
  if p.cross(q).dot(axis) < 0.0 {
    -angle
  } else {
    angle
  }
}

///|
/// The u of an angle (`convert_to_nurbs_parameter`): the knot beside it, or the parameter
/// on the arc between two knots.
fn Cylinder::u_at(self : Cylinder, angle : Double) -> Double {
  let n = self.angles.length()
  let angle = ({ lo: 0.0, hi: self.sweep, } : Span).clamp(angle)
  let knot = i => at(self.u_knots, 2 * i + 2)
  for i in 0..<n {
    let here = at(self.angles, i)
    if (angle - here).abs() <= EFF_ZERO_DEG {
      return if i + 1 == n { self.u().hi } else { knot(i) }
    }
    if i > 0 && angle <= here {
      let w = k => {
        match self.low.get(k) {
          Some(q) => q.w
          None => 1.0
        }
      }
      return arc_parameter(
        knot(i - 1),
        knot(i),
        at(self.angles, i - 1),
        here,
        angle,
        (w(2 * i - 2) / w(2 * i)).sqrt(),
      )
    }
  }
  self.u().hi
}

///|
/// The parameter in `u0..u1` of the angle `a` in `a0..a1` on one rational quadratic arc
/// (`angle_param_to_nurb_param`).
fn arc_parameter(
  u0 : Double,
  u1 : Double,
  a0 : Double,
  a1 : Double,
  a : Double,
  lambda : Double,
) -> Double {
  let theta = (a1 - a0) / 2.0 * PI / 180.0
  let turn = (a - a0) * PI / 180.0
  if theta.abs() < PI / 2.0 && (theta.abs() < 0.1 || turn.abs() < 1.0e-2) {
    let half = 0.5 * PI / 180.0
    let num = lambda * @det.sin((a - a0) * half)
    let t = num / (@det.sin((a1 - a) * half) + num)
    return (u1 - u0) * t + u0
  }
  let (ca, ct) = (@det.cos(turn), @det.cos(theta))
  let qa = 2.0 * ca * (1.0 - ct) - 1.0 + 2.0 * ct - @det.cos(2.0 * theta)
  let qb = 2.0 * ca * (-1.0 + ct) + 2.0 - 2.0 * ct
  let qc = ca - 1.0
  let d = fmax(qb * qb - 4.0 * qa * qc, 0.0).sqrt()
  let t = (-qb + d) / (2.0 * qa)
  let t = if t >= 0.0 && t <= 1.0 { t } else { (-qb - d) / (2.0 * qa) }
  let t = lambda * t / (1.0 - t + lambda * t)
  (u1 - u0) * t + u0
}

///|
/// The surface's point at (u, v), by its angle and height (`evaluate_point`).
fn Cylinder::eval(self : Cylinder, u : Double, v : Double) -> Vec3 {
  let ends = self.u()
  let angle = if (u - ends.lo).abs() <= EFF_ZERO {
    0.0
  } else if (u - ends.hi).abs() <= EFF_ZERO {
    self.sweep
  } else {
    self.arc.angle_of(self.arc.nurb.eval(u))
  }
  let angle = ({ lo: 0.0, hi: self.sweep, } : Span).clamp(angle)
  let v = self.v.clamp(self.line.step(v))
  let a = angle * PI / 180.0
  let (c, s) = (@det.cos(a), @det.sin(a))
  let { origin: o, x, y, } = self.at
  let r = self.radius
  let z = self.at.z()
  o + (x.scale(c) + y.scale(s)).scale(r) + z.scale(v)
}

///|
/// The nearest points of the surface to `p`: u, v and the distance, nearest first
/// (`drop_point_fast`).
fn Cylinder::feet(
  self : Cylinder,
  p : Vec3,
  tol : Double,
) -> Array[(Double, Double, Double)] {
  let (turned, angles) = self.to_start(p, tol)
  let l = self.line
  let t = (turned - l.point).dot(l.vector) /
    @geom.vector_length_squared(l.vector) /
    l.scale
  let v = self.v.clamp(
    l.knots.lo + (t - l.domain.lo) / l.domain.length() * l.knots.length(),
  )
  let out = []
  for a in angles {
    let u = self.u_at(a)
    let d = distance(p, self.eval(u, v))
    match out {
      [(_, _, first), ..] if d < first => out.insert(0, (u, v, d))
      _ => out.push((u, v, d))
    }
  }
  out
}

///|
/// The derivatives of the NURBS surface along u and v (`first_derivs_span`).
fn Cylinder::partials(self : Cylinder, u : Double, v : Double) -> (Vec3, Vec3) {
  let (span, us) = basis_derivs(self.u_knots, 2, u, 1, true)
  let v_knots = [self.v.lo, self.v.lo, self.v.hi, self.v.hi]
  let (_, vs) = basis_derivs(v_knots, 1, v, 1, true)
  let row = i => [self.low[span - 2 + i], self.high[span - 2 + i]]
  let weigh = (k : Int32, l : Int32) => {
    let mut x = 0.0
    for i in 0..<3 {
      let mut t = 0.0
      let r = row(i)
      for j in 0..<2 {
        t += r[j].w * vs[l][j]
      }
      x += t * us[k][i]
    }
    x
  }
  let inv = 1.0 / weigh(0, 0)
  let (c0, c1) = (weigh(0, 1), weigh(1, 0))
  let mut du : Vec3 = { x: 0.0, y: 0.0, z: 0.0, }
  let mut dv : Vec3 = { x: 0.0, y: 0.0, z: 0.0, }
  for i in 0..<3 {
    let r = row(i)
    for j in 0..<2 {
      let w = r[j].w
      let q = euclid(r[j], true)
      let r00 = w * us[0][i] * vs[0][j] * inv
      let r01 = (w * us[0][i] * vs[1][j] - c0 * r00) * inv
      let r10 = (w * us[1][i] * vs[0][j] - c1 * r00) * inv
      du = along(du, r10, q)
      dv = along(dv, r01, q)
    }
  }
  (du, dv)
}

///|
/// The (u, v) line of an edge that runs along or across the axis.
fn Cylinder::drop_curve(self : Cylinder, c : EdgeCurve) -> Nurb? {
  let (point, _) = c.start_speed()
  guard self.feet(point, 1.0e-7) is [(u, v, _), ..] else { return None }
  iso_trim(
    c,
    (u, v),
    (u, v) => self.partials(u, v),
    self.u(),
    self.v,
    self.closed(),
  )
}

///|
/// The (u, v) line of an edge along one of a wall's directions, by the (u, v) of its first
/// point and the speeds there (`drop_iso_curve`); none for another edge.
fn iso_trim(
  c : EdgeCurve,
  from : (Double, Double),
  partials : (Double, Double) -> (Vec3, Vec3),
  ends : Span,
  heights : Span,
  closed : Bool,
) -> Nurb? {
  let span = c.span()
  let (_, tangent) = c.start_speed()
  let (u, v) = from
  let speed = @geom.vector_length(tangent)
  // within a degree
  let along_one = (d : Vec3) => {
    let cos = d.dot(tangent) / (@geom.vector_length(d) * speed)
    if cos > 0.99984769515639127 {
      1.0
    } else if cos < -0.99984769515639127 {
      -1.0
    } else {
      0.0
    }
  }
  let (du, dv) = partials(u, v)
  let across = along_one(du)
  if across != 0.0 {
    // on the seam of a closed wall the edge starts at the end it runs away from
    let u = if closed &&
      ((u - ends.lo).abs() <= 1.0e-5 || (u - ends.hi).abs() <= 1.0e-5) {
      if across > 0.0 {
        ends.lo
      } else {
        ends.hi
      }
    } else {
      u
    }
    let (du, _) = partials(u, v)
    let scale = @geom.vector_length(du) / speed
    let end = ends.clamp(u + across * span.length() / scale)
    return uv_line({ x: u, y: v, }, { x: end, y: v, }, span)
  }
  let up = along_one(dv)
  if up == 0.0 {
    return None
  }
  let scale = @geom.vector_length(dv) / speed
  let end = heights.clamp(v + up * span.length() / scale)
  uv_line({ x: u, y: v, }, { x: u, y: end, }, span)
}
