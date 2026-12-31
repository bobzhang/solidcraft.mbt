// E57 files (ASTM E2807), which laser scanners write. Ported from `crates/io/src/e57.rs`. The file
// is cut into pages, each ending in a CRC-32C checksum. An XML part describes the scans (`/data3D`):
// the fields of a point (its `prototype`), how many points, where the scan stood (`pose`) and where
// its points are: packets, each with a run of bytes for every field, whose values are packed with as
// many bits as their range needs. All the scans are read into one cloud, each moved by its pose. The
// file is untrusted: every checksum, offset and count is checked, and the packets of all the scans
// together may not add up to more than the file.

///|
let signature : Bytes = b"ASTM-E57"

///|
/// The file's header: the signature, the version, the file's length, where the XML is and how long
/// it is, and the page size.
const E57_HEADER : Int32 = 48

///|
/// The bytes at the end of each page with its checksum.
const CHECKSUM : Int32 = 4

///|
/// The largest XML part, the most elements in it and how deeply they may nest.
const MAX_XML : UInt64 = 67108864

///|
const MAX_ELEMENTS : Int32 = 1048576

///|
const MAX_DEPTH : Int32 = 64

///|
const MAX_SCANS : Int32 = 4096

///|
fn[T] bad_e57(why : String) -> T raise Refused {
  refuse("E57: \{why}")
}

///|
fn[T] e57_ends() -> T raise Refused {
  bad_e57("the file ends early")
}

///|
fn long(b : BytesView, at : Int32, size : Int32) -> UInt64 raise Refused {
  guard unsigned(b, at, size) is Some(v) else { e57_ends() }
  v
}

///|
/// The table of CRC-32C (Castagnoli), for the reflected polynomial.
let crc_table : FixedArray[UInt32] = FixedArray::makei(256, i => {
  let mut c = i.reinterpret_as_uint()
  for _ in 0..<8 {
    c = if (c & 1) == 1 { (c >> 1) ^ 0x82F63B78 } else { c >> 1 }
  }
  c
})

///|
fn crc32c(data : BytesView) -> UInt32 {
  let mut c = 0xFFFFFFFFU
  for b in data {
    c = crc_table[((c ^ b.to_uint()) & 0xFF).reinterpret_as_int()] ^ (c >> 8)
  }
  c ^ 0xFFFFFFFF
}

///|
/// A file without the checksums that end its pages.
priv struct Pages {
  bytes : Bytes
  page : Int32
}

///|
/// The file's pages after checking each checksum, and where the XML is and how long.
fn e57_pages(bytes : BytesView) -> (Pages, UInt64, UInt64) raise Refused {
  if !bytes.has_prefix(signature) {
    bad_e57("the file does not start with `ASTM-E57`")
  }
  let major = long(bytes, 8, 4)
  if major != 1 {
    bad_e57("version \{major} of the format is not read (only version 1)")
  }
  let length = long(bytes, 16, 8)
  let xml = (long(bytes, 24, 8), long(bytes, 32, 8))
  let page = long(bytes, 40, 8)
  if page < (E57_HEADER + CHECKSUM).to_uint64() || page > 16777216 {
    bad_e57("a page of \{page} bytes")
  }
  if length != bytes.length().to_uint64() {
    bad_e57(
      "the file says it is \{length} bytes long, but it is \{bytes.length()}",
    )
  }
  let page = page.to_int()
  if bytes.length() % page != 0 {
    bad_e57("the file is not a whole number of pages")
  }
  let body = page - CHECKSUM
  let count = bytes.length() / page
  let out = FixedArray::make(count * body, b'\x00')
  for i in 0..<count {
    let data = bytes[i * page:i * page + body]
    let at = i * page + body
    let stored = (bytes[at].to_uint() << 24) |
      (bytes[at + 1].to_uint() << 16) |
      (bytes[at + 2].to_uint() << 8) |
      bytes[at + 3].to_uint()
    if crc32c(data) != stored {
      bad_e57(
        "page \{i + 1} of the file is damaged: its checksum does not match",
      )
    }
    for k in 0..<body {
      out[i * body + k] = data[k]
    }
  }
  ({ bytes: Bytes::from_array(out), page, }, xml.0, xml.1)
}

///|
/// Where an offset into the file is once the checksums are taken out.
fn Pages::at(self : Pages, physical : UInt64) -> Int32 raise Refused {
  let page = self.page.to_uint64()
  let body = page - CHECKSUM.to_uint64()
  if physical % page >= body {
    bad_e57("an offset (\{physical}) points into a page's checksum")
  }
  if physical > 0x7FFF_FFFFUL {
    e57_ends()
  }
  (physical / page * body + physical % page).to_int()
}

///|
/// An element of the XML part: its name without a prefix, its attributes, its text and the elements
/// in it.
priv struct Node {
  name : String
  attributes : Array[(String, String)]
  mut text : String
  children : Array[Node]
}

///|
fn Node::child(self : Node, name : String) -> Node? {
  self.children.iter().find_first(c => c.name == name)
}

///|
fn Node::attribute(self : Node, key : String) -> String? {
  self.attributes.iter().find_first(a => a.0 == key).map(a => a.1)
}

///|
fn finite(text : String) -> Double raise Refused {
  guard number(@utf8.encode(text.trim())) is Some(v) && @values.is_finite(v) else {
    bad_e57("`\{short(text)}` is not a number")
  }
  v
}

///|
/// The number that is the text of a child, 0 when it has none (as the format says), and `None`
/// without such a child.
fn Node::number_in(self : Node, name : String) -> Double? raise Refused {
  guard self.child(name) is Some(child) else { return None }
  let text = child.text.trim()
  Some(if text.is_empty() { 0.0 } else { finite(text.to_owned()) })
}

///|
fn Node::float(
  self : Node,
  key : String,
  usual : Double,
) -> Double raise Refused {
  match self.attribute(key) {
    None => usual
    Some(text) => finite(text)
  }
}

///|
fn Node::integer(
  self : Node,
  key : String,
  usual : Int64,
) -> Int64 raise Refused {
  guard self.attribute(key) is Some(text) else { return usual }
  let bytes = @utf8.encode(text.trim())
  let below = bytes is [b'-', ..]
  match whole(if below { bytes[1:] } else { bytes }) {
    Some(v) if below &&
      v <= 0x8000_0000_0000_0000UL &&
      !(bytes is [_, b'+', ..]) => (0UL - v).reinterpret_as_int64()
    Some(v) if !below && v < 0x8000_0000_0000_0000UL => v.reinterpret_as_int64()
    _ => bad_e57("`\{short(text)}` is not a whole number")
  }
}

///|
fn node_of(tag : @xml.Tag) -> Node {
  let attributes = []
  let all = tag.attributes()
  for ;; {
    let next = all.next() catch { _ => None }
    guard next is Some(a) else { break }
    let value = a.value() catch { _ => text_of(a.raw) }
    attributes.push((text_of(a.local_name()), value))
  }
  { name: text_of(tag.local_name()), attributes, text: "", children: [], }
}

///|
/// The `e57Root` of the XML part.
fn e57_root(xml : BytesView) -> Node raise Refused {
  let stack : Array[Node] = [
    { name: "", attributes: [], text: "", children: [], },
  ]
  let mut count = 0
  let many = "the XML part has too many elements or nests them too deeply"
  try {
    let reader = @xml.Reader::new(xml, max_depth=MAX_DEPTH + 1)
    for ;; {
      match reader.next() {
        Start(tag) => {
          count += 1
          if count > MAX_ELEMENTS || stack.length() > MAX_DEPTH {
            bad_e57(many)
          }
          stack.push(node_of(tag))
        }
        Empty(tag) => {
          count += 1
          if count > MAX_ELEMENTS || stack.length() > MAX_DEPTH {
            bad_e57(many)
          }
          stack[stack.length() - 1].children.push(node_of(tag))
        }
        End(_) => {
          if stack.length() < 2 {
            bad_e57("the XML part closes an element it never opened")
          }
          let node = stack.unsafe_pop()
          stack[stack.length() - 1].children.push(node)
        }
        Text(t) | CData(t) => {
          let node = stack[stack.length() - 1]
          node.text = if node.text == "" {
            text_of(t)
          } else {
            node.text + text_of(t)
          }
        }
        Eof => break
        _ => ()
      }
    }
  } catch {
    @timeline.Refused(why) => raise Refused(why)
    e => bad_e57("the XML part cannot be read: \{e}")
  }
  if stack.length() != 1 {
    bad_e57("the XML part ends inside an element")
  }
  guard stack[0].child("e57Root") is Some(root) else {
    bad_e57("the XML part has no `e57Root`")
  }
  root
}

///|
/// How a field's values are stored.
priv enum Kind {
  Float(double~ : Bool)
  /// Whole numbers from `min`, each in `bits` bits, then scaled: `value · scale + offset`.
  Integer(min~ : Int64, bits~ : Int32, scale~ : Double, offset~ : Double)
  /// Another type, a text: passed over, and refused only where a number is needed.
  Other
}

///|
priv struct Field {
  name : String
  kind : Kind
  /// The smallest and largest values that the field says it holds.
  range : (Double, Double)
}

///|
fn Field::of(node : Node) -> Field raise Refused {
  let name = node.name
  match node.attribute("type") {
    Some("Float") =>
      {
        name,
        kind: Float(double=node.attribute("precision") != Some("single")),
        range: (
          node.float("minimum", @double.min_value),
          node.float("maximum", @double.max_value),
        ),
      }
    Some("Integer" | "ScaledInteger" as kind) => {
      let min = node.integer("minimum", @int64.MIN_VALUE)
      let max = node.integer("maximum", @int64.MAX_VALUE)
      if min > max {
        bad_e57("the field `\{short(name)}` has its minimum over its maximum")
      }
      // As many bits as the values from the minimum to the maximum need.
      let bits = 64 - (max - min).reinterpret_as_uint64().clz()
      let (scale, offset) = if kind == "ScaledInteger" {
        (node.float("scale", 1.0), node.float("offset", 0.0))
      } else {
        (1.0, 0.0)
      }
      if scale == 0.0 {
        bad_e57("the field `\{short(name)}` has a scale of 0")
      }
      let a = min.to_double() * scale + offset
      let b = max.to_double() * scale + offset
      {
        name,
        kind: Integer(min~, bits~, scale~, offset~),
        range: if a < b {
          (a, b)
        } else {
          (b, a)
        },
      }
    }
    _ => { name, kind: Other, range: (0.0, 0.0), }
  }
}

///|
fn Field::is_integer(self : Field) -> Bool {
  self.kind is Integer(scale=1.0, offset=0.0, ..)
}

///|
/// A field's packed values: the runs of bytes that the packets hold for it, read as one stream of
/// bits, lowest first.
priv struct Stream {
  bytes : Bytes
  /// Where each run starts and ends.
  runs : Array[(Int32, Int32)]
  mut run : Int32
  mut at : Int32
  mut bit : Int32
}

///|
fn Stream::new(bytes : Bytes, runs : Array[(Int32, Int32)]) -> Stream {
  let at = if runs is [first, ..] { first.0 } else { 0 }
  { bytes, runs, run: 0, at, bit: 0, }
}

///|
/// The next `n` bits, at most 64.
fn Stream::bits(self : Stream, n : Int32) -> UInt64 raise Refused {
  let mut value = 0UL
  let mut got = 0
  while got < n {
    while self.run < self.runs.length() && self.at >= self.runs[self.run].1 {
      self.run += 1
      if self.run < self.runs.length() {
        self.at = self.runs[self.run].0
      }
    }
    if self.run >= self.runs.length() {
      bad_e57("a scan has fewer values than points")
    }
    let left = 8 - self.bit
    let take = if left < n - got { left } else { n - got }
    let part = (self.bytes[self.at].to_int() >> self.bit) & ((1 << take) - 1)
    value = value | (part.to_uint64() << got)
    got += take
    self.bit += take
    if self.bit == 8 {
      self.bit = 0
      self.at += 1
    }
  }
  value
}

///|
fn Stream::value(self : Stream, kind : Kind) -> Double raise Refused {
  match kind {
    Float(double=true) => self.bits(64).reinterpret_as_double()
    Float(double=false) =>
      Float::reinterpret_from_uint(self.bits(32).to_uint()).to_double()
    Integer(min~, bits~, scale~, offset~) => {
      let raw = self.bits(bits)
      let sum = min + raw.reinterpret_as_int64()
      // Past the largest signed number the sum is a negative one.
      let v = if sum >= min && raw < 0x8000_0000_0000_0000UL {
        sum.to_double()
      } else if min < 0 {
        sum.reinterpret_as_uint64().to_double()
      } else {
        min.to_double() + raw.to_double()
      }
      v * scale + offset
    }
    Other => bad_e57("a field the points need is not a number")
  }
}

///|
/// What all the scans together may take: the bytes of their packets, which scans that share their
/// points would count again and again, and the points of scans whose every field holds one value,
/// which take no bytes at all.
priv struct Budget {
  mut bytes : Int32
  mut constant : UInt64
}

///|
/// The runs of bytes that each of `fields` fields has in the section at `start`.
fn packets(
  pages : Pages,
  start : Int32,
  fields : Int32,
  budget : Budget,
) -> Array[Array[(Int32, Int32)]] raise Refused {
  let b = pages.bytes[:]
  // The section's header: its kind (1, points), its length and where its first packet is.
  if unsigned(b, start, 1) != Some(1) {
    bad_e57("a scan's points are not in a section of points")
  }
  let length = long(b, start + 8, 8)
  if length > (b.length() - start).to_uint64() {
    e57_ends()
  }
  let end = start + length.to_int()
  let mut at = pages.at(long(b, start + 16, 8))
  let out = Array::makei(fields, _ => [])
  while at < end {
    let kind = b[at].to_int()
    let length = long(b, at + 2, 2).to_int() + 1
    if length > end - at {
      e57_ends()
    }
    if length > budget.bytes {
      bad_e57(
        "the scans' packets add up to more than the file: scans share their points",
      )
    }
    budget.bytes -= length
    match kind {
      // Points: how many runs, their lengths, then the runs.
      1 => {
        let packet = b[at:at + length]
        let n = long(packet, 4, 2).to_int()
        if n != fields {
          bad_e57("a packet has \{n} runs of values for \{fields} fields")
        }
        let mut from = 6 + 2 * n
        for i, runs in out {
          let size = long(packet, 6 + 2 * i, 2).to_int()
          if from + size > length {
            bad_e57("a packet's runs of values are longer than the packet")
          }
          if size > 0 {
            runs.push((at + from, at + from + size))
          }
          from += size
        }
      }
      // An index of the packets, or padding.
      0 | 2 => ()
      _ => bad_e57("a packet of an unknown kind (\{kind})")
    }
    at += length
  }
  out
}

///|
/// One scan: its fields, the runs of bytes for each, how many points it has, where it stood and the
/// range of its colours.
priv struct Scan {
  fields : Array[Field]
  runs : Array[Array[(Int32, Int32)]]
  records : UInt64
  turn : FixedArray[Double]
  shift : (Double, Double, Double)
  limits : Array[(Double, Double)?]
}

///|
/// The rotation that a quaternion `w, x, y, z` makes, row by row.
fn turned(
  w : Double,
  x : Double,
  y : Double,
  z : Double,
) -> FixedArray[Double] raise Refused {
  let n = (w * w + x * x + y * y + z * z).sqrt()
  if !(@values.is_finite(n) && n > 1.0e-9) {
    bad_e57("a scan's rotation is not a rotation")
  }
  let w = w / n
  let x = x / n
  let y = y / n
  let z = z / n
  [
    1.0 - 2.0 * (y * y + z * z),
    2.0 * (x * y - w * z),
    2.0 * (x * z + w * y),
    2.0 * (x * y + w * z),
    1.0 - 2.0 * (x * x + z * z),
    2.0 * (y * z - w * x),
    2.0 * (x * z - w * y),
    2.0 * (y * z + w * x),
    1.0 - 2.0 * (x * x + y * y),
  ]
}

///|
fn Scan::of(node : Node, pages : Pages, budget : Budget) -> Scan raise Refused {
  guard node.child("points") is Some(points) &&
    points.attribute("type") == Some("CompressedVector") else {
    bad_e57("a scan has no points")
  }
  guard points.child("prototype") is Some(prototype) else {
    bad_e57("a scan's points have no prototype")
  }
  if prototype.children.length() > MAX_FIELDS {
    bad_e57("a point has more than \{MAX_FIELDS} fields")
  }
  let fields = prototype.children.map(c => Field::of(c))
  // No codecs means the bit packing for every field; a codec may also name it.
  if points.child("codecs") is Some(codecs) {
    for codec in codecs.children {
      if codec.child("bitPackCodec") is None {
        let name = match
          codec.children.iter().find_first(c => c.name != "inputs") {
          Some(c) => c.name
          None => codec.name
        }
        bad_e57(
          "the points are packed with `\{short(name)}`, which is not read",
        )
      }
    }
  }
  let records = points.integer("recordCount", 0)
  if records < 0 {
    bad_e57("a scan has fewer than no points")
  }
  let records = records.reinterpret_as_uint64()
  let offset = points.integer("fileOffset", -1)
  if offset < 0 {
    bad_e57("a scan does not say where its points are")
  }
  let runs = packets(
    pages,
    pages.at(offset.reinterpret_as_uint64()),
    fields.length(),
    budget,
  )
  // A point takes at least one bit, unless every field holds one value: then its points take none,
  // and only as many are made as a cloud can hold.
  let mut bits = 0UL
  for list in runs {
    for run in list {
      bits += (run.1 - run.0).to_uint64() * 8
    }
  }
  if bits == 0 {
    if records > budget.constant {
      bad_e57("a scan says it has \{records} points of one value each")
    }
    budget.constant -= records
  } else if records > bits {
    bad_e57("a scan says it has \{records} points, more than its data holds")
  }
  let part = (node : Node?, name : String, usual : Double) => {
    match node {
      None => usual
      Some(node) => node.number_in(name).unwrap_or(usual)
    }
  }
  let pose = node.child("pose")
  let q = pose.bind(p => p.child("rotation"))
  let t = pose.bind(p => p.child("translation"))
  let turn = turned(
    part(q, "w", 1.0),
    part(q, "x", 0.0),
    part(q, "y", 0.0),
    part(q, "z", 0.0),
  )
  let shift = (part(t, "x", 0.0), part(t, "y", 0.0), part(t, "z", 0.0))
  let limits : Array[(Double, Double)?] = [None, None, None]
  if node.child("colorLimits") is Some(l) {
    for i, name in ["Red", "Green", "Blue"] {
      if l.number_in("color\{name}Minimum") is Some(lo) &&
        l.number_in("color\{name}Maximum") is Some(hi) &&
        hi > lo {
        limits[i] = Some((lo, hi))
      }
    }
  }
  { fields, runs, records, turn, shift, limits, }
}

///|
/// Which of a scan's fields has each value that a point needs, as streams to read.
priv struct Reading {
  scan : Scan
  /// x, y and z, or range, azimuth and elevation when `spherical`.
  position : Array[(Field, Stream)]
  spherical : Bool
  missing : (Field, Stream)?
  color : Array[(Field, Stream)]
  colorless : (Field, Stream)?
  intensity : (Field, Stream)?
  dim : (Field, Stream)?
}

///|
/// Start to read a scan's points.
fn Scan::reading(self : Scan, pages : Pages) -> Reading raise Refused {
  let at = (name : String) => {
    match self.fields.search_by(f => f.name == name) {
      Some(i) => Some((self.fields[i], Stream::new(pages.bytes, self.runs[i])))
      None => None
    }
  }
  let three = (a : String, b : String, c : String) => {
    match (at(a), at(b), at(c)) {
      (Some(a), Some(b), Some(c)) => [a, b, c]
      _ => []
    }
  }
  let straight = three("cartesianX", "cartesianY", "cartesianZ")
  let spherical = straight.is_empty()
  let position = if spherical {
    three("sphericalRange", "sphericalAzimuth", "sphericalElevation")
  } else {
    straight
  }
  if position.is_empty() {
    bad_e57(
      "a scan's points have neither `cartesianX`, `cartesianY` and `cartesianZ` nor a range and two angles",
    )
  }
  let out = {
    scan: self,
    position,
    spherical,
    missing: at(
      if spherical {
        "sphericalInvalidState"
      } else {
        "cartesianInvalidState"
      },
    ),
    color: three("colorRed", "colorGreen", "colorBlue"),
    colorless: at("isColorInvalid"),
    intensity: at("intensity"),
    dim: at("isIntensityInvalid"),
  }
  // A field the points need must be a number; the others may be anything.
  let used = [..out.position, ..out.color]
  for one in [out.missing, out.colorless, out.intensity, out.dim] {
    if one is Some(one) {
      used.push(one)
    }
  }
  if used.iter().find_first(f => f.0.kind is Other) is Some((f, _)) {
    bad_e57("the field `\{short(f.name)}` is not a number")
  }
  out
}

///|
fn next(one : (Field, Stream)) -> Double raise Refused {
  one.1.value(one.0.kind)
}

///|
/// Whether the next flag of a field is set.
fn flagged(one : (Field, Stream)?) -> Bool raise Refused {
  match one {
    None => false
    Some(one) => next(one) != 0.0
  }
}

///|
/// The next point's place in the cloud; `None` when the file marks it as having none, or it is not
/// a number.
fn Reading::point(self : Reading) -> (Double, Double, Double)? raise Refused {
  let a = next(self.position[0])
  let b = next(self.position[1])
  let c = next(self.position[2])
  let gone = flagged(self.missing)
  let (x, y, z) = if self.spherical {
    let flat = a * @det.cos(c)
    (flat * @det.cos(b), flat * @det.sin(b), a * @det.sin(c))
  } else {
    (a, b, c)
  }
  let m = self.scan.turn
  let t = self.scan.shift
  let x1 = m[0] * x + m[1] * y + m[2] * z + t.0
  let y1 = m[3] * x + m[4] * y + m[5] * z + t.1
  let z1 = m[6] * x + m[7] * y + m[8] * z + t.2
  if !gone &&
    @values.is_finite(x1) &&
    @values.is_finite(y1) &&
    @values.is_finite(z1) {
    Some((x1, y1, z1))
  } else {
    None
  }
}

///|
/// The next point's colour, over the range that the scan's `colorLimits` or else the field gives;
/// white without one.
fn Reading::shade(self : Reading) -> (Byte, Byte, Byte) raise Refused {
  if self.color.is_empty() {
    return (255, 255, 255)
  }
  let channel = (k : Int32) => {
    let v = next(self.color[k])
    let range = self.color[k].0.range
    let (lo, hi) = match self.scan.limits[k] {
      Some(limits) => limits
      None if range.1 > range.0 && range.1 < 1.0e300 => range
      None => (0.0, 255.0)
    }
    channel_of((v - lo) / (hi - lo) * 255.0)
  }
  let r = channel(0)
  let g = channel(1)
  let b = channel(2)
  if flagged(self.colorless) {
    (255, 255, 255)
  } else {
    (r, g, b)
  }
}

///|
fn Reading::level(self : Reading) -> Float raise Refused {
  guard self.intensity is Some(one) else { return @float.not_a_number }
  let v = Float::from_double(next(one))
  if flagged(self.dim) {
    @float.not_a_number
  } else {
    v
  }
}

///|
/// Read an E57 file: every point when they fit in `most`, else every so many.
fn read_e57(bytes : BytesView, most : Int32) -> Table raise Refused {
  let (pages, xml_at, xml_length) = e57_pages(bytes)
  if xml_length > MAX_XML {
    bad_e57("the XML part is too long")
  }
  let from = pages.at(xml_at)
  if from.to_uint64() + xml_length > pages.bytes.length().to_uint64() {
    e57_ends()
  }
  let xml = pages.bytes[from:from + xml_length.to_int()]
  let _ = @utf8.decode(xml) catch {
    _ => bad_e57("the XML part is not UTF-8 text")
  }
  let list = match e57_root(xml).child("data3D") {
    Some(data) => data.children
    None => []
  }
  if list.length() > MAX_SCANS {
    bad_e57("more than \{MAX_SCANS} scans")
  }
  // The packets lie outside the XML part.
  let budget = {
    bytes: pages.bytes.length() - xml_length.to_int(),
    constant: MAX_POINTS.to_uint64(),
  }
  let scans = list.map(n => Scan::of(n, pages, budget))
  if scans.is_empty() {
    bad_e57("the file has no scans")
  }
  let readings = scans.map(s => s.reading(pages))
  let mut total = 0UL
  for s in scans {
    total += s.records
  }
  // Points without a position are left out before thinning, so they never take the place of points
  // that have one.
  let mut eligible = total
  if total > most.to_uint64() {
    eligible = 0
    for s in scans {
      let r = s.reading(pages)
      for _ in 0UL..<s.records {
        if r.point() is Some(_) {
          eligible += 1
        }
      }
    }
  }
  let stride = stride_of(eligible, most)
  let out = Table::new(total, readings.any(r => !r.color.is_empty()))
  let levels = []
  let measured = readings.any(r => r.intensity is Some(_))
  let mut seen = 0UL
  for r in readings {
    for _ in 0UL..<r.scan.records {
      // Every field of a point is read, kept or not, so that the next one starts in the right place.
      let p = r.point()
      let rgb = r.shade()
      let level = r.level()
      guard p is Some(p) else {
        out.skipped += 1
        continue
      }
      seen += 1
      if (seen - 1) % stride != 0 {
        continue
      }
      out.positions.push(p.0)
      out.positions.push(p.1)
      out.positions.push(p.2)
      if out.colored {
        out.colors.push(rgb.0)
        out.colors.push(rgb.1)
        out.colors.push(rgb.2)
      }
      if measured {
        levels.push(level)
      }
    }
  }
  if measured {
    let integer = readings.all(r => {
      r.intensity is Some((f, _)) && f.is_integer()
    })
    out.complex.columns.push({
      name: "intensity",
      on: Point,
      integer,
      values: levels,
    })
  }
  out
}
