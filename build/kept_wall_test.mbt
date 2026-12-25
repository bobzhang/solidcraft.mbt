// A converted surface laid flat stays where its largest wall is; of walls as large, the app holds
// the one whose plane passes the model's origin lowest. The centres of mass are the app's.

///|
fn centred(p : @values.Vec3, q : (Double, Double, Double)) -> Bool {
  (p.x - q.0).abs() < 1.0e-6 &&
  (p.y - q.1).abs() < 1.0e-6 &&
  (p.z - q.2).abs() < 1.0e-6
}

///|
test "a closed outline with two bends" {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"tube","units":"mm","next_id":90,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1 mm","bend_radius":"0.5 mm","k_factor":"0.44","gap":"0.5 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,26],"fixed":false},{"id":"q1","pos":[55,26],"fixed":false},{"id":"q2","pos":[55,0],"fixed":false},{"id":"q3","pos":[0,0],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"surface_extrude","suppressed":false,"sketch":1,"curves":["l0","l1","l2","l3"],"whole_curves":true,"extent":{"convention":"total_distance","direction":"positive","distance":"42"},"body_names":["P"],"faced":true,"stays_surface":true},{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[55,0,21.0],[0,26,21.0]],"direction":"outside"},{"id":20,"name":"S20","type":"sheet_unfold","suppressed":false,"body":"P"}]}
      ),
    ),
  )
  guard! model.bodies()[:] is [{ brep: Some(brep), .. }]
  let centre = @tess.measure(brep).centre
  assert_true(centred(centre, (59.99999999999999, 25.5, 21.0)))
}

///|
test "a step up, whose two flats are as large" {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"zed","units":"mm","next_id":90,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"0.5 mm","k_factor":"0.33","gap":"0.5 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"round","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[55,0],"fixed":false},{"id":"q2","pos":[55,32],"fixed":false},{"id":"q3","pos":[110,32],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false}]}},{"id":2,"name":"S2","type":"surface_extrude","suppressed":false,"sketch":1,"curves":["l0","l1","l2"],"whole_curves":true,"extent":{"convention":"total_distance","direction":"positive","distance":"40"},"body_names":["P"],"faced":true,"stays_surface":true},{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[55,32,20.0],[55,0,20.0]],"direction":"outside"},{"id":20,"name":"S20","type":"sheet_unfold","suppressed":false,"body":"P"}]}
      ),
    ),
  )
  guard! model.bodies()[:] is [{ brep: Some(brep), .. }]
  let centre = @tess.measure(brep).centre
  assert_true(centred(centre, (40.177876261, 31.0, 20.0)))
}

///|
test "the same drawn the other way round" {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"zed","units":"mm","next_id":90,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1.5 mm","bend_radius":"5 mm","k_factor":"0.44","gap":"0.5 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[152,18],"fixed":false},{"id":"q1","pos":[76,18],"fixed":false},{"id":"q2","pos":[76,0],"fixed":false},{"id":"q3","pos":[0,0],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false}]}},{"id":2,"name":"S2","type":"surface_extrude","suppressed":false,"sketch":1,"curves":["l0","l1","l2"],"whole_curves":true,"extent":{"convention":"total_distance","direction":"positive","distance":"64"},"body_names":["P"],"faced":true,"stays_surface":true},{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[76,0,32.0]],"direction":"inside"},{"id":20,"name":"S20","type":"sheet_unfold","suppressed":false,"body":"P"}]}
      ),
    ),
  )
  guard! model.bodies()[:] is [{ brep: Some(brep), .. }]
  let centre = @tess.measure(brep).centre
  assert_true(centred(centre, (90.98891403550054, -0.75, 32.0)))
}

///|
test "a step up that is laid out from a chosen wall" {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"zed","units":"mm","next_id":90,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.44","gap":"0.5 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"round","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"YZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[141,-58],"fixed":false},{"id":"q1","pos":[66,-58],"fixed":false},{"id":"q2","pos":[66,-86],"fixed":false},{"id":"q3","pos":[-9,-86],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false}]}},{"id":2,"name":"S2","type":"surface_extrude","suppressed":false,"sketch":1,"curves":["l0","l1","l2"],"whole_curves":true,"extent":{"convention":"total_distance","direction":"positive","distance":"64"},"body_names":["P"],"faced":true,"stays_surface":true},{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[32.0,66,-86]],"direction":"outside"},{"id":20,"name":"S20","type":"sheet_unfold","suppressed":false,"body":"P","fixed":[21.333333333333332,103.5,-58.0]}]}
      ),
    ),
  )
  guard! model.bodies()[:] is [{ brep: Some(brep), .. }]
  let centre = @tess.measure(brep).centre
  assert_true(centred(centre, (79.92580005438306, 110.47105380530084, -57.0)))
}

///|
test "the flat of six equal walls says that another could stay" {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"hex","units":"mm","next_id":90,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"3 mm","bend_radius":"3 mm","k_factor":"0.33","gap":"Thickness","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"rectangular","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[-68.25,-62.0503],"fixed":false},{"id":"q1","pos":[-81.5,-85.0],"fixed":false},{"id":"q2","pos":[-68.25,-107.9497],"fixed":false},{"id":"q3","pos":[-41.75,-107.9497],"fixed":false},{"id":"q4","pos":[-28.5,-85.0],"fixed":false},{"id":"q5","pos":[-41.75,-62.0503],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":5,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"surface_extrude","suppressed":false,"sketch":1,"curves":["l0","l1","l2","l3","l4","l5"],"whole_curves":true,"extent":{"convention":"total_distance","direction":"positive","distance":"40"},"body_names":["P"],"faced":true,"stays_surface":true},{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[-68.25,-107.9497,20.0],[-28.5,-85.0,20.0],[-41.75,-107.9497,20.0]],"direction":"inside"},{"id":20,"name":"S20","type":"sheet_unfold","suppressed":false,"body":"P"}]}
      ),
    ),
  )
  guard! model.features().last() is Some(last)
  assert_eq(last.notes, [
    "two walls are the same size to within rounding: which of them stays in place can differ from SolidCraft; choose one with a fixed point",
  ])
}

///|
test "two loose pieces as large as each other lie in the app's order" {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"hat","units":"mm","next_id":90,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1.5 mm","bend_radius":"0.5 mm","k_factor":"0.33","gap":"Thickness","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"rectangular","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[20,0],"fixed":false},{"id":"q2","pos":[28,21],"fixed":false},{"id":"q3","pos":[107,21],"fixed":false},{"id":"q4","pos":[115,0],"fixed":false},{"id":"q5","pos":[135,0],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false}]}},{"id":2,"name":"S2","type":"surface_extrude","suppressed":false,"sketch":1,"curves":["l0","l1","l2","l3","l4"],"whole_curves":true,"extent":{"convention":"total_distance","direction":"positive","distance":"44"},"body_names":["P"],"faced":true,"stays_surface":true},{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[115,0,22.0],[20,0,22.0]],"direction":"outside"},{"id":20,"name":"S20","type":"sheet_unfold","suppressed":false,"body":"P"}]}
      ),
    ),
  )
  guard! model.bodies()[:] is [{ brep: Some(brep), .. }]
  let m = @tess.measure(brep)
  assert_true(centred(m.min, (29.944579566, 19.5, 0.0)))
  assert_true(centred(m.max, (221.023091866, 21.0, 44.0)))
  assert_true(centred(m.centre, (122.31870672186903, 20.25, 22.0)))
}

///|
test "loose pieces beside a wall that stays" {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"hat","units":"mm","next_id":90,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1.5 mm","bend_radius":"5 mm","k_factor":"0.44","gap":"0.5 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"rectangular","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"YZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[133,0],"fixed":false},{"id":"q1","pos":[113,0],"fixed":false},{"id":"q2","pos":[105,20],"fixed":false},{"id":"q3","pos":[28,20],"fixed":false},{"id":"q4","pos":[20,0],"fixed":false},{"id":"q5","pos":[0,0],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false}]}},{"id":2,"name":"S2","type":"surface_extrude","suppressed":false,"sketch":1,"curves":["l0","l1","l2","l3","l4"],"whole_curves":true,"extent":{"convention":"total_distance","direction":"positive","distance":"44"},"body_names":["P"],"faced":true,"stays_surface":true},{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[22.0,113,0]],"direction":"inside"},{"id":20,"name":"S20","type":"sheet_unfold","suppressed":false,"body":"P"}]}
      ),
    ),
  )
  guard! model.bodies()[:] is [{ brep: Some(brep), .. }]
  let m = @tess.measure(brep)
  assert_true(centred(m.min, (0.0, 29.317457296, 18.5)))
  assert_true(centred(m.max, (221.0, 105.0, 20.0)))
  assert_true(centred(m.centre, (75.24152841855884, 78.56844875911018, 19.25)))
}
