// Which way the edges of a shelled body run: planes square to them, and a tag extruded along each.
// The app's answers.

///|
fn tags_along(
  features : Array[String],
  tags : Array[(String, @values.Vec3)],
) -> Unit raise {
  let model = @build.Model::open(design(features))
  for t in tags {
    let (name, centre) = t
    guard body(model, name).shape.brep is Some(brep) else { fail("no \{name}") }
    let got = @tess.measure(brep).centre
    let off = got - centre
    guard off.x.abs() + off.y.abs() + off.z.abs() <= 1.0e-6 else {
      fail("\{name}: \{got.x}, \{got.y}, \{got.z}")
    }
  }
}

///|
test "edges round a shelled box" {
  tags_along(
    [
      (
        #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"42","width":"30","height":"11","operation":"new_body","body_names":["P"]}
      ),
      (
        #|{"id":3,"name":"S3","type":"shell","suppressed":false,"faces":[[3,3,11]],"thickness":"2"}
      ),
      (
        #|{"id":20,"name":"S20","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[22.9,2.0,2]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":21,"name":"S21","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":20},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":22,"name":"S22","type":"extrude","suppressed":false,"sketch":21,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tib0"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":23,"name":"S23","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[2,2,5]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}}
      ),
      (
        #|{"id":24,"name":"S24","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":23},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":25,"name":"S25","type":"extrude","suppressed":false,"sketch":24,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tiv0"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":26,"name":"S26","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[40.0,16.3,2]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":27,"name":"S27","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":26},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":28,"name":"S28","type":"extrude","suppressed":false,"sketch":27,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tib1"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":29,"name":"S29","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[40,2,5]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}}
      ),
      (
        #|{"id":30,"name":"S30","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":29},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":31,"name":"S31","type":"extrude","suppressed":false,"sketch":30,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tiv1"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":32,"name":"S32","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[19.1,28.0,2]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":33,"name":"S33","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":32},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":34,"name":"S34","type":"extrude","suppressed":false,"sketch":33,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tib2"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":35,"name":"S35","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[40,28,5]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}}
      ),
      (
        #|{"id":36,"name":"S36","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":35},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":37,"name":"S37","type":"extrude","suppressed":false,"sketch":36,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tiv2"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":38,"name":"S38","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[2.0,13.7,2]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":39,"name":"S39","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":38},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":40,"name":"S40","type":"extrude","suppressed":false,"sketch":39,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tib3"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":41,"name":"S41","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[2,28,5]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}}
      ),
      (
        #|{"id":42,"name":"S42","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":41},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":43,"name":"S43","type":"extrude","suppressed":false,"sketch":42,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tiv3"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":44,"name":"S44","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[25.2,0.0,0]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":45,"name":"S45","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":44},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":46,"name":"S46","type":"extrude","suppressed":false,"sketch":45,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tb0"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":47,"name":"S47","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[25.2,0.0,11]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":48,"name":"S48","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":47},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":49,"name":"S49","type":"extrude","suppressed":false,"sketch":48,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tt0"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":50,"name":"S50","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[0,0,4.4]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}}
      ),
      (
        #|{"id":51,"name":"S51","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":50},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":52,"name":"S52","type":"extrude","suppressed":false,"sketch":51,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tv0"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":53,"name":"S53","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[42.0,18.0,0]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":54,"name":"S54","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":53},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":55,"name":"S55","type":"extrude","suppressed":false,"sketch":54,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tb1"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":56,"name":"S56","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[42.0,18.0,11]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":57,"name":"S57","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":56},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":58,"name":"S58","type":"extrude","suppressed":false,"sketch":57,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tt1"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":59,"name":"S59","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[42,0,4.4]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}}
      ),
      (
        #|{"id":60,"name":"S60","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":59},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":61,"name":"S61","type":"extrude","suppressed":false,"sketch":60,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tv1"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":62,"name":"S62","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[16.8,30.0,0]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":63,"name":"S63","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":62},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":64,"name":"S64","type":"extrude","suppressed":false,"sketch":63,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tb2"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":65,"name":"S65","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[16.8,30.0,11]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":66,"name":"S66","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":65},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":67,"name":"S67","type":"extrude","suppressed":false,"sketch":66,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tt2"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":68,"name":"S68","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[42,30,4.4]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}}
      ),
      (
        #|{"id":69,"name":"S69","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":68},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":70,"name":"S70","type":"extrude","suppressed":false,"sketch":69,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tv2"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":71,"name":"S71","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[0.0,12.0,0]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":72,"name":"S72","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":71},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":73,"name":"S73","type":"extrude","suppressed":false,"sketch":72,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tb3"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":74,"name":"S74","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[0.0,12.0,11]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":75,"name":"S75","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":74},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":76,"name":"S76","type":"extrude","suppressed":false,"sketch":75,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tt3"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":77,"name":"S77","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[0,30,4.4]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}}
      ),
      (
        #|{"id":78,"name":"S78","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":77},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":79,"name":"S79","type":"extrude","suppressed":false,"sketch":78,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tv3"],"extent":{"direction":"positive","distance":"7"}}
      ),
    ],
    [
      ("Tib0", @values.vec3(204.0, -1.5, 203.33333333)),
      ("Tiv0", @values.vec3(-1.5, 203.33333333, 204.0)),
      ("Tib1", @values.vec3(43.5, 204.0, 203.33333333)),
      ("Tiv1", @values.vec3(36.5, 203.33333333, 204.0)),
      ("Tib2", @values.vec3(-162.0, 31.5, 203.33333333)),
      ("Tiv2", @values.vec3(36.5, 229.33333333, 204.0)),
      ("Tib3", @values.vec3(-1.5, -174.0, 203.33333333)),
      ("Tiv3", @values.vec3(-1.5, 229.33333333, 204.0)),
      ("Tb0", @values.vec3(202.0, -3.5, 201.33333333)),
      ("Tt0", @values.vec3(202.0, -3.5, 212.33333333)),
      ("Tv0", @values.vec3(-3.5, 201.33333333, 202.0)),
      ("Tb1", @values.vec3(45.5, 202.0, 201.33333333)),
      ("Tt1", @values.vec3(45.5, 202.0, 212.33333333)),
      ("Tv1", @values.vec3(38.5, 201.33333333, 202.0)),
      ("Tb2", @values.vec3(-160.0, 33.5, 201.33333333)),
      ("Tt2", @values.vec3(-160.0, 33.5, 212.33333333)),
      ("Tv2", @values.vec3(38.5, 231.33333333, 202.0)),
      ("Tb3", @values.vec3(-3.5, -172.0, 201.33333333)),
      ("Tt3", @values.vec3(-3.5, -172.0, 212.33333333)),
      ("Tv3", @values.vec3(-3.5, 231.33333333, 202.0)),
    ],
  )
}

///|
test "edges round a shelled prism with a corner" {
  tags_along(
    [
      (
        #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[50,0],"fixed":false},{"id":"q2","pos":[50,16],"fixed":false},{"id":"q3","pos":[18,16],"fixed":false},{"id":"q4","pos":[18,40],"fixed":false},{"id":"q5","pos":[0,40],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":5,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":2,"name":"S2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"all"},"extent":{"distance":"11","direction":"positive"},"operation":"new_body","body_names":["P"]}
      ),
      (
        #|{"id":3,"name":"S3","type":"shell","suppressed":false,"faces":[[3,3,0]],"thickness":"2"}
      ),
      (
        #|{"id":20,"name":"S20","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[27.3,2.0,9]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":21,"name":"S21","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":20},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":22,"name":"S22","type":"extrude","suppressed":false,"sketch":21,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tit0"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":23,"name":"S23","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[2,2,5]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}}
      ),
      (
        #|{"id":24,"name":"S24","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":23},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":25,"name":"S25","type":"extrude","suppressed":false,"sketch":24,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tiv0"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":26,"name":"S26","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[48.0,8.600000000000001,9]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":27,"name":"S27","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":26},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":28,"name":"S28","type":"extrude","suppressed":false,"sketch":27,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tit1"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":29,"name":"S29","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[48,2,5]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}}
      ),
      (
        #|{"id":30,"name":"S30","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":29},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":31,"name":"S31","type":"extrude","suppressed":false,"sketch":30,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tiv1"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":32,"name":"S32","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[30.400000000000002,14.0,9]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":33,"name":"S33","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":32},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":34,"name":"S34","type":"extrude","suppressed":false,"sketch":33,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tit2"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":35,"name":"S35","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[48,14,5]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}}
      ),
      (
        #|{"id":36,"name":"S36","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":35},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":37,"name":"S37","type":"extrude","suppressed":false,"sketch":36,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tiv2"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":38,"name":"S38","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[16.0,27.200000000000003,9]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":39,"name":"S39","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":38},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":40,"name":"S40","type":"extrude","suppressed":false,"sketch":39,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tit3"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":41,"name":"S41","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[16,14,5]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}}
      ),
      (
        #|{"id":42,"name":"S42","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":41},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":43,"name":"S43","type":"extrude","suppressed":false,"sketch":42,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tiv3"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":44,"name":"S44","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[8.3,38.0,9]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":45,"name":"S45","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":44},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":46,"name":"S46","type":"extrude","suppressed":false,"sketch":45,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tit4"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":47,"name":"S47","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[16,38,5]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}}
      ),
      (
        #|{"id":48,"name":"S48","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":47},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":49,"name":"S49","type":"extrude","suppressed":false,"sketch":48,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tiv4"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":50,"name":"S50","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[2.0,18.200000000000003,9]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":51,"name":"S51","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":50},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":52,"name":"S52","type":"extrude","suppressed":false,"sketch":51,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tit5"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":53,"name":"S53","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[2,38,5]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}}
      ),
      (
        #|{"id":54,"name":"S54","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":53},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":55,"name":"S55","type":"extrude","suppressed":false,"sketch":54,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tiv5"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":56,"name":"S56","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[30.0,0.0,0]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":57,"name":"S57","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":56},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":58,"name":"S58","type":"extrude","suppressed":false,"sketch":57,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tb0"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":59,"name":"S59","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[30.0,0.0,11]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":60,"name":"S60","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":59},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":61,"name":"S61","type":"extrude","suppressed":false,"sketch":60,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tt0"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":62,"name":"S62","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[0,0,4.4]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}}
      ),
      (
        #|{"id":63,"name":"S63","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":62},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":64,"name":"S64","type":"extrude","suppressed":false,"sketch":63,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tv0"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":65,"name":"S65","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[50.0,9.6,0]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":66,"name":"S66","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":65},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":67,"name":"S67","type":"extrude","suppressed":false,"sketch":66,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tb1"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":68,"name":"S68","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[50.0,9.6,11]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":69,"name":"S69","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":68},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":70,"name":"S70","type":"extrude","suppressed":false,"sketch":69,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tt1"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":71,"name":"S71","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[50,0,4.4]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}}
      ),
      (
        #|{"id":72,"name":"S72","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":71},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":73,"name":"S73","type":"extrude","suppressed":false,"sketch":72,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tv1"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":74,"name":"S74","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[30.8,16.0,0]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":75,"name":"S75","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":74},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":76,"name":"S76","type":"extrude","suppressed":false,"sketch":75,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tb2"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":77,"name":"S77","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[30.8,16.0,11]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":78,"name":"S78","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":77},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":79,"name":"S79","type":"extrude","suppressed":false,"sketch":78,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tt2"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":80,"name":"S80","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[50,16,4.4]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}}
      ),
      (
        #|{"id":81,"name":"S81","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":80},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":82,"name":"S82","type":"extrude","suppressed":false,"sketch":81,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tv2"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":83,"name":"S83","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[18.0,30.4,0]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":84,"name":"S84","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":83},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":85,"name":"S85","type":"extrude","suppressed":false,"sketch":84,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tb3"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":86,"name":"S86","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[18.0,30.4,11]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":87,"name":"S87","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":86},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":88,"name":"S88","type":"extrude","suppressed":false,"sketch":87,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tt3"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":89,"name":"S89","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[18,16,4.4]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}}
      ),
      (
        #|{"id":90,"name":"S90","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":89},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":91,"name":"S91","type":"extrude","suppressed":false,"sketch":90,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tv3"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":92,"name":"S92","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[7.2,40.0,0]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":93,"name":"S93","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":92},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":94,"name":"S94","type":"extrude","suppressed":false,"sketch":93,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tb4"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":95,"name":"S95","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[7.2,40.0,11]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":96,"name":"S96","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":95},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":97,"name":"S97","type":"extrude","suppressed":false,"sketch":96,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tt4"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":98,"name":"S98","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[18,40,4.4]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}}
      ),
      (
        #|{"id":99,"name":"S99","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":98},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":100,"name":"S100","type":"extrude","suppressed":false,"sketch":99,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tv4"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":101,"name":"S101","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[0.0,16.0,0]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":102,"name":"S102","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":101},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":103,"name":"S103","type":"extrude","suppressed":false,"sketch":102,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tb5"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":104,"name":"S104","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[0.0,16.0,11]},"plane":{"type":"plane","plane":{"type":"origin","name":"XY"}}}}
      ),
      (
        #|{"id":105,"name":"S105","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":104},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":106,"name":"S106","type":"extrude","suppressed":false,"sketch":105,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tt5"],"extent":{"direction":"positive","distance":"7"}}
      ),
      (
        #|{"id":107,"name":"S107","type":"construction_plane","suppressed":false,"plane":{"type":"perpendicular","line":{"type":"edge","at":[0,40,4.4]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}}
      ),
      (
        #|{"id":108,"name":"S108","type":"sketch","suppressed":false,"plane":{"type":"construction","feature":107},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[200,200],"fixed":false},{"id":"q1","pos":[203,200],"fixed":false},{"id":"q2","pos":[203,204],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":109,"name":"S109","type":"extrude","suppressed":false,"sketch":108,"profiles":{"type":"all"},"operation":"new_body","body_names":["Tv5"],"extent":{"direction":"positive","distance":"7"}}
      ),
    ],
    [
      ("Tit0", @values.vec3(197.17157288, -1.5, 210.33333333)),
      ("Tiv0", @values.vec3(-1.5, 203.33333333, 195.17157288)),
      ("Tit1", @values.vec3(51.5, 197.17157288, 210.33333333)),
      ("Tiv1", @values.vec3(44.5, 203.33333333, 195.17157288)),
      ("Tit2", @values.vec3(-151.17157288, 17.5, 210.33333333)),
      ("Tiv2", @values.vec3(44.5, 215.33333333, 195.17157288)),
      ("Tit3", @values.vec3(19.5, 209.17157288, 210.33333333)),
      ("Tiv3", @values.vec3(12.5, 215.33333333, 195.17157288)),
      ("Tit4", @values.vec3(-179.17157288, 41.5, 210.33333333)),
      ("Tiv4", @values.vec3(12.5, 239.33333333, 195.17157288)),
      ("Tit5", @values.vec3(-1.5, -157.17157288, 210.33333333)),
      ("Tiv5", @values.vec3(-1.5, 239.33333333, 195.17157288)),
      ("Tb0", @values.vec3(202.0, -3.5, 201.33333333)),
      ("Tt0", @values.vec3(202.0, -3.5, 212.33333333)),
      ("Tv0", @values.vec3(-3.5, 201.33333333, 202.0)),
      ("Tb1", @values.vec3(53.5, 202.0, 201.33333333)),
      ("Tt1", @values.vec3(53.5, 202.0, 212.33333333)),
      ("Tv1", @values.vec3(46.5, 201.33333333, 202.0)),
      ("Tb2", @values.vec3(-152.0, 19.5, 201.33333333)),
      ("Tt2", @values.vec3(-152.0, 19.5, 212.33333333)),
      ("Tv2", @values.vec3(46.5, 217.33333333, 202.0)),
      ("Tb3", @values.vec3(21.5, 218.0, 201.33333333)),
      ("Tt3", @values.vec3(21.5, 218.0, 212.33333333)),
      ("Tv3", @values.vec3(14.5, 217.33333333, 202.0)),
      ("Tb4", @values.vec3(-184.0, 43.5, 201.33333333)),
      ("Tt4", @values.vec3(-184.0, 43.5, 212.33333333)),
      ("Tv4", @values.vec3(14.5, 241.33333333, 202.0)),
      ("Tb5", @values.vec3(-3.5, -162.0, 201.33333333)),
      ("Tt5", @values.vec3(-3.5, -162.0, 212.33333333)),
      ("Tv5", @values.vec3(-3.5, 241.33333333, 202.0)),
    ],
  )
}
