// Not a port (see error.mbt): a spline profile turned about an axis it ends on: noses, bells
// and eggs. Such a net has a pole, where a whole row of it is one point and its parameters
// tell nothing, so it isn't worked with as a net: every question is one about the profile in
// the half plane that turns, where a pole is a point like any other. The surface is the whole
// turn, whatever part of it a face has, and its chart is a sphere's: the angle times a length
// and the profile's parameter times one.

///|
priv struct Spun {
  a : Axis
  /// The profile over the frame's x (its distance from the axis) and z.
  prof : Crv
  lo : Double
  hi : Double
  /// The length of a unit of angle, and of the profile's parameter.
  r : Double
  l : Double
  /// Whether the profile starts on the axis, and whether it ends there.
  poles : (Bool, Bool)
  /// The poles where the profile runs up the axis, as the corner of a round that sweeps its
  /// turn does: the spike there bends more sharply round than `round` over this length.
  spikes : Array[(@values.Vec3, @values.Vec3)]
  /// The whole turn as a net, for what goes by patches.
  skin : Net
  round : Double
  /// The integrals of the profile up to parameters, for areas and volumes.
  sums : Array[(Double, Turned3)]
  /// The stations of a short profile, for its nearest points.
  stops : (Array[Double], Array[@values.Vec3])?
  last : Ref[(@values.Vec3, SpunFoot)?]
}

///|
/// Integrals along a profile (x, z): of x z', of x (x z' - z x') and of x times its length.
priv struct Turned3 {
  a : Double
  b : Double
  l : Double
}

///|
/// The point of a spun surface nearest a point.
priv struct SpunFoot {
  v : Double
  /// Its distance from the axis.
  rho : Double
  /// The way out from the axis there, along the turn, along the profile and the normal.
  out : @values.Vec3
  e : @values.Vec3
  d : @values.Vec3
  n : @values.Vec3
  speed : Double
  off : Double
  /// How far past an open end of the profile it is, along the profile.
  past : Double
  far : Double
  /// How the surface bends away from its normal along the profile, and along the turn.
  bends : (Double, Double)
}

///|
/// A net that is a profile turned about an axis which the profile meets at an end or both;
/// `None` for every other.
fn read_spun(net : NetData?) -> (Srf, FaceMap, Double)? raise BooleanError {
  guard net is Some((uk, vk, rows)) && rows.get(0) is Some(r0) else {
    return None
  }
  let (nu, nv) = (rows.length(), r0.length())
  if rows.any(row => row.length() != nv || row.iter().any(h => !(h.w > 0.0))) {
    return None
  }
  for first in [true, false] {
    let (n, m) = if first { (nu, nv) } else { (nv, nu) }
    let at = (i : Int32, j : Int32) => {
      if first {
        rows[i][j]
      } else {
        rows[j][i]
      }
    }
    let (tk, pk) = if first { (uk, vk) } else { (vk, uk) }
    let col = (j : Int32) => Array::makei(n, i => at(i, j))
    if n < 3 || n % 2 == 0 || m < 2 || tk.length() != n + 3 {
      continue
    }
    let one = (j : Int32) => {
      let p = vec3_of(at(0, j))
      (0).until(n).all(i => vec3_of(at(i, j)).dist(p) < 1.0e-9)
    }
    let poles = (one(0), one(m - 1))
    if !(poles.0 || poles.1) {
      continue
    }
    let o = vec3_of(at(0, if poles.0 { 0 } else { m - 1 }))
    // the widest circle gives the axis
    let mut best : (Int32, @values.Vec3, @values.Vec3, Double)? = None
    for j in 0..<m {
      if !one(j) && line_circle(col(j)) is Some((c, z, r)) {
        if !(best is Some((_, _, _, b)) && b >= r) {
          best = Some((j, c, z, r))
        }
      }
    }
    guard best is Some((wide, c, z, r)) && r > 1.0e-6 else { continue }
    if along(c - o, -(c - o).dot(z), z).len() > 1.0e-7 {
      continue
    }
    let start = vec3_of(at(0, wide)) - c
    guard unit(along(start, -start.dot(z), z)) is Some(x) else { continue }
    // the turn runs up
    let w0 = at(0, wide).w
    let turn = (a : Axis) => {
      arc_spans(
        tk,
        Array::makei(n, i => {
          let h = at(i, wide)
          let (x, y, _) = a.in_frame(vec3_of(h))
          (x / r * h.w / w0, y / r * h.w / w0, h.w / w0)
        }),
      )
    }
    let a : Axis = { o, x, y: z.cross(x), z, }
    guard turn(a) is Some(spans) else { continue }
    let a : Axis = if spans[0].dir > 0.0 {
      a
    } else {
      { o, x, y: x.cross(z), z: -z, }
    }
    guard turn(a) is Some(spans) else { continue }
    // every line across is the first one, turned
    let line = Array::makei(m, j => {
      let h = at(0, j)
      let (x, y, z) = a.in_frame(vec3_of(h))
      (x, y, z, h.w)
    })
    let mut whole = line.all(q => q.1.abs() < 1.0e-7)
    for i in 0..<n {
      let t = at(i, wide)
      let (cx, cy, _) = a.in_frame(vec3_of(t))
      for j in 0..<m {
        let h = at(i, j)
        let (x, y, z) = a.in_frame(vec3_of(h))
        let (r1, _, z1, w1) = line[j]
        let q = @values.vec3(x - r1 * cx / r, y - r1 * cy / r, z - z1)
        if q.len() > 1.0e-7 || (h.w * w0 - t.w * w1).abs() > 1.0e-9 * h.w * w0 {
          whole = false
        }
      }
    }
    if !whole {
      continue
    }
    // the profile lies on the axis' own side of it, wherever its widest point is
    let mean = line.fold(init=0.0, (s, q) => s + q.0)
    let (a, line, spans) = if mean >= 0.0 {
      (a, line, spans)
    } else {
      (
        ({ ..a, x: -a.x, y: -a.y, } : Axis),
        line.map(q => (-q.0, q.1, q.2, q.3)),
        spans,
      )
    }
    let ctrl : Array[@geom.HPoint] = line.map(q => {
      x: q.0 * q.3,
      y: 0.0,
      z: q.2 * q.3,
      w: q.3,
    })
    // (on the axis, not nearly)
    if poles.0 {
      ctrl[0] = { ..ctrl[0], x: 0.0, }
    }
    if poles.1 {
      ctrl[m - 1] = { ..ctrl[m - 1], x: 0.0, }
    }
    guard Spun::new(a, pk, ctrl, poles) is Some(w) else { return None }
    return Some(
      (Srf::Spun(w), Turning(first~, spans~), if first { 1.0 } else { -1.0 }),
    )
  }
  None
}

///|
fn Spun::new(
  a : Axis,
  knots : Array[Double],
  ctrl : Array[@geom.HPoint],
  poles : (Bool, Bool),
) -> Spun? raise BooleanError {
  let m = ctrl.length()
  let p = knots.length() - m - 1
  if p < 1 ||
    p > 9 ||
    m <= p ||
    knots[0] != knots[p] ||
    knots[m] != knots[m + p] ||
    !(knots[p] < knots[m]) {
    return None
  }
  guard SplineCrv::new(knots, ctrl, true) is Some(c) else { return None }
  let prof = Spline(c)
  let vs = distinct(knots, p, m)
  let (lo, hi) = (vs[0], vs[vs.length() - 1])
  // pieces between knots, over the first spoke
  let pieces = []
  for i in 1..<vs.length() {
    let (_, h) = restricted(p, knots, ctrl, vs[i - 1], vs[i])
    if h.length() != p + 1 {
      return None
    }
    pieces.push(h)
  }
  let bent = (t : Double) => {
    let (q, d, e) = prof.ders(t)
    let s = d.len()
    // (z', -x') is the normal
    let n = @values.vec3(d.z / s, 0.0, -d.x / s)
    (q, d, n, -e.dot(n) / (s * s))
  }
  let mut round = inf
  let mut long = 0.0
  let mut r = 0.0
  let needles = []
  let last = vs.length() - 1
  for i in 1..<vs.length() {
    let h = vs[i] - vs[i - 1]
    for k in 0..<9 {
      let t = vs[i - 1] + h * k.to_double() / 8.0
      let (q, d, n, b) = bent(t)
      // (no cusp, and clear of the axis but at its ends)
      if !(d.len() * h > 1.0e-6) {
        return None
      }
      let pole = (poles.0 && i == 1 && k == 0) ||
        (poles.1 && i == last && k == 8)
      if pole {
        // a needle's point only where the profile runs along the axis itself
        if d.x.abs() < 1.0e-2 * d.len() {
          if d.x.abs() > 1.0e-7 * d.len() || !(b.abs() > 1.0e-6) {
            return None
          }
          needles.push(
            (q.z, if k == 0 { d.z / d.len() } else { -d.z / d.len() }, b.abs()),
          )
        }
      } else if !(q.x > 1.0e-6) {
        return None
      } else {
        round = dmin(round, 1.0 / dmax((n.x / q.x).abs(), 1.0e-300))
      }
      round = dmin(round, 1.0 / dmax(b.abs(), 1.0e-300))
      r = dmax(q.x, r)
      long += d.len() * h / 9.0
    }
    if i > 1 {
      // no crease between pieces
      let side = 1.0e-9 * h
      let (_, d, _) = prof.ders(vs[i - 1] - 1.0e-9 * (vs[i - 1] - vs[i - 2]))
      let (_, e, _) = prof.ders(vs[i - 1] + side)
      if unit_or_z(d).dist(unit_or_z(e)) > 1.0e-6 {
        return None
      }
    }
  }
  let sums : Array[(Double, Turned3)] = [(lo, { a: 0.0, b: 0.0, l: 0.0, })]
  for i in 1..<vs.length() {
    for k in 0..<4 {
      let h = (vs[i] - vs[i - 1]) / 4.0
      let t0 = vs[i - 1] + h * k.to_double()
      let t1 = if k == 3 { vs[i] } else { t0 + h }
      let (_, s) = sums[sums.length() - 1]
      let s1 = turned_sums(prof, t0, t1)
      sums.push((t1, { a: s.a + s1.a, b: s.b + s1.b, l: s.l + s1.l, }))
    }
  }
  // the whole turn in quarters
  let patches = []
  let half = FRAC_1_SQRT_2
  for q in 0..<4 {
    let th = q.to_double() * FRAC_PI_2
    let ring = [
      (a.spoke(th).0, 1.0),
      (a.spoke(th).0 + a.spoke(th).1, half),
      (a.spoke(th).1, 1.0),
    ]
    for i, h in pieces {
      let net = []
      for s in ring {
        for c in h {
          let p = along(along(a.o.scale(c.w), c.z, a.z), c.x, s.0).scale(s.1)
          net.push(({ x: p.x, y: p.y, z: p.z, w: c.w * s.1, } : @geom.HPoint))
        }
      }
      patches.push(
        (
          {
            u0: th,
            u1: th + FRAC_PI_2,
            v0: vs[i],
            v1: vs[i + 1],
            at: Coords::new(2, p, net),
            whole: None,
          } : NetPatch),
      )
    }
  }
  let l = long / (hi - lo)
  let skin : Net = {
    pu: 2,
    pv: p,
    uk: [],
    vk: [],
    rows: [],
    lo: { x: 0.0, y: lo, },
    hi: { x: TAU, y: hi, },
    turn: { x: TAU, y: PI, },
    rho: { x: r, y: long / PI, },
    patches,
    cells: [],
    kinks: ([], []),
    round,
    last: { val: None, },
    measured: {},
  }
  Some({
    a,
    prof,
    lo,
    hi,
    r,
    l,
    poles,
    // (the profile leaves the axis by h² b / 2 over a height h)
    spikes: needles.map(n => {
      let h = 1.2 * (2.0 * round / n.2).sqrt()
      (along(a.o, n.0, a.z), a.z.scale(n.1 * h))
    }),
    skin,
    round,
    sums,
    stops: prof.stops(lo, hi),
    last: { val: None, },
  })
}

///|
fn turned_sums(prof : Crv, t0 : Double, t1 : Double) -> Turned3 {
  let at = (t : Double) => {
    let (q, d, _) = prof.ders(t)
    (q, d)
  }
  let (a, b) = integral(t0, t1, t => {
    let (q, d) = at(t)
    (q.x * d.z, q.x * (q.x * d.z - q.z * d.x))
  })
  let (l, _) = integral(t0, t1, t => {
    let (q, d) = at(t)
    (q.x * d.len(), 0.0)
  })
  { a, b, l, }
}

///|
/// The profile's integrals from its start to `v`.
fn Spun::sums_to(self : Spun, v : Double) -> Turned3 {
  let v = clamp(v, self.lo, self.hi)
  let mut k = 0
  for i, s in self.sums {
    if s.0 <= v {
      k = i
    }
  }
  let (t, s) = self.sums[k]
  if v == t {
    return s
  }
  let r = turned_sums(self.prof, t, v)
  { a: s.a + r.a, b: s.b + r.b, l: s.l + r.l, }
}

///|
fn Spun::foot(self : Spun, p : @values.Vec3) -> SpunFoot {
  if self.last.val is Some((q, f)) && q == p {
    return f
  }
  let (x, y, z) = self.a.in_frame(p)
  let rho = @det.hypot(x, y)
  let q = @values.vec3(rho, 0.0, z)
  let (v, far) = match self.stops {
    Some((st, at)) => self.prof.nearest_by_chords(q, st, at)
    None => self.prof.nearest(q, self.lo, self.hi)
  }
  let (c, d, e) = self.prof.ders(v)
  let speed = d.len()
  let (tx, tz) = (d.x / speed, d.z / speed)
  let out = if rho > 0.0 {
    along(self.a.x.scale(x / rho), y / rho, self.a.y)
  } else {
    self.a.x
  }
  let turn = if rho > 0.0 {
    along(self.a.y.scale(x / rho), -y / rho, self.a.x)
  } else {
    self.a.y
  }
  let on = (q.x - c.x) * tx + (q.z - c.z) * tz
  let past = if (v == self.lo && !self.poles.0 && on < 0.0) ||
    (v == self.hi && !self.poles.1 && on > 0.0) {
    on
  } else {
    0.0
  }
  let n = along(out.scale(tz), -tx, self.a.z)
  // (a pole bends alike every way, and a tip without end round it)
  let b = -(e.x * tz - e.z * tx) / (speed * speed)
  let round = if c.x > 1.0e-6 || tz.abs() > 1.0e-4 {
    tz / dmax(c.x, 1.0e-9)
  } else {
    b
  }
  let foot : SpunFoot = {
    v,
    rho: c.x,
    out,
    e: turn,
    d: along(out.scale(tx), tz, self.a.z),
    n,
    speed,
    off: (q.x - c.x) * tz - (q.z - c.z) * tx,
    past,
    far,
    bends: (b, round),
  }
  self.last.val = Some((p, foot))
  foot
}

///|
fn Spun::chart(
  self : Spun,
  p : @values.Vec3,
  near : @values.Vec2,
) -> @values.Vec2 {
  let (x, y, _) = self.a.in_frame(p)
  let f = self.foot(p)
  {
    x: self.r * near_angle(@det.atan2(y, x), near.x),
    y: self.l * (f.v - self.lo + f.past / f.speed),
  }
}

///|
/// The profile's parameter at a height of the chart, and how far past its ends that is.
fn Spun::param(self : Spun, y : Double) -> (Double, Double) {
  let v = self.lo + y / self.l
  let c = clamp(v, self.lo, self.hi)
  (c, v - c)
}

///|
fn Spun::lift(self : Spun, q : @values.Vec2) -> @values.Vec3 {
  let (v, past) = self.param(q.y)
  let (c, d, _) = self.prof.ders(v)
  let c = along(c, past, d)
  along(along(self.a.o, c.z, self.a.z), c.x, self.a.spoke(q.x / self.r).0)
}

///|
/// How the surface bends away from its normal along the unit tangent `d` at `p`.
fn Spun::bend(self : Spun, p : @values.Vec3, d : @values.Vec3) -> Double {
  let f = self.foot(p)
  let (x, y) = (d.dot(f.d), d.dot(f.e))
  f.bends.0 * x * x + f.bends.1 * y * y
}

///|
/// Whether a point lies past the profile's open end.
fn Spun::beyond(self : Spun, p : @values.Vec3) -> Bool {
  self.foot(p).past.abs() > 1.0e-3
}

///|
/// The volume over `o` and the area of the surface from the profile's start to a height of
/// the chart, for each unit of angle at `th`; `v` is the way from `o` to the axis' origin.
fn Spun::rim(
  self : Spun,
  v : @values.Vec3,
  th : Double,
  y : Double,
) -> (Double, Double) {
  let at = self.param(y).0
  let s = self.sums_to(at)
  let r = self.prof.at(at).x
  let r0 = self.prof.at(self.lo).x
  (
    v.dot(self.a.spoke(th).0) * s.a +
    s.b -
    v.dot(self.a.z) * 0.5 * (r - r0) * (r + r0),
    s.l,
  )
}

///|
/// The height of the pole nearer to one of the chart.
fn Spun::pole(self : Spun, y : Double) -> Double {
  let top = self.l * (self.hi - self.lo)
  if self.poles.0 && (!self.poles.1 || y < 0.5 * top) {
    0.0
  } else {
    top
  }
}

///|
/// The profile over the spoke at `th`.
fn Spun::meridian(self : Spun, th : Double) -> SplineCrv? {
  guard self.prof is Spline(c) else { return None }
  let e = self.a.spoke(th).0
  SplineCrv::new(
    c.knots,
    c.ctrl.map(h => {
      let p = along(along(self.a.o.scale(h.w), h.z, self.a.z), h.x, e)
      ({ x: p.x, y: p.y, z: p.z, w: h.w, } : @geom.HPoint)
    }),
    true,
  )
}

///|
/// Where the piece `[t0, t1]` of a curve meets the surface.
fn Spun::curve(
  self : Spun,
  c : Crv,
  t0 : Double,
  t1 : Double,
  eps : Double,
) -> Meets raise BooleanError {
  if along_field(c, t0, t1, p => self.foot(p).far, eps) {
    return Along
  }
  let at = near_stations(
    c,
    t0,
    t1,
    clamp(0.05 * self.round, 0.01, 2.0),
    p => {
      let f = self.foot(p)
      let q = self.prof.at(f.v)
      (along(along(self.a.o, q.x, f.out), q.z, self.a.z), f.far)
    },
    eps,
  )
  match
    curve_field(
      c,
      t0,
      t1,
      p => {
        let f = self.foot(p)
        (f.off, f.n)
      },
      1,
      eps,
      at~,
    ) {
    Along => Along
    At(ts) => At(ts.filter(t => self.foot(c.at(t)).far <= eps))
  }
}

///|
/// Where another surface crosses it.
fn Spun::sections(
  self : Spun,
  s : Srf,
  region : Box,
  known : Array[@values.Vec3],
  eps : Double,
) -> Array[Section] raise BooleanError {
  let size = region.diagonal() + self.r
  let a = self.a
  // turned about the same axis: circles, through the points where the profiles meet
  let round = match s {
    Plane(n~, ..) => a.z.cross(n).len() * size < SQUARE
    Sphere(b, ..) => a.off(b.o) < 1.0e-8
    Cylinder(b, ..) | Cone(b, ..) | Torus(b, ..) | Spun({ a: b, .. }) =>
      a.off(b.o) < 1.0e-8 && a.z.cross(b.z).len() * size < 1.0e-8
    _ => false
  }
  if round {
    guard self.meridian(0.0) is Some(c) else { return [] }
    let c = Crv::Spline(c)
    guard curve_surface(c, self.lo, self.hi, s, eps) is At(ts) else {
      raise NotCovered("the spline surface runs along the \{s.name()}")
    }
    let out = []
    for t in ts {
      let (p, d, _) = c.ders(t)
      let q = self.prof.at(t)
      if q.x > eps {
        out.push(
          whole(
            Conic({ o: along(a.o, q.z, a.z), x: a.x, y: a.y, a: q.x, b: q.x, }),
            s.grad(p).dot(unit_or_z(d)).abs() < 1.0e-4,
          ),
        )
      }
    }
    return out
  }
  let (least, tip) = match s {
    Spun(w) => {
      let (x, y) = (self.clear(s, eps), w.clear(Spun(self), eps))
      if x.0 <= y.0 {
        x
      } else {
        y
      }
    }
    _ => self.clear(s, eps)
  }
  // (the search tells apart what is a tenth of this: the bodies' tolerance)
  if least < 2.0e-4 {
    raise NotCovered(
      "the \{s.name()} crosses the pointed corner near \{show_point(tip)} where that is less than 0.001 mm thick; move the two a little apart, or further into each other",
    )
  }
  let self = { ..self, round: dmin(least, self.round), }
  if s is Plane(n~, ..) &&
    n.dot(a.z).abs() * size < SQUARE &&
    s.dist(a.o).abs() < 1.0e-8 {
    // through the axis: the profile on either side
    let e = unit_or_z(n.cross(a.z))
    let th = @det.atan2(e.dot(a.y), e.dot(a.x))
    let out = []
    for th in [th, th + PI] {
      if self.meridian(th) is Some(c) {
        out.push({
          crv: Spline(c),
          t0: self.lo,
          t1: self.hi,
          closed: false,
          tangent: false,
          traced: false,
        })
      }
    }
    return out
  }
  let tips = self.tips(s, eps)
  if s is Spun(w) {
    tips.append(w.tips(Spun(self), eps))
  }
  searched(Spun(self), s, region, known, eps, tips~)
}

///|
/// The least radius a spike has where another surface may cross it: none of its points is on
/// the surface as long as the axis is further from that than the spike is wide. With it, the
/// spike's tip.
fn Spun::clear(self : Spun, s : Srf, eps : Double) -> (Double, @values.Vec3) {
  let mut least = (inf, self.a.o)
  for spike in self.spikes {
    let (p, h) = spike
    let size = h.len()
    // its radius at a height, a little over
    let wide = (y : Double) => 2.0 * self.round * (y / size) * (y / size)
    let mut y = 0.0
    let mut steps = 0
    while y < size {
      // up the axis by as much as is surely clear
      let room = s.dist(along(p, y / size, h)).abs() - 2.0 * eps
      let mut step = room - wide(y)
      while step > 1.0e-5 * size && wide(y + step) + step > room {
        step = 0.7 * step
      }
      steps += 1
      if !(step > 1.0e-5 * size) || steps > 4000 {
        if 0.5 * wide(y) < least.0 {
          least = (0.5 * wide(y), p)
        }
        break
      }
      y += step
    }
  }
  least
}

///|
/// The poles that are corners and lie on another surface, with the ways the crossing leaves
/// them by: a corner has a cone's directions, of which the other surface's tangent plane
/// holds two, or none where it only touches it.
fn Spun::tips(
  self : Spun,
  s : Srf,
  eps : Double,
) -> Array[Node] raise BooleanError {
  let out = []
  for end in [(self.poles.0, self.lo, 1.0), (self.poles.1, self.hi, -1.0)] {
    guard end.0 else { continue }
    let (c, d, _) = self.prof.ders(end.1)
    let (tx, tz) = (end.2 * d.x / d.len(), end.2 * d.z / d.len())
    if tz.abs() < 1.0e-6 {
      // smooth
      continue
    }
    let p = along(self.a.o, c.z, self.a.z)
    let off = s.dist(p).abs()
    if off > eps {
      continue
    }
    let m = s.grad(p)
    let (x, y, z) = (m.dot(self.a.x), m.dot(self.a.y), m.dot(self.a.z))
    let flat = @det.hypot(x, y)
    // tx (m · spoke) + tz (m · z) = 0
    let lean = tz * z
    let most = tx * flat
    if off > 1.0e-9 * (1.0 + p.len()) ||
      (lean.abs() - most).abs() < 1.0e-3 ||
      (s is Spun({ a, .. }) && a.off(p) < 1.0e-6) {
      raise NotCovered(
        "a corner of the spline surface all but touches the \{s.name()} near \{show_point(p)}",
      )
    }
    let ways = []
    if lean.abs() < most {
      let th = @det.atan2(y, x)
      let da = @det.acos(-lean / most)
      for th in [th + da, th - da] {
        ways.push(along(self.a.z.scale(tz), tx, self.a.spoke(th).0))
      }
    }
    out.push({ p, ways, stub: None, })
  }
  out
}

///|
/// How far a point lies from the axis.
fn Axis::off(self : Axis, p : @values.Vec3) -> Double {
  let (x, y, _) = self.in_frame(p)
  @det.hypot(x, y)
}

///|
/// Whether two are one within `eps` over the region, and whether their normals agree.
fn Spun::same(self : Spun, o : Spun, region : Box, eps : Double) -> Bool? {
  let size = region.diagonal() + self.r
  if self.a.off(o.a.o) > eps || self.a.z.cross(o.a.z).len() * size > eps {
    return None
  }
  // (the heights of the region over the axis)
  let mut low = inf
  let mut high = -inf
  for x in [region.x0, region.x1] {
    for y in [region.y0, region.y1] {
      for z in [region.z0, region.z1] {
        let h = (@values.vec3(x, y, z) - self.a.o).dot(self.a.z)
        low = dmin(h, low)
        high = dmax(h, high)
      }
    }
  }
  let mut seen = 0
  let mut side = 0.0
  for pair in [(self, o), (o, self)] {
    let (a, b) = pair
    for t in a.prof.stations(a.lo, a.hi, 24, per_span=6) {
      let p = a.lift({ x: 0.0, y: a.l * (t - a.lo), })
      let h = (p - self.a.o).dot(self.a.z)
      if h < low - eps || h > high + eps {
        continue
      }
      let f = b.foot(p)
      if !(f.far <= eps) {
        return None
      }
      seen += 1
      if side == 0.0 {
        side = f.n.dot(a.foot(p).n)
      }
    }
  }
  if seen < 4 || side == 0.0 {
    None
  } else {
    Some(side > 0.0)
  }
}
