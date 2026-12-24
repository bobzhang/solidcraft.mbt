// Planes part of the way along edges, sketch curves and smooth chains of them: the volumes and
// centres of mass are SolidCraft's own (its app, version 0.70.0).

///|
test "a plane that lies along a path that can't be had" {
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p0","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[30,-4],"fixed":false},{"id":"p2","pos":[37,19],"fixed":false},{"id":"p3","pos":[0,28],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"negative","distance":"22"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"sketch_curve","sketch":1,"curve":"l0"},"t":"1","lie_along":true}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"construction","feature":3},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":5,"name":"S5","suppressed":false,"type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [("Body1", 19294.0, (16.42683390345876, 11.300266058532879, -11.0))],
    [
      "a straight path spans no plane for the plane to lie in: pick a curved edge or sketch curve, or a chain of edges",
      "a straight path spans no plane for the plane to lie in: pick a curved edge or sketch curve, or a chain of edges",
      "sketch `S4` failed: a straight path spans no plane for the plane to lie in: pick a curved edge or sketch curve, or a chain of edges",
    ],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p6","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"box","corner":["5","1","-5"],"length":"15","width":"30","height":"11","operation":"new_body"},
      $|{"id":2,"name":"S2","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"edge","at":[20,16.0,6]},"t":"0.7","lie_along":true}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"sketch","plane":{"type":"construction","feature":2},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"extrude","sketch":3,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [("Body1", 4950.0, (12.5, 15.999999999999998, 0.5))],
    [
      "a straight path spans no plane for the plane to lie in: pick a curved edge or sketch curve, or a chain of edges",
      "a straight path spans no plane for the plane to lie in: pick a curved edge or sketch curve, or a chain of edges",
      "sketch `S3` failed: a straight path spans no plane for the plane to lie in: pick a curved edge or sketch curve, or a chain of edges",
    ],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p12","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[40,1],"fixed":false},{"id":"p2","pos":[34,25],"fixed":false},{"id":"p3","pos":[-4,28],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"negative","distance":"24"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"edge","at":[37.0,13.0,-24]},"t":"0","lie_along":true}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"mirror","features":[],"bodies":["Body1"],"plane":{"type":"offset","base":{"type":"construction","feature":3},"distance":"-1"}}]}
    ),
    [("Body1", 24216.0, (17.02081268582755, 13.358440700363397, -12.0))],
    [
      "a straight path spans no plane for the plane to lie in: pick a curved edge or sketch curve, or a chain of edges",
      "a straight path spans no plane for the plane to lie in: pick a curved edge or sketch curve, or a chain of edges",
    ],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p2","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"YZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[24,-1],"fixed":false},{"id":"p2","pos":[20,28],"fixed":false},{"id":"p3","pos":[2,23],"fixed":false},{"id":"c","pos":[-1.9887217645870483,11.759888849094526],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"arc","c":4,"a":3,"b":0,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"18"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"sketch_curve","sketch":1,"curve":"l0"},"t":"0.7","lie_along":true}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"construction","feature":3},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":5,"name":"S5","suppressed":false,"type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [
      (
        "Body1",
        15160.41022500505,
        (9.0, 5.8762535043026105, 11.988342851402399),
      ),
    ],
    [
      "a straight path spans no plane for the plane to lie in: pick a curved edge or sketch curve, or a chain of edges",
      "a straight path spans no plane for the plane to lie in: pick a curved edge or sketch curve, or a chain of edges",
      "sketch `S4` failed: a straight path spans no plane for the plane to lie in: pick a curved edge or sketch curve, or a chain of edges",
    ],
  )
}

///|
test "a plane square to a path" {
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p1","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"box","corner":["-1","-4","-8"],"length":"33","width":"23","height":"26","operation":"new_body"},
      $|{"id":2,"name":"S2","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"edge","at":[15.5,-4,-8]},"t":"0"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"sketch","plane":{"type":"construction","feature":2},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"extrude","sketch":3,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [
      ("Body1", 19734.0, (15.5, 7.5, 5.0)),
      ("Body2", 504.0, (2.5, 2.5624999999999996, -1.4791666666666667)),
    ],
    [],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p2","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"YZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[40,1],"fixed":false},{"id":"p2","pos":[40,19],"fixed":false},{"id":"p3","pos":[0,24],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"15"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"sketch_curve","sketch":1,"curve":"l0"},"t":"0"}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"offset","base":{"type":"construction","feature":3},"distance":"-9"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":5,"name":"S5","suppressed":false,"type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [
      (
        "Body1",
        12599.999999999998,
        (7.5, 19.047619047619044, 11.047619047619047),
      ),
      (
        "Body2",
        504.0000000000001,
        (-6.5625, -5.661251968435167, 6.381339476238518),
      ),
    ],
    [],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p4","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[35,3],"fixed":false},{"id":"p2","pos":[20,24],"fixed":false},{"id":"p3","pos":[1,16],"fixed":false},{"id":"c","pos":[0.5,8.0],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"arc","c":4,"a":3,"b":0,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"8"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"move","bodies":["Body1"],"translate":["-10","-19","-6"],"rotation":{"axis":[0,0,1],"angle":"0"}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"sketch_curve","sketch":1,"curve":"l0"},"t":"0.25"}},
      $|{"id":5,"name":"S5","suppressed":false,"type":"mirror","features":[],"bodies":["Body1"],"plane":{"type":"construction","feature":4}}]}
    ),
    [
      (
        "Body1",
        5111.389311972577,
        (2.3548329951572615, -9.120667510592561, -2.0),
      ),
      (
        "Body1 (2)",
        5111.389311972579,
        (16.73165579830892, -7.888368413179564, -2.0000000000000004),
      ),
    ],
    [],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p5","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[34,-4],"fixed":false},{"id":"p2","pos":[28,18],"fixed":false},{"id":"p3","pos":[2,14],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"negative","distance":"18"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"move","bodies":["Body1"],"translate":["-12","24","28"],"rotation":{"axis":[0,0,1],"angle":"0"}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"edge","at":[3.0,40.0,28]},"t":"1/3"}},
      $|{"id":5,"name":"S5","suppressed":false,"type":"sketch","plane":{"type":"offset","base":{"type":"construction","feature":4},"distance":"4"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":6,"name":"S6","suppressed":false,"type":"extrude","sketch":5,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [
      ("Body1", 9720.0, (5.150617283950617, 30.644444444444442, 19.0)),
      (
        "Body2",
        503.9999999999998,
        (0.918420872620193, 33.04004851892992, 34.52083333333333),
      ),
    ],
    [],
  )
}

///|
test "a plane square to a path that can't be had" {
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p7","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[23,-1],"fixed":false},{"id":"p2","pos":[26,26],"fixed":false},{"id":"p3","pos":[-6,26],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"12"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"edge","at":[24.5,0,12.5]},"t":"0.7"}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"mirror","features":[],"bodies":["Body1"],"plane":{"type":"construction","feature":3}}]}
    ),
    [("Body1", 8736.0, (10.80952380952381, 6.0, -13.476190476190476))],
    ["no edge at [24.5, 0, 12.5]", "no edge at [24.5, 0, 12.5]"],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p51","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"c","pos":[5,6],"fixed":false}],"curves":[{"id":"c1","type":"circle","c":0,"r":19,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"11"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"sketch_curve","sketch":1,"curve":"c1"},"t":"1.2"}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"mirror","features":[],"bodies":["Body1"],"plane":{"type":"offset","base":{"type":"construction","feature":3},"distance":"5"}}]}
    ),
    [("Body1", 12475.264427405069, (4.999999999999998, 6.0, 5.5))],
    [
      "t is 1.2: a point along a path is 0 (its start) to 1 (its end) of the way along it",
      "t is 1.2: a point along a path is 0 (its start) to 1 (its end) of the way along it",
    ],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p64","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"YZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[26,-2],"fixed":false},{"id":"p2","pos":[39,30],"fixed":false},{"id":"p3","pos":[6,17],"fixed":false},{"id":"c","pos":[3.0,8.5],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"arc","c":4,"a":3,"b":0,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"negative","distance":"8"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"sketch_curve","sketch":1,"curve":"l2"},"t":"1.2"}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"mirror","features":[],"bodies":["Body1"],"plane":{"type":"offset","base":{"type":"construction","feature":3},"distance":"-5"}}]}
    ),
    [
      (
        "Body1",
        6385.017612416683,
        (-4.0, 16.087617253265186, 11.320039206310796),
      ),
    ],
    [
      "t is 1.2: a point along a path is 0 (its start) to 1 (its end) of the way along it",
      "t is 1.2: a point along a path is 0 (its start) to 1 (its end) of the way along it",
    ],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p66","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"YZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[38,-2],"fixed":false},{"id":"p2","pos":[22,15],"fixed":false},{"id":"p3","pos":[5,24],"fixed":false},{"id":"c","pos":[2.5,12.0],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"arc","c":4,"a":3,"b":0,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"11"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"move","bodies":["Body1"],"translate":["-20","-25","-10"],"rotation":{"axis":[0,0,1],"angle":"0"}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"edge","at":[-14.5,-3,5]},"t":"1.2"}},
      $|{"id":5,"name":"S5","suppressed":false,"type":"sketch","plane":{"type":"construction","feature":4},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":6,"name":"S6","suppressed":false,"type":"extrude","sketch":5,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [
      (
        "Body1",
        8464.633629110265,
        (-14.5, -15.167107317375493, -0.4388828748598723),
      ),
    ],
    [
      "t is 1.2: a point along a path is 0 (its start) to 1 (its end) of the way along it",
      "t is 1.2: a point along a path is 0 (its start) to 1 (its end) of the way along it",
      "sketch `S5` failed: t is 1.2: a point along a path is 0 (its start) to 1 (its end) of the way along it",
    ],
  )
}

///|
test "a plane that lies along a path of smooth pieces that can't be had" {
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p8","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"box","corner":["9","7","4"],"length":"25","width":"36","height":"16","operation":"new_body"},
      $|{"id":2,"name":"S2","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"edge","at":[21.5,43,4]},"t":"0.25","lie_along":true,"chain":true}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"sketch","plane":{"type":"construction","feature":2},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"extrude","sketch":3,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [("Body1", 14399.999999999998, (21.5, 25.0, 12.0))],
    [
      "a straight path spans no plane for the plane to lie in: pick a curved edge or sketch curve, or a chain of edges",
      "a straight path spans no plane for the plane to lie in: pick a curved edge or sketch curve, or a chain of edges",
      "sketch `S3` failed: a straight path spans no plane for the plane to lie in: pick a curved edge or sketch curve, or a chain of edges",
    ],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p28","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[8.0,-5.0],"fixed":false},{"id":"p1","pos":[12.0,-9.0],"fixed":false},{"id":"p2","pos":[12.0,-5.0],"fixed":false},{"id":"p3","pos":[42.0,-9.0],"fixed":false},{"id":"p4","pos":[48.0,-3.0],"fixed":false},{"id":"p5","pos":[42.0,-3.0],"fixed":false},{"id":"p6","pos":[48.0,13.0],"fixed":false},{"id":"p7","pos":[42.0,19.0],"fixed":false},{"id":"p8","pos":[42.0,13.0],"fixed":false},{"id":"p9","pos":[8.0,19.0],"fixed":false}],"curves":[{"id":"l1","type":"line","a":4,"b":6,"construction":false},{"id":"a0","type":"arc","c":2,"a":0,"b":1,"construction":false},{"id":"l2","type":"line","a":7,"b":9,"construction":false},{"id":"a2","type":"arc","c":8,"a":6,"b":7,"construction":false},{"id":"l3","type":"line","a":9,"b":0,"construction":false},{"id":"l0","type":"line","a":3,"b":1,"construction":false},{"id":"a1","type":"arc","c":5,"a":3,"b":4,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"9"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"edge","at":[27.0,-9,-9.0]},"t":"1/3","lie_along":true,"chain":true}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"construction","feature":3},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":5,"name":"S5","suppressed":false,"type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [("Body1", 9910.035345410779, (27.79773783238278, 4.5, -5.040870353191549))],
    [
      "no edge at [27, -9, -9]", "no edge at [27, -9, -9]", "sketch `S4` failed: no edge at [27, -9, -9]",
    ],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p82","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[34,-2],"fixed":false},{"id":"p2","pos":[20,22],"fixed":false},{"id":"p3","pos":[6,21],"fixed":false},{"id":"c","pos":[5.884571842922469,9.675836616307866],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"arc","c":4,"a":3,"b":0,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"12"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"sketch_curve","sketch":1,"curve":"l2"},"t":"0.25","lie_along":true,"chain":true}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"offset","base":{"type":"construction","feature":3},"distance":"3"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":5,"name":"S5","suppressed":false,"type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [
      (
        "Body1",
        8067.713051876168,
        (12.338966520480193, 6.0, -9.264666663490548),
      ),
    ],
    [
      "a straight path spans no plane for the plane to lie in: pick a curved edge or sketch curve, or a chain of edges",
      "a straight path spans no plane for the plane to lie in: pick a curved edge or sketch curve, or a chain of edges",
      "sketch `S4` failed: a straight path spans no plane for the plane to lie in: pick a curved edge or sketch curve, or a chain of edges",
    ],
  )
}

///|
test "a plane that lies along a path" {
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p22","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"c","pos":[1,-3],"fixed":false}],"curves":[{"id":"c1","type":"circle","c":0,"r":18,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"18"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"sketch_curve","sketch":1,"curve":"c1"},"t":"0.5","lie_along":true}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"construction","feature":3},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":5,"name":"S5","suppressed":false,"type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [
      (
        "Body1",
        18321.768355735676,
        (0.9999999999999998, -2.999999999999999, 9.0),
      ),
      (
        "Body2",
        503.99999999999966,
        (-20.5, -9.562499999999996, 6.520833333333333),
      ),
    ],
    [],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p98","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"c","pos":[-5,-3],"fixed":false}],"curves":[{"id":"c1","type":"circle","c":0,"r":11,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"negative","distance":"9"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"edge","at":[-4.985942577409694,-13.999991017672247,0]},"t":"0.25","lie_along":true}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"offset","base":{"type":"construction","feature":3},"distance":"4"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":5,"name":"S5","suppressed":false,"type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [
      ("Body1", 3421.1943997592844, (-5.0, -3.0, -4.5)),
      ("Body2", 503.9999999999999, (-11.5625, 15.5, 6.520833333333333)),
    ],
    [],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p8","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[25,4],"fixed":false},{"id":"p2","pos":[34,17],"fixed":false},{"id":"p3","pos":[-5,27],"fixed":false},{"id":"c","pos":[-5.44984601495338,12.953732219453078],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"arc","c":4,"a":3,"b":0,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"negative","distance":"23"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"move","bodies":["Body1"],"translate":["4","-27","-5"],"rotation":{"axis":[0,0,1],"angle":"0"}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"edge","at":[-15.268369507423053,-16.605253612485754,-5]},"t":"0.7","lie_along":true}},
      $|{"id":5,"name":"S5","suppressed":false,"type":"sketch","plane":{"type":"construction","feature":4},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":6,"name":"S6","suppressed":false,"type":"extrude","sketch":5,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [
      (
        "Body1",
        23917.8892637488,
        (7.698814345940615, -14.349606419809579, -16.5),
      ),
      (
        "Body2",
        503.9999999999997,
        (-7.265591706740183, -31.861087273215084, 1.5208333333333293),
      ),
    ],
    [],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p20","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[35,-2],"fixed":false},{"id":"p2","pos":[35,21],"fixed":false},{"id":"p3","pos":[4,14],"fixed":false},{"id":"c","pos":[4.884571842922469,6.1758366163078655],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"arc","c":4,"a":3,"b":0,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"negative","distance":"9"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"sketch_curve","sketch":1,"curve":"l3"},"t":"0.25","lie_along":true}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"mirror","features":[],"bodies":["Body1"],"plane":{"type":"construction","feature":3}}]}
    ),
    [
      ("Body1", 5911.33143377116, (18.321735133785406, 8.076978260172822, -4.5)),
      (
        "Body1 (2)",
        5911.3314337711645,
        (-1.1993692847136361, 31.13425075475352, -4.5),
      ),
    ],
    [],
  )
}

///|
test "a plane square to a path of smooth pieces" {
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p29","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[35,0],"fixed":false},{"id":"p2","pos":[30,26],"fixed":false},{"id":"p3","pos":[4,27],"fixed":false},{"id":"c","pos":[4.967610387061613,13.060354016731614],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"arc","c":4,"a":3,"b":0,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"13"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"sketch_curve","sketch":1,"curve":"l3"},"t":"0.5","chain":true}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"mirror","features":[],"bodies":["Body1"],"plane":{"type":"offset","base":{"type":"construction","feature":3},"distance":"7"}}]}
    ),
    [
      (
        "Body1",
        13409.59711198189,
        (12.887010918447858, 12.939398959081178, 6.5),
      ),
      (
        "Body1 (2)",
        13409.5971119819,
        (10.53023634164925, -2.968829434309391, 6.5),
      ),
    ],
    [],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p33","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"YZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[24,2],"fixed":false},{"id":"p2","pos":[28,22],"fixed":false},{"id":"p3","pos":[4,24],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"negative","distance":"10"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"edge","at":[-10,26.0,12.0]},"t":"0.5","chain":true}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"offset","base":{"type":"construction","feature":3},"distance":"-9"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":5,"name":"S5","suppressed":false,"type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [
      (
        "Body1",
        5279.999999999999,
        (-5.0, 13.646464646464647, 12.055555555555555),
      ),
      (
        "Body2",
        504.00000000000006,
        (-3.4374999999999996, 31.315564412807866, 5.3279656524863634),
      ),
    ],
    [],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p60","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[33,-2],"fixed":false},{"id":"p2","pos":[20,20],"fixed":false},{"id":"p3","pos":[6,17],"fixed":false},{"id":"c","pos":[3.0,8.5],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"arc","c":4,"a":3,"b":0,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"negative","distance":"13"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"edge","at":[16.5,-1.0,0]},"t":"0.5","chain":true}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"offset","base":{"type":"construction","feature":3},"distance":"7"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":5,"name":"S5","suppressed":false,"type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [
      (
        "Body1",
        7639.1536201771105,
        (12.012942195342804, 8.005071697557291, -6.5),
      ),
      (
        "Body2",
        504.0000000000002,
        (27.37776804851492, 4.91528262492234, 6.520833333333333),
      ),
    ],
    [],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p69","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"box","corner":["-5","18","-6"],"length":"18","width":"20","height":"28","operation":"new_body"},
      $|{"id":2,"name":"S2","suppressed":false,"type":"move","bodies":["Body1"],"translate":["-8","4","10"],"rotation":{"axis":[0,0,1],"angle":"0"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"edge","at":[-4.0,22,32]},"t":"0.5","chain":true}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"mirror","features":[],"bodies":["Body1"],"plane":{"type":"offset","base":{"type":"construction","feature":3},"distance":"-7"}}]}
    ),
    [
      ("Body1", 10080.0, (-4.0, 32.0, 18.0)),
      ("Body1 (2)", 10080.0, (-18.0, 32.0, 18.0)),
    ],
    [],
  )
}

///|
test "a plane square to a path of smooth pieces that can't be had" {
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p59","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XZ"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[26,-4],"fixed":false},{"id":"p2","pos":[28,15],"fixed":false},{"id":"p3","pos":[4,25],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"18"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"edge","at":[26,-9.0,-4]},"t":"0.25","chain":true}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"offset","base":{"type":"construction","feature":3},"distance":"3"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":5,"name":"S5","suppressed":false,"type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [("Body1", 10278.0, (13.890251021599532, 9.0, -9.084063047285465))],
    [
      "no edge at [26, -9, -4]", "no edge at [26, -9, -4]", "sketch `S4` failed: no edge at [26, -9, -4]",
    ],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p134","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"box","corner":["-7","7","2"],"length":"35","width":"30","height":"12","operation":"new_body"},
      $|{"id":2,"name":"S2","suppressed":false,"type":"move","bodies":["Body1"],"translate":["-17","12","27"],"rotation":{"axis":[0,0,1],"angle":"0"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"edge","at":[-6.5,49,29]},"t":"1.2","chain":true}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"construction","feature":3},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":5,"name":"S5","suppressed":false,"type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [("Body1", 12599.999999999998, (-6.500000000000001, 34.0, 35.0))],
    [
      "t is 1.2: a point along a path is 0 (its start) to 1 (its end) of the way along it",
      "t is 1.2: a point along a path is 0 (its start) to 1 (its end) of the way along it",
      "sketch `S4` failed: t is 1.2: a point along a path is 0 (its start) to 1 (its end) of the way along it",
    ],
  )
}

///|
test "a plane that lies along a path of smooth pieces" {
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p1","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"c","pos":[5,6],"fixed":false}],"curves":[{"id":"c1","type":"circle","c":0,"r":6,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"18"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"move","bodies":["Body1"],"translate":["10","-26","6"],"rotation":{"axis":[0,0,1],"angle":"0"}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"edge","at":[9.07889724760347,-20.969815547185256,24]},"t":"0","lie_along":true,"chain":true}},
      $|{"id":5,"name":"S5","suppressed":false,"type":"sketch","plane":{"type":"construction","feature":4},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":6,"name":"S6","suppressed":false,"type":"extrude","sketch":5,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [
      ("Body1", 2035.7520395261863, (15.0, -20.0, 15.0)),
      ("Body2", 504.0000000000001, (24.5, -13.4375, 30.520833333333336)),
    ],
    [],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p3","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[26,3],"fixed":false},{"id":"p2","pos":[26,16],"fixed":false},{"id":"p3","pos":[-4,22],"fixed":false},{"id":"c","pos":[-4.951609730299722,10.46334368540005],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"arc","c":4,"a":3,"b":0,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"negative","distance":"15"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"move","bodies":["Body1"],"translate":["-11","-14","16"],"rotation":{"axis":[0,0,1],"angle":"0"}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"sketch_curve","sketch":1,"curve":"l3"},"t":"0.5","lie_along":true,"chain":true}},
      $|{"id":5,"name":"S5","suppressed":false,"type":"sketch","plane":{"type":"construction","feature":4},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":6,"name":"S6","suppressed":false,"type":"extrude","sketch":5,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [
      (
        "Body1",
        11492.343307779038,
        (-7.1334334571246485, -3.7506880012606176, 8.499999999999998),
      ),
      (
        "Body2",
        504.0000000000001,
        (-18.610336340341426, 1.3098497097823047, 6.520833333333334),
      ),
    ],
    [],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p5","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[-4.0,7.0],"fixed":false},{"id":"p1","pos":[-2.0,5.0],"fixed":false},{"id":"p2","pos":[-2.0,7.0],"fixed":false},{"id":"p3","pos":[25.0,5.0],"fixed":false},{"id":"p4","pos":[31.0,11.0],"fixed":false},{"id":"p5","pos":[25.0,11.0],"fixed":false},{"id":"p6","pos":[31.0,16.0],"fixed":false},{"id":"p7","pos":[26.0,21.0],"fixed":false},{"id":"p8","pos":[26.0,16.0],"fixed":false},{"id":"p9","pos":[-1.0,21.0],"fixed":false},{"id":"p10","pos":[-4.0,18.0],"fixed":false},{"id":"p11","pos":[-1.0,18.0],"fixed":false}],"curves":[{"id":"l3","type":"line","a":0,"b":10,"construction":false},{"id":"a0","type":"arc","c":2,"a":0,"b":1,"construction":false},{"id":"a3","type":"arc","c":11,"a":9,"b":10,"construction":false},{"id":"l1","type":"line","a":4,"b":6,"construction":false},{"id":"l2","type":"line","a":7,"b":9,"construction":false},{"id":"l0","type":"line","a":1,"b":3,"construction":false},{"id":"a1","type":"arc","c":5,"a":3,"b":4,"construction":false},{"id":"a2","type":"arc","c":8,"a":6,"b":7,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"negative","distance":"20"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"edge","at":[-3.414213562373095,5.585786437626905,0]},"t":"0.7","lie_along":true,"chain":true}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"offset","base":{"type":"construction","feature":3},"distance":"-6"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":5,"name":"S5","suppressed":false,"type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [
      (
        "Body1",
        10882.389281828222,
        (13.195659884135402, 13.012588331007375, -10.0),
      ),
      ("Body2", 504.0, (5.264933388221409, 18.5, 6.520833333333333)),
    ],
    [],
  )
  along_as_app(
    (
      $|{"format":"solidcraft/99","name":"p24","units":"mm","params":[],"next_id":30,"features":[
      $|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"c","pos":[8,7],"fixed":false}],"curves":[{"id":"c1","type":"circle","c":0,"r":11,"construction":false}]}},
      $|{"id":2,"name":"S2","suppressed":false,"type":"extrude","sketch":1,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"28"}},
      $|{"id":3,"name":"S3","suppressed":false,"type":"construction_plane","plane":{"type":"along_path","path":{"type":"sketch_curve","sketch":1,"curve":"c1"},"t":"0.25","lie_along":true,"chain":true}},
      $|{"id":4,"name":"S4","suppressed":false,"type":"sketch","plane":{"type":"construction","feature":3},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[3,2],"fixed":false},{"id":"p1","pos":[12,2],"fixed":false},{"id":"p2","pos":[12,5],"fixed":false},{"id":"p3","pos":[3,15],"fixed":false}],"curves":[{"id":"l0","type":"line","a":0,"b":1,"construction":false},{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":0,"construction":false}]}},
      $|{"id":5,"name":"S5","suppressed":false,"type":"extrude","sketch":4,"profiles":{"type":"all"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"7"}}]}
    ),
    [
      ("Body1", 10643.715910362218, (7.999999999999999, 7.0, 14.0)),
      ("Body2", 504.0, (1.4375000000000007, 21.5, 6.520833333333334)),
    ],
    [],
  )
}

///|
/// The bodies have these names, volumes and centres of mass, and the steps that fail say this.
fn along_as_app(
  text : String,
  bodies : Array[(String, Double, (Double, Double, Double))],
  said : Array[String],
) -> Unit raise {
  for b in bodies {
    let model = @build.Model::open(@utf8.encode(text))
    guard! model.own_bodies().iter().find_first(own => own.name == b.0)
      is Some(found)
    guard! found.shape.brep is Some(brep)
    let measured = @tess.measure(brep)
    assert_true((measured.volume - b.1).abs() <= 1.0e-9 * b.1)
    assert_true(lies_at(measured.centre, b.2.0, b.2.1, b.2.2))
  }
  let model = @build.Model::open(@utf8.encode(text))
  assert_eq(model.bodies().length(), bodies.length())
  let why = []
  for f in model.features() {
    if f.outcome is Failed(e) {
      why.push(e)
    }
  }
  assert_eq(why, said)
}
