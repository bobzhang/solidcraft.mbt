// Blends whose edges went with a suppressed step. Bodies and texts are the app's.

///|
fn left_out_says(
  text : String,
  said : String,
  volumes : Array[Double],
) -> Unit raise {
  let model = @build.Model::open(@utf8.encode(text))
  guard! model.features().last() is Some(last)
  assert_eq([..last.reason().map_or([], w => [w]), ..last.notes], [said])
  let bodies = model.bodies()
  assert_eq(bodies.length(), volumes.length())
  for i, v in volumes {
    guard! bodies[i].brep is Some(brep)
    assert_true((@tess.measure(brep).volume - v).abs() < 1.0e-6)
  }
}

///|
test "a blend skips the edges of a suppressed step" {
  left_out_says(
    (
      #|{"format":"solidcraft/99","name":"fpart","units":"mm","next_id":50,"params":[],"features":[{"id":1,"name":"P1","suppressed":false,"type":"box","corner":["0","0","0"],"length":"40","width":"30","height":"10","operation":"new_body","body_names":["A"]},{"id":2,"name":"P2","suppressed":true,"type":"box","corner":["10","10","10"],"length":"10","width":"10","height":"10","operation":"join"},{"id":9,"name":"B9","suppressed":false,"type":"fillet","edges":[[40,15,10],[20,15,20]],"edge_names":["F1:+x|F1:+z","F2:+x|F2:+z"],"tangent_chain":true,"radius":"2"}]}
    ),
    "1 edge reference(s) skipped: `P2` is suppressed",
    [11974.2477796],
  )
  left_out_says(
    (
      #|{"format":"solidcraft/99","name":"ctwo","units":"mm","next_id":50,"params":[],"features":[{"id":1,"name":"P1","suppressed":false,"type":"box","corner":["0","0","0"],"length":"40","width":"30","height":"10","operation":"new_body","body_names":["A"]},{"id":2,"name":"P2","suppressed":true,"type":"box","corner":["10","10","10"],"length":"10","width":"10","height":"10","operation":"join"},{"id":3,"name":"P3","suppressed":true,"type":"box","corner":["60","0","0"],"length":"10","width":"10","height":"10","operation":"new_body","body_names":["B"]},{"id":4,"name":"P4","suppressed":false,"type":"box","corner":["80","0","0"],"length":"10","width":"10","height":"10","operation":"new_body","body_names":["C"]},{"id":9,"name":"B9","suppressed":false,"type":"chamfer","edges":[[40,15,10],[70,5,10],[20,15,20]],"edge_names":["F1:+x|F1:+z","F3:+x|F3:+z","F2:+x|F2:+z"],"tangent_chain":true,"distance":"2"}]}
    ),
    "2 edge reference(s) skipped: `P3`, `P2` are suppressed",
    [11940.0, 1000.0],
  )
}

///|
test "a blend with none but edges of suppressed steps is refused" {
  left_out_says(
    (
      #|{"format":"solidcraft/99","name":"ctwoall","units":"mm","next_id":50,"params":[],"features":[{"id":1,"name":"P1","suppressed":false,"type":"box","corner":["0","0","0"],"length":"40","width":"30","height":"10","operation":"new_body","body_names":["A"]},{"id":2,"name":"P2","suppressed":true,"type":"box","corner":["10","10","10"],"length":"10","width":"10","height":"10","operation":"join"},{"id":3,"name":"P3","suppressed":true,"type":"box","corner":["60","0","0"],"length":"10","width":"10","height":"10","operation":"new_body","body_names":["B"]},{"id":4,"name":"P4","suppressed":false,"type":"box","corner":["80","0","0"],"length":"10","width":"10","height":"10","operation":"new_body","body_names":["C"]},{"id":9,"name":"B9","suppressed":false,"type":"chamfer","edges":[[70,5,10],[20,15,20]],"edge_names":["F3:+x|F3:+z","F2:+x|F2:+z"],"tangent_chain":true,"distance":"2"}]}
    ),
    "nothing to blend: `P3`, `P2` are suppressed",
    [12000.0, 1000.0],
  )
  left_out_says(
    (
      #|{"format":"solidcraft/99","name":"fbody","units":"mm","next_id":50,"params":[],"features":[{"id":1,"name":"P1","suppressed":false,"type":"box","corner":["0","0","0"],"length":"40","width":"30","height":"10","operation":"new_body","body_names":["A"]},{"id":3,"name":"P3","suppressed":true,"type":"box","corner":["60","0","0"],"length":"10","width":"10","height":"10","operation":"new_body","body_names":["B"]},{"id":4,"name":"P4","suppressed":false,"type":"box","corner":["80","0","0"],"length":"10","width":"10","height":"10","operation":"new_body","body_names":["C"]},{"id":9,"name":"B9","suppressed":false,"type":"fillet","edges":[[70,5,10]],"edge_names":["F3:+x|F3:+z"],"tangent_chain":true,"radius":"2","body":"B"}]}
    ),
    "nothing to blend: `P3` is suppressed",
    [12000.0, 1000.0],
  )
}
