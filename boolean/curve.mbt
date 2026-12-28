// Not a port (see error.mbt): the curves of the engine, each with one parameter and its first
// two derivatives, and how a conic's angle maps to the parameter of its NURBS form.

///|
priv enum Crv {
  /// `p + t·d`.
  Line(@values.Vec3, @values.Vec3)
  /// `o + a·cos t·x + b·sin t·y`.
  Conic(ConicCrv)
  Spline(SplineCrv)
}

///|
priv struct ConicCrv {
  o : @values.Vec3
  x : @values.Vec3
  y : @values.Vec3
  a : Double
  b : Double
}

///|
priv struct SplineCrv {
  p : Int32
  knots : Array[Double]
  ctrl : Array[@geom.HPoint]
  rational : Bool
  /// Scratch for the points of a span.
  work : FixedArray[Double]
  /// The stretch last asked for the nearest point: its ends, stations and the points there.
  mut seen : (Double, Double, Array[Double], Array[@values.Vec3])?
}

///|
fn SplineCrv::new(
  knots : Array[Double],
  ctrl : Array[@geom.HPoint],
  rational : Bool,
) -> SplineCrv? {
  let p = knots.length() - ctrl.length() - 1
  if p < 1 || p >= @nurbs.W || ctrl.length() <= p {
    return None
  }
  if !(knots[p] < knots[ctrl.length()]) {
    return None
  }
  Some({
    p,
    knots,
    ctrl,
    rational,
    work: FixedArray::make(4 * @nurbs.W + 8, 0.0),
    seen: None,
  })
}

///|
/// The spline without a first or last span as short as rounding (threads end in such): all its
/// points are one, so that no direction can be told there. The domain stays the same.
fn SplineCrv::read(
  knots : Array[Double],
  ctrl : Array[@geom.HPoint],
  rational : Bool,
) -> SplineCrv? {
  let p = knots.length() - ctrl.length() - 1
  if p < 1 || ctrl.length() <= p {
    return None
  }
  let (from, to) = (knots[p], knots[ctrl.length()])
  let short = 1.0e-13 * dmax(to - from, dmax(from.abs(), to.abs()))
  let bent = (points : ArrayView[@geom.HPoint]) => {
    points.any(c => {
      (c.x - points[0].x).abs() +
      (c.y - points[0].y).abs() +
      (c.z - points[0].z).abs() +
      (c.w - points[0].w).abs() >
      1.0e-12
    })
  }
  let mut knots = knots
  let mut ctrl = ctrl
  // (a span that ends in a knot as often there as the degree is a curve of its own)
  if ctrl.length() > 2 * p &&
    knots[p + 1] - from > 0.0 &&
    knots[2 * p] - from < short &&
    !bent(ctrl[0:p + 1]) {
    let rest = knots[2 * p + 1:].to_owned()
    knots = [..Array::make(p + 1, from), ..rest]
    ctrl = ctrl[p:].to_owned()
  }
  let n = ctrl.length()
  if n > 2 * p &&
    to - knots[n - 1] > 0.0 &&
    to - knots[n - p] < short &&
    !bent(ctrl[n - p - 1:]) {
    let rest = knots[:n - p].to_owned()
    knots = [..rest, ..Array::make(p + 1, to)]
    ctrl = ctrl[:n - p].to_owned()
  }
  SplineCrv::new(knots, ctrl, rational)
}

///|
fn SplineCrv::domain(self : SplineCrv) -> (Double, Double) {
  (self.knots[self.p], self.knots[self.ctrl.length()])
}

///|
/// The span a parameter lies in, the last knot not past it, its points loaded as scratch.
fn SplineCrv::load(self : SplineCrv, t : Double) -> Int32 {
  let mut a = self.p
  let mut b = self.ctrl.length()
  while b - a > 1 {
    let m = (a + b) / 2
    if self.knots[m] <= t {
      a = m
    } else {
      b = m
    }
  }
  while a > self.p && self.knots[a] >= self.knots[a + 1] {
    a -= 1
  }
  let (q, p) = (self.work, self.p)
  for j in 0..<(p + 1) {
    let c = self.ctrl[a - p + j]
    q[4 * j] = c.x
    q[4 * j + 1] = c.y
    q[4 * j + 2] = c.z
    q[4 * j + 3] = c.w
  }
  a
}

///|
/// One more row of de Boor's triangle, in place.
fn SplineCrv::row(self : SplineCrv, a : Int32, r : Int32, t : Double) -> Unit {
  let (u, q, p) = (self.knots, self.work, self.p)
  for j in 0..<(p + 1 - r) {
    let lo = u[a - p + r + j]
    let hi = u[a + 1 + j]
    let k = (t - lo) / (hi - lo)
    let l = (hi - t) / (hi - lo)
    for i in (4 * j)..<(4 * j + 4) {
      q[i] = l * q[i] + k * q[i + 4]
    }
  }
}

///|
/// The point alone.
fn SplineCrv::spot(self : SplineCrv, t : Double) -> @values.Vec3 {
  let (lo, hi) = self.domain()
  let t = clamp(t, lo, hi)
  let a = self.load(t)
  for r in 1..<(self.p + 1) {
    self.row(a, r, t)
  }
  let q = self.work
  if self.rational {
    let k = 1.0 / q[3]
    @values.vec3(q[0] * k, q[1] * k, q[2] * k)
  } else {
    @values.vec3(q[0], q[1], q[2])
  }
}

///|
/// The point and first two derivatives.
fn SplineCrv::at(
  self : SplineCrv,
  t : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) {
  let (lo, hi) = self.domain()
  let t = clamp(t, lo, hi)
  let a = self.load(t)
  // the triangle's last two rows give the derivatives
  let (u, q, p) = (self.knots, self.work, self.p)
  let n = p.to_double()
  let wide = u[a + 1] - u[a]
  let first = 4 * @nurbs.W
  let second = first + 4
  for i in first..<(first + 8) {
    q[i] = 0.0
  }
  for r in 1..<(p + 1) {
    if r == p - 1 {
      let k = 1.0 / (u[a + 2] - u[a])
      let l = 1.0 / (u[a + 1] - u[a - 1])
      let m = n * (n - 1.0) / wide
      for i in 0..<4 {
        q[second + i] = ((q[8 + i] - q[4 + i]) * k - (q[4 + i] - q[i]) * l) * m
      }
    }
    if r == p {
      let k = n / wide
      for i in 0..<4 {
        q[first + i] = (q[4 + i] - q[i]) * k
      }
    }
    self.row(a, r, t)
  }
  let h = @values.vec3(q[0], q[1], q[2])
  let h1 = @values.vec3(q[first], q[first + 1], q[first + 2])
  let h2 = @values.vec3(q[second], q[second + 1], q[second + 2])
  if !self.rational {
    return (h, h1, h2)
  }
  let k = 1.0 / q[3]
  let c = h.scale(k)
  let d1 = along(h1, -q[first + 3], c).scale(k)
  let d2 = along(along(h2, -2.0 * q[first + 3], d1), -q[second + 3], c).scale(k)
  (c, d1, d2)
}

///|
fn Crv::at(self : Crv, t : Double) -> @values.Vec3 {
  match self {
    Line(p, d) => along(p, t, d)
    Conic(c) => {
      let (s, k) = @det.sin_cos(t)
      along(along(c.o, c.a * k, c.x), c.b * s, c.y)
    }
    Spline(s) => s.spot(t)
  }
}

///|
/// The point and first two derivatives.
fn Crv::ders(
  self : Crv,
  t : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) {
  match self {
    Line(p, d) => (along(p, t, d), d, @values.vec3_zero)
    Conic(c) => {
      let (s, k) = @det.sin_cos(t)
      let r = along(c.x.scale(c.a * k), c.b * s, c.y)
      (c.o + r, along(c.x.scale(-c.a * s), c.b * k, c.y), -r)
    }
    Spline(s) => s.at(t)
  }
}

///|
/// Parameters that cut `[t0, t1]` into stretches on which the curve turns little.
fn Crv::stations(
  self : Crv,
  t0 : Double,
  t1 : Double,
  per_turn : Int32,
  per_span~ : Int32 = 2,
) -> Array[Double] {
  match self {
    Line(_, _) => [t0, t1]
    Conic(_) => {
      let n = ((t1 - t0) / TAU * per_turn.to_double()).ceil().to_int().max(2)
      Array::makei(n + 1, i => {
        if i == n {
          t1
        } else {
          t0 + (t1 - t0) * i.to_double() / n.to_double()
        }
      })
    }
    Spline(s) => {
      // (a curve of many spans is a traced one, whose spans are short)
      let m = if s.ctrl.length() > 40 { 2 } else { per_span }
      let out = [t0]
      for i in 0..<(s.knots.length() - 1) {
        let a = dmax(s.knots[i], t0)
        let b = dmin(s.knots[i + 1], t1)
        if b - a > 1.0e-12 * (1.0 + b.abs()) {
          for k in 1..<m {
            out.push(a + (b - a) * (k.to_double() / m.to_double()))
          }
          out.push(b)
        }
      }
      out[out.length() - 1] = t1
      if out.length() < 2 {
        out.push(t1)
      }
      out
    }
  }
}

///|
/// The box of the piece `[t0, t1]`: exact for lines and conics, the control points' for a
/// spline.
fn Crv::bounds(self : Crv, t0 : Double, t1 : Double) -> Box {
  let b = Box::new()
  match self {
    Line(_, _) => {
      b.add(self.at(t0))
      b.add(self.at(t1))
    }
    Conic(c) => {
      b.add(self.at(t0))
      b.add(self.at(t1))
      for
        pair in [
          (c.a * c.x.x, c.b * c.y.x),
          (c.a * c.x.y, c.b * c.y.y),
          (c.a * c.x.z, c.b * c.y.z),
        ] {
        let e = @det.atan2(pair.1, pair.0)
        let mut t = e + PI * ((t0 - e) / PI).ceil()
        while t < t1 {
          b.add(self.at(t))
          t += PI
        }
      }
    }
    Spline(s) =>
      for i in 0..<s.ctrl.length() {
        // the control points whose basis lives on the piece
        if s.knots[i] <= t1 && s.knots[i + s.p + 1] >= t0 {
          let c = s.ctrl[i]
          b.add(c.xyz().scale(1.0 / c.w))
        }
      }
  }
  b
}

///|
/// The parameter in `[t0, t1]` nearest `p`, and the distance.
fn Crv::nearest(
  self : Crv,
  p : @values.Vec3,
  t0 : Double,
  t1 : Double,
) -> (Double, Double) {
  match self {
    Line(o, d) => {
      let t = clamp((p - o).dot(d) / d.dot(d), t0, t1)
      (t, along(o, t, d).dist(p))
    }
    Conic(c) if c.a == c.b => {
      let v = p - c.o
      let mid = 0.5 * (t0 + t1)
      let t = near_angle(@det.atan2(v.dot(c.y), v.dot(c.x)), mid)
      if t >= t0 && t <= t1 {
        return (t, self.at(t).dist(p))
      }
      let (d0, d1) = (self.at(t0).dist(p), self.at(t1).dist(p))
      if d0 <= d1 {
        (t0, d0)
      } else {
        (t1, d1)
      }
    }
    _ => {
      // the nearest station, then Newton on (C - p)·C' inside its neighbours
      if self.stops(t0, t1) is Some((st, at)) {
        return self.nearest_by_chords(p, st, at)
      }
      let (st, at) = match self {
        Spline({ seen: Some((a, b, st, at)), .. }) if a == t0 && b == t1 =>
          (st, at)
        _ => {
          let st = self.stations(t0, t1, 32, per_span=8)
          let at = st.map(t => self.at(t))
          if self is Spline(s) {
            s.seen = Some((t0, t1, st, at))
          }
          (st, at)
        }
      }
      let mut best = 0
      let mut least = inf
      for i, q in at {
        let d = q.dist(p)
        if d < least {
          least = d
          best = i
        }
      }
      let refine = (best : Int32) => {
        let mut lo = st[if best > 0 { best - 1 } else { 0 }]
        let mut hi = st[if best + 1 < st.length() { best + 1 } else { best }]
        let mut t = st[best]
        for _ in 0..<60 {
          let (c, d1, d2) = self.ders(t)
          let v = c - p
          let g = v.dot(d1)
          if g > 0.0 {
            hi = t
          } else {
            lo = t
          }
          let h = d1.dot(d1) + v.dot(d2)
          let mut next = t - g / h
          if !(h > 0.0) || next < lo || next > hi {
            next = 0.5 * (lo + hi)
          }
          let step = (next - t).abs()
          t = next
          if step <= 1.0e-15 * (1.0 + t.abs()) {
            break
          }
        }
        let d = self.at(t).dist(p)
        if d <= least {
          (t, d)
        } else {
          (st[best], least)
        }
      }
      let found = refine(best)
      // a closed curve's start is its end too
      let last = st.length() - 1
      if best == 0 || best == last {
        let other = last - best
        if self.at(st[other]).dist(p) <= least + 1.0e-9 {
          let back = refine(other)
          if back.1 < found.1 {
            return back
          }
        }
      }
      found
    }
  }
}

///|
/// The stations of a spline of few and long stretches and its points there: the nearest point
/// may lie by another station than the nearest one, so the stretches whose chords are nearest
/// are searched.
fn Crv::stops(
  self : Crv,
  t0 : Double,
  t1 : Double,
) -> (Array[Double], Array[@values.Vec3])? {
  if self is Spline(s) && s.ctrl.length() <= 40 {
    if s.seen is Some((a, b, st, at)) && a == t0 && b == t1 {
      return Some((st, at))
    }
    let st = self.stations(t0, t1, 32, per_span=8)
    let at = st.map(t => self.at(t))
    s.seen = Some((t0, t1, st, at))
    Some((st, at))
  } else {
    None
  }
}

///|
/// The nearest point's parameter and distance, looked for in every stretch between `st` that
/// may come nearer than the best so far: its chord (between the points `at`) less how far
/// the curve leaves it, which the points' second differences tell.
fn Crv::nearest_by_chords(
  self : Crv,
  p : @values.Vec3,
  st : Array[Double],
  at : Array[@values.Vec3],
) -> (Double, Double) {
  let n = st.length() - 1
  let bend = Array::makei(n + 1, i => {
    if i == 0 || i == n {
      0.0
    } else {
      (at[i - 1] + at[i + 1] - at[i].scale(2.0)).len()
    }
  })
  let mut found = (st[0], at[0].dist(p))
  let see = (t : Double, q : @values.Vec3) => {
    let d = q.dist(p)
    if d < found.1 {
      found = (t, d)
    }
  }
  for i, q in at {
    see(st[i], q)
  }
  let slope = (t : Double) => {
    let (c, d1, d2) = self.ders(t)
    let v = c - p
    (v.dot(d1), d1.dot(d1) + v.dot(d2), d1)
  }
  letrec visit = (
    lo : Double,
    a : @values.Vec3,
    hi : Double,
    b : @values.Vec3,
    sag : Double,
    depth : Int32,
  ) => {
    if apart_from(p, a, b) - sag > found.1 {
      return
    }
    let (ga, _, da) = slope(lo)
    let (gb, _, db) = slope(hi)
    if depth < 12 && da.dot(db) < 0.8 * da.len() * db.len() {
      // it turns too much for one nearest point
      let m = 0.5 * (lo + hi)
      let q = self.at(m)
      see(m, q)
      visit(lo, a, m, q, 0.4 * sag, depth + 1)
      visit(m, q, hi, b, 0.4 * sag, depth + 1)
      return
    }
    if ga >= 0.0 || gb <= 0.0 {
      return
    }
    let mut lo = lo
    let mut hi = hi
    let mut t = 0.5 * (lo + hi)
    for _ in 0..<60 {
      let (g, h, _) = slope(t)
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
    see(t, self.at(t))
  }
  for i in 0..<n {
    // (an eighth would do were the bend even)
    let sag = 0.3 * dmax(bend[i], bend[i + 1])
    visit(st[i], at[i], st[i + 1], at[i + 1], sag, 0)
  }
  found
}

///|
/// One rational quadratic segment of a conic: knots `[k0, k1]`, angles from `th0` on, `2·al`
/// of them in the sense `dir`, and the root of its end weights' ratio.
priv struct ArcSpan {
  k0 : Double
  k1 : Double
  th0 : Double
  al : Double
  c : Double
  dir : Double
}

///|
/// The segments of a rational quadratic spline on the unit circle, each control point given
/// as `(X, Y, w)` homogeneous; `None` when it isn't one with double inner knots.
fn arc_spans(
  knots : Array[Double],
  pts : Array[(Double, Double, Double)],
) -> Array[ArcSpan]? {
  let n = pts.length()
  if n < 3 || n % 2 == 0 || knots.length() != n + 3 {
    return None
  }
  let out : Array[ArcSpan] = []
  let mut th = 0.0
  for i in 0..<(n / 2) {
    let (x0, y0, w0) = pts[2 * i]
    let (x1, y1, w1) = pts[2 * i + 1]
    let (x2, y2, w2) = pts[2 * i + 2]
    let k0 = knots[2 * i + 2]
    let k1 = knots[2 * i + 3]
    if !(k1 > k0) || knots[2 * i + 1] != k0 || knots[2 * i + 4] != k1 {
      return None
    }
    if !(w0 > 0.0 && w1 > 0.0 && w2 > 0.0) {
      return None
    }
    for p in [(x0, y0, w0), (x2, y2, w2)] {
      if (@det.hypot(p.0, p.1) / p.2 - 1.0).abs() > 1.0e-7 {
        return None
      }
    }
    let cr = x0 * y1 - y0 * x1
    let dt = x0 * x1 + y0 * y1
    let al = @det.atan2(cr.abs(), dt)
    if !(al > 1.0e-12 && al < FRAC_PI_2) {
      return None
    }
    if (w1 / (w0 * w2).sqrt() - @det.cos(al)).abs() > 1.0e-7 {
      return None
    }
    let dir = if cr > 0.0 { 1.0 } else { -1.0 }
    if i == 0 {
      th = @det.atan2(y0, x0)
    } else if out[i - 1].dir != dir {
      return None
    }
    out.push({ k0, k1, th0: th, al, c: (w0 / w2).sqrt(), dir, })
    // the end angle from the point itself, on the running turn
    let end = th + dir * 2.0 * al
    th = near_angle(@det.atan2(y2, x2), end)
    if (th - end).abs() > 1.0e-7 {
      return None
    }
  }
  Some(out)
}

///|
/// The angle at parameter `t`.
fn spans_angle(spans : Array[ArcSpan], t : Double) -> Double {
  let mut i = 0
  while i + 1 < spans.length() && t >= spans[i].k1 {
    i += 1
  }
  let s = spans[i]
  let q = (t - s.k0) / (s.k1 - s.k0)
  let (sa, ca) = @det.sin_cos(s.al)
  s.th0 + s.dir * 2.0 * @det.atan2(q * sa, s.c * (1.0 - q) + q * ca)
}

///|
/// The parameter at the angle `th`, and its derivative by the angle. `th` is on the running
/// turn of the spans; past their ends it is held at them.
fn spans_param(spans : Array[ArcSpan], th : Double) -> (Double, Double) {
  let mut i = 0
  while i + 1 < spans.length() {
    let s = spans[i]
    if s.dir * (th - s.th0) < 2.0 * s.al {
      break
    }
    i += 1
  }
  let s = spans[i]
  let phi = clamp(s.dir * (th - s.th0), 0.0, 2.0 * s.al)
  let (sh, ch) = @det.sin_cos(0.5 * phi)
  let (sa, ca) = @det.sin_cos(s.al)
  // q = c·sin(φ/2) / (c·sin(φ/2) + sin(α - φ/2))
  let a = s.c * sh
  let b = sa * ch - ca * sh
  let q = a / (a + b)
  // dq/dφ = c·sin α / (2 (a + b)²)
  let dq = 0.5 * s.c * sa / ((a + b) * (a + b))
  (s.k0 + q * (s.k1 - s.k0), s.dir * dq * (s.k1 - s.k0))
}

///|
/// The angles the spans run over, `(first, last)`.
fn spans_range(spans : Array[ArcSpan]) -> (Double, Double) {
  let l = spans[spans.length() - 1]
  (spans[0].th0, l.th0 + l.dir * 2.0 * l.al)
}
