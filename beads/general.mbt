// A fillet along several joints as one bead: every joint read over the stretches where both of
// its faces lie, the ones it can't take left out and told.

///|
/// Why joints make no bead together.
priv enum Failed {
  /// This one of the joints is no corner of two faces.
  NoJoint(Int32, Lack)
  /// One of them is an outside edge of one part.
  Outside
  /// A leg runs off its face: the longest that doesn't.
  LegPast(Double)
  /// The face's height is past what its chord takes: the most it does.
  TooHigh(Double)
  /// A leg has no face to lie on, or can't be shown to lie on it.
  NotProved
}

///|
/// What a joint that is none lacks.
priv enum Lack {
  Corner
  Face
  Touch
}

///|
fn Lack::refusal(self : Lack, joint : Int32) -> Refusal {
  Refused(
    match self {
      Corner =>
        "joint \{joint} has no inside corner: a fillet weld lies in the corner between two faces"
      Face => "a point of joint \{joint} lies on no face of the part"
      Touch =>
        "the two faces of joint \{joint} meet at no edge: pick two faces that touch"
    },
  )
}

///|
/// A joint as the bead lies in it.
priv struct Placed {
  a : On
  b : On
  root : Vec3
  along : Vec3
  /// Away from the corner on each face.
  ta : Vec3
  tb : Vec3
  /// Where both faces lie, along the corner from the root.
  stretches : Array[(Double, Double)]
  /// The same up to the very ends of the parts.
  full : Array[(Double, Double)]
  /// Stretches a part's end cuts short: how long, of how much.
  cut : Array[(Double, Double)]
  /// Whether it is the corner of two parts.
  between : Bool
}

///|
/// How a line is read for where it lies on a face.
const STATIONS = 64

///|
const HALVINGS = 48

///|
/// How far past a face still counts as on it.
const ON_FACE = 1.0e-6

///|
/// How far a cut stretch's bead stays inside the end that cuts it.
const MARGIN = 1.0e-5

///|
/// How far off a thing may be to count as there.
const NEAR = 5.0e-6

///|
/// The parts a weld's picks name, then those that touch them.
fn parts_named(
  line : Array[Picked],
  parts : Array[Part],
) -> Array[Int32] raise Refusal {
  let order = []
  for p in line {
    if !order.contains(p.part) {
      order.push(p.part)
    }
  }
  if line.all(p => p.edge) {
    let touches = (i : Int32, q : Vec3) => {
      parts[i].distance(q, NAMED_REACH) <= NAMED_REACH || parts[i].inside(q)
    }
    let alone = []
    for p in line {
      guard p.at is Some(q) else { continue }
      let mut near = false
      for i in order {
        if i != p.part && touches(i, q) {
          near = true
          break
        }
      }
      if !near {
        alone.push(q)
      }
    }
    let under = []
    for i in 0..<parts.length() {
      if order.contains(i) {
        continue
      }
      for q in alone {
        if touches(i, q) {
          under.push(i)
          break
        }
      }
    }
    order.append(under)
  } else if order is [first] {
    let mut best : (Double, Int32)? = None
    for i in 0..<parts.length() {
      if i == first {
        continue
      }
      for p in line {
        if p.at is Some(q) {
          let d = parts[i].distance(q, NEIGHBOUR_REACH)
          if d <= NEIGHBOUR_REACH &&
            (best is None || (best is Some(b) && d < b.0)) {
            best = Some((d, i))
          }
        }
      }
    }
    if best is Some((_, i)) {
      order.push(i)
    }
  }
  order
}

///|
/// How near a part lies to an edge picked for the weld to be on it, too.
const NAMED_REACH = 2.0

///|
/// The face of the first of the parts named that has one at `p`.
fn first_face(
  p : Vec3,
  order : Array[Int32],
  parts : Array[Part],
) -> On? raise Refusal {
  for i in order {
    if parts[i].face_within(p, NEAR) is Some(face) {
      return Some({ part: i, face, normal: parts[i].normal(face, p), })
    }
  }
  None
}

///|
/// A joint where its faces lie, or why there is none. `used`: the edges of single parts
/// that have their bead already.
fn placed(
  joint : Joint,
  order : Array[Int32],
  parts : Array[Part],
  used : Array[(Int32, Int32)],
  index : Int32,
) -> Result[Placed, Failed] raise Refusal {
  if joint.named == Lone {
    return Err(NoJoint(index, Corner))
  }
  guard first_face(joint.pair.0, order, parts) is Some(a) &&
    first_face(joint.pair.1, order, parts) is Some(b) else {
    return Err(NoJoint(index, Face))
  }
  let (pa, pb) = (parts[a.part], parts[b.part])
  if a.part == b.part && a.face == b.face {
    return Err(NoJoint(index, Touch))
  }
  if !pa.flat(a.face) || !pb.flat(b.face) {
    uncovered("a weld on a curved face")
  }
  let (na, nb) = (a.normal, b.normal)
  guard unit(cross(na, nb)) is Some(along) &&
    across(nb, na) is Some(ta) &&
    across(na, nb) is Some(tb) else {
    return Err(NoJoint(index, Touch))
  }
  let slope = dot(ta, nb)
  if slope < 1.0e-6 {
    let edge = a.part == b.part &&
      pa.edges().iter().any(e => e.0.contains(a.face) && e.0.contains(b.face))
    return Err(if edge { Outside } else { NoJoint(index, Touch) })
  }
  let root = joint.pair.0 +
    ta.scale(dot(joint.pair.1 - joint.pair.0, nb) / slope)
  let stretches = []
  let full = []
  let cut = []
  let between = a.part != b.part
  if between {
    between_parts((pa, a.face), (pb, b.face), root, along, stretches, full, cut)
  } else {
    for e in edges_in_corner(pa, a.face, b.face, root, along, joint.named) {
      if !used.contains((a.part, e.0)) {
        used.push((a.part, e.0))
        stretches.push(e.1)
        full.push(e.1)
      }
    }
  }
  if stretches.is_empty() {
    return Err(NoJoint(index, Touch))
  }
  Ok({ a, b, root, along, ta, tb, stretches, full, cut, between, })
}

///|
/// Where an edge lies along a line, if it lies in it.
fn on_line(
  points : Array[Vec3],
  root : Vec3,
  along : Vec3,
) -> (Double, Double)? {
  if points.length() < 2 {
    return None
  }
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for p in points {
    let t = dot(p - root, along)
    if length(p - root - along.scale(t)) > ON_FACE {
      return None
    }
    lo = lo.min(t)
    hi = hi.max(t)
  }
  Some((lo, hi))
}

///|
/// Where faces of two parts meet along a line: whole edges of either first, then the stretches of
/// those the other part ends before.
fn between_parts(
  a : (Part, Int32),
  b : (Part, Int32),
  root : Vec3,
  along : Vec3,
  stretches : Array[(Double, Double)],
  full : Array[(Double, Double)],
  cut : Array[(Double, Double)],
) -> Unit raise Refusal {
  let pieces = []
  for turn in [(a, b), (b, a)] {
    let ((part, face), (other, on)) = turn
    let crossed = other.crossings(on, root, along)
    let ends = crossed.map(c => c.0)
    let on_at = (t : Double) => {
      other.distances(root + along.scale(t))[on] <= ON_FACE
    }
    // between two places where the line crosses the face's rim it is all on the face or all off
    let between = []
    for i in 0..<=ends.length() {
      between.push(
        if ends.is_empty() || i == 0 || i == ends.length() {
          false
        } else {
          on_at(0.5 * (ends[i - 1] + ends[i]))
        },
      )
    }
    let lies = (t : Double) => {
      if ends.is_empty() {
        return on_at(t)
      }
      let mut i = 0
      while i < ends.length() && ends[i] < t {
        i += 1
      }
      if between[i] {
        return true
      }
      for k, c in crossed {
        if (between[k] || between[k + 1]) && (t - c.0).abs() * c.1 <= ON_FACE {
          return true
        }
      }
      false
    }
    for e in part.edges() {
      guard e.0.contains(face) && on_line(e.1, root, along) is Some((lo, hi)) else {
        continue
      }
      let at = (i : Int32) => {
        lo + (hi - lo) * i.to_double() / STATIONS.to_double()
      }
      let on = []
      for i in 0..<=STATIONS {
        on.push(lies(at(i)))
      }
      if on.all(x => x) {
        if !stretches.any(s => {
            (s.0 - lo).abs() <= ON_FACE && (s.1 - hi).abs() <= ON_FACE
          }) {
          stretches.push((lo, hi))
          full.push((lo, hi))
        }
        continue
      }
      // where between a station off the face and one on it the face ends
      let end = (off : Double, inside : Double) => {
        let mut off = off
        let mut inside = inside
        for _ in 0..<HALVINGS {
          let mid = 0.5 * (off + inside)
          if lies(mid) {
            inside = mid
          } else {
            off = mid
          }
        }
        // the very end, where the line crosses a side of the face
        ends
        .iter()
        .find_first(t => (t - inside).abs() <= NEAR)
        .unwrap_or(inside)
      }
      let runs = []
      let mut i = 0
      while i <= STATIONS {
        if !on[i] {
          i += 1
          continue
        }
        let mut j = i
        while j < STATIONS && on[j + 1] {
          j += 1
        }
        let start = if i == 0 { lo } else { end(at(i - 1), at(i)) }
        let stop = if j == STATIONS { hi } else { end(at(j + 1), at(j)) }
        let from = if i > 0 && at(j) - start > 2.0 * MARGIN {
          start + MARGIN
        } else {
          start
        }
        let to = if j < STATIONS && stop - at(i) > 2.0 * MARGIN {
          stop - MARGIN
        } else {
          stop
        }
        if to - from > 4.0 * MARGIN {
          runs.push(((from, to), (start, stop), i > 0, j < STATIONS))
        }
        i = j + 1
      }
      for k, run in runs {
        // an end facing the next stretch of the same edge is a gap's, not the part's
        let short = (run.2 && k == 0) || (run.3 && k + 1 == runs.length())
        pieces.push((run.0, run.1, short, hi - lo))
      }
    }
  }
  let slack = ON_FACE + 2.0 * MARGIN
  let same = (x : Double, y : Double) => (x - y).abs() <= ON_FACE
  for piece in pieces {
    let (run, all, short, whole) = piece
    if stretches.any(s => {
        (run.0 >= s.0 - slack && run.1 <= s.1 + slack) ||
        (same(run.0, s.0) && same(run.1, s.1))
      }) {
      continue
    }
    if stretches.any(s => run.0 < s.1 - ON_FACE && s.0 < run.1 - ON_FACE) {
      uncovered("a joint whose edges overlap only in part")
    }
    stretches.push(run)
    full.push(all)
    if short {
      cut.push((run.1 - run.0, whole))
    }
  }
}

///|
/// The edges two faces of one part share in the line where they meet, and those past a notch.
fn edges_in_corner(
  part : Part,
  f : Int32,
  g : Int32,
  root : Vec3,
  along : Vec3,
  named : Named,
) -> Array[(Int32, (Double, Double))] raise Refusal {
  let edges = part.edges()
  let shared = (f : Int32, g : Int32) => {
    let out = []
    for i, e in edges {
      if e.0.contains(f) && e.0.contains(g) {
        guard on_line(e.1, root, along) is Some(run) else {
          uncovered("a weld along edges that are not one line")
        }
        out.push((i, run))
      }
    }
    out
  }
  let found = shared(f, g)
  if named is Corner {
    // the edge picked alone
    if found.length() > 1 {
      uncovered("a weld at one of several edges of the same corner")
    }
    return found
  }
  let own = found.copy()
  for turn in [(f, g), (g, f)] {
    let (c, o) = turn
    let n = part.normal(o, root)
    let beside = []
    for e in edges {
      if e.0.contains(c) {
        for h in e.0 {
          if h != f && h != g && !beside.contains(h) {
            beside.push(h)
          }
        }
      }
    }
    for h in beside {
      if !part.flat(h) ||
        dot(part.normal(h, root), n) < 1.0 - 1.0e-9 ||
        !edges
        .iter()
        .any(e => {
          e.0.contains(h) &&
          !e.1.is_empty() &&
          dot(e.1[0] - root, n).abs() <= ON_FACE
        }) {
        continue
      }
      let past = shared(c, h)
      // the gap between them: where the other face runs on across it, that is another wall's
      let mut gap : (Double, Double)? = None
      for x in own {
        for y in past {
          let (lo, hi) = if x.1.1 <= y.1.0 {
            (x.1.1, y.1.0)
          } else {
            (y.1.1, x.1.0)
          }
          if gap is None || (gap is Some(g) && hi - lo < g.1 - g.0) {
            gap = Some((lo, hi))
          }
        }
      }
      guard gap is Some((lo, hi)) else { continue }
      let off = ((hi - lo) / 4.0).min(100.0 * NEAR)
      let probe = root + along.scale((lo + hi) / 2.0) - n.scale(off)
      if part.distances(probe)[c] <= NEAR {
        continue
      }
      found.append(past)
    }
  }
  found
}

///|
/// The angle between a joint's faces.
fn Placed::angle(self : Placed) -> Double {
  PI - @det.acos(dot(self.a.normal, self.b.normal).clamp(min=-1.0, max=1.0))
}

///|
/// The bead's section with these legs, and the plane it lies in.
fn Placed::section(
  self : Placed,
  z1 : Double,
  z2 : Double,
  face : Face,
) -> (Plane, Region2)? {
  let y = cross(self.along, self.ta)
  let toes : (Vec2, Vec2) = (
    { x: z1, y: 0.0, },
    { x: z2 * dot(self.tb, self.ta), y: z2 * dot(self.tb, y), },
  )
  straight_section(toes, face, None).map(region => {
    ({ origin: self.root, x: self.ta, y, }, region)
  })
}

///|
/// The middle of its first stretch.
fn Placed::middle(self : Placed) -> Vec3 {
  let (from, to) = self.stretches[0]
  self.root + self.along.scale((from + to) / 2.0)
}

///|
/// Its legs, which a concave face's depth lengthens where the throat is given.
fn legs_at(size : Size, face : Face, angle : Double) -> (Double, Double) {
  match size {
    Legs(z1, z2) => (z1, z2)
    Throat(t) => {
      let z = (t + face.dip()) / @det.cos(angle / 2.0)
      (z, z)
    }
  }
}

///|
/// The most a face with toes `d1` and `d2` from the corner can stand out or dip.
fn highest(d1 : Double, d2 : Double, angle : Double, face : Face) -> Double {
  let (s, c) = @det.sin_cos(angle)
  let half = 0.5 * (d1 * d1 + d2 * d2 - 2.0 * d1 * d2 * c).max(0.0).sqrt()
  let first = @det.atan2(d2 * s, d1 - d2 * c)
  let second = @det.atan2(d1 * s, d2 - d1 * c)
  match face {
    Concave(_) => half * @det.tan(first.min(second) / 2.0)
    _ => half * @det.tan((PI / 2.0 - first.max(second)) / 2.0).max(0.0)
  }
}

///|
/// One bead along all of the joints, and what there is to tell of it.
fn together(
  joints : Array[Joint],
  order : Array[Int32],
  parts : Array[Part],
  size : Size,
  face : Face,
  told : (Array[Placed]) -> Array[Notice] raise Refusal,
) -> Result[Making, Failed] raise Refusal {
  let used = []
  let corners = []
  for i, joint in joints {
    match placed(joint, order, parts, used, i) {
      Ok(one) => corners.push(one)
      Err(why) => return Err(why)
    }
  }
  for i, one in corners {
    let (pa, pb) = (parts[one.a.part], parts[one.b.part])
    let (z1, z2) = legs_at(size, face, one.angle())
    let mut fits = @double.infinity
    let mut past = false
    for run in one.stretches {
      let (from, to) = run
      for side in [(pa, one.a.face, one.ta, z1), (pb, one.b.face, one.tb, z2)] {
        let (part, on, way, leg) = side
        guard width_beside(
            part,
            on,
            one.root,
            one.along,
            way,
            from,
            to,
            holes=false,
          )
          is Some(width) else {
          return Err(if one.between { NoJoint(i, Touch) } else { Outside })
        }
        if leg > width + ON_FACE {
          past = true
          if beside_round(part, on) {
            uncovered("a fillet whose toe reaches a round or a hole")
          }
        }
        if size is Legs(a, b) && (a - b).abs() >= 1.0e-9 {
          if leg > width + ON_FACE {
            fits = fits.min(width)
          }
        } else {
          fits = fits.min(width)
        }
      }
    }
    if past {
      return Err(LegPast(fits))
    }
    for run in one.full {
      let joint : Run = {
        start: one.root + one.along.scale(run.0),
        way: one.along,
        length: run.1 - run.0,
      }
      if !strip_held(pa, one.a.face, joint, one.ta, z1) ||
        !strip_held(pb, one.b.face, joint, one.tb, z2) {
        return Err(NotProved)
      }
    }
  }
  if face is (Convex(h) | Concave(h)) {
    let mut most = @double.infinity
    for one in corners {
      let angle = one.angle()
      let (z1, z2) = legs_at(size, face, angle)
      most = most.min(highest(z1, z2, angle, face))
    }
    if h >= most {
      return Err(TooHigh(most))
    }
  }
  let mut bead : Part? = None
  let beads : Array[(Part, Int32)] = []
  for i, one in corners {
    let (z1, z2) = legs_at(size, face, one.angle())
    guard one.section(z1, z2, face) is Some((frame, region)) else {
      uncovered("a fillet whose face takes all of its section")
    }
    for run in one.stretches {
      let made = extruded(frame, region, run.0, run.1)
      for before in beads {
        if before.1 != i &&
          corners_shared(corners[before.1], one) &&
          !share_volume(before.0, made) {
          uncovered("beads that meet at a corner")
        }
      }
      beads.push((made, i))
      bead = match bead {
        None => Some(made)
        Some(all) => combined(all, made, Union)
      }
    }
  }
  guard bead is Some(bead) else { return Err(NotProved) }
  if prisms_meet(beads.map(b => b.0)) {
    uncovered("beads that meet at a corner")
  }
  Ok({ beads: [bead], notices: told(corners), })
}

///|
/// Whether a stretch of one joint ends where one of the other does.
fn corners_shared(a : Placed, b : Placed) -> Bool {
  let ends = (one : Placed) => {
    let out = []
    for run in one.stretches {
      out.push(one.root + one.along.scale(run.0))
      out.push(one.root + one.along.scale(run.1))
    }
    out
  }
  let others = ends(b)
  ends(a).any(p => others.any(q => length(p - q) <= TOUCH))
}

///|
fn share_volume(a : Part, b : Part) -> Bool raise Refusal {
  boxes_cross(a, b) &&
  combined(a, b, Intersection) is Some(c) &&
  c.volume() > 1.0e-6
}

///|
/// Whether a face runs on into a round one, or has a round hole.
fn beside_round(part : Part, face : Int32) -> Bool raise Refusal {
  for e in part.edges() {
    if e.0.contains(face) &&
      e.0.any(g => {
        !(part.brep.faces[g].surface is (Plane(..) | PlaneThrough(..)))
      }) {
      return true
    }
  }
  false
}

///|
/// The joints as one bead, in the ways the original tries: without those that are no corners,
/// without those too narrow for the size, with a lower face, smaller. Where none
/// builds, the refusal there is for that, or the bead across a gap. `fallen`: there are beads to
/// fall back on.
fn general(
  s : @weld.Settings,
  joints : Array[Joint],
  line : Array[Picked],
  parts : Array[Part],
  size : Size,
  face : Face,
  skipped : Int32,
  fallen : Bool,
) -> Result[Making, Refusal?] raise Refusal {
  let order = parts_named(line, parts)
  let mut skipped = skipped
  let all = joints
  let mut joints = all.copy()
  let attempt = (joints : Array[Joint], size : Size, face : Face) => {
    together(joints, order, parts, size, face, corners => {
      told_of(s, corners, parts, size, face)
    })
  }
  let mut built = attempt(joints, size, face)
  while joints.length() > 1 && built is Err(NoJoint(i, _)) {
    joints.remove(i) |> ignore
    skipped += 1
    built = attempt(joints, size, face)
  }
  let mut narrow : Notice? = None
  if joints.length() > 1 &&
    joints.length() <= MOST_ALONE &&
    built is Err(LegPast(_)) {
    let fit = []
    let mut fits : Double? = None
    for joint in joints {
      match attempt([joint], size, face) {
        Ok(_) => fit.push(joint)
        Err(LegPast(leg)) => if fits is None { fits = Some(leg) }
        Err(_) => ()
      }
    }
    if !fit.is_empty() && fit.length() < joints.length() {
      narrow = Some(
        JointsTooNarrow(count=joints.length() - fit.length(), fits~),
      )
      joints = fit
      built = attempt(joints, size, face)
    }
  }
  let mut lowered : Notice? = None
  if built is Err(TooHigh(most)) &&
    face is Convex(asked) &&
    most > 0.0 &&
    most < asked {
    let height = 0.98 * most
    let lower = attempt(joints, size, Convex(height))
    if lower is Ok(_) {
      built = lower
      lowered = Some(FaceHeightReduced(asked~, height~))
    }
  }
  let mut shrunk : Double? = None
  let mut refused : Refusal? = None
  if built is Err(why) && !(why is NoJoint(_, _)) {
    let largest = size.largest()
    let mut sheet : Double? = None
    for joint in joints {
      if thinner_sheet(joint, parts) is Some(t) &&
        (sheet is None || (sheet is Some(least) && t < least)) {
        sheet = Some(t)
      }
    }
    let steps = match why {
      LegPast(leg) =>
        match sheet {
          Some(t) if t <= leg && t >= 0.9 * leg => {
            refused = too_long(size, leg)
            [t / largest, 0.98 * leg / largest]
          }
          _ => {
            if too_long(size, leg) is Some(refused) {
              raise refused
            }
            [0.98 * leg / largest]
          }
        }
      _ => {
        if sheet is Some(t) && t < largest {
          refused = too_long(size, t)
        }
        [0.75, 0.5]
      }
    }
    for k in steps {
      if k > 0.0 && k < 1.0 {
        let smaller = attempt(joints, size.scaled(k), face)
        if smaller is Ok(_) {
          built = smaller
          shrunk = Some(k)
          break
        }
      }
    }
  }
  match built {
    Ok(made) => {
      let notices = made.notices
      let length = notices.search_by(n => n is PathLength(_))
      if lowered is Some(n) {
        notices.insert(length.unwrap_or(notices.length()), n)
      }
      if shrunk is Some(k) {
        notices.push(SizeReduced(k))
      }
      if skipped > 0 {
        notices.push(PicksSkipped(skipped))
      }
      if narrow is Some(n) {
        notices.push(n)
      }
      Ok(made)
    }
    Err(why) =>
      Err(
        match refused {
          None if why is Outside =>
            Some(
              Refused(
                "invalid input: a weld bead: blend::weld_bead: a weld bead lies in an inside corner (a concave edge) only, not on an outside or a tangent edge",
              ),
            )
          None if why is NoJoint(i, lack) => {
            let words = lack.refusal(i + 1)
            if fallen {
              return Err(Some(words))
            }
            return Ok(
              over_gap(
                s,
                line,
                order,
                parts,
                size,
                face,
                all.length() == 1,
                words,
              ),
            )
          }
          _ => refused
        },
      )
  }
}

///|
/// The most joints tried one by one where a leg is too long for one of them.
const MOST_ALONE = 8

///|
/// The refusal of a size whose legs are longer than `leg`, the most that fits; `None` for a size
/// with two legs of its own.
fn too_long(size : Size, leg : Double) -> Refusal? {
  match size {
    Legs(z1, z2) if (z1 - z2).abs() < 1.0e-9 =>
      Some(TooLarge(key="z", asked=z1, fits=(9.8 * leg).floor() / 10.0))
    Throat(t) =>
      Some(TooLarge(key="a", asked=t, fits=(9.8 * leg / SQRT_2).floor() / 10.0))
    Legs(_, _) => None
  }
}

///|
/// Between which angles the faces of a fillet weld should meet, and of one on a T.
let corner_angles : (Double, Double) = (60.0, 120.0)

///|
let tee_angles : (Double, Double) = (70.0, 100.0)

///|
const FUSION_FACES = "EN 1993-1-8 4.3.2.1 and ISO 9692-1 Table 3 row 3.1.3: fusion faces at 60° to 120°"

///|
const TEE_PREPARATION = "ISO 9692-1 Table 3: recommended preparation angle of a T joint's fillet welded from one side, 70° to 100°"

///|
const LEAST_THROAT = "EN 1993-1-8:2005 4.5.2(2): a fillet weld's effective throat is at least 3 mm"

///|
const AWS_LEAST = "AWS D1.1:2025 7.13, Table 7.7: minimum fillet weld size by the thicker part"

///|
const AWS_EDGE = "AWS D1.1:2025 4.5.2.9, Figure 4.7: maximum fillet weld size along an edge"

///|
/// What there is to tell of a bead along these joints.
fn told_of(
  s : @weld.Settings,
  corners : Array[Placed],
  parts : Array[Part],
  size : Size,
  face : Face,
) -> Array[Notice] raise Refusal {
  let out = []
  let family = @weld.Family::of(s.symbol_standard, s.quality)
  for i, one in corners {
    for cut in one.cut {
      out.push(StopsAtPartEnd(joint=i + 1, length=cut.0, edge_length=cut.1))
    }
  }
  for i, one in corners {
    let degrees = one.angle() * 180.0 / PI
    let past = (band : (Double, Double)) => {
      degrees < band.0 - 1.0e-9 || degrees > band.1 + 1.0e-9
    }
    if past(corner_angles) {
      out.push(
        AngleOutside(
          joint=i + 1,
          degrees~,
          band=corner_angles,
          source=FUSION_FACES,
          tee=false,
        ),
      )
    }
    if past(tee_angles) && is_tee(one, parts) {
      out.push(
        AngleOutside(
          joint=i + 1,
          degrees~,
          band=tee_angles,
          source=TEE_PREPARATION,
          tee=true,
        ),
      )
    }
  }
  if face is Convex(height) {
    for i, one in corners {
      let width = match size {
        Throat(a) => 2.0 * a * @det.tan(one.angle() / 2.0)
        Legs(z1, z2) =>
          (z1 * z1 + z2 * z2 - 2.0 * z1 * z2 * @det.cos(one.angle()))
          .max(0.0)
          .sqrt()
      }
      let (limit, source) = most_convex(family, s.level(), width)
      if height > limit {
        out.push(ConvexityPastStandard(joint=i + 1, height~, limit~, source~))
      }
    }
  }
  for i, one in corners {
    if concavity_told(s, one.angle(), size, face, i + 1) is Some(n) {
      out.push(n)
    }
  }
  for i, one in corners {
    size_told(family, one, parts, size, face, i + 1, out)
  }
  let mut whole : Double? = Some(0.0)
  for i, one in corners {
    // stretches end to end are one
    let runs = one.stretches.copy()
    runs.sort_by((a, b) => a.0.compare(b.0))
    let mut count = 0
    let mut length = 0.0
    let mut end = @double.neg_infinity
    for run in runs {
      if run.0 - end > NEAR {
        count += 1
      }
      end = run.1
      length += run.1 - run.0
    }
    if count > 1 {
      out.push(StopsAtGap(joint=i + 1, stretches=count, length~))
    }
    whole = if one.between && runs.length() > 1 {
      None
    } else {
      whole.map(w => w + length)
    }
  }
  let laid = []
  for i, one in corners {
    let (z1, z2) = legs_at(size, face, one.angle())
    guard one.section(z1, z2, face) is Some((frame, region)) else { continue }
    for run in one.stretches {
      let c : Straight = {
        frame,
        region,
        along: one.along,
        from: run.0,
        to: run.1,
      }
      laid.push((i + 1, c, one.a, one.b))
    }
  }
  out.append(holes_told(laid, parts))
  if whole is Some(length) {
    out.push(PathLength(length))
  }
  out
}

///|
/// How far a convex face may stand out by the standard, and which.
fn most_convex(
  family : @weld.Family,
  level : @weld.Level,
  width : Double,
) -> (Double, String) {
  let of = (base : Double, k : Double, most : Double, name : String) => {
    ((base + k * width).min(most), "\{name} (excess convexity, 503)")
  }
  match (family, level) {
    (Iso, B) => of(1.0, 0.1, 3.0, "ISO 5817 level B")
    (Iso, C) => of(1.0, 0.15, 4.0, "ISO 5817 level C")
    (Iso, D) => of(1.0, 0.25, 5.0, "ISO 5817 level D")
    (IsoAluminium, B) => of(1.5, 0.1, 3.0, "ISO 10042 level B")
    (IsoAluminium, C) => of(1.5, 0.15, 4.0, "ISO 10042 level C")
    (IsoAluminium, D) => of(1.5, 0.3, 5.0, "ISO 10042 level D")
    (Aws, _) =>
      (
        if width <= 8.0 {
          1.6
        } else if width < 25.0 {
          3.2
        } else {
          4.8
        },
        "AWS D1.1:2025 7.23.1, Table 7.9 Schedule C (fillet weld convexity)",
      )
  }
}

///|
/// A concave face that takes a joint's throat under what its legs give by more than allowed.
fn concavity_told(
  s : @weld.Settings,
  angle : Double,
  size : Size,
  face : Face,
  joint : Int32,
) -> Notice? {
  guard face is Concave(depth) &&
    @weld.tolerance(
      @weld.Family::of(s.symbol_standard, s.quality),
      Fillet,
      Concavity,
      @weld.Sizes::new(0.0),
      s.level(),
    )
    is Some(band) &&
    throats(size, angle, depth) is Some((throat, whole)) else {
    return None
  }
  let band = band.with_override(s.tolerances.get("concavity"))
  if whole - throat > band.silent.max(ZONE) {
    Some(ConcavityPastStandard(joint~, throat~, size=whole, source=band.source))
  } else {
    None
  }
}

///|
/// A plate under a leg: how thick it is, and whether the leg runs up its edge.
priv struct Plate {
  thick : Double
  edge : Bool
}

///|
/// The plate a leg lies on, read from half a leg along it, farther out where that meets no far
/// side parallel to the face.
fn plate_under(
  part : Part,
  face : Int32,
  leg : Double,
  at : Vec3,
  n : Vec3,
  m : Vec3,
) -> Plate? raise Refusal {
  guard across(m, n) is Some(away) else { return None }
  let mut along = leg / 2.0
  for _ in 0..<8 {
    let on = at + away.scale(along)
    guard part.hits(on + n, -n) is [top, under, ..] && top.face == face else {
      return None
    }
    let through = under.distance - top.distance
    if through > ZONE &&
      dot(part.normal(under.face, under.point), n) <= 1.0e-6 - 1.0 {
      guard part.hits(on - n.scale(through / 2.0), away) is [end, ..] else {
        return None
      }
      let sideways = along + end.distance
      return Some({ thick: through.min(sideways), edge: sideways < through, })
    }
    along *= 2.0
  }
  None
}

///|
/// What the standards say of a joint's size on its plates.
fn size_told(
  family : @weld.Family,
  one : Placed,
  parts : Array[Part],
  size : Size,
  face : Face,
  joint : Int32,
  out : Array[Notice],
) -> Unit raise Refusal {
  let angle = one.angle()
  guard throats(size, angle, face.dip()) is Some((throat, _)) else { return }
  let legs = legs_at(size, face, angle)
  let plates = () => {
    let at = one.middle()
    let (n, m) = (one.a.normal, one.b.normal)
    (
      plate_under(parts[one.a.part], one.a.face, legs.0, at, n, m),
      plate_under(parts[one.b.part], one.b.face, legs.1, at, m, n),
    )
  }
  match family {
    Iso => {
      let degrees = angle * 180.0 / PI
      if degrees >= corner_angles.0 - 1.0e-9 &&
        degrees <= corner_angles.1 + 1.0e-9 &&
        throat < 3.0 - ZONE {
        let (a, b) = plates()
        let thin = (p : Plate?) => p is Some(p) && p.thick < 4.0 - ZONE
        if !thin(a) && !thin(b) {
          out.push(
            ThroatUnderMinimum(
              joint~,
              throat~,
              minimum=3.0,
              source=LEAST_THROAT,
            ),
          )
        }
      }
    }
    IsoAluminium => ()
    Aws => {
      guard plates() is (Some(a), Some(b)) else { return }
      let thickness = a.thick.max(b.thick)
      let least = if thickness <= 6.0 {
        3.0
      } else if thickness <= 12.0 {
        5.0
      } else if thickness <= 20.0 {
        6.0
      } else {
        8.0
      }
      let minimum = least.min(a.thick.min(b.thick))
      let leg = legs.0.min(legs.1)
      if leg < minimum - ZONE {
        out.push(
          LegUnderMinimum(joint~, leg~, minimum~, thickness~, source=AWS_LEAST),
        )
      }
      for one in [(a, legs.0), (b, legs.1)] {
        let (plate, leg) = one
        let limit = if plate.thick < 6.0 {
          plate.thick
        } else {
          plate.thick - 1.6
        }
        if plate.edge && leg > limit + ZONE {
          out.push(
            LegPastEdge(
              joint~,
              leg~,
              limit~,
              thickness=plate.thick,
              source=AWS_EDGE,
            ),
          )
        }
      }
    }
  }
}

///|
/// How far off the faces a T is probed.
const TEE_PROBE = 0.01

///|
/// Whether one part ends inside the other's face: the other has material past its far side, too.
fn is_tee(one : Placed, parts : Array[Part]) -> Bool raise Refusal {
  let p = one.middle()
  let past = (foot : On, other : On) => {
    let (nf, no) = (foot.normal, other.normal)
    guard across(-nf, no) is Some(away) else { return false }
    let fall = -dot(away, nf)
    if fall < 1.0e-9 {
      return false
    }
    let inside = p +
      no.scale(TEE_PROBE) +
      away.scale(TEE_PROBE * (1.0 + dot(no, nf)) / fall)
    let body = parts[foot.part]
    if !body.inside(inside) {
      return false
    }
    guard body.hits(inside, away) is [hit, ..] else { return false }
    let q = hit.point + away.scale(TEE_PROBE)
    parts[other.part].inside(q - no.scale(dot(q - p, no) + TEE_PROBE))
  }
  past(one.a, one.b) || past(one.b, one.a)
}
