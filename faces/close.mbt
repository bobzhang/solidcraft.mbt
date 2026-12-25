// New in this port, not ported: closing the gap that deleted faces leave, by running the
// faces round it on along their own surfaces. The original does this in several ways
// (crates/kernel-solidcore/src/delete_face.rs: a corner solve for flat neighbours, the removal
// of rounds, ring grooves, a general extension of the neighbours); here one search does it.
//
// The gap is a ring of faces, each two neighbours of it meeting in an edge that ends at the
// gap (a spoke). The spokes run on, away from where they end. Where two spokes either side of
// a face meet, the face between them ends there and a new spoke goes on between its
// neighbours; where the faces either side of one are on the same surface, they join across
// it. The search tries the nearest meetings first, and takes the first closing that leaves a
// sound body.

///|
/// A face at the gap: the last step of its loop before the gap and the first one after it,
/// and the new steps made so far on either end.
priv struct Side {
  face : Int32
  /// Both -1 where the whole loop is at the gap.
  into : Int32
  out : Int32
  after : Array[Step]
  before : Array[Step]
  /// The edges at the gap, in the loop's order.
  arc : Array[Int32]
}

///|
/// The edge between a side and the next.
priv struct Spoke {
  tip : Int32
  ways : Array[Way]
}

///|
priv struct Ring {
  sides : Array[Side]
  /// Spoke `i` lies between sides `i` and `i + 1`; none for one side without an end.
  spokes : Array[Spoke]
}

///|
/// What is to be done to the body.
priv struct Plan {
  points : Array[@values.Vec3]
  edges : Array[(Curved, Int32, Int32)]
  links : Array[(Int32, Int32, Array[Step], Int32)]
  /// New loops.
  loops : Array[(Int32, Array[Step])]
  /// Faces that become one.
  joins : Array[(Int32, Int32)]
  /// Corners that fall together.
  same : Array[(Int32, Int32)]
}

///|
fn Plan::new() -> Plan {
  { points: [], edges: [], links: [], loops: [], joins: [], same: [], }
}

///|
fn Plan::copy(self : Plan) -> Plan {
  {
    points: self.points.copy(),
    edges: self.edges.copy(),
    links: self.links.copy(),
    loops: self.loops.copy(),
    joins: self.joins.copy(),
    same: self.same.copy(),
  }
}

///|
/// The body, the faces that go and the count of tries left.
priv struct Closing {
  model : Model
  walks : Walks
  gone : Array[Int32]
  mut tries : Int32
}

///|
fn Closing::sup(self : Closing, s : Side) -> Sup raise FacesError {
  self.model.face(s.face).sup
}

///|
fn Closing::point(
  self : Closing,
  p : Plan,
  v : Int32,
) -> @values.Vec3 raise FacesError {
  let n = self.model.vertices.length()
  if v < n {
    self.model.point(v)
  } else {
    at(p.points, v - n)
  }
}

///|
fn Closing::add_point(self : Closing, p : Plan, q : @values.Vec3) -> Int32 {
  p.points.push(q)
  self.model.vertices.length() + p.points.length() - 1
}

///|
fn Closing::add_edge(
  self : Closing,
  p : Plan,
  c : Curved,
  a : Int32,
  b : Int32,
) -> Int32 {
  p.edges.push((c, a, b))
  self.model.edges.length() + p.edges.length() - 1
}

///|
/// The stretch of a spoke from its tip to a corner, as steps towards the corner.
fn Closing::stretch(
  self : Closing,
  p : Plan,
  way : Way,
  tip : Int32,
  corner : Int32,
) -> Array[Step] raise FacesError {
  if tip == corner {
    return []
  }
  match way.to(self.point(p, corner), self.model.size) {
    Some(path) => [{ edge: self.add_edge(p, path, tip, corner), way: true, }]
    None => {
      p.same.push((tip, corner))
      []
    }
  }
}

///|
fn back(steps : Array[Step]) -> Array[Step] {
  let out = steps.map(s => ({ edge: s.edge, way: !s.way, } : Step))
  out.rev_in_place()
  out
}

///|
/// The rings of faces round the gap, one for each way round it.
fn Closing::rings(self : Closing) -> Array[Ring] raise FacesError {
  let w = self.walks
  let at_gap = (n : Int32) => {
    let node = at(w.nodes, n)
    !self.gone.contains(node.face) &&
    (match w.across(n) {
      Some(m) => self.gone.contains(at(w.nodes, m).face)
      None => false
    })
  }
  let done : Map[Int32, Bool] = Map([])
  let rings = []
  for s in 0..<w.nodes.length() {
    if done.contains(s) || !at_gap(s) {
      continue
    }
    // back to the start of its stretch
    let prev = (n : Int32) => {
      let mut k = n
      while at(w.nodes, k).next != n {
        k = at(w.nodes, k).next
      }
      k
    }
    let mut first = s
    let mut into = prev(first)
    while into != s && at_gap(into) {
      first = into
      into = prev(first)
    }
    if at_gap(into) {
      // the whole loop
      let arc = []
      let mut k = s
      while !done.contains(k) {
        done[k] = true
        arc.push(k)
        k = at(w.nodes, k).next
      }
      rings.push({
        sides: [
          {
            face: at(w.nodes, s).face,
            into: -1,
            out: -1,
            after: [],
            before: [],
            arc,
          },
        ],
        spokes: [],
      })
      continue
    }
    let sides = []
    let spokes : Array[Spoke] = []
    let start = into
    let mut into = into
    while true {
      let face = at(w.nodes, into).face
      let arc = []
      let mut k = at(w.nodes, into).next
      while at_gap(k) {
        done[k] = true
        arc.push(k)
        k = at(w.nodes, k).next
      }
      sides.push(({ face, into, out: k, after: [], before: [], arc, } : Side))
      guard w.across(k) is Some(over) else {
        raise Unsupported("a gap at the open edge of a sheet")
      }
      let node = at(w.nodes, k)
      let edge = self.model.edge(node.use_.edge)
      let tip = if node.way { edge.ends.0 } else { edge.ends.1 }
      let way = Way::past(
        edge.path,
        !node.way,
        self.model.face(face).sup,
        self.model.face(at(w.nodes, over).face).sup,
      )
      spokes.push({ tip, ways: [way], })
      into = over
      if into == start {
        break
      }
      if sides.length() > 400 {
        raise Broken("a gap without an end")
      }
    }
    rings.push({ sides, spokes, })
  }
  rings
}

///|
/// Tries closings of one ring; `accept` is given each until it takes one.
fn Closing::close(
  self : Closing,
  g : Ring,
  p : Plan,
  accept : (Plan) -> Bool raise FacesError,
) -> Bool raise FacesError {
  self.tries = self.tries - 1
  if self.tries < 0 {
    return false
  }
  let scale = self.model.size
  let near = 1.0e-6 * fmax(scale, 1.0)
  let n = g.sides.length()
  if n == 1 {
    let s = g.sides[0]
    if g.spokes.is_empty() {
      return self.can_drop(s) && accept(p)
    }
    // round a cone to its tip
    guard self.sup(s) is Cone(apex, _, _) else { return false }
    for way in g.spokes[0].ways {
      guard way is Ray(o, d) else { continue }
      let t = (apex - o).dot(d)
      if t <= near || (o + d.scale(t) - apex).len() > near {
        continue
      }
      let p = p.copy()
      let tip = self.add_point(p, apex)
      let e = self.stretch(p, way, g.spokes[0].tip, tip)
      p.links.push(
        (s.face, s.into, [..s.after, ..e, ..back(e), ..s.before], s.out),
      )
      if accept(p) {
        return true
      }
    }
    return false
  }
  if n == 2 {
    let a = g.spokes[0]
    let b = g.spokes[1]
    for way in a.ways {
      guard self.along(p, way, a, b) else { continue }
      let p = p.copy()
      let e = self.stretch(p, way, a.tip, b.tip)
      let s = g.sides[1]
      p.links.push((s.face, s.into, [..s.after, ..e, ..s.before], s.out))
      let s = g.sides[0]
      p.links.push((s.face, s.into, [..s.after, ..back(e), ..s.before], s.out))
      if accept(p) {
        return true
      }
    }
    return false
  }
  // the possible steps, nearest first
  let moves : Array[(Double, () -> Bool raise FacesError)] = []
  for i in 0..<n {
    let h = (i + n - 1) % n
    let j = (i + 1) % n
    let prev = g.sides[h]
    let side = g.sides[i]
    let next = g.sides[j]
    let a = g.spokes[h]
    let b = g.spokes[i]
    let sp = self.sup(prev)
    let sn = self.sup(next)
    let pa = self.point(p, a.tip)
    let pb = self.point(p, b.tip)
    if self.one_surface(prev.face, next.face, pa) {
      if n == 3 {
        continue
      }
      for way in a.ways {
        guard self.along(p, way, a, b) else { continue }
        moves.push(
          (
            -1.0 / ((pa - pb).len() + near),
            () => {
              let p = p.copy()
              let e = self.stretch(p, way, a.tip, b.tip)
              p.links.push(
                (
                  side.face,
                  side.into,
                  [..side.after, ..e, ..side.before],
                  side.out,
                ),
              )
              p.links.push(
                (
                  prev.face,
                  next.into,
                  [..next.after, ..back(e), ..prev.before],
                  prev.out,
                ),
              )
              if prev.face != next.face {
                p.joins.push((prev.face, next.face))
              }
              let merged : Side = {
                face: prev.face,
                into: prev.into,
                after: prev.after,
                out: next.out,
                before: next.before,
                arc: [],
              }
              let sides = []
              let spokes = []
              // from the merged side on round
              sides.push(merged)
              spokes.push(g.spokes[j])
              for k in 2..<(n - 1) {
                sides.push(g.sides[(i + k) % n])
                spokes.push(g.spokes[(i + k) % n])
              }
              self.close({ sides, spokes, }, p, accept)
            },
          ),
        )
      }
      continue
    }
    for wa in a.ways {
      let hits = wa.hits(sn, scale, 0.0)
      if side.face == next.face {
        // a seam between: where it meets the face before
        for wb in b.ways {
          for x in wb.hits(sp, scale, 0.0) {
            if ahead(wa, x.1, near) {
              hits.push(((x.1 - pa).len(), x.1))
            }
          }
        }
      }
      for c, hit in hits {
        if c >= 2 {
          break
        }
        let q = hit.1
        for wb in b.ways {
          guard (prev.face == side.face && ahead(wb, q, near)) ||
            wb.hits(sp, scale, 0.0).iter().any(x => (x.1 - q).len() <= near) else {
            continue
          }
          let far = hit.0 + (q - pb).len()
          moves.push(
            (
              far,
              () => {
                let p = p.copy()
                // a corner already there is used again
                let corner = if (q - pa).len() <= near {
                  a.tip
                } else if (q - pb).len() <= near {
                  b.tip
                } else {
                  self.add_point(p, q)
                }
                let ea = self.stretch(p, wa, a.tip, corner)
                let eb = self.stretch(p, wb, b.tip, corner)
                p.links.push(
                  (
                    side.face,
                    side.into,
                    [..side.after, ..ea, ..back(eb), ..side.before],
                    side.out,
                  ),
                )
                let prev : Side = {
                  ..prev,
                  before: [..back(ea), ..prev.before],
                }
                let next : Side = { ..next, after: [..next.after, ..eb], }
                if n == 3 {
                  let c = g.spokes[j]
                  for wc in c.ways {
                    if (self.point(p, c.tip) - q).len() > near &&
                      !((side.face == next.face || side.face == prev.face) &&
                      ahead(wc, q, near)) &&
                      !wc
                      .hits(self.sup(side), scale, 0.0)
                      .iter()
                      .any(x => (x.1 - q).len() <= near) {
                      continue
                    }
                    let p = p.copy()
                    let ec = self.stretch(p, wc, c.tip, corner)
                    p.links.push(
                      (
                        next.face,
                        next.into,
                        [..next.after, ..back(ec), ..next.before],
                        next.out,
                      ),
                    )
                    p.links.push(
                      (
                        prev.face,
                        prev.into,
                        [..prev.after, ..ec, ..prev.before],
                        prev.out,
                      ),
                    )
                    if accept(p) {
                      return true
                    }
                  }
                  return false
                }
                let ways = ways_from(sp, sn, q, near)
                let sides = [prev, next]
                let spokes = [({ tip: corner, ways, } : Spoke), g.spokes[j]]
                for k in 2..<(n - 1) {
                  sides.push(g.sides[(i + k) % n])
                  spokes.push(g.spokes[(i + k) % n])
                }
                self.close({ sides, spokes, }, p, accept)
              },
            ),
          )
        }
      }
    }
  }
  moves.sort_by((a, b) => a.0.compare(b.0))
  for m in moves {
    if (m.1)() {
      return true
    }
  }
  false
}

///|
/// Whether a point lies on a way, ahead of its start.
fn ahead(way : Way, q : @values.Vec3, near : Double) -> Bool {
  match way {
    Ray(o, d) => {
      let t = (q - o).dot(d)
      t > 0.0 && (q - o - d.scale(t)).len() <= near
    }
    Turn(c, _, _) => (c.at(c.angle(q)) - q).len() <= near
    March(s, t, o, d) =>
      s.dist(q).abs() <= near && t.dist(q).abs() <= near && (q - o).dot(d) > 0.0
  }
}

///|
/// Whether a way from one spoke's tip runs into the other's, the two facing each other.
fn Closing::along(
  self : Closing,
  p : Plan,
  way : Way,
  a : Spoke,
  b : Spoke,
) -> Bool raise FacesError {
  let near = 1.0e-6 * fmax(self.model.size, 1.0)
  let q = self.point(p, b.tip)
  if (q - self.point(p, a.tip)).len() <= near {
    return true
  }
  if !ahead(way, q, near) {
    return false
  }
  b.ways
  .iter()
  .any(w => {
    ahead(w, self.point(p, a.tip), near) &&
    (match (way, w) {
      (Ray(_, d), Ray(_, e)) => d.dot(e) < 0.0
      (Turn(c, _, x), Turn(e, _, y)) =>
        c.x.cross(c.y).dot(e.x.cross(e.y)) * x * y < 0.0
      _ => true
    })
  })
}

///|
/// Whether two faces are on one surface, facing the same way.
fn Closing::one_surface(
  self : Closing,
  a : Int32,
  b : Int32,
  p : @values.Vec3,
) -> Bool raise FacesError {
  if a == b {
    return true
  }
  let f = self.model.face(a)
  let g = self.model.face(b)
  guard f.sup.same(g.sup, p, self.model.size, 1.0e-6) else { return false }
  f.sup.grad(p).dot(g.sup.grad(p)) * f.outward() * g.outward() > 0.0
}

///|
/// Whether the face may lose the loop: an opening of it, not its own rim.
fn Closing::can_drop(self : Closing, s : Side) -> Bool raise FacesError {
  let f = self.model.face(s.face)
  let l = s.arc.map(k => at(self.walks.nodes, k).use_)
  let l = if f.out { l } else { l.rev() }
  match f.sup {
    Plane(_, _) => self.model.loop_area(f, l) < 0.0
    Other(_) => false
    sup => {
      if f.loops.length() < 2 {
        return false
      }
      let c = Chart::of(sup, f.surface)
      let mut near = v2(0.0, 0.0)
      let mut first : @values.Vec2? = None
      for u in l {
        let path = self.model.edge(u.edge).path
        for i in 0..<=SPOTS {
          let t = i.to_double() / SPOTS.to_double()
          let (q, whole) = c.at(
            path.at(if u.forward { t } else { 1.0 - t }).0,
            near,
          )
          if whole {
            if first is None {
              first = Some(q)
            }
            near = q
          }
        }
      }
      guard first is Some(a) else { return false }
      (near.x - a.x).abs() < 1.0 && (near.y - a.y).abs() < 1.0
    }
  }
}

///|
/// Where a side's edges at the gap go, as one path the way its loop goes.
fn Closing::guide(self : Closing, s : Side) -> Curved? raise FacesError {
  let mut whole : Curved? = None
  for k in s.arc {
    let node = at(self.walks.nodes, k)
    let path = self.model.edge(node.use_.edge).path
    let path = if node.way { path } else { path.reversed() }
    whole = match whole {
      None => Some(path)
      Some(w) =>
        match one_path(w, path, None, self.model.size) {
          Some(x) => Some(x)
          None => return None
        }
    }
  }
  whole
}

///|
/// Closes a gap round which one face lies all the way on one side (`g`) by running the faces
/// on its other side into that face, as deleting the round or chamfer round a top does.
fn Closing::close_band(
  self : Closing,
  one : Ring,
  many : Ring,
  p : Plan,
  accept : (Plan) -> Bool raise FacesError,
) -> Bool raise FacesError {
  let scale = self.model.size
  let near = 1.0e-6 * fmax(scale, 1.0)
  let p = p.copy()
  let g = one.sides[0]
  let sup = self.sup(g)
  let n = many.sides.length()
  if n == 1 &&
    self.guide(g) is Some(rim) &&
    self.one_surface(g.face, many.sides[0].face, rim.at(0.0).0) {
    return self.fuse(one, many, p, accept)
  }
  if many.spokes.is_empty() {
    // neither has an edge that goes on
    let other = self.sup(many.sides[0])
    guard meet(sup, other) is Some([Round(c)]) else { return false }
    guard one.spokes.is_empty() else { return false }
    guard self.guide(many.sides[0]) is Some(guide) else { return false }
    let q = c.at(c.angle(guide.at(0.0).0))
    let v = self.add_point(p, q)
    guard joined(other, sup, q, q, true, guide, scale) is Some(path) else {
      return false
    }
    let e = self.add_edge(p, path, v, v)
    p.loops.push((many.sides[0].face, [{ edge: e, way: true, }]))
    p.loops.push((g.face, [{ edge: e, way: false, }]))
    return accept(p)
  }
  // where each spoke meets the face
  let corners = []
  let stretches = []
  for s in many.spokes {
    let mut found : (Int32, Array[Step])? = None
    for way in s.ways {
      if way.hits(sup, scale, 0.0) is [hit, ..] {
        let v = if hit.0 <= near { s.tip } else { self.add_point(p, hit.1) }
        found = Some((v, self.stretch(p, way, s.tip, v)))
        break
      }
    }
    guard found is Some((v, e)) else { return false }
    corners.push(v)
    stretches.push(e)
  }
  // the other face's own seam
  let mut split : (Int32, Array[Step])? = None
  if one.spokes is [s] {
    guard n == 1 else { return false }
    for way in s.ways {
      if way.hits(self.sup(many.sides[0]), scale, 0.0) is [hit, ..] {
        let v = if (hit.1 - self.point(p, corners[0])).len() <= near {
          corners[0]
        } else {
          self.add_point(p, hit.1)
        }
        split = Some((v, self.stretch(p, way, s.tip, v)))
        break
      }
    }
    if split is None {
      return false
    }
  }
  let loop_ : Array[Step] = []
  for i in 0..<n {
    let s = many.sides[i]
    let h = (i + n - 1) % n
    let a = corners[h]
    let b = corners[i]
    let own = self.sup(s)
    guard (match self.guide(s) {
        Some(x) => Some(x)
        None =>
          if own is Plane(_, _) && sup is Plane(_, _) {
            Some(line_path(self.point(p, a), self.point(p, b)))
          } else {
            None
          }
      })
      is Some(guide) else {
      return false
    }
    let pa = self.point(p, a)
    let pb = self.point(p, b)
    let edges : Array[Step] = if split is Some((c, _)) && c != a {
      // round from one seam to the other, and on
      guard joined(own, sup, pa, pa, true, guide, scale) is Some(whole) &&
        whole.shape is Arc(k, t0, _) else {
        return false
      }
      let mut t = k.angle(self.point(p, c))
      while t <= t0 {
        t = t + @values.TAU
      }
      let e = self.add_edge(p, turned_arc(k, t0, t), a, c)
      let f = self.add_edge(p, turned_arc(k, t, t0 + @values.TAU), c, a)
      [{ edge: e, way: true, }, { edge: f, way: true, }]
    } else {
      guard joined(own, sup, pa, pb, n == 1, guide, scale) is Some(path) else {
        return false
      }
      [{ edge: self.add_edge(p, path, a, b), way: true, }]
    }
    p.links.push(
      (
        s.face,
        s.into,
        [..s.after, ..stretches[h], ..edges, ..back(stretches[i]), ..s.before],
        s.out,
      ),
    )
    loop_.append(edges)
  }
  let loop_ = back(loop_)
  match split {
    None => p.loops.push((g.face, loop_))
    Some((c, e)) => {
      let loop_ = if c == corners[0] || loop_.length() < 2 {
        loop_
      } else {
        [loop_[1], loop_[0]]
      }
      p.links.push(
        (
          g.face,
          g.into,
          [..g.after, ..e, ..loop_, ..back(e), ..g.before],
          g.out,
        ),
      )
    }
  }
  accept(p)
}

///|
/// Closes a gap between two pieces of one surface, each round it all the way, like a groove
/// round a shaft: they become one face, and the seams of both one line.
fn Closing::fuse(
  self : Closing,
  one : Ring,
  other : Ring,
  p : Plan,
  accept : (Plan) -> Bool raise FacesError,
) -> Bool raise FacesError {
  let (g, h) = (one.sides[0], other.sides[0])
  match (one.spokes, other.spokes) {
    ([], []) => {
      p.joins.push((g.face, h.face))
      accept(p)
    }
    ([a], [b]) => {
      for way in a.ways {
        guard self.along(p, way, a, b) else { continue }
        let p = p.copy()
        let e = self.stretch(p, way, a.tip, b.tip)
        p.links.push((g.face, g.into, [..g.after, ..e, ..h.before], h.out))
        p.links.push(
          (g.face, h.into, [..h.after, ..back(e), ..g.before], g.out),
        )
        p.joins.push((g.face, h.face))
        if accept(p) {
          return true
        }
      }
      false
    }
    _ => false
  }
}

///|
/// The body with the plan carried out.
fn Closing::carry_out(self : Closing, p : Plan) -> Model raise FacesError {
  let m = self.model.copy()
  let w = m.walks()
  let nv = m.vertices.length()
  // corners that fall together
  let total = nv + p.points.length()
  let stands = Array::makei(total, i => i)
  let last = (v : Int32) => {
    let mut k = v
    while at(stands, k) != k {
      k = at(stands, k)
    }
    k
  }
  for s in p.same {
    let a = last(s.0)
    let b = last(s.1)
    if a != b {
      if a < b {
        stands[b] = a
      } else {
        stands[a] = b
      }
    }
  }
  for q in p.points {
    ignore(m.add_vertex(q))
  }
  for i, e in m.edges {
    let a = last(e.ends.0)
    let b = last(e.ends.1)
    if a != e.ends.0 || b != e.ends.1 {
      m.edges[i] = { ..e, ends: (a, b), }
    }
  }
  for e in p.edges {
    ignore(m.add_edge(e.0, last(e.1), last(e.2)))
  }
  let parent = Array::makei(m.faces.length(), i => i)
  let root = (f : Int32) => {
    let mut k = f
    while parent[k] != k {
      k = parent[k]
    }
    k
  }
  for j in p.joins {
    let a = root(j.0)
    let b = root(j.1)
    if a != b {
      let (a, b) = if a < b { (a, b) } else { (b, a) }
      parent[b] = a
    }
  }
  // the gap's edges go
  let changed : Array[Int32] = []
  let touch = (f : Int32) => {
    let f = root(f)
    if !changed.contains(f) {
      changed.push(f)
    }
  }
  let spots = []
  let spot = (e : Int32) => {
    let ends = m.edge(e).ends
    for v in [ends.0, ends.1] {
      if !spots.contains(v) {
        spots.push(v)
      }
    }
  }
  for k in 0..<w.nodes.length() {
    let node = w.nodes[k]
    let there = self.gone.contains(node.face)
    let over = match w.across(k) {
      Some(o) => self.gone.contains(at(w.nodes, o).face)
      None => false
    }
    if there || over {
      node.gone = true
      spot(node.use_.edge)
      if !there {
        touch(node.face)
      }
    }
  }
  for l in p.links {
    w.link(l.0, l.1, l.2, l.3)
    touch(l.0)
    for s in l.2 {
      spot(s.edge)
    }
  }
  for l in p.loops {
    let ids = l.1.map(s => w.add(l.0, s))
    for i, k in ids {
      at(w.nodes, k).next = ids[(i + 1) % ids.length()]
    }
    touch(l.0)
    for s in l.1 {
      spot(s.edge)
    }
  }
  for i in 0..<parent.length() {
    let r = root(i)
    if r != i {
      let a = m.face(r)
      let b = m.face(i)
      for x in b.from {
        if !a.from.contains(x) {
          a.from.push(x)
        }
      }
      a.from.sort()
      a.points.append(b.points)
      touch(r)
    }
  }
  m.rewalk(w, changed, root)
  for i in 0..<parent.length() {
    if root(i) != i || self.gone.contains(i) {
      m.faces[i] = None
    }
  }
  m.join_edges(spots)
  m.add_seams()
  m
}
