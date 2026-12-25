// Sketches, fills and patterns made and changed: the cases of
// crates/engine/src/cmd/drawing_fill_tests.rs, drawing_sketch_tests.rs and crates/io/src/pat_tests.rs.

///|
/// A plate 40 by 20 with a hole of 5 in it, as a sketch.
fn plate_sketch() -> @sketch.Sketch raise {
  let sk = @sketch.Sketch::new()
  let at = [(15.0, 10.0), (55.0, 10.0), (55.0, 30.0), (15.0, 30.0)].map(p => {
    sk.add_point(vec2(p.0, p.1))
  })
  for i in 0..<4 {
    ignore(sk.add_line_pts(at[i], at[(i + 1) % 4]))
  }
  ignore(sk.add_circle(vec2(35.0, 20.0), 5.0))
  sk
}

///|
test "a sketch on a sheet, its outlines and fills" {
  let ids = IdSource::seeded(11UL)
  let d = Drawing::new("D", a_sheet("a4"), None, Third, [], ids)
  let sheet = d.sheets[0].id
  assert_true(fails(() => d.add_sketch(77UL, plate_sketch(), ids)))
  let (d, sketch) = d.add_sketch(sheet, plate_sketch(), ids)
  guard! d.sketches() is [one]
  assert_eq(
    (one.id, one.name, one.sheet, one.view),
    (sketch, "Sheet sketch", sheet, None),
  )
  let (outlines, others) = d.fill_outlines(sketch)
  assert_eq(others, 0)
  // The plate round its hole, and the hole.
  assert_eq(outlines.length(), 2)
  guard! outlines.iter().find_first(o => o.holes.length() == 1) is Some(plate)
  guard! outlines.iter().find_first(o => o.holes.is_empty()) is Some(hole)
  let (d, fill) = d.add_fill(sketch, plate, Solid, ids)
  let (d, crossed) = d.add_pattern(CrossHatch, ids)
  assert_eq(d.patterns().map(p => p.1), ["CROSS_HATCH"])
  let (d, second) = d.add_fill(sketch, hole, Pattern(crossed, pen=0.25), ids)
  assert_eq(d.fills().length(), 2)
  let shown = (d : Drawing) => {
    let missing = []
    let groups = d.sketched(
      d.sheets[0],
      Map([]),
      () => Err(Invalid("no bodies")),
      () => Err(Invalid("no subject")),
      missing,
    )
    (groups, missing)
  }
  let (groups, missing) = shown(d)
  assert_eq(missing, [])
  assert_eq(groups.map(g => g.object).contains(second), true)
  // The solid one covers the plate without its hole.
  guard! groups.iter().find_first(g => g.object == fill) is Some(group)
  guard! group.items is [Fill(loops)]
  assert_eq(loops.length(), 2)
  // What is stored reads the same.
  let again = Drawing::parse_record(d)
  assert_eq(again.fills().map(f => f.look), d.fills().map(f => f.look))
  // The pattern stays while a fill uses it.
  assert_true(
    refused_as("still referenced", () => ignore(d.remove_pattern(crossed))),
  )
  assert_true(fails(() => d.set_fill(fill, look=Pattern(crossed, pen=0.0))))
  assert_true(fails(() => d.set_fill(fill, look=Pattern(99UL, pen=0.2))))
  let d = d.set_fill(second, look=Solid).remove_pattern(crossed)
  assert_true(d.patterns().is_empty())
  // Without the hole the plate's outline is another: its fill shows as it last was.
  let bare = @sketch.Sketch::new()
  let at = [(15.0, 10.0), (55.0, 10.0), (55.0, 30.0), (15.0, 30.0)].map(p => {
    bare.add_point(vec2(p.0, p.1))
  })
  for i in 0..<4 {
    ignore(bare.add_line_pts(at[i], at[(i + 1) % 4]))
  }
  let less = d.set_sketch(sketch, bare)
  let (groups, missing) = shown(less)
  assert_eq(missing.length(), 2)
  assert_eq(groups.length(), 3)
  let d = d.remove_fill(second)
  assert_eq(d.fills().map(f => f.id), [fill])
  let d = d.remove_sketch(sketch)
  assert_true(d.sketches().is_empty() && d.fills().is_empty())
}

///|
/// A drawing read again from what it stores.
fn Drawing::parse_record(d : Drawing) -> Drawing raise {
  Drawing::read(d.to_json())
}

///|
test "a moved outline takes its fill with it" {
  let ids = IdSource::seeded(12UL)
  let d = Drawing::new("D", a_sheet("a4"), None, Third, [], ids)
  let (d, sketch) = d.add_sketch(d.sheets[0].id, plate_sketch(), ids)
  let (outlines, _) = d.fill_outlines(sketch)
  guard! outlines.iter().find_first(o => o.holes.is_empty()) is Some(hole)
  let (d, _) = d.add_fill(sketch, hole, Solid, ids)
  let moved = d.sketches()[0].sketch.copy()
  for i, p in moved.points {
    if i > 0 {
      moved.points[i] = { ..p, pos: p.pos + vec2(3.0, 0.0), }
    }
  }
  let d = d.set_sketch(sketch, moved)
  guard! d.sheet_fills() is [one]
  let box = one.last.outer.segs.fold(init=Aabb2::from_iter(Iter::empty()), (
    b,
    s,
  ) => b.union(s.bounds()))
  assert_true((box.min.x - 33.0).abs() < 1.0e-9)
}

///|
test "patterns of a PAT file" {
  let text = "\u{feff}; made up\r\n*BRICK, Bricks, laid\r\n0, 0,0, 0,.25\r\n90, 0,0, .25,.25, .25,-.25 ; upright\r\n\r\n*dots\n45,0,0,0,1,0,-1\n\n"
  let made = read_pat(text, Inches, 2.0)
  assert_eq(made.map(p => (p.name, p.description, p.families.length())), [
    ("BRICK", "Bricks, laid", 2),
    ("dots", "", 1),
  ])
  let up = made[0].families[1]
  assert_eq((up.angle, up.delta_x, up.delta_y), (PI / 2.0, 12.7, 12.7))
  assert_eq(up.dashes, [12.7, -12.7])
  let bad : Array[(String, String)] = [
    ("", "PAT line 1: no pattern definitions"),
    ("0,0,0,0,1\n\n", "PAT line 1: family appears before a pattern header"),
    ("*A\n0,0,0,0,1\n", "PAT line 3: missing final blank line"),
    ("*A\n0,0,0,0\n\n", "PAT line 2: missing delta y field"),
    ("*A\n0,0,0,0,0\n\n", "PAT line 2: hatch pattern: perpendicular spacing"),
    ("*A\n0,0,0,0,1,0,0\n\n", "PAT line 2: hatch pattern: a nonempty dash"),
    ("*A\n0,0,0,0,1,1,1,1,1,1,1,1\n\n", "PAT line 2: more than 6 dash entries"),
    ("*A\n0,0,0,0,1e-400\n\n", "PAT line 2: delta y number underflows to zero"),
    ("*A\n0,0,0,0,nan\n\n", "PAT line 2: invalid delta y number"),
    ("*A\n0,0,0,0,1e999\n\n", "PAT line 2: delta y must be finite"),
    ("*A\n\n", "PAT line 1: hatch pattern: a pattern needs 1 to 64 families"),
    ("*A b\n0,0,0,0,1\n\n", "PAT line 1: hatch pattern: name must start"),
    ("*A\r0,0,0,0,1\n\n", "PAT line 1: control character or bare CR"),
    ("*" + "A".repeat(80) + "\n", "PAT line 1: physical line exceeds"),
  ]
  for one in bad {
    let (text, why) = one
    let said = try {
      ignore(read_pat(text, Millimetres, 1.0))
      "nothing"
    } catch {
      e => e.message()
    }
    assert_true(said.has_prefix(why), msg="\{why}: \{said}")
  }
  assert_true(fails(() => read_pat(text, Inches, 0.0)))
  assert_true(fails(() => read_pat(text, Inches, @double.infinity)))
}

///|
test "a pattern is refused in an outline of free curves, as SolidCraft does" {
  let ids = IdSource::seeded(12UL)
  let d = Drawing::new("D", a_sheet("a4"), None, Third, [], ids)
  let sk = @sketch.Sketch::new()
  let c = sk.add_point(vec2(100.0, 100.0))
  ignore(sk.add_curve(Ellipse(c~, m=sk.add_point(vec2(120.0, 100.0)), r=8.0)))
  let (d, sketch) = d.add_sketch(d.sheets[0].id, sk, ids)
  guard! d.fill_outlines(sketch).0 is [oval]
  let (d, crossed) = d.add_pattern(CrossHatch, ids)
  assert_true(
    refused_as("free-form hatch boundary", () => {
      ignore(d.add_fill(sketch, oval, Pattern(crossed, pen=0.25), ids))
    }),
  )
  let (d, fill) = d.add_fill(sketch, oval, Solid, ids)
  assert_true(
    refused_as("free-form hatch boundary", () => {
      ignore(d.set_fill(fill, look=Pattern(crossed, pen=0.25)))
    }),
  )
}
