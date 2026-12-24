// New in this port, not ported: points of the edges' curves and how far a point is from
// them, which the original asks its kernel (`edge_distance`, `edge_middle`).

///|
/// The point of an edge's curve at `t`.
fn curve_point(edge : @brep.Edge, t : Double) -> @values.Vec3 {
  let on = (f : @brep.Frame, a : Double, b : Double) => {
    f.origin +
    (f.x_axis.scale(a * @det.cos(t)) + f.y_axis.scale(b * @det.sin(t)))
  }
  match edge.parameters() {
    Line(start~, end~) => start + (end - start).scale(t)
    Circle(frame~, radius~) => on(frame, radius, radius)
    Ellipse(frame~, radii~) => on(frame, radii.0, radii.1)
    Polyline(points~) => polyline_point(points, t)
    Spline(knots~, points~) =>
      spline_point_by(knots, points.length(), i => (points[i], 1.0), t)
    RationalSpline(knots~, homogeneous~) =>
      spline_point_by(
        knots,
        homogeneous.length(),
        i => {
          let h = homogeneous[i]
          (@values.vec3(h.x, h.y, h.z), h.w)
        },
        t,
      )
    SurfaceIntersection(leader~, ..) =>
      curve_point({ ..edge, curve: leader, nurbs: None, }, t)
  }
}

///|
/// Piece `k` of a polyline runs from `k` to `k + 1`.
fn polyline_point(points : Array[@values.Vec3], t : Double) -> @values.Vec3 {
  let last = points.length() - 1
  let k = if t > 0.0 && t < last.to_double() {
    t.to_int()
  } else if t > 0.0 {
    last - 1
  } else {
    0
  }
  match (points.get(k), points.get(k + 1)) {
    (Some(a), Some(b)) => a + (b - a).scale(t - k.to_double())
    (Some(a), None) => a
    _ => @values.vec3_zero
  }
}

///|
/// A spline's point by de Boor's corner cutting, its points already times their weights.
fn spline_point(
  knots : Array[Double],
  points : Array[(@values.Vec3, Double)],
  t : Double,
) -> @values.Vec3 {
  spline_point_by(knots, points.length(), i => points[i], t)
}

///|
/// `spline_point` of `n` points read one by one: only those that count at `t` are asked for.
fn spline_point_by(
  knots : Array[Double],
  n : Int32,
  read : (Int32) -> (@values.Vec3, Double),
  t : Double,
) -> @values.Vec3 {
  let degree = knots.length() - n - 1
  guard degree >= 1 && n > degree else { return @values.vec3_zero }
  let t = fmin(fmax(t, knots[degree]), knots[n])
  let mut span = degree
  while span + 1 < n && knots[span + 1] <= t {
    span += 1
  }
  let row = Array::makei(degree + 1, k => read(span - degree + k))
  for r in 1..<=degree {
    for j = degree; j >= r; j = j - 1 {
      let k = span - degree + j
      let width = knots[k + degree - r + 1] - knots[k]
      let a = if width > 0.0 { (t - knots[k]) / width } else { 0.0 }
      let (p, w) = row[j - 1]
      let (q, v) = row[j]
      row[j] = (p.scale(1.0 - a) + q.scale(a), w * (1.0 - a) + v * a)
    }
  }
  let (p, w) = row[degree]
  if w > 0.0 {
    p.scale(1.0 / w)
  } else {
    p
  }
}

///|
fn segment_distance(
  p : @values.Vec3,
  a : @values.Vec3,
  b : @values.Vec3,
) -> Double {
  let d = b - a
  let l = d.dot(d)
  let t = if l > 0.0 { fmin(fmax((p - a).dot(d) / l, 0.0), 1.0) } else { 0.0 }
  (p - (a + d.scale(t))).len()
}

///|
/// No more than `edge_distance`, quickly: how far `p` is from a box or ball that holds the whole
/// curve, a little less for the rounding of either; 0 where nothing is known.
fn edge_reach(curve : @brep.Curve, p : @values.Vec3) -> Double {
  let inf = @double.infinity
  let mut lo = @values.vec3(inf, inf, inf)
  let mut hi = -lo
  let mut whole = true
  let add = (q : @values.Vec3) => {
    whole = whole && (q.x + q.y + q.z).is_finite()
    lo = @values.vec3(fmin(lo.x, q.x), fmin(lo.y, q.y), fmin(lo.z, q.z))
    hi = @values.vec3(fmax(hi.x, q.x), fmax(hi.y, q.y), fmax(hi.z, q.z))
  }
  let ball = (f : @brep.Frame, r : Double) => {
    let r = @values.vec3(r, r, r).scale(1.001)
    add(f.origin - r)
    add(f.origin + r)
  }
  match curve {
    Circle(frame~, radius~) => ball(frame, radius.abs())
    Ellipse(frame~, radii~) => ball(frame, radii.0.abs() + radii.1.abs())
    Spline(knots~, points~) => {
      guard is_spline(knots, points.length()) else { return 0.0 }
      for q in points {
        add(q)
      }
    }
    RationalSpline(knots~, homogeneous~) => {
      guard is_spline(knots, homogeneous.length()) else { return 0.0 }
      for h in homogeneous {
        guard h.w > 0.0 else { return 0.0 }
        add(@values.vec3(h.x, h.y, h.z).scale(1.0 / h.w))
      }
    }
    SurfaceIntersection(leader~, ..) => return edge_reach(leader, p)
    _ => return 0.0
  }
  guard whole else { return 0.0 }
  let out = (x : Double, a : Double, b : Double) => {
    fmax(fmax(a - x, x - b), 0.0)
  }
  let far = @values.vec3(
    out(p.x, lo.x, hi.x),
    out(p.y, lo.y, hi.y),
    out(p.z, lo.z, hi.z),
  ).len()
  let size = lo.len() + hi.len() + p.len()
  fmax(far - 1.0e-9 * size, 0.0)
}

///|
fn is_spline(knots : Array[Double], n : Int32) -> Bool {
  let degree = knots.length() - n - 1
  degree >= 1 && n > degree
}

///|
/// How far `p` is from an edge: exactly for a straight one, by a fine polyline and a search
/// around its nearest point for others.
fn edge_distance(edge : @brep.Edge, p : @values.Vec3) -> Double {
  let (t0, t1) = edge.interval
  if edge.curve is Line(..) {
    return segment_distance(p, curve_point(edge, t0), curve_point(edge, t1))
  }
  (nearest_on_edge(edge, p) - p).len()
}

///|
/// The point of an edge nearest `p`, as `edge_distance` finds it.
fn nearest_on_edge(edge : @brep.Edge, p : @values.Vec3) -> @values.Vec3 {
  let (t0, t1) = edge.interval
  if edge.curve is Line(..) {
    let a = curve_point(edge, t0)
    let along = curve_point(edge, t1) - a
    let l = along.dot(along)
    return if l > 0.0 {
      a + along.scale(fmin(fmax((p - a).dot(along) / l, 0.0), 1.0))
    } else {
      a
    }
  }
  let steps = 128
  let step = (t1 - t0) / steps.to_double()
  let mut best = @double.infinity
  let mut at = t0
  for k in 0..<=steps {
    let t = t0 + step * k.to_double()
    let d = (curve_point(edge, t) - p).len()
    if d < best {
      best = d
      at = t
    }
  }
  // Thirds around the nearest sample.
  let mut lo = fmax(at - step.abs(), fmin(t0, t1))
  let mut hi = fmin(at + step.abs(), fmax(t0, t1))
  for _ in 0..<60 {
    let third = (hi - lo) / 3.0
    let a = lo + third
    let b = hi - third
    if (curve_point(edge, a) - p).len() < (curve_point(edge, b) - p).len() {
      hi = b
    } else {
      lo = a
    }
  }
  let last = curve_point(edge, (lo + hi) * 0.5)
  if (last - p).len() < best {
    last
  } else {
    curve_point(edge, at)
  }
}

///|
/// The length of the diagonal of the body's box. Exact but for spheres, tori and free
/// surfaces that bulge past their edges.
fn exact_size(brep : @brep.Brep) -> Double {
  let box = curve_box(brep)
  if box.lo.x > box.hi.x {
    0.0
  } else {
    box.size()
  }
}

///|
/// The box of a body's edges, and of its whole spheres.
fn curve_box(brep : @brep.Brep) -> Box {
  let inf = @double.infinity
  let mut lo = @values.vec3(inf, inf, inf)
  let mut hi = -lo
  let add = (p : @values.Vec3) => {
    lo = @values.vec3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
    hi = @values.vec3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
  }
  for v in brep.vertices {
    add(v.point)
  }
  for e in brep.edges {
    if e.curve is Line(..) {
      continue
    }
    let (t0, t1) = e.interval
    for k in 0..<=64 {
      add(curve_point(e, t0 + (t1 - t0) * (k.to_double() / 64.0)))
    }
  }
  for f in brep.faces {
    if f.surface is Sphere(frame~, radius~) {
      let r = @values.vec3(radius, radius, radius)
      add(frame.origin - r)
      add(frame.origin + r)
    }
  }
  { lo, hi, }
}
