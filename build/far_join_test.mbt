// Joins of what doesn't touch. New in this port: each design was given to SolidCraft 0.70.0, and the
// volumes, areas and counts here are its answers.

///|
/// The design's bodies have these names, volumes and areas, and numbers of faces, edges and
/// vertices.
fn joins_to(
  text : String,
  bodies : Array[(String, Double, Double, (Int32, Int32, Int32))],
) -> Unit raise {
  let model = @build.Model::open(@utf8.encode(text))
  for i, f in model.features() {
    if !(f.outcome is Sketch(..)) {
      made(model, i)
    }
  }
  let shown = model.bodies()
  assert_eq(shown.map(b => b.name), bodies.map(b => b.0))
  for i, b in shown {
    guard b.brep is Some(brep) else { fail("no record of \{b.name}") }
    let m = @tess.measure(brep)
    let (_, volume, area, counts) = bodies[i]
    let near = (a : Double, b : Double) => (a - b).abs() <= 1.0e-9 * b
    if !(near(m.volume, volume) && near(m.area, area)) {
      fail("\{b.name}: \{m.volume} \{m.area}")
    }
    assert_eq(
      (brep.faces.length(), brep.edges.length(), brep.vertices.length()),
      counts,
    )
  }
}

///|
test "a join takes in a far corner whose faces hold no middle of their surfaces" {
  joins_to(
    (
      #|{"format":"solidcraft/99","name":"tm-048-Ljc","units":"mm","next_id":8,"params":[],"features":[{"type":"box","length":"140","width":"130","height":"90","corner":[-70,-65,0],"operation":"new_body","id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0.0,0.0,30.0],"x_dir":[0.9396926207859084,0,-0.3420201433256687],"y_dir":[0.1372684320447998,0.915926499053467,0.37714191744702874]}},"sketch":{"constraints":[],"counters":{},"curves":[{"construction":false,"id":"c0","type":"line","a":1,"b":2},{"construction":false,"id":"c1","type":"line","a":2,"b":3},{"construction":false,"id":"c2","type":"line","a":3,"b":4},{"construction":false,"id":"c3","type":"line","a":4,"b":1}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[-150.0,-150.0]},{"fixed":false,"id":"p2","pos":[150.0,-150.0]},{"fixed":false,"id":"p3","pos":[150.0,150.0]},{"fixed":false,"id":"p4","pos":[-150.0,150.0]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"extrude","sketch":2,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"positive","distance":"80"},"id":3,"suppressed":false,"name":"S3"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0.0,0.0,2.0],"x_dir":[1.0,0.0,0.0],"y_dir":[0.0,1.0,0.0]}},"sketch":{"constraints":[],"counters":{},"curves":[{"construction":false,"id":"c0","type":"line","a":1,"b":2},{"construction":false,"id":"c1","type":"line","a":2,"b":3},{"construction":false,"id":"c2","type":"line","a":3,"b":4},{"construction":false,"id":"c3","type":"line","a":4,"b":5},{"construction":false,"id":"c4","type":"line","a":5,"b":6},{"construction":false,"id":"c5","type":"line","a":6,"b":1}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[-30.0,-22.0]},{"fixed":false,"id":"p2","pos":[30.0,-22.0]},{"fixed":false,"id":"p3","pos":[25.0,0.0]},{"fixed":false,"id":"p4","pos":[-6.0,0.0]},{"fixed":false,"id":"p5","pos":[-6.0,24.0]},{"fixed":false,"id":"p6","pos":[-30.0,24.0]}]},"id":4,"suppressed":false,"name":"S4"},{"type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"join","extent":{"convention":"total_distance","direction":"positive","distance":"75"},"id":5,"suppressed":false,"name":"S5"}]}
    ),
    [("Body1", 660085.477929, 66920.5196765, (17, 36, 24))],
  )
}

///|
test "a wedge cut off a block joins a boss that comes out beside it" {
  joins_to(
    (
      #|{"format":"solidcraft/99","name":"r25","units":"mm","params":[],"features":[{"id":1,"name":"S1","type":"box","suppressed":false,"corner":["0","0","0"],"length":"57","width":"55","height":"45","operation":"new_body"},{"id":2,"name":"S2","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[20.83720760397558,0,46.883717108945056],"x_dir":[0.9138115486202572,0,-0.4061384660534476],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[-100,-100],"fixed":false},{"id":"q1","pos":[100,-100],"fixed":false},{"id":"q2","pos":[100,100],"fixed":false},{"id":"q3","pos":[-100,100],"fixed":false}],"curves":[{"id":"c0","type":"line","a":0,"b":1,"construction":false},{"id":"c1","type":"line","a":1,"b":2,"construction":false},{"id":"c2","type":"line","a":2,"b":3,"construction":false},{"id":"c3","type":"line","a":3,"b":0,"construction":false}]}},{"id":3,"name":"S3","type":"extrude","suppressed":false,"sketch":2,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"positive","distance":"2"}},{"id":4,"name":"S4","type":"box","suppressed":false,"corner":["19","32","28"],"length":"12","width":"13","height":"16","operation":"join"}],"next_id":9}
    ),
    [("Body1", 137567.492161, 19399.0547221, (16, 33, 22))],
  )
}

///|
test "a corner whose faces hold a middle stays a body of its own" {
  joins_to(
    (
      #|{"format":"solidcraft/99","name":"r1","units":"mm","params":[],"features":[{"id":1,"name":"S1","type":"box","suppressed":false,"corner":["0","0","0"],"length":"58","width":"41","height":"34","operation":"new_body"},{"id":2,"name":"S2","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[15.584591077062921,0,34.09129298107514],"x_dir":[0.9094744755858001,0,-0.4157597602677943],"y_dir":[0,0.9999999999999998,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[-151,-151],"fixed":false},{"id":"q1","pos":[151,-151],"fixed":false},{"id":"q2","pos":[151,151],"fixed":false},{"id":"q3","pos":[-151,151],"fixed":false}],"curves":[{"id":"c0","type":"line","a":0,"b":1,"construction":false},{"id":"c1","type":"line","a":1,"b":2,"construction":false},{"id":"c2","type":"line","a":2,"b":3,"construction":false},{"id":"c3","type":"line","a":3,"b":0,"construction":false}]}},{"id":3,"name":"S3","type":"extrude","suppressed":false,"sketch":2,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"positive","distance":"3"}},{"id":4,"name":"S4","type":"box","suppressed":false,"corner":["39","26","12"],"length":"11","width":"6","height":"7","operation":"join"}],"next_id":9}
    ),
    [
      ("Body1", 64153.2608906, 10058.2450022, (11, 24, 16)),
      ("Body1 (1)", 11480.0, 4228.8342752, (5, 9, 6)),
    ],
  )
}

///|
test "a body in two pieces is rounded piece by piece" {
  joins_to(
    (
      #|{"format":"solidcraft/99","name":"tm-115-njf","units":"mm","next_id":8,"params":[],"features":[{"type":"box","length":"140","width":"130","height":"90","corner":[-70,-65,0],"operation":"new_body","id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0.0,0.0,30.0],"x_dir":[0.9396926207859084,0,-0.3420201433256687],"y_dir":[-0.11068304606838052,0.9461886483394655,-0.3040991697893312]}},"sketch":{"constraints":[],"counters":{},"curves":[{"construction":false,"id":"c0","type":"line","a":1,"b":2},{"construction":false,"id":"c1","type":"line","a":2,"b":3},{"construction":false,"id":"c2","type":"line","a":3,"b":4},{"construction":false,"id":"c3","type":"line","a":4,"b":1}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[-150.0,-150.0]},{"fixed":false,"id":"p2","pos":[150.0,-150.0]},{"fixed":false,"id":"p3","pos":[150.0,150.0]},{"fixed":false,"id":"p4","pos":[-150.0,150.0]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"extrude","sketch":2,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"positive","distance":"80"},"id":3,"suppressed":false,"name":"S3"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0.0,0.0,2.0],"x_dir":[1.0,0.0,0.0],"y_dir":[0.0,1.0,0.0]}},"sketch":{"constraints":[],"counters":{},"curves":[{"construction":false,"id":"c0","type":"line","a":1,"b":2},{"construction":false,"id":"c1","type":"arc","c":3,"a":4,"b":2},{"construction":false,"id":"c2","type":"line","a":4,"b":5},{"construction":false,"id":"c3","type":"line","a":5,"b":6},{"construction":false,"id":"c4","type":"line","a":6,"b":7},{"construction":false,"id":"c5","type":"line","a":7,"b":1}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[-30.0,-20.0]},{"fixed":false,"id":"p2","pos":[-7.416198487095663,-20.0]},{"fixed":false,"id":"p3","pos":[0.0,-17.0]},{"fixed":false,"id":"p4","pos":[7.416198487095663,-20.0]},{"fixed":false,"id":"p5","pos":[30.0,-20.0]},{"fixed":false,"id":"p6","pos":[30.0,20.0]},{"fixed":false,"id":"p7","pos":[-30.0,20.0]}]},"id":4,"suppressed":false,"name":"S4"},{"type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"join","extent":{"convention":"total_distance","direction":"positive","distance":"75"},"id":5,"suppressed":false,"name":"S5"},{"type":"fillet","edges":[[-30,20,34.63970234266203],[30,-20,27.360297657337973]],"radius":"5","overflow":"keep_edges","id":6,"suppressed":false,"name":"S6"}]}
    ),
    [("Body1", 669846.913855, 66541.1097519, (19, 42, 28))],
  )
}
