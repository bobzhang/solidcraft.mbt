///|
/// A round boss drawn on a wall that a straight side left along a spline. Each has the volume and the
/// centre SolidCraft gave (0.70.0); in the second and third the wall lies elsewhere than when the design was saved.
test "a sketch lies on a flat wall held as a net" {
  let cases = [
    // d03-draw-sharp0-new_body0
    (
      [
        "{\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":5,\"c\":99,\"l\":99,\"a\":99},\"curves\":[{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"c3\",\"construction\":false,\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"c4\",\"construction\":false,\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[-3.0,-2.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[3.0,-2.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[3.0,2.0]},{\"fixed\":false,\"id\":\"p4\",\"pos\":[-3.0,2.0]}]},\"id\":1,\"name\":\"S1\"}",
        "{\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\"x_dir\":[1,0,0],\"y_dir\":[0,0,1]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":4,\"c\":99,\"l\":99,\"a\":99},\"curves\":[{\"id\":\"c1\",\"construction\":false,\"type\":\"spline\",\"degree\":3,\"pts\":[1,2,3]}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[0.5,5.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[3.0,9.0]}]},\"id\":2,\"name\":\"S2\"}",
        "{\"type\":\"sweep\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"path_sketch\":2,\"path\":[\"c1\"],\"operation\":\"new_body\",\"body_names\":[\"A\"],\"id\":3,\"name\":\"S3\"}",
        "{\"type\":\"sketch\",\"plane\":{\"type\":\"face\",\"plane\":{\"origin\":[-3,-2,5],\"x_dir\":[1,0,0],\"y_dir\":[0,0,1]},\"at\":[0.5,-2.0,5.0],\"name\":\"F3:side:c1\"},\"sketch\":{\"constraints\":[],\"counters\":{},\"points\":[{\"id\":\"origin\",\"pos\":[0,0],\"fixed\":true},{\"id\":\"p1\",\"pos\":[3.5,0.0],\"fixed\":false}],\"curves\":[{\"id\":\"o\",\"type\":\"circle\",\"c\":1,\"r\":0.56,\"construction\":false}]},\"id\":4,\"name\":\"S4\"}",
        "{\"type\":\"extrude\",\"operation\":\"new_body\",\"sketch\":4,\"profiles\":{\"type\":\"drawn_material\"},\"extent\":{\"convention\":\"total_distance\",\"direction\":\"positive\",\"distance\":\"1.18\"},\"body_names\":[\"B\"],\"id\":5,\"name\":\"S5\"}",
      ],
      1.16254007828,
      @values.vec3(0.500000000, -2.590000000, 5.000000000),
    ),
    // d06-draw-box23-new_body1
    (
      [
        "{\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":6,\"c\":99,\"l\":99,\"a\":99},\"curves\":[{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"c3\",\"construction\":false,\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"c4\",\"construction\":false,\"type\":\"line\",\"a\":4,\"b\":5},{\"id\":\"c5\",\"construction\":false,\"type\":\"line\",\"a\":5,\"b\":1}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[-3.0,-2.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[0.0,-2.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[3.0,-2.0]},{\"fixed\":false,\"id\":\"p4\",\"pos\":[3.0,2.0]},{\"fixed\":false,\"id\":\"p5\",\"pos\":[-3.0,2.0]}]},\"id\":1,\"name\":\"S1\"}",
        "{\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\"x_dir\":[1,0,0],\"y_dir\":[0,0,1]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":4,\"c\":99,\"l\":99,\"a\":99},\"curves\":[{\"id\":\"c1\",\"construction\":false,\"type\":\"spline\",\"degree\":3,\"pts\":[1,2,3]}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[0.5,5.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[3.0,9.0]}]},\"id\":2,\"name\":\"S2\"}",
        "{\"type\":\"sweep\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"path_sketch\":2,\"path\":[\"c1\"],\"operation\":\"new_body\",\"body_names\":[\"A\"],\"id\":3,\"name\":\"S3\"}",
        "{\"type\":\"sketch\",\"plane\":{\"type\":\"face\",\"plane\":{\"origin\":[0,2.8,0],\"x_dir\":[-1,0,0],\"y_dir\":[0,0,1]},\"at\":[0.5,2.8,5.0],\"name\":\"F3:side:c4\"},\"sketch\":{\"constraints\":[],\"counters\":{},\"points\":[{\"id\":\"origin\",\"pos\":[0,0],\"fixed\":true},{\"id\":\"p1\",\"pos\":[-0.5,5.0],\"fixed\":false}],\"curves\":[{\"id\":\"o\",\"type\":\"circle\",\"c\":1,\"r\":0.69,\"construction\":false}]},\"id\":4,\"name\":\"S4\"}",
        "{\"type\":\"extrude\",\"operation\":\"new_body\",\"sketch\":4,\"profiles\":{\"type\":\"drawn_material\"},\"extent\":{\"convention\":\"total_distance\",\"direction\":\"positive\",\"distance\":\"1.74\"},\"body_names\":[\"B\"],\"id\":5,\"name\":\"S5\"}",
      ],
      2.60253933653,
      @values.vec3(0.500000000, 2.870000000, 5.000000000),
    ),
    // d18-draw-one3-new_body1
    (
      [
        "{\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":6,\"c\":99,\"l\":99,\"a\":99},\"curves\":[{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"arc\",\"c\":3,\"a\":2,\"b\":4},{\"id\":\"c3\",\"construction\":false,\"type\":\"line\",\"a\":4,\"b\":5},{\"id\":\"c4\",\"construction\":false,\"type\":\"line\",\"a\":5,\"b\":1}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[4.0,-3.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[4.0,0.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p4\",\"pos\":[-4.0,0.0]},{\"fixed\":false,\"id\":\"p5\",\"pos\":[-4.0,-3.0]}]},\"id\":1,\"name\":\"S1\"}",
        "{\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\"x_dir\":[1,0,0],\"y_dir\":[0,0,1]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":4,\"c\":99,\"l\":99,\"a\":99},\"curves\":[{\"id\":\"c1\",\"construction\":false,\"type\":\"spline\",\"degree\":3,\"pts\":[1,2,3]}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[-2.0,7.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[-3.0,15.0]}]},\"id\":2,\"name\":\"S2\"}",
        "{\"type\":\"sweep\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"path_sketch\":2,\"path\":[\"c1\"],\"operation\":\"new_body\",\"body_names\":[\"A\"],\"id\":3,\"name\":\"S3\"}",
        "{\"type\":\"sketch\",\"plane\":{\"type\":\"face\",\"plane\":{\"origin\":[0,-2.2,0],\"x_dir\":[1,0,0],\"y_dir\":[0,0,1]},\"at\":[-2.0,-2.2,7.0],\"name\":\"F3:side:c4\"},\"sketch\":{\"constraints\":[],\"counters\":{},\"points\":[{\"id\":\"origin\",\"pos\":[0,0],\"fixed\":true},{\"id\":\"p1\",\"pos\":[-2.0,7.0],\"fixed\":false}],\"curves\":[{\"id\":\"o\",\"type\":\"circle\",\"c\":1,\"r\":0.58,\"construction\":false}]},\"id\":4,\"name\":\"S4\"}",
        "{\"type\":\"extrude\",\"operation\":\"new_body\",\"sketch\":4,\"profiles\":{\"type\":\"drawn_material\"},\"extent\":{\"convention\":\"total_distance\",\"direction\":\"positive\",\"distance\":\"1.11\"},\"body_names\":[\"B\"],\"id\":5,\"name\":\"S5\"}",
      ],
      1.17308326322,
      @values.vec3(-2.000000000, -3.555000000, 7.000000000),
    ),
    // d12-draw-rr0-new_body0
    (
      [
        "{\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":13,\"c\":99,\"l\":99,\"a\":99},\"curves\":[{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"arc\",\"c\":3,\"a\":2,\"b\":4},{\"id\":\"c3\",\"construction\":false,\"type\":\"line\",\"a\":4,\"b\":5},{\"id\":\"c4\",\"construction\":false,\"type\":\"arc\",\"c\":6,\"a\":5,\"b\":7},{\"id\":\"c5\",\"construction\":false,\"type\":\"line\",\"a\":7,\"b\":8},{\"id\":\"c6\",\"construction\":false,\"type\":\"arc\",\"c\":9,\"a\":8,\"b\":10},{\"id\":\"c7\",\"construction\":false,\"type\":\"line\",\"a\":10,\"b\":11},{\"id\":\"c8\",\"construction\":false,\"type\":\"arc\",\"c\":12,\"a\":11,\"b\":1}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[-2.0,-3.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[2.0,-3.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[2.0,-1.5]},{\"fixed\":false,\"id\":\"p4\",\"pos\":[3.5,-1.5]},{\"fixed\":false,\"id\":\"p5\",\"pos\":[3.5,1.5]},{\"fixed\":false,\"id\":\"p6\",\"pos\":[2.0,1.5]},{\"fixed\":false,\"id\":\"p7\",\"pos\":[2.0,3.0]},{\"fixed\":false,\"id\":\"p8\",\"pos\":[-2.0,3.0]},{\"fixed\":false,\"id\":\"p9\",\"pos\":[-2.0,1.5]},{\"fixed\":false,\"id\":\"p10\",\"pos\":[-3.5,1.5]},{\"fixed\":false,\"id\":\"p11\",\"pos\":[-3.5,-1.5]},{\"fixed\":false,\"id\":\"p12\",\"pos\":[-2.0,-1.5]}]},\"id\":1,\"name\":\"S1\"}",
        "{\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\"x_dir\":[1,0,0],\"y_dir\":[0,0,1]}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":4,\"c\":99,\"l\":99,\"a\":99},\"curves\":[{\"id\":\"c1\",\"construction\":false,\"type\":\"spline\",\"degree\":3,\"pts\":[1,2,3]}],\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[1.0,6.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[4.0,12.0]}]},\"id\":2,\"name\":\"S2\"}",
        "{\"type\":\"sweep\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"path_sketch\":2,\"path\":[\"c1\"],\"operation\":\"new_body\",\"body_names\":[\"A\"],\"id\":3,\"name\":\"S3\"}",
        "{\"type\":\"sketch\",\"plane\":{\"type\":\"face\",\"plane\":{\"origin\":[2,-3,-2],\"x_dir\":[1,0,0],\"y_dir\":[0,0,1]},\"at\":[1.0,-3.0,6.0],\"name\":\"F3:side:c1\"},\"sketch\":{\"constraints\":[],\"counters\":{},\"points\":[{\"id\":\"origin\",\"pos\":[0,0],\"fixed\":true},{\"id\":\"p1\",\"pos\":[-1.0,8.0],\"fixed\":false}],\"curves\":[{\"id\":\"o\",\"type\":\"circle\",\"c\":1,\"r\":0.58,\"construction\":false}]},\"id\":4,\"name\":\"S4\"}",
        "{\"type\":\"extrude\",\"operation\":\"new_body\",\"sketch\":4,\"profiles\":{\"type\":\"drawn_material\"},\"extent\":{\"convention\":\"total_distance\",\"direction\":\"positive\",\"distance\":\"1.34\"},\"body_names\":[\"B\"],\"id\":5,\"name\":\"S5\"}",
      ],
      1.41615457001,
      @values.vec3(1.000000000, -3.670000000, 6.000000000),
    ),
  ]
  for case in cases {
    let (steps, volume, centre) = case
    let model = trim_model(steps)
    all_made(model)
    guard body_named(model, "B").shape.brep is Some(brep) else { fail("no B") }
    let m = @tess.measure(brep)
    assert_true((m.volume - volume).abs() <= 1.0e-9 * volume)
    assert_true(m.centre.dist(centre) <= 1.0e-7)
  }
}

///|
test "a net that bends is not a flat face" {
  let net = (rise : Double) => {
    let points = Array::makei(3, i => {
      Array::makei(3, j => {
        p3(
          i.to_double(),
          j.to_double(),
          if i == 1 && j == 1 {
            rise
          } else {
            0.0
          },
        )
      })
    })
    let knots = [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]
    let surface : @brep.Surface = Spline(u_knots=knots, v_knots=knots, points~)
    surface
  }
  guard flat_face(net(0.0)) is Some((_, n)) else { fail("not flat") }
  assert_true(n.dist(p3(0.0, 0.0, 1.0)) <= 1.0e-15)
  assert_true(flat_face(net(1.0e-6)) is None)
}
