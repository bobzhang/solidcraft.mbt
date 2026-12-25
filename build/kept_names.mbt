// The names bodies keep when steps before them come and go: `Session::pin_body_names` of
// crates/engine/src/lib.rs.

///|
/// Writes down in the design the names its bodies have now, so that they keep them when a step is
/// left out or deleted. SolidCraft does so when it opens a design, and with every change; here it
/// is for whoever is about to leave a step out. Says whether anything was written.
///
/// Names that may not be SolidCraft's aren't written: from the first step on that can't be
/// rebuilt, and names in doubt. Nor are those of a pattern of several bodies, of a mirror or a
/// pattern that left bodies out, and of plates at frame ends and joints, which SolidCraft orders by
/// what they are of.
pub fn Model::keep_names(self : Model) -> Bool raise @design.DesignError {
  let names : Map[UInt64, Array[String]] = Map([])
  for i, r in self.results {
    if r.outcome is NotCovered(_) {
      break
    }
    guard r.outcome is Made && self.run.document.features.get(i) is Some(f) else {
      continue
    }
    if f.kind is ("frame_member" | "frame_end_plate" | "frame_joint_plate") {
      continue
    }
    let sources = f.names("bodies").length() catch { _ => continue }
    if f.kind == "pattern" && sources > 1 {
      continue
    }
    let made = r.after.filter(b => b.feature == f.id)
    if made.is_empty() ||
      made.any(b => b.name_note is Some(_)) ||
      (f.kind == "mirror" && made.length() < sources) {
      continue
    }
    let made = made.map(b => b.name)
    // what is stored past them stays
    if f.kind != "import" &&
      made.length() <= f.body_names.length() &&
      made.mapi((k, n) => f.body_names[k] == n).all(same => same) {
      continue
    }
    names[f.id] = made
  }
  if names.is_empty() {
    return false
  }
  self.design.keep_body_names(names)
  true
}
