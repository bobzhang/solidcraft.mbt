// Faces no role names, known by their number in the body their step made (`F4:face:7`, from
// `from_origins` of `crates/doc/src/history_names.rs`). The numbers follow the order the
// original's kernel keeps a body's faces in, which this package has for some tools only: so of
// several such faces of one step, a name finds the one its pick lies on.

///|
/// What is known of the steps by whose faces no role names, each `F` and its number.
priv struct Makers {
  /// Those whose faces without a role are without one in the original too.
  nameless : Set[String]
  /// Those among them that number the same places as the original does.
  numbers : Set[String]
  /// The steps that turn a profile, whose sides were named otherwise once; by number alone.
  /// `None` where the steps aren't known.
  revolves : Set[String]?
  /// Whether a step makes or works on sheet metal.
  sheets : Bool
}

///|
fn Makers::none() -> Makers {
  { nameless: Set([]), numbers: Set([]), revolves: None, sheets: false, }
}

///|
fn Run::makers(self : Run) -> Makers {
  let revolves : Set[String] = Set([])
  let made = {
    ..Makers::none(),
    revolves: Some(revolves),
    sheets: self.document.features.any(f => f.kind.has_prefix("sheet_")),
  }
  for f in self.document.features {
    match f.kind {
      "torus" | "wedge" => {
        made.nameless.insert("F\{f.id}")
        made.numbers.insert("F\{f.id}")
      }
      "revolve" => revolves.insert(f.id.to_string())
      "surface_revolve" => {
        revolves.insert(f.id.to_string())
        made.nameless.insert("F\{f.id}")
      }
      "coil" | "sweep" => made.nameless.insert("F\{f.id}")
      _ => ()
    }
  }
  made
}

///|
/// The step that numbered the face, of a name or of a piece's.
fn numbered_maker(name : String) -> String? {
  let (core, _) = instance_suffix(name)
  guard strip_piece(core).split_once(":face:") is Some((maker, place)) &&
    maker.strip_prefix("F") is Some(id) &&
    all_digits(place) else {
    return None
  }
  if all_digits(id) {
    return Some(maker.to_owned())
  }
  // a frame member's face has its member's id, and what cut it, before the number
  guard id.split_once(":") is Some((step, _)) && all_digits(step) else {
    return None
  }
  Some("F\{step}")
}

///|
/// The step that made a drilled hole's wall or floor named by its part (`F5:bore:side:0#1`), away
/// from any sketch point; of a copy (`F5:bore:side:0@F6.1`) the step that copied it. In a sheet
/// such a face has a number instead; designs this port saved before it knew that name it so.
fn drilled_maker(name : String) -> String? {
  let (core, copy) = instance_suffix(strip_piece(name))
  guard strip_piece(core).split_once(":") is Some((maker, part)) &&
    maker.strip_prefix("F") is Some(id) &&
    all_digits(id) &&
    ["bore:", "cbore:", "csink:"].any(x => part.has_prefix(x)) else {
    return None
  }
  if copy.rev_split_once("@") is Some((_, last)) &&
    last.split_once(".") is Some((copier, _)) {
    return Some(copier.to_owned())
  }
  Some(maker.to_owned())
}

///|
/// An edge's name with each such face of a step that has only numbered ones here written as one of
/// those, for `numbered` to tell which.
fn EdgeTable::by_number(self : EdgeTable, name : String) -> String {
  let plain = strip_edge_number(name)
  guard plain.split_once("|") is Some((a, b)) && !b.contains("|") else {
    return name
  }
  let mut changed = false
  let sides = [a.to_owned(), b.to_owned()].map(side => {
    guard drilled_maker(side) is Some(maker) &&
      self.faces.any(f => numbered_maker(f.name) == Some(maker)) &&
      !self.faces.any(f => drilled_maker(f.name) == Some(maker)) else {
      return side
    }
    changed = true
    "\{maker}:face:0"
  })
  if !changed {
    return name
  }
  if sides[1].lexical_compare(sides[0]) < 0 {
    "\{sides[1]}|\{sides[0]}"
  } else {
    "\{sides[0]}|\{sides[1]}"
  }
}

///|
/// The name with every number of such a face left out, to compare all but those.
fn numbers_out(name : String) -> String {
  let parts = name.split(":face:").map(x => x.to_owned()).to_array()
  let out = StringBuilder()
  for i, part in parts {
    if i == 0 {
      out.write_string(part)
      continue
    }
    let mut k = 0
    while k < part.length() && part[k] is ('0'..<='9') {
      k += 1
    }
    out.write_string(":face:")
    out.write_string(part[k:].to_owned())
  }
  out.to_string()
}

///|
/// The face among `bodies` a name with a number means: the only one its step has, or that the
/// pick `p` lies on. `None` for any other name, or one with no face to choose from.
fn FaceFinder::numbered(
  self : FaceFinder,
  bodies : Array[Int32],
  name : String,
  p : @values.Vec3,
) -> FaceLookup? raise Failure {
  let maker = match (numbered_maker(name), drilled_maker(name)) {
    (Some(maker), _) => maker
    (None, Some(maker)) =>
      // only where the hole has no face named by its part
      if bodies.any(b => {
          self.table(b).faces.any(face => {
            drilled_maker(face.name) == Some(maker)
          })
        }) {
        return None
      } else {
        maker
      }
    _ => return None
  }
  let core = strip_piece(instance_suffix(name).0)
  let all = []
  let mut same = false
  for b in bodies {
    for i, face in self.table(b).faces {
      if !face.verified && numbered_maker(face.name) == Some(maker) {
        all.push((b, i))
        same = same || strip_piece(instance_suffix(face.name).0) == core
      }
    }
  }
  if all.is_empty() {
    return None
  }
  // Where the numbers aren't the original's, one that isn't here says nothing.
  let known = self.run.makers().numbers.contains(maker)
  if known && !same {
    return Some(Gone)
  }
  if same && all is [(b, i)] {
    return Some(At(b, i))
  }
  let on : Array[(Int32, Int32)] = []
  for b in bodies {
    let own = all.filter(x => x.0 == b).map(x => x.1)
    if !own.is_empty() {
      for i in self.on(b, own, p, on_reach) {
        if !on.any(y => y.0 == b && self.halves(b, y.1).contains(i)) {
          on.push((b, i))
        }
      }
    }
  }
  guard on is [(b, i)] else {
    raise NotCovered("finding the face `\{elided(name)}` again")
  }
  let face = self.table(b).faces[i]
  if face.name != name && face.before() != face.name && face.before() == name {
    say_of_pick("face", name)
  }
  // A sweep's walls round a corner of its path are numbered in another order there.
  if self.run.document.features.any(g => {
      g.kind == "sweep" && "F\{g.id}" == maker
    }) {
    let why = "face `\{elided(name)}` was found by where it was picked: SolidCraft may count this sweep's faces in another order; check it"
    if !self.run.notes.contains(why) {
      self.run.notes.push(why)
    }
  }
  Some(At(b, i))
}

///|
/// The edge a name with such numbers means, as `FaceFinder::numbered` finds a face.
fn EdgeTable::numbered(
  self : EdgeTable,
  name : String,
  near : @values.Vec3,
) -> Lookup? {
  guard name.contains(":face:") else { return None }
  let mut lost = false
  let mut several = false
  let sides = [strip_edge_number(name)]
  for both in ways_to_split(name) {
    sides.push(both.0)
    sides.push(both.1)
  }
  for side in sides {
    guard numbered_maker(side) is Some(maker) else { continue }
    let core = strip_piece(instance_suffix(side).0)
    let own = self.faces.filter(f => {
      !f.verified && numbered_maker(f.name) == Some(maker)
    })
    if own.length() > 1 {
      several = true
    }
    if !own.is_empty() &&
      !own.any(f => strip_piece(instance_suffix(f.name).0) == core) {
      if self.makers.numbers.contains(maker) {
        lost = true
      } else {
        several = true
      }
    }
  }
  if lost {
    return Some(Gone)
  }
  if !several {
    return None
  }
  let wanted = numbers_out(strip_edge_number(name))
  let on = []
  for i, own in self.names {
    if own.contains(":face:") &&
      numbers_out(strip_edge_number(own)) == wanted &&
      self.distance(i, near) < self.reach() {
      on.push(i)
    }
  }
  if on is [edge] {
    if self.names[edge] != name &&
      self.faces.any(face => face.before() != face.name) &&
      former_edge_names(self.brep, self.faces).get(edge) == Some(name) {
      say_of_pick("edge", name)
    }
    Some(One({ edge, point: near, verified: false, on_point: true, }))
  } else {
    Some(Unsure)
  }
}

///|
/// Whether `face` may be the one called `name` up to version 21, which gave the faces a cut leaves
/// in sheet metal names from the cut's tool (`F6:side:l3@F7.1`, `F11:point:p1:bore:side:0#1`):
/// they have numbers of the step that cut them, as in SolidCraft.
fn Makers::may_have_been(self : Makers, face : FaceName, name : String) -> Bool {
  if face.was(name) {
    return true
  }
  guard self.sheets &&
    !face.verified &&
    numbered_maker(face.name) is Some(maker) else {
    return false
  }
  if numbered_maker(name) is Some(_) {
    return strip_piece(face.name) != strip_piece(name)
  }
  let (core, copy) = instance_suffix(strip_piece(name))
  let step = if copy == "" {
    core
  } else {
    copy[copy.rev_find("@").unwrap_or(0) + 1:].to_owned()
  }
  step.has_prefix("\{maker}:") || step.has_prefix("\{maker}.")
}
