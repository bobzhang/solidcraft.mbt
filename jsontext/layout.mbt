// The text of a design saved as plain JSON. Ported from
// `crates/doc/src/json_layout.rs`: two spaces a level and one value a line, but a
// short list of plain numbers, such as a point, stays on one line. So moving a
// point changes one line of the file.
//
// Not ported: `pretty_within`, which stops at a size, and laying out around text
// that is to stay as it is.

///|
/// The most numbers a list on one line has.
const MAX_INLINE : Int32 = 16

///|
/// Lay out JSON text that has no white space outside its strings. Only white space
/// is added. Text that is no such JSON is laid out as far as it goes.
pub fn pretty(compact : String) -> String {
  let out = StringBuilder()
  let mut depth = 0
  let mut i = 0
  while i < compact.length() {
    let c = compact[i]
    match c {
      '"' => {
        let end = string_end(compact, i)
        out.write_view(compact[i:end])
        i = end
      }
      '{' | '[' =>
        if i + 1 < compact.length() &&
          compact[i + 1] == (if c == '{' { '}' } else { ']' }) {
          out.write_view(compact[i:i + 2])
          i += 2
        } else if c == '[' && short_numbers_end(compact, i) is Some(end) {
          for k in i..<end {
            out.write_view(compact[k:k + 1])
            if compact[k] == ',' {
              out.write_char(' ')
            }
          }
          i = end
        } else {
          out.write_view(compact[i:i + 1])
          depth += 1
          new_line(out, depth)
          i += 1
        }
      '}' | ']' => {
        depth = if depth > 0 { depth - 1 } else { 0 }
        new_line(out, depth)
        out.write_view(compact[i:i + 1])
        i += 1
      }
      ',' => {
        out.write_char(',')
        new_line(out, depth)
        i += 1
      }
      ':' => {
        out.write_string(": ")
        i += 1
      }
      _ => {
        let start = i
        while i < compact.length() &&
              !(compact[i] is (',' | '}' | ']' | ':' | '"' | '{' | '[')) {
          i += 1
        }
        out.write_view(compact[start:i])
      }
    }
  }
  out.to_string()
}

///|
/// The text without the white space outside its strings.
pub fn compact(text : String) -> String {
  let out = StringBuilder()
  let mut i = 0
  while i < text.length() {
    let start = i
    match text[i] {
      '"' => i = string_end(text, i)
      ' ' | '\t' | '\n' | '\r' => {
        i += 1
        continue
      }
      _ =>
        while i < text.length() &&
              !(text[i] is ('"' | ' ' | '\t' | '\n' | '\r')) {
          i += 1
        }
    }
    out.write_view(text[start:i])
  }
  out.to_string()
}

///|
/// How deep the text nests its lists and objects, by the brackets outside its
/// strings.
pub fn depth(text : String) -> Int32 {
  let mut depth = 0
  let mut deepest = 0
  let mut i = 0
  while i < text.length() {
    match text[i] {
      '"' => {
        i = string_end(text, i)
        continue
      }
      '[' | '{' => {
        depth += 1
        if depth > deepest {
          deepest = depth
        }
      }
      ']' | '}' => if depth > 0 { depth -= 1 }
      _ => ()
    }
    i += 1
  }
  deepest
}

///|
fn new_line(out : StringBuilder, depth : Int32) -> Unit {
  out.write_char('\n')
  for _ in 0..<depth {
    out.write_string("  ")
  }
}

///|
/// Just past the string that opens at `start`, or the end of the text.
fn string_end(text : String, start : Int32) -> Int32 {
  let mut i = start + 1
  while i < text.length() {
    match text[i] {
      '\\' => i += 2
      '"' => return i + 1
      _ => i += 1
    }
  }
  text.length()
}

///|
/// Just past the list that opens at `start`, when it holds numbers only and few.
fn short_numbers_end(text : String, start : Int32) -> Int32? {
  let mut count = 1
  for i in (start + 1)..<text.length() {
    match text[i] {
      ']' => return if count <= MAX_INLINE { Some(i + 1) } else { None }
      ',' => count += 1
      '0'..<='9' | '-' | '+' | '.' | 'e' | 'E' => ()
      _ => return None
    }
  }
  None
}
