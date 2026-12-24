///|
/// Bodies the original wrote decode, are valid, and are written back byte for byte.
test "bodies of the original round trip" {
  for hex in [ring_pipe, ellipse, rounded_cylinder] {
    let bytes = @hex.decode(hex)
    let saved = @brep.decode(bytes)
    @brep.check(saved)
    assert_eq(@brep.encode(saved), bytes)
    // Through JSON text too.
    let text = saved.solid.to_json().stringify()
    let solid = @brep.Brep::parse(text)
    assert_eq(solid, saved.solid)
    assert_eq(solid.to_json().stringify(), text)
    assert_eq(@brep.encode({ ..saved, solid, }), bytes)
    // And from JSON parsed without the texts of its numbers.
    let solid = @brep.Brep::from_json(@json.parse(text))
    assert_eq(@brep.encode({ ..saved, solid, }), bytes)
  }
}

///|
test "what an extruded circle says" {
  let saved = @brep.decode(@hex.decode(ring_pipe))
  let { solid, metadata, runtime, } = saved
  assert_eq(solid.version, @brep.VERSION)
  assert_eq(
    (solid.faces.length(), solid.edges.length(), solid.vertices.length()),
    (3, 3, 2),
  )
  assert_true(
    solid.faces.any(f => {
      f.surface is Cylinder(..) && f.nurbs is Some(RationalSpline(..))
    }),
  )
  guard! metadata.face_sources is Some(sources)
  assert_true(
    sources
    is [
      Some(CertifiedExtrusionSide(producer=2, sketch=1, curve="c1", plane=None)),
      Some(
        CertifiedExtrusionCap(
          producer=2,
          sketch=1,
          high=true,
          outer=["c1"],
          holes=[],
          plane={ origin: { x: 0, y: 0, z: 50, }, .. },
        ),
      ),
      Some(CertifiedExtrusionCap(high=false, plane={ y, .. }, ..)),
    ] &&
    y.x.reinterpret_as_int64() < 0 &&
    y.y == -1,
  )
  guard! metadata.history is Some(history)
  assert_eq(history.operands, 0)
  assert_eq(history.faces, [
    { origins: [Profile(segment=0)], change: Generated, },
    { origins: [Cap(end=true)], change: Generated, },
    { origins: [Cap(end=false)], change: Generated, },
  ])
  assert_eq(history.edges, [
    { faces: [0], origins: [], },
    { faces: [0, 2], origins: [], },
    { faces: [0, 1], origins: [], },
  ])
  assert_eq(runtime, { size: 75.49834435270749, coarse_missing: None, })
}

///|
/// Damage to a file is an error, whatever it hits.
test "damaged files are refused and never panic" {
  let mut seed = 0x9e3779b97f4a7c15UL
  let next = (n : Int32) => {
    seed = seed ^ (seed << 13)
    seed = seed ^ (seed >> 7)
    seed = seed ^ (seed << 17)
    (seed % n.to_uint64()).to_int()
  }
  for hex in [ring_pipe, ellipse, rounded_cylinder] {
    let bytes = @hex.decode(hex)
    for _ in 0..<200 {
      let cut = bytes[:next(bytes.length())]
      assert_true(
        try {
          @brep.decode(cut) |> ignore
          false
        } catch {
          _ => true
        },
      )
      let damaged = bytes.to_array()
      for _ in 0..<=next(3) {
        let i = next(damaged.length())
        damaged[i] = damaged[i] ^ (1 << next(8)).to_byte()
      }
      // What still reads can be written, and reads the same.
      let saved = @brep.decode(Bytes::from_array(damaged)) catch {
        _ => continue
      }
      let again = @brep.encode(saved)
      assert_eq(@brep.encode(@brep.decode(again)), again)
    }
  }
}

///|
test "a design's text with a key twice or nested too deep is refused" {
  let error = (text : String) => {
    try {
      @brep.Brep::parse(text) |> ignore
      ""
    } catch {
      e => e.to_string()
    }
  }
  assert_true(error("{\"version\":5,\"version\":5}") != "")
  assert_eq(error("[".repeat(100000)), "recursion limit exceeded")
  assert_eq(error("{}"), "missing field `version`")
  assert_eq(
    error("{\"later\":1}"),
    "unknown field `later`, expected one of `version`, `tolerance`, `regions`, `shells`, `faces`, `edges`, `vertices`",
  )
  assert_eq(
    error("{\"version\":5.0}"),
    "invalid type: floating point `5.0`, expected u32",
  )
  assert_eq(error("{\"version\":5,\"tolerance\":1e999}"), "number out of range")
}
