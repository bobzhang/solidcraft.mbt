// New in this port, not ported: the surfaces a face edit moves, as signed distances with unit
// gradients (positive away from the axis or centre, along a plane's normal).

///|
priv enum Sup {
  /// A point and the unit normal.
  Plane(@values.Vec3, @values.Vec3)
  /// A point of the axis, its direction and the radius.
  Cyl(@values.Vec3, @values.Vec3, Double)
  /// The apex, the axis' direction the way it widens, and the radius gained per unit height.
  Cone(@values.Vec3, @values.Vec3, Double)
  Ball(@values.Vec3, Double)
  /// Centre, axis, and the major and minor radii.
  Ring(@values.Vec3, @values.Vec3, Double, Double)
  Other(String)
}

///|
fn Sup::name(self : Sup) -> String {
  match self {
    Plane(_, _) => "a plane"
    Cyl(_, _, _) => "a cylinder"
    Cone(_, _, _) => "a cone"
    Ball(_, _) => "a sphere"
    Ring(_, _, _, _) => "a torus"
    Other(s) => s
  }
}

///|
fn kind_of(s : @brep.Surface) -> String {
  match s {
    Plane(..) | PlaneThrough(..) => "a plane"
    Cylinder(..) => "a cylinder"
    Cone(..) => "a cone"
    Sphere(..) => "a sphere"
    Torus(..) => "a torus"
    BallPatch(..) => "a ball patch"
    Spline(..) | RationalSpline(..) => "a spline surface"
    PlacedRevolution(..) => "a surface of revolution"
    Blend(..) => "a blend"
    Sweep(..) => "a swept surface"
  }
}

///|
/// The support a record's surface lies on.
fn Sup::of(s : @brep.Surface) -> Sup raise FacesError {
  match s {
    Plane(origin~, u_axis~, v_axis~) =>
      Plane(origin, unit_of(u_axis.cross(v_axis)))
    PlaneThrough(origin~, u_point~, v_point~) =>
      Plane(origin, unit_of((u_point - origin).cross(v_point - origin)))
    Cylinder(frame~, radius~) =>
      Cyl(frame.origin, unit_of(frame.x_axis.cross(frame.y_axis)), radius)
    Cone(frame~, radius_at_origin~, half_angle~) => {
      let z = unit_of(frame.x_axis.cross(frame.y_axis))
      let k = @det.sin(half_angle) / @det.cos(half_angle)
      if k.abs() < 1.0e-12 {
        return Cyl(frame.origin, z, radius_at_origin)
      }
      let apex = frame.origin - z.scale(radius_at_origin / k)
      if k > 0.0 {
        Cone(apex, z, k)
      } else {
        Cone(apex, -z, -k)
      }
    }
    Sphere(frame~, radius~) => Ball(frame.origin, radius)
    BallPatch(center~, radius~) => Ball(center, radius)
    Torus(frame~, major_radius~, minor_radius~, ..) =>
      Ring(
        frame.origin,
        unit_of(frame.x_axis.cross(frame.y_axis)),
        major_radius,
        minor_radius,
      )
    _ => Other(kind_of(s))
  }
}

///|
/// The axis' point and direction of a surface that turns about one.
fn Sup::axis(self : Sup) -> (@values.Vec3, @values.Vec3)? {
  match self {
    Cyl(o, z, _) | Cone(o, z, _) | Ring(o, z, _, _) => Some((o, z))
    _ => None
  }
}

///|
/// The signed distance (a cone's from the nappe it is, first order near it).
fn Sup::dist(self : Sup, p : @values.Vec3) -> Double {
  match self {
    Plane(o, n) => (p - o).dot(n)
    Cyl(o, z, r) => across(p - o, z).len() - r
    Cone(o, z, k) => {
      let v = p - o
      (across(v, z).len() - k * v.dot(z)) / (1.0 + k * k).sqrt()
    }
    Ball(o, r) => (p - o).len() - r
    Ring(o, z, major, minor) => {
      let v = p - o
      let a = across(v, z).len() - major
      let h = v.dot(z)
      (a * a + h * h).sqrt() - minor
    }
    Other(_) => 1.0e30
  }
}

///|
/// The unit gradient of `dist`; on an axis or at a centre any unit vector.
fn Sup::grad(self : Sup, p : @values.Vec3) -> @values.Vec3 {
  let out = (v : @values.Vec3, z : @values.Vec3) => {
    let l = v.len()
    if l > 1.0e-12 {
      v.scale(1.0 / l)
    } else {
      square_to(z)
    }
  }
  match self {
    Plane(_, n) => n
    Cyl(o, z, _) => out(across(p - o, z), z)
    Cone(o, z, k) =>
      (out(across(p - o, z), z) - z.scale(k)).scale(1.0 / (1.0 + k * k).sqrt())
    Ball(o, _) => out(p - o, v3(0.0, 0.0, 1.0))
    Ring(o, z, major, _) => {
      let v = p - o
      let u = out(across(v, z), z)
      out(v - u.scale(major), z)
    }
    Other(_) => v3(0.0, 0.0, 1.0)
  }
}

///|
/// The surface moved by `d` along its gradient; `None` where it closes to nothing.
fn Sup::offset(self : Sup, d : Double) -> Sup? {
  match self {
    Plane(o, n) => Some(Plane(o + n.scale(d), n))
    Cyl(o, z, r) => if r + d > 1.0e-9 { Some(Cyl(o, z, r + d)) } else { None }
    Cone(o, z, k) => Some(Cone(o - z.scale(d * (1.0 + k * k).sqrt() / k), z, k))
    Ball(o, r) => if r + d > 1.0e-9 { Some(Ball(o, r + d)) } else { None }
    Ring(o, z, major, r) =>
      if r + d > 1.0e-9 {
        Some(Ring(o, z, major, r + d))
      } else {
        None
      }
    Other(_) => None
  }
}

///|
/// A turn about the unit axis through `pivot`, then a shift.
priv struct Motion {
  pivot : @values.Vec3
  axis : @values.Vec3
  angle : Double
  shift : @values.Vec3
}

///|
fn Motion::turn(self : Motion, v : @values.Vec3) -> @values.Vec3 {
  if self.angle == 0.0 {
    return v
  }
  let (s, c) = @det.sin_cos(self.angle)
  v.scale(c) +
  self.axis.cross(v).scale(s) +
  self.axis.scale(self.axis.dot(v) * (1.0 - c))
}

///|
fn Motion::point(self : Motion, p : @values.Vec3) -> @values.Vec3 {
  self.pivot + self.turn(p - self.pivot) + self.shift
}

///|
fn Sup::moved(self : Sup, m : Motion) -> Sup {
  match self {
    Plane(o, n) => Plane(m.point(o), m.turn(n))
    Cyl(o, z, r) => Cyl(m.point(o), m.turn(z), r)
    Cone(o, z, k) => Cone(m.point(o), m.turn(z), k)
    Ball(o, r) => Ball(m.point(o), r)
    Ring(o, z, a, b) => Ring(m.point(o), m.turn(z), a, b)
    Other(s) => Other(s)
  }
}

///|
/// Whether the two are one surface within `eps` over a region of size `size` about `at`.
fn Sup::same(
  self : Sup,
  other : Sup,
  at : @values.Vec3,
  size : Double,
  eps : Double,
) -> Bool {
  let lined = (
    o : @values.Vec3,
    z : @values.Vec3,
    p : @values.Vec3,
    y : @values.Vec3,
  ) => z.cross(y).len() * size <= eps && across(p - o, z).len() <= eps
  match (self, other) {
    (Plane(_, n), Plane(_, m)) =>
      n.cross(m).len() * size <= eps &&
      (self.dist(at) -
      (if n.dot(m) > 0.0 { other.dist(at) } else { -other.dist(at) })).abs() <=
      eps
    (Cyl(_, z, r), Cyl(_, y, s)) => {
      // the axes near the region, not at their far origins
      let foot = (q : Sup) => {
        match q.axis() {
          Some((o, z)) => o + z.scale((at - o).dot(z))
          None => at
        }
      }
      (r - s).abs() <= eps && lined(foot(self), z, foot(other), y)
    }
    (Cone(o, z, k), Cone(p, y, l)) =>
      z.dot(y) > 0.0 &&
      (k - l).abs() * size <= eps &&
      (o - p).len() * k / (1.0 + k * k).sqrt() <= eps &&
      z.cross(y).len() * size <= eps
    (Ball(o, r), Ball(p, s)) => (o - p).len() + (r - s).abs() <= eps
    (Ring(o, z, a, r), Ring(p, y, b, s)) =>
      (o - p).len() + (a - b).abs() + (r - s).abs() <= eps &&
      z.cross(y).len() * size <= eps
    _ => false
  }
}

///|
/// The point nearest `start` on every one of the surfaces, by steps of least length;
/// `None` where they have none there.
fn meeting(
  sups : Array[Sup],
  start : @values.Vec3,
  scale : Double,
) -> @values.Vec3? {
  let mut p = start
  let fine = 1.0e-12 * fmax(scale, 1.0)
  for _ in 0..<80 {
    let q : Array[(@values.Vec3, Double)] = []
    let mut step = v3(0.0, 0.0, 0.0)
    for s in sups {
      let g = s.grad(p)
      let mut v = g
      let mut r = -s.dist(p)
      for e in q {
        let a = g.dot(e.0)
        v = v - e.0.scale(a)
        r = r - a * e.1
      }
      let l = v.len()
      if l > 1.0e-5 {
        let u = v.scale(1.0 / l)
        q.push((u, r / l))
        step = step + u.scale(r / l)
      }
    }
    let l = step.len()
    if !l.is_finite() {
      return None
    }
    // no farther at once than the scale of the thing
    p = p + (if l > scale { step.scale(scale / l) } else { step })
    if l <= fine {
      break
    }
  }
  let slack = 1.0e-8 * fmax(scale, 1.0)
  if sups.iter().all(s => s.dist(p).abs() <= slack) {
    Some(p)
  } else {
    None
  }
}

///|
/// The circle through three points: its centre, axis and radius.
fn circle_of(
  a : @values.Vec3,
  b : @values.Vec3,
  c : @values.Vec3,
) -> (@values.Vec3, @values.Vec3, Double)? {
  let u = b - a
  let v = c - a
  let n = u.cross(v)
  let m = n.dot(n)
  if !(m > 1.0e-14 * u.dot(u) * v.dot(v)) {
    return None
  }
  let o = a +
    (n.cross(u).scale(v.dot(v)) + v.cross(n).scale(u.dot(u))).scale(0.5 / m)
  Some((o, n.scale(1.0 / m.sqrt()), (a - o).len()))
}

///|
/// The cylinder or the torus a round's own form is, if it is one: a ball rolled along a line
/// or round an axis. Bodies of older versions have such rounds as blends.
fn Sup::rolled(f : @brep.Face) -> Sup? raise FacesError {
  let form = f.parameters()
  let ((u0, u1), (v0, v1)) = f.domain
  let read = (s : Double, t : Double) => {
    surface_at(form, u0 + (u1 - u0) * s, v0 + (v1 - v0) * t).0
  }
  let spots = [0.1, 0.3, 0.5, 0.7, 0.9]
  let grid = []
  for s in spots {
    for t in spots {
      grid.push(read(s, t))
    }
  }
  for swap in [false, true] {
    let read = (s : Double, t : Double) => {
      if swap {
        read(t, s)
      } else {
        read(s, t)
      }
    }
    let around = [0.1, 0.5, 0.9].map(s => {
      circle_of(read(s, 0.1), read(s, 0.5), read(s, 0.9))
    })
    guard around is [Some((a, za, r)), Some((b, _, rb)), Some((c, _, rc))] else {
      continue
    }
    let near = 1.0e-7 * fmax(r, 1.0)
    if (rb - r).abs() > near || (rc - r).abs() > near {
      continue
    }
    let made = match circle_of(a, b, c) {
      Some((o, z, major)) if major > 1.0e-6 && major < 1.0e5 * r =>
        Sup::Ring(o, z, major, r)
      _ => {
        let d = c - a
        if d.len() < 1.0e-6 {
          continue
        }
        let d = d.scale(1.0 / d.len())
        if d.cross(za).len() > 1.0e-6 {
          continue
        }
        Cyl(a, d, r)
      }
    }
    if grid.all(p => made.dist(p).abs() <= near) {
      return Some(made)
    }
  }
  None
}
