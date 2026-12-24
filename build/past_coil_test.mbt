// Through all past bodies with free surfaces: a coil's box has no end by its poles, and the
// extrude still goes past it. The app's answers.

///|
fn past_a_coil(
  features : Array[String],
  bodies : Array[(Double, (Int32, Int32, Int32))],
) -> Unit raise {
  let model = @build.Model::open(design(features))
  for f in model.features() {
    if f.outcome is (Failed(why) | NotCovered(why)) {
      fail("\{f.name}: \{why}")
    }
  }
  let shown = model.bodies()
  @debug.assert_eq(shown.length(), bodies.length())
  for i, b in shown {
    guard! b.brep is Some(brep)
    let (volume, sizes) = bodies[i]
    let got = @tess.measure(brep).volume
    guard (got - volume).abs() <= 1.0e-9 * (1.0 + volume.abs()) else {
      fail("\{b.name}: \{got}, not \{volume}")
    }
    @debug.assert_eq(
      (brep.faces.length(), brep.edges.length(), brep.vertices.length()),
      sizes,
    )
  }
}

///|
test "a cut through all goes past a coil" {
  past_a_coil(
    [
      (
        #|{"id":2,"name":"S2","type":"coil","suppressed":false,"diameter":"20","turns":"3","pitch":"7","section_size":"3","section":"circular","base":[0,0,0],"axis":[0,0,1],"operation":"new_body","body_names":["C"]}
      ),
      (
        #|{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[-3,1.0],"fixed":false},{"id":"q1","pos":[3,1.0],"fixed":false},{"id":"q2","pos":[3,4],"fixed":false},{"id":"q3","pos":[-3,4],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":4,"name":"S4","type":"extrude","suppressed":false,"sketch":3,"profiles":{"type":"drawn_material"},"extent":{"convention":"total_distance","direction":"positive","distance":"7","through_all":true},"operation":"cut","name_kept_by":[]}
      ),
    ],
    [(1330.27449297, (5, 6, 4))],
  )
  past_a_coil(
    [
      (
        #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[-6,-6,-2],"length":"12","width":"12","height":"40","operation":"new_body","body_names":["P"]}
      ),
      (
        #|{"id":2,"name":"S2","type":"coil","suppressed":false,"diameter":"20","turns":"3","pitch":"7","section_size":"3","section":"circular","base":[0,0,0],"axis":[0,0,1],"operation":"new_body","body_names":["C"]}
      ),
      (
        #|{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[-3,1.0],"fixed":false},{"id":"q1","pos":[3,1.0],"fixed":false},{"id":"q2","pos":[3,4],"fixed":false},{"id":"q3","pos":[-3,4],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":4,"name":"S4","type":"extrude","suppressed":false,"sketch":3,"profiles":{"type":"drawn_material"},"extent":{"convention":"total_distance","direction":"positive","distance":"7","through_all":true},"operation":"cut","name_kept_by":[]}
      ),
    ],
    [(5652.0, (11, 24, 16)), (1330.27449297, (5, 6, 4))],
  )
}
