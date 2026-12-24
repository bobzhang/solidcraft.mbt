// How many ways parts can still move with every loop kept closed. Ported from
// `crates/doc/src/joints.rs`.

///|
/// Occurrences whose freedom is worked out through their loops, at most.
const MAX_DOF_OCCURRENCES : Int32 = 256

///|
/// How far `nearby_pose` moves each value: radians, or a share of the loops' size.
const NUDGE : Double = 1.0e-3

///|
fn nothing_held() -> Held {
  SortedMap([])
}

///|
/// A pose of the loops near `vals`, with them closed again (`nearby_pose`).
fn Tree::nearby_pose(
  self : Tree,
  groups : Array[Group],
  assembly : Assembly,
  linked : Vars,
  vals : Values,
) -> Values {
  let mut near = copy_values(vals)
  let mut spent = 0
  for group in groups {
    let vars = self.unknowns(group.around, assembly, linked, nothing_held())
    if vars.is_empty() || vars.length() > MAX_LOOP_VALUES {
      continue
    }
    let scale = self.loop_scale(group.around, vals)
    let step = vars.map(v => {
      let turns = self.joints.get(v.0) is Some(j) && j.kind.is_angle(v.1)
      NUDGE * (if turns { 1.0 } else { scale })
    })
    let bounds = self.limit_bounds(vars)
    let x0 = vars.map(v => value_at(near, v).unwrap_or(0.0))
    let x = Array::makei(vars.length(), k => {
      // 0.5 to 1.5 nudges, up and down in turn.
      let part = k.to_double() * 0.618034
      let w = 0.5 + (part - part.trunc())
      let moved = x0[k] + step[k] * (if k % 2 == 0 { w } else { -w })
      fmin(fmax(moved, bounds[k].0), bounds[k].1)
    })
    let work = copy_values(near)
    let gaps = (x : Array[Double]) => {
      spent += 1
      if spent > MAX_LOOP_WORK {
        return None
      }
      for i, v in vars {
        set_value(work, v, x[i])
      }
      assembly.apply_links(work)
      let out = []
      if self.at(work).closure_gaps(group.closing, scale, out) &&
        out.all(@values.is_finite) {
        Some(out)
      } else {
        None
      }
    }
    let tol = fmin(1.0e-10 * scale, 1.0e-7)
    if close_within(gaps, x, bounds, tol, loose_gap(scale)) is Some(_) {
      let mut close = true
      for i, v in x {
        close = close && (v - x0[i]).abs() <= 4.0 * step[i]
      }
      if close && gaps(x) is Some(_) {
        near = work
      }
    }
  }
  near
}

///|
/// The values that move something, and the loops those are held by.
priv struct Reach {
  values : Array[Var]
  closers : Array[UInt64]
  around : Ids
}

///|
/// An occurrence, or the second one against the first.
priv enum Watched {
  One(UInt64)
  Against(UInt64, UInt64)
}

///|
/// What one count of all the occurrences' freedom shares.
priv struct Count {
  tree : Tree
  assembly : Assembly
  vals : Values
  linked : Vars
  groups : Array[Group]
  /// A pose nearby, when one differs.
  near : Values?
  mut spent : Int32
}

///|
fn Count::new(
  tree : Tree,
  assembly : Assembly,
  vals : Values,
  linked : Vars,
  groups : Array[Group],
  look_near : Bool,
) -> Count {
  let near = if look_near {
    let near = tree.nearby_pose(groups, assembly, linked, vals)
    if same_values(near, vals) {
      None
    } else {
      Some(near)
    }
  } else {
    None
  }
  { tree, assembly, vals, linked, groups, near, spent: 0, }
}

///|
fn same_values(a : Values, b : Values) -> Bool {
  a.length() == b.length() && a.keys().all(id => a.get(id) == b.get(id))
}

///|
/// How many ways `watched` can move with the loops closed, at the pose and at one nearby; the
/// larger count stands (`free_motion`).
fn Count::free_motion(
  self : Count,
  reach : Reach,
  scale : Double,
  watched : Watched,
) -> Int32? {
  let n = reach.values.length()
  let gaps = reach.closers.length() * 9
  let points = probes(scale)
  let free_at = (at : Values) => {
    let work = copy_values(at)
    let f = (x : Array[Double]) => {
      self.spent += 1
      for i, v in reach.values {
        set_value(work, v, x[i])
      }
      self.assembly.apply_links(work)
      let out = []
      let placed = self.tree.at(work)
      if !placed.closure_gaps(reach.closers, scale, out) {
        return None
      }
      let t = match watched {
        One(occ) => placed.world(occ)
        Against(a, b) =>
          match (placed.world(a), placed.world(b)) {
            (Some(a), Some(b)) =>
              match a.inverse() {
                Some(inverse) => Some(inverse.times(b))
                None => None
              }
            _ => None
          }
      }
      guard t is Some(t) else { return None }
      for p in points {
        let q = t.point(p)
        out.push(q.x)
        out.push(q.y)
        out.push(q.z)
      }
      if out.all(@values.is_finite) {
        Some(out)
      } else {
        None
      }
    }
    let x0 = reach.values.map(v => value_at(at, v).unwrap_or(0.0))
    guard jacobian(f, x0, gaps + 9) is Some(jac) else { return None }
    let rank = (rows : Int32) => {
      let a = @linalg.Mat::zeros(rows, n)
      let mut big = 0.0
      for i in 0..<(rows * n) {
        big = fmax(big, jac[i].abs())
        a.data[i] = jac[i]
      }
      @linalg.rref(a, 1.0e-6 * fmax(big, 1.0)).unwrap_or([]).length()
    }
    let free = rank(gaps + 9) - rank(gaps)
    Some(if free < 0 { 0 } else { free })
  }
  let here = free_at(self.vals)
  let there = match self.near {
    Some(near) => free_at(near)
    None => None
  }
  match (here, there) {
    (Some(a), Some(b)) => Some(if b > a { b } else { a })
    (Some(a), None) | (None, Some(a)) => Some(a)
    (None, None) => None
  }
}

///|
/// What moves the joints on `path`: their values and the unknowns of the loops on it.
fn Count::loop_reach(self : Count, path : Array[UInt64]) -> Reach? {
  let values = []
  let have : Vars = SortedSet([])
  let add = (v : Var) => {
    if !have.contains(v) {
      have.insert(v)
      values.push(v)
    }
  }
  for id in path {
    guard self.tree.joints.get(id) is Some(j) else { continue }
    for i in 0..<j.kind.count() {
      if !self.linked.contains((j.id, i)) {
        add((j.id, i))
      }
    }
    if values.length() > MAX_LOOP_VALUES {
      return None
    }
  }
  let on_path : Ids = SortedSet(path)
  for v in self.tree.link_chains(self.assembly, on_path, self.linked).1 {
    add(v)
  }
  let closers = []
  let around : Ids = SortedSet([])
  let taken = Array::make(self.groups.length(), false)
  while true {
    let more = []
    for g, group in self.groups {
      if !taken[g] &&
        !(apart(group.around, on_path) && apart(group.touches, have)) {
        more.push(g)
      }
    }
    if more.is_empty() {
      break
    }
    for g in more {
      let group = self.groups[g]
      taken[g] = true
      closers.append(group.closing)
      add_all(around, group.around)
      for
        v in self.tree.unknowns(
          group.around,
          self.assembly,
          self.linked,
          nothing_held(),
        ) {
        add(v)
      }
    }
  }
  Some({ values, closers, around, })
}

///|
/// For an occurrence nothing hangs from, whose joints all lead to parts that can't move: only
/// its own joints move or hold it (`fixed_leaf_reach`).
fn Count::fixed_leaf_reach(
  self : Count,
  occ : UInt64,
  parent : Step,
  incident : Array[UInt64],
  dof : @sorted_map.SortedMap[UInt64, Int32],
  linked_joints : Ids,
) -> Reach? {
  if incident.is_empty() ||
    dof.get(parent.from) != Some(0) ||
    linked_joints.contains(parent.joint) {
    return None
  }
  let around : Ids = SortedSet([parent.joint])
  for id in incident {
    guard self.tree.joints.get(id) is Some(j) else { return None }
    let other = if j.a.occurrence == occ {
      j.b.occurrence
    } else {
      j.a.occurrence
    }
    if dof.get(other) != Some(0) || linked_joints.contains(id) {
      return None
    }
    around.insert(id)
  }
  let values = []
  for id in around {
    if self.tree.joints.get(id) is Some(j) {
      for i in 0..<j.kind.count() {
        if !self.linked.contains((id, i)) {
          values.push((id, i))
        }
      }
    }
  }
  if values.length() <= MAX_LOOP_VALUES && incident.length() <= MAX_LOOPS {
    Some({ values, closers: incident.copy(), around, })
  } else {
    None
  }
}

///|
/// One closing joint's loop: the joints around it and the values it moves.
priv struct SingleLoop {
  closing : UInt64
  around : Ids
  vars : Array[Var]
}

///|
/// Some of the loops around `occ`, as many as fit: a bound for its freedom
/// (`local_loop_reach`).
fn Count::local_loop_reach(
  self : Count,
  occ : UInt64,
  path : Array[UInt64],
  loops : Array[SingleLoop],
  has_children : Ids,
) -> Reach? {
  let values = []
  let have : Vars = SortedSet([])
  let add = (v : Var) => {
    if !have.contains(v) {
      have.insert(v)
      values.push(v)
    }
  }
  for id in path {
    guard self.tree.joints.get(id) is Some(j) else { continue }
    for i in 0..<j.kind.count() {
      if !self.linked.contains((j.id, i)) {
        add((j.id, i))
      }
    }
    if values.length() > MAX_LOOP_VALUES {
      return None
    }
  }
  let on_path : Ids = SortedSet(path)
  for v in self.tree.link_chains(self.assembly, on_path, self.linked).1 {
    add(v)
    if values.length() > MAX_LOOP_VALUES {
      return None
    }
  }
  let other_leaf = (o : UInt64) => {
    o != occ && !self.tree.fixed.contains(o) && !has_children.contains(o)
  }
  // The loops at `occ` and along its path before those of other leaves.
  let picks : Array[(Int32, Int32, Int32)] = []
  for idx, l in loops {
    guard self.tree.joints.get(l.closing) is Some(j) else { continue }
    let incident = j.a.occurrence == occ || j.b.occurrence == occ
    if !incident && apart(l.around, on_path) {
      continue
    }
    let leaf = other_leaf(j.a.occurrence) || other_leaf(j.b.occurrence)
    let tier = match (incident, leaf) {
      (true, false) => 0
      (false, false) => 1
      (true, true) => 2
      (false, true) => 3
    }
    picks.push((tier, l.vars.length(), idx))
  }
  picks.sort()
  let closers = []
  let around : Ids = SortedSet([])
  for pick in picks {
    if closers.length() >= MAX_LOOPS {
      break
    }
    let l = loops[pick.2]
    let extra = l.vars.iter().filter(v => !have.contains(v)).count()
    if values.length() + extra > MAX_LOOP_VALUES {
      continue
    }
    closers.push(l.closing)
    add_all(around, l.around)
    for v in l.vars {
      add(v)
    }
  }
  if closers.is_empty() {
    None
  } else {
    Some({ values, closers, around, })
  }
}

///|
/// The joints directly between `from` and `occ` (`parallel_pair_reach`).
fn Count::parallel_pair_reach(
  self : Count,
  occ : UInt64,
  parent : Step,
  incident : Array[UInt64],
) -> Reach? {
  let from = parent.from
  let parallel = incident.filter(id => {
    self.tree.joints.get(id) is Some(j) &&
    (
      (j.a.occurrence == from && j.b.occurrence == occ) ||
      (j.a.occurrence == occ && j.b.occurrence == from)
    )
  })
  if parallel.is_empty() || parallel.length() > MAX_LOOPS {
    return None
  }
  let around : Ids = SortedSet([parent.joint, ..parallel])
  let values = self.tree.unknowns(
    around,
    self.assembly,
    self.linked,
    nothing_held(),
  )
  if !values.is_empty() && values.length() <= MAX_LOOP_VALUES {
    Some({ values, closers: parallel, around, })
  } else {
    None
  }
}

///|
fn least(a : Int32, b : Int32) -> Int32 {
  if a < b {
    a
  } else {
    b
  }
}

///|
/// Corrects the tree's counts for the occurrences loops hold; returns those counted
/// (`loop_dof`).
fn Tree::loop_dof(
  self : Tree,
  closing : Array[UInt64],
  assembly : Assembly,
  vals : Values,
  dof : @sorted_map.SortedMap[UInt64, Int32],
) -> Ids {
  let recomputed : Ids = SortedSet([])
  if closing.length() > MAX_CLOSING {
    return recomputed
  }
  let linked = assembly.set_values()
  let all_groups = self.loop_groups(closing, assembly, linked)
  // The joints loops depend on, and those a link carries their values into.
  let relevant : Ids = SortedSet([])
  for group in all_groups {
    add_all(relevant, group.around)
    for v in group.touches {
      relevant.insert(v.0)
    }
  }
  for _ in 0..<MAX_LINK_PASSES {
    let more = []
    for l in assembly.links {
      if relevant.contains(l.a) && !relevant.contains(l.b) {
        more.push(l.b)
      }
    }
    if more.is_empty() {
      break
    }
    for id in more {
      relevant.insert(id)
    }
  }
  let groups = all_groups.filter(g => g.closing.length() <= MAX_LOOPS)
  let candidates : Ids = SortedSet([])
  let has_children : Ids = SortedSet([])
  for occ in self.order {
    if self.parent.get(occ) is Some(p) {
      has_children.insert(p.from)
      if relevant.contains(p.joint) || candidates.contains(p.from) {
        candidates.insert(occ)
      }
    }
  }
  let incident_closing : Map[UInt64, Array[UInt64]] = Map([])
  for id in closing {
    if self.joints.get(id) is Some(j) {
      incident_closing.get_or_init(j.a.occurrence, () => []).push(id)
      if j.a.occurrence != j.b.occurrence {
        incident_closing.get_or_init(j.b.occurrence, () => []).push(id)
      }
    }
  }
  let linked_joints : Ids = SortedSet([])
  for l in assembly.links {
    linked_joints.insert(l.a)
    linked_joints.insert(l.b)
  }
  let count = Count::new(
    self,
    assembly,
    vals,
    linked,
    groups,
    !candidates.is_empty(),
  )
  let mut loops : Array[SingleLoop]? = None
  let mut counted = 0
  for occ in self.order {
    guard candidates.contains(occ) && self.parent.get(occ) is Some(parent) else {
      continue
    }
    if count.spent > MAX_LOOP_WORK {
      break
    }
    let incident = incident_closing.get(occ).unwrap_or([])
    if !has_children.contains(occ) &&
      count.fixed_leaf_reach(occ, parent, incident, dof, linked_joints)
      is Some(reach) {
      let scale = self.loop_scale(reach.around, vals)
      if count.free_motion(reach, scale, One(occ)) is Some(free) {
        dof[occ] = least(free, 6)
        recomputed.insert(occ)
        continue
      }
    }
    let path = self.path(occ).1
    let full = count.loop_reach(path)
    if full is Some(reach) &&
      !reach.closers.is_empty() &&
      reach.values.length() <= MAX_LOOP_VALUES {
      counted += 1
      if counted > MAX_DOF_OCCURRENCES || count.spent > MAX_LOOP_WORK {
        break
      }
      let scale = self.loop_scale(reach.around, vals)
      if count.free_motion(reach, scale, One(occ)) is Some(free) {
        dof[occ] = least(free, 6)
        recomputed.insert(occ)
      }
      continue
    }
    // The loops are too many to count with: bounds from the ones nearest.
    let too_many = match full {
      None => true
      Some(reach) => reach.values.length() > MAX_LOOP_VALUES
    }
    if !(too_many ||
      !incident.is_empty() ||
      path.iter().any(id => relevant.contains(id))) {
      continue
    }
    counted += 1
    if counted > MAX_DOF_OCCURRENCES || count.spent > MAX_LOOP_WORK {
      break
    }
    let singles = match loops {
      Some(loops) => loops
      None => {
        let out = []
        for id in closing {
          if self.one_loop(id, assembly, linked) is Some((around, _)) {
            out.push({
              closing: id,
              around,
              vars: self.unknowns(around, assembly, linked, nothing_held()),
            })
          }
        }
        loops = Some(out)
        out
      }
    }
    if count.local_loop_reach(occ, path, singles, has_children) is Some(reach) {
      let scale = self.loop_scale(reach.around, vals)
      if count.free_motion(reach, scale, One(occ)) is Some(free) {
        let bound = least(free, 6)
        if dof.get(occ) is None || (dof.get(occ) is Some(d) && bound <= d) {
          dof[occ] = bound
          recomputed.insert(occ)
        }
      }
    }
    if dof.get(parent.from) is Some(above) &&
      count.parallel_pair_reach(occ, parent, incident) is Some(reach) {
      let scale = self.loop_scale(reach.around, vals)
      if count.free_motion(reach, scale, Against(parent.from, occ))
        is Some(free) {
        let bound = least(above + free, 6)
        dof[occ] = least(dof.get(occ).unwrap_or(bound), bound)
      }
    }
  }
  // Never more than what it hangs from has, plus its own joint's values.
  for occ in self.order {
    if self.parent.get(occ) is Some(p) &&
      dof.get(p.from) is Some(above) &&
      self.joints.get(p.joint) is Some(j) {
      let bound = least(above + j.kind.count(), 6)
      dof[occ] = least(dof.get(occ).unwrap_or(bound), bound)
    }
  }
  recomputed
}
