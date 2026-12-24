// Flanges and tabs on sheets with spline outlines. New in this port: SolidCraft 0.70.0 gave the
// volumes and areas.

///|
test "a tab drawn with a closed spline is put where it was drawn" {
  perforated_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[80,0],"fixed":false},{"id":"q2","pos":[80,60],"fixed":false},{"id":"q3","pos":[0,60],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"drawn_material"},"body_names":["P"],"flip":false}
      #|{"id":4,"name":"S4","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[17.745586431561293,-5.831422365813044],"fixed":false},{"id":"q1","pos":[26.312053451366054,-10.331422365813044],"fixed":false},{"id":"q2","pos":[35.74558643156129,-5.831422365813044],"fixed":false},{"id":"q3","pos":[31.245586431561293,7.668577634186956],"fixed":false},{"id":"q4","pos":[22.245586431561293,5.868577634186957],"fixed":false}],"curves":[{"id":"s0","type":"spline","pts":[0,1,2,3,4,0],"closed":true,"construction":false}]}}
      #|{"id":5,"name":"S5","type":"sheet_tab","sketch":4,"profiles":{"type":"all"}}
    ),
    9923.92049284,
    10514.1018544,
  )
}

///|
test "a flange beside a spline outline is relieved" {
  perforated_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"4 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[67,0],"fixed":false},{"id":"q2","pos":[80.85193156369164,20.333333333333332],"fixed":false},{"id":"q3","pos":[60,40.666666666666664],"fixed":false},{"id":"q4","pos":[67,61],"fixed":false},{"id":"q5","pos":[0,61],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"s","type":"spline","pts":[1,2,3,4],"construction":false},{"id":"l2","type":"line","a":4,"b":5,"construction":false},{"id":"l3","type":"line","a":5,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"drawn_material"},"body_names":["P"],"flip":true}
      #|{"id":5,"name":"S5","type":"sheet_flange","edges":[[33.5,0,0],[33.5,61,0],[0,30.5,0]],"height":"13","angle":"45 deg","position":"inside"}
    ),
    13302.100553,
    14102.5378518,
  )
}
