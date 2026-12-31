// The groove between two plates and the bead that fills it (`weld_groove.rs`), where every face
// runs straight along the joint: flat ones, and round ones with their axis along it.

///|
/// So many zones off still count as there.
const ALLOWANCE = 8.0

///|
/// The mark of a weld with no groove to fill stands so high.
const MARK_HEIGHT = 0.2

///|
/// One part's side of a groove.
priv struct GroovePart {
  part : Part
  faces : Array[Int32]
  outer : Int32
  called : String
}

///|
/// A groove face along the joint: from where to where it is whole, and its line or arc across.
priv struct FaceRead {
  face : Int32
  span : (Double, Double)
  section : Seg2?
}

///|
/// Two parts and what keeps one section between them.
priv struct GrooveJoint {
  frame : Plane
  along : Vec3
  /// Where the joint starts and ends along it, from the frame's origin.
  start : Double
  end : Double
  /// The stretches of one section, from the frame's origin, each with its two walls.
  stretches : Array[((Double, Double), (Array[Seg2], Array[Seg2]))]
  reads : (Array[FaceRead], Array[FaceRead])
}

///|
/// Where plates meet with no groove between them, on one side.
priv struct SeamLine {
  at : Vec2
  up : Bool
  thickness : Double
  step : Double
}

///|
priv enum Grooved {
  /// With the frame of its section, y out of the groove.
  Filled(Part, Array[Notice], Plane)
  /// The walls touch: only marks.
  Closed(
    frame~ : Plane,
    along~ : (Double, Double),
    arrow~ : SeamLine,
    other~ : SeamLine?,
    notes~ : Array[Notice],
  )
}

///|
fn near2(p : Vec2, q : Vec2, tol : Double) -> Bool {
  (p.x - q.x).abs() <= tol && (p.y - q.y).abs() <= tol
}

///|
fn seg_ends(seg : Seg2) -> (Vec2, Vec2) {
  match seg {
    Line(a~, b~) => (a, b)
    seg => (@geom.seg_start(seg), @geom.seg_end(seg))
  }
}

///|
/// The groove faces in order from the toe, each sharing an edge with the one before, and the edges
/// of the toe; else why they are no such chain.
fn GroovePart::chain(
  self : GroovePart,
  faces : Array[Int32],
) -> Result[(Array[Int32], Array[Int32]), String] raise Refusal {
  let edges = self.part.edges()
  let shared = (f : Int32, g : Int32) => {
    let out = []
    for i, e in edges {
      if e.0.contains(f) && e.0.contains(g) {
        out.push(i)
      }
    }
    out
  }
  let next : Array[Array[Int32]] = []
  for f in faces {
    let near = faces.filter(g => g != f && !shared(f, g).is_empty())
    if near.length() > 2 {
      return Err(
        "the \{self.called} part's groove faces are not one chain: face \{f} is off it",
      )
    }
    next.push(near)
  }
  let beside = []
  for i, f in faces {
    if !shared(f, self.outer).is_empty() {
      beside.push(i)
    }
  }
  guard beside is [first] && next[first].length() <= 1 else {
    return Err(
      "the \{self.called} part's outer face \{self.outer} does not meet its groove faces at a toe",
    )
  }
  let order = [faces[first]]
  let mut at = first
  while next[at].iter().find_first(g => !order.contains(g)) is Some(g) {
    order.push(g)
    at = faces.search(g).unwrap_or(at)
  }
  if faces.iter().find_first(f => !order.contains(f)) is Some(off) {
    return Err(
      "the \{self.called} part's groove faces are not one chain: face \{off} is off it",
    )
  }
  Ok((order, shared(faces[first], self.outer)))
}

///|
/// The points of a face's edges.
fn Part::points_of(self : Part, face : Int32) -> Array[Vec3] raise Refusal {
  let out = []
  for e in self.edges() {
    if e.0.contains(face) {
      out.append(e.1)
    }
  }
  out
}

///|
/// Whether a face runs straight along `d`, within the zone.
fn Part::straight_along(
  self : Part,
  face : Int32,
  d : Vec3,
) -> Bool raise Refusal {
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  let points = self.points_of(face)
  for p in points {
    lo = lo.min(dot(p, d))
    hi = hi.max(dot(p, d))
  }
  if self.flat(face) {
    points is [p, ..] &&
    dot(self.normal(face, p), d).abs() * (hi - lo) <= @channel.ZONE
  } else if self.brep.faces[face].surface is Cylinder(frame~, ..) {
    length(cross(cross(frame.x_axis, frame.y_axis), d)) * (hi - lo) <=
    @channel.ZONE
  } else {
    uncovered("a groove with a face that is neither flat nor round")
  }
}

///|
/// The way every face runs: across the two plane normals farthest from parallel, else a round
/// face's axis.
fn way_along(faces : Array[(GroovePart, Int32)]) -> Vec3 raise Refusal {
  let normals = []
  let mut axis = None
  for one in faces {
    let (pick, f) = one
    if pick.part.flat(f) {
      if pick.part.points_of(f) is [p, ..] {
        normals.push(pick.part.normal(f, p))
      }
    } else if pick.part.brep.faces[f].surface is Cylinder(frame~, ..) &&
      axis is None {
      axis = Some(cross(frame.x_axis, frame.y_axis))
    }
  }
  let mut best = vec3(0.0, 0.0, 0.0)
  for i, n in normals {
    for m in normals[i + 1:] {
      let c = cross(n, m)
      if length(c) > length(best) {
        best = c
      }
    }
  }
  let found = if length(best) > 1.0e-6 { unit(best) } else { axis }
  guard found is Some(d) else {
    refuse("the faces give no direction for the joint")
  }
  for one in faces {
    if !one.0.part.straight_along(one.1, d) {
      uncovered("a groove whose faces don't all run straight along the joint")
    }
  }
  d
}

///|
/// The way from an edge into a face beside it, square to the edge.
fn Part::into_face(
  self : Part,
  edge : Int32,
  face : Int32,
) -> Vec3 raise Refusal {
  guard self.edges()[edge].1 is [first, .., last] &&
    unit(last - first) is Some(t) else {
    uncovered("a groove with a round toe")
  }
  let n = self.normal(face, first)
  guard unit(cross(n, t)) is Some(way) else {
    uncovered("a groove with a toe this short")
  }
  for step in [1.0e-2, 1.0e-3, 1.0e-4] {
    for k in [0.5, 0.25, 0.75, 0.1, 0.9] {
      let p = between(first, last, k)
      let on = self.nearest(face, p + way.scale(step), 1.0e-6) is Some(_)
      let off = self.nearest(face, p - way.scale(step), 1.0e-6) is Some(_)
      if on != off {
        return if on { way } else { -way }
      }
    }
  }
  uncovered("a groove beside a face this narrow")
}

///|
fn in_plane(frame : Plane, p : Vec3) -> Vec2 {
  let v = p - frame.origin
  { x: dot(v, frame.x), y: dot(v, frame.y), }
}

///|
fn same_seg(a : Seg2, b : Seg2, tol : Double) -> Bool {
  let ((a0, a1), (b0, b1)) = (seg_ends(a), seg_ends(b))
  let ends = (near2(a0, b0, tol) && near2(a1, b1, tol)) ||
    (near2(a0, b1, tol) && near2(a1, b0, tol))
  ends &&
  (match (a, b) {
    (Line(..), Line(..)) => true
    (
      Arc(center=c, radius=r, start=s0, sweep=w0),
      Arc(center=k, radius=q, start=s1, sweep=w1),
    ) => {
      let (from, wide) = if w0 < 0.0 { (s0 + w0, -w0) } else { (s0, w0) }
      let (from2, wide2) = if w1 < 0.0 { (s1 + w1, -w1) } else { (s1, w1) }
      let eps = tol / r.max(tol)
      let turns = (from - from2) / (2.0 * PI)
      near2(c, k, tol) &&
      (r - q).abs() <= tol &&
      (wide - wide2).abs() <= eps &&
      (turns - turns.round()).abs() * 2.0 * PI <= eps
    }
    _ => false
  })
}

///|
/// A groove face along the joint. `None` where no edge of it runs along the joint.
fn GroovePart::read(
  self : GroovePart,
  face : Int32,
  frame : Plane,
  d : Vec3,
) -> FaceRead? raise Refusal {
  let tol = @channel.ZONE * ALLOWANCE
  let part = self.part
  let interrupted = "face \{face} of the \{self.called} part has a hole, cut-out or notch: its section is not whole all along the joint"
  if part.brep.faces[face].loops.length() > 1 {
    refuse(interrupted)
  }
  // its edges along the joint, put end to end, and its ends
  let runs : Array[(Vec2, Array[((Double, Vec2), (Double, Vec2))])] = []
  let ends = []
  for i, e in part.edges() {
    guard e.0.contains(face) && e.1 is [first, .., last] else { continue }
    let one = p => (dot(p - frame.origin, d), in_plane(frame, p))
    let (p, q) = (one(first), one(last))
    let (p, q) = if p.0 <= q.0 { (p, q) } else { (q, p) }
    if q.0 - p.0 <= tol || !near2(p.1, q.1, tol) {
      ends.push(i)
      continue
    }
    match runs.iter().find_first(r => near2(r.0, p.1, tol)) {
      Some(r) => r.1.push((p, q))
      None => runs.push((p.1, [(p, q)]))
    }
  }
  if runs.is_empty() {
    return None
  }
  let whole = []
  for run in runs {
    run.1.sort_by((a, b) => a.0.0.compare(b.0.0))
    let mut to = run.1[0].1.0
    for piece in run.1[1:] {
      if piece.0.0 > to + tol {
        refuse(interrupted)
      }
      to = to.max(piece.1.0)
    }
    whole.push((run.1[0].0.0, to))
  }
  let from = whole.fold(init=@double.neg_infinity, (a, w) => a.max(w.0))
  let to = whole.fold(init=@double.infinity, (a, w) => a.min(w.1))
  // across: as its ends square to the joint have it, else between its two edges along it
  let mut section : Seg2? = None
  let mut agree = true
  for i in ends {
    let e = part.edges()[i]
    guard e.1 is [first, .., last] else { continue }
    let at = dot(first - frame.origin, d)
    if e.1.any(p => (dot(p - frame.origin, d) - at).abs() > @channel.ZONE) {
      continue
    }
    let (p, q) = (in_plane(frame, first), in_plane(frame, last))
    let seg = if part.flat(face) {
      line(p, q)
    } else {
      guard part.brep.faces[face].surface is Cylinder(frame=round, radius~) else {
        continue
      }
      let center = in_plane(frame, round.origin)
      let m = in_plane(frame, middle_of(e.1)) - p
      let chord = q - p
      let turn = turn_between(center, p, q)
      let sweep = if chord.x * m.y - chord.y * m.x < 0.0 {
        turn
      } else {
        turn - 2.0 * PI
      }
      let start = @det.atan2(p.y - center.y, p.x - center.x)
      Seg2::Arc(center~, radius~, start~, sweep~)
    }
    match section {
      None => section = Some(seg)
      Some(had) => agree = agree && same_seg(had, seg, @channel.ZONE)
    }
  }
  if !agree {
    section = None
  }
  if section is None && runs is [a, b] && part.flat(face) {
    section = Some(line(a.0, b.0))
  }
  Some({ face, span: (from, to), section, })
}

///|
/// One part's wall from its toe over the piece from `lo` to `hi`, with its last face. `None`
/// where it has none there; `why` keeps the first reason.
fn GroovePart::wall(
  self : GroovePart,
  reads : Array[FaceRead],
  frame : Plane,
  piece : (Double, Double),
  why : Ref[String?],
) -> (Array[Seg2], Int32)? raise Refusal {
  let zone = @channel.ZONE
  let faces = []
  for r in reads {
    if r.span.0 <= piece.0 + zone && r.span.1 >= piece.1 - zone {
      faces.push(r.face)
    }
  }
  if faces.is_empty() {
    return None
  }
  let (order, toe) = match self.chain(faces) {
    Ok(chain) => chain
    Err(text) => {
      if why.val is None {
        why.val = Some(text)
      }
      return None
    }
  }
  guard self.part.edges()[toe[0]].1 is [first, .., last] else { return None }
  let mut at = in_plane(frame, between(first, last, 0.5))
  let wall = []
  let tol = zone * ALLOWANCE
  for face in order {
    guard reads.iter().find_first(r => r.face == face) is Some(read) &&
      read.section is Some(seg) else {
      return None
    }
    let (a, b) = seg_ends(seg)
    let seg = if near2(a, at, tol) {
      seg
    } else if near2(b, at, tol) {
      reversed(seg)
    } else {
      return None
    }
    at = seg_ends(seg).1
    wall.push(seg)
  }
  Some((wall, order[order.length() - 1]))
}

///|
/// A wall whose last line runs on along its flat face past the other's root, ended there.
fn GroovePart::ended_at(
  self : GroovePart,
  face : Int32,
  wall : Array[Seg2],
  root : Vec2,
  at : Vec3,
) -> Array[Seg2]? raise Refusal {
  let tol = @channel.ZONE * ALLOWANCE
  guard wall is [.. before, Line(a~, b~)] &&
    self.part.flat(face) &&
    !near2(a, root, tol) &&
    !near2(b, root, tol) &&
    self.part.nearest(face, at, tol) is Some(_) else {
    return None
  }
  Some([..before, line(a, root)])
}

///|
fn in_space(frame : Plane, along : Vec3, p : Vec2, at : Double) -> Vec3 {
  frame.origin + frame.x.scale(p.x) + frame.y.scale(p.y) + along.scale(at)
}

///|
/// The joint between two parts, cut where its section changes.
fn groove_joint(
  left : GroovePart,
  right : GroovePart,
) -> GrooveJoint raise Refusal {
  let zone = @channel.ZONE
  for pick in [left, right] {
    if pick.faces.is_empty() {
      refuse("no groove face picked")
    }
    if pick.faces.contains(pick.outer) {
      if pick.faces.length() == 1 {
        uncovered("a butt weld of a T joint")
      }
      refuse(
        "the \{pick.called} part's outer face is one of its groove faces (a T joint's through part picks its outer face alone)",
      )
    }
    if !pick.part.flat(pick.outer) {
      uncovered("a butt weld between round faces")
    }
  }
  let all = []
  for pick in [left, right] {
    for f in pick.faces {
      all.push((pick, f))
    }
    all.push((pick, pick.outer))
  }
  let d = way_along(all)
  let toe_of = (pick : GroovePart) => {
    for f in pick.faces {
      for i, e in pick.part.edges() {
        if e.0.contains(f) && e.0.contains(pick.outer) {
          return i
        }
      }
    }
    refuse(
      "the \{pick.called} part's outer face \{pick.outer} does not meet its groove faces at a toe",
    )
  }
  let toe = toe_of(left)
  let edge = left.part.edges()[toe].1
  let outer = left.part.normal(left.outer, edge[0])
  guard across(outer, d) is Some(y) else {
    refuse("the faces give no direction for the joint")
  }
  let x = cross(y, d)
  let (x, d) = if dot(x, left.part.into_face(toe, left.outer)) > 0.0 {
    (-x, -d)
  } else {
    (x, d)
  }
  let frame : Plane = {
    origin: between(edge[0], edge[edge.length() - 1], 0.5),
    x,
    y,
  }
  // the other part's outer face lies on the same side
  let right_toe = toe_of(right)
  let away = right.part.into_face(right_toe, right.outer)
  let n = right.part.normal(right.outer, right.part.edges()[right_toe].1[0])
  let (out, up) = (dot(n, x), dot(n, y))
  let margin = 1.0e-9
  let ok = if up >= out && (out >= 0.0 || up > -out + margin) {
    dot(away, x) > 0.0
  } else if out > up && (up >= 0.0 || out > -up + margin) {
    dot(away, y) < 0.0
  } else {
    false
  }
  if !ok {
    refuse(
      "the \{right.called} part's outer face \{right.outer} is not on the arrow side of the joint: turned back over the groove or into it, or too near 45° to tell",
    )
  }
  let read = (pick : GroovePart) => {
    let out = []
    for f in pick.faces {
      match pick.read(f, frame, d) {
        Some(r) if r.span.1 - r.span.0 > zone => out.push(r)
        Some(_) =>
          refuse(
            "face \{f} of the \{pick.called} part has its whole section nowhere along the joint: its ends lean past each other",
          )
        None =>
          refuse(
            "face \{f} of the \{pick.called} part is not straight along the joint",
          )
      }
    }
    out
  }
  let reads = (read(left), read(right))
  let cuts = []
  for r in [..reads.0, ..reads.1] {
    cuts.push(r.span.0)
    cuts.push(r.span.1)
  }
  cuts.sort()
  let places : Array[Double] = []
  for c in cuts {
    if !(places is [.., last] && c - last <= zone) {
      places.push(c)
    }
  }
  let tol = zone * ALLOWANCE
  let stretches : Array[((Double, Double), (Array[Seg2], Array[Seg2]))] = []
  let why : Ref[String?] = { val: None, }
  let mut joined = false
  for i in 0..<(places.length() - 1) {
    let piece = (places[i], places[i + 1])
    guard left.wall(reads.0, frame, piece, why) is Some((a, fa)) &&
      right.wall(reads.1, frame, piece, why) is Some((b, fb)) else {
      joined = false
      continue
    }
    let root = (w : Array[Seg2]) => seg_ends(w[w.length() - 1]).1
    let (ra, rb) = (root(a), root(b))
    let middle = (piece.0 + piece.1) / 2.0
    let mut walls = (a, b)
    if !near2(ra, rb, tol) {
      if right.ended_at(fb, b, ra, in_space(frame, d, ra, middle))
        is Some(ended) {
        walls = (a, ended)
      } else if left.ended_at(fa, a, rb, in_space(frame, d, rb, middle))
        is Some(ended) {
        walls = (ended, b)
      }
    }
    let same = (a : Array[Seg2], b : Array[Seg2]) => {
      a.length() == b.length() &&
      a.iter().zip(b.iter()).all(p => same_seg(p.0, p.1, tol))
    }
    if joined &&
      stretches is [.., last] &&
      same(last.1.0, walls.0) &&
      same(last.1.1, walls.1) {
      stretches[stretches.length() - 1] = ((last.0.0, piece.1), last.1)
    } else {
      stretches.push((piece, walls))
    }
    joined = true
  }
  if stretches.is_empty() && why.val is Some(text) {
    refuse(text)
  }
  {
    frame,
    along: d,
    start: places[0],
    end: places[places.length() - 1],
    stretches,
    reads,
  }
}

///|
/// Why a joint of several sections has no one bead.
fn GrooveJoint::refusal(self : GrooveJoint) -> Refusal {
  if self.stretches.is_empty() {
    return Refused("the groove keeps one section over no stretch of the joint")
  }
  let list = self.stretches.map(s => {
    "\{fixed(s.0.0 - self.start, 2)} to \{fixed(s.0.1 - self.start, 2)} mm"
  })
  Refused(
    "the groove does not keep one section all along the joint: weld \{list.join(", ")} along it on their own",
  )
}

///|
/// The bead over the whole joint, or up to where one of the parts ends.
fn fill_groove(
  left : GroovePart,
  right : GroovePart,
  options : @channel.FillOptions,
  gap : Double?,
) -> Grooved raise Refusal {
  let zone = @channel.ZONE
  let joint = groove_joint(left, right)
  guard joint.stretches is [(over, walls)] else { raise joint.refusal() }
  let whole = over.0 <= joint.start + zone && over.1 >= joint.end - zone
  if whole {
    return joint.build(left, right, over, walls, options, gap)
  }
  // where both run alongside, and what ends there is a part
  let span = (reads : Array[FaceRead]) => {
    reads.fold(init=(@double.infinity, @double.neg_infinity), (a, r) => {
      (a.0.min(r.span.0), a.1.max(r.span.1))
    })
  }
  let (a, b) = (span(joint.reads.0), span(joint.reads.1))
  let shared = (over.0 - a.0.max(b.0)).abs() <= zone &&
    (over.1 - a.1.min(b.1)).abs() <= zone
  let reach = [left, right].map(pick => {
    let mut lo = @double.infinity
    let mut hi = @double.neg_infinity
    for e in pick.part.edges() {
      if e.1 is [first, .., last] {
        for p in [first, last] {
          let t = dot(p - joint.frame.origin, joint.along)
          lo = lo.min(t)
          hi = hi.max(t)
        }
      }
    }
    (lo, hi)
  })
  let from_end = over.0 <= joint.start + zone ||
    reach.any(r => (r.0 - over.0).abs() <= zone)
  let to_end = over.1 >= joint.end - zone ||
    reach.any(r => (r.1 - over.1).abs() <= zone)
  if !(shared && from_end && to_end) {
    raise joint.refusal()
  }
  let built = joint.build(left, right, over, walls, options, gap)
  if built is Filled(_, notes, _) {
    notes.push(
      Groove(
        "a part ends before the other along the joint: the weld stops there, \{fixed(over.1 - over.0, 2)} mm of the joint's \{fixed(joint.end - joint.start, 2)} mm",
        warning=false,
      ),
    )
  }
  built
}

///|
fn moved_along(wall : Array[Seg2], by : Double) -> Array[Seg2] {
  let to = (p : Vec2) => ({ x: p.x + by, y: p.y, } : Vec2)
  wall.map(seg => {
    match seg {
      Line(a~, b~) => line(to(a), to(b))
      Arc(center~, radius~, start~, sweep~) =>
        Arc(center=to(center), radius~, start~, sweep~)
      other => other
    }
  })
}

///|
/// A wall with its lines in line made one.
fn merged_lines(wall : Array[Seg2], tol : Double) -> Array[Seg2] {
  let out : Array[Seg2] = []
  for seg in wall {
    if out is [.., Line(a~, b~)] && seg is Line(b=q, ..) {
      let chord = q - a
      let l = dot2(chord, chord)
      let t = if l > 0.0 {
        (dot2(b - a, chord) / l).clamp(min=0.0, max=1.0)
      } else {
        0.0
      }
      if len2(b - (a + chord.scale(t))) <= tol {
        out[out.length() - 1] = line(a, q)
        continue
      }
    }
    out.push(seg)
  }
  out
}

///|
/// The most two walls of the same shape stand apart. `None` for walls of two shapes.
fn walls_apart(
  left : Array[Seg2],
  right : Array[Seg2],
  tol : Double,
) -> Double? {
  let (left, right) = (merged_lines(left, tol), merged_lines(right, tol))
  if left.length() != right.length() {
    return None
  }
  let mut gap = 0.0
  for i, a in left {
    let b = right[i]
    let ((a0, a1), (b0, b1)) = (seg_ends(a), seg_ends(b))
    gap = gap.max(len2(a0 - b0)).max(len2(a1 - b1))
    match (a, b) {
      (Line(..), Line(..)) => ()
      (
        Arc(center=c, radius=r, sweep=s, ..),
        Arc(center=k, radius=q, sweep=t, ..),
      ) => {
        if (s > 0.0) != (t > 0.0) {
          return None
        }
        gap = gap.max(len2(c - k)).max((r - q).abs())
      }
      _ => return None
    }
  }
  Some(gap)
}

///|
/// How much higher the right plate's square end stands than the left one's it touches.
fn wall_step(left : Array[Seg2], right : Array[Seg2], tol : Double) -> Double? {
  guard merged_lines(left, tol) is [Line(a~, b~)] &&
    merged_lines(right, tol) is [Line(a=p, b=q)] else {
    return None
  }
  let touch = a.y.min(b.y).max(p.y.min(q.y)) <=
    a.y.max(b.y).min(p.y.max(q.y)) + tol
  if touch && [b, p, q].iter().all(v => (v.x - a.x).abs() <= tol) {
    Some(p.y - a.y)
  } else {
    None
  }
}

///|
/// What stands out of line, where that is more than plates of one thickness may.
fn misaligned(
  offset : Double,
  thickness : (Double, Double),
  tol : Double,
) -> Array[Notice] {
  let (l, r) = thickness
  if (l - r).abs() > tol {
    return []
  }
  let t = l.min(r)
  let limit = if t <= 3.0 { 0.1 * t + 0.2 } else { (0.1 * t).min(3.0) }
  if offset > limit + tol {
    [
      Groove(
        "the plates are offset by \{fixed(offset, 2)} mm on the arrow side: linear misalignment (ISO 6520-1 no. 507) past ISO 5817 level B, \{fixed(limit, 2)} mm for plates \{fixed(t, 2)} mm thick",
        warning=false,
      ),
    ]
  } else {
    []
  }
}

///|
fn SeamLine::width(self : SeamLine) -> Double {
  if self.thickness > 10.0 {
    5.0
  } else {
    self.thickness
  }
}

///|
/// How thick a part is under a point of its outer face.
fn GroovePart::thickness_below(
  self : GroovePart,
  frame : Plane,
  p : Vec3,
) -> Double? raise Refusal {
  match self.part.hits(p + frame.y, -frame.y) {
    [top, under, ..] if top.face == self.outer =>
      Some(under.distance - top.distance)
    _ => None
  }
}

///|
/// Whether a part has a flat face level with a root's end beside it, seen from below.
fn GroovePart::flat_under(
  self : GroovePart,
  frame : Plane,
  p : Vec3,
) -> Bool raise Refusal {
  let tol = @channel.ZONE * ALLOWANCE
  match self.part.hits(p - frame.y.scale(MARK_HEIGHT), frame.y) {
    [hit, ..] =>
      (hit.distance - MARK_HEIGHT).abs() <= tol &&
      self.part.flat(hit.face) &&
      dot(self.part.normal(hit.face, hit.point), frame.y) < -1.0 + 1.0e-9
    [] => false
  }
}

///|
fn polygon(corners : Array[Vec2]) -> Region2 {
  let n = corners.length()
  let segs = Array::makei(n, i => line(corners[i], corners[(i + 1) % n]))
  { outer: { segs, }, holes: [], }
}

///|
/// Whether the mark of `seam` would lie clear of a part.
fn GroovePart::clear_under(
  self : GroovePart,
  frame : Plane,
  along : (Double, Double),
  seam : SeamLine,
) -> Bool raise Refusal {
  let half = seam.width() / 2.0
  let gap = @channel.ZONE * ALLOWANCE
  let (x, y) = (seam.at.x, seam.at.y)
  let probe = extruded(
    frame,
    rectangle(x - half, y - MARK_HEIGHT, x + half, y - gap),
    along.0 + gap,
    along.1 - gap,
  )
  combined(probe, self.part, Intersection) is None
}

///|
/// The flat mark along a seam: over a step between the plates it slopes down.
fn seam_mark(
  frame : Plane,
  along : (Double, Double),
  seam : SeamLine,
) -> Part raise Refusal {
  let up = if seam.up { 1.0 } else { -1.0 }
  let (width, height) = (seam.width(), MARK_HEIGHT)
  let (x, y, s) = (seam.at.x, seam.at.y * up, seam.step)
  let at = (x : Double, y : Double) => ({ x, y, } : Vec2)
  let corners = if s.abs() > 0.0 {
    let half = width / 2.0
    let low = half.max(s.abs() + height)
    let (left, right) = if s < 0.0 { (half, low) } else { (low, half) }
    let r = y + s
    let (first, second) = if s < 0.0 {
      (at(x - s, r + height), at(x, y + height))
    } else {
      (at(x, r + height), at(x - s, y + height))
    }
    [
      at(x - left, y),
      at(x, y),
      at(x, r),
      at(x + right, r),
      at(x + right, r + height),
      first,
      second,
      at(x - left, y + height),
    ]
  } else {
    [
      at(x - width / 2.0, y),
      at(x + width / 2.0, y),
      at(x + width / 2.0, y + height),
      at(x - width / 2.0, y + height),
    ]
  }
  if up < 0.0 {
    corners.rev_in_place()
    for i, p in corners {
      corners[i] = at(p.x, -p.y)
    }
  }
  extruded(frame, polygon(corners), along.0, along.1)
}

///|
/// The bead of one stretch.
fn GrooveJoint::build(
  self : GrooveJoint,
  left : GroovePart,
  right : GroovePart,
  along : (Double, Double),
  walls : (Array[Seg2], Array[Seg2]),
  options : @channel.FillOptions,
  gap_asked : Double?,
) -> Grooved raise Refusal {
  let zone = @channel.ZONE
  let tol = zone * ALLOWANCE
  let frame = self.frame
  let toe_of = (w : Array[Seg2]) => seg_ends(w[0]).0
  let root_of = (w : Array[Seg2]) => seg_ends(w[w.length() - 1]).1
  let n = match right.part.points_of(right.outer) {
    [p, ..] => right.part.normal(right.outer, p)
    [] => frame.y
  }
  let butt = length(cross(n, frame.y)) <= 1.0e-9 && dot(n, frame.y) > 0.0
  let (l, r) = match gap_asked {
    None => walls
    Some(g) => {
      if !butt {
        refuse(
          "a root gap asked on a T or corner joint is not built yet: it is built between butt plates",
        )
      }
      let half = (g - (root_of(walls.1).x - root_of(walls.0).x)) / 2.0
      (moved_along(walls.0, -half), moved_along(walls.1, half))
    }
  }
  let gap = walls_apart(l, r, tol)
  let stepped = match wall_step(l, r, tol) {
    Some(s) if butt && s.abs() > zone => Some(s)
    _ => None
  }
  let middle = (along.0 + along.1) / 2.0
  let point = (p : Vec2) => in_space(frame, self.along, p, middle)
  if butt && ((gap is Some(g) && g <= zone) || stepped is Some(_)) {
    let (toe, root) = (toe_of(l), root_of(l))
    let at = (x : Double, y : Double) => ({ x, y, } : Vec2)
    let own = toe.y - root.y
    let (thickness, right_thickness) = match stepped {
      Some(s) =>
        (
          left
          .thickness_below(frame, point(at(toe.x - 1.0, toe.y)))
          .unwrap_or(own),
          right.thickness_below(frame, point(at(toe.x + 1.0, toe.y + s))),
        )
      None => (own, None)
    }
    let arrow = { at: toe, up: true, thickness, step: stepped.unwrap_or(0.0), }
    let (left_root, right_root) = match (stepped, right_thickness) {
      (Some(s), Some(t)) if (t - thickness).abs() <= tol =>
        (at(root.x, toe.y - thickness), at(root.x, toe.y + s - t))
      _ => (root, root)
    }
    let under = {
      at: left_root,
      up: false,
      thickness,
      step: left_root.y - right_root.y,
    }
    let half = under.width() / 2.0
    let clear = left.flat_under(
        frame,
        point(at(left_root.x - half, left_root.y)),
      ) &&
      right.flat_under(frame, point(at(right_root.x + half, right_root.y))) &&
      left.clear_under(frame, along, under) &&
      right.clear_under(frame, along, { ..under, at: right_root, })
    let notes = match (stepped, right_thickness) {
      (Some(s), Some(t)) => misaligned(s.abs(), (thickness, t), tol)
      _ => []
    }
    return Closed(
      frame~,
      along~,
      arrow~,
      other=if clear { Some(under) } else { None },
      notes~,
    )
  }
  let channel : @channel.Channel = {
    left: l,
    right: r,
    depth_normal: if butt {
      Some({ x: 0.0, y: 1.0, })
    } else {
      None
    },
  }
  if gap is Some(g) && g > zone && g <= zone + channel.margin() {
    refuse("the groove is a sliver \{fixed(g, 6)} mm wide: too thin to fill")
  }
  if butt {
    let opening = len2(root_of(walls.0) - root_of(walls.1))
    let deep = (w : Array[Seg2]) => (toe_of(w).y - root_of(w).y).abs()
    let limit = (2.0 * deep(walls.0).min(deep(walls.1))).min(20.0)
    if opening > limit + tol {
      refuse(
        "the plates stand \{fixed(opening, 2)} mm apart at the root, past the \{fixed(limit, 2)} mm a groove weld can bridge (AWS D1.1:2025 7.21.4.2: twice the thinner plate, at most 20 mm): move them \{fixed(opening - limit, 2)} mm closer",
      )
    }
  }
  let filled = channel.fill(options) catch {
    Invalid(why) => refuse("invalid input: channel fill: prism::fill: \{why}")
    @channel.FillError::Refused(why, fit) => refuse(fill_text(why, fit))
  }
  let notes = filled.notes.map(fill_note)
  if butt {
    notes.append(
      misaligned(
        (toe_of(r).y - toe_of(l).y).abs(),
        (toe_of(l).y - root_of(l).y, toe_of(r).y - root_of(r).y),
        tol,
      ),
    )
  }
  Filled(extruded(frame, filled.region, along.0, along.1), notes, frame)
}

///|
fn face_called(side : @channel.Side) -> String {
  match side {
    Face => "weld face"
    Second => "root-side weld face"
  }
}

///|
/// What the fill of a groove has to tell.
fn fill_note(note : @channel.FillNote) -> Notice {
  let zone = @channel.ZONE
  match note {
    DeeperThanChannel(asked~, channel~) =>
      Groove(
        "a depth of \{fixed(asked, 2)} mm is deeper than the groove (\{fixed(channel, 2)} mm): the whole groove is filled",
        warning=false,
      )
    DeeperThanOpening(asked~, opening~) =>
      Groove(
        "a depth of \{fixed(asked, 2)} mm is past the root (\{fixed(opening, 2)} mm): full penetration, the groove is filled through",
        warning=false,
      )
    BuiltFlat(side~, asked~) =>
      Groove(
        "the \{face_called(side)} asked \{fixed(asked, 2)} mm high or deep is within the model tolerance: built flat",
        warning=false,
      )
    BelowToes(side~, depth~, below=(left, right), ..) => {
      let start = "the concave \{face_called(side)} dips \{fixed(depth, 2)} mm below the chord, "
      if left <= zone && right <= zone {
        Groove("\{start}not below either plate's surface", warning=false)
      } else if side is Second {
        Groove(
          "\{start}\{fixed(left, 2)} mm below the left plate's root-side surface and \{fixed(right, 2)} mm below the right one's, all along the weld: root concavity (ISO 6520-1 no. 515); check its depth against ISO 5817's limit for the plate thickness and quality level",
          warning=true,
        )
      } else {
        Groove(
          "\{start}\{fixed(left, 2)} mm below the left plate's surface and \{fixed(right, 2)} mm below the right one's, all along the weld: an incompletely filled groove (ISO 6520-1 no. 511) that ISO 5817 permits at no quality level (Table 1, no. 1.14 allows it only as short imperfections)",
          warning=true,
        )
      }
    }
    SharpToes(side~, overlap~, asked~, height~) =>
      Groove(
        "SharpToes { side: \{if side is Face { "Face" } else { "Second" }}, overlap: \{debugged(overlap)}, asked: \{debugged(asked)}, height: \{debugged(height)} }",
        warning=false,
      )
  }
}

///|
fn fill_text(why : @channel.FillFailure, fit : @channel.Fit?) -> String {
  let text = match why {
    ConcaveFaceCrossesWall(side, depth) =>
      "a concave \{face_called(side)} \{fixed(depth, 2)} mm deep reaches the groove's sides"
    ConcaveFaceTooDeep(side, depth) =>
      "a concave \{face_called(side)} \{fixed(depth, 2)} mm deep dips past half a circle across the groove"
    FaceTooShallow(side, size) =>
      "a \{face_called(side)} \{fixed(size, 2)} mm high or deep is too small to model as an arc and too large to build flat"
    ConvexFaceTooHigh(side, height) =>
      "a convex \{face_called(side)} \{fixed(height, 2)} mm high rises past half a circle across the groove"
    BlendedToesOffChord(side) =>
      "blended toes on the \{face_called(side)} need the plates beside the toes to lie square to the joint's depth (a butt joint), at levels close enough for this overlap and height"
  }
  match fit {
    Some(f) =>
      "the groove cannot be filled as asked: \{text}; \{fixed(f.size(), 2)} mm builds"
    None => "the groove cannot be filled as asked: \{text}"
  }
}
