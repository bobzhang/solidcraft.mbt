// New in this port, not ported: a face opened by a shell where one wall beside it moves in and
// another out, as at the side of a notch. The hollow's outline then crosses the face's own. What
// the outline leaves of the face is its rim; what the outline takes beyond the face is the end of
// a wall and faces the other way.

///|
/// How a loop of the hollow lies to the opened face's own.
priv enum Lies {
  Within
  Around
  Across
}

///|
/// The face's loops, the second of them the hollow's outline run backwards, cut where they cross,
/// all along straight edges, and the faces they bound put in its place: the first where it was,
/// the others last.
fn Draft::parted(self : Draft, face : Int32) -> Draft raise DressError {
  let hard = () => NotCovered("an opened face whose walls move both in and out")
  let f = at(self.faces, face)
  guard f.loops is [ring, hole] else { raise hard() }
  let vertices = self.vertices.copy()
  let edges = self.edges.copy()
  // where each edge is cut: how far along it, and the new vertex
  let cuts : Map[Int32, Array[(Double, Int32)]] = Map([])
  for q in ring {
    for o in hole {
      let a = at(self.edges, q.edge)
      let b = at(self.edges, o.edge)
      guard a.curve is Line(start=p, end=p1) &&
        b.curve is Line(start=r, end=r1) &&
        a.nurbs is None &&
        b.nurbs is None else {
        raise hard()
      }
      let u = p1 - p
      let w = r1 - r
      let across = u.cross(w)
      let size = u.len() * w.len()
      let ends = (e : DEdge) => {
        (at(self.vertices, e.ends.0).point, at(self.vertices, e.ends.1).point)
      }
      if across.len() <= 1.0e-9 * size {
        // side by side: apart, or on one line without a point in common
        let (x, y) = ends(a)
        let (s, t) = ends(b)
        for z in [s, t] {
          guard to_segment(z, x, y) > 1.0e-6 else { raise hard() }
        }
        for z in [x, y] {
          guard to_segment(z, s, t) > 1.0e-6 else { raise hard() }
        }
        continue
      }
      let n = across.dot(across)
      let s = (r - p).cross(w).dot(across) / n
      let t = (r - p).cross(u).dot(across) / n
      let from = (e : DEdge, x : Double, long : Double) => {
        // how far inside the edge, in mm
        fmin(x - e.interval.0, e.interval.1 - x) * long
      }
      let i = from(a, s, u.len())
      let j = from(b, t, w.len())
      if i < -1.0e-6 || j < -1.0e-6 {
        continue
      }
      guard i > 1.0e-6 && j > 1.0e-6 else { raise hard() }
      let v = vertices.length()
      vertices.push({
        point: p + u.scale(s),
        tolerance: fmax(a.tolerance, b.tolerance),
      })
      for c in [(q.edge, s), (o.edge, t)] {
        let list = cuts.get(c.0).unwrap_or([])
        list.push((c.1, v))
        cuts[c.0] = list
      }
    }
  }
  guard !cuts.is_empty() else { raise hard() }
  // the pieces of each cut edge, along it
  let pieces : Map[Int32, Array[Int32]] = Map([])
  for id, list in cuts {
    list.sort_by((x, y) => x.0.compare(y.0))
    let e = at(self.edges, id)
    let out : Array[Int32] = []
    let mut from = (e.interval.0, e.ends.0)
    for c in [..list, (e.interval.1, e.ends.1)] {
      guard c.0 > from.0 else { raise hard() }
      let piece = { ..e, interval: (from.0, c.0), ends: (from.1, c.1), }
      if out.is_empty() {
        edges[id] = piece
        out.push(id)
      } else {
        out.push(edges.length())
        edges.push(piece)
      }
      from = c
    }
    pieces[id] = out
  }
  let split = (l : Array[DUse]) => {
    let out : Array[DUse] = []
    for q in l {
      match pieces.get(q.edge) {
        None => out.push(q)
        Some(list) =>
          for e in (if q.forward { list } else { list.rev() }) {
            guard q.pcurve is Spline(points~, ..) && points.length() == 2 else {
              raise hard()
            }
            let part = at(edges, e).interval
            out.push({
              ..q,
              edge: e,
              pcurve: straight2(
                part,
                pcurve_at(q.pcurve, part.0).0,
                pcurve_at(q.pcurve, part.1).0,
              ),
            })
          }
      }
    }
    out
  }
  let faces = self.faces.map(g => { ..g, loops: g.loops.map(split), })
  let whole : Draft = { ..self, vertices, edges, faces, }
  let place = (l : Array[DUse]) => {
    l.map(q => {
      let p = at(vertices, q.start(whole)).point
      let (o, x, y) = match f.surface {
        Plane(origin~, u_axis~, v_axis~) => (origin, u_axis, v_axis)
        _ => raise hard()
      }
      v2((p - o).dot(x), (p - o).dot(y))
    })
  }
  let a = split(ring)
  let b = split(hole)
  let pa = place(a)
  let pb = place(b)
  let middle = (ps : Array[@values.Vec2], i : Int32) => {
    let p = at(ps, i)
    let q = at(ps, (i + 1) % ps.length())
    v2(0.5 * (p.x + q.x), 0.5 * (p.y + q.y))
  }
  let rim : Array[DUse] = []
  let end : Array[DUse] = []
  let back = (q : DUse) => { ..q, forward: !q.forward, }
  for i, q in a {
    if inside_loops([pb], middle(pa, i)) {
      end.push(back(q))
    } else {
      rim.push(q)
    }
  }
  for i, q in b {
    if inside_loops([pa], middle(pb, i)) {
      rim.push(q)
    } else {
      end.push(back(q))
    }
  }
  let made : Array[DFace] = []
  for l in whole.traced(rim) {
    made.push({ ..f, loops: [l], })
  }
  for l in whole.traced(end) {
    made.push({ ..f, loops: [l], forward: !f.forward, })
  }
  guard made.get(0) is Some(first) else { raise hard() }
  faces[face] = first
  for i in 1..<made.length() {
    faces.push(made[i])
  }
  whole
}

///|
/// The loops the uses make, end to end. Each vertex is the start of one.
fn Draft::traced(
  self : Draft,
  uses : Array[DUse],
) -> Array[Array[DUse]] raise DressError {
  let starts : Map[Int32, Int32] = Map([])
  for i, q in uses {
    let v = q.start(self)
    guard !starts.contains(v) else {
      raise NotCovered("an opened face whose walls move both in and out")
    }
    starts[v] = i
  }
  let used = uses.map(_ => false)
  let out : Array[Array[DUse]] = []
  for i in 0..<uses.length() {
    if at(used, i) {
      continue
    }
    let l : Array[DUse] = []
    let mut k = i
    while !at(used, k) {
      used[k] = true
      let q = at(uses, k)
      l.push(q)
      guard starts.get(q.end(self)) is Some(next) else {
        raise Broken("an open loop")
      }
      k = next
    }
    guard k == i else { raise Broken("an open loop") }
    out.push(l)
  }
  out
}
