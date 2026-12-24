// Ported from solidcore-kernel/src/geom/axis2_placement.rs, curve/arc.rs,
// curve/ellipse/{p1,p2}.rs and nurbs/crv_common.rs: circles and arcs.

///|
/// A place and two axes across it.
priv struct Place {
  origin : Vec3
  x : Vec3
  y : Vec3
}

///|
fn Place::new(origin : Vec3, x : Vec3, y : Vec3) -> Place {
  let (x, y) = canonical_axes(x, y)
  { origin, x, y, }
}

///|
fn Place::z(self : Place) -> Vec3 {
  unit_or_z(self.x.cross(self.y))
}

///|
/// The place carried by the motion `m` (`transform_axis2_placement`).
fn Place::moved(self : Place, m : Place) -> Place {
  let (ix, iy, iz) = (m.x, m.y, m.z())
  let turn = (v : Vec3) => {
    (
      {
        x: v.x * ix.x + v.y * iy.x + v.z * iz.x,
        y: v.x * ix.y + v.y * iy.y + v.z * iz.y,
        z: v.x * ix.z + v.y * iy.z + v.z * iz.z,
      } : Vec3)
  }
  { origin: turn(self.origin) + m.origin, x: turn(self.x), y: turn(self.y), }
}

///|
/// Turned by `angle` about `axis` through its own origin (`rotate_about_axis_at_point`).
fn Place::turned(self : Place, angle : Double, axis : Vec3) -> Place {
  let center = self.origin
  let a = @geom.vector_unit(axis).unwrap_or(axis_x)
  let (s, c) = (@det.sin(angle), @det.cos(angle))
  let t = 1.0 - c
  let x = unit_or_z({
    x: t * a.x * a.x + c,
    y: t * a.x * a.y + s * a.z,
    z: t * a.x * a.z - s * a.y,
  })
  let y = unit_or_z({
    x: t * a.y * a.x - s * a.z,
    y: t * a.y * a.y + c,
    z: t * a.y * a.z + s * a.x,
  })
  let y = unit_or_z(x.cross(y).cross(x))
  let turn = Place::new({ x: 0.0, y: 0.0, z: 0.0, }, x, y)
  let out = { ..self, origin: self.origin + -center, }.moved(turn)
  { ..out, origin: out.origin + center, }
}

///|
/// Where two lines given by a point and a direction come closest; none for parallel ones.
fn lines_meet(p1 : Vec3, v1 : Vec3, p2 : Vec3, v2 : Vec3) -> Vec3? {
  let (v1, v2) = (unit_by_product(v1), unit_by_product(v2))
  let p21 = p2 - p1
  let a00 = v1.dot(v1)
  let a01 = v1.dot(v2)
  let a11 = v2.dot(v2)
  let b0 = v1.dot(p21)
  let b1 = v2.dot(p21)
  let den = a00 * a11 - a01 * a01
  if !(den.abs() >= 1.0e-12) {
    return None
  }
  let alpha = (b0 * a11 - b1 * a01) / den
  let beta = (b0 * a01 - b1 * a00) / den
  Some(combine(0.5, along(p1, alpha, v1), 0.5, along(p2, beta, v2)))
}

///|
/// The quadratic NURBS form of the arc from `start` to `end` degrees (`quadratic_arc_tol`);
/// `closing` degrees short of a turn still closes it.
fn circle_nurb(
  c : Vec3,
  x : Vec3,
  y : Vec3,
  r : Double,
  start : Double,
  end : Double,
  closing : Double,
) -> Nurb {
  let mut ae = end
  if ae < start + 1.0e-6 {
    ae += 360.0
  }
  if ae - start > 360.0 - 1.0e-6 {
    ae -= 360.0
  }
  if ae - start < 1.0e-6 {
    ae = start + 360.0
  }
  let theta = ae - start
  let arcs = if theta < 91.0 {
    1
  } else if theta < 181.0 {
    2
  } else if theta < 271.0 {
    3
  } else {
    4
  }
  let dtheta = theta / arcs.to_double()
  let (x, y) = (unit_by_product(x), unit_by_product(y))
  let w = @det.cos(PI * dtheta / 360.0)
  let place = (angle : Double) => {
    let (cos, sin) = (@det.cos(angle), @det.sin(angle))
    let (a, b) = (r * cos, r * sin)
    let p : Vec3 = {
      x: c.x + a * x.x + b * y.x,
      y: c.y + a * x.y + b * y.y,
      z: c.z + a * x.z + b * y.z,
    }
    (p, combine(-sin, x, cos, y))
  }
  let mut angle = PI * start / 180.0
  let mut from = place(angle)
  let points = [weighted(from.0, 1.0)]
  let step = PI * dtheta / 180.0
  for _ in 0..<arcs {
    angle += step
    let to = place(angle)
    let mid = lines_meet(from.0, from.1, to.0, to.1).unwrap_or(
      combine(0.5, from.0, 0.5, to.0),
    )
    points.push(weighted(mid, w))
    points.push(weighted(to.0, 1.0))
    from = to
  }
  if theta > 360.0 - closing {
    points[points.length() - 1] = points[0]
  }
  let inner = match arcs {
    2 => [0.5]
    3 => [1.0 / 3.0, 2.0 / 3.0]
    4 => [0.25, 0.5, 0.75]
    _ => []
  }
  let knots = [0.0, 0.0, 0.0]
  for t in inner {
    knots.push(t)
    knots.push(t)
  }
  knots.append([1.0, 1.0, 1.0])
  { degree: 2, knots, points, rational: true, }
}

///|
/// A circle's NURBS form made as an ellipse's of two equal radii
/// (`elliptical_arc_ang_type_tol`).
fn round_nurb(at : Place, r : Double, end : Double, closing : Double) -> Nurb {
  let (x, y) = (unit_by_product(at.x), unit_by_product(at.y))
  let ends = [0.0, end].map(ang => {
    let angle = PI * ang / 180.0
    let (a, b) = (r * @det.cos(angle), r * @det.sin(angle))
    let ap = 180.0 * @det.atan2(b / r, a / r) / PI
    let ap = if ap.abs() <= 1.0e-12 { 0.0 } else { ap }
    if ap < 0.0 {
      ap + 360.0
    } else {
      ap
    }
  })
  let out = circle_nurb(at.origin, x, y, r, ends[0], ends[1], closing)
  // a circle's points stay where they are, weighted once more
  { ..out, points: out.points.map(q => weighted(euclid(q, true), q.w)), }
}

///|
/// A circle or an arc of one: its angle runs from 0 to `sweep` degrees from x to y.
priv struct Round {
  at : Place
  radius : Double
  sweep : Double
  nurb : Nurb
}

///|
/// An arc of at most a turn (`Ellipse::arc` on a frame turned to its start).
fn Round::arc(
  center : Vec3,
  axis : Vec3,
  reference : Vec3,
  radius : Double,
  start : Double,
  end : Double,
) -> Round? {
  let (_, x, y) = @geom.unit_ortho_vectors(axis, Some(reference)) catch {
    _ => return None
  }
  let sweep = end - start
  let turn = 2.0 * PI
  if !(radius > MIN_ARC && sweep > MIN_ARC && sweep <= turn * (1.0 + 1.0e-12)) {
    return None
  }
  let (cos, sin) = (@det.cos(start), @det.sin(start))
  let place = Place::new(
    center,
    x.scale(cos) + y.scale(sin),
    y.scale(cos) - x.scale(sin),
  )
  let angular = BODY_TOL / radius
  let full = turn - sweep <= angular
  let degrees = if full { 360.0 } else { fmin(sweep * 180.0 / PI, 360.0) }
  let closing = if !full && degrees > 360.0 - 0.01 {
    angular * 180.0 / PI
  } else {
    0.01
  }
  let nurb = round_nurb(place, radius, degrees, closing)
  let made : Round = { at: place, radius, sweep: degrees, nurb, }
  // the angle the form's end is at, where that is another number
  let end = made.angle_of(nurb.last())
  let end = if (end + 360.0 - degrees).abs() <= 3.0e-3 {
    end + 360.0
  } else {
    end
  }
  if closing == 0.01 && (end - degrees).abs() > EFF_ZERO {
    Some({ ..made, sweep: end, })
  } else {
    Some(made)
  }
}

///|
/// The smallest radius and turn of an arc.
const MIN_ARC : Double = 1.0e-12

///|
/// The point at an angle (`eval_step`).
fn Round::step(self : Round, degrees : Double) -> Vec3 {
  let a = degrees * PI / 180.0
  let (c, s) = (self.radius * @det.cos(a), self.radius * @det.sin(a))
  let { origin: o, x, y, } = self.at
  {
    x: o.x + c * x.x + s * y.x,
    y: o.y + c * x.y + s * y.y,
    z: o.z + c * x.z + s * y.z,
  }
}

///|
/// The angle in degrees of a point (`step_inversion`); the end of a whole turn is its start.
fn Round::angle_of(self : Round, p : Vec3) -> Double {
  let v = p - self.at.origin
  let a = @det.atan2(v.dot(self.at.y), v.dot(self.at.x))
  let a = if a < 0.0 { a + 2.0 * PI } else { a }
  let d = a * (180.0 / PI)
  let d = if d > self.sweep + EFF_ZERO_DEG && (d - 360.0).abs() <= EFF_ZERO_DEG {
    d - 360.0
  } else {
    d
  }
  if (self.sweep - d).abs() <= EFF_ZERO_DEG &&
    distance(self.step(self.sweep), p) <= 1.0e-7 &&
    self.same_angle(self.sweep, 360.0) {
    0.0
  } else {
    d
  }
}

///|
/// Two angles whose points are one to the scaled zero (`same_point_angles`).
fn Round::same_angle(self : Round, a : Double, b : Double) -> Bool {
  let scale = max_dimension(self.at.origin) + self.radius
  let apart = (a - b).abs()
  apart <= EFF_ZERO_DEG &&
  self.radius * (apart * PI / 180.0) <= EFF_ZERO * (1.0 + scale)
}

///|
fn Round::moved(self : Round, t : Vec3) -> Round {
  {
    ..self,
    at: self.at.moved({ origin: t, x: axis_x, y: axis_y, }),
    nurb: self.nurb.moved(t),
  }
}

///|
/// The arc a rational curve is, if it is one, by eight points (`is_arc_base`).
fn Nurb::round(self : Nurb) -> Round? {
  let tol = 1.0e-9 *
    (1.0 + fmax(max_dimension(self.first()), max_dimension(self.last())))
  let span = self.span()
  let point = f => self.eval(span.at(f))
  let (p1, p2, p3) = (point(0.0), point(0.45), point(0.9))
  let (v1, v2) = (p2 - p1, p3 - p1)
  let reach = distance(p1, p2) + distance(p2, p3)
  if v1.dot(v1) < 1.0e-24 {
    return None
  }
  let (x, y, z) = @geom.unit_ortho_vectors(v1, Some(v2)) catch {
    _ => return None
  }
  // the centre of the circle through the three, in their plane from the first
  let (bx, by) = (v1.dot(x), v1.dot(y))
  let (cx, cy) = (v2.dot(x), v2.dot(y))
  let den = 2.0 * (bx * cy - by * cx)
  if !(den.abs() > 1.0e-24) {
    return None
  }
  let (bb, cc) = (bx * bx + by * by, cx * cx + cy * cy)
  let (ux, uy) = ((cy * bb - by * cc) / den, (bx * cc - cx * bb) / den)
  let center = p1 + x.scale(ux) + y.scale(uy)
  let radius = distance(center, p1)
  if !(radius <= reach / 1.0e-6) {
    return None
  }
  let mut sum = radius
  for i in 1..<8 {
    let p = if i == 7 { self.last() } else { point(i.to_double() / 7.0) }
    let r = distance(p, center)
    if !((r - radius).abs() <= tol && (p - center).dot(z).abs() <= tol) {
      return None
    }
    sum += r
  }
  let (x, y, z) = @geom.unit_ortho_vectors(p1 - center, Some(p2 - center)) catch {
    _ => return None
  }
  let angle = ccw_angle(z, x, self.last() - center) * 180.0 / PI
  let sweep = if angle.abs() < 1.0e-6 {
    360.0
  } else if angle < 0.0 {
    angle + 360.0
  } else {
    angle
  }
  Some({ at: Place::new(center, x, y), radius: sum / 8.0, sweep, nurb: self, })
}
