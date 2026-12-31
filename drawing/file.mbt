// A drawing in a file of its own, as a template is saved: crates/io/src/design/drawing.rs.

///|
const DRAWING_PART : String = "drawing.json"

///|
/// The largest drawing read from a file.
const MAX_DRAWING_FILE : Int32 = 256 << 20

///|
/// The drawing as a file: a package with its record.
pub fn Drawing::to_file(self : Drawing) -> Bytes raise DrawingError {
  let container : Json = {
    "content": "drawing",
    "format": "solidcraft-container/1",
  }
  let parts : Array[(String, BytesView)] = [
    (DRAWING_PART, @utf8.encode(self.to_json().stringify())),
    ("container.json", @utf8.encode(container.stringify())),
  ]
  for file in self.files() {
    parts.push((file.0, file.1))
  }
  @zip.write(parts) catch {
    e => raise Invalid("\{self.name} not saved: \{e}")
  }
}

///|
/// Reads a drawing's file: a package or plain JSON.
pub fn Drawing::of_file(bytes : BytesView) -> Drawing raise DrawingError {
  require(bytes.length() <= MAX_DRAWING_FILE, "drawing file too large")
  let not_text = "drawing file is not UTF-8"
  guard bytes is [.. b"PK\x03\x04", ..] else {
    let text = @utf8.decode(bytes, ignore_bom=true) catch {
      _ => raise Invalid(not_text)
    }
    return read_text(text, _ => None)
  }
  let bad = (why : String) => Invalid("design container: \{why}")
  let archive = @zip.Archive::open(bytes) catch {
    e => raise bad(e.to_string())
  }
  if archive.has_duplicate_names {
    raise bad("duplicate or invalid archive entry")
  }
  let part = (name : String, limit : Int32) => {
    guard archive.entries.iter().find_first(e => e.name == name) is Some(entry) else {
      raise bad("missing \{name}")
    }
    let bytes = archive.read(entry, limit) catch {
      e => raise bad(e.to_string())
    }
    @utf8.decode(bytes) catch {
      _ => raise Invalid(not_text)
    }
  }
  let container = part("container.json", 4096)
  let container = @json.parse(container) catch {
    _ => raise bad("container.json is not JSON")
  }
  guard container is Object(fields) &&
    fields.get("format") is Some(String(format)) &&
    (
      format == "solvecraft-container/1" ||
      (
        format.strip_prefix("solidcraft-container/") is Some(version) &&
        !version.is_empty() &&
        version.iter().all(c => c is ('0'..<='9'))
      )
    ) else {
    raise bad("unsupported container version")
  }
  let holds_a_design = archive.entries
    .iter()
    .any(e => e.name == "document.json")
  match fields.get("content") {
    Some(String("drawing")) =>
      if holds_a_design {
        raise bad("a drawing container also holds a design's document.json")
      }
    Some(other) if !holds_a_design =>
      raise bad(
        "it holds \{other.stringify()}, which this version doesn't know: update SolidCraft to open it",
      )
    _ => raise Invalid(A_DESIGN)
  }
  read_text(part(DRAWING_PART, MAX_DRAWING_FILE), name => {
    match archive.entries.iter().find_first(e => e.name == name) {
      Some(entry) =>
        Some(archive.read(entry, MAX_IMAGE_BYTES)) catch {
          e => raise bad(e.to_string())
        }
      None => None
    }
  })
}

///|
const A_DESIGN : String = "this file is a SolidCraft design, not a drawing: open it as a design"

///|
fn read_text(
  text : String,
  files : (String) -> Bytes? raise DrawingError,
) -> Drawing raise DrawingError {
  let json = @json.parse(text) catch {
    e => raise Invalid("damaged drawing: \{e}")
  }
  guard json is Object({ "format": String(format), .. }) &&
    format.has_prefix(FORMAT_PREFIX) else {
    raise Invalid(A_DESIGN)
  }
  Drawing::read(with_old_names_marked(json), files~)
}

///|
/// Reads a template's file, held to a template's rules.
pub fn read_template(bytes : BytesView) -> Drawing raise DrawingError {
  let template = Drawing::of_file(bytes)
  template.check_template()
  template
}
