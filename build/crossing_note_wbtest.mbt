// The note on a finished body whose edges cross, and which bodies are looked at.

///|
fn noted(text : String) -> Model raise {
  Model::open(@utf8.encode(text))
}

///|
test "a body whose edges cross says so, by how far" {
  // f452807: a chamfer of two surfaces whose end runs over its own side, as SolidCraft's does.
  let m = noted(
    (
      #|{"format":"solidcraft/99","units":"mm","next_id":90,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"type":"line","a":1,"b":2,"id":"c1","construction":false},{"type":"line","a":2,"b":3,"id":"c2","construction":false},{"type":"line","a":3,"b":4,"id":"c3","construction":false},{"type":"line","a":4,"b":1,"id":"c4","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[-6.7,-10.0]},{"fixed":false,"id":"p2","pos":[13.399999999999999,-10.0]},{"fixed":false,"id":"p3","pos":[21.099999999999998,12.0]},{"fixed":false,"id":"p4","pos":[8.040000000000001,12.0]}]},"id":1,"suppressed":false,"name":"S1"},
      #|{"type":"patch","sketch":1,"profiles":{"type":"all"},"body_names":["A"],"id":2,"suppressed":false,"name":"S2"},
      #|{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,-0.756310380251,0.654212968936]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"type":"line","a":1,"b":2,"id":"c1","construction":false},{"type":"line","a":2,"b":3,"id":"c2","construction":false},{"type":"line","a":3,"b":4,"id":"c3","construction":false},{"type":"line","a":4,"b":1,"id":"c4","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[3.69,-9.0]},{"fixed":false,"id":"p2","pos":[13.029999999999998,-9.0]},{"fixed":false,"id":"p3","pos":[21.63,11.0]},{"fixed":false,"id":"p4","pos":[-4.51,11.0]}]},"id":3,"suppressed":false,"name":"S3"},
      #|{"type":"patch","sketch":3,"profiles":{"type":"all"},"body_names":["B"],"id":4,"suppressed":false,"name":"S4"},
      #|{"type":"surface_chamfer","a":{"body":"A","point":[4.879999999999999,-7,0]},"b":{"body":"B","point":[8.52,-5.294172661757,4.579490782552]},"distance":"0.2148","distance2":"0.3163","flip":true,"trim":"both","id":5,"suppressed":false,"name":"S5"}]}
    ),
  )
  let said = m.own_bodies().map(b => m.crossing_note(b))
  guard said is [Some(note), ..] else { fail("nothing is said") }
  inspect(
    note,
    content="Some edges of this body cross by up to 0.003 mm; its area can be off.",
  )
}

///|
test "bodies are looked at after steps that move faces, those of a tool too" {
  let m = noted(
    (
      #|{"format":"solidcraft/99","units":"mm","next_id":90,"params":[],"features":[{"id":1,"name":"B1","type":"box","suppressed":false,"corner":["0","0","0"],"length":"20","width":"10","height":"10","operation":"new_body","body_names":["A"]},
      #|{"id":2,"name":"B2","type":"box","suppressed":false,"corner":["20","0","0"],"length":"10","width":"10","height":"10","operation":"new_body","body_names":["T"]},
      #|{"id":3,"name":"B3","type":"box","suppressed":false,"corner":["50","0","0"],"length":"10","width":"10","height":"10","operation":"new_body","body_names":["C"]},
      #|{"id":5,"name":"O5","type":"offset_face","suppressed":false,"faces":[[25,5,10]],"distance":"2"},
      #|{"id":6,"name":"C6","type":"combine","suppressed":false,"target":"A","tools":["T"],"operation":"join","keep_tools":false}]}
    ),
  )
  let moved = m.own_bodies().map(b => (b.name, m.had_faces_moved(b)))
  assert_true(moved is [("A", true), ("C", false)])
  assert_true(m.own_bodies().all(b => m.crossing_note(b) is None))
  // while the tool is a body of its own, the other isn't looked at
  let m = noted(
    (
      #|{"format":"solidcraft/99","units":"mm","next_id":90,"params":[],"features":[{"id":1,"name":"B1","type":"box","suppressed":false,"corner":["0","0","0"],"length":"20","width":"10","height":"10","operation":"new_body","body_names":["A"]},
      #|{"id":2,"name":"B2","type":"box","suppressed":false,"corner":["20","0","0"],"length":"10","width":"10","height":"10","operation":"new_body","body_names":["T"]},
      #|{"id":3,"name":"B3","type":"box","suppressed":false,"corner":["50","0","0"],"length":"10","width":"10","height":"10","operation":"new_body","body_names":["C"]},
      #|{"id":5,"name":"O5","type":"offset_face","suppressed":false,"faces":[[25,5,10]],"distance":"2"}]}
    ),
  )
  let moved = m.own_bodies().map(b => (b.name, m.had_faces_moved(b)))
  assert_true(moved is [("A", false), ("T", true), ("C", false)])
}

///|
test "a width is rounded up to thousandths" {
  inspect(up_to_thousandths(0.0012), content="0.002")
  inspect(up_to_thousandths(1.05), content="1.050")
  inspect(up_to_thousandths(12.3401), content="12.341")
}
