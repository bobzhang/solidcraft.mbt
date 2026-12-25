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
      #|{"id":20,"name":"U20","type":"sheet_unfold","suppressed":false,"body":"P"}
    ),
  )
  @debug.assert_eq(model.features().filter_map(f => f.reason()), [])
  guard! model.bodies() is [{ brep: Some(brep), .. }]
  let m = @tess.measure(brep)
  assert_true((m.volume - 11187.168146928205).abs() < 1.0e-6)
  assert_true((m.area - 9712.566370614357).abs() < 1.0e-6)
}

///|
fn recognized(features : String, volume : Double, area : Double) -> Unit raise {
  let model = holed_first(features)
  @debug.assert_eq(model.features().filter_map(f => f.reason()), [])
  guard! model.bodies() is [{ brep: Some(brep), .. }]
  let m = @tess.measure(brep)
  assert_true((m.volume - volume).abs() < 1.0e-5)
  assert_true((m.area - area).abs() < 1.0e-5)
}

///|
test "a counterbore inside a tray is kept when it is recognized" {
  recognized(
    (
      #|{"id":1,"name":"Box1","type":"box","suppressed":false,"corner":[0,0,0],"length":"100","width":"50","height":"34","operation":"new_body","body_names":["P"]},
      #|{"id":2,"name":"Sh2","type":"shell","suppressed":false,"faces":[[50.0,25.0,34]],"thickness":"2"},
      #|{"id":3,"name":"H3","type":"hole","suppressed":false,"position":[30.0,25.0,2],"direction":[0,0,-1],"diameter":"4","hole":{"type":"counterbore","cb_diameter":"9","cb_depth":"1.0"}},
      #|{"id":9,"name":"E9","type":"sheet_recognize","suppressed":false,"body":"P","bends":[[0,25.0,0],[100,25.0,0],[50.0,0,0],[50.0,50,0]],"face":[50.0,25.0,0]}
    ),
    32021.04440636577,
    27081.899165773648,
  )
}

///|
test "a recess in a recess is kept" {
  recognized(
    (
      #|{"id":1,"name":"Box1","type":"box","suppressed":false,"corner":[0,0,0],"length":"100","width":"60","height":"2.5","operation":"new_body","body_names":["P"]},
      #|{"id":3,"name":"C3","type":"cylinder","suppressed":false,"base":[45.0,27.0,0],"axis":[0,0,1],"radius":"9","height":"0.625","operation":"cut"},
      #|{"id":4,"name":"C4","type":"cylinder","suppressed":false,"base":[45.0,27.0,0],"axis":[0,0,1],"radius":"5","height":"1.5","operation":"cut"},
      #|{"id":9,"name":"E9","type":"sheet_recognize","suppressed":false,"body":"P","face":[94,54,0]},
      #|{"id":20,"name":"U20","type":"sheet_unfold","suppressed":false,"body":"P"}
    ),
    14772.23453261474,
    12862.831853071797,
  )
}

///|
test "a countersink through the whole sheet lies in the flat as well" {
  recognized(
    (
      #|{"id":1,"name":"Box1","type":"box","suppressed":false,"corner":[0,0,0],"length":"90","width":"50","height":"34","operation":"new_body","body_names":["P"]},
      #|{"id":2,"name":"Sh2","type":"shell","suppressed":false,"faces":[[45.0,25.0,34]],"thickness":"2.5"},
      #|{"id":3,"name":"H3","type":"hole","suppressed":false,"position":[40.5,22.5,2.5],"direction":[0,0,-1],"diameter":"5","hole":{"type":"countersink","cs_diameter":"10.0","cs_angle":"90 deg"}},
      #|{"id":9,"name":"E9","type":"sheet_recognize","suppressed":false,"body":"P","bends":[[0,25.0,0],[90,25.0,0],[45.0,0,0],[45.0,50,0]]},
      #|{"id":20,"name":"U20","type":"sheet_unfold","suppressed":false,"body":"P"}
    ),
    29103.078000697875,
    24681.60812835378,
  )
}

///|
test "a countersink in the side a sheet is made from is bored through, and says so" {
  let features =
    #|{"id":1,"name":"Box1","type":"box","suppressed":false,"corner":[0,0,0],"length":"70","width":"50","height":"25","operation":"new_body","body_names":["P"]},
    #|{"id":2,"name":"Sh2","type":"shell","suppressed":false,"faces":[[35.0,25.0,25]],"thickness":"2.5"},
    #|{"id":3,"name":"H3","type":"hole","suppressed":false,"position":[31.5,22.5,0],"direction":[0,0,1],"diameter":"5","hole":{"type":"countersink","cs_diameter":"7.0","cs_angle":"100 deg"}},
    #|{"id":9,"name":"E9","type":"sheet_recognize","suppressed":false,"body":"P","bends":[[0,25.0,0],[70,25.0,0],[35.0,0,0],[35.0,50,0]],"face":[64,44,0]},
    #|{"id":20,"name":"U20","type":"sheet_unfold","suppressed":false,"body":"P"}
  recognized(features, 19024.115331783814, 16316.656794264873)
  let notes = holed_first(features).features()[3].notes
  assert_true(notes.any(n => n.contains("bored through as wide as its mouth")))
}

///|
test "a hole through a recess in a sheet of another thickness is refused" {
  // SolidCraft fills the hole there and leaves a ring.
  let model = holed_first(
    (
      #|{"id":1,"name":"Box1","type":"box","suppressed":false,"corner":[0,0,0],"length":"70","width":"60","height":"2","operation":"new_body","body_names":["P"]},
      #|{"id":3,"name":"H3","type":"hole","suppressed":false,"position":[31.5,27.0,2],"direction":[0,0,-1],"diameter":"5","hole":{"type":"counterbore","cb_diameter":"10","cb_depth":"1.0"}},
      #|{"id":9,"name":"E9","type":"sheet_recognize","suppressed":false,"body":"P","face":[64,54,2]}
    ),
  )
  let why = model.features()[2].reason().unwrap_or("")
  assert_true(why.contains("a hole through a recess"))
}
