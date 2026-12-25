// Offset Face on a wall that a groove parted, picked by the wall's name before it was parted.
// SolidCraft 0.70.0 refuses it in the older format, and builds it in the newer one.

///|
test "offset: an older design does not find a parted wall" {
  let text =
    #|{"format":"solidcraft/74","name":"157813","units":"mm","params":[],"next_id":5,"reserved_body_names":["Body1"],"next_component_color_index":0,"features":[
    #|{"id":1,"name":"cylinder1","type":"cylinder","suppressed":false,"base":["0","0","0"],"axis":[0,0,1],"radius":"6.2","height":"33","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"box2","type":"box","suppressed":false,"corner":["2.6789833817121806","-5.755943891175857","0"],"length":"4","width":"4","height":"60","operation":"cut"},
    #|{"id":4,"name":"offset4","type":"offset_face","suppressed":false,"faces":[[5.0397210774181485,3.2559501626755987,10.5]],"face_names":["F1:side"],"distance":"0.5","body":"Body1"}]}
  let model = @build.Model::open(@utf8.encode(text))
  guard! model.features()[2].reason() is Some(why)
  assert_true(
    why.contains(
      "the reference `F1:side` no longer exists as it was picked; reselect it",
    ),
  )
}

///|
test "offset: a newer design finds the piece of a parted wall" {
  let text =
    #|{"format":"solidcraft/99","name":"157821","units":"mm","params":[],"next_id":5,"reserved_body_names":["Body1"],"features":[
    #|{"id":1,"name":"cylinder1","type":"cylinder","suppressed":false,"base":["0","0","0"],"axis":[0,0,1],"radius":"6.2","height":"33","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"box2","type":"box","suppressed":false,"corner":["2.6789833817121806","-5.755943891175857","0"],"length":"4","width":"4","height":"60","operation":"cut"},
    #|{"id":4,"name":"offset4","type":"offset_face","suppressed":false,"faces":[[5.0397210774181485,3.2559501626755987,10.5]],"face_names":["F1:side"],"distance":"0.5","body":"Body1"}]}
  let model = @build.Model::open(@utf8.encode(text))
  assert_true(model.features()[2].reason() is None)
  guard! model.own_bodies() is [body]
  guard! body.shape.brep is Some(brep)
  let m = @tess.measure(brep)
  assert_true((m.volume - 4295.044780888238).abs() < 1.0e-6 * m.volume)
  assert_true((m.area - 1721.4707734227072).abs() < 1.0e-6 * m.area)
}
