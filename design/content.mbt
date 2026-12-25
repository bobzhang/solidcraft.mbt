// What a design says, apart from how its file is laid out: by it a link tells whether the design it
// is to has changed. Ported from `design_content_sha256` of `crates/io/src/design.rs`.

///|
/// The digest of what is written in a design's file. Another layout of its text or another order
/// of its fields, its caches and its signatures don't change it.
pub fn content_digest(bytes : BytesView) -> String raise DesignError {
  if !is_container(bytes) {
    let text = @utf8.decode(bytes, ignore_bom=true) catch {
      _ => raise Invalid("this design is not UTF-8")
    }
    let value = parse(text)
    guard value is Object({ "format": String(format), .. }) &&
      (format.has_prefix("solidcraft/") || format.has_prefix("solvecraft/")) else {
      raise Invalid("this JSON is not a SolidCraft design")
    }
    let out = StringBuilder()
    out.write_string("json\u{0}")
    in_order(value, out)
    return sha256(@utf8.encode(out.to_string()))
  }
  let archive = open_container(bytes)
  check_marker(archive)
  let part = (entry : @zip.Entry) => {
    archive.read(entry, part_limit(entry.name)) catch {
      e => bad_container(e.to_string())
    }
  }
  guard archive.entries.iter().find_first(e => e.name == "document.json")
    is Some(document) else {
    bad_container("missing document.json")
  }
  let out = Buffer()
  out.write_bytesview(b"container\x00")
  out.write_bytesview(digits_to_bytes(sha256(part(document))))
  let parts = archive.entries.filter(e => {
    !e.is_directory() &&
    e.name != "document.json" &&
    e.name != "container.json" &&
    !e.name.has_prefix("cache/") &&
    !e.name.has_prefix("provenance/")
  })
  parts.sort_by((a, b) => by_code_points(a.name, b.name))
  for entry in parts {
    let name = @utf8.encode(entry.name)
    out.write_uint64_le(name.length().to_uint64())
    out.write_bytesview(name)
    out.write_bytesview(digits_to_bytes(sha256(part(entry))))
  }
  sha256(out.to_bytes())
}

///|
/// The digest of a file as it is.
pub fn file_digest(bytes : BytesView) -> String {
  sha256(bytes)
}

///|
fn digits_to_bytes(digits : String) -> Bytes {
  let value = (c : UInt16) => {
    let c = c.to_int()
    if c >= 'a' {
      c - 'a' + 10
    } else {
      c - '0'
    }
  }
  Bytes::makei(digits.length() / 2, i => {
    (value(digits[2 * i]) * 16 + value(digits[2 * i + 1])).to_byte()
  })
}

///|
/// The order of the texts' UTF-8.
fn by_code_points(a : String, b : String) -> Int32 {
  let (x, y) = (a.iter(), b.iter())
  for ;; {
    match (x.next(), y.next()) {
      (Some(p), Some(q)) => if p != q { return p.compare(q) }
      (Some(_), None) => return 1
      (None, Some(_)) => return -1
      (None, None) => return 0
    }
  }
}

///|
/// Write a JSON value without white space, the fields of its objects in order and its numbers as
/// `serde_json` writes them.
fn in_order(value : Json, out : StringBuilder) -> Unit {
  match value {
    Object(fields) => {
      let keys = fields.keys().collect()
      keys.sort_by(by_code_points)
      out.write_char('{')
      for k, key in keys {
        if k > 0 {
          out.write_char(',')
        }
        out.write_string(Json::string(key).stringify())
        out.write_char(':')
        in_order(fields[key], out)
      }
      out.write_char('}')
    }
    Array(items) => {
      out.write_char('[')
      for k, item in items {
        if k > 0 {
          out.write_char(',')
        }
        in_order(item, out)
      }
      out.write_char(']')
    }
    Number(v, repr~) => {
      let text = repr.unwrap_or_else(() => value.stringify())
      out.write_string(if is_whole(text) { text } else { @jsontext.number(v) })
    }
    _ => out.write_string(value.stringify())
  }
}

///|
/// Whether a number is read as a whole one: of 64 bits, without a point or an exponent.
fn is_whole(text : String) -> Bool {
  if text == "-0" || text.iter().any(c => c is ('.' | 'e' | 'E')) {
    return false
  }
  try {
    if text.has_prefix("-") {
      @string.parse_int64(text) |> ignore
    } else {
      @string.parse_uint64(text) |> ignore
    }
  } catch {
    _ => false
  } noraise {
    _ => true
  }
}
