// New in this port, not ported: rounds and chamfers of a straight edge beside a free-form wall
// whose straight lines run along it, as an extruded profile's. Like those beside a cylinder
// (`bent.mbt`) they have one section all along; the wall's part of it is the wall's own curve.

///|
/// What a face beside a straight edge is, where it isn't flat.
priv enum RunsAlong {
  /// A cylinder about this axis, from the edge.
  Axis(@values.Vec3)
  Wave(Wave)
}

///|
/// A free-form wall's section.
priv struct Wave {
  /// The place at a parameter that is 0 on the edge, from the edge and square to it, and the
  /// slope there.
  at_ : (Double) -> (@values.Vec3, @values.Vec3) raise DressError
  /// The least and the greatest parameter, and where between them the curve isn't smooth.
  range : (Double, Double)
  breaks : Array[Double]
  /// Along the edge, with the sign that makes this crossed with the slope point out of the body.
  up : @values.Vec3
  /// Where the blend touches it.
  foot : Double
}

///|
const NOT_ALONG : String = "a blend beside a curved face"

///|
/// The section of the spline wall `face` square to the straight edge along `d` at `p`.
fn Draft::wave(
  self : Draft,
  face : Int32,
  edge : Int32,
  p : @values.Vec3,
  d : @values.Vec3,
) -> Wave raise DressError {
  let f = at(self.faces, face)
  let surface = f.nurbs.unwrap_or(f.surface)
  guard surface is (Spline(..) | RationalSpline(..)) else {
    raise NotCovered(NOT_ALONG)
  }
  let mut found : @values.Vec2? = None
  for l in f.loops {
    for q in l {
      if q.edge == edge {
        let (t0, t1) = at(self.edges, edge).interval
        found = Some(pcurve_at(q.pcurve, 0.5 * (t0 + t1)).0)
      }
    }
  }
  guard found is Some(uv) else { raise Broken("a face without its edge") }
  let (us, vs) = surface_breaks(surface)
  let ends = (k : Array[Double]) => (at(k, 0), at(k, k.length() - 1))
  let (_, su, sv) = surface_at(surface, uv.x, uv.y)
  let slant = (s : @values.Vec3) => s.cross(d).len() / fmax(s.len(), 1.0e-300)
  let by_u = slant(su) < slant(sv)
  // all its lines run along the edge
  let (across, along) = if by_u { (vs, us) } else { (us, vs) }
  let (start, middle) = if by_u { (uv.y, uv.x) } else { (uv.x, uv.y) }
  let read = (x : Double, y : Double) => {
    let (p, su, sv) = if by_u {
      surface_at(surface, y, x)
    } else {
      surface_at(surface, x, y)
    }
    if by_u {
      (p, sv, su)
    } else {
      (p, su, sv)
    }
  }
  let (low, high) = ends(across)
  let (first, last) = ends(along)
  let flat = (v : @values.Vec3) => v - d.scale(v.dot(d))
  for i in 1..<across.length() {
    let a = at(across, i - 1)
    let b = at(across, i)
    guard b > a else { continue }
    for k in 0..<=8 {
      let x = a + (b - a) * k.to_double() / 8.0
      let (p, _, _) = read(x, first)
      let size = 1.0 + (read(x, last).0 - p).len()
      for y in [0.25, 0.5, 0.75, 1.0] {
        let q = read(x, first + (last - first) * y).0
        guard flat(q - p).len() < 1.0e-9 * size else {
          raise NotCovered(NOT_ALONG)
        }
      }
    }
  }
  let place = (x : Double) => {
    let (q, slope, _) = read(start + x, middle)
    (flat(q - p), flat(slope))
  }
  let (here, slope) = place(0.0)
  guard here.len() < 1.0e-6 && slope.len() > 1.0e-9 else {
    raise NotCovered(NOT_ALONG)
  }
  let n = self.normal_of(face, edge)
  {
    at_: place,
    range: (low - start, high - start),
    breaks: across.map(k => k - start),
    up: if d.cross(slope).dot(n) > 0.0 {
      d
    } else {
      -d
    },
    foot: 0.0,
  }
}

///|
/// The outward normal at a place whose slope is `slope`.
fn Wave::out(
  self : Wave,
  slope : @values.Vec3,
) -> @values.Vec3 raise DressError {
  guard slope.len() > 1.0e-9 else { raise NotCovered(NOT_ALONG) }
  unit_of(self.up.cross(slope))
}

///|
/// Its smooth pieces between two parameters, in the order from the first to the second.
fn Wave::pieces(
  self : Wave,
  from : Double,
  to : Double,
) -> Array[(Double, Double)] raise DressError {
  let (low, high) = (fmin(from, to), fmax(from, to))
  let ends = [
    low,
    ..self.breaks.filter(b => b > low + 1.0e-12 && b < high - 1.0e-12),
    high,
  ]
  let ends = if from <= to { ends } else { ends.rev() }
  let out : Array[(Double, Double)] = []
  for i in 1..<ends.length() {
    out.push((at(ends, i - 1), at(ends, i)))
  }
  out
}

///|
/// The first parameter from the edge on, the way `into` leads, where `miss` is no longer
/// negative; `step`: a length in which it changes little.
fn Wave::first(
  self : Wave,
  into : @values.Vec3,
  step : Double,
  miss : (Double) -> Double raise DressError,
) -> Double raise DressError {
  let end = if (self.at_)(0.0).1.dot(into) > 0.0 {
    self.range.1
  } else {
    self.range.0
  }
  let mut a = 0.0
  let mut fa = miss(0.0)
  guard fa < 0.0 else {
    raise NotCovered("a blend between faces that run on smoothly")
  }
  for _ in 0..<100000 {
    guard a != end else { raise too_large() }
    let slope = (self.at_)(a).1.len()
    guard slope > 1.0e-9 else { raise NotCovered(NOT_ALONG) }
    let far = step / slope
    let mut z = if end > a { fmin(a + far, end) } else { fmax(a - far, end) }
    let mut fz = miss(z)
    if fz < 0.0 {
      a = z
      fa = fz
      continue
    }
    // false position, the end that stays halved
    let mut stuck = 0
    for _ in 0..<100 {
      if fz == 0.0 || (z - a).abs() <= 1.0e-15 * (1.0 + a.abs()) {
        break
      }
      let x = z - fz * (z - a) / (fz - fa)
      let f = miss(x)
      if f >= 0.0 {
        z = x
        fz = f
        if stuck == 1 {
          fa = fa * 0.5
        }
        stuck = 1
      } else {
        a = x
        fa = f
        if stuck == -1 {
          fz = fz * 0.5
        }
        stuck = -1
      }
      if f.abs() < 1.0e-15 * (1.0 + step) {
        z = x
        break
      }
    }
    return z
  }
  raise too_large()
}

///|
/// The parameter of the place nearest to `x`, and how far off it is.
fn Wave::nearest(
  self : Wave,
  x : @values.Vec3,
) -> (Double, Double) raise DressError {
  let mut best = 0.0
  let mut far = @double.infinity
  for piece in self.pieces(self.range.0, self.range.1) {
    let (a, b) = piece
    let step = (b - a) / 64.0
    let mut t = a
    let mut near = @double.infinity
    for k in 0..<=64 {
      let s = a + step * k.to_double()
      let q = ((self.at_)(s).0 - x).len()
      if q < near {
        near = q
        t = s
      }
    }
    // the slope's side changes there
    let along = (s : Double) => {
      let (p, d) = (self.at_)(s)
      (p - x).dot(d)
    }
    let mut lo = fmax(t - step, a)
    let mut hi = fmin(t + step, b)
    if along(lo) < 0.0 && along(hi) > 0.0 {
      for _ in 0..<60 {
        let mid = 0.5 * (lo + hi)
        if along(mid) < 0.0 {
          lo = mid
        } else {
          hi = mid
        }
      }
      let s = 0.5 * (lo + hi)
      let q = ((self.at_)(s).0 - x).len()
      if q <= near {
        near = q
        t = s
      }
    }
    if near < far {
      far = near
      best = t
    }
  }
  (best, far)
}

///|
/// How far out of the body `x` lies of a side through the edge with the outward normal `n` there,
/// and the side's outward normal where it is nearest.
fn side_off(
  side : RunsAlong?,
  n : @values.Vec3,
  x : @values.Vec3,
) -> (Double, @values.Vec3) raise DressError {
  match side {
    None => (x.dot(n), n)
    Some(Axis(c)) => {
      let away = x - c
      guard away.len() > 1.0e-6 else { raise too_large() }
      let m = away.scale(1.0 / away.len())
      if n.dot(c) < 0.0 {
        (away.len() - c.len(), m)
      } else {
        (c.len() - away.len(), -m)
      }
    }
    Some(Wave(w)) => {
      let (t, far) = w.nearest(x)
      let (p, slope) = (w.at_)(t)
      let out = w.out(slope)
      (if (x - p).dot(out) < 0.0 { -far } else { far }, out)
    }
  }
}

///|
/// The point from the edge that lies `radii.0` and `radii.1` off the two sides, at least one of
/// them a wave, and its feet on them with the outward normals there; `out`: 1 in a valley, -1 on
/// a ridge. Also the sides with their feet.
fn between_waves(
  sides : (RunsAlong?, RunsAlong?),
  normals : (@values.Vec3, @values.Vec3),
  into : (@values.Vec3, @values.Vec3),
  radii : (Double, Double),
  out : Double,
) -> (
  @values.Vec3,
  (@values.Vec3, @values.Vec3),
  (@values.Vec3, @values.Vec3),
  (RunsAlong?, RunsAlong?),
) raise DressError {
  let first = sides.0 is Some(Wave(_))
  let turned = (x : (@values.Vec3, @values.Vec3)) => {
    if first {
      x
    } else {
      (x.1, x.0)
    }
  }
  let (own, other) = if first { sides } else { (sides.1, sides.0) }
  let far_n = turned(normals).1
  let way = turned(into).0
  let (r, r2) = if first { radii } else { (radii.1, radii.0) }
  let size = fmax(r.abs(), r2.abs())
  guard own is Some(Wave(w)) else { raise Broken("a blend without its wall") }
  let center = (t : Double) => {
    let (p, slope) = (w.at_)(t)
    p + w.out(slope).scale(out * r)
  }
  let t = w.first(way, size / 16.0, t => {
    out * side_off(other, far_n, center(t)).0 - r2
  })
  // past the wall's own centre of curvature the points so far off it turn back
  for piece in w.pieces(0.0, t) {
    let (from, to) = piece
    let mut last = center(from)
    for k in 1..<=64 {
      let x = from + (to - from) * k.to_double() / 64.0
      let next = center(x)
      let ahead = (w.at_)(x).1.scale(to - from)
      guard (next - last).dot(ahead) > 0.0 else { raise too_large() }
      last = next
    }
  }
  let c = center(t)
  let (p, slope) = (w.at_)(t)
  let n = w.out(slope)
  let (_, m) = side_off(other, far_n, c)
  let q = c - m.scale(out * r2)
  guard p.len() > 1.0e-9 && q.dot(turned(into).1) > 0.0 else {
    raise too_large()
  }
  let own = Some(RunsAlong::Wave({ ..w, foot: t, }))
  let other = match other {
    Some(Wave(v)) => Some(RunsAlong::Wave({ ..v, foot: v.nearest(q).0, }))
    o => o
  }
  if first {
    (c, (p, q), (n, m), (own, other))
  } else {
    (c, (q, p), (m, n), (other, own))
  }
}

///|
/// A chamfer's feet beside a wave: those of the point whose offsets off the walls are the ones
/// the two distances give between flat faces that leave the edge as these do, and the sides with
/// their feet. (The original's chamfer.rs; only where each side's section is a line or a circle
/// are the distances those of the feet.)
fn chamfered_between(
  sides : (RunsAlong?, RunsAlong?),
  normals : (@values.Vec3, @values.Vec3),
  into : (@values.Vec3, @values.Vec3),
  far : (Double, Double),
  out : Double,
) -> ((@values.Vec3, @values.Vec3), (RunsAlong?, RunsAlong?)) raise DressError {
  let cos = into.0.dot(into.1)
  let sin = into.0.cross(into.1).len()
  guard sin > 1.0e-3 else {
    raise NotCovered("a blend between faces that run on smoothly")
  }
  let radii = ((far.1 - far.0 * cos) / sin, (far.0 - far.1 * cos) / sin)
  let (_, (p, q), _, sides) = between_waves(sides, normals, into, radii, out)
  // the flat goes through neither wall
  for k in 1..<32 {
    let x = p + (q - p).scale(k.to_double() / 32.0)
    guard out * side_off(sides.0, normals.0, x).0 > 0.0 &&
      out * side_off(sides.1, normals.1, x).0 > 0.0 else {
      raise too_large()
    }
  }
  ((p, q), sides)
}

///|
/// How far a side bulges off the straight line from the edge to the blend's foot `back` away.
fn RunsAlong::bow(self : RunsAlong, back : Double) -> Double raise DressError {
  match self {
    Axis(c) => back * back / (8.0 * c.len()) * 1.1
    Wave(w) => {
      let foot = (w.at_)(w.foot).0
      let way = foot.scale(1.0 / fmax(foot.len(), 1.0e-300))
      let mut far = 0.0
      for k in 1..<64 {
        let p = (w.at_)(w.foot * k.to_double() / 64.0).0
        far = fmax(far, (p - way.scale(p.dot(way))).len())
      }
      far * 1.1
    }
  }
}

///|
/// The body with the picked edges that are straight, evenly drawn splines as lines: lofted and
/// extruded walls have such.
fn with_lines_drawn(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
) -> @brep.Brep raise DressError {
  let mut any = false
  let edges = body.edges.copy()
  for c in cuts {
    let e = at(edges, c.1)
    guard e.nurbs is None else { continue }
    let (knots, points) = match e.curve {
      Spline(knots~, points~) => (knots, points)
      // (of equal weights, as beside an arc in a swept outline)
      RationalSpline(knots~, homogeneous~) => {
        let w = at(homogeneous, 0).w
        guard w > 0.0 && homogeneous.iter().all(h => h.w == w) else { continue }
        (knots, homogeneous.map(h => v3(h.x / w, h.y / w, h.z / w)))
      }
      _ => continue
    }
    let degree = knots.length() - points.length() - 1
    guard degree >= 1 && points.length() >= 2 else { continue }
    let first = at(points, 0)
    let last = at(points, points.length() - 1)
    let (t0, t1) = (at(knots, degree), at(knots, points.length()))
    guard t1 > t0 && (last - first).len() > 0.0 else { continue }
    let speed = (last - first).scale(1.0 / (t1 - t0))
    let mut even = true
    for i, p in points {
      let mut t = 0.0
      for k in 1..<=degree {
        t += at(knots, i + k)
      }
      let on = first + speed.scale(t / degree.to_double() - t0)
      even = even && (p - on).len() <= 1.0e-12 * (1.0 + (last - first).len())
    }
    guard even else { continue }
    let start = first - speed.scale(t0)
    edges[c.1] = { ..e, curve: Line(start~, end=start + speed), }
    any = true
  }
  if any {
    { ..body, edges, }
  } else {
    body
  }
}
