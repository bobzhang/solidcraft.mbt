// What a check of a drawing finds, by the cases of crates/engine/src/cmd/drawing_check_tests.rs.

///|
/// A plate of 100 × 60 × 10 mm with a 2 mm chamfer on its top front edge: as built, with the
/// chamfer suppressed, or without it.
fn a_chamfered_plate(chamfer : String) -> @build.Model raise {
  let steps = [a_box(1, "0,0,0", (100.0, 60.0, 10.0), "new_body")]
  if chamfer != "gone" {
    steps.push(
      "{\"id\":2,\"name\":\"Chamfer\",\"type\":\"chamfer\",\"suppressed\":\{chamfer == "suppressed"},\"edges\":[[50,0,10]],\"edge_names\":[\"F1:+z|F1:-y\"],\"distance\":\"2\",\"measure\":\"exact\"}",
    )
  }
  hole_model(steps)
}

///|
/// The findings as text: what, of what kind of thing, and its id.
fn found_in(check : DrawingCheck) -> Array[String] {
  check.findings.map(f => "\{f.kind.name()} \{f.object.name()} \{f.id}")
}

///|
/// The bodies of a design, or why there are none.
fn reader(model : @build.Model) -> () -> Result[Bodies, DrawingError] {
  () => Ok(Bodies::of(model)) catch { e => Err(e) }
}

///|
fn Drawing::reviewed(
  self : Drawing,
  model : @build.Model,
) -> DrawingCheck raise {
  let subject = Subject::of(model)
  self.review(
    self.sheets.map(s => s.id),
    model,
    reader(model),
    () => Ok(subject),
    test_letters(),
  )
}

///|
test "a dimension whose edge is gone is lost, and suppressed with its feature" {
  let model = a_chamfered_plate("built")
  let bodies = Bodies::of(model)
  let ids = IdSource::seeded(3UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let sheet = d.sheets[0].id
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let (d, front) = d.add_base(
    sheet,
    Front,
    Some(vec2(200.0, 150.0)),
    settings,
    bodies,
    ids,
  )
  let at = (z : Double) => {
    d.pick(front, vec2(210.0, 145.0 + z), bodies).unwrap()
  }
  let measure = (d : Drawing, edge : Picked) => {
    d.add_dimension(front, [edge], NewDimension::usual(), bodies, ids)
  }
  let (d, width) = measure(d, at(0.0))
  let (d, on_chamfer) = measure(d, at(8.0))
  let check = d.reviewed(model)
  assert_eq(found_in(check), [])
  assert_eq(check.coverage.map(c => (c.name, c.covered)), [
    ("Box1", Yes),
    ("Chamfer", Yes),
  ])
  assert_eq(check.coverage[0].by, [(ObjectKind::Dimension, width)])
  let gone = d.reviewed(a_chamfered_plate("gone"))
  assert_eq(found_in(gone), ["lost dimension \{on_chamfer}"])
  // It named the chamfer, which is no longer in the design.
  assert_eq(gone.coverage.map(c => c.by.map(b => b.1)), [[width]])
  let without = d.reviewed(a_chamfered_plate("suppressed"))
  assert_eq(found_in(without), ["suppressed dimension \{on_chamfer}"])
  assert_eq(without.coverage[1].covered, NotApplicable)
  assert_eq(without.coverage[1].why, Some("it is suppressed"))
  // Without a dimension the chamfer is not covered.
  let less = d.remove_dimension(on_chamfer).reviewed(model)
  assert_eq(less.coverage.map(c => c.covered), [Yes, No])
  // Where a view can't be drawn, what it shows isn't known.
  let subject = Subject::of(model)
  let undrawn = d
    .remove_dimension(on_chamfer)
    .review(
      [sheet],
      model,
      () => Err(NotYet("a view of this")),
      () => Ok(subject),
      test_letters(),
    )
  assert_eq(undrawn.coverage.map(c => c.covered), [Yes, Unknown])
  assert_eq(undrawn.findings.filter(f => f.object is View).map(f => f.kind), [
    FindingKind::NotCovered,
  ])
  // A typed text hides the number unless it shows it.
  let typed = (text : String) => {
    found_in(d.set_dimension(width, text~).reviewed(model))
  }
  assert_eq(typed("about 100"), ["overridden dimension \{width}"])
  assert_eq(typed("2x {value}"), [])
}

///|
test "rows without a balloon, views over each other and off the sheet" {
  let (model, bodies) = bodies_of(plates_and_pin())
  let ids = IdSource::seeded(5UL)
  let subject = Subject::of(model)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let sheet = d.sheets[0].id
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let view = (d : Drawing, at : Vec2) => {
    d.add_base(sheet, Front, Some(at), settings, bodies, ids)
  }
  let middle = vec2(200.0, 150.0)
  let (d, front) = view(d, middle)
  let (d, list) = d.add_parts_list(
    sheet,
    ListLook::usual(),
    () => Ok(subject),
    Some(test_letters()),
    ids,
  )
  let check = d.reviewed(model)
  assert_eq(check.findings.map(f => (f.kind, f.id, f.item)), [
    (FindingKind::NotBallooned, list, Some("1")),
    (NotBallooned, list, Some("2")),
  ])
  let plate = d
    .pick(front, middle + vec2(35.0 - 47.0, 10.0 - 20.0), bodies)
    .unwrap()
  let (d, _) = d.add_balloon(front, plate, vec2(230.0, 210.0), ids)
  assert_eq(d.reviewed(model).findings.map(f => f.item), [Some("2")])
  // One view half over the first, and off the sheet when moved down.
  let (d, other) = view(d, middle + vec2(40.0, 0.0))
  let over = d.reviewed(model).findings.filter(f => f.kind is OverlappingViews)
  assert_eq(over.length(), 2)
  assert_true(
    over.iter().find_first(f => f.id == front).unwrap().why ==
    "its boundary overlaps views: \{encode_id(other)}",
  )
  let off = d.move_view(other, vec2(100.0, 10.0)).reviewed(model).findings
  assert_eq(
    off.filter(f => !(f.kind is NotBallooned)).map(f => (f.kind, f.id)),
    [(FindingKind::OutsideSheet, other)],
  )
}

///|
test "a frame without its datum, and two datums of one letter" {
  let (d, front, edge, _, _, ids) = a_toleranced()
  let model = @build.Model::open(@utf8.encode(plates_and_pin()))
  let (d, a) = d.add_datum_feature(front, Picked(edge), vec2(150.0, 190.0), ids)
  let (d, frame) = d.add_feature_frame(
    front,
    Picked(edge),
    vec2(150.0, 210.0),
    a_parallelism,
    ids,
  )
  let kinds = (d : Drawing) => {
    d.reviewed(model).findings
    .filter(f => f.object is (FeatureFrame | DatumFeature))
    .map(f => (f.kind, f.id))
  }
  assert_eq(kinds(d), [])
  assert_eq(kinds(d.set_datum_letters(a, "K")), [
    (FindingKind::MissingDatum, frame),
  ])
}

///|
test "who made a named face" {
  for
    one in [
      ("F1:+x", Some(1UL)),
      ("F9:bore:side:0", Some(9UL)),
      ("F2:blend(F1:-y|F1:-z)", Some(2UL)),
      ("F2:inner(F1:+x@F7.1)", Some(2UL)),
      ("F1:side@F3.1@F12.2", Some(12UL)),
      ("F1:+z#[F1:+x,F9:side@F4.1]", Some(1UL)),
      ("Body1:face:3", None),
      ("", None),
      ("F1", None),
      ("F1:inner:F1:inner:", None),
    ] {
    assert_eq(face_maker(one.0), one.1)
  }
  assert_eq(edge_makers("F2:blend(F1:-y|F1:-z)|F3:side@F5.1"), [2UL, 5UL])
}

///|
test "a view of nothing is told, and its sheet can still be written" {
  let (_, bodies) = bodies_of(plates_and_pin())
  let ids = IdSource::seeded(5UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let sheet = d.sheets[0].id
  let (d, front) = d.add_base(
    sheet,
    Front,
    None,
    ViewSettings::none(),
    bodies,
    ids,
  )
  let empty = hole_model([])
  assert_eq(found_in(d.reviewed(empty)), ["nothing_shown view \{front}"])
  let picture = d.picture(
    sheet,
    reader(empty),
    () => Err(Invalid("no subject")),
    Some(test_letters()),
  )
  assert_eq(picture.left_out, [
    "the lines of a view (the view's source has no bodies)",
  ])
  assert_true(picture.to_svg().contains("<svg"))
}

///|
test "empty fields of a title block, and text typed over a value" {
  let model = a_chamfered_plate("built")
  let ids = IdSource::seeded(4UL)
  guard! built_in_template("iso-a4-part") is Some(template)
  let d = Drawing::from_template(template, "Mine", [], ids)
  let sheet = d.sheets[0].id
  let part = (key : String) => {
    [
      Json::object({
        "field": { "source": "component", "key": Json::string(key) },
      }),
    ]
  }
  // Every cell but two is words, then the material and the part number.
  let mut d = with_sheet(d, 0, sheet => sheet.remove("title_block_overrides"))
  guard! d.sheets[0].title_block is Some(block)
  let values = block.cells
    .filter(cell => cell.kind is Value(_))
    .map(c => c.name)
  for i, name in values {
    d = with_cell(d, name, cell => {
      guard cell.get("kind")
        is Some(Object({ "text": Object(value), .. } as kind)) else {
        return
      }
      let value = value.copy()
      value["content"] = match i {
        0 => Json::array(part("part_number"))
        1 => Json::array(part("material"))
        _ => [{ "text": "Words" }]
      }
      let kind = kind.copy()
      kind["text"] = Json::object(value)
      cell["kind"] = Json::object(kind)
    })
  }
  let check = d.reviewed(model)
  assert_eq(
    check.findings.map(f => (f.kind, f.object, f.id, f.cell, f.field)),
    [
      (
        FindingKind::EmptyField,
        ObjectKind::TitleBlock,
        sheet,
        Some(values[0]),
        Some("component.part_number"),
      ),
    ],
  )
  // Typed into the empty cell it fills it; typed over the material it hides that.
  let typed = with_sheet(d, 0, fields => {
    fields["title_block_overrides"] = Json::object(
      Map([(values[0], Json::string("P-7")), (values[1], Json::string("Steel"))]),
    )
  })
  let found = typed.reviewed(model).findings
  assert_eq(found.map(f => (f.kind, f.cell)), [
    (FindingKind::Overridden, Some(values[1])),
  ])
  assert_true(
    found[0].why.has_prefix("its typed text \"Steel\" hides its value \""),
  )
}
