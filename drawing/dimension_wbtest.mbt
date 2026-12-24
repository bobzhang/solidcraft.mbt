// Numbers from the tests of crates/doc/src/display_units.rs and length_format.rs, and what the
// app writes for the same dimensions.

///|
fn numbers(x : Double, decimals : Int32) -> (String, String) {
  let read = (half_even : Bool) => {
    shown_value(x, 1.0, decimals, { ..plain_numbers, half_even, }).unwrap().0
  }
  (read(true), read(false))
}

///|
test "ties go to the even digit or away from zero" {
  debug_inspect(
    [
      numbers(0.125, 2),
      numbers(0.375, 2),
      numbers(12.5, 0),
      numbers(-12.5, 0),
      numbers(13.5, 0),
      numbers(2.675, 2),
      numbers(2.665, 2),
      numbers(1.005, 2),
      numbers(0.285, 2),
    ],
    content=(
      #|[
      #|  ("0.12", "0.13"),
      #|  ("0.38", "0.38"),
      #|  ("12", "13"),
      #|  ("−12", "−13"),
      #|  ("14", "14"),
      #|  ("2.68", "2.68"),
      #|  ("2.66", "2.67"),
      #|  ("1.00", "1.01"),
      #|  ("0.28", "0.29"),
      #|]
    ),
  )
}

///|
test "groups, commas and dropped zeros" {
  let house = {
    ..plain_numbers,
    comma: true,
    groups: true,
    leading_zero: false,
    trailing_zeros: false,
  }
  assert_eq(shown_value(12345.5, 1.0, 2, house).unwrap().0, "12\u{202f}345,5")
  assert_eq(shown_value(0.5, 1.0, 2, house).unwrap().0, ",5")
  assert_eq(shown_value(0.0, 1.0, 2, house).unwrap().0, "0")
  assert_true(shown_value(1.0e13, 1.0, 2, house) is None)
}

///|
test "inches in fractions" {
  assert_eq(fractional_inches(3.9375, 16), Some("3 15/16"))
  assert_eq(fractional_inches(0.5, 16), Some("1/2"))
  assert_eq(fractional_inches(-1.25, 8), Some("-1 1/4"))
  assert_eq(fractional_inches(-0.001, 8), Some("0"))
  assert_eq(fractional_inches(2.0e9, 8), None)
}

///|
test "a typed text holds the measured number where it says so" {
  debug_inspect(
    [
      text_pieces("2x {value} typ."),
      text_pieces("{{a}} {value}"),
      text_pieces("{x} {value}"),
    ],
    content=(
      #|[
      #|  [Some("2x "), None, Some(" typ.")],
      #|  [Some("{a} "), None],
      #|  [Some("{x} {value}")],
      #|]
    ),
  )
}

///|
fn shown_text(
  kind : Json,
  value : Double,
  more : Map[String, Json],
) -> String raise {
  let record : Map[String, Json] = Map([
    ("id", "0000000000001"),
    ("view", "0000000000002"),
    ("kind", kind),
    ("offset_mm", 10),
    ("text", "centred"),
    ("decimals", 2),
  ])
  for key, json in more {
    record[key] = json
  }
  let d = Dimension::read(Json::object(record))
  match
    d.shown(value, { mm: 1.0, decimals: 2, fraction: 0, format: plain_numbers, }) {
    Plain(text) => text
    Stacked(before, upper, lower, after, ..) =>
      "\{before} [\{upper} \{lower}] \{after}"
  }
}

///|
test "what dimensions say" {
  let edge : Json = { "body": "Body1", "origin_feature": 1, "name": "F1:side" }
  let round : Json = { "radial": { "edge": edge, "diameter": true } }
  let length : Json = {
    "length": { "edge": edge, "direction": "aligned", "reading": "projected" },
  }
  assert_eq(shown_text(round, 12.0, {}), "Ø12.00")
  assert_eq(shown_text(length, -0.001, {}), "0.00")
  assert_eq(shown_text(length, 5.0, { "role": "auxiliary" }), "(5.00)")
  assert_eq(
    shown_text(round, 5.0, { "tolerance": { "fit": "H7" } }),
    "Ø5.00 H7",
  )
  assert_eq(
    shown_text(length, 5.0, { "tolerance": { "plus": 0.1, "minus": 0.1 } }),
    "5.00 ±0.10",
  )
  assert_eq(
    shown_text(round, 5.0, { "tolerance": { "plus": 0.2, "minus": 0.05 } }),
    "Ø5.00 [+0.20 −0.05] ",
  )
  assert_eq(
    shown_text(length, 5.0, { "tolerance": { "plus": 0.125, "minus": 0 } }),
    "5.00 [+0.125 0] ",
  )
  assert_eq(
    shown_text(round, 5.0, { "tolerance": { "upper": 5.1, "lower": 4.9 } }),
    "Ø [5.10 4.90] ",
  )
}

///|
test "a kind of dimension that isn't drawn is said by name" {
  let kind : Json = { "ordinate": {} }
  let said = (shown_text(kind, 1.0, {}) : String) catch { e => "\{e}" }
  assert_true(said.contains("ordinate dimensions"))
}

///|
test "edges with like names are told apart by the saved value or not at all" {
  let (_, bodies) = bodies_of(drilled_box)
  let part = bodies.parts[0]
  let named = bodies.named(part)
  // Every edge of the box is found again by its own name, whole.
  for i in 0..<named.count() {
    let found = bodies.matching(part, named.name(i))
    assert_true(found.whole)
    assert_true(found.pieces.length() == 1)
  }
  let gone = try bodies.matching(part, "F9:side|F9:top") catch {
    e => e.message()
  } noraise {
    _ => "found"
  }
  assert_eq(gone, "edge `F9:side|F9:top` no longer exists")
}

///|
test "a dimension is made of what is picked on a view" {
  let (_, bodies) = bodies_of(drilled_box)
  let ids = IdSource::seeded(5UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let sheet = d.sheets[0].id
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let (d, top) = d.add_base(
    sheet,
    Top,
    Some(vec2(200.0, 150.0)),
    settings,
    bodies,
    ids,
  )
  // The box is 40 by 30 round the view's middle; the hole's middle is at (15, 12) of it.
  let at = (x : Double, y : Double) => vec2(180.0 + x, 135.0 + y)
  let pick = (x : Double, y : Double) => d.pick(top, at(x, y), bodies).unwrap()
  assert_eq(pick(20.0, 0.4).kind, "edge")
  assert_eq(pick(0.3, 0.2).kind, "corner")
  assert_eq(pick(20.2, 12.0).kind, "circle")
  assert_true(d.pick(top, at(30.0, 20.0), bodies) is None)
  let add = (picks : Array[Picked], how : NewDimension) => {
    let (next, id) = d.add_dimension(top, picks, how, bodies, ids)
    let (_, read) = next.dimensions_on(sheet)[0]
    let made = read.unwrap_or_error()
    assert_eq(made.id, id)
    (next, made)
  }
  let usual = NewDimension::usual()
  let (_, length) = add([pick(20.0, 0.0)], {
    ..usual,
    at: Some(at(21.0, -12.0)),
  })
  assert_eq(length.last_good, Some(40.0))
  assert_eq(length.offset, -12.0)
  assert_true(length.text is None)
  let (_, hole) = add([pick(20.0, 12.0)], usual)
  assert_true(hole.kind is Radial(_, diameter=true))
  assert_true(near_to(hole.last_good.unwrap(), 10.0, 1.0e-9))
  let (_, far) = add([pick(0.0, 0.0), pick(20.0, 12.0)], {
    ..usual,
    direction: "horizontal",
  })
  assert_true(near_to(far.last_good.unwrap(), 15.0, 1.0e-9))
  let (_, wide) = add([pick(20.0, 0.0), pick(30.0, 30.0)], usual)
  assert_eq(wide.last_good, Some(30.0))
  let (sheeted, angle) = add([pick(20.0, 0.0), pick(0.0, 20.0)], usual)
  assert_true(near_to(angle.last_good.unwrap(), PI / 2.0, 1.0e-12))
  // It goes with its view, by itself, or is changed.
  assert_eq(sheeted.remove_view(top).stored("dimensions").length(), 0)
  assert_eq(sheeted.remove_dimension(angle.id).stored("dimensions").length(), 0)
  let told = sheeted.set_dimension(angle.id, decimals=0, text="{value} typ.")
  let (_, read) = told.dimensions_on(sheet)[0]
  assert_eq(read.unwrap_or_error().override_text, Some("{value} typ."))
  assert_true(fails(() => sheeted.set_dimension(angle.id, decimals=9)))
}
