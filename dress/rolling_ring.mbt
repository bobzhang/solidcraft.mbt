// New in this port, not ported: a round along a whole ring of edges between the same two faces, as
// where two pipes meet. As in SolidCraft's app the round has one face for each of the ring's edges
// (one with a seam of its own where there is one edge), parted where it crosses the seam that
// parted the edges, and a wall that goes round keeps its own seam, cut where the round crosses it.

///|
/// The two faces of a closed chain that has the same two all along.
fn chain_faces(
  draft : Draft,
  chain : Array[(Int32, Bool, Int32)],
) -> (Int32, Int32)? raise DressError {
  let mut both : (Int32, Int32)? = None
  for c in chain {
    let (along, against) = draft.edge_faces(c.0)
    let faces = if c.1 { (along, against) } else { (against, along) }
    if both is Some(b) && b != faces {
      return None
    }
    both = Some(faces)
  }
  both
}

///|
/// Where a contact crosses its wall's seam; none where the wall has none.
fn Rolling::seam_cuts(
  self : Rolling,
  first : Bool,
) -> Array[Double] raise DressError {
  let wall = if first { self.a } else { self.b }
  let out : Array[Double] = []
  if !wall.round_u && !wall.round_v {
    return out
  }
  let values = (swapped : Bool) => {
    let r = if swapped { wall.v } else { wall.u }
    let turn = r.1 - r.0
    self
    .knots(first, swapped)
    .filter(x => {
      let n = (x - r.0) / turn
      (n - n.round()).abs() < 1.0e-9
    })
  }
  if wall.round_u && wall.round_v {
    for x in values(true) {
      guard self.passes(first, true, x).is_empty() else {
        raise NotCovered("a round over both seams of a wall")
      }
    }
  }
  for x in values(!wall.round_u) {
    out.append(self.passes(first, !wall.round_u, x))
  }
  out.sort()
  out
}

///|
/// The ring neither touches a wall's seam nor comes within a hair of it without being cut there.
fn Rolling::check_touch(
  self : Rolling,
  corners : Array[Int32],
  draft : Draft,
) -> Unit raise DressError {
  for first in [true, false] {
    let wall = if first { self.a } else { self.b }
    guard wall.round_u || wall.round_v else { continue }
    let own = if first { self.faces.0 } else { self.faces.1 }
    if corners
      .iter()
      .any(v => {
        draft.edges_at(v).iter().any(e => draft.faces_of(e) == [own, own])
      }) {
      continue
    }
    let (r, swapped) = if wall.round_u {
      (wall.u, false)
    } else {
      (wall.v, true)
    }
    let turn = r.1 - r.0
    // how far the ring's place is from the seam
    let off = (s : Double) => {
      let k = self.station(s)
      let uv = if first { k.from.0 } else { k.from.1 }
      let x = ((if swapped { uv.y } else { uv.x }) - r.0) / turn
      let (_, su, sv) = wall.at(uv)
      (x - x.round()).abs() * turn * (if swapped { sv } else { su }).len()
    }
    let steps = 32 * self.pieces.length()
    let step = 1.0 / steps.to_double()
    for i in 0..<steps {
      let s = i.to_double() * step
      let here = off(s)
      if here <= off(s - step) && here <= off(s + step) {
        let mut a = s - step
        let mut b = s + step
        for _ in 0..<40 {
          let c = a + (b - a) / 3.0
          let d = b - (b - a) / 3.0
          if off(c) <= off(d) {
            b = d
          } else {
            a = c
          }
        }
        guard off(0.5 * (a + b)) > 1.0e-5 else {
          raise NotCovered("a round whose edge touches its wall's seam")
        }
      }
    }
  }
}

///|
/// The curve `r` of a contact on its wall, brought back from the turn it is in.
fn Wall::home(
  self : Wall,
  curve : @brep.Curve2,
  r : (Double, Double),
) -> @brep.Curve2 raise DressError {
  let part = recut(curve, r)
  guard self.round_u || self.round_v else { return part }
  let (middle, _) = pcurve_at(part, 0.5 * (r.0 + r.1))
  let turns = (x : Double, d : (Double, Double), round : Bool) => {
    if round {
      ((x - d.0) / (d.1 - d.0)).floor() * (d.1 - d.0)
    } else {
      0.0
    }
  }
  let u = turns(middle.x, self.u, self.round_u)
  let v = turns(middle.y, self.v, self.round_v)
  guard part is Spline(knots~, points~) else {
    raise NotCovered("a wall's curve that isn't a spline")
  }
  Spline(knots~, points=points.map(p => v2(p.x - u, p.y - v)))
}

///|
/// The parameter of a place on an edge, inside it.
fn DEdge::inside(self : DEdge, p : @values.Vec3) -> Double? {
  let found = Some(
    match self.on_line(p) {
      Some(t) => t
      None => self.parameter_of(p).0
    },
  ) catch {
    _ => None
  }
  guard found is Some(t) else { return None }
  let (a, b) = self.interval
  let off = 1.0e-9 * (b - a)
  if t > a + off && t < b - off {
    Some(t)
  } else {
    None
  }
}

///|
/// An edge's part, between the vertices `ends`.
fn DEdge::part(
  self : DEdge,
  interval : (Double, Double),
  ends : (Int32, Int32),
) -> DEdge raise DressError {
  if self.nurbs is Some(whole) {
    {
      ..self,
      nurbs: Some(clipped(whole, interval.0, interval.1)),
      interval,
      ends,
    }
  } else if self.curve is Line(..) {
    { ..self, interval, ends, }
  } else {
    {
      ..self,
      curve: clipped(self.curve, interval.0, interval.1),
      interval,
      ends,
    }
  }
}

///|
/// The uses one after another, each where the one before ends on the face.
fn Draft::joined(
  self : Draft,
  surface : @brep.Surface,
  uses : Array[DUse],
) -> Array[Array[DUse]] raise DressError {
  let place = (q : DUse, end : Bool) => {
    let (a, b) = at(self.edges, q.edge).interval
    pcurve_at(q.pcurve, if q.forward == end { b } else { a }).0
  }
  let left = uses.copy()
  let loops : Array[Array[DUse]] = []
  while !left.is_empty() {
    let first = left.remove(0)
    let l = [first]
    let mut last = first
    while true {
      let v = last.end(self)
      let from = place(last, true)
      let (_, su, sv) = surface_at(surface, from.x, from.y)
      let gap = (to : @values.Vec2) => {
        (su.scale(to.x - from.x) + sv.scale(to.y - from.y)).len()
      }
      let slack = 2.0 * at(self.vertices, v).tolerance + 1.0e-7
      let mut next : Int32? = None
      let mut near = slack
      for i, q in left {
        if q.start(self) == v {
          let far = gap(place(q, false))
          if far <= near {
            near = far
            next = Some(i)
          }
        }
      }
      if first.start(self) == v && gap(place(first, false)) <= near {
        break
      }
      guard next is Some(i) else {
        raise NotCovered("a round that leaves its wall open")
      }
      last = left.remove(i)
      l.push(last)
    }
    loops.push(l)
  }
  loops
}

///|
fn blend_rolling_ring(
  draft : Draft,
  before : Double,
  chain : Array[(Int32, Bool, Int32)],
  faces : (Int32, Int32),
  radius : Double,
  warning : String,
) -> Dressed raise DressError {
  let tolerance = BLEND_TOLERANCE * draft.tolerance
  guard faces.0 != faces.1 else { raise NotCovered(CURVED_CHAIN) }
  let (edge, _, _) = at(chain, 0)
  guard draft.convex(edge) is Some(convex) else {
    raise NotCovered("a blend between faces that run on smoothly")
  }
  let pieces : Array[(@brep.Curve, (Double, Double))] = []
  let corners : Array[Int32] = []
  for c in chain {
    guard draft.convex(c.0) == Some(convex) else {
      raise NotCovered(CURVED_CHAIN)
    }
    let e = at(draft.edges, c.0)
    let (a, b) = e.interval
    pieces.push((e.nurbs.unwrap_or(e.curve), if c.1 { (a, b) } else { (b, a) }))
    corners.push(if c.1 { e.ends.0 } else { e.ends.1 })
  }
  let mut roll : Rolling = {
    edge,
    radius,
    a: at(draft.faces, faces.0).wall(),
    b: at(draft.faces, faces.1).wall(),
    faces,
    convex,
    pieces,
    lengths: ring_lengths(pieces),
    shift: 0.0,
    marks: [],
    guide: None,
    in_open: false,
    found: Map([]),
  }
  roll.march()
  roll.check_touch(corners, draft)
  // Where the round is parted: at each of the ring's vertices, or where it crosses the seam that
  // ends there. It starts at the first.
  let known = [roll.seam_cuts(true), roll.seam_cuts(false)]
  let whole = at(roll.lengths, roll.lengths.length() - 1)
  let parted : Array[Double] = []
  for k, v in corners {
    let s = at(roll.lengths, k * RING_STEPS) / whole
    let mut own = s
    for side in [0, 1] {
      let face = if side == 0 { faces.0 } else { faces.1 }
      if draft.edges_at(v).iter().any(e => draft.faces_of(e) == [face, face]) {
        let mut near = @double.infinity
        for t in at(known, side) {
          let far = (t - s).abs()
          let far = fmin(far, 1.0 - far)
          if far < near {
            near = far
            own = t
          }
        }
        guard near < 0.25 else {
          raise NotCovered("a round that ends past its wall's seam")
        }
      }
    }
    parted.push(own)
  }
  let start = at(parted, 0)
  if start > 0.0 {
    roll = { ..roll, shift: start, marks: [], found: Map([]), }
    roll.march()
  }
  // the parts, each from its place on to the next's
  let parts : Array[Double] = []
  for i, s in parted {
    let s = s - start
    let s = if i == 0 { 0.0 } else { s - s.floor() }
    guard parts.last() is None || (parts.last() is Some(l) && s - l > 1.0e-3) else {
      raise NotCovered("a round parted twice in one place")
    }
    parts.push(s)
  }
  guard parts.last() is Some(l) && l < 1.0 - 1.0e-3 else {
    raise NotCovered("a round parted twice in one place")
  }
  let rib = roll.ribs()
  let arcs = parts.map(s => {
    let section = roll.station(s)
    let p = draft.vertex(section.p, tolerance)
    let q = draft.vertex(section.q, tolerance)
    let arc = draft.edge({
      curve: quarter(section.p, section.m, section.q, section.w),
      nurbs: None,
      interval: (0.0, 1.0),
      ends: (p, q),
      tolerance,
    })
    (arc, p, q)
  })
  let picked = chain.map(c => c.0)
  let rails : Array[Array[((Double, Double), Int32)]] = []
  for first in [true, false] {
    let own = if first { faces.0 } else { faces.1 }
    let wall = if first { roll.a } else { roll.b }
    let points = if first { rib.p } else { rib.q }
    let whole : @brep.Curve = Spline(knots=rib.knots, points~)
    // where the rail is cut, and which of those places are on the seam
    let cuts : Array[(Double, Int32)] = []
    for k, s in parts {
      cuts.push((s, if first { at(arcs, k).1 } else { at(arcs, k).2 }))
    }
    let crossed : Array[Int32] = []
    for s in roll.seam_cuts(first) {
      let mut v : Int32? = None
      for c in cuts {
        let far = (s - c.0).abs()
        if fmin(far, 1.0 - far) < 1.0e-6 {
          v = Some(c.1)
        }
      }
      let v = match v {
        Some(v) => v
        None => {
          let v = draft.vertex(curve_at(whole, s).0, tolerance)
          cuts.push((s, v))
          v
        }
      }
      if !crossed.contains(v) {
        crossed.push(v)
      }
    }
    cuts.sort_by((a, b) => a.0.compare(b.0))
    let mine : Array[((Double, Double), Int32)] = []
    for i, c in cuts {
      let (to, end) = match cuts.get(i + 1) {
        Some(n) => n
        None => (1.0, at(cuts, 0).1)
      }
      guard to - c.0 > 1.0e-5 else {
        raise NotCovered("a round that barely crosses a wall's seam")
      }
      let edge = draft.edge({
        curve: clipped(whole, c.0, to),
        nurbs: None,
        interval: (c.0, to),
        ends: (c.1, end),
        tolerance,
      })
      mine.push(((c.0, to), edge))
    }
    rails.push(mine)
    // the wall's seam, less what the round takes
    let f = at(draft.faces, own)
    let left : Map[Int32, Array[(Double, Double, Int32)]] = Map([])
    let mut met = 0
    let seams : Array[Int32] = []
    for l in f.loops {
      for u in l {
        if draft.faces_of(u.edge) == [own, own] && !seams.contains(u.edge) {
          seams.push(u.edge)
        }
      }
    }
    for x in seams {
      let e = at(draft.edges, x)
      let stops : Array[(Double, Int32)] = []
      for v in crossed {
        if e.inside(at(draft.vertices, v).point) is Some(t) {
          stops.push((t, v))
          met += 1
        }
      }
      stops.sort_by((a, b) => a.0.compare(b.0))
      let mut alive = !corners.contains(e.ends.0)
      if stops.is_empty() && alive && !corners.contains(e.ends.1) {
        continue
      }
      let kept : Array[(Double, Double, Int32)] = []
      let mut from = (e.interval.0, e.ends.0)
      stops.push((e.interval.1, e.ends.1))
      for i, stop in stops {
        if alive {
          let part = e.part((from.0, stop.0), (from.1, stop.1))
          kept.push((from.0, stop.0, draft.edge(part)))
        }
        if i + 1 < stops.length() {
          alive = !alive
        }
        from = stop
      }
      guard alive == !corners.contains(e.ends.1) else {
        raise NotCovered("a round that ends past its wall's seam")
      }
      left[x] = kept
    }
    guard met == crossed.length() else {
      raise NotCovered("a round that ends past its wall's seam")
    }
    // the face round what is left
    let uses : Array[DUse] = []
    let mut along : Bool? = None
    let mut goes : Int32 = 0
    for l in f.loops {
      for u in l {
        if place_of(picked, e => e == u.edge) is Some(k) {
          let forward = u.forward == at(chain, k).1
          guard along is None || along == Some(forward) else {
            raise Broken("a ring that turns back")
          }
          along = Some(forward)
          goes += 1
        } else if left.get(u.edge) is Some(kept) {
          for part in kept {
            uses.push({
              edge: part.2,
              forward: u.forward,
              pcurve: if f.surface is Plane(..) {
                plane_pcurve(f.surface, at(draft.edges, part.2))
              } else {
                recut(u.pcurve, (part.0, part.1))
              },
            })
          }
        } else {
          uses.push(u)
        }
      }
    }
    guard along is Some(forward) && goes == picked.length() else {
      raise Broken("a ring off its faces")
    }
    if f.surface is Plane(..) {
      for r in mine {
        let pcurve = plane_pcurve(f.surface, at(draft.edges, r.1))
        uses.push({ edge: r.1, forward, pcurve, })
      }
    } else {
      let whole : DEdge = {
        curve: whole,
        nurbs: None,
        interval: (0.0, 1.0),
        ends: (0, 0),
        tolerance,
      }
      let laid = roll.laid(first, whole)
      for r in mine {
        uses.push({ edge: r.1, forward, pcurve: wall.home(laid, r.0), })
      }
    }
    let loops = draft.joined(wall.surface, uses)
    check_loops_apart(loops)
    draft.faces[own] = { ..f, loops, }
  }
  // the round's own faces
  let middle = roll.station(0.5)
  let (_, along) = curve_at(Spline(knots=rib.knots, points=rib.e), 0.5)
  let half = middle.p.scale(0.5) + middle.q.scale(0.5)
  let out = if convex { middle.e - half } else { half - middle.e }
  let from_a = along.cross(middle.q - middle.p).dot(out) > 0.0
  let x_of = (x : Double) => if from_a { x } else { 1.0 - x }
  let net : Array[Array[@geom.HPoint]] = []
  for i in 0..<rib.p.length() {
    let m = at(rib.m, i)
    let mid : @geom.HPoint = { x: m.x, y: m.y, z: m.z, w: at(rib.w, i).x, }
    let line = [weighted(at(rib.p, i), 1.0), mid, weighted(at(rib.q, i), 1.0)]
    net.push(if from_a { line } else { line.rev() })
  }
  for k, low in parts {
    let high = parts.get(k + 1).unwrap_or(1.0)
    let side = (first : Bool, forward : Bool) => {
      let x = x_of(if first { 0.0 } else { 1.0 })
      let uses : Array[DUse] = []
      for r in at(rails, if first { 0 } else { 1 }) {
        if r.0.0 >= low && r.0.1 <= high {
          let pcurve = straight2(r.0, v2(r.0.0, x), v2(r.0.1, x))
          uses.push({ edge: r.1, forward, pcurve, })
        }
      }
      if forward {
        uses
      } else {
        uses.rev()
      }
    }
    let across = (s : Double, end : Bool) => {
      let arc = at(arcs, if end { (k + 1) % parts.length() } else { k }).0
      let use_ : DUse = {
        edge: arc,
        forward: end == from_a,
        pcurve: straight2((0.0, 1.0), v2(s, x_of(0.0)), v2(s, x_of(1.0))),
      }
      use_
    }
    let one = side(true, from_a)
    let two = side(false, !from_a)
    let (first, last) = (across(low, false), across(high, true))
    let (edge, _, pick) = at(chain, k)
    // each part has the surface of its own stretch, as the app's
    let mut knots = rib.knots
    let strips : Array[Array[@geom.HPoint]] = []
    for x in 0..<3 {
      let line = net.map(row => row[x])
      let (clipped, line) = clipped_net(rib.knots, line, low, high)
      knots = clipped
      strips.push(line)
    }
    let own : Array[Array[@geom.HPoint]] = []
    for i in 0..<at(strips, 0).length() {
      own.push([
        at(at(strips, 0), i),
        at(at(strips, 1), i),
        at(at(strips, 2), i),
      ])
    }
    draft.faces.push({
      surface: RationalSpline(
        u_knots=knots,
        v_knots=[0.0, 0.0, 0.0, 1.0, 1.0, 1.0],
        homogeneous=own,
      ),
      nurbs: None,
      domain: ((low, high), (0.0, 1.0)),
      loops: [
        if from_a {
          [..one, last, ..two, first]
        } else {
          [..two, last, ..one, first]
        },
      ],
      forward: true,
      from: Blend(edge~, pick~),
    })
  }
  let volume = roll.between(rib).abs()
  draft.check_clear([rolling_taken([roll], [faces.0, faces.1])])
  let expected = if convex { before - volume } else { before + volume }
  // The body as it was is known only as well as its walls' outlines follow the ring there: a
  // ten-millionth off all along, at the body's far side.
  let (lo, hi) = bounds(draft)
  let slack = 1.0e-9 * before.abs() + 1.0e-7 * whole * (hi - lo).len() / 3.0
  guard slack < 1.0e-2 * volume else {
    raise NotCovered("a round too small beside its body to check")
  }
  draft.checked(v => (v - expected).abs() <= slack, warning~)
}
