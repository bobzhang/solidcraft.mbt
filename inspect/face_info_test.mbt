// Ported from crates/kernel-solidcore/src/face_debug_tests.rs.

///|
/// The faces of the design's one body: its shape and what is kept of each.
fn kept_faces(steps : Array[String]) -> Array[@inspect.FaceInfo] raise {
  let model = opened("\"features\":[\{steps.join(",")}]")
  guard model.bodies()[0].brep is Some(brep) else { fail("no shape") }
  assert_true(@inspect.FaceInfo::of(brep, brep.faces.length()) is None)
  assert_true(@inspect.FaceInfo::of(brep, -1) is None)
  Array::makei(brep.faces.length(), f => @inspect.FaceInfo::of(brep, f).unwrap())
}

///|
let kept_box : String = "{\"id\":1,\"name\":\"Box\",\"type\":\"box\",\"corner\":[0,0,0],\"length\":\"40\",\"width\":\"30\",\"height\":\"10\",\"operation\":\"new_body\",\"body_names\":[\"B\"]}"

///|
test "a box is six planes of four edges" {
  let faces = kept_faces([kept_box])
  assert_eq(faces.length(), 6)
  for f in faces {
    assert_true(f.kind is (Plane | PlaneThrough))
    assert_eq((f.loops, f.edges, f.seams, f.vertices), (1, 4, 0, 4))
    assert_eq(f.curves, [("line", 4)])
    assert_true(f.forward is Some(_) && f.blend is None && f.net is None)
    assert_true(f.tolerance is Some(t) && t >= 0.0 && t < 1.0e-3)
  }
  let areas = faces.map(f => (f.area.unwrap() * 1.0e6).round() / 1.0e6)
  areas.sort()
  assert_eq(areas, [300.0, 300.0, 400.0, 400.0, 1200.0, 1200.0])
}

///|
test "a cylinder is two planes and a wall along circles" {
  let faces = kept_faces([
    "{\"id\":1,\"name\":\"Rod\",\"type\":\"cylinder\",\"base\":[0,0,0],\"axis\":[0,0,1],\"radius\":\"5\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"B\"]}",
  ])
  let walls = faces.filter(f => f.kind is Cylinder)
  guard walls is [wall] else { fail("\{walls.length()} walls") }
  assert_true(wall.curves.any(c => c.0 == "circle" && c.1 >= 2))
  guard wall.shape is Some(Round(_, axis, radius)) else { fail("no radius") }
  assert_true((radius - 5.0).abs() < 1.0e-9 && axis.z.abs() > 1.0 - 1.0e-12)
  assert_true((wall.area.unwrap() - 376.9911184307752).abs() < 1.0e-6)
  for f in faces {
    // An analytic face kept with a NURBS form gives the net of that.
    assert_eq(f.nurbs_form, f.net is Some(_))
    if f.net is Some(net) {
      assert_eq(net.knots.0, net.points.0 + net.degree.0 + 1)
      assert_true(net.degree.0 >= 1 && net.degree.1 >= 1)
    }
  }
}

///|
test "a sphere and a torus have their own kinds" {
  let ball = kept_faces([
    "{\"id\":1,\"name\":\"Ball\",\"type\":\"sphere\",\"center\":[1,2,3],\"radius\":\"5\",\"operation\":\"new_body\",\"body_names\":[\"B\"]}",
  ])
  assert_true(ball.all(f => f.kind is Sphere))
  guard ball[0].shape is Some(Ball(center, radius)) else { fail("no centre") }
  assert_true((center - @values.vec3(1, 2, 3)).len() < 1.0e-9)
  assert_true((radius - 5.0).abs() < 1.0e-9)
  let ring = kept_faces([
    "{\"id\":1,\"name\":\"Ring\",\"type\":\"torus\",\"center\":[0,0,0],\"axis\":[0,0,1],\"major\":\"10\",\"minor\":\"2\",\"operation\":\"new_body\",\"body_names\":[\"B\"]}",
  ])
  assert_true(ring.all(f => f.kind is Torus))
}

///|
test "a rounded edge is a face of its own kind" {
  let faces = kept_faces([
    kept_box, "{\"id\":2,\"name\":\"Round\",\"type\":\"fillet\",\"edges\":[[20,0,10]],\"radius\":\"2\"}",
  ])
  assert_eq(faces.length(), 7)
  let rounds = faces.filter(f => !(f.kind is (Plane | PlaneThrough)))
  guard rounds is [round] else { fail("\{rounds.length()} rounds") }
  assert_eq(round.blend is Some(_), round.kind is Blend)
  assert_true(
    round.shape is Some(Round(_, _, radius)) && (radius - 2.0).abs() < 1.0e-6,
  )
}

///|
test "a rounded rim is a torus with its definition" {
  let faces = kept_faces([
    "{\"id\":1,\"name\":\"Rod\",\"type\":\"cylinder\",\"base\":[0,0,0],\"axis\":[0,0,1],\"radius\":\"5\",\"height\":\"12\",\"operation\":\"new_body\",\"body_names\":[\"B\"]}",
    "{\"id\":2,\"name\":\"Round\",\"type\":\"fillet\",\"edges\":[[5,0,12]],\"radius\":\"1\"}",
  ])
  let rounds = faces.filter(f => f.kind is Torus)
  guard rounds is [round] else { fail("\{rounds.length()} rounds") }
  assert_eq(round.blend, Some("exact_round"))
  guard round.shape is Some(Ring(center, axis, major, minor)) else {
    fail("no ring")
  }
  assert_true((center - @values.vec3(0, 0, 11)).len() < 1.0e-9)
  assert_true(axis.z.abs() > 1.0 - 1.0e-12)
  assert_true((major - 4.0).abs() < 1.0e-9 && (minor - 1.0).abs() < 1.0e-9)
}

///|
test "every coloured kind has its own colour" {
  let colors = @inspect.face_kinds.filter_map(k => k.color())
  assert_eq(colors.length(), @inspect.face_kinds.length() - 2)
  assert_eq(Set::from_array(colors).length(), colors.length())
}
