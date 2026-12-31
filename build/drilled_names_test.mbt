// The names of the walls holes and round cuts leave in sheet metal: each edge of them, where it lies,
// as SolidCraft 0.70.0 names it; and those walls found by the names this port gave them before it
// knew that.

///|
fn drilled_sheet(features : String) -> @build.Shown raise {
  let model = @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"n\",\"units\":\"mm\",\"next_id\":60,\"params\":[],\"features\":[\{features}]}",
    ),
  )
  @debug.assert_eq(model.features().filter_map(f => f.reason()), [])
  guard! model.bodies() is [body]
  body
}

///|
/// Each name finds an edge at its place, no two the same one.
fn finds_edges(
  body : @build.Shown,
  app : Array[(String, @values.Vec3)],
) -> Unit raise {
  let found = Set([])
  for x in app {
    guard body.locate_edge(x.0, x.1).0 is At(i, on=true) else {
      fail("no edge `\{x.0}` there")
    }
    assert_true(found.insert_and_check(i))
  }
}

///|
test "a drilled hole and a bore keep their numbers when the sheet is unfolded and folded again" {
  let body = drilled_sheet(
    (
      #|{"id":3,"name":"Box1","suppressed":false,"body_names":["Plate"],"type":"box","corner":[0,0,0],"length":"140","width":"100","height":"2","operation":"new_body"},
      #|{"id":4,"name":"ConvertToSheetMetal1","suppressed":false,"body_names":["Plate"],"face_names":["F3:+z"],"type":"sheet_convert","body":"Plate","face":[70,50,2]},
      #|{"id":5,"name":"EdgeFlange1","suppressed":false,"edge_names":["F3:+z|F4:side(F3:+z|F3:-y)"],"type":"sheet_flange","edges":[[70,0,2]],"height":"20","angle":"90 deg","position":"inside"},
      #|{"id":6,"name":"H","suppressed":false,"face_names":["F3:+z"],"type":"hole","position":[60,60,2],"direction":[0,0,-1],"diameter":"6","hole":{"type":"simple"}},
      #|{"id":7,"name":"Unfold1","suppressed":false,"type":"sheet_unfold"},
      #|{"id":8,"name":"L","suppressed":false,"face_names":["F3:+z"],"type":"hole","position":[100,50,2],"direction":[0,0,-1],"diameter":"4","hole":{"type":"simple"}},
      #|{"id":9,"name":"Refold1","suppressed":false,"type":"sheet_unfold","refold":true}
    ),
  )
  finds_edges(body, [
    ("F4:bottom:F3:+z|F6:face:5", @values.vec3(60.0, 63.0, -0.5)),
    ("F4:bottom:F3:+z|F6:face:6", @values.vec3(60.0, 57.0, -0.5)),
    ("F4:bottom:F3:+z|F8:face:7", @values.vec3(100.0, 52.0, -0.5)),
    ("F4:bottom:F3:+z|F8:face:8", @values.vec3(100.0, 48.0, -0.5)),
    ("F3:+z|F6:face:6", @values.vec3(60.0, 57.0, 2.0)),
    ("F3:+z|F6:face:5", @values.vec3(60.0, 63.0, 2.0)),
    ("F3:+z|F8:face:8", @values.vec3(100.0, 48.0, 2.0)),
    ("F3:+z|F8:face:7", @values.vec3(100.0, 52.0, 2.0)),
  ])
}

///|
test "a countersink: its bore and its cone, before and after an unfold" {
  let body = drilled_sheet(
    (
      #|{"id":3,"name":"Box1","suppressed":false,"body_names":["Plate"],"type":"box","corner":[0,0,0],"length":"140","width":"100","height":"2","operation":"new_body"},
      #|{"id":4,"name":"ConvertToSheetMetal1","suppressed":false,"body_names":["Plate"],"face_names":["F3:+z"],"type":"sheet_convert","body":"Plate","face":[70,50,2]},
      #|{"id":5,"name":"EdgeFlange1","suppressed":false,"edge_names":["F3:+z|F4:side(F3:+z|F3:-y)"],"type":"sheet_flange","edges":[[70,0,2]],"height":"20","angle":"90 deg","position":"inside"},
      #|{"id":6,"name":"H","suppressed":false,"face_names":["F3:+z"],"type":"hole","position":[60,60,2],"direction":[0,0,-1],"diameter":"4","hole":{"type":"countersink","cs_diameter":"7","cs_angle":"90"}},
      #|{"id":7,"name":"Unfold1","suppressed":false,"type":"sheet_unfold"},
      #|{"id":8,"name":"L","suppressed":false,"face_names":["F3:+z"],"type":"hole","position":[100,50,2],"direction":[0,0,-1],"diameter":"4","hole":{"type":"simple"}},
      #|{"id":9,"name":"Refold1","suppressed":false,"type":"sheet_unfold","refold":true}
    ),
  )
  finds_edges(body, [
    (
      "F4:bottom:F3:+z|F6:face:15",
      @values.vec3(58.00000000000002, 60.00000000000001, -0.5),
    ),
    (
      "F4:bottom:F3:+z|F6:face:5",
      @values.vec3(61.99999999999998, 59.99999999999999, -0.5),
    ),
    ("F4:bottom:F3:+z|F8:face:6", @values.vec3(100.0, 52.0, -0.5)),
    ("F4:bottom:F3:+z|F8:face:7", @values.vec3(100.0, 48.0, -0.5)),
    ("F3:+z|F8:face:7", @values.vec3(100.0, 48.0, 2.0)),
    ("F3:+z|F8:face:6", @values.vec3(100.0, 52.0, 2.0)),
    ("F3:+z|F6:face:16", @values.vec3(57.13725994629583, 62.0136333789739, 2.0)),
  ])
}

///|
test "a hole at a sketch point has the point's name; a cut that parts its wall leaves the pieces' names, and the next hole its number" {
  let body = drilled_sheet(
    (
      #|{"id":3,"name":"Box1","suppressed":false,"body_names":["Plate"],"type":"box","corner":[0,0,0],"length":"140","width":"100","height":"2","operation":"new_body"},
      #|{"id":4,"name":"ConvertToSheetMetal1","suppressed":false,"body_names":["Plate"],"face_names":["F3:+z"],"type":"sheet_convert","body":"Plate","face":[70,50,2]},
      #|{"id":5,"name":"EdgeFlange1","suppressed":false,"edge_names":["F3:+z|F4:side(F3:+z|F3:-y)"],"type":"sheet_flange","edges":[[70,0,2]],"height":"20","angle":"90 deg","position":"inside"},
      #|{"id":6,"name":"K","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[60,60],"fixed":false}],"curves":[],"constraints":[],"counters":{"p":1}}},
      #|{"id":7,"name":"H","suppressed":false,"type":"hole","position":[60,60,0],"direction":[0,0,-1],"diameter":"6","hole":{"type":"simple"},"points":{"sketch":6,"ids":["p1"]}},
      #|{"id":8,"name":"Cut","suppressed":false,"type":"box","corner":[50,59,-5],"length":"20","width":"2","height":"20","operation":"cut"},
      #|{"id":9,"name":"L","suppressed":false,"face_names":["F3:+z"],"type":"hole","position":[100,50,2],"direction":[0,0,-1],"diameter":"4","hole":{"type":"simple"}}
    ),
  )
  finds_edges(body, [
    (
      "F4:bottom:F3:+z|F7:point:p1:bore:side:0#[F8:+y]",
      @values.vec3(60.000873980620824, 57.00596638398426, -0.5),
    ),
    (
      "F4:bottom:F3:+z|F7:point:p1:bore:side:0#[F8:-y]",
      @values.vec3(59.99912601937918, 62.99403361601574, -0.5),
    ),
    ("F4:bottom:F3:+z|F9:face:13", @values.vec3(100.0, 52.0, -0.5)),
    ("F4:bottom:F3:+z|F9:face:14", @values.vec3(100.0, 48.0, -0.5)),
    (
      "F3:+z|F7:point:p1:bore:side:0#[F8:-y]",
      @values.vec3(59.99912601912538, 62.99403361601575, 2.0),
    ),
    (
      "F3:+z|F7:point:p1:bore:side:0#[F8:+y]",
      @values.vec3(60.00087398087461, 57.00596638398425, 2.0),
    ),
    ("F3:+z|F9:face:14", @values.vec3(100.0, 48.0, 2.0)),
    ("F3:+z|F9:face:13", @values.vec3(100.0, 52.0, 2.0)),
  ])
}

///|
test "counterbores, countersinks and their copies are numbered in turn" {
  let body = drilled_sheet(
    (
      #|{"id":3,"name":"Box1","suppressed":false,"body_names":["Plate"],"type":"box","corner":[0,0,0],"length":"148.5","width":"120.1","height":"2","operation":"new_body"},
      #|{"id":4,"name":"ConvertToSheetMetal1","suppressed":false,"body_names":["Plate"],"face_names":["F3:+z"],"type":"sheet_convert","body":"Plate","face":[74.25,60.05,2]},
      #|{"id":5,"name":"S0","suppressed":false,"face_names":["F3:+z"],"type":"hole","position":[81.5,76.9,2],"direction":[0,0,-1],"diameter":"4","hole":{"type":"countersink","cs_diameter":"7","cs_angle":"90"}},
      #|{"id":6,"name":"QS0","suppressed":false,"type":"pattern","features":[5],"pattern":{"type":"rectangular","dir1":[-1,0,0],"count1":"2","spacing1":"9.1"},"blend_copies_together":true},
      #|{"id":7,"name":"S1","suppressed":false,"face_names":["F3:+z"],"type":"hole","position":[33.6,47.6,2],"direction":[0,0,-1],"diameter":"4","hole":{"type":"countersink","cs_diameter":"7","cs_angle":"90"}},
      #|{"id":8,"name":"S2","suppressed":false,"face_names":["F3:+z"],"type":"hole","position":[110.2,70.8,2],"direction":[0,0,-1],"diameter":"4","hole":{"type":"counterbore","cb_diameter":"8","cb_depth":"1"}},
      #|{"id":9,"name":"S3","suppressed":false,"face_names":["F3:+z"],"type":"hole","position":[23.3,63.8,2],"direction":[0,0,-1],"diameter":"4","hole":{"type":"counterbore","cb_diameter":"8","cb_depth":"1"}},
      #|{"id":10,"name":"QS3","suppressed":false,"type":"pattern","features":[9],"pattern":{"type":"rectangular","dir1":[1,0,0],"count1":"2","spacing1":"11.8"},"blend_copies_together":true}
    ),
  )
  finds_edges(body, [
    ("F4:bottom:F3:+z|F5:face:7", @values.vec3(79.5, 76.9, -0.5)),
    ("F4:bottom:F3:+z|F5:face:6", @values.vec3(83.5, 76.9, -0.5)),
    ("F4:bottom:F3:+z|F6:face:8", @values.vec3(70.4, 76.90000000000002, -0.5)),
    ("F4:bottom:F3:+z|F6:face:7", @values.vec3(74.4, 76.89999999999999, -0.5)),
    ("F4:bottom:F3:+z|F7:face:9", @values.vec3(31.6, 47.6, -0.5)),
    ("F4:bottom:F3:+z|F7:face:8", @values.vec3(35.6, 47.6, -0.5)),
    (
      "F4:bottom:F3:+z|F8:face:9",
      @values.vec3(112.08228862937611, 70.12399000323845, -0.5),
    ),
    (
      "F4:bottom:F3:+z|F8:face:10",
      @values.vec3(108.3177113706239, 71.47600999676155, -0.5),
    ),
    (
      "F4:bottom:F3:+z|F9:face:11",
      @values.vec3(25.18228862937608, 63.12399000323845, -0.5),
    ),
    (
      "F4:bottom:F3:+z|F9:face:12",
      @values.vec3(21.41771137062392, 64.47600999676155, -0.5),
    ),
    (
      "F10:face:13|F4:bottom:F3:+z",
      @values.vec3(36.98228862937608, 63.12399000323845, -0.5),
    ),
    (
      "F10:face:14|F4:bottom:F3:+z",
      @values.vec3(33.217711370623924, 64.47600999676155, -0.5),
    ),
    (
      "F3:+z|F8:face:12",
      @values.vec3(106.20000000000005, 70.79999999999998, 2.0),
    ),
    (
      "F3:+z|F9:face:16",
      @values.vec3(19.30000000000002, 63.800000000000004, 2.0),
    ),
    ("F10:face:20|F3:+z", @values.vec3(31.1, 63.799999999999976, 2.0)),
    (
      "F3:+z|F7:face:10",
      @values.vec3(30.737259946295797, 49.61363337897388, 2.0),
    ),
    ("F3:+z|F5:face:8", @values.vec3(78.63725994629593, 78.91363337897393, 2.0)),
    ("F3:+z|F6:face:9", @values.vec3(69.53725994629586, 78.91363337897391, 2.0)),
  ])
}

///|
test "a cut beside a countersink, round cuts from a sketch and a hole after an unfold" {
  let body = drilled_sheet(
    (
      #|{"id":3,"name":"Box1","suppressed":false,"body_names":["Plate"],"type":"box","corner":[0,0,0],"length":"162.2","width":"123.8","height":"2","operation":"new_body"},
      #|{"id":4,"name":"ConvertToSheetMetal1","suppressed":false,"body_names":["Plate"],"face_names":["F3:+z"],"type":"sheet_convert","body":"Plate","face":[81.1,61.9,2]},
      #|{"id":5,"name":"S0","suppressed":false,"face_names":["F3:+z"],"type":"hole","position":[67.1,35,2],"direction":[0,0,-1],"diameter":"4","hole":{"type":"countersink","cs_diameter":"7","cs_angle":"90"}},
      #|{"id":6,"name":"PS1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"c1.center","pos":[135.4,71.1],"fixed":false}],"curves":[{"id":"c1","type":"circle","c":1,"r":3,"construction":false}],"constraints":[],"counters":{"c":1}}},
      #|{"id":7,"name":"S1","suppressed":false,"type":"extrude","sketch":6,"profiles":{"type":"all"},"extent":{"distance":"20","convention":"total_distance","direction":"symmetric"},"operation":"cut"},
      #|{"id":8,"name":"QS1","suppressed":false,"type":"pattern","features":[7],"pattern":{"type":"rectangular","dir1":[-1,0,0],"count1":"2","spacing1":"9.8"},"blend_copies_together":true},
      #|{"id":9,"name":"Unfold1","suppressed":false,"type":"sheet_unfold"},
      #|{"id":10,"name":"Split","suppressed":false,"type":"box","corner":[67.1,34,-5],"length":"9","width":"2","height":"20","operation":"cut"},
      #|{"id":11,"name":"PS2","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[83.8,75.1],"fixed":false}],"curves":[],"constraints":[],"counters":{"p":1}}},
      #|{"id":12,"name":"S2","suppressed":false,"type":"hole","position":[83.8,75.1,0],"direction":[0,0,-1],"diameter":"5","hole":{"type":"simple"},"points":{"sketch":11,"ids":["p1"]}}
    ),
  )
  finds_edges(body, [
    ("F4:bottom:F3:+z|F5:face:7", @values.vec3(65.1, 35.0, -0.5)),
    (
      "F4:bottom:F3:+z|F5:face:6#[F10:+y]",
      @values.vec3(68.09714537613687, 33.27175117682793, -0.49999999999999994),
    ),
    (
      "F4:bottom:F3:+z|F5:face:6#[F10:-y]",
      @values.vec3(68.09813469699867, 36.72767763851395, -0.5),
    ),
    (
      "F4:bottom:F3:+z|F8:face:9",
      @values.vec3(125.59999999999997, 68.10000000000004, -0.5),
    ),
    (
      "F4:bottom:F3:+z|F8:face:10",
      @values.vec3(125.60000000000002, 74.09999999999997, -0.5),
    ),
    ("F4:bottom:F3:+z|F7:side:c1#2", @values.vec3(135.4, 68.1, -0.5)),
    ("F4:bottom:F3:+z|F7:side:c1#1", @values.vec3(135.4, 74.1, -0.5)),
    (
      "F12:point:p1:bore:side:0#2|F4:bottom:F3:+z",
      @values.vec3(83.8, 77.6, -0.5),
    ),
    (
      "F12:point:p1:bore:side:0#1|F4:bottom:F3:+z",
      @values.vec3(83.8, 72.6, -0.5),
    ),
    (
      "F3:+z|F5:face:8#[F10:+y]",
      @values.vec3(70.20842100997695, 33.49318331051306, 2.0),
    ),
    (
      "F3:+z|F5:face:8#[F10:-y]",
      @values.vec3(63.65008639781241, 35.55875076462252, 1.9999999999999976),
    ),
    (
      "F3:+z|F8:face:10",
      @values.vec3(125.60000000000002, 74.09999999999995, 2.0),
    ),
    (
      "F3:+z|F8:face:9",
      @values.vec3(125.59999999999997, 68.10000000000002, 2.0),
    ),
    ("F3:+z|F7:side:c1#1", @values.vec3(135.4, 74.1, 2.0)),
    ("F3:+z|F7:side:c1#2", @values.vec3(135.4, 68.1, 2.0)),
    ("F12:point:p1:bore:side:0#1|F3:+z", @values.vec3(83.8, 72.6, 2.0)),
    ("F12:point:p1:bore:side:0#2|F3:+z", @values.vec3(83.8, 77.6, 2.0)),
  ])
}

///|
test "walls named by a hole's parts, as this port did once, are found where they were picked" {
  let hole = (kind : String) => {
    drilled_sheet(
      (
        #|{"id":3,"name":"Box1","type":"box","suppressed":false,"corner":[0,0,0],"length":"140","width":"100","height":"2","operation":"new_body","body_names":["Plate"]},
        #|{"id":4,"name":"C","type":"sheet_convert","suppressed":false,"body":"Plate","face":[70,50,2],"face_names":["F3:+z"],"body_names":["Plate"]},
        #|{"id":6,"name":"H","type":"hole","suppressed":false,"position":[60,60,2],"direction":[0,0,-1],"diameter":"4","hole":
      ) +
      kind +
      "}",
    )
  }
  let body = hole(
    "{\"type\":\"counterbore\",\"cb_diameter\":\"8\",\"cb_depth\":\"1\"}",
  )
  for
    names in [
      (
        "F4:bottom:F3:+z|F6:bore:side:0#1",
        "F4:bottom:F3:+z|F6:face:6",
        @values.vec3(61.88228862937607, 59.323990003238464, -0.5),
      ),
      (
        "F4:bottom:F3:+z|F6:bore:side:0#2",
        "F4:bottom:F3:+z|F6:face:7",
        @values.vec3(58.11771137062393, 60.67600999676155, -0.5),
      ),
    ] {
    guard body.locate_edge(names.0, names.2).0 is At(older, on=true) &&
      body.locate_edge(names.1, names.2).0 is At(newer, on=true) else {
      fail("\{names.0}")
    }
    assert_eq(older, newer)
  }
  // Picked on none of them it isn't found.
  assert_true(
    !(body.locate_edge(
      "F4:bottom:F3:+z|F6:bore:side:0#1",
      @values.vec3(20.0, 20.0, -0.5),
    ).0
    is At(_)),
  )
}

///|
test "the copies of two holes are numbered by their places, not hole by hole" {
  let body = drilled_sheet(
    (
      #|{"id":3,"name":"Box1","suppressed":false,"body_names":["Plate"],"type":"box","corner":[0.0,0.0,0.0],"length":"153.7","width":"147","height":"2","operation":"new_body"},
      #|{"id":4,"name":"ConvertToSheetMetal1","suppressed":false,"body_names":["Plate"],"face_names":["F3:+z"],"type":"sheet_convert","body":"Plate","face":[76.85,73.5,2.0]},
      #|{"id":5,"name":"H0","suppressed":false,"face_names":["F3:+z"],"type":"hole","position":[43.8,107.5,2.0],"direction":[-0.0,-0.0,-1.0],"diameter":"3.5","hole":{"type":"simple"}},
      #|{"id":6,"name":"H1","suppressed":false,"face_names":["F3:+z"],"type":"hole","position":[99.5,98.7,2.0],"direction":[-0.0,-0.0,-1.0],"diameter":"5.6","hole":{"type":"simple"}},
      #|{"id":7,"name":"P","suppressed":false,"type":"pattern","features":[6,5],"pattern":{"type":"rectangular","dir1":[0.499,-0.867,0.0],"count1":"3","spacing1":"9.3"},"blend_copies_together":true},
      #|{"id":8,"name":"Late","suppressed":false,"face_names":["F3:+z"],"type":"hole","position":[11.5,19.0,2.0],"direction":[-0.0,-0.0,-1.0],"diameter":"4","hole":{"type":"simple"}}
    ),
  )
  finds_edges(body, [
    ("F3:+z|F5:face:7", @values.vec3(43.8, 105.75, 2.0)),
    ("F3:+z|F5:face:6", @values.vec3(43.8, 109.25, 2.0)),
    ("F3:+z|F6:face:9", @values.vec3(99.5, 95.9, 2.0)),
    ("F3:+z|F6:face:8", @values.vec3(99.5, 101.5, 2.0)),
    (
      "F3:+z|F7:face:11",
      @values.vec3(47.43228309751305, 100.87105035785211, 2.0),
    ),
    (
      "F3:+z|F7:face:10",
      @values.vec3(49.445916476486964, 98.0083103041479, 2.0),
    ),
    (
      "F3:+z|F7:face:13",
      @values.vec3(52.07138288351305, 92.81073068885209, 2.0),
    ),
    (
      "F3:+z|F7:face:12",
      @values.vec3(54.085016262486945, 89.9479906351479, 2.0),
    ),
    (
      "F3:+z|F7:face:15",
      @values.vec3(102.5281930838209, 92.92987237396333, 2.0),
    ),
    (
      "F3:+z|F7:face:14",
      @values.vec3(105.75000649017912, 88.34948828803665, 2.0),
    ),
    (
      "F3:+z|F7:face:17",
      @values.vec3(107.16729286982088, 84.86955270496335, 2.0),
    ),
    (
      "F3:+z|F7:face:16",
      @values.vec3(110.3891062761791, 80.28916861903664, 2.0),
    ),
    ("F3:+z|F8:face:19", @values.vec3(11.5, 17.0, 2.0)),
    ("F3:+z|F8:face:18", @values.vec3(11.5, 21.0, 2.0)),
  ])
}
