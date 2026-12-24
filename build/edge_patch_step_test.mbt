// Patches on loops of a body's edges. The areas are what SolidCraft 0.70.0 measures of the
// same designs.

///|
fn prism(corners : Array[(Double, Double)]) -> Array[String] {
  let points = [
    "{\"fixed\":true,\"id\":\"p0\",\"pos\":[0,0]}",
    ..corners.mapi((i, p) => {
      "{\"fixed\":true,\"id\":\"p\{i + 1}\",\"pos\":[\{p.0},\{p.1}]}"
    }),
  ]
  let n = corners.length()
  let curves = corners.mapi((i, _) => {
    "{\"id\":\"l\{i + 1}\",\"type\":\"line\",\"a\":\{i + 1},\"b\":\{(i + 1) % n + 1},\"construction\":false}"
  })
  let mut x = 0.0
  let mut y = 0.0
  for p in corners {
    x += p.0 / n.to_double()
    y += p.1 / n.to_double()
  }
  [
    "{\"id\":1,\"name\":\"Sketch1\",\"type\":\"sketch\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"sketch\":{\"points\":[\{points.join(",")}],\"curves\":[\{curves.join(",")}],\"constraints\":[]}}",
    "{\"id\":2,\"name\":\"Extrude1\",\"type\":\"extrude\",\"operation\":\"new_body\",\"profiles\":{\"type\":\"all\"},\"sketch\":1,\"body_names\":[\"Box\"],\"extent\":{\"convention\":\"total_distance\",\"direction\":\"positive\",\"distance\":\"20\"}}",
    "{\"id\":3,\"name\":\"DeleteFace1\",\"type\":\"delete_face\",\"face_names\":[\"F2:top\"],\"faces\":[[\{x},\{y},20]],\"grow\":true,\"heal\":false}",
  ]
}

///|
fn rim(corners : Array[(Double, Double)]) -> Array[String] {
  corners.mapi((i, p) => {
    let q = corners[(i + 1) % corners.length()]
    "[\{(p.0 + q.0) / 2.0},\{(p.1 + q.1) / 2.0},20]"
  })
}

///|
fn lid(
  id : Int32,
  name : String,
  edges : Array[String],
  more : String,
) -> String {
  "{\"id\":\{id},\"name\":\"Patch\{id}\",\"type\":\"patch\",\"body\":\"Box\",\"body_names\":[\"\{name}\"],\"profiles\":{\"type\":\"all\"},\"edges\":[\{edges.join(",")}]\{more}}"
}

///|
fn lid_area(model : @build.Model, name : String) -> Double raise {
  let lid = body(model, name)
  assert_eq(counts(lid).0, 1)
  assert_true(lid.is_surface())
  guard lid.shape.brep is Some(brep) else { fail("no record") }
  @tess.measure(brep).area
}

///|
fn as_the_app(a : Double, b : Double) -> Unit raise {
  assert_true((a - b).abs() <= 1.0e-6 * b)
}

///|
let four : Array[(Double, Double)] = [
  (0.0, 0.0),
  (40.0, 3.0),
  (33.0, 30.0),
  (4.0, 26.0),
]

///|
test "a patch on four edges meets the walls as smoothly as asked" {
  let edges = rim(four)
  let steps = prism(four)
  let model = @build.Model::open(
    design(
      [
        ..steps,
        lid(4, "Flat", edges, ""),
        lid(5, "G1", edges, ",\"continuity\":{\"all\":\"g1\"}"),
        lid(6, "G2", edges, ",\"continuity\":{\"all\":\"g2\"}"),
        lid(7, "Full", edges, ",\"continuity\":{\"all\":\"g1\"},\"crown\":0.3"),
        lid(8, "Through", edges, ",\"points\":[[18,14,25],[28,17,24]]"),
        lid(
          9, "Both", edges, ",\"continuity\":{\"all\":\"g1\"},\"points\":[[18,14,32]]",
        ),
        lid(10, "Crowned flat", edges, ",\"crown\":0.3"),
      ],
    ),
  )
  for i in 3..<10 {
    made(model, i)
  }
  near(lid_area(model, "Flat"), 919.5)
  near(lid_area(model, "Crowned flat"), 919.5)
  as_the_app(lid_area(model, "G1"), 1207.39243313)
  as_the_app(lid_area(model, "G2"), 1233.19849486)
  as_the_app(lid_area(model, "Full"), 2509.54911728)
  as_the_app(lid_area(model, "Through"), 993.794291684)
  as_the_app(lid_area(model, "Both"), 1366.86331641)
}

///|
test "a patch on three edges, and on a side of two edges" {
  let three = [(0.0, 0.0), (40.0, 3.0), (12.0, 30.0)]
  let edges = rim(three)
  let model = @build.Model::open(
    design(
      [
        ..prism(three),
        lid(4, "Flat", edges, ""),
        lid(5, "G1", edges, ",\"continuity\":{\"all\":\"g1\"}"),
        lid(6, "G2", edges, ",\"continuity\":{\"all\":\"g2\"}"),
      ],
    ),
  )
  for i in 3..<6 {
    made(model, i)
  }
  near(lid_area(model, "Flat"), 582.0)
  as_the_app(lid_area(model, "G1"), 720.496202781)
  as_the_app(lid_area(model, "G2"), 741.50541183)
  let split = [(0.0, 0.0), (20.0, 0.0), (40.0, 0.0), (40.0, 30.0), (0.0, 30.0)]
  let model = @build.Model::open(
    design(
      [
        ..prism(split),
        lid(4, "G1", rim(split), ",\"continuity\":{\"all\":\"g1\"}"),
      ],
    ),
  )
  made(model, 3)
  as_the_app(lid_area(model, "G1"), 1580.54606664)
}

///|
test "loops a patch does not close" {
  let edges = rim(four)
  let steps = prism(four)
  let refusal = (step : String) => {
    reason(@build.Model::open(design([..steps, step])), 3)
  }
  let g1 = ",\"continuity\":{\"all\":\"g1\"}"
  assert_true(
    refusal(lid(4, "A", edges[:3].to_owned(), g1)).contains(
      "the edges do not form a closed loop",
    ),
  )
  assert_true(
    refusal(lid(4, "A", [..edges, "[0,0,10]"], g1)).contains(
      "the edges branch: pick one chain",
    ),
  )
  let folds = refusal(
    lid(
      4,
      "A",
      edges,
      ",\"continuity\":{\"all\":\"g0\",\"edges\":[{\"edge\":\{edges[0]},\"g\":\"g1\"}]}",
    ),
  )
  assert_true(
    folds.contains(
      "normals within 73.2381° of the neighbours' beyond the edges' own lean, points within 0.00e0, and it folds",
    ),
  )
  // The original fills five corners with five patches about a centre.
  let five = [(0.0, 0.0), (30.0, 0.0), (40.0, 20.0), (20.0, 35.0), (-5.0, 20.0)]
  let model = @build.Model::open(
    design(
      [..prism(five), lid(4, "A", rim(five), g1), lid(5, "B", rim(five), "")],
    ),
  )
  assert_true(reason(model, 3).contains("more than four corners"))
  made(model, 4)
  near(lid_area(model, "B"), 1087.5)
}

///|
/// Beside this wall the app's own patch isn't one surface: moving two of the spline's points by
/// 1e-11 mm changes its area from 1594.3044 to 1594.2970 (g1) and from 1593.184 to 1591.318 (g2).
test "a patch beside a spline wall that rounding changes is not built" {
  let steps = [
    "{\"id\": 1, \"name\": \"Sketch1\", \"type\": \"sketch\", \"suppressed\": false, \"plane\": {\"name\": \"XY\", \"type\": \"origin\"}, \"sketch\": {\"constraints\": [], \"counters\": {\"k\": 0, \"l\": 4}, \"curves\": [{\"a\": 1, \"b\": 2, \"construction\": false, \"id\": \"l1\", \"type\": \"line\"}, {\"a\": 2, \"b\": 3, \"construction\": false, \"id\": \"l2\", \"type\": \"line\"}, {\"a\": 3, \"b\": 4, \"construction\": false, \"id\": \"l3\", \"type\": \"line\"}, {\"construction\": false, \"degree\": 3, \"id\": \"s1\", \"periodic\": false, \"pts\": [4, 5, 6, 1], \"type\": \"spline\"}], \"points\": [{\"fixed\": false, \"id\": \"p0\", \"pos\": [0, 0]}, {\"fixed\": false, \"id\": \"p1\", \"pos\": [0, 0]}, {\"fixed\": false, \"id\": \"p2\", \"pos\": [40, 0]}, {\"fixed\": false, \"id\": \"p3\", \"pos\": [40, 30]}, {\"fixed\": false, \"id\": \"p4\", \"pos\": [0, 30]}, {\"fixed\": false, \"id\": \"p5\", \"pos\": [-6, 22]}, {\"fixed\": false, \"id\": \"p6\", \"pos\": [3, 12]}]}}",
    "{\"id\": 2, \"name\": \"Extrude2\", \"type\": \"extrude\", \"suppressed\": false, \"operation\": \"new_body\", \"profiles\": {\"type\": \"all\"}, \"sketch\": 1, \"extent\": {\"convention\": \"total_distance\", \"direction\": \"positive\", \"distance\": \"20\"}, \"body_names\": [\"Box\"], \"requested_body_names\": [\"Box\"]}",
    "{\"id\": 3, \"name\": \"DF\", \"type\": \"delete_face\", \"suppressed\": false, \"face_names\": [\"F2:top\"], \"faces\": [[20, 15, 20]], \"grow\": true, \"heal\": false}",
  ]
  let edges = ["[20,0,20]", "[40,15,20]", "[20,30,20]", "[-6,22,20]"]
  let model = @build.Model::open(
    design(
      [
        ..steps,
        lid(4, "Flat", edges, ""),
        lid(5, "G1", edges, ",\"continuity\":{\"all\":\"g1\"}"),
      ],
    ),
  )
  made(model, 3)
  as_the_app(lid_area(model, "Flat"), 1218.34428698)
  assert_true(reason(model, 4).contains("rounding alone changes"))
}

///|
test "patches beside round walls, bulging out and in" {
  let arc = (a : Int32, b : Int32) => {
    "{\"id\":\"l4\",\"type\":\"arc\",\"a\":\{a},\"b\":\{b},\"c\":5,\"construction\":false}"
  }
  for
    item in [
      (arc(4, 1), 20.0, -5.0, 1718.47358823, 1756.22032594),
      (arc(1, 4), -20.0, 5.0, 1394.35772273, 1439.07713671),
    ] {
    let (round, x, bulge, g1, g2) = item
    let steps = prism([(0.0, 0.0), (40.0, 0.0), (40.0, 30.0), (0.0, 30.0)])
    steps[0] = steps[0]
      .replace(
        old="{\"id\":\"l4\",\"type\":\"line\",\"a\":4,\"b\":1,\"construction\":false}",
        new=round,
      )
      .replace(
        old="],\"curves\"",
        new=",{\"fixed\":true,\"id\":\"p5\",\"pos\":[\{x},15]}],\"curves\"",
      )
    let edges = ["[20,0,20]", "[40,15,20]", "[20,30,20]", "[\{bulge},15,20]"]
    let model = @build.Model::open(
      design(
        [
          ..steps,
          lid(4, "G1", edges, ",\"continuity\":{\"all\":\"g1\"}"),
          lid(5, "G2", edges, ",\"continuity\":{\"all\":\"g2\"}"),
        ],
      ),
    )
    made(model, 3)
    made(model, 4)
    as_the_app(lid_area(model, "G1"), g1)
    as_the_app(lid_area(model, "G2"), g2)
  }
}
