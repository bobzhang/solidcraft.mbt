// Ported from the tests of hit in crates/engine/src/drawing_scene_tests.rs.

///|
test "the smallest box under a point is hit, of equal ones the topmost" {
  let box = (id : UInt64, kind : ObjectKind, x : Double, y : Double, to : Vec2) => {
    (id, kind, ({ min: vec2(x, y), max: to, } : Aabb2))
  }
  let view = box(1UL, View, 0.0, 0.0, vec2(100.0, 100.0))
  let small = box(2UL, Dimension, 40.0, 40.0, vec2(60.0, 60.0))
  let same = box(3UL, Note, 40.0, 40.0, vec2(60.0, 60.0))
  let object = (boxes : Array[(UInt64, ObjectKind, Aabb2)], p : Vec2) => {
    hit_box(boxes, p, 0.0).map(h => h.object)
  }
  assert_eq(object([small, view], vec2(50.0, 50.0)), Some(2UL))
  assert_eq(object([small, view], vec2(20.0, 50.0)), Some(1UL))
  assert_eq(object([view, small, same], vec2(50.0, 50.0)), Some(3UL))
  assert_eq(object([same, small], vec2(50.0, 50.0)), Some(2UL))
  assert_eq(object([small], vec2(20.0, 50.0)), None)
  let on = (x : Double, y : Double, band : Double) => {
    hit_box([small], vec2(x, y), band).map(h => h.on_edge)
  }
  assert_eq(on(40.0, 50.0, 0.0), Some(true))
  assert_eq(on(60.0, 60.0, 0.0), Some(true))
  assert_eq(on(50.0, 50.0, 0.0), Some(false))
  assert_eq(on(39.0, 50.0, 2.0), Some(true))
  assert_eq(on(50.0, 62.0, 2.0), Some(true))
  assert_eq(on(37.0, 50.0, 2.0), None)
  assert_eq(on(42.0, 50.0, 2.0), Some(true))
  assert_eq(on(43.0, 50.0, 2.0), Some(false))
  let nan = @double.not_a_number
  for
    one in [
      (nan, 50.0, 0.0),
      (50.0, @double.infinity, 0.0),
      (50.0, 50.0, nan),
      (50.0, 50.0, @double.infinity),
      (50.0, 50.0, -1.0),
    ] {
    assert_eq(on(one.0, one.1, one.2), None)
  }
}

///|
test "a point of a sheet is on a view, a dimension or nothing" {
  let (_, bodies) = bodies_of(drilled_box)
  let ids = IdSource::seeded(3UL)
  let d = Drawing::new(
    "D",
    a_sheet("a3"),
    Some(BorderProfile::iso()),
    Third,
    [],
    ids,
  )
  let on = d.sheets[0].id
  let settings = { ..ViewSettings::none(), scale: Some(Scale::new(1.0, 1.0)), }
  let (d, front) = d.add_base(
    on,
    Front,
    Some(vec2(150.0, 150.0)),
    settings,
    bodies,
    ids,
  )
  let (d, note) = d.add_sheet_note(
    on,
    vec2(300.0, 250.0),
    "MMMM",
    NoteLook::usual(),
    ids,
  )
  let picture = d.picture(
    on,
    () => Ok(bodies),
    () => Err(Invalid("none")),
    Some(test_letters()),
  )
  assert_eq(
    picture.hit(vec2(150.0, 150.0), 0.0),
    Some({ object: front, kind: View, on_edge: false, }),
  )
  guard! picture.views[0].boundary is Some(box)
  guard! picture.hit(box.min - vec2(0.5, -1.0), 1.0)
    is Some({ on_edge: true, .. })
  assert_eq(picture.hit(box.min - vec2(0.5, -1.0), 0.0), None)
  let words = picture.scene.groups.filter(g => g.object == note)[0].bounds()
  assert_eq(picture.hit(words.center(), 1.0).map(h => h.kind), Some(Note))
  assert_eq(picture.hit(vec2(30.0, 30.0), 0.0), None)
}
