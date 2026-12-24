// The designs' numbers are SolidCraft's own (its app, version 0.70.0).

///|
test "an align goes to where a joint origin is now" {
  // onto circle center with an end
  let text =
    $|{"format":"solidcraft/99","name":"af","units":"mm","params":[],"next_id":50,"features":[
    $|{"id":1,"name":"B1","type":"box","suppressed":false,"corner":[50,0,20],"length":"16","width":"14","height":"12","operation":"new_body","body_names":["B"]},
    $|{"id":2,"name":"C2","type":"cylinder","suppressed":false,"base":[0,-20,0],"axis":[0,0.6,0.8],"radius":"4.5","height":"22","operation":"new_body","body_names":["T"]},
    $|{"id":3,"name":"M3","type":"box","suppressed":false,"corner":[-40,-40,3],"length":"25","width":"18","height":"13","operation":"new_body","body_names":["U"]},
    $|{"id":4,"name":"H4","type":"cylinder","suppressed":false,"base":[-30,-30,-5],"axis":[0,0,1],"radius":"2.5","height":"40","operation":"cut","targets":["U"]},
    $|{"id":6,"name":"A6","type":"align","suppressed":false,"bodies":["B"],"from":[0,0,0],"to":[0,0,0],"from_frame":{"type":"origin","origin":{"occurrence":0,"snap":{"type":"point","point":[50,0,20]}}},"to_frame":{"type":"origin","origin":{"occurrence":0,"snap":{"type":"circle_center","pick":[0,-6.800000000000001,17.6],"face":"F2:side","end":"F2:top"}}},"flip":true,"angle":"30 deg"}]}
  let (_, centre) = volume_and_centre(text, "B")
  assert_true(
    lies_at(centre, 3.4282032302755012, 4.849742261192858, 16.362693304105363),
  )
  // onto circle center
  let text =
    $|{"format":"solidcraft/99","name":"af","units":"mm","params":[],"next_id":50,"features":[
    $|{"id":1,"name":"B1","type":"box","suppressed":false,"corner":[50,0,20],"length":"10","width":"14","height":"8","operation":"new_body","body_names":["B"]},
    $|{"id":2,"name":"C2","type":"cylinder","suppressed":false,"base":[0,-20,0],"axis":[0,0.6,0.8],"radius":"3","height":"22","operation":"new_body","body_names":["T"]},
    $|{"id":3,"name":"M3","type":"box","suppressed":false,"corner":[-40,-40,3],"length":"25","width":"18","height":"9","operation":"new_body","body_names":["U"]},
    $|{"id":4,"name":"H4","type":"cylinder","suppressed":false,"base":[-30,-30,-5],"axis":[0,0,1],"radius":"2.5","height":"40","operation":"cut","targets":["U"]},
    $|{"id":5,"name":"M5","type":"move","suppressed":false,"bodies":["U"],"translate":["3","-6","2"],"rotation":{"axis":[0,0,1],"angle":"20 deg"}},
    $|{"id":6,"name":"A6","type":"align","suppressed":false,"bodies":["B"],"from":[0,0,0],"to":[0,0,0],"from_frame":{"type":"origin","origin":{"occurrence":0,"snap":{"type":"face_center","pick":[55.0,7.0,20],"face":"F1:-z"}}},"to_frame":{"type":"origin","origin":{"occurrence":0,"snap":{"type":"circle_center","pick":[-30,-30,12],"face":"F4:side"}}},"angle":"90 deg"}]}
  let (_, centre) = volume_and_centre(text, "B")
  assert_true(lies_at(centre, -27.0, -36.0, 18.0))
  // onto face center
  let text =
    $|{"format":"solidcraft/99","name":"af","units":"mm","params":[],"next_id":50,"features":[
    $|{"id":1,"name":"B1","type":"box","suppressed":false,"corner":[50,12,20],"length":"16","width":"20","height":"8","operation":"new_body","body_names":["B"]},
    $|{"id":2,"name":"C2","type":"cylinder","suppressed":false,"base":[0,-20,7],"axis":[0,0.6,0.8],"radius":"4.5","height":"15","operation":"new_body","body_names":["T"]},
    $|{"id":3,"name":"M3","type":"box","suppressed":false,"corner":[-40,-40,3],"length":"25","width":"18","height":"13","operation":"new_body","body_names":["U"]},
    $|{"id":4,"name":"H4","type":"cylinder","suppressed":false,"base":[-30,-30,-5],"axis":[0,0,1],"radius":"2.5","height":"40","operation":"cut","targets":["U"]},
    $|{"id":6,"name":"A6","type":"align","suppressed":false,"bodies":["B"],"from":[0,0,0],"to":[0,0,0],"from_frame":{"type":"origin","origin":{"occurrence":0,"snap":{"type":"face_center","pick":[58.0,32,24.0],"face":"F1:+y"}}},"to_frame":{"type":"origin","origin":{"occurrence":0,"snap":{"type":"face_center","pick":[0,-11.0,19.0],"face":"F2:top"}}},"flip":true}]}
  let (_, centre) = volume_and_centre(text, "B")
  assert_true(
    lies_at(
      centre, 4.930380657631326e-32, -17.00000000000001, 10.999999999999998,
    ),
  )
  // onto point
  let text =
    $|{"format":"solidcraft/99","name":"af","units":"mm","params":[],"next_id":50,"features":[
    $|{"id":1,"name":"B1","type":"box","suppressed":false,"corner":[50,0,20],"length":"10","width":"20","height":"8","operation":"new_body","body_names":["B"]},
    $|{"id":2,"name":"C2","type":"cylinder","suppressed":false,"base":[0,-20,7],"axis":[0,0.6,0.8],"radius":"4.5","height":"22","operation":"new_body","body_names":["T"]},
    $|{"id":3,"name":"M3","type":"box","suppressed":false,"corner":[-40,-40,3],"length":"25","width":"18","height":"13","operation":"new_body","body_names":["U"]},
    $|{"id":4,"name":"H4","type":"cylinder","suppressed":false,"base":[-30,-30,-5],"axis":[0,0,1],"radius":"2.5","height":"40","operation":"cut","targets":["U"]},
    $|{"id":6,"name":"A6","type":"align","suppressed":false,"bodies":["B"],"from":[0,0,0],"to":[0,0,0],"from_frame":{"type":"origin","origin":{"occurrence":0,"snap":{"type":"point","point":[50,0,20]}}},"to_frame":{"type":"origin","origin":{"occurrence":0,"snap":{"type":"point","point":[1,2,3]}}},"flip":true,"angle":"30 deg"}]}
  let (_, centre) = volume_and_centre(text, "B")
  assert_true(lies_at(centre, 0.3301270189221915, 13.160254037844387, 7.0))
  // onto edge
  let text =
    $|{"format":"solidcraft/99","name":"af","units":"mm","params":[],"next_id":50,"features":[
    $|{"id":1,"name":"B1","type":"box","suppressed":false,"corner":[-30,0,-5],"length":"16","width":"20","height":"8","operation":"new_body","body_names":["B"]},
    $|{"id":2,"name":"C2","type":"cylinder","suppressed":false,"base":[0,-20,7],"axis":[1,0,0],"radius":"4.5","height":"22","operation":"new_body","body_names":["T"]},
    $|{"id":3,"name":"M3","type":"box","suppressed":false,"corner":[-40,-40,3],"length":"25","width":"18","height":"9","operation":"new_body","body_names":["U"]},
    $|{"id":4,"name":"H4","type":"cylinder","suppressed":false,"base":[-30,-30,-5],"axis":[0,0,1],"radius":"2.5","height":"40","operation":"cut","targets":["U"]},
    $|{"id":6,"name":"A6","type":"align","suppressed":false,"bodies":["B"],"from":[0,0,0],"to":[0,0,0],"from_frame":{"type":"origin","origin":{"occurrence":0,"snap":{"type":"face_center","pick":[-30,10.0,-1.0],"face":"F1:-x"}}},"to_frame":{"type":"origin","origin":{"occurrence":0,"snap":{"type":"edge","pick":[-27.5,-40,12]}}},"flip":true,"angle":"90 deg"}]}
  let (_, centre) = volume_and_centre(text, "B")
  assert_true(lies_at(centre, -27.5, -40.0, 4.0))
}
