// The original's tests of importing spot points, with their numbers (`weld_import_tests.rs` and
// `weld_import_place_tests.rs` of `crates/doc/src`, `weld_import_tests.rs` of
// `crates/engine/src/cmd`).

///|
/// Three 1 mm sheets stacked from z = 0, a block on the top one and a sheet far off.
fn stack() -> @build.Model raise {
  model_of({
    "features": features([
      boxed(1, (0.0, 0.0, 0.0), (100.0, 60.0, 1.0)),
      boxed(2, (0.0, 0.0, 1.0), (100.0, 60.0, 1.0)),
      boxed(3, (0.0, 0.0, 2.0), (100.0, 60.0, 1.0)),
      boxed(4, (75.0, 25.0, 3.0), (10.0, 10.0, 5.0)),
      boxed(5, (300.0, 0.0, 0.0), (100.0, 60.0, 1.0)),
    ]),
  })
}

///|
let plain_header = "x_mm,y_mm,z_mm,diameter_mm\n"

///|
let full_header = "x_mm,y_mm,z_mm,diameter_mm,external_id,top_sheet,sheets\n"

///|
fn lay(
  model : @build.Model,
  text : String,
  near~ : Double = 0.05,
  partial~ : Bool = false,
  system? : String,
) -> (Array[@welding.PointLaid], Array[@welding.RowFault]) raise {
  @welding.import_points(
    model,
    @utf8.encode(text),
    duplicate_distance=near,
    partial~,
    system?,
  )
}

///|
/// The problems an import is refused with.
fn problems(
  model : @build.Model,
  text : String,
  near~ : Double = 0.05,
  system? : String,
) -> Array[String] raise {
  let before = @welding.welds(model)
  let why = refusal(() => ignore(lay(model, text, near~, system?)))
  assert_eq(@welding.welds(model), before)
  guard why.split("\n").map(l => l.to_owned()).collect() is [first, .. rest] &&
    first.has_prefix("nothing was imported, ") else {
    return [why]
  }
  rest.to_owned()
}

///|
fn parts_in(picks : Array[@weld.Pick]) -> Array[String] {
  picks.filter_map(p => p.body)
}

///|
test "a file of points reads in any column order" {
  let model = stack()
  let text = "\u{feff}external_id,x_mm,y_mm,z_mm,diameter_mm\r\nSP001,25.0,40.0,3.0,5.0\r\n\r\nSP002,65,40,3,5\r\n"
  let (laid, failed) = lay(model, text)
  assert_true(failed.is_empty())
  assert_eq(laid.map(p => (p.row, p.external_id, p.number)), [
    (2, Some("SP001"), 1),
    (4, Some("SP002"), 2),
  ])
  let model = stack()
  let text = "diameter_mm,z_mm,sheets,y_mm,x_mm,top_sheet\n5,3,\"P1; P2\",40,25,P3\n"
  ignore(lay(model, text))
  let s = @welding.welds(model)[0].settings
  assert_eq(s.picks["point"][1].point, Some(@values.vec3(25.0, 40.0, 3.0)))
  assert_eq(s.picks["point"][1].source, None)
  assert_eq(parts_in(s.picks["area"]), ["P2", "P1"])
  let model = stack()
  let text = "external_id,x_mm,y_mm,z_mm,diameter_mm,top_sheet,sheets\n\" SP007 \", 10 , 20 ,3,5,\" P3 \",\" P2 ; P1 \"\n"
  assert_eq(lay(model, text).0[0].external_id, Some("SP007"))
}

///|
test "the header must name the columns" {
  let model = stack()
  let errors = (text : String) => problems(model, text)
  assert_eq(errors(""), ["the file is empty: it needs a header row"])
  assert_eq(errors(plain_header), ["the file has a header row and no points"])
  assert_eq(errors("x_mm,y_mm,z_mm\n1,2,3\n"), [
    "row 1, `diameter_mm`: the column is missing",
  ])
  assert_eq(errors("x_mm,y_mm,z_mm,diameter_mm,x_mm\n1,2,3,4,5\n"), [
    "row 1, `x_mm`: the column is there twice",
  ])
  assert_eq(errors("x_mm,y_mm,z_mm,diameter\n1,2,3,4\n"), [
    "row 1: unknown column `diameter`; the columns are `x_mm`, `y_mm`, `z_mm`, `diameter_mm`, `external_id`, `top_sheet`, `sheets`",
  ])
}

///|
test "every bad cell is told with its row and column" {
  let text = "external_id,x_mm,y_mm,z_mm,diameter_mm\nA,1,2,3,\nB,nan,2 mm,inf,5\nC,1,2,3,0\nD,1e9,2,3,5\nE,\"1,5\",2,3,5\nF,1,2,3,5,6\n"
  let starts = [
    "row 2, `diameter_mm`: the value is missing", "row 3, `x_mm`: `nan` is not a finite number",
    "row 3, `y_mm`: `2 mm` is not a number", "row 3, `z_mm`: `inf` is not a finite number",
    "row 4, `diameter_mm`: size values must be between", "row 5: a pick accepts",
    "row 6, `x_mm`: `1,5` is not a number", "row 7: the row has 6 cells and the header 5",
  ]
  let found = problems(stack(), text)
  assert_eq(found.length(), starts.length())
  for i, start in starts {
    assert_true(found[i].has_prefix(start))
  }
}

///|
test "files that aren't tables are refused" {
  let model = stack()
  let one = (text : String) => problems(model, text)[0]
  assert_eq(
    refusal(() => ignore(@welding.import_points(model, b"\xff\xfex"))),
    "nothing was imported, 1 problem:\nthe file is not UTF-8 text (first bad byte at 0)",
  )
  assert_eq(
    one("\{plain_header}1,2,3,\"5\n"),
    "row 2: a quote is opened and never closed",
  )
  assert_true(
    one("\{plain_header}1,2,3,\"5\"x\n").has_prefix("row 2: a quoted cell"),
  )
  let long = "a".repeat(257)
  assert_true(
    one("x_mm,y_mm,z_mm,diameter_mm,external_id\n1,2,3,5,\{long}\n").has_prefix(
      "row 2, `external_id`: the text must be at most",
    ),
  )
  assert_eq(
    one("x_mm,y_mm,z_mm,diameter_mm,sheets\n1,2,3,5,A;;B\n"),
    "row 2, `sheets`: a sheet's name is empty: separate the names with one `;`",
  )
  for
    junk in [
      "\"", ",,,,", "\n\n\n", "x_mm\n\"\"\"", "\u{feff}", "x_mm,y_mm,z_mm,diameter_mm\n,,,\n",
    ] {
    ignore(one(junk))
    assert_true(@welding.welds(model).is_empty())
  }
}

///|
test "a point becomes one spot through every sheet under it" {
  let model = stack()
  let (laid, _) = lay(
    model,
    "\{full_header}25,40,3,5,SP001,,\n45,40,3,5,,P3,P1;P2\n65,40,3,5,,P3,P2\n350,30,1,5,,P5,\n",
    system="BIW",
  )
  assert_eq(laid.length(), 4)
  let welds = @welding.welds(model)
  let s = welds[0].settings
  assert_eq(
    (s.weld_type, s.process, s.size),
    ("spot", Some("21"), { "d": 5.0 }),
  )
  let point = s.picks["point"]
  assert_eq((point.length(), point[0].body), (2, Some("P3")))
  assert_true(point[0].name is Some(_))
  assert_eq(point[1].point, Some(@values.vec3(25.0, 40.0, 3.0)))
  assert_eq(point[1].source, Some({ id: "SP001", system: Some("BIW"), }))
  assert_eq(parts_in(s.picks["area"]), ["P2", "P1"])
  assert_eq(parts_in(welds[1].settings.picks["area"]), ["P2", "P1"])
  assert_eq(parts_in(welds[2].settings.picks["area"]), ["P2"])
  assert_false(welds[3].settings.picks.contains("area"))
  for stand in @welding.weld_status(model) {
    assert_true(stand.status is Built)
  }
}

///|
test "a point or a sheet that doesn't fit is the row's error" {
  let model = stack()
  let one = (at : String, top : String, sheets : String) => {
    problems(model, "\{full_header}\{at},5,,\{top},\{sheets}\n")[0]
  }
  let at = "25,40,3"
  assert_eq(
    one("25,40,9", "", ""),
    "row 2: the point is on no body: it must lie on the top sheet's outer face, within 0.05 mm",
  )
  assert_eq(
    one("0,40,3", "", ""),
    "row 2: the point lies on 2 faces of `P3` (an edge or a corner): a spot is on one face",
  )
  assert_eq(
    one("25,40,2.5", "P3", ""),
    "row 2, `top_sheet`: the point is not on `P3`: it must lie on the top sheet's outer face, within 0.05 mm",
  )
  assert_eq(
    one(at, "Nobody", ""),
    "row 2, `top_sheet`: no body is named `Nobody`",
  )
  assert_eq(
    one(at, "P3", "Nobody"),
    "row 2, `sheets`: no body is named `Nobody`",
  )
  assert_eq(
    one(at, "P3", "P5"),
    "row 2, `sheets`: the spot's line does not meet `P5` within 10 mm below the point: the sheet is not under this spot",
  )
  assert_true(one(at, "P3", "P3").contains("is the top sheet"))
  assert_true(one(at, "P3", "P1;P1").contains("is named twice"))
  assert_eq(
    one("80,30,3", "", ""),
    "row 2, `top_sheet`: the point is on 2 bodies (`P3`, `P4`): name the top one in `top_sheet`",
  )
}

///|
test "a spot or an id that is there already is refused" {
  let header = "external_id,x_mm,y_mm,z_mm,diameter_mm\n"
  let rows = "\{header}A,25,40,3,5\nA,45,40,3,5\nB,25.03,40,3,5\nC,25.2,40,3,5\n"
  let model = stack()
  let (laid, failed) = lay(model, rows, partial=true)
  assert_eq(laid.map(p => p.row), [2, 5])
  assert_eq(failed.map(f => (f.row, f.field, f.reason)), [
    (3, Some("external_id"), "the id is also row 2's: an id is in a file once"),
    (4, None, "row 2 has a spot at this place, on the same sheets"),
  ])
  assert_eq(lay(stack(), rows, near=0.5, partial=true).0.map(p => p.row), [2])
  assert_eq(problems(model, "\{plain_header}25,40.02,3,5\n"), [
    "row 2: weld W1 already has a spot at this place, on the same sheets",
  ])
  assert_eq(problems(model, "\{header}A,60,20,3,5\n"), [
    "row 2, `external_id`: the id `A` is already on a point of weld W1",
  ])
  assert_eq(lay(model, "\{header}A,60,20,3,5\n", system="Line 2").0.length(), 1)
  // a spot laid by a click alone, that names no sheets
  let model = stack()
  let picked : Json = {
    "weld_type": "spot",
    "process": "21",
    "size": { "d": 5 },
    "picks": {
      "point": [
        {
          "face": [25, 40, 3],
          "body": "P3",
          "index": index_of(model, "P3", (0.0, 0.0, 1.0), 3.0),
        },
      ],
    },
  }
  guard picked is Object(asked) else { fail("no request") }
  ignore(@welding.create_weld(model, asked))
  assert_eq(problems(model, "\{plain_header}25,40,3,5\n"), [
    "row 2: weld W1 already has a spot at this place, on the same sheets",
  ])
}

///|
test "one failing row imports nothing unless partial is asked for" {
  let model = stack()
  let text = "external_id,x_mm,y_mm,z_mm,diameter_mm,sheets\nA,25,40,3,5,\nB,45,40,9,5,\nC,65,40,3,5,P2\nD,85,45,3,5,Brace\n"
  assert_eq(problems(model, text).length(), 2)
  let (laid, failed) = lay(model, text, partial=true)
  assert_eq(laid.map(p => (p.row, p.number)), [(2, 1), (4, 2)])
  assert_eq(failed.map(f => (f.row, f.field)), [(3, None), (5, Some("sheets"))])
  assert_true(
    refusal(() => ignore(lay(stack(), "\{plain_header}1,1,9,5\n", partial=true)))
    is ['n', 'o', 't', ..],
  )
}

///|
test "the import's own values are checked" {
  let model = stack()
  let row = "\{plain_header}25,40,3,5\n"
  for bad in [-1.0, 0.0 / 0.0, 1.0 / 0.0, 1.0e9] {
    assert_eq(problems(model, row, near=bad), [
      "`duplicate_distance` must be between 0 and 1000 mm",
    ])
  }
  for system in ["a\nb", ""] {
    assert_true(problems(model, row, system~)[0].has_prefix("`system`: "))
  }
  let rows = StringBuilder()
  rows.write_string(plain_header)
  for _ in 0..<=@weld.MOST_WELDS {
    rows.write_string("0,0,0,5\n")
  }
  assert_true(problems(model, rows.to_string())[0].contains("at most"))
}
