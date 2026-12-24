// Hollowed rods swept along a path with sharp bends, whose legs are ruled from one mitre to the
// next, and a tray whose pocket stands free of its walls. The web app 0.70.0 gave the numbers with
// an area; the others are the closed form of the original's tests/bent_rod_saved.rs (the app
// gives those up: "is not certified").

///|
test "the bent rod of the original" {
  let model = @build.Model::open(
    @utf8.encode(
      "{\"features\": [{\"id\": 1, \"name\": \"Round\", \"plane\": {\"name\": \"XY\", \"type\": \"origin\"}, \"sketch\": {\"constraints\": [{\"id\": \"k1\", \"p\": 0, \"q\": 1, \"type\": \"coincident\"}], \"counters\": {\"c\": 1, \"k\": 1}, \"curves\": [{\"c\": 1, \"construction\": false, \"id\": \"c1\", \"r\": 5.0, \"type\": \"circle\"}], \"points\": [{\"fixed\": true, \"id\": \"origin\", \"pos\": [0.0, 0.0]}, {\"fixed\": false, \"id\": \"c1.center\", \"pos\": [0.0, 0.0]}]}, \"suppressed\": false, \"type\": \"sketch\"}, {\"id\": 2, \"name\": \"Bent\", \"plane\": {\"name\": \"XY\", \"type\": \"origin\"}, \"sketch\": {\"constraints\": [], \"counters\": {\"k\": 2, \"w\": 3}, \"curves\": [], \"points\": [{\"fixed\": true, \"id\": \"origin\", \"pos\": [0.0, 0.0]}], \"view\": {\"three_d\": true}, \"wire_constraints\": [{\"a\": {\"index\": 1, \"wire\": \"w1\"}, \"b\": {\"index\": 0, \"wire\": \"w2\"}, \"id\": \"k1\", \"type\": \"coincident\"}, {\"a\": {\"index\": 1, \"wire\": \"w2\"}, \"b\": {\"index\": 0, \"wire\": \"w3\"}, \"id\": \"k2\", \"type\": \"coincident\"}], \"wires\": [{\"fit\": [[0.0, 0.0, 0.0], [0.0, 0.0, -30.0]], \"id\": \"w1\", \"pts\": [[0.0, 0.0, 0.0], [0.0, 0.0, -30.0]], \"space\": \"component\"}, {\"fit\": [[0.0, 0.0, -30.0], [25.0, 0.0, -30.0]], \"id\": \"w2\", \"pts\": [[0.0, 0.0, -30.0], [25.0, 0.0, -30.0]], \"space\": \"component\"}, {\"fit\": [[25.0, 0.0, -30.0], [25.0, 20.0, -30.0]], \"id\": \"w3\", \"pts\": [[25.0, 0.0, -30.0], [25.0, 20.0, -30.0]], \"space\": \"component\"}], \"wires_joined\": true}, \"suppressed\": false, \"type\": \"sketch\"}, {\"body_names\": [\"Rod\"], \"id\": 3, \"name\": \"Sweep1\", \"operation\": \"new_body\", \"path\": [\"w1\", \"w2\", \"w3\"], \"path_sketch\": 2, \"profiles\": {\"type\": \"all\"}, \"requested_body_names\": [\"Rod\"], \"sketch\": 1, \"suppressed\": false, \"type\": \"sweep\", \"whole_curves\": true}, {\"face_names\": [\"F3:start\"], \"faces\": [[0.0, 0.0, 0.0]], \"id\": 4, \"name\": \"Shell1\", \"param_names\": [\"d1\"], \"suppressed\": false, \"thickness\": \"1\", \"type\": \"shell\"}], \"format\": \"solidcraft/98\", \"name\": \"shelled-bent-rod-0.69.0\", \"next_component_color_index\": 0, \"next_id\": 5, \"params\": [], \"units\": \"mm\"}",
    ),
  )
  let made = model.own_bodies().filter_map(b => b.shape.brep)
  let want = [(2170.840523630547, 0.0)]
  assert_eq(made.length(), want.length())
  for i, b in made {
    let (v, s) = @dress.measure(b)
    assert_true((v - want[i].0).abs() < 1.0e-9 * v)
    assert_true(want[i].1 == 0.0 || (s - want[i].1).abs() < 1.0e-7 * s)
  }
}

///|
test "three legs opened at the start" {
  let model = @build.Model::open(
    @utf8.encode(
      "{\"format\": \"solidcraft/99\", \"name\": \"p074-n3-1\", \"units\": \"mm\", \"next_id\": 5, \"params\": [], \"features\": [{\"type\": \"sketch\", \"plane\": {\"name\": \"XY\", \"type\": \"origin\"}, \"sketch\": {\"constraints\": [{\"id\": \"k1\", \"p\": 0, \"q\": 1, \"type\": \"coincident\"}], \"counters\": {\"c\": 1, \"k\": 1}, \"curves\": [{\"c\": 1, \"construction\": false, \"id\": \"c1\", \"r\": 2.0, \"type\": \"circle\"}], \"points\": [{\"fixed\": true, \"id\": \"origin\", \"pos\": [0.0, 0.0]}, {\"fixed\": false, \"id\": \"c1.center\", \"pos\": [0.0, 0.0]}]}, \"id\": 1, \"suppressed\": false, \"name\": \"S1\"}, {\"type\": \"sketch\", \"plane\": {\"name\": \"XY\", \"type\": \"origin\"}, \"sketch\": {\"constraints\": [], \"counters\": {\"k\": 2, \"w\": 3}, \"curves\": [], \"points\": [{\"fixed\": true, \"id\": \"origin\", \"pos\": [0.0, 0.0]}], \"view\": {\"three_d\": true}, \"wire_constraints\": [{\"a\": {\"index\": 1, \"wire\": \"w1\"}, \"b\": {\"index\": 0, \"wire\": \"w2\"}, \"id\": \"k1\", \"type\": \"coincident\"}, {\"a\": {\"index\": 1, \"wire\": \"w2\"}, \"b\": {\"index\": 0, \"wire\": \"w3\"}, \"id\": \"k2\", \"type\": \"coincident\"}], \"wires\": [{\"fit\": [[0.0, 0.0, 0.0], [0.0, 0.0, -15.0]], \"pts\": [[0.0, 0.0, 0.0], [0.0, 0.0, -15.0]], \"id\": \"w1\", \"space\": \"component\"}, {\"fit\": [[0.0, 0.0, -15.0], [0.0, -13.0, -15.0]], \"pts\": [[0.0, 0.0, -15.0], [0.0, -13.0, -15.0]], \"id\": \"w2\", \"space\": \"component\"}, {\"fit\": [[0.0, -13.0, -15.0], [0.0, -13.0, -28.0]], \"pts\": [[0.0, -13.0, -15.0], [0.0, -13.0, -28.0]], \"id\": \"w3\", \"space\": \"component\"}], \"wires_joined\": true}, \"id\": 2, \"suppressed\": false, \"name\": \"S2\"}, {\"type\": \"sweep\", \"body_names\": [\"Body1\"], \"operation\": \"new_body\", \"path\": [\"w1\", \"w2\", \"w3\"], \"path_sketch\": 2, \"profiles\": {\"type\": \"all\"}, \"sketch\": 1, \"whole_curves\": true, \"id\": 3, \"suppressed\": false, \"name\": \"S3\"}, {\"type\": \"shell\", \"thickness\": \"0.2\", \"faces\": [[0.0, 0.0, 0.0]], \"id\": 4, \"suppressed\": false, \"name\": \"S4\"}]}",
    ),
  )
  let made = model.own_bodies().filter_map(b => b.shape.brep)
  let want = [(99.9277791254, 1001.79106538)]
  assert_eq(made.length(), want.length())
  for i, b in made {
    let (v, s) = @dress.measure(b)
    assert_true((v - want[i].0).abs() < 1.0e-9 * v)
    assert_true(want[i].1 == 0.0 || (s - want[i].1).abs() < 1.0e-7 * s)
  }
}

///|
test "two legs hollowed" {
  let model = @build.Model::open(
    @utf8.encode(
      "{\"format\": \"solidcraft/99\", \"name\": \"p085-n2-0\", \"units\": \"mm\", \"next_id\": 5, \"params\": [], \"features\": [{\"type\": \"sketch\", \"plane\": {\"name\": \"XY\", \"type\": \"origin\"}, \"sketch\": {\"constraints\": [{\"id\": \"k1\", \"p\": 0, \"q\": 1, \"type\": \"coincident\"}], \"counters\": {\"c\": 1, \"k\": 1}, \"curves\": [{\"c\": 1, \"construction\": false, \"id\": \"c1\", \"r\": 3.0, \"type\": \"circle\"}], \"points\": [{\"fixed\": true, \"id\": \"origin\", \"pos\": [0.0, 0.0]}, {\"fixed\": false, \"id\": \"c1.center\", \"pos\": [0.0, 0.0]}]}, \"id\": 1, \"suppressed\": false, \"name\": \"S1\"}, {\"type\": \"sketch\", \"plane\": {\"name\": \"XY\", \"type\": \"origin\"}, \"sketch\": {\"constraints\": [], \"counters\": {\"k\": 1, \"w\": 2}, \"curves\": [], \"points\": [{\"fixed\": true, \"id\": \"origin\", \"pos\": [0.0, 0.0]}], \"view\": {\"three_d\": true}, \"wire_constraints\": [{\"a\": {\"index\": 1, \"wire\": \"w1\"}, \"b\": {\"index\": 0, \"wire\": \"w2\"}, \"id\": \"k1\", \"type\": \"coincident\"}], \"wires\": [{\"fit\": [[0.0, 0.0, 0.0], [0.0, 0.0, -15.0]], \"pts\": [[0.0, 0.0, 0.0], [0.0, 0.0, -15.0]], \"id\": \"w1\", \"space\": \"component\"}, {\"fit\": [[0.0, 0.0, -15.0], [13.104397, 7.192508, -26.727857]], \"pts\": [[0.0, 0.0, -15.0], [13.104397, 7.192508, -26.727857]], \"id\": \"w2\", \"space\": \"component\"}], \"wires_joined\": true}, \"id\": 2, \"suppressed\": false, \"name\": \"S2\"}, {\"type\": \"sweep\", \"body_names\": [\"Body1\"], \"operation\": \"new_body\", \"path\": [\"w1\", \"w2\"], \"path_sketch\": 2, \"profiles\": {\"type\": \"all\"}, \"sketch\": 1, \"whole_curves\": true, \"id\": 3, \"suppressed\": false, \"name\": \"S3\"}, {\"type\": \"shell\", \"thickness\": \"0.75\", \"faces\": [], \"id\": 4, \"suppressed\": false, \"name\": \"S4\"}]}",
    ),
  )
  let made = model.own_bodies().filter_map(b => b.shape.brep)
  let want = [(444.437192834, 1188.70012401)]
  assert_eq(made.length(), want.length())
  for i, b in made {
    let (v, s) = @dress.measure(b)
    assert_true((v - want[i].0).abs() < 1.0e-9 * v)
    assert_true(want[i].1 == 0.0 || (s - want[i].1).abs() < 1.0e-7 * s)
  }
}

///|
test "two legs opened at both ends" {
  let model = @build.Model::open(
    @utf8.encode(
      "{\"format\": \"solidcraft/99\", \"name\": \"p030-n2-2\", \"units\": \"mm\", \"next_id\": 5, \"params\": [], \"features\": [{\"type\": \"sketch\", \"plane\": {\"name\": \"XY\", \"type\": \"origin\"}, \"sketch\": {\"constraints\": [{\"id\": \"k1\", \"p\": 0, \"q\": 1, \"type\": \"coincident\"}], \"counters\": {\"c\": 1, \"k\": 1}, \"curves\": [{\"c\": 1, \"construction\": false, \"id\": \"c1\", \"r\": 4.0, \"type\": \"circle\"}], \"points\": [{\"fixed\": true, \"id\": \"origin\", \"pos\": [0.0, 0.0]}, {\"fixed\": false, \"id\": \"c1.center\", \"pos\": [0.0, 0.0]}]}, \"id\": 1, \"suppressed\": false, \"name\": \"S1\"}, {\"type\": \"sketch\", \"plane\": {\"name\": \"XY\", \"type\": \"origin\"}, \"sketch\": {\"constraints\": [], \"counters\": {\"k\": 1, \"w\": 2}, \"curves\": [], \"points\": [{\"fixed\": true, \"id\": \"origin\", \"pos\": [0.0, 0.0]}], \"view\": {\"three_d\": true}, \"wire_constraints\": [{\"a\": {\"index\": 1, \"wire\": \"w1\"}, \"b\": {\"index\": 0, \"wire\": \"w2\"}, \"id\": \"k1\", \"type\": \"coincident\"}], \"wires\": [{\"fit\": [[0.0, 0.0, 0.0], [0.0, 0.0, -19.0]], \"pts\": [[0.0, 0.0, 0.0], [0.0, 0.0, -19.0]], \"id\": \"w1\", \"space\": \"component\"}, {\"fit\": [[0.0, 0.0, -19.0], [0.0, 29.0, -19.0]], \"pts\": [[0.0, 0.0, -19.0], [0.0, 29.0, -19.0]], \"id\": \"w2\", \"space\": \"component\"}], \"wires_joined\": true}, \"id\": 2, \"suppressed\": false, \"name\": \"S2\"}, {\"type\": \"sweep\", \"body_names\": [\"Body1\"], \"operation\": \"new_body\", \"path\": [\"w1\", \"w2\"], \"path_sketch\": 2, \"profiles\": {\"type\": \"all\"}, \"sketch\": 1, \"whole_curves\": true, \"id\": 3, \"suppressed\": false, \"name\": \"S3\"}, {\"type\": \"shell\", \"thickness\": \"1.2\", \"faces\": [[0.0, 0.0, 0.0], [0.0, 29.0, -19.0]], \"id\": 4, \"suppressed\": false, \"name\": \"S4\"}]}",
    ),
  )
  let made = model.own_bodies().filter_map(b => b.shape.brep)
  let want = [(1230.49901056, 2102.10247637)]
  assert_eq(made.length(), want.length())
  for i, b in made {
    let (v, s) = @dress.measure(b)
    assert_true((v - want[i].0).abs() < 1.0e-9 * v)
    assert_true(want[i].1 == 0.0 || (s - want[i].1).abs() < 1.0e-7 * s)
  }
}

///|
test "a bend aslant to the seam" {
  let model = @build.Model::open(
    @utf8.encode(
      "{\"format\": \"solidcraft/99\", \"name\": \"p036-n2-1\", \"units\": \"mm\", \"next_id\": 5, \"params\": [], \"features\": [{\"type\": \"sketch\", \"plane\": {\"name\": \"XY\", \"type\": \"origin\"}, \"sketch\": {\"constraints\": [{\"id\": \"k1\", \"p\": 0, \"q\": 1, \"type\": \"coincident\"}], \"counters\": {\"c\": 1, \"k\": 1}, \"curves\": [{\"c\": 1, \"construction\": false, \"id\": \"c1\", \"r\": 2.0, \"type\": \"circle\"}], \"points\": [{\"fixed\": true, \"id\": \"origin\", \"pos\": [0.0, 0.0]}, {\"fixed\": false, \"id\": \"c1.center\", \"pos\": [0.0, 0.0]}]}, \"id\": 1, \"suppressed\": false, \"name\": \"S1\"}, {\"type\": \"sketch\", \"plane\": {\"name\": \"XY\", \"type\": \"origin\"}, \"sketch\": {\"constraints\": [], \"counters\": {\"k\": 1, \"w\": 2}, \"curves\": [], \"points\": [{\"fixed\": true, \"id\": \"origin\", \"pos\": [0.0, 0.0]}], \"view\": {\"three_d\": true}, \"wire_constraints\": [{\"a\": {\"index\": 1, \"wire\": \"w1\"}, \"b\": {\"index\": 0, \"wire\": \"w2\"}, \"id\": \"k1\", \"type\": \"coincident\"}], \"wires\": [{\"fit\": [[0.0, 0.0, 0.0], [0.0, 0.0, -13.0]], \"pts\": [[0.0, 0.0, 0.0], [0.0, 0.0, -13.0]], \"id\": \"w1\", \"space\": \"component\"}, {\"fit\": [[0.0, 0.0, -13.0], [-16.0, 0.0, -13.0]], \"pts\": [[0.0, 0.0, -13.0], [-16.0, 0.0, -13.0]], \"id\": \"w2\", \"space\": \"component\"}], \"wires_joined\": true}, \"id\": 2, \"suppressed\": false, \"name\": \"S2\"}, {\"type\": \"sweep\", \"body_names\": [\"Body1\"], \"operation\": \"new_body\", \"path\": [\"w1\", \"w2\"], \"path_sketch\": 2, \"profiles\": {\"type\": \"all\"}, \"sketch\": 1, \"whole_curves\": true, \"id\": 3, \"suppressed\": false, \"name\": \"S3\"}, {\"type\": \"shell\", \"thickness\": \"0.2\", \"faces\": [[0.0, 0.0, 0.0]], \"id\": 4, \"suppressed\": false, \"name\": \"S4\"}]}",
    ),
  )
  let made = model.own_bodies().filter_map(b => b.shape.brep)
  let want = [(71.27645412464518, 0.0)]
  assert_eq(made.length(), want.length())
  for i, b in made {
    let (v, s) = @dress.measure(b)
    assert_true((v - want[i].0).abs() < 1.0e-9 * v)
    assert_true(want[i].1 == 0.0 || (s - want[i].1).abs() < 1.0e-7 * s)
  }
}

///|
test "a cup that stands free in a tray" {
  let model = @build.Model::open(
    @utf8.encode(
      "{\"format\": \"solidcraft/99\", \"name\": \"w001-r4-b3_5-1-1\", \"units\": \"mm\", \"next_id\": 6, \"params\": [], \"features\": [{\"type\": \"box\", \"length\": \"43\", \"width\": \"38\", \"height\": \"26\", \"corner\": [0, 0, 0], \"operation\": \"new_body\", \"body_names\": [\"Body1\"], \"id\": 1, \"suppressed\": false, \"name\": \"S1\"}, {\"type\": \"fillet\", \"body\": \"Body1\", \"edges\": [[0.0, 0.0, 13.0], [43.0, 0.0, 13.0], [0.0, 38.0, 13.0], [43.0, 38.0, 13.0]], \"radius\": \"5\", \"tangent_chain\": true, \"id\": 2, \"suppressed\": false, \"name\": \"S2\"}, {\"type\": \"fillet\", \"body\": \"Body1\", \"edges\": [[21.5, 0.0, 0.0]], \"radius\": \"3.5\", \"tangent_chain\": true, \"id\": 3, \"suppressed\": false, \"name\": \"S3\"}, {\"type\": \"box\", \"length\": \"12\", \"width\": \"12\", \"height\": \"17.72\", \"corner\": [9.81, 7.69, 11.28], \"operation\": \"cut\", \"participants\": [\"Body1\"], \"id\": 4, \"suppressed\": false, \"name\": \"S4\"}, {\"type\": \"shell\", \"thickness\": \"1.2\", \"faces\": [[5.3, 37.5, 26]], \"id\": 5, \"suppressed\": false, \"name\": \"S5\"}]}",
    ),
  )
  let made = model.own_bodies().filter_map(b => b.shape.brep)
  let want = [(6160.05602294, 10449.3511856), (1181.4912, 2038.272)]
  assert_eq(made.length(), want.length())
  for i, b in made {
    let (v, s) = @dress.measure(b)
    assert_true((v - want[i].0).abs() < 1.0e-9 * v)
    assert_true(want[i].1 == 0.0 || (s - want[i].1).abs() < 1.0e-7 * s)
  }
}
