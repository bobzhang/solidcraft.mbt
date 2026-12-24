// New in this port, not ported: a face's surface as the record holds it, and its edges in the
// surface's parameters. A turned face is written as rational arcs about its axis by a straight
// line (cylinder, cone) or by rational arcs (sphere, torus).

///|
/// The way a turned surface's two parameters run: the angle about the axis, and the height
/// (cylinder, cone), latitude (sphere) or angle round the tube (torus).
priv struct Chart {
  sup : Sup
  o : @values.Vec3
  x : @values.Vec3
  y : @values.Vec3
  z : @values.Vec3
}

///|
fn Chart::of(sup : Sup, like : @brep.Surface) -> Chart {
  let (o, z) = match sup {
    Ball(o, _) =>
      (
        o,
        match like {
          Sphere(frame~, ..) => unit_or(frame.x_axis.cross(frame.y_axis))
          _ => v3(0.0, 0.0, 1.0)
        },
      )
    _ => sup.axis().unwrap_or((v3(0.0, 0.0, 0.0), v3(0.0, 0.0, 1.0)))
  }
  let x = match like {
    Cylinder(frame~, ..)
    | Cone(frame~, ..)
    | Sphere(frame~, ..)
    | Torus(frame~, ..) => frame.x_axis
    _ => square_to(z)
  }
  let x = across(x, z)
  let x = if x.len() > 0.1 { unit_or(x) } else { square_to(z) }
  { sup, o, x, y: z.cross(x), z, }
}

///|
/// What the net of a cylinder or cone reached before its face was written anew.
priv struct OldNet {
  /// The angle it began at, where it ran all the way round.
  start : Double?
  /// Its two ends along the axis.
  along : (Double, Double)
}

///|
/// The net `was` had, on this chart's axis; `None` where the face lay on another.
fn Chart::old_net(self : Chart, was : @brep.Face?, size : Double) -> OldNet? {
  guard self.sup is (Cyl(_, _, _) | Cone(_, _, _)) &&
    was is Some(was) &&
    was.surface is (Cylinder(frame~, ..) | Cone(frame~, ..)) &&
    was.nurbs is Some(RationalSpline(homogeneous=net, ..)) &&
    net is [[p00, .., p01], .., [p10, ..]] else {
    return None
  }
  let off = frame.origin - self.o
  let z = frame.x_axis.cross(frame.y_axis)
  if across(off, self.z).len() > 1.0e-9 * size ||
    z.dot(self.z).abs() < (1.0 - 1.0e-12) * z.len() {
    return None
  }
  let flat = (h : @geom.HPoint) => {
    self.at(v3(h.x / h.w, h.y / h.w, h.z / h.w), v2(0.0, 0.0)).0
  }
  let (a, b, c) = (flat(p00), flat(p01), flat(p10))
  // which way runs round: the other's ends lie at two heights
  let (u, v, end) = if (a.y - b.y).abs() > (a.y - c.y).abs() {
    (a, b, c)
  } else {
    (a, c, b)
  }
  if !(u.y.is_finite() && v.y.is_finite() && end.x.is_finite()) {
    return None
  }
  let closed = near_angle(end.x, u.x) - u.x
  Some({
    start: if closed.abs() < 1.0e-9 {
      Some(u.x)
    } else {
      None
    },
    along: (fmin(u.y, v.y), fmax(u.y, v.y)),
  })
}

///|
/// Whether the second parameter is an angle too.
fn Chart::curls(self : Chart) -> Bool {
  self.sup is (Ball(_, _) | Ring(_, _, _, _))
}

///|
/// The parameters of `p`, angles near `near`'s, and whether the first is defined there.
fn Chart::at(
  self : Chart,
  p : @values.Vec3,
  near : @values.Vec2,
) -> (@values.Vec2, Bool) {
  let v = p - self.o
  let a = v.dot(self.x)
  let b = v.dot(self.y)
  let h = v.dot(self.z)
  let rho = @det.hypot(a, b)
  let whole = rho > 1.0e-7
  let u = if whole { near_angle(@det.atan2(b, a), near.x) } else { near.x }
  let w = match self.sup {
    Ball(_, _) => @det.atan2(h, rho)
    Ring(_, _, major, _) => near_angle(@det.atan2(h, rho - major), near.y)
    _ => h
  }
  (v2(u, w), whole)
}

///|
/// The parameters' rates along `d` at `p`.
fn Chart::rate(
  self : Chart,
  p : @values.Vec3,
  d : @values.Vec3,
) -> @values.Vec2 {
  let v = p - self.o
  let a = v.dot(self.x)
  let b = v.dot(self.y)
  let h = v.dot(self.z)
  let rho = @det.hypot(a, b)
  if rho <= 1.0e-7 {
    return v2(0.0, d.dot(self.z))
  }
  let r = self.x.scale(a / rho) + self.y.scale(b / rho)
  let t = self.z.cross(r)
  let dr = d.dot(r)
  let dh = d.dot(self.z)
  let w = match self.sup {
    Ball(_, _) => (rho * dh - h * dr) / (rho * rho + h * h)
    Ring(_, _, major, _) => {
      let m = rho - major
      (m * dh - h * dr) / (m * m + h * h)
    }
    _ => dh
  }
  v2(d.dot(t) / rho, w)
}

///|
/// Arcs from angle `lo`, as many as cover the range, each on its share of `[0, 1]`.
priv struct Turns {
  lo : Double
  step : Double
  n : Int32
}

///|
fn Turns::over(lo : Double, hi : Double) -> Turns {
  let n = spans_for(hi - lo)
  { lo, step: (hi - lo) / n.to_double(), n, }
}

///|
/// The parameter at an angle, and its rate.
fn Turns::param(self : Turns, t : Double) -> (Double, Double) {
  let n = self.n.to_double()
  let f = (t - self.lo) / self.step
  let i = fmin(fmax(f.floor(), 0.0), n - 1.0)
  let g = t - self.lo - i * self.step
  let (sa, ca) = @det.sin_cos(g / 2.0)
  let (sb, cb) = @det.sin_cos((self.step - g) / 2.0)
  let sum = sa + sb
  let rate = (ca * sb + sa * cb) / (2.0 * sum * sum)
  ((i + sa / sum) / n, rate / n)
}

///|
/// The control directions `(cos, sin)` over the weight, and the weights.
fn Turns::net(self : Turns) -> Array[(Double, Double, Double)] {
  let w = @det.cos(self.step / 2.0)
  let out = []
  for i in 0..<=(2 * self.n) {
    let (s, c) = @det.sin_cos(self.lo + self.step * i.to_double() / 2.0)
    if i % 2 == 0 {
      out.push((c, s, 1.0))
    } else {
      out.push((c / w, s / w, w))
    }
  }
  out
}

///|
/// One use of an edge followed in a chart: its parameters at even fractions of its way.
priv struct Trail {
  use_ : MUse
  path : Curved
  spots : Array[@values.Vec2]
}

///|
const SPOTS : Int32 = 32

///|
fn Trail::near(self : Trail, f : Double) -> @values.Vec2 raise FacesError {
  let g = if self.use_.forward { f } else { 1.0 - f }
  at(self.spots, (g * SPOTS.to_double()).round().to_int())
}

///|
/// Whether a use ends on the chart's axis, where the angle says nothing.
fn Model::ends_on_axis(
  self : Model,
  c : Chart,
  u : MUse,
) -> Bool raise FacesError {
  let p = self.edge(u.edge).path.at(if u.forward { 1.0 } else { 0.0 }).0
  !c.at(p, v2(0.0, 0.0)).1
}

///|
/// Puts the stretches of a loop between its places on the axis (each from the trail in `starts`
/// on) at the turns that make it go round its face: counter-clockwise in the chart where
/// `sign` is up, and within one turn. A sphere's seam, walked down to a pole and up again, lies
/// at both ends of the turn. Where no choice does, all stay.
fn stretch_turns(
  out : Array[Trail],
  starts : Array[Int32],
  sign : Double,
) -> Unit {
  let n = starts.length()
  if n < 2 || n > 6 {
    return
  }
  let part = (i : Int32) => {
    (starts[i], if i + 1 < n { starts[i + 1] } else { out.length() })
  }
  // twice the area each stretch walks round, and what a turn's shift does to it
  let spots = Array::makei(n, i => {
    let (a, b) = part(i)
    let list : Array[@values.Vec2] = []
    for k in a..<b {
      list.append(out[k].spots)
    }
    list
  })
  let mut choices = 1
  for _ in 1..<n {
    choices *= 3
  }
  let mut best : (Double, Array[Double])? = None
  for choice in 0..<choices {
    let shift = [0.0]
    let mut rest = choice
    for _ in 1..<n {
      // none, one on, one back
      shift.push([0.0, @values.TAU, -@values.TAU][rest % 3])
      rest = rest / 3
    }
    let walk : Array[@values.Vec2] = []
    for i, list in spots {
      for q in list {
        walk.push(v2(q.x + shift[i], q.y))
      }
    }
    let mut lo = 1.0e300
    let mut hi = -1.0e300
    let mut area = 0.0
    for i, q in walk {
      lo = fmin(lo, q.x)
      hi = fmax(hi, q.x)
      let next = walk[(i + 1) % walk.length()]
      area += (q.x - next.x) * (q.y + next.y)
    }
    if hi - lo <= @values.TAU + 1.0e-7 && area * sign > 1.0e-9 {
      let area = area.abs()
      match best {
        Some((b, _)) if b <= area => ()
        _ => best = Some((area, shift))
      }
    }
  }
  guard best is Some((_, shift)) else { return }
  for i in 0..<n {
    let (a, b) = part(i)
    for k in a..<b {
      let t = out[k]
      for j in 0..<t.spots.length() {
        t.spots[j] = v2(t.spots[j].x + shift[i], t.spots[j].y)
      }
    }
  }
}

///|
/// Follows a loop through the chart, its angles running on.
fn Model::follow(
  self : Model,
  c : Chart,
  l : Array[MUse],
  sign : Double,
) -> Array[Trail] raise FacesError {
  let out : Array[Trail] = []
  // from a place on the axis, if it goes through one
  let l = match l.search_by(u => self.ends_on_axis(c, u) catch { _ => false }) {
    Some(k) => [..l[k + 1:].to_owned(), ..l[:k + 1].to_owned()]
    None => l
  }
  // a first angle, from a point off the axis
  let mut near = v2(0.0, 0.0)
  let mut found = false
  for u in l {
    let path = self.edge(u.edge).path
    for f in [0.0, 0.5, 1.0] {
      let f = if u.forward { f } else { 1.0 - f }
      let (q, whole) = c.at(path.at(f).0, near)
      if whole && !found {
        near = q
        found = true
      }
    }
  }
  guard found else { raise Unsupported("an edge along an axis") }
  // where the way last went through the axis: angles after it may be off by a turn
  let mut axis : Int32? = None
  for k, u in l {
    let path = self.edge(u.edge).path
    let spots = []
    let mut lost = false
    for i in 0..<=SPOTS {
      let f = i.to_double() / SPOTS.to_double()
      let f = if u.forward { f } else { 1.0 - f }
      let (q, whole) = c.at(path.at(f).0, near)
      if !whole {
        lost = true
        if i == SPOTS {
          axis = Some(k + 1)
        }
      } else if lost {
        // an edge leaving the axis starts at the angle it goes on with
        for j in 0..<spots.length() {
          spots[j] = v2(q.x, spots[j].y)
        }
        lost = false
      }
      near = q
      spots.push(q)
    }
    out.push({ use_: u, path, spots, })
  }
  let starts = [0]
  for k, u in l {
    if k + 1 < l.length() && self.ends_on_axis(c, u) {
      starts.push(k + 1)
    }
  }
  if l.last() is Some(u) && self.ends_on_axis(c, u) {
    stretch_turns(out, starts, sign)
    return out
  }
  guard out.get(0) is Some(a) && out.last() is Some(b) else { return out }
  let gap = at(b.spots, SPOTS) - at(a.spots, 0)
  let turns = (gap.x / @values.TAU).round()
  if turns != 0.0 {
    guard axis is Some(k) else {
      raise Unsupported("a face all round an axis without a seam")
    }
    for i in k..<out.length() {
      let t = out[i]
      for j in 0..<t.spots.length() {
        t.spots[j] = v2(t.spots[j].x - turns * @values.TAU, t.spots[j].y)
      }
    }
  }
  if c.sup is Ring(_, _, _, _) && (gap.y / @values.TAU).round() != 0.0 {
    raise Unsupported("a face all round a tube without a seam")
  }
  out
}

///|
/// The least and greatest of a coordinate over the trails, a little beyond where an edge
/// turns back between two spots.
fn reach(
  trails : Array[Trail],
  read : (@values.Vec2) -> Double,
) -> (Double, Double) {
  let mut lo = 1.0e300
  let mut hi = -1.0e300
  for t in trails {
    for i, q in t.spots {
      let x = read(q)
      let mut pad = 0.0
      if i > 0 && i + 1 < t.spots.length() {
        let a = read(t.spots[i - 1])
        let b = read(t.spots[i + 1])
        if (a - x) * (b - x) > 0.0 {
          pad = fmax((a - x).abs(), (b - x).abs()) / 2.0
          if pad < 1.0e-9 {
            pad = 0.0
          }
        }
      }
      lo = fmin(lo, x - pad)
      hi = fmax(hi, x + pad)
    }
  }
  (lo, hi)
}

///|
/// Writes a face's surface and its edges' places on it, where they are to be made again.
fn Model::settle(self : Model, f : MFace) -> Unit raise FacesError {
  let mut missing = f.surface
    is (Cylinder(..)
    | Cone(..)
    | Sphere(..)
    | Torus(..)
    | BallPatch(..)
    | Blend(..)) &&
    f.nurbs is None
  for l in f.loops {
    for u in l {
      if u.pcurve is None {
        missing = true
      }
    }
  }
  if !missing {
    return
  }
  if f.surface is Blend(..) && !(f.sup is Other(_)) {
    f.surface = f.sup.surface()
  }
  match f.surface {
    Plane(origin~, u_axis~, v_axis~) =>
      self.settle_flat(f, origin, u_axis, v_axis)
    PlaneThrough(origin~, u_point~, v_point~) =>
      self.settle_flat(f, origin, u_point - origin, v_point - origin)
    Cylinder(..) | Cone(..) | Sphere(..) | Torus(..) => self.settle_turned(f)
    _ => raise Unsupported("a new edge on \{f.sup.name()}")
  }
}

///|
fn Model::settle_flat(
  self : Model,
  f : MFace,
  o : @values.Vec3,
  du : @values.Vec3,
  dv : @values.Vec3,
) -> Unit raise FacesError {
  let a = du.dot(du)
  let b = du.dot(dv)
  let c = dv.dot(dv)
  let det = a * c - b * b
  let flat = (h : @geom.HPoint) => {
    let v = v3(h.x - h.w * o.x, h.y - h.w * o.y, h.z - h.w * o.z)
    let e = v.dot(du)
    let g = v.dot(dv)
    v3((e * c - g * b) / det, (g * a - e * b) / det, h.w)
  }
  let mut lo = v2(1.0e300, 1.0e300)
  let mut hi = v2(-1.0e300, -1.0e300)
  let grow = (x : Double, y : Double) => {
    lo = v2(fmin(lo.x, x), fmin(lo.y, y))
    hi = v2(fmax(hi.x, x), fmax(hi.y, y))
  }
  for l in f.loops {
    for u in l {
      if u.pcurve is None {
        u.pcurve = Some(flat_image(self.edge(u.edge).path, flat))
      }
      match u.pcurve {
        Some(Spline(points~, ..)) =>
          for p in points {
            grow(p.x, p.y)
          }
        Some(RationalSpline(homogeneous~, ..)) =>
          for p in homogeneous {
            grow(p.x / p.z, p.y / p.z)
          }
        None => ()
      }
    }
  }
  guard lo.x < hi.x && lo.y < hi.y else {
    raise Unsupported("a face shrunk to nothing")
  }
  f.domain = ((lo.x, hi.x), (lo.y, hi.y))
}

///|
/// The image in a plane's parameters of an edge's own curve.
fn flat_image(
  path : Curved,
  flat : (@geom.HPoint) -> @values.Vec3,
) -> @brep.Curve2 raise FacesError {
  let (t0, t1) = path.interval
  let cut = (knots : Array[Double], net : Array[@geom.HPoint]) => {
    let p = knots.length() - net.length() - 1
    if at(knots, p) == t0 && at(knots, net.length()) == t1 {
      (knots, net)
    } else {
      @nurbs.restrict_row(p, knots, net, (t0, t1)) catch {
        e => raise Broken("trimming an edge: \{e.to_string()}")
      }
    }
  }
  let form = match path.form() {
    SurfaceIntersection(leader~, ..) => leader
    c => c
  }
  match form {
    Line(..) => {
      let p = flat(weighted(curve_at(form, t0).0, 1.0))
      let q = flat(weighted(curve_at(form, t1).0, 1.0))
      Spline(knots=[t0, t0, t1, t1], points=[v2(p.x, p.y), v2(q.x, q.y)])
    }
    Spline(knots~, points~) => {
      let (knots, net) = cut(knots, points.map(p => weighted(p, 1.0)))
      Spline(
        knots~,
        points=net.map(h => {
          let p = flat(h)
          v2(p.x, p.y)
        }),
      )
    }
    RationalSpline(knots~, homogeneous~) => {
      let (knots, net) = cut(knots, homogeneous)
      RationalSpline(knots~, homogeneous=net.map(flat))
    }
    _ => raise Unsupported("a polyline edge")
  }
}

///|
fn Model::settle_turned(self : Model, f : MFace) -> Unit raise FacesError {
  if !f.points.is_empty() {
    raise Unsupported("a face with a point for a boundary")
  }
  let c = Chart::of(f.sup, f.surface)
  let loops = f.loops.map(l => self.follow(c, l, f.sign))
  guard loops.get(0) is Some(outer) else {
    raise Unsupported("a face without edges")
  }
  let (lo, hi) = reach(outer, q => q.x)
  let eps = 1.0e-7
  if hi - lo > @values.TAU + eps {
    raise Unsupported("a face more than once round its axis")
  }
  let hi = fmin(hi, lo + @values.TAU)
  guard hi - lo > 1.0e-9 else { raise Unsupported("a face shrunk to nothing") }
  // As the original keeps each surface's net: one that ran all the way round still does, from
  // where it did, so the face still joins with its other part.
  let kept = c.old_net(f.was, self.size)
  let (from, till) = match kept {
    Some({ start: Some(a), .. }) => {
      let a = a + @values.TAU * ((lo - a + eps) / @values.TAU).floor()
      if hi <= a + @values.TAU + eps {
        (a, a + @values.TAU)
      } else {
        (lo, hi)
      }
    }
    _ => (lo, hi)
  }
  for i, l in loops {
    if i == 0 {
      continue
    }
    let (a, b) = reach(l, q => q.x)
    let k = ((0.5 * (lo + hi) - 0.5 * (a + b)) / @values.TAU).round() *
      @values.TAU
    if a + k < lo - eps || b + k > hi + eps {
      raise Unsupported("an opening across a round face's seam")
    }
    for t in l {
      for j in 0..<t.spots.length() {
        t.spots[j] = v2(t.spots[j].x + k, t.spots[j].y)
      }
    }
  }
  let all = []
  for l in loops {
    all.append(l)
  }
  let ends = reach(all, q => q.y)
  let mut w0 = ends.0
  let mut w1 = ends.1
  if f.sup is Cone(_, _, _) {
    if w0 < -1.0e-7 {
      raise Unsupported("a cone's face across its tip")
    }
    w0 = fmax(w0, 0.0)
  }
  if c.curls() {
    let most = if f.sup is Ball(_, _) { PI } else { @values.TAU }
    if w1 - w0 > most + eps {
      raise Unsupported("a face more than once round its tube")
    }
    w1 = fmin(w1, w0 + most)
  }
  guard w1 - w0 > 1.0e-9 else { raise Unsupported("a face shrunk to nothing") }
  let around_face = (fmax(lo, from), fmin(hi, till))
  let along_face = (w0, w1)
  if kept is Some({ along: (a, b), .. }) &&
    (f.sup is Cyl(_, _, _) || (f.sup is Cone(_, _, _) && a > 0.0)) {
    w0 = fmin(w0, a)
    w1 = fmax(w1, b)
  }
  let (lo, hi) = (from, till)
  let turns = Turns::over(lo, hi)
  let first = f.sign > 0.0
  // the profile's control points as (radius, height, weight), and its knots
  let (profile, knots, tube) = match f.sup {
    Cyl(_, _, r) => ([(r, w0, 1.0), (r, w1, 1.0)], [w0, w0, w1, w1], None)
    Cone(_, _, k) =>
      ([(k * w0, w0, 1.0), (k * w1, w1, 1.0)], [w0, w0, w1, w1], None)
    Ball(_, r) => {
      let t = Turns::over(w0, w1)
      (t.net().map(p => (r * p.0, r * p.1, p.2)), span_knots(t.n), Some(t))
    }
    Ring(_, _, major, r) => {
      let t = Turns::over(w0, w1)
      (
        t.net().map(p => (major + r * p.0, r * p.1, p.2)),
        span_knots(t.n),
        Some(t),
      )
    }
    _ => raise Broken("a turned face on no axis")
  }
  let spokes = turns.net()
  let point = (s : (Double, Double, Double), p : (Double, Double, Double)) => {
    weighted(
      c.o + c.z.scale(p.1) + c.x.scale(p.0 * s.0) + c.y.scale(p.0 * s.1),
      s.2 * p.2,
    )
  }
  let net = if first {
    spokes.map(s => profile.map(p => point(s, p)))
  } else {
    profile.map(p => spokes.map(s => point(s, p)))
  }
  let around = span_knots(turns.n)
  let (u_knots, v_knots) = if first { (around, knots) } else { (knots, around) }
  f.nurbs = Some(RationalSpline(u_knots~, v_knots~, homogeneous=net))
  let range = match tube {
    None => (w0, w1)
    Some(_) => (0.0, 1.0)
  }
  let part = if tube is None && kept is Some(_) {
    (
      (turns.param(around_face.0).0, turns.param(around_face.1).0),
      along_face,
    )
  } else {
    ((0.0, 1.0), range)
  }
  f.domain = if first { part } else { (part.1, part.0) }
  let frame : @brep.Frame = { origin: c.o, x_axis: c.x, y_axis: c.y, }
  f.surface = match f.sup {
    Cyl(_, _, r) => Cylinder(frame~, radius=r)
    Cone(_, _, k) =>
      Cone(
        frame={ ..frame, origin: c.o + c.z.scale(w1), },
        radius_at_origin=k * w1,
        half_angle=@det.atan(k),
      )
    Ball(_, r) => Sphere(frame~, radius=r)
    Ring(_, _, major, r) =>
      Torus(
        frame~,
        major_radius=major,
        minor_radius=r,
        tube_start=near_angle(w0, 0.0),
      )
    _ => f.surface
  }
  // sizes to weigh parameter errors by
  let wide = match f.sup {
    Cyl(_, _, r) => r
    Cone(_, _, k) => k * w1
    Ball(_, r) => r
    Ring(_, _, major, r) => major + r
    _ => 1.0
  }
  let tall = match f.sup {
    Ball(_, r) | Ring(_, _, _, r) => r
    _ => 1.0
  }
  for l in loops {
    for t in l {
      let read = (g : Double) => {
        let (p, d) = t.path.at(g)
        let (q, whole) = c.at(p, t.near(g))
        let q = if whole { q } else { v2(t.near(g).x, q.y) }
        let r = c.rate(p, d)
        let (u, du) = turns.param(q.x)
        let (w, dw) = match tube {
          None => (q.y, 1.0)
          Some(s) => s.param(q.y)
        }
        (v2(u, w), v2(du * r.x, dw * r.y))
      }
      let weigh = v2(
        wide * (hi - lo),
        match tube {
          None => 1.0
          Some(_) => tall * (w1 - w0)
        },
      )
      let made = fitted(read, t.path.interval, weigh, range)
      t.use_.pcurve = Some(if first { made } else { swapped(made) })
    }
  }
}

///|
fn swapped(c : @brep.Curve2) -> @brep.Curve2 {
  match c {
    Spline(knots~, points~) =>
      Spline(knots~, points=points.map(p => v2(p.y, p.x)))
    RationalSpline(knots~, homogeneous~) =>
      RationalSpline(
        knots~,
        homogeneous=homogeneous.map(p => v3(p.y, p.x, p.z)),
      )
  }
}

///|
/// How far a parameter-space curve may leave the edge's own.
const ON_FACE : Double = 1.0e-8

///|
/// A parameter-space curve over `interval` through `read` at every fraction: straight where
/// that is exact, else cubic spans matched in point and rate.
fn fitted(
  read : (Double) -> (@values.Vec2, @values.Vec2) raise FacesError,
  interval : (Double, Double),
  weigh : @values.Vec2,
  range : (Double, Double),
) -> @brep.Curve2 raise FacesError {
  let (t0, t1) = interval
  // on the net's edge exactly, where only rounding is between
  let tidy = (p : @values.Vec2) => {
    let near = (x : Double, a : Double, b : Double, w : Double) => {
      if (x - a).abs() * w <= 1.0e-9 {
        a
      } else if (x - b).abs() * w <= 1.0e-9 {
        b
      } else {
        x
      }
    }
    v2(near(p.x, 0.0, 1.0, weigh.x), near(p.y, range.0, range.1, weigh.y))
  }
  let off = (p : @values.Vec2, q : @values.Vec2) => {
    fmax((p.x - q.x).abs() * weigh.x, (p.y - q.y).abs() * weigh.y)
  }
  let a = read(0.0)
  let b = read(1.0)
  let mut straight = true
  for f in [0.5, 0.25, 0.75, 0.1, 0.9] {
    if off(read(f).0, a.0 + (b.0 - a.0).scale(f)) > 1.0e-9 {
      straight = false
      break
    }
  }
  if straight {
    return Spline(knots=[t0, t0, t1, t1], points=[tidy(a.0), tidy(b.0)])
  }
  let knots = [t0]
  let points = [tidy(a.0)]
  fn span(
    f0 : Double,
    p : (@values.Vec2, @values.Vec2),
    f1 : Double,
    q : (@values.Vec2, @values.Vec2),
    depth : Int32,
  ) -> Unit raise FacesError {
    let h = f1 - f0
    let c1 = p.0 + p.1.scale(h / 3.0)
    let c2 = q.0 - q.1.scale(h / 3.0)
    let mut worst = 0.0
    for f in [0.5, 0.25, 0.75] {
      let g = 1.0 - f
      let m = p.0.scale(g * g * g) +
        c1.scale(3.0 * g * g * f) +
        c2.scale(3.0 * g * f * f) +
        q.0.scale(f * f * f)
      worst = fmax(worst, off(m, read(f0 + h * f).0))
    }
    if (worst > ON_FACE || depth < 2) && depth < 14 {
      let m = f0 + 0.5 * h
      let r = read(m)
      span(f0, p, m, r, depth + 1)
      span(m, r, f1, q, depth + 1)
    } else {
      let k = t0 + (t1 - t0) * f0
      for _ in 0..<3 {
        knots.push(k)
      }
      points.append([tidy(c1), tidy(c2), tidy(q.0)])
    }
  }

  span(0.0, a, 1.0, b, 0)
  for _ in 0..<4 {
    knots.push(t1)
  }
  Spline(knots~, points~)
}
