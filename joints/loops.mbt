// Joints that close loops, met by moving the values of the joints around them. Ported from
// `crates/doc/src/joints.rs`.

///|
/// Values moved at most in one group of loops, unless the group is solved whole.
const MAX_LOOP_VALUES : Int32 = 64

///|
const MAX_LOOP_VALUES_WHOLE : Int32 = 256

///|
/// Closing joints in one group at most; a larger group is only checked.
const MAX_LOOPS : Int32 = 100

///|
/// Closing joints in one solve at most.
const MAX_CLOSING : Int32 = 5000

///|
/// How often one solve may work out the gaps, before what a held value's travel adds.
const MAX_LOOP_WORK : Int32 = 200000

///|
const TRAVEL_STEPS_PER_WORK : Double = 36.0

///|
const MAX_LOOP_WORK_TRAVEL : Int32 = 16

///|
/// How far a closing joint may be off before it is a conflict.
const CONFLICT_MM : Double = 1.0e-4

///|
const CONFLICT_RAD : Double = 1.0e-6

///|
/// The work one solve has spent on its loops, of what it may spend.
priv struct LoopWork {
  mut spent : Int32
  mut limit : Int32
  mut ran_out : Bool
}

///|
fn LoopWork::left(self : LoopWork) -> Bool {
  self.spent <= self.limit
}

///|
fn LoopWork::spend(self : LoopWork) -> Bool {
  self.spent += 1
  let ok = self.left()
  if !ok {
    self.ran_out = true
  }
  ok
}

///|
/// More work for a path of `steps` steps.
fn LoopWork::allow_travel(self : LoopWork, steps : Double) -> Unit {
  let mut units = 1
  while units < MAX_LOOP_WORK_TRAVEL &&
        steps > (units - 1).to_double() * TRAVEL_STEPS_PER_WORK {
    units += 1
  }
  if MAX_LOOP_WORK * units > self.limit {
    self.limit = MAX_LOOP_WORK * units
  }
}

///|
/// The largest gap that still passes the conflict check, with room to spare.
fn loose_gap(scale : Double) -> Double {
  fmin(CONFLICT_MM, CONFLICT_RAD * scale) / 4.0
}

///|
/// Loops solved together: their closing joints, the joints around them and the values they
/// depend on.
priv struct Group {
  closing : Array[UInt64]
  around : Ids
  touches : Vars
}

///|
fn[K : Compare] add_all(
  into : @sorted_set.SortedSet[K],
  from : @sorted_set.SortedSet[K],
) -> Unit {
  for k in from {
    into.insert(k)
  }
}

///|
fn[K : Compare] apart(
  a : @sorted_set.SortedSet[K],
  b : @sorted_set.SortedSet[K],
) -> Bool {
  !a.iter().any(k => b.contains(k))
}

///|
/// The values that set those of the joints `around` through links, and of them those that no
/// link sets.
fn Tree::link_chains(
  self : Tree,
  assembly : Assembly,
  around : Ids,
  linked : Vars,
) -> (Vars, Array[Var]) {
  let feeds : Vars = SortedSet([])
  let starts = []
  if assembly.links.is_empty() {
    return (feeds, starts)
  }
  let mut frontier : Vars = SortedSet([])
  for id in around {
    if self.joints.get(id) is Some(j) {
      for i in 0..<j.kind.count() {
        frontier.insert((id, i))
      }
    }
  }
  let seen = frontier.copy()
  for _ in 0..<MAX_LINK_PASSES {
    let next : Vars = SortedSet([])
    for l in assembly.links {
      if frontier.contains((l.b, l.ib)) && !seen.contains((l.a, l.ia)) {
        next.insert((l.a, l.ia))
      }
    }
    if next.is_empty() {
      break
    }
    for v in next {
      feeds.insert(v)
      seen.insert(v)
      if !linked.contains(v) &&
        self.joints.get(v.0) is Some(j) &&
        v.1 < j.kind.count() {
        starts.push(v)
      }
    }
    frontier = next
  }
  (feeds, starts)
}

///|
/// The joints around the loop that `id` closes and the values it depends on. `None` for a
/// joint between an occurrence and itself.
fn Tree::one_loop(
  self : Tree,
  id : UInt64,
  assembly : Assembly,
  linked : Vars,
) -> (Ids, Vars)? {
  guard self.joints.get(id) is Some(j) && j.a.occurrence != j.b.occurrence else {
    return None
  }
  let side = (occ : UInt64) => {
    let out : Ids = SortedSet(self.path(occ).1)
    out
  }
  let around = side(j.a.occurrence).symmetric_difference(side(j.b.occurrence))
  around.insert(id)
  let touches = self.link_chains(assembly, around, linked).0
  for id in around {
    if self.joints.get(id) is Some(j) {
      for i in 0..<j.kind.count() {
        touches.insert((id, i))
      }
    }
  }
  Some((around, touches))
}

///|
/// The loops in groups that share values. A group lists its newest loop first, then those of
/// the groups that loop joined, oldest first (`group_loops`).
fn Tree::loop_groups(
  self : Tree,
  closing : Array[UInt64],
  assembly : Assembly,
  linked : Vars,
) -> Array[Group] {
  let loops = []
  for id in closing {
    if self.one_loop(id, assembly, linked) is Some((around, touches)) {
      loops.push((id, around, touches))
    }
  }
  // Each loop's later loop of its group, itself for the newest.
  let up = Array::makei(loops.length(), k => k)
  let newest = (k : Int32) => {
    let mut k = k
    while up[k] != k {
      up[k] = up[up[k]]
      k = up[k]
    }
    k
  }
  let joined : Array[Array[Int32]] = Array::makei(loops.length(), _ => [])
  let first : @sorted_map.SortedMap[(UInt64, Int32), Int32] = SortedMap([])
  for k, l in loops {
    let heads : @sorted_set.SortedSet[Int32] = SortedSet([])
    for v in l.2 {
      match first.get(v) {
        Some(m) => heads.insert(newest(m))
        None => first[v] = k
      }
    }
    for h in heads {
      up[h] = k
      joined[k].push(h)
    }
  }
  let groups = []
  for k in 0..<loops.length() {
    if up[k] != k {
      continue
    }
    let group : Group = {
      closing: [],
      around: SortedSet([]),
      touches: SortedSet([]),
    }
    let stack = [k]
    while stack.pop() is Some(m) {
      let (id, around, touches) = loops[m]
      group.closing.push(id)
      add_all(group.around, around)
      add_all(group.touches, touches)
      for next in joined[m].rev() {
        stack.push(next)
      }
    }
    groups.push(group)
  }
  groups
}

///|
/// The values a solve of the loops `around` moves: all but the held and the set ones, and
/// those that links to set ones start from.
fn Tree::unknowns(
  self : Tree,
  around : Ids,
  assembly : Assembly,
  linked : Vars,
  held : Held,
) -> Array[Var] {
  let vars = []
  let have : Vars = SortedSet([])
  for id in around {
    if self.joints.get(id) is Some(j) {
      for i in 0..<j.kind.count() {
        let v = (id, i)
        if !linked.contains(v) && !held.contains(v) {
          vars.push(v)
          have.insert(v)
        }
      }
    }
  }
  for v in self.link_chains(assembly, around, linked).1 {
    if !held.contains(v) && !have.contains(v) {
      vars.push(v)
      have.insert(v)
    }
  }
  vars
}

///|
let no_limits : (Double, Double) = (@double.neg_infinity, @double.infinity)

///|
fn Tree::limit_bounds(
  self : Tree,
  vars : Array[Var],
) -> Array[(Double, Double)] {
  vars.map(v => {
    match self.joints.get(v.0) {
      Some(j) => j.limit(v.1).unwrap_or(no_limits)
      None => no_limits
    }
  })
}

///|
/// The loops' size: the diagonal of the box around their joints' A frames, 1 mm to 1 km.
fn Tree::loop_scale(self : Tree, around : Ids, vals : Values) -> Double {
  let placed = self.at(vals)
  let points = []
  for id in around {
    if self.joints.get(id) is Some(j) &&
      self.frames.get(id) is Some(frames) &&
      placed.world(j.a.occurrence) is Some(t) {
      points.push(t.times(frames.a).axis(3))
    }
  }
  if points.is_empty() {
    1.0
  } else {
    let d = @geom.Aabb3::from_iter(points.iter()).diagonal()
    if d < 1.0 {
      1.0
    } else if d > 1.0e6 {
      1.0e6
    } else {
      d
    }
  }
}

///|
/// Close loops from `x`, and the tolerance to keep them closed to from there: `tol`, or a
/// little more than they come to when that is within `loose`. `None` when they can't close.
fn close_within(
  f : Gaps,
  x : Array[Double],
  bounds : Array[(Double, Double)],
  tol : Double,
  loose : Double,
) -> Double? {
  if least_squares(f, x, bounds, tol) {
    return Some(tol)
  }
  guard f(x) is Some(r) else { return None }
  let left = largest(r)
  if left <= loose {
    Some(fmin(fmax(4.0 * left, tol), fmax(loose, tol)))
  } else {
    None
  }
}

///|
/// A held value that moves.
priv struct Move {
  value : Var
  from : Double
  to : Double
}

///|
/// The held values among `touches` that move, from within their limits.
fn held_moves(
  assembly : Assembly,
  held : Held,
  touches : Vars,
  vals : Values,
) -> Array[Move] {
  let moves = []
  for value, from in held {
    if !touches.contains(value) {
      continue
    }
    guard assembly.joint(value.0) is Some(j) &&
      value_at(vals, value) is Some(to) else {
      continue
    }
    let from = match j.limit(value.1) {
      Some((lo, hi)) => fmin(fmax(from, lo), hi)
      None => from
    }
    if from != to {
      moves.push({ value, from, to, })
    }
  }
  moves
}

///|
/// What closing the loops gave.
priv struct Closed {
  /// The new stored values of the joints that moved.
  moved : Values
  /// Closing joints whose loops can't stay closed on the way to the held values.
  stuck : Ids
  ran_out : Bool
}

///|
/// Close the loops, each group on its own; `vals` follows.
fn Tree::close_loops(
  self : Tree,
  closing : Array[UInt64],
  assembly : Assembly,
  held : Held,
  vals : Values,
) -> Closed {
  let moved : Values = SortedMap([])
  let stuck : Ids = SortedSet([])
  let mut ran_out = false
  if closing.length() > MAX_CLOSING {
    return { moved, stuck, ran_out, }
  }
  let linked = assembly.set_values()
  let work : LoopWork = { spent: 0, limit: MAX_LOOP_WORK, ran_out: false, }
  let changed : @sorted_map.SortedMap[(UInt64, Int32), Double] = SortedMap([])
  for group in self.loop_groups(closing, assembly, linked) {
    if group.closing.length() > MAX_LOOPS {
      continue
    }
    let moves = held_moves(assembly, held, group.touches, vals)
    match self.close_group(group, moves, assembly, held, linked, work, vals) {
      Some(more) =>
        for change in more {
          changed[change.0] = change.1
        }
      None =>
        if !moves.is_empty() {
          ran_out = ran_out || work.ran_out
          for id in group.closing {
            stuck.insert(id)
          }
        }
    }
  }
  for v, x in changed {
    guard self.joints.get(v.0) is Some(j) else { continue }
    let q = moved.get_or_init(v.0, () => j.stored())
    if v.1 < q.length() {
      q[v.1] = x
    }
  }
  { moved, stuck, ran_out, }
}

///|
/// Close one group: the values that changed from what is stored, `None` when its loops can't
/// close or can't stay closed on the way (`close_group`).
fn Tree::close_group(
  self : Tree,
  group : Group,
  moves : Array[Move],
  assembly : Assembly,
  held : Held,
  linked : Vars,
  work : LoopWork,
  vals : Values,
) -> Array[(Var, Double)]? {
  let scale = self.loop_scale(group.around, vals)
  let vars = self.unknowns(group.around, assembly, linked, held)
  let by = (vars : Array[Var]) => {
    self.close_group_by(group, moves, assembly, work, vals, scale, vars)
  }
  if vars.length() <= MAX_LOOP_VALUES {
    return by(vars)
  }
  let whole = vars.length() <= MAX_LOOP_VALUES_WHOLE
  match self.moving_values(group, moves, assembly, held, linked, vals, scale) {
    Some(few) =>
      match by(few) {
        None if whole && !moves.is_empty() && work.left() => by(vars)
        done => done
      }
    None if whole => by(vars)
    None => Some([])
  }
}

///|
/// The values to move in a large group: those of the loops that need to move, and of the
/// closing joints of the closed loops those move (`moving_loops_values`).
fn Tree::moving_values(
  self : Tree,
  group : Group,
  moves : Array[Move],
  assembly : Assembly,
  held : Held,
  linked : Vars,
  vals : Values,
  scale : Double,
) -> Array[Var]? {
  let moved : Vars = SortedSet(moves.map(m => m.value))
  let gaps = []
  if !self.at(vals).closure_gaps(group.closing, scale, gaps) {
    return None
  }
  let loose = loose_gap(scale)
  let around : Ids = SortedSet([])
  let mut others = []
  for k, id in group.closing {
    guard self.one_loop(id, assembly, linked) is Some((joints, touches)) else {
      continue
    }
    if largest(gaps[k * 9:k * 9 + 9]) > loose || !apart(touches, moved) {
      add_all(around, joints)
    } else {
      others.push((id, touches))
    }
  }
  let vars = self.unknowns(around, assembly, linked, held)
  if vars.is_empty() {
    return None
  }
  while vars.length() <= MAX_LOOP_VALUES {
    let moving : Vars = SortedSet(vars)
    let follow : Ids = SortedSet([])
    let rest = []
    for other in others {
      if apart(other.1, moving) {
        rest.push(other)
      } else {
        follow.insert(other.0)
      }
    }
    others = rest
    let before = vars.length()
    for v in self.unknowns(follow, assembly, linked, held) {
      if !moving.contains(v) {
        vars.push(v)
      }
    }
    if vars.length() == before {
      break
    }
  }
  if vars.length() <= MAX_LOOP_VALUES {
    Some(vars)
  } else {
    None
  }
}

///|
/// 5 degrees in radians, the most an angle turns in a step.
const STEP_ANGLE : Double = 0.08726646259971647

///|
fn Tree::close_group_by(
  self : Tree,
  group : Group,
  moves : Array[Move],
  assembly : Assembly,
  work : LoopWork,
  vals : Values,
  scale : Double,
  vars : Array[Var],
) -> Array[(Var, Double)]? {
  let bounds = self.limit_bounds(vars)
  let tol = fmin(1.0e-10 * scale, 1.0e-7)
  let x0 = vars.map(v => value_at(vals, v).unwrap_or(0.0))
  let balls = self.ball_turns(vars, x0, bounds)
  let free = bounds.copy()
  for b in balls {
    for k in b.at..<(b.at + 3) {
      x0[k] = 0.0
      free[k] = no_limits
    }
  }
  let values = (x : Array[Double]) => {
    let v = x.copy()
    for b in balls {
      let (p, q, r) = b.values(x)
      v[b.at] = p
      v[b.at + 1] = q
      v[b.at + 2] = r
    }
    v
  }
  // The values with the held ones `t` of the way along and the unknowns at `x`.
  let place = (into : Values, x : Array[Double], t : Double) => {
    for m in moves {
      set_value(into, m.value, m.from + (m.to - m.from) * t)
    }
    let q = values(x)
    for i, v in vars {
      set_value(into, v, fmin(fmax(q[i], bounds[i].0), bounds[i].1))
    }
    assembly.apply_links(into)
  }
  // How many steps apart two sets of values are.
  let stride = (a : Values, b : Values) => {
    let mut most = 0.0
    for id in group.around {
      guard self.joints.get(id) is Some(j) &&
        a.get(id) is Some(p) &&
        b.get(id) is Some(q) else {
        continue
      }
      if j.kind is Ball {
        most = fmax(
          most,
          ball_turn_between((p[0], p[1], p[2]), (q[0], q[1], q[2])) / STEP_ANGLE,
        )
        continue
      }
      for i in 0..<j.kind.count() {
        let step = if j.kind.is_angle(i) { STEP_ANGLE } else { 0.05 * scale }
        most = fmax(most, (q[i] - p[i]).abs() / step)
      }
    }
    most
  }
  let effective = (x : Array[Double], t : Double) => {
    let v = copy_values(vals)
    place(v, x, t)
    v
  }
  let mut first = 1.0
  if !moves.is_empty() {
    first = fmin(first, 1.0 / stride(effective(x0, 0.0), effective(x0, 1.0)))
    work.allow_travel(1.0 / first)
  }
  let placing = copy_values(vals)
  let gaps = (x : Array[Double], t : Double) => {
    if !work.spend() {
      return None
    }
    place(placing, x, t)
    let out = []
    if self.at(placing).closure_gaps(group.closing, scale, out) &&
      out.all(@values.is_finite) {
      Some(out)
    } else {
      None
    }
  }
  if moves.is_empty() && gaps(x0, 1.0) is Some(r) && largest(r) <= tol {
    return Some([])
  }
  // A loop open at the start closes first.
  let mut x = x0
  guard gaps(x, 0.0) is Some(r) else { return None }
  let start = largest(r)
  let loose = loose_gap(scale)
  guard close_within(x => gaps(x, 0.0), x, free, tol, loose) is Some(kept) else {
    return None
  }
  if kept > tol && moves.is_empty() && start <= kept {
    return Some([])
  }
  let tol = kept
  let mut t = if moves.is_empty() { 1.0 } else { 0.0 }
  let mut dt = first
  let mut at = effective(x, t)
  while t < 1.0 {
    if dt < first * 1.0e-4 {
      return None
    }
    let t1 = fmin(t + dt, 1.0)
    let trial = x.copy()
    if close_within(x => gaps(x, t1), trial, free, tol, loose) is Some(_) {
      let next = effective(trial, t1)
      if stride(at, next) > 2.0 {
        dt *= 0.5
        continue
      }
      x = trial
      t = t1
      dt = fmin(dt * 2.0, first)
      at = next
    } else if !work.left() {
      return None
    } else {
      dt *= 0.5
    }
  }
  guard gaps(x, 1.0) is Some(r) && largest(r) <= fmax(tol, loose) else {
    return None
  }
  let moved = []
  let q = values(x)
  for i, v in vars {
    if self.joints.get(v.0) is Some(j) {
      let changed = match j.values.get(v.1) {
        Some(s) => (s - q[i]).abs() > 1.0e-12
        None => true
      }
      if changed {
        moved.push((v, q[i]))
      }
    }
  }
  for id, q in placing {
    vals[id] = q
  }
  Some(moved)
}
