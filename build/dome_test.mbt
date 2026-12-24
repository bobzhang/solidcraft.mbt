// Domes in designs. Ported from solidcore-ops/src/dome_tests.rs, as the `Dome` steps of designs:
// a face raised into a smooth cap whose apex is `h` over the face's middle. Its volume is
// `(2/3) A h` over the face's area `A` for every outline; a circle's spherical dome is the cap of
// a sphere.

///|
/// The body `first` makes with a dome over `at`.
fn with_dome(
  first : Array[String],
  at : String,
  height : String,
  rest~ : String = "",
) -> @build.Model raise {
  opened(
    [
      ..first,
      step_of(
        first.length() + 1,
        "dome",
        "\"face\":[\{at}],\"height\":\"\{height}\"\{rest}",
      ),
    ],
  )
}

///|
fn round_post() -> String {
  step_of(
    1, "cylinder", "\"base\":[\"0\",\"0\",\"0\"],\"axis\":[0,0,1],\"radius\":\"5\",\"height\":\"10\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"]",
  )
}

///|
/// A prism of 10 over the outline of these points and curves.
fn standing(
  points : Array[(Double, Double)],
  curves : Array[String],
) -> Array[String] {
  [
    drawn(1, "XY", points, curves),
    step_of(
      2, "extrude", "\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"extent\":{\"type\":\"distance\",\"distance\":\"10\"},\"operation\":\"new_body\",\"body_names\":[\"Body1\"]",
    ),
  ]
}

///|
/// The straight sides through the points, one after another.
fn sides_of(points : Array[(Double, Double)]) -> Array[String] {
  Array::makei(points.length(), i => side("s\{i}", i, (i + 1) % points.length()))
}

///|
fn quarter(id : String, c : Int32, a : Int32, b : Int32) -> String {
  "{\"id\":\"\{id}\",\"type\":\"arc\",\"c\":\{c},\"a\":\{a},\"b\":\{b},\"construction\":false}"
}

///|
/// The domed body's volume, and how many faces, edges and vertices it has more than before.
fn dome_grew(
  first : Array[String],
  at : String,
  height : String,
  rest? : String,
) -> (Double, (Int32, Int32, Int32)) raise {
  let model = with_dome(first, at, height, rest?)
  made(model, first.length())
  guard body(opened(first), "Body1").shape.brep is Some(before) &&
    body(model, "Body1").shape.brep is Some(after) else {
    fail("no bodies")
  }
  after.validate_built()
  let whole = body(model, "Body1")
  guard whole.shape.brep is Some(solid) else { fail("no record") }
  (
    // The rounds' measure where the exact one is not there yet.
    @boolean.measure(solid).0 catch {
      _ => @dress.measure(solid).0
    },
    (
      after.faces.length() - before.faces.length(),
      after.edges.length() - before.edges.length(),
      after.vertices.length() - before.vertices.length(),
    ),
  )
}

///|
let pi : Double = @values.TAU / 2.0

///|
test "a dome on a box has a face for each side and an edge from each corner" {
  let (got, grown) = dome_grew(
    [boxed(1, "Body1", "0,0,0", "30 20 10")],
    "15,10,10",
    "10",
  )
  near(got, 6000.0 + 4000.0)
  assert_eq(grown, (3, 4, 1))
}

///|
test "a dome on a circle is half an ellipsoid, or the cap of a sphere" {
  let (got, grown) = dome_grew([round_post()], "0,0,10", "6")
  near(got, 250.0 * pi + 2.0 / 3.0 * pi * 25.0 * 6.0)
  // One face for the flat one, its seam the edge and its apex the vertex added.
  assert_eq(grown, (0, 1, 1))
  let (got, grown) = dome_grew(
    [round_post()],
    "0,0,10",
    "3",
    rest=",\"shape\":\"spherical\"",
  )
  let big = (25.0 + 9.0) / 6.0
  near(got, 250.0 * pi + pi * 9.0 * (3.0 * big - 3.0) / 3.0)
  assert_eq(grown, (0, 1, 1))
}

///|
test "a dome over a pentagon, a slot and a teardrop is two thirds of its block" {
  let corners = Array::makei(5, k => {
    let a = pi / 2.0 + 2.0 * pi * k.to_double() / 5.0
    (10.0 * @det.cos(a), 10.0 * @det.sin(a))
  })
  let area = 250.0 * @det.sin(2.0 * pi / 5.0)
  let (got, _) = dome_grew(standing(corners, sides_of(corners)), "0,0,10", "10")
  near(got, area * 10.0 + 2.0 / 3.0 * area * 10.0)
  let slot = standing(
    [
      (-10, -5),
      (10, -5),
      (15, 0),
      (10, 5),
      (-10, 5),
      (-15, 0),
      (10, 0),
      (-10, 0),
    ],
    [
      side("a", 0, 1),
      quarter("b", 6, 1, 2),
      quarter("c", 6, 2, 3),
      side("d", 3, 4),
      quarter("e", 7, 4, 5),
      quarter("f", 7, 5, 0),
    ],
  )
  let area = 200.0 + 25.0 * pi
  let (got, grown) = dome_grew(slot, "0,0,10", "4")
  near(got, area * 10.0 + 2.0 / 3.0 * area * 4.0)
  // Smooth all round: one face.
  assert_eq(grown, (0, 1, 1))
  let x = 5.0 * @det.cos(pi / 6.0)
  let drop = standing([(0, -10), (x, -2.5), (-x, -2.5), (0, 0)], [
    side("a", 0, 1),
    quarter("b", 3, 1, 2),
    side("c", 2, 0),
  ])
  let area = 5.0 * (75.0 : Double).sqrt() + 2.0 / 3.0 * pi * 25.0
  let (got, grown) = dome_grew(drop, "0,0,10", "4")
  near(got, area * 10.0 + 2.0 / 3.0 * area * 4.0)
  // Its one corner: the last side has a face of its own.
  assert_eq(grown, (1, 2, 1))
}

///|
test "domes that cannot be are refused with the reason" {
  let block = [boxed(1, "Body1", "0,0,0", "30 20 10")]
  let u : Array[(Double, Double)] = [
    (0, 0),
    (10, 0),
    (10, 10),
    (8, 10),
    (8, 2),
    (2, 2),
    (2, 10),
    (0, 10),
  ]
  let holed = [
    ..block,
    step_of(
      2, "cylinder", "\"base\":[\"15\",\"10\",\"-5\"],\"axis\":[0,0,1],\"radius\":\"3\",\"height\":\"20\",\"operation\":\"cut\"",
    ),
  ]
  for
    case in [
      ([round_post()], "5,0,5", "2", "", "the face is not planar"),
      (
        holed, "2,2,10", "4", "", "the face has holes, and a dome takes one outline",
      ),
      (
        standing(u, sides_of(u)),
        "5,1,10",
        "4",
        "",
        "the face's outline is not star-shaped about its centre, so the dome would fold over",
      ),
      (block, "15,10,10", "0", "", "the height must be positive"),
      (block, "15,10,10", "-1", "", "the height must be positive"),
      (
        block, "15,10,10", "4", ",\"shape\":\"spherical\"", "a spherical dome needs a circular face",
      ),
      (
        block, "15,10,10", "4", ",\"reverse\":true", "a dome cut into the body is not supported yet",
      ),
      (block, "15,10,40", "4", "", "the dome's face is not on the body"),
    ] {
    let model = with_dome(case.0, case.1, case.2, rest=case.3)
    assert_eq(reason(model, case.0.length()).to_lower(), case.4)
  }
}
