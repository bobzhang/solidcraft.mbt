// Planes and axes on a body's edges and walls, and what is drawn, mirrored, repeated and turned by
// them. New in this port: each design was given to SolidCraft 0.70.0, and the volumes and centres
// here are its answers.

///|
/// The design's bodies have these names, volumes and centres.
fn stands_at(
  text : String,
  bodies : Array[(String, Double, (Double, Double, Double))],
) -> Unit raise {
  let model = @build.Model::open(@utf8.encode(text))
  for f in model.features() {
    if f.reason() is Some(why) {
      fail("\{f.name}: \{why}")
    }
  }
  let shown = model.bodies()
  assert_eq(shown.map(b => b.name), bodies.map(b => b.0))
  for i, b in shown {
    guard b.brep is Some(brep) else { fail("no record of \{b.name}") }
    let m = @tess.measure(brep)
    let (_, volume, (x, y, z)) = bodies[i]
    let near = (a : Double, b : Double) => {
      (a - b).abs() <= 1.0e-6 * (1.0 + b.abs())
    }
    if !(near(m.volume, volume) &&
      near(m.centre.x, x) &&
      near(m.centre.y, y) &&
      near(m.centre.z, z)) {
      fail(
        "\{b.name}: \{m.volume} at \{m.centre.x}, \{m.centre.y}, \{m.centre.z}",
      )
    }
  }
}

///|
test "axis point mirror" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"YZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[46,27],"fixed":false},{"id":"p1","pos":[46,0],"fixed":false},{"id":"p2","pos":[0,0],"fixed":false},{"id":"p3","pos":[6,22],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"9"}},{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"axis_point","axis":{"type":"edge","at":[9,26,24.5]},"point":{"type":"point","p":[-9,-11,-15]}}},{"id":4,"name":"S4","suppressed":false,"type":"mirror","features":[],"bodies":["Body1"],"plane":{"type":"construction","feature":3}}],"next_id":30}
    ),
    [
      ("Body1", 9414, (4.5, 25.2492, 11.9796)),
      ("Body1 (2)", 9414, (1.487606, 25.05486, 13.53439)),
    ],
  )
}

///|
test "square to line extrude" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"YZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[8,40],"fixed":false},{"id":"p1","pos":[0,0],"fixed":false},{"id":"p2","pos":[40,0],"fixed":false},{"id":"p3","pos":[39,40],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"14"}},{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"square_to_line","line":{"type":"edge","at":[0,20,0]},"point":{"type":"point","p":[7,-40,14]}}},{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"construction","feature":3},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":5,"name":"S5","suppressed":false,"type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}],"next_id":30}
    ),
    [
      ("Body1", 19880, (7, 21.67606, 19.15493)),
      ("Body2", 504, (0.4375, -36.5, 20.52083)),
    ],
  )
}

///|
test "through face pattern" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"c","pos":[12,12],"fixed":false}],"curves":[{"id":"c1","type":"circle","c":0,"r":12,"construction":false}]}},{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"15"}},{"id":3,"name":"S3","suppressed":false,"type":"box","corner":["12","8","15"],"length":"7","width":"4","height":"7","operation":"join"},{"id":4,"name":"S4","suppressed":false,"type":"construction_axis","def":{"type":"through_face","face":{"type":"edge","at":[19,10,15]}}},{"id":5,"name":"S5","suppressed":false,"type":"box","corner":["63","-8","33"],"length":"5","width":"7","height":"9","operation":"new_body","body_names":["Tag"]},{"id":6,"name":"S6","suppressed":false,"type":"pattern","features":[],"bodies":["Tag"],"pattern":{"type":"circular","origin":["0","0","0"],"axis":[0,0,1],"count":"3","angle":"360 deg","axis_feature":4}}],"next_id":30}
    ),
    [
      ("Body1", 6981.84013, (12.09825, 11.94385, 7.808801)),
      ("Tag", 315, (65.5, -4.5, 37.5)),
      ("Tag (2)", 315, (15.23557, -4.5, -36.52018)),
      ("Tag (3)", 315, (-23.73557, -4.5, 44.02018)),
    ],
  )
}

///|
test "edge pattern" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"S1","suppressed":false,"type":"box","corner":["0","0","4"],"length":"34","width":"31","height":"14","operation":"new_body"},{"id":2,"name":"S2","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"c","pos":[13,9],"fixed":false}],"curves":[{"id":"c1","type":"circle","c":0,"r":2,"construction":false}]}},{"id":3,"name":"S3","suppressed":false,"type":"extrude","sketch":2,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"200"}},{"id":4,"name":"S4","suppressed":false,"type":"construction_axis","def":{"type":"edge","edge":{"type":"edge","at":[17,0,4]}}},{"id":5,"name":"S5","suppressed":false,"type":"box","corner":["69","60","45"],"length":"5","width":"7","height":"9","operation":"new_body","body_names":["Tag"]},{"id":6,"name":"S6","suppressed":false,"type":"pattern","features":[],"bodies":["Tag"],"pattern":{"type":"circular","origin":["0","0","0"],"axis":[0,0,1],"count":"3","angle":"75 deg","axis_feature":4}}],"next_id":30}
    ),
    [
      ("Body1", 14580.0708, (17.04827, 15.57843, 11)),
      ("Tag", 315, (71.5, 63.5, 49.5)),
      ("Tag (2)", 315, (71.5, 22.67929, 78.75393)),
      ("Tag (3)", 315, (71.5, -27.51462, 77.11256)),
    ],
  )
}

///|
test "two edges extrude" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"S1","suppressed":false,"type":"box","corner":["0","0","0"],"length":"47","width":"26","height":"9","operation":"new_body"},{"id":2,"name":"S2","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"c","pos":[13,10],"fixed":false}],"curves":[{"id":"c1","type":"circle","c":0,"r":2,"construction":false}]}},{"id":3,"name":"S3","suppressed":false,"type":"extrude","sketch":2,"profiles":{"type":"all"},"operation":"cut","extent":{"convention":"total_distance","direction":"symmetric","distance":"200"}},{"id":4,"name":"S4","suppressed":false,"type":"construction_plane","plane":{"type":"two_edges","a":{"type":"edge","at":[0,13,9]},"b":{"type":"edge","at":[47,13,9]}}},{"id":5,"name":"S5","suppressed":false,"type":"sketch","plane":{"type":"construction","feature":4},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":6,"name":"S6","suppressed":false,"type":"extrude","sketch":5,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}],"next_id":30}
    ),
    [
      ("Body1", 10884.9027, (23.6091, 13.03117, 4.5)),
      ("Body2", 504, (6.520833, 19.4375, 12.5)),
    ],
  )
}

///|
test "two edges mirror" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"c","pos":[19,19],"fixed":false}],"curves":[{"id":"c1","type":"circle","c":0,"r":19,"construction":false}]}},{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"16"}},{"id":3,"name":"S3","suppressed":false,"type":"box","corner":["13","10","12"],"length":"5","width":"4","height":"4","operation":"cut"},{"id":4,"name":"S4","suppressed":false,"type":"mirror","features":[],"bodies":["Body1"],"plane":{"type":"offset","base":{"type":"origin","name":"YZ"},"distance":"-30"}},{"id":5,"name":"S5","suppressed":false,"type":"construction_plane","plane":{"type":"two_edges","a":{"type":"edge","at":[-78,10,14]},"b":{"type":"edge","at":[18,10,14]}}},{"id":6,"name":"S6","suppressed":false,"type":"mirror","features":[],"bodies":["Body1"],"plane":{"type":"construction","feature":5}}],"next_id":30}
    ),
    [
      ("Body1", 18065.8392, (19.0155, 19.031, 7.973431)),
      ("Body1 (2)", 18065.8392, (-79.0155, 19.031, 7.973431)),
      ("Body1 (3)", 18065.8392, (19.0155, 0.9690023, 7.973431)),
    ],
  )
}

///|
test "at angle mirror" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"S1","suppressed":false,"type":"box","corner":["0","0","0"],"length":"39","width":"24","height":"17","operation":"new_body"},{"id":2,"name":"S2","suppressed":false,"type":"construction_plane","plane":{"type":"at_angle","base":{"type":"origin","name":"XY"},"axis_origin":[0,0,0],"axis_dir":[1,0,0],"line":{"type":"edge","at":[19.5,0,17]},"through_axis":true,"auto_base":true,"angle":"18 deg"}},{"id":3,"name":"S3","suppressed":false,"type":"mirror","features":[],"bodies":["Body1"],"plane":{"type":"construction","feature":2}}],"next_id":30}
    ),
    [
      ("Body1", 15912, (19.5, 12, 8.5)),
      ("Body1 (2)", 15912, (19.5, 4.712029, 30.93007)),
    ],
  )
}

///|
test "edge pattern about a pick" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"S1","suppressed":false,"type":"box","corner":["0","-3","-3"],"length":"34","width":"31","height":"14","operation":"new_body"},{"id":2,"name":"S2","suppressed":false,"type":"construction_axis","def":{"type":"edge","edge":{"type":"edge","at":[0,12.5,-3]}}},{"id":3,"name":"S3","suppressed":false,"type":"box","corner":["62","31","2"],"length":"5","width":"7","height":"9","operation":"new_body","body_names":["Tag"]},{"id":4,"name":"S4","suppressed":false,"type":"pattern","features":[],"bodies":["Tag"],"pattern":{"type":"circular","origin":["0","0","0"],"axis":[0,0,1],"count":"4","angle":"360 deg","axis_ref":{"type":"edge","at":[0,12.5,-3]}}}],"next_id":30}
    ),
    [
      ("Body1", 14756, (17, 12.5, 4)),
      ("Tag", 315, (64.5, 34.5, 6.5)),
      ("Tag (2)", 315, (9.5, 34.5, -67.5)),
      ("Tag (3)", 315, (-64.5, 34.5, -12.5)),
      ("Tag (4)", 315, (-9.5, 34.5, 61.5)),
    ],
  )
}

///|
test "axis point extrude" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"S1","suppressed":false,"type":"box","corner":["7","0","0"],"length":"35","width":"31","height":"16","operation":"new_body"},{"id":2,"name":"S2","suppressed":false,"type":"box","corner":["10","10","14"],"length":"4","width":"4","height":"5","operation":"cut"},{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"axis_point","axis":{"type":"edge","at":[14,10,15]},"point":{"type":"point","p":[-35,-5,27]}}},{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"construction","feature":3},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":5,"name":"S5","suppressed":false,"type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}],"next_id":30}
    ),
    [
      ("Body1", 17328, (24.52308, 15.50646, 7.987073)),
      ("Body2", 504, (8.789279, 4.744559, 20.5625)),
    ],
  )
}

///|
test "through face at angle mirror" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"S1","suppressed":false,"type":"box","corner":["0","0","0"],"length":"36","width":"24","height":"13","operation":"new_body"},{"id":2,"name":"S2","suppressed":false,"type":"box","corner":["-3","6","2"],"length":"14","width":"5","height":"4","operation":"cut"},{"id":3,"name":"S3","suppressed":false,"type":"box","corner":["12","9","13"],"length":"8","width":"7","height":"3","operation":"join"},{"id":4,"name":"S4","suppressed":false,"type":"construction_axis","def":{"type":"through_face","face":{"type":"edge","at":[0,12,13]}}},{"id":5,"name":"S5","suppressed":false,"type":"construction_plane","plane":{"type":"at_angle","base":{"type":"origin","name":"XY"},"axis_origin":[0,0,0],"axis_dir":[1,0,0],"line":{"type":"axis","feature":4},"through_axis":true,"auto_base":true,"angle":"68 deg"}},{"id":6,"name":"S6","suppressed":false,"type":"mirror","features":[],"bodies":["Body1"],"plane":{"type":"construction","feature":5}}],"next_id":30}
    ),
    [
      ("Body1", 11180, (18.21592, 12.07639, 6.66941)),
      ("Body1 (2)", 11180, (-17.50103, 12.07639, 21.1)),
    ],
  )
}

///|
test "at angle extrude" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[34,0],"fixed":false},{"id":"p1","pos":[0,0],"fixed":false},{"id":"p2","pos":[2,35],"fixed":false},{"id":"p3","pos":[33,40],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"12"}},{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"at_angle","base":{"type":"origin","name":"XZ"},"axis_origin":[0,0,0],"axis_dir":[1,0,0],"line":{"type":"edge","at":[17,0,0]},"through_axis":true,"auto_base":true,"angle":"30 deg"}},{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"construction","feature":3},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":5,"name":"S5","suppressed":false,"type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}],"next_id":30}
    ),
    [
      ("Body1", 14610, (17.62423, 6, -18.48392)),
      ("Body2", 504, (6.5625, 6.291506, -3.897207)),
    ],
  )
}

///|
test "midplane extrude" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[28,32],"fixed":false},{"id":"p1","pos":[8,31],"fixed":false},{"id":"p2","pos":[0,0],"fixed":false},{"id":"p3","pos":[33,0],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"14"}},{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"midplane","a":{"type":"plane","plane":{"type":"origin","name":"XZ"}},"b":{"type":"plane","plane":{"type":"two_edges","a":{"type":"edge","at":[16.5,0,14]},"b":{"type":"edge","at":[16.5,0,0]}}}}},{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"construction","feature":3},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":5,"name":"S5","suppressed":false,"type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}],"next_id":30}
    ),
    [
      ("Body1", 11676, (17.27578, 14.45803, 7)),
      ("Body2", 504, (6.5625, 3.5, -6.520833)),
    ],
  )
}

///|
test "through face pattern about a pick" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"c","pos":[15,15],"fixed":false}],"curves":[{"id":"c1","type":"circle","c":0,"r":15,"construction":false}]}},{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"20"}},{"id":3,"name":"S3","suppressed":false,"type":"construction_axis","def":{"type":"through_face","face":{"type":"edge","at":[24,27,20]}}},{"id":4,"name":"S4","suppressed":false,"type":"box","corner":["64","-2","5"],"length":"5","width":"7","height":"9","operation":"new_body","body_names":["Tag"]},{"id":5,"name":"S5","suppressed":false,"type":"pattern","features":[],"bodies":["Tag"],"pattern":{"type":"circular","origin":["0","0","0"],"axis":[0,0,1],"count":"3","angle":"75 deg","axis_ref":{"type":"edge","at":[24,27,20]}}}],"next_id":30}
    ),
    [
      ("Body1", 14137.1669, (15, 15, 10)),
      ("Tag", 315, (66.5, 1.5, 9.5)),
      ("Tag (2)", 315, (64.07598, 35.64094, 9.5)),
      ("Tag (3)", 315, (41.36918, 61.25112, 9.5)),
    ],
  )
}

///|
test "perpendicular extrude" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[43,0],"fixed":false},{"id":"p1","pos":[0,0],"fixed":false},{"id":"p2","pos":[6,19],"fixed":false},{"id":"p3","pos":[39,22],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"17"}},{"id":3,"name":"S3","suppressed":false,"type":"move","bodies":["Body1"],"translate":["1","1","1"],"rotation":{"axis":[0,0,1],"angle":"0"}},{"id":4,"name":"S4","suppressed":false,"type":"construction_plane","plane":{"type":"perpendicular","line":{"type":"edge","at":[23.5,21.5,1]},"plane":{"type":"plane","plane":{"type":"origin","name":"YZ"}}}},{"id":5,"name":"S5","suppressed":false,"type":"sketch","plane":{"type":"construction","feature":4},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":6,"name":"S6","suppressed":false,"type":"extrude","sketch":5,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}],"next_id":30}
    ),
    [
      ("Body1", 13217.5, (23.50311, 10.81372, 9.5)),
      ("Body2", 504, (34.05482, 15.91181, 4.5)),
    ],
  )
}

///|
test "midplane mirror" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"YZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[38,0],"fixed":false},{"id":"p2","pos":[32,24],"fixed":false},{"id":"p3","pos":[8,19],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"12"}},{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"midplane","a":{"type":"plane","plane":{"type":"origin","name":"XY"}},"b":{"type":"plane","plane":{"type":"two_edges","a":{"type":"edge","at":[12,19,0]},"b":{"type":"edge","at":[0,19,0]}}}}},{"id":4,"name":"S4","suppressed":false,"type":"mirror","features":[],"bodies":["Body1"],"plane":{"type":"construction","feature":3}}],"next_id":30}
    ),
    [
      ("Body1", 7968, (6, 20.2008, 9.983936)),
      ("Body1 (2)", 7968, (6, 20.2008, -9.983936)),
    ],
  )
}

///|
test "edge at angle mirror" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"S1","suppressed":false,"type":"box","corner":["-7","7","0"],"length":"30","width":"34","height":"11","operation":"new_body"},{"id":2,"name":"S2","suppressed":false,"type":"box","corner":["9","10","5"],"length":"4","width":"6","height":"9","operation":"cut"},{"id":3,"name":"S3","suppressed":false,"type":"move","bodies":["Body1"],"translate":["9","9","8"],"rotation":{"axis":[0,0,1],"angle":"0"}},{"id":4,"name":"S4","suppressed":false,"type":"construction_axis","def":{"type":"edge","edge":{"type":"edge","at":[32,50,13.5]}},"reverse":true},{"id":5,"name":"S5","suppressed":false,"type":"construction_plane","plane":{"type":"at_angle","base":{"type":"origin","name":"XY"},"axis_origin":[0,0,0],"axis_dir":[1,0,0],"line":{"type":"axis","feature":4},"through_axis":true,"auto_base":true,"angle":"80 deg"}},{"id":6,"name":"S6","suppressed":false,"type":"mirror","features":[],"bodies":["Body1"],"plane":{"type":"construction","feature":5}}],"next_id":30}
    ),
    [
      ("Body1", 11076, (16.961, 33.14301, 13.4675)),
      ("Body1 (2)", 11076, (51.89747, 39.30325, 13.4675)),
    ],
  )
}

///|
test "square to line mirror" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"c","pos":[13,13],"fixed":false}],"curves":[{"id":"c1","type":"circle","c":0,"r":13,"construction":false}]}},{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"20"}},{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"square_to_line","line":{"type":"edge","at":[20.8,23.4,20]},"point":{"type":"point","p":[43,15,29]}}},{"id":4,"name":"S4","suppressed":false,"type":"mirror","features":[],"bodies":["Body1"],"plane":{"type":"construction","feature":3}}],"next_id":30}
    ),
    [
      ("Body1", 10618.5832, (13, 13, 10)),
      ("Body1 (2)", 10618.5832, (13, 13, 48)),
    ],
  )
}

///|
test "perpendicular mirror" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"S1","suppressed":false,"type":"box","corner":["0","-4","5"],"length":"26","width":"28","height":"9","operation":"new_body"},{"id":2,"name":"S2","suppressed":false,"type":"mirror","features":[],"bodies":["Body1"],"plane":{"type":"offset","base":{"type":"origin","name":"YZ"},"distance":"-30"}},{"id":3,"name":"S3","suppressed":false,"type":"box","corner":["10","9","14"],"length":"8","width":"7","height":"3","operation":"join"},{"id":4,"name":"S4","suppressed":false,"type":"construction_plane","plane":{"type":"perpendicular","line":{"type":"edge","at":[-86,24,9.5]},"plane":{"type":"plane","plane":{"type":"origin","name":"XZ"}}}},{"id":5,"name":"S5","suppressed":false,"type":"mirror","features":[],"bodies":["Body1"],"plane":{"type":"construction","feature":4}}],"next_id":30}
    ),
    [
      ("Body1", 6720, (13.025, 10.0625, 9.65)),
      ("Body1 (2)", 6552, (-73, 10, 9.5)),
      ("Body1 (3)", 6720, (-185.025, 10.0625, 9.65)),
    ],
  )
}

///|
test "revolve about a reversed construction axis" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"Base","type":"box","suppressed":false,"corner":["0","0","0"],"length":"20","width":"15","height":"10","operation":"new_body"},{"id":2,"name":"Ax","type":"construction_axis","suppressed":false,"def":{"type":"edge","edge":{"type":"edge","at":[20,0,5]}},"reverse":true},{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[30,2],"fixed":false},{"id":"p1","pos":[38,2],"fixed":false},{"id":"p2","pos":[38,5],"fixed":false},{"id":"p3","pos":[30,12],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":4,"name":"Turn","type":"revolve","suppressed":false,"sketch":3,"profiles":{"type":"all"},"axis":{"type":"construction","feature":2},"angle":"75 deg","operation":"new_body"}],"next_id":9}
    ),
    [
      ("Body1", 3000, (10, 7.5, 5)),
      ("Body2", 904.080553, (30.06867, 7.725959, -5.405405)),
    ],
  )
}

///|
test "revolve about a line of another sketch" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"Base","type":"box","suppressed":false,"corner":["0","0","0"],"length":"20","width":"15","height":"10","operation":"new_body"},{"id":2,"name":"S2","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[20,0],"fixed":false},{"id":"p1","pos":[22,8],"fixed":false},{"id":"p2","pos":[25,3],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":0,"construction":false}]}},{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[30,2],"fixed":false},{"id":"p1","pos":[38,2],"fixed":false},{"id":"p2","pos":[38,5],"fixed":false},{"id":"p3","pos":[30,12],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":4,"name":"Turn","type":"revolve","suppressed":false,"sketch":3,"profiles":{"type":"all"},"axis":{"type":"sketch_line","curve":"l0","sketch":2},"angle":"75 deg","operation":"new_body"}],"next_id":9}
    ),
    [
      ("Body1", 3000, (10, 7.5, 5)),
      ("Body2", 785.229887, (30.66949, 6.818941, -6.03748)),
    ],
  )
}

///|
test "revolve about an edge" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"Base","type":"box","suppressed":false,"corner":["0","0","0"],"length":"20","width":"15","height":"10","operation":"new_body"},{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[30,2],"fixed":false},{"id":"p1","pos":[38,2],"fixed":false},{"id":"p2","pos":[38,5],"fixed":false},{"id":"p3","pos":[30,12],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":4,"name":"Turn","type":"revolve","suppressed":false,"sketch":3,"profiles":{"type":"all"},"axis":{"type":"model","geo":{"type":"edge","at":[20,0,5]}},"angle":"75 deg","operation":"new_body","convention":"sketch_normal"}],"next_id":9}
    ),
    [
      ("Body1", 3000, (10, 7.5, 5)),
      ("Body2", 904.080553, (30.06867, 7.725959, -5.405405)),
    ],
  )
}

///|
test "revolve about a round wall" {
  stands_at(
    (
      #|{"format":"solidcraft/99","name":"T","units":"mm","params":[],"features":[{"id":1,"name":"Base","type":"cylinder","suppressed":false,"base":[10,0,0],"axis":[0,0,1],"radius":"8","height":"10","operation":"new_body"},{"id":3,"name":"S3","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[30,2],"fixed":false},{"id":"p1","pos":[38,2],"fixed":false},{"id":"p2","pos":[38,5],"fixed":false},{"id":"p3","pos":[30,12],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},{"id":4,"name":"Turn","type":"revolve","suppressed":false,"sketch":3,"profiles":{"type":"all"},"axis":{"type":"model","geo":{"type":"face","at":[18,0,5],"name":"F1:side"}},"angle":"75 deg","operation":"new_body","convention":"sketch_normal"}],"next_id":9}
    ),
    [
      ("Body1", 2010.6193, (10, -2.755519e-16, 5)),
      ("Body2", 1584.75896, (27.33283, 13.29995, -5.473568)),
    ],
  )
}
