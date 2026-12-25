///|
/// A body whose first face lies on this surface, whole but for its loops.
fn on_surface(surface : @brep.Surface) -> @brep.Brep {
  let body = graph([0.0, 2.0, 4.0, 6.0, 8.0], [], (0.0, 8.0))
  let faces = body.faces.copy()
  faces[0] = { ..faces[0], surface, nurbs: None, }
  { ..body, faces, }
}

///|
test "the net of a spline face, as its surface has it" {
  let body = graph([0.0, 2.0, 4.0, 6.0, 8.0], [(2, 1.0)], (0.0, 8.0))
  let net = @inspect.control_net(body, 0)
  assert_eq(net.degree, (3, 3))
  assert_eq((net.points.length(), net.points[0].length()), (7, 11))
  assert_eq(net.clamped, (true, true))
  assert_eq(net.domain, ((0.0, 8.0), (0.0, 8.0)))
  assert_true(net.weights is None && net.ties.is_empty())
  // Of a part of its surface it is still the whole net.
  let part = @inspect.control_net(
    graph([0.0, 2.0, 4.0, 6.0, 8.0], [(2, 1.0)], (1.0, 5.0)),
    0,
  )
  assert_true(part.trimmed)
  assert_eq(part.points.length(), 7)
}

///|
test "points that are one: a pole, and the seam of a closed net" {
  let p = @values.vec3
  let line = [0.0, 0.0, 1.0, 1.0]
  // Closed along v; its second row shrinks to a tip.
  let net = @inspect.control_net(
    on_surface(
      Spline(u_knots=line, v_knots=[0.0, 0.0, 1.0, 2.0, 3.0, 3.0], points=[
        [p(0, 0, 0), p(2, 0, 0), p(0, 2, 0), p(0, 0, 0)],
        [p(0, 0, 5), p(0, 0, 5), p(0, 0, 5), p(0, 0, 5)],
      ]),
    ),
    0,
  )
  assert_eq(net.degree, (1, 1))
  assert_eq(net.ties, [[(0, 0), (0, 3)], [(1, 0), (1, 1), (1, 2), (1, 3)]])
}

///|
test "weights are read beside the points they weigh" {
  let h = (x : Double, y : Double, w : Double) => @geom.HPoint::{
    x: x * w,
    y: y * w,
    z: 0.0,
    w,
  }
  let line = [0.0, 0.0, 1.0, 1.0]
  let net = @inspect.control_net(
    on_surface(
      RationalSpline(u_knots=line, v_knots=line, homogeneous=[
        [h(1.0, 2.0, 1.0), h(3.0, 2.0, 2.0)],
        [h(1.0, 4.0, 1.0), h(3.0, 4.0, 2.0)],
      ]),
    ),
    0,
  )
  assert_eq(net.weights, Some([[1.0, 2.0], [1.0, 2.0]]))
  assert_eq(net.points[1][1], @values.vec3(3.0, 4.0, 0.0))
}

///|
test "a face on no spline surface has no net" {
  let model = holed([])
  guard model.bodies()[0].brep is Some(body) else { fail("no plate") }
  for face in [0, 99] {
    let net = Some(@inspect.control_net(body, face)) catch { _ => None }
    assert_true(net is None)
  }
}
