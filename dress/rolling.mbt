// New in this port, not ported: a round along a closed chain of edges that run on into each other,
// each between any two faces (the upper edge of a chamfer round a drafted tray). The ball touches
// both faces everywhere; a section is its arc in the plane square to the edge, as the faces'
// normals there give it, so that pieces that meet share one.

///|
/// A face the ball rolls on, and which of its surface's parameters goes round.
priv struct Wall {
  face : DFace
  surface : @brep.Surface
  u : (Double, Double)
  v : (Double, Double)
  round_u : Bool
  round_v : Bool
}

///|
/// One edge of the chain, or a whole ring of them as one. Side `a` is on the left all along the
/// chain, as the shell sees it.
priv struct Rolling {
  /// The edge, or the ring's first.
  edge : Int32
  radius : Double
  a : Wall
  b : Wall
  faces : (Int32, Int32)
  convex : Bool
  /// The edges' curves, one after another from their start to their end.
  pieces : Array[(@brep.Curve, (Double, Double))]
  /// Of a ring its length, up to each of so many steps along each of its edges, else nothing; and
  /// where the round starts, of 0 to 1.
  lengths : Array[Double]
  shift : Double
  /// Sections from the middle on to both ends, near which others are sought: so a contact that
  /// ends at a wall's seam ends at the side of it that the edge does.
  marks : Array[(Double, Rolled)]
  /// Where a section has its ball: by the edge, square to it there; or by a cubic near the ball's
  /// way, over this part of the cubic, for an edge that bends too tightly for that.
  guide : (Array[@values.Vec3], (Double, Double))?
  /// Of an open chain: fitted in pieces that end where its edge's own do.
  in_open : Bool
  found : Map[Int64, Rolled]
}

///|
/// A section: on the edge, on the faces, the arc's middle control point and its weight; and the
/// parameters on the faces of the edge's place and of the contacts, counted on past a round
/// wall's seam.
priv struct Rolled {
  e : @values.Vec3
  p : @values.Vec3
  q : @values.Vec3
  m : @values.Vec3
  w : Double
  from : (@values.Vec2, @values.Vec2)
  on : (@values.Vec2, @values.Vec2)
}

///|
fn DFace::wall(self : DFace) -> Wall raise DressError {
  let surface = self.nurbs.unwrap_or(self.surface)
  let (us, vs) = surface_breaks(surface)
  let ends = (knots : Array[Double], domain : (Double, Double)) => {
    match (knots.get(0), knots.last()) {
      (Some(a), Some(b)) => (a, b)
      _ => domain
    }
  }
  let u = ends(us, self.domain.0)
  let v = ends(vs, self.domain.1)
  let is_round = (swapped : Bool) => {
    guard !(self.surface is Plane(..)) else { return false }
    let mut most = 0.0
    let mut apart = 0.0
    for k in 0..<5 {
      let x = (k.to_double() + 0.5) / 5.0
      let place = (y : Double) => {
        if swapped {
          surface_at(surface, u.0 + (u.1 - u.0) * x, v.0 + (v.1 - v.0) * y).0
        } else {
          surface_at(surface, u.0 + (u.1 - u.0) * y, v.0 + (v.1 - v.0) * x).0
        }
      }
      apart = fmax(apart, (place(0.0) - place(1.0)).len())
      most = fmax(most, (place(0.0) - place(0.5)).len())
    }
    apart < 1.0e-9 * (1.0 + most) && most > 1.0e-6
  }
  {
    face: self,
    surface,
    u,
    v,
    round_u: is_round(false),
    round_v: is_round(true),
  }
}

///|
/// The place of parameters counted on past the seam, and the surface's derivatives there.
fn Wall::at(
  self : Wall,
  uv : @values.Vec2,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise DressError {
  let home = (x : Double, r : (Double, Double), round : Bool) => {
    if round && (x < r.0 || x > r.1) {
      x - ((x - r.0) / (r.1 - r.0)).floor() * (r.1 - r.0)
    } else {
      x
    }
  }
  surface_at(
    self.surface,
    home(uv.x, self.u, self.round_u),
    home(uv.y, self.v, self.round_v),
  )
}

///|
/// The parameters of the place of a face's surface nearest to `p`, sought from `uv` on, by
/// Newton's steps: the surface's bend counts, since the ball may be as large as its radius.
fn Wall::foot_near(
  self : Wall,
  p : @values.Vec3,
  uv : @values.Vec2,
) -> @values.Vec2 raise DressError {
  if self.face.surface is Plane(origin~, u_axis~, v_axis~) {
    return on_plane(origin, u_axis, v_axis, p)
  }
  let (us, vs) = surface_breaks(self.surface)
  // from `from` on to `x`, half the way to the surface's end where that is past it: on a pole
  // there would be no way back
  let held = (
    from : Double,
    x : Double,
    knots : Array[Double],
    r : (Double, Double),
    round : Bool,
  ) => {
    if knots.is_empty() || round || (x > r.0 && x < r.1) {
      x
    } else {
      0.5 * (from + (if x <= r.0 { r.0 } else { r.1 }))
    }
  }
  let mut uv = uv
  let mut last = @double.infinity
  for _ in 0..<100 {
    let (s, su, sv) = self.at(uv)
    let r = p - s
    let (a, b, c) = (su.dot(su), su.dot(sv), sv.dot(sv))
    guard a * c - b * b > 1.0e-18 * (1.0 + a * c) else {
      raise NotCovered("a round over a wall's pole")
    }
    let (x, y) = (su.dot(r), sv.dot(r))
    // how the tangents turn, from the places a little to both sides
    let hu = 1.0e-4 * (self.u.1 - self.u.0)
    let hv = 1.0e-4 * (self.v.1 - self.v.0)
    let side = (du : Double, dv : Double) => {
      self.at(
        v2(
          held(uv.x, uv.x + du, us, self.u, self.round_u),
          held(uv.y, uv.y + dv, vs, self.v, self.round_v),
        ),
      )
    }
    let (_, u1, w1) = side(hu, 0.0)
    let (_, u0, w0) = side(-hu, 0.0)
    let (_, _, x1) = side(0.0, hv)
    let (_, _, x0) = side(0.0, -hv)
    let suu = (u1 - u0).scale(0.5 / hu)
    let suv = (w1 - w0).scale(0.5 / hu)
    let svv = (x1 - x0).scale(0.5 / hv)
    let (na, nb, nc) = (a - suu.dot(r), b - suv.dot(r), c - svv.dot(r))
    let bent = na * nc - nb * nb
    // (away from the nearest place the plain steps lead there)
    let (a, b, c, det) = if na > 0.0 && bent > 1.0e-6 * a * c {
      (na, nb, nc, bent)
    } else {
      (a, b, c, a * c - b * b)
    }
    let (du, dv) = ((c * x - b * y) / det, (a * y - b * x) / det)
    let next = v2(
      held(uv.x, uv.x + du, us, self.u, self.round_u),
      held(uv.y, uv.y + dv, vs, self.v, self.round_v),
    )
    let step = su.scale(next.x - uv.x) + sv.scale(next.y - uv.y)
    uv = next
    last = step.len()
    if last < 1.0e-14 * (1.0 + p.len()) {
      return uv
    }
  }
  // near the origin the wall's own points carry less than that: as near as it gets
  if last < 1.0e-12 * (1.0 + p.len()) {
    return uv
  }
  raise NotCovered("a round that its wall is too bent for")
}

///|
/// A place near the wall's surface brought onto it, one on it staying where it is: a smooth map
/// however the surface is parametrized. For surfaces without an axis, the nearest place, sought
/// from `uv` on.
fn Wall::onto(
  self : Wall,
  p : @values.Vec3,
  uv : @values.Vec2,
) -> @values.Vec3 raise DressError {
  // out from the axis to the radius `r` of a height
  let out = (frame : @brep.Frame, r : (Double) -> Double) => {
    let z = frame.x_axis.cross(frame.y_axis)
    let w = p - frame.origin
    let along = w.dot(z)
    let off = w - z.scale(along)
    guard off.len() > 1.0e-9 else {
      raise NotCovered("a round over a wall's pole")
    }
    frame.origin + z.scale(along) + off.scale(r(along) / off.len())
  }
  match self.face.surface {
    Cylinder(frame~, radius~) => out(frame, _ => radius)
    Cone(frame~, radius_at_origin~, half_angle~) => {
      let slope = @det.sin(half_angle) / @det.cos(half_angle)
      out(frame, v => radius_at_origin + v * slope)
    }
    Sphere(frame~, radius~) => {
      let off = p - frame.origin
      guard off.len() > 1.0e-9 else {
        raise NotCovered("a round over a wall's pole")
      }
      frame.origin + off.scale(radius / off.len())
    }
    _ => self.at(self.foot_near(p, uv)).0
  }
}

///|
/// A place of a face's surface and the normal out of the body.
fn Wall::outward(
  self : Wall,
  uv : @values.Vec2,
) -> (@values.Vec3, @values.Vec3) raise DressError {
  let (p, su, sv) = self.at(uv)
  let n = unit_of(su.cross(sv))
  (p, if self.face.forward { n } else { -n })
}

///|
const RING_STEPS : Int32 = 64

///|
/// How long a curve is from `a` to `b`.
fn length_of(
  curve : @brep.Curve,
  a : Double,
  b : Double,
) -> Double raise DressError {
  let knots = match curve {
    Spline(knots~, ..) | RationalSpline(knots~, ..) => knots
    _ => []
  }
  let mut sum = 0.0
  let mut last = a
  let add = (to : Double) => {
    gauss(last, to, (t, w) => sum += w * curve_at(curve, t).1.len())
    last = to
  }
  // a knot may change the speed
  if !knots.is_empty() && fmin(a, b) < fmax(a, b) {
    let inside = distinct(knots).filter(k => k > fmin(a, b) && k < fmax(a, b))
    for k in (if a < b { inside } else { inside.rev() }) {
      add(k)
    }
  }
  add(b)
  sum.abs()
}

///|
/// The lengths of a ring's edges, step by step.
fn ring_lengths(
  pieces : Array[(@brep.Curve, (Double, Double))],
) -> Array[Double] raise DressError {
  let out = [0.0]
  let mut sum = 0.0
  for piece in pieces {
    let (curve, (a, b)) = piece
    let step = (b - a) / RING_STEPS.to_double()
    for i in 0..<RING_STEPS {
      let from = a + step * i.to_double()
      sum += length_of(curve, from, from + step)
      out.push(sum)
    }
  }
  out
}

///|
/// The place at the part `s` of the edge, or of the ring's length, which goes on past both ends.
fn Rolling::place(self : Rolling, s : Double) -> @values.Vec3 raise DressError {
  guard self.lengths.last() is Some(whole) else {
    let (curve, (a, b)) = at(self.pieces, 0)
    let t = a + (b - a) * s
    guard past_spline(curve, t) is Some(from) else {
      return curve_at(curve, t).0
    }
    let (p, d) = curve_at(curve, from)
    // (sections by the ball's way stay at the end)
    guard self.guide is None else { return p }
    // on past its end straight, from where `station` finds both faces again
    return p + d.scale(t - from)
  }
  let s = s + self.shift
  let want = (s - s.floor()) * whole
  let mut low : Int32 = 0
  let mut high = self.lengths.length() - 1
  while high - low > 1 {
    let middle = low + (high - low) / 2
    if at(self.lengths, middle) <= want {
      low = middle
    } else {
      high = middle
    }
  }
  let (curve, (a, b)) = at(self.pieces, low / RING_STEPS)
  let step = (b - a) / RING_STEPS.to_double()
  let from = a + step * (low % RING_STEPS).to_double()
  let left = want - at(self.lengths, low)
  let long = at(self.lengths, high) - at(self.lengths, low)
  guard long > 0.0 else { raise NotCovered("an edge of no length") }
  let mut t = from + step * left / long
  for _ in 0..<4 {
    let speed = curve_at(curve, t).1.len()
    guard speed > 0.0 else { raise NotCovered("an edge of no length") }
    let miss = left - length_of(curve, from, t)
    t += (if step > 0.0 { miss } else { -miss }) / speed
    if miss.abs() < 1.0e-13 * whole {
      break
    }
  }
  curve_at(curve, t).0
}

///|
const NO_ONWARD : String = "an edge that doesn't go on past its end"

///|
/// The end of a spline that `t` is past.
fn past_spline(curve : @brep.Curve, t : Double) -> Double? {
  guard curve is (Spline(knots~, ..) | RationalSpline(knots~, ..)) &&
    (knots.get(0), knots.last()) is (Some(low), Some(high)) else {
    return None
  }
  if t < low {
    Some(low)
  } else if t > high {
    Some(high)
  } else {
    None
  }
}

///|
/// The three planes' common point: `n` times it is `h`.
fn meet_of(
  n : (@values.Vec3, @values.Vec3, @values.Vec3),
  h : (Double, Double, Double),
) -> @values.Vec3 raise DressError {
  let (a, b, c) = n
  let det = a.dot(b.cross(c))
  guard det.abs() > 1.0e-6 else {
    raise NotCovered("a blend between faces that run on smoothly")
  }
  (b.cross(c).scale(h.0) + c.cross(a).scale(h.1) + a.cross(b).scale(h.2)).scale(
    1.0 / det,
  )
}

///|
/// The section at the part `s` of the edge's own way.
fn Rolling::station(self : Rolling, s : Double) -> Rolled raise DressError {
  let key = s.reinterpret_as_int64()
  if self.found.get(key) is Some(known) {
    return known
  }
  let mut e = self.place(s)
  // how far off its faces it may be before it is laid on both
  let near_by = if self.guide is None &&
    self.lengths.is_empty() &&
    self.pieces.get(0) is Some((curve, (a, b))) &&
    past_spline(curve, a + (b - a) * s) is Some(_) {
    self.radius
  } else {
    1.0e-6
  }
  let start = (f : Wall, last : @values.Vec2?) => {
    let near = match last {
      Some(uv) => Some(f.foot_near(e, uv)) catch { _ => None }
      None => None
    }
    if near is Some(uv) && (f.outward(uv).0 - e).len() < near_by {
      return uv
    }
    let (uv, _) = f.face.foot(e)
    let uv = f.foot_near(e, uv)
    guard (f.outward(uv).0 - e).len() < near_by else {
      guard near_by == 1.0e-6 else { raise NotCovered(NO_ONWARD) }
      raise Broken("an edge off its faces")
    }
    uv
  }
  let mark = {
    let mut best : (Double, Rolled)? = None
    for m in self.marks {
      if best is Some(b) && (b.0 - s).abs() <= (m.0 - s).abs() {
        continue
      }
      best = Some(m)
    }
    best.map(b => b.1)
  }
  let mut ea = start(self.a, mark.map(l => l.from.0))
  let mut eb = start(self.b, mark.map(l => l.from.1))
  let (_, na) = self.a.outward(ea)
  let (_, nb) = self.b.outward(eb)
  let cross = na.cross(nb)
  guard cross.len() > 1.0e-3 else {
    raise NotCovered("a blend between faces that run on smoothly")
  }
  let along = unit_of(cross)
  // the edge itself, where the two walls meet
  for _ in 0..<(if near_by == 1.0e-6 { 4 } else { 30 }) {
    let (p, n) = self.a.outward(ea)
    let (q, m) = self.b.outward(eb)
    e = e + meet_of((n, m, along), (-(e - p).dot(n), -(e - q).dot(m), 0.0))
    ea = self.a.foot_near(e, ea)
    eb = self.b.foot_near(e, eb)
  }
  guard near_by == 1.0e-6 ||
    (
      (self.a.outward(ea).0 - e).len() < 1.0e-9 &&
      (self.b.outward(eb).0 - e).len() < 1.0e-9
    ) else {
    raise NotCovered(NO_ONWARD)
  }
  let side = if self.convex { -1.0 } else { 1.0 }
  let off = side * self.radius
  let (stand, along, start) = match self.guide {
    None => (e, along, e + meet_of((na, nb, along), (off, off, 0.0)))
    Some((net, (from, to))) => {
      let (p, d) = cubic_at(net, from + (to - from) * s)
      (p, unit_of(d), p)
    }
  }
  let mut c = start
  let mut pa = mark.map(l => l.on.0).unwrap_or(ea)
  let mut pb = mark.map(l => l.on.1).unwrap_or(eb)
  let mut near = @double.infinity
  let mut made : Rolled? = None
  for _ in 0..<40 {
    pa = self.a.foot_near(c, pa)
    pb = self.b.foot_near(c, pb)
    let (p, n) = self.a.outward(pa)
    let (q, m) = self.b.outward(pb)
    let miss = (
      off - (c - p).dot(n),
      off - (c - q).dot(m),
      -(c - stand).dot(along),
    )
    let size = fmax(miss.0.abs(), fmax(miss.1.abs(), miss.2.abs()))
    if size < 1.0e-9 {
      let lean = n.dot(m)
      guard 1.0 + lean > 1.0e-3 else {
        raise NotCovered("a blend between faces that run on smoothly")
      }
      // (the contacts themselves, off the ball by what is left)
      made = Some({
        e,
        p: c - n.scale(off),
        q: c - m.scale(off),
        m: c - (n + m).scale(off / (1.0 + lean)),
        w: (0.5 * (1.0 + lean)).sqrt(),
        from: (ea, eb),
        on: (pa, pb),
      })
    }
    if size >= near && made is Some(_) {
      break
    }
    near = fmin(near, size)
    c = c + meet_of((n, m, along), miss)
  }
  guard made is Some(made) else { raise too_large() }
  self.found[key] = made
  made
}

///|
/// A cubic by its four control points, at any parameter also past its ends, and its slope.
fn cubic_at(
  net : Array[@values.Vec3],
  t : Double,
) -> (@values.Vec3, @values.Vec3) raise DressError {
  let mix = (a : @values.Vec3, b : @values.Vec3) => a + (b - a).scale(t)
  let (a, b, c) = (
    mix(at(net, 0), at(net, 1)),
    mix(at(net, 1), at(net, 2)),
    mix(at(net, 2), at(net, 3)),
  )
  let (a, b) = (mix(a, b), mix(b, c))
  (mix(a, b), (b - a).scale(3.0))
}

///|
/// The ball's centre at a section, and which way it goes on from there.
fn Rolling::ball(
  self : Rolling,
  k : Rolled,
) -> (@values.Vec3, @values.Vec3) raise DressError {
  let off = if self.convex { -self.radius } else { self.radius }
  let (_, n) = self.a.outward(k.on.0)
  let (_, m) = self.b.outward(k.on.1)
  (k.p + n.scale(off), unit_of(n.cross(m)))
}

///|
/// The same round with its sections by the ball's own way, for an edge that bends too tightly
/// for sections square to it: these would cross each other before they reach the ball.
fn Rolling::guided(self : Rolling) -> Rolling raise DressError {
  let ends = (s : Double) => {
    let k = self.station(s)
    let (c, d) = self.ball(k)
    let h = 1.0e-3
    let on = self.place(s + h) - self.place(s - h)
    (c, if d.dot(on) < 0.0 { -d } else { d })
  }
  let (a, da) = ends(0.0)
  let (b, db) = ends(1.0)
  let turn = @det.atan2(da.cross(db).len(), da.dot(db))
  guard turn < 2.6 else { raise too_large() }
  // (as for an arc of so much turn)
  let chord = (b - a).len()
  let hold = if turn < 1.0e-3 {
    chord / 3.0
  } else {
    chord *
    2.0 /
    3.0 *
    @det.sin(0.25 * turn) /
    @det.cos(0.25 * turn) /
    @det.sin(0.5 * turn)
  }
  let net = [a, a + da.scale(hold), b - db.scale(hold), b]
  { ..self, guide: Some((net, (0.0, 1.0))), marks: [], found: Map([]), }
}

///|
/// The marks set.
fn Rolling::march(self : Rolling) -> Unit raise DressError {
  let steps = 32 * self.pieces.length()
  if self.guide is Some(_) {
    // from the end that is known
    for i in 0..<=(2 * steps) {
      let s = i.to_double() / (2 * steps).to_double()
      let made = self.station(s)
      self.marks.push((s, made))
    }
    self.found.clear()
    return
  }
  self.marks.push((0.5, self.station(0.5)))
  for way in [-1.0, 1.0] {
    for i in 1..<=steps {
      let s = 0.5 + way * 0.5 * i.to_double() / steps.to_double()
      let made = self.station(s)
      self.marks.push((s, made))
    }
  }
  self.found.clear()
}

///|
/// The curve of a contact on its wall, over the round's own parameter.
fn Rolling::laid(
  self : Rolling,
  first : Bool,
  edge : DEdge,
) -> @brep.Curve2 raise DressError {
  let f = if first { self.a } else { self.b }
  if f.face.surface is Plane(..) {
    return plane_pcurve(f.face.surface, edge)
  }
  let breaks = self.crossings(first)
  let stops = self
    .stops()
    .filter(s => !breaks.iter().any(b => (b - s).abs() < 2.0e-3))
  breaks.append(stops)
  breaks.sort()
  let short = self.in_open
  let of = (s : Double) => {
    let k = self.station(s)
    let uv = if first { k.on.0 } else { k.on.1 }
    v3(uv.x, uv.y, 0.0)
  }
  let mut pieces = LEVEL_PIECES * self.pieces.length()
  let mut made = fitted(of, breaks~, pieces~, short~)
  for _ in 0..<3 {
    let mut off = 0.0
    let known = distinct(made.0)
    for i in 1..<known.length() {
      let s = 0.5 * (at(known, i - 1) + at(known, i))
      let (uv, _) = curve_at(Spline(knots=made.0, points=made.1), s)
      let k = self.station(s)
      let p = if first { k.p } else { k.q }
      off = fmax(off, (f.at(v2(uv.x, uv.y)).0 - p).len())
    }
    if off < 1.0e-8 {
      break
    }
    pieces *= 2
    made = fitted(of, breaks~, pieces~, short~)
  }
  Spline(knots=made.0, points=made.1.map(p => v2(p.x, p.y)))
}

///|
/// Where the way along the edge isn't smooth: between the pieces of a rational spline, and where
/// the edge stops while the ball rolls on, of sections by the ball's way.
fn Rolling::stops(self : Rolling) -> Array[Double] raise DressError {
  guard self.in_open else { return [] }
  let (curve, (a, b)) = at(self.pieces, 0)
  let inner = match curve {
    RationalSpline(knots~, ..) => distinct(knots)
    Spline(knots~, ..) if self.guide is Some(_) =>
      [at(knots, 0), at(knots, knots.length() - 1)]
    _ => []
  }
  let out : Array[Double] = []
  for t in inner {
    let s = (t - a) / (b - a)
    if s > 2.0e-3 && s < 1.0 - 2.0e-3 && s - out.last().unwrap_or(0.0) > 2.0e-3 {
      out.push(s)
    }
  }
  out
}

///|
/// The splines of the round, as `Canal::ribs` makes them.
fn Rolling::ribs(self : Rolling) -> Ribs raise DressError {
  let mut pieces = LEVEL_PIECES * self.pieces.length()
  let breaks = self.stops()
  let fit = (f : (Rolled) -> @values.Vec3) => {
    fitted(s => f(self.station(s)), pieces~, breaks~, short=!breaks.is_empty())
  }
  let mut tried = (fit(k => k.p), fit(k => k.q))
  for _ in 0..<3 {
    let known = distinct(tried.0.0)
    let mut off = 0.0
    for i in 1..<known.length() {
      let s = 0.5 * (at(known, i - 1) + at(known, i))
      let k = self.station(s)
      // across the line alone: how fast its parameter runs is nothing to the body
      let miss = (r : (Array[Double], Array[@values.Vec3]), p : @values.Vec3) => {
        let (q, d) = curve_at(Spline(knots=r.0, points=r.1), s)
        (p - q).cross(unit_of(d)).len()
      }
      off = fmax(off, fmax(miss(tried.0, k.p), miss(tried.1, k.q)))
    }
    if off < 1.0e-8 {
      break
    }
    pieces *= 2
    tried = (fit(k => k.p), fit(k => k.q))
  }
  {
    knots: tried.0.0,
    e: fit(k => k.e).1,
    p: tried.0.1,
    q: tried.1.1,
    m: fit(k => k.m.scale(k.w)).1,
    w: fit(k => v3(k.w, 0.0, 0.0)).1,
    wall: [],
  }
}

///|
/// Where along the edge a contact's parameter passes a value.
fn Rolling::passes(
  self : Rolling,
  first : Bool,
  swapped : Bool,
  value : Double,
) -> Array[Double] raise DressError {
  let read = (s : Double) => {
    let k = self.station(s)
    let uv = if first { k.on.0 } else { k.on.1 }
    if swapped {
      uv.y
    } else {
      uv.x
    }
  }
  let out : Array[Double] = []
  let steps = 64 * self.pieces.length()
  // a ring from a little before its start, which may be on the seam itself
  let early = if self.lengths.is_empty() { 0.0 } else { 0.37 }
  for i in 0..<steps {
    let mut a = (i.to_double() - early) / steps.to_double()
    let mut b = ((i + 1).to_double() - early) / steps.to_double()
    let low = read(a) < value
    if low == (read(b) < value) {
      continue
    }
    for _ in 0..<48 {
      let middle = 0.5 * (a + b)
      if (read(middle) < value) == low {
        a = middle
      } else {
        b = middle
      }
    }
    let s = 0.5 * (a + b)
    out.push(if early > 0.0 { s - s.floor() } else { s })
  }
  out
}

///|
/// A parameter's knots, where it goes round those of the turns that the contact makes.
fn Rolling::knots(
  self : Rolling,
  first : Bool,
  swapped : Bool,
) -> Array[Double] {
  let wall = if first { self.a } else { self.b }
  let (us, vs) = surface_breaks(wall.surface)
  let (knots, r, round) = if swapped {
    (vs, wall.v, wall.round_v)
  } else {
    (us, wall.u, wall.round_u)
  }
  if !round {
    return knots
  }
  let mut low = @double.infinity
  let mut high = -@double.infinity
  for m in self.marks {
    let uv = if first { m.1.on.0 } else { m.1.on.1 }
    let x = if swapped { uv.y } else { uv.x }
    low = fmin(low, x)
    high = fmax(high, x)
  }
  let turn = r.1 - r.0
  let out : Array[Double] = []
  let from = ((low - r.0) / turn).floor().to_int()
  let to = ((high - r.0) / turn).floor().to_int()
  if to - from <= 4 {
    for n in from..<=to {
      for k in knots {
        let x = k + n.to_double() * turn
        if out.last() is Some(l) && x - l < 1.0e-9 * turn {
          continue
        }
        out.push(x)
      }
    }
  }
  out
}

///|
/// Where along the edge a contact crosses its wall's knots.
fn Rolling::crossings(
  self : Rolling,
  first : Bool,
) -> Array[Double] raise DressError {
  let out : Array[Double] = []
  for swapped in [false, true] {
    for knot in self.knots(first, swapped) {
      out.append(self.passes(first, swapped, knot))
    }
  }
  out.sort()
  let apart : Array[Double] = []
  for s in out {
    let near = match apart.last() {
      Some(l) => s - l < 1.0e-6
      None => false
    }
    if s > 1.0e-6 && s < 1.0 - 1.0e-6 && !near {
      apart.push(s)
    }
  }
  apart
}

///|
/// The volume between the round, the edge and the two faces, from the section at `low` to the one
/// at `high`.
fn Rolling::between(
  self : Rolling,
  ribs : Ribs,
  low~ : Double = 0.0,
  high~ : Double = 1.0,
) -> Double raise DressError {
  let mut sum = 0.0
  let mut signs = (false, false)
  // the splines piece by piece: their derivatives are off by turns within each
  let known = distinct(ribs.knots)
  for i in 1..<known.length() {
    let from = fmax(at(known, i - 1), low)
    let to = fmin(at(known, i), high)
    if from >= to {
      continue
    }
    gauss(from, to, rule=gauss_4, (s, ws) => {
      gauss(0.0, 1.0, (x, wx) => {
        let (g0, g1, onward) = ribs.growth(Round(self.radius), s, x)
        let onward = match self.guide {
          None => onward
          Some((net, (from, to))) => {
            let (_, d) = cubic_at(net, from + (to - from) * s)
            let (_, (_, along, _)) = ribs.slopes(Round(self.radius), s, x)
            along.dot(d)
          }
        }
        if onward > 0.0 {
          signs = (true, signs.1)
        } else {
          signs = (signs.0, true)
        }
        sum += ws * wx * (g0 / 6.0 + g1 / 3.0)
      })
    })
  }
  let h = 2.0e-5
  let steps = 16 * self.pieces.length()
  let part = (high - low) / steps.to_double()
  for j in 0..<steps {
    let from = low + part * j.to_double()
    gauss(from, from + part, (s, ws) => {
      // between each wall and its chord
      let (k0, k, k1) = (
        self.station(s - h),
        self.station(s),
        self.station(s + h),
      )
      let es = (k1.e - k0.e).scale(0.5 / h)
      for side in [true, false] {
        let f = if side { self.a } else { self.b }
        if f.face.surface is Plane(..) {
          continue
        }
        // the chord from the edge to the contact on side `a`, back to the edge on side `b`, laid
        // on the wall
        let place = (k : Rolled, y : Double) => f.beside(side, k, y)
        gauss(0.0, 1.0, (y, wy) => {
          let across = (place(k, y + h) - place(k, y - h)).scale(0.5 / h)
          let ps = (place(k1, y) - place(k0, y)).scale(0.5 / h)
          let n = across.cross(place(k, y) - k.e)
          sum += ws * wy * (es.dot(n) / 6.0 + ps.dot(n) / 3.0)
        })
      }
    })
  }
  // it turns back where the edge bends more tightly than the round
  guard !(signs.0 && signs.1) else { raise too_large() }
  sum
}

///|
/// The place `y` on the wall of side `a` or of side `b` between a section's edge and its contact,
/// under their chord: from the edge on side `a`, back to it on side `b`.
fn Wall::beside(
  self : Wall,
  side : Bool,
  k : Rolled,
  y : Double,
) -> @values.Vec3 raise DressError {
  let (c, on, from) = if side {
    (k.p, k.on.0, k.from.0)
  } else {
    (k.q, k.on.1, k.from.1)
  }
  let x = if side { y } else { 1.0 - y }
  self.onto(
    k.e.scale(1.0 - x) + c.scale(x),
    v2(from.x + (on.x - from.x) * x, from.y + (on.y - from.y) * x),
  )
}

///|
/// The whole chain of the picked edges in order, each with whether it is run forward and its pick:
/// closed, two edges of it at each vertex.
fn Draft::closed_chain(
  self : Draft,
  picked : Array[(Int32, Int32)],
  chained : Bool,
) -> Array[(Int32, Bool, Int32)] raise DressError {
  let no = () => NotCovered(CURVED_CHAIN)
  guard picked.get(0) is Some((pick, first)) else { raise no() }
  let hidden = self.hidden_edges()
  let out = [(first, true, pick)]
  let start = at(self.edges, first).ends.0
  let mut v = at(self.edges, first).ends.1
  let mut e = first
  while v != start {
    guard out.length() < 200 else { raise no() }
    let mut next : Int32? = None
    for f in self.edges_at(v) {
      let ends = at(self.edges, f).ends
      if f == e || at(hidden, f) || ends.0 == ends.1 {
        continue
      }
      if self.turn_at(e, f, v) < CHAIN_ANGLE {
        guard next is None else { raise no() }
        next = Some(f)
      }
    }
    guard next is Some(f) && !out.iter().any(o => o.0 == f) else { raise no() }
    let (a, b) = at(self.edges, f).ends
    let mut own = pick
    for p in picked {
      if p.1 == f {
        own = p.0
      }
    }
    out.push((f, a == v, own))
    v = if a == v { b } else { a }
    e = f
  }
  guard picked.iter().all(p => out.iter().any(o => o.0 == p.1)) &&
    (chained || out.iter().all(o => picked.iter().any(p => p.1 == o.0))) else {
    raise no()
  }
  out
}

///|
const CURVED_CHAIN : String = "a chain of edges between curved faces"

///|
/// The body with the closed chain of the picked edges rounded.
fn blend_rolling(
  body : @brep.Brep,
  picked : Array[(Int32, Int32)],
  radius : Double,
  warning : String,
  chained : Bool,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  let (before, _) = draft.measure()
  let tolerance = BLEND_TOLERANCE * draft.tolerance
  let chain = draft.closed_chain(picked, chained) catch {
    NotCovered(why) if why == CURVED_CHAIN =>
      return blend_rolling_open(body, picked, radius, warning, chained, false) catch {
        NotCovered(why) =>
          blend_rolling_open(body, picked, radius, warning, chained, true) catch {
            _ => raise NotCovered(why)
          }
        e => raise e
      }
    e => raise e
  }
  if chain_faces(draft, chain) is Some((a, b)) {
    return blend_rolling_ring(draft, before, chain, (a, b), radius, warning)
  }
  let count = chain.length()
  let rolls : Array[Rolling] = []
  for c in chain {
    let (edge, forward, _) = c
    let (along, against) = draft.edge_faces(edge)
    let faces = if forward { (along, against) } else { (against, along) }
    guard draft.convex(edge) is Some(convex) else {
      raise NotCovered("a blend between faces that run on smoothly")
    }
    if rolls.get(0) is Some(r) && r.convex != convex {
      raise NotCovered(CURVED_CHAIN)
    }
    let e = at(draft.edges, edge)
    // a spline surface that is one itself is read as such
    rolls.push({
      edge,
      radius,
      a: at(draft.faces, faces.0).wall(),
      b: at(draft.faces, faces.1).wall(),
      faces,
      convex,
      pieces: [(e.nurbs.unwrap_or(e.curve), e.interval)],
      lengths: [],
      shift: 0.0,
      marks: [],
      guide: None,
      in_open: false,
      found: Map([]),
    })
  }
  for r in rolls {
    r.march()
  }
  let ribs = rolls.map(r => r.ribs())
  // the arcs where two pieces meet, and what they cut back
  let trimmed : Map[Int32, Bool] = Map([])
  let arcs : Map[Int32, (Int32, Int32, Int32)] = Map([])
  for k, c in chain {
    let (edge, forward, _) = c
    let ends = at(draft.edges, edge).ends
    let (v, s) = if forward { (ends.0, 0.0) } else { (ends.1, 1.0) }
    let own = at(rolls, k)
    let other = at(rolls, (k + count - 1) % count)
    let section = own.station(s)
    let before = other.station(
      if s_forward(chain, k, count) {
        1.0
      } else {
        0.0
      },
    )
    guard (before.p - section.p).len() < 1.0e-6 &&
      (before.q - section.q).len() < 1.0e-6 else {
      raise NotCovered("a round whose pieces don't run on into each other")
    }
    let p = draft.vertex(section.p, tolerance)
    let q = draft.vertex(section.q, tolerance)
    let creases = draft
      .edges_at(v)
      .filter(e => !chain.iter().any(c => c.0 == e))
    let mut left = 0
    for side in [true, false] {
      let of = (r : Rolling) => if side { r.faces.0 } else { r.faces.1 }
      let (f, g) = (of(own), of(other))
      let mut done = false
      for x in creases {
        // between the side's two faces, or the seam of its one
        let beside = draft.faces_of(x)
        if beside == [f, g] || beside == [g, f] {
          guard !done && !trimmed_at(draft, trimmed, x, v) else {
            raise NotCovered(CURVED_CHAIN)
          }
          draft.cut_back(x, v, if side { p } else { q })
          trimmed[x] = true
          done = true
          left += 1
        }
      }
      guard done || f == g else { raise NotCovered(CURVED_CHAIN) }
    }
    guard creases.length() == left else { raise NotCovered(CURVED_CHAIN) }
    let arc = draft.edge({
      curve: quarter(section.p, section.m, section.q, section.w),
      nurbs: None,
      interval: (0.0, 1.0),
      ends: (p, q),
      tolerance,
    })
    arcs[v] = (arc, p, q)
  }
  // the rails
  let rails : Array[(Int32, Int32)] = []
  let mut volume = 0.0
  for k, r in rolls {
    let rib = at(ribs, k)
    let (a, b) = at(draft.edges, r.edge).ends
    guard (arcs.get(a), arcs.get(b)) is (Some(a), Some(b)) else {
      raise Broken("a chain without its ends")
    }
    let rail = (points : Array[@values.Vec3], ends) => {
      draft.edge({
        curve: Spline(knots=rib.knots, points~),
        nurbs: None,
        interval: (0.0, 1.0),
        ends,
        tolerance,
      })
    }
    rails.push((rail(rib.p, (a.1, b.1)), rail(rib.q, (a.2, b.2))))
    volume += r.between(rib).abs()
  }
  // the old faces
  let beside : Array[Int32] = []
  for i, f in draft.faces.copy() {
    let mut changed = false
    let loops = f.loops.map(l => {
      l.map(q => {
        if place_of(rolls, r => r.edge == q.edge) is Some(k) {
          changed = true
          let r = at(rolls, k)
          let first = r.faces.0 == i
          let edge = if first { at(rails, k).0 } else { at(rails, k).1 }
          {
            edge,
            forward: q.forward,
            pcurve: r.laid(first, at(draft.edges, edge)),
          }
        } else if trimmed.contains(q.edge) {
          changed = true
          let e = at(draft.edges, q.edge)
          {
            ..q,
            pcurve: if f.surface is Plane(..) {
              plane_pcurve(f.surface, e)
            } else {
              recut(q.pcurve, e.interval)
            },
          }
        } else {
          q
        }
      })
    })
    if changed {
      check_loops_apart(loops)
      beside.push(i)
      draft.faces[i] = { ..f, loops, }
    }
  }
  // the round's own faces
  for k, r in rolls {
    let rib = at(ribs, k)
    let (on_a, on_b) = at(rails, k)
    let (a, b) = at(draft.edges, r.edge).ends
    guard (arcs.get(a), arcs.get(b)) is (Some(start), Some(end)) else {
      raise Broken("a chain without its ends")
    }
    let middle = r.station(0.5)
    let (_, along) = curve_at(Spline(knots=rib.knots, points=rib.e), 0.5)
    let half = middle.p.scale(0.5) + middle.q.scale(0.5)
    let out = if r.convex { middle.e - half } else { half - middle.e }
    let from_a = along.cross(middle.q - middle.p).dot(out) > 0.0
    let x_of = (x : Double) => if from_a { x } else { 1.0 - x }
    let net : Array[Array[@geom.HPoint]] = []
    for i in 0..<rib.p.length() {
      let m = at(rib.m, i)
      let mid : @geom.HPoint = { x: m.x, y: m.y, z: m.z, w: at(rib.w, i).x, }
      let line = [weighted(at(rib.p, i), 1.0), mid, weighted(at(rib.q, i), 1.0)]
      net.push(if from_a { line } else { line.rev() })
    }
    let rail = (edge : Int32, x : Double, forward : Bool) => {
      let use_ : DUse = {
        edge,
        forward,
        pcurve: straight2((0.0, 1.0), v2(0.0, x_of(x)), v2(1.0, x_of(x))),
      }
      use_
    }
    let across = (edge : Int32, s : Double) => {
      let use_ : DUse = {
        edge,
        forward: (s == 1.0) == from_a,
        pcurve: straight2((0.0, 1.0), v2(s, x_of(0.0)), v2(s, x_of(1.0))),
      }
      use_
    }
    let one = rail(on_a, 0.0, from_a)
    let two = rail(on_b, 1.0, !from_a)
    let (first, last) = (across(start.0, 0.0), across(end.0, 1.0))
    let (edge, _, pick) = at(chain, k)
    draft.faces.push({
      surface: RationalSpline(
        u_knots=rib.knots,
        v_knots=[0.0, 0.0, 0.0, 1.0, 1.0, 1.0],
        homogeneous=net,
      ),
      nurbs: None,
      domain: ((0.0, 1.0), (0.0, 1.0)),
      loops: [
        if from_a {
          [one, last, two, first]
        } else {
          [two, last, one, first]
        },
      ],
      forward: true,
      from: Blend(edge~, pick~),
    })
  }
  draft.check_clear([rolling_taken(rolls, beside)])
  let expected = if at(rolls, 0).convex {
    before - volume
  } else {
    before + volume
  }
  draft.checked(v => (v - expected).abs() <= 1.0e-9 * before.abs(), warning~)
}

///|
/// Whether neither of an edge's faces is flat.
fn Draft::between_walls(self : Draft, edge : Int32) -> Bool {
  let faces = self.faces_of(edge)
  !faces.is_empty() &&
  faces
  .iter()
  .all(i => self.faces.get(i) is Some(f) && !(f.surface is Plane(..)))
}

///|
/// The face of each use of an edge.
fn Draft::faces_of(self : Draft, edge : Int32) -> Array[Int32] {
  let out : Array[Int32] = []
  for i, f in self.faces {
    for l in f.loops {
      for q in l {
        if q.edge == edge {
          out.push(i)
        }
      }
    }
  }
  out
}

///|
/// Whether the piece before piece `k` of a closed chain is run forward.
fn s_forward(
  chain : Array[(Int32, Bool, Int32)],
  k : Int32,
  count : Int32,
) -> Bool raise DressError {
  at(chain, (k + count - 1) % count).1
}

///|
/// Whether a crease already cut back is one that has both its ends on the chain.
fn trimmed_at(
  draft : Draft,
  trimmed : Map[Int32, Bool],
  edge : Int32,
  v : Int32,
) -> Bool raise DressError {
  let (a, b) = at(draft.edges, edge).ends
  trimmed.contains(edge) && a != v && b != v
}

///|
/// The space the round takes and some round it: as far from the edges as the contacts are.
fn rolling_taken(
  rolls : Array[Rolling],
  beside : Array[Int32],
) -> Taken raise DressError {
  let edge : Array[(@values.Vec3, @values.Vec3)] = []
  let mut far = 0.0
  let mut sag = 0.0
  for r in rolls {
    let mut last = r.station(0.0).e
    for i in 1..<=64 {
      let k = r.station(i.to_double() / 64.0)
      far = fmax(far, fmax((k.p - k.e).len(), (k.q - k.e).len()))
      let middle = r.station((i.to_double() - 0.5) / 64.0).e
      sag = fmax(sag, to_segment(middle, last, k.e))
      edge.push((last, k.e))
      last = k.e
    }
  }
  let reach = far + 2.0 * sag
  {
    depth: q => {
      let mut near = @double.infinity
      for e in edge {
        near = fmin(near, to_segment(q, e.0, e.1))
      }
      near - reach
    },
    size: far,
    seams: true,
    beside,
  }
}
