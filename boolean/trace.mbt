// Not a port (see error.mbt): the intersection of two surfaces that has no closed form,
// traced point by point (each a root on both surfaces) and held as the cubic Hermite spline
// through them, as the original stores one. Every span's distance from each surface is
// bounded over the whole span by the Bernstein coefficients of the surface's own quadratic
// form along it: a proof, not a sample (but for spline walls, which have no such form).

///|
/// The largest bound a traced span may have, as a fraction of the tolerance.
const FIT : Double = 0.05

///|
/// How far a cubic span can lie from the surface, bounded over the whole span.
fn span_bound(s : Srf, c : FixedArray[@values.Vec3]) -> Double {
  let square = (v : (Int32) -> Double) => {
    // the square of a cubic in Bernstein form, of degree 6
    let out = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
    let c3 = [1.0, 3.0, 3.0, 1.0]
    let c6 = [1.0, 6.0, 15.0, 20.0, 15.0, 6.0, 1.0]
    for i in 0..<4 {
      for j in 0..<4 {
        out[i + j] += c3[i] * c3[j] / c6[i + j] * v(i) * v(j)
      }
    }
    out
  }
  let most = (v : Array[Double]) => v.fold(init=0.0, (m, x) => dmax(x.abs(), m))
  match s {
    Plane(..) => {
      let mut m = 0.0
      for p in c {
        m = dmax(s.dist(p).abs(), m)
      }
      m
    }
    Cylinder(a, ..) | Cone(a, ..) => {
      let (r0, k, cs) = match s {
        Cylinder(_, r~) => (r, 0.0, 1.0)
        Cone(_, r0~, k~, c~) => (r0, k, c)
        _ => (1.0, 0.0, 1.0)
      }
      let l = c.map(p => a.in_frame(p))
      let x = square(i => l[i].0)
      let y = square(i => l[i].1)
      let w = square(i => r0 + k * l[i].2)
      let form = Array::makei(7, i => x[i] + y[i] - w[i])
      let wide = l.map(p => r0 + k * p.2)
      if k != 0.0 && dmin(wide[0].abs(), wide[3].abs()) < 1.0e-9 {
        // from the cone's tip, or to it: there the form and the width both hold the way from
        // it as a factor, and what is left of them bounds the distance
        let first = wide[0].abs() <= wide[3].abs()
        let at = (n : Int32, i : Int32) => if first { i } else { n - i }
        let mut rho = inf
        for i in 1..<4 {
          rho = dmin(wide[at(3, i)] * 3.0 / i.to_double(), rho)
        }
        if !(rho > 0.0) {
          return inf
        }
        let rest = Array::makei(6, i => {
          form[at(6, i + 1)] * 6.0 / (i + 1).to_double()
        })
        return most(rest) * cs / rho
      }
      let mut rho = inf
      for x in wide {
        rho = dmin(x, rho)
      }
      if !(rho > 0.0) {
        return inf
      }
      most(form) * cs / rho
    }
    Sphere(a, r~) => {
      let l = c.map(p => a.in_frame(p))
      let x = square(i => l[i].0)
      let y = square(i => l[i].1)
      let z = square(i => l[i].2)
      most(Array::makei(7, i => x[i] + y[i] + z[i] - r * r)) / r
    }
    Torus(a, big~, r~) => {
      // its equation is its distance times about 8 R r rho
      let v = (d : @values.Vec3) => {
        let c0 = d.dot(a.o)
        ({ du: 3, dv: 0, c: Array::makei(4, i => c[i].dot(d) - c0), } : Bern)
      }
      let (x, y, z) = (v(a.x), v(a.y), v(a.z))
      let one : Bern = { du: 6, dv: 0, c: Array::make(7, 1.0), }
      let flat = x.mul(x).mix(1.0, y.mul(y), 1.0)
      let all = flat
        .mix(1.0, z.mul(z), 1.0)
        .mix(1.0, one, (big - r) * (big + r))
      let f = all.mul(all).mix(1.0, flat.mul(one), -4.0 * big * big)
      let mut rho = inf
      for p in c {
        rho = dmin(
          @det.hypot(p.dot(a.x) - a.o.dot(a.x), p.dot(a.y) - a.o.dot(a.y)),
          rho,
        )
      }
      // (the hull may dip nearer the axis than its points)
      rho = 0.9 * rho
      if !(rho > 0.0) {
        return inf
      }
      most(f.c) / (7.0 * big * r * rho)
    }
    Wall(_) | Net(_) | Spun(_) | Cap(_) => {
      // (no form to bound it by: the farthest of points along it, and half as much again)
      let mut m = 0.0
      for k in 1..<8 {
        let f = k.to_double() / 8.0
        let g = 1.0 - f
        let p = c[0].scale(g * g * g) +
          c[1].scale(3.0 * g * g * f) +
          c[2].scale(3.0 * g * f * f) +
          c[3].scale(f * f * f)
        m = dmax(s.dist(p).abs(), m)
      }
      1.5 * m
    }
    Other(_) => inf
  }
}

///|
/// The point of both surfaces nearest `p`, by Newton; `None` where it doesn't settle.
fn onto_both(a : Srf, b : Srf, p : @values.Vec3) -> @values.Vec3? {
  let mut p = p
  for _ in 0..<20 {
    let (fa, fb) = (a.dist(p), b.dist(p))
    if fa.abs() + fb.abs() < 1.0e-14 * (1.0 + p.len()) {
      return Some(p)
    }
    let (ga, gb) = (a.grad(p), b.grad(p))
    let k = ga.dot(gb)
    let det = 1.0 - k * k
    if det < 1.0e-14 {
      return None
    }
    let s = -(fa - k * fb) / det
    let t = -(fb - k * fa) / det
    p = along(along(p, s, ga), t, gb)
    if s.abs() + t.abs() < 1.0e-15 * (1.0 + p.len()) {
      break
    }
  }
  if a.dist(p).abs() + b.dist(p).abs() < 1.0e-9 {
    Some(p)
  } else {
    None
  }
}

///|
/// The unit tangent of the intersection at a point of it; `None` where the surfaces touch.
fn crossing_tangent(a : Srf, b : Srf, p : @values.Vec3) -> @values.Vec3? {
  let t = a.grad(p).cross(b.grad(p))
  if t.len() < 1.0e-4 {
    None
  } else {
    unit(t)
  }
}

///|
/// A traced run: points, unit tangents and parameters.
priv struct Run {
  p : Array[@values.Vec3]
  d : Array[@values.Vec3]
  t : Array[Double]
}

///|
fn show_point(p : @values.Vec3) -> String {
  let r = (x : Double) => (x * 1.0e4).round() / 1.0e4
  "(\{r(p.x)}, \{r(p.y)}, \{r(p.z)})"
}

///|
/// The cubic span from `(p, d)` to `(q, e)` over the parameter length `l`.
fn hermite(
  p : @values.Vec3,
  d : @values.Vec3,
  q : @values.Vec3,
  e : @values.Vec3,
  l : Double,
) -> FixedArray[@values.Vec3] {
  [p, along(p, l / 3.0, d), along(q, -l / 3.0, e), q]
}

///|
/// A point where the surfaces touch and their intersection crosses itself, with the unit
/// directions in which it leaves.
priv struct Node {
  p : @values.Vec3
  ways : Array[@values.Vec3]
  /// The curve that leads here from a point two of them share a direction in (see fork.mbt).
  stub : Run?
}

///|
/// How a surface bends away from its gradient along the unit tangent `d` at `p`.
fn Srf::bend(self : Srf, p : @values.Vec3, d : @values.Vec3) -> Double {
  match self {
    Cylinder(a, ..) | Cone(a, ..) =>
      match a.turn(p) {
        Some((rho, e)) => {
          let k = e.dot(d)
          let c = if self is Cone(_, c~, ..) { c } else { 1.0 }
          k * k * c / rho
        }
        None => 0.0
      }
    Sphere(_, r~) => d.dot(d) / r
    Torus(a, r~, ..) =>
      match a.turn(p) {
        Some((rho, e)) => {
          let n = self.grad(p)
          let k = e.dot(d)
          let l = n.cross(e).dot(d)
          let u = a.z.cross(e)
          l * l / r - k * k * n.dot(u) / rho
        }
        None => 0.0
      }
    Net(w) => w.bend(p, d)
    Spun(w) => w.bend(p, d)
    Cap(w) => w.bend(p, d)
    Wall(w) => {
      let f = w.foot(p)
      let (_, d1, d2) = w.flat.at(f.u)
      let k = f.d.dot(d)
      -k * k * d2.dot(f.n) / d1.dot(d1)
    }
    Plane(..) | Other(_) => 0.0
  }
}

///|
/// The points in the region where the surfaces touch from the same side and cross all the
/// same.
fn nodes_of(a : Srf, b : Srf, region : Box, eps : Double) -> Array[Node] {
  let tries = []
  match (a, b) {
    (Cylinder(p, r~), Cylinder(q, ..)) => {
      let w = p.z.cross(q.z)
      let ww = w.dot(w)
      let v = q.o - p.o
      let foot = along(p.o, v.cross(q.z).dot(w) / ww, p.z)
      let n = unit_or_z(w)
      tries.push(along(foot, r, n))
      tries.push(along(foot, -r, n))
    }
    (Sphere(c, r~), o) | (o, Sphere(c, r~)) => {
      let n = o.grad(c.o)
      tries.push(along(c.o, r, n))
      tries.push(along(c.o, -r, n))
    }
    _ => ()
  }
  let out = []
  for p in tries {
    if !region.holds(p, eps) || a.dist(p).abs() > eps || b.dist(p).abs() > eps {
      continue
    }
    let (n, m) = (a.grad(p), b.grad(p))
    let k = n.dot(m)
    if 1.0 - k.abs() > 1.0e-6 {
      continue
    }
    let side = if k > 0.0 { 1.0 } else { -1.0 }
    let x = unit_or_z(n.any_perp())
    let y = n.cross(x)
    let gap = (d : @values.Vec3) => a.bend(p, d) - side * b.bend(p, d)
    // the quadratic form a c² + 2 b c s + d s²
    let q0 = gap(x)
    let q2 = gap(y)
    let q1 = 0.5 * (gap(x + y) - q0 - q2)
    let disc = q1 * q1 - q0 * q2
    let size = dmax(q0.abs(), dmax(q1.abs(), q2.abs()))
    if disc <= 1.0e-9 * size * size {
      continue
    }
    // q = r cos(2(t - t0)) + mean
    let mean = 0.5 * (q0 + q2)
    let half = 0.5 * (q0 - q2)
    let r = @det.hypot(half, q1)
    let t0 = 0.5 * @det.atan2(q1, half)
    let dt = 0.5 * @det.acos(clamp(-mean / r, -1.0, 1.0))
    let ways = []
    for t in [t0 + dt, t0 - dt, t0 + dt + PI, t0 - dt + PI] {
      let (s, c) = @det.sin_cos(t)
      ways.push(along(x.scale(c), s, y))
    }
    out.push({ p, ways, stub: None, })
  }
  out
}

///|
/// Whether a point lies past an open border of a net.
fn Srf::beyond(self : Srf, p : @values.Vec3) -> Bool {
  match self {
    Net(w) => w.beyond(p)
    Spun(w) => w.beyond(p)
    Cap(w) => w.foot(p).past > 1.0e-3
    _ => false
  }
}

///|
/// Whether the way `d` from a point leads out over an open end of a net.
fn Srf::leaves(self : Srf, p : @values.Vec3, d : @values.Vec3) -> Bool {
  let step = 1.0e-2
  if self is Cap(w) {
    return w.foot(along(p, step, d)).past > 1.0e-2 * step
  }
  if self is Spun(w) {
    return w.foot(along(p, step, d)).past.abs() > 1.0e-2 * step
  }
  guard self is Net(w) else { return false }
  let f = w.foot(along(p, step, d))
  f.past.x.abs() * f.j.u.len() + f.past.y.abs() * f.j.v.len() > 1.0e-2 * step
}

///|
/// Traces from `start` along the crossing (`side` 1) or against it (-1) until it comes back
/// or reaches one of the nodes (true), or leaves the region. From a node it leaves `first`.
/// Only what lies in `core` is wanted: where it can't go on outside, it ends.
fn trace_run(
  a : Srf,
  b : Srf,
  start : @values.Vec3,
  side : Double,
  region : Box,
  core : Box,
  nodes : Array[Node],
  first : @values.Vec3?,
  fit : Double,
) -> (Run, Bool) raise BooleanError {
  let tangent = (p : @values.Vec3) => {
    crossing_tangent(a, b, p).map(t => t.scale(side))
  }
  let d0 = match first {
    Some(d) => Some(d)
    None => tangent(start)
  }
  guard d0 is Some(d0) else {
    raise NotCovered(
      "the \{a.name()} and the \{b.name()} touch near \{show_point(start)}",
    )
  }
  let run : Run = { p: [start], d: [d0], t: [0.0], }
  let mut p = start
  let mut d = d0
  let mut h = 0.05 * region.diagonal()
  let goals = nodes.map(n => n.p)
  if first is None {
    goals.push(start)
  }
  // against or along the crossing's own sense: set by the first step from a node
  let mut sense = if first is None { 1.0 } else { 0.0 }
  for _ in 0..<20000 {
    // one step, halved until the span holds
    let mut done = false
    let mut taken = None
    for _ in 0..<60 {
      let mut last = false
      let mut q = p
      let mut ahead = None
      // a goal ahead within this step?
      if run.p.length() > 1 {
        for g in goals {
          let to = g - p
          if to.len() <= 1.2 * h && to.dot(d) > 0.9 * to.len() {
            q = g
            last = true
            for n in nodes {
              if n.p == g {
                // the way through it that goes on best
                let mut most = 0.0
                // (or, at a corner, against the way it would leave again by)
                for w in n.ways + n.ways.map(w => -w) {
                  if w.dot(d) > most {
                    most = w.dot(d)
                    ahead = Some(w)
                  }
                }
              }
            }
            break
          }
        }
      }
      if !last {
        match onto_both(a, b, along(p, h, d)) {
          Some(x) => q = x
          None => {
            h = 0.5 * h
            continue
          }
        }
      }
      let e = match ahead {
        Some(w) => Some(w)
        None =>
          tangent(q).map(e => {
            if sense == 0.0 && e.dot(d) < 0.0 {
              -e
            } else if sense != 0.0 {
              e.scale(sense)
            } else {
              e
            }
          })
      }
      guard e is Some(e) else {
        if h < 1.0e-3 * fit {
          break
        }
        h = 0.5 * h
        continue
      }
      let chord = p.dist(q)
      let turn = d.cross(e).len()
      if d.dot(e) < 0.9 || chord > 1.5 * h || (chord < 0.2 * h && !last) {
        h = 0.5 * h
        continue
      }
      let l = chord * (1.0 + turn * turn / 24.0)
      let c = hermite(p, d, q, e, l)
      let m = along((p + q).scale(0.5), l / 8.0, d - e)
      let off = match onto_both(a, b, m) {
        Some(x) => x.dist(m)
        None => inf
      }
      if dmax(off, dmax(span_bound(a, c), span_bound(b, c))) > fit {
        h = 0.5 * dmin(h, chord)
        continue
      }
      taken = Some((q, e, l, off))
      done = last
      break
    }
    guard taken is Some((q, e, l, off)) else {
      if run.p.length() > 1 && !core.holds(p, 1.0e-3) {
        return (run, false)
      }
      raise NotCovered(
        "the \{a.name()} and the \{b.name()} touch near \{show_point(p)}",
      )
    }
    if sense == 0.0 {
      sense = match tangent(q) {
        Some(t) => if t.dot(e) < 0.0 { -1.0 } else { 1.0 }
        None => 0.0
      }
    }
    run.p.push(q)
    run.d.push(e)
    run.t.push(run.t[run.t.length() - 1] + l)
    p = q
    d = e
    if done {
      return (run, true)
    }
    if !region.holds(q, 0.0) || a.beyond(q) || b.beyond(q) {
      return (run, false)
    }
    // the error grows with the fourth power of the step
    let grow = if off > 0.0 { (fit / off).sqrt().sqrt() } else { 2.0 }
    h = l * clamp(0.9 * grow, 0.5, 2.0)
  }
  raise NotCovered(
    "the \{a.name()} and the \{b.name()} meet in a curve too long to trace",
  )
}

///|
fn Run::spline(self : Run) -> Crv {
  let n = self.p.length()
  let knots = [self.t[0]]
  let ctrl = [hom(self.p[0])]
  for i in 0..<n {
    for _ in 0..<3 {
      knots.push(self.t[i])
    }
    if i + 1 < n {
      let c = hermite(
        self.p[i],
        self.d[i],
        self.p[i + 1],
        self.d[i + 1],
        self.t[i + 1] - self.t[i],
      )
      for k in 1..<4 {
        ctrl.push(hom(c[k]))
      }
    }
  }
  knots.push(self.t[n - 1])
  match SplineCrv::new(knots, ctrl, false) {
    Some(s) => Spline(s)
    None => Line(self.p[0], self.d[0])
  }
}

///|
/// A traced spline with nodes at the given points of it, each put on both surfaces, so that
/// its tangents there are the surfaces' own.
fn SplineCrv::noded(
  self : SplineCrv,
  a : Srf,
  b : Srf,
  at : Array[Double],
) -> SplineCrv {
  let (lo, hi) = self.domain()
  let marks = at.filter(t => t > lo && t < hi)
  let run : Run = { p: [], d: [], t: [], }
  for i in 0..<self.knots.length() {
    let k = self.knots[i]
    if k >= lo && k <= hi && (marks.is_empty() || marks.iter().all(m => m != k)) {
      marks.push(k)
    }
  }
  marks.sort()
  marks.dedup()
  let own = (t : Double) => self.knots.iter().any(k => k == t)
  for t in marks {
    let (p, d, _) = self.at(t)
    if own(t) {
      run.p.push(p)
      run.d.push(d)
      run.t.push(t)
      continue
    }
    // too near another node to tell the direction apart
    let gap = self.knots.fold(init=inf, (m, k) => dmin((k - t).abs(), m))
    if gap < 1.0e-6 {
      continue
    }
    let q = match onto_both(a, b, p) {
      Some(q) => q
      None => p
    }
    let e = match crossing_tangent(a, b, q) {
      Some(e) => if e.dot(d) < 0.0 { -e } else { e }
      None => d
    }
    run.p.push(q)
    run.d.push(e)
    run.t.push(t)
  }
  match run.spline() {
    Spline(s) => s
    _ => self
  }
}

///|
/// The generator of a cylinder or a cone at angle `th`: a point and a direction, both at
/// unit height a parameter.
fn Srf::generator(self : Srf, th : Double) -> (@values.Vec3, @values.Vec3)? {
  match self {
    Cylinder(a, r~) => Some((along(a.o, r, a.spoke(th).0), a.z))
    Cone(a, r0~, k~, ..) => {
      let e = a.spoke(th).0
      Some((along(a.o, r0, e), along(a.z, k, e)))
    }
    Wall(w) =>
      if th <= w.turn {
        Some((w.flat.at(w.at_angle(th)).0, w.z))
      } else {
        None
      }
    _ => None
  }
}

///|
/// `h² a + 2 h b + c` along a generator: the quadratic form of the other surface.
fn Srf::form_along(
  self : Srf,
  p : @values.Vec3,
  d : @values.Vec3,
) -> (Double, Double, Double) {
  match self {
    Plane(n~, ..) => (0.0, 0.5 * n.dot(d), self.dist(p))
    Sphere(a, r~) => {
      let v = p - a.o
      (d.dot(d), v.dot(d), v.dot(v) - r * r)
    }
    Cylinder(a, ..) | Cone(a, ..) => {
      let (r0, k) = match self {
        Cylinder(_, r~) => (r, 0.0)
        Cone(_, r0~, k~, ..) => (r0, k)
        _ => (0.0, 0.0)
      }
      let (x, y, z) = a.in_frame(p)
      let (dx, dy, dz) = (d.dot(a.x), d.dot(a.y), d.dot(a.z))
      let rho = r0 + k * z
      (
        dx * dx + dy * dy - k * k * dz * dz,
        x * dx + y * dy - rho * k * dz,
        x * x + y * y - rho * rho,
      )
    }
    Torus(_, ..) | Wall(_) | Net(_) | Spun(_) | Cap(_) | Other(_) =>
      (0.0, 0.0, 1.0)
  }
}

///|
/// Two surfaces that all but touch, by less than a traced curve may be off, with one of them
/// moved so that they do: near such a place their true crossing turns too sharply to follow.
fn nudged(a : Srf, b : Srf) -> (Srf, Srf) {
  let slight = (x : Double) => x.abs() > 1.0e-12 && x.abs() <= FIT * 2.0e-5
  match (a, b) {
    (Cylinder(p, r~), Cylinder(q, r=s)) => {
      let w = p.z.cross(q.z)
      let ww = w.dot(w)
      if ww < 1.0e-12 {
        return (a, b)
      }
      let n = w.scale(1.0 / ww.sqrt())
      let gap = (q.o - p.o).dot(n)
      for x in [r, -r] {
        for y in [s, -s] {
          if slight(gap + y - x) {
            return (a, Cylinder({ ..q, o: along(q.o, x - gap - y, n), }, r=s))
          }
        }
      }
      (a, b)
    }
    (o, Sphere(c, r~)) | (Sphere(c, r~), o) => {
      let far = o.dist(c.o)
      let off = far.abs() - r
      if !slight(off) {
        return (a, b)
      }
      let shift = if far > 0.0 { -off } else { off }
      let ball : Srf = Sphere({ ..c, o: along(c.o, shift, o.grad(c.o)), }, r~)
      if a is Sphere(_, ..) {
        (ball, b)
      } else {
        (a, ball)
      }
    }
    _ => (a, b)
  }
}

///|
/// Every branch of the intersection in the region, traced: through the points `known` to lie
/// on it and those found on the generators of the surface that has them.
fn traced(
  a : Srf,
  b : Srf,
  region : Box,
  known : Array[@values.Vec3],
  eps : Double,
) -> Array[Section] raise BooleanError {
  let (a, b) = nudged(a, b)
  // the ruled one: a cylinder before a cone, the thinner of two cylinders
  let (g, s) = match (a, b) {
    (Wall(_), _) => (a, b)
    (_, Wall(_)) => (b, a)
    (Cylinder(_, r~), Cylinder(_, r=t)) => if r < t { (a, b) } else { (b, a) }
    (Cylinder(_, ..), _) => (a, b)
    (_, Cylinder(_, ..)) => (b, a)
    (Cone(_, ..), _) => (a, b)
    _ => (b, a)
  }
  guard g.generator(0.0) is Some(_) else {
    raise NotCovered("the \{a.name()} meets the \{b.name()}")
  }
  // the points of the generator at th on both, and the discriminant
  let on = (th : Double) => {
    let out = []
    guard g.generator(th) is Some((p, d)) else { return (out, 0.0) }
    let (qa, qb, qc) = s.form_along(p, d)
    if qa.abs() < 1.0e-12 {
      if qb != 0.0 {
        out.push(along(p, -qc / (2.0 * qb), d))
      }
      return (out, 1.0)
    }
    let disc = qb * qb - qa * qc
    if disc < 0.0 {
      return (out, disc)
    }
    let q = -(qb + (if qb >= 0.0 { disc.sqrt() } else { -disc.sqrt() }))
    out.push(along(p, q / qa, d))
    if q != 0.0 {
      out.push(along(p, qc / q, d))
    }
    (out, disc)
  }
  let good = (p : @values.Vec3) => {
    region.holds(p, 0.0) &&
    // on the near nappes
    a.dist(p).abs() < 1.0e-6 &&
    b.dist(p).abs() < 1.0e-6
  }
  let n = 360
  let seeds = known.filter(p => region.holds(p, eps))
  let discs = []
  for i in 0..<n {
    let th = TAU * i.to_double() / n.to_double()
    let (ps, disc) = on(th)
    discs.push(disc)
    for p in ps {
      if good(p) {
        seeds.push(p)
      }
    }
  }
  // a loop between two generators of the grid shows as a hump of the discriminant
  for i in 0..<n {
    let l = discs[(i + n - 1) % n]
    let m = discs[i]
    let r = discs[(i + 1) % n]
    if m < 0.0 && l <= m && r <= m {
      let mut lo = TAU * (i - 1).to_double() / n.to_double()
      let mut hi = TAU * (i + 1).to_double() / n.to_double()
      for _ in 0..<60 {
        let x = lo + (hi - lo) / 3.0
        let y = hi - (hi - lo) / 3.0
        if on(x).1 < on(y).1 {
          lo = x
        } else {
          hi = y
        }
      }
      for p in on(0.5 * (lo + hi)).0 {
        // a loop no wider than the tolerance is a touch at a point
        if good(p) && a.grad(p).cross(b.grad(p)).len() > 1.0e-3 {
          seeds.push(p)
        }
      }
    }
  }
  // the branches through points where the curve crosses itself, from there
  let nodes = nodes_of(a, b, region, eps)
  let still = []
  tips_on(a, b, region, eps, nodes, still)
  trace_all(a, b, region, region, known, seeds, nodes, eps, still~)
}

///|
/// Adds the cones' tips that lie on the other surface: to the nodes where the crossing goes
/// through them, else to the places where the two only touch.
fn tips_on(
  a : Srf,
  b : Srf,
  region : Box,
  eps : Double,
  nodes : Array[Node],
  still : Array[(@values.Vec3, Double)],
) -> Unit {
  for pair in [(a, b), (b, a)] {
    if pair.0.tip_on(pair.1) is Some((n, clear)) && region.holds(n.p, eps) {
      if n.ways.is_empty() {
        still.push((n.p, clear))
      } else {
        nodes.push(n)
      }
    }
  }
}

///|
/// A cone's tip where it lies on the other surface, with the ways their crossing leaves it by:
/// along the two rulings in the other's tangent plane, or none, when the plane passes the cone
/// by. Then the two meet nowhere else within the distance that comes with it. `None` where the
/// plane all but touches the cone, or the tip is only near.
fn Srf::tip_on(self : Srf, o : Srf) -> (Node, Double)? {
  guard self is Cone(a, r0~, k~, c~) && k.abs() > 1.0e-9 else { return None }
  let p = along(a.o, -r0 / k, a.z)
  if o.dist(p).abs() > 1.0e-9 {
    return None
  }
  // how far the other may turn: it bends by less than 2 / rho within rho / 2
  let rho = match o {
    Cylinder(_, r~) | Sphere(_, r~) => r
    Torus(_, big~, r~) => dmin(r, big - r)
    Cone(b, c=l, ..) =>
      match b.turn(p) {
        Some((rho, _)) => rho / l
        None => return None
      }
    _ => return None
  }
  if rho < 1.0e-6 {
    return None
  }
  let w = if k > 0.0 { a.z } else { -a.z }
  let s = k.abs() * c
  let n = o.grad(p)
  let up = n.dot(w)
  let flat = along(n, -up, w)
  let across = flat.len()
  let margin = c * up.abs() - s * across
  if margin > 1.0e-3 {
    return Some(({ p, ways: [], stub: None, }, 0.5 * dmin(margin, 1.0) * rho))
  }
  if margin > -1.0e-3 {
    return None
  }
  let u = flat.scale(1.0 / across)
  let v = w.cross(u)
  let x = clamp(-c * up / (s * across), -1.0, 1.0)
  let y = (1.0 - x * x).sqrt()
  let way = (y : Double) => along(along(w.scale(c), s * x, u), s * y, v)
  Some(({ p, ways: [way(y), way(-y)], stub: None, }, 0.0))
}

///|
/// The branches through the seeds, the first of which are the `known` points, and from the
/// nodes.
fn trace_all(
  a : Srf,
  b : Srf,
  region : Box,
  core : Box,
  known : Array[@values.Vec3],
  seeds : Array[@values.Vec3],
  nodes : Array[Node],
  eps : Double,
  still~ : Array[(@values.Vec3, Double)] = [],
) -> Array[Section] raise BooleanError {
  let fit = FIT * eps
  let out = []
  // where the surfaces meet at a flat angle, a point within the tolerance of both can be a
  // good way from their crossing: the point there is what a branch goes through
  let seeds = seeds.map(p => {
    match onto_both(a, b, p) {
      Some(q) if q.dist(p) < 0.05 => q
      _ => p
    }
  })
  let taken = Array::make(seeds.length(), false)
  let pass = (run : Run, crv : Crv) => {
    for j in 0..<seeds.length() {
      if !taken[j] {
        for k in 0..<(run.p.length() - 1) {
          let (p, q) = (run.p[k], run.p[k + 1])
          let l = 1.5 * p.dist(q)
          if (seeds[j].dist(p) < l || seeds[j].dist(q) < l) &&
            crv.nearest(seeds[j], run.t[k], run.t[k + 1]).1 < 1.0e-5 {
            taken[j] = true
            break
          }
        }
      }
    }
  }
  let left = []
  for i, n in nodes {
    for w in n.ways {
      // (a way out over an open end of a net leads where no face is, on what the net runs on
      // by; a branch that comes back in is found at the end it comes in over)
      if !a.leaves(n.p, w) && !b.leaves(n.p, w) {
        left.push((i, w))
      }
    }
  }
  while left.pop() is Some((i, w)) {
    let (run, closed) = if nodes[i].stub is Some(_) &&
      !region.holds(nodes[i].p, 0.0) {
      // no farther than its curve has come
      (({ p: [nodes[i].p], d: [w], t: [0.0], } : Run), false)
    } else {
      trace_run(a, b, nodes[i].p, 1.0, region, core, nodes, Some(w), fit)
    }
    let last = run.p.length() - 1
    let mut end : Run? = None
    if closed {
      if nodes.iter().find_first(n => n.p == run.p[last]) is Some(n) {
        end = n.stub
      }
      // it arrives where another way leaves
      for k in 0..<left.length() {
        if nodes[left[k].0].p == run.p[last] &&
          left[k].1.dot(run.d[last]) < -0.999 {
          left.remove(k) |> ignore
          break
        }
      }
    }
    let run = run.with_stubs(nodes[i].stub, end)
    let crv = run.spline()
    out.push({
      crv,
      t0: 0.0,
      t1: run.t[run.t.length() - 1],
      closed: false,
      tangent: false,
      traced: true,
    })
    pass(run, crv)
  }
  for n in nodes {
    for j, s in seeds {
      if s.dist(n.p) < 1.0e-3 {
        taken[j] = true
      }
    }
  }
  // (about a point where they touch, and that its node tells in full, the two are within the
  // tolerance of each other for a while, and any meeting found there is on no other branch)
  for q in still {
    for j, s in seeds {
      if s.dist(q.0) < q.1 {
        taken[j] = true
      }
    }
  }
  for i, seed in seeds {
    if taken[i] {
      continue
    }
    if touch_beside(a, b, seed) {
      continue
    }
    guard onto_both(a, b, seed) is Some(start) else {
      if i < known.length() {
        // a touch there, no crossing
        continue
      }
      raise NotCovered(
        "the \{a.name()} and the \{b.name()} touch near \{show_point(seed)}",
      )
    }
    if i < known.length() && crossing_tangent(a, b, start) is None {
      continue
    }
    let (run, closed) = trace_run(
      a,
      b,
      start,
      1.0,
      region,
      core,
      nodes,
      None,
      fit,
    )
    let run = if closed {
      run
    } else {
      // the other way too, joined at the seed
      let (back, _) = trace_run(
        a,
        b,
        start,
        -1.0,
        region,
        core,
        nodes,
        None,
        fit,
      )
      let p = []
      let d = []
      let t = []
      let m = back.p.length()
      let l = back.t[m - 1]
      for j in 0..<m {
        p.push(back.p[m - 1 - j])
        d.push(-back.d[m - 1 - j])
        t.push(l - back.t[m - 1 - j])
      }
      for j in 1..<run.p.length() {
        p.push(run.p[j])
        d.push(run.d[j])
        t.push(l + run.t[j])
      }
      { p, d, t, }
    }
    let crv = run.spline()
    let (t0, t1) = (run.t[0], run.t[run.t.length() - 1])
    pass(run, crv)
    if !taken[i] && i >= known.length() {
      raise Ambiguous("the trace from \{show_point(seed)} left its own start")
    }
    out.push({ crv, t0, t1, closed, tangent: false, traced: true, })
  }
  out
}
