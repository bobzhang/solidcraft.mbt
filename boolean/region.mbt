// Not a port (see error.mbt): regions of a face in its chart: their boundary as segments
// that know their curve, whether a point lies in them, and a point well inside.

///|
/// A stretch of a boundary in the chart. Its curve stays within `sag` of the chord.
priv struct Seg {
  a : @values.Vec2
  b : @values.Vec2
  crv : Crv
  ta : Double
  tb : Double
  sag : Double
  /// Twice the signed area between the chord and the curve.
  bow : Double
  /// Which of the loop's strands it is on.
  on : Int32
}

///|
/// The chart point of the curve at `t`, its angles near `near`. On an axis the angle is the
/// one the curve leaves or arrives at, towards `into`.
fn chart_at(
  s : Srf,
  crv : Crv,
  t : Double,
  near : @values.Vec2,
  into : Double,
) -> @values.Vec2 {
  let p = crv.at(t)
  if (s.axis() is Some(a) && a.turn(p) is Some((rho, _)) && rho > 1.0e-7) ||
    !s.turns() {
    return s.chart(p, near)
  }
  guard s.axis() is Some(a) else { return s.chart(p, near) }
  let (_, d, _) = crv.ders(t)
  let d = if into >= t { d } else { -d }
  let th = near_angle(@det.atan2(d.dot(a.y), d.dot(a.x)), near.x)
  { x: th / s.angle_of(1.0), y: s.chart(p, near).y, }
}

///|
fn seg(
  s : Srf,
  crv : Crv,
  ta : Double,
  tb : Double,
  a : @values.Vec2,
  b : @values.Vec2,
  on : Int32,
) -> Seg {
  if crv is Line(_, _) && s is Plane(..) {
    return { a, b, crv, ta, tb, sag: 0.0, bow: 0.0, on, }
  }
  let tm = 0.5 * (ta + tb)
  let near = s.angles_of((a + b).scale(0.5))
  let m = chart_at(s, crv, tm, near, tb)
  let mut off = to_segment(m, a, b)
  if !(crv is Conic(_) && s is Plane(..)) {
    // the middle of an S-shaped stretch is on its chord
    for t in [0.25, 0.75] {
      let q = chart_at(s, crv, ta + t * (tb - ta), near, tb)
      off = dmax(off, to_segment(q, a, b))
    }
  }
  {
    a,
    b,
    crv,
    ta,
    tb,
    sag: 2.0 * off + 1.0e-12,
    // (as a parabola's: 4/3 of the triangle)
    bow: 4.0 / 3.0 * (m - a).cross(b - a),
    on,
  }
}

///|
fn to_segment(p : @values.Vec2, a : @values.Vec2, b : @values.Vec2) -> Double {
  let d = b - a
  let l = d.dot(d)
  let t = if l > 0.0 { clamp((p - a).dot(d) / l, 0.0, 1.0) } else { 0.0 }
  let v = p - (a + d.scale(t))
  v.dot(v).sqrt()
}

///|
/// The stations with more between them where the curve passes an axis so near that its angle
/// turns fast.
fn near_axis(s : Srf, crv : Crv, st : Array[Double]) -> Array[Double] {
  guard s is (Sphere(a, ..) | Cone(a, ..) | Spun({ a, .. }) | Cap({ a, .. })) else {
    return st
  }
  let angle = (t : Double) => {
    let (x, y, _) = a.in_frame(crv.at(t))
    if x * x + y * y > 1.0e-14 {
      Some(@det.atan2(y, x))
    } else {
      None
    }
  }
  let turn = (p : Double?, q : Double?) => {
    match (p, q) {
      (Some(p), Some(q)) => near_angle(q - p, 0.0)
      _ => 0.0
    }
  }
  let out = [st[0]]
  letrec visit = (
    t0 : Double,
    a0 : Double?,
    t1 : Double,
    a1 : Double?,
    depth : Int32,
  ) => {
    let tm = 0.5 * (t0 + t1)
    let am = angle(tm)
    let (x, y) = (turn(a0, am), turn(am, a1))
    if depth < 40 && (x.abs() + y.abs() > 0.6 || (x - y).abs() > 0.03) {
      visit(t0, a0, tm, am, depth + 1)
      visit(tm, am, t1, a1, depth + 1)
    } else {
      out.push(t1)
    }
  }
  for i in 1..<st.length() {
    visit(st[i - 1], angle(st[i - 1]), st[i], angle(st[i]), 0)
  }
  if s is Cap(w) && !w.kinks.is_empty() {
    // and where it passes from one curve of the outline to the next
    let all = [out[0]]
    for i in 1..<out.length() {
      let (a, b) = (out[i - 1], out[i])
      let ts = []
      if (angle(a), angle(b)) is (Some(x), Some(y)) {
        let y = near_angle(y, x)
        for k in w.kinks {
          let th = near_angle(w.angle(k), 0.5 * (x + y))
          if (x - th) * (y - th) < 0.0 &&
            dmin((x - th).abs(), (y - th).abs()) > 1.0e-9 {
            let mut lo = a
            let mut hi = b
            for _ in 0..<60 {
              let m = 0.5 * (lo + hi)
              let z = near_angle(angle(m).unwrap_or(x), th)
              if (z - th) * (x - th) > 0.0 {
                lo = m
              } else {
                hi = m
              }
            }
            ts.push(0.5 * (lo + hi))
          }
        }
      }
      ts.sort()
      for t in ts {
        all.push(t)
      }
      all.push(b)
    }
    return all
  }
  out
}

///|
/// The chart point `far` from the strand's end, or half way back along it, near `near`.
fn Strand::back_by(
  self : Strand,
  s : Srf,
  far : Double,
  near : @values.Vec2,
) -> @values.Vec2 {
  let (end, start) = if self.forward {
    (self.t1, self.t0)
  } else {
    (self.t0, self.t1)
  }
  let into = 0.5 * (start + end)
  let p = self.crv.at(end)
  let mut lo = 0.0
  let mut hi = 1.0
  if self.crv.at(into).dist(p) > far {
    for _ in 0..<40 {
      let mid = 0.5 * (lo + hi)
      if self.crv.at(end + mid * (into - end)).dist(p) > far {
        hi = mid
      } else {
        lo = mid
      }
    }
  }
  chart_at(s, self.crv, end + hi * (into - end), near, into)
}

///|
/// The boundary loop's segments in the chart of `s`. The angles run on from strand to
/// strand; across an axis they turn the way that keeps the region (on the left, seen from
/// `sign` times the gradient). `near` are angles for a loop none of whose strands has any.
fn loop_path(
  s : Srf,
  sign : Double,
  strands : Array[Strand],
  near : @values.Vec2,
) -> Array[Seg] {
  let out = []
  let mut th = near
  let mut known = false
  let turns = s.turns()
  // start at a strand whose angle is known
  let n = strands.length()
  let mut first = 0
  if turns {
    for i, x in strands {
      if !x.angle.x.is_nan() {
        first = i
        known = true
        break
      }
    }
    if !known && s.axis() is Some(a) {
      // or else away from the axis: the turn across it is told when the loop comes there
      for i, x in strands {
        let p = x.crv.at(if x.forward { x.t0 } else { x.t1 })
        if a.turn(p) is Some((rho, _)) && rho > 1.0e-7 {
          first = i
          break
        }
      }
    }
  }
  for i in 0..<n {
    let x = strands[(first + i) % n]
    let st = near_axis(s, x.crv, x.crv.stations(x.t0, x.t1, 24, per_span=4))
    let st = if x.crv is Line(_, _) && s is (Sphere(_, ..) | Cone(_, ..)) {
      let k = 8
      Array::makei(k + 1, j => {
        x.t0 + (x.t1 - x.t0) * j.to_double() / k.to_double()
      })
    } else {
      st
    }
    let m = st.length()
    let into = 0.5 * (x.t0 + x.t1)
    if !turns {
      let mut a = s.chart(
        x.crv.at(if x.forward { st[0] } else { st[m - 1] }),
        @values.vec2_zero,
      )
      for j in 1..<m {
        let (ta, tb) = if x.forward {
          (st[j - 1], st[j])
        } else {
          (st[m - j], st[m - 1 - j])
        }
        let b = s.chart(x.crv.at(tb), @values.vec2_zero)
        out.push(seg(s, x.crv, ta, tb, a, b, (first + i) % n))
        a = b
      }
      continue
    }
    // the chart points, unwrapped from the middle when its angle is known, else from the
    // start
    let pts = Array::make(m, @values.vec2_zero)
    let at = (j : Int32) => if x.forward { j } else { m - 1 - j }
    if !x.angle.x.is_nan() {
      let mid = chart_at(s, x.crv, into, x.angle, into)
      let mut c = m
      for j in 0..<m {
        if st[j] >= into {
          c = j
          break
        }
      }
      let mut prev = s.angles_of(mid)
      for j in c..<m {
        pts[j] = chart_at(s, x.crv, st[j], prev, into)
        prev = s.angles_of(pts[j])
      }
      prev = s.angles_of(mid)
      for j in 0..<c {
        let j = c - 1 - j
        pts[j] = chart_at(s, x.crv, st[j], prev, into)
        prev = s.angles_of(pts[j])
      }
    } else {
      let mut prev = th
      let p0 = x.crv.at(st[at(0)])
      let start = chart_at(s, x.crv, st[at(0)], prev, into)
      let on_axis = s.axis() is Some(a) &&
        !(a.turn(p0) is Some((rho, _)) && rho > 1.0e-7)
      if on_axis && (known || i > 0) && s.axis() is Some(a) {
        // which end of the axis: above, the way back to the left lowers the angle
        let high = match s {
          Sphere(_, ..) => (p0 - a.o).dot(a.z) > 0.0
          Cone(_, k~, ..) => k < 0.0
          Spun(w) => w.foot(p0).v > 0.5 * (w.lo + w.hi)
          _ => true
        }
        let way = if high == (sign > 0.0) { -1.0 } else { 1.0 }
        let mut u = near_angle(s.angle_of(start.x), th.x)
        // straight back along the way it came is nothing or a whole turn: a step on tells,
        // on both curves as far from the axis, for either may bend away from the other
        let step = if (u - th.x).abs() < 1.0e-6 {
          let came = strands[(first + i + n - 1) % n]
          // (a step that shows more than a traced curve's own error)
          let t = st[at(0)]
          let mut on = th
          let mut back = th
          let mut step = 0.0
          for f in [0.01, 0.03, 0.1, 0.3, 1.0] {
            on = s.angles_of(chart_at(s, x.crv, t + f * (into - t), on, into))
            back = s.angles_of(
              came.back_by(s, x.crv.at(t + f * (into - t)).dist(p0), back),
            )
            step = on.x - back.x
            if step.abs() > 1.0e-3 {
              break
            }
          }
          if step.abs() > 1.0e-3 {
            step
          } else {
            0.0
          }
        } else {
          u - th.x
        }
        if way * step < 0.0 {
          u += way * TAU
        }
        prev = { x: u, y: 0.0, }
      }
      for j in 0..<m {
        pts[at(j)] = chart_at(s, x.crv, st[at(j)], prev, into)
        prev = s.angles_of(pts[at(j)])
      }
    }
    for j in 1..<m {
      let (p, q) = (at(j - 1), at(j))
      out.push(seg(s, x.crv, st[p], st[q], pts[p], pts[q], (first + i) % n))
    }
    th = s.angles_of(pts[at(m - 1)])
  }
  out
}

///|
/// Twice the signed area the segments enclose, a turn of the chart closed along it, and how
/// far the end lies from the start. (The curves' bows count: a strip between two curves may be
/// narrower than their chords are off.)
fn path_area(path : Array[Seg]) -> (Double, @values.Vec2) {
  if path.is_empty() {
    return (0.0, @values.vec2_zero)
  }
  let o = path[0].a
  let mut sum = 0.0
  let mut prev = @values.vec2_zero
  for x in path {
    // the jump along an axis' end belongs to the loop
    let a = x.a - o
    let b = x.b - o
    sum += prev.cross(a)
    sum += a.cross(b) + x.bow
    prev = b
  }
  let end = path[path.length() - 1].b
  (sum, end - o)
}

///|
/// Whether a chart point lies inside the loops (by crossings to the right). Segments nearer
/// than their sag are cut finer first.
fn inside_path(s : Srf, paths : Array[Array[Seg]], q : @values.Vec2) -> Bool {
  let mut odd = false
  let count = (a : @values.Vec2, b : @values.Vec2) => {
    if (a.y > q.y) != (b.y > q.y) {
      let x = a.x + (b.x - a.x) * ((q.y - a.y) / (b.y - a.y))
      if x > q.x {
        odd = !odd
      }
    }
  }
  letrec visit = (x : Seg, depth : Int32) => {
    if q.y > dmax(x.a.y, x.b.y) + x.sag ||
      q.y < dmin(x.a.y, x.b.y) - x.sag ||
      q.x > dmax(x.a.x, x.b.x) + x.sag {
      // no part of it is level with the point and beyond it
    } else if x.sag > 0.0 && depth < 40 && to_segment(q, x.a, x.b) <= x.sag {
      let tm = 0.5 * (x.ta + x.tb)
      let m = chart_at(s, x.crv, tm, s.angles_of((x.a + x.b).scale(0.5)), x.tb)
      visit(seg(s, x.crv, x.ta, tm, x.a, m, x.on), depth + 1)
      visit(seg(s, x.crv, tm, x.tb, m, x.b, x.on), depth + 1)
    } else {
      count(x.a, x.b)
    }
  }
  for path in paths {
    for i, x in path {
      let from = if i > 0 { path[i - 1].b } else { path[path.length() - 1].b }
      if from.y != x.a.y {
        count(from, x.a)
      }
      visit(x, 0)
    }
  }
  odd
}

///|
/// Chart points well inside the loops, the farthest from the boundary first: middles of the
/// gaps over several lines across. None when the region is empty.
fn inner_points(
  s : Srf,
  paths : Array[Array[Seg]],
  depth~ : Int32 = 0,
) -> Array[(@values.Vec2, Double)] {
  let mut lo = inf
  let mut hi = -inf
  let mut big = 0.0
  for path in paths {
    for x in path {
      lo = dmin(dmin(x.a.y, x.b.y), lo)
      hi = dmax(dmax(x.a.y, x.b.y), hi)
      big = dmax(dmax(x.a.x.abs(), x.b.x.abs()), big)
    }
  }
  // a cone's chart is in angles across: lengths there
  let scale = match s {
    Cone(_, r0~, k~, ..) => dmax((r0 + k * 0.5 * (lo + hi)).abs(), 1.0e-6)
    _ => 1.0
  }
  let found : Array[(@values.Vec2, Double)] = []
  for
    f in [
      0.5, 0.381966, 0.618034, 0.23607, 0.76393, 0.1459, 0.8541, 0.0557, 0.9443,
      0.0123, 0.9877,
    ] {
    let y = lo + (hi - lo) * f
    let xs = []
    for path in paths {
      for i, x in path {
        let from = if i > 0 { path[i - 1].b } else { path[path.length() - 1].b }
        for pair in [(from, x.a), (x.a, x.b)] {
          let (a, b) = pair
          if (a.y > y) != (b.y > y) {
            xs.push(a.x + (b.x - a.x) * ((y - a.y) / (b.y - a.y)))
          }
        }
      }
    }
    xs.sort()
    let gaps = []
    for i in 0..<(xs.length() / 2) {
      gaps.push((xs[2 * i], xs[2 * i + 1]))
    }
    // the widest few will do
    stable_sort(gaps, (a, b) => (b.1 - b.0).compare(a.1 - a.0))
    for gap in gaps.iter().take(4) {
      for g in [0.5, 0.381966, 0.7639] {
        let q : @values.Vec2 = { x: gap.0 + g * (gap.1 - gap.0), y, }
        let mut clear = inf
        for path in paths {
          for x in path {
            let f = (p : @values.Vec2) => {
              ({ x: p.x * scale, y: p.y, } : @values.Vec2)
            }
            clear = dmin(
              to_segment(f(q), f(x.a), f(x.b)) - x.sag * scale,
              clear,
            )
          }
          if clear <= 0.0 {
            break
          }
        }
        if clear > 0.0 {
          found.push((q, clear))
        }
      }
    }
  }
  if found.is_empty() && depth < 7 {
    // too narrow for the chords: cut them finer
    return inner_points(
      s,
      paths.map(path => {
        let out = []
        for x in path {
          if x.sag == 0.0 {
            out.push(x)
            continue
          }
          let tm = 0.5 * (x.ta + x.tb)
          let near = s.angles_of((x.a + x.b).scale(0.5))
          let m = chart_at(s, x.crv, tm, near, x.tb)
          out.push(seg(s, x.crv, x.ta, tm, x.a, m, x.on))
          out.push(seg(s, x.crv, tm, x.tb, m, x.b, x.on))
        }
        out
      }),
      depth=depth + 1,
    )
  }
  stable_sort(found, (a, b) => b.1.compare(a.1))
  found
}

///|
/// Where a point of a face's surface lies on the face.
priv enum Place {
  Out
  /// On these edges of it, at these parameters.
  On(Array[(Int32, Double)])
  In
}

///|
fn Work::path(self : Work, f : Fac) -> Array[Array[Seg]] {
  match f.path {
    Some(p) => p
    None => {
      let p = f.loops.map(l => {
        loop_path(
          f.srf,
          f.sign,
          l.map(u => {
            let e = self.edges[u.edge]
            {
              crv: e.crv,
              t0: e.t0,
              t1: e.t1,
              forward: u.forward,
              angle: u.angle,
            }
          }),
          f.middle,
        )
      })
      f.path = Some(p)
      p
    }
  }
}

///|
/// Whether the face's surface goes round its axis more than once, as the crest of a thread
/// does: a face like that lies in one turn of the chart after another. (No thread has a
/// thousand turns: only a damaged record would.)
fn Fac::winds(self : Fac) -> Bool {
  let ((lo, hi), _) = self.map.angles()
  hi - lo > TAU + 1.0e-6 && hi - lo < 1000.0 * TAU
}

///|
/// The chart point of `p` on the face's surface, in the turn in which the face has it, or
/// comes nearest to it.
fn Work::chart_in(self : Work, f : Fac, p : @values.Vec3) -> @values.Vec2 {
  let q = f.srf.chart(p, f.middle)
  if !f.winds() {
    return q
  }
  let ((lo, hi), _) = f.map.angles()
  let paths = self.path(f)
  let th = f.srf.angle_of(q.x)
  let mut best = q
  let mut least = inf
  let from = ((lo - th) / TAU).floor()
  for i in 0..<(((hi - lo) / TAU).to_int() + 3) {
    let k = from + i.to_double()
    let q = f.srf.turned(q, { x: k * TAU, y: 0.0, })
    if inside_path(f.srf, paths, q) {
      return q
    }
    for path in paths {
      for x in path {
        let d = to_segment(q, x.a, x.b)
        if d < least {
          least = d
          best = q
        }
      }
    }
  }
  best
}

///|
/// Where the point `p`, on the surface of `f`, lies on the face.
fn Work::place(self : Work, f : Fac, p : @values.Vec3) -> Place {
  if !f.box.holds(p, self.eps) {
    return Out
  }
  let on : Array[(Int32, Double)] = []
  for l in f.loops {
    for u in l {
      let e = self.edges[u.edge]
      if e.box.holds(p, self.eps) {
        let (t, d) = e.crv.nearest(p, e.t0, e.t1)
        if d <= self.eps && !on.iter().any(x => x.0 == u.edge) {
          on.push((u.edge, t))
        }
      }
    }
  }
  if !on.is_empty() {
    return On(on)
  }
  for v in f.points {
    if self.verts[v].dist(p) <= self.eps {
      return On([])
    }
  }
  let q = self.chart_in(f, p)
  if inside_path(f.srf, self.path(f), q) {
    In
  } else {
    Out
  }
}
