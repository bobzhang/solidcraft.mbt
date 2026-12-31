// Cuts across the bends of a folded sheet, where a wall of the cut runs on from a panel round the
// bend. New in this port: each design was given to SolidCraft 0.70.0, and the volumes, areas and
// messages here are its answers.

///|
fn across_model(features : String) -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/95\",\"units\":\"mm\",\"next_id\":90,\"params\":[],\"features\":[" +
      features.split("\n").map(l => l.to_owned()).join(",") +
      "]}",
    ),
  )
}

///|
/// The sheet is left with this volume and area, folded, and laid flat it is one piece. The
/// edges round the bend are fitted curves on both sides, which leaves a few parts in ten million.
fn across_gives(
  features : String,
  volume : Double,
  area : Double,
) -> Unit raise {
  let model = across_model(features)
  for f in model.features() {
    assert_eq(f.reason(), None)
  }
  guard model.bodies() is [{ brep: Some(brep), .. }] else {
    fail("not one body")
  }
  let m = @tess.measure(brep)
  if (m.volume - volume).abs() > 1.0e-6 * volume ||
    (m.area - area).abs() > 1.0e-6 * area {
    fail("\{m.volume} \{m.area}")
  }
  guard model.flat_drawing("P") is Ok(flat) else { fail("no flat pattern") }
  assert_eq(flat.sheet.regions.length(), 1)
}

///|
test "a slot across the bend of a flange" {
  across_gives(
    (
      #|{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[100,0],"fixed":false},{"id":"p2","pos":[100,50],"fixed":false},{"id":"p3","pos":[0,50],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[50.0,50,0]],"height":"30","angle":"45 deg","position":"outside","radius":"5"}
      #|{"id":4,"name":"Sk4","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[43.0,36],"fixed":false},{"id":"p1","pos":[57.0,36],"fixed":false},{"id":"p2","pos":[57.0,56],"fixed":false},{"id":"p3","pos":[43.0,56],"fixed":false},{"id":"p4","pos":[50.0,36],"fixed":false},{"id":"p5","pos":[50.0,56],"fixed":false}],"curves":[{"id":"l0","type":"line","a":1,"b":2,"construction":false},{"id":"a0","type":"arc","c":5,"a":2,"b":3,"construction":false},{"id":"l1","type":"line","a":3,"b":0,"construction":false},{"id":"a1","type":"arc","c":4,"a":0,"b":1,"construction":false}]}}
      #|{"id":5,"name":"E5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"300"}}
    ),
    19202.193833639758,
    16504.567221038127,
  )
}

///|
test "a round hole across the bend of a fold" {
  across_gives(
    (
      #|{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[120,0],"fixed":false},{"id":"p2","pos":[120,60],"fixed":false},{"id":"p3","pos":[0,60],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sheet_fold","suppressed":false,"a":[0,30.0,0],"b":[120,30.0,0],"angle":"45 deg","position":"centerline","fixed":[60.0,2,0],"radius":"8"}
      #|{"id":4,"name":"Sk4","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[60.0,26.0],"fixed":false}],"curves":[{"id":"c0","type":"circle","c":0,"r":5,"construction":false}]}}
      #|{"id":5,"name":"E5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"300"}}
    ),
    17820.61731346913,
    15239.476654791064,
  )
}

///|
test "a tilted drill across the bend of a flange" {
  across_gives(
    (
      #|{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[120,0],"fixed":false},{"id":"p2","pos":[120,60],"fixed":false},{"id":"p3","pos":[0,60],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[60.0,60,0]],"height":"20","angle":"45 deg","position":"outside"}
      #|{"id":4,"name":"C4","type":"cylinder","suppressed":false,"base":["60.0","80.5212","-56.38158"],"axis":[0,-0.34202,0.939693],"radius":"7","height":"120","operation":"cut"}
    ),
    23584.11527019611,
    20027.390108808046,
  )
}

///|
test "a slanted notch from the side across the bend of a flange" {
  across_gives(
    (
      #|{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[120,0],"fixed":false},{"id":"p2","pos":[120,60],"fixed":false},{"id":"p3","pos":[0,60],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[60.0,60,0]],"height":"25","angle":"90 deg","position":"outside","radius":"8"}
      #|{"id":4,"name":"Sk4","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[-5,50],"fixed":false},{"id":"p1","pos":[12,53],"fixed":false},{"id":"p2","pos":[12,60],"fixed":false},{"id":"p3","pos":[-5,63],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":5,"name":"E5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"300"}}
    ),
    26430.24807374027,
    22238.95877224516,
  )
}

///|
test "a drill across the bend of a fold" {
  across_gives(
    (
      #|{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[80,0],"fixed":false},{"id":"p2","pos":[80,60],"fixed":false},{"id":"p3","pos":[0,60],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sheet_fold","suppressed":false,"a":[0,30.0,0],"b":[80,30.0,0],"angle":"60 deg","position":"centerline","fixed":[40.0,2,0],"radius":"5"}
      #|{"id":4,"name":"C4","type":"cylinder","suppressed":false,"base":["24.0","26.0","-90"],"axis":[0,0,1],"radius":"3","height":"180","operation":"cut"}
    ),
    11954.142764751601,
    10313.559287224349,
  )
}

///|
test "a six sided hole across the bend of a fold" {
  across_gives(
    (
      #|{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[80,0],"fixed":false},{"id":"p2","pos":[80,60],"fixed":false},{"id":"p3","pos":[0,60],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sheet_fold","suppressed":false,"a":[0,30.0,0],"b":[80,30.0,0],"angle":"90 deg","position":"centerline","fixed":[40.0,2,0],"radius":"8"}
      #|{"id":4,"name":"Sk4","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[28.9003,26.9933],"fixed":false},{"id":"p1","pos":[25.5899,30.7405],"fixed":false},{"id":"p2","pos":[20.6896,29.7471],"fixed":false},{"id":"p3","pos":[19.0997,25.0067],"fixed":false},{"id":"p4","pos":[22.4101,21.2595],"fixed":false},{"id":"p5","pos":[27.3104,22.2529],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":4,"construction":false},{"id":"e4","type":"line","a":4,"b":5,"construction":false},{"id":"e5","type":"line","a":5,"b":0,"construction":false}]}}
      #|{"id":5,"name":"E5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"300"}}
    ),
    11816.544315872883,
    10250.19886284723,
  )
}

///|
test "a turned rectangle across the bend of a fold" {
  across_gives(
    (
      #|{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[100,0],"fixed":false},{"id":"p2","pos":[100,50],"fixed":false},{"id":"p3","pos":[0,50],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sheet_fold","suppressed":false,"a":[0,30.0,0],"b":[100,30.0,0],"angle":"45 deg","position":"centerline","fixed":[50.0,2,0],"radius":"8"}
      #|{"id":4,"name":"Sk4","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[23.4013,8.4691],"fixed":false},{"id":"p1","pos":[45.0134,42.1279],"fixed":false},{"id":"p2","pos":[36.5987,47.5309],"fixed":false},{"id":"p3","pos":[14.9866,13.8721],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":5,"name":"E5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"300"}}
    ),
    11334.293847093979,
    10046.440880757833,
  )
}

///|
test "a cut that goes only part way through the bend is refused" {
  let model = across_model(
    (
      #|{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[120,0],"fixed":false},{"id":"p2","pos":[120,50],"fixed":false},{"id":"p3","pos":[0,50],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sheet_fold","suppressed":false,"a":[0,30.0,0],"b":[120,30.0,0],"angle":"120 deg","position":"centerline","fixed":[60.0,2,0],"radius":"5"}
      #|{"id":4,"name":"Sk4","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[74.4,32.0],"fixed":false}],"curves":[{"id":"c0","type":"circle","c":0,"r":3,"construction":false}]}}
      #|{"id":5,"name":"E5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"300"}}
    ),
  )
  let steps = model.features()
  assert_true(steps[steps.length() - 1].reason() is Some(_))
}

///|
/// A sheet with a flange of 135 degrees and a counterbored hole in the base beside it.
fn counterbored(
  width : String,
  radius : String,
  height : String,
  hole : String,
) -> String {
  let line = (id : Int32, a : Int32, b : Int32) => {
    "{\"id\":\"e\{id}\",\"type\":\"line\",\"a\":\{a},\"b\":\{b}}"
  }
  let point = (id : Int32, at : String) => "{\"id\":\"p\{id}\",\"pos\":[\{at}]}"
  let points = [
    point(0, "0,0"),
    point(1, "100,0"),
    point(2, "100,\{width}"),
    point(3, "0,\{width}"),
  ].join(",")
  let lines = [line(0, 0, 1), line(1, 1, 2), line(2, 2, 3), line(3, 3, 0)].join(
    ",",
  )
  [
    "{\"id\":1,\"name\":\"Sk1\",\"type\":\"sketch\",\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"points\":[\{points}],\"curves\":[\{lines}],\"constraints\":[]}}",
    "{\"id\":2,\"name\":\"S2\",\"type\":\"sheet_base\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"P\"]}",
    "{\"id\":3,\"name\":\"S3\",\"type\":\"sheet_flange\",\"edges\":[[50,\{width},0]],\"height\":\"\{height}\",\"angle\":\"135 deg\",\"position\":\"inside\",\"radius\":\"\{radius}\"}",
    "{\"id\":5,\"name\":\"H5\",\"type\":\"hole\",\"direction\":[0,0,-1],\{hole}}",
  ].join("\n")
}

///|
/// Where the hole reaches over a whole narrow bend, the floor's edge in the bend runs across the
/// bore's wall below. The original refuses outlines that cross, but not beside a straight edge;
/// taken as they are, the first of these would lose 227.54 mm3 instead of 206.43, the second
/// 373.95 instead of 360.20.
test "a counterbore over a whole bend is refused where its walls overlap in the flat" {
  for
    text in [
      counterbored(
        "40", "1", "15", "\"position\":[30,35,2.5],\"diameter\":\"8\",\"hole\":{\"type\":\"counterbore\",\"cb_diameter\":\"11\",\"cb_depth\":\"1\"}",
      ),
      counterbored(
        "60", "0.5", "35", "\"position\":[30,55.46,2.5],\"diameter\":\"10\",\"hole\":{\"type\":\"counterbore\",\"cb_diameter\":\"15\",\"cb_depth\":\"1\"}",
      ),
    ] {
    guard! across_model(text).features()[3].reason() is Some(why)
    assert_true(why.contains("overlap in the flat: not supported yet"))
  }
}

///|
/// SolidCraft reads such an edge at even steps, which leaves its last point a hair before the
/// bend's end, and the curve through them turns back there.
test "a round hole across a bend's end has SolidCraft's outline to the last point" {
  let model = across_model(
    (
      #|{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[120,0],"fixed":false},{"id":"p2","pos":[120,60],"fixed":false},{"id":"p3","pos":[0,60],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":0,"construction":false}]}}
      #|{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false}
      #|{"id":3,"name":"S3","type":"sheet_flange","suppressed":false,"edges":[[60.0,60,0]],"height":"20","angle":"90 deg","position":"outside"}
      #|{"id":4,"name":"Sk4","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[60.0,62],"fixed":false}],"curves":[{"id":"c0","type":"circle","c":0,"r":5,"construction":false}]}}
      #|{"id":5,"name":"E5","type":"extrude","suppressed":false,"sketch":4,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"300"}}
    ),
  )
  guard! model.bodies() is [{ brep: Some(brep), .. }]
  let m = @tess.measure(brep)
  assert_true((m.volume - 23698.415436756342).abs() < 1.0e-4)
  assert_true((m.area - 20072.238708876128).abs() < 1.0e-4)
}
