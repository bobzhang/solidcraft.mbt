// The JSON of a design, which holds its drawings.

///|
/// The most bytes of a design's JSON, those of a saved design.
const MAX_DESIGN : Int32 = 268_435_456

///|
/// The design's JSON.
fn design_root(design : @design.Design) -> Map[String, Json] raise DrawingError {
  let bytes = design.save() catch { e => raise Invalid(e.to_string()) }
  let text = if bytes is [.. b"PK\x03\x04", ..] {
    let archive = @zip.Archive::open(bytes) catch {
      e => raise Invalid("design container: \{e}")
    }
    guard archive.entries.search_by(e => e.name == "document.json") is Some(at) else {
      raise Invalid("design container: missing document.json")
    }
    archive.read(archive.entries[at], MAX_DESIGN) catch {
      e => raise Invalid("design container: \{e}")
    }
  } else {
    bytes
  }
  let text = match text {
    [.. b"\xEF\xBB\xBF", .. rest] => rest
    _ => text[:]
  }
  let text = @utf8.decode(text) catch {
    _ => raise Invalid("design file is not UTF-8 JSON")
  }
  // The design was opened: it nests no deeper than `parse` can go.
  let json = @json.parse(text, preserve_number_repr=true) catch {
    e => raise Invalid("not a SolidCraft design: \{e}")
  }
  guard json is Object(root) else {
    raise Invalid("not a SolidCraft design (expected a JSON object)")
  }
  root
}

///|
/// The drawings a design holds, by name and then id.
pub fn drawings_of(
  design : @design.Design,
) -> Array[Drawing] raise DrawingError {
  drawings_in(
    Json::array(design.drawings()) catch {
      e => raise Invalid(e.to_string())
    },
    files=part => design.blob(part) catch { e => raise Invalid(e.to_string()) },
  )
}

///|
/// Puts the drawings into the design in place of all it has.
pub fn keep_drawings(
  design : @design.Design,
  drawings : Array[Drawing],
) -> Unit raise DrawingError {
  require(
    drawings.length() <= MAX_DRAWINGS,
    "a design holds at most \{MAX_DRAWINGS} drawings",
  )
  let files = []
  for drawing in drawings {
    files.append(drawing.files())
  }
  design.set_drawings(drawings.map(d => d.to_json()), files~) catch {
    e => raise Invalid(e.to_string())
  }
}
