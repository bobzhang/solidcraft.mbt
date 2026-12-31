// Which joint a tack weld's picks name. Ported from `joints_between`, `tack`, `tack_joint` and
// `tacks_on_curves` in `crates/feature-weld/src/weld_build.rs`.

///|
/// The joints between two parts the picks name, each once, and the two parts.
fn joints_between(
  s : @weld.Settings,
  parts : Array[Part],
) -> (Array[Part], Array[Contact]) raise Refusal {
  let picks = [
    ..picked(s, "line", parts),
    ..picked(s, "area", parts),
    ..picked(s, "groove", parts),
  ]
  let order = []
  for p in picks {
    if !order.contains(p.part) {
      order.push(p.part)
    }
  }
  if order is [a] && first_point(picks) is Some(q) {
    // the part nearest the first pick is the other
    let mut best : (Double, Int32)? = None
    for i, part in parts {
      if i == a {
        continue
      }
      let d = part.distance(q, NEIGHBOUR_REACH)
      if d <= NEIGHBOUR_REACH && !(best is Some((least, _)) && least <= d) {
        best = Some((d, i))
      }
    }
    if best is Some((_, b)) {
      order.push(b)
    }
  }
  guard order is [a, b] else {
    picks_refused(
      "a tack weld needs an edge or a face at the joint of the two parts",
    )
  }
  let pair = [parts[a], parts[b]]
  if s.stretch is Some(_) {
    uncovered("a weld on a stretch of its joint")
  }
  let all = contacts(pair[0], pair[1], REACH)
  // an edge picked lies on its joint, or beside it
  let on = (p : Picked, c : Contact) => {
    guard p.edge && p.at is Some(q) else { return true }
    let beside = parts[p.part].edges()[p.index].0
    let mine = (f : (Int32, Int32)) => {
      (if f.0 == 0 { a } else { b }) == p.part && beside.contains(f.1)
    }
    mine(c.faces.0) || mine(c.faces.1) || off_run(q, c.run) <= REACH
  }
  let found : Array[Contact] = []
  for p in picks {
    if named_contact(all, p, a) is Some(c) &&
      on(p, c) &&
      !found.any(k => k.run == c.run) {
      found.push(c)
    }
  }
  if found.is_empty() {
    let gap = distance_between(pair[0], pair[1])
    if gap.is_finite() && gap > REACH + GAP_SLACK {
      refuse(
        "the parts are \{fixed(gap, 1)} mm apart; a tack weld allows at most \{fixed(REACH, 1)} mm (AWS D1.1:2000 5.22.1, fillet weld assembly)",
      )
    }
    picks_refused("no joint found between the two parts picked")
  }
  (pair, found)
}

///|
/// The contact of any kind a pick names best: its face or edge, then the nearest.
fn named_contact(found : Array[Contact], p : Picked, first : Int32) -> Contact? {
  let part = if p.part == first { 0 } else { 1 }
  let mut best : (Bool, Double, Contact)? = None
  for c in found {
    let hit = if p.edge {
      c.edge == (part, p.index)
    } else {
      c.faces.0 == (part, p.index) || c.faces.1 == (part, p.index)
    }
    let far = match p.at {
      Some(q) => off_run(q, c.run)
      None => 0.0
    }
    let better = match best {
      None => true
      Some((had, least, _)) => (hit && !had) || (hit == had && far <= least)
    }
    if better {
      best = Some((hit, far, c))
    }
  }
  best.map(b => b.2)
}

///|
fn tack_joint_of(pair : Array[Part], c : Contact) -> TackJoint {
  let face = (f : (Int32, Int32)) => (pair[f.0], f.1)
  {
    path: [Straight(c.run.0, c.run.1)],
    faces: (face(c.faces.0), face(c.faces.1)),
  }
}

///|
/// The joint the tacks are laid in for a contact, on the side the weld asks for, and why the other
/// side isn't built where it is not. Between plates end to end the arrow side is the one the groove
/// opens widest to, and the tacks lie in the groove where it opens; behind a standing part, or under
/// the same edge, the other side is the contact there.
fn tack_side(
  s : @weld.Settings,
  pair : Array[Part],
  c : Contact,
  all : Array[Contact],
) -> (TackJoint, String?) raise Refusal {
  let other = s.side == "other"
  let way = (c : Contact) => unit(c.run.1 - c.run.0)
  let parallel = (k : Contact) => {
    match (way(c), way(k)) {
      (Some(a), Some(b)) => dot(a, b).abs() > 1.0 - 1.0e-6
      _ => false
    }
  }
  let middle = (k : Contact) => (k.run.0 + k.run.1).scale(0.5)
  if c.kind is Flush &&
    read_plate(pair[0], pair[1]) is Some(ra) &&
    read_plate(pair[1], pair[0]) is Some(rb) &&
    arrow_up(ra, rb, None) is Some(up) {
    let up = if other { -up } else { up }
    let opening = (read : PlateRead) => {
      let mut best : (Int32, Double)? = None
      for face in read.flat {
        let open = dot(face.1, up)
        if !(best is Some((_, most)) && open < most) {
          best = Some((face.0, open))
        }
      }
      best
    }
    if opening(ra) is Some((fa, ka)) &&
      opening(rb) is Some((fb, kb)) &&
      ka.max(kb) > SQUARE_FACE {
      let faces = ((pair[0], fa), (pair[1], fb))
      if groove_middle(faces, c.run) is Some(line) {
        return ({ path: [Straight(line.0, line.1)], faces, }, None)
      }
    }
    let mut side = c
    let mut most = @double.neg_infinity
    for k in all {
      if k.kind is Flush && parallel(k) && dot(k.air, up) >= most {
        most = dot(k.air, up)
        side = k
      }
    }
    return (tack_joint_of(pair, side), None)
  }
  // two corners along one line: the arrow side is the one between the larger faces
  let areas = [pair[0].areas(), pair[1].areas()]
  let area = (k : Contact) => {
    areas[k.faces.0.0][k.faces.0.1] + areas[k.faces.1.0][k.faces.1.1]
  }
  if c.kind is InsideCorner &&
    all
    .iter()
    .find_first(k => {
      k.kind is InsideCorner &&
      k.faces != c.faces &&
      parallel(k) &&
      off_run(middle(k), c.run) <= TOUCH
    })
    is Some(twin) {
    let (arrow, under) = if area(twin) > area(c) {
      (twin, c)
    } else {
      (c, twin)
    }
    return (tack_joint_of(pair, if other { under } else { arrow }), None)
  }
  if !other {
    return (tack_joint_of(pair, c), None)
  }
  let mut behind : (Double, Contact)? = None
  for k in all {
    if k.faces != c.faces && parallel(k) && dot(k.air, c.air) < 0.99 {
      let away = length(middle(k) - middle(c))
      if !(behind is Some((least, _)) && least <= away) {
        behind = Some((away, k))
      }
    }
  }
  match behind {
    Some((_, k)) => (tack_joint_of(pair, k), None)
    None =>
      (
        tack_joint_of(pair, c),
        Some("no joint is found between the parts on that side"),
      )
  }
}

///|
/// The line midway between a groove's two sides along `run`.
fn groove_middle(
  faces : ((Part, Int32), (Part, Int32)),
  run : (Vec3, Vec3),
) -> (Vec3, Vec3)? raise Refusal {
  guard unit(run.1 - run.0) is Some(along) else { return None }
  let middle = (k : Double) => {
    let (a, b) = nearest_in_section(faces, between(run.0, run.1, k), along, 0)
    (a + b).scale(0.5)
  }
  let m = middle(0.25) catch {
    Refused(_) => return None
    e => raise e
  }
  let n = middle(0.75) catch {
    Refused(_) => return None
    e => raise e
  }
  let half = (n - m).scale(0.5)
  Some((m - half, n + half))
}

///|
fn told_of_tacks(notes : Array[(Int32, TackNote)]) -> Array[Notice] {
  notes.map(note => {
    let tack = note.0
    match note.1 {
      Cut(length) => Notice::TackCut(tack~, length~)
      Overlapping => TackOverlap(tack)
      Moved(by) => TackMoved(tack~, by~)
      Bridged(gap) => TackGap(tack~, gap~)
    }
  })
}

///|
fn build_tacks(s : @weld.Settings, parts : Array[Part]) -> Making raise Refusal {
  let length = size_named(s, "l")
  let placement : TackPlacement = match s.tack_mode {
    "count" =>
      Count(
        count=size_named(s, "n").clamp(min=0.0, max=1.0e6).to_int(),
        length~,
      )
    "points" =>
      Points(
        length~,
        points=s.picks.get("point").unwrap_or([]).filter_map(p => p.point),
      )
    _ => Pitch(length~, pitch=size_named(s, "e"))
  }
  for p in picked(s, "line", parts) {
    if p.edge &&
      !(parts[p.part].brep.edges[p.index].curve is (Line(..) | Circle(..))) {
      refuse(
        "not built yet: tacks along a free curve (a spline edge); pick straight or round edges",
      )
    }
  }
  let (pair, joints) = joints_between(s, parts) catch {
    why =>
      match tacks_on_curves(s, parts, placement) {
        Some(made) => return made
        None => raise why
      }
  }
  let made : Making = { beads: [], notices: [], }
  let skipped = s.sections
    .filter(e => e.skip && !e.other_side)
    .map(e => e.number.reinterpret_as_int())
  let all = contacts(pair[0], pair[1], REACH)
  let mut laid = 0
  for c in joints {
    let (joint, why) = tack_side(s, pair, c, all)
    if why is Some(why) {
      made.notices.push(OtherSideNotBuilt(why))
    }
    let tacks = tack_weld(joint, placement)
    for body in tacks.bodies {
      laid += 1
      if !skipped.contains(laid) {
        made.beads.push(body)
      }
    }
    made.notices.append(told_of_tacks(tacks.notes))
  }
  if made.beads.is_empty() && laid > 0 {
    picks_refused("every tack is left out: untick one in Instances to skip")
  }
  made
}

///|
/// Tacks where no straight joint is found: round a tube or a bar standing on a plate, round two
/// pipes end to end, beside a bar lying on a plate, or along a round edge. `None` where the picks
/// name none of these.
fn tacks_on_curves(
  s : @weld.Settings,
  parts : Array[Part],
  placement : TackPlacement,
) -> Making? raise Refusal {
  let line = [..picked(s, "line", parts), ..picked(s, "groove", parts)]
  let made : Making = { beads: [], notices: [], }
  let lay = (joint : TackJoint) => {
    let tacks = tack_weld(joint, placement)
    made.beads.append(tacks.bodies)
    made.notices.append(told_of_tacks(tacks.notes))
  }
  if pipe_ends(line, parts) is Some(joint) {
    lay(joint)
    return Some(made)
  }
  let edge_picked = line.iter().find_first(p => p.edge)
  for joint in joints_of(line, parts).0 {
    guard on_both(joint.pair, parts) is Some((a, b)) else { return None }
    let faces = ((parts[a.part], a.face), (parts[b.part], b.face))
    if ring_joint(joint, parts) is Some(ring) {
      lay({
        path: [
          Round(
            centre=ring.centre,
            x=ring.y,
            y=cross(ring.up, ring.y),
            radius=ring.radius,
            from=0.0,
            to=2.0 * PI,
          ),
        ],
        faces,
      })
      continue
    }
    if bar_contact(joint, parts) is Some(run) {
      // the faces touch at no angle: lengths of the fillet beside the bar
      let size : Size = Legs(TACK_RADIUS, TACK_RADIUS)
      guard quick_bead(joint, parts, size, Flat, None) is Some(quick) else {
        return None
      }
      let long = length(run.1 - run.0)
      let (spans, notes) = tack_spans(long, placement) catch {
        Refused(_) => return None
        e => raise e
      }
      let along = (run.1 - run.0).scale(1.0 / long)
      for span in spans {
        let mut piece = Some(quick.bead)
        if span.0 > 0.0 && piece is Some(body) {
          piece = kept(body, (run.0 + along.scale(span.0), along))
        }
        if span.1 < long && piece is Some(body) {
          piece = kept(body, (run.0 + along.scale(span.1), -along))
        }
        if piece is Some(body) {
          made.beads.push(body)
        }
      }
      made.notices.append(told_of_tacks(notes))
      continue
    }
    guard edge_picked is Some(p) else { return None }
    lay({ path: [parts[p.part].path_piece(p.index)], faces, })
  }
  if made.beads.is_empty() {
    None
  } else {
    Some(made)
  }
}

///|
/// An edge as a piece of a joint's path.
fn Part::path_piece(self : Part, index : Int32) -> PathPiece raise Refusal {
  match self.brep.edges[index].curve {
    Line(..) => {
      let points = self.edges()[index].1
      Straight(points[0], points[points.length() - 1])
    }
    Circle(frame~, radius~) => {
      let (from, to) = self.arc(index, frame)
      Round(
        centre=frame.origin,
        x=frame.x_axis,
        y=frame.y_axis,
        radius~,
        from~,
        to~,
      )
    }
    _ => Free
  }
}

///|
/// The line under the axis of a round bar lying on a flat face, from one end of the bar to the
/// other.
fn bar_contact(
  joint : Joint,
  parts : Array[Part],
) -> (Vec3, Vec3)? raise Refusal {
  guard flat_and_round(joint, parts) is Some(at) else { return None }
  let n = at.flat.normal
  if dot(at.axis, n).abs() >= 1.0e-6 {
    return None
  }
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for e in parts[at.round.part].edges() {
    if e.0.contains(at.round.face) {
      for p in e.1 {
        let k = dot(p - at.origin, at.axis)
        lo = lo.min(k)
        hi = hi.max(k)
      }
    }
  }
  if hi - lo <= 0.1 {
    return None
  }
  let under = at.origin - n.scale(dot(at.origin - at.flat_at, n))
  Some((under + at.axis.scale(lo), under + at.axis.scale(hi)))
}

///|
/// Two round tubes or bars end to end on one axis, the end of one picked: the joint round their
/// outsides, a circle midway across the gap.
fn pipe_ends(
  line : Array[Picked],
  parts : Array[Part],
) -> TackJoint? raise Refusal {
  let round = (part : Part, f : Int32) => {
    match part.brep.faces[f].surface {
      Cylinder(frame~, radius~) =>
        Some((frame.origin, cross(frame.x_axis, frame.y_axis), radius))
      _ => None
    }
  }
  for p in line {
    let part = parts[p.part]
    let ends = if p.edge { part.edges()[p.index].0 } else { [p.index] }
    for end in ends {
      if !part.flat(end) {
        continue
      }
      guard part.edges().iter().find_first(e => e.0.contains(end))
        is Some((_, [q, ..])) else {
        continue
      }
      let n = part.normal(end, q)
      // the widest cylinder round the end
      let mut own : (Int32, Vec3, Vec3, Double)? = None
      for e in part.edges() {
        if !e.0.contains(end) {
          continue
        }
        for f in e.0 {
          if f != end &&
            round(part, f) is Some((o, a, radius)) &&
            dot(a, n).abs() > 1.0 - 1.0e-9 &&
            !(own is Some((_, _, _, most)) && radius < most) {
            own = Some((f, o, a, radius))
          }
        }
      }
      guard own is Some((own, o, a, radius)) else { continue }
      let centre = o + a.scale(dot(q - o, a))
      let mut best : (Double, Part, Int32, Double)? = None
      for k, other in parts {
        if k == p.part {
          continue
        }
        for f in 0..<other.brep.faces.length() {
          guard round(other, f) is Some((o, a, wide)) else { continue }
          let step = (wide - radius).abs()
          let off = centre - o - a.scale(dot(centre - o, a))
          if dot(a, n).abs() <= 1.0 - 1.0e-9 ||
            length(off) > TOUCH ||
            step > TACK_RADIUS {
            continue
          }
          let mut gap = @double.infinity
          for e in other.edges() {
            if e.0.contains(f) {
              for v in e.1 {
                gap = gap.min(dot(v - q, n))
              }
            }
          }
          let better = match best {
            None => true
            Some((g, _, _, s)) =>
              gap < g - TOUCH || (gap <= g + TOUCH && step < s)
          }
          if gap >= -TOUCH && gap <= TACK_RADIUS && better {
            best = Some((gap, other, f, step))
          }
        }
      }
      guard best is Some((gap, other, skin, _)) else { continue }
      let aside = if n.x.abs() < 0.9 {
        vec3(1.0, 0.0, 0.0)
      } else {
        vec3(0.0, 1.0, 0.0)
      }
      guard unit(cross(n, aside)) is Some(x) else { continue }
      return Some({
        path: [
          Round(
            centre=centre + n.scale(gap.max(0.0) / 2.0),
            x~,
            y=cross(n, x),
            radius~,
            from=0.0,
            to=2.0 * PI,
          ),
        ],
        faces: ((part, own), (other, skin)),
      })
    }
  }
  None
}
