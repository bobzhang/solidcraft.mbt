// Holes in line with a wall elsewhere on the part, whose plane runs through the hole's centre.
// The app's answers.

///|
fn drilled_in_line(
  feature : Array[String],
  volume : Double,
  area : Double,
) -> Unit raise {
  let model = @build.Model::open(design(feature))
  made(model, feature.length() - 1)
  guard body(model, "P").shape.brep is Some(brep) else { fail("no body") }
  let m = @tess.measure(brep)
  guard (m.volume - volume).abs() <= 1.0e-9 * volume &&
    (m.area - area).abs() <= 1.0e-9 * area else {
    fail("\{m.volume} \{m.area}")
  }
}

///|
test "a hole in line with another wall" {
  drilled_in_line(
    [
      (
        #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,20],"fixed":false},{"id":"q3","pos":[25,20],"fixed":false},{"id":"q4","pos":[25,50],"fixed":false},{"id":"q5","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":5,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":2,"name":"S2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"all"},"extent":{"distance":"12","direction":"positive"},"operation":"new_body","body_names":["P"]}
      ),
      (
        #|{"id":9,"name":"S9","type":"hole","suppressed":false,"position":[25,10,12],"direction":[0,0,-1],"hole":{"type":"simple"},"diameter":"4"}
      ),
    ],
    23249.2035526,
    6665.66370614,
  )
  drilled_in_line(
    [
      (
        #|{"id":1,"name":"S1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"q0","pos":[0,0],"fixed":false},{"id":"q1","pos":[60,0],"fixed":false},{"id":"q2","pos":[60,20],"fixed":false},{"id":"q3","pos":[25,20],"fixed":false},{"id":"q4","pos":[25,50],"fixed":false},{"id":"q5","pos":[0,50],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":5,"b":0,"construction":false}]}}
      ),
      (
        #|{"id":2,"name":"S2","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"all"},"extent":{"distance":"12","direction":"positive"},"operation":"new_body","body_names":["P"]}
      ),
      (
        #|{"id":9,"name":"S9","type":"hole","suppressed":false,"position":[25,10,0],"direction":[0,0,1],"hole":{"type":"counterbore","cb_diameter":"9","cb_depth":"3"},"diameter":"4","depth":"5"}
      ),
    ],
    23184.0155051,
    6649.95574288,
  )
  drilled_in_line(
    [
      (
        #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"60","width":"50","height":"12","operation":"new_body","body_names":["P"]}
      ),
      (
        #|{"id":2,"name":"S2","type":"box","suppressed":false,"corner":[0,0,12],"length":"25","width":"50","height":"15","operation":"join"}
      ),
      (
        #|{"id":9,"name":"S9","type":"hole","suppressed":false,"position":[25,20,0],"direction":[0,0,1],"hole":{"type":"counterbore","cb_diameter":"9","cb_depth":"3"},"diameter":"4","depth":"5"}
      ),
    ],
    54534.0155051,
    10999.9557429,
  )
  drilled_in_line(
    [
      (
        #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"60","width":"50","height":"12","operation":"new_body","body_names":["P"]}
      ),
      (
        #|{"id":2,"name":"S2","type":"box","suppressed":false,"corner":[0,0,12],"length":"25","width":"50","height":"15","operation":"join"}
      ),
      (
        #|{"id":9,"name":"S9","type":"hole","suppressed":false,"position":[25,0,6],"direction":[0,1,0],"hole":{"type":"simple"},"diameter":"4"}
      ),
    ],
    54121.6814693,
    11493.1857895,
  )
  drilled_in_line(
    [
      (
        #|{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"60","width":"50","height":"12","operation":"new_body","body_names":["P"]}
      ),
      (
        #|{"id":2,"name":"S2","type":"box","suppressed":false,"corner":[0,0,12],"length":"25","width":"50","height":"15","operation":"join"}
      ),
      (
        #|{"id":3,"name":"S3","type":"cylinder","suppressed":false,"base":[45,25,-5],"axis":[0,0,1],"radius":"6","height":"50","operation":"cut","name_kept_by":[]}
      ),
      (
        #|{"id":9,"name":"S9","type":"hole","suppressed":false,"position":[0,25,12],"direction":[1,0,0],"hole":{"type":"counterbore","cb_diameter":"9","cb_depth":"3"},"diameter":"4","depth":"5"}
      ),
    ],
    53176.8474787,
    11226.1504139,
  )
}

///|
test "a scaled body with a round over a hole's rim keeps its cylinders" {
  let model = @build.Model::open(
    design([
      (
        #|{"length":"45","width":"49","height":"11","corner":[0,0,0],"operation":"new_body","type":"box","id":1,"name":"Box1","suppressed":false,"param_names":["d1","d2","d3"],"body_names":["Body1"]}
      ),
      (
        #|{"bodies":["Body1"],"factor":"1.5","origin":[0,0,0],"type":"scale","id":2,"name":"Scale1","suppressed":false,"param_names":["d4"]}
      ),
      (
        #|{"position":[45,49,0],"direction":[0,0,1],"face_names":["F1:-z"],"hole":{"type":"simple"},"diameter":"6","depth":"11","type":"hole","id":3,"name":"Hole1","suppressed":false,"param_names":["d5","d6"]}
      ),
      (
        #|{"edges":[[42.54622268676758,50.72597122192383,0],[67.5,73.5,8.25]],"edge_names":["F1:-z|F3:bore:side:0","F1:+x|F1:+y"],"radius":"2","overflow":"keep_edges","turn":"auto","type":"fillet","id":4,"name":"Fillet1","suppressed":false,"param_names":["d7"]}
      ),
      (
        #|{"bodies":["Body1"],"factor":"0.5","origin":[0,0,0],"type":"scale","id":5,"name":"Scale2","suppressed":false,"param_names":["d8"]}
      ),
    ]),
  )
  made(model, 4)
  guard body(model, "Body1").shape.brep is Some(brep) else { fail("no body") }
  let round = brep.faces.filter_map(f => {
    if f.surface is Cylinder(radius~, ..) {
      Some((radius * 1.0e6).round())
    } else {
      None
    }
  })
  round.sort()
  @debug.assert_eq(round, [1.0e6, 1.5e6])
}
