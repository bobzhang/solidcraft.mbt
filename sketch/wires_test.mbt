// What a path reads of 3D curves. The fit spline's cubics are Catmull-Rom's, worked out by hand.

///|
fn wire_of(fields : Json) -> @sketch.WireRecord raise {
  let json : Json = {
    "points": [],
    "curves": [],
    "constraints": [],
    "wires": [fields],
  }
  let read = @sketch.Sketch::from_json(json)
  guard! read.wires.get(0) is Some(wire)
  wire
}

///|
test "a 3D line is its points" {
  let wire = wire_of({
    "id": "w1",
    "pts": [[0, 0, 0], [1, 2, 3]],
    "fit": [[0, 0, 0], [1, 2, 3]],
    "space": "component",
  })
  assert_eq(
    wire.path(),
    Points([@values.vec3(0.0, 0.0, 0.0), @values.vec3(1.0, 2.0, 3.0)]),
  )
  assert_true(!wire.is_in_world())
  assert_eq(wire.shown_points().length(), 2)
  // one that doesn't say stands in the world
  assert_true(
    wire_of({ "id": "w1", "pts": [[0, 0, 0], [1, 0, 0]] }).is_in_world(),
  )
}

///|
test "a 3D spline through points is a cubic for each span" {
  let wire = wire_of({
    "id": "w1",
    "pts": [[0, 0, 0], [6, 0, 0], [6, 6, 0]],
    "fit": [[0, 0, 0], [6, 0, 0], [6, 6, 0]],
    "space": "world",
  })
  assert_true(wire.is_in_world())
  guard! wire.path() is Fit(spans~, points~)
  assert_eq(spans.length(), 2)
  assert_true(points.length() >= 3)
  let (a, _, c, d) = spans[0]
  assert_eq(a, @values.vec3(0.0, 0.0, 0.0))
  assert_eq(d, @values.vec3(6.0, 0.0, 0.0))
  // the middle point's direction is a sixth of the way between its neighbours
  assert_true((c.x - 5.0).abs() < 1.0e-12 && (c.y + 1.0).abs() < 1.0e-12)
  assert_eq(spans[1].0, d)
}
