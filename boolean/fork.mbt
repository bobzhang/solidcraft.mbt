// Not a port (see error.mbt): where two surfaces touch in a point and cross in two curves that
// run through it side by side. So do a ring's top circle and a pipe or another ring as high
// as it, which happens as soon as sizes are round. The surfaces part so slowly there that no
// tracing starts from the point; but each curve lies over the way they share, and is found
// slice by slice, out to where the two are well apart.

///|
/// The height over a contact's plane at which `a` has the point `(x, y)`, and how far that
/// point is from `b`.
fn over_plane(
  a : Srf,
  b : Srf,
  p : @values.Vec3,
  n : @values.Vec3,
) -> (@values.Vec3, Double)? {
  let mut q = p
  for _ in 0..<12 {
    let d = a.dist(q)
    if d.abs() < 1.0e-15 * (1.0 + q.len()) {
      break
    }
    let k = a.grad(q).dot(n)
    if k.abs() < 0.5 {
      return None
    }
    q = along(q, -d / k, n)
  }
  if a.dist(q).abs() < 1.0e-13 * (1.0 + q.len()) {
    Some((q, b.dist(q)))
  } else {
    None
  }
}

///|
/// The two curves by which the crossing leaves a contact along the way in which the distance
/// between the surfaces doesn't grow, each to both sides, as nodes at their far ends, and the
/// radius of the ball round the contact in which these are all of the crossing. `None` where
/// that can't be shown.
fn Contact::fork(
  self : Contact,
  a : Srf,
  b : Srf,
  small : Double,
  fit : Double,
) -> (Array[Node], Double)? {
  if self.off.abs() > 1.0e-12 * (1.0 + self.p.len()) {
    return None
  }
  let mean = 0.5 * (self.q0 + self.q2)
  let half = 0.5 * (self.q0 - self.q2)
  let r = @det.hypot(half, self.q1)
  let t = 0.5 * @det.atan2(self.q1, half) +
    (if mean < 0.0 { FRAC_PI_2 } else { 0.0 })
  let steep = mean.abs() + r
  if !(steep > 1.0e-3) {
    return None
  }
  let (s, c) = @det.sin_cos(t)
  // the way they part, and the one along which they don't
  let y = along(self.x.scale(c), s, self.y)
  let n = a.grad(self.p)
  let x = y.cross(n)
  let sign = if mean < 0.0 { -1.0 } else { 1.0 }
  let gap = (u : Double, v : Double) => {
    match over_plane(a, b, along(along(self.p, u, x), v, y), n) {
      Some((q, d)) => Some((q, sign * d))
      None => None
    }
  }
  for k in [4.0, 2.0, 1.0, 0.5, 0.25] {
    let far = k * small
    if stubs(a, b, self.p, x, far, steep, fit, gap) is Some(nodes) {
      return Some((nodes, far))
    }
  }
  None
}

///|
fn stubs(
  a : Srf,
  b : Srf,
  p : @values.Vec3,
  x : @values.Vec3,
  far : Double,
  steep : Double,
  fit : Double,
  gap : (Double, Double) -> (@values.Vec3, Double)?,
) -> Array[Node]? {
  // apart wherever it is farther across than along
  for i in 1..<17 {
    let l = far * i.to_double() / 16.0
    for j in 0..<9 {
      let (s, c) = @det.sin_cos((0.25 + 0.0625 * j.to_double()) * PI)
      for way in [l, -l] {
        guard gap(way * c, way * s) is Some((_, d)) &&
          d > 0.05 * steep * l * l * s * s else {
          return None
        }
      }
    }
  }
  let n = 32
  let out = []
  for side in [1.0, -1.0] {
    let low = [p]
    let high = [p]
    for i in 1..<(n + 1) {
      let u = side * far * i.to_double() / n.to_double()
      guard two_roots(v => gap(u, v), u.abs(), steep) is Some((q, r)) else {
        return None
      }
      low.push(q)
      high.push(r)
    }
    for l in [low, high] {
      let away = x.scale(side)
      let tangent = (q : @values.Vec3) => {
        match unit(a.grad(q).cross(b.grad(q))) {
          Some(t) => Some(if t.dot(away) < 0.0 { -t } else { t })
          None => None
        }
      }
      let run : Run = { p: [p], d: [away], t: [0.0], }
      for i in 1..<(n / 2 + 1) {
        let (from, d) = (run.p[i - 1], run.d[i - 1])
        let q = l[2 * i]
        guard tangent(q) is Some(e) && e.dot(d) > 0.9 else { return None }
        let chord = from.dist(q)
        let turn = d.cross(e).len()
        let len = chord * (1.0 + turn * turn / 24.0)
        // the slice between tells how well the span fits, sideways too
        let c = hermite(from, d, q, e, len)
        let m = l[2 * i - 1]
        let mid = (c[0] + c[1].scale(3.0) + c[2].scale(3.0) + c[3]).scale(0.125)
        let off = m - mid
        let off = along(off, -off.dot(away), away)
        if !(off.len() <= fit) || dmax(span_bound(a, c), span_bound(b, c)) > fit {
          return None
        }
        run.p.push(q)
        run.d.push(e)
        run.t.push(run.t[i - 1] + len)
      }
      let last = n / 2
      out.push({ p: run.p[last], ways: [run.d[last]], stub: Some(run), })
    }
  }
  Some(out)
}

///|
/// Where a function that falls and then rises over `[-wide, wide]` is 0: the points there, if
/// it is clearly below 0 between them.
fn two_roots(
  f : (Double) -> (@values.Vec3, Double)?,
  wide : Double,
  steep : Double,
) -> (@values.Vec3, @values.Vec3)? {
  let mut bad = false
  let at = (v : Double) => {
    match f(v) {
      Some((_, d)) => d
      None => {
        bad = true
        0.0
      }
    }
  }
  let mut lo = -wide
  let mut hi = wide
  for _ in 0..<80 {
    let u = lo + (hi - lo) / 3.0
    let v = hi - (hi - lo) / 3.0
    if at(u) < at(v) {
      hi = v
    } else {
      lo = u
    }
  }
  let mid = 0.5 * (lo + hi)
  // (deep enough for rounding to matter nothing where it crosses 0)
  let deep = -at(mid)
  if bad || !(deep > 1.0e-12 * steep && at(-wide) > 0.0 && at(wide) > 0.0) {
    return None
  }
  let root = (out : Double) => {
    let mut lo = mid
    let mut hi = out
    for _ in 0..<70 {
      let m = 0.5 * (lo + hi)
      if at(m) < 0.0 {
        lo = m
      } else {
        hi = m
      }
    }
    f(0.5 * (lo + hi)).map(q => q.0)
  }
  guard root(-wide) is Some(p) && root(wide) is Some(q) && !bad else {
    return None
  }
  Some((p, q))
}

///|
/// A run that begins, or ends, at the far end of such a curve, with that curve.
fn Run::with_stubs(self : Run, first : Run?, last : Run?) -> Run {
  let p = []
  let d = []
  let t = []
  let mut from = 0.0
  if first is Some(s) {
    let m = s.p.length() - 1
    for i in 0..<m {
      p.push(s.p[i])
      d.push(s.d[i])
      t.push(s.t[i])
    }
    from = s.t[m]
  }
  for i, q in self.p {
    p.push(q)
    d.push(self.d[i])
    t.push(from + self.t[i])
  }
  if last is Some(s) {
    let m = s.p.length() - 1
    let end = t[t.length() - 1]
    for i in 1..<(m + 1) {
      p.push(s.p[m - i])
      d.push(-s.d[m - i])
      t.push(end + s.t[m] - s.t[m - i])
    }
  }
  { p, d, t, }
}
