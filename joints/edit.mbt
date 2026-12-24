// What follows an edit of the design, and driving a joint. Ported from `resolve` of
// `crates/engine/src/cmd/joints.rs` and `drive_with_contact_within` of
// `crates/engine/src/cmd/motion.rs`.

///|
/// The numbers that expressions and couplings give, worked out again (`reexpress` and
/// `recouple`). What can't be worked out keeps its numbers; what this port can't work out is
/// `NotCovered`.
pub fn Setting::refreshed(
  self : Setting,
  assembly : Assembly,
) -> Assembly raise JointError {
  let joints = assembly.joints.map(j => {
    if j.exprs.is_empty() {
      return j
    }
    try {
      let now = self.expressed(j)
      let offset = if j.constraint is Some(Tangent) {
        now.offset + (self.radius)(j.b)
      } else {
        now.offset
      }
      let limits = self.expressed_limits(j)
      let now = { ..now, offset, limits, }
      { ..now, values: now.clamped(now.values), }
    } catch {
      _ => j
    }
  })
  let now = { ..assembly, joints, }
  let links = assembly.links.map(l => {
    let found = self.coupled(now, l) catch {
      NotCovered(why) => raise NotCovered(why)
      _ => None
    }
    let (ratio, lift) = found.unwrap_or((l.ratio, l.lift))
    let offset = match (self.link_offset(joints, l) catch { _ => None }) {
      Some(offset) => offset
      None => l.offset
    }
    { ..l, ratio, lift, offset, }
  })
  { ..now, links, }
}

///|
/// The largest number a design holds.
const MAX_REAL : Double = 1.0e9

///|
/// What a link's offset expression gives, in radians or mm; `None` without one.
pub fn Setting::link_offset(
  self : Setting,
  joints : ArrayView[Joint],
  l : MotionLink,
) -> Double? raise JointError {
  guard l.offset_expr is Some(e) else { return None }
  let turns = joints.iter().find_first(j => j.id == l.b) is Some(j) &&
    j.kind.is_angle(l.ib)
  let v = (self.eval)(e, if turns { Angle } else { Length }) catch {
    err => raise Invalid("offset `\{e}`: \{err.message()}")
  }
  if !(@values.is_finite(v) && v.abs() < MAX_REAL) {
    raise Invalid("offset `\{e}` gives \{shown(v)}")
  }
  Some(v)
}

///|
/// The design after a solve: what to write, and what the solve said.
pub(all) struct Placed {
  written : Written
  solution : Solution
}

///|
/// The joints worked out and solved again after an edit (`resolve`).
pub fn Setting::resolve(
  self : Setting,
  assembly : Assembly,
  count~ : Bool = true,
) -> Placed raise JointError {
  let assembly = self.refreshed(assembly)
  let solution = self.solve(assembly, count~)
  { written: self.write(assembly, solution), solution, }
}

///|
/// The setting with its occurrences where a solution puts them.
pub fn Setting::moved(self : Setting, written : Written) -> Setting {
  let to : Map[UInt64, Mat] = Map([])
  for t in written.transforms {
    to[t.0] = t.1
  }
  {
    ..self,
    parts: self.parts.map(p => {
      match to.get(p.id) {
        Some(transform) => { ..p, transform, }
        None => p
      }
    }),
    poses: written.poses.unwrap_or(self.poses),
  }
}

///|
/// Where each occurrence is in the world, and each copy with a pose (`positions`).
fn Setting::places(self : Setting) -> Array[(String, Mat)] {
  let index = Index::of(self)
  let all = self.parts.map(p => (p.name, index.world(p.id)))
  let name = (id : UInt64) => index.by_id.get(id).map_or("", p => p.name)
  for pose in self.poses {
    if index.by_id.get(pose.occurrence) is Some(top) &&
      index.way_through(top, pose.through, pose.inner) is Some(way) {
      let chain = index.chain(top.id) +
        way.filter_map(id => index.by_id.get(id))
      let ids = [pose.occurrence, ..pose.through, pose.inner]
      all.push((ids.map(name).join("/"), index.along(chain)))
    }
  }
  all
}

///|
/// Whether something stands elsewhere than in this setting (`moved`).
pub fn Setting::moves(self : Setting, written : Written) -> Bool {
  if written.poses is None && written.transforms.is_empty() {
    return false
  }
  let before = self.places()
  let after = self.moved(written).places()
  let far = (a : (String, Mat), b : (String, Mat)) => {
    let (a, b) = (a.1.columns(), b.1.columns())
    for i in 0..<4 {
      for k in 0..<4 {
        if (a[i][k] - b[i][k]).abs() > 1.0e-9 {
          return true
        }
      }
    }
    false
  }
  let aligned = before.length() == after.length() &&
    before.iter().zip(after.iter()).all(p => p.0.0 == p.1.0)
  if aligned {
    before.iter().zip(after.iter()).any(p => far(p.0, p.1))
  } else {
    after.iter().any(a => !before.iter().any(b => b.0 == a.0 && !far(b, a)))
  }
}

///|
/// Why driving a joint moves nothing, and whether that is because nothing grounded is joined
/// to it (`cannot_move`).
pub fn Setting::cannot_move(
  self : Setting,
  assembly : Assembly,
  sol : Solution,
  id : UInt64,
) -> (String, Bool)? {
  guard assembly.joint(id) is Some(j) else { return None }
  if assembly.links.iter().any(l => l.a == id || l.b == id) {
    return None
  }
  if j.suppressed {
    return Some(("\{j.name} is suppressed", false))
  }
  for e in sol.errors {
    if e.joint == id {
      return Some((e.why, false))
    }
  }
  let name = (o : UInt64) => {
    match self.parts.iter().find_first(p => p.id == o) {
      _ if o == 0 => "the root"
      Some(p) => p.name
      None => o.to_string()
    }
  }
  let fixed = (o : UInt64) => o == 0 || sol.fixed.contains(o)
  // What is inside a linked subassembly is held or joined through that one's occurrence.
  let top = (o : UInt64) => {
    match self.trees.iter().find_first(t => t.occurrences.contains(o)) {
      Some(tree) =>
        match self.parts.iter().find_first(p => p.component == tree.component) {
          Some(p) => p.id
          None => o
        }
      None => o
    }
  }
  let (a, b) = (j.a.occurrence, j.b.occurrence)
  if fixed(top(a)) && fixed(top(b)) && a != b {
    return Some(
      ("both sides are held by grounded parts: \{name(a)}, \{name(b)}", false),
    )
  }
  let a = top(a)
  if sol.reaches_ground(a) || sol.reaches_ground(top(b)) {
    return None
  }
  Some(
    (
      "\{name(a)} is not connected to anything grounded (ground it, or join it to a grounded part)",
      true,
    ),
  )
}

///|
/// How far a drive came.
pub(all) struct Driven {
  placed : Placed
  /// The joint whose loop can't close further, and how far of the way that is.
  stopped_by_loop : (String, Double)?
}

///|
/// Moves the values `driven` of a joint to those of `to` (radians and mm), as far as the
/// loops allow; the other joints around loops follow.
pub fn Setting::drive(
  self : Setting,
  assembly : Assembly,
  id : UInt64,
  to : Array[Double],
  driven : Array[Int32],
  measuring~ : Bool = false,
) -> Driven raise JointError {
  if assembly.rest.get("contact_enabled") is Some(True) {
    raise NotCovered(
      "This port can't check contact yet: turn contact sets off to drive a joint",
    )
  }
  guard assembly.joint(id) is Some(j) else { raise Unknown("joint \{id}") }
  let start = j.values
  let held = nothing_held()
  for i in driven {
    if i < to.length() {
      held[(id, i)] = start.get(i).unwrap_or(0.0)
    }
  }
  let linked = assembly.links.iter().any(l => l.a == id || l.b == id)
  let mut blocked = j.suppressed && !linked
  // The design with the values `t` of the way along.
  let place = (t : Double) => {
    let trial = if blocked {
      assembly
    } else {
      let mut exprs = j.exprs
      if !measuring {
        for v, _ in held {
          exprs = exprs.with_value(v.1, None)
        }
      }
      let q = Array::makei(to.length(), i => {
        start.get(i).unwrap_or(0.0) * (1.0 - t) + to[i] * t
      })
      let now = { ..j, values: j.clamped(q), exprs, }
      {
        ..assembly,
        joints: assembly.joints.map(o => if o.id == id { now } else { o }),
      }
    }
    let solution = self.solve(
      trial,
      held=if blocked { nothing_held() } else { held },
      count=false,
    )
    (trial, solution)
  }
  let set = (t : Double) => {
    let first = place(t)
    let mut trial = first.0
    let mut solution = first.1
    if !measuring &&
      !blocked &&
      !solution.ungrounded.is_empty() &&
      self.cannot_move(trial, solution, id) is Some((_, true)) {
      blocked = true
      let again = place(t)
      trial = again.0
      solution = again.1
    }
    let grounded = solution.grounded_placements()
    let placed : Placed = { written: self.write(trial, grounded), solution, }
    placed
  }
  let mut placed = set(1.0)
  if placed.solution.ran_out {
    raise Invalid(
      "motion exceeds the loop solver's work budget; drive the joint in smaller increments",
    )
  }
  if placed.solution.conflicts.is_empty() {
    return { placed, stopped_by_loop: None, }
  }
  let open_at_start = set(0.0).solution.conflicts.map(c => c.joint)
  let opened = (p : Placed) => {
    p.solution.conflicts
    .iter()
    .find_first(c => !open_at_start.contains(c.joint))
  }
  guard opened(placed) is Some(first) else {
    return { placed, stopped_by_loop: None, }
  }
  let mut name = first.name
  let mut lo = 0.0
  let mut hi = 1.0
  for _ in 0..<14 {
    let mid = (lo + hi) / 2.0
    match opened(set(mid)) {
      None => lo = mid
      Some(c) => {
        hi = mid
        name = c.name
      }
    }
  }
  placed = set(lo)
  { placed, stopped_by_loop: Some((name, lo)), }
}
