// Not a port (see error.mbt): each face cut along the arcs drawn in it, by walking its
// boundary and its arcs in space: at each vertex the walk takes the arc that keeps the
// region on its left, seen from the face's natural normal.

///|
/// One use of an arc by a face. `angle` are the chart angles at the arc's middle, NaN when
/// it isn't known (an arc inside the face, on the seam's either side).
priv struct Half {
  arc : Int32
  forward : Bool
  angle : @values.Vec2
  /// Whether it comes from the face's own boundary.
  bound : Bool
  /// The operand's edge it is a piece of, -1 for an arc drawn in the face.
  edge : Int32
  /// Which copy of the arc it runs on, where more than two faces meet along it.
  copy : Int32
}

///|
/// Which side of the other body a part of a face lies on.
#derive(Eq)
priv enum Side {
  Unknown
  Inside
  Outside
  /// On its boundary, with the material on the same side or on the other.
  Same
  Opposite
}

///|
/// A part of a face: its outer loop first.
priv struct Part {
  face : Int32
  loops : Array[Array[Half]]
  mut side : Side
  mut samples : Array[(@values.Vec3, Double)]?
}

///|
/// How an arc leaves a vertex: its angle about the normal.
priv struct Leave {
  half : Int32
  angle : Double
}

///|
/// The frame a face's turns are measured in at a vertex.
fn turn_frame(
  s : Srf,
  sign : Double,
  p : @values.Vec3,
) -> (@values.Vec3, @values.Vec3) {
  let n = match s {
    Cone(a, k~, ..) if !(a.turn(p) is Some((rho, _)) && rho > 1.0e-7) =>
      // the apex, seen along the axis
      a.z.scale(if k > 0.0 { -sign } else { sign })
    Cap(w) if w.foot(p).x <= 1.0e-7 => w.a.z.scale(sign)
    Spun(w) if w.foot(p).rho <= 1.0e-7 =>
      w.a.z.scale(if w.foot(p).n.dot(w.a.z) < 0.0 { -sign } else { sign })
    _ => s.grad(p).scale(sign)
  }
  let x = unit_or_z(n.any_perp())
  (x, n.cross(x))
}

///|
/// The direction, about the frame, in which the arc leaves its start (or its end,
/// backwards).
fn Arc::leave(
  self : Arc,
  from_start : Bool,
  x : @values.Vec3,
  y : @values.Vec3,
) -> Double {
  let (_, d, _) = self.crv.ders(if from_start { self.t0 } else { self.t1 })
  let d = if from_start { d } else { -d }
  @det.atan2(d.dot(y), d.dot(x))
}

///|
/// Angles nearer than this are the same direction; how the arcs part farther on decides
/// then. (Where two curves only touch, the vertex is known along them to no better than the
/// root of the tolerance, and so are their directions there.)
const SAME_WAY : Double = 1.0e-3

///|
/// Which of two arcs that leave a vertex the same way (at `angle`) turns off farther to the
/// left: positive when `a` does, 0 when they don't part. An arc may start beside its vertex, by
/// the tolerance: they have parted where they are farther apart than they started.
fn parting(
  a : Arc,
  a_start : Bool,
  b : Arc,
  b_start : Bool,
  angle : Double,
  x : @values.Vec3,
  y : @values.Vec3,
) -> Double {
  let (s, c) = @det.sin_cos(angle)
  let left = along(y.scale(c), -s, x)
  let ahead = along(x.scale(c), s, y)
  // how far to the left the point a length on is, the length being told straight ahead: along
  // the curves it differs by more than two that bend alike part
  let step = (q : Arc, start : Bool, l : Double) => {
    let t = if start { q.t0 } else { q.t1 }
    let (p, d, _) = q.crv.ders(t)
    let to = if start { q.t1 } else { q.t0 }
    let most = 0.5 * (to - t).abs()
    let at = (dt : Double) => q.crv.at(if start { t + dt } else { t - dt })
    let mut dt = dmin(l / d.len(), most)
    if l > 0.0 {
      for _ in 0..<12 {
        let on = (at(dt) - p).dot(ahead)
        if !(on > 0.2 * l) {
          break
        }
        let next = dmin(dt * l / on, most)
        let still = (next - dt).abs() <= 1.0e-14 * most
        dt = next
        if still {
          break
        }
      }
    }
    at(dt).dot(left)
  }
  let reach = dmin(a.box.diagonal(), b.box.diagonal())
  let apart = 3.0 * (step(a, a_start, 0.0) - step(b, b_start, 0.0)).abs()
  // (a traced curve tells no more than it is good for)
  let traced = a.crv is Spline(_) || b.crv is Spline(_)
  let sure = dmax(if traced { 1.0e-6 } else { 1.0e-7 * reach }, apart)
  let mut gap = 0.0
  for f in [0.003, 0.01, 0.03, 0.1, 0.3, 0.6] {
    gap = step(a, a_start, f * reach) - step(b, b_start, f * reach)
    if gap.abs() > sure {
      return gap
    }
  }
  if gap.abs() > dmax(if traced { 2.0e-7 } else { 1.0e-9 * reach }, apart) {
    gap
  } else {
    0.0
  }
}

///|
/// Walks the half arcs into loops.
fn Work::walk(
  self : Work,
  f : Fac,
  halves : Array[Half],
) -> Array[Array[Half]] raise BooleanError {
  // the halves leaving each vertex
  let out : Map[Int32, Array[Leave]] = Map([])
  let frames : Map[Int32, (@values.Vec3, @values.Vec3)] = Map([])
  let from = (h : Half) => {
    let a = self.arcs[h.arc]
    if h.forward {
      a.v0
    } else {
      a.v1
    }
  }
  let to = (h : Half) => {
    let a = self.arcs[h.arc]
    if h.forward {
      a.v1
    } else {
      a.v0
    }
  }
  let count : Map[Int32, Int32] = Map([])
  for h in halves {
    count[from(h)] = count.get_or_default(from(h), 0) + 1
  }
  for i, h in halves {
    let v = from(h)
    let leave = if count.get_or_default(v, 0) < 2 {
      // no choice there
      { half: i, angle: 0.0, }
    } else {
      let (x, y) = frames.get_or_init(v, () => {
        turn_frame(f.srf, f.sign, self.verts[v])
      })
      { half: i, angle: self.arcs[h.arc].leave(h.forward, x, y), }
    }
    match out.get(v) {
      Some(l) => l.push(leave)
      None => out[v] = [leave]
    }
  }
  let next = Array::make(halves.length(), -1)
  let taken = Array::make(halves.length(), false)
  for i, h in halves {
    let v = to(h)
    guard out.get(v) is Some(l) else {
      raise Ambiguous(
        "the cuts of face \{f.idx} don't close near \{show_point(self.verts[v])}",
      )
    }
    let mut best = -1
    if l.length() == 1 {
      best = l[0].half
    } else {
      guard frames.get(v) is Some((x, y)) else { continue }
      let arc = self.arcs[h.arc]
      let back = arc.leave(!h.forward, x, y)
      let mut least = inf
      for c in l {
        let k = halves[c.half]
        let twin = k.arc == h.arc && k.forward != h.forward
        // clockwise from the way back
        let mut turn = back - c.angle
        while turn < 0.0 {
          turn += TAU
        }
        while turn >= TAU {
          turn -= TAU
        }
        let part = (g : Half, start : Bool) => {
          let gap = parting(
            self.arcs[g.arc],
            start,
            self.arcs[k.arc],
            k.forward,
            c.angle,
            x,
            y,
          )
          if gap == 0.0 {
            raise Ambiguous(
              "two edges of face \{f.idx} run together from \{show_point(self.verts[v])}",
            )
          }
          gap
        }
        if twin {
          turn = TAU + 1.0
        } else if turn < SAME_WAY || TAU - turn < SAME_WAY {
          turn = if part(h, !h.forward) > 0.0 { 0.0 } else { TAU }
        }
        if best < 0 || turn < least - SAME_WAY {
          least = turn
          best = c.half
        } else if turn < least + SAME_WAY {
          // the one farther left comes first
          let other = halves[best]
          if part(other, other.forward) < 0.0 {
            least = turn
            best = c.half
          }
        }
      }
    }
    if best < 0 || taken[best] {
      raise Ambiguous(
        "the cuts of face \{f.idx} cross near \{show_point(self.verts[v])}",
      )
    }
    taken[best] = true
    next[i] = best
  }
  let loops = []
  let done = Array::make(halves.length(), false)
  for i in 0..<halves.length() {
    if done[i] {
      continue
    }
    let loop_ = []
    let mut k = i
    while !done[k] {
      done[k] = true
      loop_.push(halves[k])
      k = next[k]
    }
    loops.push(loop_)
  }
  loops
}

///|
fn Work::strands(self : Work, l : Array[Half]) -> Array[Strand] {
  l.map(h => {
    let a = self.arcs[h.arc]
    { crv: a.crv, t0: a.t0, t1: a.t1, forward: h.forward, angle: h.angle, }
  })
}

///|
/// The loop in the chart, moved by whole turns into the angles its face runs over.
fn Work::loop_chart(self : Work, f : Fac, l : Array[Half]) -> Array[Seg] {
  let path = loop_path(f.srf, f.sign, self.strands(l), f.middle)
  if !f.srf.turns() || path.is_empty() || l.iter().any(h => !h.angle.x.is_nan()) {
    return path
  }
  if f.winds() {
    // into the turn its first stretch lies in
    let s = path[0]
    let m = 0.5 * (s.ta + s.tb)
    let q = f.srf.angles_of(self.chart_in(f, s.crv.at(m)))
    let at = f.srf.angles_of((s.a + s.b).scale(0.5))
    let by : @values.Vec2 = { x: TAU * ((q.x - at.x) / TAU).round(), y: 0.0, }
    return path.map(s => {
      ..s,
      a: f.srf.turned(s.a, by),
      b: f.srf.turned(s.b, by),
    })
  }
  let mut sum = @values.vec2_zero
  for s in path {
    sum = sum + s.a
  }
  let th = f.srf.angles_of(sum.scale(1.0 / path.length().to_double()))
  let by : @values.Vec2 = {
    x: near_angle(th.x, f.middle.x) - th.x,
    y: near_angle(th.y, f.middle.y) - th.y,
  }
  if by.x.abs() < 1.0 && by.y.abs() < 1.0 {
    return path
  }
  path.map(s => { ..s, a: f.srf.turned(s.a, by), b: f.srf.turned(s.b, by), })
}

///|
/// Sorts a face's loops into regions, each an outer loop and the holes in it.
fn Work::regions(
  self : Work,
  f : Fac,
  loops : Array[Array[Half]],
) -> Array[Array[Array[Half]]] raise BooleanError {
  let outer = []
  let holes = []
  for l in loops {
    let path = self.loop_chart(f, l)
    let (area, turn) = path_area(path)
    let turn = f.srf.angles_of(turn)
    if f.srf.axis() is Some(a) &&
      (turn.x.abs() > PI || turn.y.abs() > PI) &&
      path[0].crv.at(path[0].ta) is p &&
      a.turn(p) is Some((rho, _)) &&
      rho > 1.0e-7 {
      raise NotCovered(
        "face \{f.idx} runs around its \{f.srf.name()} without a seam",
      )
    }
    if area * f.sign > 0.0 {
      outer.push((area.abs(), l, path, [l]))
    } else {
      holes.push((l, path))
    }
  }
  if outer.length() == 1 {
    for h in holes {
      outer[0].3.push(h.0)
    }
    return [outer[0].3]
  }
  for h in holes {
    let mut best = -1
    let mut least = inf
    // a point of the hole's edge itself: its chord's middle may lie past an edge beside it
    let s = h.1[0]
    let near = f.srf.angles_of((s.a + s.b).scale(0.5))
    let q = chart_at(f.srf, s.crv, 0.5 * (s.ta + s.tb), near, s.tb)
    for i, o in outer {
      // (a region on the other side of one of the hole's arcs lies in the hole)
      let beside = h.0.iter().any(x => o.1.iter().any(y => x.arc == y.arc))
      if o.0 < least && !beside && inside_path(f.srf, [o.2], q) {
        least = o.0
        best = i
      }
    }
    if best < 0 {
      raise Ambiguous("a cut of face \{f.idx} lies in no part of it")
    }
    outer[best].3.push(h.0)
  }
  outer.map(o => o.3)
}

///|
/// The face's own boundary in arcs.
fn Work::boundary(self : Work, f : Fac) -> Array[Array[Half]] {
  f.loops.map(l => {
    let out = []
    for u in l {
      let e = self.edges[u.edge]
      let n = e.pieces.length()
      for i in 0..<n {
        let (id, same, t0, t1) = e.pieces[if u.forward { i } else { n - 1 - i }]
        let angle = if f.srf.turns() {
          let g = f.rec.loops[u.loop_]
          let near = match g {
            Edges(edges~) if n > 1 =>
              f.map.angle_at(
                curve2_at(edges[u.position].pcurve, e.record(0.5 * (t0 + t1))),
              )
            _ => u.angle
          }
          f.srf.angles_of(f.srf.chart(self.arcs[id].middle(), near))
        } else {
          @values.vec2_zero
        }
        out.push({
          arc: id,
          forward: u.forward == same,
          angle,
          bound: true,
          edge: u.edge,
          copy: 0,
        })
      }
    }
    out
  })
}

///|
/// Whether the loops go along every arc as often one way as the other: on a plane such a
/// face encloses nothing, and those beside it meet along the arcs themselves.
fn runs_back(loops : Array[Array[Half]]) -> Bool {
  let sum : Map[Int32, Int32] = Map([])
  for l in loops {
    for h in l {
      sum[h.arc] = sum.get_or_default(h.arc, 0) +
        (if h.forward { 1 } else { -1 })
    }
  }
  !sum.is_empty() && sum.values().all(n => n == 0)
}

///|
/// Cuts every face.
fn Work::cut_up(self : Work) -> Array[Part] raise BooleanError {
  let parts = []
  for i, f in self.faces {
    let own = self.boundary(f)
    if f.srf is Plane(..) && runs_back(own) {
      continue
    }
    if f.drawn.is_empty() {
      parts.push({ face: i, loops: own, side: Unknown, samples: None, })
      continue
    }
    if !f.points.is_empty() {
      raise NotCovered("a cut across a face with a pole loop")
    }
    let halves = own.flatten()
    // arcs inside that end nowhere divide nothing
    let degree : Map[Int32, Int32] = Map([])
    let bump = (v : Int32, by : Int32) => {
      degree[v] = degree.get_or_default(v, 0) + by
    }
    for h in halves {
      bump(self.arcs[h.arc].v0, 1)
      bump(self.arcs[h.arc].v1, 1)
    }
    let mut drawn = f.drawn.filter(a => !halves.iter().any(h => h.arc == a))
    for a in drawn {
      bump(self.arcs[a].v0, 1)
      bump(self.arcs[a].v1, 1)
    }
    while true {
      let keep = []
      for a in drawn {
        let x = self.arcs[a]
        if degree.get_or_default(x.v0, 0) < 2 ||
          degree.get_or_default(x.v1, 0) < 2 {
          if x.src is Cut(_, _, _) {
            raise Ambiguous(
              "a crossing ends inside face \{f.idx} near \{show_point(x.middle())}",
            )
          }
          bump(x.v0, -1)
          bump(x.v1, -1)
        } else {
          keep.push(a)
        }
      }
      if keep.length() == drawn.length() {
        break
      }
      drawn = keep
    }
    for a in drawn {
      halves.push({
        arc: a,
        forward: true,
        angle: unknown,
        bound: false,
        edge: -1,
        copy: 0,
      })
      halves.push({
        arc: a,
        forward: false,
        angle: unknown,
        bound: false,
        edge: -1,
        copy: 0,
      })
    }
    let cut = self.regions(f, self.walk(f, halves))
    self.check_parts(f, own, cut)
    for loops in cut {
      parts.push({ face: i, loops, side: Unknown, samples: None, })
    }
  }
  parts
}

///|
/// Points well inside the part and how far each is from its boundary, the farthest first.
fn Work::samples(self : Work, p : Part) -> Array[(@values.Vec3, Double)] {
  if p.samples is Some(s) {
    return s
  }
  let f = self.faces[p.face]
  let out = if f.srf is Other(_) {
    // any point of its boundary will do: it meets nothing
    p.loops.flatten().map(h => (self.arcs[h.arc].middle(), 1.0))
  } else {
    inner_points(f.srf, p.loops.map(l => self.loop_chart(f, l))).map(x => {
      (f.srf.lift(x.0), x.1)
    })
  }
  p.samples = Some(out)
  out
}
