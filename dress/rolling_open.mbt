// New in this port, not ported: the rounds of `rolling.mbt` along a chain that isn't closed, each
// end of it at a third face, which cuts the round off (a boss's foot on a wall with a round edge).

///|
/// The chain of the picked edges in order, as `closed_chain` gives it, with an end at each side.
fn Draft::open_chain(
  self : Draft,
  picked : Array[(Int32, Int32)],
  chained : Bool,
) -> Array[(Int32, Bool, Int32)] raise DressError {
  let no = () => NotCovered(CURVED_CHAIN)
  guard picked.get(0) is Some((pick, first)) else { raise no() }
  let hidden = self.hidden_edges()
  let own = (e : Int32) => {
    match place_of(picked, p => p.1 == e) {
      Some(i) => at(picked, i).0
      None => pick
    }
  }
  let (start, end) = at(self.edges, first).ends
  guard start != end else { raise no() }
  let seen = [first]
  let on = (e : Int32, v : Int32) => {
    let out : Array[(Int32, Bool, Int32)] = []
    let mut e = e
    let mut v = v
    while true {
      let mut next : Int32? = None
      for f in self.edges_at(v) {
        let ends = at(self.edges, f).ends
        if f == e || at(hidden, f) || ends.0 == ends.1 {
          continue
        }
        if self.turn_at(e, f, v) < CHAIN_ANGLE {
          guard next is None else { raise no() }
          next = Some(f)
        }
      }
      guard next is Some(f) else { break }
      guard !seen.contains(f) && seen.length() < 200 else { raise no() }
      seen.push(f)
      let (a, b) = at(self.edges, f).ends
      out.push((f, a == v, own(f)))
      v = if a == v { b } else { a }
      e = f
    }
    out
  }
  let after = on(first, end)
  let before = on(first, start)
  let out = before.rev().map(c => (c.0, !c.1, c.2))
  out.push((first, true, pick))
  out.append(after)
  guard picked.iter().all(p => seen.contains(p.1)) &&
    (chained || seen.iter().all(e => picked.iter().any(p => p.1 == e))) else {
    raise no()
  }
  out
}

///|
/// A place on the section: 0 on side `a`'s face, 1 on side `b`'s.
fn Rolling::spot(
  self : Rolling,
  s : Double,
  x : Double,
) -> @values.Vec3 raise DressError {
  let k = self.station(s)
  let y = 1.0 - x
  let (a, b, c) = (y * y, 2.0 * x * y * k.w, x * x)
  (k.p.scale(a) + k.m.scale(b) + k.q.scale(c)).scale(1.0 / (a + b + c))
}

///|
/// The volume between the section at `s` and the face the round ends on, along the round; `off`:
/// how far a place is off that face.
fn Rolling::wedge(
  self : Rolling,
  ribs : Ribs,
  s : Double,
  off : (@values.Vec3) -> Double raise DressError,
) -> Double raise DressError {
  let cut : Cut = Round(self.radius)
  let mut sum = 0.0
  gauss(0.0, 1.0, (x, wx) => {
    gauss(0.0, 1.0, (t, wt) => {
      let place = (z : Double) => {
        let (e, a) = ribs.place(cut, z, x)
        off(e + (a - e).scale(t))
      }
      let end = root_near(place, s, 0.0, 1.0)
      gauss(s, end, (z, wz) => {
        let (g0, g1, _) = ribs.growth(cut, z, x)
        sum += wx * wt * wz * t * ((1.0 - t) * g0 + t * g1)
      })
    })
  })
  // between each wall and its chord, as in `between`
  let h = 2.0e-5
  for side in [true, false] {
    let f = if side { self.a } else { self.b }
    if f.face.surface is Plane(..) {
      continue
    }
    gauss(0.0, 1.0, (y, wy) => {
      gauss(0.0, 1.0, rule=gauss_4, (t, wt) => {
        let place = (z : Double) => {
          let k = self.station(z)
          off(k.e + (f.beside(side, k, y) - k.e).scale(t))
        }
        let end = root_near(place, s, 0.0, 1.0)
        if end == s {
          return
        }
        gauss(s, end, rule=gauss_4, (z, wz) => {
          let (k0, k, k1) = (
            self.station(z - h),
            self.station(z),
            self.station(z + h),
          )
          let es = (k1.e - k0.e).scale(0.5 / h)
          let across = (f.beside(side, k, y + h) - f.beside(side, k, y - h)).scale(
            0.5 / h,
          )
          let ps = (f.beside(side, k1, y) - f.beside(side, k0, y)).scale(
            0.5 / h,
          )
          let n = across.cross(f.beside(side, k, y) - k.e)
          sum += wy * wt * wz * t * ((1.0 - t) * es.dot(n) + t * ps.dot(n))
        })
      })
    })
  }
  sum
}

///|
/// The face a chain ends on at the vertex `v` of its edge `edge`: `rest`, the two other edges
/// there, are between it and the edge's own faces.
fn Draft::chain_end(
  self : Draft,
  edge : Int32,
  v : Int32,
  rest : Array[Int32],
) -> EndFace raise DressError {
  let unlike = NotCovered("a blend that ends where other than three faces meet")
  guard rest is [x, y] && x != y else { raise unlike }
  let (a, b) = self.edge_faces(edge)
  let (f, g) = self.edge_faces(x)
  let (h, i) = self.edge_faces(y)
  let end = if f == h || f == i { f } else { g }
  guard (end == h || end == i) && end != a && end != b else { raise unlike }
  let stop = self.end_face(end)
  // neither face runs on smoothly into it
  let p = at(self.vertices, v).point
  let off = unit_of(stop.slope_at(p))
  for face in [a, b] {
    let wall = at(self.faces, face).wall()
    let (uv, _) = wall.face.foot(p)
    let (_, n) = wall.outward(wall.foot_near(p, uv))
    guard n.cross(off).len() > 1.0e-2 else {
      raise NotCovered("a blend that ends where its edge runs on smoothly")
    }
  }
  stop
}

///|
/// Where the pieces of two edges meet at a vertex: there the ball goes over from one face of a
/// side to the next one, when its contact passes the crease between them. `past`: how far a
/// place is past the crease; none where that is right at the vertex. `side`: whether side `a`'s.
priv struct Joint {
  side : Bool
  past : ((@values.Vec3) -> Double raise DressError)?
}

///|
/// How the round's piece ends at one end of its edge.
priv enum Finish {
  Onto(EndFace)
  Into(Joint)
}

///|
/// A face to roll on that goes on some way past its ends, where its surface can.
fn Draft::wall_past(self : Draft, face : Int32) -> Wall raise DressError {
  let f = at(self.faces, face)
  guard !(f.surface is Plane(..)) else { return f.wall() }
  // a surface that is a spline itself: its own lines carried on, straight where their weights
  // are even, else (across a round) as the same arc
  let wall = f.wall()
  guard wall.surface is (Spline(..) | RationalSpline(..)) else { return wall }
  let mut wide = { ..f, nurbs: Some(wall.surface), }
  for along_v in [false, true] {
    let round = if along_v { wall.round_v } else { wall.round_u }
    if round {
      continue
    }
    let (r, other) = if along_v {
      (wide.domain.1, wide.domain.0)
    } else {
      (wide.domain.0, wide.domain.1)
    }
    let more = 0.5 * (r.1 - r.0)
    let far = (r.0 - more, r.1 + more)
    let surface = wide.nurbs.unwrap_or(wall.surface)
    let made = longer_wall(surface, along_v, more)
    let (us, vs) = surface_breaks(made)
    let knots = if along_v { vs } else { us }
    let domain = if along_v { (other, far) } else { (far, other) }
    wide = if (knots.get(0), knots.last()) is (Some(a), Some(b)) &&
      a <= far.0 + 1.0e-9 * more &&
      b >= far.1 - 1.0e-9 * more {
      { ..wide, nurbs: Some(made), domain, }
    } else {
      wide.over_domain(domain.0, domain.1) catch {
        NotCovered(_) => wide
        e => raise e
      }
    }
  }
  // (a wall most of the way round overlaps itself so: places are found on the face as it was)
  { ..wide.wall(), face: f, }
}

///|
/// A curve in the parameters of a wall that closes on itself, moved by whole turns to where its
/// middle is in the wall's domain.
fn Wall::in_domain(
  self : Wall,
  curve : @brep.Curve2,
  interval : (Double, Double),
) -> @brep.Curve2 raise DressError {
  guard curve is Spline(knots~, points~) else { return curve }
  let (middle, _) = pcurve_at(curve, 0.5 * (interval.0 + interval.1))
  let turns = (x : Double, r : (Double, Double)) => {
    let turn = r.1 - r.0
    ((x - r.0) / turn).floor() * turn
  }
  let back = v2(
    if self.round_u {
      turns(middle.x, self.u)
    } else {
      0.0
    },
    if self.round_v {
      turns(middle.y, self.v)
    } else {
      0.0
    },
  )
  if back.x == 0.0 && back.y == 0.0 {
    return curve
  }
  Spline(knots~, points=points.map(p => v2(p.x - back.x, p.y - back.y)))
}

///|
/// The zero of `f` nearest to `s`, where one side of it may not be there to look at.
fn root_beside(
  f : (Double) -> Double raise DressError,
  s : Double,
  low : Double,
  high : Double,
) -> Double raise DressError {
  let start = f(s)
  root_near(
    s => {
      f(s) catch {
        NotCovered(_) => start
        e => raise e
      }
    },
    s,
    low,
    high,
  )
}

///|
/// The round with its marks set, by the ball's way where it can't be by the edge.
fn Rolling::marched(self : Rolling) -> Rolling raise DressError {
  let square = () => {
    self.march()
    ignore(self.between(self.ribs()))
  }
  let done = try {
    square()
    true
  } catch {
    NotCovered(_) => false
    e => raise e
  }
  if done {
    return self
  }
  self.marks.clear()
  self.found.clear()
  let made = self.guided()
  made.march()
  made
}

///|
/// How far past its edge's ends the piece may go.
fn Rolling::room(self : Rolling) -> Double raise DressError {
  guard self.guide is None else { return 1.6 }
  let (curve, (a, b)) = at(self.pieces, 0)
  match curve {
    Line(..) => 1.0
    // (not round to where it started)
    Circle(..) => fmin(1.0, 0.45 * (2.0 * PI / (b - a).abs() - 1.0))
    _ => 0.5
  }
}

///|
/// Where a piece's contact passes the crease, near `s`.
fn Rolling::passing(
  self : Rolling,
  joint : Joint,
  s : Double,
  low : Double,
  high : Double,
) -> Double raise DressError {
  guard joint.past is Some(past) else { return s }
  root_beside(
    s => {
      let k = self.station(s)
      past(if joint.side { k.p } else { k.q })
    },
    s,
    low,
    high,
  )
}

///|
/// How far past its edge's ends, 0 and 1, the round runs until all of it has met what it ends on,
/// with some room.
fn Rolling::reach(
  self : Rolling,
  finishes : Array[Finish],
) -> (Double, Double) raise DressError {
  let more = self.room()
  let mut low = 0.0
  let mut high = 1.0
  for j, finish in finishes {
    let s0 = j.to_double()
    let mut a = s0
    let mut b = s0
    match finish {
      Into(joint) => {
        let s = self.passing(joint, s0, -more, 1.0 + more)
        a = fmin(a, s)
        b = fmax(b, s)
      }
      Onto(stop) =>
        for i in 0..<=32 {
          let x = i.to_double() / 32.0
          let s = root_beside(
            s => (stop.off)(self.spot(s, x)),
            s0,
            -more,
            1.0 + more,
          )
          a = fmin(a, s)
          b = fmax(b, s)
        }
    }
    let room = 0.02 * (b - a)
    // (so little is none to fit)
    if a < -1.0e-12 {
      low = fmin(low, fmin(a - room, -0.03))
    }
    if b > 1.0 + 1.0e-12 {
      high = fmax(high, fmax(b + room, 1.03))
    }
  }
  guard low >= -more - 1.0e-12 && high <= 1.0 + more + 1.0e-12 else {
    raise too_large()
  }
  (low, high)
}

///|
/// A curved edge longer at its end `old` where the vertex `to` is past that: on along the cut of
/// its two faces' surfaces.
fn Draft::carry_on(
  self : Draft,
  edge : Int32,
  old : Int32,
  to : Int32,
) -> Unit raise DressError {
  let e = at(self.edges, edge)
  guard !e.is_straight() else { return }
  let curve = e.nurbs.unwrap_or(e.curve)
  let first = e.ends.0 == old
  let t = if first { e.interval.0 } else { e.interval.1 }
  let (from, d) = curve_at(curve, t)
  let goal = at(self.vertices, to).point
  let chord = goal - from
  let out = if first { -d } else { d }
  guard chord.len() > 1.0e-6 && chord.dot(out) > 0.0 else { return }
  guard curve is Spline(knots~, points~) &&
    knots.length() == points.length() + 4 &&
    t == (if first { at(knots, 0) } else { at(knots, knots.length() - 1) }) else {
    // (the others go on by themselves, or not at all)
    return
  }
  let (f, g) = self.edge_faces(edge)
  let (a, b) = (self.wall_past(f), self.wall_past(g))
  let (ua, _) = at(self.faces, f).foot(from)
  let (ub, _) = at(self.faces, g).foot(from)
  let place = (x : Double) => {
    let aim = from + chord.scale(x)
    let mut e = aim
    let mut ua = ua
    let mut ub = ub
    for _ in 0..<30 {
      ua = a.foot_near(e, ua)
      ub = b.foot_near(e, ub)
      let (p, n) = a.outward(ua)
      let (q, m) = b.outward(ub)
      let miss = ((p - e).dot(n), (q - e).dot(m), (aim - e).dot(chord))
      if fmax(miss.0.abs(), miss.1.abs()) < 1.0e-13 * (1.0 + e.len()) {
        break
      }
      e = e + meet_of((n, m, chord), miss)
    }
    guard (a.outward(ua).0 - e).len() < 1.0e-9 &&
      (b.outward(ub).0 - e).len() < 1.0e-9 else {
      raise NotCovered(NO_ONWARD)
    }
    e
  }
  guard (place(0.0) - from).len() < 1.0e-6 && (place(1.0) - goal).len() < 1.0e-6 else {
    raise NotCovered(NO_ONWARD)
  }
  let (own, net) = fitted(place)
  // at the speed it had there
  let long = at(own, 4) - at(own, 0)
  let span = 3.0 * (at(net, 1) - at(net, 0)).len() / (long * d.len())
  let net = net.copy()
  net[0] = from
  net[net.length() - 1] = goal
  let made = if first {
    let turned = net.rev()
    let before = own.rev().map(k => t - span * k)
    @brep.Curve::Spline(
      knots=[..before[:before.length() - 1], ..knots[4:]],
      points=[..turned, ..points[1:]],
    )
  } else {
    @brep.Curve::Spline(
      knots=[..knots[:knots.length() - 1], ..own[4:].map(k => t + span * k)],
      points=[..points, ..net[1:]],
    )
  }
  let interval = if first {
    (t - span, e.interval.1)
  } else {
    (e.interval.0, t + span)
  }
  self.edges[edge] = if e.nurbs is None {
    { ..e, curve: made, interval, }
  } else {
    { ..e, nurbs: Some(made), interval, }
  }
}

///|
/// The volume by the section at `s` between the edge's place there and the one at `to`, all of it
/// under that one section's arc.
fn Rolling::turned(
  self : Rolling,
  s : Double,
  to : Double,
) -> Double raise DressError {
  guard s != to else { return 0.0 }
  let arc = self.station(s)
  let h = 2.0e-5
  let mut sum = 0.0
  let under = (z : Double) => {
    ..self.station(z),
    p: arc.p,
    q: arc.q,
    on: arc.on,
  }
  gauss(s, to, (z, wz) => {
    let (k0, k, k1) = (under(z - h), under(z), under(z + h))
    let es = (k1.e - k0.e).scale(0.5 / h)
    gauss(0.0, 1.0, (x, wx) => {
      let across = (self.spot(s, x + h) - self.spot(s, x - h)).scale(0.5 / h)
      sum += wz * wx * es.dot(across.cross(self.spot(s, x) - k.e)) / 6.0
    })
    for side in [true, false] {
      let f = if side { self.a } else { self.b }
      if f.face.surface is Plane(..) {
        continue
      }
      gauss(0.0, 1.0, (y, wy) => {
        let across = (f.beside(side, k, y + h) - f.beside(side, k, y - h)).scale(
          0.5 / h,
        )
        let ps = (f.beside(side, k1, y) - f.beside(side, k0, y)).scale(0.5 / h)
        let n = across.cross(f.beside(side, k, y) - k.e)
        sum += wz * wy * (es.dot(n) / 6.0 + ps.dot(n) / 3.0)
      })
    }
  })
  sum
}

///|
/// `past` for a crease of any shape that starts or ends at `p`: how far a place is from the
/// nearest place of the crease, square to it along the surface.
fn DEdge::past_spline(
  self : DEdge,
  p : @values.Vec3,
  normal : @values.Vec3,
  way : @values.Vec3,
) -> ((@values.Vec3) -> Double raise DressError) raise DressError {
  let curve = self.nurbs.unwrap_or(self.curve)
  let (low, high) = self.interval
  let from_low = (curve_at(curve, low).0 - p).len() <
    (curve_at(curve, high).0 - p).len()
  let (_, d) = curve_at(curve, if from_low { low } else { high })
  let sign = if normal.cross(d).dot(way) < 0.0 { -1.0 } else { 1.0 }
  q => {
    // the first place square to it from the end at `p` on
    let mut t = if from_low { low } else { high }
    for _ in 0..<50 {
      let (at_t, d) = curve_at(curve, t)
      let step = (q - at_t).dot(d) / d.dot(d)
      let next = fmin(fmax(t + step, low), high)
      let moved = (next - t).abs()
      t = next
      if moved <= 1.0e-14 * (high - low) {
        break
      }
    }
    let (at_t, d) = curve_at(curve, t)
    (q - at_t).dot(unit_of(normal.cross(d))) * sign
  }
}

///|
/// How two pieces of the chain meet at the vertex `v`, between the edges `creases` there: `own`
/// from `s` on, after `other` up to `t`.
fn Draft::joint(
  self : Draft,
  creases : Array[Int32],
  own : Rolling,
  s : Double,
  other : Rolling,
  t : Double,
) -> Joint raise DressError {
  let k = own.station(s)
  let l = other.station(t)
  if (k.p - l.p).len() < 1.0e-6 && (k.q - l.q).len() < 1.0e-6 {
    return { side: true, past: None, }
  }
  let middle = own.station(0.5).e
  for side in [true, false] {
    let of = (r : Rolling) => if side { r.faces.0 } else { r.faces.1 }
    let (f, g) = (of(own), of(other))
    if f == g {
      continue
    }
    for x in creases {
      let beside = self.faces_of(x)
      if beside == [f, g] || beside == [g, f] {
        let (_, normal) = if side {
          own.a.outward(k.from.0)
        } else {
          own.b.outward(k.from.1)
        }
        // (a straight one may be stored as a spline)
        let e = at(self.edges, x)
        let e = if e.is_straight() {
          let c = e.nurbs.unwrap_or(e.curve)
          let (from, to) = e.interval
          let line : @brep.Curve = Line(
            start=curve_at(c, from).0,
            end=curve_at(c, to).0,
          )
          { ..e, curve: line, nurbs: None, interval: (0.0, 1.0), }
        } else {
          e
        }
        if e.past(k.e, normal, middle - k.e) is Some(past) {
          return { side, past: Some(past), }
        }
        // (what the contact starts on: `own`'s wall is beyond)
        return { side, past: Some(e.past_spline(k.e, normal, middle - k.e)), }
      }
    }
  }
  raise NotCovered("a round whose pieces don't run on into each other")
}

///|
/// The body with a wall beside the chain that doesn't go all the way round as one face without
/// its seam, as the original has it, and the edges that became part of others.
fn Draft::on_open_walls(
  self : Draft,
  chain : Array[(Int32, Bool, Int32)],
) -> (Draft, Map[Int32, Int32])? raise DressError {
  let edges = chain.map(c => c.0)
  for e in edges {
    let (f, g) = self.edge_faces(e)
    for wall in [f, g] {
      let flat = self.unwrapped(wall) catch {
        NotCovered(_) => None
        e => raise e
      }
      if flat is Some(flat) && flat.loops is [(_, 0.0)] {
        return self.unseamed(wall, edges)
      }
    }
  }
  None
}

///|
/// The body with the open chain of the picked edges rounded; `guided`: with sections by the
/// ball's way on edges that bend too tightly for others.
fn blend_rolling_open(
  body : @brep.Brep,
  picked : Array[(Int32, Int32)],
  radius : Double,
  warning : String,
  chained : Bool,
  guided : Bool,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  let (before, _) = draft.measure()
  let tolerance = BLEND_TOLERANCE * draft.tolerance
  let whole = draft.open_chain(picked, chained)
  let (draft, chain, was) = match draft.on_open_walls(whole) {
    Some((d, gone)) => {
      let (same, _) = d.measure()
      guard (same - before).abs() <= 1.0e-9 * before.abs() else {
        raise NotCovered(CURVED_CHAIN)
      }
      // (each by the first of the edges it was)
      let was : Map[Int32, Int32] = Map([])
      let now : Array[(Int32, Int32)] = []
      for c in whole {
        let edge = gone.get(c.0).unwrap_or(c.0)
        if !was.contains(edge) {
          was[edge] = c.0
          now.push((c.2, edge))
        }
      }
      (d, d.open_chain(now, false), was)
    }
    None => (draft, whole, Map([]))
  }
  let count = chain.length()
  let others = (v : Int32) => {
    draft.edges_at(v).filter(e => !chain.iter().any(c => c.0 == e))
  }
  // the rounds as long as their edges
  let wholes : Array[Rolling] = []
  for c in chain {
    let (edge, forward, _) = c
    let (along, against) = draft.edge_faces(edge)
    let faces = if forward { (along, against) } else { (against, along) }
    guard draft.convex(edge) is Some(convex) else {
      raise NotCovered("a blend between faces that run on smoothly")
    }
    if wholes.get(0) is Some(r) && r.convex != convex {
      raise NotCovered(CURVED_CHAIN)
    }
    let e = at(draft.edges, edge)
    let r : Rolling = {
      edge,
      radius,
      a: draft.wall_past(faces.0),
      b: draft.wall_past(faces.1),
      faces,
      convex,
      pieces: [(e.nurbs.unwrap_or(e.curve), e.interval)],
      lengths: [],
      shift: 0.0,
      marks: [],
      guide: None,
      in_open: true,
      found: Map([]),
    }
    if guided {
      wholes.push(r.marched())
    } else {
      r.march()
      wholes.push(r)
    }
  }
  // by the chain's way: what each ends on at its start and at its end
  let first_of = (k : Int32) => if at(chain, k).1 { 0.0 } else { 1.0 }
  let joints : Array[Joint] = []
  for k in 1..<count {
    let (edge, forward, _) = at(chain, k)
    let (a, b) = at(draft.edges, edge).ends
    joints.push(
      draft.joint(
        others(if forward { a } else { b }),
        at(wholes, k),
        first_of(k),
        at(wholes, k - 1),
        1.0 - first_of(k - 1),
      ),
    )
  }
  let finishes : Array[Array[Finish]] = []
  for k, c in chain {
    let (edge, forward, _) = c
    let (a, b) = at(draft.edges, edge).ends
    let (v, w) = if forward { (a, b) } else { (b, a) }
    let start = if k == 0 {
      Finish::Onto(draft.chain_end(edge, v, others(v)))
    } else {
      Into(at(joints, k - 1))
    }
    let end = if k == count - 1 {
      Finish::Onto(draft.chain_end(edge, w, others(w)))
    } else {
      Into(at(joints, k))
    }
    // (by the edge's own ends)
    finishes.push(if forward { [start, end] } else { [end, start] })
  }
  // as long as they have to be; where on them their edges end, and where they meet each other
  let rolls : Array[Rolling] = []
  let squares : Array[(Double, Double)] = []
  let turns : Array[(Double, Double)] = []
  for k, whole in wholes {
    let (low, high) = whole.reach(at(finishes, k))
    let r = if low == 0.0 && high == 1.0 {
      whole
    } else {
      let (curve, (a, b)) = at(whole.pieces, 0)
      let r : Rolling = {
        ..whole,
        pieces: [(curve, (a + (b - a) * low, a + (b - a) * high))],
        marks: [],
        guide: match whole.guide {
          None => None
          Some((net, _)) => Some((net, (low, high)))
        },
        found: Map([]),
      }
      r.march()
      r
    }
    let square = (-low / (high - low), (1.0 - low) / (high - low))
    let turn = (j : Int32, s : Double) => {
      match at(at(finishes, k), j) {
        Into(joint) => r.passing(joint, s, 0.0, 1.0)
        Onto(_) => s
      }
    }
    rolls.push(r)
    squares.push(square)
    turns.push((turn(0, square.0), turn(1, square.1)))
  }
  let ribs = rolls.map(r => r.ribs())
  let trimmed : Map[Int32, Bool] = Map([])
  let ends_at : Map[Int32, CanalEnd] = Map([])
  // the arcs where two pieces meet, and what they cut back
  for k in 1..<count {
    let (edge, forward, _) = at(chain, k)
    let (last, last_forward, _) = at(chain, k - 1)
    let ends = at(draft.edges, edge).ends
    let own = at(rolls, k)
    let other = at(rolls, k - 1)
    let v = if forward { ends.0 } else { ends.1 }
    let section = own.station(
      if forward {
        at(turns, k).0
      } else {
        at(turns, k).1
      },
    )
    let before = other.station(
      if last_forward {
        at(turns, k - 1).1
      } else {
        at(turns, k - 1).0
      },
    )
    guard last != edge &&
      (before.p - section.p).len() < 1.0e-6 &&
      (before.q - section.q).len() < 1.0e-6 else {
      raise NotCovered("a round whose pieces don't run on into each other")
    }
    let p = draft.vertex(section.p, tolerance)
    let q = draft.vertex(section.q, tolerance)
    let creases = others(v)
    let mut left = 0
    for side in [true, false] {
      let of = (r : Rolling) => if side { r.faces.0 } else { r.faces.1 }
      let (f, g) = (of(own), of(other))
      let mut done = false
      for x in creases {
        // between the side's two faces, or the seam of its one
        let beside = draft.faces_of(x)
        if beside == [f, g] || beside == [g, f] {
          guard !done && !trimmed_at(draft, trimmed, x, v) else {
            raise NotCovered(CURVED_CHAIN)
          }
          draft.cut_back(x, v, if side { p } else { q })
          trimmed[x] = true
          done = true
          left += 1
        }
      }
      guard done || f == g else { raise NotCovered(CURVED_CHAIN) }
    }
    guard creases.length() == left else { raise NotCovered(CURVED_CHAIN) }
    ends_at[v] = {
      vertices: (p, q),
      across: draft.edge({
        curve: quarter(section.p, section.m, section.q, section.w),
        nurbs: None,
        interval: (0.0, 1.0),
        ends: (p, q),
        tolerance,
      }),
      slant: None,
      face: None,
      on_face: None,
      parts: [],
    }
  }
  // the chain's own ends
  let mut volume = 0.0
  for k, r in rolls {
    let rib = at(ribs, k)
    let square = at(squares, k)
    let (a, b) = at(draft.edges, r.edge).ends
    let turn = at(turns, k)
    let mut own = if r.guide is None {
      r.between(rib, low=turn.0, high=turn.1)
    } else {
      // (the edge stands still past its ends)
      let mut sum = 0.0
      let mut low = turn.0
      for x in [square.0, square.1, turn.1] {
        let high = fmin(x, turn.1)
        if high > low {
          sum += r.between(rib, low~, high~)
          low = high
        }
      }
      sum
    }
    let sign = if own > 0.0 { 1.0 } else { -1.0 }
    // (each piece up to the edge's own ends)
    own += r.turned(turn.1, square.1) - r.turned(turn.0, square.0)
    for j, finish in at(finishes, k) {
      guard finish is Onto(stop) else { continue }
      let (v, s0) = if j == 0 { (a, square.0) } else { (b, square.1) }
      let known : Map[Int64, Double] = Map([])
      let slant = (x : Double) => {
        let key = x.reinterpret_as_int64()
        match known.get(key) {
          Some(s) => s
          None => {
            let s = root_near(s => (stop.off)(r.spot(s, x)), s0, 0.0, 1.0)
            known[key] = s
            s
          }
        }
      }
      let place = (x : Double) => r.spot(slant(x), x)
      let p = draft.vertex(place(0.0), tolerance)
      let q = draft.vertex(place(1.0), tolerance)
      let rest = others(v)
      for edge in rest {
        let (f, g) = draft.edge_faces(edge)
        guard !trimmed_at(draft, trimmed, edge, v) else {
          raise NotCovered(CURVED_CHAIN)
        }
        let to = if f == r.faces.0 || g == r.faces.0 { p } else { q }
        draft.carry_on(edge, v, to)
        draft.cut_back(edge, v, to)
        trimmed[edge] = true
      }
      let (knots, points) = fitted(place)
      let old = at(draft.vertices, v).point
      ends_at[v] = {
        vertices: (p, q),
        across: draft.edge({
          curve: Spline(knots~, points~),
          nurbs: None,
          interval: (0.0, 1.0),
          ends: (p, q),
          tolerance,
        }),
        slant: Some(slant),
        face: Some(stop.face),
        on_face: match stop.wall {
          None => None
          Some(wall) => Some(wall.trace(stop.domain, place, old, turning=true))
        },
        parts: [],
      }
      let past = r.wedge(rib, s0, stop.off)
      own += if j == 0 { -past } else { past }
    }
    volume += own * sign
  }
  // the rails
  let rails : Array[(Int32, Int32)] = []
  for k, r in rolls {
    let rib = at(ribs, k)
    let (a, b) = at(draft.edges, r.edge).ends
    guard (ends_at.get(a), ends_at.get(b)) is (Some(a), Some(b)) else {
      raise Broken("a chain without its ends")
    }
    let reach = (x : Double) => {
      let stop = (e : CanalEnd, s : Double) => {
        match e.slant {
          Some(f) => f(x)
          None => s
        }
      }
      (stop(a, at(turns, k).0), stop(b, at(turns, k).1))
    }
    let rail = (points : Array[@values.Vec3], r : (Double, Double), ends) => {
      guard r.1 - r.0 > 1.0e-6 else { raise too_large() }
      draft.edge({
        curve: clipped(Spline(knots=rib.knots, points~), r.0, r.1),
        nurbs: None,
        interval: r,
        ends,
        tolerance,
      })
    }
    rails.push(
      (
        rail(rib.p, reach(0.0), (a.vertices.0, b.vertices.0)),
        rail(rib.q, reach(1.0), (a.vertices.1, b.vertices.1)),
      ),
    )
  }
  // the old faces
  let beside : Array[Int32] = []
  for i, f in draft.faces.copy() {
    let mut changed = false
    let loops = f.loops.map(l => {
      let out : Array[DUse] = []
      for q in l {
        if place_of(rolls, r => r.edge == q.edge) is Some(k) {
          changed = true
          let r = at(rolls, k)
          let first = r.faces.0 == i
          let edge = if first { at(rails, k).0 } else { at(rails, k).1 }
          let e = at(draft.edges, edge)
          let laid = (if first { r.a } else { r.b }).in_domain(
            r.laid(first, e),
            e.interval,
          )
          out.push({
            edge,
            forward: q.forward,
            pcurve: if f.surface is Plane(..) {
              laid
            } else {
              recut(laid, e.interval)
            },
          })
        } else if trimmed.contains(q.edge) {
          changed = true
          let e = at(draft.edges, q.edge)
          out.push({ ..q, pcurve: f.recut_use(q.pcurve, e, short=true), })
        } else {
          out.push(q)
        }
      }
      // the edges across the ends on this face
      let whole : Array[DUse] = []
      for p, q in out {
        whole.push(q)
        let from = q.end(draft)
        let to = at(out, (p + 1) % out.length()).start(draft)
        for end in ends_at.values() {
          guard end.face == Some(i) && from != to else { continue }
          let forward = end.vertices == (from, to)
          if forward || end.vertices == (to, from) {
            changed = true
            whole.push({
              edge: end.across,
              forward,
              pcurve: match end.on_face {
                Some(c) => c
                None => plane_pcurve(f.surface, at(draft.edges, end.across))
              },
            })
          }
        }
      }
      whole
    })
    if changed {
      check_loops_apart(loops)
      beside.push(i)
      let made : DFace = { ..f, loops, }
      draft.faces[i] = if f.surface is Plane(..) {
        made
      } else if f.nurbs is None &&
        f.surface is (Spline(..) | RationalSpline(..)) {
        // (a spline that is the surface itself doesn't grow: only a fit's own error is let past)
        let ((a0, a1), (b0, b1)) = around(loops)
        let ((u0, u1), (v0, v1)) = f.domain
        let past = (a : Double, b : Double, r0 : Double, r1 : Double) => {
          fmax(r0 - a, b - r1) > 1.0e-8 * (r1 - r0)
        }
        if past(a0, a1, u0, u1) || past(b0, b1, v0, v1) {
          raise NotCovered("a curved face that has to grow")
        }
        made
      } else {
        made.reaching()
      }
    }
  }
  // the round's own faces
  for k, r in rolls {
    let rib = at(ribs, k)
    let turn = at(turns, k)
    let (on_a, on_b) = at(rails, k)
    let (a, b) = at(draft.edges, r.edge).ends
    guard (ends_at.get(a), ends_at.get(b)) is (Some(start), Some(end)) else {
      raise Broken("a chain without its ends")
    }
    let half = 0.5 * (turn.0 + turn.1)
    let middle = r.station(half)
    let (_, along) = curve_at(Spline(knots=rib.knots, points=rib.e), half)
    let chord = middle.p.scale(0.5) + middle.q.scale(0.5)
    let out = if r.convex { middle.e - chord } else { chord - middle.e }
    let from_a = along.cross(middle.q - middle.p).dot(out) > 0.0
    let x_of = (x : Double) => if from_a { x } else { 1.0 - x }
    let net : Array[Array[@geom.HPoint]] = []
    for i in 0..<rib.p.length() {
      let m = at(rib.m, i)
      let mid : @geom.HPoint = { x: m.x, y: m.y, z: m.z, w: at(rib.w, i).x, }
      let line = [weighted(at(rib.p, i), 1.0), mid, weighted(at(rib.q, i), 1.0)]
      net.push(if from_a { line } else { line.rev() })
    }
    let rail = (edge : Int32, x : Double, forward : Bool) => {
      let r = at(draft.edges, edge).interval
      let use_ : DUse = {
        edge,
        forward,
        pcurve: straight2(r, v2(r.0, x_of(x)), v2(r.1, x_of(x))),
      }
      use_
    }
    let across = (end : CanalEnd, last : Bool) => {
      let use_ : DUse = {
        edge: end.across,
        forward: last == from_a,
        pcurve: match end.slant {
          None => {
            let s = if last { turn.1 } else { turn.0 }
            straight2((0.0, 1.0), v2(s, x_of(0.0)), v2(s, x_of(1.0)))
          }
          Some(slant) => {
            let (knots, points) = fitted(x => v3(slant(x), x_of(x), 0.0))
            Spline(knots~, points=points.map(p => v2(p.x, p.y)))
          }
        },
      }
      use_
    }
    let one = rail(on_a, 0.0, from_a)
    let two = rail(on_b, 1.0, !from_a)
    let (first, last) = (across(start, false), across(end, true))
    let (edge, _, pick) = at(chain, k)
    draft.faces.push({
      surface: RationalSpline(
        u_knots=rib.knots,
        v_knots=[0.0, 0.0, 0.0, 1.0, 1.0, 1.0],
        homogeneous=net,
      ),
      nurbs: None,
      domain: ((0.0, 1.0), (0.0, 1.0)),
      loops: [
        if from_a {
          [one, last, two, first]
        } else {
          [two, last, one, first]
        },
      ],
      forward: true,
      from: Blend(edge=was.get(edge).unwrap_or(edge), pick~),
    })
  }
  draft.check_clear([rolling_taken(rolls, beside)])
  let expected = if at(rolls, 0).convex {
    before - volume
  } else {
    before + volume
  }
  draft.checked(v => (v - expected).abs() <= 1.0e-9 * before.abs(), warning~)
}
