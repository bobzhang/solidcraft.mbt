// Ported from crates/geom/src/drawing_sheet_tests.rs and the tests of ids.rs.

///|
fn a_sheet(name : String, portrait~ : Bool = false) -> Paper {
  { size: Standard(name), portrait, }
}

///|
fn rect(x0 : Double, y0 : Double, x1 : Double, y1 : Double) -> @geom.Aabb2 {
  { min: vec2(x0, y0), max: vec2(x1, y1), }
}

///|
fn lengths_are(fields : Array[Field], wanted : Array[Double]) -> Bool {
  fields.length() == wanted.length() &&
  fields
  .iter()
  .zip(wanted.iter())
  .all(p => (p.0.to - p.0.from - p.1).abs() < 1.0e-9)
}

///|
fn labels(fields : Array[Field]) -> String {
  fields.map(f => f.label).join("")
}

///|
fn[T] fails(f : () -> T raise) -> Bool {
  try f() catch {
    _ => true
  } noraise {
    _ => false
  }
}

///|
let full_iso_5457 : BorderProfile = {
  ..BorderProfile::iso(),
  filing_margin: true,
  centring_mark: Some(10.0),
  centring_from_grid: true,
  trimming_mark: Some((10.0, 5.0)),
}

///|
test "an id is written as 13 digits and read back" {
  for
    pair in [
      (1UL, "0000000000001"),
      (31UL, "000000000000z"),
      (32UL, "0000000000010"),
      (1UL << 60, "1000000000000"),
      (0xffff_ffff_ffff_ffffUL, "fzzzzzzzzzzzz"),
      (0xe220_a839_7b1d_cdafUL, "e485875xhvkdf"),
    ] {
    assert_eq(encode_id(pair.0), pair.1)
    assert_eq(decode_id(pair.1), Some(pair.0))
  }
  // The first number of splitmix64 for seed 0.
  assert_eq(IdSource::seeded(0).next(Set([])), 0xe220_a839_7b1d_cdafUL)
  for
    text in [
      "", "000000000001", "00000000000001", "0000000000000", "g000000000000", "zzzzzzzzzzzzz",
      "Fzzzzzzzzzzzz", "000000000000A", "000000000000i", "000000000000l", "000000000000o",
      "000000000000u", "00000000000é", "000000000000-", " 000000000001", "000000000001\n",
    ] {
    assert_eq(decode_id(text), None)
  }
}

///|
test "landscape and portrait turn every size, and a custom one's sides come in any order" {
  assert_eq(a_sheet("a3").size_mm(), vec2(420.0, 297.0))
  assert_eq(a_sheet("a3", portrait=true).size_mm(), vec2(297.0, 420.0))
  assert_eq(a_sheet("arch_e1").size_mm(), vec2(1066.8, 762.0))
  for sides in [(500.0, 700.0), (700.0, 500.0)] {
    assert_eq(
      ({ size: Custom(sides.0, sides.1), portrait: true, } : Paper).size_mm(),
      vec2(500.0, 700.0),
    )
  }
  assert_true(fails(() => a_sheet("iso-a3").size_mm()))
  for
    sides in [
      (0.0, 100.0),
      (-1.0, 100.0),
      (@double.not_a_number, 100.0),
      (100.0, @double.infinity),
      (5000.000001, 100.0),
    ] {
    assert_true(
      fails(() => {
        ({ size: Custom(sides.0, sides.1), portrait: false, } : Paper).size_mm()
      }),
    )
  }
}

///|
test "A3 landscape has a 400 by 277 drawing border and 8 by 6 fields" {
  let layout = BorderProfile::iso().layout(a_sheet("a3"))
  assert_eq(layout.size, vec2(420.0, 297.0))
  assert_eq(layout.drawing_border, rect(10.0, 10.0, 410.0, 287.0))
  assert_eq(layout.line, 0.7)
  assert_true(lengths_are(layout.columns, Array::make(8, 50.0)))
  assert_eq(labels(layout.columns), "12345678")
  assert_true(lengths_are(layout.rows, [38.5, 50.0, 50.0, 50.0, 50.0, 38.5]))
  assert_eq(labels(layout.rows), "ABCDEF")
  assert_eq((layout.rows[0].from, layout.rows[0].to), (248.5, 287.0))
  assert_eq((layout.rows[5].from, layout.rows[5].to), (10.0, 48.5))
  assert_eq(layout.grid_border, rect(5.0, 5.0, 415.0, 292.0))
  assert_eq(layout.centring_marks, [
    (vec2(210.0, 0.0), vec2(210.0, 10.0)),
    (vec2(210.0, 297.0), vec2(210.0, 287.0)),
    (vec2(0.0, 148.5), vec2(10.0, 148.5)),
    (vec2(420.0, 148.5), vec2(410.0, 148.5)),
  ])
  assert_true(layout.trimming_marks.is_empty())
}

///|
test "ISO 5457's full border has its filing margin and every mark" {
  let layout = full_iso_5457.layout(a_sheet("a3"))
  assert_eq(layout.drawing_border, rect(20.0, 10.0, 410.0, 287.0))
  assert_true(
    lengths_are(layout.columns, [40.0, 50.0, 50.0, 50.0, 50.0, 50.0, 50.0, 50.0]),
  )
  assert_eq(layout.grid_border, rect(15.0, 5.0, 415.0, 292.0))
  assert_eq(layout.centring_marks, [
    (vec2(210.0, 5.0), vec2(210.0, 20.0)),
    (vec2(210.0, 292.0), vec2(210.0, 277.0)),
    (vec2(15.0, 148.5), vec2(30.0, 148.5)),
    (vec2(415.0, 148.5), vec2(400.0, 148.5)),
  ])
  assert_eq(layout.trimming_marks, [
    rect(0.0, 0.0, 10.0, 5.0),
    rect(0.0, 0.0, 5.0, 10.0),
    rect(410.0, 0.0, 420.0, 5.0),
    rect(415.0, 0.0, 420.0, 10.0),
    rect(0.0, 292.0, 10.0, 297.0),
    rect(0.0, 287.0, 5.0, 297.0),
    rect(410.0, 292.0, 420.0, 297.0),
    rect(415.0, 287.0, 420.0, 297.0),
  ])
}

///|
test "the ISO rule gives the standard field counts for A0 to A4 either way" {
  for profile in [BorderProfile::iso(), full_iso_5457] {
    for
      row in [
        ("a0", 24, 16),
        ("a1", 16, 12),
        ("a2", 12, 8),
        ("a3", 8, 6),
        ("a4", 6, 4),
      ] {
      let across = profile.layout(a_sheet(row.0))
      let upright = profile.layout(a_sheet(row.0, portrait=true))
      assert_eq((across.columns.length(), across.rows.length()), (row.1, row.2))
      assert_eq(
        (upright.columns.length(), upright.rows.length()),
        (row.2, row.1),
      )
      let all : Sides = { top: true, bottom: true, left: true, right: true, }
      let top_right : Sides = { ..all, bottom: false, left: false, }
      assert_eq(across.label_sides, if row.0 == "a4" { top_right } else { all })
    }
  }
  assert_eq(
    labels(BorderProfile::iso().layout(a_sheet("a0")).rows),
    "ABCDEFGHJKLMNPQR",
  )
}

///|
test "letters go on past Z" {
  for
    row in [
      (0, "A"),
      (23, "Z"),
      (24, "AA"),
      (25, "AB"),
      (24 + 24 * 24 - 1, "ZZ"),
      (24 + 24 * 24, "AAA"),
    ] {
    assert_eq(letters(row.0, "ABCDEFGHJKLMNPQRSTUVWXYZ"), row.1)
  }
  assert_eq([8, 25, 26].map(i => letters(i, "ABCDEFGHIJKLMNOPQRSTUVWXYZ")), [
    "I", "Z", "AA",
  ])
  assert_eq(
    Array::makei(23, i => view_letter(i)).join(""),
    "ABCDEFGHJKLMNPRSTUVWXYZ",
  )
  assert_eq(view_letter(23), "AA")
  assert_eq(view_letter(23 + 23 * 23), "AAA")
}

///|
test "hostile border profiles are refused" {
  let iso = BorderProfile::iso()
  let nan = @double.not_a_number
  for
    profile in [
      { ..iso, margins: (-1.0, 10.0, 10.0, 10.0), },
      { ..iso, margins: (nan, 10.0, 10.0, 10.0), },
      { ..iso, margins: (20.0, 10.0, 5000.1, 10.0), },
      { ..iso, margins: (nan, 10.0, 10.0, 10.0), filing_margin: true, },
      { ..iso, line: 0.0, },
      { ..iso, line: 10.000001, },
      { ..iso, grid: FromCentre(0.999), },
      { ..iso, grid: FromCentre(1000.1), },
      { ..iso, grid: FromCentre(nan), },
      { ..iso, grid: Equal(0, 6), },
      { ..iso, grid: Equal(201, 1), },
      { ..iso, grid_border: -0.1, },
      { ..iso, grid_border: 10.000001, },
      { ..iso, grid_border: 1.0e-9, },
      { ..iso, grid_border: 0.999999, },
      { ..iso, margins: (20.0, 10.0, 10.0, 4.0), },
      { ..iso, centring_mark: Some(-0.000001), },
      { ..iso, centring_mark: Some(@double.infinity), },
    ] {
    assert_true(fails(() => profile.layout(a_sheet("a3"))))
  }
}
