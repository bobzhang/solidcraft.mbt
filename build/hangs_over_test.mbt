// What a face hangs over, where the line under it meets other faces: the app's answers.

///|
fn drafted_reason(text : String) -> String raise {
  let model = @build.Model::open(@utf8.encode(text))
  model.features().filter_map(f => f.reason()).join(" ; ")
}

///|
test "a floor the line under a face ends on is told from just above and below it" {
  inspect(
    drafted_reason(
      (
        #|{"format":"solidcraft/97","name":"p1079","units":"mm","params":[],"features":[{"id":1,"name":"sketch1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"points":[{"id":"q0","pos":[8.5,0],"fixed":false},{"id":"q1","pos":[35,0],"fixed":false},{"id":"q2","pos":[35,17],"fixed":false},{"id":"q3","pos":[8.5,17],"fixed":false},{"id":"q4","pos":[35,8.5],"fixed":false},{"id":"q5","pos":[8.5,8.5],"fixed":false}],"curves":[{"id":"c0","construction":false,"type":"line","a":0,"b":1},{"id":"c1","construction":false,"type":"arc","c":4,"a":1,"b":2},{"id":"c2","construction":false,"type":"line","a":2,"b":3},{"id":"c3","construction":false,"type":"arc","c":5,"a":3,"b":0}],"constraints":[],"dimensions":[]}},{"id":2,"name":"extrude2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"all"},"extent":{"type":"distance","distance":"13","direction":"positive"},"operation":"new_body","body_names":["Part"]},{"id":3,"name":"box3","type":"box","suppressed":false,"corner":["10.5","-1","4.55"],"length":"10.5","width":"19","height":"3.9","operation":"cut"},{"id":4,"name":"parting_draft4","type":"parting_draft","suppressed":false,"plane":{"type":"offset","base":{"type":"origin","name":"YZ"},"distance":"0"},"angle":"3 deg","method":"shrink","normal":[1,0,0]}],"next_id":5,"reserved_body_names":["Part"],"next_component_color_index":0}
      ),
    ),
    content=(
      #|can't draft 3 faces at 3°: 2 lean back toward the parting plane (undercuts) (1 from extrude2, 1 from box3: F2:side:c3, F3:+x): keep them undrafted, or check the parting plane; 1 has less than the draft angle and can't follow the drafted walls yet (1 from extrude2: F2:side:c1): these can't follow the drafted walls yet
    ),
  )
}

///|
test "a round and a box beside the line under a face" {
  inspect(
    drafted_reason(
      (
        #|{"format":"solidcraft/97","name":"p74","units":"mm","params":[],"features":[{"id":1,"name":"sketch1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[21,0],"fixed":false},{"id":"q2","pos":[21,15],"fixed":false},{"id":"q3","pos":[12.6,25],"fixed":false},{"id":"q4","pos":[0,25],"fixed":false}],"curves":[{"id":"c0","construction":false,"type":"line","a":0,"b":1},{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"line","a":2,"b":3},{"id":"c3","construction":false,"type":"line","a":3,"b":4},{"id":"c4","construction":false,"type":"line","a":4,"b":0}],"constraints":[],"dimensions":[]}},{"id":2,"name":"extrude2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"all"},"extent":{"type":"distance","distance":"13","direction":"positive"},"operation":"new_body","body_names":["Part"]},{"id":3,"name":"cylinder3","type":"cylinder","suppressed":false,"base":["7.35","12.5","12"],"axis":[0,0,1],"radius":"2.5","height":"7.5","operation":"join"},{"id":4,"name":"box4","type":"box","suppressed":false,"corner":["6.3","-1","4.55"],"length":"6.3","width":"27","height":"3.9","operation":"cut"},{"id":5,"name":"parting_draft5","type":"parting_draft","suppressed":false,"plane":{"type":"offset","base":{"type":"origin","name":"YZ"},"distance":"0"},"angle":"2 deg","method":"shrink","split":true,"normal":[1,0,0]}],"next_id":6,"reserved_body_names":["Part"],"next_component_color_index":0}
      ),
    ),
    content=(
      #|can't draft 2 faces at 2°: 2 lean back toward the parting plane (undercuts) (1 from cylinder3, 1 from box4: F3:side, F4:+x): keep them undrafted, or check the parting plane
    ),
  )
}
