// Holes made before a body becomes sheet metal.

///|
fn holed_first(features : String) -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/95\",\"name\":\"n\",\"units\":\"mm\",\"next_id\":60,\"params\":[],\"features\":[\{features}]}",
    ),
  )
}

///|
test "a face picked where a hole is now is found by its name" {
  let model = holed_first(
    (
      #|{"id":1,"name":"Box1","type":"box","suppressed":false,"corner":[0,0,0],"length":"90","width":"50","height":"3","operation":"new_body","body_names":["P"]},
      #|{"id":3,"name":"H3","type":"hole","suppressed":false,"position":[27.0,25.0,3],"direction":[0,0,-1],"diameter":"4","hole":{"type":"simple"}},
      #|{"id":4,"name":"H4","type":"hole","suppressed":false,"position":[63.0,20.0,3],"direction":[0,0,-1],"diameter":"4","hole":{"type":"simple"}},
      #|{"id":9,"name":"E9","type":"sheet_convert","suppressed":false,"body":"P","face":[27.0,25.0,3],"face_names":["F1:+z"],"body_names":["P"]},
      #|{"id":20,"name":"U20","type":"sheet_unfold","suppressed":false,"body":"P"},
    ),
  )
  @debug.assert_eq(model.features().filter_map(f => f.reason()), [])
  guard! model.bodies() is [{ brep: Some(brep), .. }]
  let m = @tess.measure(brep)
  assert_true((m.volume - 11187.168146928205).abs() < 1.0e-6)
  assert_true((m.area - 9712.566370614357).abs() < 1.0e-6)
}

///|
test "a recess on the inside of a tray isn't lost when it is recognized" {
  let model = holed_first(
    (
      #|{"id":1,"name":"Box1","type":"box","suppressed":false,"corner":[0,0,0],"length":"100","width":"50","height":"34","operation":"new_body","body_names":["P"]},
      #|{"id":2,"name":"Sh2","type":"shell","suppressed":false,"faces":[[50.0,25.0,34]],"thickness":"2"},
      #|{"id":3,"name":"H3","type":"hole","suppressed":false,"position":[30.0,25.0,2],"direction":[0,0,-1],"diameter":"4","hole":{"type":"counterbore","cb_diameter":"9","cb_depth":"1.0"}},
      #|{"id":9,"name":"E9","type":"sheet_recognize","suppressed":false,"body":"P","bends":[[0,25.0,0],[100,25.0,0],[50.0,0,0],[50.0,50,0]],"face":[50.0,25.0,0]},
    ),
  )
  let why = model.features()[3].reason().unwrap_or("")
  assert_true(why.contains("a recess or a raised part"))
  assert_true(model.bodies().all(b => b.not_final is Some(_)))
}
