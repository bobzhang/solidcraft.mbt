// Bodies with walls rolled round a radius of five thicknesses or more, read as sheets: the round
// wall is a panel of the sheet and no bend.

///|
fn read_as_sheet(
  text : String,
  volume : Double,
  area : Double,
  counts : (Int32, Int32, Int32)?,
) -> Unit raise {
  let model = @build.Model::open(@utf8.encode(text))
  assert_true(model.features().all(f => f.reason() is None))
  guard! model.own_bodies() is [body]
  guard! body.shape.brep is Some(brep)
  let m = @tess.measure(brep)
  assert_true((m.volume - volume).abs() < 1.0e-9 * volume)
  assert_true((m.area - area).abs() < 1.0e-9 * area)
  if counts is Some(counts) {
    assert_eq(
      (brep.faces.length(), brep.edges.length(), brep.vertices.length()),
      counts,
    )
  }
}

///|
test "a bracket with a notch across its round corner, against SolidCraft 0.70.0" {
  read_as_sheet(
    (
      #|{"format":"solidcraft/99","units":"mm","next_id":90,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1 mm","bend_radius":"5 mm","k_factor":"0.44","gap":"0.2 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"rectangular","hem_gap":"0.01 mm"}]},"name":"t","features":[
      #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[7,0],"fixed":false},{"id":"q1","pos":[77,0],"fixed":false},{"id":"q2","pos":[77,1],"fixed":false},{"id":"q3","pos":[7,1],"fixed":false},{"id":"q4","pos":[1,7],"fixed":false},{"id":"q5","pos":[1,23],"fixed":false},{"id":"q6","pos":[0,23],"fixed":false},{"id":"q7","pos":[0,7],"fixed":false},{"id":"q8","pos":[7,7],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":4,"b":5,"construction":false},{"id":"l4","type":"line","a":5,"b":6,"construction":false},{"id":"l5","type":"line","a":6,"b":7,"construction":false},{"id":"a0","type":"arc","c":8,"a":4,"b":3,"construction":false},{"id":"a1","type":"arc","c":8,"a":7,"b":0,"construction":false}]}},
      #|{"id":2,"name":"S2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"drawn_material"},"extent":{"convention":"total_distance","direction":"positive","distance":"61"},"operation":"new_body","body_names":["P"]},
      #|{"id":3,"name":"S3","type":"box","suppressed":false,"corner":[-5,0,-10],"length":"19","width":"7","height":"15","operation":"new_body","body_names":["C"]},
      #|{"id":4,"name":"S4","type":"combine","suppressed":false,"target":"P","tools":["C"],"keep_tools":false,"operation":"cut"},
      #|{"id":9,"name":"S9","type":"sheet_recognize","suppressed":false,"body":"P"},
      #|{"id":20,"name":"S20","type":"sheet_hem","suppressed":false,"edges":[[77,30.5,0]],"length":"7"}]}
    ),
    6189.8212724,
    12723.2259056,
    Some((26, 56, 32)),
  )
}

///|
/// Volume and area by the length of the sheet's middle line, the round walls' laid flat at half
/// the thickness and the bends' at the rule's K.
test "round walls and bends laid flat" {
  read_as_sheet(
    (
      #|{"format":"solidcraft/99","units":"mm","next_id":40,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"name":"t","features":[
      #|{"id":1,"name":"K1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"points":[{"id":"p0","pos":[0.0,0.0],"fixed":false},{"id":"p1","pos":[55.781956656783,0.0],"fixed":false},{"id":"p2","pos":[55.781956656783,11.0],"fixed":false},{"id":"p3","pos":[66.781956656783,11.0],"fixed":false},{"id":"p4","pos":[66.781956656783,63.016628749584],"fixed":false},{"id":"p5","pos":[64.781956656783,63.016628749584],"fixed":false},{"id":"p6","pos":[64.781956656783,65.016628749584],"fixed":false},{"id":"p7","pos":[-0.127616862648,65.016628749584],"fixed":false},{"id":"p8","pos":[-0.127616862648,67.016628749584],"fixed":false},{"id":"p9","pos":[0.0,-2.0],"fixed":false},{"id":"p10","pos":[55.781956656783,-2.0],"fixed":false},{"id":"p11","pos":[68.781956656783,11.0],"fixed":false},{"id":"p12","pos":[68.781956656783,63.016628749584],"fixed":false},{"id":"p13","pos":[64.781956656783,67.016628749584],"fixed":false}],"curves":[{"id":"l0","construction":false,"type":"line","a":0,"b":1},{"id":"r1","construction":false,"type":"arc","c":2,"a":1,"b":3},{"id":"l2","construction":false,"type":"line","a":3,"b":4},{"id":"r3","construction":false,"type":"arc","c":5,"a":4,"b":6},{"id":"l4","construction":false,"type":"line","a":6,"b":7},{"id":"l5","construction":false,"type":"line","a":7,"b":8},{"id":"l6","construction":false,"type":"line","a":9,"b":10},{"id":"r7","construction":false,"type":"arc","c":2,"a":10,"b":11},{"id":"l8","construction":false,"type":"line","a":11,"b":12},{"id":"r9","construction":false,"type":"arc","c":5,"a":12,"b":13},{"id":"l10","construction":false,"type":"line","a":13,"b":8},{"id":"l11","construction":false,"type":"line","a":9,"b":0}]}},
      #|{"id":2,"name":"E2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"all"},"extent":{"type":"distance","distance":"30"},"operation":"new_body","body_names":["P"]},
      #|{"id":9,"name":"S9","type":"sheet_recognize","suppressed":false,"body":"P"},
      #|{"id":20,"name":"S20","type":"sheet_unfold","suppressed":false,"body":"P"}]}
    ),
    11744.161984596663,
    12647.106116903107,
    None,
  )
}
