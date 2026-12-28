// A new pick for a lost reference: the cases of drawing_dimension_tests.rs.

///|
/// A box 40 by 30 by 10, its front left corner cut away by the step `cut` when that is given.
fn plate_with(cut : String?) -> Bodies raise {
  let steps = [a_box(1, "0,0,0", (40.0, 30.0, 10.0), "new_body")]
  if cut is Some(cut) {
    steps.push(cut)
  }
  Bodies::of(hole_model(steps))
}

///|
test "a lost corner is repaired, and keeps the dimension's id and place" {
  let whole = plate_with(None)
  let ids = IdSource::seeded(3UL)
  let d = Drawing::new("D", a_sheet("a1"), None, Third, [], ids)
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let (d, view) = d.add_base(
    d.sheets[0].id,
    Top,
    Some(vec2(200.0, 200.0)),
    settings,
    whole,
    ids,
  )
  let at = (d : Drawing, x : Double, y : Double, bodies : Bodies) => {
    guard d.pick(view, vec2(x, y), bodies) is Some(p) else {
      fail("nothing at \{x}, \{y}")
    }
    p
  }
  let (d, id) = d.add_dimension(
    view,
    [at(d, 180.0, 185.0, whole), at(d, 220.0, 185.0, whole)],
    { ..NewDimension::usual(), at: Some(vec2(200.0, 170.0)), },
    whole,
    ids,
  )
  assert_eq(d.read_dimension(id, whole).value, 40.0)
  assert_true(d.lost_ends(id, whole).is_empty())
  assert_true(
    fails(() => d.repair_dimension(id, A, at(d, 180.0, 215.0, whole), whole)),
  )
  // The corner is cut away, 6 by 8.
  let cut = plate_with(Some(a_box(2, "-1,-1,-1", (7.0, 9.0, 12.0), "cut")))
  let lost = d.lost_ends(id, cut)
  assert_eq(lost.map(one => one.takes), ["corner"])
  let slot = lost[0].slot
  assert_true(fails(() => d.read_dimension(id, cut)))
  // An edge doesn't go into a corner's place, nor a corner into a slot it hasn't.
  let corner = at(d, 186.0, 185.0, cut)
  assert_eq(corner.kind, "corner")
  let edge = at(d, 200.0, 215.0, cut)
  assert_eq(edge.kind, "edge")
  assert_true(fails(() => d.repair_dimension(id, slot, edge, cut)))
  assert_true(fails(() => d.repair_dimension(id, Edge, corner, cut)))
  let before = d.record_of(Dimension, id)
  let d = d.repair_dimension(id, slot, corner, cut)
  assert_eq(d.read_dimension(id, cut).value, 34.0)
  assert_true(d.lost_ends(id, cut).is_empty())
  guard! (before, d.record_of(Dimension, id)) is (Object(a), Object(b))
  for key in ["id", "view", "offset_mm", "text", "decimals"] {
    assert_eq(a.get(key), b.get(key))
  }
}

///|
test "a balloon whose edge is gone takes another of its part" {
  let (_, bodies) = bodies_of(plates_and_pin())
  let ids = IdSource::seeded(5UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let middle = vec2(200.0, 150.0)
  let (d, front) = d.add_base(
    d.sheets[0].id,
    Front,
    Some(middle),
    settings,
    bodies,
    ids,
  )
  let at = (x : Double, z : Double) => middle + vec2(x - 47.0, z - 20.0)
  guard! d.pick(front, at(35.0, 10.0), bodies) is Some(plate)
  guard! d.pick(front, at(94.0, 25.0), bodies) is Some(pin)
  let (d, id) = d.add_balloon(front, plate, at(30.0, 60.0), ids)
  assert_true(fails(() => d.repair_balloon(id, plate, bodies)))
  let centre = d.view_centre(front)
  let set = d.change_balloon(
    id,
    along=Some(0.25),
    tip=Some(centre + vec2(3.0, 4.0)),
  )
  guard! set.balloons() is [{ along: Some(0.25), tip: Some(tip), at, .. }]
  assert_eq(tip, vec2(3.0, 4.0))
  let turn = { ..ViewChanges::none(), rotation: Some(180.0), }
  guard! set.change_view(front, turn, bodies).balloons() is [turned]
  assert_eq((turned.at, turned.tip), (-at, Some(vec2(-3.0, -4.0))))
  assert_eq(
    set.change_balloon(id, along=None, tip=None).stored("balloons"),
    d.stored("balloons"),
  )
  assert_true(
    refused_as("0 to 1", () => ignore(d.change_balloon(id, along=Some(1.5)))),
  )
  assert_true(
    refused_as("isn't one of the drawing's parts lists", () => {
      ignore(d.change_balloon(id, list=Some(77UL)))
    }),
  )
  guard! d.stored("balloons") is [Object(record)]
  guard! record.get("edge") is Some(Object(edge))
  let (record, gone) = (record.copy(), edge.copy())
  gone["name"] = "F90:+x|F90:+y"
  record["edge"] = Json::object(gone)
  let lost = d.with_fields([("balloons", Json::array([Json::object(record)]))])
  assert_true(fails(() => lost.repair_balloon(id, pin, bodies)))
  assert_eq(lost.lost_balloons(bodies).map(one => one.0), [id])
  assert_true(d.lost_balloons(bodies).is_empty())
  let d = lost.repair_balloon(id, plate, bodies)
  guard! d.stored("balloons") is [Object(now)]
  assert_true(now.get("edge") == Some(Json::object(edge)))
  assert_true(now.get("at") == record.get("at"))
}

///|
test "a dimension's references go onto other picks" {
  let bodies = plate_with(None)
  let ids = IdSource::seeded(8UL)
  let d = Drawing::new("D", a_sheet("a1"), None, Third, [], ids)
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let (d, view) = d.add_base(
    d.sheets[0].id,
    Top,
    Some(vec2(200.0, 200.0)),
    settings,
    bodies,
    ids,
  )
  let at = (d : Drawing, x : Double, y : Double) => {
    guard d.pick(view, vec2(x, y), bodies) is Some(p) else {
      fail("nothing at \{x}, \{y}")
    }
    p
  }
  let add = (d : Drawing, picks : Array[Picked]) => {
    d.add_dimension(
      view,
      picks,
      { ..NewDimension::usual(), at: Some(vec2(200.0, 170.0)), },
      bodies,
      ids,
    )
  }
  // The front edge, 40 long, to the back right corner: still 40 along the edge, whichever end.
  let front = at(d, 200.0, 185.0)
  assert_eq(front.kind, "edge")
  let (d, id) = add(d, [front])
  assert_eq(d.read_dimension(id, bodies).value, 40.0)
  let back_left = at(d, 180.0, 215.0)
  let back_right = at(d, 220.0, 215.0)
  let kind = (d : Drawing) => d.stored_dimension(id).kind
  let (one, last) = (d.attach_dimension(id, B, back_right, bodies), back_left) catch {
    _ => (d.attach_dimension(id, B, back_left, bodies), back_right)
  }
  assert_true(kind(one) is Linear(_, _, Along(_), as_model=false))
  let both = one.attach_dimension(id, A, last, bodies)
  assert_true((both.read_dimension(id, bodies).value - 40.0).abs() < 1.0e-9)
  // The other end onto one of the two back corners would measure nothing along the edge.
  let other = d.attach_dimension(id, B, back_right, bodies) catch {
    _ => d.attach_dimension(id, B, back_left, bodies)
  }
  assert_true((other.read_dimension(id, bodies).value - 40.0).abs() < 1.0e-9)
  assert_true(
    fails(() => d.attach_dimension(id, B, back_left, bodies)) !=
    fails(() => d.attach_dimension(id, B, back_right, bodies)),
  )
  // Its edge goes onto the side, 30 long.
  let side = at(d, 180.0, 200.0)
  let moved = d.attach_dimension(id, Edge, side, bodies)
  assert_eq(moved.read_dimension(id, bodies).value, 30.0)
  assert_true(fails(() => d.attach_dimension(id, Edge, back_left, bodies)))
  assert_true(fails(() => d.attach_dimension(id, A, side, bodies)))
  assert_true(fails(() => d.attach_dimension(id, Face, side, bodies)))
  // Its settings stay.
  guard! (d.record_of(Dimension, id), other.record_of(Dimension, id))
    is (Object(a), Object(b))
  for key in ["id", "view", "offset_mm", "text", "decimals"] {
    assert_eq(a.get(key), b.get(key))
  }
}
