// Ported from crates/engine/tests/unit/cmd/thread_engagement_tests.rs. The designs are written by
// SolidCraft.

///|
/// A 10 mm plate with an M6 tapped hole and an M6 cap screw of the library in it.
let screwed : String =
  #|{"format":"solidcraft/99","name":"tap/m6","units":"mm","params":[],"features":[{"id":1,
  #|"name":"Box1","suppressed":false,"body_names":["Plate"],"requested_body_names":["Plate"],
  #|"param_names":["d1","d2","d3"],"type":"box","corner":[-20.0,-15.0,-10.0],"length":"40",
  #|"width":"30","height":"10","operation":"new_body"},{"id":2,"name":"Hole1","suppressed":false,
  #|"param_names":["d4"],"face_names":["F1:+z"],"name_kept_by":[],"type":"hole","position":[0.0,
  #|0.0,0.0],"direction":[0.0,0.0,-1.0],"diameter":"5 mm","hole":{"type":"simple"},"thread":"M6"},
  #|{"id":5,"name":"Sketch1","suppressed":false,"component":3,"type":"sketch","plane":{"type":"origin",
  #|"name":"XZ"},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"l1.start",
  #|"pos":[0.0,20.0],"fixed":false},{"id":"l1.end","pos":[2.39,20.0],"fixed":false},{"id":"l2.end",
  #|"pos":[3.0,19.39],"fixed":false},{"id":"l3.end","pos":[3.0,-0.0],"fixed":false},{"id":"l4.end",
  #|"pos":[5.0,-0.0],"fixed":false},{"id":"l5.end","pos":[5.0,-5.4],"fixed":false},{"id":"a1.center",
  #|"pos":[4.399999999999993,-5.400000000000004],"fixed":false},{"id":"a1.start","pos":[4.4,
  #|-6.0],"fixed":false},{"id":"l6.end","pos":[0.0,-6.0],"fixed":false}],"curves":[{"id":"l1",
  #|"type":"line","a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line",
  #|"a":2,"b":3,"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,
  #|"construction":false,"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,
  #|"fixed":true},{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},
  #|{"id":"a1","type":"arc","c":7,"a":8,"b":6,"construction":false,"reversed":true,"fixed":true},
  #|{"id":"l6","type":"line","a":8,"b":9,"construction":false,"fixed":true},{"id":"l7",
  #|"type":"line","a":9,"b":1,"construction":false,"fixed":true}],"constraints":[{"id":"k1",
  #|"type":"fix","p":1},{"id":"k2","type":"fix","p":2},{"id":"k3","type":"fix","p":3},
  #|{"id":"k4","type":"fix","p":4},{"id":"k5","type":"fix","p":5},{"id":"k6","type":"fix",
  #|"p":6},{"id":"k7","type":"fix","p":7},{"id":"k8","type":"fix","p":8},{"id":"k9","type":"fix",
  #|"p":9}],"counters":{"a":1,"k":9,"l":7}}},{"id":6,"name":"Revolve1","suppressed":false,
  #|"body_names":["Body1"],"param_names":["d5"],"component":3,"type":"revolve","sketch":5,
  #|"profiles":{"type":"all"},"axis":{"type":"sketch_axis","axis":"y"},"angle":"360 deg",
  #|"operation":"new_body","convention":"sketch_normal","join_profile_arcs":true,"join_profile_curves":true},
  #|{"id":7,"name":"Sketch2","suppressed":false,"param_names":["d6"],"component":3,"type":"sketch",
  #|"plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"6 mm"},
  #|"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[-1.4433756729740637,
  #|2.5],"fixed":false},{"id":"p2","pos":[-2.8867513459481287,3.5352507957496894e-16],
  #|"fixed":false},{"id":"p3","pos":[-1.4433756729740657,-2.4999999999999996],"fixed":false},
  #|{"id":"p4","pos":[1.4433756729740623,-2.500000000000001],"fixed":false},{"id":"p5",
  #|"pos":[2.8867513459481287,-7.070501591499379e-16],"fixed":false},{"id":"p6","pos":[1.4433756729740634,
  #|2.5000000000000004],"fixed":false},{"id":"c1.center","pos":[0.0,0.0],"fixed":false},
  #|{"id":"c2.center","pos":[0.0,0.0],"fixed":false}],"curves":[{"id":"l1","type":"line",
  #|"a":1,"b":2,"construction":false,"fixed":true},{"id":"l2","type":"line","a":2,"b":3,
  #|"construction":false,"fixed":true},{"id":"l3","type":"line","a":3,"b":4,"construction":false,
  #|"fixed":true},{"id":"l4","type":"line","a":4,"b":5,"construction":false,"fixed":true},
  #|{"id":"l5","type":"line","a":5,"b":6,"construction":false,"fixed":true},{"id":"l6",
  #|"type":"line","a":6,"b":1,"construction":false,"fixed":true},{"id":"c1","type":"circle",
  #|"c":7,"r":2.5,"construction":true,"fixed":true},{"id":"c2","type":"circle","c":8,
  #|"r":2.8867513459481287,"construction":true,"fixed":true}],"constraints":[{"id":"k1",
  #|"type":"equal","a":0,"b":1},{"id":"k2","type":"equal","a":1,"b":2},{"id":"k3","type":"equal",
  #|"a":2,"b":3},{"id":"k4","type":"equal","a":3,"b":4},{"id":"k5","type":"equal","a":4,
  #|"b":5},{"id":"k6","type":"concentric","a":6,"b":7},{"id":"k7","type":"point_on_curve",
  #|"p":1,"c":7},{"id":"k8","type":"point_on_curve","p":2,"c":7},{"id":"k9","type":"point_on_curve",
  #|"p":3,"c":7},{"id":"k10","type":"point_on_curve","p":4,"c":7},{"id":"k11","type":"point_on_curve",
  #|"p":5,"c":7},{"id":"k12","type":"point_on_curve","p":6,"c":7},{"id":"k13","type":"tangent",
  #|"a":0,"b":6},{"id":"k14","type":"coincident","p":0,"q":8},{"id":"k15","type":"coincident",
  #|"p":0,"q":7},{"id":"k16","type":"fix","p":1},{"id":"k17","type":"fix","p":2},{"id":"k18",
  #|"type":"fix","p":3},{"id":"k19","type":"fix","p":4},{"id":"k20","type":"fix","p":5},
  #|{"id":"k21","type":"fix","p":6},{"id":"k22","type":"fix","p":7},{"id":"k23","type":"fix",
  #|"p":8}],"counters":{"c":2,"k":23,"l":6,"p":6}}},{"id":8,"name":"Extrude1","suppressed":false,
  #|"param_names":["d7"],"component":3,"name_kept_by":[],"type":"extrude","sketch":7,
  #|"profiles":{"type":"all"},"extent":{"distance":"3 mm","convention":"total_distance",
  #|"direction":"negative"},"operation":"cut"},{"id":9,"name":"Thread1","suppressed":false,
  #|"component":3,"face_names":["F6:side:l3"],"type":"thread","face":[3.0,0.0,-10.0],
  #|"designation":"M6","continuous_flanks":true,"cone_tip":true,"start_on_face":true}],
  #|"next_id":10,"reserved_body_names":["Body1"],"components":[{"id":3,"identification_color_index":0,
  #|"name":"SHCS M6x20","parent":0,"metadata":{"description":"Socket head cap screw M6x20",
  #|"part_number":"ISO 4762 M6x20"}}],"next_component_color_index":1,"occurrences":[{"id":4,
  #|"component":3,"parent":0,"name":"SHCS M6x20:1","transform":[[1.0,0.0,0.0,0.0],[0.0,
  #|1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[0.0,0.0,0.0,1.0]],"grounded":false}],"parts":{"3":{"family":"socket_head_cap_screw",
  #|"size":"M6","length":20.0}},"materials":{"Body1":"Steel"}}

///|
/// A 10 mm block with an M4 tapped hole and a 20 mm M4 rod in it, both threads only noted.
let rodded : String =
  #|{"format":"solidcraft/99","name":"rod/00","units":"mm","params":[],"features":[{"id":1,
  #|"name":"Box1","suppressed":false,"body_names":["Block"],"requested_body_names":["Block"],
  #|"param_names":["d1","d2","d3"],"type":"box","corner":[0.0,0.0,5.0],"length":"20",
  #|"width":"20","height":"10","operation":"new_body","centred":true},{"id":2,"name":"Cylinder1",
  #|"suppressed":false,"param_names":["d4","d5"],"participants":["Block"],"name_kept_by":[],
  #|"type":"cylinder","base":[0.0,0.0,0.0],"axis":[0.0,0.0,1.0],"radius":"(3.3 mm) / 2",
  #|"height":"10","operation":"cut"},{"id":3,"name":"Thread1","suppressed":false,"face_names":["F2:side"],
  #|"type":"thread","face":[1.65,0.0,5.0],"designation":"M4x0.7","continuous_flanks":true,
  #|"cone_tip":true,"start_on_face":true},{"id":4,"name":"Cylinder2","suppressed":false,
  #|"body_names":["Screw"],"requested_body_names":["Screw"],"param_names":["d6","d7"],
  #|"type":"cylinder","base":[0.0,0.0,0.0],"axis":[0.0,0.0,1.0],"radius":"(4 mm) / 2",
  #|"height":"20","operation":"new_body"},{"id":5,"name":"Thread2","suppressed":false,
  #|"face_names":["F4:side"],"type":"thread","face":[2.0,0.0,15.0],"designation":"M4x0.7",
  #|"continuous_flanks":true,"cone_tip":true,"start_on_face":true}],"next_id":6,"next_component_color_index":0}

///|
/// The rod moved along the hole, both threads cut.
let rod_moved : String =
  #|{"format":"solidcraft/99","name":"rod/moved","units":"mm","params":[],"features":[{"id":1,
  #|"name":"Box1","suppressed":false,"body_names":["Block"],"requested_body_names":["Block"],
  #|"param_names":["d1","d2","d3"],"type":"box","corner":[0.0,0.0,5.0],"length":"20",
  #|"width":"20","height":"10","operation":"new_body","centred":true},{"id":2,"name":"Cylinder1",
  #|"suppressed":false,"param_names":["d4","d5"],"participants":["Block"],"name_kept_by":[],
  #|"type":"cylinder","base":[0.0,0.0,0.0],"axis":[0.0,0.0,1.0],"radius":"(3.3 mm) / 2",
  #|"height":"10","operation":"cut"},{"id":3,"name":"Thread1","suppressed":false,"face_names":["F2:side"],
  #|"type":"thread","face":[1.65,0.0,5.0],"designation":"M4x0.7","modeled":true,"continuous_flanks":true,
  #|"cone_tip":true,"start_on_face":true},{"id":4,"name":"Cylinder2","suppressed":false,
  #|"body_names":["Screw"],"requested_body_names":["Screw"],"param_names":["d6","d7"],
  #|"type":"cylinder","base":[0.0,0.0,0.0],"axis":[0.0,0.0,1.0],"radius":"(4 mm) / 2",
  #|"height":"20","operation":"new_body"},{"id":5,"name":"Thread2","suppressed":false,
  #|"face_names":["F4:side"],"type":"thread","face":[2.0,0.0,15.0],"designation":"M4x0.7",
  #|"modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true},{"id":6,
  #|"name":"Move1","suppressed":false,"param_names":["d8","d9","d10"],"type":"move","bodies":["Screw"],
  #|"translate":["0","0","-5"]}],"next_id":7,"next_component_color_index":0}

///|
/// The rod made twice as large, both threads cut.
let rod_scaled : String =
  #|{"format":"solidcraft/99","name":"rod/scaled","units":"mm","params":[],"features":[{"id":1,
  #|"name":"Box1","suppressed":false,"body_names":["Block"],"requested_body_names":["Block"],
  #|"param_names":["d1","d2","d3"],"type":"box","corner":[0.0,0.0,5.0],"length":"20",
  #|"width":"20","height":"10","operation":"new_body","centred":true},{"id":2,"name":"Cylinder1",
  #|"suppressed":false,"param_names":["d4","d5"],"participants":["Block"],"name_kept_by":[],
  #|"type":"cylinder","base":[0.0,0.0,0.0],"axis":[0.0,0.0,1.0],"radius":"(3.3 mm) / 2",
  #|"height":"10","operation":"cut"},{"id":3,"name":"Thread1","suppressed":false,"face_names":["F2:side"],
  #|"type":"thread","face":[1.65,0.0,5.0],"designation":"M4x0.7","modeled":true,"continuous_flanks":true,
  #|"cone_tip":true,"start_on_face":true},{"id":4,"name":"Cylinder2","suppressed":false,
  #|"body_names":["Screw"],"requested_body_names":["Screw"],"param_names":["d6","d7"],
  #|"type":"cylinder","base":[0.0,0.0,0.0],"axis":[0.0,0.0,1.0],"radius":"(4 mm) / 2",
  #|"height":"20","operation":"new_body"},{"id":5,"name":"Thread2","suppressed":false,
  #|"face_names":["F4:side"],"type":"thread","face":[2.0,0.0,15.0],"designation":"M4x0.7",
  #|"modeled":true,"continuous_flanks":true,"cone_tip":true,"start_on_face":true},{"id":6,
  #|"name":"Scale1","suppressed":false,"param_names":["d8"],"type":"scale","bodies":["Screw"],
  #|"origin":[0.0,0.0,0.0],"factor":"2"}],"next_id":7,"next_component_color_index":0}

///|
/// A plate with an M4 tapped hole, joined to its mirror image.
let plate_mirrored : String =
  #|{"format":"solidcraft/99","name":"copies/mirror_combine","units":"mm","params":[],
  #|"features":[{"id":1,"name":"Box1","suppressed":false,"body_names":["Plate"],"requested_body_names":["Plate"],
  #|"param_names":["d1","d2","d3"],"type":"box","corner":[-20.0,-15.0,-10.0],"length":"40",
  #|"width":"30","height":"10","operation":"new_body"},{"id":2,"name":"H","suppressed":false,
  #|"param_names":["d4"],"face_names":["F1:+z"],"name_kept_by":[],"type":"hole","position":[-15.0,
  #|-10.0,0.0],"direction":[0.0,0.0,-1.0],"diameter":"3.3 mm","hole":{"type":"simple"},
  #|"thread":"M4"},{"id":3,"name":"Mirror1","suppressed":false,"type":"mirror","features":[],
  #|"plane":{"type":"custom","plane":{"origin":[20.0,0.0,0.0],"x_dir":[0.0,1.0,0.0],"y_dir":[0.0,
  #|0.0,1.0]}},"bodies":["Plate"],"combine":true}],"next_id":4,"next_component_color_index":0}

///|
/// A plate with a row of three M4 tapped holes, a pattern of one.
let hole_row : String =
  #|{"format":"solidcraft/99","name":"copies/pattern_feature","units":"mm","params":[],
  #|"features":[{"id":1,"name":"Box1","suppressed":false,"body_names":["Plate"],"requested_body_names":["Plate"],
  #|"param_names":["d1","d2","d3"],"type":"box","corner":[-20.0,-15.0,-10.0],"length":"40",
  #|"width":"30","height":"10","operation":"new_body"},{"id":2,"name":"H","suppressed":false,
  #|"param_names":["d4"],"face_names":["F1:+z"],"name_kept_by":[],"type":"hole","position":[-15.0,
  #|-10.0,0.0],"direction":[0.0,0.0,-1.0],"diameter":"3.3 mm","hole":{"type":"simple"},
  #|"thread":"M4"},{"id":3,"name":"RectangularPattern1","suppressed":false,"param_names":["d5",
  #|"d6"],"type":"pattern","features":[2],"pattern":{"type":"rectangular","dir1":[1.0,
  #|0.0,0.0],"count1":"3","spacing1":"10"},"blend_copies_together":true}],"next_id":4,
  #|"next_component_color_index":0}

///|
/// A plate with an M4 tapped hole that a block joins to one with an M5 tapped hole.
let two_plates : String =
  #|{"format":"solidcraft/99","name":"body/join","units":"mm","params":[],"features":[{"id":1,
  #|"name":"Box1","suppressed":false,"body_names":["Plate"],"requested_body_names":["Plate"],
  #|"param_names":["d1","d2","d3"],"type":"box","corner":[-20.0,-15.0,-10.0],"length":"40",
  #|"width":"30","height":"10","operation":"new_body"},{"id":2,"name":"H","suppressed":false,
  #|"param_names":["d4"],"face_names":["F1:+z"],"name_kept_by":[],"type":"hole","position":[-15.0,
  #|-10.0,0.0],"direction":[0.0,0.0,-1.0],"diameter":"3.3 mm","hole":{"type":"simple"},
  #|"thread":"M4"},{"id":3,"name":"Box2","suppressed":false,"body_names":["Q"],"requested_body_names":["Q"],
  #|"param_names":["d5","d6","d7"],"type":"box","corner":[30.0,-10.0,-10.0],"length":"20",
  #|"width":"20","height":"10","operation":"new_body"},{"id":4,"name":"Hole1","suppressed":false,
  #|"param_names":["d8"],"face_names":["F3:+z"],"name_kept_by":[],"type":"hole","position":[40.0,
  #|0.0,0.0],"direction":[0.0,0.0,-1.0],"diameter":"4.2 mm","hole":{"type":"simple"},
  #|"thread":"M5"},{"id":5,"name":"Box3","suppressed":false,"param_names":["d9","d10",
  #|"d11"],"type":"box","corner":[18.0,-5.0,-10.0],"length":"14","width":"10","height":"10",
  #|"operation":"join"}],"next_id":6,"next_component_color_index":0}

///|
/// The screw, the hole, the thread and how far they run together.
fn engaged(
  found : @inspect.Threading,
) -> Array[(String, String, String, Double)] {
  found.engaged.map(e => {
    (e.screw, e.hole, e.designation, (e.length * 1.0e6).round() / 1.0e6)
  })
}

///|
fn ignoring() -> @inspect.ThreadRules {
  { ignore: true, from_drill: false, }
}

///|
/// Both checks: how many pairs they leave, and that they tell the threads apart alike.
fn both_ways(
  text : String,
  ignore : Bool,
) -> (Int32, Array[(String, String, String, Double)]) raise {
  let model = model_of(text)
  let i = @inspect.interference(model, threads={ ignore, from_drill: false, })
  let c = @inspect.clearance(model, gap=1.0, ignore_threads=ignore)
  assert_eq(engaged(c.threads), engaged(i.threads))
  assert_eq(c.overlaps.length() + c.near.length(), i.overlaps.length())
  assert_true(i.unchecked.is_empty() && c.unchecked.is_empty())
  (i.overlaps.length(), engaged(i.threads))
}

///|
test "a screw in its tapped hole is a thread engagement" {
  let found = [("Body1", "Plate", "M6", 10.0)]
  assert_eq(both_ways(screwed, false), (1, found))
  assert_eq(@inspect.interference(model_of(screwed)).intended, [
    Some("thread engagement (M6)"),
  ])
  assert_eq(both_ways(screwed, true), (0, found))
}

///|
test "another thread, and a screw off the hole's axis, are still collisions" {
  let off = screwed.replace(
    old="\"position\":[0.0,",
    new="\"position\":[1.5,",
  )
  assert_true(off != screwed)
  assert_eq(both_ways(off, true), (1, []))
  let fine = rodded.replace(old="M4x0.7", new="M4x0.5")
  assert_true(fine != rodded)
  assert_eq(both_ways(fine, true), (1, []))
}

///|
test "cut threads engage as noted ones do" {
  let found = [("Screw", "Block", "M4", 10.0)]
  assert_eq(both_ways(rodded, false), (1, found))
  assert_eq(both_ways(rodded, true), (0, found))
  assert_eq(both_ways(rod_moved, true), (0, found))
}

///|
test "a scaled screw has its thread no more" {
  let model = model_of(rod_scaled)
  for b in model.bodies() {
    assert_eq(b.threads.length(), if b.name == "Screw" { 0 } else { 1 })
  }
  assert_eq(both_ways(rod_scaled, true), (1, []))
}

///|
test "a screw in a hole of the other hand says that the hand is why" {
  let left = rodded.replace(
    old="\"face\":[2.0,0.0,15.0]",
    new="\"hand\":\"left\",\"face\":[2.0,0.0,15.0]",
  )
  assert_true(left != rodded)
  let model = model_of(left)
  let i = @inspect.interference(model, threads=ignoring())
  assert_eq(i.overlaps.length(), 1)
  assert_true(i.intended[0] is None)
  assert_true(i.threads.engaged.is_empty())
  guard i.threads.wrong_hand is [one] else { fail("one pair") }
  assert_eq((one.screw, one.hole, one.designation), ("Screw", "Block", "M4"))
  assert_true(one.screw_hand is LeftHand && one.hole_hand is RightHand)
  assert_true((one.length - 10.0).abs() < 1.0e-6)
}

///|
test "a screw in a plain hole of its drill's size is assumed to be tapped" {
  let guessing : @inspect.ThreadRules = { ignore: false, from_drill: true, }
  let plain = screwed.replace(old=",\"thread\":\"M6\"", new="")
  assert_true(plain != screwed)
  assert_eq(both_ways(plain, true), (1, []))
  let i = @inspect.interference(model_of(plain), threads=guessing)
  assert_true(i.overlaps.is_empty() && i.threads.engaged.is_empty())
  guard i.threads.assumed is [one] else { fail("one pair") }
  assert_eq((one.screw, one.hole, one.designation), ("Body1", "Plate", "M6"))
  assert_true((one.diameter - 5.0).abs() < 1.0e-6)
  assert_true((one.length - 10.0).abs() < 1.0e-3)
  let ring = 0.7853981633974483 * (36.0 - 25.0) * 10.0
  assert_true((one.volume - ring).abs() < 0.02 * ring)
  // Under the minor diameter, and well over the drill.
  for size in ["4.5 mm", "5.5 mm"] {
    let other = plain.replace(
      old="\"diameter\":\"5 mm\"",
      new="\"diameter\":\"\{size}\"",
    )
    assert_true(other != plain)
    let i = @inspect.interference(model_of(other), threads=guessing)
    assert_eq(i.overlaps.length(), 1)
    assert_true(i.threads.assumed.is_empty())
  }
}

///|
/// The threads of a design's bodies: the body, the thread, its hand, and the middle of it.
fn noted(text : String) -> Array[String] raise {
  let out = []
  for b in model_of(text).bodies() {
    assert_true(b.thread_doubts.is_empty())
    for t in b.threads {
      let p = t.origin + t.axis.scale(0.5 * (t.start + t.end))
      let hand = match t.hand {
        RightHand => "right"
        LeftHand => "left"
        BothHands => "both"
      }
      out.push(
        "\{b.name} \{t.designation} \{hand} \{p.x.round()} \{p.y.round()} \{p.z.round()}",
      )
    }
  }
  out
}

///|
test "copies and joined bodies keep their threads" {
  assert_eq(noted(plate_mirrored), [
    "Plate M4 right -15 -10 -5", "Plate M4 left 55 -10 -5",
  ])
  assert_eq(noted(hole_row), [
    "Plate M4 right -15 -10 -5", "Plate M4 right -5 -10 -5", "Plate M4 right 5 -10 -5",
  ])
  assert_eq(noted(two_plates), [
    "Plate M4 right -15 -10 -5", "Plate M5 right 40 0 -5",
  ])
}
