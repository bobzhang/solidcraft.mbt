// Ported from the tests of drawing.table.edit in crates/engine/src/cmd/drawing_table_tests.rs.

///|
test "a table's columns, rows and corner are changed" {
  let (model, bodies) = bodies_of(plates_and_pin())
  let ids = IdSource::seeded(5UL)
  let letters = Some(test_letters())
  let subject = Subject::of(model)
  let subject : () -> Result[Subject, DrawingError] = () => Ok(subject)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let sheet = d.sheets[0].id
  let (d, list) = d.add_parts_list(
    sheet,
    ListLook::usual(),
    subject,
    letters,
    ids,
  )
  let show = (d : Drawing) => {
    let picture = d.picture(sheet, () => Ok(bodies), subject, letters)
    guard! picture.tables is [table]
    let words = picture.scene.groups
      .filter(g => g.object == list)
      .fold(init=[], (all, g) => [..all, ..runs_of(g.items).map(r => r.text)])
    (table, words)
  }
  let none = TableChanges::none()
  let columns = d.table_columns(list)
  assert_true(columns.length() >= 6 && !columns[columns.length() - 1].printed)
  // The same columns again change nothing.
  let same = d.change_table(list, { ..none, columns: Some(columns), })
  assert_eq(same.stored("tables"), d.stored("tables"))
  let named = columns.filter(c => c.name == "name" || !c.printed)
  let two = [
    {
      name: "number",
      heading: "NO.",
      shows: [Say("P-"), Value("item")],
      width_mm: Some(30.0),
      align: Center,
      printed: true,
    },
    ..named,
  ]
  let next = d.change_table(list, {
    ..none,
    columns: Some(two),
    heading_below: Some(true),
    row_height_mm: Some(9.0),
    cap_mm: Some(2.5),
    corner: Some((BottomLeft, vec2(10.0, 5.0))),
  })
  assert_eq(next.table_columns(list), two)
  let (table, words) = show(next)
  assert_true(words.contains("P-1") && words.contains("NO."))
  assert_false(words.contains("DESCRIPTION"))
  let space = next.room(next.sheets[0]).space
  assert_true(
    table.box.min.dist(space.min + vec2(10.0, 5.0)) < 1.0e-9 &&
    (table.box.max.y - table.box.min.y - 27.0).abs() < 1.0e-9,
  )
  let rows = (changes : TableChanges) => {
    show(next.change_table(list, changes)).0.rows.length()
  }
  assert_eq(rows({ ..none, contains: Some([("name", "pin")]), }), 1)
  assert_eq(rows({ ..none, rows: Some(OnlyAssemblies), }), 0)
  assert_eq(rows({ ..none, ballooned: Some(BalloonOnSheet), }), 0)
  assert_eq(rows({ ..none, ballooned: Some(AnyRow), }), 2)
  let refused = (changes : TableChanges, why : String) => {
    assert_true(refused_as(why, () => ignore(next.change_table(list, changes))))
  }
  refused({ ..none, columns: Some([]), }, "1 to 64 columns")
  refused({ ..none, columns: Some([two[0], two[0]]), }, "the same name")
  refused(
    { ..none, columns: Some([{ ..two[0], width_mm: Some(0.5), }]), },
    "leaves room for its text",
  )
  refused(
    {
      ..none,
      columns: Some([{ ..two[0], width_mm: Some(@double.not_a_number), }]),
    },
    "leaves room for its text",
  )
  refused({ ..none, contains: Some([("mass", "1")]), }, "names a column")
  refused({ ..none, cap_mm: Some(9.5), }, "at most a row's height")
  refused({ ..none, row_height_mm: Some(@double.infinity), }, "a row's height")
  refused({ ..none, sheet: Some(7UL), }, "sheet")
}
