// Not a port (see error.mbt), but its rule is the app's, read off its results for bodies
// that touch: where two faces of the result touch along a curve, that curve is an edge of
// both.

///|
/// Two faces and a curve along which their surfaces touch.
priv struct Touch {
  first : Int32
  second : Int32
  along : Section
  /// The vertices on both.
  both : Array[Int32]
}

///|
/// Cuts the edges where a line in which two faces touch comes to them. (Beside such a line
/// the faces stay within the tolerance of each other for a while, and an edge of one that
/// crosses the other there may have been taken to touch it farther on.)
fn Work::mark_touches(self : Work) -> Unit raise BooleanError {
  let eps = self.eps
  for i, f in self.faces {
    if f.op != 0 || !(f.srf is (Plane(..) | Cylinder(_, ..))) {
      continue
    }
    for j in self.split..<self.faces.length() {
      let g = self.faces[j]
      let level = match (f.srf, g.srf) {
        (Plane(n~, ..), Cylinder(a, ..)) | (Cylinder(a, ..), Plane(n~, ..)) =>
          n.dot(a.z).abs() < 1.0e-6
        (Cylinder(a, ..), Cylinder(b, ..)) => a.z.cross(b.z).len() < 1.0e-6
        _ => false
      }
      if !level || !f.box.meets(g.box, eps) {
        continue
      }
      let region = f.box.common(g.box, 2.0 * eps)
      for s in sections(f.srf, g.srf, region, [], eps) {
        guard s.tangent && s.crv is Line(o, d) else { continue }
        // the plane that stands on both along the line
        let n = unit_or_z(d.cross(f.srf.grad(o)))
        let x = unit_or_z(n.any_perp())
        let across : Srf = Plane(o~, x~, y=n.cross(x), n~)
        for pair in [(f, g, j), (g, f, i)] {
          let (h, other, at) = pair
          for l in h.loops {
            for u in l {
              let e = self.edges[u.edge]
              guard e.box.meets(region, eps) &&
                curve_surface(e.crv, e.t0, e.t1, across, eps) is At(ts) else {
                continue
              }
              for t in ts {
                let p = e.crv.at(t)
                if s.crv.nearest(p, s.t0, s.t1).1 > 0.5 * eps ||
                  self.place(other, p) is Out {
                  continue
                }
                let known = self.verts.length()
                let v = self.vertex(p)
                if self.verts.length() == known {
                  continue
                }
                self.cut(u.edge, t, v)
                match self.place(other, p) {
                  On(edges) =>
                    for x in edges {
                      self.cut(x.0, x.1, v)
                    }
                  _ => self.faces[at].inside.push(v)
                }
              }
            }
          }
        }
      }
    }
  }
}

///|
/// Whether a point in the middle of the sheet's operand face lies in the sheet.
fn Work::sheet_holds(self : Work, s : Sheet, p : @values.Vec3) -> Bool {
  let f = self.faces[s.face]
  s.whole ||
  inside_path(
    f.srf,
    s.loops.map(l => self.loop_chart(f, l)),
    self.chart_in(f, p),
  )
}

///|
/// Cuts the kept faces along the curves where two of them touch. A curve that has no part
/// left in one of the two faces is no edge, and one that runs free inside a face, from no
/// edge to no edge, is none of that face.
fn Work::imprint(
  self : Work,
  sheets : Array[Sheet],
) -> Array[Sheet] raise BooleanError {
  if self.touches.is_empty() {
    return sheets
  }
  let new : Map[Int32, Array[Int32]] = Map([])
  let uses = uses_of(sheets)
  for t in self.touches {
    let of_face = (face : Int32) => {
      Array::makei(sheets.length(), i => i).filter(i => sheets[i].face == face)
    }
    let (ours, theirs) = (of_face(t.first), of_face(t.second))
    if ours.is_empty() || theirs.is_empty() {
      continue
    }
    for id in self.draw(t.first, t.second, t.along, t.both, soft=true) {
      let a = self.arcs[id]
      let p = a.middle()
      // (it may run along an edge of one of them: then that is the other's too)
      let mut arc = id
      for o in uses.keys() {
        let b = self.arcs[o]
        if ((a.v0 == b.v0 && a.v1 == b.v1) || (a.v0 == b.v1 && a.v1 == b.v0)) &&
          a.same_run(b, 4.0 * self.eps) {
          arc = o
          break
        }
      }
      let users = uses.get_or_default(arc, []).map(u => u.0)
      // the face that has it already, or the one it is in the inside of
      let of = (l : Array[Int32]) => {
        match l.iter().find_first(i => users.contains(i)) {
          Some(i) => Some(i)
          None => l.iter().find_first(i => self.sheet_holds(sheets[i], p))
        }
      }
      guard of(ours) is Some(i) && of(theirs) is Some(j) else { continue }
      for k in [i, j] {
        if users.contains(k) {
          continue
        }
        let l = new.get_or_init(k, () => [])
        if !l.contains(arc) {
          l.push(arc)
        }
      }
    }
  }
  if new.is_empty() {
    return sheets
  }
  self.between(sheets, new)
  let out = []
  for i, s in sheets {
    guard new.get(i) is Some(drawn) else {
      out.push(s)
      continue
    }
    let halves = s.loops.flatten()
    let drawn = self.anchored(halves, drawn)
    if drawn.is_empty() {
      out.push(s)
      continue
    }
    for a in drawn {
      for forward in [true, false] {
        halves.push({
          arc: a,
          forward,
          angle: unknown,
          bound: false,
          edge: -1,
          copy: 0,
        })
      }
    }
    let f = self.faces[s.face]
    for loops in self.regions(f, self.walk(f, halves)) {
      out.push({
        face: s.face,
        members: s.members.copy(),
        forward: s.forward,
        loops,
        whole: false,
      })
    }
  }
  self.without_flaps(out)
}

///|
/// Adds to the arcs to draw into two faces that touch those of the one that run on the
/// other, from vertex to vertex: they close off the strip beside the line of touch in which
/// the two are within the tolerance of each other.
fn Work::between(
  self : Work,
  sheets : Array[Sheet],
  new : Map[Int32, Array[Int32]],
) -> Unit {
  let near = new.keys().collect()
  for i in near {
    let f = self.faces[sheets[i].face]
    let own = sheets[i].loops.flatten().map(h => h.arc)
    let corners : Map[Int32, Bool] = Map([])
    for a in own + new.get_or_default(i, []) {
      corners[self.arcs[a].v0] = true
      corners[self.arcs[a].v1] = true
    }
    for j in near {
      if self.faces[sheets[j].face].op == f.op ||
        !new
        .get_or_default(i, [])
        .iter()
        .any(a => self.arcs[a].soft && new.get_or_default(j, []).contains(a)) {
        continue
      }
      for h in sheets[j].loops.flatten() {
        let a = self.arcs[h.arc]
        let drawn = new.get_or_default(i, [])
        if own.contains(h.arc) ||
          drawn.contains(h.arc) ||
          !corners.contains(a.v0) ||
          !corners.contains(a.v1) {
          continue
        }
        let p = (k : Double) => a.crv.at(a.t0 + k * (a.t1 - a.t0))
        if [0.1, 0.3, 0.5, 0.7, 0.9]
          .iter()
          .all(k => f.srf.dist(p(k)).abs() <= self.eps) &&
          !own.iter().any(o => a.same_run(self.arcs[o], 4.0 * self.eps)) &&
          self.sheet_holds(sheets[i], p(0.5)) {
          drawn.push(h.arc)
          new[i] = drawn
        }
      }
    }
  }
}

///|
/// The faces without the flaps: two that face opposite ways with one and the same boundary,
/// within the tolerance of each other all over, enclose nothing.
fn Work::without_flaps(self : Work, sheets : Array[Sheet]) -> Array[Sheet] {
  let arcs = sheets.map(s => {
    let l = s.loops.flatten().map(h => h.arc)
    l.sort()
    l
  })
  let gone = Array::make(sheets.length(), false)
  for i, s in sheets {
    let f = self.faces[s.face]
    if gone[i] || f.op != 0 || f.srf is Other(_) {
      continue
    }
    for j, t in sheets {
      let g = self.faces[t.face]
      if gone[j] || g.op == f.op || arcs[i] != arcs[j] || g.srf is Other(_) {
        continue
      }
      let inner = inner_points(f.srf, s.loops.map(l => self.loop_chart(f, l)))
      if !inner.is_empty() &&
        inner
        .iter()
        .all(x => {
          let p = f.srf.lift(x.0)
          let way = f.outward(p).dot(g.outward(p)) *
            (if s.forward == f.out { 1.0 } else { -1.0 }) *
            (if t.forward == g.out { 1.0 } else { -1.0 })
          g.srf.dist(p).abs() <= self.eps && way < 0.0
        }) {
        gone[i] = true
        gone[j] = true
        break
      }
    }
  }
  let out = []
  for i, s in sheets {
    if !gone[i] {
      out.push(s)
    }
  }
  out
}

///|
/// The arcs that hang together with the face's boundary or go round.
fn Work::anchored(
  self : Work,
  halves : Array[Half],
  drawn : Array[Int32],
) -> Array[Int32] {
  // vertices that hang together, all of the boundary as one
  let up : Map[Int32, Int32] = Map([])
  let top = (v : Int32) => {
    let mut v = v
    while up.get(v) is Some(u) && u != v {
      v = u
    }
    v
  }
  let edge = -1
  for h in halves {
    let a = self.arcs[h.arc]
    up[a.v0] = edge
    up[a.v1] = edge
  }
  let round : Map[Int32, Bool] = Map([])
  for id in drawn {
    let a = self.arcs[id]
    let (x, y) = (top(a.v0), top(a.v1))
    if x == y {
      round[x] = true
    } else {
      // (the boundary stays the top)
      let (x, y) = if y == edge { (y, x) } else { (x, y) }
      up[y] = x
      if round.contains(y) {
        round[x] = true
      }
    }
  }
  drawn.filter(id => {
    let t = top(self.arcs[id].v0)
    t == edge || round.contains(t)
  })
}
