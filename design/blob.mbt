// What a design's package keeps outside its JSON: `limited_blob_named` of
// `crates/format/src/container.rs`.

///|
/// The bytes of the part of the design's package, or of a file given with its drawings, that a
/// field such as `step_blob` names:
/// `blobs/`, 64 digits and an extension. `None` when the design is plain JSON, the package has
/// no such part or the name is no such name. Raises for one that is damaged or has more than
/// `limit` bytes.
///
/// The digits are the SHA-256 of the bytes, which is not checked here: what is damaged fails
/// the package's own checksum.
pub fn Design::blob(
  self : Design,
  name : String,
  limit~ : Int32 = MAX_DESIGN,
) -> Bytes? raise DesignError {
  if self.files.get(name) is Some(bytes) {
    return Some(bytes)
  }
  guard self.archive is Some(archive) &&
    name.strip_prefix("blobs/") is Some(rest) &&
    rest.length() > 65 &&
    rest[64] == '.' &&
    rest[:64].iter().all(c => (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) &&
    archive.entries.search_by(e => e.name == name) is Some(i) else {
    return None
  }
  Some(archive.read(archive.entries[i], limit)) catch {
    e => bad_container(e.to_string())
  }
}
