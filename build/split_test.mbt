// Split bodies, wedges, bosses and snap fits: volumes, faces and refusals worked out by hand.

///|
fn split(id : Int32, tool : String) -> String {
  "{\"id\":\{id},\"name\":\"Split\{id}\",\"type\":\"split\",\"body\":\"Body1\",\{tool}}"
}

///|
fn raised(distance : String) -> String {
  "\"plane\":{\"type\":\"offset\",\"base\":{\"type\":\"origin\",\"name\":\"XY\"},\"distance\":\"\{distance}\"}"
}

///|
fn volumes(model : @build.Model) -> Array[(String, Double)] raise {
  model
  .bodies()
  .map(b => {
    guard b.brep is Some(brep) else { fail("\{b.name} has no record") }
    let (v, _) = @boolean.measure(brep)
    (b.name, (v * 1.0e6).round() / 1.0e6)
  })
}

///|
test "a plane splits a body, the side it faces first" {
  let base = box(1, "0,0,0", "10 20 30", "new_body")
  let model = @build.Model::open(design([base, split(2, raised("10"))]))
  made(model, 1)
  assert_eq(volumes(model), [("Body1", 4000.0), ("Body1 (1)", 2000.0)])
  for name in ["Body1", "Body1 (1)"] {
    assert_true(
      body(model, name).shape.faces.any(n => n.name.has_prefix("F2:section")),
    )
  }
  // The piece under the point keeps the name.
  let kept = @build.Model::open(
    design([base, split(2, "\{raised("10")},\"keep_name_at\":[5,5,5]")]),
  )
  assert_eq(volumes(kept), [("Body1", 2000.0), ("Body1 (1)", 4000.0)])
  let outside = @build.Model::open(
    design([base, split(2, "\{raised("10")},\"keep_name_at\":[5,5,50]")]),
  )
  assert_eq(
    reason(outside, 1),
    "keep_name_at is outside every split piece; choose a point on the piece that should keep the name",
  )
  let beside = @build.Model::open(design([base, split(2, raised("40"))]))
  assert_eq(
    reason(beside, 1),
    "the splitting plane does not cut `Body1`: the whole body is on one side of it, so there is nothing to split off",
  )
  assert_eq(volumes(beside), [("Body1", 6000.0)])
}

///|
test "a sketch line and the face of another body split too" {
  let base = box(1, "0,0,0", "10 20 30", "new_body")
  // A line along y at x = 4, in the ground plane.
  let line = outline(2, "XY", [(4.0, -5.0), (4.0, 25.0), (9.0, 25.0)])
  let by_line = @build.Model::open(
    design([base, line, split(3, "\"sketch\":2,\"line\":\"l1\"")]),
  )
  made(by_line, 2)
  let found = volumes(by_line).map(v => v.1)
  found.sort()
  assert_eq(found, [2400.0, 3600.0])
  // The top of another box at z = 6: what is behind it comes first.
  let tool = box(2, "20,0,0", "5 5 6", "new_body")
  let by_face = @build.Model::open(
    design([
      base,
      tool,
      split(
        3, "\"tool\":{\"body\":\"Body2\",\"point\":[22,2,6]},\"face_names\":[\"F2:+z\"]",
      ),
    ]),
  )
  made(by_face, 2)
  assert_eq(volumes(by_face), [
    ("Body1", 1200.0),
    ("Body2", 150.0),
    ("Body1 (1)", 4800.0),
  ])
  // What isn't covered leaves the body whole and says so.
  for
    more in [
      "\"tool\":{\"body\":\"Body2\",\"point\":[22,2,6]}", "\"sketch\":2,\"curves\":[\"l1\",\"l2\"]",
      "\"tool_bodies\":[\"Body2\"]",
    ] {
    let model = @build.Model::open(design([base, tool, split(3, more)]))
    assert_true(model.features()[2].outcome is NotCovered(_), msg=more)
    assert_eq(volumes(model)[0], ("Body1", 6000.0))
    assert_true(model.bodies()[0].not_final is Some(_))
  }
}

///|
test "a wedge is a box with its far face drawn in" {
  let wedge = (x_max : String) => {
    @build.Model::open(
      design([
        "{\"id\":1,\"name\":\"Wedge1\",\"type\":\"wedge\",\"corner\":[1,2,3],\"length\":\"10\",\"width\":\"6\",\"height\":\"8\",\"top_x_min\":\"2\",\"top_x_max\":\"\{x_max}\",\"top_z_min\":\"1\",\"top_z_max\":\"5\",\"operation\":\"new_body\"}",
      ]),
    )
  }
  assert_eq(volumes(wedge("7")), [("Body1", 280.0)])
  assert_true(!(wedge("1").features()[0].outcome is Made))
}

///|
fn boss(id : Int32, more : String) -> String {
  "{\"id\":\{id},\"name\":\"Boss\{id}\",\"type\":\"boss\",\"position\":[10,10,5],\"direction\":[0,0,1],\"face_names\":[\"F1:+z\"],\"diameter\":\"8\",\"height\":\"10\"\{more}}"
}

///|
test "a boss stands on its face with its hole and ribs" {
  let base = box(1, "0,0,0", "20 20 5", "new_body")
  let pi = 3.14159265358979323846
  let volume_of = (more : String) => {
    let model = @build.Model::open(design([base, boss(2, more)]))
    made(model, 1)
    let shown = model.bodies()
    assert_eq(shown.length(), 1)
    volume(body(model, "Body1"))
  }
  near(volume_of(""), 2000.0 + 160.0 * pi)
  near(
    volume_of(",\"hole_diameter\":\"3\",\"hole_depth\":\"6\""),
    2000.0 + 160.0 * pi - 13.5 * pi,
  )
  let refused = (more : String) => {
    reason(@build.Model::open(design([base, boss(2, more)])), 1)
  }
  assert_eq(
    refused(",\"hole_diameter\":\"9\""),
    "the boss hole must fit inside the boss",
  )
  assert_eq(
    refused(",\"draft\":\"60 deg\""),
    "the draft closes the boss before its top",
  )
  assert_eq(
    refused(",\"hole_diameter\":\"0.001\""),
    "the boss's hole_diameter must be at least 0.01 mm (got 0.001 mm)",
  )
  let fillet = @build.Model::open(design([base, boss(2, ",\"fillet\":\"1\"")]))
  assert_true(fillet.features()[1].outcome is NotCovered(_))
}

///|
test "a snap fit is an arm with a catch" {
  let base = box(1, "0,0,0", "20 20 5", "new_body")
  let arm = (length : String) => {
    @build.Model::open(
      design([
        base,
        "{\"id\":2,\"name\":\"Snap1\",\"type\":\"snap_fit\",\"position\":[10,10,5],\"direction\":[0,0,1],\"hook\":[1,0,0],\"face_names\":[\"F1:+z\"],\"length\":\"\{length}\",\"thickness\":\"2\",\"width\":\"4\",\"catch_depth\":\"1\",\"catch_length\":\"3\"}",
      ]),
    )
  }
  let model = arm("12")
  made(model, 1)
  // An arm of 2 x 12 and a catch of 1 x 3 / 2, 4 wide.
  assert_eq(volumes(model), [("Body1", 2102.0)])
  assert_eq(
    reason(arm("3"), 1),
    "the snap fit's catch must be shorter than its arm",
  )
}

///|
/// The bodies whose names may be each other's.
fn unsure_names(model : @build.Model) -> Array[String] {
  model.bodies().filter(b => b.name_note is Some(_)).map(b => b.name)
}

///|
test "the pieces of one side come in the order they were made" {
  // A bar with two posts, split through the posts. SolidCraft gives the same order for such
  // designs (order-a to order-q).
  let first = box(2, "20,1,5", "9 8 10", "join")
  let second = box(3, "1,1,5", "4 8 10", "join")
  let base = box(1, "0,0,0", "30 10 5", "new_body")
  let open = (more : String) => {
    @build.Model::open(
      design([base, first, second, split(4, "\{raised("10")}\{more}")]),
    )
  }
  let plain = open("")
  made(plain, 3)
  assert_eq(volumes(plain), [
    ("Body1", 360.0),
    ("Body1 (1)", 2020.0),
    ("Body1 (2)", 160.0),
  ])
  assert_eq(unsure_names(plain), [])
  let post = open(",\"keep_name_at\":[2,5,12]")
  assert_eq(volumes(post), [
    ("Body1", 160.0),
    ("Body1 (1)", 360.0),
    ("Body1 (2)", 2020.0),
  ])
  assert_eq(unsure_names(post), [])
}

///|
test "pieces made over the same time go by their faces, or say that their names are unsure" {
  // The posts are square pegs; the first gets a hole after the second is there.
  let base = [
    box(1, "0,0,0", "30 10 5", "new_body"),
    box(2, "1,1,5", "8 8 10", "join"),
    box(3, "24,1,5", "5 8 10", "join"),
    box(4, "2,2,5", "2 2 20", "cut"),
  ]
  let open = (more : String) => {
    @build.Model::open(design([..base, split(5, "\{raised("10")}\{more}")]))
  }
  let plain = open("")
  made(plain, 4)
  // SolidCraft's app has the same bodies by the same names.
  assert_eq(volumes(plain), [
    ("Body1", 300.0),
    ("Body1 (1)", 2000.0),
    ("Body1 (2)", 200.0),
  ])
  assert_eq(unsure_names(plain), [])
  // The point says which piece keeps the name; whether the rest or the other peg is second
  // hangs on the order of the pegs.
  let peg = open(",\"keep_name_at\":[27,5,12]")
  assert_eq(volumes(peg)[0], ("Body1", 200.0))
  assert_eq(unsure_names(peg), ["Body1 (1)", "Body1 (2)"])
  let shown = peg.bodies()[1]
  assert_true(shown.not_final is None)
  assert_eq(
    shown.name_note,
    Some(
      "Split5 left a side of `Body1` in pieces, and which of them SolidCraft gives this name can't be told yet.",
    ),
  )
  let bar = open(",\"keep_name_at\":[15,5,2]")
  assert_eq(volumes(bar)[0], ("Body1", 2000.0))
  assert_eq(unsure_names(bar), ["Body1 (1)", "Body1 (2)"])
  // A step that changes such a body may be meant for the other.
  let on = @build.Model::open(
    design(
      [
        ..base,
        split(5, "\{raised("10")},\"keep_name_at\":[27,5,12]"),
        "{\"id\":6,\"name\":\"Box6\",\"type\":\"box\",\"corner\":[8,8,10],\"length\":\"30\",\"width\":\"1\",\"height\":\"9\",\"operation\":\"cut\",\"participants\":[\"Body1 (1)\"]}",
      ],
    ),
  )
  assert_true(
    on.bodies().any(b => b.name == "Body1 (1)" && b.not_final is Some(_)),
  )
}

///|
test "with the upper side in one piece the lower ones are told once one is held" {
  // A slab on two feet, one of them hollowed after the other is there.
  let model = @build.Model::open(
    design([
      box(1, "0,0,10", "30 10 5", "new_body"),
      box(2, "1,1,0", "8 8 10", "join"),
      box(3, "24,1,0", "5 8 10", "join"),
      box(4, "2,2,-5", "2 2 15", "cut"),
      split(5, "\{raised("5")},\"keep_name_at\":[27,5,2]"),
    ]),
  )
  made(model, 4)
  assert_eq(volumes(model).map(v => v.1), [200.0, 2000.0, 300.0])
  assert_eq(unsure_names(model), [])
}
