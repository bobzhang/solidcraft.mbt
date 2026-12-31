// Threads on walls that a keyway, a slit or a flat opens, and threads that end at a shoulder: a
// cone, a step, an undercut or a neck. The app's answers.

///|
/// The one body's volume and area, to what a sweep's own surfaces give.
fn threaded_opening(
  features : Array[String],
  volume : Double,
  area : Double,
) -> Unit raise {
  let model = @build.Model::open(design(features))
  for f in model.features() {
    if f.reason() is Some(why) {
      fail("\{f.name}: \{why}")
    }
  }
  guard! model.bodies() is [shown]
  guard! shown.brep is Some(brep)
  let got = @tess.measure(brep)
  guard (got.volume - volume).abs() <= 1.0e-6 * volume &&
    (got.area - area).abs() <= 1.0e-5 * area else {
    fail("\{got.volume}, \{got.area}, not \{volume}, \{area}")
  }
}

///|
fn no_thread_there(features : Array[String], why : String) -> Unit raise {
  let model = @build.Model::open(design(features))
  let said = model.features().filter_map(f => f.reason())
  @debug.assert_eq(said, [why])
}

///|
test "a thread goes on over a keyway in a shaft" {
  threaded_opening(
    [
      (
        #|{"id":1,"name":"C1","suppressed":false,"type":"cylinder","base":[0,0,0],"axis":[0,0,1],"radius":"5","height":"24","operation":"new_body","body_names":["Body1"]}
      ),
      (
        #|{"id":2,"name":"X2","suppressed":false,"type":"box","corner":[3,-1.5,-1],"length":"5","width":"3","height":"30","operation":"cut","targets":["Body1"]}
      ),
      (
        #|{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[-0.8682408883346515,4.92403876506104,4],"face_names":["F1:side"],"designation":"M10","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"from":[-0.8682408883346515,4.92403876506104,0]}
      ),
    ],
    1458.3522529786972,
    1255.1421753090058,
  )
  threaded_opening(
    [
      (
        #|{"id":1,"name":"C1","suppressed":false,"type":"cylinder","base":[0,0,0],"axis":[0,0,1],"radius":"5","height":"24","operation":"new_body","body_names":["Body1"]}
      ),
      (
        #|{"id":2,"name":"X2","suppressed":false,"type":"box","corner":[3,-1.5,-1],"length":"5","width":"3","height":"30","operation":"cut","targets":["Body1"]}
      ),
      (
        #|{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[-0.8682408883346515,4.92403876506104,4],"face_names":["F1:side"],"designation":"M10","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"from":[-0.8682408883346515,4.92403876506104,0],"hand":"left"}
      ),
    ],
    1458.352252978696,
    1255.142174878414,
  )
  threaded_opening(
    [
      (
        #|{"id":1,"name":"C1","suppressed":false,"type":"cylinder","base":[0,0,0],"axis":[0,0,1],"radius":"5","height":"24","operation":"new_body","body_names":["Body1"]}
      ),
      (
        #|{"id":2,"name":"X2","suppressed":false,"type":"box","corner":[3,-1.5,-1],"length":"5","width":"3","height":"30","operation":"cut","targets":["Body1"]}
      ),
      (
        #|{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[-0.8682408883346515,4.92403876506104,4],"face_names":["F1:side"],"designation":"M10","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"from":[-0.8682408883346515,4.92403876506104,0],"tip":"both"}
      ),
    ],
    1450.448663942047,
    1221.9360527075492,
  )
}

///|
test "a thread goes on over a keyway in a bore" {
  threaded_opening(
    [
      (
        #|{"id":1,"name":"X1","suppressed":false,"type":"box","corner":[-12,-12,0],"length":"24","width":"24","height":"20","operation":"new_body","body_names":["Body1"]}
      ),
      (
        #|{"id":4,"name":"C4","suppressed":false,"type":"cylinder","base":[0,0,-1],"axis":[0,0,1],"radius":"4.25","height":"30","operation":"cut","targets":["Body1"]}
      ),
      (
        #|{"id":5,"name":"X5","suppressed":false,"type":"box","corner":[2,-1.5,-1],"length":"4","width":"3","height":"30","operation":"cut","targets":["Body1"]}
      ),
      (
        #|{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[-0.7380047550844537,4.185432950301884,4],"face_names":["F4:side"],"designation":"M10","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"from":[-0.7380047550844537,4.185432950301884,0]}
      ),
    ],
    10124.262333805587,
    3893.5124477294894,
  )
}

///|
test "a wall that a flat has cut into two pieces of one name is asked for again" {
  no_thread_there(
    [
      (
        #|{"id":1,"name":"C1","suppressed":false,"type":"cylinder","base":[0,0,0],"axis":[0,0,1],"radius":"5","height":"24","operation":"new_body","body_names":["Body1"]}
      ),
      (
        #|{"id":2,"name":"X2","suppressed":false,"type":"box","corner":[4.4,-10,-1],"length":"9","width":"20","height":"30","operation":"cut","targets":["Body1"]}
      ),
      (
        #|{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[-0.8682408883346515,4.92403876506104,4],"face_names":["F1:side"],"designation":"M10","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"from":[-0.8682408883346515,4.92403876506104,0]}
      ),
    ],
    "Thread: the reference `F1:side` no longer exists as it was picked; reselect it",
  )
}

///|
test "a thread runs out before a shoulder and into an undercut" {
  threaded_opening(
    [
      (
        #|{"id":1,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0.0,0.0],"fixed":false},{"id":"p2","pos":[2.39,0.0],"fixed":false},{"id":"p3","pos":[3.0,0.61],"fixed":false},{"id":"p4","pos":[3.0,10.0],"fixed":false},{"id":"p5","pos":[6.0,13.0],"fixed":false},{"id":"p6","pos":[6.0,15.0],"fixed":false},{"id":"p7","pos":[0.0,15.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":5,"b":6,"construction":false},{"id":"l6","type":"line","a":6,"b":7,"construction":false},{"id":"l7","type":"line","a":7,"b":1,"construction":false}],"constraints":[]}}
      ),
      (
        #|{"id":2,"name":"Rev1","suppressed":false,"type":"revolve","sketch":1,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true,"body_names":["Body1"]}
      ),
      (
        #|{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[3,0,-5.0],"face_names":["F2:side:l3"],"designation":"M6","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"from":[3,0,-0.61]}
      ),
    ],
    652.5306189545079,
    606.4471630558652,
  )
  threaded_opening(
    [
      (
        #|{"id":1,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0.0,0.0],"fixed":false},{"id":"p2","pos":[4.0,0.0],"fixed":false},{"id":"p3","pos":[4.0,14.0],"fixed":false},{"id":"p4","pos":[7.0,17.0],"fixed":false},{"id":"p5","pos":[7.0,19.0],"fixed":false},{"id":"p6","pos":[0.0,19.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":5,"b":6,"construction":false},{"id":"l6","type":"line","a":6,"b":1,"construction":false}],"constraints":[]}}
      ),
      (
        #|{"id":2,"name":"Rev1","suppressed":false,"type":"revolve","sketch":1,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true,"body_names":["Body1"]}
      ),
      (
        #|{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[4,0,-7.0],"face_names":["F2:side:l2"],"designation":"M8","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"from":[4,0,0]}
      ),
    ],
    1179.079398332591,
    958.9239415388536,
  )
  threaded_opening(
    [
      (
        #|{"id":1,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0.0,0.0],"fixed":false},{"id":"p2","pos":[2.39,0.0],"fixed":false},{"id":"p3","pos":[3.0,0.61],"fixed":false},{"id":"p4","pos":[3.0,10.0],"fixed":false},{"id":"p5","pos":[2.7,10.0],"fixed":false},{"id":"p6","pos":[2.7,11.5],"fixed":false},{"id":"p7","pos":[5.0,11.5],"fixed":false},{"id":"p8","pos":[5.0,15.0],"fixed":false},{"id":"p9","pos":[0.0,15.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":5,"b":6,"construction":false},{"id":"l6","type":"line","a":6,"b":7,"construction":false},{"id":"l7","type":"line","a":7,"b":8,"construction":false},{"id":"l8","type":"line","a":8,"b":9,"construction":false},{"id":"l9","type":"line","a":9,"b":1,"construction":false}],"constraints":[]}}
      ),
      (
        #|{"id":2,"name":"Rev1","suppressed":false,"type":"revolve","sketch":1,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true,"body_names":["Body1"]}
      ),
      (
        #|{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[3,0,-5.0],"face_names":["F2:side:l3"],"designation":"M6","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"from":[3,0,-0.61]}
      ),
    ],
    537.6582835759973,
    565.3731144732793,
  )
  threaded_opening(
    [
      (
        #|{"id":1,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0.0,0.0],"fixed":false},{"id":"p2","pos":[2.39,0.0],"fixed":false},{"id":"p3","pos":[3.0,0.61],"fixed":false},{"id":"p4","pos":[3.0,10.0],"fixed":false},{"id":"p5","pos":[2.7,10.0],"fixed":false},{"id":"p6","pos":[2.7,22.0],"fixed":false},{"id":"p7","pos":[0.0,22.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":5,"b":6,"construction":false},{"id":"l6","type":"line","a":6,"b":7,"construction":false},{"id":"l7","type":"line","a":7,"b":1,"construction":false}],"constraints":[]}}
      ),
      (
        #|{"id":2,"name":"Rev1","suppressed":false,"type":"revolve","sketch":1,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true,"body_names":["Body1"]}
      ),
      (
        #|{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[3,0,-5.0],"face_names":["F2:side:l3"],"designation":"M6","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"from":[3,0,-0.61]}
      ),
    ],
    503.2421360559212,
    522.2704632660274,
  )
}

///|
test "a thread cut toward the end it starts from" {
  threaded_opening(
    [
      (
        #|{"id":1,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0.0,0.0],"fixed":false},{"id":"p2","pos":[2.39,0.0],"fixed":false},{"id":"p3","pos":[3.0,0.61],"fixed":false},{"id":"p4","pos":[3.0,10.0],"fixed":false},{"id":"p5","pos":[6.0,8.5],"fixed":false},{"id":"p6","pos":[6.0,14.0],"fixed":false},{"id":"p7","pos":[0.0,14.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":5,"b":6,"construction":false},{"id":"l6","type":"line","a":6,"b":7,"construction":false},{"id":"l7","type":"line","a":7,"b":1,"construction":false}],"constraints":[]}}
      ),
      (
        #|{"id":2,"name":"Rev1","suppressed":false,"type":"revolve","sketch":1,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true,"body_names":["Body1"]}
      ),
      (
        #|{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[3,0,-5],"face_names":["F2:side:l3"],"designation":"M6","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"from":[3,0,-0.61]}
      ),
    ],
    753.9704794658289,
    704.1458408205579,
  )
  threaded_opening(
    [
      (
        #|{"id":1,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0.0,0.0],"fixed":false},{"id":"p2","pos":[2.39,0.0],"fixed":false},{"id":"p3","pos":[3.0,0.61],"fixed":false},{"id":"p4","pos":[3.0,10.0],"fixed":false},{"id":"p5","pos":[6.0,8.5],"fixed":false},{"id":"p6","pos":[6.0,14.0],"fixed":false},{"id":"p7","pos":[0.0,14.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":5,"b":6,"construction":false},{"id":"l6","type":"line","a":6,"b":7,"construction":false},{"id":"l7","type":"line","a":7,"b":1,"construction":false}],"constraints":[]}}
      ),
      (
        #|{"id":2,"name":"Rev1","suppressed":false,"type":"revolve","sketch":1,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true,"body_names":["Body1"]}
      ),
      (
        #|{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[3,0,-5],"face_names":["F2:side:l3"],"designation":"M6","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"from":[3,0,-0.61],"length":"6 mm"}
      ),
    ],
    769.5158587555193,
    678.3160147390607,
  )
}

///|
test "a thread beside a boss on its end" {
  threaded_opening(
    [
      (
        #|{"id":1,"name":"Under","suppressed":false,"operation":"new_body","body_names":["Body1"],"type":"box","corner":[-20,-20,-6],"length":"40","width":"40","height":"8"}
      ),
      (
        #|{"id":5,"name":"Boss","suppressed":false,"type":"cylinder","base":[0,0,2],"axis":[0,0,1],"radius":"5","height":"26","operation":"join","targets":["Body1"]}
      ),
      (
        #|{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[5,0,20],"face_names":["F5:side"],"designation":"M10","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"from":[5,0,28]}
      ),
    ],
    14493.679795004542,
    5692.220060007284,
  )
  threaded_opening(
    [
      (
        #|{"id":1,"name":"Under","suppressed":false,"operation":"new_body","body_names":["Body1"],"type":"cylinder","base":[0,0,0],"axis":[0.2,0,1],"radius":"20","height":"6"}
      ),
      (
        #|{"id":5,"name":"Boss","suppressed":false,"type":"cylinder","base":[0,0,2],"axis":[0,0,1],"radius":"5","height":"26","operation":"join","targets":["Body1"]}
      ),
      (
        #|{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[5,0,20],"face_names":["F5:side"],"designation":"M10","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"from":[5,0,28]}
      ),
    ],
    8959.757337899646,
    4317.020712301943,
  )
  threaded_opening(
    [
      (
        #|{"id":1,"name":"Under","suppressed":false,"operation":"new_body","body_names":["Body1"],"type":"cylinder","base":[0,-20,0],"axis":[0,1,0],"radius":"10","height":"40"}
      ),
      (
        #|{"id":5,"name":"Boss","suppressed":false,"type":"cylinder","base":[0,0,2],"axis":[0,0,1],"radius":"5","height":"26","operation":"join","targets":["Body1"]}
      ),
      (
        #|{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[5,0,20],"face_names":["F5:side"],"designation":"M10","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"from":[5,0,28]}
      ),
    ],
    13755.190024509928,
    4010.1154021559973,
  )
}

///|
test "only a shoulder that stays beyond the wall's end takes the whole groove: a plate does, a slanted one and a round body don't" {
  threaded_opening(
    [
      (
        #|{"id":1,"name":"X1","suppressed":false,"type":"box","corner":[-20,-20,-6],"length":"40","width":"40","height":"8","operation":"new_body","body_names":["Body1"]}
      ),
      (
        #|{"id":2,"name":"X2","suppressed":false,"type":"cylinder","base":[0,0,2],"axis":[0,0,1],"radius":"5","height":"26","operation":"join","targets":["Body1"]}
      ),
      (
        #|{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[5.0,0.0,20],"face_names":["F2:side"],"designation":"M10","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true}
      ),
    ],
    14493.679795004542,
    5692.220060007284,
  )
  threaded_opening(
    [
      (
        #|{"id":1,"name":"X1","suppressed":false,"type":"cylinder","base":[0,0,0],"axis":[0.2,0,1],"radius":"20","height":"6","operation":"new_body","body_names":["Body1"]}
      ),
      (
        #|{"id":2,"name":"X2","suppressed":false,"type":"cylinder","base":[0,0,2],"axis":[0,0,1],"radius":"5","height":"26","operation":"join","targets":["Body1"]}
      ),
      (
        #|{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[5.0,0.0,20],"face_names":["F2:side"],"designation":"M10","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true}
      ),
    ],
    8959.757337899646,
    4317.020712301943,
  )
  threaded_opening(
    [
      (
        #|{"id":1,"name":"X1","suppressed":false,"type":"cylinder","base":[0,-20,0],"axis":[0,1,0],"radius":"10","height":"40","operation":"new_body","body_names":["Body1"]}
      ),
      (
        #|{"id":2,"name":"X2","suppressed":false,"type":"cylinder","base":[0,0,2],"axis":[0,0,1],"radius":"5","height":"26","operation":"join","targets":["Body1"]}
      ),
      (
        #|{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[5.0,0.0,20],"face_names":["F2:side"],"designation":"M10","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true}
      ),
    ],
    13755.190024509928,
    4010.1154021559973,
  )
}

///|
/// The one body's volume, and what is said of the thread.
fn thread_at_chamfer(text : String) -> (Double, Array[String]) raise {
  let model = @build.Model::open(@utf8.encode(text))
  guard! model.features() is [.., thread]
  guard! thread.reason() is None
  guard! model.bodies() is [shown]
  guard! shown.brep is Some(brep)
  (@tess.measure(brep).volume, thread.notes.copy())
}

///|
test "a modelled thread's chamfer behind a wider one of the end, as in SolidCraft 0.70" {
  let designs : Array[(String, Double)] = [
    (
      (
        #|{"format":"solidcraft/99","name":"m_0.30","units":"mm","params":[],"features":[{"id":1,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0.0,0.0],"fixed":false},{"id":"p2","pos":[2.7,0.0],"fixed":false},{"id":"p3","pos":[3.0,0.3],"fixed":false},{"id":"p4","pos":[3.0,10],"fixed":false},{"id":"p5","pos":[3,11],"fixed":false},{"id":"p6","pos":[3,15],"fixed":false},{"id":"p7","pos":[0.0,15],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":5,"b":6,"construction":false},{"id":"l6","type":"line","a":6,"b":7,"construction":false},{"id":"l7","type":"line","a":7,"b":1,"construction":false}],"constraints":[]}},{"id":2,"name":"Rev1","suppressed":false,"type":"revolve","sketch":1,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true,"body_names":["Body1"]},{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[3,0,-5.0],"face_names":["F2:side:l3"],"designation":"M6","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"from":[3,0,-0.3],"tip":"start"}],"next_id":50}
      ),
      343.184328345,
    ),
    (
      (
        #|{"format":"solidcraft/99","name":"m_0.50","units":"mm","params":[],"features":[{"id":1,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0.0,0.0],"fixed":false},{"id":"p2","pos":[2.5,0.0],"fixed":false},{"id":"p3","pos":[3.0,0.5],"fixed":false},{"id":"p4","pos":[3.0,10],"fixed":false},{"id":"p5","pos":[3,11],"fixed":false},{"id":"p6","pos":[3,15],"fixed":false},{"id":"p7","pos":[0.0,15],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":5,"b":6,"construction":false},{"id":"l6","type":"line","a":6,"b":7,"construction":false},{"id":"l7","type":"line","a":7,"b":1,"construction":false}],"constraints":[]}},{"id":2,"name":"Rev1","suppressed":false,"type":"revolve","sketch":1,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true,"body_names":["Body1"]},{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[3,0,-5.0],"face_names":["F2:side:l3"],"designation":"M6","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"from":[3,0,-0.5],"tip":"start"}],"next_id":50}
      ),
      342.067098094,
    ),
    (
      (
        #|{"format":"solidcraft/99","name":"m_1.00","units":"mm","params":[],"features":[{"id":1,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0.0,0.0],"fixed":false},{"id":"p2","pos":[2.0,0.0],"fixed":false},{"id":"p3","pos":[3.0,1.0],"fixed":false},{"id":"p4","pos":[3.0,10],"fixed":false},{"id":"p5","pos":[3,11],"fixed":false},{"id":"p6","pos":[3,15],"fixed":false},{"id":"p7","pos":[0.0,15],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":5,"b":6,"construction":false},{"id":"l6","type":"line","a":6,"b":7,"construction":false},{"id":"l7","type":"line","a":7,"b":1,"construction":false}],"constraints":[]}},{"id":2,"name":"Rev1","suppressed":false,"type":"revolve","sketch":1,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true,"body_names":["Body1"]},{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[3,0,-5.0],"face_names":["F2:side:l3"],"designation":"M6","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"from":[3,0,-1.0],"tip":"start"}],"next_id":50}
      ),
      338.569859528,
    ),
    (
      (
        #|{"format":"solidcraft/99","name":"m_0.30","units":"mm","params":[],"features":[{"id":1,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[2.8,0.0],"fixed":false},{"id":"p2","pos":[10.0,0.0],"fixed":false},{"id":"p3","pos":[10.0,15.0],"fixed":false},{"id":"p4","pos":[2.5,15.0],"fixed":false},{"id":"p5","pos":[2.5,0.3],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":5,"b":1,"construction":false}],"constraints":[]}},{"id":2,"name":"Rev1","suppressed":false,"type":"revolve","sketch":1,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true,"body_names":["Body1"]},{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[2.5,0,-7.0],"face_names":["F2:side:l4"],"designation":"M6","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"tip":"start","from":[2.5,0,-0.3]}],"next_id":50}
      ),
      4366.46709567,
    ),
    (
      (
        #|{"format":"solidcraft/99","name":"m_0.40","units":"mm","params":[],"features":[{"id":1,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[2.9,0.0],"fixed":false},{"id":"p2","pos":[10.0,0.0],"fixed":false},{"id":"p3","pos":[10.0,15.0],"fixed":false},{"id":"p4","pos":[2.5,15.0],"fixed":false},{"id":"p5","pos":[2.5,0.4],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":5,"b":1,"construction":false}],"constraints":[]}},{"id":2,"name":"Rev1","suppressed":false,"type":"revolve","sketch":1,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true,"body_names":["Body1"]},{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[2.5,0,-7.0],"face_names":["F2:side:l4"],"designation":"M6","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"tip":"start","from":[2.5,0,-0.4]}],"next_id":50}
      ),
      4365.25200262,
    ),
    (
      (
        #|{"format":"solidcraft/99","name":"m_1.20","units":"mm","params":[],"features":[{"id":1,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[3.7,0.0],"fixed":false},{"id":"p2","pos":[10.0,0.0],"fixed":false},{"id":"p3","pos":[10.0,15.0],"fixed":false},{"id":"p4","pos":[2.5,15.0],"fixed":false},{"id":"p5","pos":[2.5,1.2],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":5,"b":1,"construction":false}],"constraints":[]}},{"id":2,"name":"Rev1","suppressed":false,"type":"revolve","sketch":1,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true,"body_names":["Body1"]},{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[2.5,0,-7.0],"face_names":["F2:side:l4"],"designation":"M6","modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"tip":"start","from":[2.5,0,-1.2]}],"next_id":50}
      ),
      4356.09895175,
    ),
  ]
  for one in designs {
    let (volume, notes) = thread_at_chamfer(one.0)
    assert_true((volume - one.1).abs() < 1.0e-6 * one.1)
    @debug.assert_eq(notes, [])
  }
}

///|
test "a noted thread leaves an end that has a wider chamfer already, and says so" {
  let designs = [
    (
      #|{"format":"solidcraft/99","name":"c_1.00","units":"mm","params":[],"features":[{"id":1,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0.0,0.0],"fixed":false},{"id":"p2","pos":[2.0,0.0],"fixed":false},{"id":"p3","pos":[3.0,1.0],"fixed":false},{"id":"p4","pos":[3.0,10],"fixed":false},{"id":"p5","pos":[3,11],"fixed":false},{"id":"p6","pos":[3,15],"fixed":false},{"id":"p7","pos":[0.0,15],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":5,"b":6,"construction":false},{"id":"l6","type":"line","a":6,"b":7,"construction":false},{"id":"l7","type":"line","a":7,"b":1,"construction":false}],"constraints":[]}},{"id":2,"name":"Rev1","suppressed":false,"type":"revolve","sketch":1,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true,"body_names":["Body1"]},{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[3,0,-5.0],"face_names":["F2:side:l3"],"designation":"M6","modeled":false,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"from":[3,0,-1.0],"tip":"start"}],"next_id":50}
    ),
    (
      #|{"format":"solidcraft/99","name":"c_1.20","units":"mm","params":[],"features":[{"id":1,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[3.7,0.0],"fixed":false},{"id":"p2","pos":[10.0,0.0],"fixed":false},{"id":"p3","pos":[10.0,15.0],"fixed":false},{"id":"p4","pos":[2.5,15.0],"fixed":false},{"id":"p5","pos":[2.5,1.2],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":5,"construction":false},{"id":"l5","type":"line","a":5,"b":1,"construction":false}],"constraints":[]}},{"id":2,"name":"Rev1","suppressed":false,"type":"revolve","sketch":1,"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg","operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true,"body_names":["Body1"]},{"id":9,"name":"Thread","suppressed":false,"type":"thread","face":[2.5,0,-7.0],"face_names":["F2:side:l4"],"designation":"M6","modeled":false,"continuous_flanks":true,"cone_tip":true,"start_on_face":true,"tip":"start","from":[2.5,0,-1.2]}],"next_id":50}
    ),
  ]
  for text in designs {
    @debug.assert_eq(thread_at_chamfer(text).1, [
      "the M6 thread's chamfer was not cut at an end that has a wider one already: SolidCraft 0.70 cuts it again behind that one",
    ])
  }
}
