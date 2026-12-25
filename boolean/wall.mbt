// Not a port (see error.mbt): the wall a free-form curve sweeps along a straight line, as an
// extruded spline leaves it. Distances from it are distances from the curve seen along the
// line; its chart is the curve's parameter as an angle (a whole turn when the curve closes,
// half a turn else, so that both ends stay apart) and the height.

///|
priv struct Wall {
  /// A point the heights count from, and the unit direction.
  o : @values.Vec3
  z : @values.Vec3
  /// The record's own curve, and that seen along `z`, at height 0.
  base : SplineCrv
  flat : SplineCrv
  lo : Double
  hi : Double
  closed : Bool
  /// Whether a closed curve has a corner where it closes.
  corner : Bool
  /// The angle the curve runs over, and the length of an angle of 1.
  turn : Double
  rho : Double
  /// The curve in nearly straight stretches: where they start and end.
  ts : Array[Double]
  ps : Array[@values.Vec3]
  /// How far the curve may leave each stretch's chord.
  sags : Array[Double]
}

///|
/// The point of the curve nearest a point, seen along the wall.
priv struct Foot {
  u : Double
  /// How far past an open curve's end, negative before its start.
  past : Double
  /// The unit tangent there, and the normal: `d × z`.
  d : @values.Vec3
  n : @values.Vec3
  /// The signed distance, positive on the normal's side.
  off : Double
}

///|
/// `None` when the curve isn't smooth, stands still, or runs straight.
fn Wall::new(
  knots : Array[Double],
  ctrl : Array[@geom.HPoint],
  rational : Bool,
  z : @values.Vec3,
) -> Wall? {
  guard SplineCrv::new(knots, ctrl, rational) is Some(base) else { return None }
  let n = ctrl.length()
  let (lo, hi) = base.domain()
  if knots[0] != lo ||
    knots[knots.length() - 1] != hi ||
    !ctrl.iter().all(h => h.w > 0.0) {
    return None
  }
  let o = ctrl[0].xyz().scale(1.0 / ctrl[0].w)
  let down = ctrl.map(h => {
    let k = h.xyz().dot(z) - h.w * o.dot(z)
    let p = along(h.xyz(), -k, z)
    ({ x: p.x, y: p.y, z: p.z, w: h.w, } : @geom.HPoint)
  })
  guard SplineCrv::new(knots, down, rational) is Some(flat) else { return None }
  let ts = [lo]
  for i in base.p..<n {
    let (a, b) = (knots[i], knots[i + 1])
    if b > a {
      // the denser, the fewer spans there are
      let m = if n < 40 { 12 } else { 6 }
      for k in 1..<m {
        ts.push(a + (b - a) * k.to_double() / m.to_double())
      }
      ts.push(b)
    }
  }
  let ps = ts.map(t => flat.at(t).0)
  let sags = []
  let mut length = 0.0
  let mut size = 0.0
  for i in 1..<ts.length() {
    let mut off = 0.0
    for f in [0.25, 0.5, 0.75] {
      let p = flat.at(ts[i - 1] + f * (ts[i] - ts[i - 1])).0
      off = dmax(off, apart_from(p, ps[i - 1], ps[i]))
    }
    sags.push(1.5 * off + 1.0e-12)
    length += ps[i].dist(ps[i - 1])
    size = dmax(size, ps[i].dist(ps[0]))
  }
  if !(length > 1.0e-4) {
    return None
  }
  let mean = length / (hi - lo)
  let way = (t : Double) => flat.at(t).1
  for t in ts {
    if !(way(t).len() > 1.0e-4 * mean) {
      return None
    }
  }
  // no corners inside
  for i in (base.p + 1)..<n {
    if knots[i] > lo && knots[i] < hi && knots[i + base.p - 1] == knots[i] {
      let step = 1.0e-9 * (hi - lo)
      let a = unit_or_z(way(knots[i] - step))
      let b = unit_or_z(way(knots[i] + step))
      if !(a.dist(b) < 1.0e-5) {
        return None
      }
    }
  }
  let closed = ps[0].dist(ps[ps.length() - 1]) < 1.0e-7 &&
    base.at(lo).0.dist(base.at(hi).0) < 1.0e-7
  // a straight one is a plane in disguise
  let far = ps.fold(init=ps[0], (a, p) => {
    if p.dist(ps[0]) > a.dist(ps[0]) {
      p
    } else {
      a
    }
  })
  let mut wide = 0.0
  for p in ps {
    wide = dmax(wide, apart_from(p, ps[0], far))
  }
  if !(wide > 1.0e-4) {
    return None
  }
  let corner = closed && unit_or_z(way(lo)).dist(unit_or_z(way(hi))) > 1.0e-5
  let turn = if closed { TAU } else { PI }
  Some({
    o,
    z,
    base,
    flat,
    lo,
    hi,
    closed,
    corner,
    turn,
    rho: length / turn,
    ts,
    ps,
    sags,
  })
}

///|
/// The distance of a point from a stretch.
fn apart_from(p : @values.Vec3, a : @values.Vec3, b : @values.Vec3) -> Double {
  let d = b - a
  let l = d.dot(d)
  let t = if l > 0.0 { clamp((p - a).dot(d) / l, 0.0, 1.0) } else { 0.0 }
  along(a, t, d).dist(p)
}

///|
fn Wall::height(self : Wall, p : @values.Vec3) -> Double {
  (p - self.o).dot(self.z)
}

///|
fn Wall::angle(self : Wall, u : Double) -> Double {
  self.turn * ((u - self.lo) / (self.hi - self.lo))
}

///|
/// The parameter at an angle.
fn Wall::at_angle(self : Wall, th : Double) -> Double {
  let th = if self.closed && (th < -1.0e-9 || th > TAU + 1.0e-9) {
    near_angle(th, PI)
  } else {
    th
  }
  clamp(self.lo + th / self.turn * (self.hi - self.lo), self.lo, self.hi)
}

///|
/// The unit tangent and normal at `u`.
fn Wall::sides(self : Wall, u : Double) -> (@values.Vec3, @values.Vec3) {
  let d = unit_or_z(self.flat.at(u).1)
  (d, d.cross(self.z))
}

///|
fn Wall::foot(self : Wall, p : @values.Vec3) -> Foot {
  let p = along(p, -self.height(p), self.z)
  let n = self.sags.length()
  let chords = Array::makei(n, i => apart_from(p, self.ps[i], self.ps[i + 1]))
  let mut least = inf
  for i in 0..<n {
    least = dmin(least, chords[i] + self.sags[i])
  }
  let mut u = self.lo
  let mut best = inf
  let see = (t : Double) => {
    let d = self.flat.at(t).0.dist(p)
    if d < best {
      best = d
      u = t
    }
  }
  for i in 0..<n {
    if chords[i] - self.sags[i] > least {
      continue
    }
    let slope = (t : Double) => {
      let (c, d1, d2) = self.flat.at(t)
      let v = c - p
      (v.dot(d1), d1.dot(d1) + v.dot(d2))
    }
    let mut lo = self.ts[i]
    let mut hi = self.ts[i + 1]
    let (a, _) = slope(lo)
    let (b, _) = slope(hi)
    if a >= 0.0 {
      see(lo)
    }
    if b <= 0.0 {
      see(hi)
    }
    if a < 0.0 && b > 0.0 {
      let mut t = lo + (hi - lo) * (-a / (b - a))
      for _ in 0..<60 {
        let (g, h) = slope(t)
        if g > 0.0 {
          hi = t
        } else {
          lo = t
        }
        let mut next = t - g / h
        if !(h > 0.0) || !(next > lo && next < hi) {
          next = 0.5 * (lo + hi)
        }
        let step = (next - t).abs()
        t = next
        if step <= 1.0e-15 * (1.0 + t.abs()) {
          break
        }
      }
      see(t)
    }
  }
  let (d, m) = self.sides(u)
  let v = p - self.flat.at(u).0
  if u == self.lo || u == self.hi {
    if self.corner {
      let (e, k) = self.sides(if u == self.lo { self.hi } else { self.lo })
      let mean = unit_or_z(m + k)
      let side = if v.dot(mean) < 0.0 { -1.0 } else { 1.0 }
      if v.len() > 1.0e-9 {
        return {
          u,
          past: 0.0,
          d: unit_or_z(d + e),
          n: unit_or_z(v.scale(side)),
          off: side * v.len(),
        }
      }
    }
    if !self.closed {
      let past = v.dot(d)
      if (past > 0.0) == (u == self.hi) {
        return { u, past, d, n: m, off: v.dot(m), }
      }
    }
  }
  { u, past: 0.0, d, n: m, off: v.dot(m), }
}

///|
/// The curve lifted to height `h`.
fn Wall::lifted(self : Wall, h : Double) -> SplineCrv {
  {
    ..self.flat,
    ctrl: self.flat.ctrl.map(c => {
      let p = along(c.xyz(), h * c.w, self.z)
      { x: p.x, y: p.y, z: p.z, w: c.w, }
    }),
  }
}

///|
/// The curve in which a plane not along the wall cuts it: the record's own curve with each
/// control point moved along the wall into the plane, which is exact.
fn Wall::sliced(self : Wall, o : @values.Vec3, n : @values.Vec3) -> SplineCrv {
  let c = n.dot(self.z)
  {
    ..self.base,
    ctrl: self.base.ctrl.map(h => {
      let p = along(h.xyz(), -(h.xyz().dot(n) - h.w * o.dot(n)) / c, self.z)
      { x: p.x, y: p.y, z: p.z, w: h.w, }
    }),
  }
}

///|
/// Whether a surface runs along the wall's direction, over a region of the given size.
fn Wall::runs_with(self : Wall, s : Srf, size : Double) -> Bool {
  match s {
    Plane(n~, ..) => n.dot(self.z).abs() * size < SQUARE
    Cylinder(a, r~) => a.z.cross(self.z).len() * (size + r) < 1.0e-7
    Wall(w) => w.z.cross(self.z).len() * size < 1.0e-7
    _ => false
  }
}

///|
/// The parameters where the curve at height `h` crosses (true) or only touches (false) a
/// surface that runs with the wall. `None` where they run together for a while.
fn Wall::meets(
  self : Wall,
  h : Double,
  s : Srf,
  eps : Double,
) -> Array[(Double, Bool)]? {
  let c = self.lifted(h)
  let off = (t : Double) => s.dist(c.at(t).0)
  for i in 1..<self.ts.length() {
    let (a, b) = (self.ts[i - 1], self.ts[i])
    if self.ps[i].dist(self.ps[i - 1]) > 1.0e-3 &&
      [a, 0.5 * (a + b), b].iter().all(t => off(t).abs() < 1.0e-8) {
      return None
    }
  }
  guard curve_field(
      Spline(c),
      self.lo,
      self.hi,
      p => (s.dist(p), s.grad(p)),
      1,
      eps,
      at=self.ts,
    )
    is At(ts) else {
    return None
  }
  let ts = ts.filter(t => off(t).abs() <= eps)
  let n = ts.length()
  if n == 0 {
    return Some([])
  }
  // over a closed curve's start: one meeting when the way there stays within the tolerance
  if self.closed && n > 1 {
    let mut most = 0.0
    for k in 0..<17 {
      let f = k.to_double() / 16.0
      most = dmax(
        most,
        dmax(
          off(self.lo + f * (ts[0] - self.lo)).abs(),
          off(self.hi + f * (ts[n - 1] - self.hi)).abs(),
        ),
      )
    }
    if most <= eps {
      ts.pop() |> ignore
    }
  }
  let n = ts.length()
  let side = (a : Double, b : Double) => {
    // the farthest off between two meetings
    let mut most = 0.0
    for f in [0.5, 0.25, 0.75, 0.1, 0.9] {
      let d = off(a + f * (b - a))
      if d.abs() > most.abs() {
        most = d
      }
    }
    most
  }
  let sides = []
  for i in 0..<(n + 1) {
    let a = if i > 0 { ts[i - 1] } else { self.lo }
    let b = if i < n { ts[i] } else { self.hi }
    sides.push(if b > a { side(a, b) } else { 0.0 })
  }
  if self.closed {
    let ends = if sides[0].abs() > sides[n].abs() { sides[0] } else { sides[n] }
    sides[0] = ends
    sides[n] = ends
  }
  Some(
    Array::makei(n, i => {
      let (a, b) = (sides[i], sides[i + 1])
      // (at an open curve's end it is taken to cross)
      (ts[i], !(a * b > 0.0))
    }),
  )
}

///|
/// The wall's crossing with a plane.
fn plane_wall(
  p : Srf,
  w : Wall,
  region : Box,
  eps : Double,
) -> Array[Section] raise BooleanError {
  guard p is Plane(o~, n~, ..) else { return [] }
  if w.runs_with(p, region.diagonal()) {
    return rulings(w, p, region, eps)
  }
  if n.dot(w.z).abs() < 1.0e-5 {
    raise NotCovered("a plane all but along a spline surface")
  }
  [
    {
      crv: Spline(w.sliced(o, n)),
      t0: w.lo,
      t1: w.hi,
      closed: w.closed,
      tangent: false,
      traced: false,
    },
  ]
}

///|
/// The straight lines in which the wall meets a surface that runs with it.
fn rulings(
  w : Wall,
  s : Srf,
  region : Box,
  eps : Double,
) -> Array[Section] raise BooleanError {
  let h = w.height(region.center())
  let strips = w.strips(s)
  let met = if strips.is_empty() {
    w.meets(h, s, eps)
  } else {
    Some(w.meets_beside(h, s, strips, eps))
  }
  guard met is Some(ts) else {
    raise NotCovered(
      "a spline surface that runs along a \{s.name()} part of the way",
    )
  }
  let c = w.lifted(h)
  ts.map(t => straight(c.at(t.0).0, w.z, region, !t.1))
}

///|
/// The wall's crossing with a surface other than a plane.
fn wall_other(
  w : Wall,
  s : Srf,
  region : Box,
  known : Array[@values.Vec3],
  eps : Double,
) -> Array[Section] raise BooleanError {
  if w.runs_with(s, region.diagonal()) {
    return rulings(w, s, region, eps)
  }
  match s {
    Cylinder(_, ..) | Cone(_, ..) | Sphere(_, ..) =>
      traced(Wall(w), s, region, known, eps) catch {
        // (where they touch on the way, the search finds the point and the ways on)
        NotCovered(_) => searched(Wall(w), s, region, known, eps)
        e => raise e
      }
    _ => searched(Wall(w), s, region, known, eps)
  }
}

///|
/// Where the piece `[t0, t1]` of a curve meets the wall.
fn Wall::curve(
  self : Wall,
  c : Crv,
  t0 : Double,
  t1 : Double,
  eps : Double,
) -> Meets raise BooleanError {
  let s = Srf::Wall(self)
  guard c is Line(p, d) else {
    let mut small = inf
    for i in 1..<self.ps.length() {
      small = dmin(small, 0.5 * self.ps[i].dist(self.ps[i - 1]))
    }
    let at = near_stations(
      c,
      t0,
      t1,
      clamp(small, 0.01, 2.0),
      p => {
        let f = self.foot(p)
        let q = along(self.flat.at(f.u).0, self.height(p), self.z)
        (q, q.dist(p))
      },
      eps,
    )
    for t in c.stations(t0, t1, 64, per_span=8) {
      at.push(t)
    }
    at.sort()
    at.dedup()
    return match
      curve_field(c, t0, t1, p => (s.dist(p), s.grad(p)), 1, eps, at~) {
      Along => Along
      At(ts) => At(ts.filter(t => s.dist(c.at(t)).abs() <= eps))
    }
  }
  let mut runs = true
  for i in 0..<12 {
    let t = t0 + (t1 - t0) * i.to_double() / 11.0
    if s.dist(c.at(t)).abs() > eps {
      runs = false
      break
    }
  }
  if runs {
    return Along
  }
  let across = along(d, -d.dot(self.z), self.z)
  if across.len() * (t1 - t0) <= 1.0e-3 * eps {
    return At([])
  }
  // the plane of the line and the wall's direction
  let x = unit_or_z(across)
  let n = self.z.cross(x)
  let plane = Srf::Plane(o=p, x~, y=n.cross(x), n~)
  let out = []
  let add = (q : @values.Vec3) => {
    let t = (q - p).dot(across) / across.dot(across)
    if t >= t0 &&
      t <= t1 &&
      !out.iter().any(o => (o - t).abs() * across.len() <= 1.0e-9) {
      out.push(t)
    }
  }
  if self.meets(0.0, plane, eps) is Some(ts) {
    for t in ts {
      add(self.flat.at(t.0).0)
    }
  }
  if !self.closed {
    // past an end by less than the tolerance
    for i in [0, self.ps.length() - 1] {
      if plane.dist(self.ps[i]).abs() <= eps &&
        !out
        .iter()
        .any(t => {
          let q = c.at(t)
          along(q, -self.height(q), self.z).dist(self.ps[i]) <= 4.0 * eps
        }) {
        add(self.ps[i])
      }
    }
  }
  out.sort()
  At(out)
}

///|
/// Where the ray from `p` along the unit `d` meets the wall, `None` where it grazes it.
fn Wall::ray(self : Wall, p : @values.Vec3, d : @values.Vec3) -> Array[Double]? {
  let across = along(d, -d.dot(self.z), self.z)
  if across.len() < 1.0e-3 {
    return None
  }
  let x = unit_or_z(across)
  let n = self.z.cross(x)
  let plane = Srf::Plane(o=p, x~, y=n.cross(x), n~)
  // near the ends, or the seam, another ray tells
  for i in [0, self.ps.length() - 1] {
    if plane.dist(self.ps[i]).abs() < 1.0e-5 {
      return None
    }
  }
  guard self.meets(0.0, plane, 1.0e-7) is Some(ts) else { return None }
  let out = []
  for t in ts {
    let (q, _, _) = self.flat.at(t.0)
    if !t.1 || self.sides(t.0).1.dot(x).abs() < 1.0e-3 {
      return None
    }
    out.push((q - p).dot(across) / across.dot(across))
  }
  Some(out)
}

///|
/// Whether two walls are one within `eps` near `at`, and whether their normals agree.
fn Wall::same(
  self : Wall,
  o : Wall,
  at : @values.Vec3,
  size : Double,
  eps : Double,
) -> Bool? {
  if self.z.cross(o.z).len() * size > eps || self.closed != o.closed {
    return None
  }
  for pair in [(self, o), (o, self)] {
    let (a, b) = pair
    let h = a.height(at)
    for i in 0..<a.ts.length() {
      let f = b.foot(along(a.ps[i], h, a.z))
      if f.off.abs() > eps || f.past.abs() > eps {
        return None
      }
    }
  }
  let mid = self.ts.length() / 2
  let n = self.sides(self.ts[mid]).1
  Some(o.foot(self.ps[mid]).n.dot(n) > 0.0)
}

///|
/// The wall a record's surface is, whether its first parameter is the curve's, and the
/// other's range and the height that stands for; `None` when it is none.
fn read_wall(s : @brep.Surface) -> (Wall, Bool, (Double, Double), Double)? {
  let (uk, vk, rows, rational) = match s {
    Spline(u_knots~, v_knots~, points~) =>
      (u_knots, v_knots, points.map(row => row.map(hom)), false)
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (u_knots, v_knots, homogeneous, true)
    _ => return None
  }
  guard rows.get(0) is Some(r0) else { return None }
  if rows.any(row => row.length() != r0.length()) {
    return None
  }
  let first = r0.length() == 2 && rows.length() > 2
  if !first && !(rows.length() == 2 && r0.length() > 2) {
    return None
  }
  let (low, high) = if first {
    (rows.map(row => row[0]), rows.map(row => row[1]))
  } else {
    (r0, rows[1])
  }
  let (tk, hk) = if first { (uk, vk) } else { (vk, uk) }
  if hk.length() != 4 || !(hk[1] < hk[2]) {
    return None
  }
  let point = (h : @geom.HPoint) => h.xyz().scale(1.0 / h.w)
  let d = point(high[0]) - point(low[0])
  for i, h in low {
    if !((h.w - high[i].w).abs() <= 1.0e-12 * h.w.abs()) ||
      !((point(high[i]) - point(h)).dist(d) <= 1.0e-9 * (1.0 + d.len())) {
      return None
    }
  }
  guard d.len() > 1.0e-6 && unit(d) is Some(z) else { return None }
  guard Wall::new(tk, low, rational, z) is Some(w) else { return None }
  Some((w, first, (hk[1], hk[2]), d.len()))
}

///|
/// The wall over the region as patches.
fn Wall::patches(self : Wall, region : Box) -> Array[Coords] raise BooleanError {
  let h = self.height(region.center())
  let half = 0.5 * region.diagonal() + 1.0e-3
  let (low, high) = (self.lifted(h - half), self.lifted(h + half))
  let p = self.flat.p
  let ks = distinct(self.flat.knots, p, self.flat.ctrl.length())
  let out = []
  for i in 1..<ks.length() {
    let (_, a) = restricted(p, low.knots, low.ctrl, ks[i - 1], ks[i])
    let (_, b) = restricted(p, high.knots, high.ctrl, ks[i - 1], ks[i])
    if a.length() != p + 1 || b.length() != p + 1 {
      raise Failed("a span of a wall isn't one")
    }
    let net = []
    for j in 0..<(p + 1) {
      net.push(a[j])
      net.push(b[j])
    }
    out.push(Coords::new(p, 1, net))
  }
  out
}
