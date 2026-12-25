// Sheet tables and revision tags. The cases and numbers are those of crates/geom/src/table_tests.rs,
// crates/engine/src/drawing_table_paper_tests.rs and crates/engine/src/drawing_revision_paper_tests.rs.

///|
/// Every character 0.6 cap heights wide: 1.5 mm at 2.5 mm text.
fn fixed_width(text : String, cap : Double) -> Double {
  text.iter().count().to_double() * 0.6 * cap
}

///|
fn a_column(name : String, heading : String, align : TextAlign) -> Column {
  {
    name,
    heading,
    content: [Field(Row, name)],
    width: None,
    align,
    printed: true,
  }
}

///|
fn a_table() -> Table {
  {
    columns: [
      a_column("item", "Item", Center),
      a_column("part_number", "Part number", Left),
      a_column("quantity", "Qty", Right),
    ],
    heading_below: false,
    row_height: 7.0,
    cap: 2.5,
    outline_line: 0.7,
    cell_line: 0.35,
    filter: { only: None, ballooned: None, text: [], },
    overrides: [],
  }
}

///|
fn a_row(
  key : String,
  assembly : Bool,
  purchased : Bool,
  item : String,
  number : String,
  quantity : String,
) -> TableRow {
  {
    key,
    assembly,
    purchased,
    fields: Map([
      ("item", item),
      ("part_number", number),
      ("quantity", quantity),
    ]),
  }
}

///|
fn some_rows() -> Array[TableRow] {
  [
    a_row("plate", false, false, "1", "PL-100", "3"),
    a_row("pin", false, true, "2", "PN-040", "2"),
    a_row("frame", true, false, "3", "FR-1", "1"),
  ]
}

///|
fn laid(table : Table, rows? : Array[TableRow]) -> TableLayout raise {
  table.layout(rows.unwrap_or(some_rows()), vec2(400.0, 280.0), fixed_width)
}

///|
fn words_in(cell : TableCell) -> Array[String] {
  cell.lines.map(line => line.1)
}

///|
fn keys_in(layout : TableLayout) -> Array[String] {
  layout.rows.map(row => row.key.unwrap_or(""))
}

///|
fn assert_box(
  b : Aabb2,
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
) -> Unit raise {
  let off = [b.min.x - x0, b.min.y - y0, b.max.x - x1, b.max.y - y1]
  if off.iter().any(d => !(d.abs() < 1.0e-9)) {
    fail("box off by \{off.map(d => d.to_string()).join(" ")}")
  }
}

///|
fn assert_place(p : Vec2, x : Double, y : Double) -> Unit raise {
  if !(p.dist(vec2(x, y)) < 1.0e-9) {
    fail("(\{p.x}, \{p.y}) isn't (\{x}, \{y})")
  }
}

///|
test "columns as wide as their text, the heading at the top" {
  let layout = laid(a_table())
  assert_box(layout.outline, 365.6, 252.0, 400.0, 280.0)
  assert_box(layout.heading.rect, 365.6, 273.0, 400.0, 280.0)
  assert_eq(keys_in(layout), ["plate", "pin", "frame"])
  for k, row in layout.rows {
    let y0 = 266.0 - 7.0 * k.to_double()
    let mut x = 365.6
    for i, w in [8.525, 18.85, 7.025] {
      assert_box(row.cells[i].rect, x, y0, x + w, y0 + 7.0)
      x += w
    }
  }
  assert_eq(words_in(layout.rows[0].cells[0]), ["1"])
  assert_place(layout.rows[0].cells[0].lines[0].0, 369.95, 268.25)
  assert_place(
    layout.rows[2].cells[2].lines[0].0,
    398.65,
    (253.35 + 257.825) / 2.0 - 1.25,
  )
  assert_place(
    layout.heading.cells[1].lines[0].0,
    375.3,
    (274.175 + 278.65) / 2.0 - 1.25,
  )
}

///|
test "with the heading at the bottom the rows run up from it" {
  let table = { ..a_table(), heading_below: true, }
  let layout = table.layout(some_rows(), vec2(400.0, 10.0), fixed_width)
  assert_box(layout.outline, 365.6, 10.0, 400.0, 38.0)
  assert_box(layout.heading.rect, 365.6, 10.0, 400.0, 17.0)
  assert_eq(layout.rows.map(row => row.rect.min.y), [17.0, 24.0, 31.0])
  assert_place(
    layout.heading.cells[1].lines[0].0,
    375.3,
    (11.35 + 15.825) / 2.0 - 1.25,
  )
  let across = layout
    .strokes()
    .filter_map(item => {
      guard item is Stroke(path=[Line(a~, b~)], ..) && a.y == b.y else {
        return None
      }
      Some(a.y)
    })
  assert_eq(across, [31.0, 24.0, 17.0])
}

///|
test "a set width breaks between words and grows the row" {
  let table = a_table()
  table.columns.insert(2, {
    ..a_column("description", "Description", Left),
    width: Some(20.0),
  })
  let rows = some_rows()
  rows[0].fields["description"] = "Plate, 3 mm   thick steel"
  rows[1].fields["description"] = "Supercalifragilistic pin"
  rows[2].fields["description"] = "Frame\nwelded"
  let layout = laid(table, rows~)
  let plate = layout.rows[0].cells[2]
  assert_eq(words_in(plate), ["Plate, 3 mm", "thick steel"])
  let pitch = 2.5 * LINE_PITCH
  let rect = layout.rows[0].rect
  assert_true((rect.max.y - rect.min.y - (2.5 + pitch + 2.35)).abs() < 1.0e-9)
  let top = rect.max.y - 0.175 - 1.0
  assert_true((plate.lines[0].0.y - (top - 2.5)).abs() < 1.0e-9)
  assert_true((plate.lines[1].0.y - (top - 2.5 - pitch)).abs() < 1.0e-9)
  let pin = layout.rows[1].cells[2]
  assert_eq(words_in(pin), ["Supercalifragilistic", "pin"])
  assert_true(pin.too_wide)
  assert_eq(words_in(layout.rows[2].cells[2]), ["Frame", "welded"])
  assert_false(layout.rows[2].cells[2].too_wide)
  table.columns[2] = { ..table.columns[2], width: None, }
  let cell = laid(table, rows~).rows[0].cells[2]
  assert_eq(words_in(cell), ["Plate, 3 mm   thick steel"])
  assert_true(
    (cell.rect.max.x - cell.rect.min.x - (25.0 * 1.5 + 2.35)).abs() < 1.0e-9,
  )
}

///|
test "an override shows its text, and a missing field nothing" {
  let table = {
    ..a_table(),
    overrides: [
      { row: "plate", column: "part_number", text: "PL-100-A", },
      { row: "pin", column: "quantity", text: "", },
      { row: "gone", column: "quantity", text: "9", },
    ],
  }
  let rows = some_rows()
  rows[2].fields.remove("quantity")
  let layout = laid(table, rows~)
  let plate = layout.rows[0].cells[1]
  assert_eq((words_in(plate), plate.replaced), (["PL-100-A"], Some("PL-100")))
  let pin = layout.rows[1].cells[2]
  assert_eq((words_in(pin), pin.replaced), ([], Some("2")))
  let frame = layout.rows[2].cells[2]
  assert_eq((words_in(frame), frame.replaced), ([], None))
  table.columns[0].content.insert(0, Words("#"))
  assert_eq(words_in(laid(table, rows~).rows[1].cells[0]), ["#2"])
}

///|
test "filters hide rows and change none" {
  let keys = (filter : RowFilter) => keys_in(laid({ ..a_table(), filter, }))
  let none : RowFilter = { only: None, ballooned: None, text: [], }
  assert_eq(keys({ ..none, only: Some(Parts), }), ["plate", "pin"])
  assert_eq(keys({ ..none, only: Some(Assemblies), }), ["frame"])
  assert_eq(keys({ ..none, only: Some(Purchased), }), ["pin"])
  assert_eq(keys({ ..none, text: [("part_number", "pl-")], }), ["plate"])
  assert_eq(keys({ ..none, text: [("part_number", "nothing")], }), [])
  assert_eq(keys({ ..none, only: Some(Parts), text: [("quantity", "2")], }), [
    "pin",
  ])
  assert_eq(keys({ ..none, ballooned: Some(OnSheet), }), [])
  let rows = some_rows()
  for i, count in ["0", "2", "x"] {
    rows[i].fields[BALLOONED] = count
  }
  let table = { ..a_table(), filter: { ..none, ballooned: Some(InDrawing), }, }
  assert_eq(keys_in(laid(table, rows~)), ["pin"])
}

///|
test "a column that isn't printed is left off, and filters read it" {
  let table = a_table()
  table.columns.insert(1, { ..a_column("note", "Note", Left), printed: false, })
  let rows = some_rows()
  rows.each(row => row.fields["note"] = "a long note")
  assert_box(laid(table, rows~).outline, 365.6, 252.0, 400.0, 280.0)
  table.filter.text.push(("note", "NOTE"))
  table.overrides.push({ row: "pin", column: "note", text: "kept", })
  assert_eq(keys_in(laid(table, rows~)), ["plate", "frame"])
}

///|
test "each line of a table is drawn once" {
  let strokes = laid(a_table()).strokes()
  assert_eq(strokes.length(), 6)
  guard strokes[0] is Stroke(path~, closed=true, width=0.7, ..) else {
    fail("the outline comes first")
  }
  assert_eq(path.length(), 4)
  let one = { ..a_table(), columns: [a_column("item", "Item", Center)], }
  let layout = laid(one, rows=[some_rows()[0]])
  assert_box(layout.outline, 391.3, 266.0, 400.0, 280.0)
  assert_eq(layout.strokes().length(), 2)
}

///|
fn why_not(run : () -> Unit raise DrawingError) -> String {
  try run() catch {
    e => e.message()
  } noraise {
    _ => "nothing"
  }
}

///|
test "tables out of their rules are refused" {
  let refused = (table : Table, why : String) => {
    assert_eq(why_not(() => ignore(table.check())), "table: \{why}")
  }
  let t = a_table()
  let first = (column : Column) => {
    ..t,
    columns: [column, t.columns[1], t.columns[2]],
  }
  refused({ ..t, columns: [], }, "a table has 1 to 64 columns")
  refused(
    first({ ..t.columns[0], name: "quantity", }),
    "no two columns have the same name",
  )
  for
    name in ["", "Item", "1st", "part-number", "part number", "_item", "ïtem"] {
    refused(
      first({ ..t.columns[0], name, }),
      "a column's name is snake case and at most 64 characters",
    )
  }
  refused(
    first({ ..t.columns[0], heading: "Item\nnumber", }),
    "a label is one line of at most 4096 bytes",
  )
  refused(
    first({ ..t.columns[0], content: [Field(Component, "name")], }),
    "a table's cells read their row",
  )
  refused(
    first({ ..t.columns[0], content: [Field(Row, BALLOONED)], }),
    "the ballooned column is for the editor only: it isn't printed",
  )
  for height in [0.0, -7.0, 1000.001, @double.not_a_number, @double.infinity] {
    refused(
      { ..t, row_height: height, },
      "a row's height is above 0 and at most 1000 mm",
    )
  }
  for cap in [0.0, -2.5, 7.000001, @double.not_a_number] {
    refused(
      { ..t, cap, },
      "the text's cap height is above 0 and at most a row's height",
    )
  }
  for line in [0.0, -0.35, 10.000001, @double.not_a_number] {
    refused(
      { ..t, outline_line: line, },
      "a table's lines are above 0 and at most 10 mm wide",
    )
  }
  for width in [2.7, 0.0, 5000.001, @double.not_a_number] {
    refused(
      first({ ..t.columns[0], width: Some(width), }),
      "a column's width leaves room for its text and is at most 5000 mm",
    )
  }
  let o : CellOverride = { row: "plate", column: "item", text: "x", }
  refused(
    { ..t, overrides: [{ ..o, column: "colour", }], },
    "an override names a column",
  )
  refused({ ..t, overrides: [o, o], }, "no two overrides are for one cell")
  let big = "x".repeat(4096)
  refused(
    {
      ..t,
      overrides: Array::makei(257, i => {
        row: "\{i}",
        column: "item",
        text: big,
      }),
    },
    "a table holds at most 1 MiB of text",
  )
  let row = some_rows()[0]
  assert_eq(
    why_not(() => ignore(t.layout([row, row], vec2(0.0, 0.0), fixed_width))),
    "table: no two rows have the same key",
  )
  assert_eq(
    why_not(() => {
      ignore(t.layout(some_rows(), vec2(0.0, -99990.0), fixed_width))
    }),
    "table: a table lies within the paper's coordinates",
  )
  assert_eq(
    why_not(() => {
      ignore(
        t.layout(some_rows(), vec2(0.0, 0.0), (_, _) => @double.not_a_number),
      )
    }),
    "table: a measured text is finite and at least 0 mm wide",
  )
}

///|
test "a table's place gives the right end of its heading's edge" {
  let space : Aabb2 = { min: vec2(10.0, 10.0), max: vec2(410.0, 287.0), }
  let none = vec2(0.0, 0.0)
  for
    one in (
      [
        (Corner(right=true, top=true, none), 410.0, 287.0),
        (Corner(right=false, top=true, none), 110.0, 287.0),
        (Corner(right=true, top=false, none), 410.0, 60.0),
        (Corner(right=false, top=false, none), 110.0, 60.0),
        (Corner(right=true, top=true, vec2(-5.0, -7.0)), 405.0, 280.0),
        (At(vec2(20.0, 200.0)), 120.0, 200.0),
      ] : Array[(TablePlace, Double, Double)]) {
    let (place, x, y) = one
    let size = vec2(100.0, 50.0)
    assert_place(place.corner_of(false, size, space), x, y)
    assert_place(place.corner_of(true, size, space), x, y - 50.0)
  }
}

///|
fn a_tag(at : Vec2, size : Double, shows : String) -> RevisionTag {
  { id: 7UL, sheet: 9UL, at, size, shows, }
}

///|
/// The corners of a tag's triangle, and its text's box, by the test font's widths.
fn tag_parts(tag : RevisionTag) -> (Array[Vec2], (Vec2, Vec2)?, String?) raise {
  let (items, why) = tag.items(0.25, test_letters())
  guard items[0] is Stroke(path~, closed=true, width=0.25, ..) else {
    fail("a tag starts with its outline")
  }
  let corners = path.map(seg => seg.start())
  let text = match runs_of(items) {
    [run] =>
      Some(
        (run.origin, run.origin + vec2(run.reach(), run.reach() / 6.0 * 7.0)),
      )
    _ => None
  }
  (corners, text, why)
}

///|
test "a tag is a triangle standing round its place" {
  let (corners, text, why) = tag_parts(a_tag(vec2(100.0, 50.0), 10.0, "a"))
  let r3 = 3.0.sqrt()
  assert_eq(why, None)
  assert_place(corners[0], 100.0, 50.0 + 10.0 / r3)
  assert_place(corners[1], 95.0, 50.0 - 5.0 / r3)
  assert_place(corners[2], 105.0, 50.0 - 5.0 / r3)
  guard text is Some((low, high)) else { fail("it has a text") }
  assert_true(((low.x + high.x) / 2.0 - 100.0).abs() < 1.0e-9)
  assert_true(low.y >= corners[1].y + GAP_MM - 1.0e-9)
  // A large one keeps the usual letters, in its middle.
  let (_, text, _) = tag_parts(a_tag(vec2(200.0, 100.0), 40.0, "a"))
  guard text is Some((low, high)) else { fail("it has a text") }
  assert_true((high.y - low.y - TEXT_MM).abs() < 1.0e-9)
  assert_place((low + high).scale(0.5), 200.0, 100.0)
}

///|
test "a tag too small for its text says the side it needs" {
  let (corners, text, why) = tag_parts(a_tag(vec2(50.0, 50.0), 1.0, "a"))
  assert_eq(corners.length(), 3)
  assert_true(text is None)
  // 0.5 (1 + √3 · 6/7 / 2) + 3 high: 4.471... wide.
  assert_eq(
    why,
    Some(
      "its side is too short for its text: it needs a side of at least 4.5 mm",
    ),
  )
  let (_, text, why) = tag_parts(a_tag(vec2(50.0, 50.0), 4.5, "a"))
  assert_true(text is Some(_) && why is None)
}
