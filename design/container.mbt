// The package a design is saved in: a ZIP file whose `document.json` is the design,
// with what is not text (meshes, STEP, pictures) in files beside it. Ported from
// `crates/format/src/container.rs` and the reading in `crates/io/src/design.rs`.
//
// Not ported: the files beside the design are not looked into (nor is a blob compared
// with the SHA-256 in its name). They are only copied.

///|
/// The largest design, and the largest file of a package but for STEP and meshes.
const MAX_DESIGN : Int32 = 256 << 20

///|
/// The largest STEP text or mesh in a package.
const MAX_STEP : Int32 = 512 << 20

///|
/// All files of a package.
const MAX_EXPANDED : Int32 = MAX_DESIGN + MAX_STEP

///|
const MAX_ENTRIES : Int32 = 10000

///|
/// Raised for a file that is no design, or a damaged one. It shows as its message.
#derive(Eq, Debug)
pub(all) suberror DesignError {
  Invalid(String)
}

///|
pub impl Show for DesignError with fn output(self, logger) {
  let Invalid(why) = self
  logger.write_string(why)
}

///|
pub extend DesignError with Show::{to_string}

///|
fn[T] bad_container(why : String) -> T raise DesignError {
  raise Invalid("design container: \{why}")
}

///|
/// The largest that the file `name` of a package may be.
fn part_limit(name : String) -> Int32 {
  if name.has_suffix(".step") ||
    name.has_suffix(".records") ||
    name.has_suffix(".mesh") {
    MAX_STEP
  } else {
    MAX_DESIGN
  }
}

///|
/// Is it the start of a package.
fn is_container(bytes : BytesView) -> Bool {
  bytes is [.. b"PK\x03\x04", ..]
}

///|
/// Open a package and check the names and sizes of its files.
fn open_container(bytes : BytesView) -> @zip.Archive raise DesignError {
  let archive = @zip.Archive::open(bytes) catch {
    e => bad_container(e.to_string())
  }
  if archive.entries.length() > MAX_ENTRIES {
    bad_container("too many entries")
  }
  if archive.has_duplicate_names {
    bad_container("duplicate or invalid archive entry")
  }
  let mut total = 0UL
  for entry in archive.entries {
    if entry.name.contains_char('\\') ||
      entry.name.split("/").any(part => part is ("" | "." | "..")) {
      bad_container("duplicate or invalid archive entry")
    }
    if entry.size > part_limit(entry.name).to_uint64() {
      bad_container("\{entry.name.escape()} is too large")
    }
    // At most 10,000 sizes of a gigabyte: no overflow.
    total += entry.size
  }
  if total > MAX_EXPANDED.to_uint64() {
    bad_container(
      "expanded package too large (\{total} bytes unpacked; the limit is \{MAX_EXPANDED} bytes)",
    )
  }
  archive
}

///|
/// The text of the file `name` of a package.
fn text_part(
  archive : @zip.Archive,
  name : String,
  limit : Int32,
) -> String raise DesignError {
  guard archive.entries.search_by(e => e.name == name) is Some(i) else {
    bad_container("missing \{name}")
  }
  let bytes = archive.read(archive.entries[i], limit) catch {
    e => bad_container(e.to_string())
  }
  @utf8.decode(bytes) catch {
    _ => bad_container("\{name} is not UTF-8")
  }
}

///|
/// Raise when a package holds no design, by its `container.json`.
fn check_marker(archive : @zip.Archive) -> Unit raise DesignError {
  let text = text_part(archive, "container.json", 4096)
  let marker = parse(text) catch { Invalid(why) => bad_container(why) }
  guard marker is Object(fields) &&
    fields.get("format") is Some(String(format)) &&
    (
      format == "solvecraft-container/1" ||
      (
        format.strip_prefix("solidcraft-container/") is Some(n) &&
        version_number(n) is Some(_)
      )
    ) else {
    bad_container("unsupported container version")
  }
  match fields.get("content") {
    None => ()
    Some(String("drawing")) => raise Invalid(DRAWING_NOT_A_DESIGN)
    // A later kind of content that still holds a design opens as one.
    Some(other) =>
      if !archive.entries.any(e => e.name == "document.json") {
        bad_container(
          "it holds \{other.stringify()}, which this version doesn't know",
        )
      }
  }
}

///|
/// The package with another text for the design, and with `drawings`, when given, in place of
/// its own; with `files`, and without those named in `dropped`. What was made from the old text goes:
/// the caches, which SolidCraft makes again, and the log of signatures, which is of the
/// old text. The rest is as it was.
fn with_document(
  archive : @zip.Archive,
  document : BytesView,
  drawings : Array[(String, Bytes)]?,
  files : Map[String, Bytes],
  dropped : Set[String],
) -> Bytes raise DesignError {
  let parts : Array[@zip.Part] = []
  for entry in archive.entries {
    if entry.name == "document.json" {
      parts.push(New(entry.name, document))
    } else if drawings is Some(_) && entry.name.has_prefix(DRAWINGS) {
      continue
    } else if dropped.contains(entry.name) {
      continue
    } else if !(entry.name.has_prefix("cache/") ||
      entry.name.has_prefix("provenance/")) {
      parts.push(Same(entry))
    }
  }
  if drawings is Some(drawings) {
    for drawing in drawings {
      parts.push(New(drawing.0, drawing.1))
    }
    for name, bytes in files {
      if !archive.entries.any(e => e.name == name) {
        parts.push(New(name, bytes))
      }
    }
  }
  archive.rewrite(parts, MAX_STEP) catch {
    e => bad_container(e.to_string())
  }
}
