// Designs saved in the format before a step of the original and in the one that has it, built as
// SolidCraft's app builds them: the same file makes other bodies in each. The numbers are the
// app's. The steps are `design/steps.mbt`.

///|
/// Checks each body's volume, in the order of the design's.
fn builds(
  text : String,
  format : Int32,
  volumes : Array[(String, Double)],
  within~ : Double = 1.0e-9,
) -> Unit raise {
  let model = @build.Model::open(
    @utf8.encode(text.replace(old="solidcraft/0", new="solidcraft/\{format}")),
  )
  for f in model.features() {
    match f.outcome {
      NotCovered(why) | Failed(why) =>
        fail("format \{format}: \{f.name}: \{why}")
      _ => ()
    }
  }
  assert_eq(model.bodies().map(b => b.name), volumes.map(v => v.0))
  for v in volumes {
    let got = kept_volume(model, v.0)
    if !((got - v.1).abs() < within * v.1) {
      fail("\{got} where \{v.1} is due")
    }
  }
}

///|
/// Why the first feature that isn't built isn't.
fn refuses(text : String, format : Int32) -> String raise {
  let model = @build.Model::open(
    @utf8.encode(text.replace(old="solidcraft/0", new="solidcraft/\{format}")),
  )
  for f in model.features() {
    if f.outcome is NotCovered(why) {
      return why
    }
  }
  "it builds"
}

///|
/// `v28/two-sided-extrude-direction`, `v51/two-sided-extrude-fixed-sides`.
test "the second side of an extrusion" {
  let a =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Sketch1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{"l":4,"p":4},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0,0]},{"id":"p2","pos":[10,0]},{"id":"p3","pos":[10,8]},{"id":"p4","pos":[0,8]}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":1,"construction":false}]}},
    #|{"id":2,"name":"Extrude2","type":"extrude","sketch":1,"profiles":{"type":"all"},"extent":{"distance":"-5","distance2":"3","direction":"negative"},"operation":"new_body","body_names":["Body2"]}]}
  builds(a, 27, [("Body2", 640.0)])
  builds(a, 50, [("Body2", 640.0)])
  builds(a, 99, [("Body2", 160.0)])
}

///|
/// `v49/join-to-body-apart`.
test "a join up to a body leaves it apart before format 40" {
  let a =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"30","width":"20","height":"10","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"Box2","type":"box","corner":["0","0","25"],"length":"30","width":"20","height":"5","operation":"new_body","body_names":["Body2"]},
    #|{"id":3,"name":"Sketch3","type":"sketch","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"10"},"sketch":{"constraints":[],"counters":{"l":4,"p":4},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[5,5]},{"id":"p2","pos":[13,5]},{"id":"p3","pos":[13,13]},{"id":"p4","pos":[5,13]}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":1,"construction":false}]}},
    #|{"id":4,"name":"Extrude4","type":"extrude","sketch":3,"profiles":{"type":"all"},"extent":{"distance":"1","direction":"positive","to":[9,9,25]},"operation":"join","targets":["Body1"],"face_names":["F2:-z"]}]}
  builds(a, 39, [("Body1", 6960.0), ("Body2", 3000.0)])
  builds(a, 40, [("Body1", 9960.0)])
}

///|
/// `v49/join-touching-bodies`.
test "bodies that only touch were one before format 49" {
  let a =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"30","width":"20","height":"10","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"Box2","type":"box","corner":["30","20","0"],"length":"5","width":"5","height":"5","operation":"join"}]}
  builds(a, 48, [("Body1", 6125.0)])
  builds(a, 49, [("Body1", 6000.0), ("Body1 (1)", 125.0)])
  let b =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"30","width":"20","height":"10","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"Box2","type":"box","corner":["30","20","10"],"length":"5","width":"5","height":"5","operation":"join"}]}
  builds(b, 48, [("Body1", 6125.0)])
  builds(b, 49, [("Body1", 6000.0), ("Body1 (1)", 125.0)])
  let c =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"30","width":"20","height":"10","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"Box2","type":"box","corner":["30","20","0"],"length":"5","width":"5","height":"5","operation":"new_body","body_names":["Body2"]},
    #|{"id":3,"name":"combine3","type":"combine","target":"Body1","tools":["Body2"],"operation":"join","keep_tools":false}]}
  builds(c, 48, [("Body1", 6125.0)])
  builds(c, 49, [("Body1", 6000.0), ("Body1 (1)", 125.0)])
}

///|
/// `v53/hole-sketch-plane-start`.
test "holes at the points of a sketch started on the skin before format 53" {
  let a =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"30","width":"20","height":"10","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"Points2","type":"sketch","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"6"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"q0","pos":[8,8]}],"curves":[]}},
    #|{"id":3,"name":"hole3","type":"hole","position":[0,0,0],"direction":[0,0,-1],"diameter":"4","depth":"2","points":{"sketch":2,"ids":["q0"]}}]}
  builds(a, 52, [("Body1", 5974.867258771282)])
  builds(a, 53, [("Body1", 5974.8202397178475)])
  let b =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"30","width":"20","height":"10","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"Points2","type":"sketch","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"6"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"q0","pos":[8,8]},{"id":"q1","pos":[20,8]}],"curves":[]}},
    #|{"id":3,"name":"hole3","type":"hole","position":[0,0,0],"direction":[0,0,-1],"diameter":"4","points":{"sketch":2,"ids":["q0","q1"]}}]}
  builds(b, 52, [("Body1", 5748.672587712816)])
  builds(b, 53, [("Body1", 5849.109514520822)])
}

///|
/// `v56/pattern-names-by-source`.
test "the names a pattern stores were read in order before format 56" {
  let a =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"4","width":"4","height":"4","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"Box2","type":"box","corner":["0","10","0"],"length":"6","width":"6","height":"6","operation":"new_body","body_names":["Body2"]},
    #|{"id":3,"name":"pattern3","type":"pattern","bodies":["Body1","Body2"],"features":[],"body_names":["A1","A2","B1","B2"],"pattern":{"type":"rectangular","dir1":[1,0,0],"count1":"4","spacing1":"10"}}]}
  builds(a, 55, [
    ("Body1", 64.0),
    ("Body2", 216.0),
    ("A1", 64.0),
    ("A2", 64.0),
    ("B1", 64.0),
    ("B2", 216.0),
    ("Body2 (2)", 216.0),
    ("Body2 (3)", 216.0),
  ])
  builds(a, 56, [
    ("Body1", 64.0),
    ("Body2", 216.0),
    ("A1", 64.0),
    ("A2", 64.0),
    ("Body1 (2)", 64.0),
    ("B1", 216.0),
    ("B2", 216.0),
    ("Body2 (2)", 216.0),
  ])
  let b =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"4","width":"4","height":"4","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"Box2","type":"box","corner":["0","10","0"],"length":"6","width":"6","height":"6","operation":"new_body","body_names":["Body2"]},
    #|{"id":3,"name":"pattern3","type":"pattern","bodies":["Body1","Body2"],"features":[],"body_names":["A1","A2","B1","B2"],"pattern":{"type":"rectangular","dir1":[1,0,0],"count1":"2","spacing1":"10"}}]}
  builds(b, 55, [("Body1", 64.0), ("Body2", 216.0), ("A1", 64.0), ("A2", 216.0)])
  builds(b, 56, [("Body1", 64.0), ("Body2", 216.0), ("A1", 64.0), ("B1", 216.0)])
}

///|
/// `v76/through-all-side-by-direction`.
test "through all went by the direction before format 52" {
  let a =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"30","width":"20","height":"10","operation":"new_body","body_names":["Body1"]},
    #|{"id":4,"name":"Box4","type":"box","corner":["0","0","20"],"length":"30","width":"20","height":"5","operation":"new_body","body_names":["Body4"]},
    #|{"id":2,"name":"Sketch2","type":"sketch","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"12"},"sketch":{"constraints":[],"counters":{"l":4,"p":4},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[5,5]},{"id":"p2","pos":[11,5]},{"id":"p3","pos":[11,11]},{"id":"p4","pos":[5,11]}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":1,"construction":false}]}},
    #|{"id":3,"name":"Extrude3","type":"extrude","sketch":2,"profiles":{"type":"all"},"extent":{"distance":"-1","direction":"positive","through_all":true},"operation":"join"}]}
  builds(a, 51, [("Body1", 6000.0), ("Body4", 3333.36)], within=1.0e-6)
  builds(
    a,
    52,
    [("Body1", 6153.360000000001), ("Body4", 3000.0)],
    within=1.0e-6,
  )
}

///|
/// `v62/sheet-hem-gap`.
test "a hem's gap was twice what it says before format 62" {
  let a =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"sheet":{"rules":[{"name":"R1","thickness":"2 mm","k_factor":"0.44","bend_radius":"2 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.5 mm","gap":"Thickness"}],"active":"R1"},"features":[
    #|{"id":1,"name":"Sketch1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{"l":4,"p":4},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0,0]},{"id":"p2","pos":[100,0]},{"id":"p3","pos":[100,60]},{"id":"p4","pos":[0,60]}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":1,"construction":false}]}},
    #|{"id":2,"name":"sheet_base2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"rule":"R1","body_names":["Body1"]},
    #|{"id":3,"name":"sheet_hem3","type":"sheet_hem","edges":[[100,30,2]],"edge_names":["F2:side:l2|F2:top"],"length":"8","gap":"1 mm"}]}
  builds(a, 61, [("Body1", 13353.982236891694)])
  builds(a, 62, [("Body1", 13225.486677651692)])
  let b =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"sheet":{"rules":[{"name":"R1","thickness":"2 mm","k_factor":"0.44","bend_radius":"2 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.5 mm","gap":"Thickness"}],"active":"R1"},"features":[
    #|{"id":1,"name":"Sketch1","type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{"l":4,"p":4},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0,0]},{"id":"p2","pos":[100,0]},{"id":"p3","pos":[100,60]},{"id":"p4","pos":[0,60]}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":1,"construction":false}]}},
    #|{"id":2,"name":"sheet_base2","type":"sheet_base","sketch":1,"profiles":{"type":"all"},"rule":"R1","body_names":["Body1"]},
    #|{"id":3,"name":"sheet_hem3","type":"sheet_hem","edges":[[100,30,2]],"edge_names":["F2:side:l2|F2:top"],"length":"8"}]}
  builds(b, 61, [("Body1", 13225.486677651692)])
  builds(b, 62, [("Body1", 13161.238898091693)])
}

///|
/// `JSON_STEPS`, `v4_to_v5`.
test "a join or a cut reached every component before format 5" {
  let a =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"components":[{"id":1,"name":"A","parent":0},{"id":2,"name":"B","parent":0}],"occurrences":[{"id":11,"component":1,"parent":0,"name":"A:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":true},{"id":12,"component":2,"parent":0,"name":"B:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":false}],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"30","width":"20","height":"10","operation":"new_body","body_names":["Body1"],"component":1},
    #|{"id":2,"name":"Box2","type":"box","corner":["20","10","5"],"length":"20","width":"20","height":"20","operation":"new_body","body_names":["Body2"],"component":2},
    #|{"id":3,"name":"Box3","type":"box","corner":["15","5","8"],"length":"10","width":"10","height":"10","operation":"join","component":1}]}
  builds(a, 4, [("Body1", 14100.0)])
  builds(a, 5, [("Body1", 6800.0), ("Body2", 8000.0)])
  let b =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"components":[{"id":1,"name":"A","parent":0},{"id":2,"name":"B","parent":0}],"occurrences":[{"id":11,"component":1,"parent":0,"name":"A:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":true},{"id":12,"component":2,"parent":0,"name":"B:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":false}],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"30","width":"20","height":"10","operation":"new_body","body_names":["Body1"],"component":1},
    #|{"id":2,"name":"Box2","type":"box","corner":["20","10","5"],"length":"20","width":"20","height":"20","operation":"new_body","body_names":["Body2"],"component":2},
    #|{"id":3,"name":"Box3","type":"box","corner":["15","5","3"],"length":"10","width":"10","height":"30","operation":"cut","component":1}]}
  builds(b, 4, [("Body1", 5300.0), ("Body2", 7500.0)])
  builds(b, 5, [("Body1", 5300.0), ("Body2", 8000.0)])
}

///|
/// `order_legacy_lumps` of `crates/doc/src/lineage.rs`.
test "the pieces a cut leaves are named by what later steps pick before format 14" {
  let a =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"60","width":"31","height":"35","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"Box2","type":"box","corner":["15","-5","-5"],"length":"2","width":"60","height":"60","operation":"new_body","body_names":["Body2"]},
    #|{"id":3,"name":"Box3","type":"box","corner":["29","-5","-5"],"length":"2","width":"60","height":"60","operation":"new_body","body_names":["Body3"]},
    #|{"id":4,"name":"Box4","type":"box","corner":["45","-5","-5"],"length":"2","width":"60","height":"60","operation":"new_body","body_names":["Body4"]},
    #|{"id":5,"name":"combine5","type":"combine","target":"Body1","tools":["Body2","Body3","Body4"],"operation":"cut","keep_tools":false},
    #|{"id":6,"name":"offset_face6","type":"offset_face","body":"Body1","faces":[[53.5,15.5,35]],"distance":"1.5"},
    #|{"id":7,"name":"chamfer7","type":"chamfer","body":"Body1 (1)","edges":[[38,0,35]],"distance":"1.5"},
    #|{"id":8,"name":"chamfer8","type":"chamfer","body":"Body1 (2)","edges":[[23,0,35]],"distance":"2"},
    #|{"id":9,"name":"fillet9","type":"fillet","body":"Body1 (3)","edges":[[7.5,0,35]],"radius":"2.5"}]}
  builds(a, 13, [
    ("Body1 (3)", 16254.881077818512),
    ("Body1 (2)", 12996.0),
    ("Body1 (1)", 15174.25),
    ("Body1", 14709.5),
  ])
  let b =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"60","width":"35","height":"27","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"split2","type":"split","body":"Body1","body_names":["Body1 (1)"],"plane":{"type":"offset","base":{"type":"origin","name":"YZ"},"distance":"13"}},
    #|{"id":3,"name":"chamfer3","type":"chamfer","body":"Body1","edges":[[36.5,0,27]],"distance":"1"},
    #|{"id":4,"name":"offset_face4","type":"offset_face","body":"Body1 (1)","faces":[[6.5,17.5,27]],"distance":"1.5"}]}
  builds(b, 13, [("Body1", 44391.5), ("Body1 (1)", 12967.5)])
}

///|
/// `rename_unit_word_params` of `crates/doc/src/params.rs`.
test "a parameter named after what is a unit now gets another name" {
  let a =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[{"name":"g","expr":"7","unit":"mm"}],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"30","width":"20","height":"10","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"Box2","type":"box","corner":["0","0","10"],"length":"g","width":"2*g","height":"5","operation":"new_body","body_names":["Body2"]}]}
  builds(a, 69, [("Body1", 6000.0), ("Body2", 490.0)])
  let b =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[{"name":"lb","expr":"7","unit":"mm"}],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"30","width":"20","height":"10","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"Box2","type":"box","corner":["0","0","10"],"length":"lb","width":"2*lb","height":"5","operation":"new_body","body_names":["Body2"]}]}
  builds(b, 69, [("Body1", 6000.0), ("Body2", 490.0)])
}

///|
/// `v77/thread-series`.
test "a modelled thread was cut into the wall as it is before format 77" {
  let a =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Cylinder1","type":"cylinder","base":["0","0","0"],"axis":[0,0,1],"radius":"4.8","height":"14","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"thread2","type":"thread","face":[4.8,0,7],"modeled":true,"designation":"M10","continuous_flanks":true,"start_on_face":true}]}
  builds(a, 66, [("Body1", 894.614820336547)], within=1.0e-6)
  let b =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["-10","-10","0"],"length":"20","width":"20","height":"12","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"Cylinder2","type":"cylinder","base":["0","0","-1"],"axis":[0,0,1],"radius":"4.25","height":"14","operation":"cut"},
    #|{"id":3,"name":"thread3","type":"thread","face":[4.25,0,6],"modeled":true,"designation":"M10","tip":"end","cone_tip":false,"continuous_flanks":true}]}
  builds(b, 66, [("Body1", 4007.3816943080683)], within=1.0e-6)
  let c =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["-10","-10","0"],"length":"20","width":"20","height":"12","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"Cylinder2","type":"cylinder","base":["0","0","-1"],"axis":[0,0,1],"radius":"4.8","height":"14","operation":"cut"},
    #|{"id":3,"name":"thread3","type":"thread","face":[4.8,0,6],"modeled":true,"designation":"M10","tip":"start","cone_tip":false,"continuous_flanks":true,"start_on_face":true,"handedness":"left"}]}
  builds(c, 66, [("Body1", 4012.3754283177873)], within=1.0e-6)
}

///|
test "what an older design means and this port can't do is refused" {
  let a =
    #|{"format":"solidcraft/0","name":"D","units":"mm","next_id":100,"params":[],"features":[
    #|{"id":1,"name":"Box1","type":"box","corner":["0","0","0"],"length":"30","width":"20","height":"10","operation":"new_body","body_names":["Body1"]},
    #|{"id":2,"name":"Cylinder2","type":"cylinder","base":["15","10","0"],"axis":[0,0,1],"radius":"6","height":"10","operation":"cut"},
    #|{"id":3,"name":"Cylinder3","type":"cylinder","base":["15","10","0"],"axis":[0,0,1],"radius":"4","height":"10","operation":"new_body","body_names":["Body3"]},
    #|{"id":4,"name":"offset_face4","type":"offset_face","faces":[[15,10,10]],"distance":"2"}]}
  assert_true(refuses(a, 91).contains("which body an older design's face"))
}
