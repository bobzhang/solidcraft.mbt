// Ported from solidcore/crates/solidcore-forms/src/form_curves/sampling.rs; the circles by hand.

///|
test "a cubic whose middle lies on its chord is still followed in both lobes" {
  let curve : @brep.Curve = Spline(knots=[0, 0, 0, 0, 1, 1, 1, 1], points=[
    p(0, 0),
    p(0, 10),
    p(1, -10),
    p(1, 0),
  ])
  guard edge_points(curve, (0, 1), 0.001, 2048) is Some(path) else {
    fail("nothing")
  }
  assert_true(path.length() > 9)
  assert_true(path.any(p => p.y > 2.5) && path.any(p => p.y < -2.5))
  assert_true(edge_points(curve, (0, 1), 0.001, 9) is None)
}

///|
test "a part of a weighted line has its own ends" {
  let curve : @brep.Curve = RationalSpline(knots=[0, 0, 1, 1], homogeneous=[
    { x: 0, y: 0, z: 0, w: 1, },
    { x: 2, y: 0, z: 0, w: 2, },
  ])
  guard edge_points(curve, (0.25, 0.75), 0.001, 9) is Some(path) else {
    fail("nothing")
  }
  assert_eq(path.length(), 9)
  assert_true((path[0].x - 0.4).abs() < 1.0e-14)
  assert_true((path[8].x - 6.0 / 7.0).abs() < 1.0e-14)
}

///|
test "edges are followed as closely as a thousandth" {
  let frame : @brep.Frame = { origin: p(1, 2), x_axis: ex, y_axis: ey, }
  // Whole turns and parts of one, also over five quarters.
  for
    turn in [
      (0.0, @values.TAU),
      (-1.0, 0.5),
      (0.7, 0.7 + @values.TAU),
      (1.0, 1.5),
      (3.0, 9.1),
    ] {
    let circle : @brep.Curve = Circle(frame~, radius=20)
    guard edge_points(circle, turn, 0.001, 4096) is Some(path) else {
      fail("\{turn.0}")
    }
    for i, q in path {
      assert_true((q.dist(frame.origin) - 20.0).abs() < 1.0e-9)
      if i > 0 {
        let middle = (q + path[i - 1]).scale(0.5)
        assert_true(middle.dist(frame.origin) > 20.0 - 0.0011)
      }
    }
    let on = (angle : Double) => frame.origin + round_at(20, angle)
    assert_true(path[0].dist(on(turn.0)) < 1.0e-9)
    assert_true(path[path.length() - 1].dist(on(turn.1)) < 1.0e-9)
  }
  let line : @brep.Curve = Line(start=p(0, 0), end=p(1, 0))
  assert_true(
    edge_points(line, (0, 16), 0.001, 99) ==
    Some(Array::makei(9, i => p(2.0 * i.to_double(), 0))),
  )
  // A polyline is followed corner by corner.
  let bent : @brep.Curve = Polyline(points=[p(0, 0), p(1, 0), p(1, 1)])
  guard edge_points(bent, (0, 2), 0.001, 99) is Some(path) else {
    fail("nothing")
  }
  assert_true(path.any(q => q == p(1, 0)) && path.last() == Some(p(1, 1)))
}

///|
test "curves without an exact form are refused, and damaged ones" {
  let line : @brep.Curve = Line(start=p(0, 0), end=p(1, 0))
  let bad = [
    (line, (1.0, 0.0)),
    (line, (0.0, @double.not_a_number)),
    (Polyline(points=[p(0, 0)]), (0.0, 1.0)),
    (Spline(knots=[0, 1], points=[]), (0.0, 1.0)),
    (Spline(knots=[], points=[p(0, 0)]), (0.0, 1.0)),
    (Spline(knots=[0, 0, 1, 0], points=[p(0, 0), p(1, 0)]), (0.0, 0.5)),
    (Spline(knots=[0, 0, 1, 1], points=[p(0, 0), p(1, 0)]), (0.0, 1.5)),
    (
      SurfaceIntersection(
        surfaces=(
          Plane(origin=zero, u_axis=ex, v_axis=ey),
          Plane(origin=zero, u_axis=ey, v_axis=xyz(0, 0, 1)),
        ),
        leader=line,
        tolerance=0.001,
      ),
      (0.0, 1.0),
    ),
  ]
  for edge in bad {
    let (curve, interval) = edge
    assert_true(
      refused_with(
        () => ignore(edge_path([{ name: "e", pick: zero, curve, interval, }])),
        "could not bound pipe path sampling",
      ),
    )
  }
}

///|
test "three edges of a cube make a pipe that is named by them" {
  let to = (name : String, end : @values.Vec3) => {
    name,
    pick: end,
    curve: @brep.Curve::Line(start=zero, end~),
    interval: (0.0, 20.0),
  }
  let edges = [to("y", ey), to("x", ex), to("z", xyz(0, 0, 1))]
  let (cage, segments) = edge_path(edges).pipe(round(2))
  assert_true(segments.map(s => s.key) == ["1:x", "1:y", "1:z"])
  assert_true(cage.boundary_loops().is_empty())
  // As a Form it saves their names, and a longer edge gives the same names and another cage.
  let source : BodySource = { body: "Support", edges, }
  let form = pipe_edges(None, source, round(2))
  guard form.definition().pipe is Some(pipe) else { fail("a pipe") }
  assert_true(
    pipe.source ==
    Edges(body="Support", edges=edges.map(e => { name: e.name, pick: e.pick, })),
  )
  assert_true(source.segments(pipe).map(s => s.key) == segments.map(s => s.key))
  let longer = {
    ..source,
    edges: [edges[0], { ..edges[1], interval: (0.0, 30.0), }, edges[2]],
  }
  assert_true(longer.segments(pipe).map(s => s.key) == segments.map(s => s.key))
  assert_true(longer.cage(pipe).points.any(p => p.x > 29.9))
  assert_true(!source.cage(pipe).points.any(p => p.x > 21.0))
  assert_true(
    refused_with(
      () => ignore({ ..source, body: "Other", }.cage(pipe)),
      "isn't made from these edges",
    ),
  )
}

///|
/// The outline of a cube's top, from `form_extrude_refuses_what_is_not_one_closed_profile_and_takes_cad_edges`
/// in `crates/engine/src/cmd/forms_prototype/extrude.rs`.
test "the edges of a cube's top are extruded along the normal of their outline" {
  let corners = [p(0, 0), p(20, 0), p(20, 20), p(0, 20)].map(q => {
    q + xyz(0, 0, 20)
  })
  let edges : Array[BodyEdge] = Array::makei(4, i => {
    let (start, end) = (corners[i], corners[(i + 1) % 4])
    {
      name: "e\{i}",
      pick: (start + end).scale(0.5),
      curve: Line(start~, end~),
      interval: (0.0, 1.0),
    }
  })
  let settings = {
    ..@forms.ExtrudeSettings::new(),
    distance: 5,
    segments: 8,
    layers: 1,
  }
  let source : BodySource = { body: "Support", edges, }
  let form = extrude_edges(None, source, settings)
  let heights = form.definition().cage.points.map(p => p.z)
  assert_true(heights.all(z => z == 20.0 || (z - 20.0).abs() == 5.0))
  assert_true(heights.any(z => z != 20.0))
  assert_true(
    refused_with(
      () => {
        ignore(
          extrude_edges(
            None,
            { ..source, edges: edges[:3].to_owned(), },
            settings,
          ),
        )
      },
      "leave it open",
    ),
  )
}
