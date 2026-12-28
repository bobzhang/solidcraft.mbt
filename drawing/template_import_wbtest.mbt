// Ported from crates/engine/src/cmd/drawing_template_import_tests.rs.

///|
/// A page of 297 x 210 mm with a frame, two lines, a circle and three texts, and `more`.
fn a_format(more : String) -> Bytes {
  let page =
    #|<?xml version="1.0" encoding="UTF-8"?>
    #|<svg xmlns="http://www.w3.org/2000/svg" xmlns:freecad="https://www.freecad.org/wiki/index.php?title=Svg_Namespace" width="297mm" height="210mm" viewBox="0 0 297 210">
    #|<rect x="10" y="10" width="277" height="190" fill="none" stroke="black"/>
    #|<line x1="187" y1="170" x2="287" y2="170" stroke="black"/>
    #|<line x1="187" y1="170" x2="187" y2="200" stroke="black"/>
    #|<circle cx="20" cy="20" r="3"/>
    #|<text x="190" y="178" font-size="5">ACME LTD</text>
    #|<text x="190" y="188" font-size="5" freecad:editable="title"><tspan>Bracket</tspan></text>
    #|<text x="240" y="196" font-size="3.5" data-field="drawing_number">D-0001</text>
  @utf8.encode(page + more + "</svg>")
}

///|
test "a sheet format becomes a template" {
  let more =
    #|<text x="20" y="196" font-size="5" data-field="Project">J-17</text>
    #|<text x="20" y="186" font-size="5" data-field="Customer">ANY</text>
    #|<text x="20" y="100" font-size="5" transform="rotate(-90 20 100)">UP</text>
  let made = import_template(a_format(more), "acme-a4")
  assert_eq(made.paper, { size: Standard("a4"), portrait: false, })
  assert_eq((made.curves, made.texts), (7, 5))
  assert_eq(made.fields, [
    { name: "title", text: "Bracket", cell: Some("title"), property: None, },
    {
      name: "drawing_number",
      text: "D-0001",
      cell: Some("identification_number"),
      property: None,
    },
    { name: "Project", text: "J-17", cell: None, property: Some("project"), },
    { name: "Customer", text: "ANY", cell: None, property: None, },
  ])
  assert_eq(made.left_out, [("turned text", 1)])
  let d = made.template
  assert_eq(d.name, "acme-a4")
  assert_true(d.sheets[0].border is None && d.sheets[0].title_block is None)
  guard! d.sheet_sketches() is [sketch]
  assert_eq((sketch.sheet, sketch.view), (d.sheets[0].id, None))
  assert_eq(d.format_sketches(d.sheets[0].id).length(), 1)
  let drawn = sketch.drawn
  assert_true(
    drawn.points.iter().all(p => p.fixed) &&
    drawn.curves.iter().all(c => c.fixed),
  )
  assert_true(
    drawn.points.iter().any(p => p.pos.dist(vec2(10.0, 200.0)) < 1.0e-9),
  )
  // Its baseline is 32 mm up, and its middle half its height above that.
  let name = d
    .stored("notes")
    .map(n => Note::read(n))
    .iter()
    .find_first(n => n.content == [Words("ACME LTD")])
    .unwrap()
  let half = name.cap.unwrap() / 2.0
  assert_true(name.at.dist(vec2(190.0, 32.0 + half)) < 1.0e-9)
  assert_eq(d.properties().get("project"), Some(Json::string("J-17")))
  // The same file gives the same template, and it is one that can be written and read.
  assert_eq(
    import_template(a_format(more), "acme-a4").template.record,
    d.record,
  )
  assert_eq(read_template(d.to_file()).record, d.record)
  // A drawing takes the format once, beside what it has.
  let own = Drawing::from_template(
    built_in_template("iso-a3-part").unwrap(),
    "Second",
    [],
    IdSource::seeded(5),
  )
  let (own, _) = own.add_sheet_note(
    own.sheets[0].id,
    vec2(50.0, 50.0),
    "MINE",
    NoteLook::usual(),
    IdSource::seeded(6),
  )
  let (styled, _) = own.apply_template(d, IdSource::seeded(7))
  assert_eq(
    (styled.sheet_sketches().length(), styled.stored("notes").length()),
    (1, 6),
  )
  assert_eq(styled.properties().get("project"), Some(Json::string("J-17")))
}

///|
test "a field finds its cell by name" {
  let cell = (name : String) => cell_named(name).map(one => one.0)
  assert_eq(cell("DWG NO"), Some("identification_number"))
  assert_eq(cell("Scale"), Some("scale"))
  for name in ["general_tolerances", "projection", "customer"] {
    assert_eq(cell(name), None)
  }
  assert_eq(property_named("Project"), Some("project"))
  assert_eq(property_named("customer"), None)
  assert_eq(field_key("Job No."), "job_no")
  assert_eq(field_key("--"), "field")
}

///|
test "a page of its own size is kept" {
  assert_eq(paper_of(vec2(200.0, 300.0)), {
    size: Custom(200.0, 300.0),
    portrait: true,
  })
  assert_eq(paper_of(vec2(431.0, 279.0)), {
    size: Standard("ansi_b"),
    portrait: false,
  })
}

///|
test "a blank to fill in stays, and what is lost is told" {
  let long = "W".repeat(5000)
  let more =
    #|<text x="20" y="196" font-size="5" data-field="project"/><text x="60" y="196" font-size="5" data-field="date"/><text x="20" y="120" font-size="5">ACME <tspan>LTD</tspan></text><text x="20" y="150" font-size="5">
  let made = import_template(a_format(more + long + "</text>"), "blanks")
  assert_eq(made.left_out, [
    ("text over 4096 bytes", 1),
    ("text after its first run", 1),
  ])
  assert_eq(made.fields[2:].to_owned(), [
    { name: "project", text: "", cell: None, property: Some("project"), },
    { name: "date", text: "", cell: Some("date_of_issue"), property: None, },
  ])
  assert_eq(made.template.properties().length(), 0)
}

///|
test "a file without a page or with a broken one is refused" {
  let refused = (file : String) => {
    try {
      ignore(import_template(@utf8.encode(file), "x"))
      "taken"
    } catch {
      e => e.message()
    }
  }
  assert_true(
    refused(
      "<svg xmlns=\"http://www.w3.org/2000/svg\"><line x1=\"0\" y1=\"0\" x2=\"1\" y2=\"1\"/></svg>",
    ).contains("no width and height"),
  )
  assert_true(
    refused(
      "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"1e400mm\" height=\"10mm\"><line x1=\"0\" y1=\"0\" x2=\"1\" y2=\"1\"/></svg>",
    ) !=
    "taken",
  )
}
