// Sweeps, pipes and lofts along 3D curves, the edges of bodies, guide rails and centrelines:
// volumes and faces worked out by hand.

///|
/// A sketch of 3D lines, each between two points.
fn wires(id : Int32, lines : Array[(String, String)]) -> String {
  let lines = lines.mapi((i, l) => {
    "{\"id\":\"w\{i + 1}\",\"pts\":[[\{l.0}],[\{l.1}]],\"fit\":[[\{l.0}],[\{l.1}]],\"space\":\"component\"}"
  })
  "{\"id\":\{id},\"name\":\"Sketch\{id}\",\"type\":\"sketch\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"sketch\":{\"points\":[],\"curves\":[],\"constraints\":[],\"wires\":[\{lines.join(",")}]}}"
}

///|
/// A sketch of lines on the plane XZ, `l1` and on, each between two (x, z): the sketch's own y
/// runs down.
fn upright(
  id : Int32,
  lines : Array[((Double, Double), (Double, Double))],
) -> String {
  let points = []
  let curves = []
  for i, l in lines {
    points.push("{\"id\":\"p\{2 * i}\",\"pos\":[\{l.0.0},\{-l.0.1}]}")
    points.push("{\"id\":\"p\{2 * i + 1}\",\"pos\":[\{l.1.0},\{-l.1.1}]}")
    curves.push(
      "{\"a\":\{2 * i},\"b\":\{2 * i + 1},\"id\":\"l\{i + 1}\",\"type\":\"line\"}",
    )
  }
  "{\"id\":\{id},\"name\":\"Sketch\{id}\",\"type\":\"sketch\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"sketch\":{\"points\":[\{points.join(",")}],\"curves\":[\{curves.join(",")}],\"constraints\":[]}}"
}

///|
fn feature(id : Int32, kind : String, more : String) -> String {
  "{\"id\":\{id},\"name\":\"Step\{id}\",\"type\":\"\{kind}\",\"operation\":\"new_body\",\{more}}"
}

///|
test "a square is swept along 3D lines, mitred at their corners" {
  let path = wires(2, [("0,0,0", "0,0,20"), ("0,0,20", "30,0,20")])
  let model = @build.Model::open(
    design([
      level(1, 2.0, 0.0),
      path,
      feature(
        3, "sweep", "\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"path_sketch\":2,\"path\":[\"w2\",\"w1\"]",
      ),
    ]),
  )
  made(model, 2)
  let bar = body(model, "Body1")
  assert_eq(counts(bar), (8, 18, 12))
  near(volume(bar), 16.0 * 50.0)
}

///|
test "a pipe follows 3D lines" {
  let path = wires(1, [("0,0,0", "0,0,20"), ("0,0,20", "0,30,20")])
  let model = @build.Model::open(
    design([
      path,
      feature(
        2, "pipe", "\"diameter\":\"4\",\"path_sketch\":1,\"path\":[\"w1\",\"w2\"]",
      ),
    ]),
  )
  made(model, 1)
  let pipe = body(model, "Body1")
  assert_eq(counts(pipe), (4, 5, 3))
  assert_eq(sorted_faces(pipe), [
    "F2:end", "F2:start", "F2:side#[F2:end]", "F2:side#[F2:start]",
  ])
}

///|
test "a pipe and a sweep follow the edges of a body" {
  let block = feature(
    2, "extrude", "\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"extent\":{\"type\":\"one_side\",\"distance\":\"10\"}",
  )
  let open = (more : String) => {
    @build.Model::open(design([level(1, 10.0, 0.0), block, more]))
  }
  let along = (body : String, points : String) => {
    open(
      feature(
        3,
        "pipe",
        "\"diameter\":\"2\",\"path_body\":\"\{body}\",\"path_edges\":\{points}",
      ),
    )
  }
  let two = along("Body1", "[[0,-10,10],[10,0,10]]")
  made(two, 2)
  assert_eq(counts(body(two, "Body2")), (4, 5, 3))
  let ring = along("Body1", "[[0,-10,10],[10,0,10],[0,10,10],[-10,0,10]]")
  made(ring, 2)
  let ring = body(ring, "Body2")
  assert_eq(counts(ring), (4, 8, 4))
  assert_eq(
    reason(along("Body1", "[[0,-15,10]]"), 2),
    "the path's edges: invalid input: no edge near a picked point",
  )
  assert_eq(reason(along("Body1", "[]"), 2), "the path needs at least one edge")
  assert_eq(reason(along("Body7", "[[0,-10,10]]"), 2), "unknown body `Body7`")
  assert_true(!(along("Body1", "[7]").features()[2].outcome is Made))
}

///|
test "a sweep that turns or grows is not one that doesn't" {
  let sweep = (more : String) => {
    @build.Model::open(
      design([
        level(1, 2.0, 0.0),
        upright(2, [((0.0, 0.0), (0.0, 20.0)), ((0.0, 20.0), (30.0, 20.0))]),
        feature(
          3,
          "sweep",
          "\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"path_sketch\":2,\"path\":[\"l1\",\"l2\"]\{more}",
        ),
      ]),
    )
  }
  let plain = sweep(",\"twist\":\"0 deg\",\"scale\":\"1\"")
  made(plain, 2)
  near(volume(body(plain, "Body1")), 16.0 * 50.0)
  // the app's own numbers
  let twisted = sweep(",\"twist\":\"30 deg\"")
  made(twisted, 2)
  near(volume(body(twisted, "Body1")), 799.999590437)
  assert_eq(counts(body(twisted, "Body1")), (21, 43, 24))
  let grown = sweep(",\"scale\":\"2\"")
  made(grown, 2)
  near(volume(body(grown, "Body1")), 1866.54932654)
  assert_eq(counts(body(grown, "Body1")), (15, 33, 20))
  // the second line lies in the profile's plane
  let kept = sweep(",\"orientation\":\"parallel\"").features()[2]
  assert_true(
    kept
    .reason()
    .unwrap_or("")
    .contains("kept parallel, the profile would lie along the sweep path"),
  )
}

///|
test "a loft along a rail through its middles follows it as its centreline" {
  let lofted = (line : (String, String), more : String) => {
    @build.Model::open(
      design([
        level(1, 5.0, 0.0),
        level(2, 5.0, 12.0),
        wires(3, [line]),
        loft(4, [section(1), section(2)], more),
      ]),
    )
  }
  let rail = ",\"rails\":[{\"sketch\":3,\"curves\":[\"w1\"]}]"
  let centre = ",\"centerline\":{\"sketch\":3,\"curves\":[\"w1\"]}"
  let middle = ("0,0,0", "0,0,12")
  for x in [(middle, rail), (middle, centre)] {
    let model = lofted(x.0, x.1)
    made(model, 3)
    let box = body(model, "Body1")
    assert_eq(counts(box), (6, 12, 8))
    near(volume(box), 1200.0)
  }
  // past the outlines it is neither a centreline nor a guide
  assert_true(
    !(lofted(("9,0,0", "9,0,12"), rail).features()[3].outcome is Made),
  )
}

///|
test "what a loft with rails or a centreline refuses" {
  let why = (more : String) => {
    let model = @build.Model::open(
      design([
        level(1, 5.0, 0.0),
        level(2, 5.0, 12.0),
        upright(3, [((0.0, 0.0), (0.0, 12.0))]),
        loft(4, [section(1), section(2)], more),
      ]),
    )
    assert_true(model.bodies().all(b => b.brep is None))
    reason(model, 3)
  }
  let rail = ",\"rails\":[{\"sketch\":3,\"curves\":[\"l1\"]}]"
  let centre = ",\"centerline\":{\"sketch\":3,\"curves\":[\"l1\"]}"
  assert_eq(
    why(rail + centre),
    "not supported yet: a loft with both a centerline and guide rails",
  )
  assert_eq(
    why(centre + ",\"continuity\":[\"g1\",\"g0\"]"),
    "not supported yet: a loft along a centerline whose ends are above g0",
  )
  assert_eq(
    why(",\"rails\":[{\"sketch\":3,\"curves\":[]}]"),
    "a guide rail needs its curves",
  )
  assert_eq(
    why(",\"centerline\":{\"sketch\":3,\"curves\":[]}"),
    "a loft's centerline needs its curves",
  )
  assert_eq(
    why(
      ",\"centerline\":{\"sketch\":3,\"curves\":[{\"sketch\":1,\"curve\":\"l1\"}]}",
    ),
    "a loft's centerline is one sketch's curves, not sketch 1's",
  )
  for
    more in [
      ",\"rails\":[7]", ",\"rails\":[{\"curves\":[\"l1\"]}]", ",\"centerline\":[]",
    ] {
    assert_true(why(more) != "", msg=more)
  }
}
