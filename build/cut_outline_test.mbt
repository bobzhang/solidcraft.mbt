// Sketches that hold where they go through a body, whose first box has been made longer or not
// since. The numbers are the web app's, 0.70.0, for the same files.

///|
fn cut_model(text : String) -> @build.Model raise {
  @build.Model::open(@utf8.encode(text))
}

///|
/// What is said of the design's one sketch.
fn sketch_notes(model : @build.Model) -> Array[String] raise {
  guard model.features().iter().find_first(f => f.kind == "sketch") is Some(f) else {
    fail("no sketch")
  }
  f.notes
}

///|
/// The volume and the area of what was extruded from the sketch.
fn cut_raised(
  model : @build.Model,
  volume : Double,
  area : Double,
) -> Unit raise {
  guard model.own_bodies().iter().find_first(b => b.name == "Raised")
    is Some(body) &&
    body.shape.brep is Some(brep) else {
    fail("nothing was extruded")
  }
  assert_eq(body.not_final, [])
  let (v, a) = @boolean.measure(brep)
  if (v - volume).abs() > 1.0e-7 * volume || (a - area).abs() > 1.0e-7 * area {
    fail("\{v} \{a}, not \{volume} \{area}")
  }
}

///|
/// Where the sketch's points are, without the origin.
fn cut_points(model : @build.Model) -> Array[(Double, Double)] raise {
  guard model.features().iter().find_first(f => f.kind == "sketch") is Some(f) &&
    model.sketch_now(f.id) is Some(sketch) else {
    fail("no sketch")
  }
  let r = (v : Double) => (v * 1.0e6).round() / 1.0e6 + 0.0
  sketch.points[1:].map(p => (r(p.pos.x), r(p.pos.y)))
}

///|
test "a body that is where it was" {
  let text =
    #|{"format":"solidcraft/99","name":"Untitled","units":"mm","params":[],"features":[{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[0,0,0],"length":"40","width":"30","height":"20","operation":"new_body"},{"id":2,"name":"Cylinder1","suppressed":false,"param_names":["d4","d5"],"name_kept_by":[],"type":"cylinder","base":[20,15,-5],"axis":[0,0,1],"radius":"5","height":"40","operation":"cut"},{"id":3,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,10],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[40,30],"fixed":true,"link":"j1"},{"id":"p2","pos":[0,30],"fixed":true,"link":"j1"},{"id":"p3","pos":[0,0],"fixed":true,"link":"j1"},{"id":"p4","pos":[40,0],"fixed":true,"link":"j1"},{"id":"p5","pos":[20,15],"fixed":true,"link":"j1"}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"link":"j1"},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"link":"j1"},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"link":"j1"},{"id":"l4","type":"line","a":4,"b":1,"construction":false,"link":"j1"},{"id":"c1","type":"circle","c":5,"r":5.000000000000002,"construction":false,"link":"j1"}],"constraints":[],"links":[{"id":"j1","kind":"intersect","source":{"type":"body","body":"Body1"},"curve_edges":["F1:+y","F1:-x","F1:-y","F1:+x","F2:side"]}],"counters":{"c":1,"j":1,"l":4,"p":5}}},{"id":4,"name":"Extrude4","suppressed":false,"type":"extrude","sketch":3,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"5"},"operation":"new_body","body_names":["Raised"]}],"next_id":5,"reserved_body_names":["Body1"],"next_component_color_index":0}
  let model = cut_model(text)
  cut_raised(model, 6000, 3100)
  assert_eq(sketch_notes(model), [])
}

///|
test "a body that is longer" {
  let text =
    #|{"format":"solidcraft/99","name":"Untitled","units":"mm","params":[],"features":[{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[0,0,0],"length":"50","width":"30","height":"20","operation":"new_body"},{"id":2,"name":"Cylinder1","suppressed":false,"param_names":["d4","d5"],"name_kept_by":[],"type":"cylinder","base":[20,15,-5],"axis":[0,0,1],"radius":"5","height":"40","operation":"cut"},{"id":3,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,10],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[40,30],"fixed":true,"link":"j1"},{"id":"p2","pos":[0,30],"fixed":true,"link":"j1"},{"id":"p3","pos":[0,0],"fixed":true,"link":"j1"},{"id":"p4","pos":[40,0],"fixed":true,"link":"j1"},{"id":"p5","pos":[20,15],"fixed":true,"link":"j1"}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"link":"j1"},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"link":"j1"},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"link":"j1"},{"id":"l4","type":"line","a":4,"b":1,"construction":false,"link":"j1"},{"id":"c1","type":"circle","c":5,"r":5.000000000000002,"construction":false,"link":"j1"}],"constraints":[],"links":[{"id":"j1","kind":"intersect","source":{"type":"body","body":"Body1"},"curve_edges":["F1:+y","F1:-x","F1:-y","F1:+x","F2:side"]}],"counters":{"c":1,"j":1,"l":4,"p":5}}},{"id":4,"name":"Extrude4","suppressed":false,"type":"extrude","sketch":3,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"5"},"operation":"new_body","body_names":["Raised"]}],"next_id":5,"reserved_body_names":["Body1"],"next_component_color_index":0}
  let model = cut_model(text)
  cut_raised(model, 7500, 3800)
  assert_eq(sketch_notes(model), [])
}

///|
test "a body with rounded edges that is longer" {
  let text =
    #|{"format":"solidcraft/99","name":"Untitled","units":"mm","params":[],"features":[{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[0,0,0],"length":"50","width":"30","height":"20","operation":"new_body"},{"id":2,"name":"Fillet1","suppressed":false,"param_names":["d4"],"edge_refs":[{"dir":[0,0,1],"min":[0,0,0],"max":[40,30,20]},{"dir":[0,0,1],"min":[0,0,0],"max":[40,30,20]}],"edge_names":["F1:-x|F1:-y","F1:+x|F1:+y"],"type":"fillet","edges":[[0,0,10],[40,30,10]],"radius":"4","turn":"auto","overflow":"keep_edges"},{"id":3,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,10],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[36,30],"fixed":true,"link":"j1"},{"id":"p2","pos":[0,30],"fixed":true,"link":"j1"},{"id":"p3","pos":[0,4],"fixed":true,"link":"j1"},{"id":"p4","pos":[4,0],"fixed":true,"link":"j1"},{"id":"p5","pos":[40,0],"fixed":true,"link":"j1"},{"id":"p6","pos":[40,26],"fixed":true,"link":"j1"},{"id":"p7","pos":[4,4],"fixed":true,"link":"j1"},{"id":"p8","pos":[35.99999999999997,25.999999999999982],"fixed":true,"link":"j1"}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"link":"j1"},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"link":"j1"},{"id":"l3","type":"line","a":4,"b":5,"construction":false,"link":"j1"},{"id":"l4","type":"line","a":5,"b":6,"construction":false,"link":"j1"},{"id":"a1","type":"arc","c":7,"a":3,"b":4,"construction":false,"link":"j1"},{"id":"a2","type":"arc","c":8,"a":6,"b":1,"construction":false,"link":"j1"}],"constraints":[],"links":[{"id":"j1","kind":"intersect","source":{"type":"body","body":"Body1"},"curve_edges":["F1:+y","F1:-x","F1:-y","F1:+x","F2:blend(F1:-x|F1:-y)","F2:blend(F1:+x|F1:+y)"]}],"counters":{"a":2,"j":1,"l":4,"p":8}}},{"id":4,"name":"Extrude4","suppressed":false,"type":"extrude","sketch":3,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"5"},"operation":"new_body","body_names":["Raised"]}],"next_id":5,"reserved_body_names":["Body1"],"next_component_color_index":0}
  let model = cut_model(text)
  cut_raised(model, 7465.66370614, 3769.09733553)
  assert_eq(sketch_notes(model), [])
}

///|
test "a body on a slanted sketch" {
  let text =
    #|{"format":"solidcraft/99","name":"Untitled","units":"mm","params":[],"features":[{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[0,0,0],"length":"50","width":"30","height":"20","operation":"new_body"},{"id":2,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,10],"x_dir":[1,0,0],"y_dir":[0,0.8,0.6]}},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0,16.66666666666667],"fixed":true,"link":"j1"},{"id":"p2","pos":[0,0],"fixed":true,"link":"j1"},{"id":"p3","pos":[40,7.105427357601002e-16],"fixed":true,"link":"j1"},{"id":"p4","pos":[40,16.66666666666667],"fixed":true,"link":"j1"}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"link":"j1"},{"id":"l2","type":"line","a":3,"b":4,"construction":false,"link":"j1"},{"id":"l3","type":"line","a":1,"b":4,"construction":false,"link":"j1"},{"id":"l4","type":"line","a":3,"b":2,"construction":false,"link":"j1"}],"constraints":[],"links":[{"id":"j1","kind":"intersect","source":{"type":"body","body":"Body1"},"curve_edges":["F1:-x","F1:+x","F1:+z","F1:-y"]}],"counters":{"j":1,"l":4,"p":4}}},{"id":3,"name":"Extrude3","suppressed":false,"type":"extrude","sketch":2,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"5"},"operation":"new_body","body_names":["Raised"]}],"next_id":4,"reserved_body_names":["Body1"],"next_component_color_index":0}
  let model = cut_model(text)
  cut_raised(model, 4166.66666667, 2333.33333333)
  assert_eq(sketch_notes(model), [])
}

///|
test "a face that moved" {
  let text =
    #|{"format":"solidcraft/99","name":"Untitled","units":"mm","params":[],"features":[{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[0,0,0],"length":"50","width":"30","height":"20","operation":"new_body"},{"id":2,"name":"Cylinder1","suppressed":false,"param_names":["d4","d5"],"name_kept_by":[],"type":"cylinder","base":[20,15,-5],"axis":[0,0,1],"radius":"5","height":"40","operation":"cut"},{"id":3,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,10],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[40,30],"fixed":true,"link":"j1"},{"id":"p2","pos":[40,0],"fixed":true,"link":"j1"}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"link":"j1"}],"constraints":[],"links":[{"id":"j1","kind":"intersect","source":{"type":"face","body":"Body1","at":[40,10,10]},"face_name":"F1:+x","curve_edges":["F1:+x"]}],"counters":{"j":1,"l":1,"p":2}}}],"next_id":5,"reserved_body_names":["Body1"],"next_component_color_index":0}
  let model = cut_model(text)
  assert_eq(sketch_notes(model), [])
  assert_eq(cut_points(model), [(50.0, 30.0), (50.0, 0.0)])
}

///|
test "an edge that moved" {
  let text =
    #|{"format":"solidcraft/99","name":"Untitled","units":"mm","params":[],"features":[{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[0,0,0],"length":"50","width":"30","height":"20","operation":"new_body"},{"id":2,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,10],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[40,30],"fixed":true,"link":"j1"}],"curves":[],"constraints":[],"links":[{"id":"j1","kind":"intersect","source":{"type":"edge","body":"Body1","at":[40,30,10]},"edge_name":"F1:+x|F1:+y"}],"counters":{"j":1,"p":1}}}],"next_id":4,"reserved_body_names":["Body1"],"next_component_color_index":0}
  let model = cut_model(text)
  assert_eq(sketch_notes(model), [])
  assert_eq(cut_points(model), [(50.0, 30.0)])
}

///|
test "a hole cut open that is closed now" {
  let text =
    #|{"format":"solidcraft/99","name":"Untitled","units":"mm","params":[],"features":[{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[0,0,0],"length":"50","width":"30","height":"20","operation":"new_body"},{"id":2,"name":"Cylinder1","suppressed":false,"param_names":["d4","d5"],"name_kept_by":[],"type":"cylinder","base":[40,15,-5],"axis":[0,0,1],"radius":"6","height":"40","operation":"cut"},{"id":3,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,10],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[40,30],"fixed":true,"link":"j1"},{"id":"p2","pos":[0,30],"fixed":true,"link":"j1"},{"id":"p3","pos":[0,0],"fixed":true,"link":"j1"},{"id":"p4","pos":[40,0],"fixed":true,"link":"j1"},{"id":"p5","pos":[40,8.999999999999991],"fixed":true,"link":"j1"},{"id":"p6","pos":[40,21],"fixed":true,"link":"j1"},{"id":"p7","pos":[39.99999999999999,15.000000000000005],"fixed":true,"link":"j1"}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"link":"j1"},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"link":"j1"},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"link":"j1"},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"link":"j1"},{"id":"l5","type":"line","a":6,"b":1,"construction":false,"link":"j1"},{"id":"a1","type":"arc","c":7,"a":6,"b":5,"construction":false,"link":"j1"}],"constraints":[],"links":[{"id":"j1","kind":"intersect","source":{"type":"body","body":"Body1"},"curve_edges":["F1:+y","F1:-x","F1:-y","F1:+x#[F1:-y]","F1:+x#[F1:+y]","F2:side"]}],"counters":{"a":1,"j":1,"l":5,"p":7}}},{"id":4,"name":"Extrude4","suppressed":false,"type":"extrude","sketch":3,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"5"},"operation":"new_body","body_names":["Raised"]}],"next_id":5,"reserved_body_names":["Body1"],"next_component_color_index":0}
  let model = cut_model(text)
  assert_eq(sketch_notes(model), [
    "the face or outlines it was drawn on are not as they were saved; it is drawn as it was saved",
  ])
}

///|
test "the outline of a whole body can't be compared" {
  let text =
    #|{"format":"solidcraft/99","name":"Untitled","units":"mm","params":[],"features":[{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[0,0,0],"length":"50","width":"30","height":"20","operation":"new_body"},{"id":2,"name":"Cylinder1","suppressed":false,"param_names":["d4","d5"],"name_kept_by":[],"type":"cylinder","base":[20,15,-5],"axis":[0,0,1],"radius":"5","height":"40","operation":"cut"},{"id":3,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,40],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0,30],"fixed":true,"link":"j1"},{"id":"p2","pos":[0,0],"fixed":true,"link":"j1"},{"id":"p3","pos":[40,0],"fixed":true,"link":"j1"},{"id":"p4","pos":[40,30],"fixed":true,"link":"j1"},{"id":"p5","pos":[20,15],"fixed":true,"link":"j1"}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"link":"j1"},{"id":"l2","type":"line","a":2,"b":3,"construction":false,"link":"j1"},{"id":"l3","type":"line","a":3,"b":4,"construction":false,"link":"j1"},{"id":"l4","type":"line","a":4,"b":1,"construction":false,"link":"j1"},{"id":"c1","type":"circle","c":5,"r":5.000000000000002,"construction":false,"link":"j1"}],"constraints":[],"links":[{"id":"j1","kind":"project","source":{"type":"body","body":"Body1"}}],"counters":{"c":1,"j":1,"l":4,"p":5}}},{"id":4,"name":"Extrude4","suppressed":false,"type":"extrude","sketch":3,"profiles":{"type":"all"},"extent":{"convention":"total_distance","direction":"positive","distance":"5"},"operation":"new_body","body_names":["Raised"]}],"next_id":5,"reserved_body_names":["Body1"],"next_component_color_index":0}
  let model = cut_model(text)
  assert_eq(sketch_notes(model), [
    "its outline of `Body1` is shown as it was saved: whether the body has changed since isn't checked here",
  ])
}

///|
test "an edge included in space can't be compared" {
  let text =
    #|{"format":"solidcraft/99","name":"Untitled","units":"mm","params":[],"features":[{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[0,0,0],"length":"50","width":"30","height":"20","operation":"new_body"},{"id":2,"name":"Cylinder1","suppressed":false,"param_names":["d4","d5"],"name_kept_by":[],"type":"cylinder","base":[20,15,-5],"axis":[0,0,1],"radius":"5","height":"40","operation":"cut"},{"id":3,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,10],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true}],"curves":[],"constraints":[],"links":[{"id":"j1","kind":"include","source":{"type":"edge","body":"Body1","at":[20,0,20]},"edge_name":"F1:+z|F1:-y"}],"wires":[{"id":"w1","pts":[[0,0,20],[40,0,20]],"space":"component","link":"j1","exact":[{"curve":{"kind":"line","start":[0,0,20],"end":[40,0,20]},"interval":[0,1]}]}],"counters":{"j":1,"w":1}}}],"next_id":5,"reserved_body_names":["Body1"],"next_component_color_index":0}
  let model = cut_model(text)
  assert_eq(sketch_notes(model), [
    "its outline of `Body1` is shown as it was saved: whether the body has changed since isn't checked here",
  ])
}

///|
test "an edge included in the sketch that is longer" {
  let text =
    #|{"format":"solidcraft/99","name":"Untitled","units":"mm","params":[],"features":[{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[0,0,0],"length":"50","width":"30","height":"20","operation":"new_body"},{"id":2,"name":"Cylinder1","suppressed":false,"param_names":["d4","d5"],"name_kept_by":[],"type":"cylinder","base":[20,15,-5],"axis":[0,0,1],"radius":"5","height":"40","operation":"cut"},{"id":3,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,20],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0,0],"fixed":true,"link":"j1"},{"id":"p2","pos":[40,0],"fixed":true,"link":"j1"}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"link":"j1"}],"constraints":[],"links":[{"id":"j1","kind":"include","source":{"type":"edge","body":"Body1","at":[20,0,20]},"edge_name":"F1:+z|F1:-y"}],"counters":{"j":1,"l":1,"p":2}}}],"next_id":5,"reserved_body_names":["Body1"],"next_component_color_index":0}
  let model = cut_model(text)
  assert_eq(sketch_notes(model), [
    "the face or outlines it was drawn on are not as they were saved; it is drawn as it was saved",
  ])
}

///|
test "an edge included in the sketch that is where it was" {
  let text =
    #|{"format":"solidcraft/99","name":"Untitled","units":"mm","params":[],"features":[{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[0,0,0],"length":"40","width":"30","height":"20","operation":"new_body"},{"id":2,"name":"Cylinder1","suppressed":false,"param_names":["d4","d5"],"name_kept_by":[],"type":"cylinder","base":[20,15,-5],"axis":[0,0,1],"radius":"5","height":"40","operation":"cut"},{"id":3,"name":"Sketch1","suppressed":false,"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,20],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[0,0],"fixed":true,"link":"j1"},{"id":"p2","pos":[40,0],"fixed":true,"link":"j1"}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false,"link":"j1"}],"constraints":[],"links":[{"id":"j1","kind":"include","source":{"type":"edge","body":"Body1","at":[20,0,20]},"edge_name":"F1:+z|F1:-y"}],"counters":{"j":1,"l":1,"p":2}}}],"next_id":5,"reserved_body_names":["Body1"],"next_component_color_index":0}
  let model = cut_model(text)
  assert_eq(sketch_notes(model), [])
}
