// New in this port, not ported: whether the edges of a face cross after a move. Every edge is
// made again on its two faces alone, so one can run on over another edge that it didn't meet
// before, or an opening leave its face. The original's offset refuses loops that cross
// (solidcore-kernel, `LoopsCross`).

///|
/// A stretch of an edge in a face's parameters, between two of the edge's.
priv struct Stretch {
  from : Double
  to : Double
  a : @values.Vec2
  b : @values.Vec2
}

///|
/// An edge of a face in its parameters: its curve, cut into stretches, and the box round it.
priv struct Traced {
  curve : @brep.Curve2
  stretches : Array[Stretch]
  lo : @values.Vec2
  hi : @values.Vec2
}

///|
fn Traced::of(curve : @brep.Curve2) -> Traced raise FacesError {
  let stretches : Array[Stretch] = []
  let (t0, t1) = ends_of(curve)
  let n = match curve {
    Spline(points~, ..) if points.length() == 2 => 1
    _ => 64
  }
  let mut from = t0
  let mut a = pcurve_at(curve, t0).0
  let mut lo = a
  let mut hi = a
  let push = (to : Double, b : @values.Vec2) => {
    stretches.push({ from, to, a, b, })
    from = to
    a = b
    lo = { x: fmin(lo.x, b.x), y: fmin(lo.y, b.y), }
    hi = { x: fmax(hi.x, b.x), y: fmax(hi.y, b.y), }
  }
  for i in 1..<=n {
    let to = t0 + (t1 - t0) * i.to_double() / n.to_double()
    let b = pcurve_at(curve, to).0
    // where the edge turns back in between, there too
    for k in [0, 1] {
      if turning(curve, from, to, k) is Some(t) {
        push(t, pcurve_at(curve, t).0)
      }
    }
    push(to, b)
  }
  { curve, stretches, lo, hi, }
}

///|
/// The stretches of the edge that come into the box round another.
fn Traced::beside(self : Traced, o : Traced) -> Array[Stretch] {
  self.stretches.filter(p => {
    fmax(p.a.x, p.b.x) >= o.lo.x &&
    fmin(p.a.x, p.b.x) <= o.hi.x &&
    fmax(p.a.y, p.b.y) >= o.lo.y &&
    fmin(p.a.y, p.b.y) <= o.hi.y
  })
}

///|
/// The edges of a face in its parameters, in the order of its loops.
fn edges_in(f : @brep.Face) -> Array[Traced] raise FacesError {
  let out = []
  for l in f.loops {
    guard l is Edges(edges~) else { continue }
    for u in edges {
      out.push(Traced::of(u.pcurve))
    }
  }
  out
}

///|
/// Whether two edges of the face cross away from their ends.
fn edges_cross(f : @brep.Face) -> Bool raise FacesError {
  let edges = edges_in(f)
  let size = (f.domain.0.1 - f.domain.0.0, f.domain.1.1 - f.domain.1.0)
  for i, a in edges {
    for b in edges[:i] {
      let near = b.beside(a)
      for p in a.beside(b) {
        for q in near {
          if p.meets(q) && crossing_at(a.curve, b.curve, p, q, size) is Some(_) {
            return true
          }
        }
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
/// smoothly from another, may cross by rounding. Gives the places on both.
fn crossing_at(
  c : @brep.Curve2,
  d : @brep.Curve2,
  p : Stretch,
  q : Stretch,
  size : (Double, Double),
) -> (Double, Double)? raise FacesError {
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
      return None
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
  if gap < 1.0e-9 && sine > 1.0e-3 && away(s, s0, s1) && away(t, t0, t1) {
    Some((s, t))
  } else {
    None
  }
}
