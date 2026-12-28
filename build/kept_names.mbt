// The names bodies keep when steps before them come and go: `Session::pin_body_names` of
// crates/engine/src/lib.rs.

///|
/// Writes down in the design the names its bodies have now, so that they keep them when a step is
/// left out or deleted. SolidCraft does so when it opens a design, and with every change; here it
/// is for whoever is about to leave a step out. Says whether anything was written.
///
/// `leaving` are the steps about to be left out. From the first of those on that numbers its bodies
/// itself, the members of frames keep their names too, by their places (`counted_names_from` of
/// crates/engine/src/cmd/edit.rs).
///
/// Names that may not be SolidCraft's aren't written: from the first step on that can't be
/// rebuilt, and names in doubt. Nor are those of a pattern of several bodies, of a mirror or a
/// pattern that left bodies out, and of plates at frame ends and joints, which SolidCraft orders by
/// what they are of.
pub fn Model::keep_names(
  self : Model,
  leaving~ : Array[UInt64] = [],
) -> Bool raise @design.DesignError {
  let names : Map[UInt64, Array[String]] = Map([])
  let mut parted = false
  for i, r in self.results {
    if r.outcome is NotCovered(_) {
      break
    }
    guard r.outcome is Made && self.run.document.features.get(i) is Some(f) else {
      continue
    }
    parted = parted ||
      (
        leaving.contains(f.id) &&
        f.numbers_a_body(r.after.filter(b => b.feature == f.id).length())
      )
    if f.kind is ("frame_end_plate" | "frame_joint_plate") ||
      (f.kind == "frame_member" && !parted) {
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

///|
/// Whether one of the `made` bodies of the step has neither a stored name nor one numbered after
/// the step's first (`counted` of crates/engine/src/cmd/browser.rs).
fn Feature::numbers_a_body(self : Feature, made : Int32) -> Bool {
  let blank = (i : Int32) => {
    match self.body_names.get(i) {
      Some(n) => n.trim().is_empty()
      None => true
    }
  }
  for i in 0..<made {
    if blank(i) &&
      (
        is_on(self.fields, "shell_piece_order") ||
        i < self.body_names.length() ||
        blank(0)
      ) {
      return true
    }
  }
  false
}
