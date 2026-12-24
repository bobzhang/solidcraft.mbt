// A shell with Tangent Chain on opens every face joined smoothly to the picked one: what the web
// app 0.70.0 gave for the same designs.

///|
test "a chain round a plate with half round ends" {
  let model = @build.Model::open(
    @utf8.encode(
      "{\"format\": \"solidcraft/99\", \"name\": \"p073-slot-top+end-chain\", \"units\": \"mm\", \"next_id\": 5, \"params\": [], \"features\": [{\"type\": \"box\", \"length\": \"22.73\", \"width\": \"9.5\", \"height\": \"11.39\", \"corner\": [0, 0, 0], \"operation\": \"new_body\", \"id\": 1, \"suppressed\": false, \"name\": \"S1\"}, {\"type\": \"cylinder\", \"radius\": \"4.75\", \"height\": \"11.39\", \"base\": [0, 4.75, 0], \"axis\": [0, 0, 1], \"operation\": \"join\", \"id\": 2, \"suppressed\": false, \"name\": \"S2\"}, {\"type\": \"cylinder\", \"radius\": \"4.75\", \"height\": \"11.39\", \"base\": [22.73, 4.75, 0], \"axis\": [0, 0, 1], \"operation\": \"join\", \"id\": 3, \"suppressed\": false, \"name\": \"S3\"}, {\"type\": \"shell\", \"thickness\": \"0.97\", \"faces\": [[11.365, 4.75, 11.39], [27.48, 4.75, 5.695]], \"tangent_chain\": true, \"id\": 4, \"suppressed\": false, \"name\": \"S4\"}]}",
    ),
  )
  let made = model.own_bodies().filter_map(b => b.shape.brep)
  let want = [(278.212668719, 646.680310119)]
  assert_eq(made.length(), want.length())
  for i, b in made {
    let (v, s) = @boolean.measure(b)
    assert_true((v - want[i].0).abs() < 1.0e-8 * v)
    assert_true((s - want[i].1).abs() < 1.0e-7 * s)
  }
}

///|
test "a chain that parts the body in two" {
  let model = @build.Model::open(
    @utf8.encode(
      "{\"format\": \"solidcraft/99\", \"name\": \"p093-slot-side-chain\", \"units\": \"mm\", \"next_id\": 5, \"params\": [], \"features\": [{\"type\": \"box\", \"length\": \"20.3\", \"width\": \"10.36\", \"height\": \"12.08\", \"corner\": [0, 0, 0], \"operation\": \"new_body\", \"id\": 1, \"suppressed\": false, \"name\": \"S1\"}, {\"type\": \"cylinder\", \"radius\": \"5.18\", \"height\": \"12.08\", \"base\": [0, 5.18, 0], \"axis\": [0, 0, 1], \"operation\": \"join\", \"id\": 2, \"suppressed\": false, \"name\": \"S2\"}, {\"type\": \"cylinder\", \"radius\": \"5.18\", \"height\": \"12.08\", \"base\": [20.3, 5.18, 0], \"axis\": [0, 0, 1], \"operation\": \"join\", \"id\": 3, \"suppressed\": false, \"name\": \"S3\"}, {\"type\": \"shell\", \"thickness\": \"1.6\", \"faces\": [[10.15, 0, 6.04]], \"tangent_chain\": true, \"id\": 4, \"suppressed\": false, \"name\": \"S4\"}]}",
    ),
  )
  let made = model.own_bodies().filter_map(b => b.shape.brep)
  let want = [(471.367153149, 706.243976316), (471.367153149, 706.243940023)]
  assert_eq(made.length(), want.length())
  for i, b in made {
    let (v, s) = @boolean.measure(b)
    assert_true((v - want[i].0).abs() < 1.0e-8 * v)
    assert_true((s - want[i].1).abs() < 1.0e-7 * s)
  }
}
