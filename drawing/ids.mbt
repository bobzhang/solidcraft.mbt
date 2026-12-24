// Ported from crates/geom/src/ids.rs and crates/doc/src/ids.rs: a drawing's objects have random
// 64-bit ids, written as 13 characters of Crockford's base32.

///|
const DIGITS : String = "0123456789abcdefghjkmnpqrstvwxyz"

///|
/// An id as a file writes it, the most significant digit first.
pub fn encode_id(id : UInt64) -> String {
  let out = StringBuilder()
  for k = 12; k >= 0; k = k - 1 {
    let digit = ((id >> (5 * k)) & 31UL).to_int()
    out.write_char(DIGITS.get_char(digit).unwrap_or('0'))
  }
  out.to_string()
}

///|
/// The id a text writes, if it is one in `encode_id`'s spelling; 0 is none.
pub fn decode_id(text : String) -> UInt64? {
  guard text.length() == 13 else { return None }
  let mut id = 0UL
  for i, c in text {
    guard DIGITS.find(c.to_string()) is Some(digit) else { return None }
    // A first digit above `f` is more than 64 bits.
    if i == 0 && digit > 15 {
      return None
    }
    id = (id << 5) | digit.to_uint64()
  }
  if id == 0UL {
    None
  } else {
    Some(id)
  }
}

///|
/// Gives ids from a seed (splitmix64): the same ones for the same seed.
struct IdSource {
  mut state : UInt64
}

///|
pub fn IdSource::seeded(seed : UInt64) -> IdSource {
  { state: seed, }
}

///|
fn IdSource::draw(self : IdSource) -> UInt64 {
  self.state = self.state + 0x9e3779b97f4a7c15UL
  let mut z = self.state
  z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9UL
  z = (z ^ (z >> 27)) * 0x94d049bb133111ebUL
  z ^ (z >> 31)
}

///|
/// The next id that isn't 0 and isn't in use.
pub fn IdSource::next(
  self : IdSource,
  in_use : Set[UInt64],
) -> UInt64 raise DrawingError {
  for _ in 0..<(in_use.length() + 2) {
    let id = self.draw()
    if id != 0UL && !in_use.contains(id) {
      return id
    }
  }
  raise Invalid("no free id")
}
