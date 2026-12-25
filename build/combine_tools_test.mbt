// What a combine with several tools leaves. The numbers are those of SolidCraft's app.

///|
/// `intersection_tool_union` of `crates/doc/src/eval.rs`: the tools of an intersection act as one
/// body, so what lies in any of them stays.
test "an intersection keeps what lies in any of its tools" {
  let apart =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"30","width":"20","height":"10","operation":"new_body","body_names":["A"]},
    #|{"id":3,"name":"Cyl3","type":"cylinder","base":["8","10","-1"],"axis":[0,0,1],"radius":"3","height":"12","operation":"new_body","body_names":["T"]},
    #|{"id":4,"name":"Cyl4","type":"cylinder","base":["20","10","-1"],"axis":[0,0,1],"radius":"4","height":"12","operation":"new_body","body_names":["U"]},
    #|{"id":5,"name":"C5","type":"combine","target":"A","tools":["T","U"],"operation":"intersect","keep_tools":true}]}
  builds(apart, 99, [
    ("A", 282.7433388230814),
    ("A (1)", 502.6548245743669),
    ("T", 339.29200658769764),
    ("U", 603.1857894892403),
  ])
  // A sheet: three quarters and a bit of the plate, by two boxes that overlap.
  let sheet =
    #|{"format":"solidcraft/99","name":"D","units":"mm","next_id":90,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"5 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[
    #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"points":[{"id":"q0","pos":[0,0]},{"id":"q1","pos":[60,0]},{"id":"q2","pos":[60,40]},{"id":"q3","pos":[0,40]}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
    #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},
    #|{"id":3,"name":"Box3","type":"box","corner":["-1","-1","-3"],"length":"41","width":"42","height":"8","operation":"new_body","body_names":["T"]},
    #|{"id":4,"name":"Box4","type":"box","corner":["20","-1","-3"],"length":"42","width":"20","height":"8","operation":"new_body","body_names":["U"]},
    #|{"id":5,"name":"C5","type":"combine","target":"P","tools":["T","U"],"operation":"intersect","keep_tools":false}]}
  builds(sheet, 99, [("P", 3960.0)])
}
