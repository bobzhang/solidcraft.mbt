// Not a port (see error.mbt): a cap over a flat outline, as a dome leaves it: the outline
// shrunk about a centre and raised over it, `C + x(s)·(b(t) - C) + y(s)·z`, up to an apex
// where every line across it ends. The outline is seen from the centre all round, so the cap
// has one point over every angle about the axis and every height, and is worked with as a
// spun surface is: by that angle, the outline's own parameter following from it, and by the
// profile's parameter. Both ways along it are free of the pole: along the turn the tangent is
// `x(s)·b'`, whose direction is known at the apex too.

///|
priv struct Cap {
  /// From the centre up to the apex.
  a : Axis
  /// The outline over the frame's x and y.
  b : SplineCrv
  lo : Double
  hi : Double
  /// The profile `(x, 0, y)` over `[0, 1]`, from the outline to the apex.
  mer : Rise
  high : Double
  /// 1 where the outline runs up the angle, else -1.
  dir : Double
  closed : Bool
  /// Parameters along the outline, every knot among them, with their angles.
  marks : Array[(Double, Double)]
  /// Knots where the outline's speed or bend may jump.
  kinks : Array[Double]
  /// The length of a unit of angle, and of the profile's parameter.
  r : Double
  l : Double
  /// The outline's least distance from the axis.
  least : Double
  /// The cap as a net, for what goes by patches.
  skin : Net
  round : Double
  /// A point this near the cap has one foot on it: the cap bends over no less than `round`,
  /// and seen from the axis lies in one layer, at no grazing angle.
  reach : Double
  /// The parameters that cut the profile into stretches fit for integrals, each with those of
  /// the stretch before it.
  sums : Array[(Double, Risen)]
  last : Ref[(@values.Vec3, CapFoot)?]
}

///|
/// The profile's three control points, `(x w, 0, y w, w)`.
priv struct Rise {
  ctrl : Array[@geom.HPoint]
}

///|
/// The profile's point and first two derivatives.
fn Rise::up(
  self : Rise,
  s : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) {
  let (a, b, c) = (self.ctrl[0], self.ctrl[1], self.ctrl[2])
  let r = 1.0 - s
  let at = (a : Double, b : Double, c : Double) => {
    let (p, q) = (r * a + s * b, r * b + s * c)
    (r * p + s * q, 2.0 * (q - p), 2.0 * (a - 2.0 * b + c))
  }
  let (w, w1, w2) = at(a.w, b.w, c.w)
  let (x, x1, x2) = at(a.x, b.x, c.x)
  let (z, z1, z2) = at(a.z, b.z, c.z)
  let (px, pz) = (x / w, z / w)
  let (dx, dz) = ((x1 - w1 * px) / w, (z1 - w1 * pz) / w)
  (
    { x: px, y: 0.0, z: pz, },
    { x: dx, y: 0.0, z: dz, },
    {
      x: (x2 - 2.0 * w1 * dx - w2 * px) / w,
      y: 0.0,
      z: (z2 - 2.0 * w1 * dz - w2 * pz) / w,
    },
  )
}

///|
/// Integrals along the profile: of x² y', of x y' and of x y x'.
priv struct Risen {
  a : Double
  b : Double
  c : Double
}

///|
/// The point of a cap nearest a point.
priv struct CapFoot {
  t : Double
  s : Double
  /// The profile's x there: 1 on the outline, 0 at the apex.
  x : Double
  p : @values.Vec3
  /// The unit normal, outwards.
  n : @values.Vec3
  off : Double
  /// How far past an open end of the outline or past the rim it lies.
  past : Double
  far : Double
}

///|
/// The net as a cap; `None` for every other.
fn read_cap(net : NetData?) -> (Srf, FaceMap, Double)? raise BooleanError {
  guard net is Some((uk, vk, rows)) && rows.get(0) is Some(r0) else {
    return None
  }
  let (nu, nv) = (rows.length(), r0.length())
  if rows.any(row => row.length() != nv || row.iter().any(h => !(h.w > 0.0))) {
    return None
  }
  for first in [true, false] {
    let (n, m) = if first { (nu, nv) } else { (nv, nu) }
    let (tk, pk) = if first { (uk, vk) } else { (vk, uk) }
    if m != 3 ||
      n < 2 ||
      pk.length() != 6 ||
      pk[0] != pk[2] ||
      pk[3] != pk[5] ||
      !(pk[2] < pk[3]) {
      continue
    }
    for up in [true, false] {
      // the lines along the outline, from it to the apex
      let line = (j : Int32) => {
        let j = if up { j } else { 2 - j }
        Array::makei(n, i => if first { rows[i][j] } else { rows[j][i] })
      }
      let (rim, mid, top) = (line(0), line(1), line(2))
      let apex = vec3_of(top[0])
      if !top.all(h => vec3_of(h).dist(apex) < 1.0e-9) {
        continue
      }
      guard cap_of(tk, rim, mid, top, apex) is Some(w) else { continue }
      let (v0, v1) = if up { (pk[2], pk[3]) } else { (pk[3], pk[2]) }
      return Some(
        (
          Srf::Cap(w),
          Fan(w, first~, v0~, v1~),
          w.dir * (if first == up { 1.0 } else { -1.0 }),
        ),
      )
    }
  }
  None
}

///|
fn cap_of(
  tk : Array[Double],
  rim : Array[@geom.HPoint],
  mid : Array[@geom.HPoint],
  top : Array[@geom.HPoint],
  apex : @values.Vec3,
) -> Cap? raise BooleanError {
  let n = rim.length()
  let p = tk.length() - n - 1
  if p < 1 ||
    p > 9 ||
    n <= p ||
    tk[0] != tk[p] ||
    tk[n] != tk[n + p] ||
    !(tk[p] < tk[n]) {
    return None
  }
  let (wm, wt) = (mid[0].w / rim[0].w, top[0].w / rim[0].w)
  for i in 0..<n {
    if (mid[i].w - wm * rim[i].w).abs() > 1.0e-12 * mid[i].w ||
      (top[i].w - wt * rim[i].w).abs() > 1.0e-12 * top[i].w {
      return None
    }
  }
  let bs = rim.map(vec3_of)
  let ms = mid.map(vec3_of)
  let mut far = 0
  for i in 1..<n {
    if bs[i].dist(bs[0]) > bs[far].dist(bs[0]) {
      far = i
    }
  }
  let wide = bs[far] - bs[0]
  let size = wide.len()
  if !(size > 1.0e-4) {
    return None
  }
  // the middle line is the outline scaled and moved
  let x1 = (ms[far] - ms[0]).dot(wide) / (size * size)
  if !(x1 > 1.0e-3) {
    return None
  }
  let x1 = if (x1 - 1.0).abs() < 1.0e-11 { 1.0 } else { x1 }
  let up = if x1 == 1.0 {
    ms[0] - bs[0]
  } else {
    // (the scaling's own centre is on the axis)
    along(ms[0], -x1, bs[0]).scale(1.0 / (1.0 - x1)) - apex
  }
  guard unit(up) is Some(z) else { return None }
  let high = (apex - bs[0]).dot(z)
  let (z, high) = if high < 0.0 { (-z, -high) } else { (z, high) }
  if !(high > 1.0e-4) {
    return None
  }
  let o = along(apex, -high, z)
  let near = 1.0e-9 * (1.0 + size + high + o.len())
  for i in 0..<n {
    if (bs[i] - o).dot(z).abs() > near ||
      along(along(o, x1, bs[i] - o), high, z).dist(ms[i]) > near {
      return None
    }
  }
  guard unit(along(bs[0] - o, -(bs[0] - o).dot(z), z)) is Some(x) else {
    return None
  }
  let a : Axis = { o, x, y: z.cross(x), z, }
  let flat = Array::makei(n, i => {
    let (x, y, _) = a.in_frame(bs[i])
    let w = rim[i].w
    ({ x: x * w, y: y * w, z: 0.0, w, } : @geom.HPoint)
  })
  guard SplineCrv::new(tk, flat, true) is Some(b) && wm > 1.0e-3 && wt > 1.0e-3 else {
    return None
  }
  let mer : Rise = {
    ctrl: [
      { x: 1.0, y: 0.0, z: 0.0, w: 1.0, },
      { x: x1 * wm, y: 0.0, z: high * wm, w: wm, },
      { x: 0.0, y: 0.0, z: high * wt, w: wt, },
    ],
  }
  Cap::new(a, b, mer, high)
}

///|
fn cross2(a : @values.Vec3, b : @values.Vec3) -> Double {
  a.x * b.y - a.y * b.x
}

///|
/// Whether the outline's piece turns about the centre one way all along: 1 or -1, else 0.
fn turns_one_way(x : Bern, y : Bern, depth : Int32) -> Int32 {
  // (x/w)×(y/w)' = (x y' - y x') / w²
  let f = x.mul(y.slope(false)).mix(1.0, y.mul(x.slope(false)), -1.0)
  let s = f.sign(0.0)
  if s != 0 || depth > 8 {
    return s
  }
  let (x0, x1) = x.halves(false)
  let (y0, y1) = y.halves(false)
  let s = turns_one_way(x0, y0, depth + 1)
  if s != 0 && s == turns_one_way(x1, y1, depth + 1) {
    s
  } else {
    0
  }
}

///|
fn Cap::new(
  a : Axis,
  b : SplineCrv,
  mer : Rise,
  high : Double,
) -> Cap? raise BooleanError {
  let us = distinct(b.knots, b.p, b.ctrl.length())
  let last = us.length() - 1
  let (lo, hi) = (us[0], us[last])
  let mut way = 0
  let mut size = 0.0
  let mut least = inf
  let mut flat = 1.0
  let marks = []
  let patches = []
  let mut long = 0.0
  for i in 1..<=last {
    let (_, h) = restricted(b.p, b.knots, b.ctrl, us[i - 1], us[i])
    if h.length() != b.p + 1 {
      return None
    }
    let k = Coords::new(b.p, 0, h)
    let s = turns_one_way(k.x, k.y, 0)
    if s == 0 || (i > 1 && s != way) {
      return None
    }
    way = s
    let m = 12
    for j in (if i == 1 { 0 } else { 1 })..<=m {
      let t = if j == m {
        us[i]
      } else {
        us[i - 1] + (us[i] - us[i - 1]) * j.to_double() / m.to_double()
      }
      let (p, d, _) = b.at(t)
      let rho = p.len()
      size = dmax(size, rho)
      least = dmin(least, rho)
      // (the outline seen from the centre at no grazing angle)
      flat = dmin(flat, cross2(p, d).abs() / dmax(rho * d.len(), 1.0e-300))
      if !(d.len() * (us[i] - us[i - 1]) > 1.0e-6) ||
        !(cross2(p, d).abs() > 1.0e-2 * rho * d.len()) {
        return None
      }
      let th = @det.atan2(p.y, p.x)
      let th = if marks.is_empty() {
        th
      } else {
        let (_, before) = marks[marks.length() - 1]
        let th = near_angle(th, before)
        if !((th - before) * way.to_double() > 0.0) || (th - before).abs() > 2.0 {
          return None
        }
        long += d.len() * (us[i] - us[i - 1]) / m.to_double()
        th
      }
      marks.push((t, th))
    }
    // the patch over it
    let net = []
    for c in h {
      for q in mer.ctrl {
        let p = along(
          along(a.o.scale(c.w * q.w), c.x * q.x, a.x) + a.y.scale(c.y * q.x),
          c.w * q.z,
          a.z,
        )
        net.push(({ x: p.x, y: p.y, z: p.z, w: c.w * q.w, } : @geom.HPoint))
      }
    }
    patches.push(
      (
        {
          u0: us[i - 1],
          u1: us[i],
          v0: 0.0,
          v1: 1.0,
          at: Coords::new(b.p, 2, net),
          whole: None,
        } : NetPatch),
    )
  }
  if !(least > 1.0e-3 * size) || !(least > 1.0e-4) {
    return None
  }
  let dir = way.to_double()
  let total = (marks[marks.length() - 1].1 - marks[0].1).abs()
  let closed = b.at(lo).0.dist(b.at(hi).0) < 1.0e-7 && total > PI
  if total > TAU + 1.0e-6 || (closed && total < TAU - 1.0e-6) {
    return None
  }
  // no crease over a knot, nor over the seam of a closed one
  let kinks = us[1:last].to_owned()
  let step = 1.0e-9
  let sides = kinks.map(t => (t, t))
  if closed {
    sides.push((hi, lo))
  }
  for s in sides {
    let d = b.at(s.0 - step * (hi - lo)).1
    let e = b.at(s.1 + step * (hi - lo)).1
    if unit_or_z(d).dist(unit_or_z(e)) > CREASE {
      return None
    }
  }
  // the profile rises all the way, inwards, and ends level
  for k in 0..<=16 {
    let s = k.to_double() / 16.0
    let (q, d, _) = mer.up(s)
    if (k < 16 && !(d.z > 0.0 && q.x > 0.0)) || (k > 0 && !(d.x < 0.0)) {
      return None
    }
    if k == 16 && d.z.abs() > 1.0e-9 * d.x.abs() {
      return None
    }
  }
  // stretches of the profile, short where it bends most
  let cuts = [0.0]
  let mut c = clamp(high / size, 1.0e-6, 0.5)
  while c < 0.6 {
    cuts.push(c)
    c *= 3.0
  }
  cuts.push(1.0)
  let sums = [(0.0, ({ a: 0.0, b: 0.0, c: 0.0, } : Risen))]
  for i in 1..<cuts.length() {
    sums.push((cuts[i], risen(mer, cuts[i - 1], cuts[i])))
  }
  let skin : Net = {
    pu: b.p,
    pv: 2,
    uk: [],
    vk: [],
    rows: [],
    lo: { x: lo, y: 0.0, },
    hi: { x: hi, y: 1.0, },
    turn: { x: if closed { TAU } else { PI }, y: PI, },
    rho: { x: long / PI, y: (size + high) / PI, },
    patches,
    cells: [],
    kinks: ([], []),
    round: 1.0,
    last: { val: None, },
    measured: {},
  }
  for i, p in patches {
    p.cut(i, skin.cells)
  }
  let w : Cap = {
    a,
    b,
    lo,
    hi,
    mer,
    high,
    dir,
    closed,
    marks,
    kinks,
    r: size,
    least,
    l: @det.hypot(size, high),
    skin,
    round: inf,
    reach: 0.0,
    sums,
    last: { val: None, },
  }
  let mut round = inf
  for m in marks {
    for c in cuts {
      for f in [c, 0.5 * c] {
        round = dmin(round, 1.0 / dmax(w.bent(m.0, f), 1.0e-300))
      }
    }
  }
  let reach = clamp(0.02 * flat * least / size * round, 1.0e-5, 0.05 * least)
  Some({ ..w, round, reach, })
}

///|
fn risen(mer : Rise, s0 : Double, s1 : Double) -> Risen {
  let (a, b) = integral(s0, s1, s => {
    let (q, d, _) = mer.up(s)
    (q.x * q.x * d.z, q.x * d.z)
  })
  let (c, _) = integral(s0, s1, s => {
    let (q, d, _) = mer.up(s)
    (q.x * q.z * d.x, 0.0)
  })
  { a, b, c, }
}

///|
/// A vector of the outline's plane in space.
fn Cap::raised(self : Cap, v : @values.Vec3) -> @values.Vec3 {
  along(self.a.x.scale(v.x), v.y, self.a.y)
}

///|
/// The unit normal, outwards, over the outline's `(b, b')` and the profile's slope.
fn Cap::normal(
  self : Cap,
  b : @values.Vec3,
  d : @values.Vec3,
  slope : @values.Vec3,
) -> @values.Vec3 {
  // b' × z, outwards, and up
  let out = self.raised({ x: d.y, y: -d.x, z: 0.0, })
  unit_or_z(
    along(
      out.scale(self.dir * slope.z),
      -self.dir * slope.x * cross2(b, d),
      self.a.z,
    ),
  )
}

///|
/// The largest curvature at parameters, at most.
fn Cap::bent(self : Cap, t : Double, s : Double) -> Double {
  let (b, b1, b2) = self.b.at(t)
  let (q, m1, m2) = self.mer.up(s)
  let n = self.normal(b, b1, m1)
  let u = self.raised(b1)
  let v = along(self.raised(b).scale(m1.x), m1.z, self.a.z)
  let (e, f, g) = (u.dot(u), u.dot(v), v.dot(v))
  let l = self.raised(b2).dot(n) / dmax(q.x, 1.0e-6)
  let k = along(self.raised(b).scale(m2.x), m2.z, self.a.z).dot(n)
  let det = e * g - f * f
  let mean = 0.5 * (e * k + g * l) / det
  let gauss = l * k / det
  mean.abs() + dmax(mean * mean - gauss, 0.0).sqrt()
}

///|
/// The outline's parameter at an angle on its running turn, and how far past an open end that
/// is: there the outline runs on straight.
fn Cap::at_angle(self : Cap, th : Double) -> (Double, Double) {
  let n = self.marks.length() - 1
  let (first, last) = (self.marks[0].1, self.marks[n].1)
  let mid = 0.5 * (first + last)
  let half = 0.5 * (last - first).abs()
  let th = if self.closed && (th - mid).abs() <= half + 1.0e-4 {
    clamp(th, mid - half, mid + half)
  } else {
    near_angle(th, mid)
  }
  let (sin, cos) = @det.sin_cos(th)
  let e = @values.vec3(cos, sin, 0.0)
  let up = self.dir * (th - first)
  let whole = self.dir * (last - first)
  if up <= 0.0 || up >= whole {
    let end = if up <= 0.0 { self.lo } else { self.hi }
    if self.closed || up == 0.0 || up == whole {
      return (end, 0.0)
    }
    let (b, d, _) = self.b.at(end)
    let k = -cross2(b, e) / cross2(d, e)
    // (never quite along the way it runs on)
    let most = 1.0e3 * self.r / d.len()
    let k = if up <= 0.0 {
      if k < 0.0 {
        dmax(k, -most)
      } else {
        -most
      }
    } else if k > 0.0 {
      dmin(k, most)
    } else {
      most
    }
    return (end, k)
  }
  let mut i = 0
  let mut j = n
  while j - i > 1 {
    let m = (i + j) / 2
    if self.dir * (self.marks[m].1 - first) <= up {
      i = m
    } else {
      j = m
    }
  }
  let (from, x) = self.marks[i]
  let (to, y) = self.marks[j]
  let mut a = from
  let mut b = to
  let mut t = a + (b - a) * clamp((th - x) / (y - x), 0.0, 1.0)
  // Newton between ends that close in
  for _ in 0..<60 {
    let (p, d, _) = self.b.at(t)
    let f = self.dir * cross2(p, e)
    if f > 0.0 {
      a = t
    } else {
      b = t
    }
    let g = self.dir * cross2(d, e)
    let to = t - f / g
    let to = if g < 0.0 && to >= a && to <= b { to } else { 0.5 * (a + b) }
    let step = (to - t).abs()
    t = to
    if step <= 1.0e-15 * (self.hi - self.lo) || f == 0.0 {
      break
    }
  }
  (t, 0.0)
}

///|
/// The angles the outline runs over, least first.
fn Cap::range(self : Cap) -> (Double, Double) {
  let (a, b) = (self.marks[0].1, self.marks[self.marks.length() - 1].1)
  (dmin(a, b), dmax(a, b))
}

///|
/// The angle over a parameter of the outline, on its running turn.
fn Cap::angle(self : Cap, t : Double) -> Double {
  let mut near = self.marks[0].1
  for i in 1..<self.marks.length() {
    let ((a, x), (b, y)) = (self.marks[i - 1], self.marks[i])
    if t >= a {
      near = x + (y - x) * clamp((t - a) / (b - a), 0.0, 1.0)
    }
  }
  let (p, _, _) = self.b.at(t)
  near_angle(@det.atan2(p.y, p.x), near)
}

///|
/// The outline's point and tangent there, on past its open ends.
fn Cap::rim_at(
  self : Cap,
  at : (Double, Double),
) -> (@values.Vec3, @values.Vec3) {
  let (b, d, _) = self.b.at(at.0)
  (along(b, at.1, d), d)
}

///|
/// The profile's parameter nearest a point `(x, y)` of the half plane in which the outline is
/// `rho` off the axis, and how far past the rim it is.
fn Cap::level(
  self : Cap,
  rho : Double,
  x : Double,
  y : Double,
) -> (Double, Double) {
  let at = (s : Double) => {
    let (q, d, e) = self.mer.up(s)
    let (rx, ry) = (q.x * rho - x, q.z - y)
    let (dx, dy) = (d.x * rho, d.z)
    (rx * dx + ry * dy, dx * dx + dy * dy + rx * e.x * rho + ry * e.z)
  }
  // (below the rim: straight on)
  let below = () => {
    let (q, d, _) = self.mer.up(0.0)
    let (dx, dy) = (d.x * rho, d.z)
    let k = ((x - q.x * rho) * dx + (y - q.z) * dy) / (dx * dx + dy * dy)
    (0.0, dmin(k, 0.0))
  }
  if y <= 0.0 && at(0.0).0 >= 0.0 {
    return below()
  }
  let mut a = 0.0
  let mut b = 1.0
  // as on an ellipse
  let mut s = clamp(
    @det.atan2(y / self.high, x.abs() / rho) / FRAC_PI_2,
    0.0,
    1.0,
  )
  for _ in 0..<60 {
    let (g, h) = at(s)
    if g < 0.0 {
      a = s
    } else {
      b = s
    }
    let to = s - g / h
    let to = if h > 0.0 && to >= a && to <= b { to } else { 0.5 * (a + b) }
    let step = (to - s).abs()
    s = to
    if step <= 1.0e-15 || g == 0.0 {
      break
    }
  }
  if s < 1.0e-14 {
    return below()
  }
  (s, 0.0)
}

///|
/// From parameters near it to the point where the way to `p` is along the normal; `None` when
/// that isn't found fast, or lies past an end.
fn Cap::settle(
  self : Cap,
  p : @values.Vec3,
  t : Double,
  s : Double,
) -> (Double, Double, Double)? {
  let v = p - self.a.o
  let (x, y, z) = (v.dot(self.a.x), v.dot(self.a.y), v.dot(self.a.z))
  let mut t = t
  let mut s = s
  let mut d = inf
  let mut step = inf
  for _ in 0..<12 {
    let (b, b1, b2) = self.b.at(t)
    let (q, m1, m2) = self.mer.up(s)
    let r = @values.vec3(q.x * b.x - x, q.x * b.y - y, q.z - z)
    let sv = @values.vec3(m1.x * b.x, m1.x * b.y, m1.z)
    let svv = @values.vec3(m2.x * b.x, m2.x * b.y, m2.z)
    // (along the turn by b' alone, its share of x taken out)
    let (f, g) = (r.dot(b1), r.dot(sv))
    let (ft, fs) = (q.x * b1.dot(b1) + r.dot(b2), sv.dot(b1))
    let (gt, gs) = (q.x * m1.x * b1.dot(b) + m1.x * f, sv.dot(sv) + r.dot(svv))
    d = r.len()
    let det = ft * gs - fs * gt
    if !(ft > 0.0 && gs > 0.0) || !(det > 1.0e-9 * ft * gs) {
      return None
    }
    let dt = -(f * gs - fs * g) / det
    let ds = -(ft * g - gt * f) / det
    t += dt
    s += ds
    if !(t >= self.lo && t <= self.hi && s >= 0.0 && s <= 1.0) {
      return None
    }
    // (near the apex the turn is worth its share alone)
    step = dt.abs() * q.x / (self.hi - self.lo) + ds.abs()
    if step <= 1.0e-14 {
      let (b, _, _) = self.b.at(t)
      let (q, _, _) = self.mer.up(s)
      return Some(
        (t, s, @values.vec3(q.x * b.x - x, q.x * b.y - y, q.z - z).len()),
      )
    }
  }
  if step < 1.0e-11 {
    Some((t, s, d))
  } else {
    None
  }
}

///|
fn Cap::foot(self : Cap, p : @values.Vec3) -> CapFoot {
  if self.last.val is Some((q, f)) && q == p {
    return f
  }
  let near = {
    let (x, y, z) = self.a.in_frame(p)
    let at = self.at_angle(@det.atan2(y, x))
    let top = @values.vec3(x, y, z - self.high).len()
    if at.1 != 0.0 {
      None
    } else if top < 1.0e-9 {
      Some((at.0, 1.0, top))
    } else {
      let (s, past) = self.level(self.b.at(at.0).0.len(), @det.hypot(x, y), z)
      if past != 0.0 {
        None
      } else {
        match self.settle(p, at.0, s) {
          Some(f) if f.2 < self.reach => Some(f)
          _ => None
        }
      }
    }
  }
  let (t, s, far) = match near {
    Some(f) => f
    None => {
      let (i, s, t, far) = self.skin.closest(p)
      let c = self.skin.patches[i]
      let u = if s == 1.0 { c.u1 } else { c.u0 + s * (c.u1 - c.u0) }
      match self.settle(p, u, t) {
        Some(f) if f.2 <= far + 1.0e-12 => f
        _ => (u, t, far)
      }
    }
  }
  let (b, b1, _) = self.b.at(t)
  let (q, m1, _) = self.mer.up(s)
  let n = self.normal(b, b1, m1)
  let at = along(along(self.a.o, q.x, self.raised(b)), q.z, self.a.z)
  let u = self.raised(b1)
  let v = along(self.raised(b).scale(m1.x), m1.z, self.a.z)
  let r = p - at
  let (e, f, g) = (u.dot(u), u.dot(v), v.dot(v))
  let det = e * g - f * f
  let (x, y) = (r.dot(u), r.dot(v))
  let ku = (x * g - y * f) / det
  let kv = (e * y - f * x) / det
  let pu = !self.closed &&
    ((t == self.lo && ku < 0.0) || (t == self.hi && ku > 0.0)) &&
    q.x > 1.0e-7
  let pv = s == 0.0 && kv < 0.0
  let foot : CapFoot = {
    t,
    s,
    x: q.x,
    p: at,
    n,
    off: r.dot(n),
    past: if pu || pv {
      ku.abs() * u.len() + kv.abs() * v.len()
    } else if q.x <= 1.0e-7 && !self.closed {
      // (behind the apex there is no more of an open one)
      let (x, y, _) = self.a.in_frame(p)
      if self.faces_way(@det.atan2(y, x)) {
        0.0
      } else {
        @det.hypot(x, y)
      }
    } else {
      0.0
    },
    far,
  }
  self.last.val = Some((p, foot))
  foot
}

///|
fn Cap::chart(
  self : Cap,
  p : @values.Vec3,
  near : @values.Vec2,
) -> @values.Vec2 {
  let (x, y, z) = self.a.in_frame(p)
  let th = @det.atan2(y, x)
  let (b, _) = self.rim_at(self.at_angle(th))
  let (s, past) = self.level(b.len(), @det.hypot(x, y), z)
  { x: self.r * near_angle(th, near.x), y: self.l * (s + past), }
}

///|
/// The point over an angle at a height of the chart.
fn Cap::lift(self : Cap, q : @values.Vec2) -> @values.Vec3 {
  let (b, _) = self.rim_at(self.at_angle(q.x / self.r))
  self.over(b, q.y / self.l)
}

///|
/// The point over a point of the outline at the profile's parameter, on below the rim.
fn Cap::over(self : Cap, b : @values.Vec3, s : Double) -> @values.Vec3 {
  let c = clamp(s, 0.0, 1.0)
  let (q, d, _) = self.mer.up(c)
  let q = if s < 0.0 { along(q, s, d) } else { q }
  along(along(self.a.o, q.x, self.raised(b)), q.z, self.a.z)
}

///|
/// How the surface bends away from its normal along the unit tangent `d` at `p`.
fn Cap::bend(self : Cap, p : @values.Vec3, d : @values.Vec3) -> Double {
  let f = self.foot(p)
  let top = f.x < 1.0e-7
  // (at the apex every way is some meridian's)
  let t = if top {
    self.at_angle(@det.atan2(d.dot(self.a.y), d.dot(self.a.x))).0
  } else {
    f.t
  }
  let (b, b1, b2) = self.b.at(t)
  let (q, m1, m2) = self.mer.up(f.s)
  let u = self.raised(b1)
  let v = along(self.raised(b).scale(m1.x), m1.z, self.a.z)
  let n = if top { self.a.z } else { f.n }
  let (e, g, h) = (u.dot(u), u.dot(v), v.dot(v))
  let det = e * h - g * g
  let (x, y) = (d.dot(u), d.dot(v))
  let ku = (x * h - y * g) / det
  let kv = (e * y - g * x) / det
  let across = if top { 0.0 } else { ku * ku * self.raised(b2).dot(n) / q.x }
  let up = kv * kv * along(self.raised(b).scale(m2.x), m2.z, self.a.z).dot(n)
  -(across + up)
}

///|
/// The volume over `o` and the area of the surface between two heights of the chart, for each
/// unit of angle at `th`; `v` is the way from `o` to the centre.
fn Cap::strip(
  self : Cap,
  v : @values.Vec3,
  th : Double,
  from : Double,
  to : Double,
) -> (Double, Double) {
  let s0 = clamp(from / self.l, 0.0, 1.0)
  let s1 = clamp(to / self.l, 0.0, 1.0)
  if s0 == s1 {
    return (0.0, 0.0)
  }
  if s0 > s1 {
    let (x, a) = self.strip(v, th, to, from)
    return (-x, -a)
  }
  let (b, d) = self.rim_at(self.at_angle(th))
  let turn = cross2(b, d)
  let dd = d.dot(d)
  let mut g : Risen = { a: 0.0, b: 0.0, c: 0.0, }
  let mut area = 0.0
  for i in 1..<self.sums.length() {
    let (a, c) = (dmax(self.sums[i - 1].0, s0), dmin(self.sums[i].0, s1))
    if c <= a {
      continue
    }
    let r = if a == self.sums[i - 1].0 && c == self.sums[i].0 {
      self.sums[i].1
    } else {
      risen(self.mer, a, c)
    }
    g = { a: g.a + r.a, b: g.b + r.b, c: g.c + r.c, }
    // the area over one unit of the outline's parameter
    area += integral(a, c, s => {
        let (q, m, _) = self.mer.up(s)
        let (h, w) = (m.z, m.x * turn)
        (q.x * (h * h * dd + w * w).sqrt(), 0.0)
      }).0
  }
  let rho2 = b.dot(b)
  let out = self.raised({ x: d.y, y: -d.x, z: 0.0, })
  let (x0, x1) = (self.mer.up(s0).0.x, self.mer.up(s1).0.x)
  let flux = rho2 * (g.a - g.c - v.dot(self.a.z) * 0.5 * (x1 - x0) * (x1 + x0)) +
    v.dot(out) * g.b * rho2 / turn
  (flux, area * rho2 / turn.abs())
}

///|
/// The integral, from the rim up to a height, over the angles from one to another, in stretches over which the
/// outline is one curve.
fn Cap::swath(
  self : Cap,
  v : @values.Vec3,
  from : Double,
  to : Double,
  y : Double,
) -> (Double, Double) {
  if from == to {
    return (0.0, 0.0)
  }
  let (lo, hi) = if from < to { (from, to) } else { (to, from) }
  let cuts = [lo]
  for m in self.marks {
    let mut th = near_angle(m.1, lo)
    while th < hi {
      if th > lo {
        cuts.push(th)
      }
      th += TAU
    }
  }
  cuts.push(hi)
  cuts.sort()
  let mut flux = 0.0
  let mut area = 0.0
  for i in 1..<cuts.length() {
    if cuts[i] - cuts[i - 1] > 1.0e-12 {
      let (x, a) = integral(cuts[i - 1], cuts[i], th => {
        self.strip(v, th, 0.0, y)
      })
      flux += x
      area += a
    }
  }
  if from < to {
    (flux, area)
  } else {
    (-flux, -area)
  }
}

///|
/// Where the piece `[t0, t1]` of a curve meets the surface.
fn Cap::curve(
  self : Cap,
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
      (f.p, f.far)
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
/// Whether an angle is over the outline.
fn Cap::faces_way(self : Cap, th : Double) -> Bool {
  if self.closed {
    return true
  }
  let (a, b) = (self.marks[0].1, self.marks[self.marks.length() - 1].1)
  let mid = 0.5 * (a + b)
  (near_angle(th, mid) - mid).abs() <= 0.5 * (b - a).abs() + 1.0e-9
}

///|
/// The outline shrunk to a share and moved to a centre.
fn Cap::outline(self : Cap, x : Double, o : @values.Vec3) -> SplineCrv? {
  let ctrl = self.b.ctrl.map(h => {
    let p = along(o.scale(h.w), x, self.raised({ x: h.x, y: h.y, z: 0.0, }))
    ({ x: p.x, y: p.y, z: p.z, w: h.w, } : @geom.HPoint)
  })
  SplineCrv::new(self.b.knots, ctrl, self.b.rational)
}

///|
/// Where another surface crosses it.
fn Cap::sections(
  self : Cap,
  s : Srf,
  region : Box,
  known : Array[@values.Vec3],
  eps : Double,
) -> Array[Section] raise BooleanError {
  let size = region.diagonal() + self.r
  let a = self.a
  if s is Plane(n~, ..) && a.z.cross(n).len() * size < SQUARE {
    // level: the outline, shrunk and raised
    let y = -s.dist(a.o) / n.dot(a.z)
    if y <= 0.0 || y >= self.high {
      return []
    }
    let mut lo = 0.0
    let mut hi = 1.0
    for _ in 0..<60 {
      let m = 0.5 * (lo + hi)
      if self.mer.up(m).0.z < y {
        lo = m
      } else {
        hi = m
      }
    }
    let x = self.mer.up(0.5 * (lo + hi)).0.x
    if x * self.r <= eps {
      return []
    }
    guard self.outline(x, along(a.o, y, a.z)) is Some(c) else { return [] }
    return [
      {
        crv: Spline(c),
        t0: self.lo,
        t1: self.hi,
        closed: self.closed,
        tangent: false,
        traced: false,
      },
    ]
  }
  if s is Plane(n~, ..) &&
    n.dot(a.z).abs() * size < SQUARE &&
    s.dist(a.o).abs() < 1.0e-8 {
    // through the axis: the profile on either side
    let e = unit_or_z(n.cross(a.z))
    let th = @det.atan2(e.dot(a.y), e.dot(a.x))
    let out = []
    for th in [th, th + PI] {
      if !self.faces_way(th) {
        continue
      }
      let b = self.raised(self.b.at(self.at_angle(th).0).0)
      let ctrl = self.mer.ctrl.map(h => {
        let p = along(along(a.o.scale(h.w), h.x, b), h.z, a.z)
        ({ x: p.x, y: p.y, z: p.z, w: h.w, } : @geom.HPoint)
      })
      if SplineCrv::new([0.0, 0.0, 0.0, 1.0, 1.0, 1.0], ctrl, true) is Some(c) {
        out.push({
          crv: Spline(c),
          t0: 0.0,
          t1: 1.0,
          closed: false,
          tangent: false,
          traced: false,
        })
      }
    }
    return out
  }
  match self.touch(s) {
    Some((n, r)) =>
      searched(Cap(self), s, region, known, eps, tips=[n], still=[(n.p, r)])
    None =>
      match s {
        Cap(w) if w.touch(Cap(self)) is Some((n, r)) =>
          searched(Cap(self), s, region, known, eps, tips=[n], still=[(n.p, r)])
        _ => searched(Cap(self), s, region, known, eps)
      }
  }
}

///|
/// The apex where another surface touches it there, with the ways the crossing leaves it by:
/// those over which the gap between the two turns its sign. (Each way up a cap bends as it
/// does for itself, so no single form tells it for all of them.) And how far about it that is
/// all there is.
fn Cap::touch(self : Cap, s : Srf) -> (Node, Double)? raise BooleanError {
  let z = self.a.z
  let p = along(self.a.o, self.high, z)
  let g = s.grad(p)
  if s.dist(p).abs() > 1.0e-9 * (1.0 + p.len()) || g.cross(z).len() > 1.0e-8 {
    return None
  }
  let side = if g.dot(z) > 0.0 { 1.0 } else { -1.0 }
  let mut most = 0.0
  let gap = (th : Double) => {
    let d = self.a.spoke(th).0
    let (x, y) = (self.bend(p, d), side * s.bend(p, d))
    most = dmax(most, dmax(x.abs(), y.abs()))
    x - y
  }
  // the angles over which both have the apex
  let (lo, hi) = if self.closed { (-PI, PI) } else { self.range() }
  let ths = Array::makei(361, i => lo + (hi - lo) * i.to_double() / 360.0)
  let over = match s {
    Cap(w) if !w.closed && w.a.off(p) < 1.0e-9 && w.foot(p).x < 1.0e-7 => {
      let (x, y) = w.range()
      for th in [x, y] {
        let d = w.a.spoke(th).0
        let th = near_angle(
          @det.atan2(d.dot(self.a.y), d.dot(self.a.x)),
          0.5 * (lo + hi),
        )
        if !ths.iter().any(t => (t - th).abs() < 1.0e-6) && th > lo && th < hi {
          ths.push(th)
        }
      }
      ths.sort()
      th => {
        let d = self.a.spoke(th).0
        w.faces_way(@det.atan2(d.dot(w.a.y), d.dot(w.a.x)))
      }
    }
    _ => _ => true
  }
  let at = ths.map(th => (th, gap(th)))
  let flat = 1.0e-9 * most
  let n = at.length() - 1
  let ways = []
  // (whether the gap goes on from a sample to the next, or from the one before it)
  let on = (i : Int32) => i >= 0 && i < n && over(0.5 * (at[i].0 + at[i + 1].0))
  for i in 0..<=n {
    let (a, x) = at[i]
    if x.abs() <= flat {
      // (a way that is one of the samples: where the sign turns, or a line both end at)
      let before = if i == 0 && self.closed { n - 1 } else { i - 1 }
      let (u, v) = (on(before), on(i))
      if (u && at[before].1.abs() <= flat) || (v && at[i + 1].1.abs() <= flat) {
        raise NotCovered(
          "a dome that touches the \{s.name()} along a line from its apex near \{show_point(p)}",
        )
      }
      if (i < n || !self.closed) &&
        (if u && v { at[before].1 * at[i + 1].1 < 0.0 } else { over(a) }) {
        ways.push(self.a.spoke(a).0)
      }
    } else if on(i) &&
      at[i + 1].1.abs() > flat &&
      (x > 0.0) != (at[i + 1].1 > 0.0) {
      let mut a = a
      let mut b = at[i + 1].0
      for _ in 0..<60 {
        let m = 0.5 * (a + b)
        if (gap(m) > 0.0) == (x > 0.0) {
          a = m
        } else {
          b = m
        }
      }
      ways.push(self.a.spoke(0.5 * (a + b)).0)
    }
  }
  let mut thin = 0.05 * self.least
  if s is Cap(w) {
    thin = dmin(thin, 0.05 * w.least)
  }
  Some(({ p, ways, stub: None, }, dmin(thin, 0.05 / dmax(most, 1.0e-3))))
}

///|
/// Whether two are one within `eps` over the region, and whether their normals agree.
fn Cap::same(self : Cap, o : Cap, region : Box, eps : Double) -> Bool? {
  let mut seen = 0
  let mut side = 0.0
  for pair in [(self, o), (o, self)] {
    let (a, b) = pair
    for c in a.skin.cells {
      if region.holds(c.c, 0.0) {
        let f = b.foot(c.c)
        if !(f.far <= eps) {
          return None
        }
        let k = f.n.dot(a.foot(c.c).n)
        if k.abs() < 0.99 {
          return None
        }
        // (a cap and its mirror image cross through the middles: the points beside them)
        for at in cell_probes {
          let p = a.skin.patches[c.patch].jet(
              c.s0 + at.0 * (c.s1 - c.s0),
              c.t0 + at.1 * (c.t1 - c.t0),
            ).p
          if region.holds(p, 0.0) {
            let f = b.foot(p)
            if !(f.far <= eps) && f.past <= 0.0 {
              return None
            }
          }
        }
        seen += 1
        if side == 0.0 {
          side = k
        }
      }
    }
  }
  if seen < 4 {
    None
  } else {
    Some(side > 0.0)
  }
}
