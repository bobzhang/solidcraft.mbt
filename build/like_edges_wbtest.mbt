// Edges between the same two faces have the numbers SolidCraft gives them, and a name saved with
// another number than the pick's edge has goes by the pick, with a word. The designs are of this
// port's own; volumes, areas and centres are SolidCraft 0.70.0's.

///|
fn like_edge_body(
  text : String,
  name : String,
  marker? : Int32,
) -> (@tess.Measures, Array[String]) raise {
  let model = Model::open(@utf8.encode(text))
  if marker is Some(back) {
    // Worked out again, from what was kept.
    model.set_marker(back)
    model.set_marker(model.features().length())
  }
  guard model.features().last() is Some(last) else { fail("no steps") }
  match last.outcome {
    Failed(why) | NotCovered(why) => fail(why)
    _ => ()
  }
  guard body_named(model, name).shape.brep is Some(brep) else {
    fail("no exact body")
  }
  (@tess.measure(brep), last.notes)
}

///|
fn like_edge_agrees(
  m : @tess.Measures,
  volume : Double,
  area : Double,
  centre : @values.Vec3,
) -> Unit raise {
  assert_true((m.volume / volume - 1.0).abs() < 1.0e-6)
  assert_true((m.area / area - 1.0).abs() < 5.0e-8)
  assert_true((m.centre - centre).len() < 3.0e-6)
}

///|
fn numbers_said(notes : Array[String]) -> Bool {
  notes.any(n => n.contains("was found by geometry"))
}

///|
test "a round beside a turned skin picked in SolidCraft" {
  let (m, notes) = like_edge_body(
    (
      #|{"format":"solidcraft/99","name":"r007-revolved-thicken","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":3,"c":99,"l":99,"a":99},"curves":[{"type":"line","a":1,"b":2,"id":"c1","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[14.94,0.0]},{"fixed":false,"id":"p2","pos":[11.95,15.71]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_revolve","sketch":1,"curves":["c1"],"whole_curves":true,"faced":true,"stays_surface":true,"axis":{"type":"sketch_axis","axis":"y"},"angle":"200","body_names":["Sheet"],"id":2,"suppressed":false,"name":"S2"},{"type":"reverse_normal","body":"Sheet","id":3,"suppressed":false,"name":"S3"},{"type":"thicken","bodies":["Sheet"],"thickness":"1.5","operation":"new_body","body_names":["Slab"],"id":4,"suppressed":false,"name":"S4"},{"edges":[[-1.8192166449125102,-10.317290284238247,15.429547348206588]],"edge_names":["F4:blend(F2:side:c1~3)|F4:inner(F2:side:c1)"],"radius":"0.05","overflow":"keep_edges","turn":"auto","type":"fillet","id":6,"name":"Last","suppressed":false}]}
    ),
    "Slab",
  )
  like_edge_agrees(
    m,
    1064.09013255,
    1599.08413204,
    @values.vec3(-1.2523150158160508, -7.102231381634422, 7.4093140789450125),
  )
  assert_eq(numbers_said(notes), false)
}

///|
test "a round between two rims picked in SolidCraft" {
  let (m, notes) = like_edge_body(
    (
      #|{"format":"solidcraft/99","name":"b031-four","units":"mm","next_id":4,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,4],"x_dir":[1,0,0],"y_dir":[0,-1,0]}},"sketch":{"constraints":[],"counters":{"p":15,"c":99,"l":99,"a":99},"curves":[{"type":"arc","c":1,"a":2,"b":3,"id":"c1","construction":false},{"type":"spline","degree":3,"pts":[4,5,6,7],"id":"c2","construction":false},{"type":"spline","degree":3,"pts":[8,9,10,11],"id":"c3","construction":false},{"type":"arc","c":12,"a":13,"b":14,"id":"c4","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[19.328557627011612,20.288486266258907]},{"fixed":false,"id":"p2","pos":[0.0,0.0]},{"fixed":false,"id":"p3","pos":[36.1,-2.16]},{"fixed":false,"id":"p4","pos":[36.1,-2.16]},{"fixed":false,"id":"p5","pos":[34.91709172508056,4.304810748438589]},{"fixed":false,"id":"p6","pos":[33.15775503504834,11.762786449063155]},{"fixed":false,"id":"p7","pos":[31.35,19.21]},{"fixed":false,"id":"p8","pos":[31.35,19.21]},{"fixed":false,"id":"p9","pos":[21.958259106635914,28.175620335030523]},{"fixed":false,"id":"p10","pos":[10.049855463981551,25.745572201018316]},{"fixed":false,"id":"p11","pos":[-1.98,21.67]},{"fixed":false,"id":"p12","pos":[-181.6348179605716,-5.670617884722276]},{"fixed":false,"id":"p13","pos":[0.0,0.0]},{"fixed":false,"id":"p14","pos":[-1.98,21.67]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_boundary","sketch":1,"curves":["c1","c2","c3","c4"],"body_names":["Net"],"samples":8,"orders":["g2","g1","g0","g2"],"id":2,"suppressed":false,"name":"S2"},{"type":"thicken","bodies":["Net"],"thickness":"-0.5","operation":"new_body","body_names":["Slab"],"id":3,"suppressed":false,"name":"S3"},{"edges":[[5.447672234094257e-17,1.7442095747888841e-15,4.25]],"edge_names":["F3:blend(F2:face:0~1)|F3:blend(F2:face:0~2)"],"radius":"0.05","overflow":"keep_edges","turn":"auto","type":"fillet","id":5,"name":"Last","suppressed":false}]}
    ),
    "Slab",
  )
  like_edge_agrees(
    m,
    532.216073465,
    2189.49805405,
    @values.vec3(16.837206961331187, -9.60572987791329, 4.250000000000001),
  )
  assert_eq(numbers_said(notes), false)
}

///|
test "a round on a turned sheet of several faces picked in SolidCraft" {
  let (m, notes) = like_edge_body(
    (
      #|{"format":"solidcraft/99","name":"thin5","units":"mm","next_id":4,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":6,"c":99,"l":99,"a":99},"curves":[{"type":"spline","degree":3,"pts":[1,2,3,4,5],"id":"c1","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[12.62,2.69]},{"fixed":false,"id":"p2","pos":[11.62,6.69]},{"fixed":false,"id":"p3","pos":[11.99,11.69]},{"fixed":false,"id":"p4","pos":[13.09,15.69]},{"fixed":false,"id":"p5","pos":[12.15,21.69]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_revolve","sketch":1,"curves":["c1"],"axis":{"type":"sketch_axis","axis":"y"},"angle":"200","body_names":["Sheet"],"id":2,"suppressed":false,"name":"S2","whole_curves":true,"symmetric":true},{"type":"thicken","bodies":["Sheet"],"thickness":"0.8","operation":"new_body","body_names":["Slab"],"id":3,"suppressed":false,"name":"S3"},{"edges":[[11.856488453874492,-3.871138404417586e-15,2.451148332781517]],"edge_names":["F3:blend(F2:face:0~2)|F3:inner(F2:face:0)"],"radius":"0.05","overflow":"keep_edges","turn":"auto","type":"fillet","id":5,"name":"Last","suppressed":false}]}
    ),
    "Slab",
  )
  like_edge_agrees(
    m,
    646.323108421,
    1713.12049423,
    @values.vec3(6.730677347274354, -1.4723582962918982e-15, 12.239336854636015),
  )
  assert_eq(numbers_said(notes), true)
}

///|
test "a round beside another turned skin picked in SolidCraft" {
  let (m, notes) = like_edge_body(
    (
      #|{"format":"solidcraft/99","name":"o007-line-reverse","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":3,"c":99,"l":99,"a":99},"curves":[{"type":"line","a":1,"b":2,"id":"c1","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[14.84,1.54]},{"fixed":false,"id":"p2","pos":[8.02,-4.22]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_revolve","sketch":1,"curves":["c1"],"axis":{"type":"sketch_axis","axis":"y"},"angle":"200","body_names":["Sheet"],"id":2,"suppressed":false,"name":"S2"},{"type":"reverse_normal","body":"Sheet","id":3,"suppressed":false,"name":"S3"},{"type":"thicken","bodies":["Sheet"],"thickness":"-1.14","operation":"new_body","body_names":["Slab"],"id":4,"suppressed":false,"name":"S4"},{"edges":[[-2.704669762198684,-15.338944450427165,0.6690618538835906]],"edge_names":["F4:blend(F2:side:c1~2)|F4:inner(F2:side:c1)"],"radius":"0.05","overflow":"keep_edges","turn":"auto","type":"fillet","id":6,"name":"Last","suppressed":false}]}
    ),
    "Slab",
  )
  like_edge_agrees(
    m,
    419.067954267,
    848.337794877,
    @values.vec3(-1.1885072860561783, -6.740359763925076, -1.5026695082441488),
  )
  assert_eq(numbers_said(notes), false)
}

///|
test "a round on a turned sheet of three faces picked in SolidCraft" {
  let (m, notes) = like_edge_body(
    (
      #|{"format":"solidcraft/99","name":"o009-spline-thicken","units":"mm","next_id":4,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"type":"spline","degree":3,"pts":[1,2,3,4],"id":"c1","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[12.01,-1.97]},{"fixed":false,"id":"p2","pos":[13.86,2.03]},{"fixed":false,"id":"p3","pos":[13.29,7.03]},{"fixed":false,"id":"p4","pos":[11.46,12.03]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_revolve","sketch":1,"curves":["c1"],"axis":{"type":"sketch_axis","axis":"y"},"angle":"200","body_names":["Sheet"],"symmetric":true,"stays_surface":true,"id":2,"suppressed":false,"name":"S2"},{"type":"thicken","bodies":["Sheet"],"thickness":"1.14","operation":"new_body","body_names":["Slab"],"id":3,"suppressed":false,"name":"S3"},{"edges":[[11.036925509376879,-4.8389230055219826e-15,-1.3760925697564035]],"edge_names":["F3:blend(F2:face:0~2)|F3:inner(F2:face:0)"],"radius":"0.05","overflow":"keep_edges","turn":"auto","type":"fillet","id":5,"name":"Last","suppressed":false}]}
    ),
    "Slab",
  )
  like_edge_agrees(
    m,
    712.950452807,
    1373.32969613,
    @values.vec3(7.092667821918917, 1.3629025316122584e-14, 4.9126737592046315),
  )
  assert_eq(numbers_said(notes), true)
}

///|
test "a round on a rebuilt sheet picked in SolidCraft" {
  let (m, notes) = like_edge_body(
    (
      #|{"format":"solidcraft/99","name":"r066-wall","units":"mm","next_id":6,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":6,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"control":true,"pts":[1,2,3,4,5]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,-0.09]},{"fixed":false,"id":"p2","pos":[6.0,-1.59]},{"fixed":false,"id":"p3","pos":[12.0,-2.84]},{"fixed":false,"id":"p4","pos":[18.0,-1.54]},{"fixed":false,"id":"p5","pos":[24.0,-2.77]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_extrude","sketch":1,"curves":["c1"],"extent":{"type":"distance","distance":"10"},"body_names":["A"],"id":2,"suppressed":false,"name":"S2"},{"type":"reverse_normal","body":"A","faces":[],"id":3,"suppressed":false,"name":"S3"},{"type":"surface_rebuild","body":"A","faces":[[9.607272,-2.0787907,5]],"degree":{"u":3,"v":1},"spans":{"u":2,"v":1},"tolerance":"1e-06","continuity":"g0","id":4,"suppressed":false,"name":"S4"},{"type":"thicken","bodies":["A"],"thickness":"0.5","operation":"new_body","id":5,"suppressed":false,"name":"S5"},{"edges":[[0.12126781251816594,0.395071250072666,5.0]],"edge_names":["F5:blend(F2:face:1~2)|F5:inner(F2:face:1)"],"radius":"0.05","overflow":"keep_edges","turn":"auto","type":"fillet","id":7,"name":"Last","suppressed":false}]}
    ),
    "Body1",
  )
  like_edge_agrees(
    m,
    121.302294566,
    519.276684102,
    @values.vec3(12.007706296701736, -1.5420675649622397, 5.000000000000001),
  )
  // the sheet's faces have SolidCraft's numbers, so nothing is in doubt
  assert_eq(numbers_said(notes), false)
}

///|
test "a round on a faired sheet picked in SolidCraft" {
  let (m, notes) = like_edge_body(
    (
      #|{"format":"solidcraft/99","name":"r015-wall","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":9,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"control":true,"pts":[1,2,3,4,5,6,7,8]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,2.04]},{"fixed":false,"id":"p2","pos":[6.0,0.38]},{"fixed":false,"id":"p3","pos":[12.0,0.02]},{"fixed":false,"id":"p4","pos":[18.0,0.82]},{"fixed":false,"id":"p5","pos":[24.0,1.29]},{"fixed":false,"id":"p6","pos":[30.0,2.06]},{"fixed":false,"id":"p7","pos":[36.0,1.68]},{"fixed":false,"id":"p8","pos":[42.0,-2.01]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_extrude","sketch":1,"curves":["c1"],"extent":{"type":"distance","distance":"10"},"body_names":["A"],"id":2,"suppressed":false,"name":"S2"},{"type":"surface_fair","body":"A","faces":[[17.0983125,0.666976875,5]],"strength":0.8,"iterations":5,"tolerance":"0.0001","keep_edges":false,"id":3,"suppressed":false,"name":"S3"},{"type":"thicken","bodies":["A"],"thickness":"0.5","operation":"new_body","id":4,"suppressed":false,"name":"S4"},{"edges":[[41.73807011130285,-2.4359022580441425,5.0]],"edge_names":["F4:blend(F2:face:0~2)|F4:inner(F2:face:0)"],"radius":"0.05","overflow":"keep_edges","turn":"auto","type":"fillet","id":6,"name":"Last","suppressed":false}]}
    ),
    "Body1",
  )
  like_edge_agrees(
    m,
    214.993692732,
    912.780553651,
    @values.vec3(21.160984982439356, 0.593721711546065, 5.0000000000000036),
  )
  // the sheet's faces have SolidCraft's numbers, so nothing is in doubt
  assert_eq(numbers_said(notes), false)
}

///|
test "a pick saved with the number of version 21: f487407_E2" {
  let (m, notes) = like_edge_body(
    (
      #|{"format":"solidcraft/99","name":"r007-revolved-thicken","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":3,"c":99,"l":99,"a":99},"curves":[{"type":"line","a":1,"b":2,"id":"c1","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[14.94,0.0]},{"fixed":false,"id":"p2","pos":[11.95,15.71]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_revolve","sketch":1,"curves":["c1"],"whole_curves":true,"faced":true,"stays_surface":true,"axis":{"type":"sketch_axis","axis":"y"},"angle":"200","body_names":["Sheet"],"id":2,"suppressed":false,"name":"S2"},{"type":"reverse_normal","body":"Sheet","id":3,"suppressed":false,"name":"S3"},{"type":"thicken","bodies":["Sheet"],"thickness":"1.5","operation":"new_body","body_names":["Slab"],"id":4,"suppressed":false,"name":"S4"},{"edges":[[-1.8192166449125102,-10.317290284238247,15.429547348206588]],"edge_names":["F4:blend(F2:side:c1~2)|F4:inner(F2:side:c1)"],"radius":"0.05","overflow":"keep_edges","turn":"auto","type":"fillet","id":6,"name":"Last","suppressed":false}]}
    ),
    "Slab",
    marker=4,
  )
  like_edge_agrees(
    m,
    1064.09013255,
    1599.08413204,
    @values.vec3(-1.2523150158160508, -7.102231381634422, 7.4093140789450125),
  )
  assert_eq(numbers_said(notes), true)
}

///|
test "a pick saved with the number of version 21: f487407_E8" {
  let (m, notes) = like_edge_body(
    (
      #|{"format":"solidcraft/99","name":"r007-revolved-thicken","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":3,"c":99,"l":99,"a":99},"curves":[{"type":"line","a":1,"b":2,"id":"c1","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[14.94,0.0]},{"fixed":false,"id":"p2","pos":[11.95,15.71]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_revolve","sketch":1,"curves":["c1"],"whole_curves":true,"faced":true,"stays_surface":true,"axis":{"type":"sketch_axis","axis":"y"},"angle":"200","body_names":["Sheet"],"id":2,"suppressed":false,"name":"S2"},{"type":"reverse_normal","body":"Sheet","id":3,"suppressed":false,"name":"S3"},{"type":"thicken","bodies":["Sheet"],"thickness":"1.5","operation":"new_body","body_names":["Slab"],"id":4,"suppressed":false,"name":"S4"},{"edges":[[-2.3384246961366326,-13.261865465744751,-0.28045265179342493]],"edge_names":["F4:blend(F2:side:c1~3)|F4:inner(F2:side:c1)"],"radius":"0.05","overflow":"keep_edges","turn":"auto","type":"fillet","id":6,"name":"Last","suppressed":false}]}
    ),
    "Slab",
    marker=4,
  )
  like_edge_agrees(
    m,
    1064.08454084,
    1598.8599196,
    @values.vec3(-1.2523092574438512, -7.102198724282847, 7.409644040193207),
  )
  assert_eq(numbers_said(notes), true)
}

///|
test "a pick saved with the number of version 21: f488431_E0" {
  let (m, notes) = like_edge_body(
    (
      #|{"format":"solidcraft/99","name":"b031-four","units":"mm","next_id":4,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,4],"x_dir":[1,0,0],"y_dir":[0,-1,0]}},"sketch":{"constraints":[],"counters":{"p":15,"c":99,"l":99,"a":99},"curves":[{"type":"arc","c":1,"a":2,"b":3,"id":"c1","construction":false},{"type":"spline","degree":3,"pts":[4,5,6,7],"id":"c2","construction":false},{"type":"spline","degree":3,"pts":[8,9,10,11],"id":"c3","construction":false},{"type":"arc","c":12,"a":13,"b":14,"id":"c4","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[19.328557627011612,20.288486266258907]},{"fixed":false,"id":"p2","pos":[0.0,0.0]},{"fixed":false,"id":"p3","pos":[36.1,-2.16]},{"fixed":false,"id":"p4","pos":[36.1,-2.16]},{"fixed":false,"id":"p5","pos":[34.91709172508056,4.304810748438589]},{"fixed":false,"id":"p6","pos":[33.15775503504834,11.762786449063155]},{"fixed":false,"id":"p7","pos":[31.35,19.21]},{"fixed":false,"id":"p8","pos":[31.35,19.21]},{"fixed":false,"id":"p9","pos":[21.958259106635914,28.175620335030523]},{"fixed":false,"id":"p10","pos":[10.049855463981551,25.745572201018316]},{"fixed":false,"id":"p11","pos":[-1.98,21.67]},{"fixed":false,"id":"p12","pos":[-181.6348179605716,-5.670617884722276]},{"fixed":false,"id":"p13","pos":[0.0,0.0]},{"fixed":false,"id":"p14","pos":[-1.98,21.67]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_boundary","sketch":1,"curves":["c1","c2","c3","c4"],"body_names":["Net"],"samples":8,"orders":["g2","g1","g0","g2"],"id":2,"suppressed":false,"name":"S2"},{"type":"thicken","bodies":["Net"],"thickness":"-0.5","operation":"new_body","body_names":["Slab"],"id":3,"suppressed":false,"name":"S3"},{"edges":[[5.447672234094257e-17,1.7442095747888841e-15,4.25]],"edge_names":["F3:blend(F2:face:0~1)|F3:blend(F2:face:0~3)"],"radius":"0.05","overflow":"keep_edges","turn":"auto","type":"fillet","id":5,"name":"Last","suppressed":false}]}
    ),
    "Slab",
    marker=3,
  )
  like_edge_agrees(
    m,
    532.216073465,
    2189.49805405,
    @values.vec3(16.837206961331187, -9.60572987791329, 4.250000000000001),
  )
  assert_eq(numbers_said(notes), true)
}

///|
test "a pick saved with the number of version 21: f488431_E9" {
  let (m, notes) = like_edge_body(
    (
      #|{"format":"solidcraft/99","name":"b031-four","units":"mm","next_id":4,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,4],"x_dir":[1,0,0],"y_dir":[0,-1,0]}},"sketch":{"constraints":[],"counters":{"p":15,"c":99,"l":99,"a":99},"curves":[{"type":"arc","c":1,"a":2,"b":3,"id":"c1","construction":false},{"type":"spline","degree":3,"pts":[4,5,6,7],"id":"c2","construction":false},{"type":"spline","degree":3,"pts":[8,9,10,11],"id":"c3","construction":false},{"type":"arc","c":12,"a":13,"b":14,"id":"c4","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[19.328557627011612,20.288486266258907]},{"fixed":false,"id":"p2","pos":[0.0,0.0]},{"fixed":false,"id":"p3","pos":[36.1,-2.16]},{"fixed":false,"id":"p4","pos":[36.1,-2.16]},{"fixed":false,"id":"p5","pos":[34.91709172508056,4.304810748438589]},{"fixed":false,"id":"p6","pos":[33.15775503504834,11.762786449063155]},{"fixed":false,"id":"p7","pos":[31.35,19.21]},{"fixed":false,"id":"p8","pos":[31.35,19.21]},{"fixed":false,"id":"p9","pos":[21.958259106635914,28.175620335030523]},{"fixed":false,"id":"p10","pos":[10.049855463981551,25.745572201018316]},{"fixed":false,"id":"p11","pos":[-1.98,21.67]},{"fixed":false,"id":"p12","pos":[-181.6348179605716,-5.670617884722276]},{"fixed":false,"id":"p13","pos":[0.0,0.0]},{"fixed":false,"id":"p14","pos":[-1.98,21.67]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_boundary","sketch":1,"curves":["c1","c2","c3","c4"],"body_names":["Net"],"samples":8,"orders":["g2","g1","g0","g2"],"id":2,"suppressed":false,"name":"S2"},{"type":"thicken","bodies":["Net"],"thickness":"-0.5","operation":"new_body","body_names":["Slab"],"id":3,"suppressed":false,"name":"S3"},{"edges":[[-1.980000000000008,-21.669999999999995,4.25]],"edge_names":["F3:blend(F2:face:0~1)|F3:blend(F2:face:0~2)"],"radius":"0.05","overflow":"keep_edges","turn":"auto","type":"fillet","id":5,"name":"Last","suppressed":false}]}
    ),
    "Slab",
    marker=3,
  )
  like_edge_agrees(
    m,
    532.215916605,
    2189.49115106,
    @values.vec3(16.837212601358672, -9.605725258141838, 4.250000000000001),
  )
  assert_eq(numbers_said(notes), true)
}

///|
test "a name without a pick on it says so where its number was another one" {
  let (m, notes) = like_edge_body(
    (
      #|{"format":"solidcraft/99","name":"r007-revolved-thicken","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":3,"c":99,"l":99,"a":99},"curves":[{"type":"line","a":1,"b":2,"id":"c1","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[14.94,0.0]},{"fixed":false,"id":"p2","pos":[11.95,15.71]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_revolve","sketch":1,"curves":["c1"],"whole_curves":true,"faced":true,"stays_surface":true,"axis":{"type":"sketch_axis","axis":"y"},"angle":"200","body_names":["Sheet"],"id":2,"suppressed":false,"name":"S2"},{"type":"reverse_normal","body":"Sheet","id":3,"suppressed":false,"name":"S3"},{"type":"thicken","bodies":["Sheet"],"thickness":"1.5","operation":"new_body","body_names":["Slab"],"id":4,"suppressed":false,"name":"S4"},{"edges":[[1000.0,1000.0,1000.0]],"edge_names":["F4:blend(F2:side:c1~3)|F4:inner(F2:side:c1)"],"radius":"0.05","overflow":"keep_edges","turn":"auto","type":"fillet","id":6,"name":"Last","suppressed":false}]}
    ),
    "Slab",
  )
  like_edge_agrees(
    m,
    1064.09013255,
    1599.08413204,
    @values.vec3(-1.2523150158160508, -7.102231381634422, 7.4093140789450125),
  )
  assert_eq(notes.filter(n => n.has_prefix(FITS_NOT)).length(), 1)
  assert_eq(numbers_said(notes), false)
}

///|
/// The edge is 0.3 long and the faces beside it at most 3 wide: no round of 200 has room there, and SolidCraft
/// refuses it too.
test "a round that can't be made is refused, not made elsewhere" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"x002-line-arc-spline-thick","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":4,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"pts":[1,2,3]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[-6.0,-1.929]},{"fixed":false,"id":"p2","pos":[-2.0,1.34]},{"fixed":false,"id":"p3","pos":[2.0,0.209]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"arc","c":3,"a":2,"b":4}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[0.0,6.295]},{"fixed":false,"id":"p3","pos":[-25.453,6.295]},{"fixed":false,"id":"p4","pos":[-44.666411,22.989312]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"surface_sweep","sketch":1,"curves":["c1"],"stays_surface":true,"whole_curves":true,"path_sketch":2,"path":["c1","c2"],"body_names":["A"],"id":3,"suppressed":false,"name":"S3"},{"type":"thicken","bodies":["A"],"thickness":"-0.3","operation":"new_body","body_names":["K"],"id":4,"suppressed":false,"name":"S4"},{"edges":[[-40.049595251278774,-1.8340647781536146,18.977813666392166]],"edge_names":["F4:blend(F3:face:0~1)|F4:blend(F3:face:0~2)"],"radius":"200","overflow":"keep_edges","turn":"auto","type":"fillet","id":6,"name":"Last","suppressed":false}]}
      ),
    ),
  )
  guard model.features().last()
    is Some({ outcome: Failed(_) | NotCovered(_), .. }) else {
    fail("made")
  }
  let shape = body_named(model, "K").shape
  assert_eq(shape.faces.length(), 10)
  assert_eq(shape.faces.filter(f => f.name.has_prefix("F6:")).length(), 0)
}

///|
test "every edge and face is found by its name, and by the one of version 21 with a word" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"r007-revolved-thicken","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":3,"c":99,"l":99,"a":99},"curves":[{"type":"line","a":1,"b":2,"id":"c1","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[14.94,0.0]},{"fixed":false,"id":"p2","pos":[11.95,15.71]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_revolve","sketch":1,"curves":["c1"],"whole_curves":true,"faced":true,"stays_surface":true,"axis":{"type":"sketch_axis","axis":"y"},"angle":"200","body_names":["Sheet"],"id":2,"suppressed":false,"name":"S2"},{"type":"reverse_normal","body":"Sheet","id":3,"suppressed":false,"name":"S3"},{"type":"thicken","bodies":["Sheet"],"thickness":"1.5","operation":"new_body","body_names":["Slab"],"id":4,"suppressed":false,"name":"S4"}]}
      ),
    ),
  )
  let shape = body_named(model, "Slab").shape
  guard EdgeTable::of(shape, makers=model.run.makers()) is Some(table) &&
    model.run.document.features.last() is Some(last) &&
    model.run.find("Slab") is Some(at) else {
    fail("no body")
  }
  let former = former_edge_names(table.brep, shape.faces)
  let mut other = 0
  for i, name in table.names {
    for saved in [name, former[i]] {
      said_of_picks.val = []
      guard table.locate(saved, table.middle(i)) is One(hit) else {
        fail("not found: \{saved}")
      }
      assert_eq(hit.edge, i)
      assert_eq(said_of_picks.val.is_empty(), saved == name)
      if saved != name {
        other += 1
      }
    }
  }
  assert_true(other > 0)
  let finder = FaceFinder::new(model.run, last)
  let mut faces = 0
  for i, face in shape.faces {
    let p = @faces.point_inside(table.brep, i)
    for saved in [face.name, face.before()] {
      said_of_picks.val = []
      guard finder.among([at], saved, p) is At(_, k) else {
        fail("not found: \{saved}")
      }
      assert_eq(k, i)
      assert_eq(said_of_picks.val.is_empty(), saved == face.name)
      if saved != face.name {
        faces += 1
      }
    }
  }
  assert_true(faces > 0)
  said_of_picks.val = []
}

///|
/// A flange by the outer edge of another one whose name has no number, with a pick left at the
/// sheet's old edge: the name has meant the same in every version, so it decides.
test "a sheet's edge named by roles alone keeps to its name wherever the pick lies" {
  let (m, notes) = like_edge_body(
    (
      #|{"format": "solidcraft/99", "name": "f46", "units": "mm", "params": [], "sheet": {"active": "M", "rules": [{"name": "M", "thickness": "3 mm", "bend_radius": "2 mm", "k_factor": "0.5", "gap": "Thickness", "relief_width": "Thickness", "relief_depth": "Thickness * 0.5", "corner_relief": "Thickness * 4.0", "corner_relief_shape": "round", "hem_gap": "0.01 mm"}]}, "features": [
      #|{"id": 1, "name": "S1", "type": "sketch", "suppressed": false, "plane": {"type": "origin", "name": "XY"}, "sketch": {"constraints": [], "counters": {}, "points": [{"id": "q0", "pos": [0, 0], "fixed": false}, {"id": "q1", "pos": [91, 0], "fixed": false}, {"id": "q2", "pos": [91, 67], "fixed": false}, {"id": "q3", "pos": [0, 67], "fixed": false}], "curves": [{"id": "l0", "type": "line", "a": 0, "b": 1, "construction": false}, {"id": "l1", "type": "line", "a": 1, "b": 2, "construction": false}, {"id": "l2", "type": "line", "a": 2, "b": 3, "construction": false}, {"id": "l3", "type": "line", "a": 3, "b": 0, "construction": false}]}},
      #|{"id": 2, "name": "S2", "type": "sheet_base", "suppressed": false, "sketch": 1, "profiles": {"type": "all"}, "body_names": ["P"], "flip": false},
      #|{"id": 3, "name": "S3", "type": "sheet_flange", "suppressed": false, "edges": [[45.5, 0, 3], [91, 33.5, 3]], "height": "29", "angle": "60 deg", "position": "outside", "flip": true},
      #|{"id": 4, "name": "S4", "type": "sheet_corner_join", "suppressed": false, "covering": "F3:bend.inner:F2:side:l1|F3:bottom:F2:side:l1", "covered": "F3:bend.inner:F2:side:l0|F3:bottom:F2:side:l0", "kind": "butt"},
      #|{"id": 5, "name": "S5", "type": "sheet_flange", "suppressed": false, "edges": [[45.5, 0, 3]], "edge_names": ["F3:far:F2:side:l0|F3:bottom:F2:side:l0"], "height": "12", "angle": "90 deg", "position": "inside"}
      #|], "next_id": 6}
    ),
    "P",
  )
  assert_true(notes.is_empty())
  assert_true((m.volume / 35470.0066556 - 1.0).abs() < 1.0e-6)
  assert_true((m.area / 25137.8816783 - 1.0).abs() < 1.0e-6)
}

///|
test "names of an edge between two pieces of one wall" {
  let wall : Array[String] = [
    "F5:bore:side:0#1|F5:bore:side:0#2", "F5:bore:side:0@F6.1#1|F5:bore:side:0@F6.1#2",
    "F12:point:p1:bore:side:0#1|F12:point:p1:bore:side:0#2~1", "F8:face:14|F8:face:15",
  ]
  for name in wall {
    assert_true(parts_one_wall(name), msg=name)
  }
  let others : Array[String] = [
    "F5:bore:side:0#1|F2:top", "F5:bore:side:0|F5:bore:side:1", "F8:face:14|F9:face:15",
    "F8:face:14|F2:top",
  ]
  for name in others {
    assert_true(!parts_one_wall(name), msg=name)
  }
}
