// The numbers of faces that no role names, as SolidCraft 0.70.0 has them: sheets sewn of two, the walls of one
// chain, and steps that name by place. The points and names are read from the app.

///|
/// The names of the faces on which `points` lie.
fn names_at(
  model : Model,
  body : String,
  points : Array[@values.Vec3],
) -> Array[String] raise {
  let shape = body_named(model, body).shape
  let middles = faces_as_triangles(shape.brep.unwrap()).map(f => f.triangles)
  points.map(p => {
    let mut best = (@double.infinity, "")
    for i, own in middles {
      let mut sum = @values.vec3(0.0, 0.0, 0.0)
      let mut area = 0.0
      for t in own {
        let a = (t.1 - t.0).cross(t.2 - t.0).len() / 2.0
        sum = sum + (t.0 + t.1 + t.2).scale(a / 3.0)
        area += a
      }
      let far = (sum.scale(1.0 / area) - p).len()
      if far < best.0 {
        best = (far, shape.faces[i].name)
      }
    }
    best.1
  })
}

///|
test "numbers of faces: surface_extrude, surface_network, f485006" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"n006-edge-g2","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1.0,0.0,0.0],"y_dir":[0.0,0.0,1.0]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"type":"spline","degree":3,"pts":[1,2,3,4],"id":"c1","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[7.313999999999999,-5.48]},{"fixed":false,"id":"p3","pos":[15.847,-3.2880000000000003]},{"fixed":false,"id":"p4","pos":[24.38,0.0]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_extrude","sketch":1,"curves":["c1"],"extent":{"convention":"total_distance","direction":"positive","distance":"23"},"body_names":["Base"],"id":2,"suppressed":false,"name":"S2"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[2.57,-32.22,10.93],"x_dir":[0.6886567871593767,-0.5873746758605681,-0.42513858876490807],"y_dir":[0.32346197240730934,-0.27588978245558615,0.9051282673428017]}},"sketch":{"constraints":[],"counters":{"p":4,"c":99,"l":99,"a":99},"curves":[{"type":"arc","c":1,"a":2,"b":3,"id":"c1","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[16.241762527509138,-253.38889423076927]},{"fixed":false,"id":"p2","pos":[32.483525055018276,0.0]},{"fixed":false,"id":"p3","pos":[0.0,0.0]}]},"id":3,"suppressed":false,"name":"S3"},{"type":"surface_network","u":[{"body":"Base","edges":[[0.0,-23,0.0]],"continuity":"g2","strength":"2"},{"sketch":3,"curves":["c1"]}],"v":[],"operation":"new_body","body_names":["Net"],"id":4,"suppressed":false,"name":"S4"}]}
      ),
    ),
  )
  let points = [
    @values.vec3(20.099280699497534, -11.5, -1.6074177349775383),
    @values.vec3(11.655790470661524, -11.5, -4.765559121421991),
    @values.vec3(3.398192610408728, -11.5, -3.13248445067582),
  ]
  assert_eq(names_at(model, "Base", points), [
    "F2:face:0", "F2:face:1", "F2:face:2",
  ])
}

///|
test "numbers of faces: surface_loft, surface_loft, stitch, surface_fair, f496378" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"r078-two","units":"mm","next_id":9,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"pts":[1,2,3,4]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,-1.01]},{"fixed":false,"id":"p2","pos":[6.0,-2.89]},{"fixed":false,"id":"p3","pos":[12.0,2.19]},{"fixed":false,"id":"p4","pos":[18.0,-0.6]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,12],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"pts":[1,2,3,4]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,-1.01]},{"fixed":false,"id":"p2","pos":[6.0,-2.89]},{"fixed":false,"id":"p3","pos":[12.0,2.19]},{"fixed":false,"id":"p4","pos":[18.0,-0.6]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"surface_loft","sections":[{"sketch":1,"curves":["c1"]},{"sketch":2,"curves":["c1"]}],"body_names":["A"],"id":3,"suppressed":false,"name":"S3"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,12],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"pts":[1,2,3,4]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,-1.01]},{"fixed":false,"id":"p2","pos":[6.0,-2.89]},{"fixed":false,"id":"p3","pos":[12.0,2.19]},{"fixed":false,"id":"p4","pos":[18.0,-0.6]}]},"id":4,"suppressed":false,"name":"S4"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,24],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"pts":[1,2,3,4]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,-1.01]},{"fixed":false,"id":"p2","pos":[6.0,-2.89]},{"fixed":false,"id":"p3","pos":[12.0,2.19]},{"fixed":false,"id":"p4","pos":[18.0,-0.6]}]},"id":5,"suppressed":false,"name":"S5"},{"type":"surface_loft","sections":[{"sketch":4,"curves":["c1"]},{"sketch":5,"curves":["c1"]}],"body_names":["B"],"id":6,"suppressed":false,"name":"S6"},{"type":"stitch","bodies":["A","B"],"tolerance":"0","id":7,"suppressed":false,"name":"S7"},{"type":"surface_fair","body":"A","faces":[[6,-2.89,24]],"strength":1,"iterations":20,"tolerance":"10","keep_edges":false,"id":8,"suppressed":false,"name":"S8"}]}
      ),
    ),
  )
  let points = [
    @values.vec3(9.121031514184878, -0.44950291841507006, 18.0),
    @values.vec3(9.121031514184878, -0.44950291841507006, 6.0),
  ]
  assert_eq(names_at(model, "A", points), ["F7:face:0", "F7:face:1"])
}

///|
test "numbers of faces: surface_from_net, surface_from_net, stitch, edit_face, f496555" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"e055-pool","units":"mm","next_id":5,"params":[],"features":[{"type":"surface_from_net","net":{"degree":{"u":2,"v":2},"control_points":[[[0.64,0.88,-2.6],[0.99,3.56,-0.57],[-0.34,8.85,2.48]],[[4.57,0.07,-0.35],[4.74,4.62,-1.62],[4.09,8.6,1.82]],[[7.53,-0.7,-0.77],[7.65,4.19,2.02],[7.96,7.79,1.63]],[[11.29,-0.77,-2.29],[11.25,4.49,2.06],[12.15,8.36,-2.09]],[[15.65,-0.5,0.44],[15.99,3.58,2.53],[15.24,8.68,-1.13]]]},"body_names":["A"],"id":1,"suppressed":false,"name":"S1"},{"type":"surface_from_net","net":{"degree":{"u":2,"v":2},"control_points":[[[31.92,-0.91,-2.54],[32.41,3.88,2.02],[31.97,7.55,-1.37]],[[28.66,0.5,1.45],[28.02,4.16,-0.28],[28.96,8.43,-1.6]],[[23.98,0.1,-0.59],[24.23,3.57,2.02],[23.9,7.47,-0.09]],[[20.01,-0.22999999999999998,3.17],[20.73,2.67,2.9999999999999996],[18.33,9.0,-0.16999999999999993]],[[15.65,-0.5,0.44],[15.99,3.58,2.53],[15.24,8.68,-1.13]]]},"body_names":["B"],"id":2,"suppressed":false,"name":"S2"},{"type":"stitch","bodies":["A","B"],"tolerance":"0","id":3,"suppressed":false,"name":"S3"},{"type":"edit_face","body":"A","face":[25.389464,4.6418159999999995,0.4408800000000001],"field":{"degree":{"u":1,"v":1},"count":{"u":2,"v":2},"knots":{"u":[0.0,0.0,1.0,1.0],"v":[0.0,0.0,1.0,1.0]},"vectors":[[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0],[0.0,0.0,0.0]]},"made_on":{"degree":{"u":2,"v":2},"count":{"u":3,"v":5}},"id":4,"suppressed":false,"name":"S4"}]}
      ),
    ),
  )
  let points = [
    @values.vec3(23.64150767882664, 4.0636896843871195, 0.5203857726167492),
    @values.vec3(8.167595422290947, 4.067716775647781, 0.14667269777174494),
  ]
  assert_eq(names_at(model, "A", points), ["F3:face:0", "F3:face:1"])
}

///|
test "numbers of faces: surface_from_net, surface_from_net, stitch, surface_rebuild, f495127" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"r027-twonet","units":"mm","next_id":5,"params":[],"features":[{"type":"surface_from_net","net":{"degree":{"u":2,"v":2},"control_points":[[[-0.44,-0.55,1.14],[-0.33,3.55,0.09],[0.19,8.69,2.52],[0.56,12.2,-0.17],[-0.95,16.57,0.46]],[[4.05,-0.38,1.53],[3.49,3.3,2.11],[3.47,8.36,-0.46],[3.77,11.39,-2.3],[4.24,15.57,2.15]],[[7.7,-0.68,-2.02],[8.89,3.96,0.97],[7.86,8.25,-0.68],[8.02,11.81,-0.17],[8.61,15.7,-1.78]],[[12.57,-0.25,0.02],[12.08,3.35,2.71],[12.14,7.31,-0.41],[11.58,11.02,-0.22],[11.62,15.76,-1.58]],[[16.8,-0.2,0.9],[16.68,4.31,1.25],[16.24,8.94,-1.54],[16.52,12.48,-2.24],[15.62,15.85,-2.52]]]},"body_names":["A"],"id":1,"suppressed":false,"name":"S1"},{"type":"surface_from_net","net":{"degree":{"u":2,"v":2},"control_points":[[[31.32,16.27,-1.38],[27.619999999999997,16.58,-2.0],[24.66,15.7,-0.41],[19.619999999999997,15.94,-3.46],[15.62,15.85,-2.52]],[[32.980000000000004,11.16,1.8],[27.35,11.32,0.62],[24.759999999999998,11.78,0.73],[21.46,13.940000000000001,-4.260000000000001],[16.52,12.48,-2.24]],[[31.66,8.95,-1.91],[27.55,7.57,-0.96],[23.32,8.1,-0.14],[20.339999999999996,10.57,-2.67],[16.24,8.94,-1.54]],[[32.25,3.87,-0.68],[27.33,4.82,1.44],[23.31,3.37,2.35],[21.28,5.27,-0.20999999999999996],[16.68,4.31,1.25]],[[31.11,-0.9,1.06],[28.05,0.96,2.42],[24.34,0.28,1.41],[21.03,-0.15000000000000002,1.78],[16.8,-0.2,0.9]]]},"body_names":["B"],"id":2,"suppressed":false,"name":"S2"},{"type":"stitch","bodies":["A","B"],"tolerance":"0","id":3,"suppressed":false,"name":"S3"},{"type":"surface_rebuild","body":"A","faces":[[6.615428000000002,9.261692000000002,-0.6442120000000001],[22.874332000000003,9.928648,-0.8853880000000003]],"degree":{"u":3,"v":2},"spans":{"u":3,"v":6},"tolerance":"5","continuity":"g0","id":4,"suppressed":false,"name":"S4"}]}
      ),
    ),
  )
  let points = [
    @values.vec3(24.269494520344836, 8.206414415896687, -0.3138293052786971),
    @values.vec3(8.06855831805073, 7.612335628090264, 0.026919216515027905),
  ]
  assert_eq(names_at(model, "A", points), ["F3:face:0", "F1:face:0"])
}

///|
test "numbers of faces: surface_extrude, surface_fair, f496307" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"r007-walls","units":"mm","next_id":4,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":7,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"control":true,"pts":[1,2,3,4,5]},{"id":"c2","construction":false,"type":"line","a":5,"b":6}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.57]},{"fixed":false,"id":"p2","pos":[6.0,-0.78]},{"fixed":false,"id":"p3","pos":[12.0,-0.93]},{"fixed":false,"id":"p4","pos":[18.0,2.39]},{"fixed":false,"id":"p5","pos":[24.0,-0.64]},{"fixed":false,"id":"p6","pos":[31.0,-2.16]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_extrude","sketch":1,"curves":["c1","c2"],"extent":{"type":"distance","distance":"10"},"body_names":["A"],"id":2,"suppressed":false,"name":"S2"},{"type":"surface_fair","body":"A","faces":[[9.607272,-0.49755878,5]],"strength":1,"iterations":1,"tolerance":"10","id":3,"suppressed":false,"name":"S3"}]}
      ),
    ),
  )
  let points = [
    @values.vec3(27.5, -1.4, 5.0),
    @values.vec3(18.053661540744482, 0.5658143556508572, 5.0),
    @values.vec3(5.990344769845444, -0.2291190170601759, 5.0),
  ]
  assert_eq(names_at(model, "A", points), [
    "F2:side:c2", "F2:face:1", "F2:face:2",
  ])
}

///|
/// A turned chain: its order isn't known, so the face keeps the name it had, which SolidCraft does not find.
test "numbers of faces: surface_revolve, surface_fair, f496325" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"r025-rsheet","units":"mm","next_id":4,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":8,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"pts":[1,2,3,4,5]},{"id":"c2","construction":false,"type":"line","a":5,"b":6},{"id":"c3","construction":false,"type":"line","a":6,"b":7},{"id":"c4","construction":false,"type":"line","a":7,"b":1}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[8.13,0.0]},{"fixed":false,"id":"p2","pos":[6.29,5.0]},{"fixed":false,"id":"p3","pos":[9.98,10.0]},{"fixed":false,"id":"p4","pos":[8.36,15.0]},{"fixed":false,"id":"p5","pos":[9.7,20.0]},{"fixed":false,"id":"p6","pos":[16.0,20.0]},{"fixed":false,"id":"p7","pos":[16.0,0.0]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_revolve","sketch":1,"curves":["c1","c2","c3","c4"],"axis":{"type":"sketch_axis","axis":"y"},"angle":"360","body_names":["A"],"whole_curves":true,"faced":true,"id":2,"suppressed":false,"name":"S2"},{"type":"surface_fair","body":"A","faces":[[6.29,-0.0,5.0]],"strength":0.66,"iterations":2,"tolerance":"50","keep_edges":false,"id":3,"suppressed":false,"name":"S3"}]}
      ),
    ),
  )
  let points = [
    @values.vec3(4.523455546970335e-16, -2.294753152873051e-15, 10.0),
    @values.vec3(2.667818594118144e-15, 2.1574737814171283e-15, 0.0),
    @values.vec3(
      -0.28543657836852165, -5.4446137891257126e-14, 10.404033550634958,
    ),
    @values.vec3(2.2350469011032474e-16, 8.823380789589515e-16, 20.0),
  ]
  assert_eq(names_at(model, "A", points), [
    "F2:side:c3", "F2:face:1", "F2:face:0", "F2:face:3",
  ])
}

///|
/// A pick saved up to version 21 on the first span of a spline's sheet: found where it was picked, with a word; one
/// with the present name without.
test "an old number of a spline's wall is found with a word" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"r061-wall","units":"mm","next_id":4,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":7,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"control":true,"pts":[1,2,3,4,5,6]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.91]},{"fixed":false,"id":"p2","pos":[6.0,-0.49]},{"fixed":false,"id":"p3","pos":[12.0,2.18]},{"fixed":false,"id":"p4","pos":[18.0,0.22]},{"fixed":false,"id":"p5","pos":[24.0,0.64]},{"fixed":false,"id":"p6","pos":[30.0,2.55]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_extrude","sketch":1,"curves":["c1"],"extent":{"type":"distance","distance":"10"},"body_names":["A"],"id":2,"suppressed":false,"name":"S2"},{"type":"surface_fair","body":"A","faces":[[12.308181,1.264117867,5]],"strength":0.5,"iterations":5,"tolerance":"2","id":3,"suppressed":false,"name":"S3"}]}
      ),
    ),
  )
  guard model.run.document.features.last() is Some(last) else {
    fail("no steps")
  }
  model.set_marker(2)
  let finder = FaceFinder::new(model.run, last)
  let brep = body_named(model, "A").shape.brep.unwrap()
  let p = @faces.point_inside(brep, 0)
  for case in [("F2:face:0", 1), ("F2:face:2", 0)] {
    said_of_picks.val = []
    guard finder.locate(Some(0), case.0, p) is At(_, 0) else {
      fail("not found: \{case.0}")
    }
    assert_eq(said_of_picks.val.length(), case.1)
  }
  said_of_picks.val = []
}

///|
/// A turned sheet carried on past its arc: SolidCraft has six edges there and this package four, so the face keeps the
/// name it had up to version 21, and SolidCraft finds none of the rounds' faces instead of another.
test "a turned sheet that is extended keeps its face's old name" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"f433023","units":"mm","next_id":23,"params":[],"features":[{"id":1,"name":"sketch1","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":3,"s":1},"curves":[{"construction":false,"degree":3,"id":"s1","pts":[1,2,3],"type":"spline"}],"points":[{"fixed":true,"id":"origin","pos":[0,0]},{"fixed":false,"id":"p1","pos":[-15.5,14.0]},{"fixed":false,"id":"p2","pos":[0.0,14.0]},{"fixed":false,"id":"p3","pos":[15.5,13.5]}]}},{"id":2,"name":"surface_revolve2","type":"surface_revolve","suppressed":false,"sketch":1,"curves":["s1"],"whole_curves":true,"axis":{"type":"sketch_axis","axis":"x"},"angle":"150 deg","faced":true,"stays_surface":true,"body_names":["S"]},{"id":3,"name":"surface_extend3","type":"surface_extend","suppressed":false,"body":"S","edges":[[-15.5,3.6234666314352904,13.522961568046956]],"distance":"12","mode":"natural"},{"id":4,"name":"thicken4","type":"thicken","suppressed":false,"bodies":["S"],"thickness":"1.5","symmetric":false,"operation":"new_body","targets":[],"body_names":["T"]}]}
      ),
    ),
  )
  assert_eq(
    body_named(model, "T").shape.faces
    .map(f => f.name)
    .filter(n => n.contains("F3:face")),
    [],
  )
}
