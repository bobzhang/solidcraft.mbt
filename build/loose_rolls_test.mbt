// Loose pieces of a converted body whose largest panel is a drawn arc, laid flat: the piece lies with the
// arc's axis across. New in this port: volumes, middles and boxes are SolidCraft's for the same designs.

///|
fn loose_piece_at(
  text : String,
  volume : Double,
  middle : Array[Double],
  low : Array[Double],
  high : Array[Double],
) -> Unit raise {
  let model = @build.Model::open(@utf8.encode(text))
  guard! model.own_bodies() is [body]
  guard! body.shape.brep is Some(brep)
  let m = @tess.measure(brep)
  assert_true((m.volume - volume).abs() < 1.0e-2)
  for
    pair in [
      (m.centre.x, middle[0]),
      (m.centre.y, middle[1]),
      (m.centre.z, middle[2]),
      (m.min.x, low[0]),
      (m.min.y, low[1]),
      (m.min.z, low[2]),
      (m.max.x, high[0]),
      (m.max.y, high[1]),
      (m.max.z, high[2]),
    ] {
    assert_true((pair.0 - pair.1).abs() < 1.0e-3)
  }
}

///|
test "a half round arc between two walls" {
  loose_piece_at(
    (
      #|{"format":"solidcraft/99","name":"f158620","units":"mm","next_id":30,"params":[],"features":[
      #|{"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[44,0],"fixed":false},{"id":"p2","pos":[44,40],"fixed":false},{"id":"p3","pos":[0,40],"fixed":false},{"id":"p4","pos":[22.0,40],"fixed":false}],"curves":[{"id":"l0","construction":false,"type":"line","a":0,"b":1},{"id":"l1","construction":false,"type":"line","a":1,"b":2},{"id":"r2","construction":false,"type":"arc","c":4,"a":2,"b":3},{"id":"l3","construction":false,"type":"line","a":3,"b":0}]},"id":1,"name":"S1","type":"sketch","suppressed":false},
      #|{"sketch":1,"profiles":{"type":"all"},"extent":{"type":"distance","distance":"60"},"operation":"new_body","body_names":["P"],"id":2,"name":"E2","type":"extrude","suppressed":false},
      #|{"body":"P","skip":[[14.666666666666666,22.0,60],[14.666666666666666,22.0,0]],"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false},
      #|{"body":"P","id":20,"name":"S20","type":"sheet_unfold","suppressed":false}]}
    ),
    25817.546963,
    [-39.134256, 1.25, 63.817584],
    [-85.0, 0.0, 0.0],
    [39.732233, 2.5, 140.920281],
  )
}

///|
test "a quarter round arc between two walls, wider than both" {
  loose_piece_at(
    (
      #|{"format":"solidcraft/99","name":"f158917","units":"mm","next_id":60,"params":[],"features":[
      #|{"plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[40,0],"fixed":false},{"id":"p2","pos":[40,10],"fixed":false},{"id":"p3","pos":[20,30],"fixed":false},{"id":"p4","pos":[0,30],"fixed":false},{"id":"p5","pos":[20,10],"fixed":false}],"curves":[{"id":"l0","construction":false,"type":"line","a":0,"b":1},{"id":"l1","construction":false,"type":"line","a":1,"b":2},{"id":"r2","construction":false,"type":"arc","c":5,"a":2,"b":3},{"id":"l3","construction":false,"type":"line","a":3,"b":4},{"id":"l4","construction":false,"type":"line","a":4,"b":0}]},"id":1,"name":"S1","type":"sketch","suppressed":false},
      #|{"sketch":1,"profiles":{"type":"all"},"extent":{"type":"distance","distance":"45"},"operation":"new_body","body_names":["P"],"id":2,"name":"E2","type":"extrude","suppressed":false},
      #|{"body":"P","skip":[[13.333333333333334,45,-15.0],[13.333333333333334,0,-15.0]],"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"direction":"outside"},
      #|{"corner":[24.176,-5,-17.156],"length":"6","width":"27.5","height":"6","operation":"cut","targets":["P"],"id":40,"name":"B40","type":"box","suppressed":false},
      #|{"body":"P","id":50,"name":"S50","type":"sheet_unfold","suppressed":false}]}
    ),
    13811.942275,
    [82.540931, 25.362723, 1.25],
    [1.767767, 0.0, 0.0],
    [180.0, 61.611655, 2.5],
  )
}
