// New in this port: the cylinder, cone, sphere or ring torus that a face's NURBS form is, so
// that a file has the surface and not its net. The original proves the same with its kernel's
// `analytic_label` and `wound_label` (solidcore-kernel/src/surface/face_surface.rs).

///|
/// A line of a net as what it is.
priv enum Iso {
  Straight(Vec3, Vec3)
  /// Centre, the axis it turns about counter-clockwise, radius, where it starts, and how far
  /// it turns.
  Round(Vec3, Vec3, Double, Vec3, Double)
}

///|
/// Parameters between the distinct knots of a domain: `per` to each span, both ends in.
fn samples_of(
  knots : Array[Double],
  range : (Double, Double),
  per : Int32,
) -> Array[Double] {
  let (lo, hi) = range
  let breaks = [lo]
  for k in knots {
    if k > breaks[breaks.length() - 1] && k < hi {
      breaks.push(k)
    }
  }
  breaks.push(hi)
  let out = [lo]
  for i in 1..<breaks.length() {
    for k in 1..<(per + 1) {
      out.push(
        breaks[i - 1] +
        (breaks[i] - breaks[i - 1]) * k.to_double() / per.to_double(),
      )
    }
  }
  out
}

///|
/// What the points of a line of the net lie on, `per` of them to a knot span.
fn iso_of(points : Array[Vec3], per : Int32, tol : Double) -> Iso? {
  let n = points.length()
  let (a, z) = (points[0], points[n - 1])
  if unit_or(z - a) is Some(d) &&
    points.iter().all(p => (p - a - d.scale((p - a).dot(d))).len() <= tol) {
    return Some(Straight(a, z))
  }
  // The circle through the ends and the middle of the first span.
  let (b, c) = (points[per / 2], points[per])
  let (e, f) = (b - a, c - a)
  let normal = e.cross(f)
  let d = 2.0 * normal.dot(normal)
  guard d > 0.0 && unit_or(normal) is Some(axis) else { return None }
  let center = a +
    (normal.cross(e).scale(f.dot(f)) + f.cross(normal).scale(e.dot(e))).scale(
      1.0 / d,
    )
  let radius = a.dist(center)
  guard radius.is_finite() else { return None }
  let mut turn = 0.0
  for i, p in points {
    let r = p - center
    if r.dot(axis).abs() > tol || (r.len() - radius).abs() > tol {
      return None
    }
    if i > 0 {
      let before = points[i - 1] - center
      let step = @det.atan2(axis.dot(before.cross(r)), before.dot(r))
      if step <= 0.0 {
        return None
      }
      turn += step
    }
  }
  Some(Round(center, axis, radius, a, turn))
}

///|
/// How far a point is from a surface, for the four kinds recognised.
fn off_surface(s : @brep.Surface, p : Vec3) -> Double {
  let split = (f : @brep.Frame) => {
    let z = f.x_axis.cross(f.y_axis)
    let d = p - f.origin
    let h = d.dot(z)
    ((d - z.scale(h)).len(), h)
  }
  match s {
    Cylinder(frame~, radius~) => (split(frame).0 - radius).abs()
    Cone(frame~, radius_at_origin~, half_angle~) => {
      let (r, h) = split(frame)
      let (s, c) = @det.sin_cos(half_angle)
      ((r - radius_at_origin) * c - h * s).abs()
    }
    Sphere(frame~, radius~) => (p.dist(frame.origin) - radius).abs()
    Torus(frame~, major_radius~, minor_radius~, ..) => {
      let (r, h) = split(frame)
      (@det.hypot(r - major_radius, h) - minor_radius).abs()
    }
    _ => inf
  }
}

///|
/// The cylinder, cone, sphere or ring torus the net is within rounding, over its whole
/// domain. A cylinder or cone may wind round its axis more than a turn (a thread's crest).
fn Net::recognised(self : Net, tolerance : Double) -> @brep.Surface? {
  let mut lo = @values.vec3(inf, inf, inf)
  let mut hi = -lo
  let mut reach = 0.0
  for row in self.rows {
    for h in row {
      guard h.w > 0.0 else { return None }
      let p = h.xyz().scale(1.0 / h.w)
      lo = @values.vec3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
      hi = @values.vec3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
      reach = fmax(reach, p.len())
    }
  }
  let tol = 1.0e-10 * lo.dist(hi) + 1.0e-13 * reach
  let (u, v) = self.domain()
  // (a quartic in a curve of degree p is one of degree 4p, known by 4p + 1 of its values)
  let per = (4 * self.degree.0, 4 * self.degree.1)
  let us = samples_of(self.u_knots, u, per.0)
  let vs = samples_of(self.v_knots, v, per.1)
  // (not in the middle, which may be a pole's or a knot's)
  let at = (r : (Double, Double)) => r.0 + 0.4375 * (r.1 - r.0)
  let line = (ts : Array[Double], f : (Double) -> Vec3?) => {
    let out = []
    for t in ts {
      guard f(t) is Some(p) else { return None }
      out.push(p)
    }
    Some(out)
  }
  guard line(us, t => self.point(t, at(v))) is Some(along_u) &&
    iso_of(along_u, per.0, tol) is Some(iso_u) &&
    line(vs, t => self.point(at(u), t)) is Some(along_v) &&
    iso_of(along_v, per.1, tol) is Some(iso_v) else {
    return None
  }
  for pair in [(iso_u, iso_v), (iso_v, iso_u)] {
    guard pair.0 is Round(center, axis, radius, start, turn) else { continue }
    guard unit_or(start - center) is Some(x) else { continue }
    let frame = (origin : Vec3) => {
      ({ origin, x_axis: x, y_axis: axis.cross(x), } : @brep.Frame)
    }
    let found : @brep.Surface = match pair.1 {
      Straight(a, z) => {
        let flat = (p : Vec3) => {
          let d = p - center
          let h = d.dot(axis)
          ((d - axis.scale(h)).len(), h)
        }
        let ((r0, h0), (r1, h1)) = (flat(a), flat(z))
        if (r0 - r1).abs() <= tol {
          Cylinder(frame=frame(center), radius~)
        } else {
          let half_angle = @det.atan((r1 - r0) / (h1 - h0))
          if !(half_angle.abs() < FRAC_PI_2 - 1.0e-9) {
            continue
          }
          Cone(frame=frame(center), radius_at_origin=radius, half_angle~)
        }
      }
      Round(tube, _, minor_radius, _, round) => {
        if turn > TAU + 1.0e-6 || round > TAU + 1.0e-6 {
          continue
        }
        let d = tube - center
        let h = d.dot(axis)
        let major_radius = (d - axis.scale(h)).len()
        let middle = center + axis.scale(h)
        if major_radius <= tol {
          Sphere(frame=frame(middle), radius=minor_radius)
        } else if major_radius - minor_radius > tolerance {
          Torus(
            frame=frame(middle),
            major_radius~,
            minor_radius~,
            tube_start=0.0,
          )
        } else {
          // A horn or spindle: STEP's torus has a singular circle there.
          continue
        }
      }
    }
    let mut on = true
    for s in us {
      for t in vs {
        if !(self.point(s, t) is Some(p) && off_surface(found, p) <= tol) {
          on = false
          break
        }
      }
      if !on {
        break
      }
    }
    if on {
      return Some(found)
    }
  }
  None
}
