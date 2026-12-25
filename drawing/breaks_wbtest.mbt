// Broken views, by the tests of drawing_break/placed.rs and crates/engine/src/cmd/drawing_break_tests.rs.

///|
/// A 200 mm rail, 20 wide and 50 high, with a round pin beside it.
let rail : String =
  #|{"format":"solidcraft/98","name":"Rail","units":"mm","next_id":3,"params":[],"features":[
  #|{"length":"200","width":"20","height":"50","corner":[0,0,0],"operation":"new_body","type":"box","id":1,"name":"Box1","suppressed":false,"param_names":["d1","d2","d3"],"body_names":["Body1"]}]}

///|
/// Its front view at 1:2 with its middle at (200, 150): the drawing, the view and what it needs.
fn railed() -> (Drawing, UInt64, Bodies, IdSource) raise {
  let (_, bodies) = bodies_of(rail)
  let ids = IdSource::seeded(12UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let (d, front) = d.add_base(
    d.sheets[0].id,
    Front,
    Some(vec2(200.0, 150.0)),
    { ..ViewSettings::none(), scale: Some(Scale::parse("1:2")), },
    bodies,
    ids,
  )
  (d, front, bodies, ids)
}

///|
fn across(start : Double, end : Double) -> ViewBreaks {
  {
    angle: -PI / 2.0,
    axis: vec2(1.0, 0.0),
    bands: [{ start, end, gap: 5.0, }],
  }
}

///|
test "a break moves points and lines and leaves its gap empty" {
  let map = across(60.0, 140.0).map(Scale::parse("1:2"))
  assert_true(near_to(map.shortening(), 35.0, 1.0e-9))
  let line = map.line(vec2(0.0, 0.0), vec2(200.0, 0.0))
  assert_eq(line.length(), 2)
  assert_true(near_to(line[1].1.x, 65.0, 1.0e-9))
  assert_true(map.on_model(vec2(32.0, 0.0)) is None)
  assert_true(near_to(map.on_model(vec2(65.0, 0.0)).unwrap().x, 200.0, 1.0e-9))
  assert_true(map.on_paper(vec2(100.0, 3.0)) is None)
  // Slanting lines keep the heights.
  let slanted : ViewBreaks = {
    angle: -42.0 * (PI / 180.0),
    axis: vec2(1.0, 0.0),
    bands: [{ start: 75.0, end: 130.0, gap: 8.0, }],
  }
  let slanted = slanted.map(Scale::parse("1:1"))
  for y in [0.0, 70.0] {
    for piece in slanted.line(vec2(0.0, y), vec2(240.0, y)) {
      assert_eq((piece.0.y, piece.1.y), (y, y))
    }
  }
  assert_true(slanted.keeps_direction(vec2(0.0, 5.0), vec2(240.0, 5.0)))
  assert_false(slanted.keeps_direction(vec2(0.0, 0.0), vec2(240.0, 9.0)))
  let one = Scale::parse("1:1")
  for
    bad in [
      across(60.0, 60.0),
      { ..across(0.0, 10.0), bands: [], },
      { ..across(0.0, 10.0), angle: 0.0, },
      { ..across(0.0, 10.0), axis: vec2(0.0, 0.0), },
      across(0.0, 4.0),
      across(0.0, @double.infinity),
      {
        ..across(0.0, 1.0),
        bands: [
          { start: 0.0, end: 20.0, gap: 1.0, },
          { start: 20.0, end: 40.0, gap: 1.0, },
        ],
      },
    ] {
    ignore(why_not(() => ignore(bad.map(one))))
  }
}

///|
test "arcs and dashes are cut exactly at the break lines" {
  let map = across(-5.0, 5.0).map(Scale::parse("1:1"))
  let broken : Broken = { map, origin: vec2(100.0, 50.0), }
  let circle = Seg2::Arc(
    center=vec2(100.0, 50.0),
    radius=20.0,
    start=0.0,
    sweep=2.0 * PI,
  )
  let cut = broken.stroke([circle], 0.01, Ref(MAX_CUT_WORK))
  // The right part, which holds the start, and the left one: 5 mm nearer than they were.
  assert_eq(cut.runs.length(), 2)
  assert_false(cut.closed)
  assert_eq(cut.cuts.length(), 4)
  let centres = cut.runs.map(run => {
    match run[0] {
      Arc(center~, radius~, ..) => {
        assert_eq(radius, 20.0)
        center.x
      }
      _ => fail("no arc")
    }
  })
  assert_true(near_to((centres[0] - centres[1]).abs(), 5.0, 1.0e-9))
  let marks = broken.markers(cut.outline, cut.cuts)
  assert_eq(marks.length(), 2)
  let high = 2.0 * (400.0 - 25.0).sqrt()
  for mark in marks {
    assert_true(near_to(mark.0.dist(mark.1), high, 1.0e-6))
    assert_eq(zigzag(mark.0, mark.1).length(), 12)
  }
  // One that only touches a line stays whole.
  let beside = Seg2::Arc(
    center=vec2(115.0, 50.0),
    radius=10.0,
    start=0.0,
    sweep=2.0 * PI,
  )
  let cut = broken.stroke([beside], 0.01, Ref(MAX_CUT_WORK))
  assert_eq((cut.runs.length(), cut.closed, cut.cuts.length()), (1, true, 0))
  ignore(why_not(() => ignore(broken.stroke([circle], 0.01, Ref(1)))))
}

///|
test "a dimension on a broken view reads as the model measures" {
  let (whole, front, bodies, ids) = railed()
  // The view is 100 by 25 mm: the long lower edge, a corner on each side.
  let low = 137.5
  let edge = whole.pick(front, vec2(200.0, low), bodies).unwrap()
  let how = { ..NewDimension::usual(), at: Some(vec2(200.0, 120.0)), }
  let (d, length) = whole.add_dimension(front, [edge], how, bodies, ids)
  let (d, shorter) = d.break_view(front, Some(across(60.0, 140.0)), bodies)
  assert_true(near_to(shorter, 35.0, 1.0e-9))
  let sheet = d.sheets[0].id
  let show = (d : Drawing) => {
    d.picture(
      sheet,
      () => Ok(bodies),
      () => Err(Invalid("no subject")),
      Some(test_letters()),
    )
  }
  let picture = show(d)
  assert_eq((picture.missing, picture.left_out, picture.to_check), ([], [], []))
  let box = picture.views[0].boundary.unwrap()
  assert_true(near_to(box.max.x - box.min.x, 65.0, 1.0e-9))
  let read = d.dimensions_on(sheet)[0].1.unwrap_or_error()
  let view = d.resolve(front)
  let found = d.source_bodies(view, () => Ok(bodies)).measured(read, view)
  assert_eq(found.value, 200.0)
  // Its line is as long as the picture.
  let laid = d.source_bodies(view, () => Ok(bodies))
  let on = view.anchors(laid.view_frame(view, vec2(0.0, 0.0)), found).unwrap()
  assert_true(near_to((on[0].x - on[1].x).abs(), 65.0, 1.0e-9))
  // The far corner is picked where it is shown, and the gap holds nothing.
  let corner = d.pick(front, vec2(box.max.x, low), bodies).unwrap()
  assert_eq(corner.kind, "corner")
  let (more, _) = d.add_dimension(
    front,
    [d.pick(front, vec2(box.min.x, low), bodies).unwrap(), corner],
    how,
    bodies,
    ids,
  )
  let values = more
    .dimensions_on(sheet)
    .map(one => one.1.unwrap_or_error().last_good.unwrap())
  assert_eq(values, [200.0, 200.0])
  let gap = box.min.x + 30.0 + 2.5
  assert_true(d.pick(front, vec2(gap, low), bodies) is None)
  // A break that takes the dimension's end away is refused, and so is a round trip that differs.
  assert_true(
    why_not(() => {
      ignore(d.break_view(front, Some(across(150.0, 230.0)), bodies))
    })
    is why &&
    (
      why.contains("anchor inside a removed break span") ||
      why.contains("must cross")
    ),
  )
  assert_eq(Drawing::read(d.to_json()).to_json(), d.to_json())
  let (back, _) = d.break_view(front, None, bodies)
  assert_eq(back.to_json(), more_without(whole, front, length, d))
  // Between two points on the sheet, and a second break beside the first.
  let two = d.break_between(
    front,
    vec2(box.max.x - 25.0, 150.0),
    vec2(box.max.x - 5.0, 150.0),
    vec2(1.0, 0.0),
    3.0,
    bodies,
  )
  assert_eq(two.bands.length(), 2)
  assert_true(
    near_to(two.bands[1].start, 150.0, 1.0e-9) &&
    near_to(two.bands[1].end, 190.0, 1.0e-9),
  )
  let (_, shorter) = d.break_view(front, Some(two), bodies)
  assert_true(near_to(shorter, 52.0, 1.0e-9))
}

///|
/// The drawing `broken` came from: `whole` with its dimension.
fn more_without(
  whole : Drawing,
  front : UInt64,
  length : UInt64,
  broken : Drawing,
) -> Json raise {
  guard broken.stored("dimensions") is [one] && stored_id(one) == Some(length) else {
    fail("one dimension")
  }
  assert_true(whole.view(front) is Some({ breaks: None, .. }))
  whole.with_fields([("dimensions", Json::array([one]))]).to_json()
}

///|
test "what a broken view can't have is refused" {
  let (d, front, bodies, ids) = railed()
  let (d, right) = d.add_projected(front, Side(Right), None, bodies, ids)
  let (broken, _) = d.break_view(front, Some(across(60.0, 140.0)), bodies)
  // The views made from it are whole.
  assert_true(broken.resolve(right).breaks is None)
  let whys = [
    () => ignore(d.break_view(right, Some(across(5.0, 15.0)), bodies)),
    () => ignore(broken.set_automatic_marks(front, true)),
    () => {
      ignore(
        broken.add_section(
          front,
          vec2(160.0, 150.0),
          vec2(240.0, 150.0),
          false,
          None,
          bodies,
          ids,
        ),
      )
    },
    () => {
      let edge = broken.pick(front, vec2(180.0, 137.5), bodies).unwrap()
      ignore(
        broken.add_datum_feature(front, Picked(edge), vec2(180.0, 120.0), ids),
      )
    },
  ].map(run => why_not(run))
  for i, why in whys {
    if !why.contains("not supported yet") {
      fail("\{i}: \{why}")
    }
  }
}
