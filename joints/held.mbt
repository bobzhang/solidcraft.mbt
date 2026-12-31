// Parts that stay where a captured position puts them, whatever their joints say.

///|
/// The occurrences that rigid joints and rigid groups tie to the root or a grounded one, directly or
/// through others: a captured move doesn't hold them (`tied_to_fixed`).
pub fn Setting::tied(
  self : Setting,
  assembly : Assembly,
) -> @sorted_set.SortedSet[UInt64] {
  let (setting, assembly) = self.active(assembly)
  let joined : Map[UInt64, Array[UInt64]] = Map([])
  let join = (a : UInt64, b : UInt64) => {
    match joined.get(a) {
      Some(list) => list.push(b)
      None => joined[a] = [b]
    }
  }
  let rigid = assembly.joints.filter(j => !j.suppressed && j.kind is Rigid)
  for j in [..rigid, ..setting.rigid_group_joints(assembly)] {
    join(j.a.occurrence, j.b.occurrence)
    join(j.b.occurrence, j.a.occurrence)
  }
  let out : Ids = SortedSet([])
  let walk = [0UL, ..setting.parts.filter(p => p.grounded).map(p => p.id)]
  while walk.pop() is Some(occ) {
    if joined.get(occ) is Some(next) && !out.contains(occ) {
      out.insert(occ)
      walk.append(next)
    }
  }
  out
}

///|
/// The solution without what it says of the parts `held`.
pub fn Solution::holding(self : Solution, held : (UInt64) -> Bool) -> Solution {
  let world : Worlds = SortedMap([])
  for occ, m in self.world {
    if !held(occ) {
      world[occ] = m
    }
  }
  { ..self, world, }
}

///|
/// The joints whose two parts stand otherwise to each other than a solution of them has it.
pub fn Setting::apart(
  self : Setting,
  assembly : Assembly,
  solution : Solution,
) -> Array[UInt64] {
  let index = Index::of(self)
  let there = (occ : UInt64) => {
    match solution.world.get(occ) {
      Some(m) => m
      None => index.world(occ)
    }
  }
  assembly.joints.filter_map(j => {
    let (a, b) = (j.a.occurrence, j.b.occurrence)
    guard !j.suppressed &&
      index.world(a).inverse() is Some(now) &&
      there(a).inverse() is Some(solved) else {
      return None
    }
    if placement_moved(now.times(index.world(b)), solved.times(there(b))) {
      Some(j.id)
    } else {
      None
    }
  })
}
