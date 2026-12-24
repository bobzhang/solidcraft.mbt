// New in this port, not ported: the curves two supports meet in, in closed form where they
// are lines, circles or ellipses.

///|
/// `o + x a cos t + y b sin t`, x and y unit and square to each other.
priv struct Conic {
  o : @values.Vec3
  x : @values.Vec3
  y : @values.Vec3
  a : Double
  b : Double
}

///|
fn Conic::at(self : Conic, t : Double) -> @values.Vec3 {
  let (s, c) = @det.sin_cos(t)
  self.o + self.x.scale(self.a * c) + self.y.scale(self.b * s)
}

///|
fn Conic::along(self : Conic, t : Double) -> @values.Vec3 {
  let (s, c) = @det.sin_cos(t)
  self.x.scale(-self.a * s) + self.y.scale(self.b * c)
}

///|
fn Conic::angle(self : Conic, p : @values.Vec3) -> Double {
  let v = p - self.o
  @det.atan2(v.dot(self.y) / self.b, v.dot(self.x) / self.a)
}

///|
priv enum Locus {
  /// A point and the unit direction.
  Straight(@values.Vec3, @values.Vec3)
  Round(Conic)
}

///|
fn Locus::gap(self : Locus, p : @values.Vec3) -> Double {
  match self {
    Straight(o, d) => across(p - o, d).len()
    Round(c) => (c.at(c.angle(p)) - p).len()
  }
}

///|
fn circle(o : @values.Vec3, z : @values.Vec3, r : Double) -> Locus {
  let x = square_to(z)
  Round({ o, x, y: z.cross(x), a: r, b: r, })
}

///|
/// How far from parallel two directions may be, and lines from each other, to be one.
const TURN : Double = 1.0e-9

///|
const LINE_GAP : Double = 1.0e-7

///|
/// A support's section by a half plane through an axis, in (height, radius): a straight
/// line (point and direction) or a circle (centre and radius).
priv enum Section {
  Flat((Double, Double), (Double, Double))
  Curl((Double, Double), Double)
}

///|
/// The section about the axis, where the support turns about it (or is square to it).
fn Sup::section(self : Sup, o : @values.Vec3, z : @values.Vec3) -> Section? {
  let lined = (p : @values.Vec3, y : @values.Vec3) => {
    z.cross(y).len() <= TURN && across(p - o, z).len() <= LINE_GAP
  }
  match self {
    Plane(p, n) =>
      if z.cross(n).len() <= TURN {
        Some(Flat(((p - o).dot(n) / z.dot(n), 0.0), (0.0, 1.0)))
      } else {
        None
      }
    Cyl(p, y, r) => {
      // the axis' point nearest the other's
      let p = p + y.scale((o - p).dot(y))
      if lined(p, y) {
        Some(Flat((0.0, r), (1.0, 0.0)))
      } else {
        None
      }
    }
    Cone(p, y, k) =>
      if lined(p, y) {
        let up = if y.dot(z) > 0.0 { 1.0 } else { -1.0 }
        let l = (1.0 + k * k).sqrt()
        Some(Flat(((p - o).dot(z), 0.0), (up / l, k / l)))
      } else {
        None
      }
    Ball(p, r) =>
      if across(p - o, z).len() <= LINE_GAP {
        Some(Curl(((p - o).dot(z), 0.0), r))
      } else {
        None
      }
    Ring(p, y, major, r) =>
      if lined(p, y) {
        Some(Curl(((p - o).dot(z), major), r))
      } else {
        None
      }
    Other(_) => None
  }
}

///|
/// Where two sections meet.
fn Section::meet(self : Section, other : Section) -> Array[(Double, Double)] {
  match (self, other) {
    (Flat(p, d), Flat(q, e)) => {
      let det = d.0 * e.1 - d.1 * e.0
      if det.abs() < 1.0e-12 {
        return []
      }
      let w = (q.0 - p.0, q.1 - p.1)
      let t = (w.0 * e.1 - w.1 * e.0) / det
      [(p.0 + d.0 * t, p.1 + d.1 * t)]
    }
    (Flat(p, d), Curl(c, r)) | (Curl(c, r), Flat(p, d)) => {
      let w = (c.0 - p.0, c.1 - p.1)
      let m = w.0 * d.0 + w.1 * d.1
      let foot = (p.0 + d.0 * m, p.1 + d.1 * m)
      let h = (c.0 - foot.0, c.1 - foot.1)
      let l = r * r - (h.0 * h.0 + h.1 * h.1)
      if l < -1.0e-9 * r * r {
        return []
      }
      let s = fmax(l, 0.0).sqrt()
      if s <= 1.0e-7 * r {
        // tangent
        return [foot]
      }
      [
        (foot.0 + d.0 * s, foot.1 + d.1 * s),
        (foot.0 - d.0 * s, foot.1 - d.1 * s),
      ]
    }
    (Curl(c, r), Curl(e, s)) => {
      let w = (e.0 - c.0, e.1 - c.1)
      let l = @det.hypot(w.0, w.1)
      if l < 1.0e-12 {
        return []
      }
      let u = (w.0 / l, w.1 / l)
      let m = (l * l + r * r - s * s) / (2.0 * l)
      let h2 = r * r - m * m
      if h2 < -1.0e-9 * r * r {
        return []
      }
      let h = fmax(h2, 0.0).sqrt()
      let foot = (c.0 + u.0 * m, c.1 + u.1 * m)
      if h <= 1.0e-7 * r {
        return [foot]
      }
      [
        (foot.0 - u.1 * h, foot.1 + u.0 * h),
        (foot.0 + u.1 * h, foot.1 - u.0 * h),
      ]
    }
  }
}

///|
/// The curves the two supports meet in; `None` where they aren't lines, circles or ellipses.
fn meet(s : Sup, t : Sup) -> Array[Locus]? {
  match (s, t) {
    (Plane(o, n), Plane(p, m)) => {
      let d = n.cross(m)
      let l = d.len()
      if l < 1.0e-12 {
        return Some([])
      }
      let d = d.scale(1.0 / l)
      // from o within its plane towards the other
      let u = d.cross(n)
      Some([Straight(o + u.scale((p - o).dot(m) / u.dot(m)), d)])
    }
    (Plane(o, n), other) | (other, Plane(o, n)) => flat_meet(o, n, other)
    _ => {
      // two that turn about one axis
      let axis = match (s.axis(), t.axis(), s, t) {
        (Some(a), _, _, _) | (None, Some(a), _, _) => Some(a)
        (None, None, Ball(o, _), Ball(p, _)) => {
          let d = p - o
          let l = d.len()
          if l < 1.0e-9 {
            return Some([])
          }
          Some((o, d.scale(1.0 / l)))
        }
        _ => None
      }
      guard axis is Some((o, z)) else { return None }
      if s.section(o, z) is Some(a) && t.section(o, z) is Some(b) {
        return Some(rings(a, b, o, z))
      }
      match (s, t) {
        (Cyl(o, z, r), Cyl(p, y, q)) => {
          if z.cross(y).len() <= TURN {
            // side by side: rulings
            let v = across(p - o, z)
            let l = v.len()
            let u = v.scale(1.0 / l)
            let m = (l * l + r * r - q * q) / (2.0 * l)
            let h2 = r * r - m * m
            if h2 < -1.0e-9 * r * r {
              return Some([])
            }
            let h = fmax(h2, 0.0).sqrt()
            let w = z.cross(u)
            return Some([
              Straight(o + u.scale(m) + w.scale(h), z),
              Straight(o + u.scale(m) - w.scale(h), z),
            ])
          }
          let c = unit_or(z.cross(y))
          if (r - q).abs() <= 1.0e-9 * r && (p - o).dot(c).abs() <= LINE_GAP {
            // equal ones across each other: two ellipses through the axes' meeting
            let b = y - z.scale(y.dot(z))
            let at = o +
              z.scale((p - o).dot(z) - (p - o).dot(b) / b.dot(b) * y.dot(z))
            let out = []
            for n in [z + y, z - y] {
              if flat_meet(at, unit_or(n), s) is Some(found) {
                out.append(found)
              }
            }
            return Some(out)
          }
          None
        }
        _ => None
      }
    }
  }
}

///|
fn unit_or(v : @values.Vec3) -> @values.Vec3 {
  let l = v.len()
  if l > 0.0 {
    v.scale(1.0 / l)
  } else {
    v3(0.0, 0.0, 1.0)
  }
}

///|
fn rings(
  a : Section,
  b : Section,
  o : @values.Vec3,
  z : @values.Vec3,
) -> Array[Locus] {
  let out = []
  for p in a.meet(b) {
    if p.1 > 1.0e-9 {
      out.push(circle(o + z.scale(p.0), z, p.1))
    }
  }
  out
}

///|
fn flat_meet(o : @values.Vec3, n : @values.Vec3, s : Sup) -> Array[Locus]? {
  if s.axis() is Some((p, z)) &&
    s.section(p, z) is Some(a) &&
    Sup::Plane(o, n).section(p, z) is Some(b) {
    return Some(rings(a, b, p, z))
  }
  match s {
    Plane(_, _) | Other(_) => None
    Ball(c, r) => {
      let d = (c - o).dot(n)
      let q = r * r - d * d
      if q <= 1.0e-14 * r * r {
        Some([])
      } else {
        Some([circle(c - n.scale(d), n, q.sqrt())])
      }
    }
    Cyl(p, z, r) => {
      let c = n.dot(z)
      if c.abs() <= TURN {
        let d = (o - p).dot(n)
        let q = r * r - d * d
        if q < -1.0e-9 * r * r {
          return Some([])
        }
        let w = z.cross(n)
        let h = fmax(q, 0.0).sqrt()
        return Some([
          Straight(p + n.scale(d) + w.scale(h), z),
          Straight(p + n.scale(d) - w.scale(h), z),
        ])
      }
      let at = p + z.scale((o - p).dot(n) / c)
      let y = unit_or(n.cross(z))
      let x = y.cross(n)
      Some([Round({ o: at, x, y, a: r / c.abs(), b: r, })])
    }
    Cone(p, z, k) => {
      let c = n.dot(z)
      let w = unit_or(n.cross(z))
      if c.abs() <= TURN {
        if (p - o).dot(n).abs() <= LINE_GAP {
          // through the axis: two rulings
          return Some([
            Straight(p, unit_or(z + w.scale(k))),
            Straight(p, unit_or(z - w.scale(k))),
          ])
        }
        return None
      }
      // the section's ends lie in the plane through the axis square to it
      let e = w.cross(z)
      let q = (o - p).dot(n)
      let ends = []
      for side in [1.0, -1.0] {
        let g = z + e.scale(side * k)
        let t = q / g.dot(n)
        if !(t > 1.0e-9) {
          // open: a parabola or hyperbola, or on the other nappe
          return None
        }
        ends.push(p + g.scale(t))
      }
      let at = (ends[0] + ends[1]).scale(0.5)
      let x = ends[0] - ends[1]
      let a = x.len() / 2.0
      let v = at - p
      let h = v.dot(z)
      let b2 = k * h * (k * h) - v.dot(e) * v.dot(e)
      if !(a > 1.0e-12 && b2 > 0.0) {
        return None
      }
      Some([Round({ o: at, x: unit_or(x), y: w, a, b: b2.sqrt(), })])
    }
    Ring(p, z, major, r) =>
      if n.dot(z).abs() <= TURN && (p - o).dot(n).abs() <= LINE_GAP {
        let w = z.cross(n)
        Some([
          circle(p + w.scale(major), n, r),
          circle(p - w.scale(major), n, r),
        ])
      } else {
        None
      }
  }
}
