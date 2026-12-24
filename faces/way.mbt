// New in this port, not ported: running an edge on past its end, along the line, conic or
// traced curve it lies on, to where that meets another surface.

///|
/// A curve from a point on, one way.
priv enum Way {
  /// The start and the unit direction.
  Ray(@values.Vec3, @values.Vec3)
  /// From an angle of a conic, up it or down it.
  Turn(Conic, Double, Double)
  /// Between two surfaces, from a point along a direction.
  March(Sup, Sup, @values.Vec3, @values.Vec3)
}

///|
/// The way an edge goes on past its end (`end`) or before its start.
fn Way::past(
  path : Curved,
  end : Bool,
  s : Sup,
  t : Sup,
) -> Way raise FacesError {
  match path.shape {
    Line(a, b) => {
      let d = unit_of(b - a)
      if end {
        Ray(b, d)
      } else {
        Ray(a, -d)
      }
    }
    Arc(c, t0, t1) => if end { Turn(c, t1, 1.0) } else { Turn(c, t0, -1.0) }
    Free => {
      let (p, d) = path.at(if end { 1.0 } else { 0.0 })
      let d = unit_of(d)
      March(s, t, p, if end { d } else { -d })
    }
  }
}

///|
/// The ways from `p` along the curve two surfaces meet in.
fn ways_from(s : Sup, t : Sup, p : @values.Vec3, slack : Double) -> Array[Way] {
  match meet(s, t) {
    Some(found) => {
      let out = []
      for l in found {
        if l.gap(p) <= slack {
          match l {
            Straight(_, d) => out.append([Way::Ray(p, d), Ray(p, -d)])
            Round(c) => {
              let t = c.angle(p)
              out.append([Way::Turn(c, t, 1.0), Turn(c, t, -1.0)])
            }
          }
        }
      }
      out
    }
    None => {
      if s is Other(_) || t is Other(_) {
        return []
      }
      let d = s.grad(p).cross(t.grad(p))
      let l = d.len()
      if l < 1.0e-6 {
        return []
      }
      let d = d.scale(1.0 / l)
      [March(s, t, p, d), March(s, t, p, -d)]
    }
  }
}

///|
/// Where a line meets a surface, as distances along it.
fn line_hits(
  o : @values.Vec3,
  d : @values.Vec3,
  target : Sup,
  reach : Double,
) -> Array[Double] {
  let roots = (a : Double, b : Double, c : Double) => {
    // a t^2 + 2 b t + c
    if a.abs() < 1.0e-12 {
      return if b.abs() < 1.0e-12 { [] } else { [-c / (2.0 * b)] }
    }
    let q = b * b - a * c
    if q < 0.0 {
      []
    } else {
      let q = q.sqrt()
      let w = if b >= 0.0 { -b - q } else { -b + q }
      if w == 0.0 {
        [0.0]
      } else {
        [w / a, c / w]
      }
    }
  }
  match target {
    Plane(p, n) => {
      let c = d.dot(n)
      if c.abs() < 1.0e-9 {
        []
      } else {
        [(p - o).dot(n) / c]
      }
    }
    Cyl(p, z, r) => {
      let e = across(d, z)
      let v = across(o - p, z)
      roots(e.dot(e), e.dot(v), v.dot(v) - r * r)
    }
    Ball(p, r) => {
      let v = o - p
      roots(1.0, d.dot(v), v.dot(v) - r * r)
    }
    Cone(p, z, k) => {
      let e = across(d, z)
      let v = across(o - p, z)
      let h = k * d.dot(z)
      let g = k * (o - p).dot(z)
      roots(e.dot(e) - h * h, e.dot(v) - h * g, v.dot(v) - g * g).filter(t => {
        (o + d.scale(t) - p).dot(z) >= -1.0e-9
      })
    }
    _ => scanned(t => target.dist(o + d.scale(t)), -reach, reach, 4000)
  }
}

///|
/// The changes of sign of `f` between `a` and `b`, closed in on.
fn scanned(
  f : (Double) -> Double,
  a : Double,
  b : Double,
  n : Int32,
) -> Array[Double] {
  let out = []
  let mut t0 = a
  let mut f0 = f(a)
  for i in 1..<=n {
    let t1 = a + (b - a) * i.to_double() / n.to_double()
    let f1 = f(t1)
    if f0 == 0.0 {
      out.push(t0)
    } else if (f0 < 0.0) != (f1 < 0.0) && f1 != 0.0 {
      let mut lo = t0
      let mut hi = t1
      for _ in 0..<60 {
        let m = 0.5 * (lo + hi)
        if (f(m) < 0.0) == (f0 < 0.0) {
          lo = m
        } else {
          hi = m
        }
      }
      out.push(0.5 * (lo + hi))
    }
    t0 = t1
    f0 = f1
  }
  if f0 == 0.0 {
    out.push(t0)
  }
  out
}

///|
/// The points where the way meets a surface: how far along, those ahead first. On a line
/// also those behind it by less than `back`.
fn Way::hits(
  self : Way,
  target : Sup,
  scale : Double,
  back : Double,
) -> Array[(Double, @values.Vec3)] {
  if target is Other(_) {
    return []
  }
  let near = 1.0e-7 * fmax(scale, 1.0)
  let found : Array[(Double, @values.Vec3)] = []
  match self {
    Ray(o, d) =>
      for t in line_hits(o, d, target, 4.0 * scale) {
        if t > -fmax(back - near, near) && t < 1.0e3 * scale {
          found.push((t, o + d.scale(t)))
        }
      }
    Turn(c, t0, way) => {
      let r = fmin(c.a, c.b)
      for
        t in scanned(
          t => target.dist(c.at(t0 + way * t)),
          -near / r,
          @values.TAU - near / r,
          1440,
        ) {
        found.push((t * r, c.at(t0 + way * t)))
      }
    }
    March(s, t, p, d) => {
      let mut q = p
      let mut e = d
      let h = scale / 100.0
      let mut gone = 0.0
      let mut f0 = target.dist(p)
      if f0.abs() <= near {
        found.push((0.0, p))
      }
      for _ in 0..<400 {
        guard meeting([s, t, Plane(q + e.scale(h), e)], q + e.scale(h), scale)
          is Some(m) else {
          break
        }
        if (m - q).len() > 3.0 * h || (m - q).len() < 0.1 * h {
          break
        }
        let g = s.grad(m).cross(t.grad(m))
        if g.len() < 1.0e-6 {
          break
        }
        let g = unit_or(g)
        let g = if g.dot(m - q) > 0.0 { g } else { -g }
        let f1 = target.dist(m)
        if (f0 < 0.0) != (f1 < 0.0) && f0.abs() > near {
          if meeting([s, t, target], (q + m).scale(0.5), scale) is Some(x) {
            found.push((gone + (x - q).len(), x))
          }
        }
        gone = gone + (m - q).len()
        q = m
        e = g
        f0 = f1
        if found.length() >= 3 || (q - p).len() > 4.0 * scale {
          break
        }
      }
    }
  }
  let ahead = found.filter(f => f.0 >= -near)
  let behind = found.filter(f => f.0 < -near)
  ahead.sort_by((a, b) => a.0.compare(b.0))
  behind.sort_by((a, b) => b.0.compare(a.0))
  ahead + behind
}

///|
/// The stretch of the way to a point on it; `None` where that is no length.
fn Way::to(
  self : Way,
  q : @values.Vec3,
  scale : Double,
) -> Curved? raise FacesError {
  let near = 1.0e-7 * fmax(scale, 1.0)
  match self {
    Ray(o, _) =>
      if (q - o).len() <= near {
        None
      } else {
        Some(line_path(o, q))
      }
    Turn(c, t0, way) => {
      let c = if way > 0.0 { c } else { { ..c, y: -c.y, } }
      let t0 = if way > 0.0 { t0 } else { -t0 }
      let mut t1 = c.angle(q)
      let r = fmin(c.a, c.b)
      while t1 <= t0 + near / r {
        t1 = t1 + @values.TAU
      }
      while t1 > t0 + near / r + @values.TAU {
        t1 = t1 - @values.TAU
      }
      if @values.TAU - (t1 - t0) <= near / r {
        return None
      }
      Some(turned_arc(c, t0, t1))
    }
    March(s, t, p, d) => {
      if (q - p).len() <= near {
        return None
      }
      traced(s, t, p, q, false, line_path(p, p + d.scale(scale)), scale)
    }
  }
}

///|
/// Two edges end to end as one: `a` to its end, then `b` from there. `None` where they
/// aren't of one line or conic, or fold back past the first's start.
fn one_path(
  a : Curved,
  b : Curved,
  between : (Sup, Sup)?,
  scale : Double,
) -> Curved? raise FacesError {
  let near = 1.0e-7 * fmax(scale, 1.0)
  match (a.shape, b.shape) {
    (Line(p, q), Line(r, s)) => {
      let d = unit_of(q - p)
      if across(r - p, d).len() > near ||
        across(s - p, d).len() > near ||
        (s - p).dot(d) <= near {
        return None
      }
      Some(line_path(p, s))
    }
    (Arc(c, t0, t1), Arc(e, s0, s1)) => {
      let same = (c.o - e.o).len() <= near &&
        (c.a - e.a).abs() <= near &&
        (c.b - e.b).abs() <= near &&
        [0.2, 0.5, 0.8]
        .iter()
        .all(f => {
          let p = e.at(s0 + (s1 - s0) * f)
          (c.at(c.angle(p)) - p).len() <= 2.0 * near
        })
      if !same || t1 - t0 + (s1 - s0) > @values.TAU + 1.0e-6 {
        return None
      }
      if c.x.cross(c.y).dot(e.x.cross(e.y)) < 0.0 {
        return None
      }
      let whole = t1 - t0 + (s1 - s0) > @values.TAU - near / fmin(c.a, c.b)
      Some(
        turned_arc(
          c,
          t0,
          if whole {
            t0 + @values.TAU
          } else {
            t0 + (t1 - t0) + (s1 - s0)
          },
        ),
      )
    }
    (Free, _) | (_, Free) =>
      match between {
        Some((s, t)) => {
          let p = a.at(0.0).0
          let q = b.at(1.0).0
          let e = a.at(1.0).1
          let g = b.at(0.0).1
          if unit_of(e).dot(unit_of(g)) < 0.999 {
            return None
          }
          traced(s, t, p, q, (p - q).len() <= near, a, scale)
        }
        None => None
      }
    _ => None
  }
}

///|
/// The edge run the other way.
fn Curved::reversed(self : Curved) -> Curved raise FacesError {
  let turn = (knots : Array[Double]) => {
    let a = at(knots, 0)
    let b = at(knots, knots.length() - 1)
    let out = knots.map(k => a + b - k)
    out.rev_in_place()
    out
  }
  match self.shape {
    Line(a, b) => line_path(b, a)
    Arc(c, t0, t1) => turned_arc({ ..c, y: -c.y, }, -t1, -t0)
    Free => {
      let form = match self.form() {
        SurfaceIntersection(leader~, ..) => leader
        c => c
      }
      let (curve, sum) = match form {
        Spline(knots~, points~) => {
          let p = points.copy()
          p.rev_in_place()
          (
            @brep.Curve::Spline(knots=turn(knots), points=p),
            at(knots, 0) + at(knots, knots.length() - 1),
          )
        }
        RationalSpline(knots~, homogeneous~) => {
          let p = homogeneous.copy()
          p.rev_in_place()
          (
            @brep.Curve::RationalSpline(knots=turn(knots), homogeneous=p),
            at(knots, 0) + at(knots, knots.length() - 1),
          )
        }
        _ => raise Unsupported("a polyline edge")
      }
      {
        curve,
        nurbs: None,
        interval: (sum - self.interval.1, sum - self.interval.0),
        shape: Free,
      }
    }
  }
}
