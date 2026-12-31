// Ported from crates/engine/src/cmd/drawing_dimension_tests.rs and crates/doc/src/drawing_tests.rs: a
// dimension's own settings.

///|
/// A drawing of the drilled box from above, 1:1, with its sheet's width and its hole's diameter.
priv struct TwoSizes {
  d : Drawing
  width : UInt64
  hole : UInt64
  bodies : Bodies
}

///|
fn box_with_two() -> TwoSizes raise {
  let (_, bodies) = bodies_of(drilled_box)
  let ids = IdSource::seeded(5UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let (d, top) = d.add_base(
    d.sheets[0].id,
    Top,
    Some(vec2(200.0, 150.0)),
    settings,
    bodies,
    ids,
  )
  let pick = (x : Double, y : Double) => {
    d.pick(top, vec2(180.0 + x, 135.0 + y), bodies).unwrap()
  }
  let usual = NewDimension::usual()
  let (d, width) = d.add_dimension(
    top,
    [pick(0.0, 0.0), pick(40.0, 0.0)],
    { ..usual, direction: "horizontal", },
    bodies,
    ids,
  )
  let (d, hole) = d.add_dimension(top, [pick(20.0, 12.0)], usual, bodies, ids)
  { d, width, hole, bodies, }
}

///|
fn dimension_of(d : Drawing, id : UInt64) -> Dimension raise DrawingError {
  for json in d.stored("dimensions") {
    if stored_id(json) == Some(id) {
      return Dimension::read(json)
    }
  }
  raise Invalid("no dimension")
}

///|
test "every setting of a dimension is changed and taken away again" {
  let { d, width, bodies, .. } = box_with_two()
  let none = DimensionChanges::none()
  let next = d.change_dimension(
    width,
    {
      ..none,
      offset_mm: Some(-17.5),
      text_at: Some(Some(vec2(3.0, -20.0))),
      decimals: Some(3),
      text_height_mm: Some(Some(5.0)),
      length_format: Some(Some(FractionalInch(8))),
      override_text: Some("2× {value} {{x}}"),
      first_end: Some(Some(Dot)),
      second_end: Some(Some(Oblique)),
      tolerance: Some(Some(PlusMinus(plus=0.2, minus=0.1))),
    },
    bodies,
  )
  let one = dimension_of(next, width)
  assert_eq(one.offset, -17.5)
  assert_true(one.text is Some({ x: 3.0, y: -20.0, }))
  assert_eq((one.decimals, one.text_height), (3, Some(5.0)))
  assert_eq(one.fraction, Some(8))
  assert_eq(one.override_text, Some("2× {value} {{x}}"))
  assert_true(one.ends is (Some(Dot), Some(Oblique)))
  assert_true(one.tolerance is Some(PlusMinus(0.2, 0.1)))
  let back = next.change_dimension(
    width,
    {
      ..none,
      offset_mm: Some(10.0),
      text_at: Some(None),
      decimals: Some(2),
      text_height_mm: Some(None),
      length_format: Some(None),
      override_text: Some(""),
      first_end: Some(None),
      second_end: Some(None),
      tolerance: Some(None),
      role: Some(Exact),
    },
    bodies,
  )
  guard! back
    .stored("dimensions")
    .iter()
    .find_first(x => stored_id(x) == Some(width))
    is Some(Object(record))
  for
    key in [
      "text_height", "length_format", "override_text", "first_end", "second_end",
      "tolerance",
    ] {
    assert_true(record.get(key) is None)
  }
  assert_eq(record.get("role"), Some(Json::string("exact")))
}

///|
test "a tolerance is given in the drawing's unit and kept in millimetres" {
  let { d, width, bodies, .. } = box_with_two()
  let none = DimensionChanges::none()
  let d = d.set_settings({ ..DrawingSettings::none(), units: Some("in"), })
  let next = d.change_dimension(
    width,
    { ..none, tolerance: Some(Some(Limits(upper=1.6, lower=1.5))), },
    bodies,
  )
  guard! dimension_of(next, width).tolerance is Some(Limits(upper, lower))
  assert_true(near_to(upper, 40.64, 1.0e-12) && near_to(lower, 38.1, 1.0e-12))
  assert_true(
    dimension_of(
      d.change_dimension(
        width,
        { ..none, tolerance: Some(Some(Fit("H7"))), },
        bodies,
      ),
      width,
    ).tolerance
    is Some(Fit("H7")),
  )
}

///|
test "another direction or size is measured anew" {
  let { d, width, hole, bodies, } = box_with_two()
  let none = DimensionChanges::none()
  let radius = d.change_dimension(
    hole,
    { ..none, diameter: Some(false), },
    bodies,
  )
  assert_true(near_to(radius.read_dimension(hole, bodies).value, 5.0, 1.0e-9))
  let true_length = d.change_dimension(
    width,
    { ..none, direction: Some("aligned"), as_model: Some(true), },
    bodies,
  )
  assert_eq(dimension_of(true_length, width).last_good, Some(40.0))
  // Its ends are at one height: there is nothing to measure upwards.
  assert_true(
    fails(() => {
      d.change_dimension(
        width,
        { ..none, direction: Some("vertical"), },
        bodies,
      )
    }),
  )
}

///|
test "what doesn't fit a dimension is refused in the original's words" {
  let { d, width, hole, bodies, } = box_with_two()
  let none = DimensionChanges::none()
  let refused = (id : UInt64, changes : DimensionChanges, why : String) => {
    assert_true(
      refused_as(why, () => ignore(d.change_dimension(id, changes, bodies))),
    )
  }
  refused(width, { ..none, diameter: Some(true), }, "a radial dimension's")
  refused(width, { ..none, other_side: Some(true), }, "is an angle's")
  refused(hole, { ..none, direction: Some("aligned"), }, "has only `diameter`")
  refused(hole, { ..none, remove_targets: [0], }, "`targets` is a set's")
  refused(width, { ..none, as_model: Some(true), }, "measured aligned")
  refused(width, { ..none, decimals: Some(7), }, "at most 6 decimals")
  refused(
    width,
    { ..none, text_height_mm: Some(Some(0.5)), },
    "text height is 1 to 50 mm",
  )
  refused(
    width,
    { ..none, length_format: Some(Some(FractionalInch(3))), },
    "rounds to 1/2",
  )
  for
    one in [
      ("{value", "a `{` on its own"),
      ("value}", "a `}` on its own"),
      ("{size}", "`{size}` is not something"),
    ] {
    refused(width, { ..none, override_text: Some(one.0), }, one.1)
  }
  refused(
    width,
    { ..none, tolerance: Some(Some(PlusMinus(plus=0.1, minus=-0.1))), },
    "must be greater than lower deviation",
  )
  refused(
    width,
    { ..none, tolerance: Some(Some(Fit("h77"))), },
    "fit class must have",
  )
  refused(
    width,
    {
      ..none,
      role: Some(Auxiliary),
      tolerance: Some(Some(PlusMinus(plus=0.1, minus=0.1))),
    },
    "takes no tolerance",
  )
  refused(width + 1UL, none, "no dimension")
}

///|
test "a set's targets are taken out and added by number" {
  let (_, bodies) = bodies_of(drilled_plate)
  let ids = IdSource::seeded(8UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let (d, view) = d.add_base(
    d.sheets[0].id,
    Top,
    Some(vec2(200.0, 150.0)),
    settings,
    bodies,
    ids,
  )
  let pick = (x : Double, y : Double) => {
    d.pick(view, vec2(170.0 + x, 135.0 + y), bodies).unwrap()
  }
  let how = { ..NewDimension::usual(), direction: "horizontal", }
  let picks = [pick(0.0, 0.0), pick(19.0, 10.0), pick(60.0, 0.0)]
  let (d, id) = d.add_dimension_set(view, "ordinate", picks, how, bodies, ids)
  let none = DimensionChanges::none()
  let members = (d : Drawing) => d.read_dimension(id, bodies).members
  let one = d.change_dimension(id, { ..none, remove_targets: [0], }, bodies)
  assert_eq(members(one), [60.0])
  let again = one.change_dimension(
    id,
    { ..none, add_targets: [picks[1]], },
    bodies,
  )
  assert_eq(members(again).length(), 2)
  for
    ask in (
      [
        ([2], "numbers this set's targets, 0 to 1"),
        ([1, 1], "names each target once"),
        ([0, 1], "an ordinate set has 1 to 64 targets"),
      ] : Array[(Array[Int32], String)]) {
    assert_true(
      refused_as(ask.1, () => {
        ignore(
          d.change_dimension(id, { ..none, remove_targets: ask.0, }, bodies),
        )
      }),
    )
  }
  assert_true(
    refused_as("never a tolerance", () => {
      ignore(
        d.change_dimension(
          id,
          { ..none, tolerance: Some(Some(Fit("H7"))), },
          bodies,
        ),
      )
    }),
  )
}
