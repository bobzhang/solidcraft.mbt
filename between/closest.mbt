// The nearest points of two faces or edges: found on their meshes, then on the exact curves
// and surfaces there. New in this port; the original asks its kernel.

///|
/// A triangle, or with two corners a segment, and the box about it.
priv struct Piece {
  at : Array[@values.Vec3]
  lo : @values.Vec3
  hi : @values.Vec3
}

///|
fn Piece::of(at : Array[@values.Vec3]) -> Piece {
  let mut lo = at[0]
  let mut hi = at[0]
  for p in at {
    lo = @values.vec3(least(lo.x, p.x), least(lo.y, p.y), least(lo.z, p.z))
    hi = @values.vec3(most(hi.x, p.x), most(hi.y, p.y), most(hi.z, p.z))
  }
  { at, lo, hi, }
}

///|
fn least(a : Double, b : Double) -> Double {
  if a < b {
    a
  } else {
    b
  }
}

///|
fn most(a : Double, b : Double) -> Double {
  if a > b {
    a
  } else {
    b
  }
}

///|
/// The square of the distance between two boxes.
fn apart(a : Piece, b : Piece) -> Double {
  let gap = (alo, ahi, blo, bhi) => most(most(blo - ahi, alo - bhi), 0.0)
  let x = gap(a.lo.x, a.hi.x, b.lo.x, b.hi.x)
  let y = gap(a.lo.y, a.hi.y, b.lo.y, b.hi.y)
  let z = gap(a.lo.z, a.hi.z, b.lo.z, b.hi.z)
  x * x + y * y + z * z
}

///|
/// Two points, and the square of the distance between them.
priv struct Pair {
  d : Double
  p : @values.Vec3
  q : @values.Vec3
}

///|
fn Pair::of(p : @values.Vec3, q : @values.Vec3) -> Pair {
  let v = q - p
  { d: dot(v, v), p, q, }
}

///|
fn Pair::turned(self : Pair) -> Pair {
  { d: self.d, p: self.q, q: self.p, }
}

///|
fn nearer(a : Pair, b : Pair) -> Pair {
  if b.d < a.d {
    b
  } else {
    a
  }
}

///|
fn clamp(t : Double) -> Double {
  if t > 0.0 {
    least(t, 1.0)
  } else {
    0.0
  }
}

///|
fn segments(
  a : @values.Vec3,
  b : @values.Vec3,
  c : @values.Vec3,
  d : @values.Vec3,
) -> Pair {
  let u = b - a
  let v = d - c
  let w = a - c
  let (uu, vv, uv) = (dot(u, u), dot(v, v), dot(u, v))
  let (uw, vw) = (dot(u, w), dot(v, w))
  let on = (p, start, along, square) => {
    start +
    (along : @values.Vec3).scale(
      if square > 0.0 {
        clamp(dot(p - start, along) / square)
      } else {
        0.0
      },
    )
  }
  let mut best = nearer(
    nearer(Pair::of(a, on(a, c, v, vv)), Pair::of(b, on(b, c, v, vv))),
    nearer(Pair::of(on(c, a, u, uu), c), Pair::of(on(d, a, u, uu), d)),
  )
  let den = uu * vv - uv * uv
  if den > 1.0e-14 * uu * vv {
    let s = (uv * vw - vv * uw) / den
    let t = (uu * vw - uv * uw) / den
    if s > 0.0 && s < 1.0 && t > 0.0 && t < 1.0 {
      best = nearer(best, Pair::of(a + u.scale(s), c + v.scale(t)))
    }
  }
  best
}

///|
/// Whether `p`, in the plane of the triangle with normal `n`, is within it.
fn within(p : @values.Vec3, t : Array[@values.Vec3], n : @values.Vec3) -> Bool {
  for i in 0..<3 {
    let a = t[i]
    if dot(cross(t[(i + 1) % 3] - a, p - a), n) < 0.0 {
      return false
    }
  }
  true
}

///|
fn segment_triangle(
  a : @values.Vec3,
  b : @values.Vec3,
  t : Array[@values.Vec3],
) -> Pair {
  let mut best = segments(a, b, t[0], t[1])
  best = nearer(best, segments(a, b, t[1], t[2]))
  best = nearer(best, segments(a, b, t[2], t[0]))
  let n = cross(t[1] - t[0], t[2] - t[0])
  let nn = dot(n, n)
  if nn == 0.0 {
    return best
  }
  let (ha, hb) = (dot(a - t[0], n), dot(b - t[0], n))
  for end in [(a, ha), (b, hb)] {
    let foot = end.0 - n.scale(end.1 / nn)
    if within(foot, t, n) {
      best = nearer(best, Pair::of(end.0, foot))
    }
  }
  if (ha > 0.0 && hb < 0.0) || (ha < 0.0 && hb > 0.0) {
    let x = a + (b - a).scale(ha / (ha - hb))
    if within(x, t, n) {
      best = nearer(best, Pair::of(x, x))
    }
  }
  best
}

///|
fn pieces(a : Piece, b : Piece) -> Pair {
  let (p, q) = (a.at, b.at)
  match (p.length(), q.length()) {
    (2, 2) => segments(p[0], p[1], q[0], q[1])
    (2, _) => segment_triangle(p[0], p[1], q)
    (_, 2) => segment_triangle(q[0], q[1], p).turned()
    _ => {
      let mut best = segment_triangle(p[0], p[1], q)
      for i in 0..<3 {
        // Two that cross are no nearer than that.
        if best.d == 0.0 {
          break
        }
        if i > 0 {
          best = nearer(best, segment_triangle(p[i], p[(i + 1) % 3], q))
        }
        best = nearer(best, segment_triangle(q[i], q[(i + 1) % 3], p).turned())
      }
      best
    }
  }
}

///|
/// How large the parts of a vector are together: no less than its length.
fn span(v : @values.Vec3) -> Double {
  v.x.abs() + v.y.abs() + v.z.abs()
}

///|
/// Whether the plane of one of two triangles shows them further apart than the root of `reach`,
/// and so far that `pieces` can't find them within it, for all it loses to rounding.
fn surely_beyond(a : Piece, b : Piece, reach : Double) -> Bool {
  guard a.at is [p0, p1, p2] && b.at is [q0, q1, q2] else { return false }
  let (pu, pv, qu, qv) = (p1 - p0, p2 - p0, q1 - q0, q2 - q0)
  let (pn, qn) = (cross(pu, pv), cross(qu, qv))
  let (pp, qq) = (dot(pn, pn), dot(qn, qn))
  // How far three points are from the plane, times the length of its normal; 0 when it parts
  // them.
  let clear = (
    o : @values.Vec3,
    n : @values.Vec3,
    x : @values.Vec3,
    y : @values.Vec3,
    z : @values.Vec3,
  ) => {
    let (h, k, l) = (dot(x - o, n), dot(y - o, n), dot(z - o, n))
    if h > 0.0 && k > 0.0 && l > 0.0 {
      least(least(h, k), l)
    } else if h < 0.0 && k < 0.0 && l < 0.0 {
      -most(most(h, k), l)
    } else {
      0.0
    }
  }
  let near = clear(q0, qn, p0, p1, p2)
  let height = if near * near > reach * qq {
    near / qq.sqrt()
  } else {
    let near = clear(p0, pn, q0, q1, q2)
    guard near * near > reach * pp else { return false }
    near / pp.sqrt()
  }
  // The normal of a thin triangle has few good digits, and points are rounded where they lie.
  let far = span(p0 - q0) + span(pu) + span(pv) + span(qu) + span(qv)
  let tilt = span(pu) * span(pv) / pp.sqrt() + span(qu) * span(qv) / qq.sqrt()
  let lost = 1.0e-14 * (far * tilt + span(p0) + span(q0))
  height - lost > reach.sqrt() * (1.0 + 1.0e-9)
}

///|
/// The nearest points of two meshes, neither of them empty.
fn meshes(a : Array[Piece], b : Array[Piece]) -> Pair {
  let mut best = Pair::of(a[0].at[0], b[0].at[0])
  if a is [x] {
    // From the piece whose box is nearest, so that few others are looked at closely.
    let mut first = 0
    let mut near = apart(x, b[0])
    for i, y in b {
      let d = apart(x, y)
      if d < near {
        first = i
        near = d
      }
    }
    best = nearer(best, pieces(x, b[first]))
    for i, y in b {
      if i != first && apart(x, y) < best.d {
        best = nearer(best, pieces(x, y))
      }
    }
    return best
  }
  // The pieces of each nearest to the other's box first, so that few are looked at closely.
  let sorted = (own : Array[Piece], other : Array[Piece]) => {
    let all = []
    for p in other {
      all.push(p.lo)
      all.push(p.hi)
    }
    let box = Piece::of(all)
    let keyed = own.map(p => (apart(p, box), p))
    keyed.sort_by_key(k => k.0)
    keyed
  }
  let (a, b) = (sorted(a, b), sorted(b, a))
  for x in a {
    if x.0 >= best.d {
      break
    }
    for y in b {
      if y.0 >= best.d {
        break
      }
      if apart(x.1, y.1) < best.d {
        best = nearer(best, pieces(x.1, y.1))
      }
    }
  }
  best
}

///|
/// Go from a pair of points to the nearest near them, on two exact shapes. None where a
/// shape is free.
fn settle(a : Shape, b : Shape, from : Pair, size : Double) -> Pair? {
  guard a.nearest(from.p) is Some(p) && b.nearest(from.q) is Some(q) else {
    return None
  }
  let mut best = Pair::of(p, q)
  // Each to the nearest of the other, in turn.
  let swing = (start : Pair, rounds : Int32) => {
    let mut now = start
    for _ in 0..<rounds {
      guard b.nearest(now.p) is Some(q) && a.nearest(q) is Some(p) else {
        break
      }
      let next = Pair::of(p, q)
      if !(next.d < now.d) {
        break
      }
      now = next
    }
    now
  }
  best = swing(best, 20)
  // Then Newton's steps for the square of the distance, over both at once.
  let mut hold = 1.0e-6
  let h = 1.0e-4 * size
  for _ in 0..<60 {
    let (u, w) = (a.ways(best.p), b.ways(best.q))
    let n = u.length() + w.length()
    let at = (s : Array[Double]) => {
      let mut p = best.p
      let mut q = best.q
      for i, x in s {
        if i < u.length() {
          p = p + u[i].scale(x)
        } else {
          q = q + w[i - u.length()].scale(x)
        }
      }
      match (a.nearest(p), b.nearest(q)) {
        (Some(p), Some(q)) => Pair::of(p, q)
        _ => best
      }
    }
    let step = (pairs : Array[(Int32, Double)]) => {
      let s = Array::make(n, 0.0)
      for one in pairs {
        s[one.0] += one.1
      }
      at(s).d
    }
    let slope = Array::makei(n, i => {
      (step([(i, h)]) - step([(i, -h)])) / (2.0 * h)
    })
    let bend = Array::makei(n, _ => Array::make(n, 0.0))
    for i in 0..<n {
      bend[i][i] = (step([(i, h)]) - 2.0 * best.d + step([(i, -h)])) / (h * h)
      for j in 0..<i {
        let c = (
            step([(i, h), (j, h)]) -
            step([(i, h), (j, -h)]) -
            step([(i, -h), (j, h)]) +
            step([(i, -h), (j, -h)])
          ) /
          (4.0 * h * h)
        bend[i][j] = c
        bend[j][i] = c
      }
    }
    let mut better = false
    for _ in 0..<12 {
      if solve(bend, slope, hold) is Some(s) {
        let next = at(s.map(x => -x))
        if next.d < best.d {
          better = best.d - next.d > 1.0e-15 * best.d
          best = next
          hold = hold * 0.1
          break
        }
      }
      hold = most(hold, 1.0e-9) * 10.0
    }
    if !better {
      break
    }
  }
  Some(swing(best, 20))
}

///|
/// The solution of (m + hold) x = r, where that is positive definite.
fn solve(
  m : Array[Array[Double]],
  r : Array[Double],
  hold : Double,
) -> Array[Double]? {
  let n = r.length()
  let l = Array::makei(n, _ => Array::make(n, 0.0))
  for i in 0..<n {
    for j in 0..<=i {
      let mut s = m[i][j] + (if i == j { hold } else { 0.0 })
      for k in 0..<j {
        s -= l[i][k] * l[j][k]
      }
      if i == j {
        guard s > 0.0 else { return None }
        l[i][i] = s.sqrt()
      } else {
        l[i][j] = s / l[j][j]
      }
    }
  }
  let y = r.copy()
  for i in 0..<n {
    for k in 0..<i {
      y[i] -= l[i][k] * y[k]
    }
    y[i] /= l[i][i]
  }
  for i in n>..0 {
    for k in (i + 1)..<n {
      y[i] -= l[k][i] * y[k]
    }
    y[i] /= l[i][i]
  }
  Some(y)
}
