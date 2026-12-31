// The plans are those of solidcore-blend's blend/run_out.rs (`plan_past_swallowed_edges`,
// `onto_faces_beyond`): what blends that leave nothing of a face between them take off is what
// the prisms of their sections take off together, and two like rounds alone on a strip roll off
// it, one round of the corner beyond. The cuts and what is asked of them are new in this port:
// a prism takes off one piece, which only the faces the plan names may bound.

///|
/// A prism's section, from the edge: its first side, a line or the short arc about `center`,
/// runs from the first corner to the second; each side with what it is.
priv struct Outline {
  center : @values.Vec3?
  corners : Array[(@values.Vec3, ToolFace)]
}

///|
/// The strip's section.
fn slice_of(s : Strip) -> Slice {
  {
    d: s.d,
    concave: s.concave,
    normals: s.normals,
    into: s.into,
    back: s.back,
    weight: s.weight,
    center: s.center,
    turn: s.turn,
  }
}

///|
/// The section of a blend past both its faces: outside the body it goes a little past them, so
/// that no wall of it lies on them.
fn Slice::outline(self : Slice, cut : Cut) -> Outline raise DressError {
  let gap = 0.1 * fmax(self.back.0, self.back.1)
  let open = 1.0 + self.normals.0.dot(self.normals.1)
  guard open > 1.0e-3 else { raise too_large() }
  let a = self.into.0.scale(self.back.0)
  let b = self.into.1.scale(self.back.1)
  {
    center: if cut is Round(_) {
      Some(self.center)
    } else {
      None
    },
    corners: [
      (a, Round_),
      (b, Air),
      (b + self.normals.1.scale(gap), Air),
      ((self.normals.0 + self.normals.1).scale(gap / open), Air),
      (a + self.normals.0.scale(gap), Air),
    ],
  }
}

///|
/// A blend's section carried along a straight line past both ends of the edge.
priv struct Prism {
  pick : Int32
  edge : Int32
  start : @values.Vec3
  /// Along the edge.
  d : @values.Vec3
  outline : Outline
  /// The body's faces that may bound what it takes off.
  bounds : Array[Int32]
  /// The faces its ends lie on.
  ends : Array[Int32]
  /// Whether it stops where those faces do: where the body goes on past one, narrower, a wall
  /// square to the edge closes the blend at the face's far side.
  capped : Bool
}

///|
/// The distance of the farther contact line from the edge.
fn Strip::reach(self : Strip) -> Double {
  fmax(self.back.0, self.back.1)
}

///|
/// The faces at the edge's ends but its own two.
fn Draft::end_faces(self : Draft, s : Strip) -> Array[Int32] raise DressError {
  let ends = at(self.edges, s.edge).ends
  let out : Array[Int32] = []
  for i, f in self.faces {
    if i == s.faces.0 || i == s.faces.1 {
      continue
    }
    let mut on = false
    for l in f.loops {
      for q in l {
        let e = at(self.edges, q.edge).ends
        on = on ||
          e.0 == ends.0 ||
          e.1 == ends.0 ||
          e.0 == ends.1 ||
          e.1 == ends.1
      }
    }
    if on {
      out.push(i)
    }
  }
  out
}

///|
/// Whether the blend is as wide as one of its own faces, whose far side is a parallel edge, or
/// wider.
fn Draft::runs_past_side(self : Draft, s : Strip) -> Bool raise DressError {
  let past = (face : Int32, into : @values.Vec3, back : Double) => {
    self.far_side(s, face, into) is Some((wide, _, _, _)) &&
    wide < back + 1.0e-7
  }
  past(s.faces.0, s.into.0, s.back.0) || past(s.faces.1, s.into.1, s.back.1)
}

///|
/// Whether the edge ends at `v` under two flat faces that meet in a ridge and cut the corner off
/// between them, as chamfers made before do. There the app has its round run on through both,
/// however large.
fn Draft::under_bevels(
  self : Draft,
  s : Strip,
  v : Int32,
) -> Bool raise DressError {
  let own = [s.faces.0, s.faces.1]
  let others : Array[Int32] = []
  let mut edges = 0
  for i, e in self.edges {
    if i == s.edge || (e.ends.0 != v && e.ends.1 != v) {
      continue
    }
    edges += 1
    guard e.curve is Line(..) && self.convex(i) == Some(true) else {
      return false
    }
    let (a, b) = self.edge_faces(i)
    for f in [a, b] {
      if !own.contains(f) && !others.contains(f) {
        guard at(self.faces, f).surface is Plane(..) else { return false }
        others.push(f)
      }
    }
  }
  edges == 3 && others.length() == 2
}

///|
/// Whether a chamfer's edge ends at flat faces and between two rounds, each the end of one of
/// the chamfer's own faces.
fn Draft::under_rounds(self : Draft, s : Strip) -> Bool raise DressError {
  guard s.cut is Flat(_, _) else { return false }
  let corners = self.corners()
  let ends = at(self.edges, s.edge).ends
  for v in [ends.0, ends.1] {
    let mut rounds = 0
    for c in at(corners, v) {
      let f = c.0
      match at(self.faces, f).surface {
        Plane(..) => ()
        Cylinder(..) => {
          let (_, convex) = self.earlier(f)
          guard convex else { return false }
          rounds += 1
        }
        _ => return false
      }
    }
    guard rounds == 0 || (rounds == 2 && at(corners, v).length() == 4) else {
      return false
    }
  }
  true
}

///|
/// Whether the blend leaves some of every edge at an end of its own where more than three faces
/// meet. (There the original refuses what would use one up.)
fn Draft::keeps_edges(self : Draft, s : Strip) -> Bool raise DressError {
  let corners = self.corners()
  let ends = at(self.edges, s.edge).ends
  // the chord between the contacts, and how far a point is past it
  let a = s.into.0.scale(s.back.0)
  let b = s.into.1.scale(s.back.1)
  let out = unit_of((b - a).cross(s.d))
  let out = if out.dot(a) > 0.0 { out } else { -out }
  for v in [ends.0, ends.1] {
    if at(corners, v).length() <= 3 || self.under_bevels(s, v) {
      continue
    }
    for i, e in self.edges {
      if i == s.edge || (e.ends.0 != v && e.ends.1 != v) {
        continue
      }
      let far = if e.ends.0 == v { e.ends.1 } else { e.ends.0 }
      let p = at(self.vertices, far).point - s.start
      if (p - a).dot(out) <= 1.0e-7 {
        return false
      }
    }
  }
  true
}

///|
/// Whether the blend's band runs past the far end of an edge its own flat faces have at an end
/// of the picked one, `picked` left out.
fn Draft::overruns(
  self : Draft,
  s : Strip,
  picked : Array[Int32],
) -> Bool raise DressError {
  let ends = at(self.edges, s.edge).ends
  for side in [(s.faces.0, s.into.0, s.back.0), (s.faces.1, s.into.1, s.back.1)] {
    let (face, into, back) = side
    for l in at(self.faces, face).loops {
      for q in l {
        let e = at(self.edges, q.edge)
        guard e.curve is Line(..) && !picked.contains(q.edge) else { continue }
        let far = if e.ends.0 == ends.0 || e.ends.0 == ends.1 {
          e.ends.1
        } else if e.ends.1 == ends.0 || e.ends.1 == ends.1 {
          e.ends.0
        } else {
          continue
        }
        if (at(self.vertices, far).point - s.start).dot(into) < back - 1.0e-7 {
          return true
        }
      }
    }
  }
  false
}

///|
/// What run_out.rs' `plan_chamfer_cut` asks of each pick: three faces at both ends (at a corner
/// of four the original's cut fails), and the contact lines on the blend's own faces, from as far
/// in as the blend is wide, or at the middle of a short edge.
fn Draft::cut_fits(self : Draft, s : Strip) -> Bool raise DressError {
  let corners = self.corners()
  let ends = at(self.edges, s.edge).ends
  guard at(corners, ends.0).length() == 3 && at(corners, ends.1).length() == 3 else {
    return false
  }
  let (p, q) = (
    at(self.vertices, ends.0).point,
    at(self.vertices, ends.1).point,
  )
  let along = q - p
  let inset = fmin(s.reach() / along.len(), 0.5)
  for side in [(s.faces.0, s.into.0, s.back.0), (s.faces.1, s.into.1, s.back.1)] {
    let (face, into, back) = side
    let (o, n) = self.flat_face(face)
    let x = s.d
    let y = n.cross(x)
    let flat = (p : @values.Vec3) => v2((p - o).dot(x), (p - o).dot(y))
    let loops : Array[Array[@values.Vec2]] = []
    for l in at(self.faces, face).loops {
      let ring : Array[@values.Vec2] = []
      for q in l {
        let e = at(self.edges, q.edge)
        guard e.curve is Line(..) else { return false }
        ring.push(
          flat(
            at(self.vertices, if q.forward { e.ends.0 } else { e.ends.1 }).point,
          ),
        )
      }
      loops.push(ring)
    }
    for t in [inset, 1.0 - inset] {
      // (a hair nearer the edge, so that a face just as wide holds it)
      let at_ = p + along.scale(t) + into.scale(back - 1.0e-7)
      guard inside_loops(loops, flat(at_)) else { return false }
    }
  }
  true
}

///|
/// Whether blends that may run past an edge at an end of theirs do so as in the original: a round
/// leaves some of each edge at a corner of four faces, and where a chamfer runs past one, the
/// prisms of all the step's chamfers are cut, so each must fit (`cut_fits`).
fn Draft::ends_fit(
  self : Draft,
  strips : Array[Strip],
) -> Bool raise DressError {
  let picked = strips.map(s => s.edge)
  let mut over = false
  for s in strips {
    if s.arc is Some(_) || s.bent is Some(_) || s.concave {
      continue
    }
    if s.cut is Flat(_, _) {
      // (one that leaves nothing of a face beside it takes that off whole, and doesn't run past its
      // ends)
      over = over ||
        (
          self.overruns(s, picked) &&
          self.keeps_some(s.faces.0, [s]) &&
          self.keeps_some(s.faces.1, [s])
        )
    } else if !self.keeps_edges(s) {
      return false
    }
  }
  if over {
    for s in strips {
      guard s.arc is None && s.bent is None && !s.concave else { return false }
      guard (
          s.cut is Flat(_, _) &&
          !(self.keeps_some(s.faces.0, [s]) && self.keeps_some(s.faces.1, [s]))
        ) ||
        self.cut_fits(s) else {
        return false
      }
    }
  }
  true
}

///|
/// Whether the bands of the blends beside a flat face leave some of it: its outline cut back to
/// each contact line. Where they don't, the original refuses the blend ("the contact line leaves
/// the face it runs along") or takes the face out.
fn Draft::keeps_some(
  self : Draft,
  face : Int32,
  strips : Array[Strip],
) -> Bool raise DressError {
  let (_, n) = self.flat_face(face)
  guard at(self.faces, face).loops.get(0) is Some(ring) else { return false }
  let mut left : Array[@values.Vec3] = []
  for q in ring {
    let e = at(self.edges, q.edge)
    guard e.curve is Line(..) else { raise too_large() }
    left.push(
      at(self.vertices, if q.forward { e.ends.0 } else { e.ends.1 }).point,
    )
  }
  for s in strips {
    let (into, back) = if s.faces.0 == face {
      (s.into.0, s.back.0)
    } else if s.faces.1 == face {
      (s.into.1, s.back.1)
    } else {
      continue
    }
    let inside = (p : @values.Vec3) => (p - s.start).dot(into) - back
    let next : Array[@values.Vec3] = []
    for i, p in left {
      let q = at(left, (i + 1) % left.length())
      let (a, b) = (inside(p), inside(q))
      if a >= 0.0 {
        next.push(p)
      }
      if (a > 0.0 && b < 0.0) || (a < 0.0 && b > 0.0) {
        next.push(p + (q - p).scale(a / (a - b)))
      }
    }
    left = next
  }
  let mut area = 0.0
  guard left.get(0) is Some(first) else { return false }
  for i, p in left {
    let q = at(left, (i + 1) % left.length())
    area += (p - first).cross(q - first).dot(n) / 2.0
  }
  area.abs() > 1.0e-7
}

///|
/// The prisms of blends that meet at corners, two of them at each, and may run past the faces
/// at the other ends. Where two meet, what they take off together ends in their mitre.
fn prisms_past_ends(
  draft : Draft,
  strips : Array[Strip],
  plain : (Strip) -> Prism raise DressError,
) -> Array[Prism] raise DressError {
  let own : Array[Int32] = []
  for i, a in strips {
    guard !draft.runs_past_side(a) else { raise too_large() }
    own.append([a.faces.0, a.faces.1])
    let e = at(draft.edges, a.edge).ends
    for v in [e.0, e.1] {
      let mut met = 0
      for j, b in strips {
        let o = at(draft.edges, b.edge).ends
        if i == j || (o.0 != v && o.1 != v) {
          continue
        }
        met += 1
        guard (match (a.cut, b.cut) {
            (Round(p), Round(q)) => p == q
            (Flat(p, x), Flat(q, y)) => p == x && q == y && p == q
            _ => false
          }) &&
          (
            a.faces.0 == b.faces.0 ||
            a.faces.0 == b.faces.1 ||
            a.faces.1 == b.faces.0 ||
            a.faces.1 == b.faces.1
          ) else {
          raise too_large()
        }
      }
      guard met < 2 || (met == 2 && a.cut is Flat(_, _)) else {
        raise too_large()
      }
      // three at a corner reach no further than the middle of each edge
      guard met < 2 || a.reach() <= 0.5 * a.length + 1.0e-7 else {
        raise too_large()
      }
    }
  }
  for f in own {
    guard draft.keeps_some(f, strips) else { raise too_large() }
  }
  guard draft.ends_fit(strips) else { raise too_large() }
  strips.map(s => {
    let p = plain(s)
    { ..p, bounds: [..draft.with_neighbours(p.bounds, p.ends), ..own], }
  })
}

///|
/// `bounds` and the faces across the outer border of each of `ends`.
fn Draft::with_neighbours(
  self : Draft,
  bounds : Array[Int32],
  ends : Array[Int32],
) -> Array[Int32] {
  let rims : Array[Int32] = []
  for i in ends {
    // a hole in an end face is not its border
    if self.faces.get(i) is Some({ loops: [outer, ..], .. }) {
      for q in outer {
        rims.push(q.edge)
      }
    }
  }
  let out = bounds.copy()
  for i, f in self.faces {
    if !out.contains(i) &&
      f.loops.iter().any(l => l.iter().any(q => rims.contains(q.edge))) {
      out.push(i)
    }
  }
  out
}

///|
/// Whether every edge of the face is one of `picked`.
fn DFace::all_picked(self : DFace, picked : Array[Int32]) -> Bool {
  self.loops.iter().all(l => l.iter().all(q => picked.contains(q.edge)))
}

///|
/// How far apart two lines are.
fn line_distance(
  p : @values.Vec3,
  u : @values.Vec3,
  q : @values.Vec3,
  v : @values.Vec3,
) -> Double {
  let r = q - p
  let c = u.cross(v)
  if c.len() <= 1.0e-9 {
    (r - u.scale(r.dot(u))).len()
  } else {
    r.dot(c).abs() / c.len()
  }
}

///|
/// The corner past the flat strip `face` between two parallel edges: the point where the faces
/// beyond meet, square to `a`'s start. None where they don't meet in a ridge.
fn corner_past(a : Strip, b : Strip, face : Int32) -> @values.Vec3? {
  let beyond = (s : Strip) => {
    if s.faces.0 == face {
      (s.into.1, s.normals.1)
    } else {
      (s.into.0, s.normals.0)
    }
  }
  let (ia, na) = beyond(a)
  let (ib, nb) = beyond(b)
  let den = ia.dot(nb)
  if den.abs() <= 1.0e-9 {
    return None
  }
  let back = (a.start - b.start).dot(nb) / den
  let corner = a.start - ia.scale(back)
  let ahead = (b.start - corner).dot(ib)
  if ia.dot(nb) >= 0.0 || ib.dot(na) >= 0.0 || back <= 1.0e-7 || ahead <= 1.0e-7 {
    return None
  }
  Some(corner)
}

///|
/// Whether the strip's band is crossed whole by its neighbours' on a face all three share: its
/// contact line meets the one at its start after the one at its end.
fn swallowed_by_neighbours(
  draft : Draft,
  strips : Array[Strip],
  k : Int32,
) -> Bool raise DressError {
  let s = at(strips, k)
  let ends = at(draft.edges, s.edge).ends
  let ends = if s.reversed { (ends.1, ends.0) } else { ends }
  for side in 0..<2 {
    let (face, into, normal) = if side == 0 {
      (s.faces.0, s.into.0, s.normals.0)
    } else {
      (s.faces.1, s.into.1, s.normals.1)
    }
    let from = s.start + into.scale(s.reach())
    let crossing = (v : Int32) => {
      for j, o in strips {
        let e = draft.edges[o.edge].ends
        if j == k ||
          (e.0 != v && e.1 != v) ||
          (o.faces.0 != face && o.faces.1 != face) {
          continue
        }
        let in_ = if o.faces.0 == face { o.into.0 } else { o.into.1 }
        let den = s.d.cross(o.d).dot(normal)
        if den.abs() > 1.0e-9 {
          let q = o.start + in_.scale(o.reach())
          return Some((q - from).cross(o.d).dot(normal) / den)
        }
      }
      None
    }
    if crossing(ends.0) is Some(a) &&
      crossing(ends.1) is Some(b) &&
      a > b + 1.0e-7 {
      return true
    }
  }
  false
}

///|
/// Whether the edge ends on the face so that the body lies behind the face's plane there.
fn Draft::ends_behind(
  self : Draft,
  p : Prism,
  face : Int32,
) -> Bool raise DressError {
  let (o, n) = self.flat_face(face)
  let ends = at(self.edges, p.edge).ends
  let mut near = 0.0
  let mut other = 0.0
  for v in [ends.0, ends.1] {
    let h = (at(self.vertices, v).point - o).dot(n)
    if h.abs() <= 1.0e-6 {
      near += 1.0
    } else {
      other = h
    }
  }
  near == 1.0 && other < 0.0
}

///|
/// The prisms of blends that leave nothing of a face between them, or of a single round wider
/// than a face beside it that ends in a ridge.
fn swallowing_prisms(
  draft : Draft,
  cuts : Array[(Int32, Int32, Cut)],
  keep_edges : Bool,
  past : Bool,
) -> Array[Prism] raise DressError {
  let strips : Array[Strip] = []
  for c in cuts {
    let s = strip_of(draft, c.0, c.1, c.2, None)
    guard !s.concave && s.arc is None && s.bent is None else {
      raise too_large()
    }
    strips.push(s)
  }
  let picked = strips.map(s => s.edge)
  let plain = (s : Strip) => {
    let ends = draft.end_faces(s)
    guard ends.iter().all(f => at(draft.faces, f).surface is Plane(..)) ||
      draft.under_rounds(s) else {
      raise too_large()
    }
    let outline = slice_of(s).outline(s.cut)
    (
      {
        pick: s.pick,
        edge: s.edge,
        start: s.start,
        d: s.d,
        outline,
        bounds: [s.faces.0, s.faces.1, ..ends],
        ends,
        capped: false,
      } : Prism)
  }
  if strips is [s] {
    let plain = plain(s)
    return [
      past_far_side(draft, s, plain, keep_edges) catch {
        e if e.is_too_large() => {
          // over a face at its end that is narrower than the blend, onto the faces beyond
          guard !draft.runs_past_side(s) &&
            draft.keeps_some(s.faces.0, strips) &&
            draft.keeps_some(s.faces.1, strips) &&
            draft.ends_fit(strips) else {
            raise e
          }
          { ..plain, bounds: draft.with_neighbours(plain.bounds, plain.ends), }
        }
        e => raise e
      },
    ]
  }
  if past {
    return prisms_past_ends(draft, strips, plain)
  }
  // the strips that nothing is left of
  let between : Array[(Int32, Int32, Int32, @values.Vec3)] = []
  for i, a in strips {
    for j in (i + 1)..<strips.length() {
      let b = at(strips, j)
      if a.d.cross(b.d).len() > 1.0e-9 {
        continue
      }
      let apart = line_distance(a.start, a.d, b.start, b.d)
      for face in [a.faces.0, a.faces.1] {
        if (face == b.faces.0 || face == b.faces.1) &&
          apart > 1.0e-7 &&
          a.reach() + b.reach() > apart + 1.0e-7 &&
          corner_past(a, b, face) is Some(corner) {
          between.push((i, j, face, corner))
        }
      }
    }
  }
  // two rounds that meet along the middle of a face, the faces beyond it parallel, are a full
  // round
  let full : Array[(Int32, Int32)] = []
  for i, a in strips {
    for j in (i + 1)..<strips.length() {
      let b = at(strips, j)
      for face in [a.faces.0, a.faces.1] {
        if (face == b.faces.0 || face == b.faces.1) &&
          a.cut is Round(_) &&
          b.cut is Round(_) &&
          a.d.cross(b.d).len() <= 1.0e-9 {
          let out = (s : Strip) => {
            if s.faces.0 == face {
              s.normals.1
            } else {
              s.normals.0
            }
          }
          let left = line_distance(a.start, a.d, b.start, b.d) -
            a.reach() -
            b.reach()
          if out(a).cross(out(b)).len() <= 1.0e-9 && left.abs() <= 1.0e-7 {
            full.push((i, j))
          }
        }
      }
    }
  }
  let mut crossed = false
  for k in 0..<strips.length() {
    crossed = crossed || swallowed_by_neighbours(draft, strips, k)
  }
  let alone = !crossed && full.is_empty() && between.is_empty()
  // a corner or a face with nothing but picked edges is not a mitre
  for s in strips {
    let ends = at(draft.edges, s.edge).ends
    for v in [ends.0, ends.1] {
      let mut free = false
      for i, e in draft.edges {
        free = free || ((e.ends.0 == v || e.ends.1 == v) && !picked.contains(i))
      }
      guard free else { raise too_large() }
    }
    guard !at(draft.faces, s.faces.0).all_picked(picked) &&
      !at(draft.faces, s.faces.1).all_picked(picked) else {
      raise too_large()
    }
  }
  // which are joined through picked edges
  let chain = Array::makei(strips.length(), i => i)
  for _ in strips {
    for i, a in strips {
      for j, b in strips {
        let x = at(draft.edges, a.edge).ends
        let y = at(draft.edges, b.edge).ends
        if x.0 == y.0 || x.0 == y.1 || x.1 == y.0 || x.1 == y.1 {
          let low = at(chain, i).min(at(chain, j))
          chain[i] = low
          chain[j] = low
        }
      }
    }
  }
  for i, a in strips {
    for j in (i + 1)..<strips.length() {
      let b = at(strips, j)
      guard line_distance(a.start, a.d, b.start, b.d) >
        a.reach() + b.reach() + 1.0e-7 ||
        at(chain, i) == at(chain, j) ||
        full.contains((i, j)) ||
        between.any(p => p.0 == i && p.1 == j) else {
        raise too_large()
      }
      // blends that stop at a wall of their own share no corner
      guard !alone || at(chain, i) != at(chain, j) else { raise too_large() }
    }
  }
  if alone {
    let out : Array[Prism] = []
    for s in strips {
      out.push({ ..plain(s), capped: true, })
    }
    return out
  }
  if (strips, between) is ([a, b], [(_, _, face, corner)]) &&
    a.cut is Round(r) &&
    b.cut is Round(q) &&
    (r - q).abs() <= 1.0e-7 {
    let of_ = (s : Strip) => {
      if s.faces.0 == face {
        (s.faces.1, s.into.1, s.normals.1)
      } else {
        (s.faces.0, s.into.0, s.normals.0)
      }
    }
    let x = of_(a)
    let y = of_(b)
    let (x, y) = if x.2.cross(a.d).dot(x.1) > 0.0 { (x, y) } else { (y, x) }
    let slice = section_of(a.d, x.2, y.2, a.cut)
    let n = if a.faces.0 == face { a.normals.0 } else { a.normals.1 }
    // the ball is clear of the strip
    if !slice.concave && (corner + slice.center - a.start).dot(n) <= -r {
      let ends = draft.end_faces(a)
      for f in draft.end_faces(b) {
        if !ends.contains(f) {
          ends.push(f)
        }
      }
      let ends = ends.filter(f => f != x.0 && f != y.0 && f != face)
      return [
        {
          pick: a.pick,
          edge: a.edge,
          start: corner,
          d: a.d,
          outline: slice.outline(a.cut),
          bounds: [x.0, y.0, face, ..ends],
          ends,
          capped: false,
        },
      ]
    }
  }
  let out = strips.map(plain)
  if crossed {
    // along a chain a prism runs on over its neighbours' faces
    for i, p in out {
      for j, o in strips {
        if i != j && at(chain, i) == at(chain, j) {
          p.bounds.append([o.faces.0, o.faces.1])
        }
      }
    }
  }
  for p in between {
    let (i, j, _, _) = p
    for k in [(i, j), (j, i)] {
      let o = at(strips, k.1)
      at(out, k.0).bounds.append([o.faces.0, o.faces.1])
    }
  }
  out
}

///|
/// A plane a prism stops at, its normal out of the prism, for the end at `face`.
priv struct Stop {
  point : @values.Vec3
  normal : @values.Vec3
  face : Int32
}

///|
/// The far side of a flat face beside the strip's edge: the parallel edge along all of it,
/// farthest in. How far in, the face beyond and its outward normal, and whether it is a valley.
fn Draft::far_side(
  self : Draft,
  s : Strip,
  face : Int32,
  into : @values.Vec3,
) -> (Double, Int32, @values.Vec3, Bool)? raise DressError {
  let mut deepest = 0.0
  let mut found : (Double, Int32, @values.Vec3, Bool)? = None
  for l in at(self.faces, face).loops {
    for q in l {
      let e = at(self.edges, q.edge)
      let a = at(self.vertices, e.ends.0).point - s.start
      let b = at(self.vertices, e.ends.1).point - s.start
      deepest = fmax(deepest, fmax(a.dot(into), b.dot(into)))
      if q.edge == s.edge || !(e.curve is Line(..)) {
        continue
      }
      let run = b - a
      let wide = a.dot(into)
      let lo = fmin(a.dot(s.d), b.dot(s.d))
      let hi = fmax(a.dot(s.d), b.dot(s.d))
      if run.cross(s.d).len() > 1.0e-9 * run.len() ||
        wide <= 1.0e-7 ||
        lo > 1.0e-7 ||
        hi < s.length - 1.0e-7 ||
        (found is Some((w, _, _, _)) && w >= wide) {
        continue
      }
      let far = strip_of(self, 0, q.edge, Flat(1.0, 1.0), None)
      if far.bent is Some(_) || far.arc is Some(_) {
        continue
      }
      let (beyond, out) = if far.faces.0 == face {
        (far.faces.1, far.normals.1)
      } else {
        (far.faces.0, far.normals.0)
      }
      found = Some((wide, beyond, out, far.concave))
    }
  }
  if found is Some((w, _, _, _)) && w >= deepest - 1.0e-7 {
    found
  } else {
    None
  }
}

///|
/// The flat faces all of whose edges are straight ridges. A piece in one that only such faces
/// bound beside the blend's own is convex (as `plan_chamfer_cut` of run_out.rs has it).
fn Draft::among_ridges(self : Draft) -> Array[Int32] raise DressError {
  let out : Array[Int32] = []
  for i, f in self.faces {
    guard f.surface is Plane(..) else { continue }
    let mut all = true
    for l in f.loops {
      for q in l {
        all = all &&
          at(self.edges, q.edge).curve is Line(..) &&
          self.convex(q.edge) == Some(true)
      }
    }
    if all {
      out.push(i)
    }
  }
  out
}

///|
/// The prism of a lone blend wider than a flat face beside its edge, that face's far side
/// (`plan_past_narrow_side` of run_out.rs, and the tests of the original's blend_room.rs and
/// features.rs for the rest). Past a ridge it is the whole section. Past a valley, the foot of
/// a low step, a round stops at the floor's plane, and a chamfer cuts into the floor, the
/// step's side carried on. `keep_edges`: a round, its ball through the far edge and tangent to
/// the other face, and at a valley a chamfer too, end on that edge.
fn past_far_side(
  draft : Draft,
  s : Strip,
  plain : Prism,
  keep_edges : Bool,
) -> Prism raise DressError {
  let mut narrow : (Int32, Double, Int32, @values.Vec3, Bool)? = None
  for side in 0..<2 {
    let (face, into, back) = if side == 0 {
      (s.faces.0, s.into.0, s.back.0)
    } else {
      (s.faces.1, s.into.1, s.back.1)
    }
    if draft.far_side(s, face, into) is Some((wide, beyond, out, valley)) &&
      wide < back - 1.0e-7 {
      if narrow is Some((_, _, first, _, was)) {
        // both faces: past two ridges it cuts past, whatever is asked of a chamfer
        guard !valley && !was && !(keep_edges && s.cut is Round(_)) else {
          raise too_large()
        }
        return { ..plain, bounds: [..plain.bounds, first, beyond], }
      }
      narrow = Some((side, wide, beyond, out, valley))
    }
  }
  guard narrow is Some((side, wide, beyond, g, valley)) else {
    // no far side along all of the edge: among flat faces that only ridges part a chamfer takes
    // the half-space of its plane all the same
    guard s.cut is Flat(_, _) else { raise too_large() }
    // (at a corner of four faces the original's cut fails)
    let corners = draft.corners()
    let ends = at(draft.edges, s.edge).ends
    guard at(corners, ends.0).length() == 3 && at(corners, ends.1).length() == 3 else {
      raise too_large()
    }
    let bounds = draft.among_ridges()
    guard plain.bounds.iter().all(f => bounds.contains(f)) else {
      raise too_large()
    }
    guard !(draft.keeps_some(s.faces.0, [s]) && draft.keeps_some(s.faces.1, [s])) else {
      raise too_large()
    }
    return { ..plain, bounds, }
  }
  // the kept face and the narrow one: into each from the edge, and out of the body
  let (a_in, a_out, a_back, f_in, f_out, f_face) = if side == 0 {
    (s.into.1, s.normals.1, s.back.1, s.into.0, s.normals.0, s.faces.0)
  } else {
    (s.into.0, s.normals.0, s.back.0, s.into.1, s.normals.1, s.faces.1)
  }
  if !valley && !(keep_edges && s.cut is Round(_)) {
    return { ..plain, bounds: [..plain.bounds, beyond], }
  }
  guard !(s.cut is Flat(a, b) && a != b) else { raise too_large() }
  let foot = f_in.scale(wide)
  let gap = 0.1 * a_back
  let corners : Array[(@values.Vec3, ToolFace)] = []
  let mut center : @values.Vec3? = None
  let start = match s.cut {
    Round(r) if keep_edges => {
      let depth = -foot.dot(a_out)
      let under = r * r - (r - depth) * (r - depth)
      guard depth > 1.0e-7 && under > 0.0 else { raise too_large() }
      let t = a_in.scale(foot.dot(a_in) + under.sqrt())
      let c = t - a_out.scale(r)
      // the ball leaves the narrow face only at the foot
      let other = (c.dot(c) - r * r) / wide
      guard !(other > 1.0e-7 && other < wide - 1.0e-7) else {
        raise too_large()
      }
      center = Some(c)
      corners.push((t, Round_))
      corners.push((foot, Air))
      t
    }
    Round(r) => {
      // where the arc comes to the floor's plane
      let t = a_in.scale(a_back)
      let c = s.center
      let along = unit_of(f_out - g.scale(f_out.dot(g)))
      let rel = foot - c
      let b = rel.dot(along)
      let left = b * b - (rel.dot(rel) - r * r)
      guard (t - foot).dot(g) > 1.0e-7 && left > 0.0 else { raise too_large() }
      // of the two, the one between the contacts of the whole arc
      let end = f_in.scale(a_back)
      let mut crossing : @values.Vec3? = None
      for u in [-b - left.sqrt(), -b + left.sqrt()] {
        let q = foot + along.scale(u)
        let turn = (p : @values.Vec3, q : @values.Vec3) => {
          (p - c).cross(q - c).dot(s.d)
        }
        if turn(t, q) * turn(q, end) > 0.0 && (q - c).dot(t + end - c - c) > 0.0 {
          crossing = Some(q)
        }
      }
      guard crossing is Some(q) else { raise too_large() }
      center = Some(c)
      corners.push((t, Round_))
      corners.push((q, Carried(beyond)))
      corners.push((foot, Air))
      t
    }
    Flat(a, _) => {
      let t = a_in.scale(a)
      corners.push((t, Round_))
      if !keep_edges {
        corners.push((f_in.scale(a), Carried(f_face)))
      }
      corners.push((foot, Air))
      t
    }
  }
  corners.push((foot + unit_of(f_out + g).scale(gap), Air))
  corners.push((unit_of(a_out + f_out).scale(2.0 * gap), Air))
  corners.push((start + a_out.scale(gap), Air))
  {
    ..plain,
    outline: { center, corners, },
    bounds: if keep_edges {
      plain.bounds
    } else {
      [..plain.bounds, beyond]
    },
  }
}

///|
/// The planes a capped prism stops at: the bevel's own, and one square to the edge at the
/// bevel's far side.
/// The original's tests have it for a bevel of 45 degrees (its issue 33634); it refuses a blend
/// past a square end, as at a groove across the edge that is less deep than the blend is wide.
fn Prism::stops(
  self : Prism,
  draft : Draft,
) -> Array[(Stop, Stop)] raise DressError {
  let out : Array[(Stop, Stop)] = []
  if !self.capped {
    return out
  }
  for f in self.ends {
    let (o, n) = draft.flat_face(f)
    if (n.dot(self.d).abs() - 0.5.sqrt()).abs() > 1.0e-6 ||
      !draft.ends_behind(self, f) {
      continue
    }
    // square to the edge at the face's far side
    let away = if n.dot(self.d) > 0.0 { self.d } else { -self.d }
    let mut far : @values.Vec3? = None
    for l in at(draft.faces, f).loops {
      for q in l {
        let e = at(draft.edges, q.edge).ends
        for v in [e.0, e.1] {
          let p = at(draft.vertices, v).point
          match far {
            Some(q) if q.dot(away) >= p.dot(away) => ()
            _ => far = Some(p)
          }
        }
      }
    }
    if far is Some(p) {
      out.push(
        (
          { point: o, normal: n, face: f, },
          { point: p, normal: away, face: f, },
        ),
      )
    }
  }
  out
}

///|
/// The prism as a body, from `low` to `high` along the edge, and what each of its faces is.
fn Prism::body(
  self : Prism,
  low : Double,
  high : Double,
) -> (@brep.Brep, Array[ToolFace]) raise DressError {
  let (first, _) = at(self.outline.corners, 0)
  let x = unit_of(first)
  let y = self.d.cross(x)
  let flat = (p : @values.Vec3) => v2(p.dot(x), p.dot(y))
  let n = self.outline.corners.length()
  let segs : Array[@values.Seg2] = []
  for i in 0..<n {
    let a = flat(at(self.outline.corners, i).0)
    let b = flat(at(self.outline.corners, (i + 1) % n).0)
    segs.push(
      match self.outline.center {
        Some(center) if i == 0 => {
          let c = flat(center)
          let p = a - c
          let q = b - c
          Arc(
            center=c,
            radius=@det.hypot(p.x, p.y),
            start=@det.atan2(p.y, p.x),
            sweep=@det.atan2(p.x * q.y - p.y * q.x, p.x * q.x + p.y * q.y),
          )
        }
        _ => Line(a~, b~)
      },
    )
  }
  let made = @extrude.extrude_region(
    { origin: self.start, x, y, },
    { outer: { segs, }, holes: [], },
    low,
    high,
  ) catch {
    Invalid(m) | Failed(m) => raise NotCovered("the prism of a blend: \{m}")
  }
  let kinds : Array[ToolFace] = []
  for o in made.origins {
    kinds.push(
      match o {
        Side(segments=[i, ..], ..) => at(self.outline.corners, i).1
        _ => Air
      },
    )
  }
  (made.brep, kinds)
}

///|
/// A boolean that leaves something, and which operand's face each of its faces comes from.
fn combined(
  a : @brep.Brep,
  b : @brep.Brep,
  op : @boolean.Op,
) -> (@brep.Brep, Array[Array[(Int32, Int32)]]) raise DressError {
  let made = @boolean.boolean(a, b, op, trims=true) catch {
    e => raise NotCovered(e.message())
  }
  guard made.body is Some(got) else {
    raise NotCovered("a blend that leaves nothing")
  }
  guard got.faces.length() == made.origins.length() else {
    raise Broken("faces of no origin")
  }
  (got, made.origins.map(o => o.faces))
}

///|
/// What a prism's face is to the blend.
priv enum ToolFace {
  Round_
  /// The wall in the plane of this face of the body.
  Wall(Int32)
  /// This face of the body, carried on.
  Carried(Int32)
  /// Outside the body.
  Air
}

///|
/// The prism behind a plane.
fn cut_behind(
  tool : @brep.Brep,
  kinds : Array[ToolFace],
  stop : Stop,
  near : @values.Vec3,
  wide : Double,
) -> (@brep.Brep, Array[ToolFace]) raise DressError {
  let n = stop.normal
  let side = if n.x.abs() < 0.6 { v3(1.0, 0.0, 0.0) } else { v3(0.0, 1.0, 0.0) }
  let x = unit_of(n.cross(side))
  let origin = near + n.scale((stop.point - near).dot(n))
  let w = wide
  let square = @values.Loop2::polygon([
    v2(-w, -w),
    v2(w, -w),
    v2(w, w),
    v2(-w, w),
  ])
  let behind = @extrude.extrude_region(
    { origin, x, y: n.cross(x), },
    { outer: square, holes: [], },
    -w,
    0.0,
  ) catch {
    Invalid(m) | Failed(m) => raise NotCovered("the prism of a blend: \{m}")
  }
  let (next, from) = combined(tool, behind.brep, Intersection)
  let now : Array[ToolFace] = []
  for o in from {
    match o {
      [(0, i), ..] => now.push(at(kinds, i))
      [(1, i), ..] =>
        now.push(
          if at(behind.origins, i) is EndCap {
            Wall(stop.face)
          } else {
            Air
          },
        )
      _ => raise Broken("a face of no origin")
    }
  }
  (next, now)
}

///|
/// What the prism takes off the body as it was: one piece, between the faces the plan names.
fn Prism::piece(
  self : Prism,
  draft : Draft,
  body : @brep.Brep,
  tool : @brep.Brep,
  kinds : Array[ToolFace],
) -> Draft raise DressError {
  let (piece, from) = combined(body, tool, Intersection)
  guard @boolean.material_regions(piece).length() == 1 &&
    piece.shells.length() == 1 else {
    raise too_large()
  }
  for o in from {
    for f in o {
      guard (if f.0 == 0 {
        self.bounds.contains(f.1)
      } else {
        !(at(kinds, f.1) is Air)
      }) else {
        raise too_large()
      }
    }
  }
  let part = Draft::of(piece)
  for f in self.ends {
    // (a round made before that a chamfer's plane cuts has no plane to stay behind)
    guard at(draft.faces, f).surface is Plane(..) else { continue }
    let (o, n) = draft.flat_face(f)
    for v in part.vertices {
      guard (v.point - o).dot(n) <= 1.0e-6 else { raise too_large() }
    }
  }
  part
}

///|
/// Of an edge between two chamfers, each with another of the edge's faces, both leave some, as
/// the app asks. (Where both have the same face there they meet in a mitre.)
fn Draft::check_shared_edges(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
) -> Unit raise DressError {
  guard cuts.iter().all(c => c.2 is Flat(_, _)) else { return }
  // how much of an edge that leaves its vertex along `u` the chamfer takes
  let taken = (c : (Int32, Int32, Cut), u : @values.Vec3) => {
    let s = strip_of(self, c.0, c.1, c.2, None)
    let a = s.into.0.scale(s.back.0)
    let b = s.into.1.scale(s.back.1)
    let out = (b - a).cross(s.d)
    let out = if out.dot(a) > 0.0 { out } else { -out }
    let speed = u.dot(out)
    if speed > 1.0e-9 * out.len() {
      a.dot(out) / speed
    } else {
      0.0
    }
  }
  let ends_at = (c : (Int32, Int32, Cut), v : Int32) => {
    let ends = at(self.edges, c.1).ends
    ends.0 == v || ends.1 == v
  }
  for i, e in self.edges {
    if cuts.iter().any(c => c.1 == i) || !(e.curve is Line(..)) {
      continue
    }
    let from = at(self.vertices, e.ends.0).point
    let to = at(self.vertices, e.ends.1).point
    for p in cuts {
      guard ends_at(p, e.ends.0) else { continue }
      for q in cuts {
        guard ends_at(q, e.ends.1) && p.1 != q.1 else { continue }
        let beside = self.edge_faces(i)
        let one = self.edge_faces(p.1)
        let two = self.edge_faces(q.1)
        let has = (o : (Int32, Int32), f : Int32) => o.0 == f || o.1 == f
        let crosswise = (
            has(one, beside.0) &&
            has(two, beside.1) &&
            !has(one, beside.1) &&
            !has(two, beside.0)
          ) ||
          (
            has(one, beside.1) &&
            has(two, beside.0) &&
            !has(one, beside.0) &&
            !has(two, beside.1)
          )
        guard crosswise else { continue }
        let a = taken(p, unit_of(to - from))
        let b = taken(q, unit_of(from - to))
        guard a <= 0.0 || b <= 0.0 || a + b <= (to - from).len() + 1.0e-7 else {
          raise too_large()
        }
      }
    }
  }
}

///|
/// The body less what blends take off that leave nothing of a face between them or beside a
/// single round, or that run past the faces their edges end on.
fn blend_swallowing(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  keep_edges : Bool,
  past~ : Bool = false,
  kept~ : Bool = false,
) -> Dressed raise DressError {
  let draft = Draft::of(body)
  draft.check_shared_edges(cuts)
  let prisms = swallowing_prisms(draft, cuts, keep_edges, past)
  let (lo, hi) = bounds(draft)
  let size = (hi - lo).len()
  let mut solid = body
  let mut faces : Array[FaceFrom] = Array::makei(body.faces.length(), i => {
    Operand(i)
  })
  let (whole, _) = draft.measure()
  let mut volume = whole
  for p in prisms {
    let middle = (lo + hi).scale(0.5) - p.start
    let along = middle.dot(p.d)
    let made = p.body(along - size, along + size)
    let mut tool = made.0
    let mut kinds = made.1
    let stops = p.stops(draft)
    for stop in stops {
      let next = cut_behind(tool, kinds, stop.0, p.start, 4.0 * size)
      tool = next.0
      kinds = next.1
    }
    // the bevel's plane carried on stays within the narrower end: past that the original's
    // size is another, unless it is known to be one it builds (`kept`)
    if !stops.is_empty() && !kept {
      ignore(p.piece(draft, body, tool, kinds))
    }
    for stop in stops {
      let next = cut_behind(tool, kinds, stop.1, p.start, 4.0 * size)
      tool = next.0
      kinds = next.1
    }
    let part = p.piece(draft, body, tool, kinds)
    // what an earlier prism took of it is gone already
    let (gone, _) = if prisms.length() == 1 {
      part.measure()
    } else {
      let (rest, _) = combined(solid, tool, Intersection)
      Draft::reading(rest).measure()
    }
    let (next, from) = combined(solid, tool, Difference)
    let names : Array[FaceFrom] = []
    let mut cut = false
    for o in from {
      match o {
        [(0, i), ..] => names.push(at(faces, i))
        [(1, i), ..] =>
          match at(kinds, i) {
            Round_ => {
              names.push(Blend(edge=p.edge, pick=p.pick))
              cut = true
            }
            Wall(f) => {
              // the end of the edge on that face
              let ends = at(draft.edges, p.edge).ends
              let (o, n) = draft.flat_face(f)
              let off = (v : Int32) => {
                (draft.vertices[v].point - o).dot(n).abs()
              }
              names.push(
                Corner(if off(ends.0) <= off(ends.1) { ends.0 } else { ends.1 }),
              )
            }
            Carried(f) => names.push(Operand(f))
            Air => raise too_large()
          }
        _ => raise too_large()
      }
    }
    guard cut else { raise too_large() }
    solid = next
    faces = names
    volume -= gone
  }
  let after = Draft::of(solid)
  let (v, _) = after.measure()
  guard (v - volume).abs() <= 1.0e-9 * whole else {
    raise Broken("a volume of \{v} where \{volume} is due")
  }
  after.check_joined()
  solid.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  { body: solid, faces, warning, }
}
