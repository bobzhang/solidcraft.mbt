// Ported from the tests in `crates/io/src/e57.rs`.

///|
/// A field of a test scan with its values.
priv enum F {
  Real(String, Bool, Array[Double])
  Whole(String, Int64, Int64, Array[Int64])
  Scaled(String, Int64, Int64, Double, Double, Array[Int64])
}

///|
priv struct TestScan {
  fields : Array[F]
  /// The XML that goes in the scan beside its points: a pose, colour limits.
  extra : String
  /// Cut each field's bytes over two packets, with an empty packet between them.
  split : Bool
}

///|
/// Bits written lowest first.
priv struct Bits {
  out : Array[Byte]
  mut used : Int32
}

///|
fn Bits::put(self : Bits, value : UInt64, n : Int32) -> Unit {
  for i in 0..<n {
    if self.used == 0 {
      self.out.push(0)
    }
    if ((value >> i) & 1) == 1 {
      let at = self.out.length() - 1
      self.out[at] = self.out[at] | (1 << self.used).to_byte()
    }
    self.used = (self.used + 1) % 8
  }
}

///|
fn F::xml(self : F) -> String {
  match self {
    Real(n, double, _) =>
      "<\{n} type=\"Float\"\{if double { "" } else { " precision=\"single\"" }}/>"
    Whole(n, lo, hi, _) =>
      "<\{n} type=\"Integer\" minimum=\"\{lo}\" maximum=\"\{hi}\"/>"
    Scaled(n, lo, hi, scale, offset, _) =>
      "<\{n} type=\"ScaledInteger\" minimum=\"\{lo}\" maximum=\"\{hi}\" scale=\"\{scale}\" offset=\"\{offset}\"/>"
  }
}

///|
/// The number of values and their packed bytes.
fn F::bytes(self : F) -> (Int32, Bytes) {
  let b : Bits = { out: [], used: 0, }
  let n = match self {
    Real(_, double, v) => {
      for x in v {
        if double {
          b.put(x.reinterpret_as_uint64(), 64)
        } else {
          b.put(Float::from_double(x).reinterpret_as_uint().to_uint64(), 32)
        }
      }
      v.length()
    }
    Whole(_, lo, hi, v) | Scaled(_, lo, hi, _, _, v) => {
      let bits = 64 - (hi - lo).reinterpret_as_uint64().clz()
      for x in v {
        b.put((x - lo).reinterpret_as_uint64(), bits)
      }
      v.length()
    }
  }
  (n, Bytes::from_array(b.out))
}

///|
fn packet(runs : Array[Bytes]) -> Bytes {
  let p = join(
    [
      b"\x01\x00\x00\x00",
      le(runs.length().to_uint64(), 2),
      ..runs.map(r => le(r.length().to_uint64(), 2)),
      ..runs,
    ],
  ).to_array()
  while p.length() % 4 != 0 {
    p.push(0)
  }
  let n = p.length() - 1
  p[2] = n.to_byte()
  p[3] = (n >> 8).to_byte()
  Bytes::from_array(p)
}

///|
/// The bytes of a file whose bytes without checksums are `l` (its header left blank) and whose XML
/// starts at `xml_start` and is `xml_length` long, with pages of `page` bytes.
fn paged(
  l : Bytes,
  xml_start : Int32,
  xml_length : Int32,
  page : Int32,
) -> Bytes {
  let body = page - CHECKSUM
  let pages = (l.length() + body - 1) / body
  let header = join([
    signature,
    le(1, 4),
    le(0, 4),
    le((pages * page).to_uint64(), 8),
    le((xml_start / body * page + xml_start % body).to_uint64(), 8),
    le(xml_length.to_uint64(), 8),
    le(page.to_uint64(), 8),
  ])
  let parts = []
  for i in 0..<pages {
    let data = Bytes::makei(body, k => {
      let at = i * body + k
      if at < E57_HEADER {
        header[at]
      } else if at < l.length() {
        l[at]
      } else {
        0
      }
    })
    parts.push(data)
    let sum = le(crc32c(data).to_uint64(), 4)
    parts.push(Bytes::makei(4, k => sum[3 - k]))
  }
  join(parts)
}

///|
/// An E57 file of `scans` with pages of `page` bytes.
fn e57(scans : Array[TestScan], page : Int32) -> Bytes {
  let body = page - CHECKSUM
  let physical = (l : Int32) => (l / body * page + l % body).to_uint64()
  let parts = [Bytes::make(E57_HEADER, 0)]
  let mut length = E57_HEADER
  let push = (b : Bytes) => {
    parts.push(b)
    length += b.length()
  }
  let mut xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<e57Root type=\"Structure\" xmlns=\"http://www.astm.org/COMMIT/E57/2010-e57-v1.0\"><formatName type=\"String\"><![CDATA[ASTM E57 3D Imaging Data File]]></formatName><data3D type=\"Vector\">"
  for s in scans {
    let start = length
    let runs = s.fields.map(f => f.bytes())
    let packets = if s.split {
      join([
        packet(runs.map(r => r.1[:r.1.length() / 2].to_owned())),
        b"\x02\x00\x03\x00",
        packet(runs.map(r => r.1[r.1.length() / 2:].to_owned())),
      ])
    } else {
      packet(runs.map(r => r.1))
    }
    push(b"\x01\x00\x00\x00\x00\x00\x00\x00")
    push(le((32 + packets.length()).to_uint64(), 8))
    push(le(physical(start + 32), 8))
    push(le(0, 8))
    push(packets)
    let records = if runs is [first, ..] { first.0 } else { 0 }
    let prototype = s.fields.map(f => f.xml()).join("")
    xml = xml +
      "<vectorChild type=\"Structure\">\{s.extra}<points type=\"CompressedVector\" fileOffset=\"\{physical(start)}\" recordCount=\"\{records}\"><prototype type=\"Structure\">\{prototype}</prototype><codecs type=\"Vector\"/></points></vectorChild>"
  }
  xml = xml + "</data3D></e57Root>"
  let xml_start = length
  let text = @utf8.encode(xml)
  push(text)
  paged(join(parts), xml_start, text.length(), page)
}

///|
fn xyz(x : Double, y : Double, z : Double) -> TestScan {
  {
    fields: [
      Real("cartesianX", true, [x]),
      Real("cartesianY", true, [y]),
      Real("cartesianZ", true, [z]),
    ],
    extra: "",
    split: false,
  }
}

///|
fn assert_near(a : Array[Double], b : Array[Double]) -> Unit raise {
  assert_eq(a.length(), b.length())
  for i, v in a {
    if !((v - b[i]).abs() < 1.0e-9) {
      debug_inspect(a, content=@debug.to_string(b))
    }
  }
}

///|
test "the checksum is CRC-32C" {
  // The check value of CRC-32C (Castagnoli).
  assert_eq(crc32c(b"123456789"), 0xE306_9283)
}

///|
test "packets keep only runs that hold something" {
  let parts = [packet([b"\x12", b""])]
  for _ in 0..<128 {
    parts.push(packet([b"", b""]))
  }
  parts.push(packet([b"\x34", b"\x56"]))
  let packed = join(parts)
  let section = join([
    b"\x01\x00\x00\x00\x00\x00\x00\x00",
    le((32 + packed.length()).to_uint64(), 8),
    le(32, 8),
    le(0, 8),
    packed,
  ])
  let budget : Budget = { bytes: packed.length(), constant: 0, }
  // The section fits within one page.
  let runs = packets({ bytes: section, page: 4096, }, 0, 2, budget)
  // Empty runs still cost the bytes of their packets.
  assert_eq(budget.bytes, 0)
  assert_eq(runs.map(r => r.length()), [2, 1])
  let first = Stream::new(section, runs[0])
  assert_eq(first.bits(16), 0x3412)
  let more = first.bits(1) catch { _ => 7 }
  assert_eq(more, 7)
  assert_eq(Stream::new(section, runs[1]).bits(8), 0x56)
}

///|
test "two scans are moved by their poses and read into one cloud" {
  let a : TestScan = {
    fields: [
      Real("cartesianX", true, [1.0, 2.0, 3.0]),
      Real("cartesianY", true, [0.5, 0.0, -1.0]),
      Real("cartesianZ", true, [0.0, 0.25, 9.0]),
      Whole("colorRed", 0, 255, [255, 0, 7]),
      Whole("colorGreen", 0, 255, [0, 255, 7]),
      Whole("colorBlue", 0, 255, [0, 0, 7]),
      Real("intensity", false, [0.25, 0.5, 0.75]),
      Whole("cartesianInvalidState", 0, 2, [0, 0, 2]),
    ],
    extra: "",
    split: false,
  }
  // Positions in millimetre steps, turned a quarter about z and then moved 10 along x.
  let h = 0.7071067811865476
  let b : TestScan = {
    fields: [
      Scaled("cartesianX", -100_000, 100_000, 0.001, 0.0, [1000, 0]),
      Scaled("cartesianY", -100_000, 100_000, 0.001, 0.0, [0, 2500]),
      Scaled("cartesianZ", -100_000, 100_000, 0.001, 0.5, [0, -500]),
      Whole("intensity", 0, 4095, [100, 4095]),
    ],
    extra: "<pose type=\"Structure\"><rotation type=\"Structure\"><w type=\"Float\">\{h}</w><x type=\"Float\">0</x><y type=\"Float\">0</y><z type=\"Float\">\{h}</z></rotation><translation type=\"Structure\"><x type=\"Float\">10</x><y type=\"Float\">0</y><z type=\"Float\">0</z></translation></pose>",
    split: true,
  }
  // Pages of 64 bytes put the packets and the XML over many pages.
  for page in [1024, 64] {
    let t = read_e57(e57([a, b], page), 100)
    assert_near(t.positions, [
      1.0, 0.5, 0.0, 2.0, 0.0, 0.25, 10.0, 1.0, 0.5, 7.5, 0.0, 0.0,
    ])
    assert_eq((t.count, t.skipped), (5, 1))
    // The scan without colours is white.
    assert_eq(t.colors, [255, 0, 0, 0, 255, 0, 255, 255, 255, 255, 255, 255])
    assert_eq(values(t, "intensity"), [0.25, 0.5, 100.0, 4095.0])
    // One scan's intensity is a float.
    assert_eq(integers(t), [])
  }
}

///|
test "a scan by range and angles with colour limits" {
  let half = 1.5707963267948966
  let limits = ["Red", "Green", "Blue"]
    .map(c => {
      "<color\{c}Minimum type=\"Integer\"/><color\{c}Maximum type=\"Integer\">65535</color\{c}Maximum>"
    })
    .join("")
  let s : TestScan = {
    fields: [
      Real("sphericalRange", false, [2.0, 3.0, 4.0]),
      Real("sphericalAzimuth", true, [0.0, half, 0.0]),
      Real("sphericalElevation", true, [0.0, 0.0, half]),
      Whole("colorRed", 0, 65535, [65535, 0, 0]),
      Whole("colorGreen", 0, 65535, [0, 65535, 0]),
      Whole("colorBlue", 0, 65535, [0, 0, 65535]),
      Whole("sphericalInvalidState", 0, 2, [0, 1, 0]),
    ],
    extra: "<colorLimits type=\"Structure\">\{limits}</colorLimits>",
    split: false,
  }
  let t = read_e57(e57([s], 256), 100)
  // The second point has a direction but no range: it is left out.
  assert_near(t.positions, [2.0, 0.0, 0.0, 0.0, 0.0, 4.0])
  assert_eq((t.skipped, t.colors), (1, [255, 0, 0, 0, 0, 255]))
  assert_true(t.complex.columns.is_empty())
}

///|
test "a scan whose fields each hold one value has all its points" {
  // Every field's minimum is its maximum: the values take no bits, and the points are made.
  let s : TestScan = {
    fields: [
      Scaled("cartesianX", 5, 5, 0.5, 0.0, [5, 5]),
      Scaled("cartesianY", 0, 0, 1.0, 1.0, [0, 0]),
      Whole("cartesianZ", -3, -3, [-3, -3]),
    ],
    extra: "",
    split: false,
  }
  let t = read_e57(e57([s], 1024), 10)
  assert_near(t.positions, [2.5, 1.0, -3.0, 2.5, 1.0, -3.0])
}

///|
test "whole numbers as large as 64 bits are read" {
  let least = @int64.MIN_VALUE
  let most = @int64.MAX_VALUE
  let s : TestScan = {
    fields: [
      Whole("cartesianX", least, most, [least, -1, 5, most]),
      Whole("cartesianY", 0, most, [0, 1, 2, most]),
      Whole("cartesianZ", least, 0, [0, -1, -5, least]),
    ],
    extra: "",
    split: true,
  }
  let big = 9223372036854775808.0
  assert_eq(read_e57(e57([s], 1024), 10).positions, [
    -big,
    0.0,
    0.0,
    -1.0,
    1.0,
    -1.0,
    5.0,
    2.0,
    -5.0,
    big,
    big,
    -big,
  ])
}

///|
test "E57 points without a position are left out before thinning" {
  let s : TestScan = {
    fields: [
      Real("cartesianX", true, [0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0]),
      Real("cartesianY", true, [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]),
      Real("cartesianZ", true, [
        0.0, @double.not_a_number, 0.0, 0.0, 0.0, 0.0, 0.0,
      ]),
      Whole("intensity", 0, 7, [0, 1, 2, 3, 4, 5, 6]),
      Whole("cartesianInvalidState", 0, 2, [0, 0, 0, 2, 0, 0, 0]),
    ],
    extra: "",
    split: false,
  }
  let file = e57([s], 1024)
  let whole = read_e57(file, 100)
  assert_eq((whole.positions.length(), whole.skipped), (15, 2))
  // Five points have a position: one in three of them is kept.
  let t = read_e57(file, 2)
  assert_near(t.positions, [0.0, 0.0, 0.0, 5.0, 0.0, 0.0])
  assert_eq(values(t, "intensity"), [0.0, 5.0])
  assert_eq(integers(t), ["intensity"])
}

///|
test "a damaged page is refused" {
  let file = e57([xyz(1.0, 2.0, 3.0)], 128)
  assert_eq(refusal(() => read_e57(file, 10)), "read")
  let bytes = file.to_array()
  bytes[200] = bytes[200] ^ 1
  inspect(
    refusal(() => read_e57(Bytes::from_array(bytes), 10)),
    content="E57: page 2 of the file is damaged: its checksum does not match",
  )
}

///|
/// A section of points at the start of the data, with these packets.
fn section(p : Bytes) -> Bytes {
  join([
    b"\x01\x00\x00\x00\x00\x00\x00\x00",
    le((32 + p.length()).to_uint64(), 8),
    le((E57_HEADER + 32).to_uint64(), 8),
    le(0, 8),
    p,
  ])
}

///|
/// A file with the XML `xml` after the section `data`, `@DATA` standing for where it is.
fn with_xml(xml : String, data : Bytes) -> Bytes {
  let text = @utf8.encode(xml.replace_all(old="@DATA", new="\{E57_HEADER}"))
  let l = join([Bytes::make(E57_HEADER, 0), data, text])
  paged(l, E57_HEADER + data.length(), text.length(), 1024)
}

///|
fn in_scan(inside : String) -> String {
  "<e57Root type=\"Structure\"><data3D type=\"Vector\">\{inside}</data3D></e57Root>"
}

///|
fn points_xml(
  attributes : String,
  prototype : String,
  more~ : String = "",
) -> String {
  in_scan(
    "<vectorChild type=\"Structure\"><points type=\"CompressedVector\" \{attributes}><prototype type=\"Structure\">\{prototype}</prototype>\{more}</points></vectorChild>",
  )
}

///|
test "damaged and hostile E57 files are refused" {
  let good = e57([xyz(1.0, 2.0, 3.0)], 128)
  let fields = "<cartesianX type=\"Float\"/><cartesianY type=\"Float\"/><cartesianZ type=\"Float\"/>"
  // One packet of three runs of eight bytes.
  let zero = Bytes::make(8, 0)
  let p = packet([zero, zero, zero])
  let here = "fileOffset=\"@DATA\" recordCount=\"1\""
  let one = (prototype : String) => {
    with_xml(points_xml(here, prototype), section(p))
  }
  let at = (attributes : String) => {
    with_xml(points_xml(attributes, fields), section(p))
  }
  assert_eq(refusal(() => read_e57(one(fields), 10)), "read")
  // A text field that the points do not need is passed over; its run still counts.
  let label = with_xml(
    points_xml(here, "\{fields}<label type=\"String\"/>"),
    section(packet([zero, zero, zero, b""])),
  )
  assert_eq(refusal(() => read_e57(label, 10)), "read")
  // The bit packing named as a codec is read; another codec is not.
  let codec = (name : String) => {
    with_xml(
      points_xml(
        here,
        fields,
        more="<codecs type=\"Vector\"><vectorChild type=\"Structure\"><inputs type=\"Vector\"/><\{name} type=\"Structure\"/></vectorChild></codecs>",
      ),
      section(p),
    )
  }
  assert_eq(refusal(() => read_e57(codec("bitPackCodec"), 10)), "read")
  let scan = "<vectorChild type=\"Structure\"><points type=\"CompressedVector\" \{here}><prototype type=\"Structure\">\{fields}</prototype></points></vectorChild>"
  let changed = (b : Bytes, at : Int32, to : Int32) => {
    let out = b.to_array()
    out[at] = to.to_byte()
    Bytes::from_array(out)
  }
  // The first page with a number of its header changed and its checksum mended, so that the change
  // itself is what is refused.
  let header = (at : Int32, value : UInt64, size : Int32) => {
    let out = good.to_array()
    for i, b in le(value, size) {
      out[at + i] = b
    }
    let sum = crc32c(Bytes::from_array(out)[:128 - CHECKSUM])
    for i in 0..<4 {
      out[128 - CHECKSUM + i] = (sum >> (24 - 8 * i)).to_byte()
    }
    Bytes::from_array(out)
  }
  let cases = [
    codec("zipCodec"),
    // Scans that share their points count the packets again: more than the file holds.
    with_xml(in_scan(scan.repeat(4000)), section(p)),
    b"",
    signature,
    good[:good.length() - 1].to_owned(),
    at("fileOffset=\"@DATA\" recordCount=\"1000000000000\""),
    at("fileOffset=\"@DATA\" recordCount=\"2\""),
    at("fileOffset=\"@DATA\" recordCount=\"-1\""),
    at("fileOffset=\"1020\" recordCount=\"1\""),
    at("fileOffset=\"99999999\" recordCount=\"1\""),
    at("recordCount=\"1\""),
    with_xml(points_xml(here, fields), section(changed(p, 0, 9))),
    with_xml(points_xml(here, fields), section(changed(p, 6, 200))),
    one(
      "<cartesianX type=\"Float\"/><cartesianY type=\"Float\"/><intensity type=\"Float\"/>",
    ),
    one("\{fields}<intensity type=\"Float\"/>"),
    one(
      "<cartesianX type=\"String\"/><cartesianY type=\"Float\"/><cartesianZ type=\"Float\"/>",
    ),
    one(
      "<cartesianX type=\"Integer\" minimum=\"5\" maximum=\"1\"/><cartesianY type=\"Float\"/><cartesianZ type=\"Float\"/>",
    ),
    one(
      "<cartesianX type=\"ScaledInteger\" scale=\"0\"/><cartesianY type=\"Float\"/><cartesianZ type=\"Float\"/>",
    ),
    one(
      "<cartesianX type=\"Integer\" minimum=\"x\"/><cartesianY type=\"Float\"/><cartesianZ type=\"Float\"/>",
    ),
    with_xml(in_scan(""), section(p)),
    with_xml("<e57Root><data3D>", section(p)),
    with_xml("<other/>", section(p)),
    with_xml("<a>".repeat(100), section(p)),
    with_xml("not xml at all <<<", section(p)),
    header(8, 2, 4),
    header(16, 1, 8),
    header(40, 8, 8),
    header(32, 0xFFFF_FFFF_FFFF_FFFF, 8),
  ]
  json_inspect(cases.map(c => refusal(() => read_e57(c, 10))), content=[
    "E57: the points are packed with `zipCodec`, which is not read", "E57: the scans' packets add up to more than the file: scans share their points",
    "E57: the file does not start with `ASTM-E57`", "E57: the file ends early", "E57: the file says it is 640 bytes long, but it is 639",
    "E57: a scan says it has 1000000000000 points, more than its data holds", "E57: a scan has fewer values than points",
    "E57: a scan has fewer than no points", "E57: an offset (1020) points into a page's checksum",
    "E57: a scan's points are not in a section of points", "E57: a scan does not say where its points are",
    "E57: a packet of an unknown kind (9)", "E57: a packet's runs of values are longer than the packet",
    "E57: a scan's points have neither `cartesianX`, `cartesianY` and `cartesianZ` nor a range and two angles",
    "E57: a packet has 3 runs of values for 4 fields", "E57: the field `cartesianX` is not a number",
    "E57: the field `cartesianX` has its minimum over its maximum", "E57: the field `cartesianX` has a scale of 0",
    "E57: `x` is not a whole number", "E57: the file has no scans", "E57: the XML part ends inside an element",
    "E57: the XML part has no `e57Root`", "E57: the XML part has too many elements or nests them too deeply",
    "E57: the XML part cannot be read: tag not closed: `>` not found before end of input",
    "E57: version 2 of the format is not read (only version 1)", "E57: the file says it is 1 bytes long, but it is 640",
    "E57: a page of 8 bytes", "E57: the XML part is too long",
  ])
}

///|
test "an E57 file cut off anywhere, or with a byte changed and the checksum mended, is read or refused" {
  let page = 256
  let file = e57(
    [xyz(1.0, 2.0, 3.0), { ..xyz(4.0, 5.0, 6.0), split: true, }],
    page,
  )
  for n in 0..<file.length() {
    assert_true(refusal(() => read_e57(file[:n], 10)).has_prefix("E57: "))
  }
  for at in 0..<file.length() {
    for change in [0, 1, 0x22, 0x3e, 0xff] {
      let bytes = file.to_array()
      bytes[at] = change.to_byte()
      let from = at / page * page
      let sum = crc32c(Bytes::from_array(bytes)[from:from + page - CHECKSUM])
      for i in 0..<4 {
        bytes[from + page - CHECKSUM + i] = (sum >> (24 - 8 * i)).to_byte()
      }
      let why = refusal(() => read_e57(Bytes::from_array(bytes), 10))
      assert_true(why == "read" || why.has_prefix("E57: "))
    }
  }
}
