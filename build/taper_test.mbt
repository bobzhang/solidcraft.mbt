// Extrusions that lean until sides, holes or the whole outline close: what the web app 0.70.0
// gave for the same steps.

///|
/// A sketch on XY of `points`, and the `curves` between them.
fn leaning_sketch(
  points : Array[(Double, Double)],
  curves : Array[String],
) -> String {
  let points = points
    .mapi((i, p) => "{\"id\":\"p\{i}\",\"pos\":[\{p.0},\{p.1}]}")
    .join(",")
  "{\"id\":1,\"name\":\"Sketch1\",\"type\":\"sketch\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"sketch\":{\"points\":[\{points}],\"curves\":[\{curves.join(",")}],\"constraints\":[]}}"
}

///|
/// Closed runs of straight sides.
fn leaning_sides(runs : Array[Array[(Double, Double)]]) -> String {
  let points = []
  let curves = []
  for run in runs {
    let first = points.length()
    for i, p in run {
      points.push(p)
      curves.push(
        "{\"a\":\{first + i},\"b\":\{first + (i + 1) % run.length()},\"id\":\"l\{first + i + 1}\",\"type\":\"line\"}",
      )
    }
  }
  leaning_sketch(points, curves)
}

///|
fn leaning_circle(radius : Double) -> String {
  leaning_sketch([(0.0, 0.0)], [
    "{\"c\":0,\"id\":\"c1\",\"r\":\{radius},\"type\":\"circle\"}",
  ])
}

///|
fn leaning(
  sketch : String,
  height : String,
  taper : String,
  volume : Double,
  area : Double,
  more~ : String = "\"profiles\":{\"type\":\"indices\",\"indices\":[0]}",
) -> @build.Body raise {
  let model = @build.Model::open(
    design([
      sketch,
      feature(
        2,
        "extrude",
        "\"sketch\":1,\"extent\":{\"convention\":\"total_distance\",\"direction\":\"positive\",\"distance\":\"\{height}\",\"taper\":\"\{taper}\"},\{more}",
      ),
    ]),
  )
  made(model, 1)
  let made = body(model, "Body1")
  guard made.shape.brep is Some(brep) else { fail("no record") }
  let (v, a) = @boolean.measure(brep)
  near(v, volume)
  near(a, area)
  made
}

///|
fn around(x : Double, half : Double) -> Array[(Double, Double)] {
  [(x - half, -half), (x + half, -half), (x + half, half), (x - half, half)]
}

///|
test "a notch that splits a leaning plate" {
  let part = leaning(
    leaning_sides([[(0, 0), (10, 0), (10, 4), (6, 4), (5, 1), (4, 4), (0, 4)]]),
    "1",
    "-45 deg",
    22.4957250717,
    84.9972472861,
  )
  assert_eq(counts(part), (10, 24, 16))
}

///|
test "a circle that closes to a point" {
  let cone = leaning(
    leaning_circle(5),
    "8",
    "-45 deg",
    130.8996939,
    189.611889794,
  )
  assert_eq(sorted_faces(cone), ["F2:start", "F2:side:c1"])
  // It ends just there.
  ignore(leaning(leaning_circle(5), "5", "-45 deg", 130.8996939, 189.611889794))
}

///|
test "holes that reach a side, or close" {
  ignore(
    leaning(
      leaning_sides([around(0, 10), around(3, 4)]),
      "4",
      "-45 deg",
      559.583333333,
      806.205194209,
    ),
  )
  ignore(
    leaning(
      leaning_sides([around(0, 10), around(0, 2)]),
      "4",
      "45 deg",
      2314.66666667,
      1733.68542495,
    ),
  )
}

///|
test "a thin round wall that leans into a ridge" {
  ignore(
    leaning(
      leaning_circle(3),
      "20",
      "-20",
      78.4023817982,
      188.779500767,
      more="\"profiles\":{\"type\":\"all\"},\"thin\":{\"thickness\":\"1\",\"curves\":[\"c1\"]}",
    ),
  )
  ignore(
    leaning(
      leaning_circle(3),
      "8",
      "-20",
      77.8167532255,
      186.688196975,
      more="\"profiles\":{\"type\":\"all\"},\"thin\":{\"thickness\":\"1\",\"curves\":[\"c1\"]}",
    ),
  )
  ignore(
    leaning(
      leaning_circle(3),
      "20",
      "-45",
      28.5361332701,
      101.042890277,
      more="\"profiles\":{\"type\":\"all\"},\"thin\":{\"thickness\":\"1\",\"curves\":[\"c1\"]}",
    ),
  )
}

///|
/// The app gives the area as 2114.81606398; integrating it gives 2114.81608733.
test "a leaning half disc" {
  let model = @build.Model::open(
    design([
      "{\"id\": 1, \"name\": \"Sk1\", \"type\": \"sketch\", \"plane\": {\"type\": \"origin\", \"name\": \"XY\"}, \"sketch\": {\"points\": [{\"id\": \"q0\", \"pos\": [0, 0]}, {\"id\": \"q1\", \"pos\": [10, 0]}, {\"id\": \"q2\", \"pos\": [-10, 0]}], \"curves\": [{\"id\": \"c1\", \"type\": \"arc\", \"c\": 0, \"a\": 1, \"b\": 2, \"construction\": false}, {\"id\": \"c2\", \"type\": \"line\", \"a\": 2, \"b\": 1, \"construction\": false}], \"constraints\": []}}",
      "{\"sketch\": 1, \"profiles\": {\"type\": \"drawn_material\"}, \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"30\", \"taper\": \"3 deg\"}, \"operation\": \"new_body\", \"type\": \"extrude\", \"id\": 2, \"name\": \"Extrude1\", \"suppressed\": false, \"param_names\": [\"d1\", \"d2\"], \"body_names\": [\"Body1\"]}",
    ]),
  )
  made(model, 1)
  assert_eq(volumes(model), [("Body1", 6012.358499)])
  assert_eq(areas(model), [("Body1", 2114.816087)])
}
