// Where the values are in JSON text, so that one of them can be replaced and all
// others stay as they are, their numbers and white space too. Written for this port:
// the original reads the whole design and writes all of it again.
//
// The text has been read as JSON before: what is no JSON gives wrong places here, but
// never one outside the text.

///|
/// A part of a text, from `start` up to `end`.
#derive(Debug)
priv struct Span {
  start : Int32
  end : Int32
}

///|
fn past_spaces(text : String, at : Int32) -> Int32 {
  let mut i = at
  while i < text.length() && text[i] is (' ' | '\t' | '\n' | '\r') {
    i += 1
  }
  i
}

///|
/// Just past the string that opens at `start`.
fn past_string(text : String, start : Int32) -> Int32 {
  let mut i = start + 1
  while i < text.length() {
    match text[i] {
      '"' => return i + 1
      '\\' => i += 2
      _ => i += 1
    }
  }
  text.length()
}

///|
/// Just past the value that starts at `start`.
fn past_value(text : String, start : Int32) -> Int32 {
  let mut open = 0
  let mut i = start
  while i < text.length() {
    match text[i] {
      '"' => i = past_string(text, i)
      '{' | '[' => {
        open += 1
        i += 1
      }
      '}' | ']' => {
        // The end of what a number stands in.
        if open == 0 {
          return i
        }
        open -= 1
        i += 1
      }
      ',' | ' ' | '\t' | '\n' | '\r' if open == 0 => return i
      _ => {
        i += 1
        continue
      }
    }
    if open == 0 {
      return i
    }
  }
  text.length()
}

///|
/// The values of the list that opens at `start`.
fn items(text : String, start : Int32) -> Array[Span] {
  let found = []
  let mut i = past_spaces(text, start + 1)
  while i < text.length() && text[i] != ']' {
    let end = past_value(text, i)
    found.push({ start: i, end, })
    i = past_spaces(text, end)
    if i < text.length() && text[i] == ',' {
      i = past_spaces(text, i + 1)
    } else {
      break
    }
  }
  found
}

///|
/// The value of the field `name` of the object that opens at `start`.
fn field(text : String, start : Int32, name : String) -> Span? {
  let mut i = past_spaces(text, start + 1)
  while i < text.length() && text[i] == '"' {
    let key_end = past_string(text, i)
    let key = text[i:key_end].to_owned()
    let value = past_spaces(text, past_spaces(text, key_end) + 1)
    if value >= text.length() {
      break
    }
    let end = past_value(text, value)
    if spells(key, name) {
      return Some({ start: value, end, })
    }
    i = past_spaces(text, end)
    if i < text.length() && text[i] == ',' {
      i = past_spaces(text, i + 1)
    } else {
      break
    }
  }
  None
}

///|
/// Is the string `quoted`, as JSON writes it, `name`.
fn spells(quoted : String, name : String) -> Bool {
  if quoted.contains_char('\\') {
    try @json.parse(quoted) catch {
      _ => false
    } noraise {
      String(s) => s == name
      _ => false
    }
  } else {
    quoted == "\"\{name}\""
  }
}
