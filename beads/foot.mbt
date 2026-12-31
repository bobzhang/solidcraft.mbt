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
/// A fillet all around a part standing on a foot, one bead closed round its corners.
fn all_around(
  s : @weld.Settings,
  line : Array[Picked],
  parts : Array[Part],
) -> Making raise Refusal {
  guard around(joints_of(line, parts).0, parts) is Some(joints) else {
    uncovered("a weld all around this part")
  }
  if s.both_sides || s.side == "other" {
    uncovered("a weld all around on the inside")
  }
  let made = one_side(s, line, parts, false, around=joints) catch {
    // too large for a side: at the size that fits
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
      let made = one_side({ ..s, size, }, line, parts, false, around=joints) catch {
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
    Refused(why) => uncovered("a weld all around this part (\{why})")
    e => raise e
  }
  if made.notices.any(n => n is PicksSkipped(_)) {
    uncovered("a weld all around a foot with sides that have no corner")
  }
  made
}
