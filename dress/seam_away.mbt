// New in this port, not ported: blends round a post's foot or rim whose wall has its seam so near
// the end of the edge that a blend takes all there is of the edge between the two. The original
// (solidcore-blend/src/blend/seam_pieces.rs) reads the pieces a seam cuts an edge into as one;
// here the wall gets its seam elsewhere first.

///|
/// The edges `cuts` blended by `blend` on the body with the seam of their round wall elsewhere, and
/// with those of the walls they end at too where that is still too little. `moved`: the walls whose
/// seams are elsewhere already. `further`: whether to go on to other walls. `ends_first`: the walls
/// the edges end at before their own. `beside_too`: whether the seam keeps clear of the edges that
/// follow on the same circle as well.
fn blend_seam_away(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
  moved~ : Array[@brep.Surface] = [],
  further~ : Bool = true,
  ends_first~ : Bool = false,
  beside_too~ : Bool = true,
) -> Dressed raise DressError {
  let done = moved
  let no = () => NotCovered("a wall whose seam stays where it is")
  let draft = Draft::hollow(body)
  let (before, _) = draft.measure()
  // walls beside the edges, then those whose seam comes down on the end of one
  let walls : Array[Int32] = []
  let ends : Array[Int32] = []
  for c in cuts {
    let (a, b) = draft.edge_faces(c.1)
    if at(draft.edges, c.1).curve is Circle(..) {
      for f in [a, b] {
        if at(draft.faces, f).surface is Cylinder(..) && !walls.contains(f) {
          walls.push(f)
        }
      }
    }
    let (v, w) = at(draft.edges, c.1).ends
    ends.push(v)
    ends.push(w)
  }
  let beside = walls.copy()
  for k, f in draft.faces {
    if f.surface is Cylinder(..) &&
      !walls.contains(k) &&
      f.own_seam() is Some(q) &&
      (ends.contains(q.start(draft)) || ends.contains(q.end(draft))) {
      walls.push(k)
    }
  }
  // and those that a seam has cut in two there
  for k, f in draft.faces {
    if further &&
      f.surface is Cylinder(..) &&
      !walls.contains(k) &&
      f.loops
      .iter()
      .any(l => {
        l
        .iter()
        .any(q => {
          let e = draft.edges[q.edge].ends
          ends.contains(e.0) || ends.contains(e.1)
        })
      }) {
      walls.push(k)
    }
  }
  let walls = if ends_first {
    [
      ..walls.filter(w => !beside.contains(w)),
      ..walls.filter(w => beside.contains(w)),
    ]
  } else {
    walls
  }
  let mut found : (Draft, Map[Int32, Int32])? = None
  let mut from = -1
  for wall in walls {
    if done.iter().any(s => same_cylinder(s, draft.faces[wall].surface)) {
      continue
    }
    // the edges its seam is to stay away from
    let run : Array[Int32] = []
    for l in at(draft.faces, wall).loops {
      for q in l {
        let e = at(draft.edges, q.edge)
        if e.curve is Circle(..) &&
          (
            cuts.iter().any(c => c.1 == q.edge) ||
            (beside_too && (ends.contains(e.ends.0) || ends.contains(e.ends.1)))
          ) {
          run.push(q.edge)
        }
      }
    }
    if !run.is_empty() && draft.unseamed(wall, run) is Some(moved) {
      found = Some(moved)
      from = wall
      break
    }
  }
  guard found is Some((moved, gone)) else { raise no() }
  // the same body still
  let base = moved.checked(v => (v - before).abs() <= 1.0e-9 * before.abs())
  let now = Draft::hollow(base.body)
  let here : Array[(Int32, Int32, Cut)] = []
  let picked : Array[Int32] = []
  for c in cuts {
    let middle = at(moved.edges, gone.get(c.1).unwrap_or(c.1)).middle()
    let mut found : Int32? = None
    for i, e in now.edges {
      if (e.middle() - middle).len() < 1.0e-9 {
        found = Some(i)
      }
    }
    guard found is Some(edge) else { raise no() }
    if !here.iter().any(h => h.1 == edge) {
      here.push((c.0, edge, c.2))
      picked.push(c.1)
    }
  }
  let made = blend(base.body, here) catch {
    e if further && (e.is_too_large() || e.is_a_short_arc()) =>
      blend_seam_away(
        base.body,
        here,
        warning,
        blend,
        moved=[..done, at(draft.faces, from).surface],
        ends_first~,
        beside_too~,
      ) catch {
        _ => raise e
      }
    e => raise e
  }
  let faces = made.faces.map(f => {
    match f {
      Operand(i) => at(base.faces, i)
      Blend(edge~, pick~) => {
        guard place_of(here, h => h.1 == edge) is Some(k) else {
          raise Broken("a blend without its edge")
        }
        Blend(edge=at(picked, k), pick~)
      }
      other => other
    }
  })
  let made = { ..made, faces, warning, }
  // back where it was, where that comes on corners the body has
  let back = seam_back(draft, from, made) catch { _ => return made }
  let less = Some(
    @counts.merged(back.body).edges < @counts.merged(made.body).edges,
  ) catch {
    _ => None
  }
  if less == Some(true) {
    back
  } else {
    made
  }
}

///|
/// Whether a seam or a joint of an arc is in a blend's way.
fn DressError::is_a_short_arc(self : DressError) -> Bool {
  self is NotCovered(why) &&
  (
    why.contains("an arc in pieces too short to fit") ||
    why.contains("an end that runs over a joint of its arc")
  )
}

///|
fn same_cylinder(a : @brep.Surface, b : @brep.Surface) -> Bool {
  guard a is Cylinder(frame=f, radius=r) && b is Cylinder(frame=g, radius=s) else {
    return false
  }
  let axis = f.x_axis.cross(f.y_axis)
  let off = g.origin - f.origin
  (r - s).abs() < 1.0e-9 &&
  axis.cross(g.x_axis.cross(g.y_axis)).len() < 1.0e-9 &&
  (off - axis.scale(off.dot(axis))).len() < 1.0e-9
}

///|
/// A use of the edge at which a face closes on itself.
fn DFace::own_seam(self : DFace) -> DUse? {
  let seen : Array[Int32] = []
  for l in self.loops {
    for q in l {
      if seen.contains(q.edge) {
        return Some(q)
      }
      seen.push(q.edge)
    }
  }
  None
}

///|
/// `made` with the seam of `before`'s wall `wall` where that has it.
fn seam_back(
  before : Draft,
  wall : Int32,
  made : Dressed,
) -> Dressed raise DressError {
  let no = () => NotCovered("a seam that isn't put back")
  guard at(before.faces, wall).own_seam() is Some(q) else { raise no() }
  let place = before.use_ends(q).0.x
  let after = Draft::hollow(made.body)
  let surface = at(before.faces, wall).surface
  guard after.faces.iter().filter(f => f.surface == surface).count() == 1 &&
    place_of(after.faces, f => f.surface == surface) is Some(k) &&
    after.unseamed(k, [], place~) is Some((back, _)) else {
    raise no()
  }
  let (volume, _) = after.measure()
  let back = back.checked(v => (v - volume).abs() <= 1.0e-9 * volume.abs())
  let faces = back.faces.map(f => {
    guard f is Operand(i) else { raise no() }
    at(made.faces, i)
  })
  { ..made, body: back.body, faces, }
}

///|
/// The widest stretch of a circle once round in `turn` that none of `runs` covers.
fn widest_gap(
  runs : Array[(Double, Double)],
  turn : Double,
) -> (Double, Double)? {
  let sorted = runs.map(r => {
    let by = -(r.0 / turn).floor() * turn
    (r.0 + by, r.1 + by)
  })
  sorted.sort_by((a, b) => a.0.compare(b.0))
  guard sorted.get(0) is Some(first) else { return None }
  let mut best : (Double, Double)? = None
  let mut end = first.1
  for r in [..sorted[1:], (first.0 + turn, first.1 + turn)] {
    if r.0 > end &&
      (best is None || (best is Some((a, b)) && r.0 - end > b - a)) {
      best = Some((end, r.0))
    }
    end = fmax(end, r.1)
  }
  best
}
