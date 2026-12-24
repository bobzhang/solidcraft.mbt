// Extrudes tapered on both sides, and thin ones. New in this port: each design was given to
// SolidCraft 0.70.0, and the volumes, areas, counts, names and messages here are its answers.

///|
/// The bodies have these names, volumes, areas and counts of faces, edges and corners.
fn extrudes_give(
  features : Array[String],
  bodies : Array[(String, Double, Double, (Int32, Int32, Int32))],
  names : String,
) -> Unit raise {
  let model = @build.Model::open(design(features))
  let shown = model.bodies()
  assert_eq(shown.map(b => b.name), bodies.map(b => b.0))
  for i, b in shown {
    assert_eq(b.not_final, None)
    guard b.brep is Some(brep) else { fail("no record of \{b.name}") }
    let m = @tess.measure(brep)
    let (_, volume, area, count) = bodies[i]
    let close = (a : Double, b : Double) => {
      if !((a - b).abs() <= 1.0e-6 * b.abs()) {
        fail("\{a} is not \{b}")
      }
    }
    close(m.volume, volume)
    close(m.area, area)
    assert_eq(counts(body(model, b.name)), count)
  }
  if names != "" {
    assert_eq(sorted_faces(body(model, shown[0].name)).join(" "), names)
  }
}

///|
fn extrude_refused(features : Array[String], why : String) -> Unit raise {
  let model = @build.Model::open(design(features))
  assert_eq(reason(model, features.length() - 1).to_lower(), why.to_lower())
}

///|
test "an extrude leans on both sides of its sketch, each by its own taper" {
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"distance2\":\"4\",\"taper\":\"8\",\"taper2\":\"3\"}}",
    ],
    [("Body1", 6300.82259747, 2338.54859413, (10, 20, 12))],
    "F2:top F2:bottom F2:side:k1#[F2:top] F2:side:k2#[F2:top] F2:side:k3#[F2:top] F2:side:k4#[F2:top] F2:side:k1#[F2:bottom] F2:side:k2#[F2:bottom] F2:side:k3#[F2:bottom] F2:side:k4#[F2:bottom]",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":5},{\"id\":\"k5\",\"type\":\"line\",\"a\":5,\"b\":6},{\"id\":\"k6\",\"type\":\"line\",\"a\":6,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,10]},{\"id\":\"p4\",\"pos\":[12,10]},{\"id\":\"p5\",\"pos\":[12,25]},{\"id\":\"p6\",\"pos\":[0,25]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"distance2\":\"4\",\"taper\":\"-6\",\"taper2\":\"5\"}}",
    ],
    [("Body1", 4672.71830941, 2026.92532143, (14, 30, 18))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"arc\",\"c\":3,\"a\":2,\"b\":4},{\"id\":\"k3\",\"type\":\"line\",\"a\":4,\"b\":5},{\"id\":\"k4\",\"type\":\"arc\",\"c\":6,\"a\":5,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[20,0]},{\"id\":\"p3\",\"pos\":[20,5]},{\"id\":\"p4\",\"pos\":[20,10]},{\"id\":\"p5\",\"pos\":[0,10]},{\"id\":\"p6\",\"pos\":[0,5]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"distance2\":\"4\",\"taper\":\"8\",\"taper2\":\"3\"}}",
    ],
    [("Body1", 3000.65534745, 1372.09496689, (10, 20, 12))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1},{\"id\":\"k5\",\"type\":\"circle\",\"c\":5,\"r\":4.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]},{\"id\":\"p5\",\"pos\":[15,10]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"distance2\":\"4\",\"taper\":\"8\",\"taper2\":\"3\"}}",
    ],
    [("Body1", 6300.82259747, 2338.54859413, (10, 20, 12))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"circle\",\"c\":1,\"r\":10.0},{\"id\":\"k2\",\"type\":\"circle\",\"c\":1,\"r\":4.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"distance2\":\"4\",\"taper\":\"-6\",\"taper2\":\"5\"}}",
    ],
    [("Body1", 3069.71090661, 1236.13469267, (4, 5, 3))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"circle\",\"c\":1,\"r\":4.0},{\"id\":\"k2\",\"type\":\"circle\",\"c\":2,\"r\":5.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[20,0]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"distance2\":\"4\",\"taper\":\"8\",\"taper2\":\"3\"}}",
    ],
    [
      ("Body1", 581.423022027, 401.0008109, (4, 5, 3)),
      ("Body2", 882.695457099, 527.40172911, (4, 5, 3)),
    ],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"symmetric\",\"taper\":\"-7\"}}",
    ],
    [("Body1", 6766.65938463, 2230.38470377, (10, 20, 12))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"symmetric\",\"taper\":\"7\",\"convention\":\"total_distance\"}}",
    ],
    [("Body1", 3711.5915803, 1888.16898621, (10, 20, 12))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"negative\",\"distance2\":\"4\",\"taper\":\"8\",\"taper2\":\"3\"}}",
    ],
    [("Body1", 6300.82259747, 2338.54859413, (10, 20, 12))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"distance2\":\"4\",\"taper\":\"8\",\"taper2\":\"3\",\"start_offset\":\"5\"}}",
    ],
    [("Body1", 6300.82259747, 2338.54859413, (10, 20, 12))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"distance2\":\"0\",\"taper\":\"8\",\"taper2\":\"3\"}}",
    ],
    [("Body1", 3858.66199962, 1913.50206234, (6, 12, 8))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"0\",\"direction\":\"positive\",\"distance2\":\"4\",\"taper\":\"8\",\"taper2\":\"3\"}}",
    ],
    [("Body1", 2442.16059785, 1625.04653179, (6, 12, 8))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"distance2\":\"4\",\"taper2\":\"7\"}}",
    ],
    [("Body1", 6099.51413819, 2260.99984734, (10, 20, 12))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"distance2\":\"4\",\"taper\":\"7\",\"taper2\":\"0\"}}",
    ],
    [("Body1", 6225.35411156, 2298.16134061, (10, 20, 12))],
    "F2:top F2:bottom F2:side:k1#[F2:top] F2:side:k2#[F2:top] F2:side:k3#[F2:top] F2:side:k4#[F2:top] F2:side:k1#[F2:bottom] F2:side:k2#[F2:bottom] F2:side:k3#[F2:bottom] F2:side:k4#[F2:bottom]",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"distance2\":\"4\",\"taper\":\"7\",\"taper2\":\"-7\"}}",
    ],
    [("Body1", 6128.4129523, 2245.09908783, (6, 12, 8))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":5},{\"id\":\"k5\",\"type\":\"line\",\"a\":5,\"b\":6},{\"id\":\"k6\",\"type\":\"line\",\"a\":6,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,10]},{\"id\":\"p4\",\"pos\":[12,10]},{\"id\":\"p5\",\"pos\":[12,25]},{\"id\":\"p6\",\"pos\":[0,25]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"distance2\":\"4\",\"taper\":\"8\",\"taper2\":\"-3\"}}",
    ],
    [("Body1", 5038.07487852, 2156.88565609, (14, 30, 18))],
    "",
  )
}

///|
test "a body is cut, joined and met by a tool leaning on both sides" {
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[-20.0,-20.0,-10.0],\"length\":\"80\",\"width\":\"60\",\"height\":\"20\",\"operation\":\"new_body\"}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":3,\"name\":\"extrude3\",\"type\":\"extrude\",\"sketch\":2,\"profiles\":{\"type\":\"all\"},\"operation\":\"cut\",\"extent\":{\"distance\":\"30\",\"direction\":\"positive\",\"distance2\":\"30\",\"taper\":\"5\",\"taper2\":\"8\"}}",
    ],
    [("Body1", 82823.3111856, 15866.5534612, (14, 32, 20))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[-20.0,-20.0,-10.0],\"length\":\"80\",\"width\":\"60\",\"height\":\"20\",\"operation\":\"new_body\"}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1},{\"id\":\"k5\",\"type\":\"circle\",\"c\":5,\"r\":4.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]},{\"id\":\"p5\",\"pos\":[15,10]}]}}",
      "{\"id\":3,\"name\":\"extrude3\",\"type\":\"extrude\",\"sketch\":2,\"profiles\":{\"type\":\"all\"},\"operation\":\"cut\",\"extent\":{\"distance\":\"30\",\"direction\":\"positive\",\"distance2\":\"30\",\"taper\":\"5\",\"taper2\":\"8\"}}",
    ],
    [("Body1", 82823.3111856, 15866.5534612, (14, 32, 20))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[-20.0,-20.0,-10.0],\"length\":\"80\",\"width\":\"60\",\"height\":\"20\",\"operation\":\"new_body\"}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":3,\"name\":\"extrude3\",\"type\":\"extrude\",\"sketch\":2,\"profiles\":{\"type\":\"all\"},\"operation\":\"join\",\"extent\":{\"distance\":\"30\",\"direction\":\"positive\",\"distance2\":\"25\",\"taper\":\"5\",\"taper2\":\"8\"}}",
    ],
    [("Body1", 124839.25001, 19753.2112501, (16, 36, 24))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[-20.0,-20.0,-10.0],\"length\":\"80\",\"width\":\"60\",\"height\":\"20\",\"operation\":\"new_body\"}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"circle\",\"c\":1,\"r\":4.0},{\"id\":\"k2\",\"type\":\"circle\",\"c\":2,\"r\":5.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[20,0]}]}}",
      "{\"id\":3,\"name\":\"extrude3\",\"type\":\"extrude\",\"sketch\":2,\"profiles\":{\"type\":\"all\"},\"operation\":\"join\",\"extent\":{\"distance\":\"30\",\"direction\":\"positive\",\"distance2\":\"25\",\"taper\":\"5\",\"taper2\":\"8\"}}",
    ],
    [("Body1", 105595.137421, 18423.2468844, (14, 24, 16))],
    "F1:+x F1:+y F1:+z F1:-x F1:-y F1:-z F3:top#[F3:side:k1] F3:top#[F3:side:k2] F3:bottom#[F3:side:k1] F3:bottom#[F3:side:k2] F3:side:k1#[F1:+z,F3:top] F3:side:k2#[F1:+z,F3:top] F3:side:k1#[F1:-z,F3:bottom] F3:side:k2#[F1:-z,F3:bottom]",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[-20.0,-20.0,-10.0],\"length\":\"80\",\"width\":\"60\",\"height\":\"20\",\"operation\":\"new_body\"}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":5},{\"id\":\"k5\",\"type\":\"line\",\"a\":5,\"b\":6},{\"id\":\"k6\",\"type\":\"line\",\"a\":6,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,10]},{\"id\":\"p4\",\"pos\":[12,10]},{\"id\":\"p5\",\"pos\":[12,25]},{\"id\":\"p6\",\"pos\":[0,25]}]}}",
      "{\"id\":3,\"name\":\"extrude3\",\"type\":\"extrude\",\"sketch\":2,\"profiles\":{\"type\":\"all\"},\"operation\":\"intersect\",\"extent\":{\"distance\":\"30\",\"direction\":\"positive\",\"distance2\":\"25\",\"taper\":\"5\",\"taper2\":\"8\"}}",
    ],
    [("Body1", 10890.7035635, 3528.70494249, (14, 30, 18))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[-20.0,-20.0,-10.0],\"length\":\"80\",\"width\":\"60\",\"height\":\"20\",\"operation\":\"new_body\"}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"XY\",\"type\":\"origin\"},\"distance\":\"30\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":3,\"name\":\"extrude3\",\"type\":\"extrude\",\"sketch\":2,\"profiles\":{\"type\":\"all\"},\"operation\":\"join\",\"extent\":{\"distance\":\"5\",\"direction\":\"negative\",\"to\":[0.0,0.0,10.0],\"distance2\":\"5\",\"taper\":\"5\",\"taper2\":\"8\"}}",
    ],
    [("Body1", 113010.386775, 17752.2836689, (15, 32, 20))],
    "F1:+x F1:+y F1:+z F1:-x F1:-y F1:-z F3:top F3:side:k1#[F1:+z] F3:side:k2#[F1:+z] F3:side:k3#[F1:+z] F3:side:k4#[F1:+z] F3:side:k1#[F3:top] F3:side:k2#[F3:top] F3:side:k3#[F3:top] F3:side:k4#[F3:top]",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[-20.0,-20.0,-10.0],\"length\":\"80\",\"width\":\"60\",\"height\":\"20\",\"operation\":\"new_body\"}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"circle\",\"c\":1,\"r\":3.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-10,-10]}]}}",
      "{\"id\":3,\"name\":\"extrude3\",\"type\":\"extrude\",\"sketch\":2,\"profiles\":{\"type\":\"all\"},\"operation\":\"cut\",\"extent\":{\"distance\":\"30\",\"direction\":\"positive\",\"distance2\":\"30\",\"taper\":\"5\",\"taper2\":\"8\"}}",
      "{\"id\":4,\"name\":\"pattern4\",\"type\":\"pattern\",\"features\":[3],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[1.0,0.0,0.0],\"count1\":\"4\",\"spacing1\":\"15\"}}",
    ],
    [("Body1", 92763.6043809, 16574.3960437, (14, 32, 20))],
    "F1:+x F1:+y F1:+z F1:-x F1:-y F1:-z F3:side:k1#[F1:+z] F3:side:k1#[F1:-z] F3:side:k1@F4.1#[F1:+z] F3:side:k1@F4.1#[F1:-z] F3:side:k1@F4.2#[F1:+z] F3:side:k1@F4.2#[F1:-z] F3:side:k1@F4.3#[F1:+z] F3:side:k1@F4.3#[F1:-z]",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"distance2\":\"4\",\"taper\":\"8\",\"taper2\":\"3\"}}",
      "{\"id\":3,\"name\":\"chamfer3\",\"type\":\"chamfer\",\"edges\":[[15.0,-0.8432450081,6.0]],\"distance\":\"1\"}",
    ],
    [("Body1", 6285.17947739, 2315.7085914, (11, 23, 14))],
    "",
  )
}

///|
test "a thin extrude is a wall along its curves" {
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"circle\",\"c\":1,\"r\":8.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[5,5]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\"]}}",
    ],
    [("Body1", 603.185789489, 804.247719319, (4, 6, 4))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"circle\",\"c\":1,\"r\":8.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[5,5]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"9\",\"curves\":[\"k1\"],\"side\":\"inside\"}}",
    ],
    [("Body1", 1206.37157898, 703.716754404, (3, 3, 2))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":5},{\"id\":\"k5\",\"type\":\"line\",\"a\":5,\"b\":6},{\"id\":\"k6\",\"type\":\"line\",\"a\":6,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,10]},{\"id\":\"p4\",\"pos\":[12,10]},{\"id\":\"p5\",\"pos\":[12,25]},{\"id\":\"p6\",\"pos\":[0,25]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\",\"k3\",\"k4\",\"k5\",\"k6\"]}}",
    ],
    [("Body1", 1320.0, 1760.0, (14, 36, 24))],
    "F2:top F2:start F2:wall:k1:left F2:wall:k2:left F2:wall:k3:left F2:wall:k4:left F2:wall:k5:left F2:wall:k6:left F2:wall:k1:right F2:wall:k2:right F2:wall:k3:right F2:wall:k4:right F2:wall:k5:right F2:wall:k6:right",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":5},{\"id\":\"k5\",\"type\":\"line\",\"a\":5,\"b\":6},{\"id\":\"k6\",\"type\":\"line\",\"a\":6,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,10]},{\"id\":\"p4\",\"pos\":[12,10]},{\"id\":\"p5\",\"pos\":[12,25]},{\"id\":\"p6\",\"pos\":[0,25]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\",\"k3\",\"k4\",\"k5\",\"k6\"],\"side\":\"outside\"}}",
    ],
    [("Body1", 1416.0, 1888.0, (14, 36, 24))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"arc\",\"c\":3,\"a\":2,\"b\":4},{\"id\":\"k3\",\"type\":\"line\",\"a\":4,\"b\":5}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[20,0]},{\"id\":\"p3\",\"pos\":[20,5]},{\"id\":\"p4\",\"pos\":[20,10]},{\"id\":\"p5\",\"pos\":[0,10]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\",\"k3\"],\"side\":\"two_sides\",\"thickness2\":\"3\"}}",
    ],
    [("Body1", 1718.36278784, 1320.13271108, (10, 24, 16))],
    "F2:top F2:start F2:wall:k3:end F2:wall:k1:left F2:wall:k2:left F2:wall:k3:left F2:wall:k1:right F2:wall:k1:start F2:wall:k2:right F2:wall:k3:right",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[4,6]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"1\",\"curves\":[\"k1\",\"k2\",\"k3\"]}}",
    ],
    [("Body1", 370.364396673, 843.466101948, (9, 21, 14))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[1,3]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"1\",\"curves\":[\"k1\",\"k2\"]}}",
    ],
    [("Body1", 325.928351472, 720.182410967, (9, 21, 14))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":3,\"b\":4}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-10,0]},{\"id\":\"p2\",\"pos\":[10,0]},{\"id\":\"p3\",\"pos\":[0,-10]},{\"id\":\"p4\",\"pos\":[0,10]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\"]}}",
    ],
    [("Body1", 456.0, 632.0, (14, 36, 24))],
    "F2:top F2:start F2:wall:k1:end F2:wall:k2:end F2:wall:k1:start F2:wall:k2:start F2:wall:k2:left#[F2:wall:k1:left,F2:wall:k2:end] F2:wall:k1:left#[F2:wall:k1:end,F2:wall:k2:right] F2:wall:k2:right#[F2:wall:k1:left,F2:wall:k2:end] F2:wall:k1:left#[F2:wall:k1:start,F2:wall:k2:left] F2:wall:k1:right#[F2:wall:k1:end,F2:wall:k2:right] F2:wall:k1:right#[F2:wall:k1:start,F2:wall:k2:left] F2:wall:k2:left#[F2:wall:k1:right,F2:wall:k2:start] F2:wall:k2:right#[F2:wall:k1:right,F2:wall:k2:start]",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":2,\"b\":4}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-10,0]},{\"id\":\"p2\",\"pos\":[0,0]},{\"id\":\"p3\",\"pos\":[10,0]},{\"id\":\"p4\",\"pos\":[0,10]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\",\"k3\"]}}",
    ],
    [("Body1", 348.0, 488.0, (10, 24, 16))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":3,\"b\":4}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[10,0]},{\"id\":\"p3\",\"pos\":[0,20]},{\"id\":\"p4\",\"pos\":[10,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\"]}}",
    ],
    [("Body1", 120.0, 184.0, (6, 12, 8)), ("Body2", 120.0, 184.0, (6, 12, 8))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":3,\"b\":4}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[10,0]},{\"id\":\"p3\",\"pos\":[0,2]},{\"id\":\"p4\",\"pos\":[10,2]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\"]}}",
    ],
    [("Body1", 240.0, 248.0, (6, 12, 8))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"circle\",\"c\":1,\"r\":10.0},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[-15,0]},{\"id\":\"p3\",\"pos\":[15,0]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\"]}}",
    ],
    [("Body1", 1065.90105421, 1396.955446, (14, 36, 24))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"arc\",\"c\":3,\"a\":2,\"b\":4},{\"id\":\"k3\",\"type\":\"line\",\"a\":4,\"b\":5}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[10,0]},{\"id\":\"p3\",\"pos\":[10,8]},{\"id\":\"p4\",\"pos\":[18,8]},{\"id\":\"p5\",\"pos\":[18,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\",\"k3\"]}}",
    ],
    [("Body1", 414.796447372, 577.06192983, (10, 24, 16))],
    "F2:top F2:start F2:wall:k3:end F2:wall:k1:left F2:wall:k2:left F2:wall:k3:left F2:wall:k1:right F2:wall:k1:start F2:wall:k2:right F2:wall:k3:right",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1},{\"id\":\"k5\",\"type\":\"line\",\"a\":5,\"b\":6}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]},{\"id\":\"p5\",\"pos\":[15,-5]},{\"id\":\"p6\",\"pos\":[15,25]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"indices\",\"indices\":[0]},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\",\"k3\",\"k4\",\"k5\"],\"outline\":true}}",
    ],
    [("Body1", 840.0, 1120.0, (10, 24, 16))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1},{\"id\":\"k5\",\"type\":\"circle\",\"c\":5,\"r\":4.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]},{\"id\":\"p5\",\"pos\":[15,10]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\",\"k3\",\"k4\",\"k5\"],\"outline\":true}}",
    ],
    [("Body1", 1200.0, 1600.0, (10, 24, 16))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"symmetric\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\",\"k3\",\"k4\"]}}",
    ],
    [("Body1", 2400.0, 2800.0, (10, 24, 16))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"distance2\":\"4\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\",\"k3\",\"k4\"]}}",
    ],
    [("Body1", 2000.0, 2400.0, (10, 24, 16))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"negative\",\"start_offset\":\"3\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\",\"k3\",\"k4\"]}}",
    ],
    [("Body1", 1200.0, 1600.0, (10, 24, 16))],
    "",
  )
}

///|
test "a thin wall along a spline or an ellipse" {
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"spline\",\"pts\":[1,2,3,4]}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[10,6]},{\"id\":\"p3\",\"pos\":[20,-4]},{\"id\":\"p4\",\"pos\":[30,3]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\"],\"whole_curves\":true}}",
    ],
    [("Body1", 471.353023395, 652.466772678, (6, 12, 8))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"ellipse\",\"c\":1,\"m\":2,\"r\":7.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[12,0]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"1\",\"curves\":[\"k1\"],\"whole_curves\":true}}",
    ],
    [("Body1", 364.364954852, 850.19336648, (4, 6, 4))],
    "F2:top F2:start F2:wall:k1:left F2:wall:k1:right",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"spline\",\"pts\":[1,2,3]},{\"id\":\"k2\",\"type\":\"line\",\"a\":3,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[10,6]},{\"id\":\"p3\",\"pos\":[20,0]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"1\",\"curves\":[\"k1\",\"k2\"],\"whole_curves\":true}}",
    ],
    [("Body1", 262.870744595, 613.310437, (8, 18, 12))],
    "",
  )
}

///|
test "a tapered thin wall keeps its thickness where its curves close" {
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"taper\":\"8\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\",\"k3\",\"k4\"]}}",
    ],
    [("Body1", 1240.47576039, 1666.15854602, (10, 24, 16))],
    "F2:top F2:start F2:wall:k1:left F2:wall:k2:left F2:wall:k3:left F2:wall:k4:left F2:wall:k1:right F2:wall:k2:right F2:wall:k3:right F2:wall:k4:right",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"circle\",\"c\":1,\"r\":8.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[5,5]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"taper\":\"8\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\"]}}",
    ],
    [("Body1", 634.975377365, 852.874103055, (4, 6, 4))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"arc\",\"c\":3,\"a\":2,\"b\":4},{\"id\":\"k3\",\"type\":\"line\",\"a\":4,\"b\":5},{\"id\":\"k4\",\"type\":\"arc\",\"c\":6,\"a\":5,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[20,0]},{\"id\":\"p3\",\"pos\":[20,5]},{\"id\":\"p4\",\"pos\":[20,10]},{\"id\":\"p5\",\"pos\":[0,10]},{\"id\":\"p6\",\"pos\":[0,5]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"negative\",\"taper\":\"-8\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\",\"k3\",\"k4\"],\"side\":\"outside\"}}",
    ],
    [("Body1", 900.599754241, 1209.65038172, (10, 24, 16))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,10]},{\"id\":\"p4\",\"pos\":[12,10]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"taper\":\"4\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\",\"k3\"]}}",
    ],
    [("Body1", 848.450164398, 1014.90364604, (10, 24, 16))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"circle\",\"c\":1,\"r\":10.0},{\"id\":\"k2\",\"type\":\"circle\",\"c\":2,\"r\":5.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"taper\":\"4\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\"]}}",
    ],
    [
      ("Body1", 769.799309088, 1028.27885024, (4, 6, 4)),
      ("Body2", 392.808190657, 524.703451776, (4, 6, 4)),
    ],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"circle\",\"c\":1,\"r\":10.0},{\"id\":\"k2\",\"type\":\"circle\",\"c\":1,\"r\":5.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"taper\":\"4\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\"]}}",
    ],
    [
      ("Body1", 769.799309088, 1028.27885024, (4, 6, 4)),
      ("Body2", 392.808190657, 524.703451776, (4, 6, 4)),
    ],
    "",
  )
}

///|
test "a thin wall cuts and joins, and later steps find it" {
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[-20.0,-20.0,-10.0],\"length\":\"80\",\"width\":\"60\",\"height\":\"20\",\"operation\":\"new_body\"}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":5},{\"id\":\"k5\",\"type\":\"line\",\"a\":5,\"b\":6},{\"id\":\"k6\",\"type\":\"line\",\"a\":6,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,10]},{\"id\":\"p4\",\"pos\":[12,10]},{\"id\":\"p5\",\"pos\":[12,25]},{\"id\":\"p6\",\"pos\":[0,25]}]}}",
      "{\"id\":3,\"name\":\"extrude3\",\"type\":\"extrude\",\"sketch\":2,\"profiles\":{\"type\":\"all\"},\"operation\":\"cut\",\"extent\":{\"distance\":\"30\",\"direction\":\"symmetric\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\",\"k3\",\"k4\",\"k5\",\"k6\"]}}",
    ],
    [
      ("Body1", 7480.0, 2788.0, (8, 18, 12)),
      ("Body1 (1)", 84120.0, 16372.0, (12, 30, 20)),
    ],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[-20.0,-20.0,-10.0],\"length\":\"80\",\"width\":\"60\",\"height\":\"20\",\"operation\":\"new_body\"}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":5},{\"id\":\"k5\",\"type\":\"line\",\"a\":5,\"b\":6},{\"id\":\"k6\",\"type\":\"line\",\"a\":6,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,10]},{\"id\":\"p4\",\"pos\":[12,10]},{\"id\":\"p5\",\"pos\":[12,25]},{\"id\":\"p6\",\"pos\":[0,25]}]}}",
      "{\"id\":3,\"name\":\"extrude3\",\"type\":\"extrude\",\"sketch\":2,\"profiles\":{\"type\":\"all\"},\"operation\":\"join\",\"extent\":{\"distance\":\"30\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\",\"k3\",\"k4\",\"k5\",\"k6\"]}}",
    ],
    [("Body1", 100400.0, 19600.0, (20, 48, 32))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[-20.0,-20.0,-10.0],\"length\":\"80\",\"width\":\"60\",\"height\":\"20\",\"operation\":\"new_body\"}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-15,-10]},{\"id\":\"p2\",\"pos\":[-15,20]}]}}",
      "{\"id\":3,\"name\":\"extrude3\",\"type\":\"extrude\",\"sketch\":2,\"profiles\":{\"type\":\"all\"},\"operation\":\"cut\",\"extent\":{\"distance\":\"30\",\"direction\":\"symmetric\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\"]}}",
      "{\"id\":4,\"name\":\"pattern4\",\"type\":\"pattern\",\"features\":[3],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[1.0,0.0,0.0],\"count1\":\"4\",\"spacing1\":\"8\"}}",
    ],
    [("Body1", 91200.0, 19840.0, (22, 60, 40))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\",\"k3\",\"k4\"]}}",
      "{\"id\":3,\"name\":\"fillet3\",\"type\":\"fillet\",\"edges\":[[31.0,21.0,3.0],[29.0,19.0,3.0]],\"radius\":\"0.6\"}",
    ],
    [("Body1", 1200.0, 1596.90973355, (12, 30, 20))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\",\"k3\",\"k4\"]}}",
      "{\"id\":3,\"name\":\"hole3\",\"type\":\"hole\",\"position\":[31.0,10.0,3.0],\"direction\":[-1.0,0.0,0.0],\"diameter\":\"2\",\"hole\":{\"type\":\"simple\"}}",
    ],
    [("Body1", 1187.43362939, 1612.56637061, (12, 30, 20))],
    "",
  )
  extrudes_give(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[-20.0,-20.0,-10.0],\"length\":\"80\",\"width\":\"60\",\"height\":\"20\",\"operation\":\"new_body\"}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"XY\",\"type\":\"origin\"},\"distance\":\"10\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":5}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,10]},{\"id\":\"p4\",\"pos\":[12,10]},{\"id\":\"p5\",\"pos\":[12,25]}]}}",
      "{\"id\":3,\"name\":\"extrude3\",\"type\":\"extrude\",\"sketch\":2,\"profiles\":{\"type\":\"all\"},\"operation\":\"join\",\"extent\":{\"distance\":\"10\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\",\"k3\",\"k4\"],\"side\":\"inside\"}}",
    ],
    [("Body1", 97420.0, 16660.0, (17, 42, 28))],
    "",
  )
}

///|
test "extrudes SolidCraft refuses are refused in its words" {
  extrude_refused(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"distance2\":\"-4\",\"taper\":\"8\",\"taper2\":\"3\"}}",
    ],
    "not supported yet: a taper on two sides whose ends lie on one side of the start",
  )
  extrude_refused(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"symmetric\",\"symmetric_offset\":true,\"taper\":\"8\",\"start_offset\":\"5\"}}",
    ],
    "not supported yet: a taper with symmetric offset",
  )
  extrude_refused(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"taper\":\"4\",\"taper2\":\"3\"}}",
    ],
    "`taper2` goes with `distance2` (the second side's taper)",
  )
  extrude_refused(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\",\"taper\":\"4\",\"distance2\":\"3\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\",\"k3\",\"k4\"]}}",
    ],
    "not supported yet: a taper on a thin extrude with two sides or symmetric",
  )
  extrude_refused(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"0\",\"curves\":[\"k1\",\"k2\",\"k3\",\"k4\"]}}",
    ],
    "the wall thickness must be positive",
  )
  extrude_refused(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k1\",\"k2\",\"k3\",\"k4\"],\"side\":\"two_sides\"}}",
    ],
    "a two-sided thin wall needs `thickness2`",
  )
  extrude_refused(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"2\",\"curves\":[\"k9\"]}}",
    ],
    "unknown curve `k9` of Sk1",
  )
  extrude_refused(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[30,0]},{\"id\":\"p3\",\"pos\":[30,20]},{\"id\":\"p4\",\"pos\":[0,20]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"2\",\"curves\":[]}}",
    ],
    "a thin extrude needs 1…1000 sketch curves",
  )
  extrude_refused(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"spline\",\"pts\":[1,2,3]}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[3,6]},{\"id\":\"p3\",\"pos\":[6,0]}]}}",
      "{\"id\":2,\"name\":\"extrude2\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\",\"extent\":{\"distance\":\"6\",\"direction\":\"positive\"},\"thin\":{\"thickness\":\"8\",\"curves\":[\"k1\"]}}",
    ],
    "thin wall: invalid value: the wall is thicker than the radius of a curve it follows",
  )
}

///|
test "a pattern of countersunk holes counts copies, not tools" {
  let model = @build.Model::open(
    design([
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"200\",\"width\":\"100\",\"height\":\"2\",\"operation\":\"new_body\",\"body_names\":[\"P\"]}",
      "{\"id\":5,\"name\":\"hole5\",\"type\":\"hole\",\"position\":[50.0,50.0,2.0],\"direction\":[0.0,0.0,-1.0],\"diameter\":\"4\",\"hole\":{\"type\":\"countersink\",\"cs_diameter\":\"9\",\"cs_angle\":\"90 deg\"}}",
      "{\"id\":6,\"name\":\"pattern6\",\"type\":\"pattern\",\"features\":[5],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[1.0,0.0,0.0],\"count1\":\"3\",\"spacing1\":\"40\"}}",
    ]),
  )
  for i in 0..<3 {
    made(model, i)
    assert_eq(reason(model, i), "")
  }
}
