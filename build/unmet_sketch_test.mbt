///|
/// SolidCraft 0.70.0 opens this design with the same warning and the same numbers.
test "a sketch whose values would turn it over is built with a warning" {
  let model = @build.Model::open(
    b"{\"features\":[{\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"points\":[{\"id\":\"origin\",\"pos\":[0,0],\"fixed\":true},{\"id\":\"p1\",\"pos\":[40,30],\"fixed\":false},{\"id\":\"p2\",\"pos\":[40,0],\"fixed\":false},{\"id\":\"p3\",\"pos\":[0,30],\"fixed\":false},{\"id\":\"p4\",\"pos\":[40,15],\"fixed\":false},{\"id\":\"p5\",\"pos\":[40,23],\"fixed\":false},{\"id\":\"p6\",\"pos\":[40,7],\"fixed\":false},{\"id\":\"p7\",\"pos\":[40,7],\"fixed\":false},{\"id\":\"p8\",\"pos\":[40,23],\"fixed\":false}],\"curves\":[{\"id\":\"l1\",\"type\":\"line\",\"a\":0,\"b\":2,\"construction\":false},{\"id\":\"l2\",\"type\":\"line\",\"a\":2,\"b\":7,\"construction\":false},{\"id\":\"l3\",\"type\":\"line\",\"a\":1,\"b\":3,\"construction\":false},{\"id\":\"l4\",\"type\":\"line\",\"a\":3,\"b\":0,\"construction\":false},{\"id\":\"c1\",\"type\":\"arc\",\"c\":4,\"a\":6,\"b\":5,\"construction\":false},{\"id\":\"l6\",\"type\":\"line\",\"a\":8,\"b\":1,\"construction\":false}],\"constraints\":[{\"id\":\"k1\",\"type\":\"horizontal\",\"l\":0},{\"id\":\"k2\",\"type\":\"vertical\",\"l\":1},{\"id\":\"k3\",\"type\":\"horizontal\",\"l\":2},{\"id\":\"k4\",\"type\":\"vertical\",\"l\":3},{\"id\":\"k5\",\"type\":\"length\",\"l\":0,\"value\":40,\"param\":\"d1\",\"text\":[0,-8]},{\"id\":\"k6\",\"type\":\"distance\",\"p\":2,\"q\":1,\"value\":30,\"param\":\"d2\",\"text\":[0,-8]},{\"id\":\"k7\",\"type\":\"point_on_curve\",\"p\":5,\"c\":5},{\"id\":\"k9\",\"type\":\"coincident\",\"p\":7,\"q\":6},{\"id\":\"k10\",\"type\":\"coincident\",\"p\":8,\"q\":5},{\"id\":\"k11\",\"type\":\"collinear\",\"a\":1,\"b\":5},{\"id\":\"k12\",\"type\":\"radius\",\"c\":4,\"value\":8,\"param\":\"d3\",\"text\":[20,5]}],\"counters\":{\"a\":1,\"c\":1,\"k\":12,\"l\":6,\"p\":8}},\"type\":\"sketch\",\"id\":1,\"name\":\"Sketch1\",\"suppressed\":false},{\"sketch\":1,\"profiles\":{\"type\":\"drawn_material\"},\"extent\":{\"convention\":\"total_distance\",\"direction\":\"positive\",\"distance\":\"10\"},\"operation\":\"new_body\",\"type\":\"extrude\",\"id\":2,\"name\":\"Extrude1\",\"suppressed\":false,\"param_names\":[\"d4\"],\"body_names\":[\"Body1\"]}],\"format\":\"solidcraft/95\",\"name\":\"trimrect\",\"next_component_color_index\":0,\"next_id\":3,\"params\":[{\"expr\":\"40\",\"model\":true,\"name\":\"d1\",\"unit\":\"mm\"},{\"expr\":\"30\",\"model\":true,\"name\":\"d2\",\"unit\":\"mm\"},{\"expr\":\"20\",\"model\":true,\"name\":\"d3\",\"unit\":\"mm\"}],\"units\":\"mm\"}",
  )
  let features = model.features()
  assert_true(features[0].reason() is None)
  assert_eq(features[0].notes, [
    "the new values would flip the sketch over (k6 would change orientation)",
  ])
  // What the app gives, to the digits it shows.
  let got = volume(body(model, "Body1"))
  assert_true((got - 18266.6527735).abs() < 1.0e-6)
}
