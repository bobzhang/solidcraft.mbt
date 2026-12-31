// A pick on one piece of a wall that SolidCraft divides and this package leaves whole. New in this
// port: SolidCraft 0.70.0 has the wall F3:side:c2 of this sweep in two pieces.

///|
test "an edge picked on a piece of a wall that is whole here is said to be" {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"d05-draw-sharp2-cut0","units":"mm","next_id":60,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"line","a":2,"b":3},{"id":"c3","construction":false,"type":"line","a":3,"b":4},{"id":"c4","construction":false,"type":"line","a":4,"b":1}],"points":[{"fixed":true,"id":"origin","pos":[0,0]},{"fixed":false,"id":"p1","pos":[-3,-2]},{"fixed":false,"id":"p2","pos":[3,-2]},{"fixed":false,"id":"p3","pos":[3,2]},{"fixed":false,"id":"p4","pos":[-3,2]}]},"id":1,"name":"S1","suppressed":false},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":4,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"pts":[1,2,3]}],"points":[{"fixed":true,"id":"origin","pos":[0,0]},{"fixed":false,"id":"p1","pos":[0,0]},{"fixed":false,"id":"p2","pos":[1,6]},{"fixed":false,"id":"p3","pos":[4,12]}]},"id":2,"name":"S2","suppressed":false},{"type":"sweep","sketch":1,"profiles":{"type":"all"},"path_sketch":2,"path":["c1"],"operation":"new_body","body_names":["A"],"id":3,"name":"S3","suppressed":false},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"line","a":2,"b":3},{"id":"c3","construction":false,"type":"line","a":3,"b":4},{"id":"c4","construction":false,"type":"line","a":4,"b":1}],"points":[{"fixed":true,"id":"origin","pos":[0,0]},{"fixed":false,"id":"p1","pos":[-4,0]},{"fixed":false,"id":"p2","pos":[3,0]},{"fixed":false,"id":"p3","pos":[3,2]},{"fixed":false,"id":"p4","pos":[-4,2]}]},"id":11,"name":"S11","suppressed":false},{"type":"sweep","sketch":11,"profiles":{"type":"all"},"path_sketch":2,"path":["c1"],"operation":"join","body_names":[],"id":12,"name":"S12","suppressed":false},{"id":50,"name":"P","suppressed":false,"type":"surface_ruled","body":"A","edges":[[3,1,0]],"edge_names":["F3:side:c2#[F3:side:c3]|F3:start"],"distance":"0.5","mode":"tangent","body_names":["T"]}]}
      ),
    ),
  )
  let steps = model.features()
  guard! steps.last() is Some(ruled)
  @debug.assert_eq(ruled.notes, [
    "edge `F3:side:c2#[F3:side:c3]|F3:start` was picked on one part of a wall that is in one piece here, and all of it is taken; check it",
  ])
}
