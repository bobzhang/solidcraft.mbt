///|
/// A design with a 10 mm cube in each part. A part is its placement's id, its component's, the
/// component it is in, and more fields of the placement as JSON text; a component that is there
/// already is placed once more. Cubes are bodies named after their component.
fn design(
  parts : Array[(Int32, Int32, Int32, String)],
  joints~ : Array[String] = [],
) -> @build.Model raise {
  let components : Map[Int32, String] = Map([])
  let cubes = []
  for p in parts {
    let (_, component, parent, _) = p
    if !components.contains(component) {
      components[component] = "{\"id\":\{component},\"name\":\"C\{component}\",\"parent\":\{parent}}"
      cubes.push(
        "{\"id\":\{500 + component},\"name\":\"Box\{component}\",\"type\":\"box\",\"component\":\{component},\"corner\":[0,0,0],\"length\":\"10\",\"width\":\"10\",\"height\":\"10\",\"operation\":\"new_body\",\"body_names\":[\"B\{component}\"]}",
      )
    }
  }
  let placed = parts.map(p => {
    let (id, component, parent, more) = p
    let more = if more.contains("transform") {
      more
    } else {
      "\{more},\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]]"
    }
    "{\"id\":\{id},\"component\":\{component},\"parent\":\{parent},\"name\":\"P\{id}\"\{more}}"
  })
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"m\",\"units\":\"mm\",\"next_id\":900,\"params\":[],\"components\":[\{components.values().to_array().join(",")}],\"occurrences\":[\{placed.join(",")}],\"assembly\":{\"joints\":[\{joints.join(",")}]},\"features\":[\{cubes.join(",")}]}",
    ),
  )
}

///|
/// A joint between the origins of two placements, flipped, their z axes along z.
fn joint(id : Int32, kind : String, a : Int32, b : Int32) -> String {
  let side = o => {
    "{\"occurrence\":\{o},\"snap\":{\"type\":\"frame\",\"origin\":[0,0,0],\"z\":[0,0,1],\"x\":[1,0,0]}}"
  }
  let values = if kind == "rigid" { "[]" } else { "[0]" }
  "{\"id\":\{id},\"name\":\"J\{id}\",\"kind\":\"\{kind}\",\"a\":\{side(a)},\"b\":\{side(b)},\"values\":\{values},\"flip\":true}"
}

///|
/// Where a placement has its origin, to a millionth.
fn origin(model : @build.Model, path : Array[UInt64]) -> Array[Double] raise {
  guard model.joint_setting().path_world(path) is Some(m) else {
    fail("no such path")
  }
  let at = m.columns()[3]
  Array::makei(3, i => (at[i] * 1.0e6).round() / 1.0e6 + 0.0)
}

///|
fn v(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
fn refusal(act : () -> Unit raise) -> String {
  try act() catch {
    @timeline.Refused::Refused(why) => why
    e => "\{e}"
  } noraise {
    _ => "done"
  }
}

///|
fn shift(
  model : @build.Model,
  path : Array[UInt64],
  by : @values.Vec3,
  capture~ : Bool = false,
) -> Array[UInt64] raise {
  @assembly.drag(
    model,
    path,
    Shift(at=v(1, 2, 3), to=v(1, 2, 3) + by),
    capture~,
  )
}

///|
const GROUNDED : String = ",\"grounded\":true"

///|
const QUARTER : String = ",\"transform\":[[0,1,0,0],[-1,0,0,0],[0,0,1,0],[0,0,0,1]]"

///|
test "a pair meant to meet is saved, takes a new reason, and goes" {
  let model = design([(11, 1, 0, GROUNDED), (12, 2, 0, "")])
  let add = (a, b, why) => @assembly.add_intended_contact(model, a, b, why)
  let (made, old) = add(Json::string("P12"), Json::string("B1"), " soldered ")
  assert_eq(
    (made.a, made.b, made.reason, old),
    (@assembly.Occurrence(12), @assembly.Body("B1"), "soldered", false),
  )
  // The same pair in the other order: the design keeps its own.
  let (made, old) = add(Json::string("B1"), Json::string("C2"), "glued")
  assert_eq((made.a, old), (@assembly.Body("B1"), true))
  let saved = @assembly.intended_contacts(model)
  assert_eq(saved.map(p => (p.a, p.reason)), [
    (@assembly.Occurrence(12), "glued"),
  ])
  let shown = @assembly.shown(model, saved[0].a)
  assert_eq((shown.name, shown.found), ("P12", true))
  let gone = @assembly.shown(model, Occurrence(99))
  assert_eq((gone.name, gone.found), ("", false))
  // It is in the file.
  let again = @build.Model::open(model.design.save())
  assert_eq(@assembly.intended_contacts(again).length(), 1)
  // By what was saved, though nothing is called that.
  ignore(
    @assembly.remove_intended_contact(
      model,
      Json::string("B1"),
      Json::number(12),
    ),
  )
  assert_eq(@assembly.intended_contacts(model), [])
}

///|
test "what can't be saved as a pair is refused" {
  let model = design([(11, 1, 0, ""), (12, 2, 0, "")])
  let (a, b) = (Json::string("B1"), Json::string("B2"))
  let said = []
  for
    given in [
      (a, b, "  "),
      (a, b, "x".repeat(501)),
      (a, a, "same"),
      (a, Json::string("Nope"), "why"),
      (a, Json::null(), "why"),
      (Json::string("root"), b, "why"),
    ] {
    let (a, b, why) = given
    said.push(
      refusal(() => ignore(@assembly.add_intended_contact(model, a, b, why))),
    )
  }
  said.push(
    refusal(() => ignore(@assembly.remove_intended_contact(model, a, b))),
  )
  debug_inspect(
    said,
    content=(
      #|[
      #|  "`reason` is required: why the two are meant to meet",
      #|  "`reason` is longer than 500 characters",
      #|  "`a` and `b` are the same part",
      #|  "`b`: \"Nope\" is neither a body nor an occurrence",
      #|  "`b`: null is neither a body nor an occurrence",
      #|  "the root is not an occurrence",
      #|  "that pair is not saved as an intended contact",
      #|]
    ),
  )
}

///|
test "removing reads its sides as adding does" {
  // A body whose name is the id of a placement.
  let model = design([(1, 1, 0, ""), (2, 2, 0, ""), (3, 3, 0, "")])
  ignore(@timeline.rename_body(model, "B2", "1"))
  let c = Json::string("B3")
  let pairs = [
    (Json::number(1), "by occurrence"),
    (Json::string("1"), "by body"),
  ]
  for pair in pairs {
    ignore(@assembly.add_intended_contact(model, pair.0, c, pair.1))
  }
  ignore(@assembly.remove_intended_contact(model, Json::string("1"), c))
  assert_eq(@assembly.intended_contacts(model).map(p => p.reason), [
    "by occurrence",
  ])
}

///|
test "a loose part goes with the point held, a grounded one stays" {
  let model = design([(11, 1, 0, GROUNDED), (12, 2, 0, "")])
  assert_eq(shift(model, [12], v(10, 5, 0)), [12])
  assert_eq(origin(model, [12]), [10, 5, 0])
  assert_eq(
    refusal(() => ignore(shift(model, [11], v(5, 0, 0)))),
    "P11 is grounded",
  )
  assert_eq(origin(model, [11]), [0, 0, 0])
  let turn = (origin, axis, angle) => {
    @assembly.drag(model, [12], Turn(origin~, axis~, angle~))
  }
  // A half turn about the vertical line through (25, 35).
  ignore(turn(v(25, 35, 5), v(0, 0, 1), @math.PI))
  assert_eq(origin(model, [12]), [40, 65, 0])
  for
    bad in [
      (v(0, 0, 0), v(0, 0, 0), 1.0),
      (v(0, 0, 0), v(1.0e-300, 0, 0), 1.0),
      (v(1.0e300, 0, 0), v(0, 0, 1), 1.0),
      (v(0, 0, 0), v(0, 0, 1), @double.infinity),
    ] {
    assert_true(refusal(() => ignore(turn(bad.0, bad.1, bad.2))) != "done")
  }
  for path in [[], [999UL], [12, 12], [11, 12]] {
    assert_true(refusal(() => ignore(shift(model, path, v(1, 0, 0)))) != "done")
  }
  assert_eq(origin(model, [12]), [40, 65, 0])
}

///|
test "a part in a turned assembly turns about a line of the world" {
  let model = design([
    (11, 1, 0, GROUNDED),
    (12, 2, 0, ",\"transform\":[[1,0,0,0],[0,0,1,0],[0,-1,0,0],[0,0,0,1]]"),
    (13, 3, 2, ",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[20,0,0,1]]"),
  ])
  ignore(
    @assembly.drag(
      model,
      [12, 13],
      Turn(origin=v(5, 7, 0), axis=v(0, 0, 1), angle=@math.PI),
    ),
  )
  assert_eq(origin(model, [12, 13]), [-10, 14, 0])
}

///|
test "a copy is moved through its own path" {
  let model = design([
    (11, 1, 0, GROUNDED),
    (12, 2, 0, QUARTER),
    (13, 3, 2, ""),
    (14, 2, 0, ",\"transform\":[[0,1,0,0],[-1,0,0,0],[0,0,1,0],[100,0,0,1]]"),
  ])
  ignore(shift(model, [14], v(0, 30, 0)))
  assert_eq(
    (origin(model, [14]), origin(model, [12])),
    ([100, 30, 0], [0, 0, 0]),
  )
  // What is in both goes in both.
  ignore(shift(model, [14, 13], v(10, 0, 0)))
  assert_eq(
    (origin(model, [14, 13]), origin(model, [12, 13])),
    ([110, 30, 0], [10, 0, 0]),
  )
}

///|
test "joints hold a part to what is grounded, and take a loose chain along" {
  let parts = [
    (11, 1, 0, GROUNDED),
    (12, 2, 0, ""),
    (13, 3, 0, ""),
    (14, 4, 0, ""),
  ]
  let model = design(parts, joints=[
    joint(21, "revolute", 11, 12),
    joint(22, "rigid", 13, 14),
  ])
  assert_eq(
    refusal(() => ignore(shift(model, [12], v(5, 0, 0)))),
    "J21 holds P12 to grounded P11: it moves only as far as its joints allow (joint.reach)",
  )
  assert_eq(shift(model, [14], v(0, 25, 0)), [14, 13])
  assert_eq(
    (origin(model, [13]), origin(model, [14])),
    ([0, 25, 0], [0, 25, 0]),
  )
  let held = joint(21, "rigid", 0, 12)
  let model = design(parts, joints=[held])
  assert_eq(
    refusal(() => ignore(shift(model, [12], v(5, 0, 0)))),
    "J21 holds P12 to the design's origin",
  )
  let model = design([(11, 1, 0, ""), (12, 2, 1, "")], joints=[
    joint(21, "revolute", 11, 12),
  ])
  assert_eq(
    refusal(() => ignore(shift(model, [11, 12], v(5, 0, 0)))),
    "J21 holds P12 to the assembly it is in: drag P11",
  )
  assert_eq(shift(model, [11], v(5, 0, 0)), [11])
  let model = design([(11, 1, 0, ""), (12, 2, 1, "")], joints=[
    joint(21, "rigid", 11, 12),
  ])
  assert_eq(
    refusal(() => ignore(shift(model, [11, 12], v(5, 0, 0)))),
    "P12 is held in C1 by a rigid group: drag C1, or Unlock Contents first",
  )
}

///|
test "a chain in a copy goes along the copy's own axes" {
  let model = design(
    [
      (11, 1, 0, GROUNDED),
      (13, 3, 1, ""),
      (14, 4, 1, ""),
      (12, 1, 0, ",\"transform\":[[0,1,0,0],[-1,0,0,0],[0,0,1,0],[100,0,0,1]]"),
    ],
    joints=[joint(21, "revolute", 13, 14)],
  )
  ignore(shift(model, [12, 14], v(10, 0, 0)))
  assert_eq(
    ([[12, 13], [12, 14], [11, 13], [11, 14]] : Array[Array[UInt64]]).map(p => {
      origin(model, p)
    }),
    [[110, 0, 0], [110, 0, 0], [0, -10, 0], [0, -10, 0]],
  )
  let saved = model.design.root()["occurrences"]
  model.solve_joints() |> ignore
  assert_eq(origin(model, [12, 14]), [110, 0, 0])
  assert_eq(saved, model.design.root()["occurrences"])
}

///|
test "in Assemble Mode a run of drags is one captured move" {
  let model = design([(11, 1, 0, GROUNDED), (12, 2, 0, ""), (13, 3, 0, "")])
  for by in [v(5, 0, 0), v(5, 2, 0)] {
    ignore(shift(model, [12], by, capture=true))
  }
  ignore(shift(model, [13], v(0, 0, 7), capture=true))
  assert_eq(origin(model, [12]), [10, 2, 0])
  let root = model.design.root()
  guard root.get("features") is Some(Array([.., Object(step)])) else {
    fail("no step")
  }
  json_inspect([step["type"], step["moves"], step["param_names"]], content=[
    "capture_position",
    [
      { "occurrence": 12, "translate": ["10 mm", "2 mm", "0"] },
      { "occurrence": 13, "translate": ["0", "0", "7 mm"] },
    ],
    ["d1", "d2", "d3", "d4", "d5", "d6"],
  ])
  // Before the step they stand where they stood.
  guard root.get("occurrences") is Some(Array([_, Object(moved), ..])) else {
    fail("no part")
  }
  json_inspect(moved["base_transform"], content=[
    [1, 0, 0, 0],
    [0, 1, 0, 0],
    [0, 0, 1, 0],
    [0, 0, 0, 1],
  ])
}

///|
test "what Assemble Mode lets through" {
  debug_inspect(
    [
      "solid.extrude", "surface.midsurface_analyze", "sketch.create", "timeline.suppress",
      "timeline.rename", "joint.create", "component.create", "gear.insert", "weld.export",
    ].map(@assembly.while_assembling),
    content=(
      #|[Waits, Works, Finishes, Waits, Works, Works, Works, Waits, Works]
    ),
  )
  debug_inspect(
    ["extrude", "sketch", "capture_position"].map(
      @assembly.step_while_assembling,
    ),
    content="[Waits, Finishes, Works]",
  )
}

///|
test "what a press on a part takes hold of" {
  // 12 turns on 11; 13 is loose with 14 in it; 15 is grounded with 16 loose in it.
  let model = design(
    [
      (11, 1, 0, GROUNDED),
      (12, 2, 0, ""),
      (13, 3, 0, ""),
      (14, 4, 3, ""),
      (15, 5, 0, GROUNDED),
      (16, 6, 5, ""),
      (17, 7, 2, ""),
    ],
    joints=[joint(21, "revolute", 11, 12)],
  )
  let grip = (path, assembling, scope) => {
    @assembly.grip(model, "Body", path, scope~, assembling~)
  }
  let paths : Array[Array[UInt64]] = [
    [12],
    [13, 14],
    [15],
    [15, 16],
    [12, 17],
    [],
  ]
  debug_inspect(
    paths.map(p => {
      [grip(p, false, Chain), grip(p, true, Chain), grip(p, true, Subassembly)]
    }),
    content=(
      #|[
      #|  [ByJoints([12]), ByJoints([12]), ByJoints([12])],
      #|  [NeedsMode, Loose([13]), Loose([13, 14])],
      #|  [
      #|    Stays(""),
      #|    Stays("P15 is grounded, so it stays where it is. Unground it to drag it."),
      #|    Stays("P15 is grounded, so it stays where it is. Unground it to drag it."),
      #|  ],
      #|  [Stays(""), Loose([15, 16]), Loose([15, 16])],
      #|  [ByJoints([12]), ByJoints([12]), Loose([12, 17])],
      #|  [
      #|    Stays(""),
      #|    Stays("Body is a body, not a component. Make it a component (From Bodies) to drag it."),
      #|    Stays("Body is a body, not a component. Make it a component (From Bodies) to drag it."),
      #|  ],
      #|]
    ),
  )
}
