// A drawing's own symbols made, placed and changed: the cases of
// crates/engine/src/cmd/drawing_symbol_tests.rs.

///|
fn mark_side(a : (Double, Double), b : (Double, Double)) -> Seg2 {
  Line(a=vec2(a.0, a.1), b=vec2(b.0, b.1))
}

///|
/// A line, a filled triangle and "Rev" with an answer.
fn a_mark() -> Array[SymbolPiece] {
  [
    Drawn([mark_side((0.0, 0.0), (10.0, 0.0))], false, Wide),
    Painted([
      mark_side((-1.0, -1.0), (1.0, -1.0)),
      mark_side((1.0, -1.0), (0.0, 1.0)),
      mark_side((0.0, 1.0), (-1.0, -1.0)),
    ]),
    Lettered(
      vec2(2.0, 3.0),
      [Words("Rev "), Field(Prompt, "rev")],
      TEXT_MM,
      Left,
    ),
  ]
}

///|
test "a symbol is defined, placed, edited and deleted" {
  let ids = IdSource::seeded(21UL)
  let d = Drawing::new("D", a_sheet("a4"), None, Third, [], ids)
  let sheet = d.sheets[0].id
  let (d, mark) = d.define_symbol("Mark", a_mark(), ids)
  guard! d.symbols() is [one]
  assert_eq((one.id, one.name, one.prompts), (mark, "Mark", ["rev"]))
  let (d, placed) = d.place_symbol(
    mark,
    sheet,
    vec2(40.0, 25.0),
    ids,
    scale=2.0,
    angle=PI / 2.0,
    answers=Map([("rev", "C")]),
  )
  let (d, plain) = d.place_symbol(mark, sheet, vec2(0.0, 0.0), ids)
  // Read again from what it stores.
  let d = Drawing::read(d.to_json())
  guard! d.symbol_places().iter().find_first(p => p.id == placed) is Some(one)
  assert_eq(
    (one.symbol, one.sheet, one.view, one.scale),
    (mark, sheet, None, 2.0),
  )
  assert_eq(one.answers.get("rev"), Some("C"))
  let turned = d.set_symbol_place(
    placed,
    at=vec2(50.0, 30.0),
    scale=0.5,
    answers=Map([]),
  )
  guard! turned.symbol_places().iter().find_first(p => p.id == placed)
    is Some(one)
  assert_eq(
    (one.at.x, one.at.y, one.scale, one.answers.length()),
    (50.0, 30.0, 0.5, 0),
  )
  // An answered prompt can't go; without answers it can.
  let line : Array[SymbolPiece] = [
    Drawn([mark_side((0.0, 0.0), (10.0, 0.0))], false, Centre),
  ]
  assert_true(
    refused_as("doesn't prompt for", () => {
      ignore(d.set_symbol(mark, pieces=line))
    }),
  )
  let renamed = turned.set_symbol(mark, name="Centre", pieces=line)
  assert_eq(renamed.symbols()[0].prompts, [])
  assert_true(
    refused_as("it is placed as", () => ignore(d.remove_symbol(mark))),
  )
  let none = d.remove_symbol(mark, placements=true)
  assert_true(none.symbols().is_empty() && none.symbol_places().is_empty())
  let one_less = d.remove_symbol_place(plain)
  assert_eq(one_less.symbol_places().map(p => p.id), [placed])
}

///|
test "hostile symbols and placements are refused" {
  let ids = IdSource::seeded(22UL)
  let d = Drawing::new("D", a_sheet("a4"), None, Third, [], ids)
  let sheet = d.sheets[0].id
  let (d, mark) = d.define_symbol("Mark", a_mark(), ids)
  let line = (a : (Double, Double), b : (Double, Double)) => {
    SymbolPiece::Drawn([mark_side(a, b)], false, Thin)
  }
  let text = (content : Array[CellPart], cap : Double, at : Vec2) => {
    SymbolPiece::Lettered(at, content, cap, Left)
  }
  let o = vec2(0.0, 0.0)
  let cases : Array[(String, Array[SymbolPiece], String)] = [
    ("Mark", a_mark(), "two symbols have one name"),
    (" ", a_mark(), "name is 1 to 256 bytes"),
    ("New", [], "1 to 1000 pieces"),
    ("New", Array::make(1001, line((0.0, 0.0), (1.0, 0.0))), "1 to 1000 pieces"),
    (
      "New",
      Array::make(65, text([Words("x")], 3.5, o)),
      "at most 64 of its pieces are texts",
    ),
    (
      "New",
      [Painted([mark_side((0.0, 0.0), (1.0, 0.0))])],
      "ends where it starts",
    ),
    ("New", [line((0.0, 0.0), (5000.1, 0.0))], "5000 mm"),
    ("New", [Drawn([], false, Thin)], "at least one piece"),
    ("New", [text([], 3.5, o)], "some text"),
    ("New", [text([Field(Row, "qty")], 3.5, o)], "fields read"),
    ("New", [text([Words("x".repeat(4097))], 3.5, o)], "4096"),
    ("New", [text([Words("x")], 0.1, o)], "height"),
    ("New", [text([Words("x")], 3.5, vec2(6000.0, 0.0))], "5000 mm"),
  ]
  for one in cases {
    let (name, pieces, why) = one
    assert_true(
      refused_as(why, () => ignore(d.define_symbol(name, pieces, ids))),
      msg=why,
    )
  }
  let placed_as = (
    why : String,
    at : Vec2,
    scale : Double,
    angle : Double,
    answers : Map[String, String],
  ) => {
    refused_as(why, () => {
      ignore(d.place_symbol(mark, sheet, at, ids, scale~, angle~, answers~))
    })
  }
  let none : Map[String, String] = Map([])
  for scale in [0.0099, 100.01, 0.0, -2.0, @double.not_a_number] {
    assert_true(placed_as("scale", o, scale, 0.0, none))
  }
  assert_true(placed_as("it answers `weld`", o, 1.0, 0.0, Map([("weld", "x")])))
  assert_true(
    placed_as("its answer to `rev`", o, 1.0, 0.0, Map([("rev", "a\nb")])),
  )
  assert_true(placed_as("at most 5000 mm", vec2(0.0, 5000.001), 1.0, 0.0, none))
  assert_true(placed_as("its angle", o, 1.0, 1.0e10, none))
  assert_true(
    refused_as("no symbol", () => ignore(d.place_symbol(1UL, sheet, o, ids))),
  )
  assert_true(fails(() => d.place_symbol(mark, 1UL, o, ids)))
}
