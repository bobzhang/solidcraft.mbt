// An intersection with several tools keeps what lies in any of them, as one tool of all.

///|
test "an intersection with several tool bodies keeps what lies in any of them" {
  // The app has one body of 216 mm³ here.
  let text =
    #|{"format":"solidcraft/98","name":"p237","units":"mm","next_id":90,"params":[],"features":[{"id":1,"name":"box1","suppressed":false,"type":"box","corner":["0","0","0"],"length":"30","width":"24","height":"12","operation":"new_body","body_names":["A"]},
    #|{"id":2,"name":"cylinder2","suppressed":false,"type":"cylinder","base":["15","12","-1"],"axis":[0,0,1],"radius":"6","height":"14","operation":"cut","participants":["A"]},
    #|{"id":3,"name":"cone3","suppressed":false,"type":"cone","base":["-2","-2","0"],"axis":[0,0,1],"radius":"2","top_radius":"1","height":"12","operation":"new_body","body_names":["T1"]},
    #|{"id":4,"name":"box4","suppressed":false,"type":"box","corner":["15","18","3"],"length":"12","width":"12","height":"3","operation":"new_body","body_names":["T2"]},
    #|{"id":5,"name":"combine5","suppressed":false,"type":"combine","target":"A","tools":["T1","T2"],"keep_tools":false,"operation":"intersect"}]}
  let model = @build.Model::open(@utf8.encode(text))
  assert_true(model.features()[4].reason() is None)
  guard! model.bodies().filter(b => b.name == "A") is [{ brep: Some(brep), .. }]
  assert_true((@tess.measure(brep).volume - 216.0).abs() < 1.0e-6)
  // With one tool it is built.
  let one = @build.Model::open(
    @utf8.encode(text.replace(old="[\"T1\",\"T2\"]", new="[\"T2\"]")),
  )
  guard! one.bodies().filter(b => b.name == "A") is [{ brep: Some(brep), .. }]
  let volume = @tess.measure(brep).volume
  assert_true((volume - 216.0).abs() < 1.0e-6)
}
