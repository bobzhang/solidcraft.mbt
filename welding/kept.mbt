// Beads kept from one look at the design to the next, as long as nothing they are built from
// changes.

///|
priv struct Kept {
  settings : String
  parts : Array[(String, @brep.Brep)]
  built : @beads.Built
}

///|
let kept : Array[Kept] = []

///|
/// So many welds are kept.
const MOST_KEPT = 200

///|
fn World::has(self : World, parts : Array[(String, @brep.Brep)]) -> Bool {
  parts.length() == self.parts.length() &&
  self.parts
  .iter()
  .zip(parts.iter())
  .all(p => p.0.name == p.1.0 && physical_equal(p.0.brep, p.1.1))
}

///|
/// The beads of these settings among the parts as they are.
fn World::beads(
  self : World,
  settings : @weld.Settings,
) -> @beads.Built raise @beads.Refusal {
  let key = settings.to_json().stringify()
  if kept.iter().find_first(k => k.settings == key && self.has(k.parts))
    is Some(k) {
    return k.built.copy()
  }
  let built = @beads.build(settings, self.parts)
  // what lies among other parts is of no more use
  kept.retain(k => self.has(k.parts))
  if kept.length() >= MOST_KEPT {
    ignore(kept.remove(0))
  }
  kept.push({
    settings: key,
    parts: self.parts.map(p => (p.name, p.brep)),
    built,
  })
  built.copy()
}
