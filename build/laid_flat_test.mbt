// Laid flat, what crosses a bend: the app's answers.

///|
test "a round hole across a bend keeps its walls apart laid flat" {
  convert_gives(
    (
      #|{"name":"M","thickness":"3 mm","bend_radius":"2 mm","k_factor":"0.44","gap":"Thickness","relief_width":"Thickness","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[95,0],"fixed":false},{"id":"q2","pos":[95,52],"fixed":false},{"id":"q3","pos":[0,52],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"cylinder","base":["69.5","26","-20"],"axis":[0,0,1],"radius":"7","height":"40","operation":"cut"}
      #|{"id":4,"name":"S4","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[62,52],"fixed":false},{"id":"q1","pos":[77,0],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}}
      #|{"id":5,"name":"S5","type":"sheet_fold","sketch":4,"curve":"l0","a":[62,52,0],"b":[77,0,0],"angle":"135","radius":"0.5","position":"centerline","stays":"right"}
      #|{"id":6,"name":"S6","type":"sheet_unfold","body":"P"}
    ),
    14358.1858799,
    10586.0708114,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"3 mm","k_factor":"0.33","gap":"Thickness","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"tear","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[88,0],"fixed":false},{"id":"q2","pos":[88,61],"fixed":false},{"id":"q3","pos":[0,61],"fixed":false},{"id":"q4","pos":[88,30.5],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":2,"b":3,"construction":false},{"id":"l2","type":"line","a":3,"b":0,"construction":false},{"id":"e","type":"arc","c":4,"a":1,"b":2,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[-5,29],"fixed":false},{"id":"q1","pos":[118,29],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}}
      #|{"id":4,"name":"S4","type":"sheet_fold","sketch":3,"curve":"l0","a":[-5,29,0],"b":[118,29,0],"angle":"45","radius":"0.5","position":"mould","stays":"right","body":"P"}
      #|{"id":5,"name":"S5","type":"sheet_unfold","body":"P"}
      #|{"id":6,"name":"S6","type":"cylinder","base":["25","26","-90"],"axis":[0,0,1],"radius":"5","height":"180","operation":"cut"}
    ),
    13501.3869333,
    14229.8559383,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[106,0],"fixed":false},{"id":"q2","pos":[106,65],"fixed":false},{"id":"q3","pos":[0,65],"fixed":false},{"id":"q4","pos":[106,32.5],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":2,"b":3,"construction":false},{"id":"l2","type":"line","a":3,"b":0,"construction":false},{"id":"e","type":"arc","c":4,"a":1,"b":2,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":true}
      #|{"id":3,"name":"S3","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[-5,38],"fixed":false},{"id":"q1","pos":[136,38],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}}
      #|{"id":4,"name":"S4","type":"sheet_fold","sketch":3,"curve":"l0","a":[-5,38,0],"b":[136,38,0],"angle":"120","position":"centerline","stays":"right","body":"P"}
      #|{"id":5,"name":"S5","type":"sheet_unfold","body":"P"}
      #|{"id":6,"name":"S6","type":"cylinder","base":["77","48","-90"],"axis":[0,0,1],"radius":"2","height":"180","operation":"cut"}
    ),
    17073.1744991,
    17856.5107628,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[32.5,28.0],"fixed":false}],"curves":[{"id":"o","type":"circle","c":0,"r":32.5,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":true}
      #|{"id":3,"name":"S3","type":"sheet_fold","a":[6.5,44.25,0],"b":[58.5,44.25,0],"angle":"45","position":"centre","fixed":[32.5,-1.5,0]}
      #|{"id":4,"name":"S4","type":"sheet_perforate","diameter":"2","pitch":"9"}
      #|{"id":5,"name":"S5","type":"sheet_unfold","body":"P"}
    ),
    6448.11892149,
    7233.51708489,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.5","gap":"0.5 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"round","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[98,0],"fixed":false},{"id":"q2","pos":[98,55],"fixed":false},{"id":"q3","pos":[0,55],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[49,55,2],[0,27.5,2],[49,0,2],[98,27.5,2]],"height":"17","angle":"90 deg","position":"inside","corners":[{"covering":"F3:bend.inner:F2:side:l3|F3:top:F2:side:l3","covered":"F3:bend.inner:F2:side:l2|F3:top:F2:side:l2","kind":"butt"}]}
      #|{"id":4,"name":"S4","type":"sheet_unfold","body":"P"}
    ),
    18358.9243286,
    19255.36216,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"3 mm","bend_radius":"1 mm","k_factor":"0.44","gap":"Thickness","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"round","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[78,0],"fixed":false},{"id":"q2","pos":[78,46],"fixed":false},{"id":"q3","pos":[0,46],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"extrude","sketch":1,"profiles":{"type":"drawn_material"},"extent":{"convention":"total_distance","direction":"positive","distance":"30"},"operation":"new_body","body_names":["P"],"taper":"20 deg"}
      #|{"id":9,"name":"S9","type":"sheet_surface_convert","body":"P","bends":[[0,23.0,0],[78,23.0,0],[39.0,0,0],[39.0,46,0]],"skip":[[39.0,23.0,30]]}
      #|{"id":20,"name":"S20","type":"sheet_unfold","body":"P"}
    ),
    26401.8623134,
    18963.3213695,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.5","gap":"1 mm","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,80],"fixed":false},{"id":"q3","pos":[0,80],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"cylinder","base":["21","61","-20"],"axis":[0,0,1],"radius":"2","height":"40","operation":"cut"}
      #|{"id":4,"name":"S4","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[35,0],"fixed":false},{"id":"q1","pos":[12,80],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}}
      #|{"id":5,"name":"S5","type":"sheet_fold","sketch":4,"curve":"l0","a":[35,0,0],"b":[12,80,0],"angle":"90 deg","position":"centerline","flip":true,"fixed":[32,33,0]}
      #|{"id":6,"name":"S6","type":"sheet_unfold","body":"P"}
      #|{"id":7,"name":"S7","type":"cylinder","base":["18","18","-90"],"axis":[0,0,1],"radius":"3","height":"180","operation":"cut"}
    ),
    9518.31859101,
    10141.1504441,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"3 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"1 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[112,0],"fixed":false},{"id":"q2","pos":[112,48],"fixed":false},{"id":"q3","pos":[0,48],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sheet_jog","a":[-5,18.5,0],"b":[142,18.5,0],"offset":"15","measure":"inside","angle":"75 deg","position":"middle","flip":true,"stays":"left"}
      #|{"id":4,"name":"S4","type":"sheet_unfold","body":"P"}
      #|{"id":5,"name":"S5","type":"cylinder","base":["80","8","-90"],"axis":[0,0,1],"radius":"3","height":"180","operation":"cut"}
    ),
    16043.1769984,
    11712,
    [],
  )
  convert_gives(
    (
      #|{"name":"M","thickness":"3 mm","bend_radius":"2 mm","k_factor":"0.5","gap":"0.5 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"round","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[65,0],"fixed":false},{"id":"q2","pos":[65,59],"fixed":false},{"id":"q3","pos":[0,59],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sheet_flange","edges":[[65,29.5,3],[32.5,59,3]],"height":"22","angle":"60 deg","position":"middle"}
      #|{"id":4,"name":"S4","type":"sheet_corner_join","covering":"F3:bend.inner:F2:side:l2|F3:top:F2:side:l2","covered":"F3:bend.inner:F2:side:l1|F3:top:F2:side:l1","kind":"partial_overlap","overlap":"1.5","gap":"2"}
      #|{"id":5,"name":"S5","type":"sheet_unfold","body":"P"}
    ),
    19679.5458796,
    14238.1598622,
    [],
  )
}

///|
test "laid flat, only the walls in the panels are round" {
  // the walls of a hole across the bend: one and two arcs in the panels, two curves in the bend
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"f35","units":"mm","params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"3 mm","bend_radius":"2 mm","k_factor":"0.44","gap":"Thickness","relief_width":"Thickness","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[95,0],"fixed":false},{"id":"q2","pos":[95,52],"fixed":false},{"id":"q3","pos":[0,52],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":3,"name":"S3","type":"cylinder","suppressed":false,"base":["69.5","26","-20"],"axis":[0,0,1],"radius":"7","height":"40","operation":"cut"},{"id":4,"name":"S4","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[62,52],"fixed":false},{"id":"q1","pos":[77,0],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false}]}},{"id":5,"name":"S5","type":"sheet_fold","suppressed":false,"sketch":4,"curve":"l0","a":[62,52,0],"b":[77,0,0],"angle":"135","radius":"0.5","position":"centerline","stays":"right"},{"id":6,"name":"S6","type":"sheet_unfold","suppressed":false,"body":"P"}],"next_id":7}
      ),
    ),
  )
  guard! body(model, "P").shape.brep is Some(b)
  let count = (kind : (@brep.Surface) -> Bool) => {
    b.faces.filter(f => kind(f.surface)).length()
  }
  assert_eq(count(s => s is Cylinder(..)), 3)
  assert_eq(count(s => s is RationalSpline(..)), 2)
}
