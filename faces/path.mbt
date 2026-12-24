// New in this port, not ported: an edge's shape while it is moved, and the record it becomes.

///|
/// What an edge's curve is, from its first vertex to its second.
priv enum Shape {
  Line(@values.Vec3, @values.Vec3)
  /// The angle runs up from the first to the second.
  Arc(Conic, Double, Double)
  Free
}

///|
priv struct Curved {
  curve : @brep.Curve
  nurbs : @brep.Curve?
  interval : (Double, Double)
  shape : Shape
}

///|
fn Curved::of(e : @brep.Edge) -> Curved raise FacesError {
  let form = e.nurbs.unwrap_or(e.curve)
  let shape = match e.curve {
    Line(..) =>
      Shape::Line(
        curve_at(form, e.interval.0).0,
        curve_at(form, e.interval.1).0,
      )
    Circle(frame~, radius~) =>
      arc_shape(frame, radius, radius, form, e.interval)
    Ellipse(frame~, radii~) =>
      arc_shape(frame, radii.0, radii.1, form, e.interval)
    _ => {
      // a spline along a line is one
      let a = curve_at(form, e.interval.0).0
      let b = curve_at(form, e.interval.1).0
      let l = (b - a).len()
      let mut straight = l > 1.0e-9
      for i in 1..<16 {
        let f = i.to_double() / 16.0
        let p = curve_at(form, e.interval.0 + (e.interval.1 - e.interval.0) * f).0
        let t = if straight { (p - a).dot(b - a) / (l * l) } else { 0.0 }
        if !straight ||
          t < 0.0 ||
          t > 1.0 ||
          (p - a - (b - a).scale(t)).len() > 1.0e-9 * (1.0 + l) {
          straight = false
          break
        }
      }
      if straight {
        Line(a, b)
      } else {
        // and one round a circle is an arc
        let read = (f : Double) => {
          curve_at(form, e.interval.0 + (e.interval.1 - e.interval.0) * f).0
        }
        match circle_of(read(0.1), read(0.4), read(0.7)) {
          Some((o, z, r)) if r < 1.0e5 => {
            let mut round = true
            for i in 0..<=16 {
              let d = read(i.to_double() / 16.0) - o
              if d.dot(z).abs() > 1.0e-9 * (1.0 + r) ||
                (d.len() - r).abs() > 1.0e-9 * (1.0 + r) {
                round = false
                break
              }
            }
            if round {
              let x = unit_or(a - o)
              let x = unit_or(across(x, z))
              arc_shape(
                { origin: o, x_axis: x, y_axis: z.cross(x), },
                r,
                r,
                form,
                e.interval,
              )
            } else {
              Free
            }
          }
          _ => Free
        }
      }
    }
  }
  { curve: e.curve, nurbs: e.nurbs, interval: e.interval, shape, }
}

///|
fn arc_shape(
  f : @brep.Frame,
  a : Double,
  b : Double,
  form : @brep.Curve,
  interval : (Double, Double),
) -> Shape raise FacesError {
  let c : Conic = { o: f.origin, x: f.x_axis, y: f.y_axis, a, b, }
  let read = (c : Conic) => {
    let n = 16
    let first = c.angle(curve_at(form, interval.0).0)
    let mut t = first
    for i in 1..<=n {
      let s = interval.0 +
        (interval.1 - interval.0) * i.to_double() / n.to_double()
      t = near_angle(c.angle(curve_at(form, s).0), t)
    }
    (first, t)
  }
  let (t0, t1) = read(c)
  if t1 > t0 {
    Arc(c, t0, t1)
  } else {
    let c = { ..c, y: -c.y, }
    let (t0, t1) = read(c)
    Arc(c, t0, t1)
  }
}

///|
fn Curved::form(self : Curved) -> @brep.Curve {
  self.nurbs.unwrap_or(self.curve)
}

///|
/// The point a fraction of the way along, and the derivative by the fraction.
fn Curved::at(
  self : Curved,
  f : Double,
) -> (@values.Vec3, @values.Vec3) raise FacesError {
  let w = self.interval.1 - self.interval.0
  let (p, d) = curve_at(self.form(), self.interval.0 + w * f)
  (p, d.scale(w))
}

///|
fn line_path(a : @values.Vec3, b : @values.Vec3) -> Curved {
  {
    curve: Line(start=a, end=b),
    nurbs: None,
    interval: (0.0, 1.0),
    shape: Line(a, b),
  }
}

///|
fn weighted(p : @values.Vec3, w : Double) -> @geom.HPoint {
  { x: p.x * w, y: p.y * w, z: p.z * w, w, }
}

///|
/// The knots `[0, 1]` of `n` quadratic spans.
fn span_knots(n : Int32) -> Array[Double] {
  let knots = [0.0, 0.0, 0.0]
  for i in 1..<n {
    let k = i.to_double() / n.to_double()
    knots.push(k)
    knots.push(k)
  }
  for _ in 0..<3 {
    knots.push(1.0)
  }
  knots
}

///|
/// How many quadratic spans an arc is written in.
fn spans_for(sweep : Double) -> Int32 {
  let n = (sweep / (PI / 2.0) - 1.0e-9).ceil().to_int()
  if n < 1 {
    1
  } else {
    n
  }
}

///|
fn arc_path(c : Conic, t0 : Double, t1 : Double) -> Curved {
  let n = spans_for(t1 - t0)
  let step = (t1 - t0) / n.to_double()
  let w = @det.cos(step / 2.0)
  let net = [weighted(c.at(t0), 1.0)]
  for i in 0..<n {
    let mid = c.at(t0 + step * (i.to_double() + 0.5)) - c.o
    net.push(weighted(c.o + mid.scale(1.0 / w), w))
    net.push(weighted(c.at(t0 + step * (i + 1).to_double()), 1.0))
  }
  let frame : @brep.Frame = { origin: c.o, x_axis: c.x, y_axis: c.y, }
  {
    curve: if c.a == c.b {
      Circle(frame~, radius=c.a)
    } else {
      Ellipse(frame~, radii=(c.a, c.b))
    },
    nurbs: Some(RationalSpline(knots=span_knots(n), homogeneous=net)),
    interval: (0.0, 1.0),
    shape: Arc(c, t0, t1),
  }
}

///|
/// How far a corner or an edge may lie off a surface it is on.
fn slack_of(scale : Double) -> Double {
  1.0e-7 + 1.0e-8 * scale
}

///|
/// The curve both surfaces lie on from `a` to `b` (one point for a closed one), going the
/// way `old` does. `None` where it would have to run backwards or closes to nothing.
fn joined(
  s : Sup,
  t : Sup,
  a : @values.Vec3,
  b : @values.Vec3,
  closed : Bool,
  old : Curved,
  scale : Double,
) -> Curved? raise FacesError {
  let slack = slack_of(scale)
  let small = 1.0e-7 * fmax(scale, 1.0)
  match meet(s, t) {
    Some(found) => {
      let mut best : Locus? = None
      let mut least = slack
      for l in found {
        let g = fmax(l.gap(a), l.gap(b))
        if g <= least {
          least = g
          best = Some(l)
        }
      }
      match best {
        None =>
          raise Unsupported(
            "\{s.name()} and \{t.name()} beside the edited face don't meet along the edge between them",
          )
        Some(Straight(_, d)) => {
          let way = old.at(0.5).1
          if closed ||
            (b - a).dot(d) * way.dot(d) <= 0.0 ||
            (b - a).len() <= small {
            return None
          }
          Some(line_path(a, b))
        }
        Some(Round(c)) => {
          let (before, sweep) = match old.shape {
            Arc(o, t0, t1) => (o.x.cross(o.y).dot(c.x.cross(c.y)), t1 - t0)
            _ => {
              // as seen from the new curve's centre
              let first = c.angle(old.at(0.0).0)
              let mut t = first
              for i in 1..<=16 {
                t = near_angle(c.angle(old.at(i.to_double() / 16.0).0), t)
              }
              (t - first, (t - first).abs())
            }
          }
          let c = if before < 0.0 { { ..c, y: -c.y, } } else { c }
          let t0 = c.angle(a)
          if closed {
            // from the vertex round, the frame's x through it where it is a circle
            return Some(turned_arc(c, t0, t0 + @values.TAU))
          }
          let mut t1 = c.angle(b)
          while t1 <= t0 {
            t1 = t1 + @values.TAU
          }
          let turn = near_angle(t1 - t0, sweep)
          if turn * fmin(c.a, c.b) <= small {
            return None
          }
          if turn >= @values.TAU + 1.0e-9 {
            return None
          }
          Some(turned_arc(c, t0, t0 + turn))
        }
      }
    }
    None => traced(s, t, a, b, closed, old, scale)
  }
}

///|
/// A circle's frame turned so that its x axis goes to the arc's start.
fn turned_arc(c : Conic, t0 : Double, t1 : Double) -> Curved {
  if c.a == c.b {
    let x = unit_or(c.at(t0) - c.o)
    let y = unit_or(c.along(t0))
    arc_path({ ..c, x, y, }, 0.0, t1 - t0)
  } else {
    arc_path(c, t0, t1)
  }
}

///|
/// How far a traced curve may leave the surfaces it follows.
const TRACE_GAP : Double = 3.0e-8

///|
fn traced(
  s : Sup,
  t : Sup,
  a : @values.Vec3,
  b : @values.Vec3,
  closed : Bool,
  old : Curved,
  scale : Double,
) -> Curved? raise FacesError {
  if s is Other(_) || t is Other(_) {
    raise Unsupported(
      "an edge of \{(if s is Other(_) { s } else { t }).name()} would have to be made again",
    )
  }
  let way = (p : @values.Vec3) => {
    let c = s.grad(p).cross(t.grad(p))
    let l = c.len()
    guard l > 1.0e-6 else {
      raise Unsupported("an edge where two surfaces only touch")
    }
    c.scale(1.0 / l)
  }
  let start = old.at(0.0).1
  let first = way(a)
  let sign = if first.dot(start) >= 0.0 { 1.0 } else { -1.0 }
  let put = (p : @values.Vec3, d : @values.Vec3) => {
    match meeting([s, t, Plane(p, d)], p, scale) {
      Some(q) => q
      None =>
        raise Unsupported("an edge between two curved faces can't be followed")
    }
  }
  let mut length = 0.0
  let mut prev = old.at(0.0).0
  for i in 1..<=32 {
    let q = old.at(i.to_double() / 32.0).0
    length = length + (q - prev).len()
    prev = q
  }
  let most = fmax(length, (b - a).len()) / 12.0
  let nodes = [(a, first.scale(sign))]
  let mut h = most
  let mut total = 0.0
  while true {
    guard nodes.last() is Some((p, d)) else { break }
    if nodes.length() > 4000 || total > 20.0 * length + 10.0 * scale {
      return None
    }
    let left = b - p
    // the end is within this step
    if (!closed || nodes.length() > 3) &&
      left.len() <= 1.5 * h &&
      left.dot(d) > 0.0 {
      let e = way(b).scale(sign)
      let e = if closed { nodes[0].1 } else { e }
      if e.dot(d) > 0.9 {
        nodes.push((b, e))
        break
      }
    }
    if !closed && nodes.length() == 1 && left.len() <= 1.0e-9 {
      return None
    }
    let mut q = p
    let mut e = d
    let mut tries = 0
    while true {
      q = put(p + d.scale(h), d)
      e = way(q)
      e = if e.dot(d) >= 0.0 { e } else { -e }
      if e.dot(d) > 0.97 && (q - p).len() < 1.3 * h {
        break
      }
      h = h / 2.0
      tries = tries + 1
      if tries > 40 {
        raise Unsupported("an edge between two curved faces can't be followed")
      }
    }
    total = total + (q - p).len()
    nodes.push((q, e))
    if h < most {
      h = h * 1.5
    }
  }
  // cubic spans through the nodes, halved until their middles lie on both surfaces
  let knots = [0.0]
  let points = [a]
  fn span(
    p : (@values.Vec3, @values.Vec3),
    q : (@values.Vec3, @values.Vec3),
    depth : Int32,
  ) -> Unit raise FacesError {
    let h = (q.0 - p.0).len()
    let c1 = p.0 + p.1.scale(h / 3.0)
    let c2 = q.0 - q.1.scale(h / 3.0)
    let at = (f : Double) => {
      let g = 1.0 - f
      p.0.scale(g * g * g) +
      c1.scale(3.0 * g * g * f) +
      c2.scale(3.0 * g * f * f) +
      q.0.scale(f * f * f)
    }
    let mut worst = 0.0
    for f in [0.25, 0.5, 0.75] {
      let m = at(f)
      worst = fmax(worst, fmax(s.dist(m).abs(), t.dist(m).abs()))
    }
    if worst > TRACE_GAP && depth < 14 {
      let m = at(0.5)
      let d = unit_or(q.0 - p.0)
      let m = put(m, d)
      let e = way(m)
      let e = if e.dot(d) >= 0.0 { e } else { -e }
      span(p, (m, e), depth + 1)
      span((m, e), q, depth + 1)
    } else {
      let k = knots[knots.length() - 1]
      if knots.length() == 1 {
        knots.append([k, k, k])
      } else {
        knots.append([k, k])
      }
      knots.push(k + h)
      points.append([c1, c2, q.0])
    }
  }

  for i in 1..<nodes.length() {
    span(nodes[i - 1], nodes[i], 0)
  }
  let k = knots[knots.length() - 1]
  knots.append([k, k, k])
  Some({
    curve: Spline(knots~, points~),
    nurbs: None,
    interval: (0.0, k),
    shape: Free,
  })
}
