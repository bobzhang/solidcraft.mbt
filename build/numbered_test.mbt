// Faces no role names, found by number and place: names, points and volumes as SolidCraft 0.70.0
// gives them for the same designs.

///|
test "a wedge's face is the one its pick lies on, whatever its number" {
  let wedge = (id : Int32, operation : String) => {
    "{\"id\":\{id},\"name\":\"Wedge\{id}\",\"type\":\"wedge\",\"corner\":[1,2,3],\"length\":\"10\",\"width\":\"6\",\"height\":\"8\",\"top_x_min\":\"2\",\"top_x_max\":\"7\",\"top_z_min\":\"1\",\"top_z_max\":\"5\",\"operation\":\"\{operation}\"}"
  }
  let off = (name : String, at : String) => {
    "{\"id\":9,\"name\":\"OffsetFace1\",\"type\":\"offset_face\",\"body\":\"Body1\",\"faces\":[[\{at}]],\"face_names\":[\"\{name}\"],\"distance\":\"0.5\"}"
  }
  let alone = @build.Model::open(
    design([
      wedge(1, "new_body"),
      off("F1:face:1", "1.6937742251701453,4.081322675510435,7.531128874149275"),
    ]),
  )
  assert_eq(volumes(alone), [("Body1", 298.973666)])
  let plate = (z : String) => box(1, "0,0,0", "20 20 \{z}", "new_body")
  let joined = @build.Model::open(
    design([
      plate("4"),
      wedge(2, "join"),
      off("F2:face:10", "4.298437881283576,8,5.298437881283576"),
    ]),
  )
  assert_eq(volumes(joined), [("Body1", 1864.288194)])
  let cut = @build.Model::open(
    design([
      plate("8"),
      wedge(2, "cut"),
      off("F2:face:6", "9.090169943749475,2,6.0901699437494745"),
    ]),
  )
  assert_eq(volumes(cut), [("Body1", 3019.276620)])
  // On none of them it says nothing.
  let away = @build.Model::open(
    design([wedge(1, "new_body"), off("F1:face:1", "50,50,50")]),
  )
  assert_true(away.features()[1].outcome is NotCovered(_))
}

///|
test "a torus's face is numbered in the body it is joined to" {
  let torus = "{\"id\":2,\"name\":\"Torus1\",\"type\":\"torus\",\"center\":[10,10,10],\"major\":\"6\",\"minor\":\"2\",\"operation\":\"join\"}"
  let model = @build.Model::open(
    design([
      box(1, "0,0,0", "20 20 10", "new_body"),
      torus,
      "{\"id\":3,\"name\":\"OffsetFace1\",\"type\":\"offset_face\",\"body\":\"Body1\",\"faces\":[[16,10,12]],\"face_names\":[\"F2:face:0\"],\"distance\":\"0.5\"}",
    ]),
  )
  assert_true(
    body(model, "Body1").shape.faces.any(n => n.name.has_prefix("F2:face:")),
  )
  assert_eq(
    reason(model, 2),
    "OffsetFace1: the reference `F2:face:0` no longer exists as it was picked; reselect it",
  )
}

///|
test "a sweep's wall short of the middle of its run has no name of its own" {
  // Two walls between the corners end before the points they are known by.
  let bent = [
    (
      #|{"id":1,"name":"Sk1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"points":[{"id":"q0","pos":[-5,-5]},{"id":"q1","pos":[5,-5]},{"id":"q2","pos":[5,5]},{"id":"q3","pos":[-5,5]}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}],"constraints":[]}}
    ),
    (
      #|{"id":2,"name":"Sk2","type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"q0","pos":[0,0]},{"id":"q1","pos":[0,40]},{"id":"q2","pos":[8,40]},{"id":"q3","pos":[8,60]}],"curves":[{"id":"c0","type":"line","a":0,"b":1,"construction":false},{"id":"c1","type":"line","a":1,"b":2,"construction":false},{"id":"c2","type":"line","a":2,"b":3,"construction":false}],"constraints":[]}}
    ),
    (
      #|{"id":3,"name":"Sweep1","type":"sweep","sketch":1,"profiles":{"type":"all"},"path_sketch":2,"path":["c0","c1","c2"],"whole_curves":true,"operation":"new_body","body_names":["Body1"]}
    ),
  ]
  let model = @build.Model::open(design(bent))
  let names = body(model, "Body1").shape.faces.map(n => n.name)
  assert_eq(names.filter(n => n.has_prefix("F3:face:")).length(), 2)
  assert_eq(names.filter(n => n.has_prefix("F3:side:l1#")).length(), 2)
  let moved = @build.Model::open(
    design(
      [
        ..bent,
        (
          #|{"id":9,"name":"Off9","type":"offset_face","body":"Body1","faces":[[0.4031242374328451,2.4031242374328494,-45]],"face_names":["F3:face:5"],"distance":"0.5"}
        ),
      ],
    ),
  )
  assert_eq(volumes(moved), [("Body1", 6840.0)])
}

///|
test "a surface offset finds a cone's and a torus's face without a name" {
  // Areas as the web app 0.70.0 has them.
  let area = (steps : Array[String], at : String) => {
    let model = @build.Model::open(
      design(
        [
          ..steps,
          "{\"id\":9,\"name\":\"Offset1\",\"type\":\"surface_offset\",\"body\":\"Body1\",\"faces\":[[\{at}]],\"distance\":\"1\",\"corners\":\"extended\",\"stays_surface\":true,\"body_names\":[\"Sheet\"]}",
        ],
      ),
    )
    guard body(model, "Sheet").shape.brep is Some(brep) else {
      fail("no record")
    }
    @boolean.measure(brep).1
  }
  let near = (a : Double, b : Double) => {
    assert_true((a - b).abs() <= 1.0e-6 * b, msg="\{a} for \{b}")
  }
  let torus = "{\"id\":1,\"name\":\"Torus1\",\"type\":\"torus\",\"center\":[0,0,0],\"major\":\"12\",\"minor\":\"3\",\"operation\":\"new_body\"}"
  near(area([torus], "15,0,0"), 1894.96404501)
  let cone = "{\"id\":2,\"name\":\"Cone1\",\"type\":\"cone\",\"base\":[0,0,0],\"axis\":[0,0,1],\"radius\":\"8\",\"top_radius\":\"4\",\"height\":\"10\",\"operation\":\"join\"}"
  near(
    area([box(1, "-20,-20,-10", "40 40 10", "new_body"), cone], "6,0,5"),
    468.863713787,
  )
}

///|
test "a flat disc turned all the way round has no name of its own" {
  // As the web app 0.70.0 names them.
  let turned = (angle : String) => {
    let model = @build.Model::open(
      design([
        "{\"id\":1,\"name\":\"Sketch1\",\"type\":\"sketch\",\"plane\":{\"type\":\"origin\",\"name\":\"XZ\"},\"sketch\":{\"points\":[{\"id\":\"q0\",\"pos\":[0,0]},{\"id\":\"q1\",\"pos\":[8,0]},{\"id\":\"q2\",\"pos\":[8,9]}],\"curves\":[{\"id\":\"c1\",\"type\":\"line\",\"a\":0,\"b\":1,\"construction\":false},{\"id\":\"c2\",\"type\":\"line\",\"a\":1,\"b\":2,\"construction\":false}],\"constraints\":[]}}",
        "{\"id\":2,\"name\":\"SurfaceRevolve1\",\"type\":\"surface_revolve\",\"sketch\":1,\"curves\":[\"c1\",\"c2\"],\"axis\":{\"type\":\"sketch_axis\",\"axis\":\"y\"},\"angle\":\"\{angle}\",\"faced\":true,\"stays_surface\":true,\"whole_curves\":true,\"body_names\":[\"Sheet\"]}",
      ]),
    )
    let names = body(model, "Sheet").shape.faces.map(n => n.name)
    names.sort_by((a, b) => a.compare(b))
    names
  }
  assert_eq(turned("360 deg"), ["F2:face:1", "F2:side:c2"])
  assert_eq(turned("200 deg"), ["F2:side:c1", "F2:side:c2"])
}
