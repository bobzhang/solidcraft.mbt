// New in this port, not ported: whether the edges of a face cross after a move. Every edge is
// made again on its two faces alone, so one can run on over another edge that it didn't meet
// before, or an opening leave its face. The original's offset refuses loops that cross
// (solidcore-kernel, `LoopsCross`).

///|
/// A stretch of an edge in a face's parameters, between two of the edge's.
priv struct Stretch {
  edge : Int32
  from : Double
  to : Double
  a : @values.Vec2
  b : @values.Vec2
}

///|
/// Whether two edges of the face cross away from their ends.
fn edges_cross(f : @brep.Face) -> Bool raise FacesError {
  let curves : Array[@brep.Curve2] = []
  let stretches : Array[Stretch] = []
  for l in f.loops {
    guard l is Edges(edges~) else { continue }
    for u in edges {
      let edge = curves.length()
      curves.push(u.pcurve)
      let (t0, t1) = ends_of(u.pcurve)
      let n = match u.pcurve {
        Spline(points~, ..) if points.length() == 2 => 1
        _ => 64
      }
      let mut from = t0
      let mut a = pcurve_at(u.pcurve, t0).0
      for i in 1..<=n {
        let to = t0 + (t1 - t0) * i.to_double() / n.to_double()
        let b = pcurve_at(u.pcurve, to).0
        // where the edge turns back in between, there too
        for k in [0, 1] {
          if turning(u.pcurve, from, to, k) is Some(t) {
            let c = pcurve_at(u.pcurve, t).0
            stretches.push({ edge, from, to: t, a, b: c, })
            from = t
            a = c
          }
        }
        stretches.push({ edge, from, to, a, b, })
        from = to
        a = b
      }
    }
  }
  let size = (f.domain.0.1 - f.domain.0.0, f.domain.1.1 - f.domain.1.0)
  for i in 0..<stretches.length() {
    let p = stretches[i]
    for j in 0..<i {
      let q = stretches[j]
      if p.edge != q.edge &&
        p.meets(q) &&
        cross_truly(at(curves, p.edge), at(curves, q.edge), p, q, size) {
        return true
      }
    }
  }
  false
}

///|
/// Whether an opening of the flat face lies wholly outside the rest of it.
fn Model::opening_left(
  self : Model,
  f : MFace,
  near : Double,
) -> Bool raise FacesError {
  if f.loops.length() < 2 || !(f.sup is Plane(_, _)) {
    return false
  }
  let sheet = self.sheet(f)
  for i, l in f.loops {
    let turn = turned_area(sheet.loops[i])
    if turn < 0.0 && l.length() > 0 {
      let others = [ for j, o in sheet.loops if j != i => o ]
      let p = self.edge(l[0].edge).path.at(0.5).0
      if sheet.depth_in(others, p) < -near {
        return true
      }
    }
  }
  false
}

///|
fn ends_of(c : @brep.Curve2) -> (Double, Double) raise FacesError {
  let knots = match c {
    Spline(knots~, ..) | RationalSpline(knots~, ..) => knots
  }
  (at(knots, 0), at(knots, knots.length() - 1))
}

///|
/// Where the curve is furthest along the first (`k` = 0) or second parameter within a stretch.
fn turning(
  c : @brep.Curve2,
  from : Double,
  to : Double,
  k : Int32,
) -> Double? raise FacesError {
  let rate = t => {
    let d = pcurve_at(c, t).1
    if k == 0 {
      d.x
    } else {
      d.y
    }
  }
  let mut lo = from
  let mut hi = to
  let up = rate(lo)
  if !(up * rate(hi) < 0.0) {
    return None
  }
  for _ in 0..<40 {
    let mid = 0.5 * (lo + hi)
    if up * rate(mid) > 0.0 {
      lo = mid
    } else {
      hi = mid
    }
  }
  if lo > from && hi < to {
    Some(lo)
  } else {
    None
  }
}

///|
fn Stretch::meets(self : Stretch, o : Stretch) -> Bool {
  let apart = (a : Double, b : Double, c : Double, d : Double) => {
    fmax(a, b) < fmin(c, d) || fmax(c, d) < fmin(a, b)
  }
  if apart(self.a.x, self.b.x, o.a.x, o.b.x) ||
    apart(self.a.y, self.b.y, o.a.y, o.b.y) {
    return false
  }
  let turn = (a : @values.Vec2, b : @values.Vec2, c : @values.Vec2) => {
    (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
  }
  turn(self.a, self.b, o.a) * turn(self.a, self.b, o.b) <= 0.0 &&
  turn(o.a, o.b, self.a) * turn(o.a, o.b, self.b) <= 0.0
}

///|
/// Whether the curves themselves cross where the chords of two of their stretches do, at an
/// angle and away from their ends. Two that only touch there, like a round's edge that runs on
/// smoothly from another, may cross by rounding.
fn cross_truly(
  c : @brep.Curve2,
  d : @brep.Curve2,
  p : Stretch,
  q : Stretch,
  size : (Double, Double),
) -> Bool raise FacesError {
  let mut s = 0.5 * (p.from + p.to)
  let mut t = 0.5 * (q.from + q.to)
  let mut sine = 0.0
  let (s0, s1) = ends_of(c)
  let (t0, t1) = ends_of(d)
  for _ in 0..<30 {
    let (a, da) = pcurve_at(c, s)
    let (b, db) = pcurve_at(d, t)
    let (x, y) = ((b.x - a.x) / size.0, (b.y - a.y) / size.1)
    let (ax, ay) = (da.x / size.0, da.y / size.1)
    let (bx, by) = (db.x / size.0, db.y / size.1)
    let det = by * ax - bx * ay
    let long = ((ax * ax + ay * ay) * (bx * bx + by * by)).sqrt()
    if !(det.abs() > 1.0e-9 * long) {
      return false
    }
    sine = det.abs() / long
    if fmax(x.abs(), y.abs()) < 1.0e-12 {
      break
    }
    s = fmin(s1, fmax(s0, s + (x * by - y * bx) / det))
    t = fmin(t1, fmax(t0, t + (x * ay - y * ax) / det))
  }
  let a = pcurve_at(c, s).0
  let b = pcurve_at(d, t).0
  let gap = fmax((a.x - b.x).abs() / size.0, (a.y - b.y).abs() / size.1)
  let away = (t : Double, lo : Double, hi : Double) => {
    fmin(t - lo, hi - t) > 1.0e-6 * (hi - lo)
  }
  gap < 1.0e-9 && sine > 1.0e-3 && away(s, s0, s1) && away(t, t0, t1)
}
