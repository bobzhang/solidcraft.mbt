// Two occurrences that several joints lock together solve as one rigid joint. Ported from
// `crates/doc/src/joints_rigid_pairs.rs`.

///|
priv struct Collapsed {
  /// The design's joints with each locked pair's replaced by one rigid joint.
  assembly : Assembly
  /// For each rigid joint made, the pair's own joints.
  members : Map[UInt64, Array[Joint]]
  /// The values their own solve moved.
  values : Values
}

///|
/// The locked pairs as one rigid joint each, `None` when there is none.
fn collapse(
  finder : Finder,
  assembly : Assembly,
  held : Held,
  also_taken : Array[Joint],
) -> Collapsed? {
  let by_pair : @sorted_map.SortedMap[(UInt64, UInt64), Array[Joint]] = SortedMap([],
  )
  for j in assembly.joints {
    let (a, b) = (j.a.occurrence, j.b.occurrence)
    if !j.suppressed && a != b {
      let pair = if a < b { (a, b) } else { (b, a) }
      by_pair.get_or_init(pair, () => []).push(j)
    }
  }
  if by_pair.values().all(joints => joints.length() < 2) {
    return None
  }
  let setting = finder.setting
  let busy : Ids = SortedSet([])
  for l in assembly.links {
    busy.insert(l.a)
    busy.insert(l.b)
  }
  for v, _ in held {
    busy.insert(v.0)
  }
  let base = assembly.joint_values()
  let taken : Ids = SortedSet([])
  for j in [..assembly.joints, ..also_taken] {
    taken.insert(j.id)
  }
  let mut next = @uint64.MAX_VALUE
  let made = []
  let replaced : Ids = SortedSet([])
  let members = Map([])
  let values : Values = SortedMap([])
  let follows = (o : UInt64) => {
    setting.copies.contains(o) || setting.images.contains(o)
  }
  for pair, joints in by_pair {
    let (a, b) = pair
    if joints.length() < 2 || follows(a) || follows(b) {
      continue
    }
    // Each joint takes away at most the six ways less its own values.
    let mut taken_away = 0
    for j in joints {
      taken_away += 6 - j.kind.count()
    }
    if taken_away < 6 ||
      joints.iter().any(j => busy.contains(j.id) || !setting.resolvable(j)) {
      continue
    }
    guard solve_pair(finder, base, a, b, joints) is Some((relative, moved)) else {
      continue
    }
    while taken.contains(next) {
      next -= 1
    }
    taken.insert(next)
    made.push(
      Joint::holding(next, joints.map(j => j.name).join(" + "), a, relative, b),
    )
    members[next] = joints
    for j in joints {
      replaced.insert(j.id)
    }
    for id, q in moved {
      values[id] = q
    }
  }
  if made.is_empty() {
    return None
  }
  let joints = assembly.joints.filter(j => !replaced.contains(j.id))
  joints.append(made)
  Some({ assembly: { ..assembly, joints, }, members, values, })
}

///|
/// Whether a solve takes the joint as it is, and neither side is a plane or an axis.
fn Setting::resolvable(self : Setting, j : Joint) -> Bool {
  if !(in_range(j.offset_x) && in_range(j.offset_y)) ||
    j.a.snap.is_datum() ||
    j.b.snap.is_datum() {
    return false
  }
  if j.exprs.is_empty() {
    return true
  }
  try {
    ignore(self.expressed(j))
    ignore(self.expressed_limits(j))
    true
  } catch {
    _ => false
  }
}

///|
/// The pair's joints solved alone, A held where it is: where B is in A's coordinates and the
/// values that moved. `None` when the joints disagree or leave B free.
fn solve_pair(
  finder : Finder,
  base : Values,
  a : UInt64,
  b : UInt64,
  joints : Array[Joint],
) -> (Mat, Values)? {
  let first = joints[0]
  let tree : Tree = {
    joints: SortedMap([]),
    frames: SortedMap([]),
    fixed: SortedMap([(a, Mat::identity())]),
    parent: SortedMap([
      (b, { from: a, joint: first.id, from_a: first.a.occurrence == a, }),
    ]),
    order: [b],
  }
  let vals : Values = SortedMap([])
  for j in joints {
    let frames = finder.frames(j) catch { _ => return None }
    tree.joints[j.id] = j
    tree.frames[j.id] = frames
    vals[j.id] = base.get(j.id).unwrap_or([]).copy()
  }
  let closing = joints[1:].map(j => j.id)
  let assembly = { ..Assembly::empty(), joints, }
  let nothing : Values = SortedMap([])
  // Where B is, when every joint meets there.
  let met = () => {
    let placed = tree.place(vals)
    for id in closing {
      guard tree.joints.get(id) is Some(j) &&
        tree.frames.get(id) is Some(frames) &&
        placed.get(j.a.occurrence) is Some(ta) &&
        placed.get(j.b.occurrence) is Some(tb) &&
        tree.step(id, true, ta, vals) is Some(want) else {
        return None
      }
      let (dt, da) = mismatch(want.times(frames.b), tb.times(frames.b))
      if !(dt <= CONFLICT_MM && da <= CONFLICT_RAD) {
        return None
      }
    }
    placed.get(b)
  }
  let locked = () => {
    match pair_freedom(tree, a, joints, vals) {
      Some(free) => free == 0
      None => {
        let dof : @sorted_map.SortedMap[UInt64, Int32] = SortedMap([
          (a, 0),
          (b, first.kind.count()),
        ])
        ignore(tree.loop_dof(closing, assembly, vals, dof))
        dof.get(b) == Some(0)
      }
    }
  }
  if joints.all(j => j.kind is Rigid) {
    return match met() {
      Some(relative) => Some((relative, nothing))
      None => None
    }
  }
  if met() is Some(relative) {
    return if locked() { Some((relative, nothing)) } else { None }
  }
  let closed = tree.close_loops(closing, assembly, nothing_held(), vals)
  if !closed.stuck.is_empty() {
    return None
  }
  match met() {
    Some(relative) if locked() => Some((relative, closed.moved))
    _ => None
  }
}

///|
/// A small motion: a turn, then a shift.
type Motion = FixedArray[Double]

///|
fn length(v : Motion) -> Double {
  let mut sum = -0.0
  for x in v {
    sum += x * x
  }
  sum.sqrt()
}

///|
/// `v` less its parts along `basis`, made unit, and how much of it was left.
fn square_to(basis : Array[Motion], v : Motion) -> (Motion, Double)? {
  let n0 = length(v)
  if !@values.is_finite(n0) || n0 < 1.0e-12 {
    return None
  }
  let r = v.copy()
  for e in basis {
    let mut d = -0.0
    for i in 0..<6 {
      d += r[i] * e[i]
    }
    for i in 0..<6 {
      r[i] -= d * e[i]
    }
  }
  let n = length(r)
  if n > 0.0 {
    Some((r.map(x => x / n), n / n0))
  } else {
    None
  }
}

///|
/// Adds `v` to `basis` when it is plainly new; false when it is too close to call.
fn add_motion(basis : Array[Motion], v : Motion) -> Bool {
  match square_to(basis, v) {
    Some((e, left)) if left > 1.0e-3 => {
      basis.push(e)
      true
    }
    Some((_, left)) => left <= 1.0e-7
    None => true
  }
}

///|
/// How many ways B can move against A, `None` when the count can't be sure.
fn pair_freedom(
  tree : Tree,
  a : UInt64,
  joints : Array[Joint],
  vals : Values,
) -> Int32? {
  let nudge = 1.0e-5
  let mut far = 0.0
  for _, f in tree.frames {
    for m in [f.a, f.b] {
      let o = m.axis(3)
      far = fmax(far, (o.x * o.x + o.y * o.y + o.z * o.z).sqrt())
    }
  }
  let size = 1.0 + far
  let forbidden = []
  for j in joints {
    let from_a = j.a.occurrence == a
    let n = j.kind.count()
    let now = vals.get(j.id).unwrap_or([])
    let q = Array::makei(n, i => now.get(i).unwrap_or(0.0))
    let place = (i : Int32, by : Double) => {
      let q = q.copy()
      q[i] += by
      tree.step(j.id, from_a, Mat::identity(), SortedMap([(j.id, q)]))
    }
    let basis = []
    for i in 0..<n {
      guard place(i, nudge) is Some(up) &&
        place(i, -nudge) is Some(down) &&
        down.inverse() is Some(back) else {
        return None
      }
      let m = up.times(back)
      let s = 1.0 / (2.0 * nudge)
      let motion : Motion = [
        (m.at(1, 2) - m.at(2, 1)) * 0.5 * s,
        (m.at(2, 0) - m.at(0, 2)) * 0.5 * s,
        (m.at(0, 1) - m.at(1, 0)) * 0.5 * s,
        m.at(3, 0) * s / size,
        m.at(3, 1) * s / size,
        m.at(3, 2) * s / size,
      ]
      if !add_motion(basis, motion) {
        return None
      }
    }
    // Fewer motions than values: the joint's angles lock at this pose.
    if basis.length() < n {
      return None
    }
    for k in 0..<6 {
      let unit = FixedArray::makei(6, i => if i == k { 1.0 } else { 0.0 })
      if square_to(basis, unit) is Some((e, left)) && left > 0.1 {
        basis.push(e)
        if !add_motion(forbidden, e) {
          return None
        }
      }
    }
    if basis.length() != 6 {
      return None
    }
  }
  Some(6 - forbidden.length())
}

///|
/// What the solve says of a rigid joint made here, said of the pair's own joints.
fn Collapsed::fold(self : Collapsed, sol : Solution) -> Solution {
  let own = (reports : Array[Report]) => {
    let out = []
    for r in reports {
      match self.members.get(r.joint) {
        Some(members) =>
          for j in members {
            out.push(j.report(r.why))
          }
        None => out.push(r)
      }
    }
    out
  }
  for id, q in self.values {
    if !sol.values.contains(id) {
      sol.values[id] = q
    }
  }
  let loops = []
  for l in sol.loops {
    let joints = []
    for named in l.joints {
      match self.members.get(named.0) {
        Some(members) =>
          for j in members {
            joints.push((j.id, j.name))
          }
        None => joints.push(named)
      }
    }
    match self.members.get(l.joint) {
      Some(members) =>
        for j in members {
          loops.push({ ..l, joint: j.id, joints, })
        }
      None => loops.push({ ..l, joints, })
    }
  }
  { ..sol, conflicts: own(sol.conflicts), errors: own(sol.errors), loops, }
}
