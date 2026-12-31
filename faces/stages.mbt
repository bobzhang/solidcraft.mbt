// New in this port, not ported: a flat face moved past where the shape round it changes. Two
// chamfers' corner on its rim, where four faces meet, becomes two corners with an edge between
// them; and a chamfer that the face goes past is gone, the face then ending at what was behind
// it. The original solves all the new edges at the move's end at once
// (solidcore/crates/solidcore-offset); here the face goes there in stages, each a move of the
// kind shift.mbt makes.

///|
/// Moves the flat face `i` by `d` where one move doesn't do, for the reason `why`.
fn offset_in_stages(
  body : @brep.Brep,
  i : Int32,
  d : Double,
  why : FacesError,
  left : Int32,
) -> Edited raise FacesError {
  guard left > 0 && body.faces.length() > 0 else { raise why }
  let model = Model::of(body)
  guard model.face(i).sup is Plane(_, _) else { raise why }
  let split = model.split_corners(i, d)
  // up to where the first edge beside it closes; past new corners only half way there, as what
  // is made then has all its edges
  let beside = model.first_close(i, d)
  let own = model.first_own_close(i, d)
  let mut part = 1.0
  let mut closing : Array[Int32] = []
  if own is Some((t, edges)) && t < beside.unwrap_or(2.0) - 1.0e-9 {
    part = t
    closing = edges
  } else if beside is Some(t) {
    part = t
  }
  let now = if !split.is_empty() {
    if part < 1.0 + 1.0e-9 && (beside is Some(_) || own is Some(_)) {
      part = 0.5 * part
    }
    model.offset_split(body, i, part * d, split)
  } else if !closing.is_empty() {
    if part > 1.0 - 1.0e-9 {
      raise why
    }
    model.close_edges(closing)
    model.offset_closing(i, part * d)
  } else {
    if part > 1.0 - 1.0e-9 {
      raise why
    }
    move_faces(
      body,
      [i],
      f => Mover::offset(f, part * d),
      Some(d > 0.0),
      (part * d).abs(),
      rounds=part * d,
    )
  }
  if part == 1.0 {
    return now
  }
  // still that one face, and no other with it
  let mut next : Int32? = None
  for k, from in now.faces {
    if from.contains(i) {
      guard from is [_] && next is None else { raise why }
      next = Some(k)
    }
  }
  guard next is Some(next) else { raise why }
  let rest = (1.0 - part) * d
  let made = move_faces(
    now.body,
    [next],
    f => Mover::offset(f, rest),
    Some(d > 0.0),
    rest.abs(),
    rounds=rest,
  ) catch {
    Unsupported(s) as e if changes_shape(s) =>
      offset_in_stages(now.body, next, rest, e, left - 1)
    e => raise e
  }
  let faces = made.faces.map(list => {
    let out : Array[Int32] = []
    for k in list {
      for j in at(now.faces, k) {
        if !out.contains(j) {
          out.push(j)
        }
      }
    }
    out.sort()
    out
  })
  { ..made, faces, }
}

///|
/// Whether a move was given up where edges close or corners part.
fn changes_shape(why : String) -> Bool {
  why == "a move so far that an edge beside the moved face closes up" ||
  why == "a move so far that an edge of the moved face closes to nothing" ||
  why == "a move so far that a corner of more than three faces comes apart"
}

///|
/// The part of the move of face `i` by `d` at which the first straight edge that ends on it
/// closes, where that isn't past the move's end.
fn Model::first_close(
  self : Model,
  i : Int32,
  d : Double,
) -> Double? raise FacesError {
  let f = self.face(i)
  guard f.sup is Plane(o, n) else { return None }
  let n = n.scale(f.outward())
  let on : Array[Int32] = []
  for l in f.loops {
    for u in l {
      let e = self.edge(u.edge)
      on.push(e.ends.0)
      on.push(e.ends.1)
    }
  }
  let mut first : Double? = None
  for k, list in self.users() {
    let e = self.edge(k)
    guard !list.is_empty() && !list.contains(i) else { continue }
    let far = if on.contains(e.ends.0) && !on.contains(e.ends.1) {
      e.ends.1
    } else if on.contains(e.ends.1) && !on.contains(e.ends.0) {
      e.ends.0
    } else {
      continue
    }
    guard e.path.shape is Line(_, _) else { continue }
    let t = (self.point(far) - o).dot(n) / d
    if t > 1.0e-9 && t < 1.0 + 1.0e-9 && first.unwrap_or(1.0) > t {
      first = Some(t)
    }
  }
  first
}

///|
/// The corners of the flat face `i` where four flat faces meet, each made into two, both still in
/// one place, with an edge between them that runs the way it will grow as the face moves by `d`.
/// Gives the three other faces of those corners.
fn Model::split_corners(
  self : Model,
  i : Int32,
  d : Double,
) -> Array[Int32] raise FacesError {
  let f = self.face(i)
  guard f.sup is Plane(_, n) else { return [] }
  let n = n.scale(f.outward())
  let across : Array[Int32] = []
  let corners : Array[Int32] = []
  for l in f.loops {
    for u in l {
      let e = self.edge(u.edge)
      for v in [e.ends.0, e.ends.1] {
        if !corners.contains(v) {
          corners.push(v)
        }
      }
    }
  }
  for v in corners {
    let users = self.users()
    let here : Array[Int32] = []
    for k, e in self.edges {
      if !at(users, k).is_empty() && (e.ends.0 == v || e.ends.1 == v) {
        here.push(k)
      }
    }
    if here.length() != 4 {
      continue
    }
    let straight = here.iter().all(k => {
      self.edges[k].path.shape is Line(_, _) && users[k].length() == 2
    })
    guard straight else { continue }
    let own = here.filter(k => at(users, k).contains(i))
    let rest = here.filter(k => !at(users, k).contains(i))
    guard own is [one, other] && rest is [a, b] else { continue }
    let beside = (k : Int32) => {
      let list = at(users, k)
      if list[0] == i {
        list[1]
      } else {
        list[0]
      }
    }
    let p = beside(one)
    let r = beside(other)
    // the edge from the first of them on, and that from the other
    let (pq, qr) = if at(users, a).contains(p) { (a, b) } else { (b, a) }
    guard at(users, pq).contains(p) && at(users, qr).contains(r) && p != r else {
      continue
    }
    let q = if at(users, pq)[0] == p { users[pq][1] } else { users[pq][0] }
    guard at(users, qr).contains(q) &&
      self.face(p).sup is Plane(_, np) &&
      self.face(q).sup is Plane(_, _) &&
      self.face(r).sup is Plane(_, nr) else {
      continue
    }
    let from = self.point(v)
    // where the moved plane meets the line of an edge there
    let along = (k : Int32) => {
      let e = self.edge(k)
      let w = if e.ends.0 == v { e.ends.1 } else { e.ends.0 }
      let way = self.point(w) - from
      let c = way.dot(n)
      if c.abs() < 1.0e-9 * way.len() {
        None
      } else {
        Some((d / c, from + way.scale(d / c)))
      }
    }
    guard along(pq) is Some((s, to_p)) && along(qr) is Some((t, to_r)) else {
      continue
    }
    let new = self.vertices.length()
    if s > 0.0 && t > 0.0 {
      // it comes to run along the face across
      ignore(self.add_vertex(from))
      self.end_at(other, v, new)
      self.end_at(qr, v, new)
      let way = unit_of(to_r - to_p)
      let edge = self.add_edge(line_path(from, from + way), v, new)
      self.put_between(i, one, other, edge)
      self.put_between(q, pq, qr, edge)
    } else if s < 0.0 && t < 0.0 {
      // the two faces beside it come to meet
      let way = np.cross(nr)
      let c = way.dot(n)
      guard c.abs() > 1.0e-9 else { continue }
      ignore(self.add_vertex(from))
      self.end_at(one, v, new)
      self.end_at(other, v, new)
      let edge = self.add_edge(
        line_path(from, from + way.scale(d / c)),
        v,
        new,
      )
      self.put_between(p, pq, one, edge)
      self.put_between(r, qr, other, edge)
    } else {
      continue
    }
    across.append([p, q, r])
  }
  across
}

///|
/// Edge `e` ends at `to` in place of `from`.
fn Model::end_at(
  self : Model,
  e : Int32,
  from : Int32,
  to : Int32,
) -> Unit raise FacesError {
  let edge = self.edge(e)
  let ends = (
    if edge.ends.0 == from {
      to
    } else {
      edge.ends.0
    },
    if edge.ends.1 == from {
      to
    } else {
      edge.ends.1
    },
  )
  self.edges[e] = { ..edge, ends, }
}

///|
/// Puts the edge `new` in face `i`'s loop between its edges `a` and `b`, which it joins.
fn Model::put_between(
  self : Model,
  i : Int32,
  a : Int32,
  b : Int32,
  new : Int32,
) -> Unit raise FacesError {
  let f = self.face(i)
  let start = self.edge(new).ends.0
  let mut put = false
  f.loops = f.loops.map(l => {
    let out : Array[MUse] = []
    for k, u in l {
      out.push(u)
      let next = l[(k + 1) % l.length()]
      if !put &&
        ((u.edge == a && next.edge == b) || (u.edge == b && next.edge == a)) {
        let ends = self.edges[u.edge].ends
        let v = if u.forward { ends.1 } else { ends.0 }
        let other = self.edges[new].ends.1
        if v == start || v == other {
          out.push({ edge: new, forward: v == start, pcurve: None, })
          put = true
        }
      }
    }
    out
  })
  guard put else { raise Broken("a corner whose edges don't follow each other") }
}

///|
/// The move of face `i` by `d` with its corners `split_corners`, short of where another edge
/// closes. `across`: the other faces at those corners.
fn Model::offset_split(
  self : Model,
  body : @brep.Brep,
  i : Int32,
  d : Double,
  across : Array[Int32],
) -> Edited raise FacesError {
  let movers : Map[Int32, Mover] = Map([])
  movers[i] = Mover::offset(self.face(i), d)
  self.followers(movers, d)
  guard self.face(i).sup is Plane(o, n) else { raise Broken("a turned face") }
  let way = n.scale(if d * self.face(i).outward() > 0.0 { 1.0 } else { -1.0 })
  // what touches it at such a corner alone, and lies wholly on the side it leaves
  let behind = (c : Cloud, k : Int32) => {
    across.contains(k) && c.ends(way).1 <= o.dot(way) + 1.0e-9 * (1.0 + self.size)
  }
  let scale = self.size + d.abs()
  let rim = self.rim(movers, scale, false) catch {
    FacesError::Refused(s) => raise FacesError::Refused(s)
    FacesError::Unsupported(s) => raise FacesError::Unsupported(s)
    Event(s) => raise Unsupported("a move so far that \{s}")
    _ => raise Broken("a move")
  }
  self.check_pins(rim, movers, scale)
  guard rim.steps.is_empty() &&
    !rim.closed &&
    !self.clashes(rim, movers, behind~) else {
    raise Unsupported(
      "a move that runs into the rest of the body, or splits a face",
    )
  }
  let made = self.moved(self.as_glided(rim, movers, scale), movers)
  made.check_apart(Model::of(body), movers)
  made.whole()
}

///|
/// The part of the move of the flat face `i` by `d` at which the first of its own straight edges
/// closes, where that isn't past the move's end, and the edges that close there. Only edges whose
/// ends run along one straight edge each.
fn Model::first_own_close(
  self : Model,
  i : Int32,
  d : Double,
) -> (Double, Array[Int32])? raise FacesError {
  let f = self.face(i)
  guard f.sup is Plane(_, n) else { return None }
  let n = n.scale(f.outward())
  let users = self.users()
  // the way a corner goes in the whole move
  let way = (v : Int32) => {
    let mut found : @values.Vec3? = None
    for k, e in self.edges {
      if at(users, k).is_empty() ||
        users[k].contains(i) ||
        !(e.ends.0 == v || e.ends.1 == v) {
        continue
      }
      guard found is None && e.path.shape is Line(a, b) else { return None }
      let c = (b - a).dot(n)
      guard c.abs() > 1.0e-9 * (b - a).len() else { return None }
      found = Some((b - a).scale(d / c))
    }
    found
  }
  let mut first = 2.0
  let mut edges : Array[Int32] = []
  for l in f.loops {
    for u in l {
      let e = self.edge(u.edge)
      guard e.path.shape is Line(_, _) &&
        way(e.ends.0) is Some(a) &&
        way(e.ends.1) is Some(b) else {
        continue
      }
      let gap = self.point(e.ends.1) - self.point(e.ends.0)
      let shrinks = (a - b).dot(gap)
      guard shrinks > 1.0e-9 * gap.len() * d.abs() else { continue }
      let t = gap.dot(gap) / shrinks
      if t <= 1.0e-9 || t > 1.0 + 1.0e-9 {
        continue
      }
      if t < first - 1.0e-9 {
        first = t
        edges = [u.edge]
      } else if t <= first + 1.0e-9 && !edges.contains(u.edge) {
        edges.push(u.edge)
      }
    }
  }
  if edges.is_empty() {
    None
  } else {
    Some((first, edges))
  }
}

///|
/// Takes edges out of the body, the two ends of each made one.
fn Model::close_edges(
  self : Model,
  edges : Array[Int32],
) -> Unit raise FacesError {
  for k in edges {
    let (v, w) = self.edge(k).ends
    for f in self.faces {
      if f is Some(f) {
        f.loops = f.loops.map(l => l.filter(u => u.edge != k))
        if f.loops.iter().any(l => l.length() < 3) {
          raise Unsupported("a move so far that a face closes to nothing")
        }
      }
    }
    for j in 0..<self.edges.length() {
      if j != k {
        self.end_at(j, w, v)
      }
    }
  }
}

///|
/// The move of the flat face `i` by `d` at whose end the edges `close_edges` took out have closed.
fn Model::offset_closing(
  self : Model,
  i : Int32,
  d : Double,
) -> Edited raise FacesError {
  let movers : Map[Int32, Mover] = Map([])
  movers[i] = Mover::offset(self.face(i), d)
  self.followers(movers, d)
  let scale = self.size + d.abs()
  let rim = self.rim(movers, scale, false, steps_taken=1) catch {
    FacesError::Refused(s) => raise FacesError::Refused(s)
    FacesError::Unsupported(s) => raise FacesError::Unsupported(s)
    Event(s) => raise Unsupported("a move so far that \{s}")
    _ => raise Broken("a move")
  }
  self.check_pins(rim, movers, scale)
  guard rim.steps.is_empty() && !rim.closed && !self.clashes(rim, movers) else {
    raise Unsupported(
      "a move that runs into the rest of the body, or splits a face",
    )
  }
  self.moved(self.as_glided(rim, movers, scale), movers).whole()
}
