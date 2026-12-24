// New in this port, not ported: flat faces of which two blends take exactly all, or all but some
// corners. Their contact lines lie on each other there, so that the blends meet in one edge and
// nothing of the face is left between them, as SolidCraft's app builds a rib rounded by half its
// thickness.

///|
/// How near two places are one, for a body about so large.
fn Draft::nearness(self : Draft, face : DFace) -> Double raise DressError {
  let mut size = 1.0
  for l in face.loops {
    for q in l {
      size = fmax(size, at(self.vertices, q.start(self)).point.len())
    }
  }
  1.0e-10 * size
}

///|
/// The place a part of the way along a use, as the loop runs.
fn DUse::along(
  self : DUse,
  draft : Draft,
  part : Double,
) -> @values.Vec3 raise DressError {
  let e = at(draft.edges, self.edge)
  let (t0, t1) = e.interval
  let part = if self.forward { part } else { 1.0 - part }
  curve_at(e.nurbs.unwrap_or(e.curve), t0 + (t1 - t0) * part).0
}

///|
/// Whether `b` runs back along all of `a`, or, where both are straight, along a part of it.
fn Draft::runs_back(
  self : Draft,
  a : DUse,
  b : DUse,
  near : Double,
) -> Bool raise DressError {
  let straight = (q : DUse) => at(self.edges, q.edge).curve is Line(..)
  if straight(a) && straight(b) {
    let (p, q) = (a.along(self, 0.0), a.along(self, 1.0))
    let run = q - p
    let length = run.len()
    guard length > near else { return false }
    let d = run.scale(1.0 / length)
    let place = (x : @values.Vec3) => {
      let t = (x - p).dot(d)
      if (x - p - d.scale(t)).len() <= near {
        Some(t)
      } else {
        None
      }
    }
    guard place(b.along(self, 0.0)) is Some(from) &&
      place(b.along(self, 1.0)) is Some(to) else {
      return false
    }
    return fmin(from, length) - fmax(to, 0.0) > 1.0e-6 * length
  }
  if straight(a) || straight(b) {
    return false
  }
  [0.0, 0.25, 0.5, 0.75, 1.0]
  .iter()
  .all(t => {
    let p = a.along(self, t) catch { _ => return false }
    let q = b.along(self, 1.0 - t) catch { _ => return false }
    (p - q).len() <= near
  })
}

///|
/// Whether two edges of a flat face or a round wall lie on each other, or one has no length.
fn Draft::is_pressed(self : Draft, face : DFace) -> Bool raise DressError {
  guard face.surface is (Plane(..) | Cylinder(..)) else { return false }
  let near = self.nearness(face)
  let uses = face.loops.flatten()
  for i, a in uses {
    if at(self.edges, a.edge).curve is Line(..) &&
      (a.along(self, 1.0) - a.along(self, 0.0)).len() <= near {
      return true
    }
    for j in 0..<i {
      // a round wall's own seam, there and back, is none
      if face.surface is Cylinder(..) && at(uses, j).edge == a.edge {
        continue
      }
      if self.runs_back(a, at(uses, j), near) ||
        self.runs_back(at(uses, j), a, near) {
        return true
      }
    }
  }
  false
}

///|
/// The draft with these faces closed up where their edges lie on each other. A face of which
/// something is left stays, in as many pieces as that takes; the others are left out, or with
/// `in_place` stay without a loop, so that each face keeps its number.
fn Draft::pressed(
  self : Draft,
  flats : Array[Int32],
  in_place~ : Bool = false,
) -> Draft raise DressError {
  let draft = {
    ..self,
    vertices: self.vertices.copy(),
    edges: self.edges.copy(),
    faces: self.faces.copy(),
  }
  let gone = Array::make(draft.faces.length(), false)
  for i in flats {
    let near = draft.nearness(at(draft.faces, i))
    draft.unite_corners(i, near)
    draft.split_at_corners(i, near)
    draft.unite_edges(i, near)
    let pieces = draft.pieces_left(i)
    if pieces.is_empty() {
      gone[i] = !in_place
      draft.faces[i] = { ..at(draft.faces, i), loops: [], }
    }
    for k, loops in pieces {
      let face = { ..at(draft.faces, i), loops, }
      if k == 0 {
        draft.faces[i] = face
      } else {
        draft.faces.push(face)
        gone.push(false)
      }
    }
  }
  let faces : Array[DFace] = []
  for i, f in draft.faces {
    if !gone[i] {
      faces.push(f)
    }
  }
  { ..draft, faces, }
}

///|
/// The spaces the blends took, for the check that nothing else is in them: beside a face that is
/// pressed flat, what was across it is beside them now. `self`: the body before that, of which
/// `after` still has the numbers.
fn Draft::taken_beside(
  self : Draft,
  after : Draft,
  taken : Array[Taken],
) -> Array[Taken] {
  let beside = (draft : Draft) => {
    let blended : Map[Int32, Bool] = Map([])
    for f in draft.faces {
      if f.from is (Blend(_) | Corner(_)) {
        for l in f.loops {
          for q in l {
            blended[q.edge] = true
          }
        }
      }
    }
    let out : Array[Int32] = []
    for i, f in draft.faces {
      if !(f.from is (Blend(_) | Corner(_))) &&
        f.loops.iter().any(l => l.iter().any(q => blended.contains(q.edge))) {
        out.push(i)
      }
    }
    out
  }
  let old = beside(self)
  let new = beside(after).filter(i => !old.contains(i))
  taken.map(t => { ..t, beside: [..t.beside, ..new], })
}

///|
/// Corners of face `i` in one place become one, and its edges without length are left out.
fn Draft::unite_corners(
  self : Draft,
  i : Int32,
  near : Double,
) -> Unit raise DressError {
  let first : Array[Int32] = []
  let to : Map[Int32, Int32] = Map([])
  for l in at(self.faces, i).loops {
    for q in l {
      let v = q.start(self)
      if first.contains(v) || to.contains(v) {
        continue
      }
      let p = at(self.vertices, v).point
      match
        first.iter().find_first(w => (self.vertices[w].point - p).len() <= near) {
        Some(w) => to[v] = w
        None => first.push(v)
      }
    }
  }
  let short : Array[Int32] = []
  for k, e in self.edges {
    guard to.contains(e.ends.0) || to.contains(e.ends.1) else { continue }
    let ends = (
      to.get(e.ends.0).unwrap_or(e.ends.0),
      to.get(e.ends.1).unwrap_or(e.ends.1),
    )
    self.edges[k] = { ..e, ends, }
    if ends.0 == ends.1 && e.ends.0 != e.ends.1 {
      guard e.curve is Line(..) else { raise too_large() }
      short.push(k)
    }
  }
  if short.is_empty() {
    return
  }
  for k, f in self.faces {
    if f.loops.iter().any(l => l.iter().any(q => short.contains(q.edge))) {
      self.faces[k] = {
        ..f,
        loops: f.loops.map(l => l.filter(q => !short.contains(q.edge))),
      }
    }
  }
}

///|
/// The straight edges of face `i` cut in two where a corner of the face lies on them.
fn Draft::split_at_corners(
  self : Draft,
  i : Int32,
  near : Double,
) -> Unit raise DressError {
  let corners : Array[Int32] = []
  for l in at(self.faces, i).loops {
    for q in l {
      let v = q.start(self)
      if !corners.contains(v) {
        corners.push(v)
      }
    }
  }
  for v in corners {
    let p = at(self.vertices, v).point
    let mut found : (Int32, Double)? = None
    for l in at(self.faces, i).loops {
      for q in l {
        let e = at(self.edges, q.edge)
        guard e.curve is Line(start~, end~) && e.nurbs is None else { continue }
        if e.ends.0 == v || e.ends.1 == v {
          continue
        }
        let run = end - start
        let t = (p - start).dot(run) / run.dot(run)
        if (start + run.scale(t) - p).len() <= near &&
          t > e.interval.0 &&
          t < e.interval.1 {
          guard found is None else { raise too_large() }
          found = Some((q.edge, t))
        }
      }
    }
    guard found is Some((edge, t)) else { continue }
    let next = self.split(edge, t)
    let (a, b) = (at(self.edges, edge), at(self.edges, next))
    self.edges[edge] = { ..a, ends: (a.ends.0, v), }
    self.edges[next] = { ..b, ends: (v, b.ends.1), }
  }
}

///|
/// Each two edges of face `i` that lie on each other become one, which the face has no more.
fn Draft::unite_edges(
  self : Draft,
  i : Int32,
  near : Double,
) -> Unit raise DressError {
  while self.lying_on_each_other(i, near) is Some((a, b)) {
    let kept = at(self.edges, a.edge)
    // the face runs one way along the one and back along the other
    let turned = a.forward == b.forward
    for k, f in self.faces {
      if k != i && !f.loops.iter().any(l => l.iter().any(q => q.edge == b.edge)) {
        continue
      }
      let loops : Array[Array[DUse]] = []
      for l in f.loops {
        let out : Array[DUse] = []
        for q in l {
          if k == i && (q.edge == a.edge || q.edge == b.edge) {
            continue
          }
          if q.edge != b.edge {
            out.push(q)
            continue
          }
          let pcurve = if f.surface is Plane(..) {
            plane_pcurve(f.surface, kept)
          } else {
            over_interval(
              q.pcurve,
              at(self.edges, b.edge).interval,
              kept.interval,
              turned,
            )
          }
          out.push({ edge: a.edge, forward: q.forward != turned, pcurve, })
        }
        loops.push(out)
      }
      self.faces[k] = { ..f, loops, }
    }
  }
}

///|
/// A pcurve put on another edge's interval, run backwards if `turned`.
fn over_interval(
  curve : @brep.Curve2,
  from : (Double, Double),
  to : (Double, Double),
  turned : Bool,
) -> @brep.Curve2 {
  let place = (k : Double) => {
    if k == from.0 {
      if turned {
        to.1
      } else {
        to.0
      }
    } else if k == from.1 {
      if turned {
        to.0
      } else {
        to.1
      }
    } else {
      let part = (k - from.0) / (from.1 - from.0)
      let part = if turned { 1.0 - part } else { part }
      to.0 + (to.1 - to.0) * part
    }
  }
  let laid = (knots : Array[Double]) => {
    let knots = knots.map(place)
    if turned {
      knots.rev()
    } else {
      knots
    }
  }
  match curve {
    Spline(knots~, points~) =>
      Spline(
        knots=laid(knots),
        points=if turned { points.rev() } else { points },
      )
    RationalSpline(knots~, homogeneous~) =>
      RationalSpline(
        knots=laid(knots),
        homogeneous=if turned { homogeneous.rev() } else { homogeneous },
      )
  }
}

///|
/// Two uses of face `i` that run back along each other between the same corners.
fn Draft::lying_on_each_other(
  self : Draft,
  i : Int32,
  near : Double,
) -> (DUse, DUse)? raise DressError {
  let uses = at(self.faces, i).loops.flatten()
  for m, a in uses {
    for n in (m + 1)..<uses.length() {
      let b = at(uses, n)
      if a.edge != b.edge &&
        a.start(self) == b.end(self) &&
        a.end(self) == b.start(self) &&
        self.runs_back(a, b, near) {
        return Some((a, b))
      }
    }
  }
  None
}

///|
/// What the edges face `i` still has go round: for each piece its outline and holes.
fn Draft::pieces_left(
  self : Draft,
  i : Int32,
) -> Array[Array[Array[DUse]]] raise DressError {
  let uses = at(self.faces, i).loops.flatten()
  let used = Array::make(uses.length(), false)
  let way = (q : DUse, last : Bool) => {
    // the direction the loop has at an end of the use
    let (t0, t1) = at(self.edges, q.edge).interval
    let d = pcurve_at(q.pcurve, if q.forward == last { t1 } else { t0 }).1
    if q.forward {
      d
    } else {
      v2(-d.x, -d.y)
    }
  }
  // the face lies to the left of its loops: where several go on from a corner, the next one is
  // the first clockwise from where it came
  let loops : Array[Array[DUse]] = []
  for k in 0..<uses.length() {
    if used[k] {
      continue
    }
    let out : Array[DUse] = []
    let mut now = k
    for _ in 0..<uses.length() {
      used[now] = true
      let q = at(uses, now)
      out.push(q)
      let v = q.end(self)
      if v == at(uses, k).start(self) {
        break
      }
      let d = way(q, true)
      let mut best : (Double, Int32)? = None
      for m, r in uses {
        if used[m] || r.start(self) != v {
          continue
        }
        let e = way(r, false)
        // clockwise from the way back
        let turn = @det.atan2(d.x * e.y - d.y * e.x, -(d.x * e.x + d.y * e.y))
        let turn = if turn <= 1.0e-9 { turn + @values.TAU } else { turn }
        if best is None || (best is Some(b) && turn < b.0) {
          best = Some((turn, m))
        }
      }
      guard best is Some((_, m)) else { raise too_large() }
      now = m
    }
    guard out.last() is Some(last) && last.end(self) == at(uses, k).start(self) else {
      raise too_large()
    }
    loops.push(out)
  }
  let outlines = loops.map(l => {
    let points : Array[@values.Vec2] = []
    for q in l {
      let (t0, t1) = at(self.edges, q.edge).interval
      for s in 0..<16 {
        let part = s.to_double() / 16.0
        let part = if q.forward { part } else { 1.0 - part }
        points.push(pcurve_at(q.pcurve, t0 + (t1 - t0) * part).0)
      }
    }
    points
  })
  let pieces : Array[Array[Array[DUse]]] = []
  let of : Array[Int32] = []
  for k, l in loops {
    if turned_area(at(outlines, k)) > 0.0 {
      pieces.push([l])
      of.push(k)
    }
  }
  for k, l in loops {
    if turned_area(at(outlines, k)) > 0.0 {
      continue
    }
    let around : Array[Int32] = []
    for p, o in of {
      if winds_round(at(outlines, o), at(at(outlines, k), 0)) {
        around.push(p)
      }
    }
    guard around is [p] else { raise too_large() }
    at(pieces, p).push(l)
  }
  for p in pieces {
    check_loops_apart(p)
  }
  pieces
}

///|
/// Whether the outline goes round the place.
fn winds_round(
  outline : Array[@values.Vec2],
  p : @values.Vec2,
) -> Bool raise DressError {
  let mut inside = false
  for i, a in outline {
    let b = at(outline, (i + 1) % outline.length())
    if (a.y > p.y) != (b.y > p.y) &&
      p.x < a.x + (b.x - a.x) * (p.y - a.y) / (b.y - a.y) {
      inside = !inside
    }
  }
  inside
}
