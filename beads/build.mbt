// A weld's beads among the parts of the design. Fillets in straight corners of flat faces so far;
// what else a weld can be is refused as not covered.

///|
/// A weld built: its beads, and what there is to tell.
pub struct Built {
  beads : Array[@brep.Brep]
  notices : Array[Notice]
}

///|
/// The same, for adding notices to it.
pub fn Built::copy(self : Built) -> Built {
  { beads: self.beads.copy(), notices: self.notices.copy(), }
}

///|
/// The same while it is being built.
priv struct Making {
  mut beads : Array[Part]
  notices : Array[Notice]
}

///|
/// How much of a bead may lie inside a part before that part is cut out of it.
const INSIDE_SHARE = 0.01

///|
/// How far blended toes run out where the weld doesn't say.
const BLEND_OVERLAP = 2.0

///|
/// The beads of a weld with these settings, `parts` where they lie in the design.
pub fn build(
  settings : @weld.Settings,
  parts : Array[Part],
) -> Built raise Refusal {
  let made = build_any(settings, parts)
  if settings.weld_type == "fillet" {
    made.beads = out_of_parts(made.beads, parts)
    if settings.merge_crossing {
      made.beads = crossings_joined(made.beads)
    }
  }
  { beads: made.beads.map(b => b.brep), notices: made.notices, }
}

///|
fn weld_called(kind : String) -> String {
  match kind {
    "edge" => "an edge weld"
    kind => "a \{kind} weld"
  }
}

///|
fn build_any(s : @weld.Settings, parts : Array[Part]) -> Making raise Refusal {
  if s.path is Some(_) {
    uncovered("a weld along a sketch")
  }
  if s.sides_apart() is Some((arrow, other)) {
    let arrow = build(arrow, parts)
    let made : Making = {
      beads: arrow.beads.map(b => Part::new("", b)),
      notices: arrow.notices,
    }
    add_other_side(
      made,
      () => {
        let far = build(other, parts)
        { beads: far.beads.map(b => Part::new("", b)), notices: far.notices, }
      },
      true,
    )
    return made
  }
  if s.weld_type == "butt" {
    return build_butt(s, parts)
  }
  if s.weld_type == "spot" {
    return build_spots(s, parts)
  }
  if s.weld_type == "stud" {
    return build_studs(s, parts)
  }
  if s.weld_type == "tack" {
    return build_tacks(s, parts)
  }
  if s.weld_type == "plug" {
    return build_plug(s, parts)
  }
  if s.weld_type == "surfacing" {
    return build_surfacing(s, parts)
  }
  if s.weld_type != "fillet" {
    uncovered(weld_called(s.weld_type))
  }
  let line = picked(s, "line", parts)
  match curved_fillet(s, line, parts) {
    None => build_flat(s, line, parts)
    Some(Ok(made)) => made
    Some(Err(why)) =>
      build_flat(s, line, parts) catch {
        NotCovered(_) as e => raise e
        _ => raise why
      }
  }
}

///|
/// A fillet by the builders for flat faces, straight corners and rings.
fn build_flat(
  s : @weld.Settings,
  line : Array[Picked],
  parts : Array[Part],
) -> Making raise Refusal {
  let faces = match line {
    [a, b] if !a.edge && !b.edge => Some((a, b))
    _ => None
  }
  if faces is Some((a, b)) && a.part != b.part {
    if bends_between(a, b, parts) {
      uncovered("a fillet in the bend between two faces")
    }
    if fillet_in_planes(parts, a, b, size_in_planes(s), face_of(s))
      is Some((bead, length)) {
      if s.both_sides {
        uncovered("a fillet over a groove on both sides")
      }
      return { beads: [bead], notices: [PathLength(length)], }
    }
  }
  if faces is Some((a, b)) &&
    a.part == b.part &&
    bend_end(parts[a.part], a.index) &&
    bend_end(parts[b.part], b.index) {
    uncovered("a weld that fills the corner between two bends")
  }
  build_fillet(s, line, parts) catch {
    Refused(_) | TooLarge(..) as e => {
      if faces is Some((a, b)) &&
        fillet_in_planes(parts, a, b, size_in_planes(s), face_of(s))
        is Some((bead, length)) {
        return { beads: [bead], notices: [PathLength(length)], }
      }
      raise e
    }
    e => raise e
  }
}

///|
fn build_fillet(
  s : @weld.Settings,
  line : Array[Picked],
  parts : Array[Part],
) -> Making raise Refusal {
  let size = size_of(s)
  let passes = in_passes(s, size)
  if passes && s.blend_toes {
    uncovered("a fillet laid in passes")
  }
  let all_joints = joints_of(line, parts).0
  let made = if runs_closed(all_joints, parts) {
    closed_run(s, line, all_joints, parts)
  } else if s.all_around {
    all_around(s, line, parts)
  } else if s.both_sides {
    let made = one_side(s, line, parts, false)
    add_other_side(made, () => one_side(s, line, parts, true), false)
    made
  } else {
    one_side(s, line, parts, s.side == "other")
  }
  if !s.all_around {
    let (joints, _, halfway) = joints_of(line, parts)
    if halfway > 0 {
      made.notices.push(CornersFound(halfway))
    }
    let left = corners_left(line, joints, parts)
    if left > 0 {
      made.notices.push(CornersLeft(left))
    }
  }
  // legs longer than the thinner part is thick
  if !made.notices.any(n => n is (SizeReduced(_) | LegCapped(..))) {
    let legs = size.largest()
    if joints_of(line, parts).0 is [first, ..] &&
      thinner_sheet(first, parts) is Some(thinner) &&
      legs > thinner + TOUCH {
      made.notices.push(LargerThanParts(legs~, thinner~))
    }
  }
  if passes {
    let (joints, _, _) = joints_of(line, parts)
    if s.both_sides || s.side == "other" {
      for joint in joints.copy() {
        if joint.named is Lone {
          continue
        }
        if far_side(joint, parts) is Some(far) {
          joints.push(far)
        }
      }
    }
    lay_passes(s, size, joints, parts, made)
  }
  made
}

///|
fn size_of(s : @weld.Settings) -> Size raise Refusal {
  let get = (key : String) => s.size.get(key)
  let equal = match (get("z"), get("a")) {
    (Some(z), _) => Some(z)
    (None, Some(a)) => Some(a * SQRT_2)
    _ => None
  }
  match (get("z1"), get("z2"), equal) {
    (Some(z1), Some(z2), _) => Legs(z1, z2)
    (Some(z1), None, Some(z2)) | (None, Some(z2), Some(z1)) => Legs(z1, z2)
    _ => {
      let by_leg = get("z").map(z => Legs(z, z))
      let by_throat = get("a").map(a => Throat(a))
      let given = if s.size_by_leg {
        if by_leg is None {
          by_throat
        } else {
          by_leg
        }
      } else if by_throat is None {
        by_leg
      } else {
        by_throat
      }
      match given {
        Some(size) => size
        None => refuse("the weld has no size a or z")
      }
    }
  }
}

///|
/// The size of a fillet in the planes of its faces, which takes a leg before a throat.
fn size_in_planes(s : @weld.Settings) -> Size? {
  let get = (key : String) => s.size.get(key)
  match (get("z"), get("a"), get("z1"), get("z2")) {
    (Some(z), _, z1, z2) => Some(Legs(z1.unwrap_or(z), z2.unwrap_or(z)))
    (None, Some(a), None, None) => Some(Throat(a))
    _ => None
  }
}

///|
fn face_of(s : @weld.Settings) -> Face {
  let h = s.size.get("h").unwrap_or(1.0)
  match s.face {
    "convex" => Convex(h)
    "concave" => Concave(h)
    _ => Flat
  }
}

///|
fn in_passes(s : @weld.Settings, size : Size) -> Bool {
  (s.passes_shown && !s.passes.is_empty()) ||
  s.pass_height is Some(_) ||
  (
    pass_limits(s.process, s.position, fillet=true) is Some(l) &&
    size.largest() > l.fillet
  )
}

///|
/// One side of a fillet: a bead along each joint picked, `far` behind the part that stands.
fn one_side(
  s : @weld.Settings,
  line : Array[Picked],
  parts : Array[Part],
  far : Bool,
  around? : Array[Joint],
) -> Making raise Refusal {
  if s.spans is Some(_) || s.extent is Some(_) {
    uncovered("a weld in lengths, or along a part of its joint")
  }
  if s.stretch is Some(_) {
    uncovered("a weld on a stretch of its joint")
  }
  if s.different_halves && (s.face2 is Some(_) || s.size.contains("h2")) {
    uncovered("a face set on each half")
  }
  if s.size.contains("s") {
    uncovered("a fillet with its penetration drawn")
  }
  let (picked, dropped, _) = joints_of(line, parts)
  let joints = around.unwrap_or(picked)
  // what runs closed has no ends to shape
  if (s.ends != "square" || (s.last_end is Some(e) && e != "square")) &&
    !s.all_around &&
    !runs_closed(picked, parts) {
    uncovered("tapered and rounded ends")
  }
  let mut skipped = dropped
  for group, picks in s.picks {
    if group != "line" && group != "start" {
      skipped += picks.length()
    }
  }
  if joints.is_empty() {
    picks_refused(
      "a fillet needs an edge, or the two faces that meet in its corner",
    )
  }
  let size = size_of(s)
  let face = face_of(s)
  let run_out = if s.blend_toes {
    Some(s.overlap.unwrap_or(BLEND_OVERLAP))
  } else {
    None
  }
  let more = []
  let sides = if far {
    let behind = []
    for i, joint in joints {
      if joint.named is Lone {
        uncovered("the other side of an edge")
      }
      match far_side(joint, parts) {
        Some(side) => {
          if thicker_here(joint, side, parts) is Some((through, thick)) {
            more.push(BehindMore(joint=i + 1, through~, thick~))
          }
          behind.push(side)
        }
        None => {
          if run_out is Some(_) {
            refuse(NO_BLENDED_TOES)
          }
          if joint.named is Corner {
            uncovered("the other side of an edge")
          }
          refuse(NO_FAR_CORNER)
        }
      }
    }
    behind
  } else {
    joints
  }
  if around is Some(_) {
    if run_out is Some(_) {
      refuse(NO_BLENDED_TOES)
    }
    match general(s, sides, line, parts, size, face, skipped, false) {
      Ok(made) => return made
      Err(Some(refused)) => raise refused
      Err(None) => uncovered("a weld all around this part")
    }
  }
  let largest = size.largest()
  // a leg longer than the thinner sheet is thick runs off the sheet's edge: made with its
  // thickness as the size
  let done : Array[(Part, Double, Joint)] = []
  let lying : Array[Lying] = []
  let mut without = 0
  for joint in sides {
    let one = match quick_bead(joint, parts, size, face, run_out) {
      Some(c) => Some((c, 1.0))
      None =>
        match thinner_sheet(joint, parts) {
          Some(sheet) if sheet < largest => {
            let k = sheet / largest
            let fitted = match size {
              Throat(_) => Legs(sheet, sheet)
              Legs(_, _) => size.scaled(k)
            }
            quick_bead(joint, parts, fitted, face, run_out).map(c => (c, k))
          }
          _ => None
        }
    }
    let one = if one is None && run_out is None {
      straight_corner(joint, parts, size, face, None, holes=true).map(c => {
        let bead = extruded(c.frame, c.region, c.from, c.to)
        ({ bead, lying: None, }, 1.0)
      })
    } else {
      one
    }
    match one {
      Some((c, k)) => {
        done.push((c.bead, k, joint))
        if c.lying is Some(run) {
          if k == 1.0 && lying.any(other => run.meets(other)) {
            uncovered("beads along bends that meet at a corner")
          }
          lying.push(run)
        }
      }
      None => {
        if run_out is Some(_) {
          refuse(NO_BLENDED_TOES)
        }
        without += 1
      }
    }
  }
  let beads = done.map(d => d.0)
  let meet = prisms_meet(beads)
  if meet && run_out is Some(_) {
    refuse(NO_BLENDED_TOES)
  }
  if meet || without > 0 {
    // some can't be made one by one, or they meet at a corner: all as one bead, those made kept to
    // fall back on
    let made = general(
      s,
      sides,
      line,
      parts,
      size,
      face,
      skipped,
      (meet || !far) && !beads.is_empty(),
    )
    if made is Ok(made) {
      return { beads: made.beads, notices: [..more, ..made.notices], }
    }
    if meet {
      let left = skipped + without
      let notices = if left > 0 { [PicksSkipped(left), ..more] } else { more }
      return { beads, notices, }
    }
    if !far && !beads.is_empty() {
      return { beads, notices: [PicksSkipped(without), ..more], }
    }
    if made is Err(Some(refused)) {
      raise refused
    }
    if sides is [joint] {
      too_large(joint, 1, parts, size)
    }
    uncovered(
      "a fillet here: a leg of this size runs off its face, or the faces don't meet in a straight corner",
    )
  }
  let notices = more
  for i, one in done {
    guard on_both(one.2.pair, parts) is Some((a, b)) else { continue }
    let angle = PI - @det.acos(dot(a.normal, b.normal).clamp(min=-1.0, max=1.0))
    if concavity_told(s, angle, size.scaled(one.1), face, i + 1) is Some(n) {
      notices.push(n)
    }
  }
  let laid = []
  for i, one in done {
    guard on_both(one.2.pair, parts) is Some((a, b)) else { continue }
    if flat_and_round(one.2, parts) is Some(at) {
      let part = holes_beside(one.2, at, parts, size.scaled(one.1), face)
      if part is Some(part) {
        notices.push(HoleUnderToe(joint=i + 1, part=parts[part].name))
      }
    } else if a.part != b.part &&
      straight_corner(one.2, parts, size.scaled(one.1), face, None, holes=true)
      is Some(c) {
      laid.push((i + 1, c, a, b))
    }
  }
  notices.append(holes_told(laid, parts))
  let share = done.fold(init=1.0, (k, d) => k.min(d.1))
  if share < 1.0 {
    notices.push(SizeReduced(share))
  }
  if skipped > 0 {
    notices.push(PicksSkipped(skipped))
  }
  { beads, notices, }
}

///|
/// The parts that have a hole under a toe of the bead. `None` where a hole is found at one of the
/// places along the joint where the original looks for its faces: it then tells of no hole.
fn holes_under(
  c : Straight,
  a : On,
  b : On,
  parts : Array[Part],
) -> Array[Int32]? raise Refusal {
  let out = []
  for one in [(a, b), (b, a)] {
    let (on, other) = one
    let part = parts[on.part]
    let loops = part.brep.faces[on.face].loops
    if loops.length() < 2 {
      continue
    }
    guard across(other.normal, on.normal) is Some(way) else { continue }
    // the leg's length along this face
    let mut leg = 0.0
    for seg in c.region.outer.segs {
      let p = match seg {
        Line(a~, ..) => a
        Arc(center~, radius~, start~, ..) => {
          let (s, k) = @det.sin_cos(start)
          { x: center.x + radius * k, y: center.y + radius * s, }
        }
        _ => continue
      }
      let at = c.frame.x.scale(p.x) + c.frame.y.scale(p.y)
      if dot(at, on.normal).abs() < 1.0e-6 {
        leg = leg.max(dot(at, way))
      }
    }
    // the rims of its holes, along the joint and away from it; and how far the face reaches
    let rims = []
    let outline = part.outline(on.face)
    let mut least = c.to
    let mut most = c.from
    for k, loop_ in loops {
      guard loop_ is Edges(edges~) else { continue }
      for e in edges {
        let rim = part
          .rim(e.edge)
          .map(p => {
            let v = p - c.frame.origin
            (dot(v, c.along), dot(v, way))
          })
        if k != outline {
          rims.push(rim)
        } else {
          for t in crossed(rim, FACE_STEP) {
            least = least.min(t)
            most = most.max(t)
          }
        }
      }
    }
    // the pieces of the joint: the other face's own edges along it, else what lies between holes
    let pieces = []
    for e in parts[other.part].edges() {
      if e.0.contains(other.face) && e.1 is [first, .., last] {
        let (p, q) = (first - c.frame.origin, last - c.frame.origin)
        let off = v => length(v - c.along.scale(dot(v, c.along)))
        if off(p) <= ON_FACE && off(q) <= ON_FACE {
          let (s, t) = (dot(p, c.along), dot(q, c.along))
          let (s, t) = (s.min(t).max(least), s.max(t).min(most))
          if s < t && s < c.to && t > c.from {
            pieces.push((s, t))
          }
        }
      }
    }
    if pieces.is_empty() {
      let cuts = [c.from, c.to]
      for rim in rims {
        for t in crossed(rim, 0.0) {
          if t > c.from && t < c.to {
            cuts.push(t)
          }
        }
      }
      cuts.sort()
      for k in 0..<(cuts.length() / 2) {
        pieces.push((cuts[2 * k], cuts[2 * k + 1]))
      }
    }
    let sides = []
    for rim in rims {
      sides.append(crossed(rim, FACE_STEP))
    }
    for piece in pieces {
      for i in 0..<=10 {
        let t = piece.0 + (piece.1 - piece.0) * i.to_double() / 10.0
        let after = sides.filter(s => s > t + ON_FACE).length()
        if after % 2 == 1 && !sides.iter().any(s => (s - t).abs() <= ON_FACE) {
          return None
        }
      }
    }
    let margin = (0.125 * leg).min(FACE_STEP)
    let mut under = false
    for piece in pieces {
      let (from, to) = (piece.0 + margin, piece.1 - margin)
      for rim in rims {
        for i in 0..<(rim.length() - 1) {
          if from < to &&
            over_strip(rim[i], rim[i + 1], (from, to), (margin, leg - margin)) {
            under = true
          }
        }
      }
    }
    if under && !out.contains(on.part) {
      out.push(on.part)
    }
  }
  Some(out)
}

///|
/// How far from a joint the original looks for its faces.
const FACE_STEP = 0.01

///|
/// Where a rim, along a joint and away from it, crosses the line `away` from the joint.
fn crossed(rim : Array[(Double, Double)], away : Double) -> Array[Double] {
  let out = []
  for i in 0..<(rim.length() - 1) {
    let (p, q) = (rim[i], rim[i + 1])
    if (p.1 < away) != (q.1 < away) {
      out.push(p.0 + (q.0 - p.0) * (away - p.1) / (q.1 - p.1))
    }
  }
  out
}

///|
/// The notices of the holes under the toes of beads: each joint's number, its bead and its faces.
fn holes_told(
  laid : Array[(Int32, Straight, On, On)],
  parts : Array[Part],
) -> Array[Notice] raise Refusal {
  let out = []
  let told = []
  for one in laid {
    let (joint, c, a, b) = one
    guard holes_under(c, a, b, parts) is Some(under) else { return [] }
    for part in under {
      if !told.contains((joint, part)) {
        told.push((joint, part))
        out.push(HoleUnderToe(joint~, part=parts[part].name))
      }
    }
  }
  out
}

///|
/// Whether the piece from `p` to `q` (along the joint, away from it) runs over the strip `leg`
/// wide.
fn over_strip(
  p : (Double, Double),
  q : (Double, Double),
  along : (Double, Double),
  away : (Double, Double),
) -> Bool {
  // cut to the strip along each way in turn
  let mut lo = 0.0
  let mut hi = 1.0
  for one in [(p.0, q.0, along.0, along.1), (p.1, q.1, away.0, away.1)] {
    let (a, b, least, most) = one
    let d = b - a
    if d.abs() < 1.0e-12 {
      if a <= least || a >= most {
        return false
      }
      continue
    }
    let (t0, t1) = ((least - a) / d, (most - a) / d)
    lo = lo.max(t0.min(t1))
    hi = hi.min(t0.max(t1))
  }
  hi - lo > 1.0e-9
}

///|
const NO_FAR_CORNER = "No other side here: there is no corner behind the standing part for a second bead. To weld an outside corner, pick its two faces as a weld of its own."

///|
const NO_BLENDED_TOES = "not built yet: blended toes on a fillet that is not one straight bead or ring (a curved joint, shaped ends, intermittent, all around, a face on each half), or whose run-out runs off a part"

///|
/// A flat face that runs into bends lying along the other face it doesn't meet itself.
fn bends_between(
  a : Picked,
  b : Picked,
  parts : Array[Part],
) -> Bool raise Refusal {
  for turn in [(a, b), (b, a)] {
    let (f, g) = turn
    let (part, other) = (parts[f.part], parts[g.part])
    if !part.flat(f.index) {
      continue
    }
    let on_other = (points : Array[Vec3]) => {
      for v in points {
        if other.nearest(g.index, v, TOUCH) is None {
          return false
        }
      }
      !points.is_empty()
    }
    let edges = part.edges()
    for e in edges {
      if e.0.contains(f.index) && on_other(e.1) {
        return false
      }
    }
    for e in edges {
      if !e.0.contains(f.index) {
        continue
      }
      for bend in e.0 {
        if part.brep.faces[bend].surface is Cylinder(..) {
          for l in edges {
            if l.0.contains(bend) && l.1.length() > 1 && on_other(l.1) {
              return true
            }
          }
        }
      }
    }
  }
  false
}

///|
/// Whether a flat face is the end of a bend: two round faces beside it, of two radii.
fn bend_end(part : Part, face : Int32) -> Bool raise Refusal {
  if !part.flat(face) {
    return false
  }
  let radii : Array[Double] = []
  for e in part.edges() {
    if e.0.contains(face) {
      for g in e.0 {
        if part.brep.faces[g].surface is Cylinder(radius~, ..) &&
          !radii.any(r => (r - radius).abs() < 1.0e-6) {
          radii.push(radius)
        }
      }
    }
  }
  radii.length() == 2
}
