// What a saved name means among a body's edges, with the circles SolidCraft 0.70.0 measures on them.

///|
let rounded_box : String =
  #|{"format":"solidcraft/99","name":"f300290","units":"mm","params":[],"features":[
  #|{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[0.0,0.0,0.0],"length":"57","width":"36","height":"10","operation":"new_body"},
  #|{"id":2,"name":"Fillet1","suppressed":false,"param_names":["d4"],"edge_names":["F1:+x|F1:+y"],"type":"fillet","edges":[[57.0,36.0,5.0]],"radius":"2","turn":"auto","overflow":"keep_edges"}],"next_id":3,"next_component_color_index":0}

///|
let drilled_slab : String =
  #|{"format":"solidcraft/99","name":"f200435","units":"mm","params":[],"features":[
  #|{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[0.0,0.0,0.0],"length":"39","width":"43","height":"8","operation":"new_body"},
  #|{"id":2,"name":"Split1","suppressed":false,"body_names":["Body1 (1)"],"param_names":["d4"],"type":"split","body":"Body1","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"7"}},
  #|{"id":3,"name":"Cylinder1","suppressed":false,"param_names":["d5","d6"],"name_kept_by":[],"type":"cylinder","base":[8.0,5.5,5.0],"axis":[0.0,0.0,1.0],"radius":"5","height":"17","operation":"cut"},
  #|{"id":4,"name":"Split2","suppressed":false,"body_names":["Body1 (1) (1)"],"param_names":["d7"],"type":"split","body":"Body1 (1)","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"3"}}],"next_id":5,"next_component_color_index":0}

///|
let drafted_and_drilled : String =
  #|{"format":"solidcraft/99","name":"f3131","units":"mm","params":[],"features":[
  #|{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2","d3"],"type":"box","corner":[0.0,0.0,0.0],"length":"52","width":"36","height":"17","operation":"new_body"},
  #|{"id":2,"name":"Draft1","suppressed":false,"param_names":["d4"],"face_names":["F1:+x"],"type":"draft","faces":[[52.0,12.0,5.667]],"angle":"5 deg","neutral":{"type":"origin","name":"XY"},"pull":[0.0,0.0,1.0],"body":"Body1"},
  #|{"id":3,"name":"Cylinder1","suppressed":false,"param_names":["d5","d6"],"name_kept_by":[],"type":"cylinder","base":[0.0,17.0,3.5],"axis":[0.0,0.0,1.0],"radius":"9","height":"4","operation":"intersect"}],"next_id":4,"next_component_color_index":0}

///|
fn edges_of(text : String, name : String) -> @build.NamedEdges raise {
  let model = @build.Model::open(@utf8.encode(text))
  guard body(model, name).named_edges() is Some(named) else { fail("no edges") }
  named
}

///|
fn only(named : @build.NamedEdges, name : String) -> Int32 raise {
  guard named.find(name) is One(i, ..) else { fail("not one edge: \{name}") }
  i
}

///|
test "every edge is found by its own name" {
  for
    one in [
      (rounded_box, "Body1"),
      (drilled_slab, "Body1"),
      (drilled_slab, "Body1 (1)"),
      (drafted_and_drilled, "Body1"),
    ] {
    let named = edges_of(one.0, one.1)
    assert_true(named.count() > 0)
    for i in 0..<named.count() {
      assert_eq(only(named, named.name(i)), i)
      assert_true(named.alike(named.name(i)).contains(i))
    }
    assert_true(named.find("F9:side|F9:top") is Gone)
  }
}

///|
test "a rounding's end is a quarter of a circle" {
  let named = edges_of(rounded_box, "Body1")
  for end in [("F1:+z", 10.0), ("F1:-z", 0.0)] {
    let i = only(named, "\{end.0}|F2:blend(F1:+x|F1:+y)")
    guard named.round(i) is Some(arc) else { fail("not round") }
    assert_true((arc.radius - 2.0).abs() < 1.0e-9)
    let c = arc.center
    assert_true((c.x - 55.0).abs() < 1.0e-9)
    assert_true((c.y - 34.0).abs() < 1.0e-9)
    assert_true((c.z - end.1).abs() < 1.0e-9)
    assert_true((arc.angle - 1.5707963267948966).abs() < 1.0e-9)
    // Counterclockwise about its axis, from start to end.
    let (p, q) = (arc.start - c, arc.end - c)
    assert_true((arc.axis.z * (p.x * q.y - p.y * q.x) - 4.0).abs() < 1.0e-9)
  }
  assert_true(named.round(only(named, "F1:+x|F1:+z")) is None)
  assert_true(named.is_line(only(named, "F1:+x|F1:+z")))
}

///|
test "a hole's rim is a whole turn" {
  let named = edges_of(drilled_slab, "Body1")
  guard named.round(only(named, "F1:+z|F3:side")) is Some(rim) else {
    fail("not round")
  }
  assert_true((rim.radius - 5.0).abs() < 1.0e-9)
  assert_true((rim.angle - 6.283185307179586).abs() < 1.0e-9)
}

///|
test "edges whose names differ in a number are told of together" {
  let named = edges_of(drafted_and_drilled, "Body1")
  let told = (name : String) => named.alike(name).map(i => named.name(i))
  assert_eq(told("F3:bottom|F3:side#2").length(), 2)
  assert_true(told("F3:bottom|F3:side#2").contains("F3:bottom|F3:side#1"))
  assert_eq(told("F1:-x|F3:side").length(), 2)
  assert_eq(told("F1:-x|F3:top"), ["F1:-x|F3:top"])
  assert_eq(told("F1:-x|F3:face:7").length(), 0)
}
