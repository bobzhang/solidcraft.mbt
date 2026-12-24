// The original's tests of the native file: solidcore/crates/solidcore-record/src/native.rs.

///|
/// One isolated point: the smallest valid body, with colour and nothing else.
fn point() -> Saved {
  {
    solid: {
      version: VERSION,
      tolerance: 1.0e-7,
      regions: [{ shells: [0], void_: false, }],
      shells: [Vertex(vertex=0)],
      faces: [],
      edges: [],
      vertices: [{ point: p3(1, -2.5, 3.0e5), tolerance: 1.0e-7, }],
    },
    metadata: { ..Metadata::new(), color: Some((0.1, 0.5, 0.9)), },
    runtime: { size: 2.5, coarse_missing: None, },
  }
}

///|
/// What `f` is refused with, as shown.
fn[T] native_error(f : () -> T raise NativeError) -> String? {
  try {
    f() |> ignore
    None
  } catch {
    e => Some(e.to_string())
  }
}

///|
fn with_metadata(saved : Saved, metadata : Metadata) -> Saved {
  { ..saved, metadata, }
}

///|
fn sheet_body() -> Saved {
  { ..point(), solid: sheet(), }
}

///|
fn a_source_plane() -> @values.Plane {
  { origin: p3(0, 0, 0), x: p3(1, 0, 0), y: p3(0, 1, 0), }
}

///|
/// The file of a value, unchecked.
fn value_bytes(saved : Saved) -> Bytes raise NativeError {
  let out = Buffer()
  out.write_bytesview(magic)
  write_value(saved.to_value(), out)
  out.to_bytes()
}

///|
fn bits(x : Double) -> UInt64 {
  x.reinterpret_as_uint64()
}

///|
let non_finite_refusal : String? = Some("native B-rep: non-finite metadata")

///|
test "non finite boundary is refused" {
  let saved = with_metadata(point(), {
    ..point().metadata,
    boundaries: Some([[p3(nan, 0, 0)]]),
  })
  assert_eq(native_error(() => check(saved)), non_finite_refusal)
  assert_eq(native_error(() => encode(saved)), non_finite_refusal)
}

///|
fn with_source(source : FaceSource) -> Saved {
  let saved = sheet_body()
  with_metadata(saved, { ..saved.metadata, face_sources: Some([Some(source)]), })
}

///|
fn assert_source_refused(source : FaceSource) -> Unit raise {
  let saved = with_source(source)
  assert_eq(native_error(() => check(saved)), non_finite_refusal)
  assert_eq(native_error(() => encode(saved)), non_finite_refusal)
}

///|
test "non finite metadata fields are refused" {
  for bad in [nan, 1.0 / 0.0, -1.0 / 0.0] {
    for coordinate in 0..<3 {
      let at = (k : Int32) => if k == coordinate { bad } else { 0.0 }
      let p = p3(at(0), at(1), at(2))
      let saved = with_metadata(point(), {
        ..point().metadata,
        boundaries: Some([[p]]),
      })
      assert_eq(native_error(() => check(saved)), non_finite_refusal)
      assert_eq(native_error(() => encode(saved)), non_finite_refusal)
      let good = a_source_plane()
      for
        plane in [{ ..good, origin: p, }, { ..good, x: p, }, { ..good, y: p, }] {
        assert_source_refused(
          BoxFace(producer=None, axis=0, high=false, plane~),
        )
      }
    }
    let saved = {
      ..point(),
      runtime: { size: 2.5, coarse_missing: Some((bad, 0)), },
    }
    assert_eq(native_error(() => check(saved)), non_finite_refusal)
    assert_eq(native_error(() => encode(saved)), non_finite_refusal)
    let o = @values.vec2(0, 0)
    let segments : Array[@values.Seg2] = [
      Arc(center=o, radius=bad, start=0, sweep=1),
      Arc(center=o, radius=1, start=bad, sweep=1),
      Arc(center=o, radius=1, start=0, sweep=bad),
      Conic(a=o, apex=o, b=o, w=bad),
    ]
    for p in [@values.vec2(bad, 0), @values.vec2(0, bad)] {
      segments.append([
        Line(a=p, b=o),
        Line(a=o, b=p),
        Arc(center=p, radius=1, start=0, sweep=1),
        Cubic(p0=p, p1=o, p2=o, p3=o),
        Cubic(p0=o, p1=p, p2=o, p3=o),
        Cubic(p0=o, p1=o, p2=p, p3=o),
        Cubic(p0=o, p1=o, p2=o, p3=p),
        Conic(a=p, apex=o, b=o, w=1),
        Conic(a=o, apex=p, b=o, w=1),
        Conic(a=o, apex=o, b=p, w=1),
        Bezier([p]),
      ])
    }
    for segment in segments {
      assert_source_refused(
        ExtrusionSide(segment~, plane=None, coalesced=false),
      )
      assert_source_refused(
        ExtrusionCap(high=false, plane=a_source_plane(), region={
          outer: { segs: [], },
          holes: [{ segs: [segment], }],
        }),
      )
    }
  }
}

///|
fn imported() -> FaceSource {
  Imported(item=1, face=2, payload_sha256=None, producer=None)
}

///|
fn shelled(source : FaceSource, depth : Int32) -> FaceSource {
  let mut source = source
  for _ in 0..<depth {
    source = PlanarShell(
      producer=None,
      source~,
      inner=false,
      plane=a_source_plane(),
    )
  }
  source
}

///|
test "source variants and finite bytes" {
  let plane = a_source_plane()
  let variants : Array[FaceSource] = [
    ExtrusionSide(
      segment=Bezier([@values.vec2(-0.0, 1.0e-300)]),
      plane=Some(plane),
      coalesced=false,
    ),
    CertifiedExtrusionSide(producer=0, sketch=0, curve="", plane=Some(plane)),
    ExtrusionCap(
      high=false,
      region={ outer: { segs: [], }, holes: [], },
      plane~,
    ),
    CertifiedExtrusionCap(
      producer=0,
      sketch=0,
      high=false,
      outer=[],
      holes=[],
      plane~,
    ),
    CylinderCap(producer=0, high=false, plane~),
    BoxFace(producer=None, axis=0, high=false, plane~),
    PlanarShell(producer=None, source=imported(), inner=false, plane~),
    imported(),
  ]
  for source in variants {
    let saved = with_source(source)
    let saved = {
      ..saved,
      metadata: {
        ..saved.metadata,
        boundaries: Some([[p3(-0.0, 1.0e-300, 1.0e12)]]),
      },
      runtime: { size: 2.5, coarse_missing: Some((-0.0, 0)), },
    }
    let bytes = encode(saved)
    assert_eq(bytes, value_bytes(saved))
    let back = decode(bytes)
    guard! back.metadata.boundaries is Some([[p]])
    assert_eq(bits(p.x), bits(-0.0))
    assert_eq(bits(p.y), bits(1.0e-300))
    assert_eq(bits(p.z), bits(1.0e12))
    guard! back.runtime.coarse_missing is Some((x, 0))
    assert_eq(bits(x), bits(-0.0))
    assert_eq(back, saved)
    assert_eq(encode(back), bytes)
  }
  let bad = { ..plane, origin: p3(nan, 0, 0), }
  let sources : Array[FaceSource] = [
    CertifiedExtrusionSide(producer=0, sketch=0, curve="", plane=Some(bad)),
    CertifiedExtrusionCap(
      producer=0,
      sketch=0,
      high=false,
      outer=[],
      holes=[],
      plane=bad,
    ),
    CylinderCap(producer=0, high=false, plane=bad),
    PlanarShell(producer=None, source=imported(), inner=false, plane=bad),
  ]
  for source in sources {
    assert_source_refused(source)
  }
  let side : FaceSource = ExtrusionSide(
    segment=Line(a=@values.vec2(nan, 0), b=@values.vec2(0, 0)),
    plane=None,
    coalesced=false,
  )
  for depth in [40, 60] {
    let saved = with_source(shelled(side, depth))
    assert_eq(native_error(() => check(saved)), non_finite_refusal)
  }
}

///|
test "existing errors precede non finite metadata" {
  let saved = with_metadata(point(), {
    ..point().metadata,
    boundaries: Some([[p3(nan, 0, 0)]]),
  })
  let m = saved.metadata
  let old = { ..saved, solid: { ..saved.solid, version: 0, }, }
  assert_eq(
    native_error(() => check(old)),
    Some("native B-rep: portable B-rep: unsupported version"),
  )
  let says = (metadata : Metadata, message : String) => {
    let saved = with_metadata(saved, metadata)
    assert_eq(
      native_error(() => check(saved)),
      Some("native B-rep: " + message),
    )
  }
  says({ ..m, version: 0, }, "metadata version")
  says({ ..m, face_sources: Some([None]), }, "face source count")
  says(
    {
      ..m,
      history: Some({
        operands: 0,
        faces: [],
        edges: [{ faces: [], origins: [], }],
      }),
    },
    "history topology",
  )
  says({ ..m, color: Some((2, 0, 0)), }, "colour")
  says({ ..m, paint: Some({ opacity: -1, faces: [], }), }, "face paint")
  let sized = { ..saved, runtime: { ..saved.runtime, size: -1, }, }
  assert_eq(
    native_error(() => check(sized)),
    Some("native B-rep: runtime values"),
  )
}

///|
test "finite writer limits and empty metadata" {
  let saved = with_metadata(point(), {
    ..Metadata::new(),
    boundaries: Some([]),
    face_sources: Some([]),
  })
  let bytes = encode(saved)
  assert_eq(encode(decode(bytes)), bytes)
  let far = with_metadata(saved, {
    ..saved.metadata,
    boundaries: Some([[p3(1.0e13, 0, 0)]]),
  })
  assert_eq(native_error(() => check(far)), None)
  assert_eq(native_error(() => encode(far)), non_finite_refusal)
  for depth in [40, 60] {
    let saved = with_source(shelled(imported(), depth))
    assert_eq(native_error(() => check(saved)), None)
    assert_eq(
      native_error(() => encode(saved)),
      if depth == 40 {
        None
      } else {
        Some("native B-rep: nesting")
      },
    )
  }
}

///|
test "a file is its record number for number" {
  let saved = point()
  let bytes = encode(saved)
  assert_true(bytes.has_prefix(magic))
  let back = decode(bytes)
  assert_eq(back, saved)
  assert_eq(encode(back), bytes)
  // The bytes are those of its value.
  assert_eq(value_bytes(saved), bytes)
  let (value, rest) = read_value(bytes[8:], Ref(1000))
  assert_eq(value, saved.to_value())
  assert_true(rest.is_empty())
}

///|
test "runtime size that is no size is refused" {
  let expected = Some("native B-rep: runtime values")
  for size in [-1.0, nan, 1.0 / 0.0, -1.0 / 0.0] {
    let saved = { ..point(), runtime: { size, coarse_missing: None, }, }
    assert_eq(native_error(() => check(saved)), expected)
    assert_eq(native_error(() => encode(saved)), expected)
  }
}

///|
test "runtime size valid bits and bytes round trip" {
  for size in [0.0, -0.0, 2.5, 1.0e12] {
    let saved = { ..point(), runtime: { size, coarse_missing: None, }, }
    check(saved)
    let bytes = encode(saved)
    assert_eq(bytes, value_bytes(saved))
    let back = decode(bytes)
    assert_eq(bits(back.runtime.size), bits(size))
    assert_eq(encode(back), bytes)
  }
}

///|
test "runtime size negative file refused" {
  let saved = { ..point(), runtime: { size: -1, coarse_missing: None, }, }
  let bytes = value_bytes(saved)
  assert_eq(
    native_error(() => decode(bytes)),
    Some("native B-rep: runtime values"),
  )
}

///|
test "object keys obey the same string budget when written and read" {
  for n in [1 << 20, (1 << 20) + 1] {
    let value : Value = Object(Map([("k".repeat(n), Value::Null)]))
    let out = Buffer()
    if n == 1 << 20 {
      check_value(value)
      write_serialized(value, out)
      let (back, rest) = read_value(out.to_bytes(), Ref(2))
      assert_true(back == value)
      assert_true(rest.is_empty())
    } else {
      assert_eq(
        native_error(() => check_value(value)),
        Some("native B-rep: string budget"),
      )
      assert_eq(
        native_error(() => write_serialized(value, out)),
        Some("native B-rep: string budget"),
      )
    }
  }
}

///|
test "malformed files are refused and never panic" {
  let bytes = encode(point())
  for n in 0..<bytes.length() {
    assert_true(native_error(() => decode(bytes[:n])) is Some(_))
  }
  for i in 0..<bytes.length() {
    for mask in [b'\xff', b'\x01', b'\x80'] {
      let bad = bytes.to_array()
      bad[i] = bad[i] ^ mask
      native_error(() => decode(Bytes::from_array(bad))) |> ignore
    }
  }
  let huge = b"SCBREP05\x07\xff\xff\xff\xff"
  assert_eq(
    native_error(() => decode(huge)),
    Some("native B-rep: collection budget"),
  )
  let trailing = bytes + b"\x00"
  assert_eq(
    native_error(() => decode(trailing)),
    Some("native B-rep: trailing data"),
  )
}

///|
test "metadata that disagrees with its record is refused" {
  let m = point().metadata
  let saved = with_metadata(point(), { ..m, face_sources: Some([None]), })
  assert_eq(
    native_error(() => check(saved)),
    Some("native B-rep: face source count"),
  )
  let saved = with_metadata(point(), { ..m, color: Some((2, 0, 0)), })
  assert_true(native_error(() => encode(saved)) is Some(_))
  let saved = { ..point(), runtime: { size: nan, coarse_missing: None, }, }
  let bytes = value_bytes(saved)
  assert_true(native_error(() => decode(bytes)) is Some(_))
  assert_true(
    native_error(() => check_value(Object({ "x": Float(1.0e13) }))) is Some(_),
  )
}

// Beyond the original's tests.

///|
test "every part of the metadata round trips" {
  let origins : Array[FaceOrigin] = [
    Face(operand=0, face=1),
    Profile(segment=2),
    Cap(end=true),
    Edge(operand=1, edge=3),
    Offset(operand=0, face=4),
  ]
  let changes : Array[Change] = [Kept, Modified, Split, Merged, Generated]
  for change in changes {
    let saved = with_metadata(sheet_body(), {
      version: METADATA_VERSION,
      color: Some((0.1, 0.2, 0.3)),
      paint: Some({
        opacity: 0.7,
        faces: [{ face: 0, color: (1, 0, 0.3), opacity: 0.1, }],
      }),
      boundaries: Some([[p3(1, 2, 3)], []]),
      face_sources: Some([
        Some(
          CertifiedExtrusionCap(
            producer=18446744073709551615UL,
            sketch=9007199254740993UL,
            high=true,
            outer=["c1", "\u{e9}\u{1f527}\u{feff}"],
            holes=[["c2"], []],
            plane=a_source_plane(),
          ),
        ),
      ]),
      history: Some({
        operands: 2,
        faces: [{ origins, change, }],
        edges: Array::make(4, {
          faces: [0],
          origins: [
            EdgeOrigin::Edge(operand=0, edge=1),
            Meeting(sides=(origins, [])),
          ],
        }),
      }),
      preserve_boundaries: true,
    })
    let bytes = encode(saved)
    let back = decode(bytes)
    assert_eq(back, saved)
    assert_eq(encode(back), bytes)
  }
}

///|
test "an index past Int is out of range, and written back as it was" {
  let b = sheet()
  b.edges[0] = { ..b.edges[0], vertices: (-1, -2147483648), }
  assert_eq(reread(b), b)
  assert_true(
    b.to_json().stringify().contains("\"vertices\":[4294967295,2147483648]"),
  )
  let text = "{\"kind\":\"vertex\",\"vertex\":4294967296}"
  assert_eq(
    try {
      Shell::read(Value::of_json(parse_json(text))) |> ignore
      ""
    } catch {
      e => e.to_string()
    },
    "invalid value: integer `4294967296`, expected u32",
  )
}

///|
test "integers and floats stay what they are" {
  let read = (text : String) => Value::of_json(parse_json(text))
  assert_eq(read("0"), UInt(0))
  assert_eq(read("-0"), Float(0))
  assert_eq(read("-7"), Int(-7))
  assert_eq(read("7.0"), Float(7))
  assert_eq(read("1e2"), Float(100))
  assert_eq(read("18446744073709551615"), UInt(18446744073709551615UL))
  assert_eq(read("18446744073709551616"), Float(18446744073709551616.0))
  assert_eq(read("-9223372036854775808"), Int(-9223372036854775808L))
  assert_eq(read("-9223372036854775809"), Float(-9223372036854775808.0))
  // A signed integer that is not below 0 is the same number as an unsigned one.
  let (value, _) = read_value(b"\x03\x05\x00\x00\x00\x00\x00\x00\x00", Ref(1))
  assert_eq(value, UInt(5))
  let out = Buffer()
  write_value(Array([Int(-2), UInt(5), Float(-0.0)]), out)
  assert_eq(
    out.to_bytes(),
    b"\x07\x03\x00\x00\x00\x03\xfe\xff\xff\xff\xff\xff\xff\xff\x04\x05\x00\x00\x00\x00\x00\x00\x00\x05\x00\x00\x00\x00\x00\x00\x00\x80",
  )
}

///|
test "strings that are not UTF-8 are refused in Rust's words" {
  let says = (bytes : Bytes) => {
    let out = Buffer()
    out.write_byte(6)
    out.write_int_le(bytes.length())
    out.write_bytesview(bytes)
    native_error(() => read_value(out.to_bytes(), Ref(1)))
  }
  assert_eq(says(b"\xc3\xa9\xef\xbb\xbf\xf4\x8f\xbf\xbf"), None)
  for
    case in [
      (b"ab\xff", "invalid utf-8 sequence of 1 bytes from index 2"),
      (b"\xc0\x80", "invalid utf-8 sequence of 1 bytes from index 0"),
      (b"\xed\xa0\x80", "invalid utf-8 sequence of 1 bytes from index 0"),
      (b"\xe2\x82x", "invalid utf-8 sequence of 2 bytes from index 0"),
      (b"\xf0\x9f\x94x", "invalid utf-8 sequence of 3 bytes from index 0"),
      (b"a\xe2\x82", "incomplete utf-8 byte sequence from index 1"),
    ] {
    assert_eq(says(case.0), Some("native B-rep: " + case.1))
  }
}

///|
test "keys go in the order of their bytes" {
  let value : Value = Object({
    "b": UInt(1),
    "\u{1f527}": UInt(2),
    "aa": UInt(3),
    "\u{ff5e}": UInt(4),
    "a": UInt(5),
  })
  let out = Buffer()
  write_value(value, out)
  guard! read_value(out.to_bytes(), Ref(9)) is (Object(back), _)
  assert_eq(back.keys().to_array(), ["a", "aa", "b", "\u{ff5e}", "\u{1f527}"])
}
