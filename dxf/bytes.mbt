// Ported from crates/io/src/dxf/binary.rs: a file's bytes as the text of a DXF, a binary one
// written out as pairs of lines.

///|
/// What a binary DXF starts with.
let sentinel : Bytes = b"AutoCAD Binary DXF\r\n\x1a\x00"

///|
/// How a group's value is stored.
priv enum Stored {
  Text
  Short
  Int
  Long
  Double
  Flag
  Chunk
}

///|
fn stored(code : Int32) -> Stored? {
  match code {
    0..<=9
    | 100..<=102
    | 105
    | 300..<=309
    | 320..<=369
    | 390..<=399
    | 410..<=419
    | 430..<=439
    | 470..<=481
    | 999 => Some(Text)
    1004 | 310..<=319 => Some(Chunk)
    1000..<=1009 => Some(Text)
    10..<=59 | 110..<=149 | 210..<=239 | 460..<=469 | 1010..<=1059 =>
      Some(Double)
    60..<=79
    | 170..<=179
    | 270..<=289
    | 370..<=389
    | 400..<=409
    | 1060..<=1070 => Some(Short)
    90..<=99 | 420..<=429 | 440..<=459 | 1071 => Some(Int)
    160..<=169 => Some(Long)
    290..<=299 => Some(Flag)
    _ => None
  }
}

///|
/// The text of a file, and the name of the code page its letters are in when that one can't be
/// read here.
pub struct FileText {
  text : String
  unread_page : String?
}

///|
/// How the strings of a drawing are read: UTF-8, or the code page its header names.
priv struct Letters {
  mut page : String?
  mut unread : String?
  mut utf8 : Bool
}

///|
fn Letters::named(self : Letters, name : StringView) -> Unit {
  let name = name.trim()
  self.page = None
  self.unread = None
  let number = match name.strip_prefix("ANSI_") {
    Some(number) => Some(number)
    None => name.strip_prefix("ansi_")
  }
  if number is Some(number) {
    self.page = code_page(number)
    if number is ("932" | "936" | "949" | "950") {
      self.unread = Some(name.to_owned())
    }
  }
}

///|
/// From AutoCAD 2007 on, strings are UTF-8.
fn Letters::version(self : Letters, version : StringView) -> Unit {
  self.utf8 = version.trim().strip_prefix("AC") is Some(n) &&
    whole_number(n) is Some(n) &&
    n >= 1021
}

///|
fn Letters::read(self : Letters, raw : BytesView) -> String {
  guard self.page is Some(page) && !self.utf8 else {
    return @utf8.decode_lossy(raw)
  }
  let out = StringBuilder()
  for b in raw {
    let b = b.to_int()
    if b < 0x80 {
      out.write_char(b.unsafe_to_char())
    } else {
      out.write_char(page[b - 0x80].unsafe_to_char())
    }
  }
  out.to_string()
}

///|
/// The bytes of a file as the text `read` takes.
pub fn text_of(bytes : Bytes) -> FileText raise DxfError {
  if bytes.length() > MAX_BYTES {
    raise Invalid("the DXF file is too large")
  }
  if bytes.length() >= sentinel.length() &&
    bytes[:sentinel.length()] == sentinel[:] {
    return binary_text(bytes)
  }
  let whole : Result[String, Unit] = Ok(@utf8.decode(bytes)) catch {
    _ => Err(())
  }
  if whole is Ok(text) {
    return { text, unread_page: None, }
  }
  let letters = declared_letters(bytes)
  guard letters.page is Some(_) && !letters.utf8 else {
    let unread_page = if letters.utf8 { None } else { letters.unread }
    return { text: @utf8.decode_lossy(bytes), unread_page, }
  }
  let out = StringBuilder()
  let mut from = 0
  while from < bytes.length() {
    let mut to = from
    while to < bytes.length() && bytes[to] != b'\n' {
      to += 1
    }
    let line = bytes[from:(to + 1).min(bytes.length())]
    // A line that is UTF-8 stays as it is.
    out.write_string(@utf8.decode(line) catch { _ => letters.read(line) })
    from = to + 1
  }
  { text: out.to_string(), unread_page: None, }
}

///|
/// The code page the first section of an ASCII file declares.
fn declared_letters(bytes : Bytes) -> Letters {
  let letters : Letters = { page: None, unread: None, utf8: false, }
  let mut at = 0
  let line = () => {
    guard at <= bytes.length() else { return None }
    let from = at
    while at < bytes.length() && bytes[at] != b'\n' {
      at += 1
    }
    let line = @utf8.decode_lossy(bytes[from:at])
    at += 1
    Some(line.trim().to_owned())
  }
  while line() is Some(code) && line() is Some(value) {
    match (whole_number(code), value) {
      (Some(0), "ENDSEC") => break
      (Some(9), "$DWGCODEPAGE") =>
        if line() is Some(code) &&
          whole_number(code) is Some(3) &&
          line() is Some(name) {
          letters.named(name)
        }
      (Some(9), "$ACADVER") =>
        if line() is Some(code) &&
          whole_number(code) is Some(1) &&
          line() is Some(version) {
          letters.version(version)
        }
      _ => ()
    }
  }
  letters
}

///|
fn binary_text(bytes : Bytes) -> FileText raise DxfError {
  let body = bytes[sentinel.length():]
  // The file starts with `0 SECTION`: two zero bytes are a code of two bytes, one a release 12
  // file's code of one byte.
  guard body.length() >= 2 && body[0] == b'\x00' else {
    raise Invalid("the binary DXF file does not start with a section")
  }
  let wide = body[1] == b'\x00'
  let letters : Letters = { page: None, unread: None, utf8: false, }
  let mut foreign = false
  let mut at = 0
  let take = (n : Int32) => {
    guard n <= body.length() - at else {
      raise Invalid("the binary DXF file ends in the middle of a group")
    }
    let part = body[at:at + n]
    at += n
    part
  }
  let whole = (n : Int32) => {
    let part = take(n)
    let mut v = 0UL
    for i in 0..<n {
      v = v | (part[i].to_uint64() << (8 * i))
    }
    v
  }
  let short = () => {
    let v = whole(2).to_int()
    if v >= 0x8000 {
      v - 0x10000
    } else {
      v
    }
  }
  let out = StringBuilder()
  let mut size = 0
  let mut groups = 0
  let mut before = ""
  while at < body.length() {
    groups += 1
    if groups > MAX_BYTES / 2 {
      raise Invalid("the binary DXF file has too many groups")
    }
    let code = if wide {
      short()
    } else {
      match whole(1).to_int() {
        255 => short()
        code => code
      }
    }
    guard stored(code) is Some(form) else {
      raise Invalid(
        "the binary DXF file has group code \{code}, whose value form is unknown",
      )
    }
    let value = match form {
      Text => {
        let mut end = at
        while end < body.length() && body[end] != b'\x00' {
          end += 1
        }
        let raw = take(end - at)
        take(1) |> ignore
        if letters.unread is Some(_) &&
          !letters.utf8 &&
          raw.iter().any(b => b >= b'\x80') {
          foreign = true
        }
        let text = letters.read(raw)
        let text = if text.contains_any(chars="\r\n") {
          text.replace_all(old="\r", new=" ").replace_all(old="\n", new=" ")
        } else {
          text
        }
        if code == 9 {
          before = text
        } else if code == 3 && before == "$DWGCODEPAGE" {
          before = ""
          letters.named(text)
        } else if code == 1 && before == "$ACADVER" {
          before = ""
          letters.version(text)
        }
        text
      }
      Short => short().to_string()
      Int => whole(4).to_int().to_string()
      Long => whole(8).reinterpret_as_int64().to_string()
      Double => {
        let v = whole(8).reinterpret_as_double()
        if !finite(v) {
          raise Invalid(
            "the binary DXF file has a value that is not a number in group \{code}",
          )
        }
        v.to_string()
      }
      Flag => whole(1).to_int().to_string()
      // No sketch curve is kept as raw bytes.
      Chunk => {
        take(whole(1).to_int()) |> ignore
        ""
      }
    }
    size += value.length() + 8
    if size > MAX_BYTES {
      raise Invalid("the DXF file is too large")
    }
    out.write_string(code.to_string())
    out.write_char('\n')
    out.write_string(value)
    out.write_char('\n')
    if code == 0 && value == "EOF" {
      break
    }
  }
  {
    text: out.to_string(),
    unread_page: if foreign {
      letters.unread
    } else {
      None
    },
  }
}
