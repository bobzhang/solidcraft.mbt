// New in this port, not ported. SolidCraft picks the wall of a chamfer's first size by the last
// digits of the faces' normals where the walls stand upright on each other. Those digits are the
// ones a wall was made with, until a step finds the round walls of a body anew.

///|
/// Whether step `f` leaves the round walls of its bodies as they were made, as measured in
/// SolidCraft for these kinds alone.
fn leaves_walls_exact(f : Feature) -> Bool {
  match f.kind {
    "box" | "cylinder" | "sphere" | "extrude" | "revolve" | "hole" =>
      f.text("operation", "new_body") is ("new_body" | "join" | "cut")
    "combine" => f.text("operation", "join") is ("join" | "cut")
    "move" | "shell" => true
    "pattern" =>
      f.fields.get("pattern") is Some(Object(p)) &&
      text_in(p, "type") is Some("rectangular" | "circular")
    _ => false
  }
}

///|
/// Whether no step up to `f` has found the round walls of body `name` anew: none that changed or
/// made it, nor one that did so to a body that may have gone into it since.
fn Run::exact_walls(self : Run, f : Feature, name : String) -> Bool {
  let anew : Set[String] = Set([])
  for g in self.document.features {
    if g.id == f.id {
      break
    }
    guard self.feature_bodies.get(g.id) is Some(names) else { continue }
    // What takes no other body in passes nothing on.
    let alone = g.kind is ("shell" | "hole") ||
      (g.kind == "move" && !is_on(g.fields, "copy")) ||
      (
        g.text("operation", "new_body") is "new_body" &&
        g.kind is ("box" | "cylinder" | "sphere" | "extrude" | "revolve")
      )
    if !leaves_walls_exact(g) || (!alone && !anew.is_empty()) {
      for one in names {
        anew.insert(one)
      }
    }
  }
  !anew.contains(name)
}
