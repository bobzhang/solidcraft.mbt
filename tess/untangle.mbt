// `solidcore-tess/src/mesher/mod.rs` (`untangle`, `crossing_parameters`, `touching_nodes`,
// `snap_touches`, `touch`, `inside_out`): faces whose sampled boundary crosses itself, though
// the curves do not, get nodes where the chords cross; curves that touch share nodes. The
// original's last pass, for pinches left inside out below the tolerance
// (`snap_inverted_pinches`), is left out.

///|
/// Rounds of splitting crossing chords.
const MAX_UNTANGLE : Int32 = 16

///|
/// Rounds of sharing nodes before a face that still crosses itself is refused.
const MAX_SNAP : Int32 = 8

///|
/// A body being meshed: what the planner reads of it before it plans any face.
priv struct Work {
  b : @brep.Brep
  rules : Rules
  evals : Array[EvalSurface]
  maps : Array[Params]
  /// The faces each edge bounds, each once, in the order of the edge's uses.
  edge_faces : Array[Array[Int32]]
  nodes : Array[Nodes]
  boundaries : Array[Boundary]
}

///|
fn Work::rebuild(self : Work, fi : Int32) -> Unit raise TessError {
  self.boundaries[fi] = boundary_of(
    self.b,
    fi,
    self.b.faces[fi],
    self.evals[fi],
    self.maps[fi],
    self.nodes,
    self.rules,
  )
}

///|
fn Work::crossings(self : Work, fi : Int32) -> Array[(Int32, Int32)] {
  let fb = self.boundaries[fi]
  crossing_chords(self.evals[fi], fb.reach, fb.loops)
}

///|
/// Splits the crossing chords of `faces` until no face's boundary crosses itself.
/// The faces whose boundary still does.
fn Work::untangle(
  self : Work,
  faces : Array[Int32],
) -> Array[Int32] raise TessError {
  let mut tangled = faces.filter(fi => !self.crossings(fi).is_empty())
  for round in 0..<(MAX_UNTANGLE + 1) {
    if tangled.is_empty() {
      return []
    }
    if round == MAX_UNTANGLE {
      // Refinement cannot part two curves that touch or cross: where they come within
      // the chord tolerance of each other, they share nodes.
      return self.snap_touches(tangled)
    }
    let redo = []
    // Two curves touching a hair apart become one point first; what still crosses is
    // split in the next round.
    let welds = self.touching_nodes(tangled)
    if welds.is_empty() {
      for e, ts in self.crossing_parameters(tangled) {
        insert_nodes(self.b, e, self.nodes[e], ts, false) |> ignore
        redo.append(self.edge_faces[e])
      }
    } else {
      for at, to in welds {
        let (e, i) = at
        let n = self.nodes[e]
        n.points[i] = to
        if !n.snapped.contains(n.params[i]) {
          n.snapped.push(n.params[i])
        }
        redo.append(self.edge_faces[e])
      }
      redo.append(tangled)
    }
    tangled = []
    for fi in sorted_once(redo) {
      self.rebuild(fi)
      if !self.crossings(fi).is_empty() {
        tangled.push(fi)
      }
    }
  }
  tangled
}

///|
/// The other chord's node an event touches: its place among its edge's nodes.
fn Work::touched_node(
  self : Work,
  fb : Boundary,
  event : Event,
) -> (Int32, Int32) {
  let (l, k) = event.other
  let (e, j) = fb.segments[l][k]
  let forward = self.nodes[e].points[j] == fb.loops[l].pts[k]
  (e, j + (if forward { event.end } else { 1 - event.end }))
}

///|
/// One parameter per physical event, independent of the number or traversal of its
/// faces, by edge. The first reporting face in index order supplies the event's metric.
fn Work::crossing_parameters(
  self : Work,
  faces : Array[Int32],
) -> Map[Int32, Array[Double]] {
  let seen : Map[(Int32, Int32, Int32, Int32, Int32), Unit] = Map([])
  let found = []
  for fi in sorted_once(faces.copy()) {
    let fb = self.boundaries[fi]
    for event in crossing_events(self.evals[fi], fb.reach, fb.loops) {
      let (l, k) = event.at
      let (e, j) = fb.segments[l][k]
      let (oe, oj) = fb.segments[event.other.0][event.other.1]
      let n = self.nodes[e]
      let end = if event.end < 0 { -1 } else { self.touched_node(fb, event).1 }
      let key = (e, j, oe, oj, end)
      if seen.contains(key) {
        continue
      }
      seen[key] = ()
      let forward = n.points[j] == fb.loops[l].pts[k]
      let f = if forward { event.fraction } else { 1.0 - event.fraction }
      let t = n.params[j]
      found.push((key, t + f * (n.params[j + 1] - t)))
    }
  }
  found.sort_by((a, b) => a.0.compare(b.0))
  let out : Map[Int32, Array[Double]] = Map([])
  for item in found {
    let e = item.0.0
    match out.get(e) {
      Some(ts) => ts.push(item.1)
      None => out[e] = [item.1]
    }
  }
  out
}

///|
/// The nodes of `faces` where two of their curves touch a hair apart: a node of one
/// edge on a chord of another, within the tolerance of that chord's end node. The two
/// nodes are one point instead: the node of the higher edge (or the one not at a vertex)
/// takes the other's point. A node another one takes the point of keeps its own. Each
/// move: (edge, node) and the point.
fn Work::touching_nodes(
  self : Work,
  faces : Array[Int32],
) -> Map[(Int32, Int32), @values.Vec3] {
  let moves : Array[((Int32, Int32), (Int32, Int32), @values.Vec3)] = []
  let inner = (n : Nodes, k : Int32) => k > 0 && k + 1 < n.points.length()
  for fi in sorted_once(faces.copy()) {
    let fb = self.boundaries[fi]
    for event in crossing_events(self.evals[fi], fb.reach, fb.loops) {
      if event.end < 0 {
        continue
      }
      let (e, j) = fb.segments[event.at.0][event.at.1]
      let (oe, o) = self.touched_node(fb, event)
      let n = self.nodes[e]
      let on = self.nodes[oe]
      let q = on.points[o]
      let i = if total_cmp(n.points[j].dist(q), n.points[j + 1].dist(q)) <= 0 {
        j
      } else {
        j + 1
      }
      let p = n.points[i]
      if e == oe || p == q || !(p.dist(q) <= self.rules.tol) {
        continue
      }
      match (inner(n, i), inner(on, o)) {
        (true, true) if e > oe => moves.push(((e, i), (oe, o), q))
        (_, true) => moves.push(((oe, o), (e, i), p))
        (true, false) => moves.push(((e, i), (oe, o), q))
        (false, false) => ()
      }
    }
  }
  let from : Map[(Int32, Int32), Unit] = Map([])
  for m in moves {
    from[m.0] = ()
  }
  let out = Map([])
  for m in moves {
    if !from.contains(m.1) && !out.contains(m.0) {
      out[m.0] = m.2
    }
  }
  out
}

///|
/// The faces whose boundaries cross themselves where two curves touch or cross, with
/// every node that lies within the chord tolerance of a crossing chord of another edge
/// put onto that edge as well: the two edges share the point, the face's boundary passes
/// it twice, and the chords meet there instead of crossing. Returns the faces whose
/// boundaries still cross.
fn Work::snap_touches(
  self : Work,
  faces : Array[Int32],
) -> Array[Int32] raise TessError {
  let mut tangled = faces
  for _ in 0..<MAX_SNAP {
    let add : Map[Int32, Array[(Double, @values.Vec3)]] = Map([])
    for fi in tangled {
      let fb = self.boundaries[fi]
      for at in self.crossings(fi) {
        let seg = fb.segments[at.0][at.1]
        if self.touch(fb, at, seg) is Some(found) {
          match add.get(seg.0) {
            Some(list) => list.push(found)
            None => add[seg.0] = [found]
          }
        }
      }
    }
    let redo = []
    for e, points in add {
      let n = self.nodes[e]
      let before = n.points.length()
      if before + points.length() > MAX_EDGE_NODES {
        continue
      }
      snap_nodes(e, n, points)
      if n.points.length() > before {
        redo.append(self.edge_faces[e])
      }
    }
    if redo.is_empty() {
      break
    }
    redo.append(tangled)
    tangled = []
    for fi in sorted_once(redo) {
      self.rebuild(fi)
      if !self.crossings(fi).is_empty() {
        tangled.push(fi)
      }
    }
    if tangled.is_empty() {
      break
    }
  }
  tangled
}

///|
/// The node of face boundary `fb` nearest the crossing chord `at` of its boundary,
/// segment `seg`, within the tolerance of the chord strictly between its ends, on another
/// edge, and not yet on this one; with the parameter on the edge where it projects onto
/// the chord.
fn Work::touch(
  self : Work,
  fb : Boundary,
  at : (Int32, Int32),
  seg : (Int32, Int32),
) -> (Double, @values.Vec3)? {
  let tol = self.rules.tol
  let (e, j) = seg
  let n = self.nodes[e]
  let a = n.points[j]
  let c = n.points[j + 1]
  let ta = n.params[j]
  let tc = n.params[j + 1]
  let ac = c - a
  let len2 = ac.dot(ac)
  if !(len2 > 0.0) {
    return None
  }
  let mut best : (Double, Double, @values.Vec3)? = None
  for l, lp in fb.loops {
    let segs = fb.segments[l]
    let m = lp.pts.length()
    for k, p in lp.pts {
      let d = p.dist_to_segment(a, c)
      if !(d <= tol) || (best is Some((bd, _, _)) && bd <= d) {
        continue
      }
      // The node's edges: the segment starting at it and the one ending there.
      if segs[k].0 == e || segs[(k + m - 1) % m].0 == e || n.points.contains(p) {
        continue
      }
      let f = (p - a).dot(ac) / len2
      let t = ta + f * (tc - ta)
      if !(f > 0.0 && f < 1.0 && t > ta && t < tc && p != a && p != c) {
        continue
      }
      if l == at.0 && inside_out(lp, at.1, k, tol) {
        continue
      }
      best = Some((d, t, p))
    }
  }
  match best {
    Some((_, t, p)) => Some((t, p))
    None => None
  }
}

///|
/// Whether pinching loop `lp` at node `k` and a new node (the same point) on its chord
/// from node `at` would turn either part inside out by more than `tol`: a part whose
/// winding in (u, v) is against the loop's, and whose area is more than `tol` across
/// (twice its area in 3D over its length).
fn inside_out(lp : UvLoop, at : Int32, k : Int32, tol : Double) -> Bool {
  let m = lp.uv.length()
  if m < 3 {
    return false
  }
  let part = (from : Int32, to : Int32) => {
    let from = from % m
    let count = (to % m - from + m) % m + 1
    Array::makei(count, i => (from + i) % m)
  }
  let whole = polygon_area2(lp.uv)
  for ids in [part(at + 1, k), part(k, at)] {
    let uv = ids.map(i => lp.uv[i])
    if uv.length() < 3 || polygon_area2(uv) * whole >= 0.0 {
      continue
    }
    // Newell's vector: twice the area of the polygon in 3D.
    let mut twice = @values.vec3_zero
    let mut length = 0.0
    for i, id in ids {
      let p = lp.pts[id]
      let q = lp.pts[ids[(i + 1) % ids.length()]]
      twice = twice + p.cross(q)
      length += p.dist(q)
    }
    if twice.len() > tol * length {
      return true
    }
  }
  false
}
