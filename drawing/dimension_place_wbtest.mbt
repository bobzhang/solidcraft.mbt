// Where a new dimension's line goes by itself: the rules of `side_by_default` and
// `placement_offset` in crates/engine/src/cmd/drawing_dimension.rs.

///|
/// The offset of a new dimension of the edge picked at `at`, on a front view of a 100 × 60 × 10
/// plate whose middle is at `middle` on an A3 sheet.
fn placed_at(middle : Vec2, at : Vec2, letters : Bool) -> Double raise {
  let (_, bodies) = bodies_of(box_steps((100.0, 60.0, 10.0)))
  let ids = IdSource::seeded(2UL)
  let d = Drawing::new(
    "D",
    a_sheet("a3"),
    Some(BorderProfile::iso()),
    Third,
    [],
    ids,
  )
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let sheet = d.sheets[0].id
  let (d, view) = d.add_base(sheet, Front, Some(middle), settings, bodies, ids)
  let corner = (x : Double) => {
    d.pick(view, middle + vec2(x, at.y), bodies).unwrap()
  }
  let picks = if at.x == 0.0 {
    [corner(-50.0), corner(50.0)]
  } else {
    [corner(at.x)]
  }
  let how = { ..NewDimension::usual(), at: None, }
  let (d, id) = if letters {
    d.add_dimension(view, picks, how, bodies, ids, lettering=test_letters())
  } else {
    d.add_dimension(view, picks, how, bodies, ids)
  }
  let one = d
    .stored("dimensions")
    .map(json => Dimension::read(json))
    .iter()
    .find_first(x => x.id == id)
    .unwrap()
  one.offset
}

///|
fn box_steps(size : (Double, Double, Double)) -> String {
  (
    $|{"format":"solidcraft/98","name":"Plate","units":"mm","next_id":9,"params":[],"features":[
    $|\{a_box(1, "0,0,0", size, "new_body")}]}
  )
}

///|
test "a new dimension stands away from the material and on the sheet" {
  let middle = vec2(200.0, 150.0)
  assert_eq(placed_at(middle, vec2(20.0, 5.0), true), 10.0)
  assert_eq(placed_at(middle, vec2(20.0, -5.0), true), -10.0)
  assert_eq(placed_at(middle, vec2(0.0, 5.0), true), 10.0)
  assert_eq(placed_at(middle, vec2(0.0, -5.0), true), -10.0)
  // Near the border below: between two corners it goes above instead; an edge's length doesn't
  // look, as in SolidCraft. Without the fonts nothing tells how much room it takes.
  let low = vec2(200.0, 22.0)
  assert_eq(placed_at(low, vec2(0.0, -5.0), true), 10.0)
  assert_eq(placed_at(low, vec2(20.0, -5.0), true), -10.0)
  assert_eq(placed_at(low, vec2(0.0, -5.0), false), -10.0)
}

///|
test "a drawing's own dimension spacing" {
  let d = Drawing::new(
    "D",
    a_sheet("a4"),
    None,
    Third,
    [],
    IdSource::seeded(1UL),
  )
  assert_eq(d.dimension_spacing(), 10.0)
  let wide = Drawing::read(d.set_dimension_spacing(15.5).to_json())
  assert_eq(wide.dimension_spacing(), 15.5)
  // The usual one is saved as nothing.
  assert_true(wide.set_dimension_spacing(10.0).to_json() == d.to_json())
  for mm in [0.0, -1.0, 5000.1, @double.not_a_number, @double.infinity] {
    assert_true(fails(() => d.set_dimension_spacing(mm)))
  }
}
