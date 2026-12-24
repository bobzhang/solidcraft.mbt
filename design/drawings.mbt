// The technical drawings of a design: in plain JSON a list in the design, in a package a file for
// each, `drawings/<id>.json` (`crates/io/src/design/drawing.rs`). They are kept as JSON here; the
// package `drawing` reads and changes them.

///|
/// The largest file of a drawing.
const MAX_DRAWING : Int32 = 16 << 20

///|
/// The most drawings a design may have.
const MAX_DRAWINGS : Int32 = 1000

///|
const DRAWINGS : String = "drawings/"

///|
/// Whether `id` is spelled as the id of a drawing: 64 bits, not all 0, in 13 digits of
/// Crockford's base 32 (`crates/geom/src/ids.rs`). SolidCraft opens no design with another.
fn is_drawing_id(id : String) -> Bool {
  id.length() == 13 &&
  id is ['0'..<='9' | 'a'..<='f', ..] &&
  id
  .iter()
  .all(c => {
    c
    is ('0'..<='9'
    | 'a'..<='h'
    | 'j'
    | 'k'
    | 'm'
    | 'n'
    | 'p'..<='t'
    | 'v'..<='z')
  }) &&
  id.iter().any(c => c != '0')
}

///|
/// Raises for more drawings than a design may have.
fn check_drawing_count(count : Int32) -> Unit raise DesignError {
  if count > MAX_DRAWINGS {
    raise Invalid("a design holds at most \{MAX_DRAWINGS} drawings")
  }
}

///|
/// The drawings in the design's own JSON.
fn Design::inline_drawings(self : Design) -> Array[Json] raise DesignError {
  guard parse(self.text) is Object(root) else { return [] }
  match root.get("drawings") {
    None | Some(Null) => []
    Some(Array(drawings)) => drawings
    Some(_) => raise Invalid("damaged design: `drawings` is not a list")
  }
}

///|
/// The drawings, each as it is stored.
pub fn Design::drawings(self : Design) -> Array[Json] raise DesignError {
  if self.drawn is Some(drawings) {
    return drawings.copy()
  }
  let inline = self.inline_drawings()
  guard self.archive is Some(archive) else {
    check_drawing_count(inline.length())
    return inline
  }
  if !inline.is_empty() {
    bad_container(
      "ambiguous drawings in document.json and in their own entries",
    )
  }
  let entries = archive.entries.filter(e => e.name.has_prefix(DRAWINGS))
  check_drawing_count(entries.length())
  entries.map(entry => {
    let name = entry.name
    guard name[DRAWINGS.length():].strip_suffix(".json") is Some(id) &&
      is_drawing_id(id.to_owned()) else {
      bad_container("`\{name}` is not a drawing's entry")
    }
    let drawing = parse(text_part(archive, name, MAX_DRAWING)) catch {
      Invalid(why) => bad_container("`\{name}`: \{why}")
    }
    guard drawing is Object({ "id": String(own), .. }) && own == id.to_owned() else {
      bad_container("`\{name}` holds another drawing")
    }
    drawing
  })
}

///|
/// Give the design other drawings in place of all it has. Each has its id in `id`.
pub fn Design::set_drawings(
  self : Design,
  drawings : Array[Json],
) -> Unit raise DesignError {
  check_drawing_count(drawings.length())
  // What can't be read isn't replaced: it would be lost.
  let _ = self.drawings()
  let seen : Set[String] = Set([])
  for drawing in drawings {
    guard drawing is Object({ "id": String(id), .. }) && is_drawing_id(id) else {
      raise Invalid("a drawing has an id of 13 digits and letters")
    }
    if seen.contains(id) {
      raise Invalid("two drawings have the id \{id}")
    }
    seen.insert(id)
  }
  self.settle()
  if self.archive is Some(_) {
    self.drawn = Some(drawings.copy())
    self.edited = true
    return
  }
  let edits = self.edits()
  if !(drawings.is_empty() &&
    edits.places.field(edits.places.root(), "drawings") is None) {
    edits.set_field([], "drawings", Json::array(drawings.copy()))
    self.become(self.with_edits(edits))
  }
}

///|
/// The files of the package for the drawings that were given, if any were.
fn Design::drawing_parts(
  self : Design,
) -> Array[(String, Bytes)]? raise DesignError {
  guard self.drawn is Some(drawings) else { return None }
  let parts = []
  for drawing in drawings {
    guard drawing is Object({ "id": String(id), .. }) else { continue }
    let bytes = @utf8.encode(drawing.stringify(indent=2))
    if bytes.length() > MAX_DRAWING {
      raise Invalid("the drawing \{id} is too large")
    }
    parts.push(("\{DRAWINGS}\{id}.json", bytes))
  }
  Some(parts)
}
