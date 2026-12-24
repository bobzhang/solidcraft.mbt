// Edges split at points of other faces, and faces sewn along edges that run together:
// `stitch`, `without_t_junctions`, `nearest_parameter`, `on_own_knot` of
// crates/kernel-solidcore/src/surfaces.rs. New in this port: the sewing itself, which the
// original leaves to SMLib.

///|
/// Samples along an edge that find what lies near it.
const SAMPLES : Int32 = 32

///|
/// The parameter of the point of `c` on `[a, b]` nearest `p`, and how far away it is.
fn nearest_on(
  c : @brep.Curve,
  interval : (Double, Double),
  p : @values.Vec3,
) -> (Double, Double) raise SurfacesError {
  let (a, b) = interval
  if c is Line(start~, end~) {
    let d = end - start
    let dd = d.dot(d)
    let t = if dd > 0.0 { (p - start).dot(d) / dd } else { a }
    let t = fmin(fmax(t, a), b)
    return (t, (start + d.scale(t)).dist(p))
  }
  // samples no knot span is without
  let marks = []
  for i in 0..<=SAMPLES {
    marks.push(a + (b - a) * (i.to_double() / SAMPLES.to_double()))
  }
  match c {
    Spline(knots~, ..) | RationalSpline(knots~, ..) => {
      let inside = distinct(knots).filter(k => k > a && k < b)
      let ends = [a, ..inside, b]
      if ends.length() <= 2000 {
        for i in 1..<ends.length() {
          let u = at(ends, i - 1)
          let v = at(ends, i)
          marks.push(u)
          marks.push((u + v) / 2.0)
        }
      }
    }
    _ => ()
  }
  marks.sort()
  // a mark a rounding error from the next would hide the least distance on its other side
  let hair = 1.0e-9 * (b - a)
  let apart = []
  for t in marks {
    if !(apart.last() is Some(before) && t - before <= hair) {
      apart.push(t)
    }
  }
  let marks = apart
  let mut best = (a, @double.infinity)
  let dist = marks.map(t => curve_at(c, t).0.dist(p))
  for i, d in dist {
    // a local least among the samples: refined between its neighbours
    let before = if i > 0 { at(dist, i - 1) } else { @double.infinity }
    let after = if i + 1 < dist.length() {
      at(dist, i + 1)
    } else {
      @double.infinity
    }
    if d > before || d > after {
      continue
    }
    let mut lo = if i > 0 { at(marks, i - 1) } else { a }
    let mut hi = if i + 1 < marks.length() { at(marks, i + 1) } else { b }
    // the derivative of the squared distance, halved: found by bisection of its sign, sped up
    // by the slope
    let slope = (t : Double) => {
      let (q, dq) = curve_at(c, t)
      (q - p).dot(dq)
    }
    let mut t = at(marks, i)
    if slope(lo) >= 0.0 {
      t = lo
    } else if slope(hi) <= 0.0 {
      t = hi
    } else {
      for _ in 0..<200 {
        let s = slope(t)
        if s == 0.0 {
          break
        }
        if s < 0.0 {
          lo = t
        } else {
          hi = t
        }
        let (q, dq) = curve_at(c, t)
        let step = (q - p).dot(dq) / fmax(dq.dot(dq), 1.0e-300)
        let next = t - step
        let next = if next > lo && next < hi { next } else { (lo + hi) / 2.0 }
        if next == t || hi - lo <= 1.0e-15 * (a.abs() + b.abs()) {
          break
        }
        t = next
      }
    }
    let far = curve_at(c, t).0.dist(p)
    if far < best.1 {
      best = (t, far)
    }
  }
  best
}

///|
/// `t` as the curve's own knot where one is as near.
fn on_own_knot(
  c : @brep.Curve,
  interval : (Double, Double),
  t : Double,
  p : @values.Vec3,
  tol : Double,
) -> Double raise SurfacesError {
  let knots = match c {
    Spline(knots~, ..) | RationalSpline(knots~, ..) => knots
    _ => return t
  }
  let (a, b) = interval
  let near = 1.0e-6 * (b - a).abs()
  let mut best = t
  let mut far = @double.infinity
  for k in knots {
    let d = (k - t).abs()
    if k > a && k < b && d <= near && d < far && curve_at(c, k).0.dist(p) <= tol {
      best = k
      far = d
    }
  }
  best
}

///|
/// Splits edge `e` at the parameters `cuts` (each inside it), at the vertices given with them,
/// in every face that uses it. The first piece keeps the edge's number. Gives the pieces along
/// the edge.
fn Net::split_edge(
  self : Net,
  e : Int32,
  cuts : Array[(Double, Int32)],
) -> Array[Int32] raise SurfacesError {
  if cuts.is_empty() {
    return [e]
  }
  let old = at(self.edges, e)
  let (a, b) = old.interval
  let cuts = cuts.copy()
  cuts.sort_by((x, y) => x.0.compare(y.0))
  let marks = [(a, old.ends.0), ..cuts, (b, old.ends.1)]
  let pieces = []
  for i in 1..<marks.length() {
    let (t0, v0) = at(marks, i - 1)
    let (t1, v1) = at(marks, i)
    guard t0 < t1 else { raise NotCovered("cuts that fall together") }
    let piece = { ..old, interval: (t0, t1), ends: (v0, v1), }
    // a spline is written on the piece alone, as its trims are
    let piece = match piece.nurbs {
      Some(c) => { ..piece, nurbs: Some(form_of(c, (t0, t1)).curve()), }
      None => piece
    }
    if i == 1 {
      put(self.edges, e, piece)
      pieces.push(e)
    } else {
      pieces.push(self.edges.length())
      self.edges.push(piece)
    }
  }
  for f in self.faces {
    f.loops = f.loops.map(l => {
      if !l.iter().any(u => u.edge == e) {
        l
      } else {
        let out = []
        for u in l {
          if u.edge != e {
            out.push(u)
            continue
          }
          let trim = form2(u.pcurve)
          let parts = []
          for k in pieces {
            let (t0, t1) = at(self.edges, k).interval
            parts.push({
              edge: k,
              forward: u.forward,
              pcurve: trim.part(t0, t1).flat(),
            })
          }
          if !u.forward {
            parts.rev_in_place()
          }
          for p in parts {
            out.push(p)
          }
        }
        out
      }
    })
  }
  pieces
}

///|
/// Every edge split at the vertices `on` says lie on another body's: `without_t_junctions`.
/// `owner` gives each vertex's and each edge's body; those of one body are left as they are.
fn Net::split_at_junctions(
  self : Net,
  vertex_owner : Array[Int32],
  edge_owner : Array[Int32],
  tol : Double,
) -> Unit raise SurfacesError {
  let count = self.edges.length()
  for e in 0..<count {
    let edge = at(self.edges, e)
    let c = edge.parameters()
    let samples = edge.samples(SAMPLES).map(s => s.1)
    let mut reach = 0.0
    for i in 1..<samples.length() {
      reach = fmax(reach, at(samples, i).dist(at(samples, i - 1)))
    }
    let reach = reach + tol
    let ends = [
      at(self.vertices, edge.ends.0).point,
      at(self.vertices, edge.ends.1).point,
    ]
    let cuts : Array[(Double, Int32)] = []
    for v, owner in vertex_owner {
      let p = at(self.vertices, v).point
      if owner == at(edge_owner, e) ||
        ends.iter().any(q => q.dist(p) <= tol) ||
        samples.iter().all(q => q.dist(p) > reach) {
        continue
      }
      let (t, far) = nearest_on(c, edge.interval, p)
      if far <= tol {
        let t = on_own_knot(c, edge.interval, t, p, tol)
        // two bodies' corners at one point cut once
        if !cuts
          .iter()
          .any(x => {
            x.0 == t || curve_at_or(c, x.0).dist(curve_at_or(c, t)) <= tol
          }) {
          cuts.push((t, v))
        }
      }
    }
    self.split_edge(e, cuts) |> ignore
  }
}

///|
fn curve_at_or(c : @brep.Curve, t : Double) -> @values.Vec3 {
  curve_at(c, t).0 catch {
    _ => v3(0.0, 0.0, 0.0)
  }
}

///|
/// Replaces vertex `gone` by `keep`.
fn Net::merge_vertices(
  self : Net,
  keep : Int32,
  gone : Int32,
) -> Unit raise SurfacesError {
  let a = at(self.vertices, keep)
  let b = at(self.vertices, gone)
  let gap = a.point.dist(b.point)
  if gap > a.tolerance {
    put(self.vertices, keep, { ..a, tolerance: gap + b.tolerance, })
  }
  for i, e in self.edges {
    let swap = v => if v == gone { keep } else { v }
    let ends = (swap(e.ends.0), swap(e.ends.1))
    if ends != e.ends {
      self.edges[i] = { ..e, ends, }
    }
  }
}

///|
/// Sews the faces along the boundary edges that run together within `tol`: the vertices
/// within it made one, then each pair of edges with the same ends and the same course made
/// one, the lower number's. Edges two of whose faces share already are left.
fn Net::sew(self : Net, tol : Double) -> Unit raise SurfacesError {
  let count = self.uses()
  let at_joints = self.edges_at_joints(tol)
  let unsteady = self.unsteady(tol)
  // the vertices of the boundary
  let rim : Array[Int32] = []
  for i, e in self.edges {
    if at(count, i) == 1 {
      for v in [e.ends.0, e.ends.1] {
        if !rim.contains(v) {
          rim.push(v)
        }
      }
    }
  }
  let gone : Map[Int32, Bool] = Map([])
  for i, a in rim {
    if gone.contains(a) {
      continue
    }
    for j in (i + 1)..<rim.length() {
      let b = at(rim, j)
      if gone.contains(b) {
        continue
      }
      if at(self.vertices, a).point.dist(at(self.vertices, b).point) <= tol {
        // the two ends of one short edge stay apart
        if !self.edges.iter().any(e => e.ends == (a, b) || e.ends == (b, a)) {
          self.merge_vertices(a, b)
          gone[b] = true
        }
      }
    }
  }
  let open = []
  for i, n in count {
    if n == 1 {
      open.push(i)
    }
  }
  let taken : Map[Int32, Bool] = Map([])
  // where more than two run together, which two
  let chosen = self.pairs_round_lines(at_joints, unsteady, tol)
  for i, a in open {
    if taken.contains(a) {
      continue
    }
    for j in (i + 1)..<open.length() {
      let b = at(open, j)
      if taken.contains(b) {
        continue
      }
      if chosen is Some(pairs) &&
        !pairs.contains((a, b)) &&
        !pairs.contains((b, a)) {
        continue
      }
      let ea = at(self.edges, a)
      let eb = at(self.edges, b)
      let same = ea.ends == eb.ends
      let turned = ea.ends == (eb.ends.1, eb.ends.0)
      if !same && !turned {
        continue
      }
      let back = if same && turned {
        // a closed edge: the way it runs
        let da = curve_at(ea.parameters(), ea.interval.0).1
        let db = curve_at(eb.parameters(), eb.interval.0).1
        da.dot(db) < 0.0
      } else {
        turned
      }
      match course(ea, eb, back, tol) {
        Apart => ()
        Even => {
          self.replace_edge(b, a, back, ea.interval, None)
          taken[a] = true
          taken[b] = true
          break
        }
        Uneven => {
          self.replace_edge(b, a, back, ea.interval, Some(ea.form()))
          taken[a] = true
          taken[b] = true
          break
        }
      }
    }
  }
}

///|
/// Raises where a boundary edge runs along one of the edges `shared`, which two faces shared
/// before the sewing.
fn Net::none_laid_on(
  self : Net,
  shared : Array[Int32],
  tol : Double,
) -> Unit raise SurfacesError {
  let count = self.uses()
  for i, n in count {
    if n != 1 {
      continue
    }
    let a = at(self.edges, i)
    for j in shared {
      let b = at(self.edges, j)
      let turned = a.ends == (b.ends.1, b.ends.0)
      if (a.ends == b.ends || turned) && !(course(a, b, turned, tol) is Apart) {
        raise NotCovered("a sheet laid on an edge two faces of a body share")
      }
    }
  }
}

///|
/// How two edges with the same ends run: apart, together, or together at different rates.
priv enum Course {
  Apart
  Even
  Uneven
}

///|
fn course(
  a : NEdge,
  b : NEdge,
  back : Bool,
  tol : Double,
) -> Course raise SurfacesError {
  let steps = 23
  let ca = a.parameters()
  let cb = b.parameters()
  let (a0, a1) = a.interval
  let (b0, b1) = b.interval
  let mut even = true
  for i in 1..<steps {
    let s = i.to_double() / steps.to_double()
    let p = curve_at(ca, a0 + (a1 - a0) * s).0
    let r = if back { 1.0 - s } else { s }
    let q = curve_at(cb, b0 + (b1 - b0) * r).0
    if p.dist(q) > tol {
      // either way: a piece hardly longer than `tol` is all near the ends of any other
      if nearest_on(cb, b.interval, p).1 > tol ||
        nearest_on(ca, a.interval, q).1 > tol {
        return Apart
      }
      even = false
    }
  }
  if even {
    Even
  } else {
    Uneven
  }
}

///|
/// How near a trim drawn anew is to the old one at the points it should pass (mm).
const RERATE_NEAR : Double = 1.0e-6

///|
/// The most spans a trim is drawn anew in.
const RERATE_SPANS : Int32 = 4096

///|
/// The trim `trim` on `surface` of the edge `old`, for the edge `new`, which runs the same
/// course at another rate (backwards when `back`): a cubic spline through the points of the
/// old trim beside those of the new edge. With it, how far it is from the new edge. Two closed
/// edges may start a little apart: the old one is slid along itself to start where the new one
/// does.
fn rerated(
  trim : @brep.Curve2,
  surface : @brep.Surface,
  old : NEdge,
  new : NEdge,
  back : Bool,
) -> (@brep.Curve2, Double) raise SurfacesError {
  let (a, b) = new.interval
  let (c, d) = old.interval
  let period = d - c
  let (cn, co) = (new.parameters(), old.parameters())
  let closed = old.ends.0 == old.ends.1
  // how far on from `want` the parameter of the old edge nearest the new one's point is
  let slide = (t : Double, want : Double) => {
    let s = nearest_on(co, (c, d), curve_at(cn, t).0).0
    let mut off = s - want
    if closed {
      if off > 0.5 * period {
        off -= period
      } else if off < -0.5 * period {
        off += period
      }
    }
    off
  }
  let (first, last) = if back { (d, c) } else { (c, d) }
  let (off_a, off_b) = (slide(a, first), slide(b, last))
  let old_at = (t : Double) => {
    if t <= a {
      return first
    }
    if t >= b {
      return last
    }
    let x = (t - a) / (b - a)
    let even = first + (last - first) * x
    let s = nearest_on(co, (c, d), curve_at(cn, t).0).0
    let mut s = s - (off_a + (off_b - off_a) * x)
    if closed && x < 0.25 && (s - first).abs() > 0.5 * period {
      s = if s > first { s - period } else { s + period }
    } else if closed && x > 0.75 && (s - last).abs() > 0.5 * period {
      s = if s > last { s - period } else { s + period }
    }
    if !((s - even).abs() <= 0.5 * period) {
      raise NotCovered("sewing edges that run at very different rates")
    }
    fmin(fmax(s, c), d)
  }
  let place = (t : Double) => pcurve_at(trim, old_at(t)).0
  let inner = match cn {
    Spline(knots~, ..) | RationalSpline(knots~, ..) =>
      distinct(knots).filter(k => k > a && k < b)
    _ => []
  }
  // spans still to be drawn, the first last
  let ends = [a, ..inner, b]
  let left = []
  for i in 1..<ends.length() {
    left.push((at(ends, i - 1), at(ends, i)))
  }
  left.rev_in_place()
  let knots = [a, a, a, a]
  let points = [place(a)]
  let mut spans = 0
  let mut far = 0.0
  while left.pop() is Some((t0, t1)) {
    let p = Array::makei(4, k => {
      place(if k == 3 { t1 } else { t0 + (t1 - t0) * k.to_double() / 3.0 })
    })
    // the Bezier controls of the cubic through the four
    let q1 = (p[0].scale(-5.0) +
    p[1].scale(18.0) -
    p[2].scale(9.0) +
    p[3].scale(2.0)).scale(1.0 / 6.0)
    let q2 = (p[0].scale(2.0) -
    p[1].scale(9.0) +
    p[2].scale(18.0) -
    p[3].scale(5.0)).scale(1.0 / 6.0)
    let mut good = true
    for x in [1.0 / 6.0, 0.5, 5.0 / 6.0] {
      let y = 1.0 - x
      let q = p[0].scale(y * y * y) +
        q1.scale(3.0 * y * y * x) +
        q2.scale(3.0 * y * x * x) +
        p[3].scale(x * x * x)
      let t = t0 + (t1 - t0) * x
      let want = place(t)
      let on = surface_at(surface, q.x, q.y).0
      if on.dist(surface_at(surface, want.x, want.y).0) > RERATE_NEAR {
        good = false
        break
      }
      far = fmax(far, on.dist(curve_at(cn, t).0))
    }
    let mid = 0.5 * (t0 + t1)
    if !good && mid > t0 && mid < t1 {
      spans += 1
      if spans > RERATE_SPANS {
        raise NotCovered("sewing edges that run at very different rates")
      }
      left.push((mid, t1))
      left.push((t0, mid))
      continue
    }
    points.append([q1, q2, p[3]])
    knots.append([t1, t1, t1])
  }
  knots.push(b)
  (Spline(knots~, points~), far)
}

///|
/// Every use of edge `gone` put on edge `keep`, which runs the same course (backwards when
/// `back`) on `interval`: its trim carried across, or drawn anew from `form` where the two run
/// at different rates.
fn Net::replace_edge(
  self : Net,
  gone : Int32,
  keep : Int32,
  back : Bool,
  interval : (Double, Double),
  form : Form?,
) -> Unit raise SurfacesError {
  let old = at(self.edges, gone)
  for f in self.faces {
    f.loops = f.loops.map(l => {
      l.map(u => {
        if u.edge != gone {
          u
        } else {
          let pcurve = match form {
            None => retimed(u.pcurve, old.interval, interval, back)
            Some(form) =>
              match f.surface {
                Plane(origin~, u_axis~, v_axis~) =>
                  form.on_plane(origin, u_axis, v_axis)
                _ => {
                  let (trim, off) = rerated(
                    u.pcurve,
                    f.parameters(),
                    old,
                    at(self.edges, keep),
                    back,
                  )
                  let edge = at(self.edges, keep)
                  put(self.edges, keep, {
                    ..edge,
                    tolerance: fmax(edge.tolerance, off),
                  })
                  trim
                }
              }
          }
          { edge: keep, forward: u.forward != back, pcurve, }
        }
      })
    })
  }
}

///|
/// Turns faces so that those sharing an edge face one way, each shell as most of its faces do
/// and, of as many each way, as its first (`orient_body` of
/// solidcore-kernel/src/topology/brep/p3.rs, for sheets with a free edge).
fn Net::face_one_way(self : Net) -> Unit raise SurfacesError {
  let sides : Array[Array[(Int32, Bool)]] = self.edges.map(_ => [])
  for i, f in self.faces {
    for l in f.loops {
      for u in l {
        at(sides, u.edge).push((i, u.forward))
      }
    }
  }
  if sides.any(s => s.length() > 2) {
    raise NotCovered("an edge more than two faces share")
  }
  // whether each face stands against the first of its shell
  let against : Array[Bool?] = self.faces.map(_ => None)
  for start in 0..<self.faces.length() {
    if at(against, start) is Some(_) {
      continue
    }
    put(against, start, Some(false))
    let shell = [start]
    let mut next = 0
    while next < shell.length() {
      let i = shell[next]
      next += 1
      let mine = at(against, i) == Some(true)
      for l in at(self.faces, i).loops {
        for u in l {
          guard at(sides, u.edge) is [(a, x), (b, y)] else { continue }
          let agree = (x == at(self.faces, a).forward) !=
            (y == at(self.faces, b).forward)
          let j = if a == i { b } else { a }
          let theirs = mine == agree
          match at(against, j) {
            None => {
              put(against, j, Some(theirs))
              shell.push(j)
            }
            Some(known) =>
              if known != theirs {
                raise NotCovered("a sheet with one side only")
              }
          }
        }
      }
    }
    let turned = shell.filter(i => against[i] == Some(true))
    let fewer = turned.length() * 2 <= shell.length()
    for i in shell {
      if (against[i] == Some(true)) == fewer {
        let f = at(self.faces, i)
        f.forward = !f.forward
      }
    }
  }
}
