// Sheets with free curves in their outlines. New in this port: SolidCraft 0.70.0 gave the volumes,
// areas and messages.

///|
test "sheets with splines in their outlines" {
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[77,0],"fixed":false},{"id":"q2","pos":[87,18.0],"fixed":false},{"id":"q3","pos":[68,36.0],"fixed":false},{"id":"q4","pos":[77,54],"fixed":false},{"id":"q5","pos":[0,54],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"s","type":"spline","pts":[1,2,3,4],"construction":false},{"id":"l2","type":"line","a":4,"b":5,"construction":false},{"id":"l3","type":"line","a":5,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":4,"name":"S4","type":"sheet_perforate","diameter":"2","pitch":"9"}
    ),
    7996.77871014,
    9266.87549867,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[83,0],"fixed":false},{"id":"q2","pos":[102,26.666666666666668],"fixed":false},{"id":"q3","pos":[74,53.333333333333336],"fixed":false},{"id":"q4","pos":[83,80],"fixed":false},{"id":"q5","pos":[0,80],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"s","type":"spline","pts":[1,2,3,4],"construction":false,"control":true,"degree":3},{"id":"l2","type":"line","a":4,"b":5,"construction":false},{"id":"l3","type":"line","a":5,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"drawn_material"},"body_names":["P"],"flip":true}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[0,0,-40.0]],"height":"15","angle":"90 deg","position":"inside"}
    ),
    15553.9822369,
    16257.9555328,
    [],
  )
}

///|
test "sheets with conics in their outlines" {
  convert_gives(
    (
      #|{"name":"M","thickness":"1 mm","bend_radius":"4 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[67,0],"fixed":false},{"id":"q2","pos":[67,77],"fixed":false},{"id":"q3","pos":[0,77],"fixed":false},{"id":"q4","pos":[97,38.5],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"c0","type":"conic","a":1,"b":2,"apex":4,"rho":0.7,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":true}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[0,38.5,0]],"height":"15","angle":"90 deg","position":"inside"}
      #|{"id":4,"name":"S4","type":"sheet_perforate","diameter":"2","pitch":"7"}
    ),
    6669.03682073,
    14472.8108278,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"4 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[33.0,39.5],"fixed":false},{"id":"q1","pos":[66,39.5],"fixed":false}],"curves":[{"id":"e1","type":"ellipse","c":0,"m":1,"r":39.5,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":true}
      #|{"id":4,"name":"S4","type":"sheet_perforate","diameter":"2","pitch":"9"}
    ),
    7882.2559676,
    8954.45491837,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[67,0],"fixed":false},{"id":"q2","pos":[67,70],"fixed":false},{"id":"q3","pos":[0,70],"fixed":false},{"id":"q4","pos":[97,49.0],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"c0","type":"conic","a":1,"b":2,"apex":4,"rho":0.5,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"drawn_material"},"body_names":["P"],"flip":true}
    ),
    10780.0,
    11344.5534306,
    [],
  )
}

///|
test "sheets folded across free curves" {
  convert_gives(
    (
      #|{"name":"M","thickness":"1 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[71,0],"fixed":false},{"id":"q2","pos":[81,23.666666666666668],"fixed":false},{"id":"q3","pos":[62,47.333333333333336],"fixed":false},{"id":"q4","pos":[71,71],"fixed":false},{"id":"q5","pos":[0,71],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"s","type":"spline","pts":[1,2,3,4],"construction":false},{"id":"l2","type":"line","a":4,"b":5,"construction":false},{"id":"l3","type":"line","a":5,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"drawn_material"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sheet_fold","a":[7.1000000000000005,0,-35.5],"b":[63.9,0,-35.5],"angle":"60","position":"centre","fixed":[35.5,0,-21.3]}
      #|{"id":5,"name":"S5","type":"sheet_unfold","body":"P"}
    ),
    5066.91506922,
    10430.1864986,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"1 mm","bend_radius":"4 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[75,0],"fixed":false},{"id":"q2","pos":[88,23.0],"fixed":false},{"id":"q3","pos":[66,46.0],"fixed":false},{"id":"q4","pos":[75,69],"fixed":false},{"id":"q5","pos":[0,69],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"s","type":"spline","pts":[1,2,3,4],"construction":false,"control":true,"degree":3},{"id":"l2","type":"line","a":4,"b":5,"construction":false},{"id":"l3","type":"line","a":5,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"drawn_material"},"body_names":["P"],"flip":true}
      #|{"id":3,"name":"S3","type":"sheet_fold","a":[7.5,0,-34.5],"b":[67.5,0,-34.5],"angle":"60","position":"centre","fixed":[37.5,0,-20.7]}
      #|{"id":5,"name":"S5","type":"sheet_unfold","body":"P"}
    ),
    5244.0,
    10777.6209474,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"1 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[95,0],"fixed":false},{"id":"q2","pos":[95,52],"fixed":false},{"id":"q3","pos":[0,52],"fixed":false},{"id":"q4","pos":[125,36.4],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"c0","type":"conic","a":1,"b":2,"apex":4,"rho":0.5,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"drawn_material"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sheet_fold","a":[9.5,0,-26.0],"b":[85.5,0,-26.0],"angle":"60","position":"centre","fixed":[47.5,0,-15.6]}
      #|{"id":5,"name":"S5","type":"sheet_unfold","body":"P"}
    ),
    5460.0,
    11224.3543684,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"1 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[38.0,35.5],"fixed":false},{"id":"q1","pos":[76,44.5],"fixed":false}],"curves":[{"id":"e1","type":"ellipse","c":0,"m":1,"r":23.666666666666668,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"drawn_material"},"body_names":["P"],"flip":true}
      #|{"id":3,"name":"S3","type":"sheet_fold","a":[7.6000000000000005,0,-35.5],"b":[68.4,0,-35.5],"angle":"60","position":"centre","fixed":[38.0,0,-21.3]}
      #|{"id":5,"name":"S5","type":"sheet_unfold","body":"P"}
    ),
    2903.50038882,
    6007.01017869,
    [],
  )
}

///|
test "holes along free curves in sheets" {
  convert_gives(
    (
      #|{"name":"M","thickness":"1 mm","bend_radius":"4 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[80,0],"fixed":false},{"id":"q2","pos":[80,60],"fixed":false},{"id":"q3","pos":[0,60],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"drawn_material"},"body_names":["P"],"flip":false}
      #|{"id":4,"name":"S4","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[14.83173684190869,33.20396008612338],"fixed":false},{"id":"q1","pos":[32.83173684190869,33.20396008612338],"fixed":false},{"id":"q2","pos":[27.102365027619634,53.003960086123385],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"c0","type":"conic","a":1,"b":0,"apex":2,"rho":0.35,"construction":false}]}}
      #|{"id":5,"name":"S5","type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"cut","targets":["P"],"extent":{"convention":"total_distance","direction":"symmetric","distance":"30"}}
    ),
    4712.04537208,
    9746.17934725,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"1 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[80,0],"fixed":false},{"id":"q2","pos":[80,60],"fixed":false},{"id":"q3","pos":[0,60],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"drawn_material"},"body_names":["P"],"flip":true}
      #|{"id":4,"name":"S4","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[19.196527615797553,58.01215550475112],"fixed":false},{"id":"q1","pos":[28.196527615797553,56.66458121180085],"fixed":false}],"curves":[{"id":"e1","type":"ellipse","c":0,"m":1,"r":5.3999999999999995,"construction":false}]}}
      #|{"id":5,"name":"S5","type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"cut","targets":["P"],"extent":{"convention":"total_distance","direction":"symmetric","distance":"30"}}
      #|{"id":3,"name":"S3","type":"sheet_fold","a":[44.0,1,0],"b":[44.0,59,0],"angle":"30","position":"centre","fixed":[10,30.0,0]}
      #|{"id":9,"name":"S9","type":"sheet_unfold","body":"P"}
    ),
    4688.12260693,
    9667.07528972,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[80,0],"fixed":false},{"id":"q2","pos":[80,60],"fixed":false},{"id":"q3","pos":[0,60],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"drawn_material"},"body_names":["P"],"flip":true}
      #|{"id":4,"name":"S4","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[33.90574704720299,29.94131620395487],"fixed":false},{"id":"q1","pos":[42.90574704720299,25.44131620395487],"fixed":false},{"id":"q2","pos":[51.90574704720299,29.94131620395487],"fixed":false},{"id":"q3","pos":[47.40574704720299,43.44131620395487],"fixed":false},{"id":"q4","pos":[38.40574704720299,41.64131620395487],"fixed":false}],"curves":[{"id":"s0","type":"spline","pts":[0,1,2,3],"construction":false},{"id":"l1","type":"line","a":3,"b":4,"construction":false},{"id":"l2","type":"line","a":4,"b":0,"construction":false}]}}
      #|{"id":5,"name":"S5","type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"cut","targets":["P"],"extent":{"convention":"total_distance","direction":"symmetric","distance":"30"}}
      #|{"id":3,"name":"S3","type":"sheet_fold","a":[44.0,1,0],"b":[44.0,59,0],"angle":"60","position":"centre","fixed":[10,30.0,0]}
      #|{"id":9,"name":"S9","type":"sheet_unfold","body":"P"}
    ),
    9117.41878503,
    9792.13865887,
    [],
  )
}

///|
test "tabs along free curves" {
  convert_gives(
    (
      #|{"name":"M","thickness":"1 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[80,0],"fixed":false},{"id":"q2","pos":[80,60],"fixed":false},{"id":"q3","pos":[0,60],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"drawn_material"},"body_names":["P"],"flip":false}
      #|{"id":4,"name":"S4","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[26.897552203452797,1.8003975632475546],"fixed":false},{"id":"q1","pos":[32.8975522034528,-0.812542021317566],"fixed":false}],"curves":[{"id":"e1","type":"ellipse","c":0,"m":1,"r":3.5999999999999996,"construction":false}]}}
      #|{"id":5,"name":"S5","type":"sheet_tab","sketch":4,"profiles":{"type":"all"}}
    ),
    4817.48760001,
    9916.76237485,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[80,0],"fixed":false},{"id":"q2","pos":[80,60],"fixed":false},{"id":"q3","pos":[0,60],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"drawn_material"},"body_names":["P"],"flip":false}
      #|{"id":4,"name":"S4","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[16.97136163751962,-3.3463395529037743],"fixed":false},{"id":"q1","pos":[22.97136163751962,-6.346339552903775],"fixed":false},{"id":"q2","pos":[28.97136163751962,-3.3463395529037743],"fixed":false},{"id":"q3","pos":[25.97136163751962,5.653660447096225],"fixed":false},{"id":"q4","pos":[19.97136163751962,4.453660447096226],"fixed":false}],"curves":[{"id":"s0","type":"spline","pts":[0,1,2,3],"construction":false},{"id":"l1","type":"line","a":3,"b":4,"construction":false},{"id":"l2","type":"line","a":4,"b":0,"construction":false}]}}
      #|{"id":5,"name":"S5","type":"sheet_tab","sketch":4,"profiles":{"type":"all"}}
    ),
    9726.60401126,
    10306.6089917,
    [],
  )
}

///|
test "free curves beside flanges, jogs and folds" {
  convert_gives(
    (
      #|{"name":"M","thickness":"1.5 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[82,0],"fixed":false},{"id":"q2","pos":[95.55125844044412,18.333333333333332],"fixed":false},{"id":"q3","pos":[75,36.666666666666664],"fixed":false},{"id":"q4","pos":[82,55],"fixed":false},{"id":"q5","pos":[0,55],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"s","type":"spline","pts":[1,2,3,4],"construction":false},{"id":"l2","type":"line","a":4,"b":5,"construction":false},{"id":"l3","type":"line","a":5,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"extrude","sketch":1,"profiles":{"type":"drawn_material"},"operation":"new_body","body_names":["P"],"extent":{"convention":"total_distance","direction":"positive","distance":"1.5"}}
      #|{"id":9,"name":"S9","type":"sheet_recognize","body":"P"}
      #|{"id":20,"name":"S20","type":"sheet_fold","a":[32.800000000000004,1,1.5],"b":[32.800000000000004,54,1.5],"angle":"45","position":"centre","fixed":[5,27.5,1.5]}
    ),
    6975.69243005,
    9738.20065749,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"1.5 mm","bend_radius":"4 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[50,0],"fixed":false},{"id":"q2","pos":[50,41],"fixed":false},{"id":"q3","pos":[0,41],"fixed":false},{"id":"q4","pos":[69.07376012976015,19.482213459775533],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"c0","type":"conic","a":1,"b":2,"apex":4,"rho":0.4,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"extrude","sketch":1,"profiles":{"type":"drawn_material"},"operation":"new_body","body_names":["P"],"extent":{"convention":"total_distance","direction":"positive","distance":"1.5"}}
      #|{"id":9,"name":"S9","type":"sheet_recognize","body":"P"}
      #|{"id":20,"name":"S20","type":"sheet_flange","edges":[[25.0,0,0]],"height":"13","angle":"60 deg","position":"inside"}
    ),
    4262.55114587,
    6004.35437962,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"1 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[89,0],"fixed":false},{"id":"q2","pos":[97.78210953978271,22.666666666666668],"fixed":false},{"id":"q3","pos":[82,45.333333333333336],"fixed":false},{"id":"q4","pos":[89,68],"fixed":false},{"id":"q5","pos":[0,68],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"s","type":"spline","pts":[1,2,3,4],"construction":false},{"id":"l2","type":"line","a":4,"b":5,"construction":false},{"id":"l3","type":"line","a":5,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"extrude","sketch":1,"profiles":{"type":"drawn_material"},"operation":"new_body","body_names":["P"],"extent":{"convention":"total_distance","direction":"positive","distance":"1"}}
      #|{"id":3,"name":"S3","type":"box","corner":[0,0,0],"length":"1","width":"68","height":"17","operation":"join","targets":["P"]}
      #|{"id":9,"name":"S9","type":"sheet_recognize","body":"P"}
    ),
    7020.20488008,
    14526.8330964,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[84,0],"fixed":false},{"id":"q2","pos":[93.70743340823132,14.666666666666666],"fixed":false},{"id":"q3","pos":[88,29.333333333333332],"fixed":false},{"id":"q4","pos":[84,44],"fixed":false},{"id":"q5","pos":[0,44],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"s","type":"spline","pts":[1,2,3,4],"control":true,"degree":3,"construction":false},{"id":"l2","type":"line","a":4,"b":5,"construction":false},{"id":"l3","type":"line","a":5,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"extrude","sketch":1,"profiles":{"type":"drawn_material"},"operation":"new_body","body_names":["P"],"extent":{"convention":"total_distance","direction":"positive","distance":"2"}}
      #|{"id":3,"name":"S3","type":"box","corner":[0,0,0],"length":"2","width":"44","height":"20","operation":"join","targets":["P"]}
      #|{"id":9,"name":"S9","type":"sheet_recognize","body":"P"}
      #|{"id":20,"name":"S20","type":"sheet_unfold","body":"P"}
    ),
    8852.66194807,
    9596.73956851,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"1.5 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[86,0],"fixed":false},{"id":"q2","pos":[96.85823993099653,20.333333333333332],"fixed":false},{"id":"q3","pos":[79,40.666666666666664],"fixed":false},{"id":"q4","pos":[86,61],"fixed":false},{"id":"q5","pos":[0,61],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"s","type":"spline","pts":[1,2,3,4],"construction":false},{"id":"l2","type":"line","a":4,"b":5,"construction":false},{"id":"l3","type":"line","a":5,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"drawn_material"},"body_names":["P"],"flip":false}
      #|{"id":5,"name":"S5","type":"sheet_flange","edges":[[43.0,0,0],[43.0,61,0],[0,30.5,0]],"height":"13","angle":"90 deg","position":"inside"}
      #|{"id":20,"name":"S20","type":"sheet_unfold","body":"P"}
    ),
    11432.3238646,
    15803.2348811,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"1 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[55,0],"fixed":false},{"id":"q2","pos":[63.37993912957567,18.666666666666668],"fixed":false},{"id":"q3","pos":[48,37.333333333333336],"fixed":false},{"id":"q4","pos":[55,56],"fixed":false},{"id":"q5","pos":[0,56],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"s","type":"spline","pts":[1,2,3,4],"construction":false},{"id":"l2","type":"line","a":4,"b":5,"construction":false},{"id":"l3","type":"line","a":5,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"drawn_material"},"body_names":["P"],"flip":false}
      #|{"id":5,"name":"S5","type":"sheet_fold","a":[53.84897506401684,1,0],"b":[53.84897506401684,55,0],"angle":"50","position":"centre","fixed":[5,28.0,0]}
      #|{"id":20,"name":"S20","type":"sheet_unfold","body":"P"}
    ),
    3108.18517816,
    6448.57478398,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"1 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[61,0],"fixed":false},{"id":"q2","pos":[61,52],"fixed":false},{"id":"q3","pos":[0,52],"fixed":false},{"id":"q4","pos":[36.6,26.0],"fixed":false},{"id":"q5","pos":[45.6,26.95997748767189],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false},{"id":"e1","type":"ellipse","c":4,"m":5,"r":5,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"drawn_material"},"body_names":["P"],"flip":false}
      #|{"id":5,"name":"S5","type":"sheet_jog","a":[24.400000000000002,1,0],"b":[24.400000000000002,51,0],"offset":"8","measure":"outside","angle":"60 deg","position":"centre","fixed":[5,26.0,0]}
    ),
    3047.700256,
    6367.4005357,
    [],
  )
}

///|
test "a wall whose edge closes on itself is refused" {
  let why = (sketch : String) => {
    let base =
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"drawn_material"},"body_names":["P"]}
    opened([sketch, base]).features()[1].reason()
  }
  assert_eq(
    why(
      (
        #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[55.199999999999996,-8],"fixed":false},{"id":"q2","pos":[92,26.400000000000002],"fixed":false},{"id":"q3","pos":[46.0,66],"fixed":false},{"id":"q4","pos":[5,39.6],"fixed":false}],"curves":[{"id":"s","type":"spline","pts":[0,1,2,3,4,0],"closed":true,"construction":false}]}}
      ),
    ),
    Some("invalid input: a solid needs 4…200000 faces"),
  )
  assert_eq(
    why(
      (
        #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[64,0],"fixed":false},{"id":"q2","pos":[64,54],"fixed":false},{"id":"q3","pos":[0,54],"fixed":false},{"id":"q4","pos":[19.2,16.2],"fixed":false},{"id":"q5","pos":[44.8,18.9],"fixed":false},{"id":"q6","pos":[38.4,37.8],"fixed":false},{"id":"q7","pos":[22.4,32.4],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false},{"id":"s","type":"spline","pts":[4,5,6,7,4],"closed":true,"construction":false}]}}
      ),
    ),
    Some("invalid input: sew: a degenerate edge"),
  )
}
