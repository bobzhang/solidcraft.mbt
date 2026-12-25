// Tapped holes that land on an older hole, and edge picks as near to one body as to another. The
// volumes and the messages are SolidCraft 0.70.0's.

///|
/// The volumes of a design's bodies, to a hundredth, and why a step failed.
fn taken_by(text : String) -> (Array[Double], String) raise {
  let model = @build.Model::open(@utf8.encode(text))
  let volumes = model
    .bodies()
    .filter_map(shown => {
      shown.brep.map(brep => {
        (@tess.measure(brep).volume * 100.0).round() / 100.0
      })
    })
  (volumes, model.features().filter_map(f => f.reason()).join(" ; "))
}

///|
test "a thread does not fit the older hole it lands on" {
  @debug.assert_eq(
    taken_by(
      (
        #|{"format":"solidcraft/99","name":"n","units":"mm","next_id":9,"params":[],"features":[{"id":1,"name":"B1","suppressed":false,"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"20","operation":"new_body"},{"id":2,"name":"S2","suppressed":false,"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,20],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"points":[{"fixed":true,"id":"origin","pos":[0,0]},{"id":"q0","pos":[20,15]}],"curves":[],"constraints":[]}},{"id":3,"name":"H3","suppressed":false,"type":"hole","position":[0,0,20],"direction":[0,0,-1],"diameter":"6.6","hole":{"type":"simple"},"depth":"23","points":{"sketch":2,"ids":["q0"]}},{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,20],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"points":[{"fixed":true,"id":"origin","pos":[0,0]},{"id":"q0","pos":[20.4,15]},{"id":"q1","pos":[42,20]}],"curves":[],"constraints":[]}},{"id":5,"name":"H5","suppressed":false,"type":"hole","position":[0,0,20],"direction":[0,0,-1],"diameter":"3.3","hole":{"type":"simple"},"depth":"6","points":{"sketch":4,"ids":["q0","q1"]},"thread":"M4"},{"id":6,"name":"B6","suppressed":false,"type":"box","corner":["40","18","17"],"length":"10","width":"10","height":"5","operation":"join"}]}
      ),
    ),
    ([47515.76], "an M4 thread does not fit a 6.60 mm hole; this hole takes M8"),
  )
}

///|
test "a thread does not fit its own recess" {
  @debug.assert_eq(
    taken_by(
      (
        #|{"format":"solidcraft/99","name":"n","units":"mm","next_id":9,"params":[],"features":[{"id":1,"name":"B1","suppressed":false,"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"15","operation":"new_body"},{"id":2,"name":"S2","suppressed":false,"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,15],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"points":[{"fixed":true,"id":"origin","pos":[0,0]},{"id":"q0","pos":[20,15]}],"curves":[],"constraints":[]}},{"id":3,"name":"H3","suppressed":false,"type":"hole","position":[0,0,15],"direction":[0,0,-1],"diameter":"3.7","hole":{"type":"simple"},"depth":"18","points":{"sketch":2,"ids":["q0"]}},{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,15],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"points":[{"fixed":true,"id":"origin","pos":[0,0]},{"id":"q0","pos":[20,15]},{"id":"q1","pos":[42,20]}],"curves":[],"constraints":[]}},{"id":5,"name":"H5","suppressed":false,"type":"hole","position":[0,0,15],"direction":[0,0,-1],"diameter":"3.3","hole":{"type":"counterbore","cb_diameter":"5.28","cb_depth":"2"},"depth":"18","points":{"sketch":4,"ids":["q0","q1"]},"thread":"M4"}]}
      ),
    ),
    ([35838.72], "an M4 thread does not fit a 5.28 mm hole; this hole takes M6"),
  )
}

///|
test "a tapped hole leaves no wall in a wider one" {
  @debug.assert_eq(
    taken_by(
      (
        #|{"format":"solidcraft/99","name":"n","units":"mm","next_id":9,"params":[],"features":[{"id":1,"name":"B1","suppressed":false,"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"20","operation":"new_body"},{"id":2,"name":"S2","suppressed":false,"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,20],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"points":[{"fixed":true,"id":"origin","pos":[0,0]},{"id":"q0","pos":[20,15]}],"curves":[],"constraints":[]}},{"id":3,"name":"H3","suppressed":false,"type":"hole","position":[0,0,20],"direction":[0,0,-1],"diameter":"9.5","hole":{"type":"simple"},"depth":"23","points":{"sketch":2,"ids":["q0"]}},{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,20],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"points":[{"fixed":true,"id":"origin","pos":[0,0]},{"id":"q0","pos":[20,15]},{"id":"q1","pos":[42,20]}],"curves":[],"constraints":[]}},{"id":5,"name":"H5","suppressed":false,"type":"hole","position":[0,0,20],"direction":[0,0,-1],"diameter":"8.5","hole":{"type":"countersink","cs_diameter":"15.3","cs_angle":"90"},"depth":"10","points":{"sketch":4,"ids":["q0","q1"]},"thread":"M10","thread_depth":"9"}]}
      ),
    ),
    (
      [46582.36],
      "the hole leaves no wall to thread: no Ø8.5 mm cylindrical wall is left around it, as when the part is narrower than the drill there",
    ),
  )
}

///|
test "a thread fits the older hole behind its recess" {
  @debug.assert_eq(
    taken_by(
      (
        #|{"format":"solidcraft/99","name":"n","units":"mm","next_id":9,"params":[],"features":[{"id":1,"name":"B1","suppressed":false,"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"20","operation":"new_body"},{"id":2,"name":"S2","suppressed":false,"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,20],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"points":[{"fixed":true,"id":"origin","pos":[0,0]},{"id":"q0","pos":[20,15]}],"curves":[],"constraints":[]}},{"id":3,"name":"H3","suppressed":false,"type":"hole","position":[0,0,20],"direction":[0,0,-1],"diameter":"6.5","hole":{"type":"simple"},"depth":"23","points":{"sketch":2,"ids":["q0"]}},{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,20],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"points":[{"fixed":true,"id":"origin","pos":[0,0]},{"id":"q0","pos":[20.4,15]},{"id":"q1","pos":[42,20]}],"curves":[],"constraints":[]}},{"id":5,"name":"H5","suppressed":false,"type":"hole","position":[0,0,20],"direction":[0,0,-1],"diameter":"5","hole":{"type":"countersink","cs_diameter":"9","cs_angle":"90"},"depth":"23","points":{"sketch":4,"ids":["q0","q1"]},"thread":"M6"}]}
      ),
    ),
    ([46885.03], ""),
  )
}

///|
test "a pick as near to one body as to another" {
  @debug.assert_eq(
    taken_by(
      (
        #|{"format":"solidcraft/99","name":"n","units":"mm","next_id":9,"params":[],"features":[{"id":1,"name":"B1","suppressed":false,"type":"box","corner":["0","0","0"],"length":"23.79","width":"41.3","height":"19.9","operation":"new_body","body_names":["A"]},{"id":2,"name":"B2","suppressed":false,"type":"box","corner":["27.09","0","0"],"length":"63.7","width":"41.3","height":"19.9","operation":"new_body","body_names":["B"]},{"id":3,"name":"X3","suppressed":false,"type":"fillet","edges":[[25.44,0,19.9]],"radius":"1","overflow":"keep_edges","turn":"auto"}]}
      ),
    ),
    (
      [19552.29, 52353.12],
      "Not rebuilt: a pick as near to an edge of one body as to one of another (pick the edge again) can't be rebuilt yet.",
    ),
  )
}
