// Which corners a fillet's picks name.

///|
/// How far off a joint's line the points naming its two faces are put.
const OFF_JOINT = 0.5

///|
/// How far off its face or edge a clicked point may lie and still be put on it.
const PICK_SNAP = 1.0

///|
/// How far from a pick another part's face may lie to make a joint with the picked one.
const NEIGHBOUR_REACH = 25.0

///|
/// A pick found on its part.
priv struct Picked {
  part : Int32
  index : Int32
  at : Vec3?
  edge : Bool
}

///|
/// A point of a face: the part, the face, and its normal there.
priv struct On {
  part : Int32
  face : Int32
  normal : Vec3
}

///|
/// How a joint was picked.
#derive(Eq)
priv enum Named {
  /// By the edge of one part that is its corner.
  Corner
  /// By an edge some way off another part's face.
  Beside
  Faces
  /// By an edge with no corner beside it.
  Lone
}

///|
/// A fillet's joint: a point on each of its two faces.
priv struct Joint {
  pair : (Vec3, Vec3)
  named : Named
}

///|
fn picked(
  settings : @weld.Settings,
  group : String,
  parts : Array[Part],
) -> Array[Picked] raise Refusal {
  let out = []
  for pick in settings.picks.get(group).unwrap_or([]) {
    if pick.point is Some(_) {
      continue
    }
    guard pick.body is Some(name) else {
      picks_refused("an edge or face pick names no part")
    }
    guard parts.search_by(p => p.name == name) is Some(part) else {
      refuse("the weld names a part that is not there: \{name}")
    }
    guard pick.index is Some(index) else {
      picks_refused("an edge or face pick has no index")
    }
    let index = index.to_int()
    let at = match (pick.edge, pick.face) {
      (Some(q), _) => {
        let near = on_chain(q, parts[part].rim(index))
        match near {
          Some((d, on)) if d <= PICK_SNAP => Some(on)
          _ => Some(q)
        }
      }
      (None, Some(q)) =>
        Some(parts[part].nearest(index, q, PICK_SNAP).unwrap_or(q))
      (None, None) => None
    }
    out.push({ part, index, at, edge: pick.edge is Some(_), })
  }
  out
}

///|
/// The part and face a point naming a joint lies on.
fn face_at(
  parts : Array[Part],
  p : Vec3,
  tight~ : Bool = false,
) -> On? raise Refusal {
  let mut best : (Double, On)? = None
  for i, part in parts {
    if part.beyond(p, 0.1) {
      continue
    }
    guard part.face_within(p, 0.05, tight~) is Some(face) &&
      part.on(face, p, 0.1) is Some((q, normal)) else {
      continue
    }
    let d = length(q - p)
    if best is None || (best is Some(b) && d < b.0) {
      best = Some((d, { part: i, face, normal, }))
    }
  }
  best.map(b => b.1)
}

///|
fn on_both(
  pair : (Vec3, Vec3),
  parts : Array[Part],
  tight~ : Bool = false,
) -> (On, On)? raise Refusal {
  guard face_at(parts, pair.0, tight~) is Some(a) &&
    face_at(parts, pair.1, tight~) is Some(b) else {
    return None
  }
  Some((a, b))
}

///|
/// The two points naming the inside corner of one part at an edge picked at `q`.
fn corner_at_edge(q : Vec3, parts : Array[Part]) -> (Vec3, Vec3)? raise Refusal {
  for part in parts {
    if part.beyond(q, 0.5) {
      continue
    }
    let mut near : (Double, Array[Int32])? = None
    for e in part.edges() {
      if e.0.length() == 2 &&
        on_chain(q, e.1) is Some((d, _)) &&
        (near is None || (near is Some(n) && d < n.0)) {
        near = Some((d, e.0))
      }
    }
    guard near is Some((d, [f, g])) && d <= 0.5 else { continue }
    guard part.on(f, q, 0.05) is Some((_, nf)) &&
      part.on(g, q, 0.05) is Some((_, ng)) &&
      across(ng, nf) is Some(along_f) &&
      across(nf, ng) is Some(along_g) else {
      continue
    }
    if part.on(f, q + along_f.scale(OFF_JOINT), 0.05) is Some((a, _)) &&
      part.on(g, q + along_g.scale(OFF_JOINT), 0.05) is Some((b, _)) {
      return Some((a, b))
    }
  }
  None
}

///|
/// The face of another part that makes a corner with a face near a point on it: how far it is, a
/// point on it just off the joint, and its normal.
fn face_beside(
  part : Int32,
  face : Int32,
  at : Vec3,
  parts : Array[Part],
) -> (Double, Vec3, Vec3)? raise Refusal {
  let n = parts[part].normal(face, at)
  let mut best : (Double, Vec3, Vec3)? = None
  for o, other in parts {
    if o == part || other.beyond(at, NEIGHBOUR_REACH) {
      continue
    }
    let near = []
    for f, d in other.distances(at) {
      if d <= NEIGHBOUR_REACH {
        near.push((f, d))
      }
    }
    near.sort_by((a, b) => a.1.compare(b.1))
    for one in near {
      let f = one.0
      guard other.on(f, at, NEIGHBOUR_REACH) is Some((v, m)) else { continue }
      // not one lying flat against the picked face, nor one behind it
      if dot(n, m).abs() > 0.9 || dot(v - at, n) < -TOUCH {
        continue
      }
      let d = length(v - at)
      if best is None || (best is Some(b) && d < b.0) {
        let off = v + n.scale(OFF_JOINT)
        best = Some(
          (d, other.nearest(f, off, 2.0 * OFF_JOINT).unwrap_or(off), m),
        )
      }
      break
    }
  }
  best
}

///|
/// The points naming the joint at an edge picked where two parts meet: on the face of the edge's
/// part that stands off the other one, and on the other one's face; and how far off that one is.
fn edge_between(
  p : Picked,
  q : Vec3,
  parts : Array[Part],
) -> ((Vec3, Vec3), Double)? raise Refusal {
  let part = parts[p.part]
  let mut best : (Double, Int32, Vec3, Vec3)? = None
  for f in part.edges()[p.index].0 {
    if face_beside(p.part, f, q, parts) is Some((d, other, m)) &&
      (best is None || (best is Some(b) && d < b.0)) {
      best = Some((d, f, other, m))
    }
  }
  guard best is Some((off, wall, other, m)) else { return None }
  let up = q + m.scale(OFF_JOINT)
  Some(((part.nearest(wall, up, 2.0 * OFF_JOINT).unwrap_or(up), other), off))
}

///|
/// A point of an edge between its ends.
fn middle_of(points : Array[Vec3]) -> Vec3 {
  match points {
    [a, b] => (a + b).scale(0.5)
    points => points[points.length() / 2]
  }
}

///|
/// Whether two picked faces of one part share an edge that is an inside corner halfway along it.
fn meet_halfway(
  a : Picked,
  b : Picked,
  parts : Array[Part],
) -> Bool raise Refusal {
  if a.part != b.part || a.index == b.index {
    return false
  }
  for e in parts[a.part].edges() {
    if e.0.contains(a.index) &&
      e.0.contains(b.index) &&
      !e.1.is_empty() &&
      corner_at_edge(middle_of(e.1), parts) is Some(_) {
      return true
    }
  }
  false
}

///|
/// Whether two picked faces make an inside corner: of one part, they share an edge that is one,
/// asked where the original asks, which on a straight edge is its end, where other edges are as
/// near; of two, an edge of one lies on the other.
fn faces_meet(
  a : Picked,
  b : Picked,
  parts : Array[Part],
) -> Bool raise Refusal {
  if a.part == b.part {
    if a.index == b.index {
      return false
    }
    for e in parts[a.part].edges() {
      if e.0.contains(a.index) &&
        e.0.contains(b.index) &&
        !e.1.is_empty() &&
        corner_at_edge(e.1[e.1.length() / 2], parts) is Some(_) {
        return true
      }
    }
    return false
  }
  let lies = (x : Picked, y : Picked) => {
    for e in parts[x.part].edges() {
      if e.0.contains(x.index) && !e.1.is_empty() {
        let mut all = true
        for v in e.1 {
          if parts[y.part].nearest(y.index, v, TOUCH) is None {
            all = false
            break
          }
        }
        if all {
          return true
        }
      }
    }
    false
  }
  let (lo, hi) = parts[a.part].bounds()
  let (lo2, hi2) = parts[b.part].bounds()
  if lo.x > hi2.x + TOUCH ||
    lo2.x > hi.x + TOUCH ||
    lo.y > hi2.y + TOUCH ||
    lo2.y > hi.y + TOUCH ||
    lo.z > hi2.z + TOUCH ||
    lo2.z > hi.z + TOUCH {
    return false
  }
  lies(a, b) || lies(b, a)
}

///|
/// How many corners halfway along an edge between two of the picked faces get no bead.
fn corners_left(
  line : Array[Picked],
  joints : Array[Joint],
  parts : Array[Part],
) -> Int32 raise Refusal {
  let faces = line.filter(p => !p.edge && p.at is Some(_))
  let seen = joints.filter_map(joint => on_both(joint.pair, parts).map(key_of))
  let mut count = 0
  for i, a in faces {
    for j in (i + 1)..<faces.length() {
      let b = faces[j]
      let key = ordered((a.part, a.index), (b.part, b.index))
      if !seen.contains(key) && meet_halfway(a, b, parts) {
        seen.push(key)
        count += 1
      }
    }
  }
  count
}

///|
/// Whether an edge at `q` has its part standing in on both sides, as in a corner.
fn inward_edge(q : Vec3, parts : Array[Part]) -> Bool raise Refusal {
  for part in parts {
    if part.beyond(q, TOUCH) {
      continue
    }
    for e in part.edges() {
      guard e.0 is [f, g] && on_chain(q, e.1) is Some((d, at)) && d <= TOUCH else {
        continue
      }
      if !part.flat(f) || !part.flat(g) {
        return true
      }
      let (nf, ng) = (part.normal(f, at), part.normal(g, at))
      guard across(ng, nf) is Some(into) else { return true }
      if part.distances(at + into.scale(STEP_OFF))[f] <= 0.1 * STEP_OFF {
        return true
      }
    }
  }
  false
}

///|
/// The joints a fillet's picks name, each once, how many picks name none, and how many joints
/// are only found halfway along their edge.
fn joints_of(
  line : Array[Picked],
  parts : Array[Part],
) -> (Array[Joint], Int32, Int32) raise Refusal {
  let joints : Array[Joint] = []
  let seen : Array[((Int32, Int32), (Int32, Int32))] = []
  let mut dropped = 0
  let mut halfway = 0
  let add = (joint : Joint) => {
    if on_both(joint.pair, parts) is Some(on) {
      let key = key_of(on)
      if seen.contains(key) {
        return
      }
      seen.push(key)
    }
    joints.push(joint)
  }
  for p in line {
    if !p.edge {
      continue
    }
    guard p.at is Some(q) else {
      dropped += 1
      continue
    }
    match corner_at_edge(q, parts) {
      Some(pair) => add({ pair, named: Corner, })
      None =>
        match edge_between(p, q, parts) {
          Some((pair, off)) =>
            add({ pair, named: if off > TOUCH { Beside } else { Faces }, })
          None => {
            if inward_edge(q, parts) {
              uncovered("a fillet along this edge")
            }
            joints.push({ pair: (q, q), named: Lone, })
          }
        }
    }
  }
  let faces = line.filter(p => !p.edge && p.at is Some(_))
  let used = Array::make(faces.length(), false)
  let asked : Map[((Int32, Int32), (Int32, Int32)), Bool] = Map([])
  for i, a in faces {
    for j in (i + 1)..<faces.length() {
      let b = faces[j]
      let key = ordered((a.part, a.index), (b.part, b.index))
      match asked.get(key) {
        Some(meet) => {
          used[i] = used[i] || meet
          used[j] = used[j] || meet
        }
        None => {
          let meet = faces_meet(a, b, parts)
          asked[key] = meet
          if meet {
            used[i] = true
            used[j] = true
            if a.at is Some(p) && b.at is Some(q) {
              add({ pair: (p, q), named: Faces, })
            }
          }
        }
      }
    }
  }
  let one_part = faces.all(p => p.part == faces[0].part)
  let left = []
  for i, one in faces {
    if !used[i] {
      left.push(one)
    }
  }
  match left {
    [{ part: a, at: Some(p), .. }, { part: b, at: Some(q), .. }] if a != b =>
      joints.push({ pair: (p, q), named: Faces, })
    _ =>
      for one in left {
        guard one.at is Some(at) else { continue }
        match face_beside(one.part, one.index, at, parts) {
          Some((_, other, _)) => add({ pair: (at, other), named: Faces, })
          None => {
            let before = joints.length()
            let mut meets = false
            for other in faces {
              // faces of two parts are picked for the corners between them
              if one_part &&
                other.at is Some(to) &&
                meet_halfway(one, other, parts) {
                meets = true
                add({ pair: (at, to), named: Faces, })
              }
            }
            if meets {
              halfway += joints.length() - before
              continue
            }
            if !parts[one.part].flat(one.index) {
              uncovered("a weld on a curved face")
            }
            dropped += 1
          }
        }
      }
  }
  (joints, dropped, halfway)
}

///|
fn ordered(
  a : (Int32, Int32),
  b : (Int32, Int32),
) -> ((Int32, Int32), (Int32, Int32)) {
  if a.0 < b.0 || (a.0 == b.0 && a.1 <= b.1) {
    (a, b)
  } else {
    (b, a)
  }
}

///|
fn key_of(on : (On, On)) -> ((Int32, Int32), (Int32, Int32)) {
  ordered((on.0.part, on.0.face), (on.1.part, on.1.face))
}

///|
/// Whether the wall of a joint is thinner elsewhere along it than where it was picked, by a step
/// and not a slope: how far through it is there, and how thick elsewhere.
fn thicker_here(
  joint : Joint,
  far : Joint,
  parts : Array[Part],
) -> (Double, Double)? raise Refusal {
  guard on_both(joint.pair, parts) is Some((a, b)) &&
    unit(cross(a.normal, b.normal)) is Some(along) else {
    return None
  }
  // the wall is the one gone straight through
  let (at, wall, behind) = if dot(
      unit(far.pair.0 - joint.pair.0).unwrap_or(along),
      a.normal,
    ) <
    -0.999 {
    (joint.pair.0, a, far.pair.0)
  } else {
    (joint.pair.1, b, far.pair.1)
  }
  let body = parts[wall.part]
  let into = -wall.normal
  let through = dot(behind - at, into)
  guard body.face_within(behind, 0.05) is Some(back) else { return None }
  let (from, to) = reach_along(body, wall.face, at, along)
  let mut thin = through
  for k in 0..<16 {
    let t = from + (to - from) * (k.to_double() + 0.5) / 16.0
    let p = at + along.scale(t)
    if body.nearest(wall.face, p, STEP_OFF) is None {
      continue
    }
    if body
      .hits(p + into.scale(0.01), into)
      .iter()
      .find_first(h => h.distance > 0.01)
      is Some(hit) &&
      hit.face != back &&
      dot(body.normal(hit.face, hit.point), into) > 0.999 {
      thin = thin.min(hit.distance + 0.01)
    }
  }
  if thin < through - TOUCH {
    Some((through, thin))
  } else {
    None
  }
}

///|
/// How far off a curved face the point behind the standing part may lie.
const FAR_SNAP = 2.0

///|
/// The same joint behind the part that stands on the other: `None` where there is no corner.
fn far_side(joint : Joint, parts : Array[Part]) -> Joint? raise Refusal {
  guard on_both(joint.pair, parts) is Some((a, b)) else { return None }
  if bar_other_side(joint, parts) is Some(far) {
    return Some(far)
  }
  let (p, q) = joint.pair
  for turn in [((p, a), (q, b)), ((q, b), (p, a))] {
    let ((wall_at, wall), (base_at, base)) = turn
    let into = -wall.normal
    let body = parts[wall.part]
    let hit = body
      .hits(wall_at + into.scale(0.01), into)
      .iter()
      .find_first(h => h.distance > 0.01)
    guard hit is Some(hit) &&
      body.on(hit.face, hit.point, 0.05) is Some((h, out)) else {
      continue
    }
    if dot(out, into) < 0.3 {
      continue
    }
    let off = h + out.scale(OFF_JOINT)
    let m = base.normal
    let foot = off - m.scale(dot(off - base_at, m))
    let below = parts[base.part]
    let near = match below.face_within(foot, 0.05) {
      Some(f) => below.on(f, foot, 0.1)
      None => None
    }
    // a curved face runs on behind the standing part off its tangent plane
    let near = if near is None && !below.flat(base.face) {
      below.on(base.face, foot, FAR_SNAP)
    } else {
      near
    }
    guard near is Some((foot, _)) else { continue }
    let pair = if turn.0.0 == p && wall.part == a.part && wall.face == a.face {
      (h, foot)
    } else {
      (foot, h)
    }
    return Some({ pair, named: Faces, })
  }
  None
}
