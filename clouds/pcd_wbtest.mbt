// Ported from the tests in `crates/io/src/pcd.rs`.

///|
/// A header for `points` points with these `FIELDS`, `SIZE`, `TYPE` and `COUNT` lines.
fn head(
  fields : String,
  size : String,
  kind : String,
  count : String,
  points : Int32,
  data : String,
) -> Bytes {
  @utf8.encode(
    "# .PCD v0.7 - Point Cloud Data file format\nVERSION 0.7\nFIELDS \{fields}\nSIZE \{size}\nTYPE \{kind}\nCOUNT \{count}\n" +
    "WIDTH \{points}\nHEIGHT 1\nVIEWPOINT 0 0 0 1 0 0 0\nPOINTS \{points}\nDATA \{data}\n",
  )
}

///|
/// The `size` lowest bytes of a number, the lowest first.
fn le(v : UInt64, size : Int32) -> Bytes {
  Bytes::makei(size, i => (v >> (8 * i)).to_byte())
}

///|
fn f32(v : Double) -> Bytes {
  le(Float::from_double(v).reinterpret_as_uint().to_uint64(), 4)
}

///|
fn join(parts : Array[Bytes]) -> Bytes {
  let out = []
  for part in parts {
    for b in part {
      out.push(b)
    }
  }
  Bytes::from_array(out)
}

///|
/// `bytes` as an LZF block of plain runs alone, after the two lengths that a file gives first.
fn lzf_runs(bytes : Bytes) -> Bytes {
  let block = []
  let mut i = 0
  while i < bytes.length() {
    let run = if bytes.length() - i < 32 { bytes.length() - i } else { 32 }
    block.push((run - 1).to_byte())
    for k in 0..<run {
      block.push(bytes[i + k])
    }
    i += run
  }
  join([
    le(block.length().to_uint64(), 4),
    le(bytes.length().to_uint64(), 4),
    Bytes::from_array(block),
  ])
}

///|
fn values(t : Table, name : String) -> Array[Double] {
  match t.complex.columns.iter().find_first(c => c.name == name) {
    Some(c) => c.values.map(v => v.to_double())
    None => []
  }
}

///|
fn integers(t : Table) -> Array[String] {
  t.complex.columns.filter(c => c.integer).map(c => c.name)
}

///|
fn refusal(read : () -> Table raise Refused) -> String {
  let _ = read() catch { Refused(why) => return why }
  "read"
}

///|
test "text, binary and compressed files hold the same points" {
  let points : Array[(Array[Double], UInt64, Double, UInt64)] = [
    ([0.0, 0.0, 0.0], 0x00FF_0000, 0.5, 2),
    ([1.5, -2.0, 3.0], 0x0000_FF00, 1.5, 7),
    ([4.0, 5.0, 6.25], 0xFF00_00FF, 2.5, 2),
    ([-7.0, 8.0, 9.0], 0x0010_2030, 3.5, 0),
  ]
  let head = data => {
    head(
      "x y z rgb intensity label", "4 4 4 4 4 1", "F F F U F U", "1 1 1 1 1 1", 4,
      data,
    )
  }
  let check = (t : Table) => {
    assert_eq(t.count, 4)
    assert_eq(t.positions, [
      0.0, 0.0, 0.0, 1.5, -2.0, 3.0, 4.0, 5.0, 6.25, -7.0, 8.0, 9.0,
    ])
    // Alpha is passed over.
    assert_eq(t.colors, [255, 0, 0, 0, 255, 0, 0, 0, 255, 16, 32, 48])
    assert_eq(values(t, "intensity"), [0.5, 1.5, 2.5, 3.5])
    assert_eq(values(t, "label"), [2.0, 7.0, 2.0, 0.0])
    assert_eq(integers(t), ["label"])
    assert_eq(t.complex.columns.length(), 2)
  }
  let text = [head("ascii")]
  let rows = [head("binary")]
  for p in points {
    let (at, rgb, intensity, label) = p
    text.push(
      @utf8.encode("\{at[0]} \{at[1]} \{at[2]} \{rgb} \{intensity} \{label}\n"),
    )
    rows.append([..at.map(f32), le(rgb, 4), f32(intensity), le(label, 1)])
  }
  check(read_pcd(join(text), 10))
  check(read_pcd(join(rows), 10))
  // Compressed, a field's values for all the points come before the next field's.
  let columns = join(
    [
      ..points.map(p => f32(p.0[0])),
      ..points.map(p => f32(p.0[1])),
      ..points.map(p => f32(p.0[2])),
      ..points.map(p => le(p.1, 4)),
      ..points.map(p => f32(p.2)),
      ..points.map(p => le(p.3, 1)),
    ],
  )
  check(read_pcd(join([head("binary_compressed"), lzf_runs(columns)]), 10))
  // A header with Windows line ends and no `COUNT` or `POINTS` reads the same.
  let windows = @utf8.decode(join(text))
    .replace(old="COUNT 1 1 1 1 1 1\n", new="")
    .replace(old="POINTS 4\n", new="")
    .replace_all(old="\n", new="\r\n")
  check(read_pcd(@utf8.encode(windows), 10))
}

///|
test "compressed points are held against the limit as they are unpacked" {
  let file = join([
    head("x y z label", "1 1 1 1", "U U U U", "1 1 1 1", 3, "binary_compressed"),
    lzf_runs(b"\x01\x02\x03\x04\x05\x06\x07\x08\x09\x0a\x0b\x0c"),
  ])
  // Twelve expanded bytes become three points of 28 bytes.
  assert_true(
    refusal(() => read_pcd(file, 3, limit=83)).contains("decoded point arrays"),
  )
  assert_eq(read_pcd(file, 3, limit=84).positions, [
    1.0, 4.0, 7.0, 2.0, 5.0, 8.0, 3.0, 6.0, 9.0,
  ])
  let thin = read_pcd(file, 2, limit=56)
  assert_eq(thin.positions, [1.0, 4.0, 7.0, 3.0, 6.0, 9.0])
  assert_eq(values(thin, "label"), [10.0, 12.0])
}

///|
test "lzf copies plain runs and bytes already written" {
  // `abc` as it is; three bytes from three back; ten from one back, the last byte repeated.
  let data = b"\x02abc\x20\x02\xe0\x01\x00"
  assert_eq(lzf(data, 16), b"abcabccccccccccc")
  assert_eq(lzf(b"", 0), b"")
  let fails = (data : Bytes, size : Int32) => {
    let _ = lzf(data, size) catch { _ => return true }
    false
  }
  // Not the length that the file says; a copy from before the start; a run longer than the data;
  // a copy cut short; nothing.
  for
    c in (
      [
        (data, 15),
        (data, 17),
        (b"\x20\x00", 3),
        (b"\x05a", 6),
        (b"\xe0", 9),
        (b"\xe0\x01", 10),
        (b"", 1),
      ] : Array[(Bytes, Int32)]) {
    assert_true(fails(c.0, c.1))
  }
  // Two points at (1, 2, 3): each field's four bytes, then the same four from four back.
  let block : Bytes = b"\x03\x00\x00\x80\x3f\x40\x03\x03\x00\x00\x00\x40\x40\x03\x03\x00\x00\x40\x40\x40\x03"
  let file = join([
    head("x y z", "4 4 4", "F F F", "1 1 1", 2, "binary_compressed"),
    le(block.length().to_uint64(), 4),
    le(24, 4),
    block,
  ])
  assert_eq(read_pcd(file, 10).positions, [1.0, 2.0, 3.0, 1.0, 2.0, 3.0])
}

///|
test "points that another program compressed read back" {
  // The compressed points of a file Open3D 0.20.0 wrote, its two lengths first: sixteen points at
  // (i / 2, 1, -2), red where i is even and cyan where it is odd.
  let packed : Bytes = [
    0x58, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x01, 0x00, 0x00, 0x60, 0x00,
    0x03, 0x3F, 0x00, 0x00, 0x80, 0x20, 0x03, 0x00, 0xC0, 0x20, 0x03, 0x04, 0x00,
    0x40, 0x00, 0x00, 0x20, 0x20, 0x03, 0x00, 0x40, 0x20, 0x03, 0x00, 0x60, 0x20,
    0x03, 0x00, 0x80, 0x20, 0x03, 0x00, 0x90, 0x20, 0x03, 0x00, 0xA0, 0x20, 0x03,
    0x00, 0xB0, 0x20, 0x03, 0x00, 0xC0, 0x20, 0x03, 0x00, 0xD0, 0x20, 0x03, 0x00,
    0xE0, 0x20, 0x03, 0x00, 0xF0, 0x20, 0x03, 0x40, 0x37, 0xE0, 0x33, 0x03, 0x01,
    0x00, 0xC0, 0xE0, 0x35, 0x03, 0x03, 0xFF, 0x00, 0xFF, 0xFF, 0x20, 0x41, 0xE0,
    0x2C, 0x07, 0x01, 0x00, 0x00,
  ]
  let file = join([
    head("x y z rgb", "4 4 4 4", "F F F U", "1 1 1 1", 16, "binary_compressed"),
    packed,
  ])
  let t = read_pcd(file, 100)
  assert_eq(t.count, 16)
  for i in 0..<16 {
    assert_eq(t.positions[i * 3:i * 3 + 3].to_owned(), [
      i.to_double() * 0.5,
      1.0,
      -2.0,
    ])
    assert_eq(
      t.colors[i * 3:i * 3 + 3].to_owned(),
      if i % 2 == 0 {
        [255, 0, 0]
      } else {
        [0, 255, 255]
      },
    )
  }
}

///|
test "points without a number are left out before thinning" {
  // A depth camera's picture: `WIDTH` by `HEIGHT` with no `POINTS` line, and `nan` where it saw
  // nothing.
  let file = b"VERSION .7\nFIELDS x y z t\nSIZE 4 4 4 8\nTYPE F F F F\nWIDTH 3\nHEIGHT 2\nDATA ascii\n0 0 1 0.5\nnan nan nan 1.5\n2 0 1 2.5\n0 1 1 3.5\n1 1 1 4.5\n2 1 1 5.5\n"
  let all = read_pcd(file, 6)
  assert_eq((all.count, all.positions.length(), all.skipped), (6, 15, 1))
  assert_false(all.colored)
  assert_eq(values(all, "t"), [0.5, 2.5, 3.5, 4.5, 5.5])
  // Thinned, every second of the five points with a position.
  let thin = read_pcd(file, 3)
  assert_eq((thin.count, thin.skipped), (6, 1))
  assert_eq(thin.positions, [0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 2.0, 1.0, 1.0])
  assert_eq(values(thin, "t"), [0.5, 3.5, 5.5])
  // A point without a position never takes the place of one that has it.
  let one = b"FIELDS x y z\nSIZE 4 4 4\nTYPE F F F\nPOINTS 2\nDATA ascii\nnan nan nan\n1 2 3\n"
  assert_eq(read_pcd(one, 1).positions, [1.0, 2.0, 3.0])
}

///|
test "padding and fields of several values are passed over" {
  // As the Point Cloud Library pads a point: `_` fields, the colour a float holding its bits. Red
  // 128 with alpha 255 is no number as a float: the bits must come through as they are.
  let rows = [
    head(
      "x y z _ rgb histogram Z", "4 4 4 1 4 4 2", "F F F U F F I", "1 1 1 4 1 3 1",
      2, "binary",
    ),
  ]
  for k in 0..<2 {
    let k = k.to_double()
    rows.append([
      f32(1.0 + k),
      f32(2.0 + k),
      f32(3.0 + k),
      b"\xaa\xaa\xaa\xaa",
      le(0xFF80_40C0, 4),
      f32(9.0),
      f32(9.0),
      f32(9.0),
      le((-5.0 * k).to_int64().reinterpret_as_uint64(), 2),
    ])
  }
  let t = read_pcd(join(rows), 10)
  assert_eq(t.positions, [1.0, 2.0, 3.0, 2.0, 3.0, 4.0])
  assert_eq(t.colors, [128, 64, 192, 128, 64, 192])
  // A second `z` is a column of its own, as any other field is.
  assert_eq(t.complex.columns.length(), 1)
  assert_eq(values(t, "Z"), [0.0, -5.0])
}

///|
test "colours and missing numbers written as text are read" {
  let colour = (kind : String, text : String) => {
    read_pcd(
      @utf8.encode(
        "FIELDS x y z rgb\nSIZE 4 4 4 4\nTYPE F F F \{kind}\nPOINTS 1\nDATA ascii\n1 2 3 \{text}\n",
      ),
      10,
    ).colors
  }
  // A float field holds a float whose bits are the colour, or the bits as a whole number.
  assert_eq(colour("F", "2.3418052e-38"), [255, 0, 0])
  assert_eq(colour("F", "4294901760"), [255, 0, 0])
  assert_eq(colour("F", "65280"), [0, 255, 0])
  assert_eq(colour("F", "0"), [0, 0, 0])
  // An opaque colour can be "not a number" as a float: its bits are lost.
  assert_eq(colour("F", "nan"), [255, 255, 255])
  // A whole-numbered field holds the bits, signed or not.
  assert_eq(colour("U", "255"), [0, 0, 255])
  assert_eq(colour("I", "-16711936"), [0, 255, 0])
  // A missing position as a C library on Windows prints it, and type letters in lower case.
  let t = read_pcd(
    b"FIELDS x y z\nSIZE 4 4 4\nTYPE f f f\nPOINTS 3\nDATA ascii\n1 2 -nan(ind)\n4 5 1.#QNAN\n7 8 9\n",
    10,
  )
  assert_eq((t.positions, t.skipped), ([7.0, 8.0, 9.0], 2))
}

///|
test "damaged and hostile PCD files are refused" {
  let ok = "FIELDS x y z\nSIZE 4 4 4\nTYPE F F F\nPOINTS 1\nDATA ascii\n1 2 3\n"
  assert_eq(read_pcd(@utf8.encode(ok), 10).positions, [1.0, 2.0, 3.0])
  let with_ = (old : String, new : String) => {
    @utf8.encode(ok.replace(old~, new~))
  }
  let binary = (points : String, data : Bytes) => {
    join([
      @utf8.encode(
        "FIELDS x y z\nSIZE 4 4 4\nTYPE F F F\nPOINTS \{points}\nDATA binary\n",
      ),
      data,
    ])
  }
  let compressed = (
    points : UInt64,
    stored : UInt64,
    expanded : UInt64,
    block : Bytes,
  ) => {
    join([
      @utf8.encode(
        "FIELDS x y z\nSIZE 4 4 4\nTYPE F F F\nPOINTS \{points}\nDATA binary_compressed\n",
      ),
      le(stored, 4),
      le(expanded, 4),
      block,
    ])
  }
  let cases = [
    b"",
    b"VERSION .7\n",
    b"\xff\xfe\x00DATA",
    with_("DATA ascii", ""),
    with_("DATA ascii", "DATA zip"),
    with_("FIELDS x y z\n", ""),
    with_("SIZE 4 4 4\n", ""),
    with_("TYPE F F F\n", ""),
    with_("SIZE 4 4 4", "SIZE 4 4"),
    with_("SIZE 4 4 4", "SIZE 4 4 3"),
    with_("SIZE 4 4 4", "SIZE 4 4 -4"),
    with_("TYPE F F F", "TYPE F F Q"),
    with_("TYPE F F F", "TYPE F F F\nCOUNT 1 1"),
    with_("TYPE F F F", "TYPE F F F\nCOUNT 1 1 99999999999999999999"),
    with_("TYPE F F F", "TYPE F F F\nCOUNT 1 1 18446744073709551615"),
    with_("TYPE F F F", "TYPE F F F\nCOUNT 1 1 2"),
    with_("FIELDS x y z", "FIELDS x y w"),
    with_("POINTS 1", "POINTS many"),
    with_("POINTS 1", "POINTS -1"),
    with_("POINTS 1", "WIDTH 4294967296\nHEIGHT 4294967296"),
    with_("POINTS 1\n", ""),
    with_("POINTS 1", "POINTS 2"),
    with_("POINTS 1", "POINTS 99999999999"),
    with_("1 2 3", "1 2"),
    with_("1 2 3", "1 2 three"),
    join([with_("1 2 3\n", "1 2 "), b"\xff"]),
    @utf8.encode(
      "FIELDS \{"x ".repeat(MAX_FIELDS + 1)}\nSIZE 4\nTYPE F\nPOINTS 1\nDATA ascii\n",
    ),
    binary("1", Bytes::make(11, 0)),
    binary("2", Bytes::make(12, 0)),
    binary("18446744073709551615", Bytes::make(12, 0)),
    compressed(1, 0, 12, b""),
    compressed(1, 4, 12, b"\x00\x00"),
    compressed(1, 2, 13, b"\x00\x00"),
    compressed(1, 2, 12, b"\x00\x00"),
    compressed(1, 3, 12, b"\x20\x00\x00"),
    compressed(1, 4, 12, b"\xe0\xff\x00\x00"),
    // Two bytes said to expand to two gigabytes.
    compressed(178_956_970, 2, 2_147_483_640, b"\x00\x00"),
    b"FIELDS x y z\nSIZE 4 4 4\nTYPE F F F\nPOINTS 1\nDATA binary_compressed\n\x01\x00\x00",
  ]
  json_inspect(cases.map(c => refusal(() => read_pcd(c, 10))), content=[
    "PCD: no `DATA` line in the first megabyte", "PCD: no `DATA` line in the first megabyte",
    "PCD: no `DATA` line in the first megabyte", "PCD: no `DATA` line in the first megabyte",
    "PCD: unknown `DATA` kind `zip`", "PCD: no `FIELDS` line", "PCD: no `SIZE` line",
    "PCD: no `TYPE` line", "PCD: `SIZE` does not have one entry for each field",
    "PCD: SolidCraft does not read the type of field `z` (`F` of 3 bytes)", "PCD: a `SIZE` is not a whole number",
    "PCD: SolidCraft does not read the type of field `z` (`Q` of 4 bytes)", "PCD: `COUNT` does not have one entry for each field",
    "PCD: a `COUNT` is not a whole number", "PCD: a point has more values than SolidCraft reads",
    "PCD: the points have no `x`, `y` and `z`", "PCD: the points have no `x`, `y` and `z`",
    "PCD: `POINTS` is not a whole number", "PCD: `POINTS` is not a whole number",
    "PCD: `WIDTH` times `HEIGHT` is too large", "PCD: no `POINTS` line", "PCD: the file ends early",
    "PCD: the file is too short for its 99999999999 points", "PCD: the file ends early",
    "PCD: `three` is not a number", "PCD: `�` is not a number", "PCD: too many fields",
    "PCD: the file is too short for its 1 points", "PCD: the file is too short for its 2 points",
    "PCD: the file is too short for its 18446744073709551615 points", "PCD: the compressed points are damaged",
    "PCD: the file ends early", "PCD: the compressed points do not expand to the file's 1 points",
    "PCD: the compressed points are damaged", "PCD: the compressed points are damaged",
    "PCD: the compressed points are damaged", "PCD: the compressed points expand to more than 512 MB, the most that is read here",
    "PCD: the file ends early",
  ])
}

///|
test "a PCD file cut off anywhere, or with a byte changed, is read or refused" {
  let good = [
    join([
      head("x y z rgb", "4 4 4 4", "F F F U", "1 1 1 1", 2, "binary"),
      Bytes::make(32, 1),
    ]),
    join([
      head("x y z rgb", "4 4 4 4", "F F F U", "1 1 1 1", 2, "binary_compressed"),
      lzf_runs(Bytes::make(32, 1)),
    ]),
    join([
      head("x y z rgb", "4 4 4 4", "F F F U", "1 1 1 1", 2, "ascii"),
      b"1 2 3 4\n5 6 7 8\n",
    ]),
  ]
  for i, file in good {
    assert_eq(refusal(() => read_pcd(file, 10)), "read")
    let whole = if i == 2 { file.length() - 2 } else { file.length() }
    for n in 0..<whole {
      assert_true(refusal(() => read_pcd(file[:n], 10)).has_prefix("PCD: "))
    }
    for at in 0..<file.length() {
      for change in [0, 1, 0x20, 0x31, 0x80, 0xff] {
        let bytes = file.to_array()
        bytes[at] = change.to_byte()
        let why = refusal(() => read_pcd(Bytes::from_array(bytes), 10))
        assert_true(why == "read" || why.has_prefix("PCD: "))
      }
    }
  }
}
