///|
/// Steps given another definition with `timeline.redefine` in SolidCraft 0.70.0: the design before,
/// with what else is in it cut down to its names, the fields of the new definition as a new step
/// has them, and the step after.
let redefined : String =
  #|[
  #|  {"what":"fillet-chord","id":100,"kind":"fillet","design":{"format":"solidcraft/99","name":"t","units":"mm","params":[],"features":[{"id":1,"type":"box","name":"Box1","length":"1","width":"1","height":"1","corner":[0,0,0],"param_names":["d1","d2","d3"]},{"id":100,"name":"Fillet1","suppressed":false,"param_names":["d4"],"edge_refs":[{"dir":[0,0,1],"min":[0,0,0],"max":[30,20,10]}],"edge_names":["F1:-x|F1:-y"],"type":"fillet","edges":[[0,0,5]],"radius":"3","turn":"auto","overflow":"keep_edges"}]},"fields":{"edge_refs":[{"dir":[0,0,1],"min":[0,0,0],"max":[30,20,10]}],"edge_names":["F1:+x|F1:+y"],"edges":[[30,20,5]],"radius":"2","style":{"type":"chord"},"turn":"auto","overflow":"keep_edges"},"after":{"id":100,"name":"Fillet1","suppressed":false,"param_names":["d4"],"edge_refs":[{"dir":[0,0,1],"min":[0,0,0],"max":[30,20,10]}],"edge_names":["F1:+x|F1:+y"],"type":"fillet","edges":[[30,20,5]],"radius":"2","style":{"type":"chord"},"turn":"auto","overflow":"keep_edges"}},
  #|  {"what":"chamfer-two","id":100,"kind":"chamfer","design":{"format":"solidcraft/99","name":"t","units":"mm","params":[],"features":[{"id":1,"type":"box","name":"Box1","length":"1","width":"1","height":"1","corner":[0,0,0],"param_names":["d1","d2","d3"]},{"id":100,"name":"Chamfer1","suppressed":false,"param_names":["d4"],"edge_refs":[{"dir":[0,0,1],"min":[0,0,0],"max":[30,20,10]}],"edge_names":["F1:-x|F1:-y"],"type":"chamfer","edges":[[0,0,5]],"distance":"2","measure":"exact"}]},"fields":{"edge_refs":[{"dir":[1,0,0],"min":[0,0,0],"max":[30,20,10]}],"edge_names":["F1:+z|F1:-y"],"edges":[[15,0,10]],"distance":"1","distance2":"2","measure":"exact"},"after":{"id":100,"name":"Chamfer1","suppressed":false,"param_names":["d4","d6"],"edge_refs":[{"dir":[1,0,0],"min":[0,0,0],"max":[30,20,10]}],"edge_names":["F1:+z|F1:-y"],"type":"chamfer","edges":[[15,0,10]],"distance":"1","distance2":"2","measure":"exact"}},
  #|  {"what":"hole-cb","id":100,"kind":"hole","design":{"format":"solidcraft/99","name":"t","units":"mm","params":[],"features":[{"id":1,"type":"box","name":"Box1","length":"1","width":"1","height":"1","corner":[0,0,0],"param_names":["d1","d2","d3"]},{"id":100,"name":"Hole1","suppressed":false,"param_names":["d4"],"face_names":["F1:+z"],"name_kept_by":[],"type":"hole","position":[10,10,10],"direction":[0,0,-1],"diameter":"4","hole":{"type":"simple"}}]},"fields":{"face_names":["F1:+z"],"name_kept_by":[],"position":[20,10,10],"direction":[0,0,-1],"diameter":"4","depth":"6","hole":{"type":"counterbore","cb_diameter":"8","cb_depth":"2"}},"after":{"id":100,"name":"Hole1","suppressed":false,"param_names":["d4","d6","d7","d8"],"face_names":["F1:+z"],"name_kept_by":[],"type":"hole","position":[20,10,10],"direction":[0,0,-1],"diameter":"4","depth":"6","hole":{"type":"counterbore","cb_diameter":"8","cb_depth":"2"}}},
  #|  {"what":"extrude-two","id":100,"kind":"extrude","design":{"format":"solidcraft/99","name":"t","units":"mm","params":[],"features":[{"id":5,"type":"sketch","name":"Sketch5","sketch":{"points":[],"curves":[]},"plane":{"type":"origin","name":"XY"}},{"id":100,"name":"Extrude1","suppressed":false,"body_names":["Body1"],"param_names":["d1"],"type":"extrude","sketch":5,"profiles":{"type":"all"},"extent":{"distance":"5","convention":"total_distance","direction":"positive"},"operation":"new_body"}]},"fields":{"sketch":5,"profiles":{"type":"all"},"extent":{"distance":"6","convention":"total_distance","direction":"positive","distance2":"3","taper":"2 deg"},"operation":"new_body"},"after":{"id":100,"name":"Extrude1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d3","d4"],"type":"extrude","sketch":5,"profiles":{"type":"all"},"extent":{"distance":"6","convention":"total_distance","direction":"positive","distance2":"3","taper":"2 deg"},"operation":"new_body"}},
  #|  {"what":"extrude-to","id":100,"kind":"extrude","design":{"format":"solidcraft/99","name":"t","units":"mm","params":[],"features":[{"id":1,"type":"box","name":"Box1","length":"1","width":"1","height":"1","corner":[0,0,0],"param_names":["d1","d2","d3"]},{"id":2,"type":"box","name":"Box2","length":"1","width":"1","height":"1","corner":[0,0,0],"param_names":["d4","d5","d6"]},{"id":6,"type":"sketch","name":"Sketch6","sketch":{"points":[],"curves":[]},"plane":{"type":"origin","name":"XY"}},{"id":100,"name":"Extrude1","suppressed":false,"body_names":["Body3"],"param_names":["d7"],"type":"extrude","sketch":6,"profiles":{"type":"all"},"extent":{"distance":"15","convention":"total_distance","direction":"positive"},"operation":"new_body"}]},"fields":{"face_names":["F1:+z"],"sketch":6,"profiles":{"type":"all"},"extent":{"distance":"0","convention":"total_distance","direction":"positive","to":[15,10,10]},"operation":"new_body"},"after":{"id":100,"name":"Extrude1","suppressed":false,"body_names":["Body3"],"param_names":["d7"],"face_names":["F1:+z"],"type":"extrude","sketch":6,"profiles":{"type":"all"},"extent":{"distance":"0","convention":"total_distance","direction":"positive","to":[15,10,10]},"operation":"new_body"}},
  #|  {"what":"mirror","id":100,"kind":"mirror","design":{"format":"solidcraft/99","name":"t","units":"mm","params":[],"features":[{"id":1,"type":"box","name":"Box1","length":"1","width":"1","height":"1","corner":[0,0,0],"param_names":["d1","d2","d3"]},{"id":100,"name":"Mirror1","suppressed":false,"body_names":["Body1 (2)"],"type":"mirror","features":[],"plane":{"type":"origin","name":"YZ"},"bodies":["Body1"]}]},"fields":{"features":[],"plane":{"type":"origin","name":"XZ"},"bodies":["Body1"]},"after":{"id":100,"name":"Mirror1","suppressed":false,"body_names":["Body1 (2)"],"type":"mirror","features":[],"plane":{"type":"origin","name":"XZ"},"bodies":["Body1"]}},
  #|  {"what":"draft","id":100,"kind":"draft","design":{"format":"solidcraft/99","name":"t","units":"mm","params":[],"features":[{"id":1,"type":"box","name":"Box1","length":"1","width":"1","height":"1","corner":[0,0,0],"param_names":["d1","d2","d3"]},{"id":100,"name":"Draft1","suppressed":false,"param_names":["d4"],"face_names":["F1:-x"],"type":"draft","faces":[[0,10,5]],"angle":"5 deg","neutral":{"type":"origin","name":"XY"},"pull":[0,0,1]}]},"fields":{"face_names":["F1:+x","F1:-y"],"faces":[[30,10,5],[15,0,5]],"angle":"3 deg","neutral":{"type":"origin","name":"XY"},"pull":[0,0,1]},"after":{"id":100,"name":"Draft1","suppressed":false,"param_names":["d4"],"face_names":["F1:+x","F1:-y"],"type":"draft","faces":[[30,10,5],[15,0,5]],"angle":"3 deg","neutral":{"type":"origin","name":"XY"},"pull":[0,0,1]}},
  #|  {"what":"inch","id":100,"kind":"hole","design":{"format":"solidcraft/99","name":"t","units":"in","params":[],"features":[{"id":1,"type":"box","name":"Box1","length":"1","width":"1","height":"1","corner":[0,0,0],"param_names":["d1","d2","d3"]},{"id":100,"name":"Hole1","suppressed":false,"param_names":["d4"],"face_names":["F1:+z"],"name_kept_by":[],"type":"hole","position":[10,10,10],"direction":[0,0,-1],"diameter":"0.1 in","hole":{"type":"simple"}}]},"fields":{"face_names":["F1:-x"],"name_kept_by":[],"position":[0,10,5],"direction":[1,0,0],"diameter":"0.2 in","depth":"0.3 in","hole":{"type":"simple"}},"after":{"id":100,"name":"Hole1","suppressed":false,"param_names":["d4","d6"],"face_names":["F1:-x"],"name_kept_by":[],"type":"hole","position":[0,10,5],"direction":[1,0,0],"diameter":"0.2 in","depth":"0.3 in","hole":{"type":"simple"}}},
  #|  {"what":"sym-to-one","id":9,"kind":"extrude","design":{"format":"solidcraft/99","name":"t","units":"mm","params":[],"features":[{"id":5,"type":"sketch","name":"Sketch5","sketch":{"points":[],"curves":[]},"plane":{"type":"origin","name":"XY"}},{"id":9,"name":"Extrude9","suppressed":false,"body_names":["Body9"],"param_names":["d1"],"type":"extrude","sketch":5,"profiles":{"type":"all"},"extent":{"distance":"5","convention":"legacy_per_side","direction":"symmetric"},"operation":"new_body"}]},"fields":{"sketch":5,"profiles":{"type":"all"},"extent":{"distance":"8","convention":"total_distance","direction":"positive"},"operation":"new_body"},"after":{"id":9,"name":"Extrude9","suppressed":false,"body_names":["Body9"],"param_names":["d1"],"type":"extrude","sketch":5,"profiles":{"type":"all"},"extent":{"distance":"8","convention":"legacy_per_side","direction":"positive"},"operation":"new_body"}},
  #|  {"what":"rect3-2","id":100,"kind":"pattern","design":{"format":"solidcraft/99","name":"t","units":"mm","params":[],"features":[{"id":1,"type":"box","name":"Box1","length":"1","width":"1","height":"1","corner":[0,0,0],"param_names":["d1","d2","d3"]},{"id":100,"name":"RectangularPattern1","suppressed":false,"body_names":["Body1 (2)","Body1 (3)","Body1 (4)"],"param_names":["d4","d5"],"type":"pattern","features":[],"pattern":{"type":"rectangular","dir1":[1,0,0],"count1":"4","spacing1":"40"},"bodies":["Body1"],"blend_copies_together":true}]},"fields":{"features":[],"pattern":{"type":"rectangular","dir1":[0,1,0],"count1":"2","spacing1":"30"},"bodies":["Body1"],"blend_copies_together":true},"after":{"id":100,"name":"RectangularPattern1","suppressed":false,"body_names":["Body1 (2)","Body1 (3)","Body1 (4)"],"param_names":["d4","d5"],"type":"pattern","features":[],"pattern":{"type":"rectangular","dir1":[0,1,0],"count1":"2","spacing1":"30"},"bodies":["Body1"],"blend_copies_together":true}},
  #|  {"what":"hole-old","id":9,"kind":"hole","design":{"format":"solidcraft/99","name":"t","units":"mm","params":[],"features":[{"id":1,"type":"box","name":"Box1","length":"1","width":"1","height":"1","corner":[0,0,0],"param_names":["d1","d2","d3"]},{"id":9,"name":"Hole9","suppressed":false,"param_names":["dia"],"type":"hole","position":[10,10,10],"direction":[0,0,-1],"diameter":"4","hole":{"type":"simple"}}]},"fields":{"face_names":["F1:-x"],"name_kept_by":[],"position":[0,10,5],"direction":[1,0,0],"diameter":"5","depth":"4","hole":{"type":"simple"}},"after":{"id":9,"name":"Hole9","suppressed":false,"param_names":["dia","d5"],"face_names":["F1:-x"],"type":"hole","position":[0,10,5],"direction":[1,0,0],"diameter":"5","depth":"4","hole":{"type":"simple"}}},
  #|  {"what":"suppressed","id":9,"kind":"fillet","design":{"format":"solidcraft/99","name":"t","units":"mm","params":[],"features":[{"id":1,"type":"box","name":"Box1","length":"1","width":"1","height":"1","corner":[0,0,0],"param_names":["d1","d2","d3"]},{"id":9,"name":"F9","suppressed":true,"param_names":["r"],"type":"fillet","edges":[[0,0,5]],"radius":"2","overflow":"roll_past"}]},"fields":{"edge_refs":[{"dir":[0,0,1],"min":[0,0,0],"max":[30,20,10]}],"edge_names":["F1:+x|F1:-y"],"edges":[[30,0,5]],"radius":"1","turn":"auto","overflow":"keep_edges"},"after":{"id":9,"name":"F9","suppressed":true,"param_names":["r"],"edge_refs":[{"dir":[0,0,1],"min":[0,0,0],"max":[30,20,10]}],"edge_names":["F1:+x|F1:-y"],"type":"fillet","edges":[[30,0,5]],"radius":"1","turn":"auto","overflow":"keep_edges"}},
  #|  {"what":"comment","id":9,"kind":"fillet","design":{"format":"solidcraft/99","name":"t","units":"mm","params":[{"name":"w","expr":"1 mm","unit":"mm","model":false}],"param_comments":{"r":"round"},"features":[{"id":1,"type":"box","name":"Box1","length":"1","width":"1","height":"1","corner":[0,0,0],"param_names":["d1","d2","d3"]},{"id":9,"name":"F9","suppressed":false,"param_names":["r"],"type":"fillet","edges":[[0,0,5]],"radius":"w","overflow":"roll_past"}]},"fields":{"edge_refs":[{"dir":[0,0,1],"min":[0,0,0],"max":[30,20,10]}],"edge_names":["F1:+x|F1:-y"],"edges":[[30,0,5]],"radius":"w*2","turn":"auto","overflow":"keep_edges"},"after":{"id":9,"name":"F9","suppressed":false,"param_names":["r"],"edge_refs":[{"dir":[0,0,1],"min":[0,0,0],"max":[30,20,10]}],"edge_names":["F1:+x|F1:-y"],"type":"fillet","edges":[[30,0,5]],"radius":"w*2","turn":"auto","overflow":"keep_edges"}},
  #|  {"what":"two-plane","id":100,"kind":"construction_plane","design":{"format":"solidcraft/99","name":"t","units":"mm","params":[],"features":[{"id":1,"type":"box","name":"Box1","length":"1","width":"1","height":"1","corner":[0,0,0],"param_names":["d1","d2","d3"]},{"id":100,"name":"Plane1","suppressed":false,"param_names":["d4"],"type":"construction_plane","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"5"}}]},"fields":{"plane":{"type":"at_angle","base":{"type":"origin","name":"XY"},"axis_origin":[0,0,0],"axis_dir":[1,0,0],"angle":"30 deg","through_axis":true,"auto_base":true}},"after":{"id":100,"name":"Plane1","suppressed":false,"param_names":["d5"],"type":"construction_plane","plane":{"type":"at_angle","base":{"type":"origin","name":"XY"},"axis_origin":[0,0,0],"axis_dir":[1,0,0],"angle":"30 deg","through_axis":true,"auto_base":true}}}
  #|]

///|
fn made(kind : String, fields : Map[String, Json]) -> @design.NewFeature {
  { kind, title: "", fields, inputs: 0, bodies: 0, }
}

///|
test "a step takes another definition as in SolidCraft" {
  guard @json.parse(redefined) is Array(cases) else { fail("no cases") }
  for one in cases {
    guard one
      is Object(
        {
          "what": String(what),
          "id": Number(id, ..),
          "kind": String(kind),
          "design": design,
          "fields": Object(fields),
          "after": after,
          ..
        },
      ) else {
      fail("no case")
    }
    let design = opened(design.stringify())
    let id = id.to_uint64()
    design.redefine_feature(id, made(kind, fields))
    let now = Json::object(design.feature_fields(id))
    if now != after {
      fail("\{what}: \{now.stringify()} for \{after.stringify()}")
    }
    // What was saved is what is there.
    let again = @design.Design::open(design.save())
    assert_true(Json::object(again.feature_fields(id)) == after)
  }
}

///|
fn kept_out(
  design : @design.Design,
  id : UInt64,
  feature : @design.NewFeature,
) -> String {
  let before = design.save() catch { _ => return "not saved" }
  let why = refusal(() => design.redefine_feature(id, feature))
  let after = design.save() catch { _ => return "not saved" }
  if after == before {
    why
  } else {
    "changed"
  }
}

///|
test "what is refused leaves the design as it was" {
  let design = opened(
    (
      #|{"format":"solidcraft/99","name":"t","units":"mm","params":[],"features":[
      #|{"id":1,"type":"box","name":"Box1","length":"1","width":"1","height":"1","corner":[0,0,0],"param_names":["d1","d2","d3"]},
      #|{"id":2,"type":"construction_plane","name":"Plane1","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"5"},"param_names":["d4"]},
      #|{"id":3,"type":"hole","name":"Hole1","position":[0,0,1],"direction":[0,0,-1],"diameter":"1","hole":{"type":"simple"},"hardware":{"part":"screw"},"param_names":["d5"]},
      #|{"id":4,"type":"loft","name":"Loft1","sections":[{"sketch":7},{"sketch":8}],"connectors":[[0,1]],"operation":"new_body"}
      #|]}
    ),
  )
  assert_eq(
    kept_out(design, 1, made("chamfer", {})),
    "Box1 is not a chamfer feature",
  )
  assert_eq(
    kept_out(
      design,
      2,
      made("construction_plane", {
        "plane": {
          "type": "offset",
          "base": { "type": "construct", "feature": 2 },
          "distance": "5",
        },
      }),
    ),
    "Plane1 can't be built on itself: pick another plane or face",
  )
  assert_eq(
    kept_out(design, 3, made("hole", { "diameter": "2" })),
    "this hole is the mounting hole of its hardware",
  )
  assert_eq(
    kept_out(
      design,
      4,
      made("loft", { "sections": [{ "sketch": 7 }, { "sketch": 9 }] }),
    ),
    "Loft1 has connectors on its old sections, and the sections changed",
  )
  assert_true(kept_out(design, 77, made("box", {})) != "")
}
