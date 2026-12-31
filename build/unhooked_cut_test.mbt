// A round hole beside a bend whose outline has a sample close beside a corner. New in this port: the
// original's curve turns back there, and it refuses the design for that.

///|
test "a cut whose outline turns back beside a corner has its volume, and no fine mesh" {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"n","units":"mm","next_id":9,"params":[],"features":[
        #|{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[100,0],"fixed":false},{"id":"p2","pos":[100,50],"fixed":false},{"id":"p3","pos":[0,50],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":0,"construction":false}]}},
        #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},
        #|{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[50.0,50,0]],"height":"30","angle":"60 deg","position":"inside","radius":"8"},
        #|{"id":4,"name":"Sk4","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[30.0,50],"fixed":false}],"curves":[{"id":"c0","type":"circle","c":0,"r":7,"construction":false}]}},
        #|{"id":5,"name":"E5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"300"}}]}
      ),
    ),
  )
  guard! model.own_bodies() is [body]
  guard! body.shape.brep is Some(brep)
  let m = @tess.measure(brep)
  // the sheet without the hole is 19390.5554
  assert_true((m.volume - 18743.85).abs() < 0.05)
  // its outline crosses itself there by 0.04 mm
  let mesh = Some(@tess.tessellate(brep, Export(Standard))) catch { _ => None }
  assert_true(mesh is None)
}
