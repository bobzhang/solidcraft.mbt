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
  { ..now, links, rest: self.expressed_studies(now), }
}

///|
/// What else the design says, with the points of its motion studies that follow expressions at
/// the values those have now (`reexpress_studies`).
fn Setting::expressed_studies(
  self : Setting,
  assembly : Assembly,
) -> Map[String, Json] {
  let mut any = false
  let rest = assembly.studies_with(key => {
    guard key.get("exprs") is Some(Array(exprs)) &&
      key.get("points") is Some(Array(points)) &&
      key.get("joint") is Some(Number(id, ..)) &&
      assembly.joint(id.to_uint64()) is Some(j) else {
      return Some(key)
    }
    let index = if key.get("index") is Some(Number(i, ..)) {
      i.to_int()
    } else {
      0
    }
    if index >= j.kind.count() {
      return Some(key)
    }
    let mut changed = false
    let points = points.mapi((i, point) => {
      guard exprs.get(i) is Some(String(e)) &&
        point is Array([Number(_, ..) as step, Number(old, ..)]) else {
        return point
      }
      let now = self.entry(e, j.kind.is_angle(index)) catch { _ => old }
      if now == old {
        return point
      }
      changed = true
      Json::array([step, Json::number(now)])
    })
    if !changed {
      return Some(key)
    }
    let key = key.copy()
    key["points"] = Json::array(points)
    any = true
    Some(key)
  })
  if any {
    rest
  } else {
    assembly.rest
  }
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
/// A change of what else the design says of its joints, that moves nothing.
pub fn Setting::as_it_is(
  self : Setting,
  assembly : Assembly,
) -> Placed raise JointError {
  {
    written: { transforms: [], poses: None, assembly, },
    solution: self.solve(assembly, count=false),
  }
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
  /// The two parts of a contact set that met, and how far of the way that is.
  stopped_by_contact : (String, String, Double)?
  /// How much earlier SolidCraft may stop there, mm.
  early : Double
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
  if assembly.joint(id) is None {
    raise Unknown("joint \{id}")
  }
  self.drive_all(assembly, [(id, to)], driven.map(i => (id, i)), measuring~)
}

///|
/// Moves joints to the values `want`, each of them all of its own (radians and mm), as far as
/// the loops allow. Only the values `driven`, a joint and its place, are set by hand; the others
/// around loops follow. A joint of parts nothing fixed reaches keeps its values, unless `loose`: then
/// it takes them, as `measuring` does, and moves nothing either.
pub fn Setting::drive_all(
  self : Setting,
  assembly : Assembly,
  want : Array[(UInt64, Array[Double])],
  driven : Array[(UInt64, Int32)],
  measuring~ : Bool = false,
  loose~ : Bool = false,
) -> Driven raise JointError {
  let wanted = Map::from_array(want)
  let start = (id : UInt64) => assembly.joint(id).map_or([], j => j.values)
  let held = nothing_held()
  for v in driven {
    if wanted.get(v.0) is Some(to) && v.1 < to.length() {
      held[v] = start(v.0).get(v.1).unwrap_or(0.0)
    }
  }
  let linked = (id : UInt64) => {
    assembly.links.iter().any(l => l.a == id || l.b == id)
  }
  // Joints that keep their values: a suppressed one places nothing.
  let blocked = Set([])
  for w in want {
    if assembly.joint(w.0) is Some(j) && j.suppressed && !linked(j.id) {
      blocked.insert(j.id)
    }
  }
  // The design with the values `t` of the way along.
  let place = (t : Double) => {
    let joints = assembly.joints.map(j => {
      guard !blocked.contains(j.id) && wanted.get(j.id) is Some(to) else {
        return j
      }
      let mut exprs = j.exprs
      if !measuring {
        for v, _ in held {
          if v.0 == j.id {
            exprs = exprs.with_value(v.1, None)
          }
        }
      }
      let q = Array::makei(to.length(), i => {
        j.values.get(i).unwrap_or(0.0) * (1.0 - t) + to[i] * t
      })
      { ..j, values: j.clamped(q), exprs, }
    })
    let trial = { ..assembly, joints, }
    (trial, self.solve(trial, held~, count=false))
  }
  let mut looked = measuring || loose
  let set = (t : Double) => {
    let (trial, solution) = place(t)
    if !looked {
      looked = true
      if !solution.ungrounded.is_empty() {
        let loose = want.filter(w => {
          !blocked.contains(w.0) &&
          self.cannot_move(trial, solution, w.0) is Some((_, true))
        })
        if !loose.is_empty() {
          for w in loose {
            blocked.insert(w.0)
          }
          for v in held.keys().to_array() {
            if blocked.contains(v.0) {
              held.remove(v)
            }
          }
          let (trial, solution) = place(t)
          let placed : Placed = {
            written: self.write(trial, solution.grounded_placements()),
            solution,
          }
          return placed
        }
      }
    }
    let placed : Placed = {
      written: self.write(trial, solution.grounded_placements()),
      solution,
    }
    placed
  }
  let mut touch : Touch? = None
  if assembly.rest.get("contact_enabled") is Some(True) {
    touch = (self.contact)(assembly, t => {
      let written = set(t).written
      (self.moved(written), written.assembly)
    })
  }
  let (reached, stopped, early) = match touch {
    Some(t) => (t.fraction, Some((t.a, t.b, t.fraction)), t.early)
    None => (1.0, None, 0.0)
  }
  let mut placed = set(reached)
  if placed.solution.ran_out {
    raise Invalid(
      "motion exceeds the loop solver's work budget; drive the joint in smaller increments",
    )
  }
  if placed.solution.conflicts.is_empty() {
    return {
      placed,
      stopped_by_contact: stopped,
      early,
      stopped_by_loop: None,
    }
  }
  let open_at_start = set(0.0).solution.conflicts.map(c => c.joint)
  let opened = (p : Placed) => {
    p.solution.conflicts
    .iter()
    .find_first(c => !open_at_start.contains(c.joint))
  }
  guard opened(placed) is Some(first) else {
    return {
      placed,
      stopped_by_contact: stopped,
      early,
      stopped_by_loop: None,
    }
  }
  let mut name = first.name
  let mut lo = 0.0
  let mut hi = reached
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
  {
    placed,
    stopped_by_contact: None,
    early: 0.0,
    stopped_by_loop: Some((name, lo)),
  }
}

///|
/// The joints of `driven` that can move nothing, each with why (`unmoved_joints`).
pub fn Setting::unmoved(
  self : Setting,
  assembly : Assembly,
  solution : Solution,
  driven : Array[(UInt64, Int32)],
) -> Array[(UInt64, String)] {
  let out = []
  let ids = driven.map(v => v.0)
  ids.sort()
  ids.dedup()
  for id in ids {
    if self.cannot_move(assembly, solution, id) is Some((why, _)) {
      out.push((id, why))
      continue
    }
    guard assembly.joint(id) is Some(j) else { continue }
    // Or links set every value asked of it, from ones that nobody drives.
    let mut why = None
    let all = driven
      .iter()
      .all(v => {
        if v.0 != id {
          return true
        }
        guard assembly.link_sets(j, v.1) is Some(said) else { return false }
        if assembly.link_root(v) is Some(root) && !driven.contains(root) {
          if why is None {
            why = Some("\{j.name}'s \{said}")
          }
          true
        } else {
          false
        }
      })
    if all && why is Some(why) {
      out.push((id, why))
    }
  }
  out
}

///|
/// The value at the head of the motion links that set `from`, itself when none does; `None` where
/// they run round in a circle (`link_root`).
fn Assembly::link_root(
  self : Assembly,
  from : (UInt64, Int32),
) -> (UInt64, Int32)? {
  let seen = Set([])
  let mut at = from
  while !seen.contains(at) {
    seen.insert(at)
    guard self.joint(at.0) is Some(_) &&
      self.links.iter().find_first(l => (l.b, l.ib) == at) is Some(l) else {
      return Some(at)
    }
    at = (l.a, l.ia)
  }
  None
}

///|
/// Where every occurrence is in the world by its name, at the first place of what it is in, and
/// each copy with a pose. `None` where a component with parts inside is placed several times.
pub fn Setting::positions(self : Setting) -> Array[(String, Mat)]? {
  let holding = Set::from_iter(self.parts.iter().map(p => p.parent))
  let seen : Set[UInt64] = Set([])
  for p in self.parts {
    if holding.contains(p.component) {
      if seen.contains(p.component) {
        return None
      }
      seen.insert(p.component)
    }
  }
  Some(self.places())
}
