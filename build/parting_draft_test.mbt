// Parting drafts in designs. Ported from `crates/engine/src/cmd/parting_draft_tests.rs`: every
// volume is integrated from the sections the method gives, `g − h·tan(angle)` out from where the
// wall was at a height `h` from the parting plane, `g` 0 for shrink and the taller side's height
// × tan(angle) for enlarge. The last ones hold what the app says or builds.

///|
fn tan_of(degrees : Double) -> Double {
  @det.tan(degrees * PI / 180.0)
}

///|
/// Simpson's rule: exact for the walls, close for arcs.
fn summed(f : (Double) -> Double, a : Double, b : Double) -> Double {
  let n = 2000
  let h = (b - a) / n.to_double()
  let mut sum = f(a) + f(b)
  for i in 1..<n {
    sum += f(a + i.to_double() * h) * (if i % 2 == 1 { 4.0 } else { 2.0 })
  }
  sum * h / 3.0
}

///|
/// The 40 × 30 section, `d` out from its sides.
fn grown(d : Double) -> Double {
  (40.0 + 2.0 * d) * (30.0 + 2.0 * d)
}

///|
/// A 40 × 30 block from `z0` to `z1`.
fn drafted_slab(z0 : Double, z1 : Double) -> String {
  boxed(1, "Body1", "-20,-15,\{z0}", "40 30 \{z1 - z0}")
}

///|
fn post(
  id : Int32,
  name : String,
  base : String,
  axis : String,
  radius : Double,
  height : Double,
  operation : String,
) -> String {
  "{\"id\":\{id},\"name\":\"\{name}\",\"type\":\"cylinder\",\"base\":[\{base}],\"axis\":[\{axis}],\"radius\":\"\{radius}\",\"height\":\"\{height}\",\"operation\":\"\{operation}\",\"body_names\":[\"Body1\"]}"
}

///|
/// The steps with a parting draft after them, about the plane `z` along `axis`.
fn parted(
  steps : Array[String],
  z : Double,
  angle : Double,
  shrink~ : Bool = false,
  rest~ : String = "",
  plane~ : String = "XY",
  normal~ : String = "0,0,1",
) -> @build.Model raise {
  let method_ = if shrink { ",\"method\":\"shrink\"" } else { "" }
  opened(
    [
      ..steps,
      step_of(
        steps.length() + 1,
        "parting_draft",
        "\"plane\":{\"type\":\"offset\",\"base\":{\"type\":\"origin\",\"name\":\"\{plane}\"},\"distance\":\"\{z}\"},\"angle\":\"\{angle} deg\",\"normal\":[\{normal}]\{method_}\{rest}",
      ),
    ],
  )
}

///|
/// Why the last step was refused.
fn no_draft(model : @build.Model) -> String {
  reason(model, model.features().length() - 1)
}

///|
fn says(text : String, parts : Array[String]) -> Unit raise {
  for part in parts {
    assert_true(text.contains(part), msg="`\{part}` in: \{text}")
  }
}

///|
/// The body's volume and that of its last step's build, which must have been made.
fn draft_volume(model : @build.Model, name~ : String = "Body1") -> Double raise {
  made(model, model.features().length() - 1)
  guard body(model, name).shape.brep is Some(brep) else { fail("no record") }
  @dress.measure(brep).0
}

///|
fn cylinders(model : @build.Model) -> Array[Double] raise {
  guard body(model, "Body1").shape.brep is Some(brep) else { fail("no record") }
  brep.faces.filter_map(f => {
    match f.surface {
      Cylinder(radius~, ..) => Some(radius)
      _ => None
    }
  })
}

///|
fn cones(model : @build.Model) -> Array[Double] raise {
  guard body(model, "Body1").shape.brep is Some(brep) else { fail("no record") }
  brep.faces.filter_map(f => {
    match f.surface {
      Cone(half_angle~, ..) => Some(half_angle.abs() * 180.0 / PI)
      _ => None
    }
  })
}

///|
fn tagged(body : @build.Body, tag : String) -> Int32 {
  body.shape.faces.filter(f => f.name.contains(tag)).length()
}

///|
test "a box with equal halves tapers away from the parting plane" {
  let k = tan_of(3.0)
  for shrink in [true, false] {
    let g = if shrink { 0.0 } else { 15.0 * k }
    let model = parted([drafted_slab(-15.0, 15.0)], 0.0, 3.0, shrink~)
    let want = 2.0 * summed(h => grown(g - h * k), 0.0, 15.0)
    near(draft_volume(model), want)
    assert_eq(names(model), ["Body1"])
  }
}

///|
test "unequal halves meet on one outline with no step" {
  let k = tan_of(5.0)
  let model = parted([drafted_slab(0.0, 30.0)], 10.0, 5.0)
  let g = 20.0 * k
  near(
    draft_volume(model),
    summed(h => grown(g - h * k), 0.0, 20.0) +
    summed(h => grown(g - h * k), 0.0, 10.0),
  )
  // four walls in two pieces each, the top and the bottom: no ledge in the parting plane
  let (faces, _, _) = counts(body(model, "Body1"))
  assert_eq(faces, 10)
}

///|
test "a kept wall the other side grows past is refused as a step" {
  let steps = [
    boxed(1, "Body1", "0,0,0", "10 10 10"),
    box(2, "1,0,10", "8 10 10", "join"),
  ]
  let model = parted(steps, 10.0, 10.0, rest=",\"exclude\":[[0,5,5]]")
  says(no_draft(model), ["don't meet on the same outline"])
  near(volume(body(model, "Body1")), 1800.0)
}

///|
test "a plane on a face drafts the whole body away from it" {
  let k = tan_of(3.0)
  let model = parted([drafted_slab(0.0, 20.0)], 0.0, 3.0, shrink=true)
  near(draft_volume(model), summed(h => grown(-h * k), 0.0, 20.0))
  let before = face_names(body(opened([drafted_slab(0.0, 20.0)]), "Body1"))
  assert_eq(face_names(body(model, "Body1")), before)
}

///|
test "a plane that misses the body is refused" {
  says(no_draft(parted([drafted_slab(0.0, 20.0)], -5.0, 3.0)), [
    "doesn't reach the body",
  ])
}

///|
test "a round whose axis lies in the parting plane is left alone" {
  let k = tan_of(3.0)
  let steps = [
    boxed(1, "Body1", "-9,-4,-6", "18 8 12"),
    post(2, "Right", "9,-4,0", "0,1,0", 6.0, 8.0, "join"),
    post(3, "Left", "-9,-4,0", "0,1,0", 6.0, 8.0, "join"),
  ]
  let model = parted(steps, 0.0, 3.0, shrink=true)
  let got = draft_volume(model)
  let want = 2.0 *
    summed(
      z => {
        (18.0 + 2.0 * (if z < 6.0 { 36.0 - z * z } else { 0.0 }).sqrt()) *
        (8.0 - 2.0 * z * k)
      },
      0.0,
      6.0,
    )
  assert_true((got - want).abs() < 1.0e-2, msg="\{got} against \{want}")
  assert_true(cylinders(model).all(r => r == 6.0))
}

///|
test "rounds along the pull are drafted with the walls" {
  let k = tan_of(3.0)
  let steps = [
    drafted_slab(-15.0, 15.0),
    step_of(
      2, "fillet", "\"edges\":[[20,15,0],[-20,15,0],[20,-15,0],[-20,-15,0]],\"radius\":\"5\"",
    ),
  ]
  let model = parted(steps, 0.0, 3.0)
  let section = (d : Double) => grown(d) - (4.0 - PI) * (5.0 + d) * (5.0 + d)
  near(
    draft_volume(model),
    2.0 * summed(h => section((15.0 - h) * k), 0.0, 15.0),
  )
}

///|
test "a round across the pull is refused by name and nothing changes" {
  let steps = [
    drafted_slab(-15.0, 15.0),
    "{\"id\":2,\"name\":\"Fillet\",\"type\":\"fillet\",\"edges\":[[20,0,15]],\"radius\":\"3\"}",
  ]
  let model = parted(steps, 0.0, 3.0)
  says(no_draft(model), [
    "an't draft one face at 3°", "from Fillet", "move Parting Draft before Fillet",
    "blend",
  ])
  assert_true(!no_draft(model).contains("full-round"))
  near(volume(body(model, "Body1")), volume(body(opened(steps), "Body1")))
}

///|
test "split keeps the sides as named bodies with the same face names" {
  let joined = parted([drafted_slab(-15.0, 15.0)], 0.0, 3.0)
  let whole = body(joined, "Body1")
  assert_eq(tagged(whole, "#[F2:split:pos]"), 4)
  assert_eq(tagged(whole, "#[F2:split:neg]"), 4)
  for named in [false, true] {
    let rest = if named { ",\"body_names\":[\"Cope\",\"Drag\"]" } else { "" }
    let model = parted(
      [drafted_slab(-15.0, 15.0)],
      0.0,
      3.0,
      rest=",\"split\":true\{rest}",
    )
    let (up, down) = if named {
      ("Cope", "Drag")
    } else {
      ("Body1 (pos)", "Body1 (neg)")
    }
    assert_eq(names(model), [up, down])
    near(
      draft_volume(model, name=up) + draft_volume(model, name=down),
      draft_volume(joined),
    )
    for one in [(up, "pos"), (down, "neg")] {
      let side = body(model, one.0)
      assert_true(side.shape.faces.any(f => f.name == "F2:parting"))
      let walls = side.shape.faces.filter(f => {
        f.name.contains("#[F2:split:\{one.1}]")
      })
      assert_eq(walls.length(), 4)
      for wall in walls {
        assert_true(whole.shape.faces.any(f => f.name == wall.name))
      }
    }
  }
}

///|
test "bad parting drafts are refused" {
  says(no_draft(parted([drafted_slab(-15.0, 15.0)], 0.0, 0.0)), [
    "more than 0 deg",
  ])
  says(no_draft(parted([drafted_slab(-15.0, 15.0)], 0.0, 50.0)), [
    "less than 45 deg",
  ])
  says(
    no_draft(
      parted([drafted_slab(-15.0, 15.0)], 0.0, 3.0, rest=",\"body\":\"Nope\""),
    ),
    ["Nope"],
  )
  says(
    no_draft(
      parted(
        [drafted_slab(0.0, 20.0)],
        0.0,
        1.5,
        rest=",\"exclude\":[[100,100,100]]",
      ),
    ),
    ["Keep undrafted: no face"],
  )
}

///|
/// A block with some sides drafted already.
fn tilted(block : String, faces : String, angle : Double) -> Array[String] {
  [
    block,
    step_of(
      2,
      "draft",
      "\"faces\":[\{faces}],\"neutral\":{\"type\":\"origin\",\"name\":\"XY\"},\"pull\":[0,0,1],\"angle\":\"\{angle} deg\"",
    ),
  ]
}

///|
/// How many flat faces lean by so many degrees from upright.
fn leaning_flats(model : @build.Model, angle : Double) -> Int32 raise {
  guard body(model, "Body1").shape.brep is Some(brep) else { fail("no record") }
  let z = @det.sin(angle * PI / 180.0)
  brep.faces
  .filter(f => {
    let (a, b) = match f.surface {
      Plane(u_axis~, v_axis~, ..) => (u_axis, v_axis)
      PlaneThrough(origin~, u_point~, v_point~) =>
        (u_point - origin, v_point - origin)
      _ => return false
    }
    @geom.directed_unit(@geom.vector_cross(a, b)) is Some(n) &&
    (n.z.abs() - z).abs() < 1.0e-6
  })
  .length()
}

///|
test "a face that already has the draft is left alone" {
  let model = parted(
    tilted(drafted_slab(0.0, 20.0), "[20,0,10]", 5.0),
    0.0,
    1.0,
  )
  made(model, 2)
  assert_eq(leaning_flats(model, 5.0), 1)
  assert_eq(leaning_flats(model, 1.0), 3)
}

///|
test "a face leaning back toward the parting plane is refused as an undercut" {
  let model = parted(
    tilted(drafted_slab(-15.0, 15.0), "[20,0,10]", 5.0),
    0.0,
    1.0,
  )
  says(no_draft(model), [
    "undercut", "keep them undrafted, or check the parting plane",
  ])
}

///|
test "a cone cut through its axis is left alone" {
  let cone = step_of(
    1, "cone", "\"base\":[-20,0,0],\"axis\":[1,0,0],\"radius\":\"10\",\"top_radius\":\"6\",\"height\":\"40\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]",
  )
  let model = parted([cone], 0.0, 1.0)
  made(model, 1)
  assert_eq(names(model), ["Body1"])
}

///|
let all_sides : String = "[20,0,10],[-20,0,10],[0,15,10],[0,-15,10]"

///|
test "a round added after a draft is left alone" {
  let steps = [
    ..tilted(drafted_slab(0.0, 20.0), all_sides, 2.0),
    step_of(
      3,
      "fillet",
      "\"edges\":[[\{20.0 - 20.0 * tan_of(2.0)},0,20]],\"radius\":\"3\"",
    ),
    post(4, "Bore", "0,0,-5", "0,0,1", 2.0, 30.0, "cut"),
  ]
  let model = parted(steps, 0.0, 1.0)
  made(model, 4)
  assert_eq(cones(model).length(), 1)
  assert_eq(cylinders(model), [3.0])
}

///|
test "a body drafted already says so" {
  let model = parted(tilted(drafted_slab(0.0, 20.0), all_sides, 2.0), 0.0, 1.0)
  says(no_draft(model), ["already lean away"])
}

///|
/// The block across XY with a Ø8 hole, parted at 1°, then a Ø6 hole drilled beside it.
fn drafted_then_drilled() -> Array[String] {
  [
    drafted_slab(-10.0, 10.0),
    post(2, "One", "-8,0,-15", "0,0,1", 4.0, 30.0, "cut"),
    step_of(
      3, "parting_draft", "\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"angle\":\"1 deg\",\"normal\":[0,0,1]",
    ),
    post(4, "Two", "8,0,-15", "0,0,1", 3.0, 30.0, "cut"),
  ]
}

///|
test "cones from an earlier draft keep their taper" {
  let model = parted(drafted_then_drilled(), 0.0, 1.0)
  made(model, 4)
  let angles = cones(model)
  assert_true(angles.length() >= 4)
  assert_true(angles.all(a => (a - 1.0).abs() < 1.0e-9))
}

///|
test "faces drafted at a smaller angle are refused as already tilted" {
  let why = no_draft(parted(drafted_then_drilled(), 0.0, 2.0))
  says(why, [
    "already lean away, but by less than the angle", "give them at least 2° where they're made",
  ])
  assert_true(!why.contains("rounds come after"))
}

///|
test "a hole across the pull is refused as a hole and drafts when it is kept" {
  let steps = [
    drafted_slab(-10.0, 10.0),
    post(2, "Cross", "-25,0,5", "1,0,0", 3.0, 50.0, "cut"),
  ]
  let why = no_draft(parted(steps, 0.0, 1.0))
  says(why, [
    "is a hole or inside round not square to the parting plane (", "): keep them undrafted",
  ])
  assert_true(!why.contains("rounds come after"))
  let model = parted(steps, 0.0, 1.0, rest=",\"exclude\":[[0,3,5]]")
  made(model, 2)
  assert_true(!cylinders(model).is_empty())
  assert_true(cylinders(model).all(r => (r - 3.0).abs() < 1.0e-9))
}

///|
test "a boss off the parting plane is refused as an undercut" {
  let steps = [
    drafted_slab(0.0, 6.0),
    post(2, "Boss", "12,0,6", "0,0,1", 4.0, 4.0, "join"),
  ]
  let why = no_draft(parted(steps, 0.0, 1.0, plane="YZ", normal="1,0,0"))
  says(why, ["undercut"])
  assert_true(!why.contains("can't follow"))
}

///|
/// A square of 40 with one corner replaced by an arc about `c`, 10 thick.
fn plate_with_arc(top : Double, c : Double) -> Array[String] {
  let points = [
    (-20.0, top),
    (-20.0, -20.0),
    (20.0, -20.0),
    (20.0, 0.0),
    (0.0, top),
    (c, 0.0),
  ]
  [
    drawn(1, "XY", points, [
      side("a", 0, 1),
      side("b", 1, 2),
      side("c", 2, 3),
      quarter("d", 5, 3, 4),
      side("e", 4, 0),
    ]),
    "{\"id\":2,\"name\":\"Plate\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"extent\":{\"type\":\"distance\",\"distance\":\"10\"},\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
  ]
}

///|
test "an arc tangent to one wall is not an undercut" {
  let model = parted(
    plate_with_arc(24.49489742783178, -5.0),
    -5.0,
    1.5,
    plane="XZ",
    normal="0,1,0",
  )
  let why = no_draft(model)
  says(why, ["can't follow"])
  assert_true(!why.contains("undercut"))
}

///|
test "a step at the parting line names the round and suggests shrink" {
  let model = parted(
    plate_with_arc(20.0, 0.0),
    0.0,
    1.5,
    plane="XZ",
    normal="0,1,0",
  )
  says(no_draft(model), ["step", "left alone", "Try Shrink"])
}

///|
test "a boss's top round parted through its axis is refused" {
  let steps = [
    post(1, "Puck", "0,0,0", "0,0,1", 15.0, 20.0, "new_body"),
    "{\"id\":2,\"name\":\"TopRound\",\"type\":\"fillet\",\"edges\":[[15,0,20]],\"radius\":\"2\"}",
  ]
  // (refused by name there; here a round held as a blend isn't cut in two yet)
  let model = parted(steps, 0.0, 1.5, plane="XZ", normal="0,-1,0")
  assert_true(!(model.features()[2].outcome is Made))
}

///|
/// A block whose sides widen by so many degrees going up.
fn widening(angle : Double) -> Array[String] {
  let w = 20.0 + 10.0 * tan_of(angle)
  [
    drawn(1, "XZ", [(-20.0, 0.0), (20.0, 0.0), (w, 10.0), (-w, 10.0)], [
      side("a", 0, 1),
      side("b", 1, 2),
      side("c", 2, 3),
      side("d", 3, 0),
    ]),
    step_of(
      2, "extrude", "\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"extent\":{\"type\":\"distance\",\"distance\":\"30\"},\"operation\":\"new_body\",\"body_names\":[\"Body1\"]",
    ),
  ]
}

///|
test "a side almost along the pull is refused with what to do" {
  let why = no_draft(parted(widening(0.005), 0.0, 1.5))
  says(why, [
    "almost, but not exactly, along the pull (within 0.01°)", "make them exactly along the pull where they're made",
  ])
  assert_true(!why.contains("undercut"))
  let why = no_draft(parted(widening(-0.5), 0.0, 1.0))
  says(why, ["already lean"])
  assert_true(!why.contains("suppress that draft"))
}

///|
test "a window through a wall is an undercut but a pocket from the parting face is not" {
  let wall = [
    boxed(1, "Body1", "-30,-5,0", "60 10 50"),
    "{\"id\":2,\"name\":\"Window\",\"type\":\"box\",\"corner\":[-10,-5,15],\"length\":\"20\",\"width\":\"10\",\"height\":\"20\",\"operation\":\"cut\"}",
  ]
  says(no_draft(parted(wall, 0.0, 1.5)), ["undercut", "Window"])
  let pocket = [drafted_slab(0.0, 20.0), box(2, "-10,-5,0", "20 10 5", "cut")]
  made(parted(pocket, 0.0, 1.5), 2)
}

///|
test "a kept bore stays as drawn" {
  for z in [(0.0, 20.0), (-10.0, 10.0)] {
    let steps = [
      drafted_slab(z.0, z.1),
      post(2, "Bore", "0,0,-30", "0,0,1", 5.0, 60.0, "cut"),
    ]
    let model = parted(
      steps,
      0.0,
      1.5,
      rest=",\"exclude\":[[5,0,\{(z.0 + z.1) / 2.0 + 1.0}]]",
    )
    made(model, 2)
    assert_true(!cylinders(model).is_empty())
    assert_true(cylinders(model).all(r => (r - 5.0).abs() < 1.0e-9))
  }
}

///|
test "a kept round tangent to a drafted wall is refused" {
  let steps = [
    drafted_slab(0.0, 20.0),
    step_of(2, "fillet", "\"edges\":[[20,15,10]],\"radius\":\"5\""),
  ]
  let r = 5.0 * 0.7071067811865476
  let model = parted(
    steps,
    0.0,
    1.5,
    rest=",\"exclude\":[[\{15.0 + r},\{10.0 + r},10]]",
  )
  says(no_draft(model), [
    "is tangent to a drafted wall and cannot be kept undrafted", "remove the listed face from Keep undrafted, or add the walls next to the listed face to Keep undrafted",
  ])
}

///|
test "a tiny angle drafts upright walls" {
  for angle in [1.0e-3, 1.0e-6] {
    let why = no_draft(parted([drafted_slab(-10.0, 10.0)], 0.0, angle))
    assert_true(!why.contains("already"), msg=why)
  }
}

///|
/// The app's answers: a hole's tool reaches a length past the block, and the cone it would become
/// has its tip within that length though not within the block.
test "a hole closes within its tool, not within the body" {
  let steps = (over : Double) => {
    [
      boxed(1, "Body1", "0,0,0", "30 20 21"),
      post(2, "Bore", "15,10,-1", "0,0,1", 1.5, 22.0 + over, "cut"),
    ]
  }
  says(no_draft(parted(steps(1.0), 4.0, 5.0, shrink=true)), [
    "draft: a drafted cone would close within the face",
  ])
  made(parted(steps(1.0), 16.0, 5.0, shrink=true), 2)
  // a plain draft of a post cut short is held to the same
  let short = [
    post(1, "Post", "20,10,-2", "0,0,1", 2.2, 50.0, "new_body"),
    box(2, "0,0,20", "50 20 60", "cut"),
    step_of(
      3, "draft", "\"faces\":[[22.2,10,10]],\"neutral\":{\"type\":\"origin\",\"name\":\"XY\"},\"pull\":[0,0,1],\"angle\":\"6 deg\"",
    ),
  ]
  says(no_draft(opened(short)), [
    "draft: a drafted cone would close within the face",
  ])
}

///|
/// The app's numbers: the round side of a post parted through its axis is one face again.
test "a post parted through its axis keeps one side" {
  let steps = [post(1, "Post", "17,10.5,0", "0,0,1", 10.5, 20.0, "new_body")]
  let model = parted(steps, 17.0, 3.0, plane="YZ", normal="1,0,0")
  assert_true((draft_volume(model) - 7146.620763).abs() < 1.0e-5)
  assert_eq(counts(body(model, "Body1")), (5, 9, 6))
}

///|
/// Built here, but refused by the app's kernel for reasons of its own.
test "a draft beside a bevel that runs on smoothly is refused" {
  let points = [
    (12.0, 0.0),
    (35.0, 0.0),
    (35.0, 24.0),
    (12.0, 24.0),
    (35.0, 12.0),
    (12.0, 12.0),
  ]
  let steps = [
    drawn(1, "XY", points, [
      side("a", 0, 1),
      quarter("b", 4, 1, 2),
      side("c", 2, 3),
      quarter("d", 5, 3, 0),
    ]),
    step_of(
      2, "extrude", "\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"extent\":{\"type\":\"distance\",\"distance\":\"21\"},\"operation\":\"new_body\",\"body_names\":[\"Body1\"]",
    ),
    step_of(3, "chamfer", "\"edges\":[[17.5,0,21]],\"distance\":\"2\""),
  ]
  let model = parted(steps, 8.0, 3.0)
  assert_true(model.features()[3].outcome is NotCovered(_))
}

///|
/// A later step aimed at a body whose name Split body changed is told the bodies to pick, both
/// ways; any other unknown body keeps its plain error.
test "a step aimed at a body split renamed names the choices" {
  let bore = (id : Int32, name : String) => {
    step_of(
      id,
      "cylinder",
      "\"base\":[0,0,-15],\"axis\":[0,0,1],\"radius\":\"3\",\"height\":\"30\",\"operation\":\"cut\",\"participants\":[\"\{name}\"]",
    )
  }
  let halves = (rest : String) => {
    step_of(
      2,
      "parting_draft",
      "\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"angle\":\"1 deg\",\"normal\":[0,0,1]\{rest}",
    )
  }
  let why = no_draft(
    opened([
      drafted_slab(-10.0, 10.0),
      halves(",\"split\":true"),
      bore(3, "Body1"),
    ]),
  )
  says(why.to_lower(), [
    "unknown body `body1`", "pick body1 (pos) or body1 (neg)",
  ])
  let why = no_draft(
    opened([drafted_slab(-10.0, 10.0), halves(""), bore(3, "Body1 (pos)")]),
  )
  says(why.to_lower(), ["unknown body `body1 (pos)`", "pick body1"])
  let why = no_draft(
    opened([drafted_slab(-10.0, 10.0), halves(""), bore(3, "Other")]),
  )
  says(why.to_lower(), ["unknown body `other`"])
  assert_true(!why.contains("pick"))
}

///|
test "a sketch corner round is told to be drawn square" {
  let points = [
    (-20.0, 15.0),
    (-20.0, -15.0),
    (20.0, -15.0),
    (20.0, 13.0),
    (18.0, 15.0),
    (18.0, 13.0),
  ]
  let steps = [
    drawn(1, "XY", points, [
      side("a", 0, 1),
      side("b", 1, 2),
      side("c", 2, 3),
      quarter("d", 5, 3, 4),
      side("e", 4, 0),
    ]),
    "{\"id\":2,\"name\":\"Plate\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"extent\":{\"type\":\"distance\",\"distance\":\"10\"},\"operation\":\"new_body\",\"body_names\":[\"Body1\"]}",
  ]
  let why = no_draft(parted(steps, 0.0, 1.0, plane="XZ", normal="0,-1,0"))
  says(why, [
    "from Plate", "draw these corners square in Plate, then round them after the draft",
  ])
  assert_true(!why.contains("before Plate"))
}

///|
test "a fillet before a join is not named to move before" {
  let steps = [
    drafted_slab(0.0, 10.0),
    "{\"id\":2,\"name\":\"BottomRound\",\"type\":\"fillet\",\"edges\":[[20,0,0]],\"radius\":\"2\"}",
    post(3, "Post", "0,0,10", "0,0,1", 4.0, 10.0, "join"),
  ]
  let why = no_draft(parted(steps, 5.0, 1.0))
  says(why, ["from BottomRound"])
  assert_true(!why.contains("before BottomRound"))
}

///|
/// The app's answers: its kernel bounds no normals on a sphere held with its poles.
test "a ball's face can't be checked for draft" {
  let steps = [
    boxed(1, "Body1", "0,0,0", "30 20 21"),
    step_of(
      2, "sphere", "\"center\":[15,10,17],\"radius\":\"6\",\"operation\":\"join\"",
    ),
  ]
  says(no_draft(parted(steps, 0.0, 3.0, shrink=true)), [
    "1 can't be checked for draft (1 from S2: F2:side): draft these faces by hand",
  ])
}
