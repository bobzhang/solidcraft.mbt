// Not a port (see error.mbt), but its rules are the original's
// (solidcore-kernel/src/boolean/merge/p1.rs `boolean_post_process`): an edge where the two
// bodies met goes when the same surface runs on across it, and its faces become one; a
// vertex the operation made goes when one curve runs on through it.

///|
/// One face of the result.
priv struct Sheet {
  /// The face it is written as.
  face : Int32
  /// Every operand face it holds a part of.
  members : Array[Int32]
  /// Whether its natural normal points out of the result.
  forward : Bool
  mut loops : Array[Array[Half]]
  /// Whether it is its operand's face unchanged.
  mut whole : Bool
}

///|
/// The kept parts as faces.
fn Work::keep(self : Work, parts : Array[Part], op : Op) -> Array[Sheet] {
  let count : Map[Int32, Int32] = Map([])
  for p in parts {
    count[p.face] = count.get_or_default(p.face, 0) + 1
  }
  let out = []
  for p in parts {
    let f = self.faces[p.face]
    if op.keeps(f.op == 0, p.side) is Some(flip) {
      out.push({
        face: p.face,
        members: [p.face],
        forward: f.out != flip,
        loops: p.loops,
        whole: count.get_or_default(p.face, 0) == 1,
      })
    }
  }
  out
}

///|
/// Which sheets use each arc.
fn uses_of(sheets : Array[Sheet]) -> Map[Int32, Array[(Int32, Half)]] {
  let uses : Map[Int32, Array[(Int32, Half)]] = Map([])
  for i, s in sheets {
    for l in s.loops {
      for h in l {
        match uses.get(h.arc) {
          Some(u) => u.push((i, h))
          None => uses[h.arc] = [(i, h)]
        }
      }
    }
  }
  uses
}

///|
fn root(up : Array[Int32], i : Int32) -> Int32 {
  let mut i = i
  while up[i] != i {
    up[i] = up[up[i]]
    i = up[i]
  }
  i
}

///|
/// Which of the face's whole turns the angles lie at an end of, within `slack`.
fn Fac::seams_at(
  self : Fac,
  angle : @values.Vec2,
  slack : Double,
) -> (Bool, Bool) {
  let (a, b) = self.map.angles()
  let on = (range : (Double, Double), th : Double) => {
    let (lo, hi) = range
    if !(hi > lo) {
      // no turn that way at all
      false
    } else if self.winds() {
      // (its ends lie apart)
      (th - lo).abs() < slack || (th - hi).abs() < slack
    } else {
      hi - lo > TAU - 1.0e-9 && (near_angle(th, lo) - lo).abs() < slack
    }
  }
  (on(a, angle.x), on(b, angle.y))
}

///|
/// The angle that is nothing at a point: what the tolerance is on a cylinder or a cone there,
/// as another body's seam may lie beside this one's by that much.
fn Work::slack(self : Work, f : Fac, p : @values.Vec3) -> Double {
  match f.srf {
    Cylinder(a, ..) | Cone(a, ..) =>
      match a.turn(p) {
        Some((rho, _)) if rho > 1.0e3 * self.eps => dmax(1.0e-7, self.eps / rho)
        _ => 1.0e-7
      }
    _ => 1.0e-7
  }
}

///|
/// Whether the point of the face's surface lies on a seam of it.
fn Work::on_seam(self : Work, f : Fac, p : @values.Vec3) -> Bool {
  let (a, b) = f.seams_at(
    f.srf.angles_of(self.chart_in(f, p)),
    self.slack(f, p),
  )
  a || b
}

///|
/// Whether the arc runs along a seam of the face, and doesn't only cross one half way.
fn Work::runs_on_seam(self : Work, f : Fac, a : Arc) -> Bool {
  [0.5, 0.3, 0.7]
  .iter()
  .all(k => self.on_seam(f, a.crv.at(a.t0 + k * (a.t1 - a.t0))))
}

///|
/// Whether a sheet's whole boundary lies on a surface, as near as a body's edges may lie by its
/// faces: two faces tilted by next to nothing are one along the edge between them and part far
/// from it. (A net or a wall ends where its face does, so this tells nothing of those.)
fn Work::reaches(self : Work, s : Sheet, srf : Srf) -> Bool {
  if !(srf
    is (Plane(..)
    | Cylinder(_, ..)
    | Cone(_, ..)
    | Sphere(_, ..)
    | Torus(_, ..))) {
    return true
  }
  s.loops
  .iter()
  .all(l => {
    l
    .iter()
    .all(h => {
      let a = self.arcs[h.arc]
      [a.t0, 0.5 * (a.t0 + a.t1), a.t1]
      .iter()
      .all(t => srf.dist(a.crv.at(t)).abs() <= 2.0 * self.eps)
    })
  })
}

///|
/// Whether the record gives the face's ring by no more than its net.
fn Fac::by_form(self : Fac) -> Bool {
  self.srf is Torus(_, ..) &&
  self.rec.surface is (Spline(..) | RationalSpline(..))
}

///|
/// Whether an edge of the other body on this ring stays there though the ring runs on: where
/// either record gives no more than the net of a rounding, as of the mirror image of one, and
/// the original doesn't see that the two are parts of one ring; and where the other's part goes
/// beyond this one's, as over a gap that a hole left in it.
fn Work::shows_a_net(self : Work, a : Arc, f : Fac) -> Bool {
  guard f.srf is Torus(_, ..) else { return false }
  let p = a.middle()
  self.faces
  .iter()
  .any(g => {
    g.op != f.op &&
    g.srf is Torus(_, ..) &&
    (g.by_form() || f.by_form() || !self.one_turn(f, g)) &&
    g.box.holds(p, self.eps) &&
    g.loops
    .iter()
    .any(l => {
      l
      .iter()
      .any(u => {
        let e = self.edges[u.edge]
        e.box.holds(p, self.eps) && e.crv.nearest(p, e.t0, e.t1).1 <= self.eps
      })
    })
  })
}

///|
/// Whether an edge is another ball's seam on this one that comes to a pole of both: the
/// original leaves it, beside the ball's own.
fn Work::halves_a_ball(self : Work, a : Arc, f : Fac) -> Bool {
  guard f.srf is Sphere(x, ..) && a.src is Piece(k) else { return false }
  let e = self.edges[k]
  guard e.op != f.op &&
    e.faces is [i, .. rest] &&
    rest.iter().all(j => j == i) &&
    self.faces[i].srf is Sphere(_, ..) else {
    return false
  }
  [a.v0, a.v1]
  .iter()
  .any(v => !(x.turn(self.verts[v]) is Some((rho, _)) && rho > self.eps))
}

///|
/// Whether a face on a flat net comes to all four of its ends.
fn Work::fills(self : Work, f : Fac, w : Net) -> Bool {
  let slack = 10.0 * self.eps
  let ends = Array::make(4, false)
  for l in f.loops {
    for u in l {
      let e = self.edges[u.edge]
      for t in e.crv.stations(e.t0, e.t1, 8) {
        let q = w.foot(e.crv.at(t))
        let (a, b) = (q.j.u.len(), q.j.v.len())
        ends[0] = ends[0] || (q.u - w.lo.x) * a <= slack
        ends[1] = ends[1] || (w.hi.x - q.u) * a <= slack
        ends[2] = ends[2] || (q.v - w.lo.y) * b <= slack
        ends[3] = ends[3] || (w.hi.y - q.v) * b <= slack
      }
    }
  }
  !ends.contains(false)
}

///|
/// Joins faces over the edges where the bodies met on one surface.
fn Work::merge_faces(
  self : Work,
  sheets : Array[Sheet],
) -> (Array[Sheet], Map[Int32, Bool]) raise BooleanError {
  let uses = uses_of(sheets)
  let up = Array::makei(sheets.length(), i => i)
  let gone : Map[Int32, Bool] = Map([])
  let touched : Map[Int32, Bool] = Map([])
  let seams = []
  let waiting = []
  let (lent, gives) = self.lent(sheets, uses)
  for id, u in uses {
    let a = self.arcs[id]
    if !(a.on_a && a.on_b) || u.length() != 2 {
      continue
    }
    let (i, h) = u[0]
    let (j, k) = u[1]
    let (s, t) = (sheets[i], sheets[j])
    let (f, g) = (self.faces[s.face], self.faces[t.face])
    // where bodies touch, a curve that is none of the other face's is no edge of a flat one
    if a.soft && f.srf.turns() {
      continue
    }
    if h.bound && k.bound && s.face == t.face && f.srf.turns() {
      // its own seam
      continue
    }
    if s.face == t.face && gives.contains(i) != gives.contains(j) {
      // (a stretch of a wall that goes to the plane it lies in, and the rest of the wall)
      continue
    }
    if self.shows_a_net(a, f) ||
      self.shows_a_net(a, g) ||
      self.halves_a_ball(a, f) {
      continue
    }
    let p = a.middle()
    if s.face != t.face {
      let on = (f : Fac) => f.srf.turns() && self.on_seam(f, p)
      if f.op == g.op && on(f) && on(g) {
        // two faces of one body with their surface's seam between them
        continue
      }
      if lent.get(id) is Some((strip, plane)) {
        let (x, y) = (root(up, strip), root(up, plane))
        if x != y {
          up[x] = y
        }
        gone[id] = true
        touched[a.v0] = true
        touched[a.v1] = true
        continue
      }
      if same_surface(f.srf, g.srf, p, a.box.diagonal(), self.eps) is None &&
        same_within(f.srf, g.srf, a.box, self.eps) is None {
        continue
      }
      if !self.reaches(s, g.srf) || !self.reaches(t, f.srf) {
        // one where they meet, but not all over
        continue
      }
      let n = f.outward(p).scale(if s.forward == f.out { 1.0 } else { -1.0 })
      let m = g.outward(p).scale(if t.forward == g.out { 1.0 } else { -1.0 })
      if n.dot(m) < 0.0 {
        continue
      }
      if f.map is Direct(v) && g.map is Direct(w) && f.srf is Plane(..) {
        waiting.push((id, (i, v), (j, w)))
        continue
      }
    }
    let (x, y) = (root(up, i), root(up, j))
    // the first body's earliest face gives the surface, or else the one that takes the other
    // in: a full turn a part of one
    let (kept, lost) = if x < y { (x, y) } else { (y, x) }
    let one = self.faces[sheets[kept].face]
    let two = self.faces[sheets[lost].face]
    let turned = if sheets[kept].face == sheets[lost].face ||
      self.one_turn(one, two) {
      false
    } else if one.srf is (Cylinder(_, ..) | Cone(_, ..)) &&
      self.one_turn(two, one) {
      true
    } else {
      continue
    }
    if (a.src is Cut(_, m, n) && m == n) || f.srf.turns() {
      seams.push(id)
    } else {
      gone[id] = true
    }
    touched[a.v0] = true
    touched[a.v1] = true
    if turned {
      up[kept] = lost
    } else if x != y {
      up[lost] = kept
    }
  }
  // Two faces on flat nets, when all else has joined. A net ends, so the pieces on one side must
  // lie on the other's net; but a face that has joined another is a plane from then on, and so
  // to the original is one that an earlier cut has left short of an end of its net.
  let mut more = true
  while more {
    more = false
    for pair in waiting {
      let (id, (i, v), (j, w)) = pair
      if gone.contains(id) {
        continue
      }
      let (x, y) = (root(up, i), root(up, j))
      let free = (r : Int32, i : Int32, own : Net, other : Net) => {
        let mut on = true
        for k, s in sheets {
          if root(up, k) == r {
            if s.face != sheets[i].face {
              return true
            }
            on = on && self.sheet_on(s, other)
          }
        }
        on || !self.fills(self.faces[sheets[i].face], own)
      }
      if x == y || free(x, i, v, w) || free(y, j, w, v) {
        let a = self.arcs[id]
        gone[id] = true
        touched[a.v0] = true
        touched[a.v1] = true
        if x < y {
          up[y] = x
        } else if y < x {
          up[x] = y
        }
        more = true
      }
    }
  }
  // what lies on the written face's seam stays, a seam run on over the other body too
  for id in seams {
    let a = self.arcs[id]
    guard uses.get(id) is Some(u) else { continue }
    let f = self.faces[sheets[root(up, u[0].0)].face]
    if !self.runs_on_seam(f, a) {
      gone[id] = true
    }
  }
  if gone.is_empty() {
    return (sheets, touched)
  }
  // slits: edges with one face on both sides now (one that face had before too goes only
  // when the face was joined to another, as the original looks at joined faces' edges again)
  let slits : Map[(Int32, Int32), Bool] = Map([])
  for id, u in uses {
    if gone.contains(id) || self.arcs[id].soft {
      continue
    }
    if u.length() > 2 {
      // where the body touches itself, one of the edges there
      for x in 0..<u.length() {
        for y in (x + 1)..<u.length() {
          let (i, h) = u[x]
          let (j, k) = u[y]
          let r = root(up, i)
          if h.edge >= 0 &&
            h.edge == k.edge &&
            h.forward != k.forward &&
            r == root(up, j) &&
            self.joined(up, r) &&
            !self.faces[sheets[r].face].srf.turns() {
            slits[(id, h.edge)] = true
          }
        }
      }
      continue
    }
    guard u is [(i, h), (j, k)] else { continue }
    let r = root(up, i)
    if r != root(up, j) || (i == j && !self.joined(up, r)) {
      continue
    }
    let f = self.faces[sheets[r].face]
    let a = self.arcs[id]
    if f.srf.turns() && h.bound && k.bound && sheets[i].face == sheets[j].face {
      // a seam: the written face's own stays
      if self.runs_on_seam(f, a) {
        continue
      }
    } else if f.srf.turns() && self.runs_on_seam(f, a) {
      // the first's, run on over the second
      continue
    } else if i == j && f.srf.turns() {
      continue
    }
    gone[id] = true
    touched[a.v0] = true
    touched[a.v1] = true
  }
  // each joined face walked again
  let groups : Map[Int32, Array[Int32]] = Map([])
  for i in 0..<sheets.length() {
    let r = root(up, i)
    match groups.get(r) {
      Some(g) => g.push(i)
      None => groups[r] = [i]
    }
  }
  let goes = (h : Half) => {
    gone.contains(h.arc) || slits.contains((h.arc, h.edge))
  }
  let changed = (i : Int32) => {
    sheets[i].loops.iter().any(l => l.iter().any(goes))
  }
  let out = []
  for r, group in groups {
    if group.length() == 1 && !changed(r) {
      out.push(sheets[r])
      continue
    }
    let s = sheets[r]
    let f = self.faces[s.face]
    let halves = []
    let members = []
    for i in group {
      let t = sheets[i]
      for m in t.members {
        if !members.contains(m) {
          members.push(m)
        }
      }
      let turned = t.forward != s.forward
      for l in t.loops {
        // (on a surface that goes round more than once a point tells no angle: the face's own
        // arcs keep theirs, and the others' follow from these along the loop)
        let own = if f.winds() && t.face == s.face {
          self.loop_angles(f, l)
        } else {
          l.map(h => h.angle)
        }
        let l = l.mapi((k, h) => { ..h, angle: own[k], })
        let l = if turned {
          l.rev().map(h => { ..h, forward: !h.forward, })
        } else {
          l
        }
        for h in l {
          if !goes(h) {
            halves.push(
              if t.face == s.face {
                h
              } else if f.winds() {
                { ..h, angle: unknown, }
              } else {
                { ..h, angle: self.angle_on(f, h), }
              },
            )
          }
        }
      }
    }
    if halves.is_empty() {
      raise NotCovered("faces that merge into a closed one without an edge")
    }
    let regions = self.regions(f, self.walk(f, halves))
    let parts = if group.length() == 1 || regions.length() == 1 {
      regions.map(_ => members)
    } else {
      across_seams(
        regions,
        regions.map(loops => {
          self.members_of(f, sheets, group, loops, regions, members)
        }),
      )
    }
    for n, loops in regions {
      out.push({
        face: s.face,
        members: parts[n],
        forward: s.forward,
        loops,
        whole: false,
      })
    }
  }
  (out, touched)
}

///|
/// The faces each region is made of, where only the surface's seam lies between some: SolidCraft
/// joins those first and cuts them there after, so each is of all that the others are of.
fn across_seams(
  regions : Array[Array[Array[Half]]],
  members : Array[Array[Int32]],
) -> Array[Array[Int32]] {
  let up = Array::makei(regions.length(), i => i)
  let first : Map[Int32, Int32] = Map([])
  for n, loops in regions {
    for h in loops.flatten() {
      match first.get(h.arc) {
        Some(m) => {
          let (x, y) = (root(up, m), root(up, n))
          if x != y {
            up[y] = x
          }
        }
        None => first[h.arc] = n
      }
    }
  }
  Array::makei(regions.length(), n => {
    let all = members[n].copy()
    for m in 0..<regions.length() {
      if m != n && root(up, m) == root(up, n) {
        for one in members[m] {
          if !all.contains(one) {
            all.push(one)
          }
        }
      }
    }
    all
  })
}

///|
fn Work::joined(_self : Work, up : Array[Int32], r : Int32) -> Bool {
  let mut n = 0
  for i in 0..<up.length() {
    if root(up, i) == r {
      n += 1
    }
  }
  n > 1
}

///|
/// The operand faces that make up one of a group's regions: those that gave its boundary,
/// and those that lie within it with nothing left of their own; all of the group's when
/// there are none.
fn Work::members_of(
  self : Work,
  f : Fac,
  sheets : Array[Sheet],
  group : Array[Int32],
  loops : Array[Array[Half]],
  regions : Array[Array[Array[Half]]],
  all : Array[Int32],
) -> Array[Int32] {
  let has = (region : Array[Array[Half]], arc : Int32) => {
    region.iter().any(m => m.iter().any(k => k.arc == arc))
  }
  let mut paths = None
  let out = []
  for i in group {
    let t = sheets[i]
    let arcs = t.loops.flatten().map(h => h.arc)
    let mine = if arcs.iter().any(a => has(loops, a)) {
      true
    } else if arcs.is_empty() ||
      arcs.iter().any(a => regions.iter().any(r => has(r, a))) {
      false
    } else {
      // every edge of it is gone, so the middle of any is inside
      let within = match paths {
        Some(p) => p
        None => {
          let p = loops.map(l => self.loop_chart(f, l))
          paths = Some(p)
          p
        }
      }
      let p = self.arcs[arcs[0]].middle()
      let near = match loops {
        [[h, ..], ..] if !h.angle.x.is_nan() => h.angle
        _ => f.middle
      }
      let q = if f.winds() { self.chart_in(f, p) } else { f.srf.chart(p, near) }
      inside_path(f.srf, within, q)
    }
    if mine && !out.contains(t.face) {
      out.push(t.face)
    }
  }
  if out.is_empty() {
    all
  } else {
    out
  }
}

///|
/// Whether two faces on one turning surface may become one: the first's own angles must
/// hold the second's.
fn Work::one_turn(self : Work, f : Fac, g : Fac) -> Bool {
  if !f.srf.turns() {
    return true
  }
  let (one, two) = f.map.angles()
  let out = (range : (Double, Double), th : Double) => {
    let (lo, hi) = range
    hi - lo <= TAU - 1.0e-9 && hi > lo && (th < lo - 1.0e-9 || th > hi + 1.0e-9)
  }
  for l in g.loops {
    for u in l {
      let e = self.edges[u.edge]
      for t in [e.t0, 0.5 * (e.t0 + e.t1), e.t1] {
        let th = f.srf.angles_of(f.srf.chart(e.crv.at(t), f.middle))
        if out(one, th.x) ||
          (f.srf is (Torus(_, ..) | Net(_)) && out(two, th.y)) {
          return false
        }
      }
      if self.passes(f, e) {
        return false
      }
    }
  }
  true
}

///|
/// Whether an edge on the surface of a part of a cylinder, a cone or a ring passes over one of
/// the part's ends along its turn: between its samples it may run over a narrow gap.
fn Work::passes(self : Work, f : Fac, e : Edg) -> Bool {
  guard f.srf is (Cylinder(_, ..) | Cone(_, ..) | Torus(_, ..)) &&
    f.srf.axis() is Some(a) else {
    return false
  }
  let (lo, hi) = f.map.angles().0
  if hi - lo > TAU - 1.0e-9 || !(hi > lo) {
    return false
  }
  for th in [lo, hi] {
    let (out, t) = a.spoke(th)
    guard curve_field(
        e.crv,
        e.t0,
        e.t1,
        p => ((p - a.o).dot(t), t),
        if e.crv is Line(_, _) {
          0
        } else {
          1
        },
        self.eps,
      )
      is At(ts) else {
      continue
    }
    for s in ts {
      let p = e.crv.at(s)
      if (p - a.o).dot(out) > 0.0 && !self.at_end(e, p) {
        return true
      }
    }
  }
  false
}

///|
/// The chart angles on `f` of a half arc from another face: along a seam, the side the
/// region lies on.
fn Work::angle_on(self : Work, f : Fac, h : Half) -> @values.Vec2 {
  if !f.srf.turns() {
    return @values.vec2_zero
  }
  let a = self.arcs[h.arc]
  let t = 0.5 * (a.t0 + a.t1)
  let (p, d, _) = a.crv.ders(t)
  let th = f.srf.angles_of(self.chart_in(f, p))
  let (first, second) = f.seams_at(th, self.slack(f, p))
  if !first && !second {
    return th
  }
  let (one, two) = f.map.angles()
  // the region lies left of the way it runs, seen from the natural normal
  let left = f.srf.grad(p).scale(f.sign).cross(if h.forward { d } else { -d })
  guard f.srf.turning(p) is Some(e) else { return th }
  let side = (range : (Double, Double), e : @values.Vec3) => {
    if left.dot(e) > 0.0 {
      range.0
    } else {
      range.1
    }
  }
  {
    x: if first {
      side(one, e)
    } else {
      th.x
    },
    y: if second {
      side(two, f.srf.grad(p).cross(e))
    } else {
      th.y
    },
  }
}

///|
/// The angle of a point round an axis, from 0 to a whole turn.
fn turn_of(a : Axis, p : @values.Vec3) -> Double {
  let (u, w, _) = a.in_frame(p)
  let t = @det.atan2(w, u)
  if t < -1.0e-9 {
    t + TAU
  } else {
    t
  }
}

///|
/// Where a point comes on the circle round an axis that a flat face square to it cuts: the
/// original clips the circle to the rectangle round the face, side by side, and takes it from
/// each way in to the next way out, parted where its angle starts.
fn Work::on_circle(
  self : Work,
  f : Fac,
  a : Axis,
  p : @values.Vec3,
  round~ : Bool,
) -> Double {
  guard f.srf is Plane(o~, x~, y~, n~) else { return 0.0 }
  let of = (p : @values.Vec3) => {
    let d = p - o
    (d.dot(x), d.dot(y))
  }
  let turn = (p : @values.Vec3) => turn_of(a, p)
  if round {
    return turn(p)
  }
  let far = 1.0e300
  let mut u0 = far
  let mut u1 = -far
  let mut v0 = far
  let mut v1 = -far
  for l in f.loops {
    for u in l {
      let e = self.edges[u.edge]
      let steps = if e.crv is Line(_, _) { 1 } else { 256 }
      for i in 0..<=steps {
        let q = of(
          e.crv.at(e.t0 + i.to_double() / steps.to_double() * (e.t1 - e.t0)),
        )
        u0 = dmin(u0, q.0)
        u1 = dmax(u1, q.0)
        v0 = dmin(v0, q.1)
        v1 = dmax(v1, q.1)
      }
    }
  }
  // the centre, in the face
  let (_, _, h) = a.in_frame(p)
  let m = along(a.o, h, a.z)
  let (cu, cv) = of(m)
  let r = p.dist(m)
  // where the circle goes through each side, along it, and whether inwards there for one that
  // turns left
  let hits : Array[(Double, Bool)] = []
  for side in 0..<4 {
    let (d, from, to) = match side {
      0 => (v0 - cv, u0 - cu, u1 - cu)
      1 => (u1 - cu, v0 - cv, v1 - cv)
      2 => (v1 - cv, u1 - cu, u0 - cu)
      _ => (u0 - cu, v1 - cv, v0 - cv)
    }
    guard d.abs() < r - 1.0e-9 else { continue }
    let half = (r * r - d * d).sqrt()
    let two = if to > from { [-half, half] } else { [half, -half] }
    for s in two {
      if (s - from) * (s - to) <= 1.0e-12 {
        let (u, w) = if side % 2 == 0 { (s, d) } else { (d, s) }
        // (the way on is (-w, u))
        let into = match side {
          0 => u > 0.0
          1 => w > 0.0
          2 => u < 0.0
          _ => w < 0.0
        }
        hits.push((turn(along(along(m, u, x), w, y)), into))
      }
    }
  }
  let t = turn(p)
  let count = hits.length()
  if count < 2 {
    return t
  }
  let left = a.z.dot(n) > 0.0
  let mut part = 0.0
  let near = 1.0e-6
  for i, hit in hits {
    guard hit.1 == left else { continue }
    let end = hits[if left { (i + 1) % count } else { (i + count - 1) % count }].0
    let pieces = if hit.0 <= end {
      [(hit.0, end)]
    } else {
      [(0.0, end), (hit.0, TAU)]
    }
    for piece in pieces {
      part += 10.0
      for t in [t, t + TAU, t - TAU] {
        if t >= piece.0 - near && t <= piece.1 + near {
          return part + t - piece.0
        }
      }
    }
  }
  1.0e6 + t
}

///|
/// The vertices in the order the original makes them: the first body's own, then the rest face
/// by face of the first body and of the second, and where one pair of faces has several, along
/// where the two meet.
fn Work::as_met(
  self : Work,
  touched : Map[Int32, Bool],
) -> Array[(Int32, Int32, Int32)] {
  let own : Map[Int32, Bool] = Map([])
  // the first face of each body at the vertex, and where on the first body's edge it is
  let pairs : Map[Int32, (Int32, Int32, Double)] = Map([])
  let far = self.faces.length()
  // (the first body's faces are read first)
  let first = self.faces.iter().filter(f => f.op == 0).count()
  let note = (v : Int32, op : Int32, f : Int32, t : Double) => {
    if touched.contains(v) {
      let (a, b, s) = pairs.get_or_default(v, (far, far, 0.0))
      pairs[v] = if op == 0 {
        (if f < a { f } else { a }, b, if t.is_nan() { s } else { t })
      } else {
        (a, if f < b { f } else { b }, s)
      }
    }
  }
  for e in self.edges {
    let at = e.cuts.copy()
    at.push((0.0 / 0.0, e.v0))
    at.push((0.0 / 0.0, e.v1))
    if e.op == 1 {
      own[e.v0] = true
      own[e.v1] = true
    }
    for c in at {
      for f in e.faces {
        note(c.1, e.op, f, c.0)
      }
    }
  }
  for c in self.pierced {
    note(c.1, self.faces[c.0].op, c.0, 0.0 / 0.0)
  }
  // the second body's first face at `p`, for a corner of the first body that lies in it
  let under = (p : @values.Vec3, from : Int32) => {
    for i in from..<far {
      let g = self.faces[i]
      if g.box.holds(p, self.eps) && g.srf.dist(p).abs() < self.eps {
        return i
      }
    }
    far
  }
  // whether a face lies on from `p` along `z`, with nothing of it before
  let beyond = (f : Fac, p : @values.Vec3, z : @values.Vec3) => {
    let mut low = 1.0e300
    for l in f.loops {
      for u in l {
        let e = self.edges[u.edge]
        for i in 0..<9 {
          let t = e.t0 + i.to_double() / 8.0 * (e.t1 - e.t0)
          low = dmin(low, (e.crv.at(t) - p).dot(z))
        }
      }
    }
    low > -self.eps
  }
  // where the edges of a face come to a vertex first, one after the other
  let round = (i : Int32, v : Int32) => {
    let mut n = 0.0
    let seen : Map[Int32, Bool] = Map([])
    for l in self.faces[i].loops {
      for u in l {
        guard !seen.contains(u.edge) else { continue }
        seen[u.edge] = true
        let e = self.edges[u.edge]
        if e.v0 == v {
          return Some(n)
        }
        for c in e.cuts {
          if c.1 == v {
            return Some(n + (c.0 - e.t0) / (e.t1 - e.t0))
          }
        }
        if e.v1 == v {
          return Some(n + 1.0)
        }
        n += 2.0
      }
    }
    None
  }
  let keys = touched
    .keys()
    .map(v => {
      let (a, b, t) = pairs.get_or_default(v, (far, far, 0.0))
      if own.contains(v) {
        return (v, -1, 0, 0.0)
      }
      let b = if b == far { under(self.verts[v], first) } else { b }
      // where a round wall only comes up to the second body's first face, the original finds the
      // two points there on two of its sides and none on the others (read off its answers: that
      // of least u and that of greatest v)
      let b = if a < far &&
        b == first &&
        self.faces[a].srf is (Cylinder(x, ..) | Cone(x, ..)) &&
        self.faces[b].srf is Plane(x=u, y=w, n~, ..) &&
        x.z.dot(n).abs() < 1.0e-9 &&
        (
          (
            beyond(self.faces[b], self.verts[v], u) &&
            u.dot(x.z).abs() > 0.999999
          ) ||
          (
            beyond(self.faces[b], self.verts[v], -w) &&
            w.dot(x.z).abs() > 0.999999
          )
        ) {
        let next = under(self.verts[v], b + 1)
        if next < far {
          next
        } else {
          b
        }
      } else {
        b
      }
      if a < far && b < far {
        let (f, g) = (self.faces[a], self.faces[b])
        let p = self.verts[v]
        let n = g.srf.grad(p).scale(g.sign)
        match (f.srf, g.srf) {
          (Plane(_), Plane(_)) => {
            let along = f.srf.grad(p).scale(f.sign).cross(n)
            if along.dot(along) > 1.0e-18 {
              return (v, a, b, along.dot(p))
            }
            // in one plane: the first face's edges in turn, then the second's
            match round(a, v) {
              Some(t) => return (v, a, b, t)
              None => if round(b, v) is Some(t) { return (v, a, b, 1.0e6 + t) }
            }
          }
          // two lines; a cone's crossings come in the order of its rim
          (Cylinder(x, ..), Plane(_)) if x.z.dot(n).abs() < 1.0e-9 =>
            return (v, a, b, -f.sign * x.z.cross(n).dot(p))
          (Cylinder(x, ..), Cylinder(y, ..)) if x.z.dot(y.z).abs() >
            1.0 - 1.0e-12 =>
            return (v, a, b, f.sign * x.z.cross(y.o - x.o).dot(p))
          // (a cone's by the angle round it, falling at the second body's first face)
          (Cone(x, ..), Plane(_)) if x.z.dot(n).abs() < 1.0e-9 => {
            let angle = turn_of(x, p)
            return (v, a, b, if b == first { -angle } else { angle })
          }
          (Plane(_), Cylinder(x, ..) | Cone(x, ..))
          | (Cylinder(x, ..) | Cone(x, ..), Plane(_)) => {
            let flat = if f.srf is Plane(_) { f } else { g }
            if x.z.dot(n).abs() > 1.0 - 1.0e-12 ||
              (f.srf is Plane(n~, ..) && x.z.dot(n).abs() > 1.0 - 1.0e-12) {
              let t = self.on_circle(
                flat,
                x,
                p,
                round=b == first && g.srf is Plane(_),
              )
              return (v, a, b, t)
            }
            return (v, a, b, turn_of(x, p))
          }
          _ => ()
        }
      }
      (v, a, b, t)
    })
    .collect()
  keys.sort_by((x, y) => {
    let c = x.1.compare(y.1)
    let c = if c == 0 { x.2.compare(y.2) } else { c }
    let c = if c == 0 { x.3.compare(y.3) } else { c }
    if c == 0 {
      x.0.compare(y.0)
    } else {
      c
    }
  })
  keys.map(k => (k.0, k.1, k.2))
}

///|
/// Removes the vertices the operation made where one curve runs on through them.
///
/// Not all, as the original doesn't: it takes two edges for one curve only where both have the
/// same parameter at the vertex (`is_topological_vertex`; straight ones may differ), and gives
/// the edge it makes of two pieces of a circle or a closed curve a parameter of its own (those
/// of an open spline keep theirs). So such pieces joined once aren't joined again, and of two
/// points where a tool that lies flush with a face crosses its rim, one stays. Where the edges of
/// both bodies only run along each other the original has no point at all, and they all go.
fn Work::merge_edges(
  self : Work,
  sheets : Array[Sheet],
  touched : Map[Int32, Bool],
  op : Op,
  trims : Bool,
) -> Array[CrossedRim] {
  let ends : Map[Int32, Array[Int32]] = Map([])
  let uses = uses_of(sheets)
  let both : Map[Int32, (Bool, Bool)] = Map([])
  for a in self.arcs {
    if uses.contains(a.id) {
      for v in [a.v0, a.v1] {
        match ends.get(v) {
          Some(e) => e.push(a.id)
          None => ends[v] = [a.id]
        }
      }
    }
    // wherever both bodies have an edge
    for v in [a.v0, a.v1] {
      let (one, two) = both.get_or_default(v, (false, false))
      both[v] = (one || a.on_a, two || a.on_b)
    }
  }
  for v, b in both {
    if b.0 && b.1 {
      touched[v] = true
    }
  }
  // or where one edge was cut and nothing else meets it
  for v, e in ends {
    if e is [i, j] &&
      i != j &&
      self.arcs[i].src is Piece(k) &&
      self.arcs[j].src is Piece(l) &&
      k == l {
      touched[v] = true
    }
  }
  let met = self.as_met(touched)
  let along = self.run_along(touched)
  let joined : Map[Int32, Bool] = Map([])
  let stayed = []
  // the second body's edges on the first one's flat faces
  let laid : Map[Int32, Bool] = Map([])
  let lies = (a : Arc) => {
    laid.contains(a.id) ||
    (
      a.src is Piece(k) &&
      self.edges[k].op == 1 &&
      a.crv is Conic(_) &&
      a.on_a &&
      self.faces
      .iter()
      .any(f => {
        f.op == 0 &&
        f.srf is Plane(_) &&
        f.box.holds(a.middle(), self.eps) &&
        [a.t0, 0.5 * (a.t0 + a.t1), a.t1]
        .iter()
        .all(t => f.srf.dist(a.crv.at(t)).abs() < self.eps)
      })
    )
  }
  for one in met {
    let v = one.0
    guard ends.get(v) is Some([i, j]) else { continue }
    if i == j {
      continue
    }
    let (i, j) = if i < j { (i, j) } else { (j, i) }
    let (a, b) = (self.arcs[i], self.arcs[j])
    guard uses.get(i) is Some(ua) && uses.get(j) is Some(ub) else { continue }
    if ua.length() != ub.length() {
      continue
    }
    if !along.contains(v) &&
      (joined.contains(i) || joined.contains(j)) &&
      !(self.line_of(a) is Some(_) && self.line_of(b) is Some(_)) {
      if a.crv is Conic(c) && c.a == c.b {
        stayed.push(c)
      }
      continue
    }
    // not where an edge comes to a seam; but the pieces of one straight seam are one
    let along_seam = (u : Array[(Int32, Half)], p : @values.Vec3) => {
      u.length() == 2 &&
      u
      .iter()
      .all(x => {
        let f = self.faces[sheets[x.0].face]
        f.srf is (Cylinder(_, ..) | Cone(_, ..)) && self.on_seam(f, p)
      })
    }
    let seam = (along_seam(ua, a.middle()) && along_seam(ub, b.middle())) ||
      // nor a ring's, cut where the other body only touched it: the original cuts it there in
      // a join, and only by a touch to the last digits; or where that has an edge too
      (
        ua.length() == 2 &&
        ua[0].0 == ua[1].0 &&
        self.faces[sheets[ua[0].0].face].srf is Torus(_, ..) &&
        a.src is Piece(k) &&
        b.src is Piece(l) &&
        k == l &&
        !(both.get(v) is Some((true, true))) &&
        !(op is Union && self.just_touches(sheets[ua[0].0].face, v))
      )
    if !seam &&
      ua.length() == 2 &&
      ua[0].0 == ua[1].0 &&
      self.faces[sheets[ua[0].0].face].srf.turns() {
      continue
    }
    if ua
      .iter()
      .any(u => {
        let f = self.faces[sheets[u.0].face]
        // nor on the end of an axis, where the seam and every angle meet
        let pole = f.srf
          is (Sphere(x, ..)
          | Cone(x, ..)
          | Spun({ a: x, .. })
          | Cap({ a: x, .. })) &&
          !(x.turn(self.verts[v]) is Some((rho, _)) && rho > self.eps)
        pole || (!seam && f.srf.turns() && self.on_seam(f, self.verts[v]))
      }) {
      continue
    }
    let on_flat = !trims && lies(a) && lies(b)
    let arc = match self.run_on(a, b, v) {
      Some(arc) => arc
      None => {
        guard self.run_round(a, b, v, laid=on_flat) is Some(arc) else {
          continue
        }
        arc
      }
    }
    let own = !trims &&
      !on_flat &&
      !along.contains(v) &&
      (
        a.crv is Conic(_) ||
        (match (a.src, b.src) {
          (Piece(k), Piece(l)) => k != l || self.edges[k].v0 == self.edges[k].v1
          (Cut(s, _, _), _) => s.closed
          _ => true
        })
      )
    let arc = if own { self.on_its_own(arc) } else { arc }
    self.arcs.push(arc)
    if own || joined.contains(i) || joined.contains(j) {
      joined[arc.id] = true
    } else if on_flat {
      laid[arc.id] = true
    }
    // in the loops: the first arc's halves become the new one's, the second's go
    let fresh = []
    for u in ua {
      let s = sheets[u.0]
      let f = self.faces[s.face]
      s.loops = s.loops.map(l => {
        let out = []
        for h in l {
          if h.arc == i {
            let angle = if h.angle.x.is_nan() || !f.srf.turns() {
              h.angle
            } else {
              f.srf.angles_of(f.srf.chart(arc.middle(), h.angle))
            }
            let h = { ..h, arc: arc.id, angle, }
            out.push(h)
          } else if h.arc != j {
            out.push(h)
          }
        }
        out
      })
      s.whole = false
      fresh.push((u.0, { ..u.1, arc: arc.id, }))
    }
    uses.remove(i)
    uses.remove(j)
    uses[arc.id] = fresh
    ends.remove(v)
    for end in [arc.v0, arc.v1] {
      if ends.get(end) is Some(e) {
        for k in 0..<e.length() {
          if e[k] == i || e[k] == j {
            e[k] = arc.id
          }
        }
      }
    }
  }
  // the circles with a point that stayed. Where a rim was whole before and a face in its own plane
  // crossed it, the point was the app's in 354 of 355 random bodies; elsewhere in 98 of 100.
  let rims : Array[CrossedRim] = []
  let far = self.faces.length()
  for c in stayed {
    let axis = c.x.cross(c.y)
    if rims.any(r => {
        r.center.dist(c.o) < self.eps && (r.radius - c.a).abs() < self.eps
      }) {
      continue
    }
    let on = (p : @values.Vec3) => {
      let d = p - c.o
      d.dot(axis).abs() < self.eps && (d.len() - c.a).abs() < self.eps
    }
    let whole = !self.edges.any(e => {
      e.v0 != e.v1 &&
      e.crv is Conic(d) &&
      d.a == d.b &&
      on(self.verts[e.v0]) &&
      on(self.verts[e.v1]) &&
      d.o.dist(c.o) < self.eps
    })
    let flat = met.any(k => {
      k.1 >= 0 &&
      k.1 < far &&
      k.2 < far &&
      self.faces[k.1].srf is Plane(_) &&
      self.faces[k.2].srf is Plane(_) &&
      on(self.verts[k.0])
    })
    rims.push({ center: c.o, axis, radius: c.a, proven: whole && flat, })
  }
  rims
}

///|
/// The vertices where an edge of one body only runs along one of the other, both on beyond them:
/// the original has none there.
fn Work::run_along(self : Work, touched : Map[Int32, Bool]) -> Map[Int32, Bool] {
  let at : Map[Int32, (Array[(Int32, Double)], Array[(Int32, Double)])] = Map([])
  for k, e in self.edges {
    for c in e.cuts {
      if touched.contains(c.1) {
        let two = match at.get(c.1) {
          Some(two) => two
          None => {
            let two : (Array[(Int32, Double)], Array[(Int32, Double)]) = (
              [],
              [],
            )
            at[c.1] = two
            two
          }
        }
        (if e.op == 0 { two.0 } else { two.1 }).push((k, c.0))
      }
    }
  }
  let out : Map[Int32, Bool] = Map([])
  for v, two in at {
    guard two is ([(k, _)], [(l, t)]) else { continue }
    let (e, f) = (self.edges[k], self.edges[l])
    // a twentieth of the second's length on, either way
    let step = 0.05 * (f.t1 - f.t0)
    if e.crv is Line(_, _) && f.crv is Line(_, _) {
      continue
    }
    if [t - step, t + step]
      .iter()
      .any(s => {
        s > f.t0 &&
        s < f.t1 &&
        e.crv.nearest(f.crv.at(s), e.t0, e.t1).1 < 10.0 * self.eps
      }) {
      out[v] = true
    }
  }
  out
}

///|
/// The arc with a parameter of its own in the record, from a frame turned to its start or, where
/// that is the frame it has, to its end: at its ends it doesn't run on into its neighbours (see
/// `merge_edges`), in later steps either.
fn Work::on_its_own(self : Work, a : Arc) -> Arc {
  guard a.crv is Conic(c) && a.v0 != a.v1 else { return a }
  let turned = (s : Double, k : Double) => {
    ..c,
    x: along(c.x.scale(k), s, c.y),
    y: along(c.y.scale(k), -s, c.x),
  }
  let span = a.t1 - a.t0
  let (d, t0) = if c.a != c.b {
    // half a turn on, unless it would then run on past the start, where the record's curve ends:
    // it keeps its parameter there
    let t = a.t0 - 0.5 * TAU
    let t = t - (t / TAU).floor() * TAU
    guard t + span <= TAU else { return a }
    (turned(0.0, -1.0), t)
  } else {
    let (s, k) = @det.sin_cos(a.t0)
    if k > 1.0 - 1.0e-9 {
      let (s, k) = @det.sin_cos(a.t1)
      (turned(s, k), TAU - span)
    } else {
      (turned(s, k), 0.0)
    }
  }
  let whole : Section = {
    crv: Conic(d),
    t0: 0.0,
    t1: TAU,
    closed: true,
    tangent: false,
    traced: false,
  }
  let arc = self.new_arc(
    Joined(whole, 0.0 / 0.0, 0.0 / 0.0),
    Conic(d),
    t0,
    t0 + span,
    a.v0,
    a.v1,
  )
  arc.on_a = a.on_a
  arc.on_b = a.on_b
  arc
}

///|
/// The parameters an arc's ends have in the operands' records.
fn Work::record_ends(self : Work, a : Arc) -> (Double, Double)? {
  match a.src {
    Piece(k) => {
      let e = self.edges[k]
      Some(
        (
          if a.t0 == e.t0 {
            e.rec.interval.0
          } else {
            e.record(a.t0)
          },
          if a.t1 == e.t1 {
            e.rec.interval.1
          } else {
            e.record(a.t1)
          },
        ),
      )
    }
    Joined(_, r0, r1) => Some((r0, r1))
    Cut(_, _, _) => None
  }
}

///|
/// The arc over two edges of one operand, or of both, that are parts of one circle or
/// ellipse with one parameter, as the vertex between them was left by an earlier step (the
/// original's `is_topological_vertex` asks for the same parameter there).
///
/// Where the edges are the second body's and lie on the first one's flat face (`laid`), the
/// original makes them anew, from one curve: there the parameters they had don't matter.
fn Work::run_round(
  self : Work,
  a : Arc,
  b : Arc,
  v : Int32,
  laid~ : Bool,
) -> Arc? {
  guard a.crv is Conic(c) && b.crv is Conic(d) else { return None }
  let laid = laid && c.a == c.b && d.a == d.b
  if c.o.dist(d.o) > 1.0e-9 * (1.0 + c.a) ||
    (if laid {
      c.x.cross(c.y).dist(d.x.cross(d.y)) > 1.0e-9
    } else {
      c.x.dist(d.x) > 1.0e-9 || c.y.dist(d.y) > 1.0e-9
    }) ||
    (c.a - d.a).abs() > 1.0e-9 * (1.0 + c.a) ||
    (c.b - d.b).abs() > 1.0e-9 * (1.0 + c.b) {
    return None
  }
  // (`c`: the axes of the one that leads)
  let (one, two, c) = if a.v1 == v && b.v0 == v {
    (a, b, c)
  } else if a.v0 == v && b.v1 == v {
    (b, a, d)
  } else {
    return None
  }
  guard self.record_ends(one) is Some((r0, r)) &&
    self.record_ends(two) is Some((s, r1)) else {
    return None
  }
  if !laid && !((r - s).abs() <= 1.0e-9 * (1.0 + r.abs())) {
    return None
  }
  let span = one.t1 - one.t0 + (two.t1 - two.t0)
  let closed = one.v0 == two.v1
  if span > TAU + 1.0e-9 || closed != (span > TAU - 1.0e-9) {
    return None
  }
  let span = if closed { TAU } else { span }
  // a circle's angle from where the arc starts; an ellipse's from its own axis
  let (crv, t0) = if c.a == c.b {
    let (s, k) = @det.sin_cos(one.t0)
    (
      { ..c, x: along(c.x.scale(k), s, c.y), y: along(c.y.scale(k), -s, c.x), },
      0.0,
    )
  } else {
    let t0 = one.t0 - (one.t0 / TAU).floor() * TAU
    if t0 + span > TAU {
      return None
    }
    (c, t0)
  }
  let whole : Section = {
    crv: Conic(crv),
    t0: 0.0,
    t1: TAU,
    closed: true,
    tangent: false,
    traced: false,
  }
  let arc = self.new_arc(
    Joined(whole, r0, r1),
    Conic(crv),
    t0,
    t0 + span,
    one.v0,
    two.v1,
  )
  arc.on_a = a.on_a && b.on_a
  arc.on_b = a.on_b && b.on_b
  Some(arc)
}

///|
/// The arc that runs through `v` over both, in the first's direction; `None` when their
/// curves differ there.
fn Work::run_on(self : Work, a : Arc, b : Arc, v : Int32) -> Arc? {
  // the parameter each has at v, and at its other end
  let (ta, sa, va) = if a.v1 == v {
    (a.t1, a.t0, a.v0)
  } else {
    (a.t0, a.t1, a.v1)
  }
  let (tb, sb, vb) = if b.v1 == v {
    (b.t1, b.t0, b.v0)
  } else {
    (b.t0, b.t1, b.v1)
  }
  let one = match (a.src, b.src) {
    (Piece(i), Piece(j)) => i == j
    (Cut(s, i, j), Cut(t, k, l)) =>
      physical_equal(s.crv, t.crv) && i == k && j == l
    _ => false
  }
  let mut far = sb
  // (over the start of a whole circle the parameters differ, and the vertex stays: the
  // original's `is_topological_vertex` asks for the same parameter)
  if one {
    if (ta - tb).abs() > 1.0e-9 * (1.0 + ta.abs()) || (sa < ta) == (sb < tb) {
      return None
    }
  } else {
    guard self.line_of(a) is Some((p, d)) && self.line_of(b) is Some(_) else {
      return None
    }
    if !(a.crv is Line(_, _)) {
      return self.straight_on(a, b, v)
    }
    let q = self.verts[vb]
    let l = d.dot(d)
    far = (q - p).dot(d) / l
    if along(p, far, d).dist(q) > 0.5 * self.eps ||
      along(p, ta, d).dist(self.verts[v]) > 0.5 * self.eps ||
      (sa < ta) == (far < ta) {
      return None
    }
  }
  let arc = if sa < far {
    self.new_arc(a.src, a.crv, sa, far, va, vb)
  } else {
    self.new_arc(a.src, a.crv, far, sa, vb, va)
  }
  arc.on_a = a.on_a && b.on_a
  arc.on_b = a.on_b && b.on_b
  Some(arc)
}

///|
/// The line an arc runs along, a spline too where it is straight, as the original asks
/// (`is_line`: to a thousandth of the tolerance): a sweep's and a loft's straight edges are
/// splines, and a vertex between two of them goes like one between lines. The edge's whole curve
/// has to be straight: the app keeps the ends of a straight stretch of a longer one.
fn Work::line_of(self : Work, a : Arc) -> (@values.Vec3, @values.Vec3)? {
  match a.crv {
    Line(p, d) => Some((p, d))
    Conic(_) => None
    Spline(s) => {
      let p = a.crv.at(a.t0)
      let d = a.crv.at(a.t1) - p
      let l = d.dot(d)
      guard l > self.eps * self.eps else { return None }
      let mut last = -inf
      let (from, to) = (s.knots[s.p], s.knots[s.ctrl.length()])
      for t in a.crv.stations(from, to, 8, per_span=8) {
        let q = a.crv.at(t) - p
        let f = q.dot(d) / l
        if !(q.dist(d.scale(f)) <= 1.0e-3 * self.eps) || f < last - 1.0e-9 {
          return None
        }
        last = f
      }
      Some((p, d))
    }
  }
}

///|
/// The line over two straight arcs that meet at `v` and go on there, in the first's direction.
fn Work::straight_on(self : Work, a : Arc, b : Arc, v : Int32) -> Arc? {
  let other = if b.v1 == v { b.v0 } else { b.v1 }
  let (from, to) = if a.v1 == v { (a.v0, other) } else { (other, a.v1) }
  let p = self.verts[from]
  let d = self.verts[to] - p
  let l = d.dot(d)
  let q = self.verts[v] - p
  let f = q.dot(d) / l
  guard from != to && f > 0.0 && f < 1.0 && q.dist(d.scale(f)) <= 0.5 * self.eps else {
    return None
  }
  let line = Crv::Line(p, d)
  let whole : Section = {
    crv: line,
    t0: 0.0,
    t1: 1.0,
    closed: false,
    tangent: false,
    traced: false,
  }
  let arc = self.new_arc(
    Joined(whole, 0.0 / 0.0, 0.0 / 0.0),
    line,
    0.0,
    1.0,
    from,
    to,
  )
  arc.on_a = a.on_a && b.on_a
  arc.on_b = a.on_b && b.on_b
  Some(arc)
}

///|
/// Whether the other body touches the face at the vertex with no depth at all.
fn Work::just_touches(self : Work, face : Int32, v : Int32) -> Bool {
  let f = self.faces[face]
  let p = self.verts[v]
  self.faces
  .iter()
  .any(g => {
    g.op != f.op &&
    g.box.holds(p, self.eps) &&
    !(g.srf is Other(_)) &&
    g.srf.dist(p).abs() < self.eps &&
    contact_from(f.srf, g.srf, p, 2.0e-2) is Some(c) &&
    c.off.abs() < 1.0e-8
  })
}
