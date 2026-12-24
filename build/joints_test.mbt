// Joints made on faces, rims, sketches and constructions, against the places SolidCraft 0.70.0
// put the same parts.

///|
let jointed_plates : String =
  #|{"format":"solidcraft/99","name":"g1067","units":"mm","params":[{"name":"gL","expr":"45 mm","unit":"mm","model":false},{"name":"gR","expr":"3 mm","unit":"mm","model":false},{"name":"gH","expr":"16 mm","unit":"mm","model":false}],"features":[{"id":1,"name":"Box1","body_names":["Body1"],"component":1,"type":"box","corner":[0,-11,0],"length":"gL","width":"30","height":"gH","operation":"new_body"},{"id":2,"name":"Cylinder2","component":1,"type":"cylinder","base":[9,6,-1],"axis":[0,0,1],"radius":"gR","height":"gH + 2","operation":"cut"},{"id":3,"name":"Fillet3","component":1,"edge_names":["F1:+z|F2:side"],"type":"fillet","edges":[[12,6,16]],"radius":"1","turn":"auto","overflow":"keep_edges"},{"id":4,"name":"Cylinder4","body_names":["Body2"],"component":2,"type":"cylinder","base":[-9,-6,1],"axis":[0,1,0],"radius":"8","height":"45","operation":"new_body"},{"id":5,"name":"Chamfer5","component":2,"edge_names":["F4:top|F4:side"],"type":"chamfer","edges":[[-1,39,1]],"distance":"1","measure":"exact"},{"id":6,"name":"Cylinder6","body_names":["Body3"],"component":3,"type":"cylinder","base":[-7,8,2],"axis":[0,1,0],"radius":"gR","height":"45","operation":"new_body"}],"next_id":100,"components":[{"id":1,"identification_color_index":0,"name":"P1","parent":0},{"id":2,"identification_color_index":1,"name":"P2","parent":0},{"id":3,"identification_color_index":2,"name":"P3","parent":0}],"occurrences":[{"id":51,"component":1,"parent":0,"name":"P1:1","transform":[[0.5593653045709803,-0.5478181639283274,-0.6220978341968495,0],[0.3739350377567103,0.8365528941710695,-0.4004395619714602,0],[0.7397858092583975,-0.008632179574330837,0.6727870702500861,0],[-69.18075542896986,-39.84976280480623,66.2435494735837,1]],"grounded":false},{"id":52,"component":2,"parent":0,"name":"P2:1","transform":[[0.16477724328180238,-0.05602313335725572,0.984738477274695,0],[-0.19982799239032947,0.9757850493105364,0.0889511719950002,0],[-0.9658764069764311,-0.21143544185133403,0.1495921801947917,0],[24.353340938687325,-42.119701616466045,-69.82042592018843,1]],"grounded":false},{"id":53,"component":3,"parent":0,"name":"P3:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[-12.360210865736008,39.76835232228041,-54.00358844548464,1]],"grounded":false}]}

///|
let jointed_drawn : String =
  #|{"format":"solidcraft/99","name":"g30","units":"mm","params":[{"name":"gL","expr":"52 mm","unit":"mm","model":false},{"name":"gR","expr":"5 mm","unit":"mm","model":false},{"name":"gH","expr":"8 mm","unit":"mm","model":false}],"features":[{"id":1,"name":"Box1","body_names":["Body1"],"component":1,"type":"box","corner":[0,-6,0],"length":"gL","width":"39","height":"gH","operation":"new_body"},{"id":2,"name":"Cylinder2","component":1,"type":"cylinder","base":[10,15.5,-1],"axis":[0,0,1],"radius":"gR","height":"gH + 2","operation":"cut"},{"id":3,"name":"Chamfer3","component":1,"edge_names":["F1:-x|F1:-y"],"type":"chamfer","edges":[[0,-6,4]],"distance":"3","measure":"exact"},{"id":4,"name":"Box4","body_names":["Body2"],"component":2,"type":"box","corner":[-4,0,0],"length":"gL","width":"26","height":"gH","operation":"new_body"},{"id":5,"name":"Cylinder5","component":2,"type":"cylinder","base":[6,15,"gH / 2"],"axis":[0,0,1],"radius":"gR","height":"gH","operation":"cut"},{"id":6,"name":"Cylinder6","component":2,"type":"cylinder","base":[39,8,-1],"axis":[0,0,1],"radius":"2.5","height":"gH + 2","operation":"cut"},{"id":7,"name":"Cone7","body_names":["Body3"],"component":3,"type":"cone","base":[0,0,0],"axis":[0,0,1],"radius":"8","top_radius":"0","height":"21","operation":"new_body"},{"id":100,"name":"S1","component":1,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"c1.center","pos":[2,2],"fixed":false},{"id":"l1.start","pos":[0,0],"fixed":false},{"id":"l1.end","pos":[9,12],"fixed":false}],"curves":[{"id":"c1","type":"circle","c":1,"r":4,"construction":false},{"id":"l1","type":"line","a":2,"b":3,"construction":false}],"constraints":[{"id":"k1","type":"coincident","p":0,"q":2}],"counters":{"c":1,"k":1,"l":1}}},{"id":101,"name":"P1o","component":1,"type":"construction_plane","plane":{"type":"offset","base":{"type":"origin","name":"XZ"},"distance":"-4"}},{"id":102,"name":"A1p","component":1,"type":"construction_axis","def":{"type":"two_points","a":{"type":"point","p":[-6.000000000000007,0.9999999999999982,2]},"b":{"type":"point","p":[3.000000000000014,7.000000000000002,17]}}},{"id":103,"name":"A1c","component":1,"type":"construction_axis","def":{"type":"through_face","face":{"type":"face","at":[14.806839649375334,16.876333021180976,1.5999999999999908],"name":"F2:side"}}},{"id":104,"name":"S2","component":2,"type":"sketch","plane":{"type":"origin","name":"YZ"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"c1.center","pos":[-3,5],"fixed":false},{"id":"l1.start","pos":[0,0],"fixed":false},{"id":"l1.end","pos":[5,11],"fixed":false}],"curves":[{"id":"c1","type":"circle","c":1,"r":4,"construction":false},{"id":"l1","type":"line","a":2,"b":3,"construction":false}],"constraints":[{"id":"k1","type":"coincident","p":0,"q":2}],"counters":{"c":1,"k":1,"l":1}}},{"id":105,"name":"P2o","component":2,"type":"construction_plane","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"gH"}},{"id":106,"name":"A2p","component":2,"type":"construction_axis","def":{"type":"two_points","a":{"type":"point","p":[7.999999999999993,0.9999999999999964,1.9999999999999987]},"b":{"type":"point","p":[3,5,10]}}},{"id":107,"name":"A2c","component":2,"type":"construction_axis","def":{"type":"through_face","face":{"type":"face","at":[7.621224622073903,19.72986582524085,4.8],"name":"F5:side"}}},{"id":108,"name":"S3","component":3,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"c1.center","pos":[-5,1],"fixed":false},{"id":"l1.start","pos":[0,0],"fixed":false},{"id":"l1.end","pos":[10,6],"fixed":false}],"curves":[{"id":"c1","type":"circle","c":1,"r":4,"construction":false},{"id":"l1","type":"line","a":2,"b":3,"construction":false}],"constraints":[{"id":"k1","type":"coincident","p":0,"q":2}],"counters":{"c":1,"k":1,"l":1}}},{"id":109,"name":"P3o","component":3,"type":"construction_plane","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"gH"}},{"id":110,"name":"A3p","component":3,"type":"construction_axis","def":{"type":"two_points","a":{"type":"point","p":[-2,1,2]},"b":{"type":"point","p":[3,6,19]}}},{"id":111,"name":"A3c","component":3,"type":"construction_axis","def":{"type":"through_face","face":{"type":"face","at":[2.4000000000000004,0,14.700000000000003],"name":"F7:side"}}}],"next_id":112,"components":[{"id":1,"identification_color_index":0,"name":"P1","parent":0},{"id":2,"identification_color_index":1,"name":"P2","parent":0},{"id":3,"identification_color_index":2,"name":"P3","parent":0}],"occurrences":[{"id":51,"component":1,"parent":0,"name":"P1:1","transform":[[-0.5640630158517888,0.11232335828419994,0.8180564634130972,0],[0.5547453582426827,-0.6822787628208247,0.476186179253328,0],[0.6116293825973228,0.7224120382354132,0.32253735497795183,0],[-25.191490426659584,-0.9205437079071999,54.11331783980131,1]],"grounded":true},{"id":52,"component":2,"parent":0,"name":"P2:1","transform":[[-0.1887969209368613,0.957514804366226,-0.2179933991300393,0],[-0.5199685479133992,-0.2857858978772306,-0.8049590857648208,0],[-0.8330596808306063,-0.038624085672196426,0.5518330799982865,0],[2.9941172152757645,63.00382889807224,6.203341446816921,1]],"grounded":false},{"id":53,"component":3,"parent":0,"name":"P3:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[-1.3068890199065208,-10.512498989701271,31.4887660369277,1]],"grounded":false}]}

///|
/// Where the parts are, the columns of each one's transform.
fn part_places(model : @build.Model) -> Array[Array[Array[Double]]] raise {
  guard @json.parse(@utf8.decode(model.save()))
    is Object({ "occurrences": Array(list), .. }) else {
    fail("no occurrences")
  }
  list.map(o => {
    guard o is Object({ "transform": Array(columns), .. }) else { return [] }
    columns.map(c => {
      guard c is [Number(x, ..), Number(y, ..), Number(z, ..), ..] else {
        return []
      }
      [x, y, z]
    })
  })
}

///|
fn check_places(
  model : @build.Model,
  expected : Array[Array[Array[Double]]],
) -> Unit raise {
  let found = part_places(model)
  assert_eq(found.length(), expected.length())
  for i, part in expected {
    for j, column in part {
      for l, x in column {
        assert_true((found[i][j][l] - x).abs() < 1.0e-9)
      }
    }
  }
}

///|
fn new_joint(
  kind : @joints.Kind,
  a : @joints.Origin,
  b : @joints.Origin,
  flip : Bool,
) -> @joints.NewJoint {
  {
    kind,
    a,
    b,
    name: None,
    values: None,
    limits: [],
    flip,
    offset: None,
    offset_x: None,
    offset_y: None,
    angle: None,
  }
}

///|
fn join_plates(model : @build.Model) -> Unit raise {
  let a = model.joint_side(
    Geometry(
      52,
      OnFace(
        { x: 23.751152743286667, y: -47.63194456639688, z: -78.1572446802586, },
        x=None,
      ),
    ),
  )
  let b = model.joint_side(
    Geometry(
      51,
      Between(
        { x: -57.15734960700631, y: -61.419187791032144, z: 59.88056132304106, },
        {
          x: -46.01421311477627,
          y: -35.103821584380256,
          z: 50.343553903240306,
        },
      ),
    ),
  )
  ignore(model.create_joint(new_joint(Rigid, a, b, true)))
}

///|
test "joints on a face, between faces and on a rim place the parts as SolidCraft does" {
  let model = @build.Model::open(@utf8.encode(jointed_plates))
  join_plates(model)
  check_places(model, [
    [
      [-0.16477724328180238, 0.05602313335725576, -0.984738477274695],
      [-0.1998279923903295, 0.9757850493105367, 0.08895117199500027],
      [0.965876406976431, 0.211435441851334, -0.1495921801947917],
      [19.88322598410707, -54.53678338655637, -56.069638575176924],
    ],
    [
      [0.16477724328180238, -0.05602313335725572, 0.984738477274695],
      [-0.19982799239032947, 0.9757850493105364, 0.0889511719950002],
      [-0.9658764069764311, -0.21143544185133403, 0.1495921801947917],
      [24.353340938687325, -42.119701616466045, -69.82042592018843],
    ],
    [
      [1, 0, 0],
      [0, 1, 0],
      [0, 0, 1],
      [-12.360210865736008, 39.76835232228041, -54.00358844548464],
    ],
  ])
  let a = model.joint_side(
    Geometry(
      53,
      OnCircle(
        { x: -19.360210865736008, y: 47.76835232228041, z: -52.00358844548464, },
        z=Some({ x: 0, y: -1, z: 0, }),
        x=None,
      ),
    ),
  )
  let b = model.joint_side(
    Geometry(
      52,
      OnFace(
        { x: 23.751152743286667, y: -47.63194456639688, z: -78.1572446802586, },
        x=None,
      ),
    ),
  )
  ignore(model.create_joint(new_joint(Cylindrical, a, b, false)))
  check_places(model, [
    [
      [-0.16477724328180238, 0.05602313335725576, -0.984738477274695],
      [-0.1998279923903295, 0.9757850493105367, 0.08895117199500027],
      [0.965876406976431, 0.211435441851334, -0.1495921801947917],
      [19.88322598410707, -54.53678338655637, -56.069638575176924],
    ],
    [
      [0.16477724328180238, -0.05602313335725572, 0.984738477274695],
      [-0.19982799239032947, 0.9757850493105364, 0.0889511719950002],
      [-0.9658764069764311, -0.21143544185133403, 0.1495921801947917],
      [24.353340938687325, -42.119701616466045, -69.82042592018843],
    ],
    [
      [0.1647772432818025, -0.056023133357255735, 0.984738477274695],
      [0.1998279923903295, -0.9757850493105367, -0.08895117199500027],
      [0.965876406976431, 0.211435441851334, -0.1495921801947918],
      [20.72650124641377, -40.69039157668447, -71.16322399016344],
    ],
  ])
  assert_eq(model.joints().joints.map(j => j.name), [
    "Rigid Joint1", "Cylindrical Joint1",
  ])
}

///|
test "joints on an axis, a construction plane and a sketch's point follow a parameter" {
  let model = @build.Model::open(@utf8.encode(jointed_drawn))
  let a = model.joint_side(
    Geometry(
      53,
      OnConstruction(110, at=Some({ x: -24, y: 30, z: -1, }), x=None),
    ),
  )
  let b = model.joint_side(
    Geometry(
      52,
      OnCircle(
        { x: -9.270431252368816, y: 64.30763291342235, z: -4.971672914442479, },
        z=Some({
          x: 0.8330596808306063,
          y: 0.038624085672196426,
          z: -0.5518330799982865,
        }),
        x=None,
      ),
    ),
  )
  ignore(model.create_joint(new_joint(Revolute, a, b, false)))
  check_places(model, [
    [
      [-0.5640630158517888, 0.11232335828419994, 0.8180564634130972],
      [0.5547453582426827, -0.6822787628208247, 0.476186179253328],
      [0.6116293825973228, 0.7224120382354132, 0.32253735497795183],
      [-25.191490426659584, -0.9205437079071999, 54.11331783980131],
    ],
    [
      [-0.18174981332020684, 0.9565737942862328, -0.22788940616647824],
      [-0.9451035354254603, -0.10592574474826377, 0.30912625887462475],
      [0.2715627232967842, 0.2715627232967842, 0.9233132592090664],
      [3.6141467684199284, -22.009071707171408, 1.8427537726864394],
    ],
    [
      [1, 0, 0],
      [0, 1, 0],
      [0, 0, 1],
      [-1.3068890199065208, -10.512498989701271, 31.4887660369277],
    ],
  ])
  let a = model.joint_side(
    Geometry(51, OnConstruction(101, at=Some({ x: 0, y: 5, z: 20, }), x=None)),
  )
  let b = model.joint_side(Geometry(52, OnSketchPoint(104, "l1.start", x=None)))
  ignore(model.create_joint(new_joint(Slider, a, b, true)))
  check_places(model, [
    [
      [-0.5640630158517888, 0.11232335828419994, 0.8180564634130972],
      [0.5547453582426827, -0.6822787628208247, 0.476186179253328],
      [0.6116293825973228, 0.7224120382354132, 0.32253735497795183],
      [-25.191490426659584, -0.9205437079071999, 54.11331783980131],
    ],
    [
      [0.5547453582426827, -0.6822787628208246, 0.476186179253328],
      [-0.5640630158517888, 0.11232335828419993, 0.8180564634130971],
      [-0.6116293825973229, -0.7224120382354133, -0.3225373549779519],
      [6.5384603782149675, -3.0416223251207892, 25.61252909905266],
    ],
    [
      [0.2661773443969543, -0.17833334569582088, -0.9472839274170759],
      [0.424307926449471, -0.8607281007369023, 0.2812648576591028],
      [-0.8655127987972999, -0.47680641188513806, -0.1534380679729923],
      [-15.552323976581354, -26.194869483207086, 28.958902251596474],
    ],
  ])
  let text = @utf8.decode(model.save()).replace(old="\"8 mm\"", new="\"9 mm\"")
  let model = @build.Model::open(@utf8.encode(text))
  // Opening doesn't solve.
  check_places(model, [
    [
      [-0.5640630158517888, 0.11232335828419994, 0.8180564634130972],
      [0.5547453582426827, -0.6822787628208247, 0.476186179253328],
      [0.6116293825973228, 0.7224120382354132, 0.32253735497795183],
      [-25.191490426659584, -0.9205437079071999, 54.11331783980131],
    ],
    [
      [0.5547453582426827, -0.6822787628208246, 0.476186179253328],
      [-0.5640630158517888, 0.11232335828419993, 0.8180564634130971],
      [-0.6116293825973229, -0.7224120382354133, -0.3225373549779519],
      [6.5384603782149675, -3.0416223251207892, 25.61252909905266],
    ],
    [
      [0.2661773443969543, -0.17833334569582088, -0.9472839274170759],
      [0.424307926449471, -0.8607281007369023, 0.2812648576591028],
      [-0.8655127987972999, -0.47680641188513806, -0.1534380679729923],
      [-15.552323976581354, -26.194869483207086, 28.958902251596474],
    ],
  ])
  ignore(model.solve_joints())
  check_places(model, [
    [
      [-0.5640630158517888, 0.11232335828419994, 0.8180564634130972],
      [0.5547453582426827, -0.6822787628208247, 0.476186179253328],
      [0.6116293825973228, 0.7224120382354132, 0.32253735497795183],
      [-25.191490426659584, -0.9205437079071999, 54.11331783980131],
    ],
    [
      [0.5547453582426827, -0.6822787628208246, 0.476186179253328],
      [-0.5640630158517888, 0.11232335828419993, 0.8180564634130971],
      [-0.6116293825973229, -0.7224120382354133, -0.3225373549779519],
      [6.5384603782149675, -3.0416223251207892, 25.61252909905266],
    ],
    [
      [0.2661773443969543, -0.17833334569582088, -0.9472839274170759],
      [0.424307926449471, -0.8607281007369023, 0.2812648576591028],
      [-0.8655127987972999, -0.47680641188513806, -0.1534380679729923],
      [-15.858138667880016, -26.55607550232479, 28.797633574107497],
    ],
  ])
}

///|
test "a joint that is refused leaves the design as it was" {
  let model = @build.Model::open(@utf8.encode(jointed_plates))
  join_plates(model)
  let before = model.save()
  let one = model.joint_side(
    Geometry(
      52,
      OnFace(
        { x: 23.751152743286667, y: -47.63194456639688, z: -78.1572446802586, },
        x=None,
      ),
    ),
  )
  let refused = try {
    ignore(model.create_joint(new_joint(Rigid, one, one, false)))
    false
  } catch {
    _ => true
  }
  assert_true(refused)
  assert_eq(model.save(), before)
  assert_eq(model.joints().joints.length(), 1)
}

///|
test "deleting a joint leaves the parts where they are" {
  let model = @build.Model::open(@utf8.encode(jointed_plates))
  join_plates(model)
  let before = part_places(model)
  ignore(model.delete_joints([model.joints().joints[0].id]))
  check_places(model, before)
  assert_eq(model.joints().joints.length(), 0)
}

///|
test "a joint between parts the file lists no places of writes them first" {
  guard @json.parse(jointed_plates) is Object(root) else { fail("no design") }
  root.remove("occurrences")
  let model = @build.Model::open(@utf8.encode(Json::object(root).stringify()))
  let ids = model.joint_setting().parts.map(p => p.id)
  assert_eq(ids, [100, 101, 102])
  ignore(model.create_joint_as_built(Rigid, ids[0], ids[1]))
  let model = @build.Model::open(model.save())
  assert_eq(model.joint_setting().parts.map(p => p.id), ids)
  assert_eq(model.joints().joints.map(j => j.id), [103])
}

///|
test "the design kept before a joint undoes it and what it moved" {
  let model = @build.Model::open(@utf8.encode(jointed_plates))
  let (before, stood) = (model.save(), part_places(model))
  let kept = model.design.copy()
  join_plates(model)
  assert_true(part_places(model) != stood)
  model.design.restore(kept)
  model.update()
  assert_eq(model.save(), before)
  assert_eq(model.joints().joints.length(), 0)
}
