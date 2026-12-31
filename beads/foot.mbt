// The joints all around a part standing on another. Ported from `around_picks` and `foot_loop` in
// `crates/feature-weld/src/weld_build.rs`.

///|
/// The two faces a joint lies between, whichever is named first.
fn faces_of(
  joint : Joint,
  parts : Array[Part],
) -> ((Int32, Int32), (Int32, Int32))? raise Refusal {
  guard on_both(joint.pair, parts) is Some((a, b)) else { return None }
  let (p, q) = ((a.part, a.face), (b.part, b.face))
  Some(if q < p { (q, p) } else { (p, q) })
}

///|
/// The joints at every edge of the foot the joint picked lies on, not of a tube's inside; `None`
/// where there is no such foot, or an edge of it has no joint.
fn foot_loop(joint : Joint, parts : Array[Part]) -> Array[Joint]? raise Refusal {
  guard on_both(joint.pair, parts) is Some((a, b)) else { return None }
  for pair in [(a, b), (b, a)] {
    let (wall, floor) = pair
    let part = parts[wall.part]
    let m = floor.normal
    let edges = part.edges()
    let mut foot = -1
    for e in edges {
      if !e.0.contains(wall.face) {
        continue
      }
      for f in e.0 {
        if f != wall.face &&
          part.plane(f) is Some(at) &&
          dot(at.normal, m) < -0.999 {
          foot = f
          break
        }
      }
      if foot >= 0 {
        break
      }
    }
    if foot < 0 {
      continue
    }
    // each edge of the foot: the side it meets, its ends, its middle
    let sides : Array[(Int32, Array[Vec3], Vec3)] = []
    for e in edges {
      let (faces, points) = e
      if faces.length() != 2 || points.length() < 2 || !faces.contains(foot) {
        continue
      }
      guard faces.iter().find_first(f => f != foot) is Some(side) else {
        continue
      }
      let (from, to) = (points[0], points[points.length() - 1])
      let middle = if points.length() == 2 {
        (from + to).scale(0.5)
      } else {
        points[points.length() / 2]
      }
      sides.push((side, [from, to], middle))
    }
    guard sides.search_by(s => s.0 == wall.face) is Some(start) else {
      continue
    }
    let same = (p : Vec3, q : Vec3) => dot(p - q, p - q) < 1.0e-6
    let chain = [start]
    let mut i = 0
    while i < chain.length() {
      let ends = sides[chain[i]].1
      for j, s in sides {
        if !chain.contains(j) && s.1.any(p => ends.any(q => same(p, q))) {
          chain.push(j)
        }
      }
      i += 1
    }
    let closed = chain.length() >= 3 ||
      (chain is [i, j] && sides[i].1.all(p => sides[j].1.any(q => same(p, q))))
    if !closed {
      continue
    }
    let joints = []
    for k in chain {
      guard side_joint(parts, wall.part, sides[k].0, sides[k].2, m)
        is Some(joint) else {
        return None
      }
      joints.push(joint)
    }
    return Some(joints)
  }
  None
}

///|
/// The joint at an edge of a part's foot, from its middle and the floor's normal `m`; `None` where
/// no other part lies beside it.
fn side_joint(
  parts : Array[Part],
  part : Int32,
  side : Int32,
  middle : Vec3,
  m : Vec3,
) -> Joint? raise Refusal {
  guard parts[part].on(side, middle, 0.05) is Some((_, n)) &&
    across(m, n) is Some(up) &&
    parts[part].on(side, middle + up.scale(OFF_JOINT), 0.05) is Some((p, _)) &&
    across(n, m) is Some(out) else {
    return None
  }
  let q = middle + out.scale(OFF_JOINT)
  guard face_at(parts, q) is Some(on) && on.part != part else { return None }
  Some({ pair: (p, q), named: Faces, })
}

///|
/// The joints all around for the joints picked, each once; `None` where none runs round a foot.
fn around(
  joints : Array[Joint],
  parts : Array[Part],
) -> Array[Joint]? raise Refusal {
  let seen = []
  let out = []
  let mut round = false
  for joint in joints {
    let foot = foot_loop(joint, parts)
    round = round || foot is Some(_)
    for one in foot.unwrap_or([joint]) {
      match faces_of(one, parts) {
        Some(key) => {
          if seen.contains(key) {
            continue
          }
          seen.push(key)
        }
        None => ()
      }
      out.push(one)
    }
  }
  if round {
    Some(out)
  } else {
    None
  }
}

///|
/// A fillet all around: one bead closed round a foot's corners, or a bead along each side of a foot
/// that can't have one.
fn all_around(
  s : @weld.Settings,
  line : Array[Picked],
  parts : Array[Part],
) -> Making raise Refusal {
  let joints = joints_of(line, parts).0
  guard around(joints, parts) is Some(foot) else {
    return each_side(s, line, joints, parts, None)
  }
  let inside = s.both_sides || s.side == "other"
  let far = () => {
    if !has_inside(foot, parts) {
      picks_refused(NO_INSIDE)
    }
    one_side(s, line, parts, true, around=foot)
  }
  if inside && !s.both_sides {
    return far()
  }
  let made = wrapped_round(s, line, parts, foot) catch {
    Refused(_) | TooLarge(..) as e if !inside =>
      return each_side(s, line, joints, parts, Some(e.message()))
    e => raise e
  }
  if made.notices.any(n => n is PicksSkipped(_)) {
    uncovered("a weld all around a foot with sides that have no corner")
  }
  if inside {
    add_other_side(made, far, false)
  }
  made
}

///|
const NO_INSIDE = "this part has no inside to weld (a solid bar or a single wall): pick the arrow side"

///|
/// How many short rays round a joint's root look for the free space there, and how long they are.
const SECTOR_RAYS = 72

///|
const SECTOR_REACH = 0.25

///|
/// Whether the space behind the wall of every joint is enclosed, a tube's: from the root behind the
/// wall it runs along one part into the other across a hollow, along the same part at every joint.
fn has_inside(joints : Array[Joint], parts : Array[Part]) -> Bool raise Refusal {
  let mut carried = None
  for joint in joints {
    guard far_side(joint, parts) is Some(far) &&
      on_both(far.pair, parts) is Some((a, b)) &&
      free_sector(far.pair, a.normal, b.normal, parts) is Some(sector) else {
      return false
    }
    let runs_into = (wall : Int32, along : Vec3) => {
      parts[wall].hits(sector.at, along).any(h => h.distance > SECTOR_REACH)
    }
    let floor = if runs_into(sector.last.0, sector.first.1) {
      sector.first.0
    } else if runs_into(sector.first.0, sector.last.1) {
      sector.last.0
    } else {
      return false
    }
    if carried is Some(on) && on != floor {
      return false
    }
    carried = Some(floor)
  }
  !joints.is_empty()
}

///|
/// The free space round a joint's root: a point in its middle, and at either side of it the part
/// there and the ray beside that part.
priv struct Sector {
  at : Vec3
  first : (Int32, Vec3)
  last : (Int32, Vec3)
}

///|
fn free_sector(
  pair : (Vec3, Vec3),
  na : Vec3,
  nb : Vec3,
  parts : Array[Part],
) -> Sector? raise Refusal {
  let t = cross(na, nb)
  if length(t) < @det.sin(5.0 * PI / 180.0) {
    return None
  }
  guard unit(t) is Some(t) && unit(nb - na.scale(dot(na, nb))) is Some(u) else {
    return None
  }
  let slope = dot(u, nb)
  if slope.abs() < 1.0e-6 {
    return None
  }
  let root = pair.0 + u.scale(dot(pair.1 - pair.0, nb) / slope)
  let v = cross(t, u)
  let rays = Array::makei(SECTOR_RAYS, k => {
    let angle = 2.0 * PI * k.to_double() / SECTOR_RAYS.to_double()
    u.scale(@det.cos(angle)) + v.scale(@det.sin(angle))
  })
  // the part that holds each ray's end, on its surface or in it
  let held : Array[Int32?] = []
  for ray in rays {
    let p = root + ray.scale(SECTOR_REACH)
    let mut by = None
    for i, part in parts {
      if !part.beyond(p, 1.0e-6) &&
        (part.face_within(p, 1.0e-6) is Some(_) || part.inside(p)) {
        by = Some(i)
        break
      }
    }
    held.push(by)
  }
  guard held.search_by(h => h is Some(_)) is Some(start) else { return None }
  let at = (step : Int32) => (start + step) % SECTOR_RAYS
  let mut run : (Int32, Int32)? = None
  for step in 1..<=SECTOR_RAYS {
    match (held[at(step - 1)], held[at(step)], run) {
      (Some(_), None, Some(_)) => return None
      (Some(_), None, None) => run = Some((step, step))
      (None, None, Some((from, _))) => run = Some((from, step))
      _ => ()
    }
  }
  guard run is Some((from, to)) &&
    held[at(from - 1)] is Some(first) &&
    held[at(to + 1)] is Some(last) else {
    return None
  }
  Some({
    at: root + rays[at((from + to) / 2)].scale(SECTOR_REACH),
    first: (first, rays[at(from)]),
    last: (last, rays[at(to)]),
  })
}

///|
/// One bead round the whole foot, at the size that fits where the one asked is too large for a side.
fn wrapped_round(
  s : @weld.Settings,
  line : Array[Picked],
  parts : Array[Part],
  foot : Array[Joint],
) -> Making raise Refusal {
  one_side(s, line, parts, false, around=foot) catch {
    TooLarge(key~, asked~, fits~) as large => {
      if !(fits > 0.0 && fits < asked) {
        raise large
      }
      let size = s.size.copy()
      size[key] = fits
      if key == "z" {
        for k in ["z1", "z2"] {
          if size.contains(k) {
            size[k] = fits
          }
        }
      }
      let made = one_side({ ..s, size, }, line, parts, false, around=foot) catch {
        NotCovered(_) as e => raise e
        _ => raise large
      }
      let share = fits / asked
      match made.notices.search_by(n => n is SizeReduced(_)) {
        Some(i) if made.notices[i] is SizeReduced(k) =>
          made.notices[i] = SizeReduced(k * share)
        _ => made.notices.push(SizeReduced(share))
      }
      made
    }
    e => raise e
  }
}

///|
/// A fillet asked all around where no single bead goes round (`why`, or a foot whose loop doesn't
/// close when that is `None`): the joints picked, the corner behind them where it is free, and a bead
/// on every other side of the foot that has a corner.
fn each_side(
  s : @weld.Settings,
  line : Array[Picked],
  joints : Array[Joint],
  parts : Array[Part],
  why : String?,
) -> Making raise Refusal {
  for joint in joints {
    guard on_both(joint.pair, parts) is Some((a, b)) else { continue }
    if !parts[a.part].flat(a.face) || !parts[b.part].flat(b.face) {
      uncovered("a weld all around a round part")
    }
  }
  let size = size_of(s)
  if in_passes(s, size) {
    uncovered("a weld in passes all around this part")
  }
  let made = if s.both_sides {
    let made = one_side(s, line, parts, false)
    add_other_side(made, () => one_side(s, line, parts, true), false)
    // both corners are laid, and no more is looked for
    return made
  } else {
    one_side(s, line, parts, s.side == "other")
  }
  if why is Some(why) {
    made.notices.push(AroundNotBuilt(why))
  }
  let picked_only = made.beads.length()
  if far_side_is_free(joints, parts) {
    let far = Some(one_side(s, line, parts, s.side != "other")) catch {
      NotCovered(_) as e => raise e
      _ => None
    }
    if far is Some(far) {
      add_other_side(made, () => far, false)
    }
  }
  if why is Some(_) {
    return made
  }
  let told = other_feet(s, joints, parts, size, made, picked_only)
  made.notices.push(AroundEndsFlush)
  if !told && made.beads.length() == picked_only {
    made.notices.push(
      AroundNotBuilt(
        "the faces along the picked joint do not meet round a loop (a gap or a notch where they turn)",
      ),
    )
  }
  made
}

///|
/// Adds a bead on every side of the foot that has none yet. Whether sides were left without, and told.
fn other_feet(
  s : @weld.Settings,
  joints : Array[Joint],
  parts : Array[Part],
  size : Size,
  made : Making,
  picked_only : Int32,
) -> Bool raise Refusal {
  let seen = []
  for joint in joints {
    if faces_of(joint, parts) is Some(key) {
      seen.push(key)
    }
  }
  if made.beads.length() > picked_only {
    for joint in joints {
      if far_side(joint, parts) is Some(far) &&
        faces_of(far, parts) is Some(key) {
        seen.push(key)
      }
    }
  }
  let sides = match joints {
    [first, ..] => foot_sides(first, parts, size.largest())
    [] => []
  }
  let mut flush = 0
  let mut misfit = 0
  let run_out = if s.blend_toes {
    Some(s.overlap.unwrap_or(BLEND_OVERLAP))
  } else {
    None
  }
  for side in sides {
    guard side is Some(joint) else {
      flush += 1
      continue
    }
    guard on_both(joint.pair, parts) is Some((a, b)) &&
      faces_of(joint, parts) is Some(key) else {
      continue
    }
    let middle = (joint.pair.0 + joint.pair.1).scale(0.5)
    if seen.contains(key) || made.beads.any(bead => bead.inside(middle)) {
      continue
    }
    seen.push(key)
    if !parts[a.part].flat(a.face) || !parts[b.part].flat(b.face) {
      uncovered("a weld all around a foot with round sides")
    }
    match straight_corner(joint, parts, size, face_of(s), run_out) {
      Some(c) => made.beads.push(extruded(c.frame, c.region, c.from, c.to))
      None => misfit += 1
    }
  }
  let why = []
  if flush > 0 {
    why.push(
      "\{flush} side(s) stand flush with the other part's edge or over its rounded edge, with no corner for a fillet",
    )
  }
  if misfit > 0 {
    why.push(
      "on \{misfit} side(s) a bead this size does not lie on both faces (a face too short or curved)",
    )
  }
  if !why.is_empty() {
    made.notices.push(AroundNotBuilt(why.join("; ")))
  }
  !why.is_empty()
}

///|
/// Whether every joint has a corner behind its standing part, in the open and not picked itself.
fn far_side_is_free(
  joints : Array[Joint],
  parts : Array[Part],
) -> Bool raise Refusal {
  let named = []
  for joint in joints {
    if faces_of(joint, parts) is Some(key) {
      named.push(key)
    }
  }
  for joint in joints {
    guard far_side(joint, parts) is Some(far) &&
      on_both(far.pair, parts) is Some((a, b)) else {
      return false
    }
    for at in [(far.pair.0, a), (far.pair.1, b)] {
      let (p, on) = at
      if parts[on.part]
        .hits(p + on.normal.scale(0.01), on.normal)
        .any(h => h.distance > 0.01) {
        return false
      }
    }
    guard faces_of(far, parts) is Some(key) else { return false }
    if faces_of(joint, parts) != Some(key) && named.contains(key) {
      return false
    }
  }
  !joints.is_empty()
}

///|
/// Every side of the feet round a joint, each its joint or `None` where it has no corner: the loop of
/// the foot picked, and those of the part's other feet level with it whose ends come within `reach`.
fn foot_sides(
  joint : Joint,
  parts : Array[Part],
  reach : Double,
) -> Array[Joint?] raise Refusal {
  guard on_both(joint.pair, parts) is Some((a, b)) else { return [] }
  for turn in [(a, b, joint.pair.1), (b, a, joint.pair.0)] {
    let (wall, base, floor) = turn
    let part = parts[wall.part]
    let m = base.normal
    let down = (f : Int32) => {
      part.plane(f) is Some(at) && dot(at.normal, m) < -0.999
    }
    // each edge of a foot: the foot, the side it meets, its ends, its middle
    let edges : Array[(Int32, Int32, Array[Vec3], Vec3)] = []
    for e in part.edges() {
      let (faces, points) = e
      if faces.length() != 2 ||
        points.length() < 2 ||
        points.any(p => dot(p - floor, m).abs() > TOUCH) {
        continue
      }
      guard faces.iter().find_first(f => down(f)) is Some(foot) &&
        faces.iter().find_first(f => f != foot && !down(f)) is Some(side) else {
        continue
      }
      let (from, to) = (points[0], points[points.length() - 1])
      let middle = if points.length() == 2 {
        (from + to).scale(0.5)
      } else {
        points[points.length() / 2]
      }
      edges.push((foot, side, [from, to], middle))
    }
    guard edges.search_by(e => e.1 == wall.face) is Some(start) else {
      continue
    }
    let near = (i : Int32, j : Int32, d : Double) => {
      edges[i].2.any(p => edges[j].2.any(q => dot(p - q, p - q) <= d * d))
    }
    let loop_of = (first : Int32) => {
      let chain = [first]
      let mut i = 0
      while i < chain.length() {
        let k = chain[i]
        for j in 0..<edges.length() {
          if edges[j].0 == edges[k].0 &&
            !chain.contains(j) &&
            near(k, j, 1.0e-3) {
            chain.push(j)
          }
        }
        i += 1
      }
      chain
    }
    let taken = loop_of(start)
    let feet = [edges[start].0]
    // a foot found may bring the next one within reach
    let mut j = 0
    while j < edges.length() {
      if !feet.contains(edges[j].0) && taken.any(k => near(k, j, reach)) {
        feet.push(edges[j].0)
        taken.append(loop_of(j))
        j = 0
      } else {
        j += 1
      }
    }
    let sides = []
    for k in taken {
      sides.push(side_joint(parts, wall.part, edges[k].1, edges[k].3, m))
    }
    return sides
  }
  []
}
