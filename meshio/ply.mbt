// Ported from SolidCraft's `crates/io/src/ply.rs`.

///|
/// Largest header read (bytes).
const MAX_HEADER : Int32 = 1048576

///|
const MAX_PLY_ELEMENTS : Int32 = 64

///|
const MAX_PLY_PROPERTIES : Int32 = 256

///|
/// Most indices in one face.
const MAX_PLY_FACE : Int32 = 1024

///|
/// Most vertices and triangles of a mesh read from one file (as OBJ).
const MAX_PLY_VERTICES : Int32 = 20_000_000

///|
const MAX_PLY_TRIANGLES : Int32 = 20_000_000

///|
fn[T] bad_ply(message : String) -> T raise IoError {
  raise Invalid("PLY: \{message}")
}

///|
priv enum Scalar {
  I8
  U8
  I16
  U16
  I32
  U32
  F32
  F64
}

///|
fn Scalar::parse(name : StringView) -> Scalar? {
  match name {
    "char" | "int8" => Some(I8)
    "uchar" | "uint8" => Some(U8)
    "short" | "int16" => Some(I16)
    "ushort" | "uint16" => Some(U16)
    "int" | "int32" => Some(I32)
    "uint" | "uint32" => Some(U32)
    "float" | "float32" => Some(F32)
    "double" | "float64" => Some(F64)
    _ => None
  }
}

///|
fn Scalar::size(self : Scalar) -> Int32 {
  match self {
    I8 | U8 => 1
    I16 | U16 => 2
    I32 | U32 | F32 => 4
    F64 => 8
  }
}

///|
fn Scalar::is_integer(self : Scalar) -> Bool {
  !(self is (F32 | F64))
}

///|
/// The value at `at`; `None` if the bytes end before it does.
fn Scalar::read(
  self : Scalar,
  bytes : BytesView,
  at : Int32,
  big : Bool,
) -> Double? {
  let size = self.size()
  if at < 0 || at > bytes.length() - size {
    return None
  }
  let mut raw = 0UL
  for i in 0..<size {
    let byte = bytes[at + (if big { i } else { size - 1 - i })]
    raw = (raw << 8) | byte.to_uint64()
  }
  let low = raw.to_uint().reinterpret_as_int()
  Some(
    match self {
      I8 => (low << 24 >> 24).to_double()
      U8 | U16 => low.to_double()
      I16 => (low << 16 >> 16).to_double()
      I32 => low.to_double()
      U32 => raw.to_uint().to_double()
      F32 => Float::reinterpret_from_int(low).to_double()
      F64 => raw.reinterpret_as_double()
    },
  )
}

///|
/// A colour channel of this type as a byte: integers by their range, floats
/// from 0 to 1.
fn Scalar::channel(self : Scalar, v : Double) -> Byte {
  let v = match self {
    F32 | F64 => v * 255.0
    U16 | I16 => v / 257.0
    U32 | I32 => v / 16_843_009.0
    U8 | I8 => v
  }
  if !@values.is_finite(v) || v <= 0.0 {
    0
  } else if v >= 255.0 {
    255
  } else {
    @values.round_half_away(v).to_int().to_byte()
  }
}

///|
priv enum PropertyKind {
  Scalar(Scalar)
  /// The count's type and the items' type.
  List(Scalar, Scalar)
}

///|
priv struct Property {
  name : String
  kind : PropertyKind
}

///|
priv struct Element {
  name : String
  count : UInt64
  properties : Array[Property]
}

///|
/// Bytes per row in a binary file, when every property is a scalar.
fn Element::row_size(self : Element) -> Int32? {
  let mut size = 0
  for p in self.properties {
    match p.kind {
      Scalar(s) => size += s.size()
      List(_) => return None
    }
  }
  Some(size)
}

///|
/// Where the first of `names` that is a scalar property stands.
fn Element::find(self : Element, names : ArrayView[String]) -> Int32? {
  for name in names {
    for i, p in self.properties {
      if p.kind is Scalar(_) && p.name.equal_ignore_ascii_case(name) {
        return Some(i)
      }
    }
  }
  None
}

///|
/// Where x, y and z stand among the properties.
fn Element::xyz(self : Element) -> (Int32, Int32, Int32)? {
  match (self.find(["x"]), self.find(["y"]), self.find(["z"])) {
    (Some(x), Some(y), Some(z)) => Some((x, y, z))
    _ => None
  }
}

///|
/// Where the list of a face's corners stands.
fn Element::face_list(self : Element) -> Int32? {
  for i, p in self.properties {
    if p.kind is List(_) && p.name is ("vertex_indices" | "vertex_index") {
      return Some(i)
    }
  }
  None
}

///|
#derive(Eq)
priv enum Encoding {
  Ascii
  Little
  Big
}

///|
/// What the header says, and where the rows start.
priv struct Header {
  encoding : Encoding
  elements : Array[Element]
  body : Int32
  /// The text of the `comment` lines.
  comments : Array[String]
}

///|
fn Header::element(self : Header, name : String) -> Element? {
  for e in self.elements {
    if e.name == name {
      return Some(e)
    }
  }
  None
}

///|
/// Whether `bytes` start like a PLY file.
pub fn is_ply(bytes : BytesView) -> Bool {
  bytes is [.. b"ply", b'\n' | b'\r', ..]
}

///|
/// ASCII white space, which leaves out the vertical tab.
fn is_blank(b : Byte) -> Bool {
  b is (b' ' | b'\t' | b'\n' | b'\x0C' | b'\r')
}

///|
/// Whether a line is `end_header` alone, with white space around it.
fn ends_header(line : BytesView) -> Bool {
  let mut start = 0
  let mut end = line.length()
  while start < end && is_blank(line[start]) {
    start += 1
  }
  while end > start && is_blank(line[end - 1]) {
    end -= 1
  }
  line.clamped_view(start~, end~) == b"end_header"
}

///|
/// Where the `end_header` line starts and where the data after it does. Comments
/// and `obj_info` may mention the marker: only a complete line that is the
/// directive ends the header.
fn header_end(bytes : BytesView) -> (Int32, Int32)? {
  let limit = if bytes.length() < MAX_HEADER {
    bytes.length()
  } else {
    MAX_HEADER
  }
  let mut start = 0
  while start < limit {
    let mut end = start
    while end < limit && !(bytes[end] is (b'\n' | b'\r')) {
      end += 1
    }
    // A last line without its end counts only where the file ends too.
    let complete = end < limit || end == bytes.length()
    if complete && ends_header(bytes.clamped_view(start~, end~)) {
      // The line end is one byte, or the two of CRLF; no more, since any byte
      // after them is data.
      let body = match bytes.clamped_view(start=end) {
        [b'\r', b'\n', ..] => end + 2
        [_, ..] => end + 1
        [] => end
      }
      return Some((start, body))
    }
    start = end + 1
  }
  None
}

///|
/// `token` as Rust's `parse::<u64>` reads it.
fn parse_count(token : StringView) -> UInt64? {
  let digits = token.strip_prefix("+").unwrap_or(token)
  if digits.is_empty() {
    return None
  }
  let most = 0xFFFF_FFFF_FFFF_FFFFUL
  let mut value = 0UL
  for c in digits {
    guard c is ('0'..<='9') else { return None }
    let digit = (c.to_int() - '0'.to_int()).to_uint64()
    if value > (most - digit) / 10UL {
      return None
    }
    value = value * 10UL + digit
  }
  Some(value)
}

///|
fn ply_header(bytes : BytesView) -> Header raise IoError {
  if !is_ply(bytes) {
    bad_ply("not a PLY file (it must start with `ply`)")
  }
  guard header_end(bytes) is Some((end, body)) else {
    bad_ply("no `end_header` in the first megabyte")
  }
  let text = @utf8.decode_lossy(bytes.clamped_view(end~))
  let mut encoding = None
  let elements : Array[Element] = []
  let comments = []
  let mut first = true
  for piece in text.split("\n") {
    for line in piece.split("\r") {
      if first {
        // `ply`
        first = false
        continue
      }
      if line.strip_prefix("comment ") is Some(comment) {
        comments.push(trim_end(trim_start(comment)).to_owned())
        continue
      }
      match words(line) {
        ["format", .. rest] =>
          encoding = match rest {
            ["ascii", ..] => Some(Ascii)
            ["binary_little_endian", ..] => Some(Little)
            ["binary_big_endian", ..] => Some(Big)
            [other, ..] => bad_ply("unknown format `\{other}`")
            [] => bad_ply("unknown format ``")
          }
        ["element", .. rest] => {
          guard rest is [name, .. rest] else {
            bad_ply("an element without a name")
          }
          guard rest is [count, ..] && parse_count(count) is Some(count) else {
            bad_ply("element `\{name}` has no count")
          }
          if elements.length() >= MAX_PLY_ELEMENTS {
            bad_ply("too many elements")
          }
          elements.push({ name: name.to_owned(), count, properties: [], })
        }
        ["property", .. rest] => {
          guard elements.last() is Some(element) else {
            bad_ply("a property before any element")
          }
          if element.properties.length() >= MAX_PLY_PROPERTIES {
            bad_ply("too many properties")
          }
          element.properties.push(ply_property(rest))
        }
        // `obj_info` and blank lines.
        _ => ()
      }
    }
  }
  guard encoding is Some(encoding) else { bad_ply("no `format` line") }
  { encoding, elements, body, comments, }
}

///|
/// A property from the words after `property`.
fn ply_property(rest : ArrayView[StringView]) -> Property raise IoError {
  let (kind, rest) = match rest {
    ["list", .. rest] => {
      guard rest is [count, .. rest] && Scalar::parse(count) is Some(count) else {
        bad_ply("a list property without a count type")
      }
      guard rest is [item, .. rest] && Scalar::parse(item) is Some(item) else {
        bad_ply("a list property without an item type")
      }
      if !count.is_integer() {
        bad_ply("a list's count must be an integer")
      }
      (PropertyKind::List(count, item), rest)
    }
    [name, .. rest] => {
      guard Scalar::parse(name) is Some(scalar) else {
        bad_ply("unknown property type `\{name}`")
      }
      (PropertyKind::Scalar(scalar), rest)
    }
    [] => bad_ply("unknown property type ``")
  }
  guard rest is [name, ..] else { bad_ply("a property without a name") }
  { name: name.to_owned(), kind, }
}

///|
/// The rows' values, read one after another.
priv struct Rows {
  bytes : BytesView
  encoding : Encoding
  mut at : Int32
}

///|
fn Rows::new(header : Header, bytes : BytesView) -> Rows {
  {
    bytes: bytes.clamped_view(start=header.body),
    encoding: header.encoding,
    at: 0,
  }
}

///|
fn Rows::value(self : Rows, scalar : Scalar) -> Double raise IoError {
  let bytes = self.bytes
  if self.encoding != Ascii {
    guard scalar.read(bytes, self.at, self.encoding == Big) is Some(v) else {
      bad_ply("the file ends early")
    }
    self.at += scalar.size()
    return v
  }
  let n = bytes.length()
  let mut start = self.at
  while start < n && is_blank(bytes[start]) {
    start += 1
  }
  if start == n {
    bad_ply("the file ends early")
  }
  let mut end = start
  while end < n && !is_blank(bytes[end]) {
    end += 1
  }
  self.at = end
  let text = @utf8.decode(bytes.clamped_view(start~, end~)) catch {
    _ => bad_ply("a value is not a number")
  }
  // Integers written as decimals (`255.0`) are taken too.
  guard parse_double(text) is Some(v) else {
    let shown = text.iter().take(32).to_array()
    bad_ply("`\{String::from_array(shown)}` is not a number")
  }
  v
}

///|
/// Pass over `n` values, at most `MAX_PLY_FACE`.
fn Rows::skip(self : Rows, scalar : Scalar, n : Int32) -> Unit raise IoError {
  if self.encoding == Ascii {
    for _ in 0..<n {
      self.value(scalar) |> ignore
    }
  } else {
    let size = n * scalar.size()
    if size > self.bytes.length() - self.at {
      bad_ply("the file ends early")
    }
    self.at += size
  }
}

///|
/// The length of a list.
fn Rows::count(self : Rows, scalar : Scalar) -> Int32 raise IoError {
  let n = self.value(scalar)
  if !(n >= 0.0 && n <= MAX_PLY_FACE.to_double() && n.floor() == n) {
    bad_ply("a list is longer than SolidCraft reads")
  }
  n.to_int()
}

///|
/// `v` as an index into `n` vertices, or `None` for anything else.
fn vertex_index(v : Double, n : UInt64) -> UInt32? {
  if v >= 0.0 && v < n.to_double() && v.floor() == v && v <= 4294967295.0 {
    Some(v.to_uint64().to_uint())
  } else {
    None
  }
}

///|
/// A face's corners, when it has three or more and each names a vertex.
fn face_polygon(list : Array[Double], vertices : UInt64) -> Array[UInt32]? {
  if list.length() < 3 {
    return None
  }
  let corners = Array(capacity=list.length())
  for v in list {
    guard vertex_index(v, vertices) is Some(i) else { return None }
    corners.push(i)
  }
  Some(corners)
}

///|
/// An element whose rows the file cannot hold.
fn[T] too_short(element : Element) -> T raise IoError {
  bad_ply("the file is too short for its \{element.count} \{element.name}")
}

///|
/// How many vertices and faces a PLY file says it has (from its header alone).
pub fn ply_counts(bytes : BytesView) -> (UInt64, UInt64) raise IoError {
  let header = ply_header(bytes)
  let count = (name : String) => {
    match header.element(name) {
      Some(e) => e.count
      None => 0UL
    }
  }
  (count("vertex"), count("face"))
}

///|
/// A PLY file's faces as a mesh named `name` (a fan of triangles per face;
/// colours, normals and texture coordinates are not read), with what could not
/// be read.
pub fn read_ply_mesh(
  bytes : BytesView,
  name : String,
) -> (Array[MeshObject], Array[String]) raise IoError {
  let (vertices, faces) = ply_counts(bytes)
  if faces == 0 {
    bad_ply(
      "the file has no faces: it is a point cloud (insert it with pointcloud.insert)",
    )
  }
  if vertices > MAX_PLY_VERTICES.to_uint64() {
    bad_ply("more than \{MAX_PLY_VERTICES} vertices")
  }
  let positions = []
  let triangles = []
  let bad_faces = ply_mesh_rows(bytes, positions, triangles)
  if !positions.all(p => p.is_finite()) {
    bad_ply("a vertex is not a finite number")
  }
  if triangles.is_empty() {
    bad_ply("no face could be read")
  }
  let warnings = []
  if bad_faces > 0 {
    warnings.push("\{bad_faces} face(s) could not be read and were left out")
  }
  ([MeshObject::new(name~, positions~, triangles~)], warnings)
}

///|
/// Read the vertices and the faces' fans into `positions` and `triangles`, and
/// count the faces that could not be read.
fn ply_mesh_rows(
  bytes : BytesView,
  positions : Array[@values.Vec3],
  triangles : Array[@mesh.Triangle],
) -> Int32 raise IoError {
  let header = ply_header(bytes)
  guard header.element("vertex") is Some(vertex) else {
    bad_ply("no `vertex` element")
  }
  if vertex.xyz() is None {
    bad_ply("the vertices have no `x`, `y` and `z`")
  }
  let mut bad_faces = 0
  let rows = Rows::new(header, bytes)
  let body = rows.bytes.length()
  let slots = Array::make(MAX_PLY_PROPERTIES, 0.0)
  let face = []
  for e in header.elements {
    let xyz = if e.name == "vertex" { e.xyz() } else { None }
    let list = if e.name == "face" { e.face_list() } else { None }
    // A binary element of scalars is a block of bytes: check its size against
    // the file before reading any of it, and pass over it when not needed.
    if rows.encoding != Ascii && e.row_size() is Some(size) {
      let room = body - rows.at
      if size > 0 && e.count > (room / size).to_uint64() {
        too_short(e)
      }
      if xyz is None {
        rows.at += if size > 0 { e.count.to_int() * size } else { 0 }
        continue
      }
    }
    // Row by row. A row takes at least a byte, so a count larger than the file
    // is damage, not a long loop.
    if e.count > body.to_uint64() {
      too_short(e)
    }
    for _ in 0..<e.count.to_int() {
      for i, p in e.properties {
        match p.kind {
          Scalar(scalar) => slots[i] = rows.value(scalar)
          List(count, item) => {
            let n = rows.count(count)
            if list == Some(i) {
              face.clear()
              for _ in 0..<n {
                face.push(rows.value(item))
              }
            } else {
              rows.skip(item, n)
            }
          }
        }
      }
      if xyz is Some((x, y, z)) {
        positions.push(@values.vec3(slots[x], slots[y], slots[z]))
      } else if list is Some(_) {
        match face_polygon(face, vertex.count) {
          Some(p) => {
            for k in 1..<(p.length() - 1) {
              triangles.push((p[0], p[k], p[k + 1]))
            }
            if triangles.length() > MAX_PLY_TRIANGLES {
              bad_ply("more than \{MAX_PLY_TRIANGLES} triangles")
            }
          }
          None => bad_faces += 1
        }
      }
    }
  }
  bad_faces
}
