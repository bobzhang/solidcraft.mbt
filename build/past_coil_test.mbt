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

///|
test "a new body and a join through all end where the coil does" {
  past_a_coil(
    [
      (
        #|{"id":2,"name":"S2","type":"coil","suppressed":false,"diameter":"20","turns":"3","pitch":"7","section_size":"3","section":"circular","base":[0,0,0],"axis":[0,0,1],"operation":"new_body","body_names":["C"]}
      ),
      (
        #|{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[-3,1.0],"fixed":false},{"id":"q1","pos":[3,1.0],"fixed":false},{"id":"q2","pos":[3,4],"fixed":false},{"id":"q3","pos":[-3,4],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":4,"name":"S4","type":"extrude","suppressed":false,"sketch":3,"profiles":{"type":"drawn_material"},"extent":{"convention":"total_distance","direction":"positive","distance":"7","through_all":true},"operation":"new_body","name_kept_by":[],"body_names":["N"]}
      ),
    ],
    [(1332.39659415, (3, 3, 2)), (229.14, (6, 12, 8))],
  )
  past_a_coil(
    [
      (
        #|{"id":2,"name":"S2","type":"coil","suppressed":false,"diameter":"20","turns":"3","pitch":"7","section_size":"3","section":"circular","base":[0,0,0],"axis":[0,0,1],"operation":"new_body","body_names":["C"]}
      ),
      (
        #|{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[-3,1.0],"fixed":false},{"id":"q1","pos":[3,1.0],"fixed":false},{"id":"q2","pos":[3,4],"fixed":false},{"id":"q3","pos":[-3,4],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":4,"name":"S4","type":"extrude","suppressed":false,"sketch":3,"profiles":{"type":"drawn_material"},"extent":{"convention":"total_distance","direction":"positive","distance":"7","through_all":true},"operation":"join","name_kept_by":[]}
      ),
    ],
    [(1559.41449297, (9, 18, 12))],
  )
}

///|
test "two sides and a far corner beside a coil" {
  past_a_coil(
    [
      (
        #|{"id":2,"name":"S2","type":"coil","suppressed":false,"diameter":"20","turns":"3","pitch":"7","section_size":"3","section":"circular","base":[0,0,0],"axis":[0,0,1],"operation":"new_body","body_names":["C"]}
      ),
      (
        #|{"id":5,"name":"S5","type":"box","suppressed":false,"corner":[30,-6,-2],"length":"12","width":"12","height":"30","operation":"join"}
      ),
      (
        #|{"id":6,"name":"S6","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,10],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[33,-3],"fixed":false},{"id":"q1","pos":[39,-3],"fixed":false},{"id":"q2","pos":[39,3],"fixed":false},{"id":"q3","pos":[33,3],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":7,"name":"S7","type":"extrude","suppressed":false,"sketch":6,"profiles":{"type":"drawn_material"},"extent":{"direction":"positive","distance":"4","distance2":"5","through_all2":true},"operation":"cut","name_kept_by":[]}
      ),
    ],
    [(5076.39659415, (14, 27, 18))],
  )
  past_a_coil(
    [
      (
        #|{"id":2,"name":"S2","type":"coil","suppressed":false,"diameter":"20","turns":"3","pitch":"7","section_size":"3","section":"circular","base":[0,0,0],"axis":[0,0,1],"operation":"new_body","body_names":["C"]}
      ),
      (
        #|{"id":5,"name":"S5","type":"box","suppressed":false,"corner":[30,-6,-2],"length":"12","width":"12","height":"30","operation":"join"}
      ),
      (
        #|{"id":6,"name":"S6","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,40],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[33,-3],"fixed":false},{"id":"q1","pos":[39,-3],"fixed":false},{"id":"q2","pos":[39,3],"fixed":false},{"id":"q3","pos":[33,3],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":7,"name":"S7","type":"extrude","suppressed":false,"sketch":6,"profiles":{"type":"drawn_material"},"extent":{"convention":"total_distance","direction":"negative","distance":"7","through_all":true,"through_all_to_corner":true},"operation":"join","name_kept_by":[]}
      ),
    ],
    [(6084.39659415, (14, 27, 18))],
  )
}

///|
test "a body with a coil is split" {
  past_a_coil(
    [
      (
        #|{"id":2,"name":"S2","type":"coil","suppressed":false,"diameter":"20","turns":"3","pitch":"7","section_size":"3","section":"circular","base":[0,0,0],"axis":[0,0,1],"operation":"new_body","body_names":["C"]}
      ),
      (
        #|{"id":5,"name":"S5","type":"box","suppressed":false,"corner":[30,-6,-2],"length":"12","width":"12","height":"30","operation":"join"}
      ),
      (
        #|{"id":6,"name":"S6","type":"split","suppressed":false,"body":"C","body_names":["C2"],"plane":{"type":"custom","plane":{"origin":[36,0,10],"x_dir":[1,0,0],"y_dir":[0,1,0]}}}
      ),
    ],
    [(3289.92187391, (9, 15, 10)), (2362.47472024, (9, 15, 10))],
  )
  past_a_coil(
    [
      (
        #|{"id":2,"name":"S2","type":"coil","suppressed":false,"diameter":"20","turns":"3","pitch":"7","section_size":"3","section":"circular","base":[0,0,0],"axis":[0,0,1],"operation":"new_body","body_names":["C"]}
      ),
      (
        #|{"id":5,"name":"S5","type":"box","suppressed":false,"corner":[30,-6,-2],"length":"12","width":"12","height":"30","operation":"join"}
      ),
      (
        #|{"id":6,"name":"S6","type":"split","suppressed":false,"body":"C","body_names":["C2"],"plane":{"type":"custom","plane":{"origin":[20,0,0],"x_dir":[0,1,0],"y_dir":[0,0,1]}}}
      ),
    ],
    [(4320.0, (6, 12, 8)), (1332.39659415, (3, 3, 2))],
  )
}
