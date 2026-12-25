// Views moved and copied to sheets, by the tests of crates/engine/src/cmd/drawing_view_tests.rs.

///|
/// A drawing of plates and a pin with a front view at (150, 150), 1:2, the view to its right at 300
/// and the one above that at 250, and a second sheet: the drawing, the three views and the sheet.
fn lined_up() -> (Drawing, UInt64, UInt64, UInt64, UInt64, Bodies, IdSource) raise {
  let (_, bodies) = bodies_of(plates_and_pin())
  let ids = IdSource::seeded(9UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let sheet = d.sheets[0].id
  let settings : ViewSettings = {
    ..ViewSettings::none(),
    scale: Some(Scale::parse("1:2")),
    hidden: Some(true),
  }
  let (d, front) = d.add_base(
    sheet,
    Front,
    Some(vec2(150.0, 150.0)),
    settings,
    bodies,
    ids,
  )
  let (d, right) = d.add_projected(front, Side(Right), None, bodies, ids)
  let d = d.move_view(right, vec2(300.0, 0.0))
  let (d, top) = d.add_projected(right, Side(Above), None, bodies, ids)
  let d = d.move_view(top, vec2(0.0, 250.0))
  let (d, second) = d.add_sheet("Second", a_sheet("a3"), None, ids)
  (d, front, right, top, second, bodies, ids)
}

///|
fn view_of(d : Drawing, id : UInt64) -> View raise {
  d.view(id).unwrap_or_else(() => fail("no view"))
}

///|
test "a copy takes its linked views only when asked" {
  let (d, front, right, top, second, bodies, ids) = lined_up()
  let why = why_not(() => {
    ignore(d.copy_view_to_sheet(front, second, None, None, ids))
  })
  assert_true(why.contains(encode_id(right)) && why.contains(encode_id(top)))
  // A balloon on the front view goes with it.
  let edge = d.pick(front, vec2(144.0, 145.0), bodies)
  let (d, _) = match edge {
    Some(edge) => d.add_balloon(front, edge, vec2(20.0, 40.0), ids)
    None => fail("no edge")
  }
  let (made, copies) = d.copy_view_to_sheet(
    front,
    second,
    Some(vec2(100.0, 100.0)),
    Some(true),
    ids,
  )
  guard copies is [copy, side, above] else { fail("three copies") }
  assert_eq(view_of(made, copy).place, At(vec2(100.0, 100.0)))
  assert_eq(view_of(made, copy).sheet, second)
  // Lined up with the copy, not the original, and as far from it.
  let beside = [view_of(made, side), view_of(made, above)]
  assert_eq(beside.map(v => v.sheet), [second, second])
  let of_front = beside.iter().find_first(v => v.kind is Projected(_, Right))
  assert_true(
    of_front is Some({ kind: Projected(p, _), place: Aligned(250.0), .. }) &&
    p == copy,
  )
  let of_right = beside.iter().find_first(v => v.kind is Projected(_, Above))
  assert_true(
    of_right is Some({ kind: Projected(p, _), place: Aligned(200.0), .. }) &&
    p == of_front.unwrap().id,
  )
  assert_eq(view_of(made, front).place, At(vec2(150.0, 150.0)))
  assert_eq(view_of(made, right).place, Aligned(300.0))
  assert_eq(made.balloons().map(b => b.view).filter(v => v == copy).length(), 1)
  assert_eq(made.balloons().length(), 2)
  let (alone, copies) = d.copy_view_to_sheet(
    front,
    second,
    None,
    Some(false),
    ids,
  )
  assert_eq(copies.length(), 1)
  assert_eq(view_of(alone, copies[0]).place, At(vec2(210.0, 148.5)))
}

///|
test "a side view copied alone is a base view looking the way it did" {
  let (d, front, right, top, second, _, ids) = lined_up()
  let (d, copies) = d.copy_view_to_sheet(right, second, None, Some(false), ids)
  let copy = view_of(d, copies[0])
  assert_true(copy.kind is Base(_, basis) && basis == NamedView::Right.basis())
  assert_eq(
    (copy.scale.map(s => "\{s}"), copy.hidden, copy.reference_style),
    (Some("1:2"), Some(true), Some(Visible)),
  )
  assert_true(copy.tangent_edges is None && copy.line_group is None)
  assert_true(copy.label is None)
  let (d, copies) = d.copy_view_to_sheet(top, second, None, None, ids)
  let (was, is_) = (d.resolve(top).basis, d.resolve(copies[0]).basis)
  for pair in [(was.x, is_.x), (was.y, is_.y), (was.origin, is_.origin)] {
    assert_true((pair.0 - pair.1).len() < 1.0e-12)
  }
  // It follows nothing of the views it came from.
  let d = d.set_view(front, {
    ..ViewSettings::none(),
    scale: Some(Scale::parse("1:10")),
  })
  assert_eq("\{d.resolve(copies[0]).scale}", "1:2")
}

///|
test "a view moved to another sheet takes its line with it and keeps its size" {
  let (d, front, right, top, second, _, _) = lined_up()
  let (moved, went) = d.move_view_to_sheet(front, second, None)
  assert_eq(went.length(), 3)
  assert_eq(went[0], front)
  assert_eq([front, right, top].map(v => view_of(moved, v).sheet), [
    second, second, second,
  ])
  assert_eq(moved.view_centre(right), d.view_centre(right))
  let why = why_not(() => ignore(d.move_view_to_sheet(right, second, None)))
  assert_true(why.contains("lined up with its parent"))
  let (apart, went) = d.move_view_to_sheet(right, second, None, apart=true)
  assert_eq(went, [right, top])
  assert_eq(view_of(apart, right).place, At(vec2(210.0, 148.5)))
  // Placed apart, it needs a letter.
  assert_true(view_of(apart, right).label is Some(_))
  assert_eq(view_of(apart, front).sheet, d.sheets[0].id)
  // On its own sheet a place is a move, and no place is nothing.
  let own = d.sheets[0].id
  let (same, went) = d.move_view_to_sheet(front, own, Some(vec2(170.0, 155.0)))
  assert_eq(same.view_centre(front), vec2(170.0, 155.0))
  // The top view keeps its height, and the right one its side.
  assert_eq(went, [front, right])
  assert_eq(d.move_view_to_sheet(front, own, None).1, [])
}
