// Ported from the import and export tests of
// `crates/engine/src/cmd/parameters_tests.rs` and `crates/engine/src/tests.rs`, their
// parts that need no design.

///|
fn row(name : String, expression : String) -> @paramtext.Row {
  { name, expression, unit: None, comment: None, favorite: None, }
}

///|
fn csv_row(
  name : String,
  unit : String,
  expression : String,
  value : Double?,
  comment~ : String = "",
  favorite~ : Bool = false,
) -> @paramtext.CsvRow {
  { name, unit, expression, value, comment, favorite, }
}

///|
fn order_of(text : String) -> Array[String] raise @paramtext.TextError {
  let rows = @paramtext.read_rows(text)
  @paramtext.import_order(rows, _ => false).map(i => rows[i].name)
}

///|
test "the table is written with its header" {
  assert_eq(
    @paramtext.write_rows([]),
    "name,unit,expression,value,comment,favorite\n",
  )
  let csv = @paramtext.write_rows([
    csv_row("w", "mm", "15 mm", Some(15.0), comment="width", favorite=true),
    csv_row("grease", "kg", "50 g", Some(0.05)),
    csv_row("ang", "deg", "30 deg", Some(30.0)),
    csv_row("x", "mm", "1.2 in", Some(30.48)),
    csv_row("note", "mm", "len / 4", Some(15.0), comment="has, a \"comma\""),
    csv_row("verID", "text", "REV-B", None, comment="quoted label"),
    csv_row("tiny", "", "1e-9", Some(1.0e-9)),
    csv_row("huge", "", "1e22", Some(1.0e22)),
  ])
  assert_eq(
    csv,
    (
      #|name,unit,expression,value,comment,favorite
      #|w,mm,15 mm,15,width,true
      #|grease,kg,50 g,0.05,,false
      #|ang,deg,30 deg,30,,false
      #|x,mm,1.2 in,30.48,,false
      #|note,mm,len / 4,15,"has, a ""comma""",false
      #|verID,text,REV-B,,quoted label,false
      #|tiny,,1e-9,0.000000001,,false
      #|huge,,1e22,10000000000000000000000,,false
      #|
    ),
  )
  let read = @paramtext.read_rows(csv)
  assert_eq(read[4], {
    name: "note",
    expression: "len / 4",
    unit: Some("mm"),
    comment: Some("has, a \"comma\""),
    favorite: Some(false),
  })
  assert_eq(read[0].favorite, Some(true))
}

///|
test "CSV and JSON say the same" {
  let csv = @paramtext.read_rows(
    "name,unit,expression,comment\nw,mm,20 mm,wider\nnew_p,mm,\"w + 1\",",
  )
  assert_eq(csv, [
    { ..row("w", "20 mm"), unit: Some("mm"), comment: Some("wider"), },
    { ..row("new_p", "w + 1"), unit: Some("mm"), comment: Some(""), },
  ])
  let json = @paramtext.read_rows(
    (
      #| [{"name": "w", "unit": "mm", "expression": "20 mm", "comment": "wider"},
      #|  {"name": "new_p", "unit": "mm", "expression": "w + 1", "comment": ""}]
    ),
  )
  assert_eq(json, csv)
  assert_eq(@paramtext.read_rows("[]"), [])
  assert_eq(@paramtext.read_rows("name,expression\n"), [])
}

///|
/// A number stands for its text; what is neither is as if it were not there; `value`
/// is read when there is no `expression`.
test "JSON rows are read leniently as the original does" {
  let read = @paramtext.read_rows(
    (
      #|[{"name": 5, "expression": 12, "unit": null, "comment": 1.50, "favorite": null, "more": [1]},
      #| {"name": "a", "value": 1e22}, {"name": "b"}, {"name": "c", "expression": true, "value": "7"},
      #| {"name": " d ", "expression": "1", "value": "2", "unit": " Text "}, {"name": "e", "value": -0}]
    ),
  )
  assert_eq(read, [
    { ..row("5", "12"), comment: Some("1.5"), },
    row("a", "10000000000000000000000"),
    row("b", ""),
    row("c", "7"),
    { ..row(" d ", "1"), unit: Some(" Text "), },
    row("e", "-0"),
  ])
  // Something from the original's own `value` column.
  assert_eq(@paramtext.read_rows("name,VALUE\na,5"), [row("a", "5")])
  assert_eq(@paramtext.read_rows("name,value,expression\na,5,6"), [
    row("a", "6"),
  ])
}

///|
test "damaged JSON is refused" {
  for
    bad in [
      "[", "[{]", "[1,]", "[] x", "[{\"name\":\"a\"}", "[{\"name\":\"a\",}]", "[{'name':'a'}]",
      "[\"\\ud800\"]", "[\"\\x\"]", "[\"a\nb\"]", "[01]", "[1.]", "[NaN]", "[nul]",
      "\u{a0}[]", "[{\"name\":\"a\",\"expression\":\"1\"}]]",
    ] {
    let said = refusal(() => @paramtext.read_rows(bad))
    assert_true(said.has_prefix("parameters JSON: "), msg="\{bad}: \{said}")
  }
  // A number no double can be, anywhere.
  for bad in ["[1e999]", "[{\"name\":\"a\",\"x\":[{\"y\":-1e400}]}]"] {
    assert_eq(
      refusal(() => @paramtext.read_rows(bad)),
      "parameters JSON: number out of range",
    )
  }
  // The original refuses a depth of 128.
  let nested = (n : Int32) => {
    "[{\"name\":\"a\",\"x\":" + "[".repeat(n) + "]".repeat(n) + "}]"
  }
  assert_eq(@paramtext.read_rows(nested(125)), [row("a", "")])
  for n in [126, 100_000] {
    assert_eq(
      refusal(() => @paramtext.read_rows(nested(n))),
      "parameters JSON: nested too deeply",
    )
  }
  for
    bad in [
      "[1]", "[[]]", "[{}]", "[null]", "[{\"name\":null}]", "[{\"name\":true}]",
    ] {
    assert_eq(
      refusal(() => @paramtext.read_rows(bad)),
      "a parameter without `name`",
    )
  }
}

///|
/// Unlike the original, which takes the last: see `json_rows`.
test "a name twice in one JSON object is refused" {
  let said = refusal(() => {
    @paramtext.read_rows(
      "[{\"name\":\"a\",\"expression\":\"1\",\"expression\":\"2\"}]",
    )
  })
  assert_true(said.has_prefix("parameters JSON: "), msg=said)
}

///|
test "damaged CSV is refused" {
  let columns = "the CSV needs `name` and `expression` columns"
  for
    bad in [
      "", " ", "\n", "name", "expression\n1", "name|expression\na|1", "\nname,expression\na,1",
    ] {
    assert_eq(refusal(() => @paramtext.read_rows(bad)), columns)
  }
  for
    bad in [
      "\"name,expression\na,1", "{\"name\":1}", "name,expression\n\"a,1", "name,expression\na\"b,1",
      "name,expression\n\"a\"b,1", "name,expression\na,\"1\"\"", "name,expression\na,\"",
      "name,expression\na,1,\"\"\"", "name,expression,comment\nL,30,updated\nW,5,\"unfinished\n",
    ] {
    assert_eq(
      refusal(() => @paramtext.read_rows(bad)),
      "invalid quoting in parameter CSV",
    )
  }
}

///|
/// Short rows, long rows, blank lines and spaces.
test "uneven CSV is read as the original reads it" {
  let read = @paramtext.read_rows(
    "Name , EXPRESSION,unit,comment,favorite\r\n\r\n a , 1 ,, note ,\r\nb\r\n \t\r\nc,2,mm,\" kept \",TRUE,more\r\n,\r\n",
  )
  assert_eq(read, [
    { ..row("a", "1"), unit: Some(""), comment: Some("note"), },
    row("b", ""),
    {
      name: "c",
      expression: "2",
      unit: Some("mm"),
      comment: Some(" kept "),
      favorite: Some(true),
    },
    row("", ""),
  ])
}

///|
/// Export writes a `favorite` column; a table without one leaves the marks alone, and
/// a mark that is neither true nor false is refused.
test "favorites are read back" {
  let csv = @paramtext.write_rows([
    csv_row("len", "mm", "60", Some(60.0)),
    csv_row("note", "mm", "len / 4", Some(15.0), favorite=true),
  ])
  assert_eq(@paramtext.read_rows(csv).map(r => r.favorite), [
    Some(false),
    Some(true),
  ])
  assert_eq(
    @paramtext.read_rows("name,expression,favorite\nnote,len / 4,false\n")[0].favorite,
    Some(false),
  )
  assert_eq(
    @paramtext.read_rows("name,expression\nnote,len / 5\n")[0].favorite,
    None,
  )
  assert_eq(
    refusal(() => {
      @paramtext.read_rows("name,expression,favorite\nnote,len / 6,Maybe\n")
    }),
    "`favorite` must be true or false, not `maybe`",
  )
  let json = (mark : String) => {
    @paramtext.read_rows("[{\"name\":\"a\",\"favorite\":\{mark}}]")[0].favorite
  }
  assert_eq(json("true"), Some(true))
  assert_eq(json("\" False \""), Some(false))
  for mark in ["1", "\"\"", "[]", "{}"] {
    assert_eq(
      refusal(() => json(mark)),
      "`favorite` must be true or false, not ``",
    )
  }
}

///|
/// A value a spreadsheet would run as a formula is exported as text, with a `'` first,
/// and imports back as it was. A plain number keeps its sign, and `;` makes a field
/// quoted.
test "CSV keeps formulas as text and imports them back" {
  let rows = [
    csv_row("d3", "mm", "4", Some(4.0), comment="plain"),
    csv_row("a", "mm", "=d3", Some(4.0), comment="+2 for the fit"),
    csv_row("b", "mm", "=5", Some(5.0), comment="'=kept"),
    csv_row("c", "mm", "-5 mm", Some(-5.0), comment="@x"),
    csv_row("e", "mm", "6", Some(6.0), comment="one; two"),
    csv_row("f", "", "-5", Some(-5.0), comment="=HYPERLINK(\"http://x\",\"y\")"),
  ]
  let csv = @paramtext.write_rows(rows)
  for
    written in [
      ",'=d3,", ",'+2 for the fit,", ",'=5,", ",''=kept,", ",'-5 mm,-5,'@x,", ",\"one; two\",",
      "f,,-5,-5,\"'=HYPERLINK(\"\"http://x\"\",\"\"y\"\")\",",
    ] {
    assert_true(csv.contains(written), msg="\{written}: \{csv}")
  }
  let read = @paramtext.read_rows(csv)
  for i, was in rows {
    assert_eq(read[i].expression, was.expression)
    assert_eq(read[i].comment, Some(was.comment))
  }
}

///|
test "CSV round trips comments with line breaks" {
  for
    comment in [
      "line one\nline two", "\r\nfirst, \"quoted\"\r\n\r\nlast\r\n", "one\rtwo",
    ] {
    let csv = @paramtext.write_rows([
      csv_row("L", "mm", "30", Some(30.0), comment~),
      csv_row("W", "mm", "10", Some(10.0)),
    ])
    let read = @paramtext.read_rows(csv)
    assert_eq(read.map(r => r.name), ["L", "W"])
    assert_eq(read[0].comment, Some(comment))
    assert_eq(read[0].expression, "30")
  }
}

///|
test "CSV import accepts a byte order mark before the header" {
  assert_eq(@paramtext.read_rows("\u{feff}\"NAME\",expression\r\n\r\nA,5"), [
    row("A", "5"),
  ])
}

///|
/// A spreadsheet set to German, French or Spanish saves a CSV with `;` between columns
/// and a decimal comma inside numbers. It is read, and a `;` or `,` inside a quoted
/// comment stays in the comment.
test "a semicolon separated CSV is imported with its decimal commas" {
  let read = @paramtext.read_rows(
    "name;expression;comment\nlen;2,5 mm;\"a; b, c\"\nwide;len * 2;\n",
  )
  assert_eq(read, [
    { ..row("len", "2,5 mm"), comment: Some("a; b, c"), },
    { ..row("wide", "len * 2"), comment: Some(""), },
  ])
}

///|
test "a list may have 100000 rows and expressions of 4096 bytes" {
  let csv = (n : Int32) => "name,expression\n" + "a,1\n".repeat(n)
  assert_eq(@paramtext.read_rows(csv(100_000)).length(), 100_000)
  assert_eq(
    refusal(() => @paramtext.read_rows(csv(100_001))),
    "too many parameters",
  )
  let json = "[" + "{\"name\":\"a\"},".repeat(100_000) + "{\"name\":\"a\"}]"
  assert_eq(refusal(() => @paramtext.read_rows(json)), "too many parameters")
  // As the original, rows past the first too many are not looked at.
  assert_eq(
    refusal(() => @paramtext.read_rows(csv(100_001) + "\"")),
    "too many parameters",
  )
  let long = (text : String) => "name,expression\na,\{text}\n"
  assert_eq(
    @paramtext.read_rows(long("x".repeat(4096)))[0].expression.length(),
    4096,
  )
  for text in ["x".repeat(4097), "é".repeat(2049), "😀".repeat(1025)] {
    assert_eq(
      refusal(() => @paramtext.read_rows(long(text))),
      "expression: expression too long",
    )
  }
  assert_eq(
    refusal(() => {
      @paramtext.import_order([row("a", "x".repeat(4097))], _ => false)
    }),
    "expression: expression too long",
  )
}

///|
test "imports resolve forward references" {
  let ordered = order_of(
    (
      #|[{"name": "panel_width", "unit": "in", "expression": "opening_width - (panel_thickness * 2)"},
      #| {"name": "opening_width", "unit": "in", "expression": "24 in"},
      #| {"name": "panel_thickness", "unit": "in", "expression": "3/4 in"},
      #| {"name": "panel_angle", "expression": "door_angle + 15 deg"},
      #| {"name": "door_angle", "expression": "30 deg"}]
    ),
  )
  assert_eq(ordered, [
    "opening_width", "panel_thickness", "door_angle", "panel_width", "panel_angle",
  ])
  // Each of a long chain, the last first.
  let rows = Array::makei(3000, i => {
    if i == 2999 {
      "p0,1"
    } else {
      "p\{2999 - i},p\{2998 - i} + 1"
    }
  })
  let ordered = order_of("name,expression\n\{rows.join("\n")}\n")
  assert_eq(ordered, Array::makei(3000, i => "p\{i}"))
}

///|
test "imports keep the last duplicate and refuse circles" {
  let rows = [
    { ..row("a", "b"), unit: Some(""), },
    row("b", "a"),
    row("a", "1"),
  ]
  assert_eq(@paramtext.import_order(rows, _ => false), [0, 2, 1])
  assert_eq(
    @paramtext.import_order([row("a", "c"), row("a", "5"), row("c", "7")], _ => {
      false
    }),
    [0, 2, 1],
  )
  for rows in [[row("a", "b"), row("b", "a")], [row("a", "a + 1")]] {
    assert_eq(
      refusal(() => @paramtext.import_order(rows, _ => false)),
      "expression: circular parameter references in import",
    )
  }
}

///|
/// By its unit, by that of an earlier row of its name, or by what the design has.
test "a text is literal in an import" {
  let label = row("label", "label")
  let by_unit = { ..label, unit: Some("Text"), }
  assert_eq(@paramtext.import_order([by_unit], _ => false), [0])
  assert_eq(@paramtext.import_order([label], name => name == "label"), [0])
  assert_eq(@paramtext.import_order([by_unit, label], _ => false), [0, 1])
  let circle = (rows : Array[@paramtext.Row], is_text : (String) -> Bool) => {
    refusal(() => @paramtext.import_order(rows, is_text)) |> ignore
  }
  circle([label], _ => false)
  // A unit given makes a number of it, for the rows after it too.
  let number = { ..label, unit: Some("mm"), }
  circle([number], _ => true)
  circle([number, label], _ => true)
  // Every spelling of the unit, as CSV and as JSON.
  for unit in ["text", "Text", "TEXT", "tExT", " Text "] {
    let csv = "name,unit,expression,comment\nwidth,in,1,numeric control\nverID,\{unit},\"\"\"REV-A\"\"\",quoted label\n"
    let json = "[{\"name\":\"width\",\"unit\":\"in\",\"expression\":\"1\"},{\"name\":\"verID\",\"unit\":\"\{unit}\",\"expression\":\"\\\"REV-A\\\"\"}]"
    for text in [csv, json] {
      let label = @paramtext.read_rows(text)[1]
      assert_true(label.unit is Some(unit) && @paramtext.is_text_unit(unit))
      assert_eq(@paramtext.unquote(label.expression), "REV-A")
    }
  }
}

///|
/// The one reader of CSV here that this port didn't write.
test "core's CSV package reads the table the same" {
  let words = [
    "plain", "a, b", "a;=1+1", "say \"hi\"", "\"", "two\nlines", "cr\r\nlf", "tab\there",
    "=1+1", "'=1", " lead", "é ＝ 漢", "",
  ]
  let rows = []
  for i, word in words {
    rows.push(
      csv_row("p\{i}", "text", word, None, comment=word, favorite=i % 2 == 0),
    )
  }
  let text = @paramtext.write_rows(rows)
  let cells = @csv.decode(text)
  assert_eq(cells.length(), words.length() + 1)
  for i, word in words {
    let row = cells[i + 1]
    assert_eq(row[0], "p\{i}")
    assert_eq(@paramtext.unguard(row[2]).to_owned(), word)
    assert_eq(@paramtext.unguard(row[4]).to_owned(), word)
    assert_eq(row[5], (i % 2 == 0).to_string())
  }
}

///|
test "a space beside a quoted field is no part of it" {
  let rows = @paramtext.read_rows("name,expression\nw, \"5 mm\" \n")
  assert_eq(rows[0].expression, "5 mm")
}
