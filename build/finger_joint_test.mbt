// Finger joints. Ported from `crates/engine/tests/unit/cmd/finger_joint_tests.rs`, as the
// features its commands save; the volumes were checked against the app (0.70.0) too.

///|
fn crossing_blocks() -> Array[String] {
  [
    boxed(1, "A", "0,0,0", "100 3 50"),
    boxed(2, "B", "48.5,-48.5,0", "3 100 50"),
  ]
}

///|
/// What a joint of `A` and `B` takes from each, with nothing left where they cross.
fn joint_takes(blocks : Array[String], rest : String) -> (Double, Double) raise {
  let before = opened(blocks)
  let model = opened(
    [
      ..blocks,
      step_of(
        blocks.length() + 1,
        "finger_joint",
        "\"bodies\":[\"A\",\"B\"],\{rest}",
      ),
    ],
  )
  made(model, blocks.length())
  guard! body(model, "A").shape.brep is Some(a)
  guard! body(model, "B").shape.brep is Some(b)
  guard! @boolean.boolean(a, b, Intersection).body is None
  let took = (name : String) => {
    volume(body(before, name)) - volume(body(model, name))
  }
  (took("A"), took("B"))
}

///|
/// Within the original tests' own 1e-5 of the expected volume.
fn takes(got : Double, want : Double) -> Unit raise {
  assert_true((got - want).abs() < want * 1.0e-5, msg="\{got} is not \{want}")
}

///|
test "a finger joint cuts complementary teeth" {
  let segment = 3.0 * 3.0 * 50.0 / 7.0
  let (a, b) = joint_takes(crossing_blocks(), "\"count\":3,\"clearance\":\"0\"")
  takes(a, segment * 3.0)
  takes(b, segment * 4.0)
  let width = 48.0 / 7.0
  let (a, b) = joint_takes(
    crossing_blocks(),
    "\"count\":3,\"clearance\":\"0\",\"inverted\":true,\"edge_offset\":\"1 mm\"",
  )
  takes(a, 9.0 * (4.0 * width + 2.0))
  takes(b, 9.0 * 3.0 * width)
}

///|
test "a finger joint's clearance is half on each side" {
  let width = 50.0 / 7.0
  let (a, b) = joint_takes(
    crossing_blocks(),
    "\"count\":3,\"clearance\":\"1 mm\"",
  )
  takes(a, 12.0 * (3.0 * width + 3.0))
  takes(b, 12.0 * (4.0 * width + 3.0))
}

///|
test "a finger joint over a long overlap leaves the rest" {
  for clearance in [0.0, 0.2] {
    let blocks = [
      boxed(1, "A", "-200,0,0", "450 9.5 254"),
      boxed(2, "B", "148,-100,0", "14 254 254"),
    ]
    let width = 254.0 / 7.0
    let (a, b) = joint_takes(
      blocks,
      "\"count\":3,\"clearance\":\"\{clearance}\"",
    )
    takes(a, 9.5 * (14.0 + clearance) * (3.0 * width + 3.0 * clearance))
    takes(b, 14.0 * (9.5 + clearance) * (4.0 * width + 3.0 * clearance))
  }
}

///|
test "bodies a finger joint can't cut say why" {
  let why = (blocks : Array[String], rest : String) => {
    let model = opened(
      [..blocks, step_of(9, "finger_joint", "\"bodies\":[\"A\",\"B\"],\{rest}")],
    )
    reason(model, blocks.length())
  }
  let plain = "\"count\":3,\"clearance\":\"0\""
  assert_true(
    why(crossing_blocks(), "\"count\":3,\"clearance\":\"8 mm\"").contains(
      "less than a finger width",
    ),
  )
  assert_true(
    why(crossing_blocks(), "\"count\":0,\"clearance\":\"0\"").contains(
      "finger count must be between 1 and 64",
    ),
  )
  assert_true(
    why(
      [boxed(1, "A", "0,0,0", "10 3 3"), boxed(2, "B", "4,-3,0", "3 10 3")],
      plain,
    ).contains("has no unique dominant axis"),
  )
  let plates = [
    boxed(1, "A", "0,0,0", "150 50 5"),
    boxed(2, "B", "70,0,0", "5 50 100"),
  ]
  let tool = (corner : String, size : String, operation : String) => {
    box(3, corner, size, operation).replace(
      old="\"operation\"",
      new="\"participants\":[\"B\"],\"operation\"",
    )
  }
  assert_true(
    why([..plates, tool("71.5,15,50", "2 15 35", "cut")], plain).contains(
      "the second body has an enclosed cavity",
    ),
  )
  assert_true(
    why([..plates, tool("70,25,150", "5 5 5", "join")], plain).contains(
      "the second body is made of 2 separate pieces",
    ),
  )
  // Bodies apart stay as they are.
  let model = opened([
    boxed(1, "A", "0,0,0", "100 3 50"),
    boxed(2, "B", "148.5,-48.5,0", "3 100 50"),
    step_of(3, "finger_joint", "\"bodies\":[\"A\",\"B\"],\{plain}"),
  ])
  made(model, 2)
  takes(volume(body(model, "A")), 15000.0)
}

///|
test "one body is joined with each of the others it meets" {
  let model = opened(
    [
      ..crossing_blocks(),
      boxed(3, "C", "20,-20,0", "3 40 50"),
      boxed(4, "D", "200,-20,0", "3 40 50"),
      step_of(
        5, "finger_joint", "\"bodies\":[\"A\",\"B\",\"C\",\"D\"],\"count\":3,\"clearance\":\"0\"",
      ),
    ],
  )
  made(model, 4)
  let segment = 3.0 * 3.0 * 50.0 / 7.0
  takes(volume(body(model, "A")), 15000.0 - segment * 6.0)
  takes(volume(body(model, "B")), 15000.0 - segment * 4.0)
  takes(volume(body(model, "C")), 6000.0 - segment * 4.0)
  takes(volume(body(model, "D")), 6000.0)
}
