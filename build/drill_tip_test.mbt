// Holes over the drill point of another: a body whose first meeting with the drill's axis is the tip
// of a cone doesn't say where the hole starts.

///|
/// The volumes of a design's bodies, to a hundredth.
fn volumes_of(text : String) -> Array[(String, Double)] raise {
  let model = @build.Model::open(@utf8.encode(text))
  model
  .bodies()
  .map(shown => {
    guard shown.brep is Some(brep) else { return (shown.name, 0.0) }
    (shown.name, (@tess.measure(brep).volume * 100.0).round() / 100.0)
  })
}

///|
test "a drilled hole mirrored onto itself takes nothing more" {
  @debug.assert_eq(
    volumes_of(
      (
        #|{"format":"solidcraft/99","name":"h","units":"mm","next_id":9,"params":[],"features":[{"id":1,"name":"B1","suppressed":false,"type":"box","corner":["0","0","-20"],"length":"100","width":"60","height":"20","operation":"new_body","body_names":["Low"]},{"id":2,"name":"B2","suppressed":false,"type":"box","corner":["0","0","0"],"length":"100","width":"60","height":"8","operation":"new_body","body_names":["Mid"]},{"id":3,"name":"B3","suppressed":false,"type":"box","corner":["0","0","8"],"length":"100","width":"60","height":"6","operation":"new_body","body_names":["Top"]},{"id":4,"name":"H4","suppressed":false,"type":"hole","position":[20,30,14],"direction":[0,0,-1],"diameter":"8","hole":{"type":"drilled","tip_angle":"135 deg"},"depth":"16"},{"id":5,"name":"M5","suppressed":false,"type":"mirror","features":[4],"plane":{"type":"offset","base":{"type":"origin","name":"YZ"},"distance":"20"}}]}
      ),
    ),
    [("Low", 119871.71), ("Mid", 47597.88), ("Top", 35698.41)],
  )
}

///|
test "a drilled hole mirrored onto itself drills the body below" {
  @debug.assert_eq(
    volumes_of(
      (
        #|{"format":"solidcraft/99","name":"h","units":"mm","next_id":9,"params":[],"features":[{"id":1,"name":"B1","suppressed":false,"type":"box","corner":["0","0","-20"],"length":"100","width":"60","height":"20","operation":"new_body","body_names":["Low"]},{"id":2,"name":"B2","suppressed":false,"type":"box","corner":["0","0","0"],"length":"100","width":"60","height":"8","operation":"new_body","body_names":["Mid"]},{"id":3,"name":"B3","suppressed":false,"type":"box","corner":["0","0","8"],"length":"100","width":"60","height":"6","operation":"new_body","body_names":["Top"]},{"id":4,"name":"H4","suppressed":false,"type":"hole","position":[20,30,14],"direction":[0,0,-1],"diameter":"3","hole":{"type":"drilled","tip_angle":"118 deg"},"depth":"7.5"},{"id":5,"name":"M5","suppressed":false,"type":"mirror","features":[4],"plane":{"type":"offset","base":{"type":"origin","name":"YZ"},"distance":"20"}}]}
      ),
    ),
    [("Low", 119944.86), ("Mid", 47987.27), ("Top", 35957.59)],
  )
}

///|
test "a row of holes goes on through a drilled hole" {
  @debug.assert_eq(
    volumes_of(
      (
        #|{"format":"solidcraft/99","name":"h","units":"mm","next_id":9,"params":[],"features":[{"id":1,"name":"B1","suppressed":false,"type":"box","corner":["0","0","-20"],"length":"100","width":"60","height":"20","operation":"new_body","body_names":["Low"]},{"id":2,"name":"B2","suppressed":false,"type":"box","corner":["0","0","0"],"length":"100","width":"60","height":"8","operation":"new_body","body_names":["Mid"]},{"id":3,"name":"B3","suppressed":false,"type":"box","corner":["0","0","8"],"length":"100","width":"60","height":"6","operation":"new_body","body_names":["Top"]},{"id":6,"name":"H6","suppressed":false,"type":"hole","position":[73.9,38.79,14],"direction":[0,0,-1],"diameter":"8","hole":{"type":"drilled","tip_angle":"90 deg"},"depth":"4"},{"id":4,"name":"H4","suppressed":false,"type":"hole","position":[33.9,38.79,14],"direction":[0,0,-1],"diameter":"3","hole":{"type":"drilled","tip_angle":"90 deg"},"depth":"2"},{"id":5,"name":"R5","suppressed":false,"type":"pattern","features":[4],"pattern":{"type":"rectangular","dir1":[1,0,0],"count1":"2","spacing1":"40"}}]}
      ),
    ),
    [("Low", 119982.33), ("Mid", 47991.62), ("Top", 35722.62)],
  )
}

///|
test "a hole copied onto a drilled one starts at its picked place" {
  @debug.assert_eq(
    volumes_of(
      (
        #|{"format":"solidcraft/99","name":"h","units":"mm","next_id":9,"params":[],"features":[{"id":2,"name":"B2","suppressed":false,"type":"box","corner":["0","0","-20"],"length":"100","width":"60","height":"34","operation":"new_body","body_names":["One"]},{"id":6,"name":"H6","suppressed":false,"type":"hole","position":[71.45,40.65,14],"direction":[0,0,-1],"diameter":"8","hole":{"type":"drilled","tip_angle":"120 deg"},"depth":"9"},{"id":4,"name":"H4","suppressed":false,"type":"hole","position":[28.55,40.65,14],"direction":[0,0,-1],"diameter":"4","hole":{"type":"drilled","tip_angle":"120 deg"},"depth":"12"},{"id":5,"name":"M5","suppressed":false,"type":"mirror","features":[4],"plane":{"type":"offset","base":{"type":"origin","name":"YZ"},"distance":"50"}}]}
      ),
    ),
    [("One", 203330.09)],
  )
}
