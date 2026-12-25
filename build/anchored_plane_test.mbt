// A sketch on a face whose saved plane and anchor disagree. New in this port: SolidCraft joins the boss of
// the same design at this place.

///|
test "a sketch on a swept wall lies where its anchor puts it" {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"d02-draw-one3-join0","units":"mm","next_id":900,"params":[],"features":[
        #|{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":6,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"arc","c":3,"a":2,"b":4},{"id":"c3","construction":false,"type":"line","a":4,"b":5},{"id":"c4","construction":false,"type":"line","a":5,"b":1}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[4.0,-3.0]},{"fixed":false,"id":"p2","pos":[4.0,0.0]},{"fixed":false,"id":"p3","pos":[0.0,0.0]},{"fixed":false,"id":"p4","pos":[-4.0,0.0]},{"fixed":false,"id":"p5","pos":[-4.0,-3.0]}]},"id":1,"name":"S1","suppressed":false},
        #|{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":4,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"pts":[1,2,3]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[0.5,5.0]},{"fixed":false,"id":"p3","pos":[3.0,9.0]}]},"id":2,"name":"S2","suppressed":false},
        #|{"type":"sweep","sketch":1,"profiles":{"type":"all"},"path_sketch":2,"path":["c1"],"operation":"new_body","body_names":["A"],"id":3,"name":"S3","suppressed":false},
        #|{"type":"sketch","plane":{"type":"face","plane":{"origin":[-3,-3,-2],"x_dir":[1,0,0],"y_dir":[0,0,1]},"at":[0.5,-3.0,5.0],"name":"F3:side:c4","anchor":{"author_path":[],"component":0,"coordinates":[0.0,0.0],"path":[],"x_axis":[1.0,0.0],"target":{"body":"A","certificate":{"kind":"lineage"},"name":"F3:side:c4","origin_feature":3,"point":[0.5,-3.0,5.0]}}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[3.5,7.0],"fixed":false}],"curves":[{"id":"o","type":"circle","c":1,"r":0.39,"construction":false}]},"id":4,"name":"S4","suppressed":false},
        #|{"type":"extrude","operation":"new_body","sketch":4,"profiles":{"type":"drawn_material"},"extent":{"convention":"total_distance","direction":"positive","distance":"1.47"},"body_names":["B"],"id":5,"name":"S5","suppressed":false}]}
      ),
    ),
  )
  guard! model.own_bodies() is [_, boss]
  guard! boss.shape.brep is Some(brep)
  let m = @tess.measure(brep)
  // the plane's origin is (0, -3, 0) by the anchor, and (-3, -3, -2) as saved
  assert_true((m.centre.x - 3.5).abs() < 1.0e-9)
  assert_true((m.centre.y + 3.735).abs() < 1.0e-9)
  assert_true((m.centre.z - 7.0).abs() < 1.0e-9)
}
