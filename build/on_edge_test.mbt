// What starts on an edge: a hole on the mouth of another, and a face picked exactly on an edge.
// New in this port; the numbers are those of SolidCraft 0.70.0.

///|
fn on_edge_model(features : Array[String]) -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/95\",\"units\":\"mm\",\"next_id\":90,\"params\":[],\"features\":[\{features.join(",")}]}",
    ),
  )
}

///|
test "a hole beside the middle of a countersunk one starts at the face, not inside that one" {
  let model = on_edge_model([
    "{\"id\":1,\"name\":\"B1\",\"type\":\"box\",\"suppressed\":false,\"corner\":[0,0,0],\"length\":\"60\",\"width\":\"40\",\"height\":\"20\",\"operation\":\"new_body\"}",
    "{\"id\":2,\"name\":\"H2\",\"type\":\"hole\",\"suppressed\":false,\"position\":[20,15,20],\"direction\":[0,0,-1],\"diameter\":\"4\",\"hole\":{\"type\":\"countersink\",\"cs_diameter\":\"7.2\",\"cs_angle\":\"90\"},\"depth\":\"8\"}",
    "{\"id\":3,\"name\":\"H3\",\"type\":\"hole\",\"suppressed\":false,\"position\":[22,15,20],\"direction\":[0,0,-1],\"diameter\":\"4\",\"hole\":{\"type\":\"simple\"},\"depth\":\"8\"}",
  ])
  for f in model.features() {
    assert_eq(f.reason(), None)
  }
  guard model.bodies() is [{ brep: Some(brep), .. }] else {
    fail("not one body")
  }
  let m = @tess.measure(brep)
  assert_true((m.volume - 47823.44090440913).abs() < 1.0e-5)
  assert_true((m.area - 8926.094743430065).abs() < 1.0e-5)
}

///|
test "a face picked exactly on an edge is refused, whatever kind of edge" {
  let box = "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"suppressed\":false,\"corner\":[0,0,0],\"length\":\"60\",\"width\":\"40\",\"height\":\"24\",\"operation\":\"new_body\",\"body_names\":[\"A\"]}"
  let bore = "{\"id\":2,\"name\":\"cyl2\",\"type\":\"cylinder\",\"suppressed\":false,\"base\":[20,20,-1],\"axis\":[0,0,1],\"radius\":\"5\",\"height\":\"30\",\"operation\":\"cut\"}"
  for pick in [[60, 20, 24], [25, 20, 24]] {
    let model = on_edge_model([
      box,
      bore,
      "{\"id\":3,\"name\":\"offset3\",\"type\":\"offset_face\",\"suppressed\":false,\"body\":\"A\",\"faces\":[[\{pick[0]},\{pick[1]},\{pick[2]}]],\"distance\":\"1.5\"}",
    ])
    guard model.features()[2].reason() is Some(why) else { fail("built") }
    assert_true(why.contains("a face picked on an edge"))
  }
}
