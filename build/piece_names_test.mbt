// Which piece of a split body has which name, and which piece a pick is on. The numbers are those
// of SolidCraft's app.

///|
/// `lump_families`, `order_lumps` of `crates/doc/src/lineage.rs`: before format 70 the least name
/// of a piece's faces decides, and it says the faces around it.
test "pieces are told apart by what is around them after the whole step" {
  let a =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"60","width":"23","height":"25","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"Sketch2","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[10,-5]},{"id":"p2","pos":[12,-5]},{"id":"p3","pos":[12,60]},{"id":"p4","pos":[10,60]},{"id":"p5","pos":[26,-5]},{"id":"p6","pos":[28,-5]},{"id":"p7","pos":[28,60]},{"id":"p8","pos":[26,60]}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":1,"construction":false},{"id":"l5","type":"line","a":5,"b":6,"construction":false},{"id":"l6","type":"line","a":6,"b":7,"construction":false},{"id":"l7","type":"line","a":7,"b":8,"construction":false},{"id":"l8","type":"line","a":8,"b":5,"construction":false}]}},
    #|{"id":3,"name":"Extrude3","type":"extrude","sketch":2,"profiles":{"type":"all"},"extent":{"distance":"80","direction":"positive"},"operation":"cut"}]}
  builds(a, 69, [
    ("Body1", 18400.0),
    ("Body1 (1)", 5750.0),
    ("Body1 (2)", 8050.0),
  ])
  let b =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"60","width":"30","height":"27","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"Box2","type":"box","corner":["10","-5","-5"],"length":"2","width":"60","height":"60","operation":"new_body","body_names":["Body2"]},
    #|{"id":3,"name":"Box3","type":"box","corner":["20","-5","-5"],"length":"2","width":"60","height":"60","operation":"new_body","body_names":["Body3"]},
    #|{"id":4,"name":"Box4","type":"box","corner":["33","-5","-5"],"length":"2","width":"60","height":"60","operation":"new_body","body_names":["Body4"]},
    #|{"id":5,"name":"combine5","type":"combine","target":"Body1","tools":["Body2","Body3","Body4"],"operation":"cut","keep_tools":false}]}
  builds(b, 69, [
    ("Body1", 20250.0),
    ("Body1 (1)", 8100.0),
    ("Body1 (2)", 6480.0),
    ("Body1 (3)", 8910.0),
  ])
}

///|
/// A split that doesn't say which piece keeps the name (`split_side_lumps`, `order_lumps`).
test "the pieces of one side of a split go by their faces" {
  let a =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"60","width":"33","height":"33","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"Box2","type":"box","corner":["16","-5","16.5"],"length":"2","width":"60","height":"60","operation":"cut"},
    #|{"id":3,"name":"split3","type":"split","body":"Body1","body_names":["Body1 (1)"],"plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"24.75"}}]}
  builds(a, 99, [
    ("Body1", 11434.5),
    ("Body1 (1)", 48460.5),
    ("Body1 (2)", 4356.0),
  ])
}

///|
/// `body_at` of `crates/doc/src/eval.rs`.
test "a face pick follows a piece cut off the body it names" {
  let a =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"60","width":"37","height":"24","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"Box2","type":"box","corner":["9","-5","-5"],"length":"2","width":"60","height":"60","operation":"new_body","body_names":["Body2"]},
    #|{"id":3,"name":"combine3","type":"combine","target":"Body1","tools":["Body2"],"operation":"cut","keep_tools":false},
    #|{"id":4,"name":"offset_face4","type":"offset_face","body":"Body1","faces":[[4.5,18.5,24]],"distance":"1.5"}]}
  builds(a, 99, [("Body1", 43512.0), ("Body1 (1)", 8491.5)])
}

///|
/// `place_unplaced_components` of `crates/doc/src/document.rs`.
test "a component without an occurrence shows its bodies" {
  let a =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"components":[{"id":1,"name":"A","parent":0},{"id":2,"name":"B","parent":0}],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"30","width":"20","height":"10","operation":"new_body","body_names":["Body1"],"component":1},
    #|{"id":2,"name":"Box2","type":"box","corner":["5","5","-20"],"length":"20","width":"20","height":"10","operation":"new_body","body_names":["Body2"],"component":2},
    #|{"id":3,"name":"hole3","type":"hole","position":[10,10,10],"direction":[0,0,-1],"diameter":"4","component":1}]}
  builds(a, 99, [("Body1", 5874.336293856409), ("Body2", 4000.0)])
}
