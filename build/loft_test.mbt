// Lofts and pipes: volumes and faces worked out by hand.

///|
/// A square of side `2 * half` about the z axis, `height` above the ground.
fn level(id : Int32, half : Double, height : Double) -> String {
  outline(id, "XY", [(-half, -half), (half, -half), (half, half), (-half, half)]).replace(
    old="{\"name\":\"XY\",\"type\":\"origin\"}",
    new="{\"type\":\"offset\",\"base\":{\"type\":\"origin\",\"name\":\"XY\"},\"distance\":\"\{height}\"}",
  )
}

///|
fn section(sketch : Int32) -> String {
  "{\"sketch\":\{sketch},\"profiles\":{\"type\":\"all\"}}"
}

///|
fn loft(id : Int32, sections : Array[String], more : String) -> String {
  "{\"id\":\{id},\"name\":\"Loft\{id}\",\"type\":\"loft\",\"operation\":\"new_body\",\"sections\":[\{sections.join(",")}]\{more}}"
}

///|
fn sorted_faces(body : @build.Body) -> Array[String] {
  let names = body.shape.faces.map(f => f.name)
  names.sort()
  names
}

///|
fn reason(model : @build.Model, i : Int32) -> String {
  model.features()[i].reason().unwrap_or("")
}

///|
test "a loft between squares is a frustum named after its first section" {
  let model = @build.Model::open(
    design([
      level(1, 10.0, 0.0),
      level(2, 5.0, 12.0),
      loft(3, [section(1), section(2)], ",\"measured_spacing\":true"),
    ]),
  )
  made(model, 2)
  let frustum = body(model, "Body1")
  assert_eq(counts(frustum), (6, 12, 8))
  near(volume(frustum), 2800.0)
  assert_eq(sorted_faces(frustum), [
    "F3:end", "F3:start", "F3:side:l1", "F3:side:l2", "F3:side:l3", "F3:side:l4",
  ])
}

///|
test "a loft ends on a point, whichever end it is given at" {
  let tip = "{\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"point\":\"tip\"}"
  let point = "{\"id\":1,\"name\":\"Sketch1\",\"type\":\"sketch\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"sketch\":{\"points\":[{\"id\":\"tip\",\"pos\":[3,15]}],\"curves\":[],\"constraints\":[]}}"
  for sections in [[section(2), tip], [tip, section(2)]] {
    let model = @build.Model::open(
      design([point, level(2, 10.0, 0.0), loft(3, sections, "")]),
    )
    made(model, 2)
    let pyramid = body(model, "Body1")
    assert_eq(counts(pyramid), (5, 8, 5))
    near(volume(pyramid), 2000.0)
    assert_eq(sorted_faces(pyramid), [
      "F3:start", "F3:side:l1", "F3:side:l2", "F3:side:l3", "F3:side:l4",
    ])
  }
  let lost = tip.replace(old="tip", new="top")
  let model = @build.Model::open(
    design([point, level(2, 10.0, 0.0), loft(3, [section(2), lost], "")]),
  )
  assert_eq(reason(model, 2), "unknown point `top` in Sketch1")
}

///|
test "lofts that can't be, or aren't covered, say so" {
  let two = outline(1, "XY", [(0.0, 0.0), (4.0, 0.0), (4.0, 4.0), (0.0, 4.0)]).replace(
    old="\"curves\":[",
    new="\"curves\":[{\"a\":0,\"b\":2,\"id\":\"l9\",\"type\":\"line\"},",
  )
  let at = (sections : Array[String], more : String) => {
    @build.Model::open(
      design([
        two,
        level(2, 5.0, 12.0),
        level(3, 4.0, 20.0),
        loft(4, sections, more),
      ]),
    )
  }
  let whole = at([section(1), section(2)], "")
  // Two profiles that touch are one section.
  made(whole, 3)
  let point = "{\"sketch\":2,\"point\":\"p0\"}"
  assert_eq(
    reason(at([section(1), point, section(3)], ""), 3),
    "a loft's point section must be its first or last section, and only one",
  )
  let model = at([section(1), section(2)], ",\"something\":1")
  assert_true(model.features()[3].outcome is NotCovered(_))
  assert_true(model.bodies().all(b => b.brep is None))
  // Damaged ones are refused, none is a crash.
  for
    pair in [
      ("[1]", ""),
      ("[]", ""),
      ("[{\"sketch\":77}]", ""),
      ("[{},{}]", ""),
      ("[{\"sketch\":2,\"profiles\":7},{\"sketch\":3}]", ",\"leave\":[1,2]"),
      ("[{\"sketch\":2},{\"sketch\":3}]", ",\"continuity\":[\"g9\"]"),
    ] {
    let step = "{\"id\":4,\"name\":\"L\",\"type\":\"loft\",\"operation\":\"new_body\",\"sections\":\{pair.0}\{pair.1}}"
    let model = @build.Model::open(
      design([two, level(2, 5.0, 12.0), level(3, 4.0, 20.0), step]),
    )
    assert_true(!(model.features()[3].outcome is Made), msg=step)
    assert_true(model.bodies().all(b => b.brep is None))
  }
}

///|
test "a pipe follows a line into an arc" {
  // Up 20, then a quarter turn of radius 10 to the right.
  let path = "{\"id\":1,\"name\":\"Sketch1\",\"type\":\"sketch\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"sketch\":{\"points\":[{\"id\":\"a\",\"pos\":[0,0]},{\"id\":\"b\",\"pos\":[0,20]},{\"id\":\"c\",\"pos\":[10,20]},{\"id\":\"d\",\"pos\":[10,30]}],\"curves\":[{\"a\":0,\"b\":1,\"id\":\"l1\",\"type\":\"line\"},{\"a\":3,\"b\":1,\"c\":2,\"id\":\"a1\",\"type\":\"arc\"}],\"constraints\":[]}}"
  let pipe = (more : String) => {
    @build.Model::open(
      design([
        path,
        "{\"id\":2,\"name\":\"Pipe1\",\"type\":\"pipe\",\"path_sketch\":1,\"path\":[\"l1\",\"a1\"],\"operation\":\"new_body\",\{more}}",
      ]),
    )
  }
  // The two ends, and a wall along each piece of the path.
  let solid = pipe("\"diameter\":\"4\"")
  made(solid, 1)
  assert_eq(body(solid, "Body1").shape.faces.length(), 4)
  let tube = pipe("\"diameter\":\"4\",\"wall\":\"1\"")
  made(tube, 1)
  let tube = body(tube, "Body1")
  assert_true(
    sorted_faces(tube).all(n => {
      ["F2:start", "F2:end"].contains(n) ||
      n.has_prefix("F2:side") ||
      n.has_prefix("F2:inner")
    }),
  )
  assert_eq(tube.shape.faces.length(), 6)
  assert_eq(
    reason(pipe("\"diameter\":\"0\""), 1),
    "pipe diameter must be positive",
  )
  assert_eq(
    reason(pipe("\"diameter\":\"4\",\"wall\":\"2\""), 1),
    "the wall must be thinner than the radius",
  )
  assert_eq(
    reason(pipe("\"diameter\":\"4\",\"path_body\":\"Body1\""), 1),
    "unknown body `Body1`",
  )
}
