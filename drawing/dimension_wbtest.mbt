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

///|
/// A box a ring cuts, whose faces from the ring have names that differ in a number alone.
let ringed_box : String =
  #|{"format":"solidcraft/98","name":"Ring","units":"mm","next_id":4,"params":[],"features":[
  #|{"length":"35","width":"41","height":"21","corner":[0,0,0],"operation":"new_body","type":"box","id":1,"name":"Box1","suppressed":false,"param_names":["d1","d2","d3"],"body_names":["Body1"]},
  #|{"type":"torus","center":[23.5,38,19],"major":"11","minor":"5","operation":"intersect","id":3,"name":"Torus1","suppressed":false,"param_names":["d5","d6"],"name_kept_by":[]}]}

///|
test "a corner named by faces' numbers is told by the saved value alone" {
  let (_, bodies) = bodies_of(ringed_box)
  let ids = IdSource::seeded(6UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let (d, front) = d.add_base(
    d.sheets[0].id,
    Front,
    Some(vec2(200.0, 150.0)),
    settings,
    bodies,
    ids,
  )
  let view = d.resolve(front)
  let named = bodies.named(bodies.parts[0])
  // The corners on the plane x = 35 between two of the ring's faces.
  let ring = []
  for i in 0..<named.count() {
    let name = named.name(i)
    if !(name.contains("F3:face:") && !name.contains("F1:")) {
      continue
    }
    if named.ends(i) is Some((a, b)) {
      let end = if near_to(a.x, 35.0, 1.0e-9) { a } else { b }
      let (one, other) = name.split_once("|").unwrap()
      ring.push(
        (
          [name, "F1:+x|\{one}", "F1:+x|\{other}"].map(n => Json::string(n)),
          end,
        ),
      )
    }
  }
  assert_eq(ring.length(), 2)
  let corner = (edges : Array[Json]) => {
    (
      { "body": "Body1", "origin_feature": 1, "edges": Json::array(edges) } :
      Json)
  }
  let top = []
  for i in 0..<named.count() {
    let at = vec3(35.0, 41.0, 21.0)
    if named.ends(i) is Some((a, b)) &&
      (a.dist(at) < 1.0e-9 || b.dist(at) < 1.0e-9) {
      top.push(Json::string(named.name(i)))
    }
  }
  let plain = corner(top)
  let measured = (a : Json, b : Json, saved : Json) => {
    let record : Map[String, Json] = Map([
      ("id", "0000000000001"),
      ("view", id_json(front)),
      (
        "kind",
        {
          "linear": {
            "a": a,
            "b": b,
            "direction": "vertical",
            "reading": "projected",
          },
        },
      ),
      ("offset_mm", 10),
      ("text", "centred"),
      ("decimals", 2),
      ("last_good", saved),
    ])
    bodies.measured(Dimension::read(Json::object(record)), view)
  }
  // Whichever of the two is named, the saved height tells which is meant.
  for one in ring {
    for meant in ring {
      let height = 21.0 - meant.1.z
      let found = measured(plain, corner(one.0), number(height))
      assert_true(found.points[1].dist(meant.1) < 1.0e-9)
    }
    // A height of neither, or none saved, tells nothing.
    assert_true(fails(() => measured(plain, corner(one.0), number(9.0))))
    assert_true(fails(() => measured(plain, corner(one.0), Json::null())))
  }
  // Both ends doubtful: each way round reads the same height, so neither is taken.
  let (a, b) = (ring[0], ring[1])
  let height = (a.1.z - b.1.z).abs()
  assert_true(fails(() => measured(corner(a.0), corner(b.0), number(height))))
}

///|
test "dimensions keep the standard they are written in when another sheet comes first" {
  let (_, bodies) = bodies_of(drilled_box)
  let ids = IdSource::seeded(8UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let (bare, top) = d.add_base(
    d.sheets[0].id,
    Top,
    Some(vec2(200.0, 150.0)),
    settings,
    bodies,
    ids,
  )
  let edge = bare.pick(top, vec2(200.0, 135.0), bodies).unwrap()
  let how = { ..NewDimension::usual(), decimals: 2, }
  let (written, _) = bare.add_dimension(top, [edge], how, bodies, ids)
  let ansi_first = (d : Drawing) => {
    let (d, letter) = d.add_sheet("Letter", a_sheet("ansi_b"), None, ids)
    d.order_sheets(
      [letter, ..d.sheets.map(s => s.id).filter(id => id != letter)],
    )
  }
  // 40 mm stays 40.00, and isn't written as 40.
  let turned = ansi_first(written)
  assert_false(turned.is_asme())
  assert_true(turned.number_format(1.0).trailing_zeros)
  assert_true(
    turned.record.get("gdt_standard")
    is Some(String("iso1101_2017_iso5459_2024")),
  )
  // Nothing is written in it yet: the first sheet's.
  assert_true(ansi_first(bare).is_asme())
}
