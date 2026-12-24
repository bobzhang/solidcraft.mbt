///|
/// Most triangles we read from one STL file.
pub const MAX_STL_TRIANGLES : Int32 = 20_000_000

///|
/// A point as an STL file holds it.
pub type FloatPoint = (Float, Float, Float)

///|
/// Binary STL of several meshes (one solid), skipping triangles whose vertices
/// collapse in single precision.
pub fn stl_binary(meshes : ArrayView[@mesh.Mesh], name : String) -> Bytes {
  let body = @buffer.Buffer()
  let mut written = 0U
  for m in meshes {
    for t in m.triangles {
      guard m.tri(t) is Some((a, b, c)) else { continue }
      let (ka, kb, kc) = (single_bits(a), single_bits(b), single_bits(c))
      if ka == kb || kb == kc || kc == ka {
        continue
      }
      for v in [facet_normal(a, b, c), a, b, c] {
        let (x, y, z) = v.to_floats()
        body.write_float_le(x)
        body.write_float_le(y)
        body.write_float_le(z)
      }
      body.write_uint16_le(0)
      written += 1
    }
  }
  let title = @utf8.encode("SolidCraft STL \{name}")
  let out = @buffer.Buffer(capacity=84 + body.length())
  for i in 0..<80 {
    out.write_byte(title.get(i).unwrap_or(b' '))
  }
  out.write_uint_le(written)
  out.write_bytesview(body.to_bytes())
  out.to_bytes()
}

///|
/// Triangle count stored in a binary STL's header (0 if shorter than 84 bytes).
pub fn stl_binary_facet_count(bytes : BytesView) -> UInt32 {
  if bytes.length() < 84 {
    0
  } else {
    uint_le(bytes, 80)
  }
}

///|
/// ASCII STL. Only the printable ASCII characters of `name` are written.
pub fn stl_ascii(meshes : ArrayView[@mesh.Mesh], name : String) -> String {
  let title = StringBuilder()
  for c in name {
    if c.is_ascii_graphic() {
      title.write_char(c)
    }
  }
  let title = title.to_string()
  let out = StringBuilder()
  out.write_string("solid \{title}\n")
  for m in meshes {
    for t in m.triangles {
      if m.tri(t) is Some((a, b, c)) {
        write_facet(out, a, b, c)
      }
    }
  }
  out.write_string("endsolid \{title}\n")
  out.to_string()
}

///|
/// One ASCII STL facet.
fn write_facet(
  out : StringBuilder,
  a : @values.Vec3,
  b : @values.Vec3,
  c : @values.Vec3,
) -> Unit {
  fn point(p : @values.Vec3) -> String {
    "\{scientific(p.x)} \{scientific(p.y)} \{scientific(p.z)}\n"
  }

  out.write_string("  facet normal ")
  out.write_string(point(facet_normal(a, b, c)))
  out.write_string("    outer loop\n")
  for v in [a, b, c] {
    out.write_string("      vertex ")
    out.write_string(point(v))
  }
  out.write_string("    endloop\n  endfacet\n")
}

///|
/// The four bytes at `at`, which are there, as a little-endian number.
fn uint_le(bytes : BytesView, at : Int32) -> UInt32 {
  bytes[at].to_uint() |
  (bytes[at + 1].to_uint() << 8) |
  (bytes[at + 2].to_uint() << 16) |
  (bytes[at + 3].to_uint() << 24)
}

///|
/// Whether a text starts (after white space) with the word `solid`, in any case.
fn starts_solid(text : StringView) -> Bool {
  trim_start(text).clamped_view(end=5).equal_ignore_ascii_case("solid")
}

///|
/// Finite and within a billion.
fn usable(p : FloatPoint) -> Bool {
  let ok = (x : Float) => x.to_double().abs() < 1.0e9
  ok(p.0) && ok(p.1) && ok(p.2)
}

///|
/// Parse a binary or ASCII STL: its triangles. A facet with a missing, broken
/// or far-off vertex is left out.
pub fn read_stl(
  bytes : BytesView,
) -> Array[(FloatPoint, FloatPoint, FloatPoint)] raise IoError {
  let size = bytes.length()
  // Binary when the size matches the triangle count in the header (some binary
  // files start with "solid" too); ASCII when the text has facets.
  let count = if size >= 84 {
    Some(uint_le(bytes, 80).to_int64())
  } else {
    None
  }
  let binary_size = count is Some(n) && size.to_int64() == 84L + n * 50L
  // A text file saved as UTF-16 (Notepad's "Unicode", a PowerShell redirect)
  // starts with its byte order mark: read it as the text it is.
  if !binary_size {
    let endianness = match bytes {
      [0xFF, 0xFE, ..] => Some(@utf16.Little)
      [0xFE, 0xFF, ..] => Some(@utf16.Big)
      _ => None
    }
    if endianness is Some(endianness) {
      let units = bytes.clamped_view(start=2, end=size - size % 2)
      let text = @utf16.decode_lossy(units, endianness~)
      // Only text that says it is an STL: a binary header may start with the
      // same two bytes, and spell `solid` after them.
      if starts_solid(text) {
        let text = @utf8.encode(text)
        if has_facet_line(text) {
          return read_stl(text)
        }
      }
    }
  }
  // A text file saved as "UTF-8 with BOM" starts with the byte order mark,
  // which is not white space. The binary test above reads the file as it is.
  let text = match bytes {
    [0xEF, 0xBB, 0xBF, .. rest] => rest
    _ => bytes
  }
  // Keywords are lower case in the format and some writers use capitals. A line
  // that starts with `facet` is what makes it text: a binary header may say
  // `solid facet`.
  if !binary_size &&
    starts_solid(@utf8.decode_lossy(text.clamped_view(end=512))) &&
    has_facet_line(text) {
    return read_stl_text(@utf8.decode_lossy(text))
  }
  guard count is Some(n) else {
    raise Invalid(
      "the file is \{size} byte(s), too short for an STL: a binary STL has an 84 byte header, and an ASCII one starts with `solid` and holds `facet` lines",
    )
  }
  // A wrong count in the header (some writers leave 0): use the triangles that
  // are there.
  let room = (size - 84) / 50
  let n = if n == 0L || n > room.to_int64() { room } else { n.to_int() }
  if n == 0 {
    raise Invalid("STL has no triangles")
  }
  if n > MAX_STL_TRIANGLES {
    raise Invalid("STL with \{n} triangles (limit \{MAX_STL_TRIANGLES})")
  }
  let float = (at : Int32) => Float::reinterpret_from_uint(uint_le(bytes, at))
  let point = (at : Int32) => (float(at), float(at + 4), float(at + 8))
  let triangles = Array(capacity=n)
  for i in 0..<n {
    // The facet normal (first 12 bytes) is ignored: winding gives the
    // orientation.
    let at = 84 + i * 50 + 12
    let a = point(at)
    let b = point(at + 12)
    let c = point(at + 24)
    if usable(a) && usable(b) && usable(c) {
      triangles.push((a, b, c))
    }
  }
  triangles
}

///|
fn read_stl_text(
  text : String,
) -> Array[(FloatPoint, FloatPoint, FloatPoint)] raise IoError {
  let triangles = []
  let current = []
  let lines : Lines = { text, at: 0, }
  while lines.next() is Some(line) {
    let words = words(line)
    guard words is [keyword, .. rest] else { continue }
    if keyword.equal_ignore_ascii_case("vertex") {
      if rest.filter_map(parse_float) is [x, y, z] {
        current.push((x, y, z))
      }
    } else if keyword.equal_ignore_ascii_case("endfacet") {
      // Each facet takes exactly its three vertices (a bad vertex drops the
      // facet).
      if current is [a, b, c] && usable(a) && usable(b) && usable(c) {
        triangles.push((a, b, c))
      }
      current.clear()
    }
    if triangles.length() > MAX_STL_TRIANGLES {
      raise Invalid("STL with more than \{MAX_STL_TRIANGLES} triangles")
    }
  }
  triangles
}

///|
/// Whether some line of `text` starts with the word `facet`, in any case.
fn has_facet_line(text : BytesView) -> Bool {
  // ASCII white space, which leaves out the vertical tab.
  let blank = (b : Byte) => b is (b' ' | b'\t' | b'\n' | b'\x0C' | b'\r')
  let word = b"facet"
  let n = text.length()
  let mut at = 0
  while at < n {
    // At the start of a line, or in the white space before its first word.
    if blank(text[at]) {
      at += 1
      continue
    }
    let mut same = 0
    while same < 5 && at + same < n && (text[at + same] | 0x20) == word[same] {
      same += 1
    }
    if same == 5 && (at + 5 == n || blank(text[at + 5])) {
      return true
    }
    while at < n && !(text[at] is (b'\n' | b'\r')) {
      at += 1
    }
  }
  false
}
