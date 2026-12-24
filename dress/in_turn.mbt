// New in this port, not ported: a round of an edge that ends where two earlier rounds meet, as
// an upright edge of a block whose top is rounded already. The original
// (crates/kernel-solidcore/src/blend_corner.rs) blends all of them at once on the body from before
// the earlier ones, where nothing but such rounds changed the body since; else the round ends
// at the crease, which isn't covered. Here the earlier rounds are taken off, the edge is rounded,
// and they are put back round the corner, which the app was found to give the same body for.

///|
const FOUR_FACES : String = "a blend that ends where other than three faces meet"

///|
/// An earlier round between two flat faces, to be taken off and put back.
priv struct Earlier {
  face : Int32
  radius : Double
  /// A place on the sharp edge it was made of.
  on_edge : @values.Vec3
}

///|
/// The round face `i` as one between two flat faces that it joins smoothly; its `convex`.
fn Draft::earlier(self : Draft, i : Int32) -> (Earlier, Bool) raise DressError {
  let f = at(self.faces, i)
  guard f.surface is Cylinder(frame~, radius~) && f.loops is [ring] else {
    raise NotCovered(FOUR_FACES)
  }
  let axis = frame.x_axis.cross(frame.y_axis)
  let normals : Array[@values.Vec3] = []
  let mut middle = v3(0.0, 0.0, 0.0)
  let mut convex = true
  for q in ring {
    let (a, b) = self.edge_faces(q.edge)
    let other = if a == i { b } else { a }
    guard at(self.faces, other).surface is Plane(..) else { continue }
    let n = self.normal_of(i, q.edge)
    let (_, m) = self.flat_face(other)
    if (n - m).len() < 1.0e-6 && at(self.edges, q.edge).curve is Line(..) {
      let p = at(self.edges, q.edge).middle()
      let r = p - frame.origin
      convex = n.dot(r - axis.scale(r.dot(axis))) > 0.0
      normals.push(m)
      middle = middle + p.scale(0.5)
    }
  }
  guard normals is [n, m] && 1.0 + n.dot(m) > 1.0e-3 else {
    raise NotCovered(FOUR_FACES)
  }
  let out = (n + m).scale(radius / (1.0 + n.dot(m)))
  let along = (middle - frame.origin).dot(axis)
  let on_edge = frame.origin +
    axis.scale(along) +
    (if convex { out } else { -out })
  ({ face: i, radius, on_edge, }, convex)
}

///|
/// The one straight edge that runs through a place; or the one of any kind.
fn Draft::line_through(
  self : Draft,
  p : @values.Vec3,
  curved~ : Bool = false,
) -> Int32 raise DressError {
  let mut found : Int32? = None
  for i, e in self.edges {
    if (curved || e.curve is Line(..)) && e.distance(p) < 1.0e-7 {
      guard found is None else { raise NotCovered(FOUR_FACES) }
      found = Some(i)
    }
  }
  guard found is Some(i) else { raise NotCovered(FOUR_FACES) }
  i
}

///|
/// Rounds each picked edge that ends between two earlier rounds with those taken off, puts them
/// back, then blends the rest.
fn blend_in_turn(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  on_record : Array[Int32],
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let other_way = () => NotCovered(FOUR_FACES)
  guard !on_record.is_empty() else { raise other_way() }
  let draft = Draft::hollow(body)
  let corners = draft.corners()
  let first : Array[(Int32, Int32, Cut)] = []
  let rest : Array[(Int32, Int32, Cut)] = []
  let queue : Array[Int32] = []
  for c in cuts {
    let e = at(draft.edges, c.1)
    let own = draft.edge_faces(c.1)
    let mut between = false
    for v in [e.ends.0, e.ends.1] {
      let here = at(corners, v)
      if here.length() == 3 {
        continue
      }
      guard here.length() == 4 &&
        c.2 is Round(_) &&
        e.curve is Line(..) &&
        at(draft.faces, own.0).surface is Plane(..) &&
        at(draft.faces, own.1).surface is Plane(..) &&
        draft.convex(c.1) is Some(_) else {
        raise other_way()
      }
      between = true
      for h in here {
        if h.0 != own.0 && h.0 != own.1 {
          queue.push(h.0)
        }
      }
    }
    if between {
      first.push(c)
    } else {
      rest.push(c)
    }
  }
  guard !first.is_empty() else { raise other_way() }
  // the original blends every earlier round again with these, so where one of these ends at a
  // single one of those and doesn't run on over its end the corner is another
  if !cuts.iter().any(c => !(at(draft.edges, c.1).curve is Line(..))) {
    for c in cuts {
      let own = draft.edge_faces(c.1)
      let e = at(draft.edges, c.1)
      for v in [e.ends.0, e.ends.1] {
        let here = at(corners, v)
        guard here.length() != 3 ||
          !here
          .iter()
          .any(h => h.0 != own.0 && h.0 != own.1 && on_record.contains(h.0)) else {
          raise other_way()
        }
      }
    }
  }
  // where a round here runs on over the end of another earlier one, the app's body is this one only
  // if all are of one kind and the earlier rounds at the four faces as large
  if rest.iter().any(o => !(at(draft.edges, o.1).curve is Line(..))) {
    for f in queue {
      let (round, convex) = draft.earlier(f)
      for c in first {
        guard c.2 is Round(r) &&
          (r - round.radius).abs() < 1.0e-9 &&
          draft.convex(c.1) == Some(convex) else {
          raise other_way()
        }
      }
    }
  }
  if !rest.is_empty() {
    // beside others the app refuses rounds larger than the earlier ones they run into
    for c in first {
      for f in queue {
        guard c.2 is Round(r) &&
          at(draft.faces, f).surface is Cylinder(radius~, ..) &&
          r <= radius + 1.0e-9 else {
          raise other_way()
        }
      }
    }
    // with those of the others that the body has without the earlier rounds, where all are
    return in_turn(
      body,
      draft,
      [..first, ..rest],
      [],
      queue,
      on_record,
      warning,
      blend,
    ) catch {
      _ => in_turn(body, draft, first, rest, queue, on_record, warning, blend)
    }
  }
  in_turn(body, draft, first, rest, queue, on_record, warning, blend)
}

///|
/// `first` on the body without the rounds of `queue`, those again, then `rest`.
fn in_turn(
  body : @brep.Brep,
  draft : Draft,
  first : Array[(Int32, Int32, Cut)],
  rest : Array[(Int32, Int32, Cut)],
  queue : Array[Int32],
  on_record : Array[Int32],
  warning : String,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let other_way = () => NotCovered(FOUR_FACES)
  let queue = queue.copy()
  let dead = Array::make(draft.faces.length(), false)
  // the rounds there, and those that meet them
  let rounds : Array[Earlier] = []
  let mut next = 0
  let mut kind : Bool? = None
  while queue.get(next) is Some(i) {
    next += 1
    if at(dead, i) {
      continue
    }
    guard on_record.contains(i) else { raise other_way() }
    let (round, own) = draft.earlier(i)
    // (all at ridges or all at valleys, whatever the edge itself is)
    guard kind.unwrap_or(own) == own else { raise other_way() }
    kind = Some(own)
    dead[i] = true
    rounds.push(round)
    for q in at(at(draft.faces, i).loops, 0) {
      let (a, b) = draft.edge_faces(q.edge)
      let other = if a == i { b } else { a }
      if !(at(draft.faces, other).surface is Plane(..)) {
        queue.push(other)
      }
    }
  }
  let sharp = draft.without(dead, Map([]))
  let live : Array[DFace] = []
  for i, f in sharp.faces {
    if !at(dead, i) {
      live.push({ ..f, from: Operand(i), })
    }
  }
  // where the edge's round is as large as the one at one end alone the app's body is another
  for c in first {
    let size = match c.2 {
      Round(r) => r
      Flat(_, _) => raise other_way()
    }
    let mut same = false
    let mut other = false
    for v in [at(draft.edges, c.1).ends.0, at(draft.edges, c.1).ends.1] {
      for e in rounds {
        if at(draft.faces, e.face).loops
          .iter()
          .any(l => {
            l
            .iter()
            .any(q => {
              let w = draft.edges[q.edge].ends
              w.0 == v || w.1 == v
            })
          }) {
          if (e.radius - size).abs() < 1.0e-9 {
            same = true
          } else {
            other = true
          }
        }
      }
    }
    guard !(same && other) else { raise other_way() }
  }
  let bare = { ..sharp, faces: live, }.checked(_ => true)
  let healed = Draft::hollow(bare.body)
  let lines = rounds.map(r => healed.line_through(r.on_edge))
  let back : Array[(Int32, Int32, Cut)] = []
  for k, r in rounds {
    back.push((k, at(lines, k), Round(r.radius)))
  }
  // put back as they were they make the body it was
  let (was, _) = Draft::reading(body).measure()
  let (again, _) = Draft::reading(blend(bare.body, back).body).measure()
  guard (again - was).abs() <= 1.0e-9 * was.abs() else { raise other_way() }
  let ups : Array[(Int32, Int32, Cut)] = []
  for c in first {
    let middle = at(draft.edges, c.1).middle()
    ups.push((c.0, healed.line_through(middle, curved=true), c.2))
  }
  let once = blend(bare.body, ups)
  // what is left of each sharp edge, and the arcs that now join them
  let now = Draft::hollow(once.body)
  let picked : Array[(Int32, Int32)] = []
  for k, line in lines {
    let (a, b) = at(healed.edges, line).ends
    let (a, b) = (at(healed.vertices, a).point, at(healed.vertices, b).point)
    let d = unit_of(b - a)
    let on = (p : @values.Vec3) => {
      let r = p - a
      let s = r.dot(d)
      s > -1.0e-7 &&
      s < (b - a).len() + 1.0e-7 &&
      (r - d.scale(s)).len() < 1.0e-7
    }
    let mut found : Int32? = None
    for i, e in now.edges {
      if e.curve is Line(..) &&
        on(at(now.vertices, e.ends.0).point) &&
        on(at(now.vertices, e.ends.1).point) {
        guard found is None else { raise other_way() }
        found = Some(i)
      }
    }
    guard found is Some(edge) else { raise other_way() }
    picked.push((k, edge))
  }
  let chain = chain_of(now, picked)
  let last : Array[(Int32, Int32, Cut)] = []
  // for each edge of the chain past the lines, the crease its patch takes the place of
  let creases : Array[(Int32, Int32, Int32)] = []
  for j, c in chain {
    last.push((c.0, c.1, Round(at(rounds, c.0).radius)))
    if j < picked.length() {
      continue
    }
    let e = at(now.edges, c.1)
    let mut met = 0
    for p in picked {
      let v = at(now.edges, p.1).ends
      if v.0 == e.ends.0 || v.1 == e.ends.0 {
        guard at(rounds, p.0).radius == at(rounds, c.0).radius else {
          raise other_way()
        }
        met += 1
      }
      if v.0 == e.ends.1 || v.1 == e.ends.1 {
        guard at(rounds, p.0).radius == at(rounds, c.0).radius else {
          raise other_way()
        }
        met += 1
      }
    }
    let (a, b) = now.edge_faces(c.1)
    let up = match (at(once.faces, a), at(once.faces, b)) {
      (Blend(edge~, ..), Operand(_)) | (Operand(_), Blend(edge~, ..)) => edge
      _ => raise other_way()
    }
    guard met == 2 && place_of(ups, u => u.1 == up) is Some(k) else {
      raise other_way()
    }
    let cut = at(first, k)
    let ends = at(draft.edges, cut.1).ends
    let m = e.middle()
    let far = (v : Int32) => (draft.vertices[v].point - m).len()
    let v = if far(ends.0) <= far(ends.1) { ends.0 } else { ends.1 }
    let mut crease : Int32? = None
    for i, o in draft.edges {
      if o.ends.0 == v || o.ends.1 == v {
        let (f, g) = draft.edge_faces(i)
        if at(dead, f) && at(dead, g) {
          crease = Some(i)
        }
      }
    }
    guard crease is Some(crease) else { raise other_way() }
    creases.push((c.1, crease, cut.0))
  }
  let made = blend(once.body, last)
  let faces : Array[FaceFrom] = []
  let through = (f : FaceFrom) => {
    match f {
      Operand(i) => at(bare.faces, i)
      Blend(edge~, pick~) => {
        guard place_of(ups, u => u.1 == edge) is Some(k) else {
          raise other_way()
        }
        Blend(edge=at(first, k).1, pick~)
      }
      _ => raise other_way()
    }
  }
  for f in made.faces {
    faces.push(
      match f {
        Operand(i) => through(at(once.faces, i))
        Blend(edge~, ..) =>
          match place_of(creases, c => c.0 == edge) {
            Some(k) => {
              let (_, crease, pick) = at(creases, k)
              Blend(edge=crease, pick~)
            }
            None => {
              guard place_of(picked, p => p.1 == edge) is Some(k) else {
                raise other_way()
              }
              Operand(at(rounds, at(picked, k).0).face)
            }
          }
        _ => raise other_way()
      },
    )
  }
  // beside others the app refuses rounds larger than the earlier ones they run into
  if rest.is_empty() {
    return { body: made.body, faces, warning, }
  }
  // the others, found again
  let left = Draft::hollow(made.body)
  let others : Array[(Int32, Int32, Cut)] = []
  for c in rest {
    let middle = at(draft.edges, c.1).middle()
    others.push((c.0, left.line_through(middle, curved=true), c.2))
  }
  let whole = blend(made.body, others)
  {
    body: whole.body,
    faces: whole.faces.map(f => {
      match f {
        Operand(i) => at(faces, i)
        Blend(edge~, pick~) => {
          guard place_of(others, o => o.1 == edge) is Some(k) else {
            raise other_way()
          }
          Blend(edge=at(rest, k).1, pick~)
        }
        Corner(v) => {
          // the same vertex of the body as it was
          let p = at(left.vertices, v).point
          guard place_of(draft.vertices, o => (o.point - p).len() < 1.0e-7)
            is Some(k) else {
            raise other_way()
          }
          Corner(k)
        }
        _ => raise other_way()
      }
    }),
    warning,
  }
}
