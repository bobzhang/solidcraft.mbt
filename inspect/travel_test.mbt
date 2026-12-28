// Ported from crates/engine/tests/unit/cmd/sweep_clearance_tests.rs. The numbers follow from the
// blocks: cubes of 10 mm, Body31 from x = 0 in the placement 11, Body32 from x = 20 in 12.

///|
fn two_blocks(
  more~ : Array[String] = [],
  placements~ : Array[String] = [],
  joints~ : String = "",
) -> @build.Model raise {
  assembled(
    if placements.is_empty() {
      [(1, 0, ""), (2, 0, "")]
    } else {
      [(1, 0, ""), (2, 0, ""), (3, 0, "")]
    },
    [
      placed(11, 1, 0, "0,0,0", ",\"grounded\":true"),
      placed(12, 2, 0, "0,0,0", ",\"grounded\":false"),
      ..placements,
    ],
    [
      boxed(31, "0,0,0", "10,10,10", 1),
      boxed(32, "20,0,0", "10,10,10", 2),
      ..more,
    ],
    more=",\"assembly\":{\"joints\":[\{joints}]}",
  )
}

///|
/// The second block's way along `way`.
fn sliding(
  way : (Double, Double, Double),
  to : Double,
  step : Double,
) -> @inspect.Trip {
  {
    occurrence: 12,
    travel: Slide(@values.vec3(way.0, way.1, way.2)),
    from: 0.0,
    to,
    step,
    bodies: [],
    against: None,
    gap: 0.0,
    tolerance: None,
    let_go: [],
  }
}

///|
let back : (Double, Double, Double) = (-1.0, 0.0, 0.0)

///|
/// The one pair of the way.
fn only_pair(found : @inspect.Trek) -> @inspect.Passing raise {
  guard found.pairs is [pair] else {
    fail("\{found.pairs.length()} pairs, not one")
  }
  pair
}

///|
test "a block slid into another is in contact from where the gap closes" {
  let model = two_blocks()
  let found = @inspect.travel(model, {
    ..sliding(back, 30.0, 5.0),
    tolerance: Some(0.25),
  })
  assert_eq((found.places, found.pairs.length(), found.apart), (7, 1, 0))
  let pair = only_pair(found)
  assert_eq((pair.a, pair.b), ("Body32", "Body31"))
  guard pair.least is Some((least, at)) else { fail("not measured") }
  assert_true(least.abs() < 1.0e-6 && (at - 10.0).abs() < 1.0e-9)
  assert_eq(pair.runs, [(15.0, 25.0)])
  guard pair.first is Some(first) else { fail("no contact") }
  assert_true((first - 10.0).abs() <= 0.25)
  // Without a tolerance it is the first place tried in contact.
  let plain = only_pair(@inspect.travel(model, sliding(back, 30.0, 5.0)))
  assert_eq(plain.first, Some(15.0))
}

///|
test "blocks that only touch are not in contact" {
  let found = @inspect.travel(two_blocks(), {
    ..sliding(back, 10.0, 5.0),
    tolerance: Some(0.1),
  })
  let pair = only_pair(found)
  guard pair.least is Some((least, 10.0)) else { fail("not at 10") }
  assert_true(least.abs() < 1.0e-6)
  assert_true(pair.runs.is_empty() && pair.first is None)
}

///|
test "with a clearance what is nearer is in contact" {
  let found = @inspect.travel(two_blocks(), {
    ..sliding((0.0, 1.0, 0.0), 20.0, 5.0),
    gap: 12.0,
  })
  let pair = only_pair(found)
  assert_eq(pair.runs, [(0.0, 15.0)])
  assert_eq(pair.first, Some(0.0))
}

///|
test "a body away from the way is not measured" {
  let model = two_blocks(more=[boxed(33, "1000,0,0", "10,10,10", 3)], placements=[
    placed(13, 3, 0, "0,0,0", ",\"grounded\":false"),
  ])
  let found = @inspect.travel(model, sliding(back, 30.0, 10.0))
  assert_eq((found.pairs.length(), found.apart), (1, 1))
  let found = @inspect.travel(model, sliding((1.0, 0.0, 0.0), 980.0, 490.0))
  assert_eq(found.apart, 1)
  let pair = only_pair(found)
  assert_eq((pair.b, pair.first), ("Body33", Some(980.0)))
  // One that is asked for by name is the only one.
  let found = @inspect.travel(model, {
    ..sliding(back, 30.0, 10.0),
    against: Some(["Body31"]),
  })
  assert_eq((found.pairs.length(), found.apart), (1, 0))
}

///|
test "bodies left out move along and are named" {
  let model = two_blocks(more=[boxed(33, "20,20,0", "10,10,10", 2)])
  let trip = { ..sliding(back, 30.0, 5.0), gap: 15.0, }
  let all = @inspect.travel(model, trip)
  assert_eq(all.pairs.length(), 2)
  assert_true(all.not_checked.is_empty())
  let some = @inspect.travel(model, { ..trip, bodies: ["Body32"], })
  assert_eq(some.not_checked, ["Body33"])
  assert_eq(only_pair(some).a, "Body32")
  for wrong in ["Body31", "None"] {
    let found = Some(@inspect.travel(model, { ..trip, bodies: [wrong], })) catch {
      _ => None
    }
    assert_true(found is None)
  }
}

///|
test "a pair can be let go after its first contact" {
  let model = two_blocks()
  for
    let_go in [
      @inspect.LetGo::Bodies(["Body31"]),
      Between(["Body31"], ["Body32"]),
    ] {
    let pair = only_pair(
      @inspect.travel(model, { ..sliding(back, 30.0, 5.0), let_go: [let_go], }),
    )
    assert_eq((pair.runs, pair.first), ([(15.0, 15.0)], Some(15.0)))
  }
}

///|
/// The second block on a slider along x: at 0 the blocks touch, at 10 it is where it stands.
test "a joint is driven on a copy" {
  let side = (occurrence : Int32, x : Int32) => {
    "{\"occurrence\":\{occurrence},\"snap\":{\"type\":\"frame\",\"origin\":[\{x},5,5],\"z\":[1,0,0],\"x\":[0,1,0]}}"
  }
  let model = two_blocks(
    joints="{\"id\":21,\"name\":\"Rail\",\"kind\":\"slider\",\"a\":\{side(11, 10)},\"b\":\{side(12, 20)},\"values\":[10],\"limits\":[null],\"flip\":true,\"offset\":0,\"offset_xy\":[0,0],\"angle\":0}",
  )
  let before = model.save()
  let found = @inspect.travel(model, {
    ..sliding(back, -10.0, 5.0),
    travel: Drive(21),
    from: 10.0,
    tolerance: Some(0.5),
  })
  assert_eq(found.places, 5)
  let pair = only_pair(found)
  guard pair.least is Some((least, at)) else { fail("not measured") }
  assert_true(least.abs() < 1.0e-6)
  assert_eq(at, 0.0)
  assert_eq(pair.runs, [(-5.0, -10.0)])
  guard pair.first is Some(first) else { fail("no contact") }
  assert_true(first.abs() <= 0.5)
  assert_true(model.save() == before)
}

///|
/// Slid 15 mm along (-1, 1, 0) the block ends 15/√2 - 10 = 0.6066 mm above the other.
test "a pair says where it is nearest" {
  let model = two_blocks()
  let pair = only_pair(
    @inspect.travel(model, sliding((-1.0, 1.0, 0.0), 15.0, 15.0)),
  )
  guard pair.least is Some((least, 15.0)) && pair.points is Some((p, q)) else {
    fail("not at 15")
  }
  let across = 15.0 / 2.0.sqrt()
  assert_true((least - (across - 10.0)).abs() < 1.0e-6)
  assert_true((p.y - across).abs() < 1.0e-6 && (q.y - 10.0).abs() < 1.0e-6)
  // Where they overlap there are no such points.
  let over = only_pair(@inspect.travel(model, sliding(back, 30.0, 15.0)))
  assert_true(over.least is Some((0.0, 15.0)) && over.points is None)
}

///|
test "ways that can't be tried are refused" {
  let model = two_blocks()
  let good = sliding(back, 30.0, 5.0)
  let wrong : Array[@inspect.Trip] = [
    { ..good, step: 0.0, },
    { ..good, step: -5.0, },
    { ..good, step: 0.001, },
    { ..good, from: 1.0e30, },
    { ..good, occurrence: 99, },
    { ..good, travel: Slide(@values.vec3(0, 0, 0)), },
    { ..good, travel: Drive(99), },
    { ..good, gap: -1.0, },
    { ..good, gap: 2.0e6, },
    { ..good, tolerance: Some(0.0), },
    { ..good, against: Some(["None"]), },
  ]
  for i, trip in wrong {
    let found = Some(@inspect.travel(model, trip)) catch { _ => None }
    if found is Some(_) {
      fail("case \{i} is not refused")
    }
  }
}

///|
test "a surface in the way is measured and named" {
  assert_true(
    @inspect.travel(two_blocks(), sliding(back, 4.0, 2.0)).surfaces.is_empty(),
  )
  let model = two_blocks(more=[
    "{\"id\":40,\"name\":\"Line\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[15,2]},{\"id\":\"p2\",\"pos\":[15,8]}]}}",
    "{\"id\":41,\"name\":\"Wall\",\"type\":\"surface_extrude\",\"sketch\":40,\"curves\":[\"k1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"8\"},\"operation\":\"new_body\",\"body_names\":[\"Screen\"],\"stays_surface\":true}",
  ])
  let found = @inspect.travel(model, { ..sliding(back, 4.0, 2.0), gap: 2.0, })
  assert_eq(found.surfaces, ["Screen"])
  guard found.pairs is [{ b: "Screen", least: Some(least), .. }, ..] else {
    fail("the surface isn't the nearest")
  }
  assert_eq(least, (1.0, 4.0))
}
