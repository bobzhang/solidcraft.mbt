// Holes that go through a panel of a sheet at a slant: the app's answers.

///|
test "a round hole at a slant through a panel is cut as its shadow" {
  convert_gives(
    (
      #|{"name":"M","thickness":"3 mm","bend_radius":"1 mm","k_factor":"0.44","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[60,25,3]],"height":"40","angle":"30 deg","position":"inside"}
      #|{"id":4,"name":"S4","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[79.05255888325766,18.5],"fixed":false}],"curves":[{"id":"c0","type":"circle","c":0,"r":2,"construction":false}]}}
      #|{"id":5,"name":"S5","type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"200"}}
    ),
    14810.5055034,
    10820.4189062,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"3 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[60,25,3]],"height":"40","angle":"30 deg","position":"inside"}
      #|{"id":4,"name":"S4","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[79.05255888325766,10.5],"fixed":false},{"id":"q1","pos":[79.05255888325766,26.5],"fixed":false}],"curves":[{"id":"c0","type":"circle","c":0,"r":3,"construction":false},{"id":"c1","type":"circle","c":1,"r":1.5,"construction":false}]}}
      #|{"id":5,"name":"S5","type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"200"}}
    ),
    14705.6161882,
    10812.0552427,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"1.5 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[60,25,0]],"height":"40","angle":"30 deg","position":"inside"}
      #|{"id":4,"name":"S4","type":"cylinder","base":["79.052559","18.5","-90"],"axis":[0,0,1],"radius":"2","height":"180","operation":"cut"}
      #|{"id":6,"name":"S6","type":"sheet_unfold","body":"P"}
    ),
    7430.34364848,
    10378.4709773,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"1.5 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[60,25,0]],"height":"40","angle":"45 deg","position":"inside"}
      #|{"id":4,"name":"S4","type":"cylinder","base":["75.556349","25","-90"],"axis":[0,0,1],"radius":"2","height":"180","operation":"cut"}
      #|{"id":5,"name":"S5","type":"sheet_flange","edges":[[0,25,0]],"height":"12","angle":"90 deg","position":"inside"}
    ),
    8107.84606118,
    11313.7719797,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[60,25,2]],"height":"40","angle":"20 deg","position":"inside"}
      #|{"id":4,"name":"S4","type":"cylinder","base":["80.673238","18.5","-90"],"axis":[0,0,1],"radius":"2","height":"180","operation":"cut"}
    ),
    9931.08908621,
    10558.5891767,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"3 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[60,25,3]],"height":"40","angle":"30 deg","position":"inside"}
      #|{"id":4,"name":"S4","type":"cylinder","base":["79.052559","18.5","-90"],"axis":[0,0,1],"radius":"3","height":"180","operation":"cut"}
    ),
    14743.8582694,
    10795.8082638,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"1.5 mm","bend_radius":"2 mm","k_factor":"0.44","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[60,25,0]],"height":"40","angle":"60 deg","position":"inside"}
      #|{"id":4,"name":"S4","type":"cylinder","base":["71.000000","18.5","-90"],"axis":[0,0,1],"radius":"2","height":"180","operation":"cut"}
    ),
    7359.58909095,
    10296.3707023,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"1 mm","k_factor":"0.44","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[60,25,2]],"height":"40","angle":"60 deg","position":"inside"}
      #|{"id":4,"name":"S4","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[71.0,17],"fixed":false},{"id":"q1","pos":[71.0,33],"fixed":false}],"curves":[{"id":"c0","type":"circle","c":0,"r":3,"construction":false},{"id":"c1","type":"circle","c":1,"r":1.5,"construction":false}]}}
      #|{"id":5,"name":"S5","type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"200"}}
    ),
    9659.30959,
    10369.930077,
    [],
  )
}

///|
test "a hole at a slant in a sheet: base" {
  convert_gives(
    (
      #|{"name":"M","thickness":"3 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":4,"name":"S4","type":"cylinder","base":["45.109018","17.956393","-35.218036"],"axis":[-0.5,0.2,1],"radius":"2","height":"80","operation":"cut"}
    ),
    8937.7952243,
    6668.53415367,
    [],
  )
}

///|
test "a hole at a slant in a sheet: slot" {
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":4,"name":"S4","type":"sketch","plane":{"type":"custom","plane":{"origin":[20,18.5,0],"x_dir":[1.0,0.0,0.0],"y_dir":[0.0,0.8944271909999159,-0.4472135954999579]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[-5,-4.5],"fixed":false},{"id":"q1","pos":[5,-4.5],"fixed":false},{"id":"q2","pos":[5,4.5],"fixed":false},{"id":"q3","pos":[-5,4.5],"fixed":false},{"id":"q4","pos":[5,0],"fixed":false},{"id":"q5","pos":[-5,0],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"g1","type":"arc","c":4,"a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"g3","type":"arc","c":5,"a":3,"b":0,"construction":false}]}}
      #|{"id":5,"name":"S5","type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"100"}}
    ),
    5618.50254221,
    6162.9314413,
    [],
  )
}

///|
test "a hole at a slant in a sheet: flbase" {
  convert_gives(
    (
      #|{"name":"M","thickness":"3 mm","bend_radius":"3 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[60,25,0]],"height":"30","angle":"45 deg","position":"inside"}
      #|{"id":4,"name":"S4","type":"cylinder","base":["27.500000","0.611456","-35.777088"],"axis":[0,0.5,1],"radius":"3","height":"80","operation":"cut"}
    ),
    13162.7238569,
    9675.48119471,
    [],
  )
}

///|
test "a hole at a slant in a sheet: later" {
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":4,"name":"S4","type":"cylinder","base":["20.000000","0.611456","-35.777088"],"axis":[0,0.5,1],"radius":"4.5","height":"80","operation":"cut"}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[60,25,0]],"height":"30","angle":"60 deg","position":"inside"}
    ),
    8692.02727218,
    9310.16692471,
    [],
  )
}

///|
test "a hole at a slant in a sheet: fold" {
  convert_gives(
    (
      #|{"name":"M","thickness":"3 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":4,"name":"S4","type":"cylinder","base":["-2.938494","25.000000","-32.769277"],"axis":[0.7,0,1],"radius":"4.5","height":"80","operation":"cut"}
      #|{"id":5,"name":"S5","type":"sheet_fold","a":[42,1,0],"b":[42,49,0],"angle":"50","position":"centre","fixed":[5,25,0]}
    ),
    8777.09576915,
    6621.27142393,
    [],
  )
}

///|
test "a hole at a slant in a sheet: unfold" {
  convert_gives(
    (
      #|{"name":"M","thickness":"3 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[60,25,3]],"height":"30","angle":"45 deg","position":"inside"}
      #|{"id":4,"name":"S4","type":"cylinder","base":["27.500000","7.111456","-35.777088"],"axis":[0,0.5,1],"radius":"2","height":"80","operation":"cut"}
      #|{"id":6,"name":"S6","type":"sheet_unfold","body":"P"}
    ),
    13170.7816256,
    9658.72470163,
    [],
  )
}

///|
test "a hole at a slant in a sheet: tilted" {
  convert_gives(
    (
      #|{"name":"M","thickness":"1.5 mm","bend_radius":"3 mm","k_factor":"0.44","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[60,25,1.5]],"height":"30","angle":"60 deg","position":"inside"}
      #|{"id":4,"name":"S4","type":"sketch","plane":{"type":"custom","plane":{"origin":[27.5,18.5,0],"x_dir":[1.0,0.0,0.0],"y_dir":[0.0,0.8944271909999159,-0.4472135954999579]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[-5,-4.5],"fixed":false},{"id":"q1","pos":[5,-4.5],"fixed":false},{"id":"q2","pos":[5,4.5],"fixed":false},{"id":"q3","pos":[-5,4.5],"fixed":false},{"id":"q4","pos":[5,0],"fixed":false},{"id":"q5","pos":[-5,0],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"g1","type":"arc","c":4,"a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"g3","type":"arc","c":5,"a":3,"b":0,"construction":false}]}}
      #|{"id":5,"name":"S5","type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"100"}}
      #|{"id":6,"name":"S6","type":"sheet_unfold","body":"P"}
    ),
    6368.74620278,
    8985.14304987,
    [],
  )
}

///|
test "a hole at a slant in a sheet: round" {
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":4,"name":"S4","type":"sketch","plane":{"type":"custom","plane":{"origin":[27.5,18.5,0],"x_dir":[0.37139067635410367,0.9284766908852592,0.0],"y_dir":[-0.8174781439921426,0.326991257596857,-0.4741373235154427]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[-6.5,-5],"fixed":false},{"id":"q1","pos":[6.5,-5],"fixed":false},{"id":"q2","pos":[8,-3.5],"fixed":false},{"id":"q3","pos":[8,3.5],"fixed":false},{"id":"q4","pos":[6.5,5],"fixed":false},{"id":"q5","pos":[-6.5,5],"fixed":false},{"id":"q6","pos":[-8,3.5],"fixed":false},{"id":"q7","pos":[-8,-3.5],"fixed":false},{"id":"q8","pos":[6.5,-3.5],"fixed":false},{"id":"q9","pos":[6.5,3.5],"fixed":false},{"id":"q10","pos":[-6.5,3.5],"fixed":false},{"id":"q11","pos":[-6.5,-3.5],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"g1","type":"arc","c":8,"a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"g3","type":"arc","c":9,"a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"g5","type":"arc","c":10,"a":5,"b":6,"construction":false},{"id":"l6","type":"line","a":6,"b":7,"construction":false},{"id":"g7","type":"arc","c":11,"a":7,"b":0,"construction":false}]}}
      #|{"id":5,"name":"S5","type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"100"}}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[60,25,0]],"height":"30","angle":"60 deg","position":"inside"}
    ),
    8458.75723612,
    9121.10646094,
    [],
  )
}

///|
test "a hole at a slant in a sheet: push" {
  convert_gives(
    (
      #|{"name":"M","thickness":"3 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"]}
      #|{"id":4,"name":"S4","type":"cylinder","base":["16.766874","4.189165","-35.777088"],"axis":[0.3,0.4,1],"radius":"3","height":"80","operation":"cut"}
      #|{"id":5,"name":"S5","type":"fillet","edges":[[0,0,1.5]],"radius":"4"}
    ),
    8867.86493991,
    6635.70910811,
    [],
  )
}

///|
test "an ellipse cut at a slant is refused: its curve isn't the original's" {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"ellipse","units":"mm","next_id":90,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1.5 mm","bend_radius":"1 mm","k_factor":"0.44","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,50],"fixed":false},{"id":"q3","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"]},{"id":4,"name":"S4","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[27.5,18.5,0],"x_dir":[0.37139067635410367,0.9284766908852592,0.0],"y_dir":[-0.8174781439921426,0.326991257596857,-0.4741373235154427]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[5,0],"fixed":false}],"curves":[{"id":"e","type":"ellipse","c":0,"m":1,"r":3,"construction":false}]}},{"id":5,"name":"S5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"100"}}]}
      ),
    ),
  )
  let said = model.features().filter_map(f => f.reason()).join(" ; ")
  assert_true(
    said.contains("an ellipse or a conic cut through the sheet at a slant"),
  )
}
