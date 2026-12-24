// Construction planes, axes and points, a move about an edge, and sketches whose bodies are
// not as they were saved. The places are worked out by hand.

///|
fn on_face(name : String, at : String) -> String {
  "{\"type\":\"face\",\"name\":\"\{name}\",\"at\":[\{at}]}"
}

///|
fn on_edge(name : String, at : String) -> String {
  "{\"type\":\"edge\",\"name\":\"\{name}\",\"at\":[\{at}]}"
}

///|
fn plane_step(id : Int32, plane : String) -> String {
  "{\"id\":\{id},\"name\":\"Plane\{id}\",\"type\":\"construction_plane\",\"plane\":\{plane}}"
}

///|
fn plane_of(model : @build.Model, i : Int32) -> @values.Plane raise {
  match model.features()[i].outcome {
    Sketch(plane~, ..) => plane
    _ => fail("step \{i}: \{model.features()[i].reason().unwrap_or("")}")
  }
}

///|
/// Three numbers of a plane or point, to nine places.
fn round9(v : (Double, Double, Double)) -> (Double, Double, Double) {
  let r = (x : Double) => (x * 1.0e9).round() / 1.0e9 + 0.0
  (r(v.0), r(v.1), r(v.2))
}

///|
fn normal(p : @values.Plane) -> @values.Vec3 {
  let (a, b) = (p.x, p.y)
  @values.vec3(
    a.y * b.z - a.z * b.y,
    a.z * b.x - a.x * b.z,
    a.x * b.y - a.y * b.x,
  )
}

///|
fn height(p : @values.Plane, q : (Double, Double, Double)) -> Double {
  let n = normal(p)
  (q.0 - p.origin.x) * n.x + (q.1 - p.origin.y) * n.y + (q.2 - p.origin.z) * n.z
}

///|
fn seat(plane : @values.Plane) -> Array[(Double, Double, Double)] {
  let n = normal(plane)
  [plane.origin, plane.x, n].map(v => round9((v.x, v.y, v.z)))
}

///|
test "planes are laid out on faces, corners and axes" {
  let xz = "{\"type\":\"origin\",\"name\":\"XZ\"}"
  let origin = "{\"type\":\"plane\",\"plane\":\{xz}}"
  let corner = (a : String, b : String, at : String) => {
    "{\"type\":\"vertex\",\"at\":[\{at}],\"edges\":[\"F1:\{a}|F1:+z\",\"F1:\{b}|F1:+z\"]}"
  }
  let model = @build.Model::open(
    design([
      box(1, "10,0,0", "40 30 20", "new_body"),
      // Half way between two walls, in the world plane's frame.
      plane_step(
        2,
        "{\"type\":\"midplane\",\"a\":\{on_face("F1:-x", "10,5,5")},\"b\":\{on_face("F1:+x", "50,5,5")}}",
      ),
      // Halving the angle of a wall and the top.
      plane_step(
        3,
        "{\"type\":\"midplane\",\"a\":\{on_face("F1:+x", "50,5,5")},\"b\":\{on_face("F1:+z", "20,5,20")}}",
      ),
      // A quarter turn about the world's x.
      plane_step(
        4,
        "{\"type\":\"at_angle\",\"base\":\{xz},\"axis_origin\":[\"0\",\"0\",\"0\"],\"axis_dir\":[1,0,0],\"angle\":\"90 deg\"}",
      ),
      // Through an edge of the box, an eighth of a turn from the front plane.
      plane_step(
        5,
        "{\"type\":\"at_angle\",\"base\":\{xz},\"axis_origin\":[0,0,0],\"axis_dir\":[1,0,0],\"through_axis\":true,\"angle\":\"45 deg\",\"line\":\{on_edge("F1:+y|F1:+z", "30,30,20")}}",
      ),
      plane_step(
        6,
        "{\"type\":\"three_points\",\"a\":\{corner("-x", "-y", "10,0,20")},\"b\":\{corner("+x", "-y", "50,0,20")},\"c\":{\"type\":\"point\",\"p\":[10,30,0]}}",
      ),
      plane_step(
        7,
        "{\"type\":\"through_point\",\"base\":\{xz},\"point\":\{corner("+x", "+y", "50,30,20")}}",
      ),
      plane_step(
        8,
        "{\"type\":\"midplane\",\"a\":\{origin},\"b\":\{on_face("F1:+y", "20,30,5")}}",
      ),
      "{\"id\":9,\"name\":\"Axis\",\"type\":\"construction_axis\",\"def\":{\"type\":\"two_points\",\"a\":{\"type\":\"origin\"},\"b\":\{corner("-x", "-y", "10,0,20")}}}",
      plane_step(
        10, "{\"type\":\"square_to_line\",\"line\":{\"type\":\"axis\",\"feature\":9},\"point\":{\"type\":\"origin\"}}",
      ),
    ]),
  )
  let r = 0.5.sqrt()
  let near9 = (v : (Double, Double, Double)) => round9(v)
  let mid = plane_of(model, 1)
  assert_eq(
    round9((mid.origin.x, mid.origin.y, mid.origin.z)),
    (30.0, 0.0, 0.0),
  )
  assert_eq(normal(mid).x.abs(), 1.0)
  let half = plane_of(model, 2)
  // The walls look apart, so the bisector lies along the corner's outside.
  let n = normal(half)
  assert_eq(round9((n.x, n.y, n.z)), near9((r, 0.0, -r)))
  assert_eq(half.origin.x - half.origin.z, 30.0)
  // The front plane looks to +y: turned a quarter about +x it looks to +z.
  assert_eq(seat(plane_of(model, 3))[2], (0.0, 0.0, 1.0))
  let through = plane_of(model, 4)
  let n = normal(through)
  assert_eq(round9((n.x, n.y, n.z)), near9((0.0, r, r)))
  // It holds the edge.
  near(height(through, (10.0, 30.0, 20.0)) + 1.0, 1.0)
  assert_eq(seat(plane_of(model, 5))[:2].to_owned(), [
    (10.0, 0.0, 20.0),
    (1.0, 0.0, 0.0),
  ])
  let at = plane_of(model, 6).origin
  assert_eq((at.x, at.y, at.z), (0.0, 30.0, 0.0))
  let at = plane_of(model, 7).origin
  assert_eq((at.x, at.y, at.z), (0.0, 15.0, 0.0))
  made(model, 8)
  let n = normal(plane_of(model, 9))
  assert_eq(
    round9((n.x, n.y, n.z)),
    near9((10.0 / 500.0.sqrt(), 0.0, 20.0 / 500.0.sqrt())),
  )
}

///|
test "constructions that can't be are refused, and doubtful ones not guessed" {
  let model = @build.Model::open(
    design([
      box(1, "0,0,0", "40 30 20", "new_body"),
      plane_step(
        2, "{\"type\":\"three_points\",\"a\":{\"type\":\"origin\"},\"b\":{\"type\":\"point\",\"p\":[1,0,0]},\"c\":{\"type\":\"point\",\"p\":[2,0,0]}}",
      ),
      plane_step(
        3,
        "{\"type\":\"midplane\",\"a\":\{on_face("F1:-w", "10,5,5")},\"b\":\{on_face("F1:+x", "50,5,5")}}",
      ),
      plane_step(
        4,
        "{\"type\":\"two_edges\",\"a\":\{on_edge("F1:+y|F1:+z", "20,30,20")},\"b\":\{on_edge("F1:-y|F1:+z", "20,0,20")}}",
      ),
      // Which way the edges run beside a round and a boss is the original's own affair: the plane
      // stands, but nothing is drawn on it.
      step_of(
        5, "cylinder", "\"base\":[20,15,20],\"axis\":[0,0,1],\"radius\":\"5\",\"height\":\"5\",\"operation\":\"join\"",
      ),
      step_of(
        6, "fillet", "\"edges\":[[0,0,10]],\"edge_names\":[\"F1:-x|F1:-y\"],\"radius\":\"5\",\"overflow\":\"keep_edges\",\"turn\":\"auto\"",
      ),
      plane_step(
        7,
        "{\"type\":\"two_edges\",\"a\":\{on_edge("F1:+y|F1:+z", "20,30,20")},\"b\":\{on_edge("F1:-y|F1:+z", "20,0,20")}}",
      ),
      step_of(
        8, "sketch", "\"plane\":{\"type\":\"construction\",\"feature\":7},\"sketch\":{\"constraints\":[],\"counters\":{},\"points\":[],\"curves\":[]}",
      ),
    ]),
  )
  let why = (i : Int32) => model.features()[i].reason().unwrap_or("")
  assert_eq(why(1), "the three points are on one line")
  assert_eq(
    why(2),
    "Plane3: the reference `F1:-w` no longer exists as it was picked; reselect it",
  )
  assert_eq([3, 4, 5, 6].map(why), ["", "", "", ""])
  assert_true(why(7).contains("which way an edge runs"))
  // None of them touches the box.
  assert_eq(model.bodies().map(b => b.not_final), [None])
}

///|
test "a move turns about its edge, and takes along what is built on the body" {
  let hinge = on_edge("F1:-x|F1:-z", "0,15,0")
  let move_ = (id : Int32, more : String) => {
    "{\"id\":\{id},\"name\":\"Move\{id}\",\"type\":\"move\",\"bodies\":[\"Body1\"],\"translate\":[\"0\",\"0\",\"0\"],\{more}}"
  }
  let model = @build.Model::open(
    design([
      box(1, "0,0,0", "40 30 20", "new_body"),
      "{\"id\":2,\"name\":\"Mark\",\"type\":\"construction_point\",\"def\":{\"type\":\"at\",\"point\":{\"type\":\"vertex\",\"at\":[40,0,0],\"edges\":[\"F1:+x|F1:-z\",\"F1:-y|F1:-z\"]}}}",
      move_(
        3,
        "\"angle\":\"-90 deg\",\"rotate_axis\":[0,1,0],\"origin\":[0,0,0],\"rotate_about\":\{hinge}",
      ),
      plane_step(
        4, "{\"type\":\"through_point\",\"base\":{\"type\":\"origin\",\"name\":\"XY\"},\"point\":{\"type\":\"construct_point\",\"feature\":2}}",
      ),
      // The saved axis looks the other way, and so does the turn.
      move_(
        5,
        "\"angle\":\"90 deg\",\"rotate_axis\":[0,-1,0],\"origin\":[0,0,0],\"rotate_about\":\{hinge}",
      ),
      // An edge that is gone: about the saved line.
      move_(
        6,
        "\"angle\":\"180 deg\",\"rotate_axis\":[0,0,1],\"origin\":[0,0,0],\"rotate_about\":\{on_edge("F1:-x|F1:-q", "20,15,50")}",
      ),
    ]),
  )
  for i in [2, 4, 5] {
    made(model, i)
  }
  // A turn of -90 about +y takes +x to +z, and the point on the box goes with it.
  assert_eq(plane_of(model, 3).origin.z.round(), 40.0)
  let reach = (n : Int32) => {
    model.set_marker(n)
    let points = body(model, "Body1").shape.brep.unwrap().vertices
    points.fold(init=(0.0, 0.0), (m, v) => {
      (
        if v.point.x < m.0 {
          v.point.x
        } else {
          m.0
        },
        if v.point.z > m.1 {
          v.point.z
        } else {
          m.1
        },
      )
    })
  }
  let (x, z) = reach(3)
  near(x, -20.0)
  near(z, 40.0)
  let (x, z) = reach(5)
  near(x, -40.0)
  near(z + 1.0, 1.0)
  let (x, _) = reach(6)
  near(x + 1.0, 1.0)
  assert_true(
    model.features()[5].notes[0].has_prefix(
      "the edge this turn was picked on was not found",
    ),
  )
}
