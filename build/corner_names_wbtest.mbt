// Names of the small walls at a path's corner between a line and a spline: which ones SolidCraft 0.70.0 calls after
// a curve, and the numbers of the others.

///|
fn names_at_corner(text : String) -> Array[(String, Double)] raise {
  let model = Model::open(@utf8.encode(text))
  let shape = body_named(model, "A").shape
  guard shape.brep is Some(brep) else { fail("no body") }
  shape.faces.mapi((i, f) => {
    (f.name, @tess.face_area(brep, i) catch { _ => 0.0 })
  })
}

///|
const HALF_ROUND : String =
  #|{"format":"solidcraft/99","name":"solid-drop-3","units":"mm","next_id":4,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":6,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"arc","c":1,"a":2,"b":3},{"id":"c2","construction":false,"type":"line","a":3,"b":4},{"id":"c3","construction":false,"type":"line","a":4,"b":5},{"id":"c4","construction":false,"type":"line","a":5,"b":2}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[0.0,-3.0]},{"fixed":false,"id":"p3","pos":[0.0,3.0]},{"fixed":false,"id":"p4","pos":[-4.0,3.0]},{"fixed":false,"id":"p5","pos":[-4.0,-3.0]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"spline","degree":3,"pts":[2,3,4]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[0.0,5.0]},{"fixed":false,"id":"p3","pos":[1.0,9.0]},{"fixed":false,"id":"p4","pos":[4.0,12.0]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"sweep","sketch":1,"profiles":{"type":"all"},"path_sketch":2,"path":["c1","c2"],"operation":"new_body","body_names":["A"],"id":3,"suppressed":false,"name":"S3"}]}

///|
/// The same with a line 0.8 mm longer.
const HALF_ROUND_LONGER : String =
  #|{"format":"solidcraft/99","name":"solid-drop-3","units":"mm","next_id":4,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":6,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"arc","c":1,"a":2,"b":3},{"id":"c2","construction":false,"type":"line","a":3,"b":4},{"id":"c3","construction":false,"type":"line","a":4,"b":5},{"id":"c4","construction":false,"type":"line","a":5,"b":2}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[0.0,-3.0]},{"fixed":false,"id":"p3","pos":[0.0,3.0]},{"fixed":false,"id":"p4","pos":[-4.0,3.0]},{"fixed":false,"id":"p5","pos":[-4.0,-3.0]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"spline","degree":3,"pts":[2,3,4]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[0.0,5.8]},{"fixed":false,"id":"p3","pos":[1.0,9.8]},{"fixed":false,"id":"p4","pos":[4.0,12.8]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"sweep","sketch":1,"profiles":{"type":"all"},"path_sketch":2,"path":["c1","c2"],"operation":"new_body","body_names":["A"],"id":3,"suppressed":false,"name":"S3"}]}

///|
/// Its walls with nothing but a number have numbers SolidCraft gives no face, and keep them when a size changes.
test "numbers of the walls at a corner" {
  let numbered = (text : String) => {
    names_at_corner(text).filter(n => n.0.contains(":face:"))
  }
  let (was, now) = (numbered(HALF_ROUND), numbered(HALF_ROUND_LONGER))
  assert_eq(was.length(), 2)
  assert_eq(now.length(), 2)
  for i, w in was {
    assert_true(w.0.has_prefix("F3:face:1000"))
    assert_eq(now[i].0, w.0)
    assert_true((now[i].1 - w.1).abs() < 1.0e-6)
  }
}

///|
/// SolidCraft's own number, `F3:face:8`, which no face has here: the picked point finds the edge. Where the path has
/// been changed since, the point lies on none and the step stops.
test "a number of SolidCraft's at a corner" {
  let last = (text : String) => {
    let model = Model::open(@utf8.encode(text))
    model.features().last().unwrap().outcome
  }
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"solid-drop-3","units":"mm","next_id":9,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":6,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"arc","c":1,"a":2,"b":3},{"id":"c2","construction":false,"type":"line","a":3,"b":4},{"id":"c3","construction":false,"type":"line","a":4,"b":5},{"id":"c4","construction":false,"type":"line","a":5,"b":2}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[0.0,-3.0]},{"fixed":false,"id":"p3","pos":[0.0,3.0]},{"fixed":false,"id":"p4","pos":[-4.0,3.0]},{"fixed":false,"id":"p5","pos":[-4.0,-3.0]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"spline","degree":3,"pts":[2,3,4]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[0.0,5.0]},{"fixed":false,"id":"p3","pos":[1.0,9.0]},{"fixed":false,"id":"p4","pos":[4.0,12.0]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"sweep","sketch":1,"profiles":{"type":"all"},"path_sketch":2,"path":["c1","c2"],"operation":"new_body","body_names":["A"],"id":3,"suppressed":false,"name":"S3"},{"type":"fillet","edges":[[-4,-2.6645352591003757e-15,5.2465134548247825]],"edge_names":["F3:face:8|F3:side:c3#[F3:start]"],"radius":"0.1","overflow":"keep_edges","turn":"auto","id":4,"suppressed":false,"name":"S4"}]}
      ),
    ),
  )
  guard body_named(model, "A").shape.brep is Some(brep) else { fail("no body") }
  // SolidCraft 0.70.0's volume with the round
  assert_true((@tess.measure(brep).volume / 539.199513735 - 1.0).abs() < 1.0e-9)
  guard last(
      (
        #|{"format":"solidcraft/99","name":"solid-drop-3","units":"mm","next_id":9,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":6,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"arc","c":1,"a":2,"b":3},{"id":"c2","construction":false,"type":"line","a":3,"b":4},{"id":"c3","construction":false,"type":"line","a":4,"b":5},{"id":"c4","construction":false,"type":"line","a":5,"b":2}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[0.0,-3.0]},{"fixed":false,"id":"p3","pos":[0.0,3.0]},{"fixed":false,"id":"p4","pos":[-4.0,3.0]},{"fixed":false,"id":"p5","pos":[-4.0,-3.0]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"spline","degree":3,"pts":[2,3,4]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[0.0,5.8]},{"fixed":false,"id":"p3","pos":[1.0,9.8]},{"fixed":false,"id":"p4","pos":[4.0,12.8]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"sweep","sketch":1,"profiles":{"type":"all"},"path_sketch":2,"path":["c1","c2"],"operation":"new_body","body_names":["A"],"id":3,"suppressed":false,"name":"S3"},{"type":"fillet","edges":[[-4,-2.6645352591003757e-15,5.2465134548247825]],"edge_names":["F3:face:8|F3:side:c3#[F3:start]"],"radius":"0.1","overflow":"keep_edges","turn":"auto","id":4,"suppressed":false,"name":"S4"}]}
      ),
    )
    is NotCovered(why) else {
    fail("another edge")
  }
  assert_true(why.contains("again"))
}

///|
/// The wall that carries two lines on to the corner is called after the one the middle of both lies on, here the
/// second, though the first is drawn first.
test "the wall that carries several curves on to a corner" {
  let small = names_at_corner(
    (
      #|{"format":"solidcraft/99","name":"sheet-ll-3","units":"mm","next_id":4,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":4,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"line","a":2,"b":3}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[4.0,0.0]},{"fixed":false,"id":"p2","pos":[1.0,0.0]},{"fixed":false,"id":"p3","pos":[-3.0,0.0]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"spline","degree":3,"pts":[2,3,4]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[0.0,5.0]},{"fixed":false,"id":"p3","pos":[1.0,9.0]},{"fixed":false,"id":"p4","pos":[4.0,12.0]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"surface_sweep","sketch":1,"curves":["c1","c2"],"stays_surface":true,"whole_curves":true,"path_sketch":2,"path":["c1","c2"],"body_names":["A"],"id":3,"suppressed":false,"name":"S3"}]}
    ),
  ).filter(n => n.1 < 1.0)
  guard small is [(name, area)] else { fail("one small wall") }
  assert_eq(name, "F3:side:c2")
  assert_true((area - 0.2773276366778758).abs() < 1.0e-4)
}
