// Ported from crates/engine/tests/unit/cmd/drawing_object_tests.rs, with the answers of inspect and
// status beside them.

///|
/// A 100 by 80 by 20 plate on an A3 sheet: its front view at (140, 180), 1:2, a right view beside it,
/// and a dimension of the front view's top edge.
fn plate_sheet() -> (Drawing, @build.Model, Bodies, Array[UInt64], IdSource) raise {
  let model = hole_model([a_box(1, "0,0,0", (100.0, 80.0, 20.0), "new_body")])
  let bodies = Bodies::of(model)
  let ids = IdSource::seeded(11UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let (d, front) = d.add_base(
    d.sheets[0].id,
    Front,
    Some(vec2(140.0, 180.0)),
    { ..ViewSettings::none(), scale: Some(Scale::new(1.0, 2.0)), },
    bodies,
    ids,
  )
  let (d, right) = d.add_projected(front, Side(Right), None, bodies, ids)
  guard! d.pick(front, vec2(140.0, 185.0), bodies) is Some(top)
  let (d, dimension) = d.add_dimension(
    front,
    [top],
    { ..NewDimension::usual(), at: Some(vec2(140.0, 195.0)), },
    bodies,
    ids,
  )
  (d, model, bodies, [d.sheets[0].id, front, right, dimension], ids)
}

///|
fn shown_as(d : Drawing, sheet : UInt64, bodies : Bodies) -> SheetPicture raise {
  d.picture(
    sheet,
    () => Ok(bodies),
    () => Err(Invalid("no design")),
    Some(test_letters()),
  )
}

///|
/// What `inspect` answers for `id`.
fn asked(
  d : Drawing,
  id : UInt64,
  sheet : UInt64,
  model : @build.Model,
  bodies : Bodies,
) -> Map[String, Json] raise {
  guard! d.inspect(id, shown_as(d, sheet, bodies), model, () => Ok(bodies), () => {
      Err(Invalid("no design"))
    })
    is Object(told)
  told
}

///|
/// The middle of a dimension's text on the sheet.
fn text_middle(told : Map[String, Json]) -> Vec2 {
  guard! told.get("layout")
    is Some(Object({ "text_boxes": Array([Array(corners), ..]), .. }))
  let mut sum = vec2(0.0, 0.0)
  for corner in corners {
    guard! corner is Array([Number(x, ..), Number(y, ..)])
    sum = sum + vec2(x, y)
  }
  sum.scale(0.25)
}

///|
test "things on a sheet move by one way together, and what sits on another stays" {
  let (d, model, bodies, at, ids) = plate_sheet()
  let (sheet, front, right, _) = (at[0], at[1], at[2], at[3])
  let look = NoteLook::usual()
  let (d, note) = d.add_sheet_note(
    sheet,
    vec2(300.0, 230.0),
    "DEBURR",
    look,
    ids,
  )
  let (d, table) = d.add_revision_table(
    sheet,
    () => Err(Invalid("no design")),
    Some(test_letters()),
    ids,
  )
  let (d, row) = d.add_revision(Map([]), ids)
  let (d, tag) = d.add_revision_tag(row, sheet, vec2(100.0, 50.0), ids)
  let centre = d.view_centre(right)
  guard! d.pick(right, centre + vec2(0.0, 5.0), bodies) is Some(top)
  let (d, side) = d.add_dimension(
    right,
    [top],
    { ..NewDimension::usual(), at: Some(centre + vec2(0.0, 15.0)), },
    bodies,
    ids,
  )
  let before = text_middle(asked(d, side, sheet, model, bodies))
  let by = vec2(5.0, -3.0)
  let made = d.move_objects(
    [note, table, tag, side],
    by,
    bodies,
    test_letters(),
  )
  assert_true(made.stayed.is_empty())
  assert_eq(made.moved.length(), 4)
  let now = made.drawing
  assert_eq(now.note_place(note), d.note_place(note) + by)
  let after = text_middle(asked(now, side, sheet, model, bodies))
  assert_true(after.dist(before + by) < 1.0e-6)
  let box = (d : Drawing) => {
    guard! shown_as(d, sheet, bodies).tables is [shown]
    shown.box.min
  }
  assert_true(box(now).dist(box(d) + by) < 1.0e-9)
  // The table keeps its corner.
  guard! now.stored("tables") is [Object({ "place": Object(place), .. })]
  assert_true(place.contains("anchor"))
  assert_eq(now.view_centre(front), d.view_centre(front))
}

///|
test "a view takes what sits on it once, and the views lined up with it follow" {
  let (d, model, bodies, at, ids) = plate_sheet()
  let (sheet, front, right, dimension) = (at[0], at[1], at[2], at[3])
  let middle = (d : Drawing) => {
    text_middle(asked(d, dimension, sheet, model, bodies))
  }
  let by = vec2(10.0, 4.0)
  let made = d.move_objects([front, dimension], by, bodies, test_letters())
  assert_eq(made.moved.length(), 3)
  let now = made.drawing
  assert_eq(now.view_centre(front), d.view_centre(front) + by)
  // The right view keeps its own place along the line and follows across it.
  assert_true(
    now.view_centre(right).dist(d.view_centre(right) + vec2(0.0, 4.0)) < 1.0e-9,
  )
  assert_true(middle(now).dist(middle(d) + by) < 1.0e-6)
  // What is asked for on a view that only followed still ends `by` from where it was.
  let centre = d.view_centre(right)
  guard! d.pick(right, centre + vec2(0.0, 5.0), bodies) is Some(top)
  let (d, note) = d.add_view_note(
    right,
    centre + vec2(20.0, 30.0),
    "HERE",
    [top],
    NoteLook::usual(),
    bodies,
    ids,
  )
  let made = d.move_objects([front, note], by, bodies, test_letters())
  assert_true(
    made.drawing.note_place(note).dist(d.note_place(note) + by) < 1.0e-9,
  )
  assert_true(
    refused_as("nothing", () => {
      ignore(d.move_objects([77UL], by, bodies, test_letters()))
    }),
  )
  assert_true(
    refused_as("a finite way", () => {
      ignore(
        d.move_objects([], vec2(@double.infinity, 0.0), bodies, test_letters()),
      )
    }),
  )
}

///|
test "a dimension, a view and what a place would give are told" {
  let (d, model, bodies, at, _) = plate_sheet()
  let (sheet, front, _, dimension) = (at[0], at[1], at[2], at[3])
  let told = asked(d, dimension, sheet, model, bodies)
  assert_eq(told.get("status"), Some(Json::string("ok")))
  assert_true(told.get("value") is Some(Number(100.0, ..)))
  assert_eq(told.get("text"), Some(Json::string("100.00")))
  let typed = d.set_dimension(dimension, text="AS CAST")
  let told = asked(typed, dimension, sheet, model, bodies)
  assert_eq(told.get("status"), Some(Json::string("overridden")))
  assert_eq(told.get("text"), Some(Json::string("AS CAST")))
  assert_eq(told.get("measured_text"), Some(Json::string("100.00")))
  let (views, dimensions) = typed.status(
    [shown_as(typed, sheet, bodies)],
    model,
  )
  assert_eq(views.map(v => v.status), ["current", "current"])
  assert_eq(dimensions.map(v => (v.id, v.status)), [(dimension, "overridden")])
  // Its edge is gone.
  let gone = d.changed_dimension(dimension, record => {
    record["kind"] = @json.parse(
      record["kind"].stringify().replace_all(old="F1:+z", new="F7:+z"),
    ) catch {
      _ => Json::null()
    }
  })
  let told = asked(gone, dimension, sheet, model, bodies)
  assert_eq(told.get("status"), Some(Json::string("lost")))
  assert_true(told.contains("why") && told.contains("last_good"))
  let (_, dimensions) = gone.status([shown_as(gone, sheet, bodies)], model)
  assert_eq(dimensions.map(v => v.status), ["lost"])
  let above = d.projection_for(front, vec2(3.0, 40.0))
  assert_eq(above.beside, Side(Above))
  assert_true(above.lined_up && above.named is Some(Top))
  assert_eq(above.scale.factor(), 0.5)
  let corner = d.projection_for(front, vec2(40.0, 40.0))
  assert_eq(corner.beside, Diagonal(1.0, 1.0))
  assert_false(corner.lined_up)
  assert_true(
    refused_as("on the parent's centre", () => {
      ignore(d.projection_for(front, vec2(0.0, 0.0)))
    }),
  )
  assert_true(fails(() => asked(d, 77UL, sheet, model, bodies)))
}

///|
/// The previews of crates/engine/src/cmd/drawing_break_tests.rs.
test "what breaks do is told before they are made" {
  let breaks = (
    angle : Double,
    axis : Vec2,
    start : Double,
    end : Double,
    gap : Double,
  ) => {
    let breaks : ViewBreaks = { angle, axis, bands: [{ start, end, gap, }], }
    breaks
  }
  let level = vec2(1.0, 0.0)
  let told = breaks(-PI / 2.0, level, 60.0, 140.0, 5.0).preview(
    Scale::new(1.0, 2.0),
    lines=[(vec2(0.0, 0.0), vec2(200.0, 0.0))],
    points=[vec2(32.0, 0.0), vec2(65.0, 0.0)],
  )
  assert_eq(told.lines.length(), 2)
  assert_eq(told.shortening_mm, 35.0)
  assert_true(told.points[0] is None)
  guard! told.points[1] is Some(end)
  assert_true((end.x - 200.0).abs() < 1.0e-9)
  let slanted = breaks(-42.0 * (PI / 180.0), level, 75.0, 130.0, 8.0).preview(
    Scale::new(1.0, 1.0),
    lines=[
      (vec2(0.0, 0.0), vec2(240.0, 0.0)),
      (vec2(0.0, 70.0), vec2(240.0, 70.0)),
    ],
  )
  for line in slanted.lines {
    assert_eq(line.0.y, line.1.y)
    assert_true(line.0.y == 0.0 || line.0.y == 70.0)
  }
  let upright = breaks(0.0, vec2(0.0, 1.0), 30.0, 60.0, 5.0)
  let told = upright.preview(Scale::new(1.0, 1.0), lines=[
    (vec2(10.0, 0.0), vec2(10.0, 100.0)),
  ])
  assert_eq(told.lines[1], (vec2(10.0, 35.0), vec2(10.0, 75.0)))
  let many = Array::make(2001, (vec2(0.0, 0.0), vec2(1.0, 1.0)))
  assert_true(fails(() => upright.preview(Scale::new(1.0, 1.0), lines=many)))
  let bands : Array[Band] = Array::makei(64, i => {
    let start = i.to_double() * 20.0 + 5.0
    { start, end: start + 10.0, gap: 1.0, }
  })
  let long = Array::make(400, (vec2(0.0, 0.0), vec2(0.0, 1300.0)))
  assert_true(
    fails(() => { ..upright, bands, }.preview(Scale::new(1.0, 1.0), lines=long)),
  )
}

///|
test "a flat face that is gone is repaired by an edge that shows it from its side" {
  let (d, _, bodies, at, _) = plate_sheet()
  let (front, dimension) = (at[1], at[3])
  let face = (name : String) => {
    ({ body: "Body1", feature: 1UL, name, path: [], } : ModelEdge)
  }
  let between = (a : String, b : String) => {
    d.changed_dimension(dimension, record => {
      record["kind"] = Measures::Faces(face(a), face(b), Aligned).to_json()
    })
  }
  let whole = between("F1:-x", "F1:+x")
  assert_eq(whole.read_dimension(dimension, bodies).value, 100.0)
  let gone = between("F1:-x", "F7:+x")
  assert_eq(gone.lost_ends(dimension, bodies).map(e => e.takes), ["face"])
  let pick = (x : Double, y : Double) => {
    guard! d.pick(front, vec2(140.0 + x, 180.0 + y), bodies) is Some(p)
    p
  }
  let right = pick(25.0, 0.0)
  assert_eq(right.kind, "edge")
  let now = gone.repair_dimension(dimension, B, right, bodies)
  assert_eq(now.stored("dimensions"), whole.stored("dimensions"))
  assert_eq(now.read_dimension(dimension, bodies).value, 100.0)
  // One that isn't parallel to the other face measures nothing.
  assert_true(
    fails(() => gone.repair_dimension(dimension, B, pick(0.0, 5.0), bodies)),
  )
  assert_true(
    fails(() => gone.repair_dimension(dimension, B, pick(25.0, 5.0), bodies)),
  )
}

///|
test "a note, a table of revisions, a mark and a frame are told" {
  let (d, model, bodies, at, ids) = plate_sheet()
  let (sheet, front, _, _) = (at[0], at[1], at[2], at[3])
  let centre = d.view_centre(front)
  guard! d.pick(front, centre + vec2(25.0, 5.0), bodies) is Some(corner)
  let (d, note) = d.add_view_note(
    front,
    centre + vec2(40.0, 30.0),
    "HERE",
    [corner],
    NoteLook::usual(),
    bodies,
    ids,
  )
  let (d, table) = d.add_revision_table(
    sheet,
    () => Err(Invalid("no design")),
    Some(test_letters()),
    ids,
  )
  let (d, _) = d.add_revision(Map([]), ids)
  let told = asked(d, note, sheet, model, bodies)
  assert_eq(told.get("text"), Some(Json::string("HERE")))
  assert_eq(told.get("align"), Some(Json::string("left")))
  guard! told.get("point") is Some(Array([Number(x, ..), _, Number(z, ..)]))
  assert_eq((x, z), (100.0, 20.0))
  let told = asked(d, table, sheet, model, bodies)
  assert_true(told.get("listed") is Some(Number(1.0, ..)))
  assert_true(told.get("rows") is Some(Array([Object({ "key": _, .. })])))
  // A tolerance is told in millimetres as it is saved, however many decimals it has.
  let frame = { ..a_position(), value: 0.00001, shape: Width, material: None, }
  assert_true(frame.text().contains("| 0.00001 |"))
  assert_true(fails(() => frame.cells(1.0)))
}
