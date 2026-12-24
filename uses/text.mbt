// Small readings of text that core does otherwise: `str::trim` and `str::len`, as
// `crates/doc/src/params.rs` uses them.

///|
/// Whether a UTF-16 unit is Unicode white space, none of which takes two units.
fn is_space_unit(unit : UInt16) -> Bool {
  unit.to_int().to_char() is Some(c) && c.is_whitespace()
}

///|
/// `text` without the Unicode white space around it, which core's `trim` leaves. It is
/// looked at by unit, as a text may end with half a character.
fn trim(text : StringView) -> StringView {
  let mut start = 0
  let mut end = text.length()
  while start < end && is_space_unit(text[start]) {
    start += 1
  }
  while end > start && is_space_unit(text[end - 1]) {
    end -= 1
  }
  text[start:end]
}

///|
/// Whether a text takes more than `limit` bytes in UTF-8.
fn longer_than_utf8(text : String, limit : Int32) -> Bool {
  // It takes a byte for each unit at the least.
  if text.length() > limit {
    return true
  }
  let mut bytes = 0
  for c in text {
    let c = c.to_int()
    bytes += if c < 0x80 {
      1
    } else if c < 0x800 {
      2
    } else if c < 0x10000 {
      3
    } else {
      4
    }
  }
  bytes > limit
}
