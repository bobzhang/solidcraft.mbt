// What the readers of a board's files share. Ported from `crates/io/src/gerber.rs` and
// `crates/io/src/excellon.rs`.

///|
using @values {type Vec2}

///|
using @dxf {type Geom}

///|
extend Vec2 with @geom.Vec2Geom::{dist}

///|
/// Why a file isn't read.
#derive(Eq, @debug.Debug)
pub(all) suberror Refused {
  Refused(String)
}

///|
pub fn Refused::message(self : Refused) -> String {
  let Refused(why) = self
  why
}

///|
/// The most characters one file may have, and the most lines, arcs, holes or areas.
const MAX_BYTES : Int32 = @dxf.MAX_BYTES

///|
const MAX_ENTITIES : Int32 = @dxf.MAX_ENTITIES

///|
/// The farthest a point may be from the origin: a kilometre.
const MAX_COORD : Double = 1.0e6

///|
const INCH : Double = 25.4

///|
fn[T] refuse(why : String) -> T raise Refused {
  raise Refused(why)
}

///|
fn vec2(x : Double, y : Double) -> Vec2 {
  { x, y, }
}

///|
/// A part of a file for a message: the first `most` characters.
fn clip(text : String, most : Int32) -> String {
  let out = StringBuilder()
  for i, c in text.iter() {
    if i == most {
      out.write_string("...")
      break
    }
    out.write_char(c)
  }
  out.to_string()
}

///|
/// The value of a text of digits, at most `cap`. None: it has other characters, or none.
fn count(
  text : StringView,
  cap~ : Int64 = 9_000_000_000_000_000_000L,
) -> Int64? {
  if text.is_empty() {
    return None
  }
  let mut n = 0L
  for c in text {
    guard c.is_ascii_digit() else { return None }
    let d = (c.to_int() - '0'.to_int()).to_int64()
    n = if n > (cap - d) / 10L { cap } else { n * 10L + d }
  }
  Some(n)
}

///|
/// The part of `text` before the first `mark` and the part after it.
fn halves(text : String, mark : String) -> (String, String)? {
  guard text.find(mark) is Some(at) else { return None }
  Some((text[:at].to_owned(), text[at + mark.length():].to_owned()))
}

///|
/// What follows `start` in a text that begins with it.
fn after(text : String, start : String) -> String? {
  if text.has_prefix(start) {
    Some(text[start.length():].to_owned())
  } else {
    None
  }
}

///|
/// What follows an `=` that may be there.
fn assigned(text : String) -> String {
  let mut text = text.trim_start().to_owned()
  while text.has_prefix("=") {
    text = text[1:].to_owned()
  }
  text.trim().to_owned()
}
