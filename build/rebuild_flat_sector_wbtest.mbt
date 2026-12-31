///|
/// SolidCraft 0.70.0's areas: of the first two whole sheets as it builds them, and of the third's
/// curved wall alone, since it refuses the sheet.
test "a flat sector follows a rebuilt wall, and the step says SolidCraft may refuse" {
  let area = (text : String) => {
    let model = Model::open(@utf8.encode(text))
    let said = model
      .features()
      .iter()
      .any(f => {
        f.notes.any(n => n.contains("SolidCraft may refuse this rebuild"))
      })
    guard body_named(model, "A").shape.brep is Some(brep) else {
      fail("no body")
    }
    (@tess.measure(brep).area, said)
  }
  let (size, said) = area(
    (
      #|{"format":"solidcraft/99","name":"w074-axis","units":"mm","next_id":4,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":20,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"pts":[1,2,3,4,5]},{"id":"c2","construction":false,"type":"line","a":6,"b":1},{"id":"c3","construction":false,"type":"line","a":5,"b":7}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[7.0,19.55]},{"fixed":false,"id":"p2","pos":[7.81,14.4]},{"fixed":false,"id":"p3","pos":[8.68,9.21]},{"fixed":false,"id":"p4","pos":[10.96,4.37]},{"fixed":false,"id":"p5","pos":[7.72,0.77]},{"fixed":false,"id":"p6","pos":[0,19.55]},{"fixed":false,"id":"p7","pos":[0,0.77]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_revolve","sketch":1,"curves":["c1","c2","c3"],"axis":{"type":"sketch_axis","axis":"y"},"angle":"359.9","faced":true,"whole_curves":true,"body_names":["A"],"id":2,"suppressed":false,"name":"S2"},{"type":"surface_rebuild","body":"A","faces":[[7.805681841305904,14.397637314181086,0.0]],"degree":{"u":2,"v":3},"spans":{"u":8,"v":5},"tolerance":"5","continuity":"g0","id":3,"suppressed":false,"name":"S3"}]}
    ),
  )
  assert_true((size - 1494.01125539).abs() < 1.0e-7)
  assert_true(said)
  let (size, said) = area(
    (
      #|{"format":"solidcraft/99","name":"r148-rsheet","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":7,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"pts":[1,2,3,4]},{"id":"c2","construction":false,"type":"line","a":4,"b":5},{"id":"c3","construction":false,"type":"line","a":6,"b":1}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[-7.81,0.0]},{"fixed":false,"id":"p2","pos":[-6.16,6.67]},{"fixed":false,"id":"p3","pos":[-6.13,13.33]},{"fixed":false,"id":"p4","pos":[-8.55,20.0]},{"fixed":false,"id":"p5","pos":[0.0,20.0]},{"fixed":false,"id":"p6","pos":[0.0,0.0]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_revolve","sketch":1,"curves":["c1","c2","c3"],"axis":{"type":"sketch_axis","axis":"y"},"angle":"270","body_names":["A"],"whole_curves":true,"faced":true,"id":2,"suppressed":false,"name":"S2"},{"type":"reverse_normal","body":"A","faces":[],"id":3,"suppressed":false,"name":"S3"},{"type":"surface_rebuild","body":"A","faces":[[4.355777772,4.355777772,6.67]],"degree":{"u":3,"v":1},"spans":{"u":3,"v":11},"tolerance":"5","id":4,"suppressed":false,"name":"S4"}]}
    ),
  )
  assert_true((size - 969.771092452).abs() < 1.0e-7)
  assert_true(said)
  let (size, said) = area(
    (
      #|{"format":"solidcraft/99","name":"r014-rsheet","units":"mm","next_id":4,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":9,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"line","a":3,"b":4},{"id":"c3","construction":false,"type":"spline","degree":3,"pts":[4,5,6,7,8,1]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[11.34,0.0]},{"fixed":false,"id":"p2","pos":[0.0,0.0]},{"fixed":false,"id":"p3","pos":[0.0,20.0]},{"fixed":false,"id":"p4","pos":[7.4,20.0]},{"fixed":false,"id":"p5","pos":[6.19,16.0]},{"fixed":false,"id":"p6","pos":[9.26,12.0]},{"fixed":false,"id":"p7","pos":[10.46,8.0]},{"fixed":false,"id":"p8","pos":[6.56,4.0]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_revolve","sketch":1,"curves":["c1","c2","c3"],"axis":{"type":"sketch_axis","axis":"y"},"angle":"200","body_names":["A"],"whole_curves":true,"faced":true,"id":2,"suppressed":false,"name":"S2"},{"type":"surface_rebuild","body":"A","faces":[[-1.139132045,-6.46033886,4.0]],"degree":{"u":3,"v":1},"spans":{"u":1,"v":3},"tolerance":"5","continuity":"g0","id":3,"suppressed":false,"name":"S3"}]}
    ),
  )
  assert_true(said)
  let (wall, alone) = area(
    (
      #|{"format":"solidcraft/99","name":"r014-rsheet","units":"mm","next_id":4,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":9,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"line","a":3,"b":4},{"id":"c3","construction":false,"type":"spline","degree":3,"pts":[4,5,6,7,8,1]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[11.34,0.0]},{"fixed":false,"id":"p2","pos":[0.0,0.0]},{"fixed":false,"id":"p3","pos":[0.0,20.0]},{"fixed":false,"id":"p4","pos":[7.4,20.0]},{"fixed":false,"id":"p5","pos":[6.19,16.0]},{"fixed":false,"id":"p6","pos":[9.26,12.0]},{"fixed":false,"id":"p7","pos":[10.46,8.0]},{"fixed":false,"id":"p8","pos":[6.56,4.0]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"surface_revolve","sketch":1,"curves":["c3"],"axis":{"type":"sketch_axis","axis":"y"},"angle":"200","body_names":["A"],"whole_curves":true,"faced":true,"id":2,"suppressed":false,"name":"S2"},{"type":"surface_rebuild","body":"A","faces":[[-1.139132045,-6.46033886,4.0]],"degree":{"u":3,"v":1},"spans":{"u":1,"v":3},"tolerance":"5","continuity":"g0","id":3,"suppressed":false,"name":"S3"}]}
    ),
  )
  assert_true((wall - 645.981552651).abs() < 1.0e-8)
  assert_false(alone)
  assert_true(size > wall)
}
