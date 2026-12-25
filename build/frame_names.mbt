// What a page asks of frames as it makes them and puts steps on their members. Ported from `member_pins` of
// `crates/engine/src/cmd/browser.rs`, and `member_body` and the pinning of names of `crates/engine/src/cmd/frame.rs`.

///|
/// The name each member of a new Frame Member is saved with, by its line, pair or piece of a crossing line:
/// what `names` is as the step is made. A piece that has no body has one too; one split off where another tube
/// overlaps it has none. Empty for a step that is no Frame Member, was not built, or names its bodies by place.
pub fn Model::new_frame_names(
  self : Model,
  feature : UInt64,
) -> Map[String, String] {
  match self.run.frame_names.get(feature) {
    Some(names) => names.copy()
    None => Map([])
  }
}

///|
/// The names a Frame Member's bodies have now, by member: what goes into its `names`, beside those it has,
/// and takes the place of its `body_names`, before a cap or a plate is put on it. Empty when they don't pair up.
pub fn Model::frame_names(
  self : Model,
  feature : UInt64,
) -> Map[String, String] {
  let none : Map[String, String] = Map([])
  guard self.run.document.feature(feature) is Some(f) &&
    f.kind == "frame_member" &&
    self.run.frames.get(feature) is Some(lines) else {
    return none
  }
  let made : Array[(String, String)] = []
  for r in self.run.frame_members {
    if r.feature == feature {
      made.push((r.line, r.body))
    }
  }
  for r in self.run.frame_paths {
    if r.feature == feature {
      made.push((r.line, r.body))
    }
  }
  let names : Map[String, String] = Map([])
  if field(f.fields, "names") is Some(Object(kept)) {
    for line, name in kept {
      if name is String(name) {
        names[line] = name
      }
    }
  }
  let by_place = !f.body_names.is_empty()
  if made.length() != lines.length() || made.any(m => !lines.contains(m.0)) {
    if by_place {
      return none
    }
    let pinned : Map[String, String] = Map([])
    for line in lines {
      if names.get(line) is Some(name) {
        pinned[line] = name
      }
    }
    for m in made {
      // A tube cut in three or more pieces by one other gives its later pieces one name.
      if !pinned.contains(m.0) && !pinned.values().any(name => name == m.1) {
        pinned[m.0] = m.1
      }
    }
    let twice = made.any(m => {
      pinned.values().filter(name => name == m.1).count() > 1
    })
    return if twice { none } else { pinned }
  }
  // A body with another member's pinned name was made for that member.
  if !by_place {
    let pinned = lines.filter_map(line => names.get(line))
    for i, line in lines {
      if names.get(line) != Some(made[i].1) && pinned.contains(made[i].1) {
        return none
      }
    }
  }
  Map::from_array(lines.mapi((i, line) => (line, made[i].1)))
}

///|
/// The Frame Member that made a body there is at the marker, and which of its members it is (`member_body`).
pub fn Model::frame_member_of(self : Model, body : String) -> (UInt64, String)? {
  let name = body.trim().to_owned()
  guard self.own_bodies().iter().find_first(b => b.name == name) is Some(b) &&
    self.run.line_of_body(b.feature, name) is Some(line) else {
    return None
  }
  Some((b.feature, line))
}
