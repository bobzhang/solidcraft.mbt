// Sketches that hold curves and points of another sketch, or corners of a body, that have changed.

///|
/// A plate `w` wide whose outline a second sketch has taken over as it was with 30, and a rod on
/// its corner; `corner` holds the rod's middle. `width` is the plate's in the file, whose copies stay at 30.
fn plate_and_copy(corner : String, width~ : Int32 = 30) -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"p","units":"mm","next_id":9,"params":[{"name":"w","expr":"30 mm","unit":"mm"}],"features":[
        #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{
        #|"points":[{"id":"q0","pos":[0,0],"fixed":true},{"id":"q1","pos":[30,0],"fixed":false},{"id":"q2","pos":[30,20],"fixed":false},{"id":"q3","pos":[0,20],"fixed":false}],
        #|"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}],
        #|"constraints":[{"id":"k1","type":"horizontal","l":0},{"id":"k2","type":"vertical","l":1},{"id":"k3","type":"horizontal","l":2},{"id":"k4","type":"vertical","l":3},
        #|{"id":"k5","type":"distance","p":0,"q":1,"value":30,"param":"w"},{"id":"k6","type":"distance","p":0,"q":3,"value":20}],"counters":{}}},
        #|{"id":2,"name":"E2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"all"},"extent":{"type":"distance","distance":"5"},"operation":"new_body","body_names":["A"]},
        #|{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},
        #|"points":[{"id":"p0","pos":[30,20],"fixed":true,"link":"j0"}],"curves":[{"id":"c0","type":"circle","c":0,"r":6,"construction":false}],
        #|"links":[{"id":"j0","kind":"project","source":CORNER}]}},
        #|{"id":4,"name":"E4","type":"extrude","suppressed":false,"sketch":3,"profiles":{"type":"all"},"extent":{"type":"distance","distance":"8"},"operation":"new_body","body_names":["B"]},
        #|{"id":5,"name":"S5","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},
        #|"points":[{"id":"p0","pos":[0,0],"fixed":true,"link":"j0"},{"id":"p1","pos":[30,0],"fixed":true,"link":"j0"},{"id":"p2","pos":[0,-9],"fixed":true}],
        #|"curves":[{"id":"c0","type":"line","a":0,"b":1,"construction":false,"link":"j0"},{"id":"c1","type":"line","a":1,"b":2,"construction":false},{"id":"c2","type":"line","a":2,"b":0,"construction":false}],
        #|"links":[{"id":"j0","kind":"project","source":{"type":"sketch_curve","sketch":1,"curve":"l0"}}]}},
        #|{"id":6,"name":"E6","type":"extrude","suppressed":false,"sketch":5,"profiles":{"type":"all"},"extent":{"type":"distance","distance":"2"},"operation":"new_body","body_names":["C"]}]}
      )
      .replace(old="CORNER", new=corner)
      .replace(old="\"expr\":\"30 mm\"", new="\"expr\":\"\{width} mm\"")
      .replace(old="\"value\":30", new="\"value\":\{width}")
      .replace(old="\"q1\",\"pos\":[30,", new="\"q1\",\"pos\":[\{width},")
      .replace(old="\"q2\",\"pos\":[30,", new="\"q2\",\"pos\":[\{width},"),
    ),
  )
}

///|
/// The middle of the rod across, and the volume of the wedge under the plate's edge.
fn rod_and_wedge(model : @build.Model) -> (Double, Double) raise {
  guard! model.own_bodies() is [_, rod, wedge]
  guard! rod.shape.brep is Some(rod)
  guard! wedge.shape.brep is Some(wedge)
  (@tess.measure(rod).centre.x, @tess.measure(wedge).volume)
}

///|
test "a sketch follows the curves, points and corners of what changed before it" {
  for
    corner in [
      "{\"type\":\"sketch_point\",\"sketch\":1,\"point\":\"q2\"}", "{\"type\":\"vertex\",\"body\":\"A\",\"at\":[30,20,5]}",
    ] {
    let model = plate_and_copy(corner)
    for width in [30.0, 36.0, 28.0, 30.0] {
      model.design.set_parameter("w", "\{width} mm") |> ignore
      model.update()
      let (at, volume) = rod_and_wedge(model)
      assert_true((at - width).abs() < 1.0e-6)
      assert_true((volume - width * 9.0).abs() < 1.0e-6)
      let said = model.features().iter().flat_map(f => f.notes.iter()).collect()
      @debug.assert_eq(
        said,
        if width == 30.0 || !corner.contains("vertex") {
          []
        } else {
          ["projected vertex of A was re-found on the nearest geometry"]
        },
      )
    }
  }
}

///|
test "a corner that went too far is said to be drawn as it was saved" {
  let model = plate_and_copy(
    "{\"type\":\"vertex\",\"body\":\"A\",\"at\":[30,20,5]}",
  )
  model.design.set_parameter("w", "90 mm") |> ignore
  model.update()
  let (at, volume) = rod_and_wedge(model)
  assert_true((at - 30.0).abs() < 1.0e-6)
  assert_true((volume - 810.0).abs() < 1.0e-6)
  @debug.assert_eq(model.features()[2].notes, [
    "it lies on a face or holds outlines of bodies that have changed since the design was opened; it is drawn as it was saved",
    "the face or outlines it was drawn on are not as they were saved; it is drawn as it was saved",
  ])
}

///|
test "a file saved with older copies follows what they were taken from when it is opened" {
  for
    corner in [
      "{\"type\":\"sketch_point\",\"sketch\":1,\"point\":\"q2\"}", "{\"type\":\"vertex\",\"body\":\"A\",\"at\":[30,20,5]}",
    ] {
    let model = plate_and_copy(corner, width=36)
    let (at, volume) = rod_and_wedge(model)
    assert_true((at - 36.0).abs() < 1.0e-6)
    assert_true((volume - 324.0).abs() < 1.0e-6)
  }
}
