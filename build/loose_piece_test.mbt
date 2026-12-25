// Pieces a cut leaves loose in a sheet, and curves that go on smoothly: the app's bodies.

///|
test "a cut of seven curves is two walls" {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"cut7","units":"mm","next_id":90,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.44","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"drawn_material"},"body_names":["P"]},{"id":4,"name":"S4","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[43.720932089777385,27.225096504904684],"fixed":false},{"id":"q1","pos":[36.38029810614236,34.969290320234634],"fixed":false},{"id":"q2","pos":[24.235169514219326,35.20640518796588],"fixed":false},{"id":"q3","pos":[16.43107585920048,27.757888776434957],"fixed":false},{"id":"q4","pos":[18.844658837814116,18.232625865569833],"fixed":false},{"id":"q5","pos":[29.65844123904382,13.803333707205477],"fixed":false},{"id":"q6","pos":[40.729424353802514,17.805359637684532],"fixed":false},{"id":"q7","pos":[42.38149458832809,32.51121861755951],"fixed":false},{"id":"q8","pos":[30.37910162395664,37.42736202290976],"fixed":false},{"id":"q9","pos":[18.09123740448201,32.985448353022],"fixed":false},{"id":"q10","pos":[14.770914313918945,22.530329199847912],"fixed":false},{"id":"q11","pos":[22.918403361709288,13.934922531291754],"fixed":false},{"id":"q12","pos":[36.39847911637834,13.671744883119196],"fixed":false},{"id":"q13","pos":[45.06036959122669,21.93897439224987],"fixed":false}],"curves":[{"id":"n0","type":"conic","a":0,"b":1,"apex":7,"rho":0.5,"construction":false},{"id":"n1","type":"conic","a":1,"b":2,"apex":8,"rho":0.5,"construction":false},{"id":"n2","type":"conic","a":2,"b":3,"apex":9,"rho":0.5,"construction":false},{"id":"n3","type":"conic","a":3,"b":4,"apex":10,"rho":0.5,"construction":false},{"id":"n4","type":"conic","a":4,"b":5,"apex":11,"rho":0.5,"construction":false},{"id":"n5","type":"conic","a":5,"b":6,"apex":12,"rho":0.5,"construction":false},{"id":"n6","type":"conic","a":6,"b":0,"apex":13,"rho":0.5,"construction":false}]}},{"id":5,"name":"S5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"drawn_material"},"extent":{"direction":"symmetric","distance":"60"},"operation":"cut","name_kept_by":[]}]}
      ),
    ),
  )
  guard! model.bodies() is [body]
  guard! body.brep is Some(brep)
  let m = @tess.measure(brep)
  assert_true((m.volume - 5009.185519480).abs() <= 1.0e-5)
  assert_true((m.area - 5608.476408350).abs() <= 1.0e-5)
  assert_eq(
    [brep.faces.length(), brep.edges.length(), brep.vertices.length()],
    [8, 18, 12],
  )
}

///|
test "an island keeps a wall for each of its curves" {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"ring7","units":"mm","next_id":90,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.44","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"drawn_material"},"body_names":["P"]},{"id":4,"name":"S4","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[43.720932089777385,27.225096504904684],"fixed":false},{"id":"q1","pos":[36.38029810614236,34.969290320234634],"fixed":false},{"id":"q2","pos":[24.235169514219326,35.20640518796588],"fixed":false},{"id":"q3","pos":[16.43107585920048,27.757888776434957],"fixed":false},{"id":"q4","pos":[18.844658837814116,18.232625865569833],"fixed":false},{"id":"q5","pos":[29.65844123904382,13.803333707205477],"fixed":false},{"id":"q6","pos":[40.729424353802514,17.805359637684532],"fixed":false},{"id":"q7","pos":[42.38149458832809,32.51121861755951],"fixed":false},{"id":"q8","pos":[30.37910162395664,37.42736202290976],"fixed":false},{"id":"q9","pos":[18.09123740448201,32.985448353022],"fixed":false},{"id":"q10","pos":[14.770914313918945,22.530329199847912],"fixed":false},{"id":"q11","pos":[22.918403361709288,13.934922531291754],"fixed":false},{"id":"q12","pos":[36.39847911637834,13.671744883119196],"fixed":false},{"id":"q13","pos":[45.06036959122669,21.93897439224987],"fixed":false},{"id":"q14","pos":[36.86046604488869,26.112548252452342],"fixed":false},{"id":"q15","pos":[33.19014905307118,29.984645160117317],"fixed":false},{"id":"q16","pos":[27.11758475710966,30.10320259398294],"fixed":false},{"id":"q17","pos":[23.215537929600238,26.378944388217477],"fixed":false},{"id":"q18","pos":[24.422329418907058,21.616312932784915],"fixed":false},{"id":"q19","pos":[29.82922061952191,19.401666853602737],"fixed":false},{"id":"q20","pos":[35.36471217690126,21.402679818842266],"fixed":false},{"id":"q21","pos":[36.19074729416404,28.755609308779754],"fixed":false},{"id":"q22","pos":[30.189550811978318,31.21368101145488],"fixed":false},{"id":"q23","pos":[24.045618702241004,28.992724176511],"fixed":false},{"id":"q24","pos":[22.385457156959472,23.765164599923956],"fixed":false},{"id":"q25","pos":[26.459201680854644,19.467461265645877],"fixed":false},{"id":"q26","pos":[33.19923955818917,19.335872441559598],"fixed":false},{"id":"q27","pos":[37.530184795613344,23.469487196124934],"fixed":false}],"curves":[{"id":"n0","type":"conic","a":0,"b":1,"apex":7,"rho":0.5,"construction":false},{"id":"n1","type":"conic","a":1,"b":2,"apex":8,"rho":0.5,"construction":false},{"id":"n2","type":"conic","a":2,"b":3,"apex":9,"rho":0.5,"construction":false},{"id":"n3","type":"conic","a":3,"b":4,"apex":10,"rho":0.5,"construction":false},{"id":"n4","type":"conic","a":4,"b":5,"apex":11,"rho":0.5,"construction":false},{"id":"n5","type":"conic","a":5,"b":6,"apex":12,"rho":0.5,"construction":false},{"id":"n6","type":"conic","a":6,"b":0,"apex":13,"rho":0.5,"construction":false},{"id":"m0","type":"conic","a":14,"b":15,"apex":21,"rho":0.5,"construction":false},{"id":"m1","type":"conic","a":15,"b":16,"apex":22,"rho":0.5,"construction":false},{"id":"m2","type":"conic","a":16,"b":17,"apex":23,"rho":0.5,"construction":false},{"id":"m3","type":"conic","a":17,"b":18,"apex":24,"rho":0.5,"construction":false},{"id":"m4","type":"conic","a":18,"b":19,"apex":25,"rho":0.5,"construction":false},{"id":"m5","type":"conic","a":19,"b":20,"apex":26,"rho":0.5,"construction":false},{"id":"m6","type":"conic","a":20,"b":14,"apex":27,"rho":0.5,"construction":false}]}},{"id":5,"name":"S5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"drawn_material"},"extent":{"direction":"symmetric","distance":"60"},"operation":"cut","name_kept_by":[]}]}
      ),
    ),
  )
  guard! model.bodies() is [body]
  guard! body.brep is Some(brep)
  let m = @tess.measure(brep)
  assert_true((m.volume - 5256.889139610).abs() <= 1.0e-5)
  assert_true((m.area - 5935.825472920).abs() <= 1.0e-5)
  assert_eq(
    [brep.faces.length(), brep.edges.length(), brep.vertices.length()],
    [17, 39, 26],
  )
}

///|
test "a strip cut across parts the sheet" {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"strip","units":"mm","next_id":90,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.44","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[43.720932089777385,27.225096504904684],"fixed":false},{"id":"q1","pos":[34.45172842098941,35.618688855131],"fixed":false},{"id":"q2","pos":[20.73079633121203,33.393592350226314],"fixed":false},{"id":"q3","pos":[16.279067910222615,22.774903495095312],"fixed":false},{"id":"q4","pos":[25.548271579010585,14.381311144869002],"fixed":false},{"id":"q5","pos":[39.26920366878797,16.606407649773686],"fixed":false},{"id":"q6","pos":[42.11510700717786,33.562523573357126],"fixed":false},{"id":"q7","pos":[26.788349834800965,37.67485413690487],"fixed":false},{"id":"q8","pos":[14.673242827623099,29.112330563547747],"fixed":false},{"id":"q9","pos":[17.884892992822138,16.43747642664288],"fixed":false},{"id":"q10","pos":[33.21165016519904,12.325145863095127],"fixed":false},{"id":"q11","pos":[45.3267571723769,20.887669436452246],"fixed":false}],"curves":[{"id":"n0","type":"conic","a":0,"b":1,"apex":6,"rho":0.5,"construction":false},{"id":"n1","type":"conic","a":1,"b":2,"apex":7,"rho":0.5,"construction":false},{"id":"n2","type":"conic","a":2,"b":3,"apex":8,"rho":0.5,"construction":false},{"id":"n3","type":"conic","a":3,"b":4,"apex":9,"rho":0.5,"construction":false},{"id":"n4","type":"conic","a":4,"b":5,"apex":10,"rho":0.5,"construction":false},{"id":"n5","type":"conic","a":5,"b":0,"apex":11,"rho":0.5,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"drawn_material"},"body_names":["P"]},{"id":5,"name":"S5","type":"box","suppressed":false,"corner":[28,-5,-9],"length":"4","width":"60","height":"30","operation":"cut","name_kept_by":[]}]}
      ),
    ),
  )
  guard! model.bodies() is [body]
  guard! body.brep is Some(brep)
  let m = @tess.measure(brep)
  assert_true((m.volume - 815.954221179).abs() <= 1.0e-5)
  assert_true((m.area - 1048.902471040).abs() <= 1.0e-5)
  assert_eq(
    [brep.faces.length(), brep.edges.length(), brep.vertices.length()],
    [11, 21, 14],
  )
}
