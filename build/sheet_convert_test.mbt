// Convert to Sheet Metal and Recognize in the timeline. New in this port: each design was given
// to SolidCraft 0.70.0, and the volumes, areas and messages here are its answers; that a
// sheet runs into itself is said here only.

///|
/// The designs of `sheet_gives`, with a rule of their own.
fn convert_gives(
  rule : String,
  features : String,
  volume : Double,
  area : Double,
  said : Array[String],
) -> Unit raise {
  let model = @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"units\":\"mm\",\"next_id\":90,\"params\":[],\"sheet\":{\"active\":\"M\",\"rules\":[\{rule}]},\"features\":[\{features.split("\n").map(l => l.to_owned()).join(",")}]}",
    ),
  )
  guard! model.bodies() is [b]
  guard! b.brep is Some(brep)
  let m = @tess.measure(brep)
  let (v, a) = match b.holes {
    Some(h) => (m.volume - h.volume, m.area + h.area)
    None => (m.volume, m.area)
  }
  let near = (a : Double, b : Double) => (a - b).abs() <= 1.0e-9 * b
  if !(near(v, volume) && near(a, area)) {
    fail("\{v} \{a}")
  }
  let out = []
  for f in model.features() {
    match f.outcome {
      Failed(why) => out.push(why)
      NotCovered(why) => fail("\{f.name}: \{why}")
      _ => out.append(f.notes)
    }
  }
  assert_eq(out, said)
}

///|
test "a closed or open box is converted to a sheet" {
  // tray
  convert_gives(
    (
      #|{"name":"M","thickness":"3 mm","bend_radius":"5 mm","k_factor":"0.5","gap":"0.5 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"rectangular","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"70","width":"63","height":"40","operation":"new_body","body_names":["P"]}
      #|{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[0,31.5,0]],"skip":[[35.0,31.5,40],[70,31.5,20.0],[35.0,0,20.0],[35.0,63,20.0]]}
      #|{"id":20,"name":"S20","type":"sheet_flange","suppressed":false,"edges":[[0,31.5,40]],"height":"13","angle":"60 deg","position":"inside"}
    ),
    21693.2982651,
    15528.8749788,
    [],
  )
  // tray
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"0.2 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"86","width":"61","height":"19","operation":"new_body","body_names":["P"]}
      #|{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[43.0,0,0]],"skip":[[43.0,30.5,19],[0,30.5,9.5],[43.0,61,9.5],[86,30.5,9.5]]}
      #|{"id":20,"name":"S20","type":"sheet_unfold","suppressed":false,"body":"P"}
    ),
    13176.4937671,
    13826.9238548,
    [],
  )
  // prism-fillet
  convert_gives(
    (
      #|{"name":"M","thickness":"1.5 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"0.2 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"rectangular","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,27],"fixed":false},{"id":"q3","pos":[36.0,27],"fixed":false},{"id":"q4","pos":[36.0,54],"fixed":false},{"id":"q5","pos":[0,54],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":5,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"drawn_material"},"extent":{"convention":"total_distance","direction":"positive","distance":"53"},"operation":"new_body","body_names":["P"]}
      #|{"id":3,"name":"S3","type":"fillet","suppressed":false,"edges":[[60,26.5,0]],"radius":"3.5"}
      #|{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","skip":[[19.0,0,-2],[19.0,53,-2],[18.0,26.5,-54.0]],"bends":[[0,26.5,0],[60,26.5,-27],[36.0,26.5,-27]]}
      #|{"id":20,"name":"S20","type":"sheet_flange","suppressed":false,"edges":[[0.0,0,-27.0]],"height":"9","angle":"90 deg","position":"inside"}
    ),
    15128.8778975,
    20913.1325452,
    [],
  )
  // bracket-notch
  convert_gives(
    (
      #|{"name":"M","thickness":"1.5 mm","bend_radius":"3 mm","k_factor":"0.44","gap":"0.5 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"rectangular","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[4.5,0],"fixed":false},{"id":"q1","pos":[90,0],"fixed":false},{"id":"q2","pos":[90,1.5],"fixed":false},{"id":"q3","pos":[4.5,1.5],"fixed":false},{"id":"q4","pos":[1.5,4.5],"fixed":false},{"id":"q5","pos":[1.5,40],"fixed":false},{"id":"q6","pos":[0,40],"fixed":false},{"id":"q7","pos":[0,4.5],"fixed":false},{"id":"q8","pos":[4.5,4.5],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":4,"b":5,"construction":false},{"id":"l4","type":"line","a":5,"b":6,"construction":false},{"id":"l5","type":"line","a":6,"b":7,"construction":false},{"id":"a0","type":"arc","c":8,"a":4,"b":3,"construction":false},{"id":"a1","type":"arc","c":8,"a":7,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"drawn_material"},"extent":{"convention":"total_distance","direction":"positive","distance":"57"},"operation":"new_body","body_names":["P"]}
      #|{"id":3,"name":"S3","type":"box","suppressed":false,"corner":[-5,0,-5.5],"length":"16.5","width":"5","height":"12.5","operation":"new_body","body_names":["C"]}
      #|{"id":4,"name":"S4","type":"combine","suppressed":false,"target":"P","tools":["C"],"keep_tools":false,"operation":"cut"}
      #|{"id":9,"name":"S9","type":"sheet_recognize","suppressed":false,"body":"P"}
      #|{"id":20,"name":"S20","type":"sheet_unfold","suppressed":false,"body":"P"}
    ),
    10733.9309354,
    14878.1552575,
    [],
  )
}

///|
test "a shelled or rounded body is recognised" {
  // shell
  convert_gives(
    (
      #|{"name":"M","thickness":"1.5 mm","bend_radius":"3 mm","k_factor":"0.5","gap":"0.5 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"round","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"61","width":"45","height":"27","operation":"new_body","body_names":["P"]}
      #|{"id":3,"name":"S3","type":"shell","suppressed":false,"faces":[[30.5,22.5,27]],"thickness":"1.5"}
      #|{"id":9,"name":"S9","type":"sheet_recognize","suppressed":false,"body":"P","bends":[[0,22.5,0],[61,22.5,0],[30.5,0,0],[30.5,45,0]]}
      #|{"id":20,"name":"S20","type":"sheet_hem","suppressed":false,"edges":[[30.5,0,27]],"length":"6"}
    ),
    11645.3778511,
    16226.7360185,
    [
      "the sheet runs into itself when folded: its volume counts what overlaps twice",
    ],
  )
  // shell-round
  convert_gives(
    (
      #|{"name":"M","thickness":"1.5 mm","bend_radius":"3 mm","k_factor":"0.5","gap":"Thickness","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"rectangular","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"78","width":"58","height":"30","operation":"new_body","body_names":["P"]}
      #|{"id":2,"name":"S2","type":"fillet","suppressed":false,"edges":[[78,29.0,0]],"radius":"4.5"}
      #|{"id":3,"name":"S3","type":"shell","suppressed":false,"faces":[[39.0,29.0,30]],"thickness":"1.5"}
      #|{"id":9,"name":"S9","type":"sheet_recognize","suppressed":false,"body":"P"}
    ),
    16351.5757064,
    23140.1955943,
    [
      "the sheet runs into itself when folded: its volume counts what overlaps twice",
    ],
  )
  // tube
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.5","gap":"0.5 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"50","width":"58","height":"32","operation":"new_body","body_names":["P"]}
      #|{"id":2,"name":"S2","type":"fillet","suppressed":false,"edges":[[25.0,0,0],[25.0,58,0],[25.0,0,32],[25.0,58,32]],"radius":"4"}
      #|{"id":3,"name":"S3","type":"shell","suppressed":false,"faces":[[0,29.0,16.0],[50,29.0,16.0]],"thickness":"2"}
      #|{"id":4,"name":"S4","type":"box","suppressed":false,"corner":[-5,26.0,29],"length":"60","width":"1","height":"7","operation":"new_body","body_names":["C"]}
      #|{"id":5,"name":"S5","type":"combine","suppressed":false,"target":"P","tools":["C"],"keep_tools":false,"operation":"cut"}
      #|{"id":9,"name":"S9","type":"sheet_recognize","suppressed":false,"body":"P"}
      #|{"id":20,"name":"S20","type":"sheet_unfold","suppressed":false,"body":"P"}
    ),
    16584.9555922,
    17448.3538159,
    [],
  )
  // house
  convert_gives(
    (
      #|{"name":"M","thickness":"1.5 mm","bend_radius":"2 mm","k_factor":"0.5","gap":"Thickness","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[80,0],"fixed":false},{"id":"q2","pos":[80,32],"fixed":false},{"id":"q3","pos":[40.0,49],"fixed":false},{"id":"q4","pos":[0,32],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"drawn_material"},"extent":{"convention":"total_distance","direction":"positive","distance":"65"},"operation":"new_body","body_names":["P"]}
      #|{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","skip":[[23.0,0,-2],[23.0,65,-2],[20.0,32.5,-40.5]],"bends":[[80,32.5,0],[80,32.5,-32]],"direction":"outside"}
    ),
    18157.3548034,
    25158.4942447,
    [],
  )
}

///|
test "walls round an opening are cut on its corners' diagonals" {
  // notch
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"1 mm","k_factor":"0.44","gap":"0.2 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"round","hem_gap":"0.01 mm","bend_relief_shape":"tear"}
    ),
    (
      #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"68","width":"54","height":"30","operation":"new_body","body_names":["P"]}
      #|{"id":2,"name":"S2","type":"box","suppressed":false,"corner":[43,40,-5],"length":"30","width":"19","height":"40","operation":"new_body","body_names":["C"]}
      #|{"id":3,"name":"S3","type":"combine","suppressed":false,"target":"P","tools":["C"],"keep_tools":false,"operation":"cut"}
      #|{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[55.5,40,0],[21.5,54,0],[43,47.0,0],[68,20.0,0]],"skip":[[22.666666666666668,18.0,30]]}
      #|{"id":20,"name":"S20","type":"sheet_flange","suppressed":false,"edges":[[22.666666666666668,0,30]],"height":"10","angle":"90 deg","position":"outside"}
      #|{"id":21,"name":"S21","type":"sheet_unfold","suppressed":false,"body":"P"}
    ),
    18012.6074433,
    19564.8170171,
    [
      "1 corner where walls round an opening meet (one at (43.000, 40.000, 0.000)) is cut on the diagonal, as the flat needs: 1529.991 mm³ less",
    ],
  )
  // notch
  convert_gives(
    (
      #|{"name":"M","thickness":"1 mm","bend_radius":"5 mm","k_factor":"0.33","gap":"0.5 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"58","width":"51","height":"19","operation":"new_body","body_names":["P"]}
      #|{"id":2,"name":"S2","type":"box","suppressed":false,"corner":[34,34,-5],"length":"29","width":"22","height":"29","operation":"new_body","body_names":["C"]}
      #|{"id":3,"name":"S3","type":"combine","suppressed":false,"target":"P","tools":["C"],"keep_tools":false,"operation":"cut"}
      #|{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[0,25.5,0],[29.0,0,0],[46.0,34,0],[17.0,51,0],[34,42.5,0]],"skip":[[19.333333333333332,17.0,19]]}
      #|{"id":20,"name":"S20","type":"sheet_unfold","suppressed":false,"body":"P"}
    ),
    5090.1185259,
    10719.1943557,
    [
      "1 corner where walls round an opening meet (one at (34.000, 34.000, 0.000)) is cut on the diagonal, as the flat needs: 371.665 mm³ less",
    ],
  )
  // frame
  convert_gives(
    (
      #|{"name":"M","thickness":"3 mm","bend_radius":"1 mm","k_factor":"0.5","gap":"0.2 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"71","width":"52","height":"24","operation":"new_body","body_names":["P"]}
      #|{"id":2,"name":"S2","type":"box","suppressed":false,"corner":[12,12,-5],"length":"47","width":"28","height":"34","operation":"new_body","body_names":["C"]}
      #|{"id":3,"name":"S3","type":"combine","suppressed":false,"target":"P","tools":["C"],"keep_tools":false,"operation":"cut"}
      #|{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[12,26.0,0],[35.5,12,0]],"skip":[[5,26.0,24],[0,26.0,12.0],[71,26.0,12.0],[35.5,0,12.0],[35.5,52,12.0]]}
    ),
    13328.9768999,
    11099.7952186,
    [
      "1 corner where walls round an opening meet (one at (12.000, 12.000, 0.000)) is cut on the diagonal, as the flat needs: 1748.365 mm³ less",
    ],
  )
}

///|
test "faces no bend joins lie beside each other in the flat" {
  // frame
  convert_gives(
    (
      #|{"name":"M","thickness":"1.5 mm","bend_radius":"1 mm","k_factor":"0.44","gap":"0.2 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"round","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"73","width":"58","height":"19","operation":"new_body","body_names":["P"]}
      #|{"id":2,"name":"S2","type":"box","suppressed":false,"corner":[12,12,-5],"length":"49","width":"34","height":"29","operation":"new_body","body_names":["C"]}
      #|{"id":3,"name":"S3","type":"combine","suppressed":false,"target":"P","tools":["C"],"keep_tools":false,"operation":"cut"}
      #|{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[36.5,46,0],[36.5,12,0]],"skip":[[5,29.0,19]]}
    ),
    13503.4373312,
    20085.1970758,
    [],
  )
  // frame
  convert_gives(
    (
      #|{"name":"M","thickness":"1.5 mm","bend_radius":"5 mm","k_factor":"0.44","gap":"0.2 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"rectangular","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"50","width":"45","height":"24","operation":"new_body","body_names":["P"]}
      #|{"id":2,"name":"S2","type":"box","suppressed":false,"corner":[12,12,-5],"length":"26","width":"21","height":"34","operation":"new_body","body_names":["C"]}
      #|{"id":3,"name":"S3","type":"combine","suppressed":false,"target":"P","tools":["C"],"keep_tools":false,"operation":"cut"}
      #|{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[0,22.5,0]],"skip":[[5,22.5,24]]}
    ),
    10732.8993803,
    15979.3743281,
    [],
  )
  // picked
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"3 mm","k_factor":"0.44","gap":"0.5 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"74","width":"49","height":"28","operation":"new_body","body_names":["P"]}
      #|{"id":9,"name":"S9","type":"sheet_convert","suppressed":false,"body":"P","face":[37.0,24.5,0],"faces":[[37.0,0,14.0]],"bends":[[37.0,0,0]]}
      #|{"id":20,"name":"S20","type":"sheet_flange","suppressed":false,"edges":[[37.0,0,28]],"height":"12","angle":"90 deg","position":"outside"}
    ),
    12811.8228509,
    13454.0883334,
    [],
  )
}

///|
test "a turned sheet's flat keeps the curves at its bends' ends" {
  // turned
  convert_gives(
    (
      #|{"name":"M","thickness":"1 mm","bend_radius":"1 mm","k_factor":"0.44","gap":"0.5 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"tear","hem_gap":"0.01 mm","bend_relief_shape":"tear"}
    ),
    (
      #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"90","width":"56","height":"23","operation":"new_body","body_names":["P"]}
      #|{"id":2,"name":"S2","type":"shell","suppressed":false,"faces":[[45.0,28.0,23],[0,28.0,11.5]],"thickness":"1"}
      #|{"id":3,"name":"S3","type":"sheet_recognize","suppressed":false,"body":"P","bends":[[90,28.0,0],[45.0,0,0],[45.0,56,0]]}
      #|{"id":9,"name":"S9","type":"move","suppressed":false,"bodies":["P"],"translate":["5","-7","3"],"rotate_axis":[-0.700388985749366,0.18146383560337012,-0.6903087316622087],"angle":"50 deg"}
      #|{"id":20,"name":"S20","type":"sheet_perforate","suppressed":false,"diameter":"3","pitch":"8"}
    ),
    9260.05738387,
    19876.4351788,
    [],
  )
  // turned
  convert_gives(
    (
      #|{"name":"M","thickness":"1.5 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"rectangular","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"88","width":"53","height":"29","operation":"new_body","body_names":["P"]}
      #|{"id":2,"name":"S2","type":"shell","suppressed":false,"faces":[[44.0,26.5,29],[0,26.5,14.5]],"thickness":"1.5"}
      #|{"id":3,"name":"S3","type":"sheet_recognize","suppressed":false,"body":"P","bends":[[88,26.5,0],[44.0,0,0],[44.0,53,0]]}
      #|{"id":9,"name":"S9","type":"move","suppressed":false,"bodies":["P"],"translate":["5","-7","3"],"rotate_axis":[-0.7929755104451893,-0.2512041161268182,-0.5550552511913889],"angle":"50 deg"}
      #|{"id":20,"name":"S20","type":"sheet_unfold","suppressed":false,"body":"P"}
    ),
    15421.8186667,
    21242.4543774,
    [],
  )
}

///|
test "surfaces become a sheet on either side of them" {
  // channel
  convert_gives(
    (
      #|{"name":"M","thickness":"3 mm","bend_radius":"3 mm","k_factor":"0.5","gap":"0.2 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"rectangular","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,22],"fixed":false},{"id":"q1","pos":[0,0],"fixed":false},{"id":"q2","pos":[68,0],"fixed":false},{"id":"q3","pos":[68,22],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"surface_extrude","suppressed":false,"sketch":1,"curves":["l0","l1","l2"],"whole_curves":true,"extent":{"convention":"total_distance","direction":"positive","distance":"43"},"body_names":["P"],"faced":true,"stays_surface":true}
      #|{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[68,0,21.5]],"direction":"outside"}
      #|{"id":20,"name":"S20","type":"sheet_perforate","suppressed":false,"diameter":"3","pitch":"9"}
    ),
    13531.484538,
    11570.8721629,
    [],
  )
  // channel
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"1 mm","k_factor":"0.33","gap":"0.2 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"rectangular","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,22],"fixed":false},{"id":"q1","pos":[0,0],"fixed":false},{"id":"q2","pos":[66,0],"fixed":false},{"id":"q3","pos":[66,22],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"surface_extrude","suppressed":false,"sketch":1,"curves":["l0","l1","l2"],"whole_curves":true,"extent":{"convention":"total_distance","direction":"positive","distance":"59"},"body_names":["P"],"faced":true,"stays_surface":true}
      #|{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[0,0,29.5]],"direction":"inside"}
      #|{"id":20,"name":"S20","type":"sheet_hem","suppressed":false,"edges":[[66,22,29.5]],"length":"7"}
    ),
    13099.3039659,
    14015.3481681,
    [],
  )
  // hat
  convert_gives(
    (
      #|{"name":"M","thickness":"3 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"round","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[20,0],"fixed":false},{"id":"q2","pos":[28,29],"fixed":false},{"id":"q3","pos":[100,29],"fixed":false},{"id":"q4","pos":[108,0],"fixed":false},{"id":"q5","pos":[128,0],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"surface_extrude","suppressed":false,"sketch":1,"curves":["l0","l1","l2","l3","l4"],"whole_curves":true,"extent":{"convention":"total_distance","direction":"positive","distance":"70"},"body_names":["P"],"faced":true,"stays_surface":true}
      #|{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[20,0,35.0],[100,29,35.0],[108,0,35.0],[28,29,35.0]],"direction":"inside"}
      #|{"id":20,"name":"S20","type":"sheet_unfold","suppressed":false,"body":"P"}
    ),
    34946.5596984,
    24716.1795998,
    [],
  )
}

///|
test "bodies that are no sheet are refused" {
  // thick
  convert_gives(
    (
      #|{"name":"M","thickness":"3 mm","bend_radius":"5 mm","k_factor":"0.33","gap":"0.5 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"rectangular","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"76","width":"43","height":"21","operation":"new_body","body_names":["P"]}
      #|{"id":2,"name":"S2","type":"shell","suppressed":false,"faces":[[38.0,21.5,21]],"thickness":"3"}
      #|{"id":3,"name":"S3","type":"box","suppressed":false,"corner":[1.5,1.5,0],"length":"73","width":"40","height":"5","operation":"new_body","body_names":["C"]}
      #|{"id":4,"name":"S4","type":"combine","suppressed":false,"target":"P","tools":["C"],"keep_tools":false,"operation":"join"}
      #|{"id":9,"name":"S9","type":"sheet_recognize","suppressed":false,"body":"P"}
    ),
    27188.0,
    14958.0,
    [
      "walls 3.000 and 5.000 mm thick: not one sheet; Convert takes its surfaces",
    ],
  )
  // wrong
  convert_gives(
    (
      #|{"name":"M","thickness":"2 mm","bend_radius":"0.5 mm","k_factor":"0.44","gap":"0.5 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"round","hem_gap":"0.01 mm"}
    ),
    (
      #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"67","width":"52","height":"40","operation":"new_body","body_names":["P"]}
      #|{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[0,26.0,0],[33.5,0,40]],"skip":[[33.5,26.0,40]]}
    ),
    139360.0,
    16488.0,
    [
      "the bend at (33.500, 0.000, 40.000) is not between two faces of the sheet",
    ],
  )
  // wrong
  convert_gives(
    (
      #|{"name":"M","thickness":"1 mm","bend_radius":"3 mm","k_factor":"0.33","gap":"0.5 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"tear","hem_gap":"0.01 mm","bend_relief_shape":"tear"}
    ),
    (
      #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"75","width":"48","height":"19","operation":"new_body","body_names":["P"]}
      #|{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[0,24.0,0],[37.5,0,19]],"skip":[[37.5,24.0,19]]}
    ),
    68400.0,
    11874.0,
    [
      "the bend at (37.500, 0.000, 19.000) is not between two faces of the sheet",
    ],
  )
}

///|
/// A sheet recognized from a solid whose bend a slot cuts into.
fn slotted_bend(text : String) -> (Double, Double, String?) raise {
  let model = @build.Model::open(@utf8.encode(text))
  guard! model.bodies() is [{ brep: Some(brep), .. }]
  let m = @tess.measure(brep)
  let mut why : String? = None
  for f in model.features() {
    if f.reason() is Some(x) {
      why = Some(x)
    }
  }
  (m.volume, m.area, why)
}

///|
test "a slot into a bend from one side: read where SolidCraft's order of edges can't matter" {
  // Through the whole bend, and from one side at the body's own radius: SolidCraft's numbers.
  let (volume, area, why) = slotted_bend(
    (
      #|{"format":"solidcraft/99","name":"f160501","units":"mm","next_id":30,"params":[],"sheet":{"active":"R","rules":[{"name":"R","thickness":"2","k_factor":"0.44","bend_radius":"2"}]},"features":[{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[40,0],"fixed":false},{"id":"p2","pos":[40,2],"fixed":false},{"id":"p3","pos":[5,2],"fixed":false},{"id":"p4","pos":[2,5],"fixed":false},{"id":"p5","pos":[2,30],"fixed":false},{"id":"p6","pos":[0,30],"fixed":false},{"id":"p7","pos":[0,5],"fixed":false},{"id":"p8","pos":[5,0],"fixed":false},{"id":"p9","pos":[5,5],"fixed":false}],"curves":[{"id":"c0","type":"line","a":8,"b":1,"construction":false},{"id":"c1","type":"line","a":1,"b":2,"construction":false},{"id":"c2","type":"line","a":2,"b":3,"construction":false},{"id":"c3","type":"arc","c":9,"a":4,"b":3,"construction":false},{"id":"c4","type":"line","a":4,"b":5,"construction":false},{"id":"c5","type":"line","a":5,"b":6,"construction":false},{"id":"c6","type":"line","a":6,"b":7,"construction":false},{"id":"c7","type":"arc","c":9,"a":7,"b":8,"construction":false}]}},{"id":2,"name":"E2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"type":"distance","distance":"40"},"body_names":["P"]},{"id":3,"name":"B0","type":"box","suppressed":false,"corner":[-1,-1,8],"length":"9","width":"9","height":"5","operation":"cut","targets":["P"]},{"id":19,"name":"R","type":"sheet_recognize","suppressed":false,"body":"P"}]}
    ),
  )
  assert_eq(why, None)
  assert_true((volume - 5209.867228615078).abs() <= 1.0e-6 * volume)
  assert_true((area - 5707.5663404560155).abs() <= 1.0e-6 * area)
  let (volume, area, why) = slotted_bend(
    (
      #|{"format":"solidcraft/99","name":"f160642","units":"mm","next_id":30,"params":[],"sheet":{"active":"R","rules":[{"name":"R","thickness":"2","k_factor":"0.44","bend_radius":"3"}]},"features":[{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[40,0],"fixed":false},{"id":"p2","pos":[40,2],"fixed":false},{"id":"p3","pos":[5,2],"fixed":false},{"id":"p4","pos":[2,5],"fixed":false},{"id":"p5","pos":[2,30],"fixed":false},{"id":"p6","pos":[0,30],"fixed":false},{"id":"p7","pos":[0,5],"fixed":false},{"id":"p8","pos":[5,0],"fixed":false},{"id":"p9","pos":[5,5],"fixed":false}],"curves":[{"type":"line","a":8,"b":1,"construction":false,"id":"c0"},{"type":"line","a":1,"b":2,"construction":false,"id":"c1"},{"type":"line","a":2,"b":3,"construction":false,"id":"c2"},{"type":"arc","c":9,"a":4,"b":3,"construction":false,"id":"c3"},{"type":"line","a":4,"b":5,"construction":false,"id":"c4"},{"type":"line","a":5,"b":6,"construction":false,"id":"c5"},{"type":"line","a":6,"b":7,"construction":false,"id":"c6"},{"type":"arc","c":9,"a":7,"b":8,"construction":false,"id":"c7"}]}},{"id":2,"name":"E2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"type":"distance","distance":"40"},"body_names":["P"]},{"id":3,"name":"B0","type":"box","suppressed":false,"corner":[-1,3,8],"length":"4","width":"5","height":"5","operation":"cut","targets":["P"]},{"id":19,"name":"R","type":"sheet_recognize","suppressed":false,"body":"P"}]}
    ),
  )
  assert_eq(why, None)
  assert_true((volume - 5256.194150731885).abs() <= 1.0e-6 * volume)
  assert_true((area - 5719.911161498849).abs() <= 1.0e-6 * area)
  // The rule's radius moves the wall, or the bend's length hangs on the piece it is read from.
  guard! slotted_bend(
      (
        #|{"format":"solidcraft/99","name":"f160570","units":"mm","next_id":30,"params":[],"sheet":{"active":"R","rules":[{"name":"R","thickness":"2","k_factor":"0.44","bend_radius":"2"}]},"features":[{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[40,0],"fixed":false},{"id":"p2","pos":[40,2],"fixed":false},{"id":"p3","pos":[5,2],"fixed":false},{"id":"p4","pos":[2,5],"fixed":false},{"id":"p5","pos":[2,30],"fixed":false},{"id":"p6","pos":[0,30],"fixed":false},{"id":"p7","pos":[0,5],"fixed":false},{"id":"p8","pos":[5,0],"fixed":false},{"id":"p9","pos":[5,5],"fixed":false}],"curves":[{"type":"line","a":8,"b":1,"construction":false,"id":"c0"},{"type":"line","a":1,"b":2,"construction":false,"id":"c1"},{"type":"line","a":2,"b":3,"construction":false,"id":"c2"},{"type":"arc","c":9,"a":4,"b":3,"construction":false,"id":"c3"},{"type":"line","a":4,"b":5,"construction":false,"id":"c4"},{"type":"line","a":5,"b":6,"construction":false,"id":"c5"},{"type":"line","a":6,"b":7,"construction":false,"id":"c6"},{"type":"arc","c":9,"a":7,"b":8,"construction":false,"id":"c7"}]}},{"id":2,"name":"E2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"type":"distance","distance":"40"},"body_names":["P"]},{"id":3,"name":"B","type":"box","suppressed":false,"corner":[-1,3,8],"length":"4","width":"5","height":"5","operation":"cut","targets":["P"]},{"id":19,"name":"R","type":"sheet_recognize","suppressed":false,"body":"P"}]}
      ),
    ).2
    is Some(why)
  assert_true(why.contains("is cut into from the side"))
  guard! slotted_bend(
      (
        #|{"format":"solidcraft/99","name":"f160640","units":"mm","next_id":30,"params":[],"sheet":{"active":"R","rules":[{"name":"R","thickness":"2","k_factor":"0.44","bend_radius":"3"}]},"features":[{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[40,0],"fixed":false},{"id":"p2","pos":[40,2],"fixed":false},{"id":"p3","pos":[5,2],"fixed":false},{"id":"p4","pos":[2,5],"fixed":false},{"id":"p5","pos":[2,30],"fixed":false},{"id":"p6","pos":[0,30],"fixed":false},{"id":"p7","pos":[0,5],"fixed":false},{"id":"p8","pos":[5,0],"fixed":false},{"id":"p9","pos":[5,5],"fixed":false}],"curves":[{"type":"line","a":8,"b":1,"construction":false,"id":"c0"},{"type":"line","a":1,"b":2,"construction":false,"id":"c1"},{"type":"line","a":2,"b":3,"construction":false,"id":"c2"},{"type":"arc","c":9,"a":4,"b":3,"construction":false,"id":"c3"},{"type":"line","a":4,"b":5,"construction":false,"id":"c4"},{"type":"line","a":5,"b":6,"construction":false,"id":"c5"},{"type":"line","a":6,"b":7,"construction":false,"id":"c6"},{"type":"arc","c":9,"a":7,"b":8,"construction":false,"id":"c7"}]}},{"id":2,"name":"E2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"type":"distance","distance":"40"},"body_names":["P"]},{"id":3,"name":"B0","type":"box","suppressed":false,"corner":[-1,3,8],"length":"4","width":"5","height":"5","operation":"cut","targets":["P"]},{"id":4,"name":"B1","type":"box","suppressed":false,"corner":[3,-1,27],"length":"5","width":"4","height":"5","operation":"cut","targets":["P"]},{"id":19,"name":"R","type":"sheet_recognize","suppressed":false,"body":"P"}]}
      ),
    ).2
    is Some(why)
  assert_true(why.contains("is cut into from the side"))
}
