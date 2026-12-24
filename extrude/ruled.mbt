// Ported from solidcore-kernel/src/surface/surf_of_extrusion/p1.rs and
// nurbs/b_spline_surface/p2.rs (`create_iso_parametric_curve`): the walls over free-form
// curves.

///|
/// The surface a curve sweeps along `dir`: its u is the curve's parameter, its v the
/// height.
priv struct Ruled {
  curve : Nurb
  dir : Vec3
  v : Span
  /// The control points at the top.
  high : Array[HPoint]
  /// The curve in nearly straight stretches, to look for feet in.
  leaves : Array[Reach]
  swapped : Bool
}

///|
fn Ruled::new(curve : Nurb, dir : Vec3, height : Double) -> Ruled {
  let (low, high) = (dir.scale(0.0), dir.scale(height))
  let lifted = (by : Vec3) => {
    curve.points.map(q => {
      let p = euclid(q, curve.rational) + by
      if curve.rational {
        weighted(p, q.w)
      } else {
        { x: p.x, y: p.y, z: p.z, w: 1.0, }
      }
    })
  }
  let top = lifted(high)
  let curve = { ..curve, points: lifted(low), }
  {
    curve,
    leaves: curve.reaches(),
    dir,
    v: { lo: 0.0, hi: height, },
    high: top,
    swapped: false,
  }
}

///|
/// The curve at the top.
fn Ruled::top(self : Ruled) -> Nurb {
  { ..self.curve, points: self.high, }
}

///|
/// The straight side at the first or the last u.
fn Ruled::side(self : Ruled, last : Bool) -> Nurb {
  let i = if last { self.high.length() - 1 } else { 0 }
  {
    ..self.curve,
    degree: 1,
    knots: [self.v.lo, self.v.lo, self.v.hi, self.v.hi],
    points: [self.curve.point(i), self.high[i]],
  }
}

///|
/// Whether the curve ends where it starts.
fn Ruled::closed(self : Ruled) -> Bool {
  distance(self.curve.first(), self.curve.last()) < BODY_TOL
}

///|
/// The point at (u, v) of the NURBS surface.
fn Ruled::eval(self : Ruled, u : Double, v : Double) -> Vec3 {
  let (span, a) = basis(self.curve.knots, self.curve.degree, u)
  let (_, b) = basis([self.v.lo, self.v.lo, self.v.hi, self.v.hi], 1, v)
  let mut x = 0.0
  let mut y = 0.0
  let mut z = 0.0
  let mut w = 0.0
  for j, row in [self.curve.points, self.high] {
    for i, n in a {
      guard row.get(span - self.curve.degree + i) is Some(q) else { continue }
      let k = n * b[j]
      x += k * q.x
      y += k * q.y
      z += k * q.z
      w += k * q.w
    }
  }
  if self.curve.rational {
    { x: x / w, y: y / w, z: z / w, }
  } else {
    { x, y, z, }
  }
}

///|
/// A stretch of a curve that turns little, with its control points.
priv struct Leaf {
  span : Span
  points : Array[HPoint]
}

///|
/// A stretch as `nearest` looks at it.
priv struct Reach {
  span : Span
  /// The box of its control points.
  hull : Bounds
  ends : (Vec3, Vec3)
}

///|
fn Nurb::reaches(self : Nurb) -> Array[Reach] {
  self
  .leaves()
  .map(leaf => {
    span: leaf.span,
    hull: Bounds::of(leaf.points.map(q => divided(q, self.rational))),
    ends: (self.eval(leaf.span.lo), self.eval(leaf.span.hi)),
  })
}

///|
/// The curve in stretches that turn by no more than 15 degrees each and stay near their
/// chords (`tessellate`).
fn Nurb::leaves(self : Nurb) -> Array[Leaf] {
  let p = self.degree
  let count = (self.points.length() - 1) / p
  let span = self.span()
  let mut length = 0.0
  for i in 1..<6 {
    let from = self.eval(span.at((i - 1).to_double() / 5.0))
    length += distance(from, self.eval(span.at(i.to_double() / 5.0)))
  }
  let high = length / fmin(250.0, 30.0 * (self.knots.length() - 1).to_double())
  let out = []
  for i in 0..<count {
    let whole : Leaf = {
      span: {
        lo: at(self.knots, i * p + 1),
        hi: at(self.knots, (i + 1) * p + 1),
      },
      points: Array::makei(p + 1, k => self.point(i * p + k)),
    }
    let stack = [whole]
    while stack.pop() is Some(leaf) {
      let length = leaf.span.length()
      if length < 2.0e-4 * span.length() ||
        length < 1.0e-6 ||
        leaf.flat(self.rational, high) {
        out.push(leaf)
        continue
      }
      let (left, right) = halved(leaf.points)
      let mid = leaf.span.at(0.5)
      stack.push({ span: { lo: mid, hi: leaf.span.hi, }, points: right, })
      stack.push({ span: { lo: leaf.span.lo, hi: mid, }, points: left, })
    }
  }
  out
}

///|
fn Leaf::flat(self : Leaf, rational : Bool, high : Double) -> Bool {
  let points = self.points.map(q => divided(q, rational))
  guard points is [first, .., last] else { return true }
  let chord = last - first
  let long = chord.dot(chord)
  let mut turn = 0.0
  let mut before : Vec3? = None
  for i in 1..<points.length() {
    let foot = if long > 1.0e-24 {
      along(first, (points[i] - first).dot(chord) / long, chord)
    } else {
      first
    }
    if distance(foot, points[i]) > high {
      return false
    }
    guard @geom.vector_unit(points[i] - points[i - 1]) is Some(step) else {
      continue
    }
    if before is Some(b) {
      turn += @det.acos(fmax(-1.0, fmin(1.0, b.dot(step))))
    }
    before = Some(step)
  }
  turn <= 15.0 * PI / 180.0
}

///|
/// The parameter of the curve's point nearest to `p`, found stretch by stretch from the
/// foot on the chord, the middle and the ends (`global_point_solve`).
fn Nurb::nearest(self : Nurb, leaves : Array[Reach], p : Vec3) -> Double {
  let mut best = self.span().lo
  let mut far = @double.infinity
  for leaf in leaves {
    if leaf.hull.distance(p) > far + 1.0e-7 {
      continue
    }
    let (a, b) = leaf.ends
    let long = (b - a).dot(b - a)
    let t = if long > 1.0e-24 {
      fmax(0.0, fmin(1.0, (p - a).dot(b - a) / long))
    } else {
      0.0
    }
    let mut last : (Double, Double)? = None
    for guess in [t, 0.5, 0.0, 1.0] {
      let u = self.foot_from(leaf.span, p, leaf.span.at(guess))
      let d = distance(self.eval(u), p)
      // the same foot found again from another start isn't looked at
      if last is Some((v, e)) &&
        (u - v).abs() <= EFF_ZERO &&
        (d - e).abs() <= EFF_ZERO {
        continue
      }
      last = Some((u, d))
      if d < far {
        best = u
        far = d
      }
    }
  }
  best
}

///|
/// Newton's steps along `span` from `guess` to the foot of `p`, ended where the point is
/// within 1e-12 of the curve or square to it (`local_point_solve`).
fn Nurb::foot_from(
  self : Nurb,
  span : Span,
  p : Vec3,
  guess : Double,
) -> Double {
  let mut t = guess
  let mut hits = 0
  let mut scale = 0.0
  for _ in 0..<100 {
    let d = self.derivs(t, 2)
    if scale == 0.0 {
      scale = 1.0
      while @geom.vector_length(d[1]) / scale > 100.0 && scale < 1.0e300 {
        scale *= 10.0
      }
    }
    let off = (d[0] - p).over(scale)
    let (speed, bend) = (d[1].over(scale), d[2].over(scale))
    let (gap, square) = (off.dot(off), speed.dot(speed))
    let slope = off.dot(speed)
    if !(square >= 1.0e-24) ||
      gap < 1.0e-24 ||
      slope.abs() < EFF_ZERO ||
      slope * slope / (gap * square) < 1.0e-24 {
      break
    }
    let full = square + off.dot(bend)
    let cos = slope * slope / (gap * square)
    let rate = if full > 0.0 && cos < 0.05 * 0.05 {
      fmax(full, cos.sqrt() * square)
    } else {
      square + fmax(off.dot(bend), -square * 0.95)
    }
    let mut step = -slope / rate
    let limit = span.length() * 0.08 + EFF_ZERO
    if step.abs() > limit {
      step = if step < 0.0 { -limit * 0.99 } else { limit * 0.99 }
    }
    let next = t + step
    t = span.clamp(next)
    if t == next {
      hits = 0
    } else {
      hits += 1
      if hits > 2 {
        break
      }
    }
  }
  t
}

///|
/// The nearest point of the surface to `p`: u, v and the distance.
fn Ruled::foot(self : Ruled, p : Vec3) -> (Double, Double, Double) {
  let line = self.dir.scale(self.v.length())
  let long = @geom.vector_length_squared(line)
  let origin = self.curve.first()
  let param = fmax(0.0, fmin(1.0, (p - origin).dot(line) / long))
  let v = self.v.at(param)
  let on_plane = along(p, (origin - p).dot(line) / long, line)
  let u = self.curve.nearest(self.leaves, on_plane)
  (u, v, distance(self.eval(u, v), p))
}

///|
/// The derivatives along u and v.
fn Ruled::partials(self : Ruled, u : Double) -> (Vec3, Vec3) {
  (self.curve.derivs(u, 1)[1], self.dir)
}

///|
/// The (u, v) line of an edge along or across the sweep.
fn Ruled::drop_curve(self : Ruled, c : EdgeCurve) -> Nurb? {
  let (point, _) = c.start_speed()
  let (u, v, _) = self.foot(point)
  iso_trim(
    c,
    (u, v),
    (u, _) => self.partials(u),
    self.curve.span(),
    self.v,
    self.closed(),
  )
}

///|
fn Bounds::distance(self : Bounds, p : Vec3) -> Double {
  let off = (a : Double, lo : Double, hi : Double) => {
    fmax(0.0, fmax(lo - a, a - hi))
  }
  @geom.vector_length({
    x: off(p.x, self.min.x, self.max.x),
    y: off(p.y, self.min.y, self.max.y),
    z: off(p.z, self.min.z, self.max.z),
  })
}
