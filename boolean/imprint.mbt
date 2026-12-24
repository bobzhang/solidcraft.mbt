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
/// Whether a point in the middle of the sheet's operand face lies in the sheet.
fn Work::sheet_holds(self : Work, s : Sheet, p : @values.Vec3) -> Bool {
  let f = self.faces[s.face]
  s.whole ||
  inside_path(
    f.srf,
    s.loops.map(l => self.loop_chart(f, l)),
    f.srf.chart(p, f.middle),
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
      let p = self.arcs[id].middle()
      guard ours.iter().find_first(i => self.sheet_holds(sheets[i], p))
        is Some(i) &&
        theirs.iter().find_first(i => self.sheet_holds(sheets[i], p)) is Some(j) &&
        !uses.contains(id) else {
        continue
      }
      for k in [i, j] {
        let l = new.get_or_init(k, () => [])
        if !l.contains(id) {
          l.push(id)
        }
      }
    }
  }
  if new.is_empty() {
    return sheets
  }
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
