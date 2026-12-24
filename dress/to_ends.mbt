// New in this port, not ported: blends of straight ridges whose bands run past what their edges
// end on. The original's blend executives (solidcore-blend) trim each blend with the faces at its
// ends; here the blend's section is carried along the edge and what it takes of the body is taken
// off. How it ends was found by asking SolidCraft's app, and is in the original's own tests
// (`a_chamfer_running_into_two_earlier_ones_takes_what_lies_beyond_it` and
// `a_chamfer_is_not_cut_as_its_half_space_under_a_post_or_past_a_groove_or_a_step` of
// solidcore-ops/tests/blend_chamfer_corner.rs):
// - it runs on through two faces that take the corner off together, and the faces beside them;
// - at a face square to the edge it stops in that face's plane, with a wall of its own where the
//   body goes on past it, as under a slot across the edge;
// - an edge that ends both ways has no such wall: the size is refused.

///|
/// Where a blend's section stops at one end of its edge.
priv enum Halt {
  /// At this face, square to the edge, so far along it, and past these beside it.
  Square(face~ : Int32, at~ : Double, past~ : Array[Int32])
  /// Past these faces.
  On(Array[Int32])
  /// At this face, the cone of this body, on which the edge ends.
  Cone(Int32, @brep.Brep)
}

///|
/// The faces at `v` but the strip's own, or nothing where they aren't one, or two that take the
/// corner off together.
fn Draft::corner_past_edge(
  self : Draft,
  s : Strip,
  v : Int32,
) -> Array[Int32]? raise DressError {
  let own = [s.faces.0, s.faces.1]
  let others : Array[Int32] = []
  let mut edges = 0
  let mut between : Int32? = None
  for i, e in self.edges {
    if i == s.edge || (e.ends.0 != v && e.ends.1 != v) {
      continue
    }
    edges += 1
    let (a, b) = self.edge_faces(i)
    if !own.contains(a) && !own.contains(b) {
      between = Some(i)
    }
    for f in [a, b] {
      if !own.contains(f) && !others.contains(f) {
        others.push(f)
      }
    }
  }
  match others {
    [_] if edges == 2 => Some(others)
    [f, g] if edges == 3 => {
      if self.under_bevels(s, v) {
        return Some(others)
      }
      // one wall in two faces that join smoothly
      guard between is Some(joint) else { return None }
      if (self.normal_of(f, joint) - self.normal_of(g, joint)).len() < 1.0e-6 {
        Some(others)
      } else {
        None
      }
    }
    _ => None
  }
}

///|
/// How far along the strip the faces reach, from the edge's own two ends out.
fn Draft::span_of(
  self : Draft,
  s : Strip,
  faces : Array[Int32],
) -> (Double, Double) raise DressError {
  let mut low = 0.0
  let mut high = s.length
  for f in faces {
    for l in at(self.faces, f).loops {
      for p in self.loop_points(l, 16) {
        let t = (p - s.start).dot(s.d)
        low = fmin(low, t)
        high = fmax(high, t)
      }
    }
  }
  (low, high)
}

///|
/// `faces` and those that meet one of them in a ridge, the strip's own two left out.
fn Draft::over_ridges(
  self : Draft,
  s : Strip,
  faces : Array[Int32],
) -> Array[Int32] raise DressError {
  let out = faces.copy()
  for i in 0..<self.edges.length() {
    let (a, b) = self.edge_faces(i) catch { _ => continue }
    for p in [(a, b), (b, a)] {
      if faces.contains(p.0) &&
        !out.contains(p.1) &&
        p.1 != s.faces.0 &&
        p.1 != s.faces.1 &&
        self.convex(i) == Some(true) {
        out.push(p.1)
      }
    }
  }
  out
}

///|
/// Where the strip stops at a corner of four faces of which one is square to it and another meets
/// that in a ridge there, the body drawing back from the plane of the first.
fn Draft::receding_at(
  self : Draft,
  s : Strip,
  v : Int32,
) -> Halt raise DressError {
  let own = [s.faces.0, s.faces.1]
  for i, e in self.edges {
    if i == s.edge || (e.ends.0 != v && e.ends.1 != v) {
      continue
    }
    let (a, b) = self.edge_faces(i)
    guard !own.contains(a) && !own.contains(b) && self.convex(i) == Some(true) else {
      continue
    }
    for f in [a, b] {
      guard at(self.faces, f).surface is Plane(..) else { continue }
      let (o, n) = self.flat_face(f)
      if n.cross(s.d).len() < 1.0e-9 {
        let past = self.over_joints(s, self.over_ridges(s, [f]))
        return Square(face=f, at=(o - s.start).dot(s.d), past~)
      }
    }
  }
  raise NotCovered(FOUR_FACES)
}

///|
/// `faces` and those that run on smoothly from them, one after another, the strip's own two left out.
fn Draft::over_joints(
  self : Draft,
  s : Strip,
  faces : Array[Int32],
) -> Array[Int32] raise DressError {
  let out = faces.copy()
  let mut grown = true
  while grown {
    grown = false
    for i in 0..<self.edges.length() {
      let (a, b) = self.edge_faces(i) catch { _ => continue }
      for p in [(a, b), (b, a)] {
        if out.contains(p.0) &&
          !out.contains(p.1) &&
          p.1 != s.faces.0 &&
          p.1 != s.faces.1 &&
          (self.normal_of(a, i) - self.normal_of(b, i)).len() < 1.0e-6 {
          out.push(p.1)
          grown = true
        }
      }
    }
  }
  out
}

///|
/// What a blend between its ends leaves of the body, or that it doesn't fit.
priv enum Between {
  Built(@brep.Brep, Array[FaceFrom], Double)
  /// It is too large in a way the original refuses.
  Past
}

///|
/// One blend taken off `solid`, whose faces are named `faces` by those of `body`, the body as it
/// was. Raises where the blend is none of these.
fn blend_between(
  draft : Draft,
  body : @brep.Brep,
  s : Strip,
  solid : @brep.Brep,
  faces : Array[FaceFrom],
) -> Between raise DressError {
  let (v, w) = s.vertices(draft.edges)
  // each end's ways, the narrower first
  let ways : Array[Array[Halt]] = []
  let mut four = false
  let mut pairs = (false, false)
  let mut receding = false
  for v in [v, w] {
    guard draft.corner_past_edge(s, v) is Some(here) else {
      ways.push([draft.receding_at(s, v)])
      receding = true
      continue
    }
    if here.length() == 2 {
      four = true
      pairs = if ways.is_empty() { (true, pairs.1) } else { (pairs.0, true) }
    }
    let section = [
      s.start,
      s.start + s.into.0.scale(s.back.0),
      s.start + s.into.1.scale(s.back.1),
    ]
    if draft.cone_at(s, v, section, s.reach()) is Some(cone) {
      ways.push([Cone(at(here, 0), cone)])
      continue
    }
    let joined = draft.over_joints(s, here)
    if here.length() == 1 && joined.length() > 1 {
      ways.push([On(joined)])
      continue
    }
    if here is [f] && at(draft.faces, f).surface is Plane(..) {
      let (o, n) = draft.flat_face(f)
      if n.cross(s.d).len() < 1.0e-9 {
        let at = (o - s.start).dot(s.d)
        // where the body draws back from that plane, what it has there is cut too
        let beside = draft.over_joints(s, draft.over_ridges(s, here))
        ways.push([
          Square(face=f, at~, past=[]),
          Square(face=f, at~, past=beside),
        ])
        continue
      }
    }
    ways.push([On(here), On(draft.over_ridges(s, here))])
  }
  // the blend's contact with each of its own faces lies on that face, but for its ends
  for side in [(s.faces.0, s.into.0, s.back.0), (s.faces.1, s.into.1, s.back.1)] {
    let (face, into, back) = side
    let mut wide = 0.0
    for l in at(draft.faces, face).loops {
      for p in draft.loop_points(l, 16) {
        wide = fmax(wide, (p - s.start).dot(into))
      }
    }
    guard back <= wide + 1.0e-9 else { raise too_large() }
  }
  let outline = slice_of(s).outline(s.cut)
  for i, a in at(ways, 0) {
    for j, b in at(ways, 1) {
      // beside a corner of four the other end is a plain one
      if four && ((i > 0 && !pairs.0) || (j > 0 && !pairs.1)) {
        continue
      }
      let made = Some(
        taken_between(draft, body, s, outline, (a, b), solid, faces, (v, w)),
      ) catch {
        _ => None
      }
      guard made is Some((solid, names, gone, walls)) else { continue }
      if walls > 0 && four {
        return Past
      }
      guard walls == 0 || !receding else { raise NotCovered(FOUR_FACES) }
      // a round whose wall comes in two pieces isn't always built there
      guard walls <= 1 || (walls == 2 && s.cut is Flat(_, _)) else {
        raise NotCovered(FOUR_FACES)
      }
      return Built(solid, names, gone)
    }
  }
  // a chamfer's band with something standing on it, or a hole in it
  if four && s.cut is Flat(_, _) {
    for
      side in [(s.faces.0, s.into.0, s.back.0), (s.faces.1, s.into.1, s.back.1)] {
      let (face, into, back) = side
      for k, l in at(draft.faces, face).loops {
        if draft.island(face, k, [s.faces.0, s.faces.1]) is Some(i) &&
          draft.island_body(i, true).measure().0 > 0.0 {
          for p in draft.loop_points(l, 64) {
            if (p - s.start).dot(into) < back - 1.0e-7 {
              return Past
            }
          }
        }
      }
    }
  }
  raise NotCovered(FOUR_FACES)
}

///|
/// Nothing where no corner of the body lies on the blend's own line across the plane `along` the
/// strip, but for its two ends: through such a corner the original does not build it. Whether one
/// lies at an end.
fn Draft::clear_of_corners(
  self : Draft,
  s : Strip,
  along : Double,
) -> Bool raise DressError {
  let a = s.into.0.scale(s.back.0)
  let b = s.into.1.scale(s.back.1)
  let mut touched = false
  let across = b - a
  for v in self.vertices {
    let p = v.point - s.start
    let t = p.dot(s.d)
    if (t - along).abs() > 1.0e-6 {
      continue
    }
    let p = p - s.d.scale(t)
    let x = (p - a).dot(across) / across.dot(across)
    if x <= 1.0e-6 || x >= 1.0 - 1.0e-6 {
      touched = touched || (p - a).len() < 1.0e-6 || (p - b).len() < 1.0e-6
      continue
    }
    let off = match s.cut {
      Round(r) => ((p - s.center).len() - r).abs()
      Flat(_, _) => (p - a - across.scale(x)).len()
    }
    guard off > 1.0e-6 else { raise NotCovered(FOUR_FACES) }
  }
  touched
}

///|
/// The body `solid` without what the section takes off between two halts, its faces' names, the
/// volume gone, and how many walls close it.
fn taken_between(
  draft : Draft,
  body : @brep.Brep,
  s : Strip,
  outline : Outline,
  halts : (Halt, Halt),
  solid : @brep.Brep,
  faces : Array[FaceFrom],
  ends : (Int32, Int32),
) -> (@brep.Brep, Array[FaceFrom], Double, Int32) raise DressError {
  let gap = 0.1 * s.reach()
  let bounds = [s.faces.0, s.faces.1]
  let stop = (h : Halt, high : Bool) => {
    match h {
      Square(face~, at~, past~) => {
        bounds.push(face)
        bounds.append(past)
        at
      }
      Cone(face, _) => {
        bounds.push(face)
        let (a, b) = draft.span_of(s, [])
        if high {
          b + s.reach() + gap
        } else {
          a - s.reach() - gap
        }
      }
      On(past) => {
        bounds.append(past)
        let (a, b) = draft.span_of(s, past)
        if high {
          b + gap
        } else {
          a - gap
        }
      }
    }
  }
  let low = stop(halts.0, false)
  let high = stop(halts.1, true)
  let mut touched = false
  for h in [halts.0, halts.1] {
    if h is Square(at~, ..) {
      touched = draft.clear_of_corners(s, at) || touched
    }
  }
  let prism : Prism = {
    pick: s.pick,
    edge: s.edge,
    start: s.start,
    d: s.d,
    outline,
    bounds,
    ends: [],
    capped: false,
  }
  let (tool, kinds) = prism.body(low, high)
  for i, f in tool.faces {
    if f.surface is Plane(origin~, u_axis~, v_axis~) &&
      u_axis.cross(v_axis).cross(s.d).len() < 1.0e-9 {
      let t = (origin - s.start).dot(s.d)
      let h = if (t - low).abs() < (t - high).abs() { halts.0 } else { halts.1 }
      if h is Square(face~, ..) {
        kinds[i] = Wall(face)
      }
    }
  }
  let mut tool = tool
  let mut kinds = kinds
  for h in [halts.0, halts.1] {
    if h is Cone(face, cone) {
      let (cut, from) = combined(tool, cone, Difference)
      kinds = from.map(o => {
        match o {
          [(0, i), ..] => at(kinds, i)
          _ => Carried(face)
        }
      })
      tool = cut
    }
  }
  let (gone, _) = prism.piece(draft, body, tool, kinds).measure()
  let (next, from) = combined(solid, tool, Difference)
  let names : Array[FaceFrom] = []
  let mut walls = 0
  let mut rounds = 0
  for o in from {
    match o {
      [(0, i), ..] => names.push(at(faces, i))
      [(1, i), ..] =>
        match at(kinds, i) {
          Round_ => {
            names.push(Blend(edge=s.edge, pick=s.pick))
            rounds += 1
          }
          Wall(f) => {
            let first = halts.0 is Square(face~, ..) && face == f
            names.push(Corner(if first { ends.0 } else { ends.1 }))
            walls += 1
          }
          Carried(f) => names.push(Operand(f))
          _ => raise too_large()
        }
      _ => raise too_large()
    }
  }
  guard rounds == 1 else { raise too_large() }
  // a wall whose foot is the end of the blend's own section
  guard walls == 0 || !touched else { raise too_large() }
  (next, names, gone, walls)
}

///|
/// The body with each blend taken off between its ends; edges that share a corner are another
/// matter. For "a blend that ends where other than three faces meet", "a blend larger than the
/// faces beside its edges" and `HIDDEN`, where the other ways raise them. `islands`: the body
/// with the bosses and holes beside the edges, where `body` is without them: an edge that runs on
/// past two faces isn't covered then, nor is one with something wholly inside its band.
fn blend_to_ends(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  islands~ : @brep.Brep? = None,
) -> Dressed raise DressError {
  let other = () => NotCovered(FOUR_FACES)
  let draft = Draft::of(body)
  let strips : Array[Strip] = []
  let ends : Array[Int32] = []
  for c in cuts {
    guard at(draft.edges, c.1).curve is Line(..) else { raise other() }
    let s = strip_of(draft, c.0, c.1, c.2, None)
    guard !s.concave else { raise other() }
    let (v, w) = s.vertices(draft.edges)
    guard !ends.contains(v) && !ends.contains(w) else { raise other() }
    if islands is Some(full) {
      for v in [v, w] {
        guard draft.corner_past_edge(s, v) is Some([_]) else { raise other() }
      }
      guard !s.holds_something(Draft::of(full)) else { raise other() }
    }
    ends.push(v)
    ends.push(w)
    strips.push(s)
  }
  // blends that meet at an edge between them, beside which both run, have no room there
  for i, s in strips {
    for j in 0..<i {
      guard !draft.close_between(s, strips[j]) else { raise other() }
    }
  }
  let (whole, _) = draft.measure()
  let mut volume = whole
  let mut solid = body
  let mut faces : Array[FaceFrom] = Array::makei(body.faces.length(), i => {
    Operand(i)
  })
  for s in strips {
    match blend_between(draft, body, s, solid, faces) {
      Built(next, names, gone) => {
        solid = next
        faces = names
        volume -= gone
      }
      Past => {
        guard strips.length() == 1 else { raise other() }
        raise Refused(past_ends(draft, body, s, faces))
      }
    }
  }
  let after = Draft::of(solid)
  let (v, _) = after.measure()
  // (each takes what it does off the body as it was, so none reaches another)
  guard (v - volume).abs() <= 1.0e-9 * whole else { raise other() }
  after.check_joined()
  solid.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  let (solid, faces) = with_whole_cones(solid, faces) catch {
    // (in pieces it is right too)
    _ => (solid, faces)
  }
  { body: solid, faces, warning, }
}

///|
/// The original's refusal: of an equal chamfer with the largest distance that builds
/// (`chamfer_with` of crates/doc/src/eval.rs), of a round without one.
fn past_ends(
  draft : Draft,
  body : @brep.Brep,
  s : Strip,
  faces : Array[FaceFrom],
) -> String raise DressError {
  match s.cut {
    Round(_) => "the fillet is larger than the faces beside its edges allow"
    Flat(a, b) => {
      guard a == b else { raise NotCovered(FOUR_FACES) }
      let found = largest_that_fits(a, None, d => {
        let s = strip_of(draft, s.pick, s.edge, Flat(d, d), None)
        match blend_between(draft, body, s, body, faces) {
          Built(_, _, _) => Ok(())
          Past => Err(None)
        }
      })
      guard found is Some((largest, _)) else { raise NotCovered(FOUR_FACES) }
      "the chamfer is larger than the faces beside its edges allow; the largest distance that fits is \{trimmed_mm(largest)} mm"
    }
  }
}

///|
/// Whether a loop of a flat face of `full` lies wholly inside the strip's band.
fn Strip::holds_something(self : Strip, full : Draft) -> Bool raise DressError {
  for
    side in [
      (self.normals.0, self.into.0, self.back.0),
      (self.normals.1, self.into.1, self.back.1),
    ] {
    let (n, into, back) = side
    for f in full.faces {
      if f.loops.length() < 2 {
        continue
      }
      for l in f.loops {
        if full
          .loop_points(l, 32)
          .iter()
          .all(p => {
            let p = p - self.start
            let t = p.dot(self.d)
            p.dot(n).abs() < 1.0e-7 &&
            p.dot(into) < back &&
            t > 0.0 &&
            t < self.length
          }) {
          return true
        }
      }
    }
  }
  false
}

///|
/// Whether an edge that joins an end of `a` to an end of `b` is shorter than what both take of it.
fn Draft::close_between(
  self : Draft,
  a : Strip,
  b : Strip,
) -> Bool raise DressError {
  let (v, w) = a.vertices(self.edges)
  let (x, y) = b.vertices(self.edges)
  // how far along `d` from an end the strip's band reaches, on the face it shares with the edge
  let takes = (s : Strip, d : @values.Vec3) => {
    let mut most = 0.0
    for
      side in [
        (s.normals.0, s.into.0, s.back.0),
        (s.normals.1, s.into.1, s.back.1),
      ] {
      let (n, into, back) = side
      let slope = d.dot(into)
      if d.dot(n).abs() < 1.0e-7 && slope > 1.0e-7 {
        most = fmax(most, back / slope)
      }
    }
    most
  }
  for i, e in self.edges {
    // what lies inside a cone stays
    let (f, g) = self.edge_faces(i) catch { _ => (-1, -1) }
    if f >= 0 &&
      e.curve is Circle(..) &&
      (
        at(self.faces, f).surface is Cone(..) ||
        at(self.faces, g).surface is Cone(..)
      ) {
      continue
    }
    let (p, q) = if (e.ends.0 == v || e.ends.0 == w) &&
      (e.ends.1 == x || e.ends.1 == y) {
      (e.ends.0, e.ends.1)
    } else if (e.ends.1 == v || e.ends.1 == w) &&
      (e.ends.0 == x || e.ends.0 == y) {
      (e.ends.1, e.ends.0)
    } else {
      continue
    }
    let way = at(self.vertices, q).point - at(self.vertices, p).point
    let length = way.len()
    if length < 1.0e-9 || !(e.curve is Line(..)) {
      return true
    }
    let d = way.scale(1.0 / length)
    if takes(a, d) + takes(b, -d) > length - 1.0e-6 {
      return true
    }
  }
  false
}
