///|
/// Whether a UTF-16 unit is white space (Unicode's `White_Space`: every such
/// character is one unit).
fn is_space(unit : UInt16) -> Bool {
  match unit.to_int() {
    0x20
    | 0x09..<=0x0D
    | 0x85
    | 0xA0
    | 0x1680
    | 0x2000..<=0x200A
    | 0x2028
    | 0x2029
    | 0x202F
    | 0x205F
    | 0x3000 => true
    _ => false
  }
}

///|
fn trim_start(s : StringView) -> StringView {
  let mut i = 0
  while i < s.length() && is_space(s[i]) {
    i += 1
  }
  s.clamped_view(start=i)
}

///|
fn trim_end(s : StringView) -> StringView {
  let mut n = s.length()
  while n > 0 && is_space(s[n - 1]) {
    n -= 1
  }
  s.clamped_view(end=n)
}

///|
/// The words of a line: the runs between white space.
fn words(line : StringView) -> Array[StringView] {
  let out = []
  let mut start = -1
  for i in 0..<line.length() {
    if is_space(line[i]) {
      if start >= 0 {
        out.push(line.clamped_view(start~, end=i))
        start = -1
      }
    } else if start < 0 {
      start = i
    }
  }
  if start >= 0 {
    out.push(line.clamped_view(start~))
  }
  out
}

///|
/// The lines of a text, one after the other: each ends at `\n` or `\r\n`, which
/// is not part of it, and nothing follows a last line end.
priv struct Lines {
  text : StringView
  mut at : Int32
}

///|
fn Lines::next(self : Lines) -> StringView? {
  let text = self.text
  let n = text.length()
  let start = self.at
  if start >= n {
    return None
  }
  let mut end = start
  while end < n && text[end] != '\n' {
    end += 1
  }
  self.at = end + 1
  if end < n && end > start && text[end - 1] == '\r' {
    end -= 1
  }
  Some(text.clamped_view(start~, end~))
}

///|
/// The part of a line before a `#`.
fn before_comment(line : StringView) -> StringView {
  line.before("#").unwrap_or(line)
}

///|
/// Each control character of a name as a space.
fn without_controls(name : StringView) -> String {
  let out = StringBuilder()
  for c in name {
    out.write_char(if c.is_control() { ' ' } else { c })
  }
  out.to_string()
}
