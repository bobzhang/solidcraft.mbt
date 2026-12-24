// The font reader, on a small font made for it.

///|
/// A font made for these tests: 1000 units to the em, capitals 700 high. A space is 300 wide,
/// `B` 700 with a curve, `C` 700 made of the two others, every other letter a 600 wide triangle.
/// 𝐀 and 𝐁 are the triangle and `B` again.
let test_font : String =
  #|AAEAAAAIAAAAAAAAT1MvMgAAAAAAAACMAAAAYGNtYXAAAAAAAAAA7AAAAQ5nbHlmAAAAAAAAAfwAAABgaGVhZAAA
  #|AAAAAAJcAAAANmhoZWEAAAAAAAAClAAAACRobXR4AAAAAAAAArgAAAASbG9jYQAAAAAAAALMAAAADG1heHAAAAAA
  #|AAAC2AAAACAAAgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
  #|AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAArwAAAAAAAAAAAACAAMAAQAAABQAAwAKAAAA8gAEAN4AAAAE
  #|AAQAAQAAAH7//wAAACD//wAAAAEABAAAAAEAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgAC
  #|AAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAwAEAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgAC
  #|AAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgACAAIAAgAC
  #|AAIAAgACAAIAAgACAAIAAgAMAAAAAAAcAAAAAAAAAAEAAdQAAAHUAQAAAAIAAAABAAAAAAJYArwAAgAAAQEBAAAB
  #|LAEsAAACvP1EAAAAAAEAAAAAAfQCvAADAAABAQABAAAAAAH0AAAAAAK8AAD9RAAA//8AAAAAArwCvAAjAAIAZAAA
  #|AAsAAwAAAAAgAAABAAAAAAAAAAAAAF8PPPUAAAPoAAAAAAAAAAAAAAAAAAAAAAAAAAACvAK8AAAACAACAAAAAAAA
  #|AAEAAAMg/zgAZAK8AAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAEAfQAAAEsAAACWAAAArwAAAAAAAAAAAAAAAAAEAAi
  #|ADAAAQAAAAUAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA==

///|
fn font() -> @fonts.Font raise {
  @fonts.Font::parse(@base64.decode(test_font.replace_all(old="\n", new="")))
}

///|
test "the measures of a font" {
  let f = font()
  assert_eq(f.units_per_em, 1000)
  assert_eq(f.glyph_count, 5)
  assert_eq(f.cap_height, 700.0)
  assert_eq((f.ascender, f.descender, f.line_gap), (800, -200, 100))
}

///|
test "characters find their glyphs and advances" {
  let f = font()
  assert_eq(f.glyph(' '), Some(1))
  assert_eq(f.glyph('x'), Some(2))
  assert_eq(f.glyph('B'), Some(3))
  assert_eq(f.glyph('C'), Some(4))
  assert_eq(f.glyph('é'), None)
  // Past the first 65,536 characters.
  assert_eq(f.glyph('𝐀'), Some(2))
  assert_eq(f.glyph('𝐁'), Some(3))
  assert_eq(f.glyph('𝐂'), None)
  // The last advance holds for the glyphs after it.
  assert_eq([0, 1, 2, 3, 4, 90].map(g => f.advance(g)), [
    500, 300, 600, 700, 700, 700,
  ])
}

///|
test "outlines are closed lines and parabolas" {
  let f = font()
  let p = (x : Double, y : Double) => @values.vec2(x, y)
  assert_true(f.outline(1).is_empty())
  @debug.assert_eq(f.outline(2), [
    [
      Line(a=p(0.0, 0.0), b=p(300.0, 700.0)),
      Line(a=p(300.0, 700.0), b=p(600.0, 0.0)),
      Line(a=p(600.0, 0.0), b=p(0.0, 0.0)),
    ],
  ])
  let curved = (k : Double) => {
    [
      @values.Seg2::Line(a=p(0.0, 0.0), b=p(0.0, 700.0 * k)),
      Conic(
        a=p(0.0, 700.0 * k),
        apex=p(500.0 * k, 700.0 * k),
        b=p(500.0 * k, 0.0),
        w=1.0,
      ),
      Line(a=p(500.0 * k, 0.0), b=p(0.0, 0.0)),
    ]
  }
  @debug.assert_eq(f.outline(3), [curved(1.0)])
  @debug.assert_eq(f.outline(4), [
    [
      Line(a=p(100.0, 0.0), b=p(400.0, 700.0)),
      Line(a=p(400.0, 700.0), b=p(700.0, 0.0)),
      Line(a=p(700.0, 0.0), b=p(100.0, 0.0)),
    ],
    curved(0.5),
  ])
}

///|
test "a damaged font is refused or read without its glyphs" {
  let whole = @base64.decode(test_font.replace_all(old="\n", new=""))
  for n in 0..<whole.length() {
    let cut = Bytes::makei(n, i => whole[i])
    let _ = @fonts.Font::parse(cut) catch { BadFont(_) => continue }
    fail("a font cut at \{n} bytes was read")
  }
  for i in 0..<whole.length() {
    for flip in [0x01, 0x80, 0xFF] {
      let bad = Bytes::makei(whole.length(), k => {
        if k == i {
          (whole[k].to_int() ^ flip).to_byte()
        } else {
          whole[k]
        }
      })
      try {
        let f = @fonts.Font::parse(bad)
        for c in " xBC𝐀é" {
          if f.glyph(c) is Some(g) {
            let _ = f.advance(g)
            let _ = f.outline(g)
          }
        }
      } catch {
        BadFont(_) => ()
      }
    }
  }
}
