// The names of a converted or recognised sheet's walls, for later steps that pick them: after the
// body's edge a wall runs along, where a rip or a roll is made; after a bend's ends where a panel ran
// on to a modelled bend's sharp; else after the face of the body before that the wall lies on. The
// names are those of SolidCraft 0.70.0.

///|
fn walls_named(text : String, app : Array[String]) -> Unit raise {
  let model = @build.Model::open(@utf8.encode(text))
  for f in model.features() {
    assert_true(f.reason() is None)
  }
  guard! model.own_bodies() is [body]
  let ours = body.shape.faces.map(f => f.name)
  for name in app {
    guard ours.search(name) is Some(_) else { fail("no face `\{name}`") }
  }
  assert_eq(ours.length(), app.length())
}

///|
test "walls named: a window beside an open top: the corners between two rips too" {
  let text =
    #|{"format":"solidcraft/99","name":"157400","units":"mm","next_id":90,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[
    #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"88","width":"52","height":"16","operation":"new_body","body_names":["P"]},
    #|{"id":2,"name":"S2","type":"box","suppressed":false,"corner":[12,12,-5],"length":"64","width":"28","height":"26","operation":"new_body","body_names":["C"]},
    #|{"id":3,"name":"S3","type":"combine","suppressed":false,"target":"P","tools":["C"],"keep_tools":false,"operation":"cut"},
    #|{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P","bends":[[0,26.0,0]],"skip":[[6.0,26.0,16]]}]}
  walls_named(text, [
    "F9:bottom:F1:+y", "F1:+y", "F9:side(F1:+y|F1:-x)#[F1:+y,F9:bottom:F1:+y,F9:side(F1:+y|F1:+z),F9:side(F1:+y|F1:-z)]",
    "F9:side(F1:+y|F1:-z)#[F1:+y,F9:bottom:F1:+y,F9:side(F1:+x|F1:+y),F9:side(F1:+y|F1:-x)]",
    "F9:side(F1:+x|F1:+y)#[F1:+y,F9:bottom:F1:+y,F9:side(F1:+y|F1:+z),F9:side(F1:+y|F1:-z)]",
    "F9:side(F1:+y|F1:+z)", "F9:bottom:F1:-x", "F1:-x", "F9:side(F1:-x|F1:-y)#[F1:-x,F9:bottom:F1:-x,F9:side(F1:+z|F1:-x)]",
    "F9:face:9", "F9:face:10", "F9:side(F1:+y|F1:-x)#[F1:-x,F9:bottom:F1:-x,F9:side(F1:+z|F1:-x)]",
    "F9:side(F1:+z|F1:-x)", "F9:bottom:F1:-z", "F1:-z", "F9:side(F1:-y|F1:-z)#[F1:-z,F9:bottom:F1:-z,F9:past0:F1:-z,F9:side(F1:+x|F1:-z)]",
    "F9:side(F1:+x|F1:-z)#[F1:-z,F9:bottom:F1:-z,F9:side(F1:+y|F1:-z),F9:side(F1:-y|F1:-z)]",
    "F9:side(F1:+y|F1:-z)#[F1:-z,F9:bottom:F1:-z,F9:past1:F1:-z,F9:side(F1:+x|F1:-z)]",
    "F9:past1:F1:-z", "F9:past0:F1:-z", "F9:side(F1:-z|F2:-y)#[F1:-z,F9:bottom:F1:-z,F9:side(F1:-z|F2:+x)]",
    "F9:side(F1:-z|F2:-y)#[F1:-z,F9:bottom:F1:-z,F9:side(F1:-z|F2:-x)]", "F9:side(F1:-z|F2:-x)#[F1:-z,F9:bottom:F1:-z,F9:side(F1:-z|F2:-y)]",
    "F9:side(F1:-z|F2:-x)#[F1:-z,F9:bottom:F1:-z,F9:side(F1:-z|F2:+y)]", "F9:side(F1:-z|F2:+y)#[F1:-z,F9:bottom:F1:-z,F9:side(F1:-z|F2:-x)]",
    "F9:side(F1:-z|F2:+y)#[F1:-z,F9:bottom:F1:-z,F9:side(F1:-z|F2:+x)]", "F9:side(F1:-z|F2:+x)#[F1:-z,F9:bottom:F1:-z,F9:side(F1:-z|F2:+y)]",
    "F9:side(F1:-z|F2:+x)#[F1:-z,F9:bottom:F1:-z,F9:side(F1:-z|F2:-y)]", "F9:bend.inner:F1:-z",
    "F9:bend.outer:F1:-z", "F9:bend.end0:F1:-z", "F9:bend.end1:F1:-z", "F9:bottom:F1:-y",
    "F1:-y", "F9:side(F1:+x|F1:-y)#[F1:-y,F9:bottom:F1:-y,F9:side(F1:+z|F1:-y),F9:side(F1:-y|F1:-z)]",
    "F9:side(F1:-y|F1:-z)#[F1:-y,F9:bottom:F1:-y,F9:side(F1:+x|F1:-y),F9:side(F1:-x|F1:-y)]",
    "F9:side(F1:-x|F1:-y)#[F1:-y,F9:bottom:F1:-y,F9:side(F1:+z|F1:-y),F9:side(F1:-y|F1:-z)]",
    "F9:side(F1:+z|F1:-y)", "F9:bottom:F1:+x", "F1:+x", "F9:side(F1:+x|F1:+y)#[F1:+x,F9:bottom:F1:+x,F9:side(F1:+x|F1:+z),F9:side(F1:+x|F1:-z)]",
    "F9:side(F1:+x|F1:-z)#[F1:+x,F9:bottom:F1:+x,F9:side(F1:+x|F1:+y),F9:side(F1:+x|F1:-y)]",
    "F9:side(F1:+x|F1:-y)#[F1:+x,F9:bottom:F1:+x,F9:side(F1:+x|F1:+z),F9:side(F1:+x|F1:-z)]",
    "F9:side(F1:+x|F1:+z)", "F9:bottom:F2:-x", "F2:-x", "F9:side(F1:-z|F2:-x)#[F2:-x,F9:bottom:F2:-x,F9:side(F2:+y|F2:-x),F9:side(F2:-x|F2:-y)]",
    "F9:side(F2:-x|F2:-y)#[F2:-x,F9:bottom:F2:-x,F9:side(F1:+z|F2:-x),F9:side(F1:-z|F2:-x)]",
    "F9:side(F1:+z|F2:-x)", "F9:side(F2:+y|F2:-x)#[F2:-x,F9:bottom:F2:-x,F9:side(F1:+z|F2:-x),F9:side(F1:-z|F2:-x)]",
    "F9:bottom:F2:-y", "F2:-y", "F9:side(F1:-z|F2:-y)#[F2:-y,F9:bottom:F2:-y,F9:side(F2:+x|F2:-y),F9:side(F2:-x|F2:-y)]",
    "F9:side(F2:+x|F2:-y)#[F2:-y,F9:bottom:F2:-y,F9:side(F1:+z|F2:-y),F9:side(F1:-z|F2:-y)]",
    "F9:side(F1:+z|F2:-y)", "F9:side(F2:-x|F2:-y)#[F2:-y,F9:bottom:F2:-y,F9:side(F1:+z|F2:-y),F9:side(F1:-z|F2:-y)]",
    "F9:bottom:F2:+x", "F2:+x", "F9:side(F1:-z|F2:+x)#[F2:+x,F9:bottom:F2:+x,F9:side(F2:+x|F2:+y),F9:side(F2:+x|F2:-y)]",
    "F9:side(F2:+x|F2:+y)#[F2:+x,F9:bottom:F2:+x,F9:side(F1:+z|F2:+x),F9:side(F1:-z|F2:+x)]",
    "F9:side(F1:+z|F2:+x)", "F9:side(F2:+x|F2:-y)#[F2:+x,F9:bottom:F2:+x,F9:side(F1:+z|F2:+x),F9:side(F1:-z|F2:+x)]",
    "F9:bottom:F2:+y", "F2:+y", "F9:side(F1:-z|F2:+y)#[F2:+y,F9:bottom:F2:+y,F9:side(F2:+x|F2:+y),F9:side(F2:+y|F2:-x)]",
    "F9:side(F2:+y|F2:-x)#[F2:+y,F9:bottom:F2:+y,F9:side(F1:+z|F2:+y),F9:side(F1:-z|F2:+y)]",
    "F9:side(F1:+z|F2:+y)", "F9:side(F2:+x|F2:+y)#[F2:+y,F9:bottom:F2:+y,F9:side(F1:+z|F2:+y),F9:side(F1:-z|F2:+y)]",
  ])
}

///|
test "walls named: a bend modelled with its radius, and a roll" {
  let text =
    #|{"format":"solidcraft/99","name":"157713","units":"mm","next_id":40,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.33","gap":"Thickness","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[
    #|{"id":1,"name":"K1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"points":[{"id":"p0","pos":[0.0,0.0],"fixed":false},{"id":"p1","pos":[37.54756852693119,0.0],"fixed":false},{"id":"p2","pos":[37.54756852693119,18.0],"fixed":false},{"id":"p3","pos":[55.54756852693119,18.0],"fixed":false},{"id":"p4","pos":[55.54756852693119,54.516989080216774],"fixed":false},{"id":"p5","pos":[59.54756852693119,54.516989080216774],"fixed":false},{"id":"p6","pos":[57.54756852693119,57.98109069535453],"fixed":false},{"id":"p7","pos":[109.0905257501356,87.73943092300095],"fixed":false},{"id":"p8","pos":[110.0905257501356,86.00738011543207],"fixed":false},{"id":"p9","pos":[0.0,-2.0],"fixed":false},{"id":"p10","pos":[37.54756852693119,-2.0],"fixed":false},{"id":"p11","pos":[57.54756852693119,18.0],"fixed":false},{"id":"p12","pos":[57.54756852693119,54.516989080216774],"fixed":false},{"id":"p13","pos":[58.54756852693119,56.24903988778565],"fixed":false}],"curves":[{"id":"l0","construction":false,"type":"line","a":0,"b":1},{"id":"r1","construction":false,"type":"arc","c":2,"a":1,"b":3},{"id":"l2","construction":false,"type":"line","a":3,"b":4},{"id":"r3","construction":false,"type":"arc","c":5,"a":6,"b":4},{"id":"l4","construction":false,"type":"line","a":6,"b":7},{"id":"l5","construction":false,"type":"line","a":7,"b":8},{"id":"l6","construction":false,"type":"line","a":9,"b":10},{"id":"r7","construction":false,"type":"arc","c":2,"a":10,"b":11},{"id":"l8","construction":false,"type":"line","a":11,"b":12},{"id":"r9","construction":false,"type":"arc","c":5,"a":13,"b":12},{"id":"l10","construction":false,"type":"line","a":13,"b":8},{"id":"l11","construction":false,"type":"line","a":9,"b":0}]}},
    #|{"id":2,"name":"E2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"all"},"extent":{"type":"distance","distance":"45"},"operation":"new_body","body_names":["P"]},
    #|{"id":9,"name":"S9","type":"sheet_recognize","suppressed":false,"body":"P"}]}
  walls_named(text, [
    "F9:bottom:F2:side:l6", "F2:side:l6", "F9:side(F2:side:l6|F2:top)", "F9:side(F2:side:l6|F2:start)",
    "F9:side(F2:side:l11|F2:side:l6)", "F9:bottom:F2:side:r7", "F2:side:r7", "F9:side(F2:side:r7|F2:top)",
    "F9:side(F2:side:r7|F2:start)", "F9:bottom:F2:side:l8", "F2:side:l8", "F2:start",
    "F2:top", "F9:bottom:F2:side:l10", "F2:side:l10", "F9:end1:F2:side:l10", "F9:end0:F2:side:l10",
    "F9:side(F2:side:l10|F2:side:l5)", "F9:bend.outer:F2:side:l10", "F9:bend.inner:F2:side:l10",
    "F9:bend.end0:F2:side:l10", "F9:bend.end1:F2:side:l10",
  ])
}

///|
test "walls named: the two halves of a round hole" {
  let text =
    #|{"format":"solidcraft/95","name":"n","units":"mm","next_id":60,"params":[],"features":[
    #|{"id":1,"name":"Box1","type":"box","suppressed":false,"corner":[0,0,0],"length":"90","width":"50","height":"2.5","operation":"new_body","body_names":["P"]},
    #|{"id":3,"name":"H3","type":"hole","suppressed":false,"position":[27.0,25.0,2.5],"direction":[0,0,-1],"diameter":"5","hole":{"type":"countersink","cs_diameter":"8.0","cs_angle":"90 deg"}},
    #|{"id":9,"name":"E9","type":"sheet_convert","suppressed":false,"body":"P","face":[27.0,25.0,2.5],"face_names":["F1:+z"],"body_names":["P"]}]}
  walls_named(text, [
    "F9:bottom:F1:+z", "F1:+z", "F9:side(F1:+y|F1:+z)", "F9:side(F1:+x|F1:+z)", "F9:side(F1:+z|F1:-y)",
    "F9:side(F1:+z|F1:-x)", "F9:side(F1:+z|F3:csink:side:0)#1", "F9:side(F1:+z|F3:csink:side:0)#2",
  ])
}

///|
test "walls named: a hem on an edge of the converted body" {
  let text =
    #|{"format":"solidcraft/99","name":"bracket","units":"mm","next_id":90,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"1 mm","bend_radius":"3 mm","k_factor":"0.44","gap":"0.2 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 2.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[
    #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[5,0],"fixed":false},{"id":"q1","pos":[89,0],"fixed":false},{"id":"q2","pos":[89,1],"fixed":false},{"id":"q3","pos":[5,1],"fixed":false},{"id":"q4","pos":[1,5],"fixed":false},{"id":"q5","pos":[1,37],"fixed":false},{"id":"q6","pos":[0,37],"fixed":false},{"id":"q7","pos":[0,5],"fixed":false},{"id":"q8","pos":[5,5],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":4,"b":5,"construction":false},{"id":"l4","type":"line","a":5,"b":6,"construction":false},{"id":"l5","type":"line","a":6,"b":7,"construction":false},{"id":"a0","type":"arc","c":8,"a":4,"b":3,"construction":false},{"id":"a1","type":"arc","c":8,"a":7,"b":0,"construction":false}]}},
    #|{"id":2,"name":"S2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"drawn_material"},"extent":{"convention":"total_distance","direction":"positive","distance":"45"},"operation":"new_body","body_names":["P"]},
    #|{"id":9,"name":"S9","type":"sheet_recognize","suppressed":false,"body":"P","face":[86,22.5,0]},
    #|{"id":20,"name":"S20","type":"sheet_hem","suppressed":false,"edges":[[89,22.5,0]],"length":"7"}]}
  walls_named(text, [
    "F9:bottom:F2:side:l5", "F2:side:l5", "F2:top", "F2:start", "F9:side(F2:side:l4|F2:side:l5)",
    "F9:bottom:F2:side:l0", "F2:side:l0", "F9:end0:F2:side:l0", "F9:end1:F2:side:l0",
    "F20:bottom", "F20:top", "F20:end0", "F20:far", "F20:end1", "F9:bend.inner:F2:side:l0",
    "F9:bend.outer:F2:side:l0", "F9:bend.end0:F2:side:l0", "F9:bend.end1:F2:side:l0",
    "F20:bend.inner", "F20:bend.outer", "F20:bend.end0", "F20:bend.end1",
  ])
}
