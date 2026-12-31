// Files of scanned points: PLY, PCD, E57 and text with `x y z` on a line, which may go on with
// `r g b`, or with an intensity and then `r g b` as PTS files have it. Ported from
// `crates/io/src/point_cloud.rs`. A file with more points than asked for is thinned evenly. The
// points are kept from the first one, in single precision.

///|
/// The most points of a cloud.
pub const MAX_POINTS : Int32 = 20_000_000

///|
/// How many are kept of a file unless another number is asked for.
pub const USUAL_POINTS : Int32 = 5_000_000

///|
/// The largest file, and the most its points may take unpacked.
pub const MAX_FILE : Int32 = 536870912

///|
/// The farthest a coordinate may be from the origin, in mm.
const MAX_COORD : Double = 1.0e9

///|
/// The most properties of a cloud.
const MAX_COLUMNS : Int32 = 64

///|
/// The endings of the files that are read.
pub let file_endings : ReadOnlyArray[String] = [
  "ply", "pcd", "e57", "xyz", "pts", "asc",
]

///|
/// What a file holds, in the file's units.
priv struct Table {
  /// x, y and z of each point.
  positions : Array[Double]
  /// Red, green and blue of each, when `colored`.
  colors : Array[Byte]
  colored : Bool
  complex : @meshio.Complex
  /// How many points the file has.
  count : UInt64
  bad_faces : Int32
  /// Edges and faces left out because the points were thinned.
  cells_left_out : UInt64
  /// Points without a position, left out before thinning.
  mut skipped : UInt64
}

///|
fn Table::new(count : UInt64, colored : Bool) -> Table {
  {
    positions: [],
    colors: [],
    colored,
    complex: { segments: [], triangles: [], columns: [], names: [], },
    count,
    bad_faces: 0,
    cells_left_out: 0,
    skipped: 0,
  }
}

///|
/// A cloud of points as read from a file, in mm.
pub struct Scanned {
  /// The first point; the others are from there.
  origin : @values.Vec3
  /// x, y and z of each point.
  points : Array[Float]
  /// Red, green and blue of each, or none.
  colors : Bytes
  /// How many points the file has.
  source_points : UInt64
  /// Edges, triangles and the file's other numbers.
  complex : @meshio.Complex
  /// What was left out.
  said : Array[String]
}

///|
fn divided_up(a : UInt64, b : UInt64) -> UInt64 {
  a / b + (if a % b == 0 { 0 } else { 1 })
}

///|
/// Which points are kept of `n` so that they are at most `most`: every so many.
fn stride_of(n : UInt64, most : Int32) -> UInt64 {
  UInt64::max(1, divided_up(n, most.to_uint64()))
}

///|
/// A colour's part from 0 to 255 as a byte.
fn channel_of(v : Double) -> Byte {
  if !(v > 0.0) {
    0
  } else if v >= 255.0 {
    255
  } else {
    @values.round_half_away(v).to_int().to_byte()
  }
}

///|
fn ending(name : String) -> String {
  match name.rev_find(".") {
    Some(at) => name[at + 1:].to_lower().to_owned()
    None => ""
  }
}

///|
/// Whether a file of this name is read as a cloud of points.
pub fn is_cloud(name : String) -> Bool {
  file_endings.iter().contains(ending(name))
}

///|
/// Points kept as they are read.
priv struct Kept {
  scale : Double
  most : Int32
  mut origin : @values.Vec3?
  points : Array[Float]
  colors : Array[Byte]
  mut colored : Bool
  mut bad : UInt64
}

///|
fn Kept::placed(
  self : Kept,
  x : Double,
  y : Double,
  z : Double,
) -> @values.Vec3? {
  let near = (v : Double) => v.abs() <= MAX_COORD
  let x = x * self.scale
  let y = y * self.scale
  let z = z * self.scale
  if near(x) && near(y) && near(z) {
    Some(@values.vec3(x, y, z))
  } else {
    None
  }
}

///|
/// Keep a point, unless it is out of range.
fn Kept::push(
  self : Kept,
  x : Double,
  y : Double,
  z : Double,
  rgb : (Byte, Byte, Byte),
) -> Bool {
  guard self.placed(x, y, z) is Some(p) && self.points.length() / 3 < self.most else {
    self.bad += 1
    return false
  }
  let o = match self.origin {
    Some(o) => o
    None => {
      self.origin = Some(p)
      p
    }
  }
  self.points.push(Float::from_double(p.x - o.x))
  self.points.push(Float::from_double(p.y - o.y))
  self.points.push(Float::from_double(p.z - o.z))
  if self.colored {
    self.colors.push(rgb.0)
    self.colors.push(rgb.1)
    self.colors.push(rgb.2)
  }
  true
}

///|
fn read_ply(bytes : BytesView, most : Int32) -> Table raise Refused {
  let read = @meshio.read_ply_cloud(bytes, most) catch {
    e => refuse(e.to_string())
  }
  let positions = Array(capacity=read.positions.length() * 3)
  for p in read.positions {
    positions.push(p.x)
    positions.push(p.y)
    positions.push(p.z)
  }
  let colors = []
  if read.colors is Some(list) {
    for c in list {
      colors.push(c.0)
      colors.push(c.1)
      colors.push(c.2)
    }
  }
  {
    positions,
    colors,
    colored: read.colors is Some(_),
    complex: read.complex,
    count: read.vertices,
    bad_faces: read.bad_faces,
    cells_left_out: read.cells_left_out,
    skipped: 0,
  }
}

///|
/// Read a file of scanned points, by the ending of its name, whose lengths are `scale` mm each,
/// keeping at most `most` points.
pub fn read(
  bytes : BytesView,
  name : String,
  scale~ : Double = 1.0,
  most~ : Int32 = USUAL_POINTS,
) -> Scanned raise Refused {
  if !is_cloud(name) {
    refuse(
      "only PLY, PCD, E57, XYZ, PTS and ASC files (.ply, .pcd, .e57, .xyz, .pts, .asc) can be inserted as point clouds",
    )
  }
  if bytes.length() > MAX_FILE {
    refuse(
      "the file is larger than \{MAX_FILE >> 20} MB, the most that is read here",
    )
  }
  let most = most.clamp(min=1, max=MAX_POINTS)
  let keep = {
    scale,
    most,
    origin: None,
    points: [],
    colors: [],
    colored: false,
    bad: 0,
  }
  let table = match ending(name) {
    _ if @meshio.is_ply(bytes) => Some(read_ply(bytes, most))
    "ply" => Some(read_ply(bytes, most))
    "pcd" => Some(read_pcd(bytes, most))
    "e57" => Some(read_e57(bytes, most))
    _ => None
  }
  let said = []
  let mut count = 0UL
  let mut stride = 1UL
  let mut complex : @meshio.Complex = {
    segments: [],
    triangles: [],
    columns: [],
    names: [],
  }
  match table {
    Some(t) => {
      // Points without a position were left out before thinning: they count as unread.
      keep.bad += t.skipped
      let n = t.positions.length() / 3
      let whole = if t.count > t.skipped { t.count - t.skipped } else { 0 }
      stride = stride_of(whole, if n > 1 { n } else { 1 })
      keep.colored = t.colored
      let kept = Array(capacity=n)
      for i in 0..<n {
        let rgb = if t.colored {
          (t.colors[i * 3], t.colors[i * 3 + 1], t.colors[i * 3 + 2])
        } else {
          (255, 255, 255)
        }
        kept.push(
          keep.push(
            t.positions[i * 3],
            t.positions[i * 3 + 1],
            t.positions[i * 3 + 2],
            rgb,
          ),
        )
      }
      // A point left out takes with it its numbers and whatever ends on it.
      complex = t.complex
      if keep.bad > 0 {
        let (rest, cut) = spanned(t.complex, kept)
        complex = rest
        if cut > 0 {
          said.push(
            "\{cut} segment(s) and triangle(s) left out, since a point they end on could not be read",
          )
        }
      }
      if t.bad_faces > 0 {
        said.push("\{t.bad_faces} face(s) could not be read and were left out")
      }
      if t.cells_left_out > 0 {
        said.push(
          "\{t.cells_left_out} edge(s) and face(s) left out, since thinning the points would cut them",
        )
      }
      count = t.count
    }
    None => {
      let read = read_text(bytes, keep)
      count = read.0
      stride = read.1
    }
  }
  guard keep.origin is Some(origin) else {
    refuse("the file has no points SolidCraft can read")
  }
  if keep.bad > 0 {
    said.push("\{keep.bad} point(s) could not be read and were left out")
  }
  if stride > 1 {
    said.push(
      "\{keep.points.length() / 3} of the file's \{count} points kept (one in \{stride})",
    )
  }
  {
    origin,
    points: keep.points,
    colors: Bytes::from_array(keep.colors),
    source_points: count,
    complex,
    said,
  }
}

///|
/// The part of a complex on the points that are `kept`: those points, numbered in order, with their
/// numbers, and the segments and triangles all of whose corners are among them, with theirs. Also
/// how many segments and triangles it leaves out.
fn spanned(
  complex : @meshio.Complex,
  kept : Array[Bool],
) -> (@meshio.Complex, Int32) {
  let mut next = 0U
  let numbered = kept.map(k => {
    if k {
      next += 1
      Some(next - 1)
    } else {
      None
    }
  })
  let restrict = (indices : Array[UInt32], n : Int32) => {
    let ids = []
    let whole = []
    for i in 0..<(indices.length() / n) {
      let corners = indices[i * n:(i + 1) * n].filter_map(at => {
        numbered.get(at.reinterpret_as_int()).bind(x => x)
      })
      whole.push(corners.length() == n)
      if corners.length() == n {
        ids.append(corners)
      }
    }
    (ids, whole)
  }
  let (segments, on_segments) = restrict(complex.segments, 2)
  let (triangles, on_triangles) = restrict(complex.triangles, 3)
  let left_out = [..on_segments, ..on_triangles].filter(k => !k).length()
  let columns : Array[@meshio.Column] = complex.columns.map(c => {
    let mask = match c.on {
      Point => kept
      Segment => on_segments
      Triangle => on_triangles
    }
    let values = []
    for i, v in c.values {
      if i < mask.length() && mask[i] {
        values.push(v)
      }
    }
    { ..c, values, }
  })
  ({ segments, triangles, columns, names: complex.names, }, left_out)
}

///|
/// The numbers of a line, at most 16 of them; `false` for a line that isn't data.
fn numbers(line : BytesView, out : Array[Double]) -> Bool {
  out.clear()
  let n = line.length()
  let mut i = 0
  while i < n {
    while i < n && line[i] is (b' ' | b'\t' | b',' | b';') {
      i += 1
    }
    let from = i
    while i < n && !(line[i] is (b' ' | b'\t' | b',' | b';')) {
      i += 1
    }
    if i > from {
      guard number(line[from:i]) is Some(v) else { return false }
      if out.length() < 16 {
        out.push(v)
      }
    }
  }
  true
}

///|
/// The lines of a text, without white space at their ends.
priv struct Lines {
  bytes : BytesView
  mut at : Int32
}

///|
fn Lines::next(self : Lines) -> BytesView? {
  let b = self.bytes
  let n = b.length()
  if self.at >= n {
    return None
  }
  let mut from = self.at
  let mut end = from
  while end < n && b[end] != b'\n' {
    end += 1
  }
  self.at = end + 1
  let blank = (c : Byte) => is_blank(c) || c == b'\x0b'
  while from < end && blank(b[from]) {
    from += 1
  }
  while end > from && blank(b[end - 1]) {
    end -= 1
  }
  Some(b[from:end])
}

///|
/// Whether a line has nothing that is meant as data.
fn is_note(line : BytesView) -> Bool {
  line is [] || line is [b'#', ..] || line is [b'/', b'/', ..]
}

///|
/// Read text into `keep`; how many points it has, and which were kept: every so many.
fn read_text(bytes : BytesView, keep : Kept) -> (UInt64, UInt64) raise Refused {
  let bytes = if bytes is [b'\xef', b'\xbb', b'\xbf', .. rest] {
    rest
  } else {
    bytes
  }
  let lines : Lines = { bytes, at: 0, }
  // An ESRI grid is an ASC file too, but one of heights in rows: read as points it is nonsense.
  while lines.next() is Some(line) {
    if split_words(line) is [first, ..] {
      if text_of(first).equal_ignore_ascii_case("ncols") {
        refuse(
          "the file is a grid of heights (an ESRI ASCII grid), not a list of points",
        )
      }
      break
    }
  }
  let v = []
  // The points are counted when there are more lines than are kept. A line with the count, notes,
  // blank lines and lines that can't be read aren't among them.
  let mut count = 0
  let mut stride = 1UL
  lines.at = 0
  while count <= keep.most && lines.next() is Some(_) {
    count += 1
  }
  if count > keep.most {
    let mut points = 0UL
    lines.at = 0
    while lines.next() is Some(line) {
      if !is_note(line) &&
        numbers(line, v) &&
        v.length() >= 3 &&
        keep.placed(v[0], v[1], v[2]) is Some(_) {
        points += 1
      }
    }
    stride = stride_of(points, keep.most)
  }
  // Where the colour is: after x, y and z (6 numbers), or after an intensity too (7, as PTS).
  let mut rgb_at = None
  let mut data = 0UL
  let mut eligible = 0UL
  lines.at = 0
  while lines.next() is Some(line) {
    if is_note(line) {
      continue
    }
    if !numbers(line, v) {
      keep.bad += 1
      continue
    }
    if v.length() < 3 {
      // A PTS file's first line is its count.
      if data > 0 || v.length() != 1 {
        keep.bad += 1
      }
      continue
    }
    data += 1
    if keep.placed(v[0], v[1], v[2]) is None {
      keep.bad += 1
      continue
    }
    let at = match rgb_at {
      Some(at) => at
      None => {
        let at = match v.length() {
          6 => 3
          n if n >= 7 => 4
          _ => -1
        }
        rgb_at = Some(at)
        keep.colored = at >= 0
        at
      }
    }
    eligible += 1
    if (eligible - 1) % stride != 0 {
      continue
    }
    let rgb = if at >= 0 &&
      v.length() >= at + 3 &&
      @values.is_finite(v[at]) &&
      @values.is_finite(v[at + 1]) &&
      @values.is_finite(v[at + 2]) {
      (channel_of(v[at]), channel_of(v[at + 1]), channel_of(v[at + 2]))
    } else {
      (255, 255, 255)
    }
    keep.push(v[0], v[1], v[2], rgb) |> ignore
  }
  (data, stride)
}
