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
  /// Where the wall runs smoothly into this face, the one the wall goes on in, and the seam
  /// between them: the blend then ends where the wall does, and what of it is past this face is
  /// cut off on this side of there.
  next : (Int32, DEdge)?
}

///|
fn EndFace::within(self : EndFace) -> Bool {
  self.next is Some(_)
}

///|
/// How far a place is off the face, on the side where `p` is.
fn EndFace::beyond(
  self : EndFace,
  p : @values.Vec3,
) -> ((@values.Vec3) -> Double raise DressError) raise DressError {
  let size = self.slope_at(p).len()
  let size = if (self.off)(p) < 0.0 { -size } else { size }
  guard size.abs() > 1.0e-6 else {
    raise NotCovered("a blend that ends at a curved face")
  }
  q => (self.off)(q) / size
}

///|
/// Which way, and how fast, a place gets off the face.
fn EndFace::slope_at(
  self : EndFace,
  p : @values.Vec3,
) -> @values.Vec3 raise DressError {
  let h = 1.0e-4
  let slope = (d : @values.Vec3) => {
    ((self.off)(p + d.scale(h)) - (self.off)(p - d.scale(h))) / (2.0 * h)
  }
  v3(
    slope(v3(1.0, 0.0, 0.0)),
    slope(v3(0.0, 1.0, 0.0)),
    slope(v3(0.0, 0.0, 1.0)),
  )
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
    Spline(..) | RationalSpline(..) => f.off_free()
    _ => raise NotCovered("a blend that ends at a curved face")
  }
  {
    face,
    off,
    domain: f.domain,
    next: None,
    wall: if f.surface is Plane(..) {
      None
    } else {
      Some(f.wider().wall())
    },
  }
}

///|
/// How far a place near a free surface is off it, by the nearest place on the surface, itself
/// sought from the nearest of places all over the face.
fn DFace::off_free(
  self : DFace,
) -> ((@values.Vec3) -> Double raise DressError) raise DressError {
  let wall = self.wider().wall()
  let ((u0, u1), (v0, v1)) = self.domain
  let places : Array[(@values.Vec2, @values.Vec3)] = []
  for i in 0..<=16 {
    for j in 0..<=16 {
      let uv = v2(
        u0 + (u1 - u0) * i.to_double() / 16.0,
        v0 + (v1 - v0) * j.to_double() / 16.0,
      )
      places.push((uv, wall.at(uv).0))
    }
  }
  p => {
    let mut best = v2(u0, v0)
    let mut far = @double.infinity
    for place in places {
      let d = (place.1 - p).len()
      if d < far {
        far = d
        best = place.0
      }
    }
    let (q, su, sv) = wall.at(wall.foot_near(p, best))
    (p - q).dot(unit_of(su.cross(sv)))
  }
}

///|
/// A curve of [0, 1] on the wall by the wall's parameters; `near`: a place on it by the curve's
/// start, or by its middle where `inside`, in `domain`; `kinks`: where the curve isn't smooth;
/// `short`: these may be near each other; `turning`: one that starts beside the seam may be
/// counted from the seam's other side.
fn Wall::trace(
  self : Wall,
  domain : ((Double, Double), (Double, Double)),
  curve : (Double) -> @values.Vec3 raise DressError,
  near : @values.Vec3,
  inside~ : Bool = false,
  kinks~ : Array[Double] = [],
  pieces~ : Int32 = LEVEL_PIECES,
  short~ : Bool = false,
  turning~ : Bool = false,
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
  let turned = (value : (@values.Vec2) -> Double, r : (Double, Double)) => {
    let mut low = @double.infinity
    let mut high = -@double.infinity
    for uv in known {
      low = fmin(low, value(uv))
      high = fmax(high, value(uv))
    }
    if low >= r.0 - 1.0e-9 && high <= r.1 + 1.0e-9 {
      return 0.0
    }
    let turn = r.1 - r.0
    ((0.5 * (low + high) - r.0) / turn).floor() * turn
  }
  let back = v2(
    if turning && self.round_u {
      turned(uv => uv.x, self.u)
    } else {
      0.0
    },
    if turning && self.round_v {
      turned(uv => uv.y, self.v)
    } else {
      0.0
    },
  )
  if back.x != 0.0 || back.y != 0.0 {
    for i, uv in known {
      known[i] = v2(uv.x - back.x, uv.y - back.y)
    }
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
  let near = if short { 2.0e-4 } else { 1.0e-6 }
  for b in breaks {
    if b > at(apart, apart.length() - 1) + near && b < 1.0 - near {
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
    short~,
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
  if self.nurbs is None && self.surface is (Spline(..) | RationalSpline(..)) {
    guard surface_beyond(self.surface, 0.25 * (u1 - u0)) is Some(wide) &&
      surface_beyond(turned_over(wide), 0.25 * (v1 - v0)) is Some(wide) else {
      raise NotCovered("a curved face that has to grow")
    }
    return { ..self, surface: turned_over(wide), }
  }
  let wall = self.wall()
  let more = (r : (Double, Double), closed : Bool) => {
    let d = if closed { 0.0 } else { 0.25 * (r.1 - r.0) }
    (r.0 - d, r.1 + d)
  }
  self.over_domain(more((u0, u1), wall.round_u), more((v0, v1), wall.round_v))
}

///|
/// The curve on this face of an edge that was cut back, or runs on past what the face had of it;
/// `old`: that curve before; `short`: also one of which little is new.
fn DFace::recut_use(
  self : DFace,
  old : @brep.Curve2,
  e : DEdge,
  short~ : Bool = false,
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
  // (its slope is even across its own breaks: one next to an end or to another can go)
  let near = if short { 2.0e-3 } else { 1.0e-6 }
  let kinks : Array[Double] = []
  for k in own {
    let x = (k - t0) / (t1 - t0)
    if x > near &&
      x < 1.0 - near &&
      (!short || x - kinks.last().unwrap_or(0.0) > near) {
      kinks.push(x)
    }
  }
  let laid = self
    .wider()
    .wall()
    .trace(
      self.domain,
      place,
      place(0.5),
      inside=true,
      // (it may run most of the way round the wall)
      pieces=4 * LEVEL_PIECES,
      kinks~,
      short~,
      turning=short,
    ) catch {
      // where the wall's own pieces meet close to an end of the edge
      NotCovered(why) if !short && why.contains("too short to fit") =>
        return self.recut_use(old, e, short=true)
      e => raise e
    }
  guard laid is Spline(knots~, points~) else {
    raise Broken("a trace of another kind")
  }
  Spline(
    knots=knots.map(x => if x == 1.0 { t1 } else { t0 + (t1 - t0) * x }),
    points~,
  )
}

///|
/// The face a blend ends on where a fourth one meets there: `rest`: the other edges at its end,
/// the vertex `v`. The wall, the face it goes on in and the one the blend ends on all run into
/// each other smoothly there, so that the blend's contact ends on the seam between the first two.
fn Draft::smooth_end(
  self : Draft,
  canal : Canal,
  v : Int32,
  rest : Array[Int32],
) -> EndFace raise DressError {
  let unlike = NotCovered("a blend that ends where other than three faces meet")
  guard rest.length() == 3 else { raise unlike }
  // the face beside `face` over the one edge here that both have
  let over = (face : Int32) => {
    let found : Array[(Int32, Int32)] = []
    for edge in rest {
      let (f, g) = self.edge_faces(edge)
      if f == face && g != face {
        found.push((g, edge))
      } else if g == face && f != face {
        found.push((f, edge))
      }
    }
    match found {
      [f] => Some(f)
      _ => None
    }
  }
  guard over(canal.flat) is Some((end, _)) &&
    over(canal.wall) is Some((next, seam)) else {
    raise unlike
  }
  guard end != next &&
    end != canal.wall &&
    next != canal.flat &&
    rest
    .iter()
    .any(edge => {
      let (f, g) = self.edge_faces(edge) catch { _ => return false }
      (f, g) == (end, next) || (f, g) == (next, end)
    }) else {
    raise unlike
  }
  let stop = self.end_face(end)
  guard self.runs_into(canal, v, stop) else { raise unlike }
  { ..stop, next: Some((next, at(self.edges, seam))), }
}

///|
/// Whether the wall runs smoothly into the face at the blend's end, the vertex `v`: the way off
/// that face is the wall's normal.
fn Draft::runs_into(
  self : Draft,
  canal : Canal,
  v : Int32,
  stop : EndFace,
) -> Bool raise DressError {
  let p = at(self.vertices, v).point
  let (a, _) = at(self.edges, canal.edge).ends
  let k = canal.station(if a == v { 0.0 } else { 1.0 })
  let (_, _, _, normal) = canal.wall_at(k.along, k.across_e)
  unit_of(stop.slope_at(p)).cross(normal).len() < 1.0e-6
}

///|
/// How far a place is past a circle or a line on a surface, square to it along the surface:
/// `normal` the surface's at `p`, a place on the curve; more than 0 on the side `way` points to.
/// None for another curve.
fn DEdge::past(
  self : DEdge,
  p : @values.Vec3,
  normal : @values.Vec3,
  way : @values.Vec3,
) -> ((@values.Vec3) -> Double raise DressError)? raise DressError {
  match self.curve {
    Circle(frame~, radius~) => {
      let axis = frame.x_axis.cross(frame.y_axis)
      let out = (p : @values.Vec3) => {
        let w = p - frame.origin
        unit_of(w - axis.scale(w.dot(axis)))
      }
      // square to both the normal and the circle, in the plane through the axis
      let square = normal.cross(axis.cross(out(p)))
      let square = if square.dot(way) < 0.0 { -square } else { square }
      let (r, z) = (square.dot(out(p)), square.dot(axis))
      Some(q => {
        let w = q - frame.origin
        let up = w.dot(axis)
        ((w - axis.scale(up)).len() - radius) * r + up * z
      })
    }
    Line(..) => {
      let (_, along) = curve_at(self.curve, self.interval.0)
      let square = unit_of(normal.cross(along))
      let square = if square.dot(way) < 0.0 { -square } else { square }
      Some(q => (q - p).dot(square))
    }
    _ => None
  }
}
