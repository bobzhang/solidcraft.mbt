// Ported from crates/engine/src/cmd/drawing_sheet_tests.rs.

///|
test "a sheet's settings are changed and taken away again" {
  let (_, bodies) = bodies_of(drilled_box)
  let ids = IdSource::seeded(3UL)
  let d = Drawing::new(
    "D",
    a_sheet("a3"),
    Some(BorderProfile::iso()),
    Third,
    [],
    ids,
    title_block=true,
  )
  let id = d.sheets[0].id
  let none = SheetChanges::none()
  let (d, lost) = d.change_sheet(id, {
    ..none,
    name: Some("Plate"),
    paper: Some(a_sheet("a2")),
    typed: [("title", Some("Cover")), ("document_type", None)],
    dpi: Some(150.0),
    scale: Some(Some(Scale::parse("1:2"))),
    line_group: Some(Some(Mm0_7)),
    terminator: Some(Some(Oblique)),
    unprinted: Some(true),
    margins: (None, Some(12.0), None, None),
    filing_margin: Some(true),
  })
  assert_eq(lost, [])
  let (d, view) = d.add_base(id, Top, None, ViewSettings::none(), bodies, ids)
  let sheet = Drawing::read(d.to_json()).sheets[0]
  assert_eq((sheet.name, sheet.dpi), ("Plate", 150.0))
  assert_eq(sheet.paper, a_sheet("a2"))
  assert_eq(sheet.overrides.get("title"), Some("Cover"))
  assert_true(sheet.overrides.get("document_type") is None)
  assert_true(sheet.line_group is Some(Mm0_7))
  assert_true(d.sheet_ends(id) is Oblique)
  assert_eq("\{d.resolve(view).scale}", "1:2")
  guard! sheet.border is Some(border)
  assert_true(border.filing_margin && border.margins.1 == 12.0)
  // A view that followed the sheet's scale keeps it.
  let (next, lost) = d.change_sheet(id, {
    ..none,
    title_block: Some(Compact),
    scale: Some(None),
    line_group: Some(None),
    terminator: Some(None),
  })
  assert_eq("\{next.resolve(view).scale}", "1:2")
  assert_true(next.sheets[0].scale is None)
  assert_true(next.sheet_ends(id) is FilledArrow)
  assert_eq(lost, [])
  guard! next.sheets[0].title_block is Some(block)
  assert_eq(block.cells.length(), 12)
  let (bare, lost) = next.change_sheet(id, {
    ..none,
    title_block: Some(NoBlock),
  })
  assert_eq(lost, ["general_tolerances", "title"])
  assert_true(bare.sheets[0].overrides.is_empty())
}

///|
test "a sheet's settings out of their limits are refused" {
  let ids = IdSource::seeded(3UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let id = d.sheets[0].id
  let none = SheetChanges::none()
  let refused = (changes : SheetChanges, why : String) => {
    assert_true(refused_as(why, () => ignore(d.change_sheet(id, changes))))
  }
  refused({ ..none, name: Some("  "), }, "name is 1 to")
  refused({ ..none, dpi: Some(24.0), }, "25 to 2400 dpi")
  refused({ ..none, dpi: Some(@double.not_a_number), }, "25 to 2400 dpi")
  refused(
    { ..none, typed: [("title", Some("x"))], },
    "has no text cell `title` to override",
  )
  refused({ ..none, filing_margin: Some(true), }, "no drawing border to change")
  refused({ ..none, paper: Some(a_sheet("a99")), }, "")
  // A block stands on a border.
  refused({ ..none, title_block: Some(BuiltIn), }, "border")
  assert_true(
    refused_as("no sheet", () => ignore(d.change_sheet(id + 1UL, none))),
  )
}
