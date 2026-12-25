// Placing occurrences by their joints. Ported from `crates/doc/src/joints.rs`.

///|
/// What a solve says of a joint.
#derive(Eq, Debug)
pub(all) struct Report {
  joint : UInt64
  name : String
  why : String
}

///|
fn Joint::report(self : Joint, why : String) -> Report {
  { joint: self.id, name: self.name, why, }
}

///|
#derive(Eq, Debug)
pub(all) enum ConflictKind {
  /// Both its parts are held, so nothing can move to close it.
  BothHeld
  /// The loop's other joints place its parts elsewhere.
  OverConstrained
  /// The loop meets at the values but comes apart on the way to them.
  CannotStayClosed
}

///|
/// The loop behind a conflict.
#derive(Eq, Debug)
pub(all) struct ConflictLoop {
  joint : UInt64
  kind : ConflictKind
  /// Around the loop, by id and name; the joint that closes it last.
  joints : Array[(UInt64, String)]
  occurrences : Array[(UInt64, String)]
  /// The loop in words, with why it conflicts.
  message : String
}

///|
pub(all) struct Solution {
  /// World placements of the occurrences the joints place, and of the fixed ones.
  world : Worlds
  /// New values of the joints that moved to close loops.
  values : Values
  /// Joints that disagree with the placement found through others.
  conflicts : Array[Report]
  /// The loop behind each conflict; empty for a solve that only places.
  loops : Array[ConflictLoop]
  /// Joints that could not be applied.
  errors : Array[Report]
  /// How many ways each occurrence can still move, 6 when nothing holds it. Empty for a solve
  /// that only places.
  dof : @sorted_map.SortedMap[UInt64, Int32]
  /// What is fixed in place: the root, the grounded parts, and one part of each group that
  /// nothing fixed reaches.
  fixed : Array[UInt64]
  /// Parts placed only through a part held that way.
  ungrounded : @sorted_set.SortedSet[UInt64]
  /// A loop was not followed to the end because the solve ran out of work.
  ran_out : Bool
  /// Copies of a component pattern that a joint places.
  jointed_copies : @sorted_set.SortedSet[UInt64]
  /// Copies of the parts inside flexible occurrences of linked subassemblies.
  placed : Array[PlacedCopy]
}

///|
/// Whether the solve placed `occurrence` or holds it still.
pub fn Solution::reaches(self : Solution, occurrence : UInt64) -> Bool {
  occurrence == 0 ||
  self.world.contains(occurrence) ||
  self.fixed.contains(occurrence) ||
  self.placed.iter().any(c => c.occurrence == occurrence)
}

///|
/// Whether the solve places it from something fixed.
pub fn Solution::reaches_ground(self : Solution, occurrence : UInt64) -> Bool {
  occurrence == 0 ||
  (self.reaches(occurrence) && !self.ungrounded.contains(occurrence))
}

///|
/// Without the placements that nothing fixed reaches: driving a joint moves nothing there.
pub fn Solution::grounded_placements(self : Solution) -> Solution {
  let world : Worlds = SortedMap([])
  for occ, m in self.world {
    if !self.ungrounded.contains(occ) {
      world[occ] = m
    }
  }
  let placed = self.placed.filter(c => !self.ungrounded.contains(c.occurrence))
  { ..self, world, placed, }
}

///|
/// How an error about a placement out of range starts.
const WOULD_PLACE : String = "it would place occurrence "

///|
/// The rigid joints the design's rigid groups stand for: one for each occurrence they hold
/// (`rigid_group_joints`).
pub fn Setting::rigid_group_joints(
  self : Setting,
  assembly : Assembly,
) -> Array[Joint] {
  let out = []
  if assembly.rigid_groups.is_empty() {
    return out
  }
  let taken : Ids = SortedSet(assembly.joints.map(j => j.id))
  let index = Index::of(self)
  let held : Ids = SortedSet([])
  let mut next = @uint64.MAX_VALUE
  for group in assembly.rigid_groups {
    for inner in group.members {
      guard index.by_id.get(inner) is Some(p) &&
        p.parent != 0 &&
        !held.contains(p.id) else {
        continue
      }
      held.insert(p.id)
      guard index.first_of.get(p.parent) is Some(a) else { continue }
      while taken.contains(next) {
        next -= 1
      }
      out.push(
        Joint::holding(next, "\{group.name}: \{p.name}", a, p.transform, p.id),
      )
      next -= 1
    }
  }
  out
}

///|
/// Why a joint can move neither of its parts when both are held in place (`both_held`).
pub fn Setting::both_held(self : Setting, j : Joint) -> String? {
  let (a, b) = (j.a.occurrence, j.b.occurrence)
  let grounded = (o : UInt64) => {
    o == 0 || self.parts.iter().any(p => p.id == o && p.grounded)
  }
  if a == b || !grounded(a) || !grounded(b) {
    return None
  }
  let name = (o : UInt64) => {
    if o == 0 {
      return "the root"
    }
    match self.parts.iter().find_first(p => p.id == o) {
      Some(p) => p.name
      None => o.to_string()
    }
  }
  let held = if a == 0 || b == 0 { "held in place" } else { "grounded" }
  Some(
    "both its parts are \{held} (\{name(a)}, \{name(b)}), so it can move neither",
  )
}

///|
/// Why a revolute joint can't close its loop, when that is seen from its frames
/// (`unclosable_hint`).
fn unclosable_hint(kind : Kind, want : Mat, got : Mat) -> String? {
  guard kind is Revolute else { return None }
  let mut axial = -0.0
  let mut facing = -0.0
  for n in 0..<3 {
    axial += (got.at(3, n) - want.at(3, n)) * want.at(2, n)
    facing += want.at(2, n) * got.at(2, n)
  }
  let hints = []
  if axial.abs() > CONFLICT_MM {
    hints.push(
      "the origins are \{show_fixed(axial.abs(), 4)} mm apart along the pin axis, which no joint in the loop can take up (move an origin or change Offset)",
    )
  }
  if facing < -1.0 + 1.0e-6 {
    hints.push(
      "the pin axes point opposite ways: Flip is the other way round from the other joints'",
    )
  }
  if hints.is_empty() {
    None
  } else {
    Some(hints.join("; "))
  }
}

///|
fn degrees(radians : Double) -> Double {
  // Rust's `to_degrees`.
  radians * 57.29577951308232
}

///|
/// Refuses joints on what this port can't find: left out, as one whose face is gone is, they
/// would let parts stand elsewhere than they do in the original.
fn Setting::check_origins(
  self : Setting,
  assembly : Assembly,
) -> Unit raise JointError {
  for j in assembly.joints {
    if j.suppressed {
      continue
    }
    for o in [j.a, j.b] {
      ignore(self.origin_frame(o)) catch {
        NotCovered(why) => raise NotCovered("\{j.name}: \{why}")
        _ => ()
      }
    }
  }
}

///|
/// Place occurrences from the joints (`solve_holding_with_analysis`). The `held` values stay as
/// they are, moving there from the values given, so that the others follow them. Without `count`
/// it places and checks only. A design it can't solve is refused as a whole.
pub fn Setting::solve(
  self : Setting,
  assembly : Assembly,
  held~ : Held = nothing_held(),
  count~ : Bool = true,
) -> Solution raise JointError {
  let (setting, assembly) = self.active(assembly)
  setting.check_origins(assembly)
  match setting.expand(assembly) {
    Some(x) => {
      let sol = setting.solve_as_given(
        assembly,
        x.assembly,
        held,
        count,
        x.start,
      )
      x.fold(setting, sol)
    }
    None =>
      setting.kept_dof(
        setting.solve_as_given(assembly, assembly, held, count, no_start),
        [],
      )
  }
}

///|
/// The solve for the joints of `assembly`: the design's own, or what `expand` made of them.
fn Setting::solve_as_given(
  self : Setting,
  design : Assembly,
  assembly : Assembly,
  held : Held,
  count : Bool,
  start : Start,
) -> Solution {
  let held_contents = self.rigid_group_joints(design)
  let finder : Finder = { setting: self, found: Map([]), }
  let collapsed = collapse(finder, assembly, held, held_contents)
  let solved = match collapsed {
    Some(c) => c.assembly
    None => assembly
  }
  let errors = []
  let own = Set([])
  for j in design.joints {
    own.insert(j.id)
  }
  let vals = solved.joint_values()
  let built = build(self, solved, held_contents, vals, finder, errors, start)
  let sol = self.solve_built(
    solved, own, held_contents, built, vals, errors, held, count,
  )
  match collapsed {
    Some(c) => c.fold(sol)
    None => sol
  }
}

///|
/// The solve once the joint graph is laid out (`solve_built`).
fn Setting::solve_built(
  self : Setting,
  assembly : Assembly,
  own : Set[UInt64],
  held_contents : Array[Joint],
  built : Built,
  vals : Values,
  errors : Array[Report],
  held : Held,
  count : Bool,
) -> Solution {
  let { tree, closing, dof, afloat, driven, jointed_copies, placed, } = built
  let fixed = []
  for occ in tree.fixed.keys() {
    if !driven.iter().any(d => d.0 == occ) {
      fixed.push(occ)
    }
  }
  let mut placed = placed
  let index = Index::of(self)
  let mut closed : Closed = {
    moved: SortedMap([]),
    stuck: SortedSet([]),
    ran_out: false,
  }
  if !closing.is_empty() {
    closed = tree.close_loops(closing, assembly, held, vals)
    if !closed.moved.is_empty() {
      placed = tree.place(vals)
      placed = follow(index, tree, driven, placed, vals)
    }
  }
  let conflicts = []
  let loops = []
  let conflict = (j : Joint, kind : ConflictKind, why : String) => {
    if count {
      loops.push(self.conflict_loop(tree, own, j, kind, why))
    }
    conflicts.push(j.report(why))
  }
  for id in closing {
    guard tree.joints.get(id) is Some(j) &&
      tree.frames.get(id) is Some(frames) &&
      placed.get(j.a.occurrence) is Some(ta) &&
      placed.get(j.b.occurrence) is Some(tb) &&
      tree.step(id, true, ta, vals) is Some(want) else {
      continue
    }
    let want = want.times(frames.b)
    let got = tb.times(frames.b)
    let (dt, da) = mismatch(want, got)
    if dt > CONFLICT_MM || da > CONFLICT_RAD {
      let (kind, why) : (ConflictKind, String) = match self.both_held(j) {
        Some(why) => (BothHeld, why)
        None => {
          let off = "off by \{show_fixed(dt, 4)} mm and \{show_fixed(degrees(da), 3)}° from the placement the other joints give"
          let why = match unclosable_hint(j.kind, want, got) {
            Some(hint) => "\{off}; \{hint}"
            None => off
          }
          (OverConstrained, why)
        }
      }
      conflict(j, kind, why)
    } else if closed.stuck.contains(id) {
      conflict(
        j,
        CannotStayClosed,
        "the loop can't stay closed on the way to these values",
      )
    }
  }
  if count {
    if !closing.is_empty() {
      let recomputed = tree.loop_dof(closing, assembly, vals, dof)
      tree.follow_dof(driven, recomputed, dof)
    }
    for p in self.parts {
      if !dof.contains(p.id) {
        dof[p.id] = 6
      }
    }
  } else {
    dof.clear()
  }
  placed.remove(0)
  // What ran off is not placed; the joints that would place it say so.
  let mut deepest = 1
  for p in self.parts {
    let depth = index.depth(p.id) + 1
    if depth > deepest {
      deepest = depth
    }
  }
  let bad = []
  for occ, m in placed {
    if !m.is_placement() && !m.is_composed_placement(deepest) {
      bad.push(occ)
    }
  }
  for occ in bad {
    placed.remove(occ)
    jointed_copies.remove(occ)
    for j in [..assembly.joints, ..held_contents] {
      if !j.suppressed && j.ends().contains(occ) {
        errors.push(
          j.report(
            "\{WOULD_PLACE}\{occ} outside a rigid placement within 1e9 mm",
          ),
        )
      }
    }
  }
  {
    world: placed,
    values: closed.moved,
    conflicts,
    loops,
    errors,
    dof,
    fixed,
    ungrounded: afloat,
    ran_out: closed.ran_out,
    jointed_copies,
    placed: [],
  }
}

///|
/// The occurrences and joints around the loop that joint `id` closes (`loop_members`).
fn Tree::around(self : Tree, j : Joint) -> (Array[UInt64], Array[UInt64]) {
  let climb = (occurrence : UInt64) => {
    let occurrences = [occurrence]
    let joints = []
    let mut at = occurrence
    while self.parent.get(at) is Some(step) && !occurrences.contains(step.from) {
      joints.push(step.joint)
      occurrences.push(step.from)
      at = step.from
    }
    (occurrences, joints)
  }
  let (over_a, joints_a) = climb(j.a.occurrence)
  let (over_b, joints_b) = climb(j.b.occurrence)
  let mut na = over_a.length() - 1
  let mut nb = over_b.length()
  for i, o in over_a {
    if over_b.search(o) is Some(k) {
      na = i
      nb = k
      break
    }
  }
  let occurrences = over_a[:na + 1].to_owned()
  let joints = joints_a[:na].to_owned()
  for k = nb - 1; k >= 0; k = k - 1 {
    occurrences.push(over_b[k])
  }
  for k = nb - 1; k >= 0; k = k - 1 {
    if joints_b.get(k) is Some(id) {
      joints.push(id)
    }
  }
  joints.push(j.id)
  (occurrences, joints)
}

///|
/// The loop behind the conflict of closing joint `j` (`conflict_detail`).
fn Setting::conflict_loop(
  self : Setting,
  tree : Tree,
  own : Set[UInt64],
  j : Joint,
  kind : ConflictKind,
  why : String,
) -> ConflictLoop {
  let (around, ids) = tree.around(j)
  let occurrences = around.map(o => {
    let name = match self.parts.iter().find_first(p => p.id == o) {
      _ if o == 0 => "root"
      Some(p) => p.name
      None => o.to_string()
    }
    (o, name)
  })
  // The rigid joints made for groups and pairs are not the design's own.
  let joints = []
  for id in ids {
    if own.contains(id) && tree.joints.get(id) is Some(j) {
      joints.push((id, j.name))
    }
  }
  let list = (named : ArrayView[(UInt64, String)]) => {
    named.iter().map(n => n.1).join(", ")
  }
  let n = occurrences.length()
  let message = if kind is BothHeld {
    let ends = "joint \{j.name} joins held parts \{occurrences[0].1} and \{occurrences[n - 1].1}"
    if n <= 2 {
      "\{ends}: \{why}"
    } else {
      "\{ends} through \{list(occurrences[1:n - 1])} (joints \{list(joints)}): \{why}"
    }
  } else {
    "joint \{j.name} closes a loop of \{joints.length()} joint(s) (\{list(joints)}) through \{list(occurrences)}: \{why}"
  }
  { joint: j.id, kind, joints, occurrences, message, }
}

///|
/// Copies and mirror images moved after the parts they follow, until none moves.
fn follow(
  index : Index,
  tree : Tree,
  driven : Array[(UInt64, UInt64)],
  placed : Worlds,
  vals : Values,
) -> Worlds {
  if driven.is_empty() {
    return placed
  }
  let mut placed = placed
  let ordered = driven.map(d => (index.depth(d.0), d.0))
  ordered.sort()
  for _ in 0..<(ordered.length() + 1) {
    for at in ordered {
      placed.remove(at.1)
    }
    let mut changed = false
    for at in ordered {
      let copy = at.1
      let world = index.solved_world(placed, copy)
      let moved = match tree.fixed.get(copy) {
        None => true
        Some(old) => {
          let (dt, da) = mismatch(old, world)
          dt > 1.0e-12 || da > 1.0e-12
        }
      }
      changed = changed || moved
      placed[copy] = world
      tree.fixed[copy] = world
    }
    placed = tree.place(vals)
    if !changed {
      break
    }
  }
  placed
}

///|
/// Copies and mirror images take their source's count, and what hangs from them the change.
fn Tree::follow_dof(
  self : Tree,
  driven : Array[(UInt64, UInt64)],
  recomputed : Ids,
  dof : @sorted_map.SortedMap[UInt64, Int32],
) -> Unit {
  if driven.is_empty() {
    return
  }
  for _ in 0..<(driven.length() + 1) {
    let delta : Map[UInt64, Int32] = Map([])
    for pair in driven {
      let (copy, seed) = pair
      if dof.get(copy) is Some(old) && dof.get(seed) is Some(now) && old != now {
        dof[copy] = now
        delta[copy] = now - old
      }
    }
    if delta.is_empty() {
      break
    }
    for occ in self.order {
      if !recomputed.contains(occ) &&
        self.parent.get(occ) is Some(p) &&
        delta.get(p.from) is Some(d) {
        if dof.get(occ) is Some(n) {
          let n = if n + d < 0 { 0 } else { n + d }
          dof[occ] = least(n, 6)
        }
        delta[occ] = d
      }
    }
  }
}

///|
/// Whether `b` is further from `a` than a solve's own rounding (`placement_moved`).
pub fn placement_moved(a : Mat, b : Mat) -> Bool {
  let (dt, da) = mismatch(a, b)
  dt > CONFLICT_MM / 4.0 || da > CONFLICT_RAD / 4.0
}

///|
/// What writing a solution changes: the new transforms of the occurrences that move, in their
/// parents and outer ones first, and the joints with their new values
/// (`write_joint_solution`).
pub(all) struct Written {
  transforms : Array[(UInt64, Mat)]
  /// The poses of flexible occurrences, all of them, where one changed; the assembly has them too.
  poses : Array[PlacedPose]?
  assembly : Assembly
}

///|
pub fn Written::is_empty(self : Written, before : Assembly) -> Bool {
  self.transforms.is_empty() &&
  self.poses is None &&
  physical_equal(self.assembly.joints, before.joints) &&
  physical_equal(self.assembly.rest, before.rest)
}

///|
/// A solution as changes to the design.
pub fn Setting::write(
  self : Setting,
  before : Assembly,
  sol : Solution,
) -> Written {
  let assembly = if sol.values.is_empty() {
    before
  } else {
    let done : Ids = SortedSet([])
    {
      ..before,
      joints: before.joints.map(j => {
        match sol.values.get(j.id) {
          Some(q) if !done.contains(j.id) => {
            done.insert(j.id)
            { ..j, values: q.copy(), }
          }
          _ => j
        }
      }),
    }
  }
  let now : Map[UInt64, Part] = Map([])
  let first_of : Map[UInt64, UInt64] = Map([])
  let inactive : Ids = SortedSet(self.inactive)
  for p in self.parts {
    if !now.contains(p.id) {
      now[p.id] = p
    }
    if !inactive.contains(p.id) && !first_of.contains(p.component) {
      first_of[p.component] = p.id
    }
  }
  let first = (component : UInt64) => {
    match first_of.get(component) {
      Some(id) => now.get(id)
      None => None
    }
  }
  let order = []
  for occ in sol.world.keys() {
    let mut depth = 0
    let mut c = match now.get(occ) {
      Some(p) => p.parent
      None => 0
    }
    while c != 0 && depth < MAX_DEPTH {
      depth += 1
      c = match first(c) {
        Some(p) => p.parent
        None => 0
      }
    }
    order.push((depth, occ))
  }
  order.sort()
  let transforms = []
  for at in order {
    let occ = at.1
    guard now.get(occ) is Some(p) && sol.world.get(occ) is Some(world) else {
      continue
    }
    let mut above = Mat::identity()
    let mut c = p.parent
    for _ in 0..<MAX_DEPTH {
      if c == 0 {
        break
      }
      guard first(c) is Some(up) else { break }
      above = up.transform.times(above)
      c = up.parent
    }
    guard above.inverse() is Some(inverse) else { continue }
    let mine = inverse.times(world)
    if placement_moved(p.transform, mine) {
      let transform = mine.exact().unwrap_or(mine)
      now[occ] = { ..p, transform, }
      transforms.push((occ, transform))
    }
  }
  let written = { transforms, poses: None, assembly, }
  match self.moved(written).posed(sol.placed) {
    Some(poses) => {
      let poses = Some(poses)
      { ..written, poses, assembly: assembly.posed(poses), }
    }
    None => written
  }
}
