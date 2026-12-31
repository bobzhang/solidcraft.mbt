// New in this port, not ported: a round wall whose seam is in a blend's way, with that seam
// taken out or moved round to where it isn't. The original (solidcore-blend/src/blend/
// seam_pieces.rs and tangent_seam.rs) reads the pieces a seam cuts a wall and its edges into as
// one; here the wall is put on parameters whose seam is elsewhere, the body as it was.

///|
fn shifted(curve : @brep.Curve2, by : @values.Vec2) -> @brep.Curve2 {
  match curve {
    Spline(knots~, points~) =>
      Spline(knots~, points=points.map(p => v2(p.x + by.x, p.y + by.y)))
    RationalSpline(knots~, homogeneous~) =>
      RationalSpline(
        knots~,
        homogeneous=homogeneous.map(h => {
          v3(h.x + by.x * h.z, h.y + by.y * h.z, h.z)
        }),
      )
  }
}

///|
/// Two splines of one degree, the second carrying on where the first ends.
fn end_to_end(
  a : (Array[Double], Array[@geom.HPoint]),
  b : (Array[Double], Array[@geom.HPoint]),
) -> (Array[Double], Array[@geom.HPoint])? {
  let degree = a.0.length() - a.1.length() - 1
  guard degree >= 1 &&
    b.0.length() - b.1.length() - 1 == degree &&
    a.0.last() is Some(last) &&
    b.0.get(0) is Some(next) &&
    (last - next).abs() <= 1.0e-12 * (1.0 + last.abs()) else {
    return None
  }
  let knots = a.0[:a.0.length() - 1].to_owned()
  for i in (degree + 1)..<b.0.length() {
    knots.push(b.0[i])
  }
  let points = a.1.copy()
  for i in 1..<b.1.length() {
    points.push(b.1[i])
  }
  Some((knots, points))
}

///|
/// A pcurve with its parameter moved on by `by`.
fn later(curve : @brep.Curve2, by : Double) -> @brep.Curve2 {
  match curve {
    Spline(knots~, points~) => Spline(knots=knots.map(k => k + by), points~)
    RationalSpline(knots~, homogeneous~) =>
      RationalSpline(knots=knots.map(k => k + by), homogeneous~)
  }
}

///|
fn joined_pcurves(
  a : @brep.Curve2,
  b : @brep.Curve2,
) -> @brep.Curve2 raise DressError {
  let read = (c : @brep.Curve2) => {
    match c {
      Spline(knots~, points~) =>
        (knots, points.map(p => weighted(v3(p.x, p.y, 0.0), 1.0)))
      RationalSpline(knots~, homogeneous~) =>
        (
          knots,
          homogeneous.map(h => {
            let p : @geom.HPoint = { x: h.x, y: h.y, z: 0.0, w: h.z, }
            p
          }),
        )
    }
  }
  guard end_to_end(read(a), read(b)) is Some((knots, net)) else {
    raise NotCovered("the two pieces of an edge at a seam")
  }
  if a is Spline(..) && b is Spline(..) {
    Spline(knots~, points=net.map(h => v2(h.x, h.y)))
  } else {
    RationalSpline(knots~, homogeneous=net.map(h => v3(h.x, h.y, h.w)))
  }
}

///|
/// An edge cut in two at `t`: the edge up to there, and the new edge after it.
fn Draft::split(
  self : Draft,
  edge : Int32,
  t : Double,
) -> Int32 raise DressError {
  let e = at(self.edges, edge)
  let (t0, t1) = e.interval
  let margin = 1.0e-6 * (t1 - t0)
  guard t > t0 + margin && t < t1 - margin else {
    raise NotCovered("a seam that would leave a sliver of an edge")
  }
  let curve = e.nurbs.unwrap_or(e.curve)
  let v = self.vertex(curve_at(curve, t).0, e.tolerance)
  let part = (a : Double, b : Double, ends : (Int32, Int32)) => {
    let nurbs = match e.nurbs {
      Some(n) => Some(clipped(n, a, b))
      None => None
    }
    let curve = match e.curve {
      Spline(..) | RationalSpline(..) as c if e.nurbs is None =>
        clipped(c, a, b)
      c => c
    }
    ({ ..e, curve, nurbs, interval: (a, b), ends, } : DEdge)
  }
  let first = part(t0, t, (e.ends.0, v))
  let last = part(t, t1, (v, e.ends.1))
  self.edges[edge] = first
  let next = self.edge(last)
  for i, f in self.faces.copy() {
    guard f.loops.iter().any(l => l.iter().any(q => q.edge == edge)) else {
      continue
    }
    let loops = f.loops.map(l => {
      let out : Array[DUse] = []
      for q in l {
        if q.edge == edge {
          let a : DUse = { ..q, pcurve: recut(q.pcurve, (t0, t)), }
          let b : DUse = { ..q, edge: next, pcurve: recut(q.pcurve, (t, t1)), }
          if q.forward {
            out.push(a)
            out.push(b)
          } else {
            out.push(b)
            out.push(a)
          }
        } else {
          out.push(q)
        }
      }
      out
    })
    self.faces[i] = { ..f, loops, }
  }
  next
}

///|
/// The walls of one cylinder beside each other across its seams, laid out flat.
priv struct Unwrapped {
  /// The faces, the first of which stands for all.
  faces : Array[Int32]
  seams : Array[Int32]
  /// Their loops without the seams, each with how far along it ends from its start: a turn or
  /// nothing.
  loops : Array[(Array[DUse], Double)]
  /// The cylinder over a turn of its parameter, `turn` long.
  turn : Double
  net : Array[@geom.HPoint]
  /// How high along its axis the second parameter's 0 and 1 are.
  low : Double
  high : Double
}

///|
/// Where a use starts and ends in its face's parameters.
fn Draft::use_ends(
  self : Draft,
  q : DUse,
) -> (@values.Vec2, @values.Vec2) raise DressError {
  let (t0, t1) = at(self.edges, q.edge).interval
  let (a, _) = pcurve_at(q.pcurve, t0)
  let (b, _) = pcurve_at(q.pcurve, t1)
  if q.forward {
    (a, b)
  } else {
    (b, a)
  }
}

///|
/// The parameter of the same place between 0 and `turn`.
fn within_turn(u : Double, turn : Double) -> Double {
  fmin(fmax(u - (u / turn).floor() * turn, 0.0), turn)
}

///|
/// The cylinder's walls beside `first` across seams; `None` where it has none.
fn Draft::unwrapped(self : Draft, first : Int32) -> Unwrapped? raise DressError {
  let base = at(self.faces, first)
  guard base.surface is Cylinder(frame~, radius~) &&
    base.nurbs is Some(RationalSpline(..) as form) else {
    return None
  }
  let axis = frame.x_axis.cross(frame.y_axis)
  let odd = () => NotCovered("a cylinder on parameters of its own")
  // the length of a turn: that of a circle's four quarters which gives the same places
  let ((u0, u1), (v0, v1)) = base.domain
  let mut turn = 0.0
  for length in [2.0 * PI * radius, 1.0, 2.0 * PI, 4.0] {
    let net = circle_net(frame.origin, frame.x_axis, frame.y_axis, radius)
    let curve : @brep.Curve = RationalSpline(
      knots=quarter_knots(length),
      homogeneous=net,
    )
    let mut fits = u1 - u0 <= length * (1.0 + 1.0e-9)
    for k in 0..<=8 {
      let u = u0 + (u1 - u0) * k.to_double() / 8.0
      let (p, _, _) = surface_at(form, u, v0)
      let r = p - frame.origin
      let flat = p - axis.scale(r.dot(axis))
      fits = fits &&
        (curve_at(curve, within_turn(u, length)).0 - flat).len() <
        1.0e-9 * (1.0 + radius)
    }
    if fits {
      turn = length
      break
    }
  }
  guard turn > 0.0 else { raise odd() }
  let height = (v : Double) => {
    (surface_at(form, u0, v).0 - frame.origin).dot(axis)
  }
  let rise = (height(v1) - height(v0)) / (v1 - v0)
  let low = height(v0) - rise * v0
  let same_wall = (f : DFace) => {
    guard f.surface == base.surface &&
      f.forward == base.forward &&
      f.nurbs is Some(RationalSpline(..) as other) else {
      return false
    }
    // the same place at the same parameters
    let ((u0, u1), (v0, v1)) = f.domain
    [0.0, 0.3, 0.8]
    .iter()
    .all(k => {
      let u = u0 + (u1 - u0) * k
      let v = v0 + (v1 - v0) * k
      let p = surface_at(other, u, v).0 catch { _ => return false }
      let c : @brep.Curve = RationalSpline(
        knots=quarter_knots(turn),
        homogeneous=circle_net(frame.origin, frame.x_axis, frame.y_axis, radius),
      )
      let q = curve_at(c, within_turn(u, turn)).0 catch { _ => return false }
      (q + axis.scale(low + rise * v) - p).len() < 1.0e-9 * (1.0 + radius)
    })
  }
  guard same_wall(base) else { raise odd() }
  let uses : Map[Int32, Array[(Int32, DUse)]] = Map([])
  for i, f in self.faces {
    for l in f.loops {
      for q in l {
        match uses.get(q.edge) {
          Some(list) => list.push((i, q))
          None => uses[q.edge] = [(i, q)]
        }
      }
    }
  }
  let seams : Array[Int32] = []
  let offsets : Map[Int32, Double] = Map([(first, 0.0)])
  let faces = [first]
  let mut i = 0
  while faces.get(i) is Some(f) {
    i += 1
    for l in at(self.faces, f).loops {
      for q in l {
        guard at(self.edges, q.edge).curve is Line(..) &&
          !seams.contains(q.edge) &&
          uses.get(q.edge) is Some([x, y]) else {
          continue
        }
        let other = if x.0 == f && x.1.forward == q.forward { y } else { x }
        guard same_wall(at(self.faces, other.0)) else { continue }
        let (a, a1) = self.use_ends(q)
        let (b, b1) = self.use_ends(other.1)
        guard (a.x - a1.x).abs() < 1.0e-7 * turn &&
          (b.x - b1.x).abs() < 1.0e-7 * turn else {
          continue
        }
        seams.push(q.edge)
        let step = offsets.get(f).unwrap_or(0.0) +
          ((a.x - b.x) / turn).round() * turn
        match offsets.get(other.0) {
          Some(_) => ()
          None => {
            offsets[other.0] = step
            faces.push(other.0)
          }
        }
      }
    }
  }
  guard !seams.is_empty() else { return None }
  let left : Array[DUse] = []
  for f, offset in offsets {
    for l in at(self.faces, f).loops {
      for q in l {
        if !seams.contains(q.edge) {
          left.push({ ..q, pcurve: shifted(q.pcurve, v2(offset, 0.0)), })
        }
      }
    }
  }
  // chained again by their vertices, each on from where the last ends
  let near = (a : Double) => {
    (a - (a / turn).round() * turn).abs() < 1.0e-6 * turn
  }
  let loops : Array[(Array[DUse], Double)] = []
  while !left.is_empty() {
    let q = left.remove(0)
    let l = [q]
    let from = q.start(self)
    let (begin, end) = self.use_ends(q)
    let mut end = end
    let mut v = q.end(self)
    while v != from || !near(end.x - begin.x) {
      let next = place_of(left, o => {
        let s = o.start(self) catch { _ => return false }
        guard s == v else { return false }
        let (a, _) = self.use_ends(o) catch { _ => return false }
        near(a.x - end.x)
      })
      guard next is Some(k) else {
        raise NotCovered("a wall whose seams leave no loop")
      }
      let o = left.remove(k)
      let (a, b) = self.use_ends(o)
      let by = ((end.x - a.x) / turn).round() * turn
      l.push({ ..o, pcurve: shifted(o.pcurve, v2(by, 0.0)), })
      end = v2(b.x + by, b.y)
      v = o.end(self)
    }
    loops.push((l, ((end.x - begin.x) / turn).round() * turn))
  }
  Some({
    faces,
    seams,
    loops,
    turn,
    net: circle_net(frame.origin, frame.x_axis, frame.y_axis, radius),
    low,
    high: low + rise,
  })
}

///|
/// The body with the seams of the wall `first` out of the way of the edges `run`, and the edges
/// that became part of another; `None` where it has none. `place`: where round it the new seam is
/// to be.
fn Draft::unseamed(
  self : Draft,
  first : Int32,
  run : Array[Int32],
  place? : Double,
) -> (Draft, Map[Int32, Int32])? raise DressError {
  guard self.unwrapped(first) is Some(flat) else { return None }
  let turn = flat.turn
  let round = flat.loops.iter().filter(l => l.1 != 0.0).count()
  if round == 0 {
    guard flat.loops is [only] else {
      raise NotCovered("a wall with a seam and a hole")
    }
    return Some(self.rewalled(flat, only.0))
  }
  guard round == 2 && flat.loops is [one, two] && one.1 == -two.1 else {
    raise NotCovered("a wall with a seam and a hole")
  }
  if place is Some(place) {
    return self.seamed_at(first, flat, one, two, [place])
  }
  // the new seam: opposite the run's middle, or near there, where no edge is cut to a sliver
  let mut from = @double.infinity
  let mut to = @double.neg_infinity
  let runs : Array[(Double, Double)] = []
  for l in flat.loops {
    for q in l.0 {
      if run.contains(q.edge) {
        let (a, b) = self.use_ends(q)
        runs.push((fmin(a.x, b.x), fmax(a.x, b.x)))
        from = fmin(from, fmin(a.x, b.x))
        to = fmax(to, fmax(a.x, b.x))
      }
    }
  }
  if to - from >= 0.9 * turn {
    // a run over the place where the loop starts: from the end of the widest gap in it
    guard widest_gap(runs, turn) is Some(gap) else { return None }
    from = gap.1
    to = gap.0 + turn
  }
  // (beside a run longer than this there is no room for a seam)
  guard to - from < 0.97 * turn else { return None }
  let middle = 0.5 * (from + to)
  // how far off that place may be: all in what the run leaves
  let off = if to - from < 0.9 * turn { turn } else { turn - (to - from) }
  self.seamed_at(
    first,
    flat,
    one,
    two,
    [0.0, -0.02, 0.02, -0.05, 0.05].map(part => middle + 0.5 * turn + part * off),
  )
}

///|
/// The body with the seam of the wall `first`, laid out in `flat` with the two loops round it, at
/// the first of `places` where it cuts no edge to a sliver.
fn Draft::seamed_at(
  self : Draft,
  first : Int32,
  flat : Unwrapped,
  one : (Array[DUse], Double),
  two : (Array[DUse], Double),
  places : Array[Double],
) -> (Draft, Map[Int32, Int32])? raise DressError {
  let turn = flat.turn
  for place in places {
    let out = {
      ..self,
      vertices: self.vertices.copy(),
      edges: self.edges.copy(),
      faces: self.faces.copy(),
    }
    let cut = try {
      for l in [one, two] {
        out.cut_loop_at(l.0, place, turn)
      }
      true
    } catch {
      NotCovered(_) => false
      e => raise e
    }
    guard cut else { continue }
    guard out.unwrapped(first) is Some(flat) && flat.loops is [one, two] else {
      raise Broken("a wall that came apart at its seam")
    }
    let (up, down) = if one.1 > 0.0 { (one.0, two.0) } else { (two.0, one.0) }
    // each from the new seam on; where an edge lies along the place of the seam, from the end of
    // it that is nearer to the other loop, so that the seam is not on that edge
    let starts = (l : Array[DUse]) => {
      let found : Array[(Int32, Double)] = []
      for k in 0..<l.length() {
        let (a, _) = out.use_ends(at(l, k))
        let off = (a.x - place) / turn
        if (off - off.round()).abs() < 1.0e-9 {
          found.push((k, a.y))
        }
      }
      found
    }
    let mut nearest : (Int32, Int32, Double)? = None
    for p in starts(up) {
      for q in starts(down) {
        let gap = (p.1 - q.1).abs()
        if nearest is None || (nearest is Some((_, _, d)) && gap < d) {
          nearest = Some((p.0, q.0, gap))
        }
      }
    }
    guard nearest is Some((first_up, first_down, _)) else {
      raise Broken("a loop its new seam doesn't meet")
    }
    let from_seam = (l : Array[DUse], k : Int32, start : Double) => {
      let made : Array[DUse] = []
      let mut end = start
      for q in rotated(l, k) {
        let (a, b) = out.use_ends(q)
        let by = ((end - a.x) / turn).round() * turn
        made.push({ ..q, pcurve: shifted(q.pcurve, v2(by, 0.0)), })
        end = b.x + by
      }
      made
    }
    let up = from_seam(up, first_up, place)
    let down = from_seam(down, first_down, place + turn)
    let v0 = at(up, 0).start(out)
    let v1 = at(down, 0).start(out)
    let (a, _) = out.use_ends(at(up, 0))
    let (b, _) = out.use_ends(at(down, 0))
    let tolerance = at(self.edges, at(flat.seams, 0)).tolerance
    let seam = out.edge({
      curve: Line(
        start=at(out.vertices, v0).point,
        end=at(out.vertices, v1).point,
      ),
      nurbs: None,
      interval: (0.0, 1.0),
      ends: (v0, v1),
      tolerance,
    })
    let side = (x : Double) => straight2((0.0, 1.0), v2(x, a.y), v2(x, b.y))
    let loop_ = [
      ..up,
      { edge: seam, forward: true, pcurve: side(place + turn), },
      ..down,
      { edge: seam, forward: false, pcurve: side(place), },
    ]
    return Some(out.rewalled(flat, loop_))
  }
  None
}

///|
/// The edge of a loop round the wall that passes `place` cut in two there, unless a vertex is
/// there already.
fn Draft::cut_loop_at(
  self : Draft,
  loop_ : Array[DUse],
  place : Double,
  turn : Double,
) -> Unit raise DressError {
  for q in loop_ {
    let (a, b) = self.use_ends(q)
    let lo = fmin(a.x, b.x)
    let hi = fmax(a.x, b.x)
    // the place's image on this edge's stretch
    let at_ = place + ((lo - place) / turn).ceil() * turn
    if (at_ - lo).abs() < 1.0e-9 * turn ||
      (at_ - turn - lo).abs() < 1.0e-9 * turn {
      return
    }
    guard at_ < hi - 1.0e-9 * turn else { continue }
    let (t0, t1) = at(self.edges, q.edge).interval
    let up = pcurve_at(q.pcurve, t1).0.x > pcurve_at(q.pcurve, t0).0.x
    let mut x = t0
    let mut y = t1
    for _ in 0..<80 {
      let m = 0.5 * (x + y)
      if (pcurve_at(q.pcurve, m).0.x < at_) == up {
        x = m
      } else {
        y = m
      }
    }
    ignore(self.split(q.edge, 0.5 * (x + y)))
    return
  }
  raise NotCovered("a loop its new seam doesn't meet")
}

///|
/// The body with one face, `loop_` round it, for all of the unwrapped ones.
fn Draft::rewalled(
  self : Draft,
  flat : Unwrapped,
  loop_ : Array[DUse],
) -> (Draft, Map[Int32, Int32]) raise DressError {
  let turn = flat.turn
  let first = at(flat.faces, 0)
  let base = at(self.faces, first)
  let ((a, b), (c, d)) = around([loop_])
  let shift = -(a / turn).floor() * turn
  let (a, b) = (a + shift, b + shift)
  guard b <= 2.0 * turn && b - a <= turn * (1.0 + 1.0e-9) && d > c else {
    raise NotCovered("a wall more than once round")
  }
  // two turns of the circle, and of them this stretch
  let knots = quarter_knots(turn)
  ignore(knots.pop())
  for k in quarter_knots(turn)[3:] {
    knots.push(k + turn)
  }
  let net = flat.net.copy()
  for h in flat.net[1:] {
    net.push(h)
  }
  let (knots, net) = clipped_net(knots, net, a, b)
  guard base.surface is Cylinder(frame~, ..) else {
    raise Broken("a wall that isn't round")
  }
  let axis = frame.x_axis.cross(frame.y_axis)
  let rows = net.map(h => {
    [c, d].map(v => {
      let up = axis.scale((flat.low + (flat.high - flat.low) * v) * h.w)
      let p : @geom.HPoint = {
        x: h.x + up.x,
        y: h.y + up.y,
        z: h.z + up.z,
        w: h.w,
      }
      p
    })
  })
  let faces : Array[DFace] = []
  for i, f in self.faces {
    if i == first {
      faces.push({
        ..base,
        nurbs: Some(
          RationalSpline(u_knots=knots, v_knots=[c, c, d, d], homogeneous=rows),
        ),
        domain: ((a, b), (c, d)),
        loops: [
          loop_.map(q => { ..q, pcurve: shifted(q.pcurve, v2(shift, 0.0)), }),
        ],
      })
    } else if !flat.faces.contains(i) {
      faces.push(f)
    }
  }
  let out = { ..self, faces, }
  out.joined_edges(place_of(faces, f => f.from == base.from))
}

///|
/// The body with each two edges that carry on into each other at a vertex of nothing else, on
/// the face `wall`, made one; and what became of the edges that are gone.
fn Draft::joined_edges(
  self : Draft,
  wall : Int32?,
) -> (Draft, Map[Int32, Int32]) raise DressError {
  let gone : Map[Int32, Int32] = Map([])
  guard wall is Some(wall) else { return (self, gone) }
  let out = {
    ..self,
    vertices: self.vertices.copy(),
    edges: self.edges.copy(),
    faces: self.faces.copy(),
  }
  for _ in 0..<out.edges.length() {
    let mut again = false
    let used = out.edges.map(_ => false)
    for f in out.faces {
      for l in f.loops {
        for q in l {
          used[q.edge] = true
        }
      }
    }
    let loop_ = at(at(out.faces, wall).loops, 0)
    for k, q in loop_ {
      let o = at(loop_, (k + 1) % loop_.length())
      let v = q.end(out)
      let count = {
        let mut n = 0
        for i, e in out.edges {
          if at(used, i) && (e.ends.0 == v || e.ends.1 == v) {
            n += 1
          }
        }
        n
      }
      guard count == 2 && q.edge != o.edge && q.forward == o.forward else {
        continue
      }
      // in the edges' own order
      let (one, two) = if q.forward { (q, o) } else { (o, q) }
      let done = out.join_two(one.edge, two.edge) catch {
        NotCovered(_) => false
        e => raise e
      }
      if done {
        for k, v in gone {
          if v == two.edge {
            gone[k] = one.edge
          }
        }
        gone[two.edge] = one.edge
        again = true
        break
      }
    }
    if !again {
      break
    }
  }
  (out, gone)
}

///|
/// Edge `b` made part of edge `a`, which ends where it starts, if they are of one curve.
fn Draft::join_two(self : Draft, a : Int32, b : Int32) -> Bool raise DressError {
  let e = at(self.edges, a)
  let f = at(self.edges, b)
  guard e.ends.1 == f.ends.0 && e.ends.0 != f.ends.1 && e.curve == f.curve else {
    return false
  }
  // the second's parameter carries on from the first's, a turn later on a circle
  let by = e.interval.1 - f.interval.0
  let near = 1.0e-9 * (1.0 + e.interval.1.abs())
  let (f, by) = if by.abs() < near {
    (f, 0.0)
  } else if e.curve is Circle(..) && f.nurbs is Some(n) {
    let interval = (f.interval.0 + by, f.interval.1 + by)
    guard clipped(n, f.interval.0, f.interval.1)
      is RationalSpline(knots~, homogeneous~) else {
      return false
    }
    let nurbs : @brep.Curve = RationalSpline(
      knots=knots.map(k => k + by),
      homogeneous~,
    )
    ({ ..f, interval, nurbs: Some(nurbs), }, by)
  } else {
    return false
  }
  let interval = (e.interval.0, f.interval.1)
  let nurbs = match (e.nurbs, f.nurbs) {
    (None, None) => None
    (Some(m), Some(n)) => {
      let whole = (c : @brep.Curve) => {
        for t in [interval.0, interval.1] {
          guard c is RationalSpline(knots~, ..) &&
            t >= at(knots, 0) &&
            t <= at(knots, knots.length() - 1) else {
            return false
          }
        }
        true
      }
      if whole(m) {
        Some(m)
      } else if whole(n) {
        Some(n)
      } else {
        let read = (c : @brep.Curve, r : (Double, Double)) => {
          guard clipped(c, r.0, r.1) is RationalSpline(knots~, homogeneous~) else {
            raise NotCovered("the two pieces of an edge at a seam")
          }
          (knots, homogeneous)
        }
        let x = read(m, e.interval)
        let y = read(n, f.interval)
        guard end_to_end(x, y) is Some((knots, homogeneous)) else {
          raise NotCovered("the two pieces of an edge at a seam")
        }
        Some(@brep.Curve::RationalSpline(knots~, homogeneous~))
      }
    }
    _ => return false
  }
  // each face that has one has the other next to it
  let faces : Array[(Int32, Array[Array[DUse]])] = []
  for i, g in self.faces {
    guard g.loops.iter().any(l => l.iter().any(q => q.edge == a || q.edge == b)) else {
      continue
    }
    let loops : Array[Array[DUse]] = []
    for l in g.loops {
      let l2 : Array[DUse] = []
      for q in l {
        if q.edge == b {
          continue
        }
        guard q.edge == a else {
          l2.push(q)
          continue
        }
        guard l.iter().find_first(o => o.edge == b) is Some(o) &&
          o.forward == q.forward else {
          return false
        }
        l2.push({
          ..q,
          pcurve: joined_pcurves(
            recut(q.pcurve, e.interval),
            later(recut(o.pcurve, (f.interval.0 - by, f.interval.1 - by)), by),
          ),
        })
      }
      loops.push(l2)
    }
    faces.push((i, loops))
  }
  self.edges[a] = { ..e, nurbs, interval, ends: (e.ends.0, f.ends.1), }
  for g in faces {
    self.faces[g.0] = { ..at(self.faces, g.0), loops: g.1, }
  }
  true
}
