///|
/// The older kernel counts whole degrees when it divides a turn into arcs (`turned_arcs`), which shows once a
/// net is fitted again. SolidCraft 0.70.0's areas, of sheets revolved by 90.99, 270.99 and 181 degrees and
/// swept round bends of 90.95 and 91.2.
test "a turn is divided by its whole degrees" {
  let rows = [
    (
      (
        #|{"format":"solidcraft/99","name":"w058-axis","units":"mm","next_id":4,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":20,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"pts":[1,2,3,4,5,6]},{"id":"c2","construction":false,"type":"line","a":7,"b":1},{"id":"c3","construction":false,"type":"line","a":6,"b":8}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[10.9,-0.45]},{"fixed":false,"id":"p2","pos":[10.19,4.78]},{"fixed":false,"id":"p3","pos":[10.06,10.76]},{"fixed":false,"id":"p4","pos":[12.19,14.71]},{"fixed":false,"id":"p5","pos":[12.66,20.97]},{"fixed":false,"id":"p6","pos":[10.89,25.59]},{"fixed":false,"id":"p7","pos":[0,-0.45]},{"fixed":false,"id":"p8","pos":[0,25.59]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_revolve","sketch":1,"curves":["c1"],"axis":{"type":"sketch_axis","axis":"y"},"angle":"90.99","faced":true,"whole_curves":true,"body_names":["A"],"id":2,"suppressed":false,"name":"S2"},{"type":"surface_rebuild","body":"A","faces":[[10.18962270789924,0.0,4.779605520197131]],"degree":{"u":1,"v":2},"spans":{"u":24,"v":2},"tolerance":"1","continuity":"g0","id":3,"suppressed":false,"name":"S3"}]}
      ),
      478.776219012,
    ),
    (
      (
        #|{"format":"solidcraft/99","name":"w058-axis","units":"mm","next_id":4,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":20,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"pts":[1,2,3,4,5,6]},{"id":"c2","construction":false,"type":"line","a":7,"b":1},{"id":"c3","construction":false,"type":"line","a":6,"b":8}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[10.9,-0.45]},{"fixed":false,"id":"p2","pos":[10.19,4.78]},{"fixed":false,"id":"p3","pos":[10.06,10.76]},{"fixed":false,"id":"p4","pos":[12.19,14.71]},{"fixed":false,"id":"p5","pos":[12.66,20.97]},{"fixed":false,"id":"p6","pos":[10.89,25.59]},{"fixed":false,"id":"p7","pos":[0,-0.45]},{"fixed":false,"id":"p8","pos":[0,25.59]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_revolve","sketch":1,"curves":["c1"],"axis":{"type":"sketch_axis","axis":"y"},"angle":"270.99","faced":true,"whole_curves":true,"body_names":["A"],"id":2,"suppressed":false,"name":"S2"},{"type":"surface_rebuild","body":"A","faces":[[10.18962270789924,0.0,4.779605520197131]],"degree":{"u":1,"v":2},"spans":{"u":24,"v":2},"tolerance":"1","continuity":"g0","id":3,"suppressed":false,"name":"S3"}]}
      ),
      1427.76767585,
    ),
    (
      (
        #|{"format":"solidcraft/99","name":"w058-axis","units":"mm","next_id":4,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":20,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"pts":[1,2,3,4,5,6]},{"id":"c2","construction":false,"type":"line","a":7,"b":1},{"id":"c3","construction":false,"type":"line","a":6,"b":8}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[10.9,-0.45]},{"fixed":false,"id":"p2","pos":[10.19,4.78]},{"fixed":false,"id":"p3","pos":[10.06,10.76]},{"fixed":false,"id":"p4","pos":[12.19,14.71]},{"fixed":false,"id":"p5","pos":[12.66,20.97]},{"fixed":false,"id":"p6","pos":[10.89,25.59]},{"fixed":false,"id":"p7","pos":[0,-0.45]},{"fixed":false,"id":"p8","pos":[0,25.59]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_revolve","sketch":1,"curves":["c1"],"axis":{"type":"sketch_axis","axis":"y"},"angle":"181","faced":true,"whole_curves":true,"body_names":["A"],"id":2,"suppressed":false,"name":"S2"},{"type":"surface_rebuild","body":"A","faces":[[10.18962270789924,0.0,4.779605520197131]],"degree":{"u":1,"v":2},"spans":{"u":24,"v":2},"tolerance":"1","continuity":"g0","id":3,"suppressed":false,"name":"S3"}]}
      ),
      952.85554916,
    ),
    (
      (
        #|{"format":"solidcraft/99","name":"e085-swept","units":"mm","next_id":6,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":6,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"periodic":true,"pts":[1,2,3,4,5,1]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[3.435,0.0]},{"fixed":false,"id":"p2","pos":[1.265,3.308]},{"fixed":false,"id":"p3","pos":[-3.326,2.1]},{"fixed":false,"id":"p4","pos":[-3.641,-2.676]},{"fixed":false,"id":"p5","pos":[1.184,-4.689]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":4,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"arc","c":1,"a":2,"b":3}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[21.955,0.0]},{"fixed":false,"id":"p2","pos":[22.319011004516693,21.951982072216616]},{"fixed":false,"id":"p3","pos":[0.0,0.0]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"surface_sweep","sketch":1,"curves":["c1"],"stays_surface":true,"whole_curves":true,"path_sketch":2,"path":["c1"],"body_names":["A"],"id":3,"suppressed":false,"name":"S3"},{"id":4,"name":"S9","suppressed":false,"type":"surface_rebuild","body":"A","faces":[[2.5127596731905095,3.308,7.076396768740503]],"degree":{"u":3,"v":3},"spans":{"u":4,"v":4},"tolerance":"10","continuity":"g0"}]}
      ),
      899.555514849,
    ),
    (
      (
        #|{"format":"solidcraft/99","name":"e085-swept","units":"mm","next_id":6,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":6,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"periodic":true,"pts":[1,2,3,4,5,1]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[3.435,0.0]},{"fixed":false,"id":"p2","pos":[1.265,3.308]},{"fixed":false,"id":"p3","pos":[-3.326,2.1]},{"fixed":false,"id":"p4","pos":[-3.641,-2.676]},{"fixed":false,"id":"p5","pos":[1.184,-4.689]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":4,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"arc","c":1,"a":2,"b":3}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[21.955,0.0]},{"fixed":false,"id":"p2","pos":[22.414790826588575,21.95018481257308]},{"fixed":false,"id":"p3","pos":[0.0,0.0]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"surface_sweep","sketch":1,"curves":["c1"],"stays_surface":true,"whole_curves":true,"path_sketch":2,"path":["c1"],"body_names":["A"],"id":3,"suppressed":false,"name":"S3"},{"id":4,"name":"S9","suppressed":false,"type":"surface_rebuild","body":"A","faces":[[2.5127596731905095,3.308,7.076396768740503]],"degree":{"u":3,"v":3},"spans":{"u":4,"v":4},"tolerance":"10","continuity":"g0"}]}
      ),
      902.074422586,
    ),
  ]
  for r in rows {
    let model = Model::open(@utf8.encode(r.0))
    guard body_named(model, "A").shape.brep is Some(brep) else {
      fail("no body")
    }
    assert_true((@tess.measure(brep).area / r.1 - 1.0).abs() < 1.0e-9)
    assert_true(
      model
      .features()
      .iter()
      .all(f => !(f.outcome is (Failed(_) | NotCovered(_)))),
    )
  }
}
