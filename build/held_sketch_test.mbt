// The designs' numbers are SolidCraft's own (its app, version 0.70.0).

///|
/// The volume of `body` in `design`, and its centre.
fn volume_and_centre(
  design : String,
  body : String,
) -> (Double, @values.Vec3) raise {
  let model = @build.Model::open(@utf8.encode(design))
  let volume = kept_volume(model, body)
  guard! model.own_bodies().iter().find_first(b => b.name == body)
    is Some(found)
  guard! found.shape.brep is Some(brep)
  (volume, @tess.measure(brep).centre)
}

///|
test "a sketch held by the name of a face follows the face" {
  let text =
    $|{"format":"solidcraft/99","name":"t","units":"mm","params":[],"next_id":50,"features":[
    $|{"id":1,"name":"B1","type":"box","suppressed":false,"corner":[4.5,0,0],"length":"34","width":"30","height":"49.25","operation":"new_body","body_names":["A"]},
    $|{"id":5,"name":"S5","type":"sketch","suppressed":false,"plane":{"type":"face","name":"F1:+z","at":[19.5,15.0,42],"plane":{"origin":[22.5,13.0,42.0],"x_dir":[0,1,0],"y_dir":[-1,0,0]},"anchor":{"author_path":[],"component":0,"coordinates":[22.5,13.0],"path":[],"target":{"body":"A","certificate":{"kind":"lineage"},"name":"F1:+z","origin_feature":1,"point":[19.5,15.0,42]},"x_axis":[0,1]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false}],"curves":[{"id":"c0","type":"circle","c":0,"r":2,"construction":false}]}},
    $|{"id":6,"name":"E6","type":"extrude","suppressed":false,"sketch":5,"profiles":{"type":"all"},"operation":"join","extent":{"convention":"total_distance","direction":"positive","distance":"2.5"}}]}
  let (volume, centre) = volume_and_centre(text, "A")
  assert_true((volume - 50266.4159265359).abs() < 1.0e-6)
  assert_true(
    lies_at(centre, 21.50062498839348, 14.99875002321304, 24.64117157468128),
  )
}

///|
test "a sketch on the end of an extrude follows its distance" {
  let text =
    $|{"format":"solidcraft/99","name":"t","units":"mm","params":[],"next_id":50,"features":[
    $|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[-7,0],"fixed":false},{"id":"q1","pos":[13,0],"fixed":false},{"id":"q2","pos":[13,26],"fixed":false},{"id":"q3","pos":[-7,26],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
    $|{"id":2,"name":"E2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"all"},"operation":"new_body","body_names":["A"],"extent":{"convention":"total_distance","direction":"positive","distance":"23.5"}},
    $|{"id":5,"name":"S5","type":"sketch","suppressed":false,"plane":{"type":"face","name":"F2:end","at":[3.0,13.0,20.0],"plane":{"origin":[6.0,11.0,20.0],"x_dir":[1,0,0],"y_dir":[0,1,0]},"anchor":{"author_path":[],"component":0,"coordinates":[6.0,11.0],"path":[],"target":{"body":"A","certificate":{"kind":"extrude_cap","sketch":1,"high":true,"outer":["l0","l1","l2","l3"],"holes":[]},"name":"F2:cap:high:42ec35cbfcee7dd91fdd67e9ef007ef288a8bdbdf2f499f961ddc956ea94a5c1","origin_feature":2,"point":[3.0,13.0,20.0]},"x_axis":[1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false}],"curves":[{"id":"c0","type":"circle","c":0,"r":2,"construction":false}]}},
    $|{"id":6,"name":"E6","type":"extrude","suppressed":false,"sketch":5,"profiles":{"type":"all"},"operation":"join","extent":{"convention":"total_distance","direction":"positive","distance":"2.5"}},
    $|{"id":7,"name":"E7","type":"extrude","suppressed":false,"sketch":5,"profiles":{"type":"all"},"operation":"new_body","body_names":["M"],"extent":{"convention":"total_distance","direction":"positive","distance":"1"}}]}
  let (volume, centre) = volume_and_centre(text, "A")
  assert_true((volume - 12251.4159265359).abs() < 1.0e-6)
  assert_true(
    lies_at(centre, 3.007692807114935, 12.994871461923376, 11.783335497498054),
  )
}

///|
test "a sketch on the side of an extrude follows its drawing" {
  let text =
    $|{"format":"solidcraft/99","name":"t","units":"mm","params":[],"next_id":50,"features":[
    $|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,8],"fixed":false},{"id":"q1","pos":[20,8],"fixed":false},{"id":"q2","pos":[20,23],"fixed":false},{"id":"q3","pos":[0,23],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
    $|{"id":2,"name":"E2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"all"},"operation":"new_body","body_names":["A"],"extent":{"convention":"total_distance","direction":"positive","distance":"15.5"}},
    $|{"id":5,"name":"S5","type":"sketch","suppressed":false,"plane":{"type":"face","name":"F2:side:l0","at":[10.0,5.0,6.0],"plane":{"origin":[10.0,5.0,6.0],"x_dir":[0.6,0.0,0.8],"y_dir":[-0.8,0.0,0.6]},"anchor":{"author_path":[],"component":0,"coordinates":[10.0,6.0],"path":[],"target":{"body":"A","certificate":{"kind":"extrude_side","sketch":1,"curve":"l0"},"name":"F2:side:l0","origin_feature":2,"point":[10.0,5.0,6.0]},"x_axis":[0.6,0.8]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false}],"curves":[{"id":"c0","type":"circle","c":0,"r":3.5,"construction":false}]}},
    $|{"id":6,"name":"E6","type":"extrude","suppressed":false,"sketch":5,"profiles":{"type":"all"},"operation":"join","extent":{"convention":"total_distance","direction":"positive","distance":"2.5"}},
    $|{"id":7,"name":"E7","type":"extrude","suppressed":false,"sketch":5,"profiles":{"type":"all"},"operation":"new_body","body_names":["M"],"extent":{"convention":"total_distance","direction":"positive","distance":"1"}}]}
  let (volume, centre) = volume_and_centre(text, "A")
  assert_true((volume - 4746.211275016187).abs() < 1.0e-6)
  assert_true(lies_at(centre, 10.0, 15.322627226726485, 7.714525445345298))
}

///|
test "a sketch on a piece of a split face follows the piece" {
  let text =
    $|{"format":"solidcraft/99","name":"t","units":"mm","params":[],"next_id":50,"features":[
    $|{"id":1,"name":"B1","type":"box","suppressed":false,"corner":[-10,4.5,4.5],"length":"30","width":"30","height":"27.25","operation":"new_body","body_names":["A"]},
    $|{"id":2,"name":"B2","type":"box","suppressed":false,"corner":[-2,-0.5,21.5],"length":"4","width":"80","height":"40","operation":"cut"},
    $|{"id":5,"name":"S5","type":"sketch","suppressed":false,"plane":{"type":"face","name":"F1:+z#[F1:-x,F2:-x]","at":[-7,19.5,24.5],"plane":{"origin":[-7.0,19.5,24.5],"x_dir":[1,0,0],"y_dir":[0,1,0]},"anchor":{"author_path":[],"component":0,"coordinates":[-7.0,19.5],"path":[],"target":{"body":"A","certificate":{"kind":"box","axis":2,"high":true},"name":"F1:+z","origin_feature":1,"point":[-7,19.5,24.5]},"x_axis":[1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false}],"curves":[{"id":"c0","type":"circle","c":0,"r":3.5,"construction":false}]}},
    $|{"id":6,"name":"E6","type":"extrude","suppressed":false,"sketch":5,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"negative","distance":"2.5"}}]}
  let (volume, centre) = volume_and_centre(text, "A")
  assert_true((volume - 23201.839080683258).abs() < 1.0e-6)
  assert_true(lies_at(centre, 5.312827184597591, 19.5, 17.624700591139398))
}

///|
test "a sketch on a box face follows the face" {
  let text =
    $|{"format":"solidcraft/99","name":"t","units":"mm","params":[],"next_id":50,"features":[
    $|{"id":1,"name":"B1","type":"box","suppressed":false,"corner":[-10,4.5,0],"length":"25","width":"30","height":"30","operation":"new_body","body_names":["A"]},
    $|{"id":5,"name":"S5","type":"sketch","suppressed":false,"plane":{"type":"face","name":"F1:-x","at":[-10,19.5,15.0],"plane":{"origin":[-10.0,25.0,11.0],"x_dir":[0,1,0],"y_dir":[0,0,-1]},"anchor":{"author_path":[],"component":0,"coordinates":[25.0,-11.0],"path":[],"target":{"body":"A","certificate":{"kind":"box","axis":0,"high":false},"name":"F1:-x","origin_feature":1,"point":[-10,19.5,15.0]},"x_axis":[1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false}],"curves":[{"id":"c0","type":"circle","c":0,"r":2,"construction":false}]}},
    $|{"id":6,"name":"E6","type":"extrude","suppressed":false,"sketch":5,"profiles":{"type":"all"},"operation":"join","extent":{"convention":"total_distance","direction":"positive","distance":"2.5"}},
    $|{"id":7,"name":"E7","type":"extrude","suppressed":false,"sketch":5,"profiles":{"type":"all"},"operation":"new_body","body_names":["M"],"extent":{"convention":"total_distance","direction":"positive","distance":"1"}}]}
  let (volume, centre) = volume_and_centre(text, "A")
  assert_true((volume - 22531.415926535898).abs() < 1.0e-6)
  assert_true(
    lies_at(centre, 2.4808281471844897, 19.507668741126203, 14.994422733726397),
  )
}

///|
test "a sketch held by the name of a split face follows it" {
  let text =
    $|{"format":"solidcraft/99","name":"t","units":"mm","params":[],"next_id":50,"features":[
    $|{"id":1,"name":"B1","type":"box","suppressed":false,"corner":[4.5,0,-10],"length":"42","width":"20","height":"47","operation":"new_body","body_names":["A"]},
    $|{"id":2,"name":"B2","type":"box","suppressed":false,"corner":[12.5,-5,29],"length":"4","width":"80","height":"40","operation":"cut"},
    $|{"id":5,"name":"S5","type":"sketch","suppressed":false,"plane":{"type":"face","name":"F1:+z#[F1:-x,F2:-x]","at":[7.5,10.0,32],"plane":{"origin":[7.5,10.0,32.0],"x_dir":[0.6,0.8,0.0],"y_dir":[-0.8,0.6,0.0]},"anchor":{"author_path":[],"component":0,"coordinates":[7.5,10.0],"path":[],"target":{"body":"A","certificate":{"kind":"lineage"},"name":"F1:+z","origin_feature":1,"point":[7.5,10.0,32]},"x_axis":[0.6,0.8]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false}],"curves":[{"id":"c0","type":"circle","c":0,"r":2,"construction":false}]}},
    $|{"id":6,"name":"E6","type":"extrude","suppressed":false,"sketch":5,"profiles":{"type":"all"},"operation":"join","extent":{"convention":"total_distance","direction":"positive","distance":"2.5"}}]}
  let (volume, centre) = volume_and_centre(text, "A")
  assert_true((volume - 38871.415926535905).abs() < 1.0e-6)
  assert_true(
    lies_at(centre, 25.666562322674075, 10.000000000000002, 13.198944441839904),
  )
}

///|
fn lies_at(p : @values.Vec3, x : Double, y : Double, z : Double) -> Bool {
  (p.x - x).abs() < 1.0e-6 &&
  (p.y - y).abs() < 1.0e-6 &&
  (p.z - z).abs() < 1.0e-6
}
