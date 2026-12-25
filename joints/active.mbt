///|
/// What the solver takes of a design: without the occurrences that aren't placed now and what
/// says something of them (`active_assembly`).
fn Setting::active(self : Setting, assembly : Assembly) -> (Setting, Assembly) {
  if self.inactive.is_empty() {
    return (self, assembly)
  }
  let out : Ids = SortedSet(self.inactive)
  let left = (id : UInt64) => !out.contains(id)
  let side = (o : Origin) => left(o.occurrence) && o.inside.all(left)
  let joints = assembly.joints.filter(j => side(j.a) && side(j.b))
  let gone : Ids = SortedSet([])
  for j in assembly.joints {
    if !(side(j.a) && side(j.b)) {
      gone.insert(j.id)
    }
  }
  let flexible = (of : Map[UInt64, Array[UInt64]]) => {
    let kept : Map[UInt64, Array[UInt64]] = Map([])
    for id, joints in of {
      if left(id) {
        kept[id] = joints
      }
    }
    kept
  }
  (
    {
      ..self,
      parts: self.parts.filter(p => left(p.id)),
      inactive: [],
      trees: self.trees.map(t => {
        ..t,
        flexible: flexible(t.flexible),
        nested: t.nested.filter(left),
      }),
      poses: self.poses.filter(p => {
        left(p.occurrence) && left(p.inner) && p.through.all(left)
      }),
    },
    {
      ..assembly,
      joints,
      links: assembly.links.filter(l => {
        !gone.contains(l.a) && !gone.contains(l.b)
      }),
      rigid_groups: assembly.rigid_groups.map(g => {
        ..g,
        members: g.members.filter(left),
      }),
    },
  )
}

///|
/// The joints whose parts are placed now, and what else the design says of those.
pub fn Setting::placed_joints(self : Setting, assembly : Assembly) -> Assembly {
  self.active(assembly).1
}
