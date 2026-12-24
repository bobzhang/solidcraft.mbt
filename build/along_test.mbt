// Points part of the way along edges and sketch curves: where the web app 0.70.0 put them.

///|
/// Where a plane through the point `t` of the way along `path` stands, on each axis.
fn stands(
  steps : Array[String],
  path : String,
  t : String,
) -> (Double, Double, Double) raise {
  let through = (id : Int32, name : String) => {
    plane_step(
      id,
      "{\"type\":\"through_point\",\"base\":{\"type\":\"origin\",\"name\":\"\{name}\"},\"point\":{\"type\":\"construct_point\",\"feature\":50}}",
    )
  }
  let n = steps.length()
  let model = @build.Model::open(
    design(
      [
        ..steps,
        "{\"id\":50,\"name\":\"P\",\"type\":\"construction_point\",\"def\":{\"type\":\"along_path\",\"path\":\{path},\"t\":\"\{t}\"}}",
        through(51, "YZ"),
        through(52, "XZ"),
        through(53, "XY"),
      ],
    ),
  )
  round9(
    (
      plane_of(model, n + 1).origin.x,
      plane_of(model, n + 2).origin.y,
      plane_of(model, n + 3).origin.z,
    ),
  )
}

///|
test "points along edges" {
  let block = box(1, "0,0,0", "10 7 5", "new_body")
  let at = (edge : String, near : String) => {
    stands([block], on_edge(edge, near), "0.25")
  }
  // Round the block one way, and up.
  assert_eq(at("F1:-y|F1:-z", "5,0,0"), (2.5, 0.0, 0.0))
  assert_eq(at("F1:+y|F1:+z", "5,7,5"), (7.5, 7.0, 5.0))
  assert_eq(at("F1:+x|F1:-z", "10,3.5,0"), (10.0, 1.75, 0.0))
  assert_eq(at("F1:-x|F1:-z", "0,3.5,0"), (0.0, 5.25, 0.0))
  assert_eq(at("F1:+x|F1:+y", "10,7,2.5"), (10.0, 7.0, 1.25))
  // The seam of a cylinder, and its top from there on.
  let cylinder = "{\"id\":1,\"name\":\"Cylinder1\",\"type\":\"cylinder\",\"operation\":\"new_body\",\"base\":[0,0,0],\"axis\":[0,0,1],\"radius\":\"10\",\"height\":\"8\"}"
  let (x, y, z) = stands(
    [cylinder],
    on_edge("F1:side", "8.179,5.754,4"),
    "0.25",
  )
  assert_true((x - 8.178681931579774).abs() < 1.0e-8)
  assert_true((y - 5.75405612260174).abs() < 1.0e-8)
  assert_eq(z, 2.0)
  let (x, y, z) = stands(
    [cylinder],
    on_edge("F1:side|F1:top", "-8,6,8"),
    "0.25",
  )
  assert_true((x + 5.75405612260174).abs() < 1.0e-8)
  assert_true((y - 8.178681931579774).abs() < 1.0e-8)
  assert_eq(z, 8.0)
}

///|
test "points along sketch curves" {
  let line = outline(1, "XY", [(-5.0, -3.5), (5.0, -3.5), (5.0, 3.5)])
  let of_curve = (id : String) => {
    "{\"type\":\"sketch_curve\",\"sketch\":1,\"curve\":\"\{id}\"}"
  }
  assert_eq(stands([line], of_curve("l1"), "0.25"), (-2.5, -3.5, 0.0))
  let circle = leaning_circle(10.0)
  assert_eq(stands([circle], of_curve("c1"), "0.25"), (0.0, 10.0, 0.0))
}
