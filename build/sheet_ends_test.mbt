// New in this port: a sheet's end edges are its own walls'. The walls of an open chain are swept
// here as the sides of a solid; a wall that only closes the solid once left its rounding in the
// edge at the sheet's end, and a pick on the corner there took the neighbouring edge.

///|
test "a pick on the corner of a spline wall takes the edge the application takes" {
  let base = [
    "{\"id\":1,\"name\":\"S1\",\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\"x_dir\":[1,0,0],\"y_dir\":[0,0,1]}},\"sketch\":{\"points\":[{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[13.524,4.68]},{\"id\":\"p3\",\"pos\":[29.302,2.808]},{\"id\":\"p4\",\"pos\":[45.08,0]}],\"curves\":[{\"id\":\"c1\",\"type\":\"spline\",\"degree\":3,\"pts\":[0,1,2,3]}],\"constraints\":[]}}",
    "{\"id\":2,\"name\":\"S2\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"c1\"],\"extent\":{\"convention\":\"total_distance\",\"direction\":\"positive\",\"distance\":\"21\"},\"body_names\":[\"Base\"]}",
    "{\"id\":3,\"name\":\"S3\",\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[1.07,-50.57,10.98],\"x_dir\":[0.9561001369519866,0.22393744248147113,-0.18900939123559504],\"y_dir\":[0.18402897565100498,0.04310320285190013,0.9819752797421888]}},\"sketch\":{\"points\":[{\"id\":\"p1\",\"pos\":[22.61792375528753,127.54029522613067]},{\"id\":\"p2\",\"pos\":[0,0]},{\"id\":\"p3\",\"pos\":[45.23584751057506,0]}],\"curves\":[{\"id\":\"c1\",\"type\":\"arc\",\"c\":0,\"a\":1,\"b\":2}],\"constraints\":[]}}",
    network(
      4,
      [
        "{\"sketch\":3,\"curves\":[\"c1\"]}",
        some_edges(
          "Base",
          "[0,-21,0]",
          more=",\"continuity\":\"g1\",\"strength\":\"1/2\"",
        ),
      ],
      [],
    ),
  ]
  let model = @build.Model::open(design(base))
  // SolidCraft 0.70.0 measures 1020.96685026 for this surface.
  about(net_area(model), 1020.96685026, 1.0e-9)
  guard body(model, "Base").shape.brep is Some(wall) else { fail("no wall") }
  // Every edge across the spline's wall is a line of its own, none a closing wall's.
  for e in wall.edges {
    guard e.curve is Spline(points~, ..) else { fail("not the wall's own") }
    for p in points {
      if points.length() == 2 {
        assert_true(p.y == 0.0 || p.y == -21.0)
      }
    }
  }
}

///|
test "a face to offset is picked near it or not at all" {
  let wall = "{\"id\":2,\"name\":\"S2\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"l1\"],\"extent\":{\"convention\":\"total_distance\",\"direction\":\"positive\",\"distance\":\"10\"},\"body_names\":[\"Sheet\"]}"
  let offset = (y : Double) => {
    @build.Model::open(
      design([
        drawn_on(1, "0,0,0", "1,0,0", "0,1,0", [(0.0, 0.0, 20.0, 0.0)]),
        wall,
        "{\"id\":3,\"name\":\"Moved3\",\"type\":\"surface_offset\",\"body\":\"Sheet\",\"faces\":[[10,\{y},5]],\"distance\":\"2\",\"body_names\":[\"Moved\"]}",
      ]),
    )
  }
  // The wall is 22.4 across: a pick may lie a twentieth of that off it.
  made(offset(1.0), 2)
  assert_eq(
    offset(1.5).features()[2].reason().unwrap_or(""),
    "Offset: no face of Sheet at [10, 1.5, 5]",
  )
}
