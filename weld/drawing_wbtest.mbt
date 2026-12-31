///|
let all_conventions : Array[Convention] = [
  IsoA(above=true),
  IsoA(above=false),
  IsoB,
  Aws,
]

///|
fn side_of(kind : Kind, size? : Size) -> SymbolSide {
  { ..SymbolSide::plain(kind), size, }
}

///|
fn fillet(size : Double) -> SymbolSide {
  { ..side_of(Fillet, size=Leg(size)), length_mm: Some(50.0), }
}

///|
fn sides(arrow : SymbolSide?, other : SymbolSide?) -> Symbol {
  {
    arrow_side: arrow,
    other_side: other,
    all_round: false,
    field: false,
    tail: None,
  }
}

///|
fn written(x : Double) -> (String, Double) {
  (shown(x), x)
}

///|
fn measure(text : String, height : Double) -> Double {
  text.iter().count().to_double() * height * 0.6
}

///|
fn drawn(symbol : Symbol, convention : Convention) -> SymbolDrawing raise {
  symbol.draw(convention, written, measure)
}

///|
fn text_at(d : SymbolDrawing, role : Role, other~ : Bool = false) -> String {
  for t in d.letters {
    if t.role == role && (t.other == other || role is TailText) {
      return t.text
    }
  }
  "none"
}

///|
fn refusal(f : () -> Unit raise) -> String {
  try {
    f()
    "accepted"
  } catch {
    Refused(why) => why
    e => e.to_string()
  }
}

///|
fn arcs(d : SymbolDrawing) -> Array[(Vec2, Double, Double, Double)] {
  let all = []
  for mark in d.marks {
    guard mark is Stroke(path, ..) else { continue }
    for seg in path {
      if seg is Arc(center~, radius~, start~, sweep~) {
        all.push((center, radius, start, sweep))
      }
    }
  }
  all
}

///|
test "a groove's sign has its root gap inside and its included angles outside" {
  let v = side_of(SingleVButt)
  let symbol = sides(Some(v), Some(v)).marked(
    Some(2.04),
    Some(50.0),
    Some(60.0),
  )
  for c in [Convention::IsoB, Aws] {
    let d = drawn(symbol, c)
    assert_eq(text_at(d, GapText), "2")
    assert_eq(text_at(d, GapText, other=true), "none")
    assert_eq(text_at(d, AngleText), "50°")
    assert_eq(text_at(d, AngleText, other=true), "60°")
    let at = (role, other) => {
      d.letters
      .iter()
      .find_first(t => t.role == role && t.other == other)
      .unwrap().baseline.y
    }
    assert_true(at(AngleText, false) < at(GapText, false))
    assert_true(at(AngleText, true) > 0.0)
  }
  assert_true(
    symbol.shown().contains("root gap=2 mm, included angle=50 degrees"),
  )
  // A gap of nothing is left off, and a fillet takes neither.
  assert_eq(symbol.marked(Some(0.0), None, None), sides(Some(v), Some(v)))
  let f = sides(Some(fillet(5.0)), None)
  assert_eq(f.marked(Some(2.0), Some(50.0), None), f)
  inspect(
    refusal(() => { ..fillet(5.0), gap_mm: Some(2.0), }.check()),
    content="welding symbol: a root gap belongs to a groove weld",
  )
}

///|
test "a symbol in words keeps every requirement in full" {
  let side : SymbolSide = {
    ..fillet(5.0),
    size: Some(Throat(5.123456789)),
    intermittent: Some({ count: None, pitch_mm: 100.0, }),
    contour: Some(Concave),
  }
  let symbol = {
    ..sides(Some(side), Some(side)),
    field: true,
    tail: Some("135 / WPS-12 / \"inspect\""),
  }
  inspect(
    symbol.shown(),
    content=(
      #|arrow: fillet, throat=5.123456789 mm, length=50 mm, chain pitch=100 mm, concave; other: fillet, throat=5.123456789 mm, length=50 mm, chain pitch=100 mm, concave; field; tail="135 / WPS-12 / \"inspect\""
    ),
  )
  let one = {
    ..fillet(5.0),
    intermittent: Some({ count: Some(3), pitch_mm: 100.0, }),
  }
  for symbol in [sides(Some(one), None), sides(None, Some(one))] {
    assert_true(
      symbol.shown().contains("intermittent count=3, intermittent pitch=100 mm"),
    )
  }
  assert_true(
    sides(Some(one), Some(one))
    .shown()
    .contains("chain count=3, chain pitch=100 mm"),
  )
}

///|
test "sizes and lengths as each standard writes them" {
  let size = (side : SymbolSide, c) => {
    text_at(drawn(sides(Some(side), None), c), SizeText)
  }
  for c in [Convention::IsoA(above=true), IsoA(above=false), IsoB] {
    for kind in [Kind::SquareButt, SingleVButt] {
      assert_eq(size(side_of(kind, size=ButtPenetration(6.25)), c), "6.25")
    }
    let open = {
      ..fillet(5.0),
      intermittent: Some({ count: None, pitch_mm: 100.0, }),
    }
    assert_eq(text_at(drawn(sides(Some(open), None), c), LengthText), "50 (50)")
    assert_eq(
      size(
        side_of(Fillet, size=DeepPenetrationThroat(total=8.0, nominal=5.0)),
        c,
      ),
      "s8 a5",
    )
  }
  assert_eq(size(fillet(5.0), IsoB), "z5")
  assert_eq(size(fillet(5.0), Aws), "5")
  assert_eq(size(side_of(Fillet, size=Throat(5.0)), IsoB), "a5")
  assert_eq(size(side_of(SingleVButt, size=ButtPenetration(5.0)), Aws), "(5)")
  let legs = side_of(Fillet, size=UnequalLegs(first=6.0, second=8.0))
  assert_eq(size(legs, IsoB), "z6×8")
  assert_eq(size(legs, Aws), "(6×8)")
  assert_true(sides(Some(legs), None).shown().contains("second leg=8 mm"))
  // A throat is never turned into a leg.
  for s in [Size::Throat(5.0), DeepPenetrationThroat(total=8.0, nominal=5.0)] {
    inspect(
      refusal(() => ignore(size(side_of(Fillet, size=s), Aws))),
      content="welding symbol: this size meaning has no supported AWS callout; no automatic conversion",
    )
  }
  let open = {
    ..fillet(5.0),
    intermittent: Some({ count: None, pitch_mm: 100.0, }),
  }
  assert_eq(text_at(drawn(sides(Some(open), None), Aws), LengthText), "50-100")
  let three = {
    ..fillet(5.0),
    intermittent: Some({ count: Some(3), pitch_mm: 100.0, }),
  }
  assert_eq(
    text_at(drawn(sides(Some(three), None), IsoB), LengthText),
    "3×50 (50)",
  )
  inspect(
    refusal(() => ignore(drawn(sides(Some(three), None), Aws))),
    content="welding symbol: counted AWS intermittent fillet callouts are not supported; use the semantic text",
  )
  for kind in [Kind::ResistanceSpot, Spot] {
    let row = {
      ..side_of(kind, size=Nominal(6.0)),
      intermittent: Some({ count: Some(5), pitch_mm: 25.0, }),
    }
    let symbol = sides(Some(row), None)
    assert_eq(text_at(drawn(symbol, IsoA(above=false)), LengthText), "5 (25)")
    inspect(
      refusal(() => ignore(drawn(symbol, Aws))),
      content="welding symbol: spots in series have no supported AWS callout; use one symbol per spot",
    )
    inspect(
      refusal(() => { ..row, length_mm: Some(10.0), }.check()),
      content="welding symbol: spots in series are a count and a spacing, with no length",
    )
  }
}

///|
test "what a size means belongs to its shape" {
  for entry in kinds {
    let kind = entry.0
    let takes = (size : Size) => {
      refusal(() => side_of(kind, size~).check()) == "accepted"
    }
    assert_eq(takes(Nominal(5.0)), kind.takes_nominal())
    assert_eq(takes(ButtPenetration(5.0)), kind.is_butt())
    assert_eq(takes(Leg(5.0)), kind is Fillet)
  }
  for v in [@double.not_a_number, @double.infinity, -1.0, 0.0, 1.0e-7, 100001.0] {
    for
      side in [
        side_of(Fillet, size=Leg(v)),
        { ..fillet(5.0), length_mm: Some(v), },
        { ..fillet(5.0), intermittent: Some({ count: None, pitch_mm: v, }), },
      ] {
      assert_true(refusal(() => side.check()) != "accepted")
    }
  }
  for nominal in [@double.not_a_number, 0.0, -1.0, 8.0, 9.0] {
    let size = DeepPenetrationThroat(total=8.0, nominal~)
    assert_true(refusal(() => side_of(Fillet, size~).check()) != "accepted")
  }
}

///|
test "lengths of an intermittent weld leave a gap and match on both sides" {
  let with_pitch = (count : UInt32?, pitch_mm : Double) => {
    ..fillet(5.0),
    intermittent: Some({ count, pitch_mm, }),
  }
  for pitch in [49.0, 50.0, 50.0 + 1.0e-7] {
    assert_true(refusal(() => with_pitch(None, pitch).check()) != "accepted")
  }
  with_pitch(None, 50.0 + 1.0e-6).check()
  inspect(
    refusal(() => with_pitch(Some(1), 100.0).check()),
    content="welding symbol: intermittent count must be at least two",
  )
  inspect(
    refusal(() => { ..with_pitch(Some(3), 100.0), length_mm: None, }.check()),
    content="welding symbol: pitch needs an element length",
  )
  let side = with_pitch(None, 100.0)
  inspect(
    refusal(() => { ..sides(Some(side), None), all_round: true, }.check()),
    content="welding symbol: all-round and intermittent are not combined in this subset",
  )
  inspect(
    refusal(() => sides(Some(side), Some(fillet(5.0))).check()),
    content="welding symbol: continuous and intermittent welds on opposite sides are not supported",
  )
  sides(Some(side), Some(side)).check()
  for other in [with_pitch(Some(4), 100.0), { ..side, length_mm: Some(25.0), }] {
    inspect(
      refusal(() => sides(Some(side), Some(other)).check()),
      content="welding symbol: two-sided intermittent fillets must have matching chain spacing",
    )
  }
}

///|
test "a tail alone is a symbol, and a tail is one plain line" {
  let symbol = { ..sides(None, None), tail: Some("WPS-135"), }
  let d = drawn(symbol, IsoA(above=true))
  assert_eq(d.marks.length(), 2)
  assert_eq(d.letters.length(), 1)
  assert_eq(text_at(d, TailText), "WPS-135")
  inspect(
    refusal(() => { ..sides(None, None), field: true, all_round: true, }.check()),
    content="welding symbol: a note needs a weld kind or a tail",
  )
  for
    text in [
      "", " \t", "x\ny", "x\ry", "x\u{0}y", "x\u{200f}y", "x\u{feff}y", "x\u{202e}y",
      "x\u{2067}y", "x\u{2028}y",
    ] {
    assert_true(
      refusal(() => { ..symbol, tail: Some(text), }.check()) != "accepted",
    )
  }
  { ..symbol, tail: Some("é".repeat(256)), }.check()
  assert_true(
    refusal(() => { ..symbol, tail: Some("é".repeat(257)), }.check()) !=
    "accepted",
  )
  { ..symbol, tail: Some("135 / WPS-α / inspect <&>"), }.check()
}

///|
test "a side stands on its own line in every convention" {
  let symbol = sides(Some(fillet(5.0)), Some(fillet(7.0)))
  let h = 3.5
  for above in [true, false] {
    let sign = if above { 1.0 } else { -1.0 }
    let d = drawn(symbol, IsoA(above~))
    assert_eq(text_at(d, SizeText), "z5")
    assert_eq(text_at(d, SizeText, other=true), "z7")
    for t in d.letters {
      if t.role is SizeText {
        if t.other {
          assert_true(sign * t.baseline.y > 0.6 * h)
        } else {
          assert_true(sign * t.baseline.y < 0.0)
        }
      }
    }
    guard d.marks[1] is Stroke([Line(a~, b~)], dashes=Some((dash, gap, _)), ..) else {
      fail("no dashed line")
    }
    assert_eq(
      (a, b),
      (vec2(0.0, sign * 0.6 * h), vec2(d.length, sign * 0.6 * h)),
    )
    assert_true((dash - 1.2 * h).abs() < 1.0e-12)
    assert_true((gap - 0.3 * h).abs() < 1.0e-12)
  }
  for c in [Convention::IsoB, Aws] {
    for t in drawn(symbol, c).letters {
      if t.role is SizeText {
        assert_eq(t.other, t.baseline.y > 0.0)
      }
    }
  }
  // Two sides that are the same need no dashed line.
  let same = sides(Some(fillet(5.0)), Some(fillet(5.0)))
  assert_eq(drawn(same, IsoA(above=true)), drawn(same, IsoA(above=false)))
}

///|
test "the dashed line starts and ends alike" {
  let bare = sides(Some(side_of(Fillet)), None)
  for h in [1.0, 3.5, 20.0] {
    let d = bare.draw(
      IsoA(above=true),
      written,
      measure,
      height=h,
      width=h / 10.0,
    )
    guard d.marks[1] is Stroke(path, closed=false, dashes=Some(dashes), ..) else {
      fail("no dashed line")
    }
    assert_eq(path, [line(0.0, 0.6 * h, 7.0 * h, 0.6 * h)])
    assert_true((dashes.2 - 0.1 * h).abs() < 1.0e-12)
  }
  let d = { ..bare, all_round: true, }.draw(
    IsoA(above=true),
    written,
    measure,
    height=1.0,
    width=0.1,
  )
  guard d.marks[1] is Stroke(path, dashes=Some(dashes), ..) else {
    fail("no dashed line")
  }
  assert_eq(path, [line(0.3, 0.6, 7.0, 0.6)])
  assert_true((dashes.2 - 0.25).abs() < 1.0e-12)
}

///|
test "every shape is drawn on either side in every convention" {
  for entry in kinds {
    let side = side_of(entry.0)
    for on in [(true, false), (false, true), (true, true)] {
      let symbol = sides(
        if on.0 {
          Some(side)
        } else {
          None
        },
        if on.1 {
          Some(side)
        } else {
          None
        },
      )
      for c in all_conventions {
        let d = drawn(symbol, c)
        assert_true(d.marks.length() >= 2)
        let dashed = d.marks.any(m => m is Stroke(_, dashes=Some(_), ..))
        assert_eq(dashed, c is IsoA(_) && on.0 != on.1 && !entry.0.is_centred())
      }
    }
  }
}

///|
test "shapes, flag, ring and tail are where the standards draw them" {
  let h = 3.5
  assert_eq(Kind::Fillet.strokes(false, 10.0, 0.0, h, -h), [
    (
      [
        line(10.0, 0.0, 10.0, -3.5),
        line(10.0, -3.5, 13.5, 0.0),
        line(13.5, 0.0, 10.0, 0.0),
      ],
      true,
    ),
  ])
  let top = h * 3.0.sqrt() / 2.0
  assert_eq(Kind::SingleVButt.strokes(false, 10.0, 0.0, h, top), [
    ([line(10.0, top, 11.75, 0.0), line(11.75, 0.0, 13.5, top)], false),
  ])
  for
    entry in [
      (Kind::Fillet, 5.0, 5.0),
      (SquareButt, 3.0, 6.0),
      (SingleVButt, 10.0, 5.0),
    ] {
    let (w, h) = entry.0.extent(true, 5.0)
    assert_eq((w, h), (entry.1, entry.2))
  }
  let symbol = {
    ..sides(Some(fillet(5.0)), None),
    all_round: true,
    field: true,
    tail: Some("WPS-12"),
  }
  let d = drawn(symbol, Aws)
  let has = (want : Array[Seg2]) => {
    d.marks.any(m => m is Stroke(path, ..) && path == want)
  }
  assert_true(has([line(0.0, 2.25, 0.0, 6.0)]))
  assert_true(has([line(2.25, 0.0, d.length, 0.0)]))
  assert_true(
    has([
      line(d.length + 5.0, -5.0, d.length, 0.0),
      line(d.length, 0.0, d.length + 5.0, 5.0),
    ]),
  )
  assert_true(arcs(d).any(a => a.0 == vec2(0.0, 0.0) && a.1 == 2.25))
  assert_true(
    d.marks.contains(
      Fill([
        line(0.0, 6.0, 0.0, 3.0),
        line(0.0, 3.0, 5.0, 4.5),
        line(5.0, 4.5, 0.0, 6.0),
      ]),
    ),
  )
}

///|
test "the mark of a face bulges out or in, and blended toes have ISO's sign" {
  for contour in [Contour::Convex, Concave] {
    let side = { ..fillet(5.0), contour: Some(contour), }
    let curves = arcs(drawn(sides(Some(side), Some(side)), Aws))
    assert_eq(curves.length(), 2)
    for curve in curves {
      let (center, radius, start, sweep) = curve
      assert_true((radius - 7.5).abs() < 1.0e-10)
      let y = (t : Double) => center.y + radius * @det.sin(t)
      let chord = (y(start) + y(start + sweep)) / 2.0
      let out = sign_of(chord) * (y(start + sweep / 2.0) - chord)
      assert_eq(out > 0.0, contour is Convex)
    }
  }
  let blended = sides(
    Some({ ..fillet(5.0), contour: Some(ToesBlended), }),
    None,
  )
  assert_eq(arcs(drawn(blended, IsoB)).map(a => a.1), [0.875, 0.875])
  assert_true(
    arcs(drawn(blended, Aws)) is [(_, radius, _, _)] &&
    (radius - 7.5).abs() < 1.0e-9,
  )
  assert_true(blended.shown().contains("toes blended smoothly"))
}

///|
test "round faces curve away from the root, and a weld between sheets lies on the line" {
  for entry in [(Kind::FlareVButt, 2), (FlareBevelButt, 1)] {
    let side = side_of(entry.0, size=ButtPenetration(4.0))
    for c in [Convention::IsoB, Aws] {
      let all = arcs(drawn(sides(Some(side), Some(side)), c))
      assert_eq(all.length(), 2 * entry.1)
      for a in all {
        assert_true(a.0.y.abs() < 1.0e-12)
        assert_true((a.3.abs() - HALF_PI).abs() < 1.0e-12)
      }
    }
  }
  for kind in [Kind::ResistanceSpot, ResistanceSeam] {
    let d = drawn(sides(Some(side_of(kind, size=Nominal(6.0))), None), IsoB)
    assert_true(arcs(d)[0].0.y.abs() < 1.0e-12)
    assert_eq(text_at(d, SizeText), "6")
  }
}

///|
test "a stake stands on its point, with its width at the sheets" {
  let seam = side_of(Seam, size=Nominal(2.4))
  let symbol = sides(Some(seam), Some(fillet(5.0)))
  assert_eq(symbol.as_stake(None).arrow_side, Some(side_of(Stake)))
  let stake = symbol.as_stake(Some(1.62))
  assert_eq(stake.arrow_side, Some(side_of(Stake, size=Nominal(1.62))))
  assert_eq(stake.other_side, Some(fillet(5.0)))
  let one = { ..stake, other_side: None, }
  let d = drawn(one, IsoB)
  let triangle = d.marks
    .iter()
    .find_first(m => m is Stroke([_, _, _], closed=true, ..))
    .unwrap()
  guard triangle is Stroke([Line(b=point, ..), _, Line(a~, b~)], ..) else {
    fail("not a triangle")
  }
  assert_eq(point.y, 0.0)
  assert_eq(a.y, b.y)
  assert_true((a.y.abs() - 2.0 * (a.x - b.x).abs()).abs() < 1.0e-9)
  assert_eq(text_at(d, SizeText), "1.62")
  // AWS has no sign for it: a seam's.
  assert_eq(arcs(drawn(one, Aws)).length(), 1)
}

///|
test "styles, measures and written numbers out of range are refused" {
  let symbol = sides(Some(fillet(5.0)), None)
  for h in [@double.not_a_number, @double.infinity, -1.0, 0.0, 0.99, 20.01] {
    inspect(
      refusal(() => {
        ignore(symbol.draw(Aws, written, measure, height=h, width=0.1))
      }),
      content="welding symbol: paper height must be 1 to 20 mm",
    )
  }
  for w in [@double.not_a_number, @double.infinity, -1.0, 0.0, 0.009, 1.0] {
    inspect(
      refusal(() => ignore(symbol.draw(Aws, written, measure, width=w))),
      content="welding symbol: line width must be 0.01 mm to one quarter of height",
    )
  }
  for w in [@double.not_a_number, @double.infinity, -1.0, 0.0, 1000.1] {
    inspect(
      refusal(() => ignore(symbol.draw(Aws, written, (_, _) => w))),
      content="welding symbol: text metric must be finite, positive and at most 1000 mm",
    )
  }
  for
    bad in [
      ("", 1.0),
      ("12\n34", 1.0),
      ("12\u{200f}", 1.0),
      ("5", 0.0),
      ("5", @double.not_a_number),
      ("1".repeat(129), 1.0),
    ] {
    assert_true(
      refusal(() => ignore(symbol.draw(IsoB, _ => bad, measure))) != "accepted",
    )
  }
  let whole = (x : Double) => (shown(x.round()), x.round())
  let near = {
    ..fillet(5.0),
    length_mm: Some(50.2),
    intermittent: Some({ count: None, pitch_mm: 50.4, }),
  }
  inspect(
    refusal(() => ignore(sides(Some(near), None).draw(Aws, whole, measure))),
    content="welding symbol: formatted pitch must exceed the formatted element length",
  )
  let deep = side_of(Fillet, size=DeepPenetrationThroat(total=6.4, nominal=5.6))
  inspect(
    refusal(() => ignore(sides(Some(deep), None).draw(IsoB, whole, measure))),
    content="welding symbol: formatted total throat must exceed the formatted nominal throat",
  )
}

///|
test "a saved symbol reads back the same, and unknown fields are refused" {
  let symbol = {
    ..sides(
      Some(side_of(Fillet, size=DeepPenetrationThroat(total=8.0, nominal=5.0))),
      Some({ ..side_of(SingleVButt), gap_mm: Some(2.0), angle_deg: Some(60.0), }),
    ),
    tail: Some("135"),
  }
  let text = symbol.to_json().stringify()
  assert_eq(Symbol::read(@json.parse(text)), symbol)
  let typo = text.replace(old="\"length_mm\":null", new="\"lenght\":1")
  inspect(
    refusal(() => ignore(Symbol::read(@json.parse(typo)))),
    content="unknown field `lenght`, expected one of `kind`, `size`, `length_mm`, `intermittent`, `contour`, `gap_mm`, `angle_deg`",
  )
  inspect(
    refusal(() => {
      ignore(Size::read({ "kind": "deep_penetration_throat", "mm": 8 }))
    }),
    content="invalid type: integer `8`, expected struct variant Size::DeepPenetrationThroat",
  )
}
