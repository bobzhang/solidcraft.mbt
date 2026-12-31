// Drafts the original's kernel refuses. The first is ported from
// `crates/engine/src/cmd/features_more_tests.rs` (`a_cylinder_drafted_until_it_closes_is_refused_with_the_reason`);
// the others' outcomes are the web app 0.70.0's answers.

///|
fn drafted(id : Int32, faces : String, angle : String) -> String {
  step_of(
    id,
    "draft",
    "\"faces\":[\{faces}],\"neutral\":{\"type\":\"origin\",\"name\":\"XY\"},\"pull\":[0,0,1],\"angle\":\"\{angle} deg\",\"body\":\"Body1\"",
  )
}

///|
fn exact_volume(model : @build.Model) -> Double raise {
  guard body(model, "Body1").shape.brep is Some(brep) else { fail("no record") }
  @dress.measure(brep).0
}

///|
fn drill_and_draft(
  from : String,
  tall : String,
  angle : String,
) -> @build.Model raise {
  opened([
    boxed(1, "Body1", "0,0,0", "30 20 10"),
    step_of(
      2,
      "cylinder",
      "\"base\":[15,10,\{from}],\"axis\":[0,0,1],\"radius\":\"2\",\"height\":\"\{tall}\",\"operation\":\"cut\",\"participants\":[\"Body1\"]",
    ),
    drafted(3, "[17,10,5]", angle),
  ])
}

///|
test "a cylinder drafted until it closes is refused with the reason" {
  // it closes at 10 / tan(6°) ≈ 95.14 of 100
  let pin = step_of(
    1, "cylinder", "\"base\":[0,0,0],\"axis\":[0,0,1],\"radius\":\"10\",\"height\":\"100\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]",
  )
  let model = opened([pin, drafted(2, "[10,0,50]", "6")])
  assert_true(
    reason(model, 1).contains("a drafted cone would close within the face"),
    msg=reason(model, 1),
  )
  assert_true(
    (exact_volume(model) - PI * 10000.0).abs() < 1.0e-9 * PI * 10000.0,
  )
}

///|
/// The hole itself stays open; the surface it is cut from, as long as its tool, would not.
test "a drafted hole whose cone closes within its tool's length is refused" {
  for tool in [("-40", "60", "5"), ("-1", "60", "-5")] {
    let model = drill_and_draft(tool.0, tool.1, tool.2)
    assert_true(
      reason(model, 2).contains("a drafted cone would close within the face"),
      msg=reason(model, 2),
    )
    let whole = 6000.0 - PI * 40.0
    assert_true((exact_volume(model) - whole).abs() < 1.0e-9 * whole)
  }
  // with a tool that ends sooner, or the cone opening along it, it is a cone frustum
  for
    tool in [
      ("-1", "12", "5", 1.0),
      ("-1", "12", "-5", -1.0),
      ("-1", "60", "5", 1.0),
    ] {
    let model = drill_and_draft(tool.0, tool.1, tool.2)
    made(model, 2)
    let top = 2.0 + tool.3 * 10.0 * @det.tan(PI / 36.0)
    let whole = 6000.0 - PI * 10.0 / 3.0 * (4.0 + 2.0 * top + top * top)
    assert_true(
      (exact_volume(model) - whole).abs() < 1.0e-9 * whole,
      msg="\{exact_volume(model)} \{whole}",
    )
  }
}

///|
/// A plate with two round ends, 40 by 20 by 10, its top rim cut off by 1.
test "drafted walls below a tangent chain of chamfers are refused" {
  let plate = [
    drawn(
      1,
      "XY",
      [
        (10.0, 0.0),
        (30.0, 0.0),
        (30.0, 20.0),
        (10.0, 20.0),
        (30.0, 10.0),
        (10.0, 10.0),
      ],
      [
        side("a", 0, 1),
        quarter("b", 4, 1, 2),
        side("c", 2, 3),
        quarter("d", 5, 3, 0),
      ],
    ),
    step_of(
      2, "extrude", "\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"extent\":{\"type\":\"distance\",\"distance\":\"10\"},\"operation\":\"new_body\",\"body_names\":[\"Body1\"]",
    ),
  ]
  let walls = "[20,0,4],[40,10,4],[20,20,4],[0,10,4]"
  let rim = step_of(
    3, "chamfer", "\"edges\":[[20,0,10]],\"distance\":\"1\",\"body\":\"Body1\"",
  )
  let model = opened([..plate, rim, drafted(4, walls, "3")])
  made(model, 2)
  assert_true(
    model.features()[3].outcome is NotCovered(_),
    msg=reason(model, 3),
  )
  // without the chamfers they are drafted: each section is the outline moved in by z tan 3°
  let model = opened([..plate, drafted(3, walls, "3")])
  made(model, 2)
  let t = @det.tan(PI / 60.0)
  let whole = 10.0 * (400.0 + 100.0 * PI) -
    t * 50.0 * (40.0 + 20.0 * PI) +
    PI * t * t * 1000.0 / 3.0
  assert_true(
    (exact_volume(model) - whole).abs() < 1.0e-9 * whole,
    msg="\{exact_volume(model)} \{whole}",
  )
}

///|
const BESIDE_A_POLE : String = "SolidCraft may refuse this draft: it often fails beside a ball's pole or seam."

///|
/// The volumes are by formula. The app often refuses such drafts; it builds these, some with edges and
/// corners of no size at the poles that aren't made here.
test "a drafted wall whose edge runs through a sphere's pole" {
  let block = boxed(1, "Body1", "0,0,0", "30 20 10")
  let ball = (at : String) => {
    step_of(
      2,
      "sphere",
      "\"center\":[\{at}],\"radius\":\"4\",\"operation\":\"join\"",
    )
  }
  let model = opened([block, ball("30,10,5"), drafted(3, "[30,1,5]", "3")])
  made(model, 2)
  assert_eq(model.features()[2].notes, [BESIDE_A_POLE])
  assert_eq(model.bodies()[0].not_final, Some(BESIDE_A_POLE))
  // the ball's middle comes to stand out by 5 sin 3°
  let d = 5.0 * @det.sin(PI / 60.0)
  let whole = 6000.0 -
    @det.tan(PI / 60.0) * 1000.0 +
    PI * (128.0 / 3.0 + 16.0 * d - d * d * d / 3.0)
  assert_true(
    (exact_volume(model) - whole).abs() < 1.0e-9 * whole,
    msg="\{exact_volume(model)} \{whole}",
  )
  // a ball elsewhere is no hindrance: the wall leans in by z tan 3° over its 20 by 10
  let model = opened([block, ball("15,10,10"), drafted(3, "[30,10,5]", "3")])
  made(model, 2)
  let whole = 6000.0 + PI * 128.0 / 3.0 - @det.tan(PI / 60.0) * 1000.0
  assert_true(
    (exact_volume(model) - whole).abs() < 1.0e-9 * whole,
    msg="\{exact_volume(model)} \{whole}",
  )
}

///|
/// The volume is by formula. The app refuses this one (design f124228) and all its kind.
test "a drafted wall that lays a ball's pole bare" {
  let model = opened([
    boxed(1, "Body1", "0,0,0", "34 27 40"),
    step_of(
      2, "sphere", "\"center\":[33,13.5,20],\"radius\":\"3\",\"operation\":\"join\"",
    ),
    drafted(3, "[34,1,5.5]", "8"),
  ])
  made(model, 2)
  assert_eq(model.features()[2].notes, [BESIDE_A_POLE])
  assert_eq(model.bodies()[0].not_final, Some(BESIDE_A_POLE))
  let slope = @det.tan(PI * 8.0 / 180.0)
  // how far the ball's middle comes to stand out of the wall
  let d = (20.0 * slope - 1.0) * @det.cos(PI * 8.0 / 180.0)
  let whole = 36720.0 -
    slope * 1600.0 * 27.0 / 2.0 +
    PI * (18.0 + 9.0 * d - d * d * d / 3.0)
  assert_true(
    (exact_volume(model) - whole).abs() < 1.0e-9 * whole,
    msg="\{exact_volume(model)} \{whole}",
  )
}

///|
/// The volumes are by formula. The app's own check refuses the first, as it often does here; the
/// second it builds.
test "a drafted wall about a line through a ball's seam" {
  let steps = [
    boxed(1, "Body1", "0,0,0", "30 20 20"),
    step_of(
      2, "sphere", "\"center\":[29,10,14],\"radius\":\"4\",\"operation\":\"join\"",
    ),
  ]
  let about = (z : String) => {
    opened(
      [
        ..steps,
        step_of(
          3,
          "draft",
          "\"faces\":[[30,1,5]],\"neutral\":{\"type\":\"offset\",\"base\":{\"type\":\"origin\",\"name\":\"XY\"},\"distance\":\"\{z}\"},\"pull\":[0,0,1],\"angle\":\"2 deg\",\"body\":\"Body1\"",
        ),
      ],
    )
  }
  let model = about("14")
  made(model, 2)
  assert_eq(model.features()[2].notes, [BESIDE_A_POLE])
  assert_eq(model.bodies()[0].not_final, Some(BESIDE_A_POLE))
  // the cap that stands out of the wall, which leans out below the ball's middle and in above
  let d = @det.cos(PI / 90.0)
  let whole = 12000.0 +
    1600.0 * @det.tan(PI / 90.0) +
    PI * (4.0 - d) * (4.0 - d) * (8.0 + d) / 3.0
  assert_true(
    (exact_volume(model) - whole).abs() < 1.0e-9 * whole,
    msg="\{exact_volume(model)} \{whole}",
  )
  let model = about("0")
  made(model, 2)
  assert_eq(model.features()[2].notes, [])
}
