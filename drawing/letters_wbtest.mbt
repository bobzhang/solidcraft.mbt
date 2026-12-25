// Texts on paper, in a small font made for these tests. The numbers of the projection symbol are
// those of crates/doc/src/drawing/projection_symbol_tests.rs.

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
fn test_letters() -> Lettering raise {
  let font = @base64.decode(test_font.replace_all(old="\n", new=""))
  Lettering::parse(font, font)
}

///|
fn near(a : Double, b : Double) -> Bool {
  (a - b).abs() < 1.0e-9
}

///|
test "a line is as long as its advances and lines stand a pitch apart" {
  // 7 mm capitals: 0.01 mm to the unit.
  let lines = test_letters().lines("ab B\nB", 7.0, None, Left)
  assert_eq(lines.lines.map(l => l.0), ["ab B", "B"])
  assert_true(near(lines.lines[0].1, 6.0 + 6.0 + 3.0 + 7.0))
  assert_true(near(lines.lines[1].1, 7.0))
  assert_true(near(lines.pitch, 11.0))
  let runs = lines.set(vec2(100.0, 50.0))
  assert_eq(runs.map(r => r.text), ["ab B", "B"])
  assert_eq(runs[0].origin, vec2(100.0, 50.0))
  assert_true(near(runs[1].origin.y, 39.0))
  // A space has no outline: two triangles and a curved letter.
  assert_eq(runs[0].outlines().length(), 3)
  assert_true(near(runs[0].reach(), 22.0))
  let centred = test_letters().lines("B", 7.0, None, Center).set(vec2(0.0, 0.0))
  assert_true(near(centred[0].origin.x, -3.5))
  let right = test_letters().lines("B", 7.0, None, Right).set(vec2(0.0, 0.0))
  assert_true(near(right[0].origin.x, -7.0))
}

///|
test "lines wrap between words and never cut one" {
  let set = (wrap : Double) => {
    test_letters().lines("aa  bb cc", 7.0, Some(wrap), Left).lines.map(l => l.0)
  }
  assert_eq(set(100.0), ["aa bb cc"])
  assert_eq(set(27.0), ["aa bb", "cc"])
  assert_eq(set(26.9), ["aa", "bb", "cc"])
  assert_eq(set(1.0), ["aa", "bb", "cc"])
}

///|
test "what can't be set is refused by name" {
  let refused = (text : String) => {
    try test_letters().lines(text, 5.0, None, Left) catch {
      NotYet(why) => why
      _ => fail("another error")
    } noraise {
      _ => fail("it was set")
    }
  }
  assert_true(refused("a é ж").contains("'é', 'ж'"))
  assert_true(refused("שלום").contains("right to left"))
  assert_true(refused("नमस्ते").contains("its script"))
  assert_true(fails(() => test_letters().lines("a", 0.0, None, Left)))
  assert_true(
    fails(() => test_letters().lines("a", @double.not_a_number, None, Left)),
  )
  assert_true(
    fails(() => test_letters().lines("a".repeat(4097), 5.0, None, Left)),
  )
}

///|
test "a value too wide shrinks, then breaks, then is cut" {
  let f = test_letters()
  let cell : TextCell = {
    content: [],
    cap: 5.0,
    align: Left,
    wrap: false,
    image: None,
    mass_unit: "",
  }
  // 40 mm wide, 12 mm high.
  let room : Aabb2 = { min: vec2(0.0, 0.0), max: vec2(40.0, 12.0), }
  let set = (value : String) => {
    let (lines, at) = f.value_lines(cell, room, value)
    let runs = lines.set(at)
    // Each stays in the room.
    for r in runs {
      assert_true(r.origin.x + r.reach() <= 40.0 + 1.0e-6)
    }
    (runs.map(r => r.text), runs[0].scale * 700.0)
  }
  // A letter at 5 mm is 30/7 mm wide.
  let (texts, cap) = set("aaaa")
  assert_eq(texts, ["aaaa"])
  assert_true(near(cap, 5.0))
  let (texts, cap) = set("aaaaa aaaaa")
  assert_eq(texts, ["aaaaa aaaaa"])
  assert_true(cap < 5.0 && cap > 4.0)
  let (texts, cap) = set("aaaaaaaaaa aaaaaaaaaa")
  assert_eq(texts, ["aaaaaaaaaa", "aaaaaaaaaa"])
  assert_true(cap >= 2.5 - 1.0e-9)
  let (texts, cap) = set("a".repeat(60))
  assert_eq(texts, ["a".repeat(15) + "..."])
  assert_true(near(cap, 2.5))
  for pair in [(5.0, 2.5), (3.5, 2.5), (2.5, 2.5), (1.8, 1.8), (10.0, 4.0)] {
    assert_true(near(least_cap(pair.0), pair.1))
  }
}

///|
test "the projection symbol is the cone, its end view and their centre lines" {
  let numbers = (item : Item) => {
    guard item is Stroke(path~, width~, pattern~, ..) else { fail("a stroke") }
    let out = [width]
    for seg in path {
      match seg {
        Line(a~, b~) => out.append([a.x, a.y, b.x, b.y])
        Arc(center~, radius~, ..) => out.append([center.x, center.y, radius])
        _ => fail("lines and arcs")
      }
    }
    if pattern is Some(p) {
      out.push(p.phase)
      out.append(p.lengths)
    }
    out
  }
  let same = (item : Item, wanted : Array[Double]) => {
    let got = numbers(item)
    assert_eq(got.length(), wanted.length())
    for i, v in wanted {
      assert_true(near(got[i], v))
    }
  }
  for
    side in [
      (Projection::First, 5.0, 7.5, -12.5),
      (Projection::Third, 4.5, -7.5, 2.5),
    ] {
    let (projection, phase, x, cone) = side
    let items = projection_symbol(projection, 5.0, vec2(0.0, 0.0), 0.25)
    assert_eq(items.length(), 5)
    let dash = [6.0, 0.75, 0.25, 0.75]
    same(items[0], [0.25, -13.75, 0.0, 13.75, 0.0, phase, ..dash])
    same(items[1], [0.25, x, -6.25, x, 6.25, 4.5, ..dash])
    let far = cone + 10.0
    same(items[2], [
      0.5, cone, -2.5, far, -5.0, far, -5.0, far, 5.0, far, 5.0, cone, 2.5, cone,
      2.5, cone, -2.5,
    ])
    same(items[3], [0.5, x, 0.0, 5.0, x, 0.0, 5.0])
    same(items[4], [0.5, x, 0.0, 2.5, x, 0.0, 2.5])
  }
  assert_true(near(chain(0.5, 100.0).phase, 14.5))
  assert_eq(chain(0.25, @numerics.next_up(3.0)).phase, 0.0)
}

///|
test "a new sheet's title block tells of the design" {
  let (model, bodies) = bodies_of(box_design)
  let ids = IdSource::seeded(3)
  let d = Drawing::new(
    "Mine",
    { size: Standard("a3"), portrait: false, },
    Some(BorderProfile::iso()),
    Third,
    [],
    ids,
    title_block=true,
  )
  let picture = d.picture(
    d.sheets[0].id,
    () => Ok(bodies),
    () => Ok(Subject::of(model)) catch { e => Err(e) },
    Some(test_letters()),
  )
  let texts = []
  for g in picture.scene.groups {
    if g.kind is TitleBlock {
      for item in g.items {
        if item is Text(run) {
          texts.push(run.text)
        }
      }
    }
  }
  for
    text in [
      "Title", "Identification number", "Part drawing", "mm", "EN", "1/1", "Projection",
    ] {
    assert_true(texts.contains(text))
  }
  // The test's font has no sign for the tolerances, which is said.
  assert_eq(picture.missing.length(), 1)
  assert_true(picture.missing[0].contains("general_tolerances"))
}
