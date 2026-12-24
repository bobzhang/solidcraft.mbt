// Turned splines and ellipses. Ported from doc/src/tests.rs
// (`a_revolved_spline_is_one_face_named_by_its_curve`,
// `a_spline_end_a_hair_past_the_axis_revolves_as_one_named_face`); the volumes of the last
// two tests are the original's app's (0.70.0) for the same designs.

///|
fn drawn(
  id : Int32,
  plane : String,
  points : Array[(Double, Double)],
  curves : Array[String],
) -> String {
  let points = [
    for i, p in points => "{\"id\":\"q\{i}\",\"pos\":[\{p.0},\{p.1}]}"
  ].join(",")
  "{\"id\":\{id},\"name\":\"Sk\{id}\",\"type\":\"sketch\",\"plane\":{\"type\":\"origin\",\"name\":\"\{plane}\"},\"sketch\":{\"points\":[\{points}],\"curves\":[\{curves.join(",")}],\"constraints\":[]}}"
}

///|
fn side(id : String, a : Int32, b : Int32) -> String {
  "{\"id\":\"\{id}\",\"type\":\"line\",\"a\":\{a},\"b\":\{b},\"construction\":false}"
}

///|
fn curve_through(pts : String, control~ : Bool = false) -> String {
  "{\"id\":\"s1\",\"type\":\"spline\",\"pts\":[\{pts}],\"control\":\{control},\"degree\":3,\"construction\":false}"
}

///|
fn turned(
  id : Int32,
  sketch : Int32,
  angle : String,
  operation~ : String = "new_body",
  more~ : String = ",\"join_profile_arcs\":true,\"join_profile_curves\":true",
) -> String {
  "{\"id\":\{id},\"name\":\"Turn\{id}\",\"type\":\"revolve\",\"operation\":\"\{operation}\",\"sketch\":\{sketch},\"profiles\":{\"type\":\"all\"},\"axis\":{\"type\":\"sketch_axis\",\"axis\":\"y\"},\"angle\":\"\{angle}\",\"convention\":\"sketch_normal\"\{more}}"
}

///|
fn names_of_faces(model : @build.Model) -> Array[String] raise {
  body(model, "Body1").shape.faces.map(f => f.name)
}

///|
test "a revolved spline is one face named by its curve" {
  let bell = drawn(
    1,
    "XY",
    [(5.0, 0.0), (8.0, 10.0), (6.0, 20.0), (5.0, 30.0), (0.0, 30.0), (0.0, 0.0)],
    [
      curve_through("0,1,2,3"),
      side("l1", 3, 4),
      side("l2", 4, 5),
      side("l3", 5, 0),
    ],
  )
  for flags in [(true, true), (true, false), (false, false)] {
    let (arcs, curves) = flags
    let more = ",\"join_profile_arcs\":\{arcs},\"join_profile_curves\":\{curves}"
    let model = opened([bell, turned(2, 1, "360 deg", more~)])
    made(model, 1)
    let names = names_of_faces(model)
    let wall = "F2:side:s1"
    if curves {
      assert_eq(names.filter(n => n == wall).length(), 1)
      assert_eq(names.length(), 3)
      assert_true(names.iter().all(n => !n.contains("#")))
    } else {
      assert_eq(names.length(), 5)
      assert_eq(names.filter(n => n.has_prefix(wall)).length(), 3)
      assert_eq(names.filter(n => n.has_prefix("\{wall}#")).length(), 2)
    }
  }
}

///|
test "a spline end a hair past the axis revolves as one named face" {
  let nose = (past : Double) => {
    let model = opened([
      drawn(
        1,
        "XY",
        [(-past, 0.0), (8.0, 10.0), (6.0, 20.0), (5.0, 30.0), (0.0, 30.0)],
        [curve_through("0,1,2,3"), side("l1", 3, 4), side("l2", 4, 0)],
      ),
      turned(2, 1, "360 deg"),
    ])
    made(model, 1)
    let names = names_of_faces(model)
    assert_eq(names.filter(n => n == "F2:side:s1").length(), 1)
    assert_true(names.iter().all(n => !n.contains("#")))
    guard! body(model, "Body1").shape.brep is Some(brep)
    (names, @tess.measure(brep).volume)
  }
  let (exact, whole) = nose(0.0)
  assert_eq(exact.length(), 2)
  for past in [1.0e-9, 1.0e-7, 4.0e-5] {
    let (names, size) = nose(past)
    assert_eq(names, exact)
    assert_true((size - whole).abs() < 1.0e-3 * whole)
  }
}

///|
/// A wall drawn by its four control points beside the axis, on the front plane.
fn vase(id : Int32) -> String {
  drawn(
    id,
    "XZ",
    [
      (10.0, 0.0),
      (16.0, 5.0),
      (14.0, 12.0),
      (12.0, 20.0),
      (6.0, 20.0),
      (6.0, 0.0),
    ],
    [
      curve_through("0,1,2,3", control=true),
      side("l1", 3, 4),
      side("l2", 4, 5),
      side("l3", 5, 0),
    ],
  )
}

///|
fn as_app(
  body : @build.Body,
  size : Double,
  faces : (Int32, Int32, Int32),
) -> Unit raise {
  assert_eq(counts(body), faces)
  let size_here = volume(body)
  assert_true((size_here - size).abs() <= 1.0e-9 * size, msg="\{size_here}")
}

///|
test "a spline wall turned in part, whole and against the turn" {
  for
    turn in [
      ("90", 2124.68903155, (6, 12, 8)),
      ("360", 8498.75612621, (4, 6, 4)),
      ("-200", 4721.53118123, (6, 12, 8)),
    ] {
    let model = opened([vase(1), turned(2, 1, turn.0)])
    made(model, 1)
    as_app(body(model, "Body1"), turn.1, turn.2)
  }
}

///|
test "turned splines and ellipses cut and join bodies" {
  let block = box(1, "-20,-20,-20", "40 40 20", "new_body")
  let model = opened([block, vase(2), turned(3, 2, "360", operation="cut")])
  made(model, 2)
  as_app(body(model, "Body1"), 2261.94671058, (3, 3, 2))
  as_app(body(model, "Body1 (1)"), 21239.2971632, (7, 15, 10))
  let rod = cylinder(1, "0,0,-20", "7", "20", "new_body")
  let model = opened([rod, vase(2), turned(3, 2, "360", operation="join")])
  made(model, 2)
  as_app(body(model, "Body1"), 10760.7028368, (3, 3, 2))
  // half an elliptic ring sunk into a plate
  let ring = drawn(2, "XZ", [(20.0, 0.0), (25.0, 0.0)], [
    "{\"id\":\"e1\",\"type\":\"ellipse\",\"c\":0,\"m\":1,\"r\":3,\"construction\":false}",
  ])
  let plate = box(1, "-30,-30,-10", "60 60 10", "new_body")
  let model = opened([plate, ring, turned(3, 2, "360", operation="cut")])
  made(model, 2)
  as_app(body(model, "Body1"), 33039.1186797, (8, 15, 10))
}

///|
/// The app's answers. The end of a turned spline is a point: a box against it touches the body
/// there only, and a cylinder it touches holds nothing of the body.
test "a turned spline touches where it ends" {
  let model = opened([
    "{\"id\":1,\"name\":\"Sk1\",\"type\":\"sketch\",\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"points\":[{\"id\":\"origin\",\"pos\":[0,0],\"fixed\":true},{\"id\":\"q0\",\"pos\":[0,0],\"fixed\":false},{\"id\":\"q1\",\"pos\":[0,10],\"fixed\":false},{\"id\":\"q2\",\"pos\":[24,12],\"fixed\":false},{\"id\":\"q3\",\"pos\":[24,0],\"fixed\":false}],\"curves\":[{\"id\":\"s1\",\"type\":\"spline\",\"pts\":[1,2,3,4],\"control\":true,\"degree\":3,\"construction\":false},{\"id\":\"l1\",\"type\":\"line\",\"a\":4,\"b\":1,\"construction\":false}],\"constraints\":[]}}",
    "{\"id\":2,\"name\":\"R2\",\"type\":\"revolve\",\"sketch\":1,\"operation\":\"new_body\",\"profiles\":{\"type\":\"all\"},\"axis\":{\"type\":\"sketch_axis\",\"axis\":\"x\"},\"angle\":\"360\",\"convention\":\"sketch_normal\",\"join_profile_arcs\":true,\"join_profile_curves\":false}",
    "{\"id\":3,\"name\":\"T3\",\"operation\":\"join\",\"type\":\"box\",\"corner\":[-3,-9,-9],\"length\":\"3\",\"width\":\"18\",\"height\":\"18\"}",
  ])
  made(model, 2)
  as_app(body(model, "Body1"), 3522.17416362, (1, 1, 2))
  as_app(body(model, "Body1 (1)"), 972.0, (6, 12, 8))
  let model = opened([
    "{\"id\":1,\"name\":\"Sk1\",\"type\":\"sketch\",\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"points\":[{\"id\":\"origin\",\"pos\":[0,0],\"fixed\":true},{\"id\":\"q0\",\"pos\":[0.0,0.0],\"fixed\":false},{\"id\":\"q1\",\"pos\":[5.5,3.0],\"fixed\":false},{\"id\":\"q2\",\"pos\":[11.0,4.5],\"fixed\":false},{\"id\":\"q3\",\"pos\":[18.5,5.0],\"fixed\":false},{\"id\":\"e\",\"pos\":[18.5,0],\"fixed\":false}],\"curves\":[{\"id\":\"s1\",\"type\":\"spline\",\"pts\":[1,2,3,4],\"control\":false,\"degree\":3,\"construction\":false},{\"id\":\"l1\",\"type\":\"line\",\"a\":4,\"b\":5,\"construction\":false},{\"id\":\"l2\",\"type\":\"line\",\"a\":5,\"b\":1,\"construction\":false}],\"constraints\":[]}}",
    "{\"id\":2,\"name\":\"R2\",\"type\":\"revolve\",\"sketch\":1,\"operation\":\"new_body\",\"profiles\":{\"type\":\"all\"},\"axis\":{\"type\":\"sketch_axis\",\"axis\":\"x\"},\"angle\":\"360\",\"convention\":\"sketch_normal\",\"join_profile_arcs\":true,\"join_profile_curves\":false}",
    "{\"id\":3,\"operation\":\"intersect\",\"base\":[-2.5,0,-20],\"axis\":[0,0,1],\"radius\":\"2.5\",\"height\":\"31.0\",\"type\":\"cylinder\",\"name\":\"Cylinder3\"}",
  ])
  made(model, 1)
  guard! model.features()[2].outcome is Failed(why)
  assert_true(why.contains("intersection is empty: nothing of"))
}
