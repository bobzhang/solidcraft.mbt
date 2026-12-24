// Splits of faces on splines, spheres and other turned surfaces, and a blade trimmed by a
// drawn outline, through whole designs. New in this port, but the last: that is the original's
// `fins_joined_into_their_hub` (crates/engine/tests/unit/boolean_regression_tests.rs), up to
// one fin.

///|
fn ball_of_11(more : Array[String]) -> Bytes {
  design(
    [
      "{\"id\":1,\"name\":\"S1\",\"type\":\"sketch\",\"plane\":{\"type\":\"origin\",\"name\":\"XZ\"},\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"c1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3},{\"id\":\"c2\",\"type\":\"line\",\"a\":3,\"b\":2}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,-11]},{\"id\":\"p3\",\"pos\":[0,11]}]}}",
      "{\"id\":2,\"name\":\"Ball\",\"type\":\"revolve\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"axis\":{\"type\":\"sketch_axis\",\"axis\":\"y\"},\"angle\":\"360\",\"operation\":\"new_body\",\"body_names\":[\"A\"]}",
      ..more,
    ],
  )
}

///|
fn piece_areas(text : Bytes) -> Array[Double] raise {
  let made = @build.Model::open(text)
  let brep = body(made, "A").shape.brep.unwrap()
  brep.validate_built()
  about(@tess.measure(brep).volume, 4.0 / 3.0 * PI * 1331.0, 1.0e-9)
  let areas = Array::makei(brep.faces.length(), i => @tess.face_area(brep, i))
  areas.sort()
  areas
}

///|
test "a ball's face split by a plane and by a drawn circle" {
  let r = 11.0
  let level = piece_areas(
    ball_of_11([
      "{\"id\":3,\"name\":\"Split\",\"type\":\"split_face\",\"body\":\"A\",\"faces\":[[7.663774,0,7.890917]],\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,1.52],\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]}}}",
    ]),
  )
  assert_eq(level.length(), 2)
  about(level[0], 2.0 * PI * r * (r - 1.52), 1.0e-9)
  about(level[1], 2.0 * PI * r * (r + 1.52), 1.0e-9)
  let caps = piece_areas(
    ball_of_11([
      "{\"id\":3,\"name\":\"S3\",\"type\":\"sketch\",\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"c1\",\"type\":\"circle\",\"c\":1,\"r\":4}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]}]}}",
      "{\"id\":4,\"name\":\"Split\",\"type\":\"split_face\",\"body\":\"A\",\"faces\":[[7.663774,0,7.890917]],\"sketch\":3,\"plane\":{\"type\":\"origin\",\"name\":\"XY\"}}",
    ]),
  )
  let cap = 2.0 * PI * r * (r - (r * r - 16.0).sqrt())
  assert_eq(caps.length(), 3)
  about(caps[0], cap, 1.0e-9)
  about(caps[1], cap, 1.0e-9)
  about(caps[2], 4.0 * PI * r * r - 2.0 * cap, 1.0e-9)
}

///|
/// The bodies of a design, their records checked.
fn records_of(text : String) -> Map[String, @brep.Brep] raise {
  let made = @build.Model::open(@utf8.encode(text))
  let out = Map([])
  for b in made.own_bodies() {
    guard b.shape.brep is Some(brep) else { fail("no record of \{b.name}") }
    brep.validate_built()
    out[b.name] = brep
  }
  out
}

///|
test "a twisted sheet trimmed by a circle aslant, then thickened" {
  let made = records_of(
    "{\"format\":\"solidcraft/99\",\"name\":\"w066-twist-circle-thicken\",\"units\":\"mm\",\"next_id\":7,\"params\":[],\"features\":[{\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,-10,0],\"x_dir\":[1,0,0],\"y_dir\":[0,0,1]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":3,\"c\":99,\"l\":99,\"a\":99},\"curves\":[{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[-12.0,3.94]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[12.0,6.02]}]},\"id\":1,\"suppressed\":false,\"name\":\"S1\"},{\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,10,0],\"x_dir\":[1,0,0],\"y_dir\":[0,0,1]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":3,\"c\":99,\"l\":99,\"a\":99},\"curves\":[{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[-12.0,0.21]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[12.0,6.44]}]},\"id\":2,\"suppressed\":false,\"name\":\"S2\"},{\"type\":\"surface_loft\",\"sections\":[{\"sketch\":1,\"curves\":[\"c1\"]},{\"sketch\":2,\"curves\":[\"c1\"]}],\"body_names\":[\"A\"],\"id\":3,\"suppressed\":false,\"name\":\"S3\"},{\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,-9],\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":2,\"c\":99,\"l\":99,\"a\":99},\"curves\":[{\"id\":\"c1\",\"construction\":false,\"type\":\"circle\",\"c\":1,\"r\":3.54}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[1.34,-1.11]}]},\"id\":4,\"suppressed\":false,\"name\":\"S4\"},{\"type\":\"surface_trim\",\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"body\":\"A\",\"keep\":[2.52,-1.11,4.6564],\"curves\":{\"sketch\":4,\"curves\":[\"c1\"]},\"id\":5,\"suppressed\":false,\"name\":\"S5\"},{\"type\":\"thicken\",\"bodies\":[\"A\"],\"thickness\":\"1\",\"symmetric\":false,\"operation\":\"new_body\",\"body_names\":[\"T\"],\"id\":6,\"suppressed\":false,\"name\":\"S6\"}]}",
  )
  // the sheet z(x, y) is bilinear: its area over the circle, summed apart from this code
  about(@tess.measure(made["A"]).area, 39.99930224853894, 1.0e-8)
  // what the web app 0.70.0 gave: its trims lie up to 1e-5 mm off
  let slab = @tess.measure(made["T"])
  about(slab.volume, 40.0021813742, 2.0e-6)
  about(slab.area, 102.427218244, 2.0e-6)
}

///|
test "a blade cut out by an outline that touches the sheet's side, thickened" {
  let made = records_of(
    "{\"format\":\"solidcraft/99\",\"name\":\"thick\",\"units\":\"mm\",\"next_id\":20,\"params\":[],\"features\":[{\"id\":1,\"name\":\"Sketch1\",\"type\":\"sketch\",\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"points\":[{\"id\":\"origin\",\"pos\":[0.0,0.0],\"fixed\":true},{\"id\":\"c1.center\",\"pos\":[0.0,0.0],\"fixed\":false}],\"curves\":[{\"id\":\"c1\",\"type\":\"circle\",\"c\":1,\"r\":10.0,\"construction\":false}],\"constraints\":[]},\"suppressed\":false},{\"id\":2,\"name\":\"Extrude1\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"curves\",\"loops\":[[\"c1\"]]},\"extent\":{\"distance\":\"10 mm\",\"convention\":\"total_distance\",\"direction\":\"positive\"},\"operation\":\"new_body\",\"suppressed\":false},{\"id\":3,\"name\":\"Sketch2\",\"type\":\"sketch\",\"plane\":{\"type\":\"origin\",\"name\":\"XZ\"},\"sketch\":{\"points\":[{\"id\":\"origin\",\"pos\":[0.0,0.0],\"fixed\":true},{\"id\":\"l1.end\",\"pos\":[-8.984305683779384e-12,-10.390241113115838],\"fixed\":false},{\"id\":\"p1\",\"pos\":[-6.751671013300308e-12,-5.195120556557927],\"fixed\":false},{\"id\":\"l2.start\",\"pos\":[-9.641814145318946,-16.68578720333266],\"fixed\":false},{\"id\":\"l2.end\",\"pos\":[9.641814145300943,6.29554609021679],\"fixed\":false}],\"curves\":[{\"id\":\"l1\",\"type\":\"line\",\"a\":0,\"b\":1,\"construction\":true},{\"id\":\"l2\",\"type\":\"line\",\"a\":3,\"b\":4,\"construction\":false}],\"constraints\":[]},\"suppressed\":false},{\"id\":4,\"name\":\"Plane1\",\"type\":\"construction_plane\",\"plane\":{\"type\":\"offset\",\"base\":{\"type\":\"origin\",\"name\":\"XZ\"},\"distance\":\"30\"},\"suppressed\":false},{\"id\":5,\"name\":\"Sketch3\",\"type\":\"sketch\",\"plane\":{\"type\":\"construction\",\"feature\":4},\"sketch\":{\"points\":[{\"id\":\"origin\",\"pos\":[0.0,0.0],\"fixed\":true},{\"id\":\"l1.start\",\"pos\":[-12.990381056768296,-12.499999999997021],\"fixed\":false},{\"id\":\"l1.end\",\"pos\":[12.9903810567683,2.499999999997021],\"fixed\":false},{\"id\":\"p1\",\"pos\":[0.0,-5.0],\"fixed\":false},{\"id\":\"p2\",\"pos\":[0.0,100.0],\"fixed\":true,\"link\":\"j1\"},{\"id\":\"p3\",\"pos\":[0.0,-100.0],\"fixed\":true,\"link\":\"j1\"},{\"id\":\"l3.start\",\"pos\":[0.0,-10.000000000000002],\"fixed\":false}],\"curves\":[{\"id\":\"l1\",\"type\":\"line\",\"a\":1,\"b\":2,\"construction\":false},{\"id\":\"l2\",\"type\":\"line\",\"a\":4,\"b\":5,\"construction\":false,\"link\":\"j1\"},{\"id\":\"l3\",\"type\":\"line\",\"a\":6,\"b\":0,\"construction\":true}],\"constraints\":[]},\"suppressed\":false},{\"id\":6,\"name\":\"SurfaceLoft1\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":3,\"curves\":[\"l2\"]},{\"sketch\":5,\"curves\":[\"l1\"]}],\"suppressed\":false},{\"id\":7,\"name\":\"Sketch4\",\"type\":\"sketch\",\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"points\":[{\"id\":\"origin\",\"pos\":[0.0,0.0],\"fixed\":true},{\"id\":\"p1\",\"pos\":[-3.0,5.000000000000109],\"fixed\":false},{\"id\":\"p2\",\"pos\":[-4.0,12.500000000002423],\"fixed\":false},{\"id\":\"p3\",\"pos\":[0.0,30.0],\"fixed\":false},{\"id\":\"p4\",\"pos\":[4.0,12.500000000002423],\"fixed\":false},{\"id\":\"p5\",\"pos\":[3.0,5.000000000000109],\"fixed\":false},{\"id\":\"p6\",\"pos\":[0.0,-100.0],\"fixed\":true,\"link\":\"j1\"},{\"id\":\"p7\",\"pos\":[0.0,100.0],\"fixed\":true,\"link\":\"j1\"},{\"id\":\"p8\",\"pos\":[-100.0,0.0],\"fixed\":true,\"link\":\"j2\"},{\"id\":\"p9\",\"pos\":[100.0,0.0],\"fixed\":true,\"link\":\"j2\"}],\"curves\":[{\"id\":\"s1\",\"type\":\"spline\",\"pts\":[0,1,2,3,4,5,0],\"degree\":3,\"periodic\":true,\"construction\":false},{\"id\":\"l1\",\"type\":\"line\",\"a\":6,\"b\":7,\"construction\":true,\"link\":\"j1\"},{\"id\":\"l2\",\"type\":\"line\",\"a\":8,\"b\":9,\"construction\":true,\"link\":\"j2\"}],\"constraints\":[]},\"suppressed\":false},{\"id\":8,\"name\":\"Trim1\",\"type\":\"surface_trim\",\"body\":\"Body2\",\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"keep\":[-0.0670620134137323,13.668558124999604,5.167722849640313],\"curves\":{\"sketch\":7,\"curves\":[\"s1\"]},\"suppressed\":false},{\"id\":9,\"name\":\"Thicken1\",\"type\":\"thicken\",\"bodies\":[\"Body2\"],\"thickness\":\"1.2\",\"symmetric\":true,\"operation\":\"new_body\",\"suppressed\":false}]}",
  )
  // the web app 0.70.0's, and the original's test: "eight 278.10 fins"
  about(@tess.measure(made["Body2"]).area, 231.757713501, 1.0e-7)
  let fin = @tess.measure(made["Body3"])
  about(fin.volume, 278.104627554, 2.0e-6)
  about(fin.area, 543.527272444, 1.0e-6)
}

///|
test "a sheet's split lines are forgotten when it is thickened" {
  let made = @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"split-thicken\",\"units\":\"mm\",\"next_id\":6,\"params\":[],\"features\":[{\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,-10,0],\"x_dir\":[1,0,0],\"y_dir\":[0,0,1]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":3,\"c\":99,\"l\":99,\"a\":99},\"curves\":[{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[-12.0,3.94]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[12.0,6.02]}]},\"id\":1,\"suppressed\":false,\"name\":\"S1\"},{\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,10,0],\"x_dir\":[1,0,0],\"y_dir\":[0,0,1]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":3,\"c\":99,\"l\":99,\"a\":99},\"curves\":[{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[-12.0,0.21]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[12.0,6.44]}]},\"id\":2,\"suppressed\":false,\"name\":\"S2\"},{\"type\":\"surface_loft\",\"sections\":[{\"sketch\":1,\"curves\":[\"c1\"]},{\"sketch\":2,\"curves\":[\"c1\"]}],\"body_names\":[\"A\"],\"id\":3,\"suppressed\":false,\"name\":\"S3\"},{\"type\":\"split_face\",\"body\":\"A\",\"faces\":[[2.52,-1.11,4.6564]],\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[1,0,0],\"x_dir\":[0,1,0],\"y_dir\":[0,0,1]}},\"id\":4,\"suppressed\":false,\"name\":\"S4\"},{\"type\":\"thicken\",\"bodies\":[\"A\"],\"thickness\":\"1\",\"symmetric\":false,\"operation\":\"new_body\",\"body_names\":[\"T\"],\"id\":5,\"suppressed\":false,\"name\":\"S5\"}]}",
    ),
  )
  let counts = (name : String) => {
    let shape = body(made, name).shape
    let brep = shape.brep.unwrap()
    (brep.faces.length(), @build.split_lines(brep, shape.faces).length())
  }
  assert_eq(counts("A"), (2, 1))
  assert_eq(counts("T"), (10, 0))
}
