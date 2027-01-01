// Which program wrote the drawings of a file. Up to version 21.2 this port named opposite walls of
// some cuts in sheet metal the other way round than SolidCraft does, so what a drawing of such a
// version is on has to be looked at. Not in the original.

///|
/// The drawing with its id before all else. SolidCraft and this port up to version 21.2 always write
/// `format` first, so such a drawing was last written by a later version of this port.
fn marked(drawing : Json) -> Json {
  guard drawing is Object(fields) && fields.get("id") is Some(id) else {
    return drawing
  }
  let out : Map[String, Json] = Map([("id", id)])
  for key, value in fields {
    if key != "id" {
      out[key] = value
    }
  }
  Json::object(out)
}

///|
/// Whether the text of a plain design's list of drawings is as SolidCraft writes it: over several
/// lines, with a list of numbers on one, `[210.0, 148.5]`. This port wrote it without any space, or
/// each number on a line of its own. A list without such numbers doesn't tell.
fn laid_out_by_solidcraft(text : StringView) -> Bool {
  guard text is ['[', '\n' | '\r', ..] else { return false }
  let mut quoted = false
  let mut told = false
  // How many numbers the innermost list has had so far, when it has nothing else in it.
  let mut numbers = -1
  let mut i = 0
  let blank = (c : UInt16) => c is (' ' | '\n' | '\r' | '\t')
  while i < text.length() {
    let c = text[i]
    if quoted {
      if c == '\\' {
        i += 1
      } else if c == '"' {
        quoted = false
      }
      i += 1
      continue
    }
    match c {
      '"' => {
        quoted = true
        numbers = -1
      }
      '[' => numbers = 0
      ']' | '{' | '}' => numbers = -1
      '-' | '0'..<='9' if numbers >= 0 => {
        // On the line of its bracket, or after a comma and one space.
        let before = text[i - 1]
        if numbers == 0 {
          if before != '[' {
            return false
          }
        } else {
          if before != ' ' || text[i - 2] != ',' {
            return false
          }
          told = true
        }
        numbers += 1
        while i < text.length() && !(text[i] is (',' | ']')) && !blank(text[i]) {
          i += 1
        }
        continue
      }
      _ => ()
    }
    i += 1
  }
  told
}

///|
/// Whether SolidCraft was surely the last to change the drawings the file came with. In a package it
/// leaves a cache, which this port drops with every change. That says who wrote the file, not who made
/// the names: what version 21.2 put on a wall and SolidCraft saved again counts as SolidCraft's, and is
/// shown where SolidCraft shows it.
fn Design::drawn_by_solidcraft(self : Design) -> Bool {
  match self.archive {
    Some(archive) => archive.entries.any(e => e.name.has_prefix("cache/"))
    None => {
      let places = self.edits().places
      match places.field(places.root(), "drawings") {
        Some(place) => laid_out_by_solidcraft(self.text[place.start:place.end])
        None => false
      }
    }
  }
}

///|
/// Whether it has been told which walls the drawings of a design are on.
priv enum WallsTold {
  NotAsked
  Told
  /// Not all of them, with these steps suppressed: a wall isn't there then.
  Without(Array[UInt64])
}

///|
/// The drawings with their walls told, for `tell_walls_by`.
pub(all) struct ToldWalls {
  /// Every drawing of the design, in its order.
  drawings : Array[Json]
  /// The files of their images, as `set_drawings` takes them.
  files : Array[(String, Bytes)]
  /// Not all walls are in the model.
  incomplete : Bool
}

///|
/// What tells which walls the drawings of a design are on: none when there is nothing to tell.
/// It needs the bodies, so the package `drawing` gives it.
let teller : Ref[((Design) -> ToldWalls?)?] = Ref(None)

///|
/// Let `tell` say, before the first change of a design, which walls its drawings are on. After a change
/// it can't be told as surely: the values that the drawings hold are of the design as it was.
pub fn tell_walls_by(tell : (Design) -> ToldWalls?) -> Unit {
  teller.val = Some(tell)
}

///|
/// Whether there may be walls to tell that nobody was asked for.
fn Design::walls_to_ask(self : Design) -> Bool {
  match self.walls_told {
    NotAsked => true
    Told => false
    Without(steps) => self.suppressed_steps() != steps
  }
}

///|
fn Design::suppressed_steps(self : Design) -> Array[UInt64] {
  guard (Some(self.root()) catch { _ => None }) is Some(root) else { return [] }
  let steps = []
  for f in features_of(root) {
    if f.get("suppressed") is Some(True) {
      steps.push(id_at(f, "id").unwrap_or(0))
    }
  }
  steps
}

///|
/// The design with the walls told that its drawings are on. They are told by the model as it was before
/// any change, however many designs were made in between, and for the drawings as they are now.
fn Design::with_walls_told(self : Design) -> Design {
  guard teller.val is Some(tell) && self.walls_to_ask() else { return self }
  let drawings = self.own_drawings() catch { _ => return self }
  if drawings.is_empty() {
    return self
  }
  // Whatever comes of it, nobody is asked about the same again: the drawings stay marked as they are.
  let asked = { ..self, walls_told: Told, unchanged: None, }
  try {
    let before = asked
      .with_text(self.unchanged.unwrap_or(self.text))
      .with_drawings(drawings)
    guard tell(before) is Some({ drawings: told, files, incomplete, }) &&
      told.length() == drawings.length() else {
      return asked
    }
    for file in files {
      asked.files[file.0] = file.1
    }
    let out = asked.with_drawings(told)
    if incomplete {
      { ..out, walls_told: Without(before.suppressed_steps()), }
    } else {
      out
    }
  } catch {
    _ => asked
  }
}

///|
fn Design::with_drawings(
  self : Design,
  drawings : Array[Json],
) -> Design raise DesignError {
  if self.archive is Some(_) {
    return { ..self, drawn: Some(drawings), edited: true, }
  }
  let edits = self.edits()
  edits.set_field([], "drawings", Json::array(drawings))
  self.with_edits(edits)
}

///|
/// Other drawings were given: they are on the model as it is now.
fn Design::drawings_came(self : Design) -> Unit {
  self.unchanged = None
  if self.walls_told is Told {
    self.walls_told = NotAsked
  }
}

///|
/// Tell the walls when the model was changed and nobody has asked yet: in a copy, or by replaced
/// sketches, which go into the text only later.
fn Design::settle_for_walls(self : Design) -> Unit raise DesignError {
  guard teller.val is Some(_) &&
    self.walls_to_ask() &&
    !(self.own_drawings() catch { _ => [] }).is_empty() else {
    return
  }
  if !self.pending().is_empty() {
    self.settle()
  } else if self.unchanged is Some(_) {
    self.become({ ..self, })
  }
}
