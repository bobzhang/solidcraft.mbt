// New in this port, not ported: blends of `canal_build.mbt` that end on a face that isn't flat,
// a cylinder, a cone or a ball: the blend runs on to where it meets that surface.

///|
/// The face a blend ends on, and how far a place is off its surface.
priv struct EndFace {
  face : Int32
  off : (@values.Vec3) -> Double raise DressError
  /// The face's surface where it isn't flat.
  wall : Wall?
  domain : ((Double, Double), (Double, Double))
}

///|
fn Draft::end_face(self : Draft, face : Int32) -> EndFace raise DressError {
  let f = at(self.faces, face)
  let around = (frame : @brep.Frame, p : @values.Vec3, r : (Double) -> Double) => {
    let z = frame.x_axis.cross(frame.y_axis)
    let w = p - frame.origin
    let along = w.dot(z)
    (w - z.scale(along)).len() - r(along)
  }
  let off : (@values.Vec3) -> Double raise DressError = match f.surface {
    Plane(..) => {
      let (o, n) = self.flat_face(face)
      p => (p - o).dot(n)
    }
    Cylinder(frame~, radius~) => p => around(frame, p, _ => radius)
    Cone(frame~, radius_at_origin~, half_angle~) => {
      let slope = @det.sin(half_angle) / @det.cos(half_angle)
      p => around(frame, p, v => radius_at_origin + v * slope)
    }
    Sphere(frame~, radius~) => p => (p - frame.origin).len() - radius
    _ => raise NotCovered("a blend that ends at a curved face")
  }
  {
    face,
    off,
    domain: f.domain,
    wall: if f.surface is Plane(..) {
      None
    } else {
      Some(f.wider().wall())
    },
  }
}

///|
/// A curve of [0, 1] on the wall by the wall's parameters; `near`: a place on it by the curve's
/// start, or by its middle where `inside`, in `domain`; `kinks`: where the curve isn't smooth.
fn Wall::trace(
  self : Wall,
  domain : ((Double, Double), (Double, Double)),
  curve : (Double) -> @values.Vec3 raise DressError,
  near : @values.Vec3,
  inside~ : Bool = false,
  kinks~ : Array[Double] = [],
  pieces~ : Int32 = LEVEL_PIECES,
) -> @brep.Curve2 raise DressError {
  let ((u0, u1), (v0, v1)) = domain
  // the nearest of places all over the wall
  let mut best = v2(u0, v0)
  let mut far = @double.infinity
  for i in 0..<=32 {
    for j in 0..<=32 {
      let uv = v2(
        u0 + (u1 - u0) * i.to_double() / 32.0,
        v0 + (v1 - v0) * j.to_double() / 32.0,
      )
      let d = (self.at(uv).0 - near).len()
      if d < far {
        far = d
        best = uv
      }
    }
  }
  let count = 64
  let step = (i : Int32) => curve(i.to_double() / count.to_double())
  let first = if inside { count / 2 } else { 0 }
  let known = Array::make(
    count + 1,
    self.foot_near(step(first), self.foot_near(near, best)),
  )
  for i in (first + 1)..<=count {
    known[i] = self.foot_near(step(i), at(known, i - 1))
  }
  for k in 1..<=first {
    known[first - k] = self.foot_near(step(first - k), at(known, first - k + 1))
  }
  let foot = (x : Double) => {
    let y = fmin(fmax(x, 0.0), 1.0) * count.to_double()
    let i = if y >= count.to_double() { count - 1 } else { y.to_int() }
    let (a, b) = (at(known, i), at(known, i + 1))
    let s = y - i.to_double()
    self.foot_near(curve(x), v2(a.x + (b.x - a.x) * s, a.y + (b.y - a.y) * s))
  }
  // where the surface's own pieces meet
  let breaks = kinks.copy()
  let (us, vs) = surface_breaks(self.surface)
  for side in [(us, true), (vs, false)] {
    let (knots, by_u) = side
    let value = (uv : @values.Vec2) => if by_u { uv.x } else { uv.y }
    for n, k in knots {
      if n == 0 || n == knots.length() - 1 {
        continue
      }
      for i in 0..<count {
        let a = value(at(known, i)) - k
        let b = value(at(known, i + 1)) - k
        if (a < 0.0) != (b < 0.0) {
          let mut lo = i.to_double() / count.to_double()
          let mut hi = (i + 1).to_double() / count.to_double()
          for _ in 0..<50 {
            let mid = 0.5 * (lo + hi)
            if (value(foot(mid)) - k < 0.0) == (a < 0.0) {
              lo = mid
            } else {
              hi = mid
            }
          }
          breaks.push(hi)
        }
      }
    }
  }
  breaks.sort()
  let ((u0, u1), (v0, v1)) = (self.u, self.v)
  for p in known {
    let slack = 1.0e-9
    guard (!self.round_u || (p.x >= u0 - slack && p.x <= u1 + slack)) &&
      (!self.round_v || (p.y >= v0 - slack && p.y <= v1 + slack)) else {
      raise NotCovered("a blend that ends across a wall's seam")
    }
  }
  let apart = [0.0]
  for b in breaks {
    if b > at(apart, apart.length() - 1) + 1.0e-6 && b < 1.0 - 1.0e-6 {
      apart.push(b)
    }
  }
  let breaks = apart[1:].to_owned()
  let (knots, points) = fitted(
    x => {
      let p = foot(x)
      v3(p.x, p.y, 0.0)
    },
    breaks~,
    pieces~,
  )
  Spline(knots~, points=points.map(p => v2(p.x, p.y)))
}

///|
/// Straight edges between flat faces, one run each, where none touches another.
fn Draft::lone_runs(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
) -> Array[Array[(Int32, Int32, Cut)]] raise DressError {
  let seen : Array[Int32] = []
  for c in cuts {
    let (a, b) = at(self.edges, c.1).ends
    guard a != b && !seen.contains(a) && !seen.contains(b) else {
      raise NotCovered(BETWEEN_CURVED)
    }
    seen.push(a)
    seen.push(b)
  }
  cuts.map(c => [c])
}

///|
/// A curved face's surface carried on some way past its ends, for what is traced there.
fn DFace::wider(self : DFace) -> DFace raise DressError {
  let ((u0, u1), (v0, v1)) = self.domain
  let wall = self.wall()
  let more = (r : (Double, Double), closed : Bool) => {
    let d = if closed { 0.0 } else { 0.25 * (r.1 - r.0) }
    (r.0 - d, r.1 + d)
  }
  self.over_domain(more((u0, u1), wall.round_u), more((v0, v1), wall.round_v))
}

///|
/// The curve on this face of an edge that was cut back, or runs on past what the face had of it;
/// `old`: that curve before.
fn DFace::recut_use(
  self : DFace,
  old : @brep.Curve2,
  e : DEdge,
) -> @brep.Curve2 raise DressError {
  let (t0, t1) = e.interval
  let knots = pcurve_breaks(old)
  let (k0, k1) = (at(knots, 0), at(knots, knots.length() - 1))
  if self.surface is Plane(..) {
    return plane_pcurve(self.surface, e)
  }
  if t0 >= k0 && t1 <= k1 {
    return recut(old, e.interval)
  }
  let curve = e.nurbs.unwrap_or(e.curve)
  let place = (x : Double) => curve_at(curve, t0 + (t1 - t0) * x).0
  let own = match curve {
    Spline(knots~, ..) | RationalSpline(knots~, ..) => distinct(knots)
    _ => []
  }
  guard self
    .wider()
    .wall()
    .trace(
      self.domain,
      place,
      place(0.5),
      inside=true,
      // (it may run most of the way round the wall)
      pieces=4 * LEVEL_PIECES,
      kinks=own
        .map(k => (k - t0) / (t1 - t0))
        .filter(x => x > 1.0e-6 && x < 1.0 - 1.0e-6),
    )
    is Spline(knots~, points~) else {
    raise Broken("a trace of another kind")
  }
  Spline(
    knots=knots.map(x => if x == 1.0 { t1 } else { t0 + (t1 - t0) * x }),
    points~,
  )
}
