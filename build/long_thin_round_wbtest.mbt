///|
test "a round picked by an old edge number lands on the right edge" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"x002-line-arc-spline-thick","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":4,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"spline","degree":3,"pts":[1,2,3]}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[-6.0,-1.929]},{"fixed":false,"id":"p2","pos":[-2.0,1.34]},{"fixed":false,"id":"p3","pos":[2.0,0.209]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"arc","c":3,"a":2,"b":4}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[0.0,6.295]},{"fixed":false,"id":"p3","pos":[-25.453,6.295]},{"fixed":false,"id":"p4","pos":[-44.666411,22.989312]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"surface_sweep","sketch":1,"curves":["c1"],"stays_surface":true,"whole_curves":true,"path_sketch":2,"path":["c1","c2"],"body_names":["A"],"id":3,"suppressed":false,"name":"S3"},{"type":"thicken","bodies":["A"],"thickness":"-0.3","operation":"new_body","body_names":["K"],"id":4,"suppressed":false,"name":"S4"},{"edges":[[-40.049595251278774,-1.8340647781536146,18.977813666392166]],"edge_names":["F4:blend(F3:face:0~1)|F4:blend(F3:face:0~2)"],"radius":"0.05","overflow":"keep_edges","turn":"auto","type":"fillet","id":6,"name":"Last","suppressed":false}]}
      ),
    ),
  )
  guard model.features().last() is Some({ outcome: Made, .. }) else {
    fail("not made")
  }
  // counts, volume, area and the round's middle as SolidCraft 0.70.0 has them
  let shape = body_named(model, "K").shape
  guard shape.brep is Some(brep) else { fail("no body") }
  assert_eq(
    (brep.faces.length(), brep.edges.length(), brep.vertices.length()),
    (11, 23, 14),
  )
  let m = @tess.measure(brep)
  assert_true((m.volume / 181.44244585529 - 1.0).abs() < 1.0e-6)
  assert_true((m.area / 1253.28547238 - 1.0).abs() < 1.0e-6)
  let mut found = false
  for i, face in shape.faces {
    if face.name.has_prefix("F6:blend(") {
      let off = @faces.point_inside(brep, i) -
        @values.vec3(
          -40.04636350216508, -1.8200078444358152, 18.999031415161955,
        )
      assert_true(off.len() < 0.2)
      found = true
    }
  }
  assert_true(found)
}
