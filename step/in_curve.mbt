// New in this port: a file's curves as the record's, and where a point is along one. The
// original does this in solidcore/crates/solidcore-step/src/{topology,assembly}.rs.

///|
/// The rational quadratic arcs of a conic `center + cos a · x + sin a · y` from the angle `lo`
/// to `hi`, none more than a quarter turn. The parameter is the angle where two arcs meet.
fn conic_arcs(
  center : Vec3,
  x : Vec3,
  y : Vec3,
  lo : Double,
  hi : Double,
) -> (Array[Double], Array[HPoint]) {
  let arcs = Arcs::over(lo, hi)
  let points = []
  let c = @det.cos(0.5 * arcs.step)
  for k in 0..<(2 * arcs.count + 1) {
    let (sin, cos) = @det.sin_cos(lo + 0.5 * arcs.step * k.to_double())
    let r = x.scale(cos) + y.scale(sin)
    points.push(
      if k % 2 == 0 {
        hpoint(center + r, 1.0)
      } else {
        hpoint(center + r.scale(1.0 / c), c)
      },
    )
  }
  (arcs.knots(), points)
}

///|
/// Equal arcs of at most a quarter turn, each a rational quadratic, over a range of angles.
priv struct Arcs {
  lo : Double
  hi : Double
  step : Double
  count : Int32
}

///|
fn Arcs::over(lo : Double, hi : Double) -> Arcs {
  let n = ((hi - lo) / FRAC_PI_2 - 1.0e-9).ceil().to_int()
  let count = if n < 1 { 1 } else { n }
  { lo, hi, step: (hi - lo) / count.to_double(), count, }
}

///|
/// Where arc `k` starts.
fn Arcs::joint(self : Arcs, k : Int32) -> Double {
  if k <= 0 {
    self.lo
  } else if k >= self.count {
    self.hi
  } else {
    self.lo + self.step * k.to_double()
  }
}

///|
/// The knots of the arcs, whose parameters are the angles of their ends.
fn Arcs::knots(self : Arcs) -> Array[Double] {
  let out = [self.lo]
  for k in 0..<(self.count + 1) {
    out.push(self.joint(k))
    out.push(self.joint(k))
  }
  out.push(self.hi)
  out
}

///|
/// The parameter at an angle. Along an arc that turns by `2f` from its start, the angle `a`
/// is at `tan(a/2) / (sin f + tan(a/2)·(1 - cos f))` of its span.
fn Arcs::param(self : Arcs, angle : Double) -> Double {
  // (past the ends as far as the angle is)
  if angle <= self.lo || angle >= self.hi {
    return angle
  }
  let mut k = ((angle - self.lo) / self.step).floor().to_int()
  if k >= self.count {
    k = self.count - 1
  }
  let (from, to) = (self.joint(k), self.joint(k + 1))
  let t = @det.tan(0.5 * fmax(0.0, angle - from))
  let (s, c) = @det.sin_cos(0.5 * self.step)
  let f = t / (s + t * (1.0 - c))
  if f <= 0.0 {
    from
  } else if f >= 1.0 {
    to
  } else {
    from + f * (to - from)
  }
}

///|
/// An edge being read.
priv struct Rim {
  curve : @brep.Curve
  nurbs : @brep.Curve?
  interval : (Double, Double)
  ends : (Int32, Int32)
  mut tolerance : Double
  eval : CurveEval
  /// The knots of the curve the interval is on, or none.
  knots : Array[Double]
  /// The file's own curves in the parameters of its surfaces, by surface.
  given : Array[(Int64, SplineCurve)]
}

///|
fn Rim::point(self : Rim, t : Double) -> Vec3 raise StepError {
  match self.eval.point(t) {
    Some(p) => p
    None => raise Refused("an edge's curve has no point at a parameter of it")
  }
}

///|
/// The parameters between which the rim is one smooth piece, its ends first and last.
fn Rim::breaks(self : Rim) -> Array[Double] {
  let (lo, hi) = self.interval
  let out = [lo]
  for k in self.knots {
    if k > out[out.length() - 1] && k < hi {
      out.push(k)
    }
  }
  out.push(hi)
  out
}

///|
/// The middle of the box round some points and its half diagonal.
fn extent(points : Array[Vec3]) -> (Vec3, Double) {
  let mut lo = @values.vec3(inf, inf, inf)
  let mut hi = -lo
  for p in points {
    lo = @values.vec3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
    hi = @values.vec3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
  }
  if points.is_empty() {
    (@values.vec3_zero, 0.0)
  } else {
    ((lo + hi).scale(0.5), 0.5 * lo.dist(hi))
  }
}

///|
/// The parameter in `range` where a curve is nearest to `p`.
fn nearest_on(
  curve : CurveEval,
  range : (Double, Double),
  knots : Array[Double],
  p : Vec3,
) -> (Double, Double) {
  let ts = samples_of(knots, range, if knots.length() > 400 { 4 } else { 16 })
  let off = (t : Double) => {
    match curve.point(t) {
      Some(q) => q.dist(p)
      None => inf
    }
  }
  // The few nearest samples, each refined.
  let found : Array[(Double, Int32)] = []
  let ds = ts.map(off)
  for i, d in ds {
    let left = if i > 0 { ds[i - 1] } else { inf }
    let right = if i + 1 < ds.length() { ds[i + 1] } else { inf }
    if d <= left && d <= right {
      found.push((d, i))
    }
  }
  found.sort_by((a, b) => a.0.compare(b.0))
  let mut best = (range.0, inf)
  for k in 0..<(if found.length() < 4 { found.length() } else { 4 }) {
    let i = found[k].1
    let lo = ts[if i > 0 { i - 1 } else { 0 }]
    let hi = ts[if i + 1 < ts.length() { i + 1 } else { i }]
    // Newton on the square of the distance (without the curvature term), kept in the
    // bracket.
    let mut t = ts[i]
    let mut d = ds[i]
    for _ in 0..<60 {
      guard curve.derivs(t) is Some((q, dq)) else { break }
      let along = dq.dot(dq)
      if !(along > 0.0) {
        break
      }
      let mut step = (p - q).dot(dq) / along
      let mut moved = false
      for _ in 0..<30 {
        let next = fmin(hi, fmax(lo, t + step))
        let e = off(next)
        if e < d {
          moved = next != t
          t = next
          d = e
          break
        }
        step = 0.5 * step
      }
      if !moved {
        break
      }
    }
    if d < best.1 {
      best = (t, d)
    }
  }
  best
}

///|
/// A closed clamped spline that starts at `t` and runs once round: its knots go on past the
/// old end.
fn rotated_spline(
  knots : Array[Double],
  points : Array[HPoint],
  t : Double,
) -> (Array[Double], Array[HPoint]) raise StepError {
  let p = knots.length() - points.length() - 1
  let (lo, hi) = (knots[p], knots[points.length()])
  let cut = (from : Double, to : Double) => {
    @nurbs.segment(p, knots, points, from, to) catch {
      e => raise Refused("a closed curve that can't be cut: \{e.message()}")
    }
  }
  let (k0, a) = cut(t, hi)
  let (k1, b) = cut(lo, t)
  joined_splines(p, k0, a, k1, b, hi - lo)
}

///|
/// Two clamped splines run together, the second one's knots moved on by `shift` to start
/// where the first ends.
fn joined_splines(
  p : Int32,
  k0 : Array[Double],
  a : Array[HPoint],
  k1 : Array[Double],
  b : Array[HPoint],
  shift : Double,
) -> (Array[Double], Array[HPoint]) {
  // One weight where they meet.
  let f = a[a.length() - 1].w / b[0].w
  let end = k0[k0.length() - 1]
  let knots = k0[:k0.length() - 1].to_owned()
  for i in (p + 1)..<k1.length() {
    knots.push(fmax(end, k1[i] + shift))
  }
  let points = a.copy()
  for i in 1..<b.length() {
    points.push(b[i].scale(f))
  }
  (knots, points)
}

///|
/// The homogeneous points of a spline curve.
fn SplineCurve::homogeneous(self : SplineCurve) -> Array[HPoint] {
  self.points.mapi((i, p) => {
    hpoint(
      p,
      match self.weights {
        Some(w) => w[i]
        None => 1.0
      },
    )
  })
}

///|
/// A record's spline: a rational one only where its weights differ from 1.
fn record_curve(knots : Array[Double], points : Array[HPoint]) -> @brep.Curve {
  if points.iter().all(p => p.w == 1.0) {
    Spline(knots~, points=points.map(p => p.xyz()))
  } else {
    RationalSpline(knots~, homogeneous=points)
  }
}

///|
/// The conic of a circle or ellipse as centre and two radii.
fn conic_of(c : StepCurve) -> (Vec3, Vec3, Vec3)? {
  match c {
    Circle(at~, radius~) =>
      Some((at.origin, at.x.scale(radius), at.y().scale(radius)))
    Ellipse(at~, major~, minor~) =>
      Some((at.origin, at.x.scale(major), at.y().scale(minor)))
    _ => None
  }
}

///|
/// The whole curve as a spline, for one that has an end of its own.
fn whole_spline(c : StepCurve) -> (Array[Double], Array[HPoint])? {
  match c {
    Circle(..) | Ellipse(..) => {
      guard conic_of(c) is Some((o, x, y)) else { return None }
      Some(conic_arcs(o, x, y, 0.0, TAU))
    }
    Spline(s) => clamped_spline(s.knots, s.homogeneous())
    Polyline(p) => {
      let knots = [0.0]
      for i in 0..<p.length() {
        knots.push(i.to_double())
      }
      knots.push((p.length() - 1).to_double())
      Some((knots, p.map(q => hpoint(q, 1.0))))
    }
    _ => None
  }
}

///|
/// A spline with `degree + 1` equal knots at each end.
fn clamped_spline(
  knots : Array[Double],
  points : Array[HPoint],
) -> (Array[Double], Array[HPoint])? {
  let p = knots.length() - points.length() - 1
  if clamped_exactly(knots, p) {
    return Some((knots, points))
  }
  let cut = @nurbs.segment(p, knots, points, knots[p], knots[points.length()]) catch {
    _ => return None
  }
  Some(cut)
}

///|
/// The edge on curve `c` between two points of it, `along` when it runs from the first to the
/// second as the curve does. The edge itself runs as its curve does: the last value says
/// whether that is from the first point to the second. `closed` when the two are one vertex.
fn rim_on(
  c : StepCurve,
  points : (Vec3, Vec3),
  ends : (Int32, Int32),
  closed : Bool,
  along : Bool,
  tolerance : Double,
  given : Array[(Int64, SplineCurve)],
) -> (Rim, Bool) raise StepError {
  let (first, last) = if along { points } else { (points.1, points.0) }
  let made = (
    curve : @brep.Curve,
    nurbs : @brep.Curve?,
    interval : (Double, Double),
    knots : Array[Double],
    forward : Bool,
  ) => {
    let form = nurbs.unwrap_or(curve)
    (
      {
        curve,
        nurbs,
        interval,
        ends: if forward {
          ends
        } else {
          (ends.1, ends.0)
        },
        tolerance,
        eval: CurveEval::of(form),
        knots,
        given,
      },
      forward,
    )
  }
  match c {
    Line(origin~, direction~, ..) => {
      let at = (p : Vec3) => (p - origin).dot(direction)
      let (t0, t1) = (at(first), at(last))
      if closed || t0 == t1 {
        raise Refused("an edge on a line between two vertices at one point")
      }
      // The line goes from the lower end up, whatever the file says of the sense.
      let (lo, hi, forward) = if t0 < t1 {
        (t0, t1, along)
      } else {
        (t1, t0, !along)
      }
      let start = origin + direction.scale(lo)
      made(
        Line(start~, end=start + direction),
        None,
        (0.0, hi - lo),
        [],
        forward,
      )
    }
    Circle(..) | Ellipse(..) => {
      guard conic_of(c) is Some((o, x, y)) else {
        raise Refused("a conic without its axes")
      }
      let round = c is Circle(..)
      let at = (p : Vec3) => {
        let d = p - o
        let a = @det.atan2(d.dot(y) / y.dot(y), d.dot(x) / x.dot(x))
        if round {
          a
        } else {
          let near = nearest_on(Conic(o, x, y), (a - 0.5, a + 0.5), [], p)
          near.0
        }
      }
      let lo = at(first)
      let lo = if lo < 0.0 { lo + TAU } else { lo }
      let hi = if closed {
        lo + TAU
      } else {
        let hi = at(last)
        let hi = hi + TAU * ((lo - hi) / TAU).ceil()
        if hi <= lo {
          hi + TAU
        } else {
          hi
        }
      }
      if !(hi > lo) {
        raise Refused("an arc of no length")
      }
      let (knots, points) = conic_arcs(o, x, y, lo, hi)
      let frame = (at : Placement) => {
        ({ origin: at.origin, x_axis: at.x, y_axis: at.y(), } : @brep.Frame)
      }
      let curve : @brep.Curve = match c {
        Circle(at~, radius~) => Circle(frame=frame(at), radius~)
        Ellipse(at~, major~, minor~) =>
          Ellipse(frame=frame(at), radii=(major, minor))
        _ => raise Refused("a conic without its axes")
      }
      made(
        curve,
        Some(RationalSpline(knots~, homogeneous=points)),
        (lo, hi),
        knots,
        along,
      )
    }
    Hyperbola(at~, major~, minor~) => {
      // Between two of its points a branch is one rational quadratic, its middle weight the
      // cosh of half the span.
      let t = (p : Vec3) => {
        let s = (p - at.origin).dot(at.y()) / minor
        @det.ln(s + @det.sqrt(s * s + 1.0))
      }
      let (t0, t1) = (t(first), t(last))
      if closed || t0 == t1 || (t0 - t1).abs() > 40.0 {
        raise Refused("an arc of a hyperbola of no length, or too long")
      }
      let (lo, hi, forward) = if t0 < t1 {
        (t0, t1, along)
      } else {
        (t1, t0, !along)
      }
      let cosh = (t : Double) => 0.5 * (@det.exp(t) + @det.exp(-t))
      let sinh = (t : Double) => 0.5 * (@det.exp(t) - @det.exp(-t))
      let p = (t : Double, k : Double) => {
        at.origin +
        at.x.scale(major * cosh(t) * k) +
        at.y().scale(minor * sinh(t) * k)
      }
      let w = cosh(0.5 * (hi - lo))
      let knots = [lo, lo, lo, hi, hi, hi]
      made(
        RationalSpline(knots~, homogeneous=[
          hpoint(p(lo, 1.0), 1.0),
          hpoint(p(0.5 * (lo + hi), 1.0 / w), w),
          hpoint(p(hi, 1.0), 1.0),
        ]),
        None,
        (lo, hi),
        knots,
        forward,
      )
    }
    Parabola(at~, focal~) => {
      let t = (p : Vec3) => (p - at.origin).dot(at.y()) / (2.0 * focal)
      let (t0, t1) = (t(first), t(last))
      if closed || t0 == t1 {
        raise Refused("an arc of a parabola of no length")
      }
      let (lo, hi, forward) = if t0 < t1 {
        (t0, t1, along)
      } else {
        (t1, t0, !along)
      }
      let p = (a : Double, b : Double) => {
        at.origin + at.x.scale(focal * a * b) + at.y().scale(focal * (a + b))
      }
      let knots = [lo, lo, lo, hi, hi, hi]
      made(
        Spline(knots~, points=[p(lo, lo), p(lo, hi), p(hi, hi)]),
        None,
        (lo, hi),
        knots,
        forward,
      )
    }
    Spline(_) | Polyline(_) => {
      guard whole_spline(c) is Some((knots, points)) else {
        raise Refused("a B-spline curve that can't be clamped")
      }
      let n = points.length()
      let (lo, hi) = (knots[0], knots[knots.length() - 1])
      let end = (p : HPoint) => p.xyz().scale(1.0 / p.w)
      let (_, size) = extent(points.map(end))
      if !(size > 0.0) {
        raise Refused("a curve of no length")
      }
      // (a vertex this near the ends of a curve is at them)
      let snap = fmax(1.0e-9 * size, fmin(0.1 * tolerance, 1.0e-6))
      let ring = end(points[0]).dist(end(points[n - 1])) <=
        fmax(tolerance, 1.0e-9 * size)
      let eval = CurveEval::Spline(knots, points)
      let at = (p : Vec3, low : Bool) => {
        let (a, z) = (end(points[0]).dist(p), end(points[n - 1]).dist(p))
        if fmin(a, z) <= snap && (ring || (a <= snap) != (z <= snap)) {
          return if (if ring { low } else { a <= z }) { lo } else { hi }
        }
        nearest_on(eval, (lo, hi), knots, p).0
      }
      let whole = (
        knots : Array[Double],
        points : Array[HPoint],
        interval : (Double, Double),
        forward : Bool,
      ) => made(record_curve(knots, points), None, interval, knots, forward)
      if closed {
        if !ring {
          raise Refused("an edge back to its own vertex on an open curve")
        }
        let t = at(first, true)
        if t <= lo || t >= hi {
          return whole(knots, points, (lo, hi), along)
        }
        let (k, q) = rotated_spline(knots, points, t)
        return whole(k, q, (k[0], k[k.length() - 1]), along)
      }
      let (t0, t1) = (at(first, true), at(last, false))
      if t0 < t1 {
        return whole(knots, points, (t0, t1), along)
      }
      if t0 == t1 {
        raise Refused("two vertices at one point of an edge's curve")
      }
      if ring {
        // Through the point where the curve closes.
        let (k, q) = rotated_spline(knots, points, t0)
        return whole(k, q, (k[0], t1 + (hi - lo)), along)
      }
      whole(knots, points, (t1, t0), !along)
    }
  }
}
