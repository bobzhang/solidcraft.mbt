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
/// The drawings, each as it is stored. One whose `id` comes before its `format` was last written
/// by SolidCraft or by this port after version 21.2.
pub fn Design::drawings(self : Design) -> Array[Json] raise DesignError {
  self.settle_for_walls()
  self.own_drawings()
}

///|
fn Design::own_drawings(self : Design) -> Array[Json] raise DesignError {
  if self.drawn is Some(drawings) {
    return drawings.copy()
  }
  let drawings = self.stored_drawings()
  if !drawings.is_empty() && self.drawn_by_solidcraft() {
    drawings.map(marked)
  } else {
    drawings
  }
}

///|
/// The drawings as the file has them.
fn Design::stored_drawings(self : Design) -> Array[Json] raise DesignError {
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
/// Give the design other drawings in place of all it has. Each has its id in `id`. `files` are what
/// their images name, `blobs/<SHA-256>.<extension>`; the design keeps them, and saves those a
/// drawing names then. A plain design with any is saved as a package.
///
/// `checked`: what of them could be on another wall than was meant has been looked for
/// (`drawings_of` of the package `drawing`). Otherwise each stays marked as it was.
pub fn Design::set_drawings(
  self : Design,
  drawings : Array[Json],
  files~ : Array[(String, Bytes)] = [],
  checked~ : Bool = true,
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
  for file in files {
    self.files[file.0] = file.1
  }
  let drawings = if checked { drawings.map(marked) } else { drawings.copy() }
  if self.archive is Some(_) {
    self.drawn = Some(drawings)
    self.edited = true
    self.drawings_came()
    return
  }
  let edits = self.edits()
  if !(drawings.is_empty() &&
    edits.places.field(edits.places.root(), "drawings") is None) {
    edits.set_field([], "drawings", Json::array(drawings))
    self.become(self.with_edits(edits), tell=false)
    self.drawings_came()
  }
}

///|
/// The files of the package for the drawings that were given, if any were.
fn Design::drawing_parts(
  self : Design,
) -> Array[(String, Bytes)]? raise DesignError {
  match self.drawn {
    Some(drawings) => Some(entries_of(drawings))
    // The cache that shows SolidCraft wrote them goes with this save: the mark says it then.
    None =>
      if self.archive is Some(archive) &&
        archive.entries.any(e => e.name.has_prefix(DRAWINGS)) &&
        self.drawn_by_solidcraft() {
        // Drawings that can't be read stay as they are, and don't keep the rest from being saved.
        Some(entries_of(self.drawings())) catch {
          _ => None
        }
      } else {
        None
      }
  }
}

///|
/// A file of a package for each drawing.
fn entries_of(
  drawings : Array[Json],
) -> Array[(String, Bytes)] raise DesignError {
  let parts = []
  for drawing in drawings {
    guard drawing is Object({ "id": String(id), .. }) else { continue }
    let bytes = @utf8.encode(drawing.stringify(indent=2))
    if bytes.length() > MAX_DRAWING {
      raise Invalid("the drawing \{id} is too large")
    }
    parts.push(("\{DRAWINGS}\{id}.json", bytes))
  }
  parts
}

///|
/// The files that the images of drawings name.
fn images_of(drawings : ArrayView[Json]) -> Set[String] {
  let out = Set([])
  for drawing in drawings {
    guard drawing is Object(fields) else { continue }
    for key in ["image_files", "images"] {
      guard fields.get(key) is Some(Array(images)) else { continue }
      for image in images {
        if image is Object({ "part": String(part), .. }) {
          out.insert(part)
        }
      }
    }
  }
  out
}

///|
/// The files given that the drawings, the canvases or the features name: `text` is the design's.
fn Design::new_files(
  self : Design,
  text : String,
) -> Map[String, Bytes] raise DesignError {
  let out = Map([])
  if self.files.is_empty() {
    return out
  }
  let named = images_of(self.drawn.unwrap_or([]))
  if parse(text) is Object(root) {
    for name in canvas_files(canvases_in(root)) {
      named.insert(name)
    }
    for name in feature_files(root) {
      named.insert(name)
    }
  }
  for name in named {
    if self.files.get(name) is Some(bytes) {
      out[name] = bytes
    }
  }
  out
}

///|
/// The files of the package that its own drawings had as images, its canvases as pictures, or its
/// features as what they hold, and that nothing names now, in any field: `text` is the design's.
fn Design::dropped_files(
  self : Design,
  archive : @zip.Archive,
  text : String,
) -> Set[String] raise DesignError {
  let before = Set([])
  let old = text_part(archive, "document.json", MAX_DESIGN)
  if old.contains("_blob\"") && parse(old) is Object(root) {
    for name in canvas_files(canvases_in(root)) {
      before.insert(name)
    }
    for name in feature_files(root) {
      before.insert(name)
    }
  }
  before.retain(name => name.has_prefix("blobs/") && !text.contains(name))
  if before.is_empty() && self.drawn is None {
    return before
  }
  let kept = []
  for entry in archive.entries {
    if entry.name.has_prefix(DRAWINGS) {
      kept.push(text_part(archive, entry.name, MAX_DRAWING))
    }
  }
  if self.drawn is Some(drawings) {
    for name in images_of(kept.map(d => parse(d))) {
      if name.has_prefix("blobs/") && !text.contains(name) {
        before.insert(name)
      }
    }
    kept.clear()
    kept.append(drawings.map(d => d.stringify()))
  }
  before.retain(name => !kept.any(d => d.contains(name)))
  before
}

///|
/// A plain design's file: its text, or a package when its drawings or canvases have pictures, or its
/// features meshes, whose files it was given, which a plain design can't hold.
fn Design::packed(
  self : Design,
  text : String,
  document : Bytes,
) -> Bytes raise DesignError {
  if self.files.is_empty() {
    return document
  }
  let plain = self.with_text(text)
  let drawings = plain.drawings()
  let canvases = plain.canvases()
  let drawn = images_of(drawings)
  let held = match parse(text) {
    Object(root) => feature_files(root)
    _ => Set([])
  }
  held.retain(name => self.files.contains(name))
  if drawn.is_empty() && canvas_files(canvases).is_empty() && held.is_empty() {
    return document
  }
  let files : Map[String, Bytes] = Map([])
  let edits = plain.edits()
  if !canvases.is_empty() {
    edits.set_field(
      [],
      "canvases",
      Json::array(canvases.map(c => canvas_packed(c, files))),
    )
  }
  let plain = plain.with_edits(edits)
  let edits = plain.edits()
  edits.thin_object([], name => name == "drawings")
  let parts : Array[(String, Bytes)] = [
    ("container.json", b"{\"format\":\"solidcraft-container/1\"}"),
    (
      "document.json",
      @utf8.encode(plain.parted(plain.with_edits(edits).text, files)),
    ),
  ]
  parts.append(entries_of(drawings))
  for name in drawn {
    guard self.files.get(name) is Some(bytes) else {
      raise Invalid("a drawing's image has lost its file `\{name}`")
    }
    files[name] = bytes
  }
  for name in held {
    if self.files.get(name) is Some(bytes) {
      files[name] = bytes
    }
  }
  for name in canvas_files(canvases) {
    guard self.files.get(name) is Some(bytes) else {
      raise Invalid("a canvas has lost its picture `\{name}`")
    }
    files[name] = bytes
  }
  for name, bytes in files {
    parts.push((name, bytes))
  }
  @zip.write(parts.map(part => (part.0, part.1[:]))) catch {
    e => raise Invalid(e.to_string())
  }
}
