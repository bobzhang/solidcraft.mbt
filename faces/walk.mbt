// New in this port, not ported: taking faces out of a body being edited and joining the
// loops round the gap again.

///|
/// An edge as a loop goes along it with the material on its left, seen from outside.
priv struct Step {
  edge : Int32
  way : Bool
}

///|
/// A step of a face's loop still there: the face and its number among all.
priv struct Node {
  face : Int32
  /// The loop it was in.
  loop_ : Int32
  use_ : MUse
  way : Bool
  mut next : Int32
  mut gone : Bool
}

///|
/// Every face's loops as chains of steps, to be cut and joined.
priv struct Walks {
  nodes : Array[Node]
  /// The two steps along each edge.
  by_edge : Array[Array[Int32]]
}

///|
fn Model::walks(self : Model) -> Walks raise FacesError {
  let nodes = []
  let by_edge : Array[Array[Int32]] = self.edges.map(_ => [])
  for i, f in self.faces {
    guard f is Some(f) else { continue }
    for k, l in f.loops {
      let first = nodes.length()
      let n = l.length()
      for j in 0..<n {
        let u = if f.out { l[j] } else { l[n - 1 - j] }
        at(by_edge, u.edge).push(nodes.length())
        nodes.push({
          face: i,
          loop_: k,
          use_: u,
          way: u.forward == f.out,
          next: first + (j + 1) % n,
          gone: false,
        })
      }
    }
  }
  { nodes, by_edge, }
}

///|
/// The other step along the same edge.
fn Walks::across(self : Walks, n : Int32) -> Int32? raise FacesError {
  let both = at(self.by_edge, at(self.nodes, n).use_.edge)
  if both.length() != 2 {
    return None
  }
  Some(if both[0] == n { both[1] } else { both[0] })
}

///|
fn Walks::add(self : Walks, face : Int32, step : Step) -> Int32 {
  let n = self.nodes.length()
  while self.by_edge.length() <= step.edge {
    self.by_edge.push([])
  }
  self.by_edge[step.edge].push(n)
  self.nodes.push({
    face,
    loop_: 1000000,
    use_: { edge: step.edge, forward: step.way, pcurve: None, },
    way: step.way,
    next: n,
    gone: false,
  })
  n
}

///|
/// Joins step `a` to step `b` through new steps.
fn Walks::link(
  self : Walks,
  face : Int32,
  a : Int32,
  between : Array[Step],
  b : Int32,
) -> Unit raise FacesError {
  let mut last = a
  for s in between {
    let n = self.add(face, s)
    at(self.nodes, last).next = n
    last = n
  }
  at(self.nodes, last).next = b
}

///|
/// Takes away an edge both of whose sides are now one face.
fn Walks::drop_edge(self : Walks, e : Int32) -> Unit raise FacesError {
  let both = at(self.by_edge, e)
  guard both.length() == 2 else { raise Broken("an edge of one face") }
  let a = both[0]
  let b = both[1]
  let before = (n : Int32) => {
    let mut k = n
    while at(self.nodes, k).next != n {
      k = at(self.nodes, k).next
    }
    k
  }
  let pa = before(a)
  let pb = before(b)
  let na = at(self.nodes, a).next
  let nb = at(self.nodes, b).next
  // pa -> a -> na, pb -> b -> nb: becomes pa -> nb, pb -> na
  if pa != b {
    at(self.nodes, pa).next = nb
  }
  if pb != a {
    at(self.nodes, pb).next = na
  }
  at(self.nodes, a).gone = true
  at(self.nodes, b).gone = true
  both.clear()
}

///|
/// Writes the loops of the faces of `changed` back, `root` giving the face each face's steps
/// now belong to.
fn Model::rewalk(
  self : Model,
  w : Walks,
  changed : Array[Int32],
  root : (Int32) -> Int32,
) -> Unit raise FacesError {
  for i in changed {
    let f = self.face(i)
    let done : Map[Int32, Bool] = Map([])
    let loops : Array[(Int32, Array[MUse])] = []
    for s in 0..<w.nodes.length() {
      let first = w.nodes[s]
      if first.gone || root(first.face) != i || done.contains(s) {
        continue
      }
      let l : Array[MUse] = []
      let mut old = first.loop_
      let mut k = s
      while !done.contains(k) {
        done[k] = true
        let n = at(w.nodes, k)
        if n.gone || root(n.face) != i {
          raise Broken("a loop that leaves its face")
        }
        old = if n.loop_ < old { n.loop_ } else { old }
        l.push(
          if n.face == i && n.use_.forward == (n.way == f.out) {
            n.use_
          } else {
            { edge: n.use_.edge, forward: n.way == f.out, pcurve: None, }
          },
        )
        k = n.next
      }
      if k != s {
        raise Broken("a loop that doesn't close")
      }
      if !f.out {
        l.rev_in_place()
      }
      loops.push((old, l))
    }
    loops.sort_by((a, b) => a.0.compare(b.0))
    f.loops = loops.map(l => l.1)
    if !(f.surface is (Plane(..) | PlaneThrough(..))) {
      if !(f.sup is (Plane(_, _) | Other(_))) {
        f.nurbs = None
        for l in f.loops {
          for u in l {
            u.pcurve = None
          }
        }
      }
    } else {
      self.outer_first(f)
    }
  }
}

///|
/// Twice the area a flat face's loop goes round, seen from outside.
fn Model::loop_area(
  self : Model,
  f : MFace,
  l : Array[MUse],
) -> Double raise FacesError {
  guard f.sup is Plane(o, n) else { return 0.0 }
  let n = if f.out { n } else { -n }
  let mut sum = v3(0.0, 0.0, 0.0)
  for u in l {
    let path = self.edge(u.edge).path
    let m = if path.shape is Line(_, _) { 1 } else { 32 }
    let mut a = path.at(0.0).0 - o
    let mut part = v3(0.0, 0.0, 0.0)
    for i in 1..<=m {
      let b = path.at(i.to_double() / m.to_double()).0 - o
      part = part + a.cross(b)
      a = b
    }
    sum = if u.forward == f.out { sum + part } else { sum - part }
  }
  sum.dot(n)
}

///|
/// Puts a flat face's outer loop first, and tells whether its loops are one outer and the
/// others openings.
fn Model::outer_first(self : Model, f : MFace) -> Unit raise FacesError {
  let areas = f.loops.map(l => self.loop_area(f, l))
  let mut outer : Int32? = None
  for i, a in areas {
    if a > 0.0 {
      if outer is Some(_) {
        raise Unsupported("a face that would fall into two")
      }
      outer = Some(i)
    }
  }
  guard outer is Some(k) else {
    raise Unsupported("a face that would be turned inside out")
  }
  if k > 0 {
    let l = f.loops.remove(k)
    f.loops.insert(0, l)
  }
}

///|
fn Model::copy(self : Model) -> Model {
  {
    ..self,
    vertices: self.vertices.map(v => {
      ({ point: v.point, tolerance: v.tolerance, } : MVertex)
    }),
    edges: self.edges.map(e => {
      ({ path: e.path, ends: e.ends, tolerance: e.tolerance, } : MEdge)
    }),
    faces: self.faces.map(f => {
      f.map(f => {
        (
          {
            surface: f.surface,
            nurbs: f.nurbs,
            domain: f.domain,
            sup: f.sup,
            sign: f.sign,
            out: f.out,
            loops: f.loops.map(l => {
              l.map(u => {
                ({ edge: u.edge, forward: u.forward, pcurve: u.pcurve, } : MUse)
              })
            }),
            points: f.points.copy(),
            shell: f.shell,
            from: f.from.copy(),
            was: f.was,
          } : MFace)
      })
    }),
  }
}

///|
/// Joins the two edges at each vertex of `spots` where only two meet, between the same two
/// faces and of one line or conic; an edge closed on itself keeps its vertex.
fn Model::join_edges(
  self : Model,
  spots : Array[Int32],
) -> Unit raise FacesError {
  for v in spots {
    let users = self.users()
    let here = []
    for i, e in self.edges {
      if !users[i].is_empty() && (e.ends.0 == v || e.ends.1 == v) {
        here.push(i)
      }
    }
    guard here.length() == 2 else { continue }
    if self.faces.any(f => f is Some(f) && f.points.contains(v)) {
      continue
    }
    let a = here[0]
    let b = here[1]
    let same = users[a].length() == users[b].length() &&
      users[a].iter().all(f => users[b].contains(f)) &&
      users[b].iter().all(f => users[a].contains(f))
    let ea = self.edge(a)
    let eb = self.edge(b)
    if !same || ea.ends.0 == ea.ends.1 || eb.ends.0 == eb.ends.1 {
      continue
    }
    // a, then b from its end
    let forward = ea.ends.1 == v
    let first = if forward { ea.path } else { ea.path.reversed() }
    let start = if forward { ea.ends.0 } else { ea.ends.1 }
    let straight = eb.ends.0 == v
    let second = if straight { eb.path } else { eb.path.reversed() }
    let end = if straight { eb.ends.1 } else { eb.ends.0 }
    let between = match users[a] {
      [f, g, ..] => Some((self.face(f).sup, self.face(g).sup))
      _ => None
    }
    let made = one_path(first, second, between, self.size) catch {
      Broken(s) => raise Broken(s)
      _ => None
    }
    guard made is Some(path) else { continue }
    let path = if forward { path } else { path.reversed() }
    let ends = if forward { (start, end) } else { (end, start) }
    let e = self.edges.length()
    self.edges.push({ path, ends, tolerance: fmax(ea.tolerance, eb.tolerance), })
    for f in self.faces {
      guard f is Some(f) else { continue }
      let mut touched = false
      f.loops = f.loops.map(l => {
        l.filter_map(u => {
          if u.edge == a {
            touched = true
            Some(({ edge: e, forward: u.forward, pcurve: None, } : MUse))
          } else if u.edge == b {
            None
          } else {
            Some(u)
          }
        })
      })
      if touched && !(f.sup is (Plane(_, _) | Other(_))) {
        f.nurbs = None
        for l in f.loops {
          for u in l {
            u.pcurve = None
          }
        }
      }
    }
  }
}

///|
/// Gives a round face that now goes all round its axis, with a loop at either end and no
/// seam, one: a straight edge from a corner of the first loop to the other.
fn Model::add_seams(self : Model) -> Unit raise FacesError {
  for f in self.faces {
    guard f is Some(f) && f.sup is (Cyl(_, _, _) | Cone(_, _, _)) else {
      continue
    }
    let chart = Chart::of(f.sup, f.surface)
    let round = []
    for k, l in f.loops {
      let mut near = v2(0.0, 0.0)
      let mut first : Double? = None
      for u in l {
        let path = self.edge(u.edge).path
        for s in 0..<=SPOTS {
          let t = s.to_double() / SPOTS.to_double()
          let t = if u.forward { t } else { 1.0 - t }
          let (q, whole) = chart.at(path.at(t).0, near)
          if !whole {
            continue
          }
          if first is None {
            // the first angle as it is
            first = Some(q.x)
          }
          near = q
        }
      }
      if first is Some(a) && (near.x - a).abs() > PI {
        round.push(k)
      }
    }
    if round.is_empty() {
      continue
    }
    guard round.length() == 2 else {
      raise Unsupported("a round face open at one end")
    }
    // from a corner of either end to a corner of the other, or to one made there
    let (l, m, v, corner, at_) = self.seam_ends(f, round[0], round[1]) catch {
      Unsupported(_) => self.seam_ends(f, round[1], round[0])
      e => raise e
    }
    let p = self.point(v)
    let seam = self.add_edge(line_path(p, self.point(corner)), v, corner)
    let loop_ : Array[MUse] = l.copy()
    loop_.push({ edge: seam, forward: true, pcurve: None, })
    let n = m.length()
    for k in 0..<n {
      loop_.push(at(m, (at_ + k) % n))
    }
    loop_.push({ edge: seam, forward: false, pcurve: None, })
    let rest = []
    for k, x in f.loops {
      if !round.contains(k) {
        rest.push(x)
      }
    }
    f.loops = [loop_, ..rest]
    f.nurbs = None
    for l in f.loops {
      for u in l {
        u.pcurve = None
      }
    }
  }
}

///|
/// A round face's two end loops, the corner of the first a seam starts at, the corner of the
/// second it ends at, made where there is none, and that corner's place in the loop.
fn Model::seam_ends(
  self : Model,
  f : MFace,
  first : Int32,
  second : Int32,
) -> (Array[MUse], Array[MUse], Int32, Int32, Int32) raise FacesError {
  guard f.sup.axis() is Some((o, z)) else {
    raise Broken("a face without an axis")
  }
  let l = at(f.loops, first)
  let m = at(f.loops, second)
  let u = at(l, 0)
  let ends = self.edge(u.edge).ends
  let v = if u.forward { ends.0 } else { ends.1 }
  let p = self.point(v)
  // the ruling through it
  let d = match f.sup {
    Cone(a, _, _) => unit_of(p - a)
    _ => z
  }
  // where the other loop crosses it
  let side = unit_of(z.cross(across(p - o, z)))
  let mut hit : (Int32, @values.Vec3, Double)? = None
  for j, w in m {
    let path = self.edge(w.edge).path
    let found = scanned(
      t => {
        let q = (path.at(t) catch { _ => return 1.0 }).0 - p
        q.dot(side)
      },
      0.0,
      1.0,
      256,
    )
    // a corner right on it may show no change of side
    for t in [0.0, 1.0, ..found] {
      let q = path.at(t).0
      if (q - p - d.scale((q - p).dot(d))).len() <=
        1.0e-6 * fmax(self.size, 1.0) {
        hit = Some((j, q, t))
      }
    }
  }
  guard hit is Some((j, q, _)) else {
    raise Unsupported("a round face without a seam")
  }
  let w = m[j]
  let e = self.edge(w.edge)
  let near = 1.0e-7 * fmax(self.size, 1.0)
  // the corner there, made where there is none
  let (corner, at_) = if (self.point(e.ends.0) - q).len() <= near {
    (e.ends.0, if w.forward { j } else { j + 1 })
  } else if (self.point(e.ends.1) - q).len() <= near {
    (e.ends.1, if w.forward { j + 1 } else { j })
  } else {
    guard e.path.shape is Arc(c, _, _) && e.ends.0 == e.ends.1 else {
      raise Unsupported("a seam that ends inside an edge")
    }
    let old = e.ends.0
    let users = self.users()
    for k, x in self.edges {
      if k != w.edge &&
        !users[k].is_empty() &&
        (x.ends.0 == old || x.ends.1 == old) {
        raise Unsupported("a seam that ends inside an edge")
      }
    }
    let fresh = self.add_vertex(q)
    let t = c.angle(q)
    self.edges[w.edge] = {
      path: turned_arc(c, t, t + @values.TAU),
      ends: (fresh, fresh),
      tolerance: e.tolerance,
    }
    self.redo_edge(w.edge)
    for g in users[w.edge] {
      let g = self.face(g)
      if !(g.surface is (Plane(..) | PlaneThrough(..))) {
        g.nurbs = None
        for l in g.loops {
          for u in l {
            u.pcurve = None
          }
        }
      }
    }
    (fresh, j)
  }
  (l, m, v, corner, at_)
}
