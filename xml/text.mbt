///|
fn is_blank(b : Byte) -> Bool {
  b is (b' ' | b'\t' | b'\n' | b'\r')
}

///|
/// The place of the first `b` in `bytes` from `from` on, or its length.
fn index_of(bytes : BytesView, b : Byte, from : Int32) -> Int32 {
  let n = bytes.length()
  let mut i = from
  while i < n && bytes[i] != b {
    i += 1
  }
  i
}

///|
/// The part of a name after its prefix: `face` of `ft:face`.
pub fn local_name(name : BytesView) -> BytesView {
  let colon = index_of(name, b':', 0)
  if colon < name.length() {
    name.clamped_view(start=colon + 1)
  } else {
    name
  }
}

///|
/// The character of a reference, what stands between `&` and `;`: a number, or
/// one of the five names every document has. There are no others, as document
/// type declarations are not read.
fn reference(name : BytesView) -> Char? {
  let (digits, radix) = match name {
    [.. b"lt"] => return Some('<')
    [.. b"gt"] => return Some('>')
    [.. b"amp"] => return Some('&')
    [.. b"apos"] => return Some('\'')
    [.. b"quot"] => return Some('"')
    [.. b"#x", .. rest] => (rest, 16)
    [b'#', .. rest] => (rest, 10)
    _ => return None
  }
  if digits.is_empty() {
    return None
  }
  let mut code = 0
  for b in digits {
    let digit = match b {
      b'0'..<=b'9' => b.to_int() - 0x30
      b'a'..<=b'f' => b.to_int() - 0x61 + 10
      b'A'..<=b'F' => b.to_int() - 0x41 + 10
      _ => return None
    }
    if digit >= radix {
      return None
    }
    code = code * radix + digit
    if code > 0x10FFFF {
      return None
    }
  }
  if code == 0 {
    None
  } else {
    code.to_char()
  }
}

///|
/// Text as it is meant: references put in place, line ends as `\n` and, in an
/// attribute, white space as spaces. `at` is where `raw` is, for the error.
fn resolved(
  raw : BytesView,
  at : Int32,
  in_attribute : Bool,
) -> String raise XmlError {
  let text = @utf8.decode(raw) catch {
    _ => fail_at("text that is not UTF-8", at)
  }
  let n = raw.length()
  let mut plain = true
  for i in 0..<n {
    if raw[i] is (b'&' | b'\r' | b'\t' | b'\n') {
      plain = false
      break
    }
  }
  if plain {
    return text
  }
  let out = StringBuilder()
  // The piece of plain bytes not written yet, which starts and ends between
  // characters.
  let mut from = 0
  let mut i = 0
  let flush = (from : Int32, to : Int32) => {
    out.write_string(@utf8.decode_lossy(raw.clamped_view(start=from, end=to)))
  }
  while i < n {
    match raw[i] {
      b'&' => {
        flush(from, i)
        let end = index_of(raw, b';', i)
        if end == n {
          fail_at("`&` without a `;` after it", at + i)
        }
        let name = raw.clamped_view(start=i + 1, end~)
        guard reference(name) is Some(c) else {
          fail_at("unknown reference `&\{shown(name)};`", at + i)
        }
        out.write_char(c)
        i = end + 1
        from = i
      }
      b'\r' => {
        flush(from, i)
        out.write_char(if in_attribute { ' ' } else { '\n' })
        i += if i + 1 < n && raw[i + 1] == b'\n' { 2 } else { 1 }
        from = i
      }
      b'\t' | b'\n' if in_attribute => {
        flush(from, i)
        out.write_char(' ')
        i += 1
        from = i
      }
      _ => i += 1
    }
  }
  flush(from, n)
  out.to_string()
}

///|
/// The start of a name, for a message.
fn shown(name : BytesView) -> String {
  @utf8.decode_lossy(name.clamped_view(end=64))
}
