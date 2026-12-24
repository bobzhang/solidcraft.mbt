// Ported from crates/engine/tests/unit/boolean_regression_tests.rs
// (`a_cut_of_regions_split_by_hairline_slivers_takes_the_slivers_along`).

///|
/// Two halves of a circle, split by an arc drawn almost on it.
fn halves_of_circle() -> String {
  (
    $|{"features":[
    $|{"body_names":["Body1"],"corner":[28.0,40.0,0.0],"height":"12","id":1,"length":"14","name":"Box1","operation":"new_body","param_names":["d1","d2","d3"],"requested_body_names":["Body1"],"suppressed":false,"type":"box","width":"8"},{"id":2,"least_face_piece_order":true,"name":"Sketch1","plane":{"plane":{"origin":[0.0,47.99999999999999,0.0],"x_dir":[1.0,0.0,0.0],"y_dir":[0.0,0.0,1.0]},"type":"custom"},
    $|"sketch":{"constraints":[{"c":0,"id":"k6","param":"d43","type":"diameter","value":1.5},{"c":1,"id":"k10","param":"d41","text":[0.7198819140348505,0.8702222874704866],"type":"diameter","value":1.5},{"id":"k11","l":2,"type":"horizontal"},{"id":"k12","l":4,"type":"horizontal"},{"id":"k13","l":3,"type":"vertical"},{"id":"k14","l":5,"type":"vertical"},{"id":"k15","l":6,"p":7,"type":"midpoint"},{"id":"k16","l":2,"param":"d42","type":"length","value":5.0},{"id":"k19","l":8,"type":"vertical"},{"id":"k20","l":8,"param":"d44","type":"length","value":1.0},{"c":0,"id":"k21","p":10,"type":"point_on_curve"},{"c":9,"id":"k22","p":10,"type":"point_on_curve"},{"c":1,"id":"k23","p":12,"type":"point_on_curve"},{"c":10,"id":"k24","p":12,"type":"point_on_curve"}],"counters":{"a":2,"c":2,"k":24,"l":11,"p":7},
    $|"curves":[{"c":1,"construction":false,"id":"c1","r":0.75,"type":"circle"},{"c":2,"construction":false,"id":"c2","r":0.75,"type":"circle"},{"a":3,"b":4,"construction":false,"id":"l4","type":"line"},{"a":4,"b":5,"construction":false,"id":"l5","type":"line"},{"a":5,"b":6,"construction":false,"id":"l6","type":"line"},{"a":6,"b":3,"construction":false,"id":"l7","type":"line"},{"a":3,"b":5,"construction":true,"id":"l8","type":"line"},{"a":4,"b":6,"construction":true,"id":"l9","type":"line"},{"a":8,"b":9,"construction":false,"id":"l11","type":"line"},{"a":3,"b":6,"c":11,"construction":false,"id":"a1","reversed":true,"type":"arc"},{"a":5,"b":4,"c":13,"construction":false,"id":"a2","type":"arc"}],
    $|"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"c1.center","pos":[32.45,7.698628719231746]},{"fixed":false,"id":"c2.center","pos":[37.45,7.698628719231746]},{"fixed":false,"id":"p1","pos":[32.45,6.95]},{"fixed":false,"id":"p2","pos":[37.45,6.95]},{"fixed":false,"id":"p3","pos":[37.45,8.447257438463492]},{"fixed":false,"id":"p4","pos":[32.45,8.447257438463492]},{"fixed":false,"id":"p5","pos":[34.95,7.698628719231746]},{"fixed":false,"id":"l11.start","pos":[34.95,5.95]},{"fixed":false,"id":"l11.end","pos":[34.95,6.95]},{"fixed":false,"id":"p6","pos":[33.19982864156647,7.682597241240228]},{"fixed":false,"id":"a1.center","pos":[32.451370340253256,7.6986287192317295]},{"fixed":false,"id":"p7","pos":[36.7006805684385,7.6666851833544944]},{"fixed":false,"id":"a2.center","pos":[37.44862872851365,7.69862871923171]}]},"suppressed":false,"type":"sketch"},
    $|{"extent":{"convention":"total_distance","direction":"positive","distance":"1.5 mm"},"id":3,"name":"Extrude1","name_kept_by":[],"operation":"cut","param_names":["d4"],
    $|"profiles":{"loops":[[{"curve":"a2","side":"outside"},{"curve":"c2","side":"inside"},{"curve":"l4","side":"right"},{"curve":"l5","side":"right"},{"curve":"l6","side":"right"}],[{"curve":"a2","side":"inside"},{"curve":"c2","side":"inside"},{"curve":"l4","side":"left"},{"curve":"l5","side":"left"},{"curve":"l6","side":"left"}]],"type":"sided_curves"},"sketch":2,"suppressed":false,"type":"extrude"}],"format":"solidcraft/99","name":"t","next_component_color_index":0,"next_id":4,"params":[{"expr":"1.5","model":true,"name":"d43","unit":"mm"},{"expr":"1.5","model":true,"name":"d41","unit":"mm"},{"expr":"5","model":true,"name":"d42","unit":"mm"},{"expr":"1","model":true,"name":"d44","unit":"mm"}],"reserved_body_names":["Body1"],"units":"mm"}
  )
}

///|
test "a cut of regions split by hairline slivers takes the slivers along" {
  let model = @build.Model::open(@utf8.encode(halves_of_circle()))
  let removed = 14.0 * 8.0 * 12.0 - kept_volume(model, "Body1")
  assert_true((removed - 2.650_718_88).abs() < 1.0e-7)
}

///|
test "a new body of such regions is refused, not built with walls of no thickness" {
  let text = halves_of_circle().replace(
    old="\"operation\":\"cut\"",
    new="\"operation\":\"new_body\",\"body_names\":[\"C\"]",
  )
  let model = @build.Model::open(@utf8.encode(text))
  assert_true(model.bodies().all(b => b.name != "C" || b.brep is None))
}

///|
test "slivers beside a profile that can be built stay" {
  // A plate cut on either side of a wall 2 µm thick: the wall is left, as drawn.
  let text =
    $|{"format":"solidcraft/99","name":"t","units":"mm","next_id":9,"params":[],"features":[
    $|{"id":1,"name":"Box1","type":"box","corner":[-3,-3,-6],"length":"20","width":"15","height":"6","operation":"new_body","body_names":["A"]},
    $|{"id":2,"name":"S2","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},
    $|"points":[{"id":"q0","pos":[0,0]},{"id":"q1","pos":[10,0]},{"id":"q2","pos":[10,8]},{"id":"q3","pos":[0,8]},{"id":"q4","pos":[5,0]},{"id":"q5","pos":[5,8]},{"id":"q6","pos":[5.002,0]},{"id":"q7","pos":[5.002,8]}],
    $|"curves":[{"id":"l0","type":"line","a":0,"b":1},{"id":"l1","type":"line","a":1,"b":2},{"id":"l2","type":"line","a":2,"b":3},{"id":"l3","type":"line","a":3,"b":0},{"id":"l4","type":"line","a":4,"b":5},{"id":"l5","type":"line","a":6,"b":7}]}},
    $|{"id":3,"name":"E3","type":"extrude","sketch":2,"profiles":{"type":"indices","indices":[0,1]},"operation":"cut","extent":{"convention":"total_distance","direction":"negative","distance":"3"}}]}
  let model = @build.Model::open(@utf8.encode(text))
  let left = kept_volume(model, "A")
  assert_true((left - (1800.0 - 3.0 * 8.0 * 9.998)).abs() < 1.0e-6)
}
