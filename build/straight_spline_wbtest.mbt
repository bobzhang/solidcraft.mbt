// A chamfer beside a ball on a body swept along a straight line drawn as a spline is refused (`straight_spline.mbt`).

///|
/// A square bar swept up along the curve `path`, then the steps `more`.
fn swept_bar(path : String, more : Array[String]) -> String {
  let bar =
    #|{"format":"solidcraft/99","name":"bar","units":"mm","next_id":20,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"line","a":2,"b":3},{"id":"c3","construction":false,"type":"line","a":3,"b":4},{"id":"c4","construction":false,"type":"line","a":4,"b":1}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[6.0,-6.0]},{"fixed":false,"id":"p2","pos":[6.0,6.0]},{"fixed":false,"id":"p3","pos":[-6.0,6.0]},{"fixed":false,"id":"p4","pos":[-6.0,-6.0]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[PATH],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0,0]},{"fixed":false,"id":"p2","pos":[0,5]},{"fixed":false,"id":"p3","pos":[0,9]},{"fixed":false,"id":"p4","pos":[0,14]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"sweep","sketch":1,"profiles":{"type":"all"},"path_sketch":2,"path":["c1"],"operation":"new_body","body_names":["A"],"id":3,"suppressed":false,"name":"S3"}MORE]}
  bar
  .replace(old="PATH", new=path)
  .replace(old="MORE", new=more.map(step => ",\{step}").join(""))
}

///|
const DRAWN_AS_SPLINE : String =
  #|{"id":"c1","construction":false,"type":"spline","degree":3,"pts":[1,2,3,4]}

///|
const DRAWN_AS_LINE : String =
  #|{"id":"c1","construction":false,"type":"line","a":1,"b":4}

///|
const BALL_CUT : String =
  #|{"radius":"2.5","center":[5.0,0.0,7.0],"operation":"cut","type":"sphere","id":10,"name":"T10","suppressed":false}

///|
/// Whether the last step is refused for the path, and all before it are built.
fn chamfer_is_refused(text : String) -> Bool raise {
  let model = Model::open(@utf8.encode(text))
  let mut refused = false
  for step in model.features() {
    match step.outcome {
      NotCovered(why) if why == STRAIGHT_SPLINE => refused = true
      Failed(why) | NotCovered(why) => fail("\{step.name}: \{why}")
      _ => ()
    }
  }
  refused
}

///|
fn chamfer_at(x : Double, y : Double, z : Double) -> String {
  "{\"type\":\"chamfer\",\"edges\":[[\{x},\{y},\{z}]],\"id\":12,\"name\":\"C12\",\"suppressed\":false,\"distance\":\"0.6\"}"
}

///|
test "a chamfer beside a ball on a body swept along a straight spline" {
  let y = 2.29128784747792
  let here = chamfer_at(6.0, y, 7.0)
  assert_true(chamfer_is_refused(swept_bar(DRAWN_AS_SPLINE, [BALL_CUT, here])))
  // SolidCraft 0.70.0 makes the same as here along a line, at the end, beside a hole across the wall and
  // between two walls
  assert_true(!chamfer_is_refused(swept_bar(DRAWN_AS_LINE, [BALL_CUT, here])))
  let top =
    #|{"radius":"2.5","center":[0,0,15],"operation":"cut","type":"sphere","id":10,"name":"T10","suppressed":false}
  let hole =
    #|{"radius":"2","height":"40","base":[-20,0,7],"axis":[1,0,0],"operation":"cut","type":"cylinder","id":10,"name":"T10","suppressed":false}
  let groove =
    #|{"radius":"2.5","height":"40","base":[7,0,-10],"axis":[0,0,1],"operation":"cut","type":"cylinder","id":10,"name":"T10","suppressed":false}
  let on_bar = (steps : Array[String]) => {
    chamfer_is_refused(swept_bar(DRAWN_AS_SPLINE, steps))
  }
  assert_true(!on_bar([top, chamfer_at(y, 0.0, 14.0)]))
  assert_true(!on_bar([hole, chamfer_at(6.0, 2.0, 7.0)]))
  assert_true(!on_bar([chamfer_at(6.0, 6.0, 7.0)]))
  // a cylinder along the wall is as the ball
  assert_true(on_bar([groove, chamfer_at(6.0, y, 7.0)]))
  // so are walls made from one: moved in by a shell, or a chamfer between two
  let shell =
    #|{"type":"shell","open_faces":[[0,0,14]],"faces":[[0,0,14]],"thickness":"1.5","id":9,"name":"M9","suppressed":false}
  let ball =
    #|{"radius":"3","center":[6,0,7],"operation":"cut","type":"sphere","id":10,"name":"T10","suppressed":false}
  assert_true(on_bar([shell, ball, chamfer_at(4.5, 2.598076211353316, 7.0)]))
  let bevel =
    #|{"type":"chamfer","edges":[[6,6,7]],"distance":"4","id":9,"name":"M9","suppressed":false}
  let ball =
    #|{"radius":"2","center":[4.5,4.5,7],"operation":"cut","type":"sphere","id":10,"name":"T10","suppressed":false}
  assert_true(on_bar([bevel, ball, chamfer_at(4.0, 4.0, 8.870828693386971)]))
  // it goes with the body where that is moved, scaled, copied or joined
  let after = (step : String, chamfer : String) => {
    swept_bar(DRAWN_AS_SPLINE, [BALL_CUT, step, chamfer])
  }
  let moved =
    #|{"type":"move","bodies":["A"],"translate":["16","0","0"],"rotate_axis":[0,0,1],"angle":"0 deg","id":11,"name":"M11","suppressed":false}
  assert_true(chamfer_is_refused(after(moved, chamfer_at(22.0, y, 7.0))))
  let scale =
    #|{"type":"scale","bodies":["A"],"factor":"2","origin":[0,0,0],"id":11,"name":"M11","suppressed":false}
  assert_true(chamfer_is_refused(after(scale, chamfer_at(12.0, 2.0 * y, 14.0))))
  let copy =
    #|{"type":"pattern","bodies":["A"],"features":[],"blend_copies_together":true,"pattern":{"type":"rectangular","dir1":[1,0,0],"count1":"2","spacing1":"16"},"id":11,"name":"M11","suppressed":false}
  assert_true(chamfer_is_refused(after(copy, chamfer_at(22.0, y, 7.0))))
  let mirror =
    #|{"type":"mirror","bodies":["A"],"features":[],"plane":{"type":"custom","plane":{"origin":[-8,0,0],"x_dir":[0,1,0],"y_dir":[0,0,1]}},"body_names":["B"],"id":11,"name":"M11","suppressed":false}
  assert_true(chamfer_is_refused(after(mirror, chamfer_at(-22.0, y, 7.0))))
  let foot =
    #|{"type":"box","corner":["-20","-20","0"],"length":"40","width":"40","height":"3","operation":"join","id":11,"name":"M11","suppressed":false}
  assert_true(chamfer_is_refused(after(foot, here)))
  let other =
    #|{"type":"box","corner":["-20","-20","0"],"length":"40","width":"40","height":"3","operation":"new_body","body_names":["B"],"id":11,"name":"M11","suppressed":false},{"type":"combine","target":"B","tools":["A"],"keep_tools":false,"operation":"join","id":13,"name":"M13","suppressed":false}
  assert_true(chamfer_is_refused(after(other, here)))
  // a step that leaves the faces only numbers is followed by the bodies it names
  let slid =
    #|{"type":"solid_sweep","tool":"A","operation":"new_body","body_names":["B"],"motion":"slide","axis":[0,0,1],"origin":[0,0,0],"distance":"5","id":9,"name":"M9","suppressed":false}
  let apart =
    #|{"type":"move","bodies":["A"],"translate":["40","0","0"],"rotate_axis":[0,0,1],"angle":"0 deg","id":8,"name":"M8","suppressed":false}
  assert_true(on_bar([slid, apart, BALL_CUT, here]))
  assert_true(
    !chamfer_is_refused(swept_bar(DRAWN_AS_LINE, [slid, apart, BALL_CUT, here])),
  )
}

///|
/// A pipe's walls are round: beside a flat cut along it.
test "a chamfer on a pipe along a straight spline" {
  let pipe = (path : String, cut : String, at : String) => {
    let steps =
      #|{"type":"remove","bodies":["A"],"id":8,"name":"M8","suppressed":false},{"type":"pipe","path_sketch":2,"path":["c1"],"diameter":"12","wall":"2","operation":"new_body","body_names":["P"],"id":9,"name":"P9","suppressed":false}
    chamfer_is_refused(swept_bar(path, [steps, cut, at]))
  }
  let flat =
    #|{"type":"box","corner":["-10","3","-1"],"length":"20","width":"10","height":"20","operation":"cut","id":10,"name":"T10","suppressed":false}
  let outer = chamfer_at(5.196152422706632, 3.0, 7.0)
  let inner = chamfer_at(2.6457513110645907, 3.0, 7.0)
  assert_true(pipe(DRAWN_AS_SPLINE, flat, outer))
  assert_true(pipe(DRAWN_AS_SPLINE, flat, inner))
  assert_true(!pipe(DRAWN_AS_LINE, flat, outer))
  assert_true(!pipe(DRAWN_AS_SPLINE, flat, chamfer_at(0.0, -6.0, 14.0)))
}
