// Steps that find one of a face's pieces by a number that hangs on rounding.

///|
/// Says so where the step found a face, or an edge of one, by such a number and the place stored
/// with it doesn't tell which piece it is: SolidCraft may have numbered them the other way round.
fn Run::note_level_names(self : Run, before : Array[Body]) -> Unit {
  let doubtful = self.notes.filter(n => n.contains("was found by geometry"))
  if doubtful.is_empty() {
    return
  }
  let said : Set[String] = Set([])
  for body in before {
    for face in body.shape.faces {
      let name = elided(face.name)
      if face.level &&
        !said.contains(name) &&
        doubtful.any(note => speaks_of(note, name)) {
        said.insert(name)
        self.notes.push(
          "rounding decides which piece of a face is `\{name}`: in SolidCraft it may be another one",
        )
      }
    }
  }
}

///|
/// Whether `text` has the name of a piece, `name`, in it with its whole number.
fn speaks_of(text : String, name : String) -> Bool {
  let mut rest = text[:]
  while rest.find(name) is Some(at) {
    let next = rest[at + name.length():]
    if !(next.get_char(0) is Some('0'..<='9')) {
      return true
    }
    rest = next
  } nobreak {
    false
  }
}
