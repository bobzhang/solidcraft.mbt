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
}

///|
fn Makers::none() -> Makers {
  { nameless: Set([]), numbers: Set([]), revolves: None, }
}

///|
fn Run::makers(self : Run) -> Makers {
  let revolves : Set[String] = Set([])
  let made = { ..Makers::none(), revolves: Some(revolves), }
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
  guard numbered_maker(name) is Some(maker) else { return None }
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
