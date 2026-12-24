///|
let origin : @values.Vec3 = @values.vec3_zero

///|
let cube_triangles : Array[@mesh.Triangle] = [
  (0, 2, 1),
  (1, 2, 3),
  (4, 5, 6),
  (5, 7, 6),
  (0, 1, 4),
  (1, 5, 4),
  (2, 6, 3),
  (3, 6, 7),
  (0, 4, 2),
  (2, 4, 6),
  (1, 3, 5),
  (3, 7, 5),
]

///|
/// A box with a corner at the origin, facing outwards.
fn box(size : @values.Vec3) -> @mesh.Mesh {
  let positions = Array::makei(8, i => {
    @values.vec3(
      (i & 1).to_double() * size.x,
      ((i >> 1) & 1).to_double() * size.y,
      ((i >> 2) & 1).to_double() * size.z,
    )
  })
  @mesh.Mesh::new(positions~, triangles=cube_triangles.copy())
}

///|
fn cube() -> @mesh.Mesh {
  box(@values.vec3(10.0, 10.0, 10.0))
}

///|
/// The binary STL of a 10 mm cube, with a header, count and normals of its own.
fn cube_stl(
  header : Bytes,
  count~ : UInt32 = 12,
  normal~ : Float = 0.0,
) -> Array[Byte] {
  let c = (i : Int32) => {
    @values.vec3(
      (i & 1).to_double() * 10.0,
      ((i >> 1) & 1).to_double() * 10.0,
      ((i >> 2) & 1).to_double() * 10.0,
    )
  }
  let quads = [
    [0, 2, 3, 1],
    [4, 5, 7, 6],
    [0, 1, 5, 4],
    [2, 6, 7, 3],
    [0, 4, 6, 2],
    [1, 3, 7, 5],
  ]
  let out = @buffer.Buffer()
  for i in 0..<80 {
    out.write_byte(header.get(i).unwrap_or(b' '))
  }
  out.write_uint_le(count)
  for q in quads {
    for t in [[q[0], q[1], q[2]], [q[0], q[2], q[3]]] {
      for _ in 0..<3 {
        out.write_float_le(normal)
      }
      for i in t {
        let (x, y, z) = c(i).to_floats()
        out.write_float_le(x)
        out.write_float_le(y)
        out.write_float_le(z)
      }
      out.write_uint16_le(0)
    }
  }
  out.to_bytes().to_array()
}

///|
/// Read what must be readable.
fn stl(bytes : BytesView) -> Array[(FloatPoint, FloatPoint, FloatPoint)] raise {
  read_stl(bytes)
}

///|
fn stl_bytes(bytes : Array[Byte]) -> Bytes {
  Bytes::from_array(bytes)
}

///|
/// The volume the triangles of an STL enclose. (The original measures the body
/// the kernel makes of them.)
fn stl_volume(bytes : BytesView) -> Double raise {
  let points = []
  let triangles = []
  for t in stl(bytes) {
    let first = points.length().reinterpret_as_uint()
    for p in [t.0, t.1, t.2] {
      points.push(
        @values.vec3(p.0.to_double(), p.1.to_double(), p.2.to_double()),
      )
    }
    triangles.push((first, first + 1, first + 2))
  }
  guard! @mesh.closed_surface_volume(points, triangles) is Some((volume, _))
  volume
}

///|
fn stl_error(bytes : BytesView) -> String {
  try {
    read_stl(bytes) |> ignore
    ""
  } catch {
    e => e.to_string()
  }
}

///|
fn near(a : Double, b : Double, by : Double) -> Bool {
  (a - b).abs() < by
}

///|
/// A binary header starting with "solid", a zero triangle count, garbage
/// normals and non-finite vertices. (The original's stray inverted facets are
/// put right by the kernel, not the reader.)
test "stl quirks read cleanly" {
  let plain = stl_bytes(cube_stl(b"solid exported by something"))
  assert_true(near(stl_volume(plain), 1000.0, 1.0e-6))
  let garbage = stl_bytes(cube_stl(b"x", count=0, normal=@float.not_a_number))
  assert_true(near(stl_volume(garbage), 1000.0, 1.0e-6))
  let bad = cube_stl(b"x")
  for i, b in @float.infinity.to_le_bytes() {
    bad[84 + 12 + i] = b
  }
  assert_eq(stl(stl_bytes(bad)).length(), 11)
  // ASCII with a non-UTF-8 name and a facet with a bad vertex.
  let ascii = b"solid caf\xe9\n" +
    b"facet normal 0 0 1\nouter loop\nvertex 0 0 0\nvertex 1 0 0\nvertex 0 1 0\nendloop\nendfacet\n" +
    b"facet normal 0 0 1\nouter loop\nvertex 0 0 0\nvertex nan 0 0\nvertex 0 1 0\nendloop\nendfacet\nendsolid\n"
  assert_eq(stl(ascii).length(), 1)
  // The same text saved with a UTF-8 byte order mark, and with one before the
  // leading white space.
  assert_eq(stl(b"\xEF\xBB\xBF" + ascii).length(), 1)
  assert_eq(stl(b"\xEF\xBB\xBF \n" + ascii).length(), 1)
  // Hostile files give an error or a result.
  for
    b in [
      b"",
      b"solid",
      Bytes::make(83, 0),
      Bytes::make(200, 0xff),
      stl_bytes(cube_stl(b"x", count=0xFFFF_FFFF)),
      b"\xFF\xFE",
      b"\xFE\xFF\x00",
      b"\xFF\xFEs\x00o\x00\x00\xD8",
    ] {
    stl_error(b) |> ignore
  }
  assert_true(stl_error(Bytes::make(10, 0)) != "")
  let fake = Bytes::makei(84, i => if i < 80 { 0 } else { 0xFF })
  assert_eq(stl_error(fake), "STL has no triangles")
}

///|
fn facet(a : String, b : String, c : String) -> String {
  "facet normal 0 0 1\n outer loop\n  vertex \{a}\n  vertex \{b}\n  vertex \{c}\n endloop\nendfacet\n"
}

///|
/// An ASCII STL is read whatever case its keywords are in and whether it is
/// saved as UTF-8 or as UTF-16 (with its byte order mark), and a file too short
/// to be an STL says how long it is.
test "ascii stl in capitals or utf16 is read" {
  let lower = "solid t\n" +
    facet("0 0 0", "1 0 0", "0 1 0") +
    facet("0 0 1", "1 0 1", "0 1 1") +
    "endsolid t\n"
  let read = (text : String) => stl(@utf8.encode(text))
  let want = read(lower)
  assert_eq(want.length(), 2)
  assert_true(read(lower.to_upper()) == want)
  assert_true(
    read(
      lower
      .replace_all(old="vertex", new="Vertex")
      .replace_all(old="solid", new="Solid"),
    ) ==
    want,
  )
  // UTF-16 in both byte orders, as Notepad and PowerShell write it.
  for endianness in [@utf16.Little, @utf16.Big] {
    let marked = @utf16.encode(lower, bom=true, endianness~)
    assert_true(marked[0] is (0xFF | 0xFE))
    assert_true(stl(marked) == want)
  }
  // The cube in capitals.
  let mut text = "SOLID cube\n"
  for t in stl(stl_bytes(cube_stl(b"x"))) {
    let v = (p : FloatPoint) => {
      "\{plain(p.0.to_double())} \{plain(p.1.to_double())} \{plain(p.2.to_double())}"
    }
    text += facet(v(t.0), v(t.1), v(t.2)).to_upper()
  }
  assert_true(near(stl_volume(@utf8.encode(text)), 1000.0, 1.0e-6))
  // A binary file is still binary when its header starts with `SOLID` or the
  // bytes of a byte order mark, says `solid facet`, or spells `solid` in
  // UTF-16, with a right count or 0: only a line that starts with `facet` makes
  // a file text.
  let utf16_solid = @utf16.encode("solid", bom=true, endianness=Little)
  for
    header in [
      b"SOLID exported by something", b"\xFF\xFEbinary header", utf16_solid, b"SOLID facet normals",
      b"solid facet normals",
    ] {
    for count in [12U, 0U] {
      let bytes = stl_bytes(cube_stl(header, count~))
      assert_true(near(stl_volume(bytes), 1000.0, 1.0e-6))
    }
    let one = cube_stl(header, count=0)
    assert_eq(stl(stl_bytes(one[:84 + 50].to_owned())).length(), 1)
  }
  // The text of a file too short to be an STL says its length.
  for
    row in [
      (b"", 0),
      (b"solid", 5),
      (b"solid x\nendsolid x\n", 19),
      (utf16_solid, 12),
    ] {
    let (bytes, size) = row
    assert_eq(
      stl_error(bytes),
      "the file is \{size} byte(s), too short for an STL: a binary STL has an 84 byte header, and an ASCII one starts with `solid` and holds `facet` lines",
    )
  }
}

///|
/// Binary STL skips triangles whose corners collapse onto the same point in
/// single precision and writes the count of surviving triangles.
test "stl binary skips degenerate triangles and counts written" {
  let mesh = @mesh.Mesh::new(
    positions=[
      @values.vec3(0.0, 0.0, 0.0),
      @values.vec3(1.0, 0.0, 0.0),
      @values.vec3(0.0, 1.0, 0.0),
      @values.vec3(100.0, 0.0, 0.0),
      @values.vec3(100.0 + 1.0e-9, 0.0, 0.0),
      @values.vec3(100.0, 1.0, 0.0),
    ],
    triangles=[(0, 1, 2), (3, 4, 5), (0, 1, 77)],
  )
  let bytes = stl_binary([mesh], "degen")
  assert_eq(stl_binary_facet_count(bytes), 1)
  assert_eq(bytes.length(), 84 + 50)
  assert_eq(stl_binary_facet_count(b"short"), 0)
}

///|
test "stl binary has the original's byte layout" {
  let mesh = @mesh.Mesh::new(
    positions=[
      @values.vec3(-0.0, 0.0, 0.0),
      @values.vec3(1.5, 0.0, 0.0),
      @values.vec3(0.0, 2.0, 0.0),
    ],
    triangles=[(0, 1, 2)],
  )
  let head = b"SolidCraft STL part"
  let want = head +
    Bytes::make(80 - head.length(), b' ') +
    b"\x01\x00\x00\x00" +
    b"\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x80\x3f" +
    b"\x00\x00\x00\x80\x00\x00\x00\x00\x00\x00\x00\x00" +
    b"\x00\x00\xc0\x3f\x00\x00\x00\x00\x00\x00\x00\x00" +
    b"\x00\x00\x00\x00\x00\x00\x00\x40\x00\x00\x00\x00" +
    b"\x00\x00"
  assert_true(stl_binary([mesh], "part") == want)
  // A long name is cut at the header's end, by bytes.
  let long = stl_binary([mesh], "é".repeat(100))
  assert_eq(long.length(), 84 + 50)
  assert_true(long[78] == 0xA9 && long[79] == 0xC3 && long[80] == 1)
}

///|
test "stl ascii writes every triangle in full" {
  let mesh = @mesh.Mesh::new(
    positions=[
      @values.vec3(0.0, 0.0, -0.0),
      @values.vec3(0.1, 0.0, 0.0),
      @values.vec3(0.0, 1250.0, 1.0e-7),
    ],
    triangles=[(0, 1, 1), (0, 1, 9)],
  )
  mesh.triangles.push((1, 1, 2))
  inspect(
    stl_ascii([mesh], "my part é\n2"),
    content=(
      #|solid mypart2
      #|  facet normal 0e0 0e0 0e0
      #|    outer loop
      #|      vertex 0e0 0e0 -0e0
      #|      vertex 1e-1 0e0 0e0
      #|      vertex 1e-1 0e0 0e0
      #|    endloop
      #|  endfacet
      #|  facet normal 0e0 0e0 0e0
      #|    outer loop
      #|      vertex 1e-1 0e0 0e0
      #|      vertex 1e-1 0e0 0e0
      #|      vertex 0e0 1.25e3 1e-7
      #|    endloop
      #|  endfacet
      #|endsolid mypart2
      #|
    ),
  )
}

///|
/// The original's round trip exports a model's 10 × 20 × 30 box.
test "stl round trip, binary and ascii" {
  let mesh = box(@values.vec3(10.0, 20.0, 30.0))
  let binary = stl_binary([mesh], "t")
  let ascii = @utf8.encode(stl_ascii([mesh], "t"))
  assert_true(near(stl_volume(binary), 6000.0, 1.0e-2))
  assert_true(near(stl_volume(ascii), 6000.0, 1.0e-2))
  // Both give each corner back, rounded to single precision.
  let odd = box(@values.vec3(0.1, 1.0 / 3.0, 12345.678901234))
  odd.positions[0] = @values.vec3(-1.0e-12, 2.0e-40, -0.0)
  let want = odd.triangles.map(t => {
    guard! odd.tri(t) is Some((a, b, c))
    (a.to_floats(), b.to_floats(), c.to_floats())
  })
  assert_true(stl(stl_binary([odd], "t")) == want)
  assert_true(stl(@utf8.encode(stl_ascii([odd], "t"))) == want)
}
