// Cuts whose walls lean in the sheet: what SolidCraft (its app, version 0.70.0) makes of them.

///|
test "cuts that lean are cut as their shadow on the sheet" {
  // xb-slot-low
  sheet_gives(
    (
      #|{"id":1,"name":"Sk1","plane":{"name":"XY","type":"origin"},"type":"sketch","suppressed":false,"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"id":"l1","type":"line","construction":false,"a":1,"b":2},{"id":"l2","type":"line","construction":false,"a":2,"b":3},{"id":"l3","type":"line","construction":false,"a":3,"b":4},{"id":"l4","type":"line","construction":false,"a":4,"b":1}],"points":[{"id":"origin","fixed":true,"pos":[0,0]},{"id":"p1","fixed":false,"pos":[0.0,0.0]},{"id":"p2","fixed":false,"pos":[200.0,0.0]},{"id":"p3","fixed":false,"pos":[200.0,100.0]},{"id":"p4","fixed":false,"pos":[0.0,100.0]}]}}
      #|{"id":2,"name":"sheet_base2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"sheet_flange3","type":"sheet_flange","suppressed":false,"edges":[[100.0,100.0,2.0]],"edge_names":["F2:side:l3|F2:top"],"height":"30","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"box5","type":"box","suppressed":false,"corner":[60.0,90.0,-1.0],"length":"30","width":"20","height":"4","operation":"cut"}
    ),
    [("P", 50087.6946992, 51554.361648)],
    [],
  )
  // low beside a flange
  sheet_gives(
    (
      #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[97,0],"fixed":false},{"id":"q2","pos":[97,64],"fixed":false},{"id":"q3","pos":[0,64],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[48.5,64,2]],"edge_names":["F2:side:l2|F2:top"],"height":"26","angle":"90 deg","position":"outside"}
      #|{"id":5,"name":"B5","type":"box","suppressed":false,"corner":[30,61.5,-1],"length":"17","width":"60","height":"8","operation":"cut"}
    ),
    [("P", 17250.9822368, 18110.6813487)],
    [],
  )
  // wedge beside a flange
  sheet_gives(
    (
      #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[97,0],"fixed":false},{"id":"q2","pos":[97,64],"fixed":false},{"id":"q3","pos":[0,64],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[48.5,64,2]],"edge_names":["F2:side:l2|F2:top"],"height":"26","angle":"90 deg","position":"inside"}
      #|{"id":4,"name":"S4","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,-5],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[41.5,44],"fixed":false},{"id":"q1","pos":[57.5,44],"fixed":false},{"id":"q2","pos":[49.5,58],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      #|{"id":5,"name":"E5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"positive","distance":"20","taper":"-8 deg"}}
    ),
    [("P", 16660.8811997, 17477.622804)],
    [],
  )
  // slot beside a flange
  sheet_gives(
    (
      #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[80,0],"fixed":false},{"id":"q2","pos":[80,64],"fixed":false},{"id":"q3","pos":[0,64],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[40.0,64,2]],"edge_names":["F2:side:l2|F2:top"],"height":"18","angle":"90 deg","position":"inside"}
      #|{"id":5,"name":"B5","type":"box","suppressed":false,"corner":[41.5,34,8],"length":"17","width":"60","height":"3","operation":"cut"}
    ),
    [("P", 12491.9822368, 13206.8317928)],
    [],
  )
  // low
  sheet_gives(
    (
      #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[120,0],"fixed":false},{"id":"q2","pos":[120,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":5,"name":"B5","type":"box","suppressed":false,"corner":[12,45,-1],"length":"17","width":"60","height":"8","operation":"cut"}
    ),
    [("P", 11830.0, 12530.0)],
    [],
  )
  // wedge
  sheet_gives(
    (
      #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[120,0],"fixed":false},{"id":"q2","pos":[120,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":4,"name":"S4","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,-5],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[41.5,30],"fixed":false},{"id":"q1","pos":[57.5,30],"fixed":false},{"id":"q2","pos":[49.5,44],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      #|{"id":5,"name":"E5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"positive","distance":"20","taper":"-8 deg"}}
      #|{"id":6,"name":"U6","type":"sheet_unfold","suppressed":false,"body":"P"}
    ),
    [("P", 11838.6777375, 12600.5697859)],
    [],
  )
}

///|
test "a cut that leans and runs out of the sheet's outline is refused" {
  // tiltY beside a flange
  sheet_gives(
    (
      #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[80,0],"fixed":false},{"id":"q2","pos":[80,64],"fixed":false},{"id":"q3","pos":[0,64],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[40.0,64,2]],"edge_names":["F2:side:l2|F2:top"],"height":"18","angle":"90 deg","position":"inside"}
      #|{"id":4,"name":"S4","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"YZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[10,-6],"fixed":false},{"id":"q1","pos":[18,-6],"fixed":false},{"id":"q2","pos":[30,12],"fixed":false},{"id":"q3","pos":[22,12],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":5,"name":"E5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"positive","distance":"33"}}
    ),
    [("P", 12593.9822368, 13228.8317928)],
    [
      "`P`: what E5 cut reaches the edge of F2: not supported yet at a slant, on a roll or across a bend",
    ],
  )
  // tilt beside a flange
  sheet_gives(
    (
      #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[120,0],"fixed":false},{"id":"q2","pos":[120,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[60.0,50,2]],"edge_names":["F2:side:l2|F2:top"],"height":"18","angle":"45 deg","position":"inside"}
      #|{"id":4,"name":"S4","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[12,-6],"fixed":false},{"id":"q1","pos":[21,-6],"fixed":false},{"id":"q2","pos":[14,12],"fixed":false},{"id":"q3","pos":[5,12],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":5,"name":"E5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"60"}}
      #|{"id":6,"name":"U6","type":"sheet_unfold","suppressed":false,"body":"P"}
    ),
    [("P", 16067.5771709, 16815.3701237)],
    [
      "`P`: what E5 cut reaches the edge of F2: not supported yet at a slant, on a roll or across a bend",
    ],
  )
  // tiltY
  sheet_gives(
    (
      #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[97,0],"fixed":false},{"id":"q2","pos":[97,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":4,"name":"S4","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"YZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[22,-6],"fixed":false},{"id":"q1","pos":[30,-6],"fixed":false},{"id":"q2","pos":[24,12],"fixed":false},{"id":"q3","pos":[16,12],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":5,"name":"E5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"positive","distance":"33"}}
      #|{"id":6,"name":"U6","type":"sheet_unfold","suppressed":false,"body":"P"}
    ),
    [("P", 9700.0, 10288.0)],
    [
      "`P`: what E5 cut reaches the edge of F2: not supported yet at a slant, on a roll or across a bend",
    ],
  )
  // low beside a flange
  sheet_gives(
    (
      #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[80,0],"fixed":false},{"id":"q2","pos":[80,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[40.0,50,2]],"edge_names":["F2:side:l2|F2:top"],"height":"26","angle":"120 deg","position":"inside","radius":"8"}
      #|{"id":5,"name":"B5","type":"box","suppressed":false,"corner":[41.5,47.5,-1],"length":"17","width":"60","height":"11","operation":"cut"}
    ),
    [("P", 9633.36636325, 10194.2005223)],
    ["the cut removes no material; check that the box overlaps a body"],
  )
  // slot
  sheet_gives(
    (
      #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[120,0],"fixed":false},{"id":"q2","pos":[120,64],"fixed":false},{"id":"q3","pos":[0,64],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":5,"name":"B5","type":"box","suppressed":false,"corner":[12,34,8],"length":"17","width":"60","height":"7","operation":"cut"}
    ),
    [("P", 15360.0, 16096.0)],
    ["the cut removes no material; check that the box overlaps a body"],
  )
  // tilt
  sheet_gives(
    (
      #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[120,0],"fixed":false},{"id":"q2","pos":[120,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":4,"name":"S4","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[12,-6],"fixed":false},{"id":"q1","pos":[21,-6],"fixed":false},{"id":"q2","pos":[31,12],"fixed":false},{"id":"q3","pos":[22,12],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":5,"name":"E5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"300"}}
    ),
    [("P", 12000.0, 12680.0)],
    [
      "`P`: what E5 cut reaches the edge of F2: not supported yet at a slant, on a roll or across a bend",
    ],
  )
}

///|
test "a cut that takes only the outside of a bend is refused" {
  let text =
    $|{"format":"solidcraft/99","name":"f34","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"3 mm","k_factor":"0.44","gap":"Thickness","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"next_id":8,"features":[
    $|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[79,0],"fixed":false},{"id":"q2","pos":[79,72],"fixed":false},{"id":"q3","pos":[0,72],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
    $|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},
    $|{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[39.5,72,2]],"edge_names":["F2:side:l2|F2:top"],"height":"24","angle":"120 deg","position":"inside"},
    $|{"id":4,"name":"S4","type":"box","suppressed":false,"corner":["22","68","-1"],"length":"19","width":"30","height":"8","operation":"cut"}]}
  let model = @build.Model::open(@utf8.encode(text))
  guard! model.features()[3].outcome is Failed(why)
  assert_eq(
    why, "`P`: what S4 cut leaves a recess in bend 1: not supported yet at a slant, on a roll or in a bend",
  )
}
